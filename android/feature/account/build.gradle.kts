plugins {
    alias(libs.plugins.android.library)
    alias(libs.plugins.kotlin.android)
    alias(libs.plugins.kotlin.compose)
    alias(libs.plugins.kotlin.serialization)
}

android {
    namespace = "net.orvya.feature.account"
    compileSdk = 36
    defaultConfig { minSdk = 26 }
    buildFeatures { compose = true }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    testOptions { unitTests.isReturnDefaultValues = true }
}

kotlin {
    jvmToolchain(17)
    compilerOptions { optIn.addAll("androidx.compose.material3.ExperimentalMaterial3Api", "androidx.compose.foundation.ExperimentalFoundationApi", "androidx.compose.foundation.layout.ExperimentalLayoutApi") }
}

dependencies {
    implementation(project(":core"))
    testImplementation(libs.junit)
    testImplementation(libs.coroutines.test)
    testImplementation(libs.okhttp.mockwebserver)
}

// Testes de integração contra um backend de testes (seed sintético): só rodam com ORVYA_IT_BASE_URL e ORVYA_IT_PASSWORD.
tasks.withType<Test>().configureEach {
    systemProperty("orvya.it.url", System.getenv("ORVYA_IT_BASE_URL") ?: "")
    systemProperty("orvya.it.password", System.getenv("ORVYA_IT_PASSWORD") ?: "")
    systemProperty("orvya.it.email", System.getenv("ORVYA_IT_EMAIL") ?: "coordenador@silva.demo")
    if (!System.getenv("ORVYA_IT_BASE_URL").isNullOrEmpty()) outputs.upToDateWhen { false }
}

// Testes de integração contra um backend de testes (seed sintético): só rodam com ORVYA_IT_BASE_URL e ORVYA_IT_PASSWORD.
tasks.withType<Test>().configureEach {
    systemProperty("orvya.it.url", System.getenv("ORVYA_IT_BASE_URL") ?: "")
    systemProperty("orvya.it.password", System.getenv("ORVYA_IT_PASSWORD") ?: "")
    systemProperty("orvya.it.email", System.getenv("ORVYA_IT_EMAIL") ?: "coordenador@silva.demo")
    if (!System.getenv("ORVYA_IT_BASE_URL").isNullOrEmpty()) outputs.upToDateWhen { false }
}
