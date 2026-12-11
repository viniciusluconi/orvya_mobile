pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}
dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        mavenCentral()
    }
}
rootProject.name = "Orvya"

include(":kit", ":core", ":app")
// Um módulo por grupo de telas, como as pastas `Features/<Grupo>` do app iOS.
listOf("activities", "matters", "contacts", "publications", "financial", "calculations", "account", "platform", "captain").forEach {
    include(":feature:$it")
}
