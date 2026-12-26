import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val localSigningProperties = Properties()
val signingPropertiesFile = rootProject.file("key.properties")
if (signingPropertiesFile.exists()) {
    signingPropertiesFile.inputStream().use { localSigningProperties.load(it) }
}

fun signingValue(environmentName: String, propertyName: String): String? =
    System.getenv(environmentName)?.trim()?.takeIf { it.isNotEmpty() }
        ?: localSigningProperties.getProperty(propertyName)?.trim()?.takeIf { it.isNotEmpty() }

val releaseTaskRequested = gradle.startParameter.taskNames.any {
    it.contains("release", ignoreCase = true) || it.contains("bundle", ignoreCase = true)
}

android {
    namespace = "com.example.ai_guardian"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // The notification library needs newer Java classes on old Android versions.
        isCoreLibraryDesugaringEnabled = true
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        // Google Play does not accept identifiers that start with com.example.
        applicationId = "com.aiguardian.mobile"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        debug {
            signingConfig = signingConfigs.getByName("debug")
        }
        release {
            val storeFileValue = signingValue("AI_GUARDIAN_KEYSTORE", "storeFile")
            val storePasswordValue = signingValue("AI_GUARDIAN_STORE_PASSWORD", "storePassword")
            val keyAliasValue = signingValue("AI_GUARDIAN_KEY_ALIAS", "keyAlias")
            val keyPasswordValue = signingValue("AI_GUARDIAN_KEY_PASSWORD", "keyPassword")

            // A test build may be signed with the debug certificate of this
            // computer, but only on request and never by accident.
            val debugSigning = System.getenv("AI_GUARDIAN_ALLOW_DEBUG_SIGNING") == "true"
            val productionSigning = storeFileValue != null

            if (releaseTaskRequested && !(debugSigning && !productionSigning) &&
                (storeFileValue == null || storePasswordValue == null ||
                    keyAliasValue == null || keyPasswordValue == null)
            ) {
                throw GradleException(
                    "Production release signing is not configured. Set AI_GUARDIAN_KEYSTORE, " +
                        "AI_GUARDIAN_STORE_PASSWORD, AI_GUARDIAN_KEY_ALIAS, and " +
                        "AI_GUARDIAN_KEY_PASSWORD, or provide android/key.properties. " +
                        "For a test build that must not be published, set " +
                        "AI_GUARDIAN_ALLOW_DEBUG_SIGNING=true.",
                )
            }
            if (debugSigning && !productionSigning) {
                logger.warn("The release build is signed with the DEBUG certificate. Do not publish it.")
                signingConfig = signingConfigs.getByName("debug")
            }
            if (storeFileValue != null && storePasswordValue != null &&
                keyAliasValue != null && keyPasswordValue != null
            ) {
                val productionStoreFile = rootProject.file(storeFileValue)
                if (releaseTaskRequested && !productionStoreFile.isFile) {
                    throw GradleException("The configured production keystore file was not found.")
                }
                if (productionStoreFile.isFile) {
                    signingConfigs.create("production") {
                        storeFile = productionStoreFile
                        storePassword = storePasswordValue
                        keyAlias = keyAliasValue
                        keyPassword = keyPasswordValue
                    }
                    signingConfig = signingConfigs.getByName("production")
                }
            }
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
