# Flutter Wrapper Proguard Rules
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.**  { *; }
-keep class io.flutter.util.**  { *; }
-keep class io.flutter.view.**  { *; }
-keep class io.flutter.**  { *; }
-keep class io.flutter.plugins.**  { *; }

# SharedPreferences plugin (Pigeon generated APIs)
-keep class io.flutter.plugins.sharedpreferences.** { *; }
-keep class io.flutter.plugins.sharedpreferences.SharedPreferencesApiRegistrar { *; }
-keep class io.flutter.plugins.sharedpreferences.SharedPreferencesPlugin { *; }

# Local Auth Biometric plugin
-keep class io.flutter.plugins.localauth.** { *; }

# Firebase plugins
-keep class io.flutter.plugins.firebase.** { *; }
-keep class com.google.firebase.** { *; }

# Google Sign-In plugin
-keep class io.flutter.plugins.googlesignin.** { *; }
# Play Core split install warnings
-dontwarn com.google.android.play.core.**
