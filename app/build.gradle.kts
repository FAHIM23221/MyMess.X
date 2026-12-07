import java.util.Properties

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
}

// Instant push (Firebase) is switched on only when google-services.json is present in this folder.
if (file("google-services.json").exists()) {
    apply(plugin = "com.google.gms.google-services")
}

// Supabase settings come from environment variables (GitHub Actions secrets)
// or from an untracked local file "supabase.properties". Nothing is hardcoded.
val supabaseProps = Properties().apply {
    val f = rootProject.file("supabase.properties")
    if (f.exists()) f.inputStream().use { load(it) }
}

fun supabaseValue(key: String): String =
    System.getenv(key)?.takeIf { it.isNotBlank() } ?: supabaseProps.getProperty(key, "")

android {
    namespace = "com.messerp.app"
    compileSdk = 34

    defaultConfig {
        applicationId = "com.messerp.app"
        minSdk = 24
        targetSdk = 34
        versionCode = 13
        versionName = "0.3.7"

        buildConfigField("String", "SUPABASE_URL", "\"${supabaseValue("SUPABASE_URL")}\"")
        buildConfigField("String", "SUPABASE_ANON_KEY", "\"${supabaseValue("SUPABASE_ANON_KEY")}\"")
    }
    // Two apps from one codebase: "user" carries the member, manager and admin panels;
    // "mainadmin" carries only the main-admin panel. Both share one Supabase backend,
    // and panel access always comes from the server-side role.
    flavorDimensions += "app"
    productFlavors {
        create("user") {
            dimension = "app"
            applicationId = "com.messerp.app"
            buildConfigField("String", "APP_MODE", "\"user\"")
            resValue("string", "app_name", "MyMess")
        }
        create("mainadmin") {
            dimension = "app"
            applicationId = "com.messerp.mainadmin"
            buildConfigField("String", "APP_MODE", "\"mainadmin\"")
            resValue("string", "app_name", "MyMess Admin")
        }
        create("developer") {
            dimension = "app"
            applicationId = "com.messerp.developer"
            buildConfigField("String", "APP_MODE", "\"developer\"")
            resValue("string", "app_name", "MyMess Developer")
        }
    }
    buildFeatures {
        compose = true
        buildConfig = true
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions { jvmTarget = "17" }
}

// CI uploads app/build/outputs/apk/debug/*.apk, so copy both flavor APKs there
// with clear names after every debug assemble.
val copyFlavorApks = tasks.register<Copy>("copyFlavorApks") {
    dependsOn("assembleUserDebug", "assembleMainadminDebug", "assembleDeveloperDebug")
    from(layout.buildDirectory.dir("outputs/apk/user/debug")) {
        include("*.apk")
        rename { "MyMess-user.apk" }
    }
    from(layout.buildDirectory.dir("outputs/apk/mainadmin/debug")) {
        include("*.apk")
        rename { "MyMess-admin.apk" }
    }
    from(layout.buildDirectory.dir("outputs/apk/developer/debug")) {
        include("*.apk")
        rename { "MyMess-developer.apk" }
    }
    into(layout.buildDirectory.dir("outputs/apk/debug"))
}
// matching{} (not named{}) because AGP registers assembleDebug after this script runs.
tasks.matching { it.name == "assembleDebug" }.configureEach { finalizedBy(copyFlavorApks) }

dependencies {
    implementation(platform("androidx.compose:compose-bom:2024.09.00"))
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.foundation:foundation")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.ui:ui-text-google-fonts")
    implementation("androidx.compose.material:material-icons-core")
    implementation("androidx.compose.material:material-icons-extended")
    implementation("androidx.activity:activity-compose:1.9.2")
    implementation("androidx.core:core-ktx:1.13.1")
    implementation("androidx.lifecycle:lifecycle-viewmodel-compose:2.8.6")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.8.1")
    implementation("com.squareup.okhttp3:okhttp:4.12.0")
    implementation("androidx.security:security-crypto:1.1.0-alpha06")
    implementation("androidx.work:work-runtime-ktx:2.9.1")
    implementation(platform("com.google.firebase:firebase-bom:33.5.1"))
    implementation("com.google.firebase:firebase-messaging")

    testImplementation("junit:junit:4.13.2")
}
