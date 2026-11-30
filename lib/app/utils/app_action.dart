import 'package:flutter/material.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'package:get/get.dart';

import '../design/ui.dart';
import '../utils/err_text.dart';
import '../utils/toast_util.dart';
import '../design/kit.dart';
import '../design/lucide.dart';

/// 统一的操作反馈
///
/// ★ 1020（用户反馈「点击后没有加载动画，其他地方也是」）：
///   原来每个页面各自处理 loading，大部分异步操作**点完毫无反应**，
///   用户以为没按上，就反复点 → 重复提交 / 状态错乱。
///
///   这里提供三个语义化方法，全 App 统一使用：
///     · run()       —— 执行异步操作：自动显示 loading、成功提示、失败提示
///     · runQuiet()  —— 同上但不弹成功提示（适合刷新类）
///     · guard()     —— 只做防重复点击（快操作，不弹 loading）
class AppAction {
  AppAction._();

  static int _running = 0;

  /// 是否有操作在进行中
  static bool get isBusy => _running > 0;

  /// 执行一个异步操作（带加载动画 + 成功/失败提示）
  ///
  /// [loading] 加载文案，null 表示不显示加载层（极快的操作）
  /// [success] 成功提示，null 表示不提示
  static Future<T?> run<T>(
    Future<T> Function() action, {
    String? loading = '处理中…',
    String? success,
    String? failPrefix,
    VoidCallback? onError,
  }) async {
    if (_running > 0) return null; // 防重复
    _running++;
    if (loading != null) {
      EasyLoading.show(status: loading, maskType: EasyLoadingMaskType.clear);
    }
    try {
      final r = await action();
      if (loading != null) EasyLoading.dismiss();
      if (success != null) ToastUtil.success(success);
      return r;
    } catch (e) {
      if (loading != null) EasyLoading.dismiss();
      ToastUtil.error(
        failPrefix != null ? '$failPrefix：${ErrText.of(e)}' : ErrText.of(e),
      );
      onError?.call();
      return null;
    } finally {
      _running--;
    }
  }

  /// 执行但不弹成功提示（刷新、轮询类）
  static Future<T?> runQuiet<T>(
    Future<T> Function() action, {
    String? loading,
  }) => run<T>(action, loading: loading, success: null);

  /// 防重复点击的守卫
  ///
  /// 用于快速操作（切换开关、收藏）—— 不弹 loading，但避免连点。
  static Future<void> guard(Future<void> Function() action) async {
    if (_running > 0) return;
    _running++;
    try {
      await action();
    } finally {
      _running--;
    }
  }

  /// 包一次「提交/删除」类操作：自动 loading + 异常兜底 + 一定关闭 loading
  ///
  /// ★ 1020：后台大量删除/保存按钮原来是「点了没反应」或「异常后 loading 卡死」。
  ///   这个封装保证：
  ///     · 点击立刻有 loading
  ///     · 无论成功/失败/异常，loading 一定被关掉
  ///     · 失败自动 Toast 人话错误
  /// ★ 1130：加了防重入。原来连点两下会发两次请求（删除/提交都是幂等性不明），
  ///   而且两个请求的 finally 会先后把 loading 关掉 —— 后一个还在跑，遮罩已经没了。
  ///   [_actRunning] 用计数而不是布尔：只挡「同一个操作重入」，不挡并发的其它操作。
  static int _actRunning = 0;

  /// 是否有 [act] 正在执行（删除/提交类）
  static bool get actBusy => _actRunning > 0;

  static Future<bool> act(
    Future<void> Function() action, {
    String loading = '处理中…',
    String? success,
  }) async {
    if (_actRunning > 0) return false;
    _actRunning++;
    showLoading(loading);
    try {
      await action();
      if (success != null) ToastUtil.success(success);
      return true;
    } catch (e) {
      ToastUtil.error(ErrText.of(e));
      return false;
    } finally {
      _actRunning--;
      if (_actRunning == 0) hideLoading();
    }
  }

  /// 危险操作前的二次确认（删除、清空、踢出……）。
  ///
  /// ★ 1130：后台里同一件事有三种写法（有的有确认、有的点了就删），
  ///   这里收成一个，全部后台页统一用。
  ///
  /// 返回 true = 用户确认。没有可用的 context / 用户取消都返回 false。
  static Future<bool> confirm(
    String title,
    String message, {
    String okText = '删除',
    String cancelText = '取消',
    bool danger = true,
  }) async {
    final ctx = Get.context;
    if (ctx == null) return false;
    final ok = await showDialog<bool>(
      context: ctx,
      builder: (c) => AppDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(
          children: [
            Icon(
              danger ? Lz.alertCircle : Lz.info,
              color: danger ? C.danger : C.brand,
              size: 20,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
        content: Text(
          message,
          style: const TextStyle(fontSize: 13, height: 1.6),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(cancelText),
          ),
          FilledButton(
            style: danger
                ? FilledButton.styleFrom(backgroundColor: C.danger)
                : null,
            onPressed: () => Navigator.pop(c, true),
            child: Text(okText),
          ),
        ],
      ),
    );
    return ok == true;
  }

  /// 删除类操作的固定流程：确认 → 执行 → 成功才刷新。
  ///
  /// 失败不刷新 —— 服务器还删着呢，刷新了反而让人以为删掉了。
  static Future<bool> confirmRemove(
    String what,
    Future<void> Function() action, {
    String message = '删除后无法恢复，确定继续吗？',
    VoidCallback? onDone,
  }) async {
    final go = await confirm('删除$what', message);
    if (!go) return false;
    final ok = await act(action, loading: '删除中…', success: '已删除');
    if (ok) onDone?.call();
    return ok;
  }

  /// 手动控制（复杂场景）
  static void showLoading([String text = '处理中…']) {
    EasyLoading.show(status: text, maskType: EasyLoadingMaskType.clear);
  }

  static void hideLoading() {
    if (EasyLoading.isShow) EasyLoading.dismiss();
  }

  /// 通用错误弹窗（比 Toast 更醒目，用于关键失败）
  static void showError(String title, Object error, {String? hint}) {
    final ctx = Get.context;
    if (ctx == null) {
      ToastUtil.error(ErrText.of(error));
      return;
    }
    showDialog<void>(
      context: ctx,
      builder: (c) => AppDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(
          children: [
            const Icon(Lz.alertCircle, color: C.danger, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              ErrText.of(error),
              style: const TextStyle(fontSize: 13, height: 1.6),
            ),
            if (hint != null && hint.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                hint,
                style: TextStyle(fontSize: 11.5, height: 1.5, color: c.t3),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }
}
