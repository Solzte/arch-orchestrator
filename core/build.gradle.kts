// =============================================================================
//  Arch-Orchestrator :: Core — Gradle build definition (Kotlin DSL)
// =============================================================================

plugins {
    application
    id("com.gradleup.shadow") version "8.3.5"
}

group = "com.archorchestrator"
version = providers.environmentVariable("APP_VERSION").orElse("1.0.0").get()

java {
    toolchain {
        languageVersion.set(JavaLanguageVersion.of(21))
    }
}

repositories {
    mavenCentral()
}

dependencies {
    // ----- Database -----
    implementation("org.mariadb.jdbc:mariadb-java-client:3.4.1")
    implementation("com.zaxxer:HikariCP:6.0.0")

    // ----- Cache / Pub-Sub -----
    implementation("io.lettuce:lettuce-core:6.4.0.RELEASE")

    // ----- Logging -----
    implementation("org.slf4j:slf4j-api:2.0.13")
    implementation("ch.qos.logback:logback-classic:1.5.6")

    // ----- Tests -----
    testImplementation(platform("org.junit:junit-bom:5.10.2"))
    testImplementation("org.junit.jupiter:junit-jupiter")
}

application {
    mainClass.set("com.archorchestrator.core.Application")
}

tasks.withType<JavaCompile>().configureEach {
    options.encoding = "UTF-8"
    options.release.set(21)
}

tasks.test {
    useJUnitPlatform()
}

tasks.shadowJar {
    archiveClassifier.set("all")
    mergeServiceFiles()
    manifest {
        attributes(
            mapOf(
                "Main-Class" to "com.archorchestrator.core.Application",
                "Implementation-Title" to project.name,
                "Implementation-Version" to project.version
            )
        )
    }
}

tasks.named("build") {
    dependsOn(tasks.shadowJar)
}
