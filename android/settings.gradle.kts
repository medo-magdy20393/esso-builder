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
//
// AGP and kotlin-android versions are ALSO declared here (apply false),
// exactly as the Flutter 3.32 template does
// (packages/flutter_tools/lib/src/android/gradle_utils.dart:
// templateKotlinGradlePluginVersion = '2.1.0', AGP 8.7.3). They MUST live
// here, not in the root build.gradle.kts and not in the pluginManagement
// plugins block:
//  - Declaring them versioned in android/build.gradle.kts fails with
//    "Error resolving plugin [id: 'org.jetbrains.kotlin.android',
//    version: '2.0.21'] ... the plugin is already on the classpath with
//    an unknown version" (run 47394233579): by the time a project build
//    script is evaluated, the flutter_tools included build has already
//    put its bundled kotlin-gradle-plugin 1.8.0 on the settings
//    classloader (flutter_tools/gradle build.gradle.kts:
//    implementation("org.jetbrains.kotlin:kotlin-gradle-plugin:1.8.0")).
//  - Declaring kotlin-android version-LESS in android/build.gradle.kts
//    (head fd72c54) resolves to that classpath copy — KGP 1.8.0 — which
//    is incompatible with AGP 8.7.3: applying it in the app module fails
//    with "Could not create an instance of type
//    KotlinAndroidTarget ... Could not generate a decorated class ...
//    com/android/build/gradle/api/BaseVariant" (run 47399223569).
//  - The settings top-level plugins block is resolved BEFORE the
//    flutter-plugin-loader application lands KGP 1.8.0 on the classpath,
//    so the versioned 2.1.0 request succeeds, and the app module's bare-id
//    `kotlin-android` application then resolves to 2.1.0.
//  - A plugins block inside pluginManagement alone does NOT satisfy the
//    app module's bare-id applications (run 47181462294: "Plugin [id:
//    'kotlin-android'] was not found ... plugin dependency must include
//    a version number").
// Do NOT add dev.flutter.flutter-gradle-plugin here: it is not on the
// Plugin Portal (it ships inside the Flutter SDK's included build), so
// declaring it with apply false breaks settings evaluation with
// "Error resolving plugin [id: 'dev.flutter.flutter-gradle-plugin']"
// (run 47180794001). The app's `dev.flutter.flutter-gradle-plugin`
// application resolves it from the included build.
plugins {
    id("dev.flutter.flutter-plugin-loader") version "1.0.0"
    id("com.android.application") version "8.7.3" apply false
    id("org.jetbrains.kotlin.android") version "2.1.0" apply false
}

rootProject.name = "esso_builder"
// The root project's build directory is set in the root build.gradle.kts
// (settings scripts have no `layout` on rootProject).

include(":app")