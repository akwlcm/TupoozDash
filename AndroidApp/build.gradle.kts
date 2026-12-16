plugins {
    id("com.android.application") version "8.7.3" apply false
    id("org.jetbrains.kotlin.android") version "2.0.21" apply false
    id("org.jetbrains.kotlin.jvm") version "2.0.21" apply false
    id("org.jetbrains.kotlin.plugin.compose") version "2.0.21" apply false
}

// Single root task syncing Swift `@ninebot-theme` sources -> Swift/Kotlin registries & Android DashCanvas Kotlin
tasks.register<Exec>("syncThemes") {
    group = "ninebotdash"
    description = "Sync single-file Swift themes & auto-registry into Android :core and :app"
    workingDir = rootProject.projectDir.parentFile
    commandLine("python3", "Tools/sync_themes.py")
    inputs.files(fileTree(File(rootProject.projectDir.parentFile, "Sources/NinebotDashCore/Themes")) {
        include("*.swift")
    })
    val resRoot = File(rootProject.projectDir.parentFile, "Sources/NinebotDashCore/Resources")
    if (resRoot.isDirectory) {
        inputs.files(fileTree(resRoot) {
            include("**/*.png")
        })
    }
    inputs.file(File(rootProject.projectDir.parentFile, "Tools/sync_themes.py"))
    outputs.file(file("core/src/main/kotlin/com/zyfzsi/ninebotdash/core/telemetry/GeneratedThemeRegistry.kt"))
    outputs.dir(file("app/src/main/java/com/zyfzsi/ninebotdash/renderer/generated"))
}

// Single-source WHATS_NEW.json -> Swift & Kotlin release highlights catalog
tasks.register<Exec>("syncWhatsNew") {
    group = "ninebotdash"
    description = "Sync WHATS_NEW.json into Android :core GeneratedWhatsNew.kt"
    workingDir = rootProject.projectDir.parentFile
    commandLine("python3", "Tools/sync_whats_new.py")
    inputs.file(File(rootProject.projectDir.parentFile, "WHATS_NEW.json"))
    inputs.file(File(rootProject.projectDir.parentFile, "Tools/sync_whats_new.py"))
    outputs.file(file("core/src/main/kotlin/com/zyfzsi/ninebotdash/core/whatsnew/GeneratedWhatsNew.kt"))
}
