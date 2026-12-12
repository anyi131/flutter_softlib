import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../api/admin_service.dart';
import '../../../design/adaptive.dart';
import '../../../design/kit.dart';
import '../../../design/lucide.dart';
import '../../../design/ui.dart';
import '../../../utils/err_text.dart';
import '../../../utils/toast_util.dart';

/// ★ 1213VIP：版权梦会员卡（积分 + VIP 剩余 + 兑换 + 签到）
///
/// 之前这堆信息塞在「软件统计」子页的统计卡里，而采集页有 8 个子页签
/// 横向滚动，「软件统计」排第 5 个 —— 窄屏根本滚不到，用户以为没这功能。
/// 现在抽成独立卡片，常驻采集页顶部，一进来就能看到。
class CollectVipCard extends StatefulWidget {
  const CollectVipCard({super.key});

  @override
  State<CollectVipCard> createState() => _CollectVipCardState();
}

class _CollectVipCardState extends State<CollectVipCard> {
  Map<String, dynamic> _vip = {};
  bool _loading = true;
  bool _busy = false;

  int get _score => int.tryParse('${_vip['score'] ?? -1}') ?? -1;
  int get _vipDays => int.tryParse('${_vip['vip_days'] ?? 0}') ?? 0;
  String get _account => '${_vip['account'] ?? ''}';
  bool get _expired => _vip.isNotEmpty && _vipDays <= 0;
  bool get _signed => _vip['signed'] == true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (mounted && _vip.isEmpty) setState(() => _loading = true);
    try {
      final d = await AdminService.instance.collectVipInfo();
      if (!mounted) return;
      setState(() {
        _vip = d;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // 拉不到会员信息时整卡隐藏，不占版面、不报错
    if (_vip.isEmpty && !_loading) return const SizedBox.shrink();

    final color = _expired ? C.danger : C.success;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        context.pagePadding,
        8,
        context.pagePadding,
        2,
      ),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              color.withAlpha(context.isDark ? 46 : 26),
              C.gold.withAlpha(context.isDark ? 26 : 14),
            ],
          ),
          borderRadius: BorderRadius.circular(R.md),
          border: Border.all(color: color.withAlpha(_expired ? 110 : 70)),
        ),
        child: _loading
            ? Row(
                children: [
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '正在读取版权梦会员…',
                    style: Ty.tiny.copyWith(color: context.t3),
                  ),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        _expired ? Lz.alertTriangle : Lz.crown,
                        size: 16,
                        color: color,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '版权梦',
                        style: Ty.small.copyWith(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w900,
                          color: context.t1,
                        ),
                      ),
                      if (_account.isNotEmpty) ...[
                        const SizedBox(width: 5),
                        Text(
                          _account,
                          style: Ty.tiny.copyWith(color: context.t3),
                        ),
                      ],
                      const Spacer(),
                      Icon(Lz.wallet, size: 14, color: C.gold),
                      const SizedBox(width: 3),
                      Text(
                        _score < 0 ? '--' : '$_score',
                        style: Ty.small.copyWith(
                          fontSize: 13,
                          fontWeight: FontWeight.w900,
                          color: C.gold,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        _expired ? 'VIP 已到期' : 'VIP $_vipDays 天',
                        style: Ty.small.copyWith(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: color,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        MiniAction(
                          label: '积分兑换 VIP',
                          icon: Lz.gift,
                          color: C.gold,
                          onTap: () {
                            if (!_busy) _showSheet();
                          },
                        ),
                        const SizedBox(width: 6),
                        MiniAction(
                          label: _signed ? '今日已签到' : '签到领积分',
                          icon: Lz.checkCircle2,
                          color: _signed ? context.t3 : C.brand,
                          onTap: () {
                            if (!_signed && !_busy) _sign();
                          },
                        ),
                        const SizedBox(width: 6),
                        MiniAction(
                          label: '刷新',
                          icon: Lz.refreshCw,
                          color: context.t3,
                          onTap: _load,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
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

  Future<void> _showSheet() async {
    setState(() => _busy = true);
    Map<String, dynamic> price;
    try {
      price = await AdminService.instance.collectVipPrice();
    } catch (e) {
      if (mounted) setState(() => _busy = false);
      if (mounted) ToastUtil.error(ErrText.of(e));
      return;
    }
    if (!mounted) return;
    setState(() => _busy = false);

    final cost = int.tryParse('${price['cost'] ?? 0}') ?? 0;
    final days = int.tryParse('${price['days'] ?? 0}') ?? 0;
    final score = int.tryParse('${price['score'] ?? 0}') ?? 0;
    final vipDays = int.tryParse('${price['vip_days'] ?? 0}') ?? 0;
    final affordable = cost > 0 && score >= cost;

    final go = await Get.dialog<bool>(
      AlertDialog(
        title: const Text('积分兑换版权梦 VIP'),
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
                  ? '兑换后剩余 ${score - cost} 积分，VIP 时长叠加 $days 天。'
                  : cost <= 0
                  ? '暂未获取到兑换报价，请稍后重试。'
                  : '积分不足，还差 ${cost - score} 积分。可点「签到领积分」获取。',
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
    if (go == true) await _exchange();
  }

  Future<void> _exchange() async {
    setState(() => _busy = true);
    try {
      final r = await AdminService.instance.collectVipExchange();
      final msg = '${r['msg'] ?? '兑换成功'}';
      ToastUtil.success(msg.isEmpty ? '兑换成功' : msg);
      await _load();
    } catch (e) {
      ToastUtil.error(ErrText.of(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sign() async {
    setState(() => _busy = true);
    try {
      final r = await AdminService.instance.collectVipSign();
      final msg = '${r['msg'] ?? '签到成功'}';
      ToastUtil.success(msg.isEmpty ? '签到成功' : msg);
      await _load();
    } catch (e) {
      ToastUtil.error(ErrText.of(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}
