import java.util.Properties
import java.io.FileInputStream

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// ---- Release 签名配置 ----
// 口令等敏感值放在 android/key.properties（已被 android/.gitignore 忽略），不进仓库。
// 没有该文件时回退到 debug 签名，保证 `flutter run --release` 在开发机上仍可用，
// 但**这种包不能上架应用商店**。
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
val hasReleaseKeystore = keystorePropertiesFile.exists()
if (hasReleaseKeystore) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "com.weiwu.marxism_reader"
    compileSdk = flutter.compileSdkVersion
    // 本机 SDK 里 28.2 的 NDK 目录是空的（下载损坏），改用已完整安装的 25.1；
    // 本项目无原生 C/C++ 代码，NDK 版本不影响产物。
    ndkVersion = "25.1.8937393"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

// ---- 分发用的架构开关 ----
// 通用包（arm64 + armv7）107.7 MB，超过蓝奏云免费账户 100 MB 的单文件上限，传不上去；
// 只打 64 位（XXMZ_ABI=arm64）能小到 87 MB，放得进蓝奏云，国内用户下载不吃力。
// 32 位老机仍用通用包（GitHub Release）。两个包同一套签名，可以互相覆盖安装。
val xxmzAbiOnly: String = System.getenv("XXMZ_ABI") ?: ""

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.weiwu.marxism_reader"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        // ---- 本地语音包（sherpa-onnx）的原生库裁剪 ----
        // 见文件末尾的 packaging { jniLibs { exclude(...) } }：
        // 真机只有 arm64-v8a 与 armeabi-v7a 两种，x86_64 那套（56MB）只有模拟器用得上。
        // 这里保留 abiFilters 只是让 IDE/其它工具也知道目标架构；真正生效的是 packaging。
        ndk {
            abiFilters += if (xxmzAbiOnly == "arm64") {
                listOf("arm64-v8a")
            } else {
                listOf("arm64-v8a", "armeabi-v7a")
            }
        }
    }

    // 打 APK 时**真正**把 x86_64 的 .so 剔掉。
    // 为什么不用 defaultConfig.ndk.abiFilters：它对 sherpa_onnx 这种「插件 AAR 里预置的
    // jniLibs」不生效——实测开了 abiFilters 后 APK 里 lib/x86_64/*.so 照样打进去（56MB）。
    // packaging.jniLibs.exclude 是 AGP 打包阶段的过滤器，对预置 .so 一样有效。
    // 代价：这份 APK 装不进 x86_64 模拟器（真机不受影响）。
    packaging {
        jniLibs {
            exclude("lib/x86_64/**")
            exclude("lib/x86/**")
            // 只打 64 位包时（XXMZ_ABI=arm64）连 32 位的 .so 一起剔掉，体积再小 ~20 MB。
            if (xxmzAbiOnly == "arm64") {
                exclude("lib/armeabi-v7a/**")
            }
        }
    }

    signingConfigs {
        if (hasReleaseKeystore) {
            create("release") {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = rootProject.file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    buildTypes {
        release {
            // 有 key.properties 时用自建 release keystore（上架必需），否则回退 debug。
            signingConfig = if (hasReleaseKeystore) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
            isMinifyEnabled = false
            isShrinkResources = false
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
