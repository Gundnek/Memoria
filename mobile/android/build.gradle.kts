fun indexOfBytes(haystack: ByteArray, needle: ByteArray, from: Int): Int {
    if (needle.isEmpty() || haystack.size < needle.size) return -1
    outer@ for (i in from..haystack.size - needle.size) {
        for (j in needle.indices) {
            if (haystack[i + j] != needle[j]) continue@outer
        }
        return i
    }
    return -1
}

allprojects {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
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
    // Pin mmkv_android's dynamic [2.4.3, 2.5) range for reproducible builds.
    configurations.configureEach {
        resolutionStrategy.force("com.tencent:mmkv:2.4.3")
    }
}

subprojects {
    afterEvaluate {
        val targetCompat: (() -> String)? = when (val ext = extensions.findByName("android")) {
            is com.android.build.api.dsl.ApplicationExtension -> {
                ext.compileSdk = 36
                ext.buildToolsVersion = "36.0.0"
                if (ext.namespace == null) {
                    ext.namespace = project.group.toString()
                }
                ({ ext.compileOptions.targetCompatibility.toString() })
            }
            is com.android.build.api.dsl.LibraryExtension -> {
                ext.compileSdk = 36
                ext.buildToolsVersion = "36.0.0"
                if (ext.namespace == null) {
                    ext.namespace = project.group.toString()
                }
                if (project.name == "jni") {
                    ext.defaultConfig.externalNativeBuild.cmake {
                        cFlags.add("-g0")
                        arguments.add("-DCMAKE_SHARED_LINKER_FLAGS=-Wl,--build-id=none")
                    }
                }
                ({ ext.compileOptions.targetCompatibility.toString() })
            }
            else -> null
        }
        if (targetCompat != null) {
            tasks.withType<org.jetbrains.kotlin.gradle.tasks.KotlinCompile>().configureEach {
                compilerOptions.jvmTarget.set(
                    project.provider {
                        org.jetbrains.kotlin.gradle.dsl.JvmTarget.fromTarget(targetCompat())
                    },
                )
            }
        }
    }
}

// sherpa_onnx bundles its own onnxruntime 1.28.2 while flutter_onnxruntime
// pulls onnxruntime-android 1.28.0 from Maven. Both are libonnxruntime.so but
// their ELF symbol versions differ (VERS_1.28.2 vs VERS_1.28.0), so they can't
// share one file. Rename sherpa's copy and patch the equal-length SONAME /
// DT_NEEDED strings in its intermediate jni libs so both runtimes coexist.
subprojects {
    if (!name.startsWith("sherpa_onnx_android_")) return@subprojects
    tasks.matching { it.name.startsWith("copy") && it.name.contains("JniLibs") }.configureEach {
        doLast {
            val oldName = "libonnxruntime.so"
            val newName = "libonnx_sherpa.so"
            val oldBytes = oldName.toByteArray(Charsets.US_ASCII)
            val newBytes = newName.toByteArray(Charsets.US_ASCII)
            require(oldBytes.size == newBytes.size) { "rename must keep ELF string lengths" }
            fun patchFile(file: java.io.File) {
                val bytes = file.readBytes()
                var changed = false
                var start = 0
                while (true) {
                    val idx = indexOfBytes(bytes, oldBytes, start)
                    if (idx < 0) break
                    System.arraycopy(newBytes, 0, bytes, idx, newBytes.size)
                    changed = true
                    start = idx + newBytes.size
                }
                if (changed) file.writeBytes(bytes)
            }
            outputs.files.forEach { out ->
                out.walkTopDown().filter { it.isFile && it.name.endsWith(".so") }.forEach { file ->
                    if (file.name == oldName) {
                        patchFile(file)
                        val renamed = java.io.File(file.parentFile, newName)
                        if (renamed.exists()) renamed.delete()
                        file.renameTo(renamed)
                    } else if (file.name.startsWith("libsherpa-onnx-")) {
                        patchFile(file)
                    }
                }
            }
        }
    }
}

subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
