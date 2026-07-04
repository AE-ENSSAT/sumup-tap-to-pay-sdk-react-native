import { requireNativeModule } from 'expo-modules-core';
import type { LoginStatus, PaymentResult, TapToPayAvailability } from './types';

/**
 * Raw native module surface — positional args, exactly as the iOS Swift and
 * Android Kotlin `Module`s declare them. Wrapped by the friendly `SumUp` API.
 */
type SumUpTapToPayNativeModule = {
	setup(affiliateKey: string): Promise<void>;
	login(accessToken: string, affiliateKey: string): Promise<LoginStatus>;
	logout(): Promise<void>;
	isLoggedIn(): Promise<boolean>;
	getStatus(): Promise<LoginStatus>;
	checkTapToPayAvailability(): Promise<TapToPayAvailability>;
	pay(
		method: string,
		amount: number,
		currency: string,
		transactionId: string,
		title: string,
	): Promise<PaymentResult>;
	openCardReaderSettings(): Promise<void>;
	/** iOS only — enables Tap to Pay outside a sale (Apple activation/T&C sheet). */
	activateTapToPay(): Promise<TapToPayAvailability>;
	/** iOS only — Apple's ProximityReaderDiscovery "how to tap" education (iOS 18+). */
	presentTapToPayEducation(): Promise<void>;
};

export default requireNativeModule<SumUpTapToPayNativeModule>('SumUpTapToPay');
