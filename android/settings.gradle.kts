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

rootProject.name = "esso_builder"
// The root project's build directory is set in the root build.gradle.kts
// (settings scripts have no `layout` on rootProject).

include(":app")