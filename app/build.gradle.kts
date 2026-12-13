plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}
// push notifications switch on by themselves once app/google-services.json (from the Firebase console) is in the project
if (file("google-services.json").exists()) apply(plugin = "com.google.gms.google-services")
android {
    namespace = "com.shamar.videosaver"
    compileSdk = 34
    defaultConfig {
        applicationId = "com.shamar.videosaver"
        minSdk = 29
        targetSdk = 34
        versionCode = 260
        versionName = "1.3.100-debug"
        ndk { abiFilters += listOf("arm64-v8a", "armeabi-v7a") }
    }
    signingConfigs {
        getByName("debug") {
            storeFile = file("debug.keystore")
            storePassword = "android"
            keyAlias = "androiddebugkey"
            keyPassword = "android"
        }
    }
    buildTypes {
        // the shipped build is assembleDebug, so the protection goes on the debug type
        getByName("debug") {
            isMinifyEnabled = true
            isShrinkResources = false
            isDebuggable = false
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
        }
    }
    packaging {
        jniLibs { useLegacyPackaging = true }   // yt-dlp / python / ffmpeg are run from the extracted .so files
        resources {
            excludes += setOf("META-INF/DEPENDENCIES", "META-INF/LICENSE*", "META-INF/NOTICE*", "META-INF/INDEX.LIST")
        }
    }
    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions {
        jvmTarget = "17"
        freeCompilerArgs += "-Xskip-metadata-version-check"
    }
}
dependencies {
    implementation("androidx.appcompat:appcompat:1.7.0")
    implementation("com.github.teamnewpipe:NewPipeExtractor:v0.26.5")
    implementation("com.unity3d.ads:unity-ads:4.20.1")
    implementation("io.github.junkfood02.youtubedl-android:library:0.17.4")
    implementation("io.github.junkfood02.youtubedl-android:ffmpeg:0.17.4")
    implementation("io.github.junkfood02.youtubedl-android:aria2c:0.17.4")
    implementation("com.google.firebase:firebase-messaging:24.0.3")
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs_nio:2.1.5")
}
