import java.util.Properties

val localProperties = Properties()
val localPropertiesFile = rootProject.file("local.properties")
if (localPropertiesFile.isFile) {
    localPropertiesFile.inputStream().use { localProperties.load(it) }
}
val cachedEngine = providers.environmentVariable("WTTB_FLUTTER_MAVEN_CACHE")
    .orElse(localProperties.getProperty("wttb.flutterEngineRepository", ""))
    .get()

allprojects {
    repositories {
        if (cachedEngine.isNotBlank()) {
            maven {
                url = uri(cachedEngine)
                content { includeModule("io.flutter", "arm64_v8a_debug") }
            }
        }
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
