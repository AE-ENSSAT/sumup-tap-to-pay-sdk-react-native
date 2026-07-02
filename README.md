# sumup-tap-to-pay-sdk-react-native

A React Native (Expo) module that wraps the SumUp SDKs behind **one identical JS
API** for both platforms, covering **Tap to Pay** and the **Bluetooth card
reader**:

| | iOS | Android |
|---|---|---|
| SumUp dependency | `SumUpSDK` 7.1 (one xcframework) | `utopia-sdk` 1.1.2 + `merchant-sdk` 7.1.0 |
| Tap to Pay | `SumUpSDK` | `com.sumup.tap-to-pay:utopia-sdk` |
| Bluetooth reader | `SumUpSDK` | `com.sumup:merchant-sdk` |

Everything lives in this one repo — the TypeScript API (`src/`), the native iOS
facade + bridge (`ios/`), the native Android facade + bridge (`android/`), and
the Expo config plugin (`plugin/`).

```
sumup-tap-to-pay-sdk-react-native/
├── index.ts · src/                       ← unified TS API (SumUp)
├── expo-module.config.json
├── ios/
│   ├── SumUpTapToPay.podspec             ← depends on pod 'SumUpSDK'
│   ├── SumUpTapToPayModule.swift         ← Expo bridge
│   └── SumUpManager.swift                ← native facade (import SumUpSDK)
├── android/
│   ├── build.gradle
│   └── src/main/
│       ├── AndroidManifest.xml           ← SumUp permissions
│       └── java/
│           ├── expo/modules/sumuptaptopay/SumUpTapToPayModule.kt   ← Expo bridge
│           └── bzh/aee/sumup/SumUpManager.kt                       ← native facade
├── plugin/withSumUp.js · app.plugin.js   ← maven repos, desugaring, manifest, Koin pin, JVM/lint
└── package.json
```

## JS API (identical on both platforms)

```ts
import { SumUp } from 'sumup-tap-to-pay-sdk-react-native';

await SumUp.login(accessToken, affiliateKey);          // { tapToPay, bluetoothCardReader }
await SumUp.checkTapToPayAvailability();               // { available, activated }
const r = await SumUp.pay({ method: 'tapToPay', amount: 150, currency: 'EUR' }); // 150 = €1.50
if (r.success) console.log(r.sumupTransactionId);
await SumUp.openCardReaderSettings();
await SumUp.getStatus();                                // { tapToPay, bluetoothCardReader }
await SumUp.logout();
```

`amount` is **integer minor units** (cents). `method` is `'tapToPay'` or `'bluetoothCardReader'`.

## Install (as an Expo local module via git submodule)

```bash
git submodule add https://github.com/AE-ENSSAT/sumup-tap-to-pay-sdk-react-native.git \
  modules/sumup-tap-to-pay-sdk-react-native
```

Then reference the config plugin in `app.config.js`:

```js
plugins: [
  // …
  './modules/sumup-tap-to-pay-sdk-react-native/plugin/withSumUp',
]
```

Expo autolinks the module (it has `expo-module.config.json`). Run on a real device:
`npx expo run:ios --device` / `npx expo run:android --device`.

## Requirements & constraints

- **iOS 16+**, entitlement `com.apple.developer.proximity-reader.payment.acceptance`
  (Tap to Pay), `NSBluetoothAlwaysUsageDescription` + `NSLocationWhenInUseUsageDescription`.
  Real device only (the SumUp xcframework has no arm64 simulator slice).
- **Android** `minSdk 30`, Java 17 + desugaring. Maven repos: `maven.sumup.com/releases`
  (public) + `tap-to-pay-sdk.fleet.live.sumup.net` (private — credentials from
  `integration@sumup.com`, via `SUMUP_MAVEN_USER` / `SUMUP_MAVEN_PASSWORD`). The config
  plugin wires the repos, core-library desugaring, the manifest theme override, and a
  Koin `3.5.3` pin.
- **Tap to Pay needs a release build on a real device** (both SDKs do device
  attestation and refuse to run in debug / with Developer Options enabled). The
  Bluetooth card reader works in debug.
