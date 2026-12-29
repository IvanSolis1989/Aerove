import org.jetbrains.kotlin.gradle.dsl.JvmTarget
import java.util.Properties

plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
}

val localProperties = Properties().apply {
    val localPropertiesFile = rootProject.file("local.properties")
    if (localPropertiesFile.exists()) {
        localPropertiesFile.inputStream().use { load(it) }
    }
}

val releaseStoreFile =
    System.getenv("AEROVE_CONCORD_KEYSTORE")?.let(::file)
        ?: file("aerove-concord-release.jks")
val releaseStorePassword =
    System.getenv("AEROVE_CONCORD_STORE_PASSWORD")
        ?: localProperties.getProperty("aeroveConcordStorePassword")
val releaseKeyAlias =
    System.getenv("AEROVE_CONCORD_KEY_ALIAS")
        ?: localProperties.getProperty("aeroveConcordKeyAlias")
val releaseKeyPassword =
    System.getenv("AEROVE_CONCORD_KEY_PASSWORD")
        ?: localProperties.getProperty("aeroveConcordKeyPassword")
val candidateStoreFile = System.getenv("AEROVE_CONCORD_CANDIDATE_KEYSTORE")?.let(::file)
require(candidateStoreFile == null || candidateStoreFile.isFile) { "The Android candidate keystore is missing" }
val hasReleaseSigning = candidateStoreFile == null && releaseStoreFile.exists() &&
    releaseStorePassword != null &&
    releaseKeyAlias != null &&
    releaseKeyPassword != null

android {
    // Internal Java/Kotlin namespace and JNI/ProGuard class names stay on the
    // upstream com.follow.clash namespace; the installable app identity is
    // dev.aerove.concord.
    namespace = "com.follow.clash"
    compileSdk = libs.versions.compileSdk.get().toInt()
    ndkVersion = libs.versions.ndkVersion.get()

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "dev.aerove.concord"
        minSdk = flutter.minSdkVersion
        targetSdk = libs.versions.targetSdk.get().toInt()
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (candidateStoreFile != null) {
            getByName("debug").storeFile = candidateStoreFile
        }
        if (hasReleaseSigning) {
            create("release") {
                storeFile = releaseStoreFile
                storePassword = releaseStorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
            }
        }
    }

    packaging {
        jniLibs {
            useLegacyPackaging = true
        }
    }

    buildTypes {
        debug {
            isMinifyEnabled = false
            applicationIdSuffix = ".dev"
        }

        release {
            isMinifyEnabled = true
            isShrinkResources = true
            if (hasReleaseSigning) {
                signingConfig = signingConfigs.getByName("release")
            } else {
                signingConfig = signingConfigs.getByName("debug")
                applicationIdSuffix = ".dev"
            }

            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }

    sourceSets {
        // Unit tests live under android/tests/ instead of each module's src/test.
        getByName("test").java.setSrcDirs(listOf("../tests/app"))
        getByName("test").kotlin.setSrcDirs(listOf("../tests/app"))
    }
}

kotlin {
    compilerOptions {
        jvmTarget.set(JvmTarget.JVM_17)
    }
}

flutter {
    source = "../.."
}

dependencies {
    implementation(project(":service"))
    implementation(project(":common"))
    implementation(project(":core"))
    implementation(libs.core.splashscreen)
    implementation(libs.gson)
    implementation(libs.smali.dexlib2) {
        exclude(group = "com.google.guava", module = "guava")
    }
    testImplementation(libs.junit)
    testImplementation(libs.kotlinx.coroutines.test)
}
