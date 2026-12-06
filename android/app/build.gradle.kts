import java.util.Base64

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// The one SMS switch, shared with Dart (lib/utils/sms_capture_switch.dart):
//   flutter build ... --dart-define=STAX_SMS_CAPTURE=true
// Off by default. Flutter hands every --dart-define to Gradle as the
// "dart-defines" property, each one base64 encoded, comma separated.
val smsCapture: Boolean =
    (project.findProperty("dart-defines") as String?)
        .orEmpty()
        .split(",")
        .filter { it.isNotBlank() }
        .any { define ->
            runCatching { String(Base64.getDecoder().decode(define)) }
                .getOrNull() == "STAX_SMS_CAPTURE=true"
        }

android {
    namespace = "in.stax.stax"
    // receive_sharing_intent compiles against SDK 37; compileSdk is
    // backward-compatible so this doesn't raise minSdk/targetSdk below.
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // flutter_local_notifications needs core library desugaring for its
        // scheduled-notification date/time APIs.
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // The Play Store id, permanent once the first bundle is uploaded.
        // Deliberately different from `namespace` above: the Kotlin classes,
        // R and the manifest's relative names (.MainActivity) stay under
        // in.stax.stax. Things that must follow this id: shortcuts.xml's
        // targetPackage (test/android_app_id_test.dart checks it), and
        // home_widget, which is given full class names (see
        // home_widget_service_io.dart) because it would otherwise build
        // "<applicationId>.<ClassName>".
        applicationId = "com.markfoundry.stax"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        // :sms_capture has debug and release; Flutter's profile uses release.
        configureEach {
            if (name == "profile") matchingFallbacks += listOf("release")
        }
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
            isMinifyEnabled = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    testImplementation("junit:junit:4.13.2")

    // SMS permissions and receiver (manifest only). Not part of a default build.
    if (smsCapture) {
        // error level: Flutter runs Gradle with -q, which hides warnings.
        logger.error(
            "STAX_SMS_CAPTURE=true: this build declares RECEIVE_SMS and READ_SMS. " +
                "Do not upload it to Play without the SMS permission declaration.",
        )
        implementation(project(":sms_capture"))
    }
}
