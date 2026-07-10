# ML Kit text recognition references optional language recognizers
# (Chinese/Devanagari/Japanese/Korean) that we don't bundle - the app only
# uses the default Latin recognizer. Tell R8 not to fail on those missing
# references instead of aborting the release build.
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**

# Keep ML Kit text-recognition classes: the recognizer + its bundled model
# pipeline are created reflectively, so R8 must not rename or strip them or
# processImage() throws at runtime in release builds only.
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.gms.internal.mlkit_** { *; }
-keep class com.google_mlkit_commons.** { *; }
-keep class com.google_mlkit_text_recognition.** { *; }
