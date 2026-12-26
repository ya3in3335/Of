import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing: create android/key.properties (never committed), see docs/SETUP.md.
val keystoreProperties = Properties().apply {
    val file = rootProject.file("key.properties")
    if (file.exists()) file.inputStream().use { load(it) }
}

// Shared development key, committed on purpose. Native Google sign-in is tied
// to the signing certificate's SHA-1, and a key generated fresh on each CI
// machine would change that fingerprint every build and break sign-in. This
// key only identifies development builds; a real release key goes in
// android/key.properties and takes precedence over it.
val devKeystore = rootProject.file("keys/outifor-dev.jks")

android {
    namespace = "dz.outifor.outifor"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    // Android lint crashes inside google_sign_in_android's Javadoc parser on
    // this AGP (NoSuchMethodError in JavaDocParser), which fails the release
    // build for a comment in someone else's library. Dart code is still
    // checked: `flutter analyze` runs on every build.
    lint {
        checkReleaseBuilds = false
        abortOnError = false
    }

    defaultConfig {
        applicationId = "dz.outifor.outifor"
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
        if (keystoreProperties.isNotEmpty()) {
            create("release") {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
        if (devKeystore.exists()) {
            create("dev") {
                keyAlias = "outifor"
                keyPassword = "outifor"
                storeFile = devKeystore
                storePassword = "outifor"
            }
        }
    }

    buildTypes {
        release {
            // Without key.properties the release APK is signed with the debug
            // key: fine for testing, NOT for distribution.
            signingConfig = when {
                keystoreProperties.isNotEmpty() -> signingConfigs.getByName("release")
                devKeystore.exists() -> signingConfigs.getByName("dev")
                else -> signingConfigs.getByName("debug")
            }
            isMinifyEnabled = true
            isShrinkResources = true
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
