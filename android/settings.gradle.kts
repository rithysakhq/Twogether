pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
    plugins {
        id("com.android.application") version "9.5.3"
        id("org.jetbrains.kotlin.jvm") version "2.4.21"
        id("org.jetbrains.kotlin.plugin.compose") version "2.4.21"
        id("org.jetbrains.kotlin.plugin.serialization") version "2.4.21"
    }
}

dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google {
            content {
                includeGroupByRegex("androidx[.].*")
                includeGroupByRegex("com[.]android.*")
                includeGroupByRegex("com[.]google[.]android.*")
                includeGroupByRegex("com[.]google[.]testing.*")
            }
        }
        mavenCentral()
    }
}

rootProject.name = "Twogether"
include(":core")
if (!providers.gradleProperty("domainOnly").isPresent) include(":app")
