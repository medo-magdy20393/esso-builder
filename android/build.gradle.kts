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

// No plugins{} block in the root build file: the root project applies no
// plugins itself. Declaring dev.flutter.flutter-gradle-plugin here with
// `apply false` breaks settings evaluation — that plugin is not on the
// Plugin Portal (it ships inside the Flutter SDK's included build), so the
// build fails with "Error resolving plugin [id:
// 'dev.flutter.flutter-gradle-plugin']" (run 47180794001). Plugin versions
// for the app module are declared in settings.gradle.kts pluginManagement;
// the app applies them by id.
