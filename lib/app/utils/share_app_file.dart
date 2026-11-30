import 'dart:io';
import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:share_plus/share_plus.dart';

/// ★ 1130：分享「本体」—— 把当前安装的这个 APK 以文件形式分享出去。
///
/// 以前「分享本体」发出去的其实只是一段文字（软件名 + 网址 + 邀请码），
/// 用户以为能把装好的 App 直接发给朋友，实际拿到的是几句话。这里改成
/// 直接把正在运行的 APK 本体作为附件分享，文字只作为附言。
///
/// ## 安装包从哪来
///
/// 应用自己的安装包在 `/data/app/…/base.apk`。找法按可靠性分三层：
///
/// 1. **共享目录兜底**：App 更新时下载的安装包本来就会落在
///    `/sdcard/安逸软件汇/softlib_update_*.apk`（见 ShareAppFile 调用方的
///    更新流程），这个位置任何应用都能读，最稳。版本对得上就直接用。
/// 2. **`/data/app` 扫描**：标准位置，绝大多数 ROM 对自己的应用目录是放行的。
/// 3. 都拿不到 → 返回 null，调用方退回纯文字分享。
///
/// 复制到缓存目录再分享是必须的：`/data/app` 下的文件别的应用没有读权限，
/// 直接丢给系统分享面板，接收方拿到的是一个读不了的文件。
class ShareAppFile {
  ShareAppFile._();

  /// 正在复制/分享时置位，防连点把几十兆的包复制好几遍。
  static bool _busy = false;
  static bool get busy => _busy;

  /// 分享当前安装包 + [text] 附言。
  ///
  /// 返回 true 表示确实把 APK 分享出去了；false 表示没找到安装包，
  /// 调用方应自行退回文字分享。
  static Future<bool> share({
    required String text,
    String? subject,
    /// 分享出去的 APK 文件名（不含扩展名）。传后台配置的软件名，
    /// 接收方在微信/QQ 里看到的就是「安逸软件汇-3.11.12.apk」而不是
    /// 「com.soft.anyi-3.11.12.apk」。留空则用包名。
    String? shareName,
    Rect? origin,
  }) async {
    if (!Platform.isAndroid) return false;
    // 连点时直接返回，别排队复制同一个文件
    if (_busy) return true;
    _busy = true;
    try {
      final apk = await findSelfApk(shareName: shareName);
      if (apk == null) return false;
      await SharePlus.instance.share(
        ShareParams(
          text: text,
          subject: subject,
          files: [
            XFile(
              apk.path,
              mimeType: 'application/vnd.android.package-archive',
            ),
          ],
          sharePositionOrigin: origin,
        ),
      );
      return true;
    } catch (e) {
      debugPrint('[share] 分享安装包失败: $e');
      return false;
    } finally {
      _busy = false;
    }
  }

  /// 找到本应用安装包（必要时复制到缓存目录），返回可分享的文件。
  ///
  /// 找不到返回 null —— 调用方据此决定是否退回文字分享。
  static Future<File?> findSelfApk({String? shareName}) async {
    final info = await PackageInfo.fromPlatform();
    final pkg = info.packageName;
    if (pkg.isEmpty) return null;
    final version = info.version;

    // 优先问原生：ApplicationInfo.sourceDir 是系统直接给的路径，
    // 不需要任何权限。共享目录 / 目录扫描都只是没有原生通道时的兜底。
    final src = await _nativeApk() ??
        _fromSharedStorage(pkg, version) ??
        _scanDataApp(pkg, version);
    if (src == null) return null;

    // 已经在缓存里且大小一致 → 直接复用，别每次都拷几十兆
    final cache = Directory('${Directory.systemTemp.path}/share_apk');
    final target = File('${cache.path}/${_fileName(pkg, version, shareName)}');
    try {
      if (target.existsSync() && target.lengthSync() == src.lengthSync()) {
        return target;
      }
    } catch (_) {}

    if (!cache.existsSync()) {
      try {
        cache.createSync(recursive: true);
      } catch (e) {
        debugPrint('[share] 建缓存目录失败: $e');
      }
    }

    // 源文件在可读目录（共享存储）时本来可以不复制，但那样文件名就是
    // softlib_update_1792xxx.apk，收件方看不懂。传了 shareName 就复制一份
    // 改成「安逸软件汇-3.11.12.apk」—— 同一存储卷内的拷贝，很快。
    // 缓存命中时上面的大小比对已提前返回。
    if (!_needsCopy(src.path) && shareName == null) return src;

    try {
      await src.copy(target.path);
      return target;
    } catch (e) {
      debugPrint('[share] 拷贝安装包失败: $e');
      return null;
    }
  }

  /// 分享出去的 APK 文件名。
  ///
  /// 优先用后台配的软件名（「安逸软件汇-3.11.12.apk」），接收方一眼看得懂；
  /// 没配或名字里有非法字符时退回包名（「com.soft.anyi-3.11.12.apk」）。
  static String _fileName(String pkg, String version, String? shareName) {
    final raw = (shareName ?? '').trim();
    // 去掉文件系统不认的字符，并压缩连续空白
    final safe = raw
        .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final stem = safe.isEmpty ? pkg : safe;
    return version.isEmpty ? '$stem.apk' : '$stem-$version.apk';
  }

