//
//  SumUpManager.swift
//  SumUpTapToPaySDK
//
//  Single facade over the SumUp iOS SDK that exposes BOTH payment methods
//  (Tap to Pay on iPhone and the Bluetooth card reader) behind one API. The
//  React Native / Expo bridge calls straight into `SumUpManager.shared`.
//
//  The flows here mirror the working `vente` test app verbatim — only the
//  shape changes: completion handlers deliver plain dictionaries so the Expo
//  module can resolve them to JS without any conversion.
//

import Foundation
import UIKit
import SumUpSDK
// Apple's on-device Tap to Pay merchant-education UI (ProximityReaderDiscovery, iOS 18+).
// This is Apple's framework, not SumUp's — it needs only the proximity-reader entitlement.
import ProximityReader

/// Result-map keys, kept identical to the Android wrapper so the JS layer is
/// platform-agnostic.
public enum SumUpKey {
    public static let tapToPay = "tapToPay"
    public static let bluetoothCardReader = "bluetoothCardReader"
    public static let available = "available"
    public static let activated = "activated"
    public static let success = "success"
    public static let state = "state"
    public static let transactionId = "transactionId"
    public static let sumupTransactionId = "sumupTransactionId"
}

/// Payment routing, matching the JS `PaymentMethod` union.
public enum SumUpPaymentMethod: String {
    case tapToPay = "tapToPay"
    case bluetoothCardReader = "bluetoothCardReader"
}

public final class SumUpManager: NSObject {

    public static let shared = SumUpManager()

    private var isSetUp = false

    private override init() {
        super.init()
    }

    // MARK: - Lifecycle / auth

    /// Global SDK setup. Idempotent — safe to call more than once.
    public func setup(affiliateKey: String) {
        guard !isSetUp else { return }
        SumUpSDK.setup(affiliateKey: affiliateKey)
        isSetUp = true
    }

    /// Silent token login. Resolves with the per-method readiness map. On iOS a
    /// single login powers both Tap to Pay and the card reader, so the two flags
    /// always match. Rejects (via `error`) only on a hard auth failure.
    public func login(
        accessToken: String,
        affiliateKey: String,
        completion: @escaping ([String: Bool]?, Error?) -> Void
    ) {
        setup(affiliateKey: affiliateKey)
        // Already logged in: SumUpSDK.login would fail ("operation couldn't be
        // completed"). Report the current state so repeated taps are idempotent.
        if SumUpSDK.isLoggedIn {
            completion(statusMap(true), nil)
            return
        }
        SumUpSDK.login(withToken: accessToken) { [weak self] success, error in
            if let error = error {
                // A concurrent login may have succeeded; treat that as success.
                if SumUpSDK.isLoggedIn {
                    completion(self?.statusMap(true) ?? [:], nil)
                } else {
                    completion(nil, error)
                }
                return
            }
            let loggedIn = success || (self?.isLoggedIn() ?? false)
            completion(self?.statusMap(loggedIn) ?? [:], nil)
        }
    }

    public func logout(completion: @escaping (Error?) -> Void) {
        // Already logged out: a redundant logout can error, so no-op.
        guard SumUpSDK.isLoggedIn else {
            completion(nil)
            return
        }
        SumUpSDK.logout { _, firstError in
            if !SumUpSDK.isLoggedIn {
                completion(nil)
                return
            }
            // The first logout sometimes reports an error ("access token invalid")
            // without decoupling; a second call completes it. Retry once.
            SumUpSDK.logout { _, secondError in
                completion(SumUpSDK.isLoggedIn ? (secondError ?? firstError) : nil)
            }
        }
    }

    public func isLoggedIn() -> Bool {
        SumUpSDK.isLoggedIn
    }

    /// `{ tapToPay, bluetoothCardReader }` — both reflect `isLoggedIn` on iOS.
    public func status() -> [String: Bool] {
        statusMap(isLoggedIn())
    }

    private func statusMap(_ loggedIn: Bool) -> [String: Bool] {
        [SumUpKey.tapToPay: loggedIn, SumUpKey.bluetoothCardReader: loggedIn]
    }

    // MARK: - Tap to Pay availability

