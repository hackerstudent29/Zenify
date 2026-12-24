import java.util.Properties

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.serialization")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Explicit distribution mode prevents accidental use of the local debug
// identity in the release pipeline. Keep credentials outside source control.
val distribution = providers.environmentVariable("ZENIFY_DISTRIBUTION")
    .orElse("false").get().toBooleanStrict()
val signingFile = rootProject.file("key.properties")
val keys = Properties()
if (distribution && signingFile.isFile) signingFile.inputStream().use { keys.load(it) }
fun signingValue(key: String, env: String): String =
    providers.environmentVariable(env).orNull?.takeIf { it.isNotBlank() }
        ?: keys.getProperty(key)?.takeIf { it.isNotBlank() }
        ?: throw GradleException("Missing signing credential $key for Zenify distribution")

android {
    namespace = "com.zenify.mobile"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    signingConfigs {
        if (distribution) {
            create("zenifyRelease") {
                storeFile = file(signingValue("storeFile", "ZENIFY_STORE_FILE"))
                storePassword = signingValue("storePassword", "ZENIFY_STORE_PASSWORD")
                keyAlias = signingValue("keyAlias", "ZENIFY_KEY_ALIAS")
                keyPassword = signingValue("keyPassword", "ZENIFY_KEY_PASSWORD")
                require(storeFile?.isFile == true) { "Zenify release keystore not found" }
                require(keyAlias?.lowercase() != "androiddebugkey") { "Debug alias refused for distribution" }
            }
        }
        getByName("debug") {
            enableV1Signing = true
            enableV2Signing = true
            enableV3Signing = true
        }
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.zenify.mobile"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 24
        targetSdk = 34
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        if (project.findProperty("split-per-abi")?.toString() != "true") {
            ndk {
                abiFilters += listOf("armeabi-v7a", "arm64-v8a")
            }
        }
    }

    lint {
        abortOnError = distribution
        checkReleaseBuilds = distribution
    }

    packaging {
        jniLibs {
            useLegacyPackaging = true
        }
        resources {
            excludes += setOf(
                "META-INF/**/LICENSE.txt",
                "META-INF/LICENSE*",
                "META-INF/NOTICE*",
                "DebugProbesKt.bin"
            )
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
            signingConfig = signingConfigs.getByName(if (distribution) "zenifyRelease" else "debug")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

tasks.matching { it.name.contains("AarMetadata") }.configureEach {
    if (!distribution) enabled = false
}

tasks.matching { it.name.contains("Lint", ignoreCase = true) }.configureEach {
    if (!distribution) enabled = false
}

dependencies {
    implementation(files("libs/innertubex-android.aar"))
    implementation(files("libs/quackjs-android.aar"))
    implementation("io.ktor:ktor-client-core:3.6.0")
    implementation("io.ktor:ktor-client-okhttp:3.6.0")
    implementation("io.ktor:ktor-client-content-negotiation:3.6.0")
    implementation("io.ktor:ktor-client-encoding:3.6.0")
    implementation("io.ktor:ktor-serialization-kotlinx-json:3.6.0")
    implementation("com.jakewharton.timber:timber:5.0.1")
    implementation("androidx.media3:media3-exoplayer:1.9.2")
    implementation("androidx.media3:media3-exoplayer-hls:1.9.2")
    implementation("androidx.media3:media3-exoplayer-dash:1.9.2")
    implementation("androidx.media3:media3-common:1.9.2")
    implementation("androidx.media3:media3-datasource:1.9.2")
    implementation("androidx.media3:media3-datasource-okhttp:1.9.2")
}
