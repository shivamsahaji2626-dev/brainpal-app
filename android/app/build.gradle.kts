import java.io.FileInputStream
import java.util.Properties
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
// The file must also be made for THIS app's package (com.lhkmedia.reelbreak); an old file
// for another package is skipped (with a warning) instead of failing the build.
val googleServicesFile = file("google-services.json")
val googleServicesOk = googleServicesFile.exists() &&
    googleServicesFile.readText().contains("\"com.lhkmedia.reelbreak\"")
if (googleServicesFile.exists() && !googleServicesOk) {
    logger.warn("google-services.json is not for com.lhkmedia.reelbreak: building WITHOUT Firebase. " +
        "Download the new file from Firebase Console (Add app -> Android -> com.lhkmedia.reelbreak).")
}
if (googleServicesOk) {
    apply(plugin = "com.google.gms.google-services")
    apply(plugin = "com.google.firebase.crashlytics")
}

// Release signing for Google Play: the upload key's details live in android/key.properties
// (never put that file or the .jks on GitHub; android/.gitignore already skips them).
// Without key.properties, release builds fall back to the debug key (fine for testing on
// your own phone, but Play will refuse that file).
val keystoreProperties = Properties().apply {
    val f = rootProject.file("key.properties")
    if (f.exists()) FileInputStream(f).use { load(it) }
}
val hasReleaseKey = keystoreProperties.getProperty("storeFile") != null

// AGP 9: configure through ApplicationExtension (the old `android { }` accessor is deprecated)
configure<com.android.build.api.dsl.ApplicationExtension> {
    namespace = "com.brainpal.app.brainpal"
    // Google Play requires new apps and updates to target Android 16 (API 36).
    compileSdk = maxOf(flutter.compileSdkVersion, 36)
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // Play Store ID (permanent once uploaded). namespace / Kotlin package stay as they are.
        applicationId = "com.lhkmedia.reelbreak"
        minSdk = flutter.minSdkVersion
        targetSdk = maxOf(flutter.targetSdkVersion, 36)
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasReleaseKey) {
            create("release") {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
            }
        }
    }

    buildTypes {
        getByName("release") {
            signingConfig = signingConfigs.getByName(if (hasReleaseKey) "release" else "debug")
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
