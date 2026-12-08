import java.util.Base64

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "app.conti.conti"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // Für geplante Mitteilungen (Erinnerungen) auf älteren Android-Versionen.
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "app.conti.conti"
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

    // Fester Signier-Schlüssel aus den GitHub-Geheimnissen (CONTI_KEYSTORE als
    // Base64, CONTI_KEYSTORE_PASSWORD). Nur mit immer demselben Schlüssel lässt
    // Android ein Update über die installierte App installieren. Fehlt er,
    // wird mit dem Test-Schlüssel signiert (dann muss man vor einem Update
    // die alte App entfernen).
    val keystoreB64 = System.getenv("CONTI_KEYSTORE") ?: ""
    val keystorePassword = System.getenv("CONTI_KEYSTORE_PASSWORD") ?: ""
    val hasKey = keystoreB64.isNotBlank() && keystorePassword.isNotBlank()
    signingConfigs {
        if (hasKey) {
            create("release") {
                val f = layout.buildDirectory.file("conti-release.jks").get().asFile
                f.parentFile.mkdirs()
                f.writeBytes(Base64.getMimeDecoder().decode(keystoreB64.trim()))
                storeFile = f
                storePassword = keystorePassword
                keyAlias = "conti"
                keyPassword = keystorePassword
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasKey) signingConfigs.getByName("release") else signingConfigs.getByName("debug")
            // Nicht verkleinern: Der Dokumentenscanner von Google Play stürzte im
            // verkleinerten Build beim Anlegen ab (NullPointerException).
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

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    // Belege scannen (MainActivity.kt): Dokumentenscanner von Google Play.
    implementation("com.google.android.gms:play-services-mlkit-document-scanner:16.0.0")
    implementation("com.google.android.gms:play-services-base:18.5.0")
    // Rechnungen per E-Mail (MainActivity.kt): PDF über einen FileProvider übergeben.
    implementation("androidx.core:core:1.13.1")
}
