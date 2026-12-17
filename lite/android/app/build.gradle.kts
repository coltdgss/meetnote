plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.meetnote.lite"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // Its own app id, so it installs beside the full MeetNote.
        applicationId = "com.meetnote.lite"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // Checks on an emulator: the PDF layout for every script (androidTest).
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
        // The AdMob app id. Google's sample id shows test ads only; the real
        // one is given at build time with -PadmobAppId=ca-app-pub-...~...
        manifestPlaceholders["admobAppId"] =
            (project.findProperty("admobAppId") as String?) ?: "ca-app-pub-3940256099942544~3347511713"
    }

    buildTypes {
        release {
            // Test builds are signed with the debug key; a store key comes later.
            signingConfig = signingConfigs.getByName("debug")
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
    implementation("androidx.core:core-ktx:1.13.1")
    androidTestImplementation("androidx.test:runner:1.6.2")
    androidTestImplementation("androidx.test.ext:junit:1.2.1")
}

// integration_test (a dev dependency, debug builds only) brings old androidx.test
// versions; keep the debug app and its test APK on the same newer ones.
configurations.matching { it.name.startsWith("debug") }.configureEach {
    resolutionStrategy.force(
        "androidx.test:runner:1.6.2",
        "androidx.test:rules:1.6.1",
        "androidx.test:core:1.6.1",
        "androidx.test:monitor:1.7.2",
        "androidx.test.espresso:espresso-core:3.6.1",
    )
}
