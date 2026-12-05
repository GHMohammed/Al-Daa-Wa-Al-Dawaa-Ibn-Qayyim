import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "dev.mohammednour.aldaawaldawaa"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // تطلبه flutter_local_notifications لجدولة التذكير على الإصدارات القديمة
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        // معرّف التطبيق ثابت إلى الأبد: تغييره يجعل أندرويد يعدّه تطبيقاً آخر
        // (كان com.example.al_daa_wal_dawaa حتى 1.1.0)
        applicationId = "dev.mohammednour.aldaawaldawaa"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // مفتاح النشر من android/key.properties (خارج المستودع). يجب أن يبقى نفسه
    // في كل إصدار، وإلا رفض أندرويد تثبيت التحديث فوق النسخة السابقة
    val keyProperties = Properties().apply {
        val file = rootProject.file("key.properties")
        if (file.exists()) file.inputStream().use { load(it) }
    }

    signingConfigs {
        if (keyProperties.isNotEmpty()) {
            create("release") {
                storeFile = file(keyProperties.getProperty("storeFile"))
                storePassword = keyProperties.getProperty("storePassword")
                keyAlias = keyProperties.getProperty("keyAlias")
                keyPassword = keyProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            // بدون key.properties (جهاز آخر مثلاً) يُوقَّع بمفتاح التطوير ليبقى البناء ممكناً
            signingConfig = signingConfigs.findByName("release")
                ?: signingConfigs.getByName("debug")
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
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
