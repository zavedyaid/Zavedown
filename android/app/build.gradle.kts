plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing is read from env vars so CI can inject a stable keystore
// (KEYSTORE_BASE64 -> a decoded .jks). Without it the release falls back to the
// debug key, which changes per machine and would break self-update for ever.
val ksPath: String? = System.getenv("ZAVEDOWN_KEYSTORE")
val ksStorePass: String? = System.getenv("ZAVEDOWN_KEYSTORE_PASSWORD")
val ksAlias: String? = System.getenv("ZAVEDOWN_KEY_ALIAS")
val ksKeyPass: String? = System.getenv("ZAVEDOWN_KEY_PASSWORD")
val hasReleaseKey = ksPath != null && file(ksPath).exists()

android {
    namespace = "id.zavedya.zavedown"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "id.zavedya.zavedown"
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

    signingConfigs {
        if (hasReleaseKey) {
            create("release") {
                storeFile = file(ksPath!!)
                storePassword = ksStorePass
                keyAlias = ksAlias ?: "zavedown"
                keyPassword = ksKeyPass
            }
        }
    }

    buildTypes {
        release {
            // Real keystore when provided (CI / local release build), otherwise
            // the debug key so `flutter run --release` still works.
            signingConfig = if (hasReleaseKey) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    // Segmentasi orang di foto: dipakai poster lagu supaya kartu bisa ditaruh
    // DI BELAKANG karakter. Model ikut di APK (jalan tanpa internet).
    implementation("com.google.mlkit:segmentation-selfie:16.0.0-beta5")
}

flutter {
    source = "../.."
}
