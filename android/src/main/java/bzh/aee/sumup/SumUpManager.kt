package bzh.aee.sumup

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.util.Log
import androidx.core.os.BundleCompat
import com.sumup.checkout.core.models.TransactionInfo
import com.sumup.merchant.reader.api.SumUpAPI
import com.sumup.merchant.reader.api.SumUpLogin
import com.sumup.merchant.reader.api.SumUpPayment
import com.sumup.reader.sdk.api.SumUpState
import com.sumup.taptopay.TapToPay
import com.sumup.taptopay.TapToPayApiProvider
import com.sumup.taptopay.auth.AuthTokenProvider
import com.sumup.taptopay.payment.domain.model.api.AffiliateModel
import com.sumup.taptopay.payment.domain.model.api.CheckoutData
import com.sumup.taptopay.payment.domain.model.api.CustomItem
import com.sumup.taptopay.payment.domain.model.api.PaymentEvent
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.first
import java.math.BigDecimal

/**
 * Single facade over the two SumUp Android SDKs, exposing both payment methods
 * behind one API — the Android twin of the iOS `SumUpManager`:
 *  - Tap to Pay  → `com.sumup.tap-to-pay:utopia-sdk` (suspend / Flow API, headless)
 *  - Card reader → `com.sumup:merchant-sdk`          (Bluetooth, Activity-result API)
 *
 * The logic mirrors the working `AEEVente` test app. It is decoupled from any
 * specific Activity / `Application`: the Expo module calls [initState] from its
 * `OnCreate`, passes the host `Activity` into each call, and forwards the host's
 * `OnActivityResult` to [handleActivityResult]. Bluetooth runtime permissions are
 * requested from the JS layer (`PermissionsAndroid`), as in the reference app.
 */
class SumUpManager {

    enum class PaymentMethod { TAP_TO_PAY, BLUETOOTH_CARD_READER }

    private enum class TransactionState { SUCCESS, FAILED }

    private var tapToPay: TapToPay? = null
    private var tapToPayInitialized = false

    // Kept from login() so the card-reader login can run lazily, on first use.
    private var accessToken: String = ""
    private var affiliateKey: String = ""

    // Bridges between the merchant SDK's Activity results and our suspend functions.
    private var loginDeferred: CompletableDeferred<Boolean>? = null
    private var paymentDeferred: CompletableDeferred<Map<String, Any?>>? = null
    private var pendingForeignTxId: String? = null

    /**
     * Initialise the merchant (card-reader) SDK and resolve the Tap to Pay provider.
     * Call once with the application context — e.g. from the Expo module's `OnCreate`.
     */
    fun initState(appContext: Context) {
        SumUpState.init(appContext)
        if (tapToPay == null) {
            tapToPay = TapToPayApiProvider.provide(appContext.applicationContext)
        }
    }

    /**
     * Logs in BOTH payment methods so both are ready when this returns — the Android
     * equivalent of iOS's single `login(withToken:)`. Unlike iOS (one SDK, one call),
     * Android has two independent SDKs, so the two logins are run CONCURRENTLY here and
     * the total time is ~max(the two) rather than the sum:
     *  - Tap to Pay's `init()` is headless.
     *  - The merchant (card-reader) SDK has no headless first-login, so its login activity
     *    is opened eagerly — made invisible by the transparent-theme override (withSumUp.js),
     *    so it is silent. An existing merchant session is just refreshed instead.
     * [activity] is needed to open the login screen for a first-time merchant login; if it
     * is null the merchant login is deferred to the first card-reader action
     * ([ensureMerchantLoggedIn]) and only Tap to Pay logs in now.
     * @return map with [KEY_TAP_TO_PAY] and [KEY_BLUETOOTH_CARD_READER] booleans.
     */
    suspend fun login(
        activity: Activity?,
        accessToken: String,
        affiliateKey: String,
    ): Map<String, Boolean> = coroutineScope {
        this@SumUpManager.accessToken = accessToken
        this@SumUpManager.affiliateKey = affiliateKey

        val tapToPayJob = async {
            val result = tapToPay?.init(object : AuthTokenProvider {
                override fun getAccessToken(): String = accessToken
            })
            result?.exceptionOrNull()?.let { Log.w(TAG, "Tap to Pay init failed", it) }
            Log.i(TAG, "Tap to Pay init: ${result?.isSuccess ?: "no provider"}")
            result?.isSuccess ?: false
        }
        val merchantJob = async {
            // Refresh an existing session, otherwise log in eagerly so both methods are
            // ready after login() (the merchant login UI is hidden by the theme override).
            if (SumUpAPI.isLoggedIn()) {
                runCatching { SumUpAPI.updateAccessToken(accessToken) }
            } else if (activity != null) {
                runCatching { ensureMerchantLoggedIn(activity) }
            }
        }

        tapToPayInitialized = tapToPayJob.await()
        merchantJob.await()
        Log.i(TAG, "login done: tapToPay=$tapToPayInitialized, cardReader=${SumUpAPI.isLoggedIn()}")

        status()
    }

