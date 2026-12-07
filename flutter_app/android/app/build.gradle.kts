import java.util.Properties

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("dev.flutter.flutter-gradle-plugin")
}

val localProperties = Properties().apply {
    val localPropertiesFile = rootProject.file("local.properties")
    if (localPropertiesFile.exists()) {
        localPropertiesFile.inputStream().use { load(it) }
    }
}

// 签名口令只从环境变量或未跟踪的 local.properties 读，仓库里不出现。
val keystorePassword: String? =
    System.getenv("FENGLING_KEYSTORE_PASSWORD")
        ?: localProperties.getProperty("fengling.keystore.password")
val releaseKeystore = rootProject.file("../../keystore/fengling.jks")
val hasReleaseSigning = keystorePassword != null && releaseKeystore.exists()

android {
    namespace = "com.fengling.share"
    compileSdk = libs.versions.compileSdk.get().toInt()

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.fengling.share"
        minSdk = libs.versions.minSdk.get().toInt()
        targetSdk = libs.versions.targetSdk.get().toInt()
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        // Flutter 3.50 的 Gradle 插件在不用 --split-per-abi 时会把三种 ABI 全写进
        // abiFilters（--target-platform 只决定编哪份引擎，不限制 APK 里的 lib/）。
        // 这段在插件 apply 之后执行，清掉再只留 arm64-v8a，产物才是单 ABI。
        ndk {
            abiFilters.clear()
            abiFilters.add("arm64-v8a")
        }
    }

    signingConfigs {
        if (hasReleaseSigning) {
            create("release") {
                storeFile = releaseKeystore
                storePassword = keystorePassword
                keyAlias = "fengling"
                keyPassword = keystorePassword
            }
        }
    }

    buildTypes {
        release {
            // 没有口令就退回 debug 签名，保证没人把口令写进仓库也能出包。
            signingConfig =
                if (hasReleaseSigning) signingConfigs.getByName("release")
                else signingConfigs.getByName("debug")
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    // 安装下载的 APK 走 FileProvider；Flutter embedding 不保证把它传递到，
    // 显式声明一行，版本交给 Gradle 取插件要求的最高版本。
    implementation("androidx.core:core-ktx:1.15.0")
    // M4-1 原生实时层：WS 长连接与旧版 Kotlin 客户端同一个实现（OkHttp WebSocket）。
    implementation("com.squareup.okhttp3:okhttp:4.12.0")
}
