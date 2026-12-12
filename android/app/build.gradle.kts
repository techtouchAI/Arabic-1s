import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing is configured through android/key.properties, which is never
// committed (it is git-ignored and produced from repository secrets in CI).
//
// The keystore is the app's permanent identity: Android only installs a build
// over an existing one when both carry the same signing certificate, so the
// release workflow must always use this one key. The `requireReleaseSigning`
// property below makes such a build fail instead of silently using the debug
// key.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
val hasReleaseKeystore = keystorePropertiesFile.exists()
if (hasReleaseKeystore) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
}

val keystoreStoreFile: File? = if (hasReleaseKeystore) {
    file(keystoreProperties.getProperty("storeFile") ?: "")
} else {
    null
}
// A key.properties copied from an example and half filled in is the failure
// that actually happens: require every field, not just the file.
val requiredKeystoreKeys = listOf("storePassword", "keyPassword", "keyAlias", "storeFile")
val keystoreComplete = hasReleaseKeystore &&
    requiredKeystoreKeys.all { !keystoreProperties.getProperty(it).isNullOrBlank() }
val keystoreUsable = keystoreComplete && keystoreStoreFile?.exists() == true

// Set by the packaging workflows. Both forms are honoured so the guard cannot
// be skipped by how a build is launched: `-PrequireReleaseSigning=true` and the
// environment variable `ORG_GRADLE_PROJECT_requireReleaseSigning=true`.
// A local `flutter build apk` stays installable with the debug key for
// evaluation; a published package must never be built that way.
val requireReleaseSigningValue =
    (project.findProperty("requireReleaseSigning") as String?)
        ?: System.getenv("ORG_GRADLE_PROJECT_requireReleaseSigning")
val requireReleaseSigning = requireReleaseSigningValue
    ?.trim()
    ?.lowercase()
    ?.let { it == "true" || it == "1" || it == "yes" } ?: false

if (requireReleaseSigning && !keystoreUsable) {
    throw GradleException(
        "requireReleaseSigning=true but no usable android/key.properties + keystore " +
            "was found (all four fields are required: " +
            requiredKeystoreKeys.joinToString(", ") +
            "). Providing an unsigned/debug-signed release would break the " +
            "update path of every installed copy, so the build stops here."
    )
}

android {
    namespace = "com.techtouchai.bayan"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_11.toString()
    }

    defaultConfig {
        applicationId = "com.techtouchai.bayan"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (keystoreUsable) {
            create("release") {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storeFile = keystoreStoreFile
                storePassword = keystoreProperties.getProperty("storePassword")
            }
        }
    }

    buildTypes {
        release {
            // Without a usable keystore the only option is the debug key; the
            // warning above and `requireReleaseSigning` keep that local-only.
            if (keystoreUsable) {
                signingConfig = signingConfigs.getByName("release")
            } else {
                logger.lifecycle(
                    "WARNING: signing the release build with the debug key. " +
                        "This package cannot be installed over a published copy; " +
                        "set requireReleaseSigning=true to forbid it."
                )
                signingConfig = signingConfigs.getByName("debug")
            }
            isMinifyEnabled = false
            isShrinkResources = false
        }
    }

    packaging {
        resources {
            excludes += setOf("META-INF/AL2.0", "META-INF/LGPL2.1")
        }
    }
}

flutter {
    source = "../.."
}
