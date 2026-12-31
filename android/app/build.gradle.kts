import java.util.Properties

// Release signing: android/key.properties (written by CI from repository secrets).
// Without it, release builds fall back to the debug key.
val keyProps = Properties().apply {
    val f = rootProject.file("key.properties")
    if (f.exists()) f.inputStream().use { load(it) }
}

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.meetnote.meetnote"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.meetnote.app"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // Two editions. "full" is the APK published on GitHub (same id as before,
    // so it installs over existing copies). "play" is the Google Play build:
    // its own id and a server with a subscription instead of the
    // user's API keys (lib/services/account.dart), no dictionary, no GitHub update check (see lib/edition.dart)
    // and no REQUEST_IGNORE_BATTERY_OPTIMIZATIONS (src/play/AndroidManifest.xml).
    flavorDimensions += "edition"
    productFlavors {
        create("full") {
            dimension = "edition"
            manifestPlaceholders["appLabel"] = "MeetNote"
        }
        create("play") {
            dimension = "edition"
            applicationId = "com.gsslabs.meetnote"
            manifestPlaceholders["appLabel"] = "Meet Note"
        }
    }

    signingConfigs {
        if (keyProps.getProperty("storeFile") != null) {
            create("release") {
                storeFile = file(keyProps.getProperty("storeFile"))
                storePassword = keyProps.getProperty("storePassword")
                keyAlias = keyProps.getProperty("keyAlias")
                keyPassword = keyProps.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (keyProps.getProperty("storeFile") != null)
                signingConfigs.getByName("release")
            else
                signingConfigs.getByName("debug")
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
    // FileProvider, to attach the minutes to an email (same version as share_plus).
    implementation("androidx.core:core-ktx:1.16.0")
    // Live translation on the phone (Translate.kt). The models themselves,
    // about 30 MB a language, are downloaded when translation is turned on.
    implementation("com.google.mlkit:translate:17.0.3")
    // Tells which of the meeting's languages a line is in.
    implementation("com.google.mlkit:language-id:17.0.6")
    // Asks Google Play for a newer version (PlayUpdate.kt, commercial edition).
    implementation("com.google.android.play:app-update:2.1.0")
    // Google Play's word that the app is the real one (AppCheck.kt, commercial edition).
    implementation("com.google.android.play:integrity:1.7.0")
}
