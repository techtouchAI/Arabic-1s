// Gradle init script for CI runners (installed into ~/.gradle/init.d/ by the
// workflows; see https://docs.gradle.org/current/userguide/init_scripts.html).
//
// Flutter's Gradle tooling is an included build
// (`$FLUTTER_ROOT/packages/flutter_tools/gradle`) whose settings declare no
// `pluginManagement` repositories, so Gradle resolves its plugins — `kotlin-dsl`
// and the Kotlin Gradle plugin with all their transitive artifacts — through the
// Gradle Plugin Portal alone. The portal only proxies Maven Central for those
// artifacts, and an intermittent portal failure then breaks
// `flutter build apk` while resolving `dev.flutter.flutter-plugin-loader`.
//
// Init scripts run for every build of the composite, including included
// builds, before their settings script is evaluated. Declaring the canonical
// hosts here lets every build fetch plugins straight from Google's Maven
// repository and Maven Central, and keeps the portal as the final source for
// plugins published only there (such as `org.gradle.kotlin.kotlin-dsl`).
// Repositories that a settings script declares itself are appended after these.
beforeSettings {
    pluginManagement {
        repositories {
            google {
                content {
                    includeGroupByRegex("com\\.android(\\..*)?")
                    includeGroupByRegex("com\\.google(\\..*)?")
                    includeGroupByRegex("androidx(\\..*)?")
                }
            }
            mavenCentral()
            gradlePluginPortal()
        }
    }
}
