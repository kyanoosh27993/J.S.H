import java.util.Properties
import org.gradle.api.GradleException

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// ═══ v4.2.1 فاز ۲ — قانون قطعی امضای اندروید (بستن REL-001 برای همیشه) ═══
//  Debug Build = کلید debug مجاز است.
//  Release Build = فقط با Keystore تولیدی معتبر سازنده.
//  Debug Fallback برای Release برای همیشه حذف شد:
//  نبود Keystore معتبر در هر تسک Release = شکست فوری Build (GradleException)
//  راهنمای ساخت کلید و ثبت Secretها: tools/keystore-gen/راهنمای-کلید-امضای-اندروید.md
val keystorePropsFile = rootProject.file("keystore.properties")
val keystoreProps = Properties().apply {
    if (keystorePropsFile.exists()) keystorePropsFile.inputStream().use { load(it) }
}
val requiredSigningKeys = listOf(
    "storeFile",
    "storePassword",
    "keyAlias",
    "keyPassword"
)
val hasCompleteReleaseKeystore =
    keystorePropsFile.exists() &&
    requiredSigningKeys.all { key -> !keystoreProps.getProperty(key).isNullOrBlank() }
val releaseStoreFileExists =
    hasCompleteReleaseKeystore &&
    rootProject.file(keystoreProps.getProperty("storeFile")!!).isFile
// تسک‌های Release: نام حاوی «Release» (assembleRelease/bundleRelease/…) یا
// تسک‌های همه‌چیزی build/assemble که خروجی Release هم می‌سازند.
// (فلاتر `flutter build apk --release` را با assembleRelease اجرا می‌کند —
//  گارد پیش از هر کامپایل، در فاز configuration می‌شکند)
val releaseTaskRequested =
    gradle.startParameter.taskNames.any { task ->
        val t = task.substringAfterLast(':')
        t.contains("Release", ignoreCase = true) ||
            t.equals("build", ignoreCase = true) ||
            t.equals("assemble", ignoreCase = true)
    }
if (releaseTaskRequested && !releaseStoreFileExists) {
    throw GradleException(
        "FATAL: Production Release requires a valid signing keystore. " +
        "Debug signing is forbidden. " +
        "(android/keystore.properties + فایل Keystore — راهنما: tools/keystore-gen)"
    )
}

android {
    namespace = "com.example.jsh_service_dashboard"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_11.toString()
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.jsh.servicedashboard"
        // You can update the following values to match your application needs.
        // For more information, see https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        // فقط با Keystore کامل ساخته می‌شود — هیچ مسیر جایگزینی به debug وجود ندارد
        if (releaseStoreFileExists) {
            create("release") {
                storeFile = rootProject.file(keystoreProps.getProperty("storeFile")!!)
                storePassword = keystoreProps.getProperty("storePassword")
                keyAlias = keystoreProps.getProperty("keyAlias")
                keyPassword = keystoreProps.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            if (releaseStoreFileExists) {
                signingConfig = signingConfigs.getByName("release")
            }
            // بدون Keystore معتبر، تسک Release هرگز به اینجا نمی‌رسد (گارد بالا)؛
            // signingConfig عمداً خالی می‌ماند تا هیچ مسیر پنهانی به کلید debug نماند.
        }
        debug {
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

flutter {
    source = "../.."
}
