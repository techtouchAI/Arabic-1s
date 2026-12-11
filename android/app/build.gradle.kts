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
val keystoreUsable = hasReleaseKeystore && keystoreStoreFile?.exists() == true

// Set by the packaging workflows (`-PrequireReleaseSigning=true`). A local
// `flutter build apk` stays installable with the debug key for evaluation;
// a published package must never be built that way.
val requireReleaseSigning =
    (project.findProperty("requireReleaseSigning") as String?)?.toBoolean() ?: false

if (requireReleaseSigning && !keystoreUsable) {
    throw GradleException(
        "requireReleaseSigning=true but no usable android/key.properties + keystore " +
            "was found. Providing an unsigned/debug-signed release would break the " +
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
            signingConfig = if (keystoreUsable) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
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