    /// `{ available, activated }` for Tap to Pay on iPhone.
    public func checkTapToPayAvailability(
        completion: @escaping ([String: Bool]?, Error?) -> Void
    ) {
        // The SDK asserts it is on the main thread; Expo runs AsyncFunctions on a background queue.
        runOnMain {
            SumUpSDK.checkTapToPayAvailability { isAvailable, isActivated, error in
                if let error = error {
                    completion(nil, error)
                    return
                }
                completion([SumUpKey.available: isAvailable, SumUpKey.activated: isActivated], nil)
            }
        }
    }

    // MARK: - Payment

    /// Charges `amountCents` (minor units, e.g. 150 == 1.50) using `method`.
    /// Always resolves a payment-result map (declines/cancels are a normal
    /// outcome, not an error) unless the UI cannot be presented.
    public func pay(
        method: SumUpPaymentMethod,
        amountCents: Int,
        currency: String,
        transactionId: String?,
        title: String?,
        completion: @escaping ([String: Any]?, Error?) -> Void
    ) {
        // Lowercase to match Android's UUID.randomUUID().toString() (Swift's is uppercase).
        let txId = (transactionId?.isEmpty == false) ? transactionId! : UUID().uuidString.lowercased()
        let label = (title?.isEmpty == false) ? title! : txId

        runOnMain {
            guard let presenter = self.topViewController() else {
                completion(nil, SumUpError.noPresenter)
                return
            }

            guard SumUpSDK.isLoggedIn else {
                completion(nil, SumUpError.notLoggedIn)
                return
            }

            switch method {
            case .bluetoothCardReader:
                // The Bluetooth reader needs no Apple activation; check out directly.
                self.checkout(method: method, amountCents: amountCents, currency: currency,
                              transactionId: txId, title: label, from: presenter, completion: completion)

            case .tapToPay:
                SumUpSDK.checkTapToPayAvailability { isAvailable, isActivated, error in
                    if let error = error {
                        completion(nil, error)
                        return
                    }
                    guard isAvailable else {
                        completion(nil, SumUpError.tapToPayUnavailable)
                        return
                    }
                    let proceed = {
                        self.checkout(method: method, amountCents: amountCents, currency: currency,
                                      transactionId: txId, title: label, from: presenter, completion: completion)
                    }
                    if isActivated {
                        proceed()
                    } else {
                        // First run: present Apple's Tap to Pay onboarding, then check out.
                        SumUpSDK.presentTapToPayActivation(from: presenter, animated: true) { activated, activationError in
                            if let activationError = activationError {
                                completion(nil, activationError)
                            } else if activated {
                                proceed()
                            } else {
                                completion(self.failedResult(txId), nil)
                            }
                        }
                    }
                }
            }
        }
    }

    private func checkout(
        method: SumUpPaymentMethod,
        amountCents: Int,
        currency: String,
        transactionId: String,
        title: String,
        from presenter: UIViewController,
        completion: @escaping ([String: Any]?, Error?) -> Void
    ) {
        let total = NSDecimalNumber(value: amountCents)
            .dividing(by: NSDecimalNumber(value: 100))

        let request = CheckoutRequest(total: total, title: title, currencyCode: currency)
        request.foreignTransactionID = transactionId
        request.skipScreenOptions = .success
        request.paymentMethod = (method == .tapToPay) ? .tapToPay : .cardReader

        SumUpSDK.checkout(with: request, from: presenter) { result, error in
            if error != nil {
                // Declines/failures surface here too; report as a non-success result
                // rather than throwing, so JS can branch on `success`.
                completion(self.failedResult(transactionId), nil)
                return
            }
            guard let result = result else {
                completion(self.failedResult(transactionId), nil)
                return
            }
            completion([
                SumUpKey.success: result.success,
                SumUpKey.state: result.success ? "success" : "failed",
                SumUpKey.transactionId: transactionId,
                SumUpKey.sumupTransactionId: result.transactionCode ?? NSNull(),
            ], nil)
        }
    }

    // MARK: - Card reader settings

    /// Opens the SumUp card-reader settings / pairing screen.
    public func openCardReaderSettings(completion: @escaping (Error?) -> Void) {
        runOnMain {
            guard let presenter = self.topViewController() else {
                completion(SumUpError.noPresenter)
                return
            }
            SumUpSDK.presentCardReaderSettings(from: presenter, animated: true) { _, error in
                completion(error)
            }
        }
    }

