pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
    // flutterSdkPath is needed by the includeBuild below. It used to be a
    // bare `String by settings` property, which only exists when gradlew is
    // called with -PflutterSdkPath (the CI test job does that) — but
    // `flutter build apk` never passes it, so the build job died at
    // settings.gradle.kts:7. Resolve it from every source the Flutter tool
    // provides, in order: -P flag, local.properties (written by the Flutter
    // tool before it invokes Gradle), FLUTTER_ROOT env (set by
    // flutter-action). This matches the standard Flutter template, which
    // reads flutter.sdk out of local.properties.
    val flutterSdkPath: String = run {
        val fromProperty = providers.gradleProperty("flutterSdkPath").orNull
        val fromLocalProperties = run {
            val props = java.util.Properties()
            val file = File(settingsDir, "local.properties")
            if (file.exists()) {
                file.inputStream().use { props.load(it) }
                props.getProperty("flutter.sdk")
            } else {
                null
            }
        }
        fromProperty ?: fromLocalProperties ?: System.getenv("FLUTTER_ROOT")
            ?: error("flutterSdkPath not set: pass -PflutterSdkPath or set flutter.sdk in local.properties")
    }
    val flutterGradlePluginVersion: String by settings
    plugins {
        id("dev.flutter.flutter-plugin-loader") version flutterGradlePluginVersion
        id("com.android.application") version "8.7.3" apply false
        id("org.jetbrains.kotlin.android") version "2.0.21" apply false
    }

    // Must live inside pluginManagement: flutterSdkPath is declared here,
    // and this included build provides dev.flutter.flutter-gradle-plugin.
    includeBuild("$flutterSdkPath/packages/flutter_tools/gradle")
}

// The flutter-plugin-loader must be APPLIED to settings (top-level plugins
// block), not just version-declared inside pluginManagement: it is what
// includes the Android plugin projects (shared_preferences_android,
// flutter_secure_storage_android, ...) from .flutter-plugins-dependencies.
// Without it the app never gets the io.flutter embedding on its compile
// classpath — the Flutter Gradle plugin only adds the embedding to the app
// when the plugin list is empty, and esso-builder has plugins — which is
// exactly the 63 "Unresolved reference 'io'" errors in compileDebugKotlin.
plugins {
    id("dev.flutter.flutter-plugin-loader") version "1.0.0"
}

rootProject.name = "esso_builder"
// The root project's build directory is set in the root build.gradle.kts
// (settings scripts have no `layout` on rootProject).

include(":app")