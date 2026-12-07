# ---- Vidro R8 / obfuscation rules ----
# The app's own code (com.shamar.videosaver.**) is renamed and shrunk so a decompiled APK is hard to read.
# The libraries below use reflection or native code, so they must be kept whole.

-optimizationpasses 5
-dontusemixedcaseclassnames
-allowaccessmodification
-repackageclasses ''
-renamesourcefileattribute SourceFile
-keepattributes Signature,InnerClasses,EnclosingMethod,*Annotation*

# native methods and the classes that declare them
-keepclasseswithmembernames,includedescriptorclasses class * { native <methods>; }

# enums, parcelables, serializables
-keepclassmembers enum * { public static **[] values(); public static ** valueOf(java.lang.String); }
-keepclassmembers class * implements android.os.Parcelable { public static final ** CREATOR; }

# JavaScript bridge (@JavascriptInterface methods are called by name from the WebView)
-keepclassmembers class * { @android.webkit.JavascriptInterface <methods>; }

# ---- yt-dlp / ffmpeg / aria2c (youtubedl-android): native + reflection + unpacks python ----
-keep class com.yausername.** { *; }
-dontwarn com.yausername.**

# ---- NewPipe extractor + its helpers (Rhino runs YouTube JS by reflection, jsoup, nanojson) ----
-keep class org.schabi.newpipe.extractor.** { *; }
-keep class org.mozilla.javascript.** { *; }
-keep class org.mozilla.classfile.** { *; }
-keep class com.grack.nanojson.** { *; }
-keep class org.jsoup.** { *; }
-dontwarn org.schabi.newpipe.extractor.**
-dontwarn org.mozilla.javascript.**
-dontwarn org.jsoup.**

# ---- Firebase Cloud Messaging ----
-keep class com.google.firebase.** { *; }
-keep class com.google.android.gms.** { *; }
-dontwarn com.google.firebase.**
-dontwarn com.google.android.gms.**

# ---- Unity Ads ----
-keep class com.unity3d.** { *; }
-dontwarn com.unity3d.**

# desugar
-dontwarn java.lang.invoke.**
-dontwarn build.IgnoreJava8API
