# ML Kit text recognition references optional language recognizers
# (Chinese/Devanagari/Japanese/Korean) that we don't bundle - the app only
# uses the default Latin recognizer. Tell R8 not to fail on those missing
# references instead of aborting the release build.
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**
