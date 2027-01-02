plugins {
    id("com.android.application")
    // Reads google-services.json, so that Firebase is ready when a notification arrives
    // with the app closed, before any Dart code runs.
    id("com.google.gms.google-services")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// The release key, from the environment: the file and its password are never in the
// repository. The password opens both the file and the key inside it (PKCS12).
val releaseKeystore = providers.environmentVariable("RUMBO_KEYSTORE").orNull
val releaseKeystorePassword = providers.environmentVariable("RUMBO_KEYSTORE_PASSWORD").orNull

// With only one of them, the build would be signed with the debug key without a warning.
require((releaseKeystore == null) == (releaseKeystorePassword == null)) {
    "Set both RUMBO_KEYSTORE and RUMBO_KEYSTORE_PASSWORD, or none of them"
}

android {
    namespace = "io.github.maarino02.rumbo"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "io.github.maarino02.rumbo"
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
        if (releaseKeystore != null) {
            create("release") {
                storeFile = file(releaseKeystore)
                storePassword = releaseKeystorePassword
                keyAlias = "rumbo"
                keyPassword = releaseKeystorePassword
            }
        }
    }

    buildTypes {
        release {
            // Without the release key (pull requests, `flutter run --release`), the debug
            // one. Such an APK cannot update an app installed from the releases.
            signingConfig =
                signingConfigs.findByName("release") ?: signingConfigs.getByName("debug")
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
