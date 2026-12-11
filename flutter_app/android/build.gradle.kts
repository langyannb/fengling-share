allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

// Flutter 3.29+ 模板的 buildDir 重定向：flutter 工具在 <project>/build/app/outputs/flutter-apk
// 找 APK，没有这段就会报 "Gradle build failed to produce an .apk file"。
val newBuildDir: Directory =
    rootProject.layout.buildDirectory.dir("../../build").get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    project.layout.buildDirectory.value(newBuildDir.dir(project.name))
}

// AGP 9 删掉了 kotlinOptions，Java / Kotlin 的字节码目标统一在任务层设成 17。
gradle.projectsEvaluated {
    allprojects {
        tasks.withType<JavaCompile>().configureEach {
            sourceCompatibility = JavaVersion.VERSION_17.toString()
            targetCompatibility = JavaVersion.VERSION_17.toString()
        }
        tasks.withType<org.jetbrains.kotlin.gradle.tasks.KotlinCompile>().configureEach {
            compilerOptions {
                jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17)
            }
        }
    }
}
