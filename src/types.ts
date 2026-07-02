/**
 * Shared types for the SumUp Tap to Pay wrapper. Identical on iOS and Android —
 * the JS layer never branches on platform.
 */

/** Where the card is read. */
export type PaymentMethod = 'tapToPay' | 'bluetoothCardReader';

/**
 * Outcome of a payment: `'success'` or `'failed'`. Mirrors `PaymentResult.success`
 * — anything that is not a completed sale (decline, error, user cancel) is `'failed'`,
 * since neither SDK exposes a reliable cancel-vs-fail distinction.
 */
export type TransactionState = 'success' | 'failed';

/** Per-method readiness after `login()` / from `getStatus()`. */
export interface LoginStatus {
	/** Tap to Pay on iPhone / Android is initialised and ready. */
	tapToPay: boolean;
	/** The merchant (Bluetooth card reader) SDK has an active session. */
	bluetoothCardReader: boolean;
}

/** Tap to Pay availability for the current device + account. */
export interface TapToPayAvailability {
	/** The device + merchant account support Tap to Pay. */
	available: boolean;
	/** Tap to Pay has already completed its one-time activation. */
	activated: boolean;
}

/** Result of `pay()`. */
export interface PaymentResult {
	/** Canonical success flag — branch on this. */
	success: boolean;
	/** Best-effort detail; see {@link TransactionState}. */
	state: TransactionState;
	/** The foreign / client transaction id that was used (generated if omitted). */
	transactionId: string;
	/** SumUp's own transaction code, or `null` when the sale did not complete. */
	sumupTransactionId: string | null;
}

/** Arguments to `pay()`. */
export interface PaymentRequest {
	method: PaymentMethod;
	/** INTEGER minor units (cents). `150` means €1.50. */
	amount: number;
	/** ISO currency code. Defaults to `'EUR'`. Card reader only — Tap to Pay uses the account currency. */
	currency?: string;
	/** Foreign / client transaction id. Defaults to a native-generated UUID. */
	transactionId?: string;
	/** Dashboard label for the sale. Defaults to `transactionId`. */
	title?: string;
}
