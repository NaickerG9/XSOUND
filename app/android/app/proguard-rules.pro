# Flutter wrapper
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }
-keep class io.flutter.embedding.** { *; }

# audio_service / just_audio
-keep class com.ryanheise.** { *; }
-dontwarn com.ryanheise.**

# Mantener clases Kotlin/Android usadas por reflexión
-keepattributes *Annotation*
-keepattributes SourceFile,LineNumberTable
-keep class com.xsound.xsound.** { *; }

# Evitar que R8 elimine métodos usados por el canal de plataforma
-keepclassmembers class * {
    @android.webkit.JavascriptInterface <methods>;
}

# Flutter deferred components (no usados, pero R8 los referencia)
-dontwarn com.google.android.play.core.**
-keep class com.google.android.play.core.** { *; }
