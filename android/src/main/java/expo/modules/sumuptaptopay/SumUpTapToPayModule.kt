package expo.modules.sumuptaptopay

import android.os.Handler
import android.os.Looper
import bzh.aee.sumup.SumUpManager
import expo.modules.kotlin.Promise
import expo.modules.kotlin.modules.Module
import expo.modules.kotlin.modules.ModuleDefinition
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import java.util.UUID

/**
 * Expo bridge — maps the JS surface onto `SumUpManager` (package `bzh.aee.sumup`,
 * SumUpManager.kt, same module). Thin by design: all SumUp logic lives in the
 * manager. Activity results from the merchant SDK are forwarded via `OnActivityResult`.
 */
class SumUpTapToPayModule : Module() {

	private val manager = SumUpManager()
	private val scope = CoroutineScope(Dispatchers.Main + SupervisorJob())

	override fun definition() = ModuleDefinition {
		Name("SumUpTapToPay")

		OnCreate {
			val context = appContext.reactContext?.applicationContext
				?: appContext.throwingActivity.applicationContext
			// The SumUp SDKs must be initialised on the main thread, but Expo creates
			// the module (and runs OnCreate) on the JS thread. Hop to the main thread.
			if (Looper.myLooper() == Looper.getMainLooper()) {
				manager.initState(context)
			} else {
				Handler(Looper.getMainLooper()).post { manager.initState(context) }
			}
		}

		OnDestroy {
			scope.cancel()
		}

		OnActivityResult { _, payload ->
			manager.handleActivityResult(payload.requestCode, payload.resultCode, payload.data)
		}

		// iOS-only global setup. On Android initState() in OnCreate covers it.
		AsyncFunction("setup") { _: String ->
		}

		AsyncFunction("login") { accessToken: String, affiliateKey: String, promise: Promise ->
			// Pass the current activity so the merchant (card-reader) SDK can log in
			// eagerly alongside Tap to Pay (its login UI is hidden by the theme override).
			// Null is fine: the manager then defers the card-reader login to first use.
			val activity = appContext.currentActivity
			scope.launch {
				runCatching { manager.login(activity, accessToken, affiliateKey) }
					.onSuccess { promise.resolve(it) }
					.onFailure { promise.reject("ERR_SUMUP_LOGIN", it.message, it) }
			}
		}

		AsyncFunction("logout") { promise: Promise ->
			scope.launch {
				runCatching { manager.disconnect() }
					.onSuccess { promise.resolve(null) }
					.onFailure { promise.reject("ERR_SUMUP_LOGOUT", it.message, it) }
			}
		}

		// Run the synchronous SumUp state reads on the main thread too (the SDK has
		// main-thread affinity); the scope is Dispatchers.Main.
		AsyncFunction("isLoggedIn") { promise: Promise ->
			scope.launch { promise.resolve(manager.isLoggedIn()) }
		}

		AsyncFunction("getStatus") { promise: Promise ->
			scope.launch { promise.resolve(manager.status()) }
		}

		AsyncFunction("checkTapToPayAvailability") { promise: Promise ->
			// Android's Tap to Pay has no separate availability/activation UI — it is
			// "available" and "activated" once init() succeeded during login().
			scope.launch {
				val ready = manager.status()[SumUpManager.KEY_TAP_TO_PAY] == true
				promise.resolve(mapOf("available" to ready, "activated" to ready))
			}
		}

		// amount is minor units (cents). Long, not Int: large amounts overflow a
		// 32-bit Int and crash during argument coercion.
		AsyncFunction("pay") { method: String, amount: Long, currency: String, transactionId: String, title: String, promise: Promise ->
			val activity = appContext.currentActivity
			if (activity == null) {
				promise.reject("ERR_SUMUP_NO_ACTIVITY", "No current activity to present the SumUp UI.", null)
				return@AsyncFunction
			}
			val paymentMethod = if (method == "tapToPay") {
				SumUpManager.PaymentMethod.TAP_TO_PAY
			} else {
				SumUpManager.PaymentMethod.BLUETOOTH_CARD_READER
			}
			val txId = transactionId.ifEmpty { UUID.randomUUID().toString() }
			val label = title.ifEmpty { txId }
			scope.launch {
				runCatching { manager.pay(activity, paymentMethod, amount, currency, txId, label) }
					.onSuccess { promise.resolve(it) }
					.onFailure { promise.reject("ERR_SUMUP_PAYMENT", it.message, it) }
			}
		}

		AsyncFunction("openCardReaderSettings") { promise: Promise ->
			val activity = appContext.currentActivity
			if (activity == null) {
				promise.reject("ERR_SUMUP_NO_ACTIVITY", "No current activity to present the SumUp UI.", null)
				return@AsyncFunction
			}
			scope.launch {
				runCatching { manager.openCardSettings(activity) }
					.onSuccess { promise.resolve(null) }
					.onFailure { promise.reject("ERR_SUMUP_CARD_SETTINGS", it.message, it) }
			}
		}
	}
}
