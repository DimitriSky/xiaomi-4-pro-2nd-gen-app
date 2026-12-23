plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.dimitrisky.scooter_key"
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.dimitrisky.scooter_key"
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

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

// Explicit ABI splits already select their own architectures. For ordinary
// builds move Flutter's filters off defaultConfig, since Gradle merges them
// with each build type instead of replacing them.
if (!android.splits.abi.isEnable) {
    val flutterAbis = android.defaultConfig.ndk.abiFilters.toSet()
    android.defaultConfig.ndk.abiFilters.clear()
    android.buildTypes.configureEach {
        ndk.abiFilters.addAll(if (name == "release") setOf("arm64-v8a") else flutterAbis)
    }

    // Flutter assigns its AOT targets when it registers the variant tasks.
    afterEvaluate {
        tasks.withType<com.flutter.gradle.tasks.FlutterTask>().configureEach {
            if (buildMode == "release") targetPlatformValues = listOf("android-arm64")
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
