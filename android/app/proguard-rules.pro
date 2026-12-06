# Flutter wrapper & plugins
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.plugins.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.embedding.** { *; }
-dontwarn io.flutter.embedding.**

# Google Sign-In, Credential Manager & Drive API clients
-keep class com.google.android.gms.** { *; }
-keep class com.google.api.client.** { *; }
-keep class com.google.api.services.drive.** { *; }
-dontwarn com.google.android.gms.**

# SQLite / Drift native bindings
-keep class org.sqlite.** { *; }
-keep class eu.simonbinder.sqlite3_flutter_libs.** { *; }
-dontwarn org.sqlite.**

# Keep Kotlin metadata & Reflection-based JSON/Auth classes
-keepattributes *Annotation*,Signature,InnerClasses,EnclosingMethod