  /// `/data/app` 下的文件别的应用读不到，必须复制；共享存储的可直接用。
  static bool _needsCopy(String path) =>
      path.startsWith('/data/') || path.startsWith('/system/');

  /// 第 0 层：问原生侧要 `ApplicationInfo.sourceDir`。
  ///
  /// ★ 1130：为什么必须走原生 —— `/data/app` 的权限是 `drwxrwx--x system system`，
  ///   应用既不在 system 组、也没有遍历权限，Dart 侧 `listSync()` 直接
  ///   Permission denied。也就是说「按包名扫 /data/app」这条路在真机上根本走不通，
  ///   只能由系统告诉我们自己的安装包在哪。
  static Future<File?> _nativeApk() async {
    const ch = MethodChannel('softlib/installer');
    try {
      final r = await ch.invokeMethod<Map<dynamic, dynamic>>('getApkInfo');
      final path = (r?['path'] ?? '').toString();
      if (path.isEmpty) return null;
      final f = File(path);
      if (!f.existsSync()) return null;
      debugPrint('[share] 原生返回安装包: $path (${f.lengthSync()} B)');
      return f;
    } catch (e) {
      // 通道不可用（单元测试 / 老版本原生层）：返回 null 走兜底
      debugPrint('[share] 原生取安装包失败，走兜底: $e');
      return null;
    }
  }

  /// 第 1 层：更新流程下载过的安装包（/sdcard/<目录名>/softlib_update_*.apk）。
  ///
  /// 只在版本号对得上时才用 —— 旧版本的包发出去，朋友装完还得再更新一次。
  static File? _fromSharedStorage(String pkg, String version) {
    if (version.isEmpty) return null;
    for (final root in const ['/storage/emulated/0', '/sdcard']) {
      final dir = Directory(root);
      if (!dir.existsSync()) continue;
      final hits = <File>[];
      try {
        for (final e in dir.listSync(followLinks: false)) {
          if (e is! Directory) continue;
          final name = e.path.split('/').last;
          // 下载目录名可能被后台改过，凡是 softlib_update / anyi-v 前缀的都看
          if (!_looksLikeOurDir(name)) continue;
          try {
            for (final f in e.listSync(followLinks: false)) {
              if (f is! File) continue;
              final fn = f.path.split('/').last;
              if (!fn.endsWith('.apk')) continue;
              if (!fn.contains(version)) continue;
              hits.add(f);
            }
          } catch (_) {}
        }
      } catch (_) {}
      if (hits.isNotEmpty) {
        // 越大越可能是完整包（分卷/补丁包通常更小）
        hits.sort((a, b) {
          try {
            return b.lengthSync().compareTo(a.lengthSync());
          } catch (_) {
            return 0;
          }
        });
        return hits.first;
      }
    }
    return null;
  }

  static bool _looksLikeOurDir(String name) =>
      name.contains('安逸') ||
      name.contains('softlib') ||
      name.contains('anyi');

  /// 第 3 层（兜底）：`/data/app/~~随机串==/包名-随机串==/base.apk`。
  ///
  /// 现实中基本用不上 —— `/data/app` 不允许应用列目录（Permission denied），
  /// 但个别 ROM 会放开，留着不亏；而且万一哪天原生通道没注册，这是唯一的退路。
  static File? _scanDataApp(String pkg, String version) {
    final candidates = <File>[];
    for (final rootPath in const ['/data/app', '/data/app-private']) {
      final root = Directory(rootPath);
      if (!root.existsSync()) continue;
      try {
        for (final e in root.listSync(followLinks: false)) {
          if (e is! Directory) continue;
          _walk(e, pkg, candidates, 2);
        }
      } catch (e) {
        // 某些 ROM 不给读，正常，走下一层兜底
        debugPrint('[share] 读 $rootPath 失败: $e');
      }
    }
    if (candidates.isEmpty) return null;
    // 路径带版本号的优先（同包可能存在多份）
    if (version.isNotEmpty) {
      for (final f in candidates) {
        if (f.path.contains('-$version')) return f;
      }
    }
    return candidates.first;
  }

  static void _walk(Directory dir, String pkg, List<File> out, int depth) {
    if (depth < 0) return;
    final base = dir.path.split('/').last;
    if (base.startsWith('$pkg-') || base == pkg) {
      final apk = File('${dir.path}/base.apk');
      try {
        if (apk.existsSync()) {
          out.add(apk);
          return;
        }
      } catch (_) {}
    }
    if (depth == 0) return;
    try {
      for (final e in dir.listSync(followLinks: false)) {
        if (e is Directory) _walk(e, pkg, out, depth - 1);
      }
    } catch (_) {}
  }

  /// 清掉上次分享留下的缓存副本（App 启动时调一次即可，别堆在缓存里）。
  static Future<void> cleanCache() async {
    final cache = Directory('${Directory.systemTemp.path}/share_apk');
    if (!cache.existsSync()) return;
    try {
      for (final e in cache.listSync()) {
        try {
          e.deleteSync(recursive: true);
        } catch (_) {}
      }
    } catch (_) {}
  }
}
