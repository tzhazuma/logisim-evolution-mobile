plugins {
    id("com.android.application")
}

val releaseStoreFile: String? =
    System.getenv("LOGISIM_RELEASE_STORE_FILE")
        ?: providers.gradleProperty("LOGISIM_RELEASE_STORE_FILE").orNull
val releaseStorePassword: String? =
    System.getenv("LOGISIM_RELEASE_STORE_PASSWORD")
        ?: providers.gradleProperty("LOGISIM_RELEASE_STORE_PASSWORD").orNull
val releaseKeyAlias: String? =
    System.getenv("LOGISIM_RELEASE_KEY_ALIAS")
        ?: providers.gradleProperty("LOGISIM_RELEASE_KEY_ALIAS").orNull
val releaseKeyPassword: String? =
    System.getenv("LOGISIM_RELEASE_KEY_PASSWORD")
        ?: providers.gradleProperty("LOGISIM_RELEASE_KEY_PASSWORD").orNull
val hasReleaseSigning: Boolean = listOf(
    releaseStoreFile,
    releaseStorePassword,
    releaseKeyAlias,
    releaseKeyPassword
).all { !it.isNullOrBlank() }

android {
    namespace = "com.logisim.evolution.mobile"
    compileSdk = 36

    defaultConfig {
        applicationId = "com.logisim.evolution.mobile"
        minSdk = 26
        targetSdk = 36
        versionCode = 2
        versionName = "1.0.0"
    }

    signingConfigs {
        if (hasReleaseSigning) {
            create("release") {
                storeFile = file(releaseStoreFile!!)
                storePassword = releaseStorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = false
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
            // When no release keystore is configured, sign the release APK with the
            // debug key so assembleRelease still produces an installable APK.
            signingConfig = if (hasReleaseSigning) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }

    sourceSets {
        getByName("main").assets.srcDir("../../shared/examples")
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    lint {
        disable += "MissingTranslation"
    }
}
