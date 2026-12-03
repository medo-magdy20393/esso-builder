pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
    val flutterSdkPath: String by settings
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