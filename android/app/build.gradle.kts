import java.util.Base64
import java.util.Properties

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

// Google Play upload key: android/key.properties (never committed, ignored by
// git) with storeFile, storePassword, keyAlias, keyPassword. storeFile is an
// absolute path, or relative to android/. See docs/play/RELEASING.md.
val keyPropertiesFile: File = rootProject.file("key.properties")
val hasUploadKey: Boolean = keyPropertiesFile.isFile
val keyProperties = Properties().apply {
    if (hasUploadKey) keyPropertiesFile.inputStream().use { load(it) }
}

// Release builds only: stop with a plain message instead of an AGP signing error.
fun checkUploadKey() {
    for (name in listOf("storeFile", "storePassword", "keyAlias", "keyPassword")) {
        if (keyProperties.getProperty(name).isNullOrBlank()) {
            throw GradleException("android/key.properties has no '$name'.")
        }
    }
    val keystore = rootProject.file(keyProperties.getProperty("storeFile").trim())
    if (!keystore.isFile) {
        throw GradleException("android/key.properties: storeFile not found at $keystore")
    }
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

    signingConfigs {
        if (hasUploadKey) {
            create("upload") {
                // Checked by checkUploadKey() before a release build runs.
                keyProperties.getProperty("storeFile")?.trim()?.let { storeFile = rootProject.file(it) }
                storePassword = keyProperties.getProperty("storePassword")
                keyAlias = keyProperties.getProperty("keyAlias")
                keyPassword = keyProperties.getProperty("keyPassword")
            }
        }
    }

    // The SMS classes (receiver, inbox reader, queue, channel) are compiled
    // only with the define. A default build gets src/nosms, whose one class
    // is an empty stand-in, so nothing of SMS capture is in its dex.
    sourceSets {
        getByName("main").kotlin.srcDir(if (smsCapture) "src/sms/kotlin" else "src/nosms/kotlin")
        if (smsCapture) {
            getByName("debug").kotlin.srcDir("src/smsDebug/kotlin")
            getByName("test").kotlin.srcDir("src/smsTest/kotlin")
        }
    }

    buildTypes {
        // :sms_capture has debug and release; Flutter's profile uses release.
        configureEach {
            if (name == "profile") matchingFallbacks += listOf("release")
        }
        release {
            // The upload key when android/key.properties exists. Without it
            // the debug key, so `flutter run --release` still works locally;
            // Play rejects such a build (see the warning below).
            signingConfig = signingConfigs.getByName(if (hasUploadKey) "upload" else "debug")
            isMinifyEnabled = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
            // Keeps the SMS receiver and channel; only when they are compiled in.
            if (smsCapture) proguardFiles("proguard-sms.pro")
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

// Loud, because a release signed with the debug key is easy to ship by mistake.
// error level: Flutter runs Gradle with -q, which hides warnings.
gradle.taskGraph.whenReady {
    val releaseBuild =
        allTasks.any {
            it.project == project && it.name.matches(Regex("(assemble|bundle|package)Release"))
        }
    if (releaseBuild && hasUploadKey) checkUploadKey()
    if (releaseBuild && !hasUploadKey) {
        logger.error(
            """
            ============================================================
            WARNING: release build signed with the DEBUG key.
            android/key.properties was not found, so no upload key was used.
            Play rejects this build. Fine for local testing only.
            Create the key and key.properties: docs/play/RELEASING.md
            ============================================================
            """.trimIndent(),
        )
    }
}
