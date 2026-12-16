# Keep Kotlin & NinebotDash core/renderer/service symbols clean under R8
-keepattributes Signature,InnerClasses,EnclosingMethod,SourceFile,LineNumberTable
-keep class com.zyfzsi.ninebotdash.core.** { *; }
-keep class com.zyfzsi.ninebotdash.renderer.** { *; }
-keep class com.zyfzsi.ninebotdash.service.DashboardForegroundService { *; }
-keep class com.zyfzsi.ninebotdash.ui.MainActivity { *; }
-keep class com.zyfzsi.ninebotdash.BuildConfig { *; }
-dontwarn kotlin.Metadata
