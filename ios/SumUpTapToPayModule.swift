import ExpoModulesCore

/// Expo bridge — maps the JS surface onto `SumUpManager.shared` (SumUpManager.swift,
/// same module). Thin by design: all SumUp logic lives in the manager.
public final class SumUpTapToPayModule: Module {
    public func definition() -> ModuleDefinition {
        Name("SumUpTapToPay")

        Function("setup") { (affiliateKey: String) in
            SumUpManager.shared.setup(affiliateKey: affiliateKey)
        }

        AsyncFunction("login") { (accessToken: String, affiliateKey: String, promise: Promise) in
            SumUpManager.shared.login(accessToken: accessToken, affiliateKey: affiliateKey) { result, error in
                if let error = error {
                    promise.reject("ERR_SUMUP_LOGIN", error.localizedDescription)
                } else {
                    promise.resolve(result)
                }
            }
        }

        AsyncFunction("logout") { (promise: Promise) in
            SumUpManager.shared.logout { error in
                if let error = error {
                    promise.reject("ERR_SUMUP_LOGOUT", error.localizedDescription)
                } else {
                    promise.resolve(nil)
                }
            }
        }

        AsyncFunction("isLoggedIn") { () -> Bool in
            SumUpManager.shared.isLoggedIn()
        }

        AsyncFunction("getStatus") { () -> [String: Bool] in
            SumUpManager.shared.status()
        }

        AsyncFunction("checkTapToPayAvailability") { (promise: Promise) in
            SumUpManager.shared.checkTapToPayAvailability { result, error in
                if let error = error {
                    promise.reject("ERR_SUMUP_TTP_AVAILABILITY", error.localizedDescription)
                } else {
                    promise.resolve(result)
                }
            }
        }

        AsyncFunction("pay") { (method: String, amount: Int, currency: String, transactionId: String, title: String, promise: Promise) in
            let resolved: SumUpPaymentMethod = SumUpPaymentMethod(rawValue: method) ?? .bluetoothCardReader
            SumUpManager.shared.pay(
                method: resolved,
                amountCents: amount,
                currency: currency,
                transactionId: transactionId,
                title: title
            ) { result, error in
                if let error = error {
                    promise.reject("ERR_SUMUP_PAYMENT", error.localizedDescription)
                } else {
                    promise.resolve(result)
                }
            }
        }

        AsyncFunction("openCardReaderSettings") { (promise: Promise) in
            SumUpManager.shared.openCardReaderSettings { error in
                if let error = error {
                    promise.reject("ERR_SUMUP_CARD_SETTINGS", error.localizedDescription)
                } else {
                    promise.resolve(nil)
                }
            }
        }

        AsyncFunction("activateTapToPay") { (promise: Promise) in
            SumUpManager.shared.activateTapToPay { result, error in
                if let error = error {
                    promise.reject("ERR_SUMUP_TTP_ACTIVATE", error.localizedDescription)
                } else {
                    promise.resolve(result)
                }
            }
        }

        AsyncFunction("presentTapToPayEducation") { (promise: Promise) in
            SumUpManager.shared.presentTapToPayEducation { error in
                if let error = error {
                    promise.reject("ERR_SUMUP_TTP_EDUCATION", error.localizedDescription)
                } else {
                    promise.resolve(nil)
                }
            }
        }
    }
}
