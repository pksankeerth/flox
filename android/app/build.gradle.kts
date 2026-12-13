import java.io.File
import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    id("com.google.gms.google-services")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
}

fun resolveKeystoreFile(rawPath: String?): File? {
    val cleaned = rawPath?.trim().orEmpty()
    if (cleaned.isEmpty()) return null
    val candidates = listOf(
        file(cleaned),
        rootProject.file(cleaned),
        File(rootProject.projectDir.parentFile, cleaned),
        file("upload-keystore.jks")
    )
    return candidates.firstOrNull { it.exists() && it.isFile }
}

val releaseKeyAlias = System.getenv("FLOX_KEY_ALIAS")?.trim()
    ?.takeIf { it.isNotEmpty() }
    ?: keystoreProperties.getProperty("keyAlias")?.trim().orEmpty()
val releaseKeyPassword = System.getenv("FLOX_KEY_PASSWORD")?.trim()
    ?.takeIf { it.isNotEmpty() }
    ?: keystoreProperties.getProperty("keyPassword")?.trim().orEmpty()
val releaseStorePassword = System.getenv("FLOX_KEYSTORE_PASSWORD")?.trim()
    ?.takeIf { it.isNotEmpty() }
    ?: keystoreProperties.getProperty("storePassword")?.trim().orEmpty()
val releaseStoreFile = resolveKeystoreFile(
    System.getenv("FLOX_KEYSTORE_PATH")?.trim()?.takeIf { it.isNotEmpty() }
        ?: keystoreProperties.getProperty("storeFile")
)
val hasReleaseKeystore = releaseStoreFile != null &&
    releaseKeyAlias.isNotEmpty() &&
    releaseKeyPassword.isNotEmpty() &&
    releaseStorePassword.isNotEmpty()

android {
    namespace = "com.flox.app.flox"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.flox.app.flox"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = maxOf(21, flutter.minSdkVersion)
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasReleaseKeystore) {
            create("release") {
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
                storeFile = releaseStoreFile
                storePassword = releaseStorePassword
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasReleaseKeystore) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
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

dependencies {
    val media3Version = "1.9.2"
    implementation("androidx.media3:media3-common:$media3Version")
    implementation("androidx.media3:media3-datasource:$media3Version")
    implementation("androidx.media3:media3-exoplayer:$media3Version")
    implementation("androidx.media3:media3-exoplayer-hls:$media3Version")
    implementation("androidx.media3:media3-exoplayer-dash:$media3Version")
    implementation("androidx.media3:media3-exoplayer-rtsp:$media3Version")
    implementation("androidx.media3:media3-exoplayer-smoothstreaming:$media3Version")
}
