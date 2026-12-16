# SumUp Tap to Pay 1.1.7 dropped -dontshrink from its consumer rules, and the rules it
# still ships miss the obfuscated classes its TapToPayService (:tap_to_pay_process)
# creates by reflection. A minified app build then strips their constructors, the service
# dies with NoSuchMethodException on start, and TapToPay.init() never returns.
-keep class com.sumup.taptopay.** { *; }
