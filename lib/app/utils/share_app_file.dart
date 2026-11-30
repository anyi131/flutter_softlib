import 'dart:io';
import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:share_plus/share_plus.dart';

/// ★ 1130：分享「本体」—— 把当前安装的这个 APK 以文件形式分享出去。
///
/// 以前「分享本体」发出去的其实只是一段文字（软件名 + 网址 + 邀请码），
/// 用户点了以为能把装好的 App 直接发给朋友，实际拿到的是几句话。这里改成
/// 直接把正在运行的 APK 本体作为附件分享，文字只作为附言。
///
/// APK 的位置：Android 里所有应用自己的安装包都在
/// `/data/app/…/base.apk`，通过 `ApplicationInfo.sourceDir` 拿到。插件层没有
/// 这个 API，这里按「包名 + 版本」在 `/data/app` 下找，找到就复制一份到缓存目录
/// 再分享（直接分享 /data/app 下的文件，别的应用没有读权限）。
///
/// 找不到（非 Android、装了分卷/克隆、被系统隐藏）就返回 false，由调用方
/// 退回纯文字分享，别让用户点了没反应。
class ShareAppFile {
  ShareAppFile._();

  /// 正在复制/分享时置位，防连点把几百兆的文件复制好几遍。
  static bool _busy = false;
  static bool get busy => _busy;

  /// 分享当前安装包 + [text] 附言。
  ///
  /// 返回 true 表示确实把 APK 分享出去了；false 表示没找到安装包，
  /// 调用方应自行退回文字分享。
  static Future<bool> share({
    required String text,
    String? subject,
    Rect? origin,
  }) async {
    if (!Platform.isAndroid) return false;
    if (_busy) return true;
    _busy = true;
    try {
      final apk = await findSelfApk();
      if (apk == null) return false;
      await SharePlus.instance.share(
        ShareParams(
          text: text,
          subject: subject,
          files: [XFile(apk.path, mimeType: 'application/vnd.android.package-archive')],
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

  /// 找到本应用安装包并复制到缓存目录，返回可分享的副本。找不到返回 null。
  static Future<File?> findSelfApk() async {
    final info = await PackageInfo.fromPlatform();
    final pkg = info.packageName;
    if (pkg.isEmpty) return null;

    final found = _scan(pkg, info.version);
    if (found == null) return null;

    final cache = Directory(
      '${Directory.systemTemp.path}/share_apk',
    );
    if (!cache.existsSync()) cache.createSync(recursive: true);
    final target = File('${cache.path}/$pkg-${info.version}.apk');

    // 同版本已经复制过就直接用，别每次都拷几十兆。
    try {
      if (target.existsSync() && target.lengthSync() == found.lengthSync()) {
        return target;
      }
    } catch (_) {}

    try {
      await found.copy(target.path);
      return target;
    } catch (e) {
      debugPrint('[share] 拷贝安装包失败: $e');
      return null;
    }
  }

  /// 在 /data/app 下按包名找 base.apk。
  ///
  /// 目录形如 `/data/app/~~随机串==/com.soft.anyi-随机串==/base.apk`。
  /// 先按「含包名的目录」筛，再优先挑版本号对得上的。
  static File? _scan(String pkg, String version) {
    final roots = <Directory>[
      Directory('/data/app'),
      Directory('/data/app-private'),
    ];
    final candidates = <File>[];
    for (final root in roots) {
      if (!root.existsSync()) continue;
      try {
        for (final e in root.listSync(followLinks: false)) {
          if (e is! Directory) continue;
          // /data/app/~~xxx==/pkg-yyy==/
          _walk(e, pkg, candidates, 2);
        }
      } catch (_) {
        // 某些目录没权限，跳过
      }
    }
    if (candidates.isEmpty) return null;
    // 路径里带版本号的优先（split 安装时会有多个）
    for (final f in candidates) {
      if (version.isNotEmpty && f.path.contains('-$version')) return f;
    }
    return candidates.first;
  }

  static void _walk(Directory dir, String pkg, List<File> out, int depth) {
    if (depth < 0) return;
    final base = dir.path.split('/').last;
    if (base.startsWith('$pkg-') || base == pkg) {
      final apk = File('${dir.path}/base.apk');
      if (apk.existsSync()) {
        out.add(apk);
        return;
      }
    }
    if (depth == 0) return;
    try {
      for (final e in dir.listSync(followLinks: false)) {
        if (e is Directory) _walk(e, pkg, out, depth - 1);
      }
    } catch (_) {}
  }
}
