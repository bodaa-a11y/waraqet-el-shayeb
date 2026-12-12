plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.waraqet.elshayeb"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.waraqet.elshayeb"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    packaging {
        jniLibs {
            // Compress the packaged binaries without changing SDK functionality.
            // Devices extract these files at install time.
            useLegacyPackaging = providers.gradleProperty("shayebUncompressedJni").orNull != "true"
            if (providers.gradleProperty("shayebTrimAgoraVideo").orNull == "true") {
                // Opt-in voice acceptance build. Audio processing and Iris stay intact.
                excludes += listOf(
                    "**/libagora_lip_sync_extension.so",
                    "**/libagora_clear_vision_extension.so",
                    "**/libagora_face_capture_extension.so",
                    "**/libagora_segmentation_extension.so",
                    "**/libagora_content_inspect_extension.so",
                    "**/libagora_video_quality_analyzer_extension.so",
                    "**/libagora_video_av1_encoder_extension.so",
                    "**/libagora_face_detection_extension.so",
                    "**/libagora_video_encoder_extension.so",
                    "**/libagora_screen_capture_extension.so",
                )
            }
        }
    }

    buildTypes {
        release {
            // Signing with the debug keys for easy side-loading / testing builds.
            signingConfig = signingConfigs.getByName("debug")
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
