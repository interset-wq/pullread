plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.intersetwq.pullread"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // The arm64-only release keeps the original application ID so existing
        // installs upgrade in place. The universal (all-ABI) fallback uses its
        // own package so the two APKs never collide on versionCode/ABI checks.
        // CI sets PULLREAD_UNIVERSAL_APK=true only for the universal build.
        val universalApk =
            System.getenv("PULLREAD_UNIVERSAL_APK")
                ?.lowercase()
                ?.let { it == "1" || it == "true" } == true
        applicationId =
            if (universalApk) "com.intersetwq.pullread.universal"
            else "com.intersetwq.pullread"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. Release builds never use
        // --split-per-abi, so the arm64 and universal APKs share this
        // versionCode (Flutter would otherwise add a +2000 ABI offset).
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        // Flutter's Gradle plugin only filters ABIs by the default platform
        // list when --split-per-abi is off, so --target-platform android-arm64
        // alone still packages plugins' 32-bit/x86 .so files into the APK and
        // makes it installable on devices that lack libflutter.so for that ABI.
        // Filter explicitly to the requested Flutter target platforms while
        // leaving the universal build (PULLREAD_UNIVERSAL_APK=true) all-ABI.
        val requestedPlatforms =
            (project.findProperty("target-platform") as? String)
                ?.split(",")
                ?.map { it.trim() }
                ?.filter { it.isNotEmpty() }
                .orEmpty()
        val requestedAbis =
            requestedPlatforms.mapNotNull { platform ->
                when (platform) {
                    "android-arm" -> "armeabi-v7a"
                    "android-arm64" -> "arm64-v8a"
                    "android-x64" -> "x86_64"
                    else -> null
                }
            }
        if (!universalApk && requestedAbis.isNotEmpty()) {
            ndk {
                abiFilters.clear()
                abiFilters.addAll(requestedAbis)
            }
        }
    }

    buildTypes {
        release {
            // 签名来源：本地直接用默认 debug keystore（~/.android/debug.keystore）；
            // CI 通过环境变量注入仓库 Secret 里的同一把 keystore，保证两端
            // 签名一致（AGP 对 debug keystore 的默认路径解析在 CI 上不可靠，
            // 曾导致 runner 镜像自带的 keystore 混入）。
            val storePath = System.getenv("KEYSTORE_PATH") ?: "${System.getProperty("user.home")}/.android/debug.keystore"
            signingConfig = signingConfigs.create("release") {
                storeFile = file(storePath)
                storePassword = "android"
                keyAlias = "androiddebugkey"
                keyPassword = "android"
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
    // FileProvider for handing read-only artifact cache copies to system viewers.
    implementation("androidx.core:core:1.17.0")
}
