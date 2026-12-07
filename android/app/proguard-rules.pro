# Flutter & plugin keep rules for R8 release shrinking
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.plugins.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }

# Keep speech_to_text and wakelock_plus plugin classes
-keep class com.csdcorp.speech_to_text.** { *; }
-keep class dev.fluttercommunity.plus.wakelock.** { *; }

# Optional Play Core deferred-components classes referenced by Flutter embedding
-dontwarn com.google.android.play.core.**
