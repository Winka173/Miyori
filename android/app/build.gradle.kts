import java.util.Properties

plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.apps.winka.miyori"
    compileSdk = 37
    ndkVersion = "28.2.13676358"

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.apps.winka.miyori"
        val linkHost = providers.gradleProperty("miyoriAppLinkHost").orNull
        manifestPlaceholders["miyoriAppLinkHost"] = linkHost ?: "miyori.invalid"
        manifestPlaceholders["miyoriVerifiedLinksEnabled"] = (linkHost != null).toString()
        mapOf(
            "google_app_id" to "miyoriFcmAppId",
            "gcm_defaultSenderId" to "miyoriFcmSenderId",
            "google_api_key" to "miyoriFcmApiKey",
            "project_id" to "miyoriFcmProjectId",
        ).forEach { (resource, property) ->
            providers.gradleProperty(property).orNull?.let { value ->
                resValue("string", resource, value)
            }
        }
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        val signingFile = rootProject.file("key.properties")
        if (signingFile.exists()) {
            val values = Properties().apply { signingFile.inputStream().use(::load) }
            create("distribution") {
                storeFile = file(values.getProperty("storeFile"))
                storePassword = values.getProperty("storePassword")
                keyAlias = values.getProperty("keyAlias")
                keyPassword = values.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("distribution")
        }
    }
}

dependencies {
    implementation("androidx.media3:media3-transformer:1.9.2")
    implementation("androidx.media3:media3-effect:1.9.2")
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
