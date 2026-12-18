plugins {
    id("com.android.application")
    id("kotlin-android")
    // 플러터 플러그인은 안드로이드와 코틀린 플러그인 뒤에 적용한다.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.clicker.clicker"
    compileSdk = 36
    ndkVersion = "27.2.12479018"

    buildFeatures {
        prefab = true
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        applicationId = "com.clicker.clicker"
        minSdk = 30
        targetSdk = 35
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        externalNativeBuild {
            cmake {
                arguments += listOf("-DANDROID_STL=c++_shared")
            }
        }

        ndk {
            abiFilters += listOf("arm64-v8a", "armeabi-v7a")
        }
    }

    externalNativeBuild {
        cmake {
            path = file("src/main/cpp/CMakeLists.txt")
            version = "3.22.1"
        }
    }

    buildTypes {
        release {
            // 배포용 서명을 구성하기 전까지 디버그 키를 사용한다.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

dependencies {
    implementation("com.google.oboe:oboe:1.9.3")
}

flutter {
    source = "../.."
}
