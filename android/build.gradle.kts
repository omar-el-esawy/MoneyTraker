import com.android.build.gradle.BaseExtension
import com.android.build.gradle.LibraryExtension
import org.gradle.kotlin.dsl.configure
import org.jetbrains.kotlin.gradle.dsl.JvmTarget
import org.jetbrains.kotlin.gradle.tasks.KotlinCompile

allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory = rootProject.layout.buildDirectory.dir("../../build").get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}

subprojects {
    afterEvaluate {
        if (!plugins.hasPlugin("com.android.library")) return@afterEvaluate
        val library = extensions.findByType(BaseExtension::class.java) ?: return@afterEvaluate
        val required = rootProject.project(":app")
            .extensions.findByType(BaseExtension::class.java)
            ?.compileSdkVersion
            ?.removePrefix("android-")
            ?.substringBefore(".")
            ?.toIntOrNull()
            ?: 36
        val current = library.compileSdkVersion
            ?.removePrefix("android-")
            ?.substringBefore(".")
            ?.toIntOrNull()
        if (current != null && current < required) {
            library.compileSdkVersion(required)
        }
    }
}

subprojects {
    if (name == "telephony") {
        plugins.withId("com.android.library") {
            extensions.configure<LibraryExtension>("android") {
                // Namespace required by AGP 8+ for library modules.
                namespace = "com.shounakmulay.telephony"
                // AGP 9 compiles this module's Java as 11. Keep that explicit.
                compileOptions {
                    sourceCompatibility = JavaVersion.VERSION_11
                    targetCompatibility = JavaVersion.VERSION_11
                }
            }
        }
        // The plugin still asks Kotlin for Java 8. Match it to the Java compiler
        // after the plugin's own build script has run.
        afterEvaluate {
            tasks.withType<KotlinCompile>().configureEach {
                compilerOptions {
                    jvmTarget.set(JvmTarget.JVM_11)
                }
            }
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