    fun status(): Map<String, Boolean> = mapOf(
        KEY_TAP_TO_PAY to tapToPayInitialized,
        KEY_BLUETOOTH_CARD_READER to SumUpAPI.isLoggedIn(),
    )

    fun isLoggedIn(): Boolean = tapToPayInitialized || SumUpAPI.isLoggedIn()

    /**
     * Charges [amountCents] (minor units of [currency], e.g. 150 == 1.50) with [method].
     * [transactionId] is the foreign transaction id and the dashboard label.
     *
     * Throws [IllegalStateException] ([NOT_LOGGED_IN_MESSAGE]) if the requested method
     * has no active session — never auto-connects at payment time, matching iOS. Once
     * logged in, always returns a result map (declines/cancels included) and never
     * throws on a payment outcome.
     * @return map with [KEY_SUCCESS], [KEY_STATE], [KEY_SUMUP_TRANSACTION_ID], [KEY_TRANSACTION_ID].
     */
    suspend fun pay(
        activity: Activity,
        method: PaymentMethod,
        amountCents: Long,
        currency: String,
        transactionId: String,
        title: String,
    ): Map<String, Any?> {
        val ready = when (method) {
            PaymentMethod.TAP_TO_PAY -> tapToPayInitialized
            PaymentMethod.BLUETOOTH_CARD_READER -> SumUpAPI.isLoggedIn()
        }
        Log.i(TAG, "pay($method): ready=$ready")
        if (!ready) {
            throw IllegalStateException(NOT_LOGGED_IN_MESSAGE)
        }
        return when (method) {
            PaymentMethod.TAP_TO_PAY -> payWithTapToPay(amountCents, transactionId, title)
            PaymentMethod.BLUETOOTH_CARD_READER ->
                payWithCardReader(activity, amountCents, currency, transactionId, title)
        }
    }

    /** Logs out / disconnects BOTH SDKs. */
    suspend fun disconnect() {
        tapToPay?.tearDown()
        tapToPayInitialized = false
        runCatching { SumUpAPI.logout() }
    }

    /** Opens the SumUp card-reader settings page (pairing / management). */
    suspend fun openCardSettings(activity: Activity) {
        if (!ensureMerchantLoggedIn(activity)) return
        SumUpAPI.openCardReaderPage(activity, REQUEST_CODE_CARD_READER_PAGE)
    }

