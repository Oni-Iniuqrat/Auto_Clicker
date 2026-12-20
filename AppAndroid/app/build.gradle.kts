// AutoClicker Secure Portable - Android (AppAndroid)
// Sin dependencias en tiempo de ejecución: solo el framework de Android.
// Las dependencias de prueba no se incluyen en el APK.
plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

// Firma definitiva: SOLO desde variables de entorno (secretos de CI o del equipo del usuario).
// Nunca se guardan claves ni contraseñas en el repositorio.
val ksPath: String? = System.getenv("AC_KEYSTORE_PATH")

android {
    namespace = "io.github.oniiniuqrat.autoclicker"
    compileSdk = 36

    defaultConfig {
        applicationId = "io.github.oniiniuqrat.autoclicker"
        minSdk = 26
        targetSdk = 36
        versionCode = 311
        versionName = "3.1.1"
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
    }

    signingConfigs {
        if (ksPath != null) {
            create("release") {
                storeFile = file(ksPath)
                storePassword = System.getenv("AC_KEYSTORE_PASSWORD")
                keyAlias = System.getenv("AC_KEY_ALIAS")
                keyPassword = System.getenv("AC_KEY_PASSWORD")
                enableV2Signing = true
                enableV3Signing = true
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            if (ksPath != null) signingConfig = signingConfigs.getByName("release")
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    // Compilaciones reproducibles (recomendado por F-Droid)
    dependenciesInfo { includeInApk = false; includeInBundle = false }
    lint { abortOnError = true; checkReleaseBuilds = true }
}

kotlin {
    compilerOptions { jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17) }
}

dependencies {
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20240303")
    androidTestImplementation("androidx.test:runner:1.6.2")
    androidTestImplementation("androidx.test:core:1.6.1")
    androidTestImplementation("androidx.test.ext:junit:1.2.1")
}
