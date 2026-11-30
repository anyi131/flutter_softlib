package com.soft.anyi

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest

/**
 * 主 Activity —— 提供原生「安装 APK」通道
 *
 * Flutter 侧调用 openFilex 走的是通用「查看文件」意图，系统会弹出
 * 「打开方式」选择器（MT管理器/阅读器等）。这里直接用 Android 的
 * PackageInstaller 意图，只有真正的安装器能响应，体验符合预期。
 */
class MainActivity : FlutterActivity() {

    private val channelName = "softlib/installer"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // ★ 1015：注册 QQ 登录原生桥接（自己实现，不依赖第三方插件）
        try {
            QQLoginBridge.register(this, flutterEngine.dartExecutor.binaryMessenger)
        } catch (e: Throwable) {
            android.util.Log.w("QQLoginBridge", "注册失败: ${e.message}")
        }

        // ★ 1020：设备能力通道（全局玻璃自动降级要读 SDK/内存）
        try {
            DeviceInfoBridge.register(flutterEngine.dartExecutor.binaryMessenger, this)
        } catch (e: Throwable) {
            android.util.Log.w("DeviceInfoBridge", "注册失败: ${e.message}")
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "installApk" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrEmpty()) {
                            result.error("INVALID_PATH", "文件路径为空", null)
                            return@setMethodCallHandler
                        }
                        try {
                            installApk(path)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("INSTALL_FAILED", e.message, null)
                        }
                    }
                    "canRequestPackageInstalls" -> {
                        val ok = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            packageManager.canRequestPackageInstalls()
                        } else true
                        result.success(ok)
                    }
                    "openInstallPermissionSettings" -> {
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                val i = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES)
                                i.data = Uri.parse("package:$packageName")
                                startActivity(i)
                            }
                            result.success(true)
                        } catch (e: Exception) {
                            // 兜底：打开应用详情页
                            try {
                                val i = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
                                i.data = Uri.parse("package:$packageName")
                                startActivity(i)
                                result.success(true)
                            } catch (e2: Exception) {
                                result.error("NO_SETTINGS", e2.message, null)
                            }
                        }
                    }
                    "getSignature" -> {
                        // 安全防护：读取自身 APK 签名证书的 MD5（供远程比对防重打包）
                        try {
                            val pi = packageManager.getPackageInfo(
                                packageName, android.content.pm.PackageManager.GET_SIGNING_CERTIFICATES
                            )
                            val sig = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                                pi.signingInfo!!.apkContentsSigners!![0]
                            } else {
                                @Suppress("DEPRECATION")
                                pi.signatures!![0]
                            }
                            val bytes: ByteArray = sig.toByteArray()
                            val md = MessageDigest.getInstance("MD5").digest(bytes)
                            result.success(md.joinToString("") { "%02x".format(it) })
                        } catch (e: Exception) {
                            result.error("SIGN_FAIL", e.message, null)
                        }
                    }
                    // ★ 1130：取当前安装包的真实路径（分享本体用）
                    //
                    // 为什么必须在原生侧取：/data/app 是 drwxrwx--x system system，
                    // 应用既不在 system 组、也没有遍历权限 —— 用 Dart 去 listSync()
                    // 会直接 Permission denied，所以「按包名扫描目录」这条路走不通。
                    // ApplicationInfo.sourceDir 是系统直接告诉我们的，零权限、零歧义。
                    "getApkPath" -> {
                        try {
                            val appInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                                packageManager.getApplicationInfo(
                                    packageName,
                                    android.content.pm.PackageManager.ApplicationInfoFlags.of(0)
                                )
                            } else {
                                @Suppress("DEPRECATION")
                                packageManager.getApplicationInfo(packageName, 0)
                            }
                            result.success(appInfo.sourceDir)
                        } catch (e: Exception) {
                            result.error("APK_PATH_FAIL", e.message, null)
                        }
                    }
                    // 一次返回路径 + 版本 + 大小，省得 Dart 侧再问 PackageInfo
                    "getApkInfo" -> {
                        try {
                            val appInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                                packageManager.getApplicationInfo(
                                    packageName,
                                    android.content.pm.PackageManager.ApplicationInfoFlags.of(0)
                                )
                            } else {
                                @Suppress("DEPRECATION")
                                packageManager.getApplicationInfo(packageName, 0)
                            }
                            val pi = packageManager.getPackageInfo(packageName, 0)
                            val f = File(appInfo.sourceDir)
                            result.success(
                                mapOf(
                                    "path" to appInfo.sourceDir,
                                    "versionName" to (pi.versionName ?: ""),
                                    "versionCode" to (if (Build.VERSION.SDK_INT >= 28)
                                        pi.longVersionCode else pi.versionCode.toLong()),
                                    "size" to f.length()
                                )
                            )
                        } catch (e: Exception) {
                            result.error("APK_INFO_FAIL", e.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /** 用系统安装器打开 APK */
    private fun installApk(path: String) {
        val file = File(path)
        if (!file.exists()) throw Exception("安装包不存在: $path")

        val uri: Uri = FileProvider.getUriForFile(
            this,
            "$packageName.flutter_downloader.provider",
            file
        )

        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        startActivity(intent)
    }

    // ★ 1015：把 QQ 授权结果转发给桥接（新版 Flutter 已无 PluginRegistry API）
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        try {
            QQLoginBridge.handleActivityResult(requestCode, resultCode, data)
        } catch (e: Throwable) {
            android.util.Log.w("QQLoginBridge", "onActivityResult: ${e.message}")
        }
        super.onActivityResult(requestCode, resultCode, data)
    }
}
