# ===== 阿里云号码认证（一键登录）=====
# 授权页 com.mobile.auth.gatewayauth.LoginAuthActivity 的 onCreate 是 native 方法，
# native 层通过 JNI 回调父类 androidx 的 onCreate(savedInstanceState)。
# release 构建会跑 R8，把 androidx.appcompat.app.AppCompatActivity 等重命名成 h.j 之类的名字，
# native 层按原类名/方法名回调就会失败 → 没人调用 super.onCreate() →
# 系统抛 SuperNotCalledException 直接闪退（debug 不跑 R8，所以只在正式包复现）。
# 这里把 Activity 继承链整条保住（类名 + 方法名都不动）。
-keep class androidx.appcompat.app.AppCompatActivity { *; }
-keep class androidx.appcompat.app.AppCompatDelegate { *; }
-keep class androidx.fragment.app.FragmentActivity { *; }
-keep class androidx.activity.ComponentActivity { *; }
-keep class androidx.core.app.ComponentActivity { *; }

# SDK 的 AAR 自带了 -keep class com.mobile.auth.** {*;} 之类的 consumer 规则，
# 这里再显式声明一次，避免依赖传递规则被裁剪。
-keep class com.mobile.auth.** { *; }
-keep class com.nirvana.** { *; }
-keepattributes Exceptions,InnerClasses,Signature,Deprecated,*Annotation*,EnclosingMethod
