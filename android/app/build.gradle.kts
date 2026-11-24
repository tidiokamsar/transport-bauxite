import java.util.Properties

plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.android)
    alias(libs.plugins.kotlin.compose)
    alias(libs.plugins.kotlin.serialization)
    alias(libs.plugins.ksp)
}

// Valeurs fournies au build, jamais commitees (D-153) :
//   SIGTB_URL       URL du serveur (defaut : https://sigtb.infranetgn.com)
//   SIGTB_ANON_KEY  cle publique anon de la pile Supabase (aucune cle service_role)
// Ordre de lecture : propriete Gradle (-P ou ~/.gradle/gradle.properties), puis variable d'environnement.
fun valeurBuild(nom: String, defaut: String = ""): String =
    (project.findProperty(nom) as String?) ?: System.getenv(nom) ?: defaut

// Signature de la version release : fichier hors depot designe par SIGTB_SIGNATURE
// (proprietes storeFile, storePassword, keyAlias, keyPassword). Absent : release non signee.
val signatureProps: Properties? = valeurBuild("SIGTB_SIGNATURE").takeIf { it.isNotBlank() }?.let { chemin ->
    val f = file(chemin)
    if (f.exists()) Properties().apply { f.inputStream().use { load(it) } } else null
}

android {
    namespace = "gn.sigtb.terrain"
    compileSdk = 35

    defaultConfig {
        applicationId = "gn.sigtb.terrain"
        minSdk = 29 // Android 10 : permission de localisation en arriere-plan distincte (spec section 3)
        targetSdk = 35
        // Incrementer a chaque APK diffusee (mise a jour integree D-221 : code strictement croissant).
        versionCode = 5
        versionName = "0.5.0"

        buildConfigField("String", "SIGTB_URL", "\"${valeurBuild("SIGTB_URL", "https://sigtb.infranetgn.com")}\"")
        buildConfigField("String", "SIGTB_ANON_KEY", "\"${valeurBuild("SIGTB_ANON_KEY")}\"")
    }

    signingConfigs {
        signatureProps?.let { props ->
            create("release") {
                storeFile = file(props.getProperty("storeFile"))
                storePassword = props.getProperty("storePassword")
                keyAlias = props.getProperty("keyAlias")
                keyPassword = props.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = false
            if (signatureProps != null) signingConfig = signingConfigs.getByName("release")
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions {
        jvmTarget = "17"
    }
    buildFeatures {
        compose = true
        buildConfig = true
    }
    testOptions {
        unitTests.isReturnDefaultValues = true
    }
}

ksp {
    arg("room.schemaLocation", "$projectDir/schemas")
}

dependencies {
    implementation(libs.androidx.core.ktx)
    implementation(libs.androidx.activity.compose)
    implementation(libs.androidx.lifecycle.viewmodel.compose)
    implementation(libs.androidx.lifecycle.runtime.compose)
    implementation(platform(libs.compose.bom))
    implementation(libs.compose.ui)
    implementation(libs.compose.material3)
    implementation(libs.compose.ui.tooling.preview)
    debugImplementation(libs.compose.ui.tooling)

    implementation(libs.room.runtime)
    implementation(libs.room.ktx)
    ksp(libs.room.compiler)
    implementation(libs.work.runtime.ktx)

    implementation(libs.play.services.location)
    implementation(libs.play.services.code.scanner)

    implementation(libs.okhttp)
    implementation(libs.kotlinx.serialization.json)
    implementation(libs.kotlinx.coroutines.android)

    testImplementation(libs.junit)
}
