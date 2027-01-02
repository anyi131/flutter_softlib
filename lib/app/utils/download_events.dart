import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' as svc;
import 'package:flutter_downloader/flutter_downloader.dart';

import '../api/soft_service.dart';
import '../database/database.dart' as db;
import '../database/tables/download_task_table.dart';
import '../pages/app_details/app_details_logic.dart';
import 'sys_notify.dart';

/// ★ v332：全局下载事件监听 —— 补「离开详情页后下载完成没人接」的洞
///
/// 背景（01-02 排查结论）：
///   · `FlutterDownloader.registerCallback` 原来只在 `AppDetailsLogic.onInit`
///     注册（全项目唯一处）。而详情页控制器是 `Get.lazyPut(fenix: true)` →
///     一退出详情页就被 GetX 销毁，`_progressTimer` cancel、端口 close。
///   · 于是「详情页不在时下载完成」没有任何接收方：不弹完成提示、
///     不发系统通知、不上报成功；用户回到 App 也看不到反馈。
///   · IsolateNameServer 一个名字只能绑一个端口，详情页进出时还会
///     `removePortNameMapping` 再绑自己的 → 全局监听必须用**另一个名字**。
///
/// 做法：
///   · main.dart 启动时 `DownloadEvents.init()`（端口名 `softlib_downloader_events`）
///   · 回调入口 `DownloadEvents.callback` 同时往「详情页端口」和「全局端口」发事件
///   · 全局这边只在**详情页不在**（或详情页那路没接管）时才补动作：
///     发系统通知 + 上报结果，避免和详情页的 `_onDownloadComplete` 重复
class DownloadEvents {
  DownloadEvents._();

  /// 全局端口名（详情页用的是 app_details_downloader_send_port）
  static const String portName = 'softlib_downloader_events';

  static final ReceivePort _port = ReceivePort();
  static bool _ready = false;

  /// 已处理过的 taskId（后台只在详情页不在时干活，这里防重入）
  static final Set<String> _handled = <String>{};

  /// AppDatabase 由 main.dart 注入（本文件不直接依赖 Get 容器里的 db）
  static db.AppDatabase? Function() database = () => null;

  static void init() {
    if (_ready) return;
    _ready = true;
    try {
      svc.IsolateNameServer.removePortNameMapping(portName);
      svc.IsolateNameServer.registerPortWithName(_port.sendPort, portName);
      _port.listen(_onEvent);
    } catch (e) {
      debugPrint('[DownloadEvents] init: $e');
    }
  }

  /// FlutterDownloader 的回调入口（后台 isolate 调用 → 必须 vm:entry-point）。
  /// 同时转发给详情页端口与全局端口。
  @pragma('vm:entry-point')
  static void callback(String id, int status, int progress) {
    try {
      final SendPort? s1 = svc.IsolateNameServer.lookupPortByName(
        'app_details_downloader_send_port',
      );
      s1?.send([id, status, progress]);
    } catch (_) {}
    try {
      final SendPort? s2 = svc.IsolateNameServer.lookupPortByName(portName);
      s2?.send([id, status, progress]);
    } catch (_) {}
  }

  /// 这条事件是否由详情页接管（＝页面在且在看这个任务）。
  /// 用详情页维护的静态标记（onInit 置 true / onClose 置 false）——
  /// 比 Get.isRegistered 准：lazyPut 注册的控制器退出路由后状态可能还在。
  /// ★ 还要比对 taskId：用户在 A 详情页时 B 在后台下完，
  ///   页面那条路会 return 掉 → 必须由全局兜底（页面会把这类事件再转给全局）。
  static bool _handledByDetailPage(String id) {
    try {
      return AppDetailsLogic.detailPageActive &&
          AppDetailsLogic.detailTaskId == id;
    } catch (_) {
      return false;
    }
  }

  static void _onEvent(dynamic data) {
    try {
      if (data is! List || data.length < 3) return;
      final id = data[0]?.toString() ?? '';
      final status = data[1] is int ? data[1] as int : 0;
      if (id.isEmpty) return;
      // 3 = complete, 4 = failed
      if (status != 3 && status != 4) return;
      // 详情页在管这个任务时由页面自己处理，避免重复弹窗/重复上报；
      // 这时**不记入 _handled**，页面退出后同一任务再有事件仍能兜底
      if (_handledByDetailPage(id)) return;
      if (_handled.contains(id)) return;
      _handled.add(id);
      if (_handled.length > 200) _handled.clear();
      unawaited(_handle(status == 3, id));
    } catch (e) {
      debugPrint('[DownloadEvents] event: $e');
    }
  }

  static Future<void> _handle(bool ok, String taskId) async {
    String appName = '';
    String appIdStr = '';
    try {
      final d = database();
      if (d != null) {
        final row = await DownloadTaskDao(d).queryDownloadTaskByTaskId(taskId);
        if (row != null) {
          appName = row.appName;
          appIdStr = row.appId;
        }
      }
    } catch (e) {
      debugPrint('[DownloadEvents] query: $e');
    }
    if (ok) {
      try {
        SysNotify.show(
          title: '下载完成',
          body: '${appName.isNotEmpty ? appName : '安装包'} 已下载完成，可回到应用内安装',
        );
      } catch (_) {}
    }
    try {
      await SoftService.instance.reportDownloadResult(
        appId: int.tryParse(appIdStr) ?? 0,
        title: appName,
        ok: ok,
        errCode: ok ? '' : 'DL_BG_FAIL',
        error: ok ? '' : '[后台失败] 下载任务在应用后台时失败（页面不在，已由全局监听记录）',
      );
    } catch (_) {}
  }
}
