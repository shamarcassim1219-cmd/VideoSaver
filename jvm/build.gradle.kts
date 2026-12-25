plugins { java; application }
java { toolchain { languageVersion = JavaLanguageVersion.of(17) } }
repositories { mavenCentral(); google(); maven("https://jitpack.io") }
dependencies { implementation("com.github.teamnewpipe:NewPipeExtractor:v0.27.1") }
application { mainClass = "T" }
