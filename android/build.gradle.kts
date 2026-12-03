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

// CI retry trigger: run 47177636815 failed only on a transient Maven
// Central 429 while resolving :gradle:compileGroovy dependencies — no code
// change was needed, this comment re-triggers the pipeline.
plugins {
    id("com.android.application") version "8.7.3" apply false
    id("org.jetbrains.kotlin.android") version "2.0.21" apply false
    id("dev.flutter.flutter-gradle-plugin") version "1.0.0" apply false
}
