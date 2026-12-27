# Google ML Kit (live translation, Translate.kt) finds its parts by creating
# these classes by name. Its own rule keeps the classes but, since Android
# Gradle plugin 9, no longer their constructors, so in release builds every
# translation call failed.
-keep class * implements com.google.firebase.components.ComponentRegistrar { <init>(); }
