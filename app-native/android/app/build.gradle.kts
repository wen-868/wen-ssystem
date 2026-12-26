plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// 正式发布签名只能来自业主提供/授权的本机 keystore，经环境变量注入；
// 不把 keystore、别名或口令写进仓库或构建日志。
val releaseStoreFile = System.getenv("ZX_ANDROID_RELEASE_STORE_FILE")?.trim().orEmpty()
val releaseStorePassword = System.getenv("ZX_ANDROID_RELEASE_STORE_PASSWORD").orEmpty()
val releaseKeyAlias = System.getenv("ZX_ANDROID_RELEASE_KEY_ALIAS")?.trim().orEmpty()
val releaseKeyPassword = System.getenv("ZX_ANDROID_RELEASE_KEY_PASSWORD").orEmpty()
val releaseSigningInputsPresent =
    releaseStoreFile.isNotBlank() &&
        releaseStorePassword.isNotBlank() &&
        releaseKeyAlias.isNotBlank() &&
        releaseKeyPassword.isNotBlank() &&
        file(releaseStoreFile).isFile
val releaseTaskRequested = gradle.startParameter.taskNames.any { it.contains("Release", ignoreCase = true) }

// 无正式签名时 release 任务 fail-closed；绝不回退 debug signingConfig。
if (releaseTaskRequested && !releaseSigningInputsPresent) {
    throw GradleException(
        "BLOCKED_RELEASE_SIGNING: release build requires official keystore via " +
            "ZX_ANDROID_RELEASE_STORE_FILE (existing file), ZX_ANDROID_RELEASE_STORE_PASSWORD, " +
            "ZX_ANDROID_RELEASE_KEY_ALIAS, ZX_ANDROID_RELEASE_KEY_PASSWORD. " +
            "Debug signing fallback is disabled for release."
    )
}

android {
    namespace = "com.zhixiang.zxform_engine"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        // APP 备案正式包名（与内部 namespace / MethodChannel 前缀分离）。
        applicationId = "com.zhixiang.app"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (releaseSigningInputsPresent) {
            create("release") {
                storeFile = file(releaseStoreFile)
                storePassword = releaseStorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
            }
        }
    }

    buildTypes {
        release {
            // 正式 release 只用业主授权 keystore；缺失时上面的 releaseTaskRequested 检查已抛 BLOCKED_RELEASE_SIGNING。
            if (releaseSigningInputsPresent) {
                signingConfig = signingConfigs.getByName("release")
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
    // 第一版扫码：相机拍得条码图片后本地 ZXing 解码（不接外部扫码服务/不联网）。
    implementation("com.google.zxing:core:3.5.3")
}