    // MARK: - Tap to Pay activation (outside checkout)

    /// Enables Tap to Pay on iPhone independently of a sale: presents Apple's activation /
    /// Terms & Conditions sheet when the merchant hasn't activated yet, then resolves the
    /// `{ available, activated }` state. Apple requires Tap to Pay to be enable-able outside
    /// the checkout flow, e.g. from a settings screen (req 3.6). Requires a logged-in session.
    public func activateTapToPay(
        completion: @escaping ([String: Bool]?, Error?) -> Void
    ) {
        runOnMain {
            guard let presenter = self.topViewController() else {
                completion(nil, SumUpError.noPresenter)
                return
            }
            guard SumUpSDK.isLoggedIn else {
                completion(nil, SumUpError.notLoggedIn)
                return
            }
            SumUpSDK.checkTapToPayAvailability { isAvailable, isActivated, error in
                if let error = error {
                    completion(nil, error)
                    return
                }
                guard isAvailable else {
                    completion(nil, SumUpError.tapToPayUnavailable)
                    return
                }
                if isActivated {
                    completion([SumUpKey.available: true, SumUpKey.activated: true], nil)
                    return
                }
                SumUpSDK.presentTapToPayActivation(from: presenter, animated: true) { activated, activationError in
                    if let activationError = activationError {
                        completion(nil, activationError)
                    } else {
                        completion([SumUpKey.available: true, SumUpKey.activated: activated], nil)
                    }
                }
            }
        }
    }

    // MARK: - Merchant education (Apple ProximityReaderDiscovery)

    /// Retained so the discovery object outlives the async content fetch + presentation.
    /// Typed `Any?` to avoid an `@available` annotation on a stored property.
    private var educationDiscovery: Any?

    /// Presents Apple's built-in "how to tap" merchant-education content (iOS 18+) — it teaches
    /// accepting contactless cards, Apple Pay / digital wallets, and PIN entry, and Apple keeps
    /// it localized and current (req 4.1, which also fulfils 4.5–4.8). Needs only the Tap to Pay
    /// entitlement, not a SumUp session. On iOS < 18 it reports `educationUnavailable` so the JS
    /// layer can fall back to its own in-app education.
    public func presentTapToPayEducation(completion: @escaping (Error?) -> Void) {
        runOnMain {
            guard let presenter = self.topViewController() else {
                completion(SumUpError.noPresenter)
                return
            }
            if #available(iOS 18.0, *) {
                Task { @MainActor in
                    do {
                        let discovery = ProximityReaderDiscovery()
                        self.educationDiscovery = discovery
                        let content = try await discovery.content(for: .payment(.howToTap))
                        try await discovery.presentContent(content, from: presenter)
                        completion(nil)
                    } catch {
                        completion(error)
                    }
                }
            } else {
                completion(SumUpError.educationUnavailable)
            }
        }
    }

    // MARK: - Helpers

    private func failedResult(_ transactionId: String) -> [String: Any] {
        [
            SumUpKey.success: false,
            SumUpKey.state: "failed",
            SumUpKey.transactionId: transactionId,
            SumUpKey.sumupTransactionId: NSNull(),
        ]
    }

    private func runOnMain(_ work: @escaping () -> Void) {
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }

    /// Top-most presented view controller from the active window scene.
    private func topViewController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
            ?? UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first

        let keyWindow = scene?.windows.first(where: { $0.isKeyWindow }) ?? scene?.windows.first
        var top = keyWindow?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }
}

/// Errors surfaced to the bridge (rejected to JS as exceptions).
public enum SumUpError: LocalizedError {
    case noPresenter
    case notLoggedIn
    case tapToPayUnavailable
    case educationUnavailable

    public var errorDescription: String? {
        switch self {
        case .noPresenter:
            return "No view controller available to present the SumUp UI."
        case .notLoggedIn:
            return "Log in first!"
        case .tapToPayUnavailable:
            return "Tap to Pay is not available on this device or account."
        case .educationUnavailable:
            return "Tap to Pay education requires iOS 18 or later."
        }
    }
}