    /** Forward the host Activity's `onActivityResult` here (via Expo `OnActivityResult`). */
    fun handleActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        when (requestCode) {
            REQUEST_CODE_LOGIN -> {
                loginDeferred?.complete(SumUpAPI.isLoggedIn())
                loginDeferred = null
            }

            REQUEST_CODE_PAYMENT -> {
                paymentDeferred?.complete(parseCardReaderResult(data?.extras))
                paymentDeferred = null
            }

            REQUEST_CODE_CARD_READER_PAGE -> Unit
        }
    }

    // --- Tap to Pay ----------------------------------------------------------

    private suspend fun payWithTapToPay(
        amountCents: Long,
        transactionId: String,
        title: String,
    ): Map<String, Any?> {
        val ttp = tapToPay
        if (ttp == null || !tapToPayInitialized) {
            return result(TransactionState.FAILED, null, transactionId)
        }
        return try {
            // Wait for whichever terminal event comes first. It must cover EVERY one of them:
            // matching only Done/Failed left a cancelled or unknown-result payment suspended
            // here forever — the JS promise never settled, so the UI spun forever with no
            // error. A flow that completes without any of them raises NoSuchElementException,
            // which the catch below turns into a failure.
            val terminal = ttp.startPayment(
                CheckoutData(
                    totalAmount = amountCents,
                    clientUniqueTransactionId = transactionId,
                    tipsAmount = null,
                    vatAmount = null,
                    // One line item names the transaction in the dashboard (CheckoutData
                    // itself has no title). Amount is in minor units, matching totalAmount.
                    customItems = listOf(
                        CustomItem(
                            /* quantity = */ 1,
                            /* vatId = */ 0L,
                            /* amount = */ amountCents.toString(),
                            /* title = */ title,
                        )
                    ),
                    products = null,
                    priceItems = null,
                    processCardAs = null,
                    // Required since Tap to Pay 1.1.7: attributes the sale to this integration.
                    affiliateData = AffiliateModel(key = affiliateKey),
                ),
                /* skipSuccessScreen = */ true,
            ).first {
                Log.i(TAG, "Tap to Pay event: ${it::class.simpleName}")
                it is PaymentEvent.TransactionDone ||
                    it is PaymentEvent.TransactionFailed ||
                    it is PaymentEvent.TransactionCanceled ||
                    it is PaymentEvent.TransactionResultUnknown ||
                    it is PaymentEvent.PaymentFlowClosedSuccessfully
            }

            // Only a Done is a sale: a cancel, an error and an unknown result are all
            // `failed`, as the shared TransactionState contract specifies.
            if (terminal is PaymentEvent.TransactionDone) {
                result(TransactionState.SUCCESS, terminal.paymentOutput.txCode, transactionId)
            } else {
                result(TransactionState.FAILED, null, transactionId)
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            Log.w(TAG, "Tap to Pay payment failed", e)
            result(TransactionState.FAILED, null, transactionId)
        }
    }

    // --- Card reader (Bluetooth) ---------------------------------------------

    private suspend fun ensureMerchantLoggedIn(activity: Activity): Boolean {
        if (SumUpAPI.isLoggedIn()) return true
        val deferred = CompletableDeferred<Boolean>()
        loginDeferred = deferred
        val login = SumUpLogin.builder(affiliateKey).accessToken(accessToken).build()
        Log.i(TAG, "card reader: opening login activity")
        SumUpAPI.openLoginActivity(activity, login, REQUEST_CODE_LOGIN)
        return deferred.await().also { Log.i(TAG, "card reader login result: $it") }
    }

    private suspend fun payWithCardReader(
        activity: Activity,
        amountCents: Long,
        currency: String,
        transactionId: String,
        title: String,
    ): Map<String, Any?> {
        // Login is guaranteed by pay()'s guard — never auto-open the login screen here.
        val deferred = CompletableDeferred<Map<String, Any?>>()
        paymentDeferred = deferred
        pendingForeignTxId = transactionId

        val payment = SumUpPayment.builder()
            .total(BigDecimal.valueOf(amountCents, 2)) // minor units → e.g. 100 -> 1.00
            .currency(currencyOf(currency))
            .title(title)
            .foreignTransactionId(transactionId)
            .skipSuccessScreen()
            .build()
        SumUpAPI.checkout(activity, payment, REQUEST_CODE_PAYMENT)
        return deferred.await()
    }

    private fun parseCardReaderResult(extras: Bundle?): Map<String, Any?> {
        val sentForeignId = pendingForeignTxId.orEmpty()
        pendingForeignTxId = null
        if (extras == null) return result(TransactionState.FAILED, null, sentForeignId)

        val code = extras.getInt(SumUpAPI.Response.RESULT_CODE)
        val info = BundleCompat.getParcelable(
            extras, SumUpAPI.Response.TX_INFO, TransactionInfo::class.java
        )
        val sumupTxId = info?.transactionCode ?: extras.getString(SumUpAPI.Response.TX_CODE)
        val foreignId = info?.foreignTransactionId ?: sentForeignId
        val state = if (code == SumUpAPI.Response.ResultCode.SUCCESSFUL) {
            TransactionState.SUCCESS
        } else {
            TransactionState.FAILED
        }
        return result(state, sumupTxId, foreignId)
    }

    // --- Helpers -------------------------------------------------------------

    private fun currencyOf(code: String): SumUpPayment.Currency =
        runCatching { SumUpPayment.Currency.valueOf(code.trim().uppercase()) }
            .getOrDefault(SumUpPayment.Currency.EUR)

    private fun result(
        state: TransactionState,
        sumupTransactionId: String?,
        transactionId: String,
    ): Map<String, Any?> = mapOf(
        KEY_SUCCESS to (state == TransactionState.SUCCESS),
        KEY_STATE to if (state == TransactionState.SUCCESS) "success" else "failed",
        KEY_SUMUP_TRANSACTION_ID to sumupTransactionId,
        KEY_TRANSACTION_ID to transactionId,
    )

    companion object {
        // login()/status() result keys
        const val KEY_TAP_TO_PAY = "tapToPay"
        const val KEY_BLUETOOTH_CARD_READER = "bluetoothCardReader"

        // pay() result keys
        const val KEY_SUCCESS = "success"
        const val KEY_STATE = "state"
        const val KEY_SUMUP_TRANSACTION_ID = "sumupTransactionId"
        const val KEY_TRANSACTION_ID = "transactionId"

        // Thrown by pay() when the chosen method has no session — kept identical to the
        // iOS SumUpError.notLoggedIn message, so JS shows the same text on both platforms.
        private const val NOT_LOGGED_IN_MESSAGE = "Log in first!"
        private const val TAG = "SumUpTapToPay"

        private const val REQUEST_CODE_LOGIN = 101
        private const val REQUEST_CODE_PAYMENT = 102
        private const val REQUEST_CODE_CARD_READER_PAGE = 103
    }
}
