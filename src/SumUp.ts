import NativeModule from './SumUpTapToPayModule';
import type {
	LoginStatus,
	PaymentRequest,
	PaymentResult,
	TapToPayAvailability,
} from './types';

/**
 * Unified SumUp Tap to Pay API. The SAME surface backs iOS (one `SumUpSDK`) and
 * Android (two SDKs: `utopia-sdk` + `merchant-sdk`) — write your app once.
 *
 * Typical flow:
 *   await SumUp.login(accessToken, affiliateKey);
 *   const r = await SumUp.pay({ method: 'tapToPay', amount: 150 }); // €1.50
 *   if (r.success) { ... }
 */
export const SumUp = {
	/** Global SDK setup. Idempotent. `login()` calls it for you. */
	setup(affiliateKey: string): Promise<void> {
		return NativeModule.setup(affiliateKey);
	},

	/** Silent token login. Resolves which methods are ready. */
	login(accessToken: string, affiliateKey: string): Promise<LoginStatus> {
		return NativeModule.login(accessToken, affiliateKey);
	},

	/** Logs out / disconnects both payment methods. */
	logout(): Promise<void> {
		return NativeModule.logout();
	},

	/** Whether at least one payment method has an active session. */
	isLoggedIn(): Promise<boolean> {
		return NativeModule.isLoggedIn();
	},

	/** Per-method readiness. */
	getStatus(): Promise<LoginStatus> {
		return NativeModule.getStatus();
	},

	/** Tap to Pay availability + activation for this device / account. */
	checkTapToPayAvailability(): Promise<TapToPayAvailability> {
		return NativeModule.checkTapToPayAvailability();
	},

	/**
	 * Takes a payment. `amount` is INTEGER minor units (cents) — `150` == €1.50.
	 * For Tap to Pay the one-time activation UI is presented automatically when needed.
	 * Always resolves a {@link PaymentResult} (declines/cancels included).
	 */
	pay(request: PaymentRequest): Promise<PaymentResult> {
		const { amount } = request;
		// Guard against invalid / out-of-range amounts so they fail gracefully
		// instead of overflowing a native integer type and crashing.
		if (
			!Number.isInteger(amount) ||
			amount <= 0 ||
			amount > Number.MAX_SAFE_INTEGER
		) {
			return Promise.reject(
				new Error(
					`SumUp.pay: invalid amount ${amount}. Expected a positive integer in minor units (cents), at most ${Number.MAX_SAFE_INTEGER}.`,
				),
			);
		}
		return NativeModule.pay(
			request.method,
			amount,
			request.currency ?? 'EUR',
			request.transactionId ?? '',
			request.title ?? '',
		);
	},

	/** Opens SumUp's card-reader settings / pairing screen. */
	openCardReaderSettings(): Promise<void> {
		return NativeModule.openCardReaderSettings();
	},

	/**
	 * Enables Tap to Pay on iPhone outside of a sale — presents Apple's activation / Terms &
	 * Conditions sheet when not yet activated, then resolves the availability state. Lets the
	 * merchant turn Tap to Pay on from a settings screen. **iOS only** — requires a login.
	 */
	activateTapToPay(): Promise<TapToPayAvailability> {
		return NativeModule.activateTapToPay();
	},

	/**
	 * Presents Apple's built-in "how to tap" merchant-education UI (`ProximityReaderDiscovery`,
	 * **iOS 18+**). Teaches contactless cards, Apple Pay / wallets, and PIN entry. Needs only
	 * the Tap to Pay entitlement, no login. Rejects on iOS < 18 (show your own fallback).
	 */
	presentTapToPayEducation(): Promise<void> {
		return NativeModule.presentTapToPayEducation();
	},
};
