import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Firebase is switched on only when you put google-services.json in android/app/
// (Firebase Console -> Project settings -> Your apps -> Android). Without the file
// the app builds and runs normally, just without push / analytics / crash reports.
if (file("google-services.json").exists()) {
    apply(plugin = "com.google.gms.google-services")
    apply(plugin = "com.google.firebase.crashlytics")
}

// AGP 9: configure through ApplicationExtension (the old `android { }` accessor is deprecated)
configure<com.android.build.api.dsl.ApplicationExtension> {
    namespace = "com.brainpal.app.brainpal"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.brainpal.app.brainpal"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        getByName("release") {
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

// Kotlin 2.x: compilerOptions replaces kotlinOptions
kotlin {
    compilerOptions {
        jvmTarget.set(JvmTarget.JVM_17)
    }
}

flutter {
    source = "../.."
}

dependencies {
    // FileProvider (share cards), ContextCompat
    implementation("androidx.core:core-ktx:1.13.1")
    // Google sign-in through Android Credential Manager
    implementation("androidx.credentials:credentials:1.3.0")
    implementation("androidx.credentials:credentials-play-services-auth:1.3.0")
    implementation("com.google.android.libraries.identity.googleid:googleid:1.1.1")
    // In-app review popup + Play Integrity (anti-piracy) check
    implementation("com.google.android.play:review:2.0.2")
    implementation("com.google.android.play:integrity:1.4.0")
}
