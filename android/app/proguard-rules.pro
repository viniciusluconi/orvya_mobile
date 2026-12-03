# Orvya: modelos do kotlinx.serialization e o OkHttp.
-keepattributes *Annotation*, InnerClasses, Signature, EnclosingMethod
-keep,includedescriptorclasses class net.orvya.**$$serializer { *; }
-keepclassmembers class net.orvya.** { *** Companion; }
-keepclasseswithmembers class net.orvya.** { kotlinx.serialization.KSerializer serializer(...); }
-dontwarn okhttp3.internal.platform.**
-dontwarn org.conscrypt.**
-dontwarn org.bouncycastle.**
-dontwarn org.openjsse.**
