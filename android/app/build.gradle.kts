plugins { id("com.android.application"); id("org.jetbrains.kotlin.android") }
android {
  namespace = "dev.inky.companion"
  compileSdk = 34
  defaultConfig { applicationId = "dev.inky.companion"; minSdk = 26; targetSdk = 34; versionCode = 1; versionName = "0.1.0" }
  buildTypes { release { isMinifyEnabled = false } }
  compileOptions { sourceCompatibility = JavaVersion.VERSION_17; targetCompatibility = JavaVersion.VERSION_17 }
  kotlinOptions { jvmTarget = "17" }
}
// intentionally no dependencies: platform WebView, NsdManager, PdfRenderer, MediaMetadataRetriever
