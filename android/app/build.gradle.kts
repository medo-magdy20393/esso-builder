plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.eslam.ghbuilder"
    compileSdk = 35
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = "17"
    }

    defaultConfig {
        applicationId = "com.eslam.ghbuilder"
        minSdk = 26
        targetSdk = 35
        // CI injects VERSION_CODE / VERSION_NAME (build-android-release.yml);
        // local builds fall back to the Flutter defaults.
        versionCode = System.getenv("VERSION_CODE")?.toIntOrNull() ?: flutter.versionCode
        versionName = System.getenv("VERSION_NAME") ?: flutter.versionName
    }

    buildTypes {
        release {
            // NO Gradle signing config: release signing happens only in the
            // CI sign job with apksigner (trusted chain, T13). A local release
            // build is therefore unsigned by design.
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    testImplementation("junit:junit:4.13.2")
}