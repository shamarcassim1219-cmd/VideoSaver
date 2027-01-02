# Conservative R8/ProGuard rules for a release build: shrink and obfuscate third-party library code while
# keeping anything that is reached through reflection, a manifest reference, or a native/JNI boundary, so a
# normal release build keeps working exactly as before - just smaller and harder to read when decompiled.

# Flutter engine + generated plugin registrant (talks to native code via JNI; names must survive).
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }
-dontwarn io.flutter.embedding.**

# Our own Activity/Service/Provider classes: Android components named in AndroidManifest.xml must keep their
# exact class name to be found at runtime (MainActivity, PushService, ApkProvider, UnityAdsBridge's view factory).
-keep class com.shamar.videosaver.** { *; }

# Firebase Cloud Messaging (push notifications)
-keep class com.google.firebase.messaging.** { *; }
-dontwarn com.google.firebase.**

# Google Sign-In / Play Services (google_sign_in plugin)
-keep class com.google.android.gms.auth.** { *; }
-keep class com.google.android.gms.common.** { *; }
-keep class com.google.android.gms.signin.** { *; }
-dontwarn com.google.android.gms.**

# Unity Ads SDK
-keep class com.unity3d.ads.** { *; }
-keep class com.unity3d.services.** { *; }
-dontwarn com.unity3d.**

# Play Core (Flutter's deferred-components support references this even when unused)
-dontwarn com.google.android.play.core.**

# Parcelable / Serializable: the CREATOR field and serialization hooks are found by the platform via reflection,
# so they must keep their exact names or the app crashes passing data between Activities/Services.
-keepclassmembers class * implements android.os.Parcelable {
    static ** CREATOR;
}
-keepclassmembers class * implements java.io.Serializable {
    static final long serialVersionUID;
    private static final java.io.ObjectStreamField[] serialPersistentFields;
    private void writeObject(java.io.ObjectOutputStream);
    private void readObject(java.io.ObjectInputStream);
    java.lang.Object writeReplace();
    java.lang.Object readResolve();
}

# Enums: values()/valueOf() are looked up by name by some libraries.
-keepclassmembers enum * {
    public static **[] values();
    public static ** valueOf(java.lang.String);
}

# Keep annotations and generic signatures (needed by some reflection-based library code, e.g. Gson-style
# (de)serialization, Firebase).
-keepattributes *Annotation*, Signature, InnerClasses, EnclosingMethod

# Media3 (video cutter): R8 put code for Android 12 into methods that also run on older phones, and the app closed there.
-keep,allowshrinking,allowobfuscation class androidx.media3.** { *; }

# Zane Music: NewPipeExtractor runs small scripts with Rhino and reads messages with protobuf, both by names
-keep class org.mozilla.javascript.** { *; }
-keep class org.mozilla.classfile.ClassFileWriter
-dontwarn org.mozilla.javascript.**
-keepclassmembers class * extends com.google.protobuf.GeneratedMessageLite { <fields>; }
-dontwarn java.beans.**
-dontwarn javax.script.**
-dontwarn jdk.dynalink.**
-dontwarn com.google.re2j.**
-dontwarn org.jspecify.**

# the sheet with the Google accounts of the phone finds its provider by name
-keep class androidx.credentials.playservices.** { *; }
-keep class com.google.android.libraries.identity.googleid.** { *; }

# Game Mode: Shizuku starts GameShell by its name
-keep class rikka.shizuku.** { *; }
-keep class moe.shizuku.** { *; }
-dontwarn rikka.**
