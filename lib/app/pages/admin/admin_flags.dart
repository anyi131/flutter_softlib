/// 后台开关字段的统一解析。
///
/// ## 为什么要有这个文件
///
/// 后台配置的开关在接口里可能是 `int`（1/0）、`bool`、字符串 `"1"`/`"true"`，
/// 也可能**某个版本直接不返回这个字段**。项目里原来的写法是：
///
/// ```dart
/// rechargeOn = '${cfg['recharge_on']}' != '0';
/// ```
///
/// 字段缺失时 `'${null}'` 得到字符串 `"null"`，而 `"null" != '0'` 为真 ——
/// 界面显示「已开启」。真正要命的是保存端会无条件写回：
///
/// ```dart
/// 'recharge_on': rechargeOn ? 1 : 0,
/// ```
///
/// 于是管理员只是改了别的字段、顺手点一次保存，**充值入口就被静默关掉了**。
/// （`pay_notify_on` 历史上就这么丢过一次，见 splash 页的 1015 注释。）
///
/// 所以统一成两条规矩：
/// 1. **读**：用 [flagOn] / [flagValue]，缺省值由调用方显式给出；
/// 2. **写**：用 [flagOf]，返回 `null` 表示「服务端本来就没有这个字段，
///    别替他写」，保存时把 null 剔掉即可（见 [dropNulls]）。
class AdminFlags {
  AdminFlags._();

  /// 解析成 bool。[dft] 是字段缺失时的默认值，**必须显式传**。
  ///
  /// 认得的真值：`true` / `1` / `"1"` / `"true"`（不分大小写）/ `"on"`。
  /// 认得的假值：`false` / `0` / `"0"` / `"false"` / `"off"` / `""`。
  static bool flagOn(Map cfg, String key, {required bool dft}) {
    if (!cfg.containsKey(key)) return dft;
    final v = cfg[key];
    if (v == null) return dft;
    if (v is bool) return v;
    if (v is num) return v != 0;
    final s = '$v'.trim().toLowerCase();
    if (s.isEmpty) return dft;
    if (s == '1' || s == 'true' || s == 'on') return true;
    if (s == '0' || s == 'false' || s == 'off') return false;
    // 认不出的值（比如 "yes"）按默认走，不猜
    return dft;
  }

  /// 读原始值（缺字段返回 null），给需要区分「0 / 缺失」的极端场景用。
  static int? flagValue(Map cfg, String key) {
    if (!cfg.containsKey(key)) return null;
    final v = cfg[key];
    if (v == null) return null;
    return flagOn(cfg, key, dft: false) ? 1 : 0;
  }

  /// 写：服务端有这个字段才写，没有就返回 null（保存时会被剔除）。
  static int? flagOf(Map cfg, String key, bool on) {
    if (!cfg.containsKey(key) || cfg[key] == null) return null;
    return on ? 1 : 0;
  }

  /// 把值为 null 的键剔掉 —— 保存前套一层，等于「只提交真正存在的字段」。
  static Map<String, dynamic> dropNulls(Map<String, dynamic> m) {
    final out = <String, dynamic>{};
    m.forEach((k, v) {
      if (v != null) out[k] = v;
    });
    return out;
  }
}
