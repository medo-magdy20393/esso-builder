// Standard Flutter template root build file (Gradle 8 / AGP 8.7 era).
//
// History: this file used to carry a legacy buildscript { classpath(...) }
// block plus rootProject.ext SDK pins. The buildscript block put AGP and the
// Kotlin plugin on the build classpath while the same plugins are ALSO
// applied via the settings pluginManagement versions. Under AGP 8.7 that
// dual registration broke :app:assembleRelease with a bare
// `com/android/build/OutputFile` NoClassDefFoundError (run 47174266407):
// the app module got AGP classes from the included Flutter Gradle build's
// classloader while the root classpath shadowed parts of them.
// The template form below — plugins applied with `apply false`, no
// buildscript block, no ext pins (app/build.gradle.kts declares its own
// namespace/SDK levels) — is the supported shape.
allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory.dir("../../build").get()
subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}

// Plugin version declarations for the app module live here (apply false).
// app/build.gradle.kts applies `com.android.application` and
// `kotlin-android` by bare id with no version, so those versions must be
// declared in this build — the settings pluginManagement block alone does
// not satisfy them (run 47181462294: "Plugin [id: 'kotlin-android'] was
// not found ... plugin dependency must include a version number").
// Do NOT add dev.flutter.flutter-gradle-plugin here: it is not on the
// Plugin Portal (it ships inside the Flutter SDK's included build), so
// declaring it with apply false breaks settings evaluation with
// "Error resolving plugin [id: 'dev.flutter.flutter-gradle-plugin']"
// (run 47180794001). Its version is declared in settings.gradle.kts
// pluginManagement, where the app's `dev.flutter.flutter-gradle-plugin`
// application resolves it from the included build.
//
// kotlin-android is declared here WITHOUT a version: Flutter 3.32's
// flutter_tools Gradle plugin (now Kotlin-based, see the :gradle
// compileKotlin task) already brings org.jetbrains.kotlin.android onto
// the settings classloader with an unknown version, so requesting it with
// a version fails at this line with "The request for this plugin could
// not be satisfied because the plugin is already on the classpath with
// an unknown version" (run 47394233579, head 30bdd5b). A version-less
// declaration resolves from the classpath instead. AGP is NOT on that
// classloader, so it keeps its explicit version.
plugins {
    id("com.android.application") version "8.7.3" apply false
    id("org.jetbrains.kotlin.android") apply false
}
