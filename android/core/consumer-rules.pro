# Modelos do kotlinx.serialization (os serializadores gerados ficam com as classes).
-keepattributes *Annotation*, InnerClasses
-dontnote kotlinx.serialization.**
-keepclassmembers class kotlinx.serialization.json.** { *** Companion; }
-keepclasseswithmembers class kotlinx.serialization.json.** { kotlinx.serialization.KSerializer serializer(...); }
-keep,includedescriptorclasses class net.orvya.**$$serializer { *; }
-keepclassmembers class net.orvya.** { *** Companion; }
-keepclasseswithmembers class net.orvya.** { kotlinx.serialization.KSerializer serializer(...); }
