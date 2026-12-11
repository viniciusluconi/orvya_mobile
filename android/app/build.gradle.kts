plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.android)
    alias(libs.plugins.kotlin.compose)
    alias(libs.plugins.kotlin.serialization)
}

// Servidor do Orvya: produção por padrão; os testes de ponta a ponta passam outro com -Porvya.baseUrl=...
val baseUrl = (findProperty("orvya.baseUrl") as String?) ?: "https://app.orvya.net"
val appVersionCode = ((findProperty("orvya.versionCode") as String?) ?: System.getenv("ORVYA_VERSION_CODE") ?: "1").toInt()
val appVersionName = (findProperty("orvya.versionName") as String?) ?: "1.0.1"

android {
    namespace = "net.orvya.android"
    compileSdk = 36

    defaultConfig {
        applicationId = "net.orvya.android"
        minSdk = 26
        targetSdk = 36
        versionCode = appVersionCode
        versionName = appVersionName
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
        // Capturas de tela dos testes de interface saem pelo TestStorage (vão para build/outputs/connected_android_test_additional_output).
        testInstrumentationRunnerArguments["useTestStorageService"] = "true"
        // Cada teste roda isolado, com os dados do app apagados (sessão de um teste não vaza para o outro).
        testInstrumentationRunnerArguments["clearPackageData"] = "true"
        // Testes de ponta a ponta: servidor e senha das contas de demonstração (vazios pulam os testes contra o backend).
        testInstrumentationRunnerArguments["orvyaE2EUrl"] = (findProperty("orvya.e2eUrl") as String?) ?: ""
        testInstrumentationRunnerArguments["orvyaE2EPassword"] = (findProperty("orvya.e2ePassword") as String?) ?: ""
        testInstrumentationRunnerArguments["orvyaE2EEmail"] = (findProperty("orvya.e2eEmail") as String?) ?: ""
        buildConfigField("String", "ORVYA_BASE_URL", "\"$baseUrl\"")
        manifestPlaceholders["usesCleartext"] = baseUrl.startsWith("http://").toString()

        // Firebase Cloud Messaging (push): só com a configuração do projeto nas variáveis do CI. Sem ela, o push fica
        // desligado e o restante do app funciona normalmente.
        val fcm = mapOf(
            "ORVYA_FCM_APP_ID" to "google_app_id",
            "ORVYA_FCM_API_KEY" to "google_api_key",
            "ORVYA_FCM_SENDER_ID" to "gcm_defaultSenderId",
            "ORVYA_FCM_PROJECT_ID" to "project_id",
        ).mapValues { (env, res) -> res to System.getenv(env) }
        if (fcm.values.all { !it.second.isNullOrBlank() }) {
            fcm.values.forEach { (res, value) -> resValue("string", res, value!!) }
        }
    }

    val storeFile = System.getenv("ORVYA_UPLOAD_STORE")
    if (!storeFile.isNullOrBlank()) {
        signingConfigs.create("upload") {
            this.storeFile = file(storeFile)
            storePassword = System.getenv("ORVYA_UPLOAD_PASSWORD")
            keyAlias = System.getenv("ORVYA_UPLOAD_ALIAS") ?: "upload"
            keyPassword = System.getenv("ORVYA_UPLOAD_KEY_PASSWORD") ?: System.getenv("ORVYA_UPLOAD_PASSWORD")
        }
    }

    buildTypes {
        debug {
            applicationIdSuffix = ".debug"
            versionNameSuffix = "-debug"
        }
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            signingConfig = signingConfigs.findByName("upload")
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
    testOptions { execution = "ANDROIDX_TEST_ORCHESTRATOR"; animationsDisabled = true }
    packaging { resources.excludes += setOf("/META-INF/{AL2.0,LGPL2.1}", "/META-INF/versions/9/OSGI-INF/MANIFEST.MF") }
    lint {
        abortOnError = true
        checkReleaseBuilds = true
        disable += setOf("MissingTranslation", "GradleDependency", "NewerVersionAvailable", "AndroidGradlePluginVersion", "ObsoleteLintCustomCheck")
    }
}

kotlin {
    jvmToolchain(17)
    compilerOptions { optIn.addAll("androidx.compose.material3.ExperimentalMaterial3Api", "androidx.compose.foundation.ExperimentalFoundationApi") }
}

dependencies {
    implementation(project(":core"))
    listOf("activities", "matters", "contacts", "publications", "financial", "calculations", "account", "platform", "captain").forEach {
        implementation(project(":feature:$it"))
    }
    implementation(libs.lifecycle.process)
    implementation(libs.work.runtime)
    implementation(platform(libs.firebase.bom))
    implementation(libs.firebase.messaging)
    implementation(libs.coroutines.play.services)

    testImplementation(libs.junit)
    androidTestImplementation(platform(libs.compose.bom))
    androidTestImplementation(libs.compose.ui.test.junit4)
    androidTestImplementation(libs.androidx.test.junit)
    androidTestImplementation(libs.androidx.test.runner)
    androidTestImplementation(libs.androidx.test.rules)
    androidTestImplementation(libs.androidx.test.storage)
    androidTestUtil(libs.androidx.test.services)
    androidTestUtil(libs.androidx.test.orchestrator)
    debugImplementation(libs.compose.ui.test.manifest)
}
