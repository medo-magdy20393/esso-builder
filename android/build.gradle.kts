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
// The template form below — no plugins block, no buildscript block, no ext
// pins (app/build.gradle.kts declares its own namespace/SDK levels) —
// is the supported shape. Plugin versions (AGP 8.7.3, kotlin-android
// 2.1.0) live in settings.gradle.kts' top-level plugins block, exactly as
// the Flutter 3.32 template does — see the comment there for why they
// cannot live here (runs 47394233579, 47399223569).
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
