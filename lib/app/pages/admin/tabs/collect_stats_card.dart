import 'package:flutter/material.dart';

import '../../../design/app_anim.dart';
import '../../../utils/err_text.dart';

import '../admin_ui_kit.dart';

import '../../../api/admin_service.dart';
import '../../../design/kit.dart';
import '../../../design/ui.dart';
import '../../../design/lucide.dart';
import '../../../utils/toast_util.dart';
import 'package:get/get.dart';

/// ═══════════════════════════════════════════════════════════════
/// ★ 1016：概览 · 软件数据（商业化总览卡）
///
/// 数据源：版权梦 tongji.php（经服务端 collect_ex sub=app_stats_summary）
/// 异步加载：不阻塞概览其它数据；失败静默（不干扰主流程）
/// ═══════════════════════════════════════════════════════════════
class CollectStatsCard extends StatefulWidget {
  const CollectStatsCard({super.key});

  @override
  State<CollectStatsCard> createState() => _CollectStatsCardState();
}

class _CollectStatsCardState extends State<CollectStatsCard> {
  bool _loading = true;
  String _err = '';
  int _count = 0;
  Map<String, dynamic> _totals = {};
  List<Map<String, dynamic>> _top = [];

  /// ★ 1213：版权梦会员状态（积分 / VIP 剩余天数）
  Map<String, dynamic> _vip = {};
  bool _vipBusy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _err = '';
    });
    try {
      final d = await AdminService.instance.collectEx('app_stats_summary', {
        'limit': 12,
      });
      final totals = (d['totals'] is Map)
          ? Map<String, dynamic>.from(d['totals'] as Map)
          : <String, dynamic>{};
      final top = ((d['top'] as List?) ?? [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      if (!mounted) return;
      setState(() {
        _count = int.tryParse('${d['count'] ?? 0}') ?? 0;
        _totals = totals;
        _top = top;
        _loading = false;
      });
      // ★ 1213：会员信息单独拉，失败不影响主数据
      _loadVip();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _err = ErrText.of(e);
      });
    }
  }

  int _v(String k) => int.tryParse('${_totals[k] ?? 0}') ?? 0;

  // ═══════════════ ★ 1213：版权梦会员 / 积分 ═══════════════

  Future<void> _loadVip() async {
    try {
      final d = await AdminService.instance.collectVipInfo();
      if (!mounted) return;
      setState(() => _vip = d);
    } catch (_) {
      // 静默：会员信息失败不影响统计
    }
  }

  int get _score => int.tryParse('${_vip['score'] ?? -1}') ?? -1;
  int get _vipDays => int.tryParse('${_vip['vip_days'] ?? 0}') ?? 0;
  bool get _vipExpired => _vip.isNotEmpty && _vipDays <= 0;

  /// 会员状态条：积分余额 + VIP 剩余，到期高亮并给兑换入口
  Widget _vipBar(BuildContext context) {
    if (_vip.isEmpty) return const SizedBox.shrink();
    final expired = _vipExpired;
    final color = expired ? C.danger : C.success;
    final scoreTxt = _score < 0 ? '--' : '$_score';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
        decoration: BoxDecoration(
          color: color.withAlpha(context.isDark ? 30 : 18),
          borderRadius: BorderRadius.circular(R.md),
          border: Border.all(color: color.withAlpha(expired ? 90 : 50)),
        ),
        child: Row(
          children: [
            Icon(
              expired ? Lz.alertTriangle : Lz.crown,
              size: 15,
              color: color,
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                expired ? '版权梦 VIP 已到期' : '版权梦 VIP 剩余 $_vipDays 天',
                style: Ty.small.copyWith(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: context.t1,
                ),
              ),
            ),
            Icon(Lz.wallet, size: 14, color: context.t3),
            const SizedBox(width: 3),
            Text(
              scoreTxt,
              style: Ty.small.copyWith(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: C.gold,
              ),
            ),
            const SizedBox(width: 8),
            MiniAction(
              label: expired ? '兑换会员' : '积分明细',
              icon: Lz.gift,
              color: color,
              onTap: () { if (!_vipBusy) _showVipSheet(expired); },
            ),
          ],
        ),
      ),
    );
  }

  /// 兑换弹窗：显示积分明细 + 报价，用户确认才扣积分
  Future<void> _showVipSheet(bool expired) async {
    setState(() => _vipBusy = true);
    Map<String, dynamic> price;
    try {
      price = await AdminService.instance.collectVipPrice();
    } catch (e) {
      if (mounted) setState(() => _vipBusy = false);
      if (mounted) ToastUtil.error(ErrText.of(e));
      return;
    }
    if (!mounted) return;
    setState(() => _vipBusy = false);

    final cost = int.tryParse('${price['cost'] ?? 0}') ?? 0;
    final days = int.tryParse('${price['days'] ?? 0}') ?? 0;
    final score = int.tryParse('${price['score'] ?? 0}') ?? 0;
    final vipDays = int.tryParse('${price['vip_days'] ?? 0}') ?? 0;
    final affordable = score >= cost;

    final go = await Get.dialog<bool>(
      AlertDialog(
        title: Text(expired ? '版权梦 VIP 已到期' : '积分兑换 VIP'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _row('当前积分', '$score'),
            _row('VIP 剩余', '$vipDays 天'),
            const Divider(height: 18),
            _row('兑换价格', '$cost 积分 / $days 天'),
            const SizedBox(height: 10),
            Text(
              affordable
                  ? '兑换后剩余 ${score - cost} 积分，VIP 时长将叠加 $days 天。'
                  : '积分不足，还差 ${cost - score} 积分。可在版权梦后台签到获取积分。',
              style: Ty.tiny.copyWith(
                fontSize: 12,
                color: affordable ? context.t3 : C.danger,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Get.back(result: false),
            child: const Text('取消'),
          ),
          if (affordable)
            FilledButton(
              onPressed: () => Get.back(result: true),
              child: Text('用 $cost 积分兑换'),
            ),
        ],
      ),
    );
    if (go == true) await _doExchange();
  }

  Widget _row(String k, String v) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Row(
      children: [
        Text(k, style: Ty.small.copyWith(fontSize: 12.5, color: context.t3)),
        const Spacer(),
        Text(
          v,
          style: Ty.small.copyWith(
            fontSize: 12.5,
            fontWeight: FontWeight.w800,
            color: context.t1,
          ),
        ),
      ],
    ),
  );

  Future<void> _doExchange() async {
    try {
      final r = await AdminService.instance.collectVipExchange();
      final msg = '${r['msg'] ?? '兑换成功'}';
      ToastUtil.success(msg.isEmpty ? '兑换成功' : msg);
      await _loadVip();
    } catch (e) {
      ToastUtil.error(ErrText.of(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_err.isNotEmpty) {
      return AdCard(
        radius: R.lg,
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Icon(Lz.info, size: 16, color: context.t3),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '软件数据暂不可用（$_err）',
                style: Ty.tiny.copyWith(color: context.t3),
              ),
            ),
            TextButton(
              onPressed: _load,
              child: const Text('重试', style: TextStyle(fontSize: 12)),
            ),
          ],
        ),
      );
    }
    if (_loading) {
      return AdCard(
        radius: R.lg,
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 10),
            Text('正在统计软件数据…', style: Ty.tiny.copyWith(color: context.t3)),
          ],
        ),
      );
    }
    return AdCard(
      radius: R.xl,
      padding: const EdgeInsets.all(16),
      glow: C.violet,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: C.violet.withAlpha(context.isDark ? 40 : 24),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: const Icon(
                  Icons.insights_rounded,
                  size: 18,
                  color: C.violet,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('软件数据统计', style: Ty.h3.copyWith(color: context.t1)),
                    Text(
                      '版权梦行为统计 · 已统计 $_count 个软件',
                      style: Ty.tiny.copyWith(color: context.t3),
                    ),
                  ],
                ),
              ),
              AppPressable(
                onTap: _load,
                child: Icon(Lz.refreshCw, size: 18, color: context.t3),
              ),
            ],
          ),
          const SizedBox(height: 13),
          _vipBar(context),
          Row(
            children: [
              _cell(
                '总启动',
                _v('启动次数'),
                C.brandBright,
                Lz.playCircle,
              ),
              const SizedBox(width: 8),
              _cell('总加群', _v('加群次数'), C.mint, Lz.userPlus),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _cell(
                '联系作者',
                _v('联系作者'),
                C.accentOrange,
                Lz.headphones,
              ),
              const SizedBox(width: 8),
              _cell('总分享', _v('分享次数'), C.violet, Lz.share),
            ],
          ),
          if (_top.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              '最活跃软件',
              style: Ty.tiny.copyWith(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: context.t3,
              ),
            ),
            const SizedBox(height: 7),
            for (int i = 0; i < _top.length; i++)
              Builder(
                builder: (c) {
                  final it = _top[i];
                  final st = (it['stats'] is Map)
                      ? Map<String, dynamic>.from(it['stats'] as Map)
                      : <String, dynamic>{};
                  final qd = int.tryParse('${st['启动次数'] ?? 0}') ?? 0;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 7),
                    child: Row(
                      children: [
                        Container(
                          width: 20,
                          height: 20,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: i == 0
                                ? C.gold.withAlpha(46)
                                : C.brand.withAlpha(24),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '${i + 1}',
                            style: Ty.tiny.copyWith(
                              fontSize: 10,
                              fontWeight: FontWeight.w900,
                              color: i == 0 ? C.gold : C.brand,
                            ),
                          ),
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            '${it['title'] ?? ''}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Ty.small.copyWith(
                              fontSize: 12.5,
                              color: context.t1,
                            ),
                          ),
                        ),
                        Text(
                          '启动 $qd',
                          style: Ty.tiny.copyWith(
                            fontSize: 11,
                            color: C.brandBright,
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
          ],
        ],
      ),
    );
  }

  Widget _cell(String label, int value, Color color, IconData icon) => Expanded(
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 11),
      decoration: BoxDecoration(
        color: color.withAlpha(context.isDark ? 30 : 18),
        borderRadius: BorderRadius.circular(R.md),
      ),
      child: Row(
        children: [
          Icon(icon, size: 15, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$value',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                    height: 1.1,
                    color: color,
                  ),
                ),
                Text(
                  label,
                  style: Ty.tiny.copyWith(fontSize: 10.5, color: context.t3),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
