# R8 rules for the release build (isMinifyEnabled = true). Anything reached by
# reflection, from the manifest, or from a name persisted somewhere else has
# to keep its name, or it breaks only in release.

-keepattributes Signature,*Annotation*,InnerClasses,EnclosingMethod

# flutter_local_notifications: pending notifications are stored as JSON with
# Gson and read back reflectively (after a reboot or the process dying), so
# its models and Gson's type tokens must keep their names, fields and generic
# signatures.
-keep class com.dexterous.flutterlocalnotifications.** { *; }
-keep class com.google.gson.reflect.TypeToken { *; }
-keep class * extends com.google.gson.reflect.TypeToken
-dontwarn sun.misc.**

# home_widget: the provider base class, the launch intent helper and the
# background receiver/worker (instantiated by name from the manifest and by
# WorkManager).
-keep class es.antonborri.home_widget.** { *; }
-keep class * extends es.antonborri.home_widget.HomeWidgetProvider { *; }

# The app's own components: the activity, every widget provider, and the SMS
# receiver and channel (declared in AndroidManifest.xml / bound by name).
-keep class in.stax.stax.MainActivity { *; }
-keep class in.stax.stax.*WidgetProvider { *; }
-keep class in.stax.stax.sms.** { *; }
