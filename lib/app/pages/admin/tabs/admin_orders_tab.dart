import 'package:flutter/material.dart';

import '../../../utils/err_text.dart';

import '../admin_ui_kit.dart';

import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../../api/admin_service.dart';
import '../../../design/adaptive.dart';
import '../../../design/kit.dart';
import '../../../design/ui.dart';
import '../../../utils/toast_util.dart';
import '../../../design/lucide.dart';

/// 后台 · 订单管理
/// 收入概览 + 状态筛选 + 关键词搜索 + 分页 + 订单详情（补单 / 删除）
/// ★ 1014 需求1：完整显示「购买者」（昵称 / 邮箱 / 用户ID），
///   并可点开订单详情查看流水号、套餐天数等全量信息。
class AdminOrdersTab extends StatefulWidget {
  const AdminOrdersTab({super.key});

  @override
  State<AdminOrdersTab> createState() => _AdminOrdersTabState();
}

class _AdminOrdersTabState extends State<AdminOrdersTab>
    with AutomaticKeepAliveClientMixin {
  final _svc = AdminService.instance;
  bool _loading = true;
  bool _loadingMore = false;
  List<Map<String, dynamic>> _list = [];
  Map<String, dynamic> _stats = {};
  int? _status; // null=全部 0=待支付 1=已支付
  final _kwCtrl = TextEditingController();
  final _scroll = ScrollController();
  int _page = 1;
  bool _hasMore = true;
  static const _pageSize = 20;

  /// ★ 1213：批量操作 —— 勾选中的订单号（待支付/已支付都可勾选，删除不限状态）
  final Set<String> _sel = <String>{};
  bool _selectMode = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 200) {
        _loadMore();
      }
    });
    _load();
  }

  @override
  void dispose() {
    _kwCtrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load({bool reset = true}) async {
    if (reset) {
      setState(() {
        _loading = true;
        _page = 1;
        _hasMore = true;
      });
    }
    try {
      final results = await Future.wait([
        _svc.orders(status: _status, keyword: _kwCtrl.text.trim(), page: _page),
        if (reset) _svc.orderStats() else Future.value(_stats),
      ]);
      if (!mounted) return;
      final list = results[0] as List<Map<String, dynamic>>;
      setState(() {
        _list = list;
        _stats = results[1] as Map<String, dynamic>;
        _hasMore = list.length >= _pageSize;
        _loading = false;
        _loadingMore = false;
        _sel.clear(); // ★ 1213：列表刷新后勾选作废，避免补到看不到的单
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
      });
      ToastUtil.error(ErrText.of(e));
    }
  }

  Future<void> _loadMore() async {
    if (_loading || _loadingMore || !_hasMore) return;
    setState(() => _loadingMore = true);
    try {
      final next = _page + 1;
      final list = await _svc.orders(
        status: _status,
        keyword: _kwCtrl.text.trim(),
        page: next,
      );
      if (!mounted) return;
      setState(() {
        _page = next;
        _list = [..._list, ...list];
        _hasMore = list.length >= _pageSize;
        _loadingMore = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Column(
      children: [
        _statsRow(),
        _searchRow(),
        _filterRow(),
        if (_selectMode) _batchBar(),
        Expanded(
          child: _loading && _list.isEmpty
              ? const AdListSkeleton(rows: 6)
              : (_list.isEmpty
                    ? const EmptyState(
                        text: '暂无订单',
                        hint: '用户购买会员或充值余额后订单会显示在这里',
                        icon: Lz.receipt,
                      )
                    : RefreshIndicator(
                        onRefresh: _load,
                        child: ListView.separated(
                          controller: _scroll,
                          padding: EdgeInsets.fromLTRB(
                            context.pagePadding,
                            4,
                            context.pagePadding,
                            24,
                          ),
                          itemCount: _list.length + (_loadingMore ? 1 : 0),
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 10),
                          itemBuilder: (_, i) {
                            if (i >= _list.length) {
                              return const Padding(
                                padding: EdgeInsets.symmetric(vertical: 16),
                                child: Center(
                                  child: SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  ),
                                ),
                              );
                            }
                            return _orderCard(_list[i]);
                          },
                        ),
                      )),
        ),
      ],
    );
  }

  /// 收入概览（总/今日/已付/待付）
  Widget _statsRow() {
    final items = [
      ('总收入', '¥${_stats['total_money'] ?? '0.00'}', C.gold),
      ('今日', '¥${_stats['today_money'] ?? '0.00'}', C.success),
      ('已支付', '${_stats['paid_count'] ?? 0}', C.brand),
      ('待支付', '${_stats['unpaid_count'] ?? 0}', C.warning),
    ];
    return Padding(
      padding: EdgeInsets.fromLTRB(
        context.pagePadding,
        10,
        context.pagePadding,
        6,
      ),
      child: AdCard(
        radius: R.lg,
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(
          children: [
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0)
                Container(
                  width: 1,
                  height: 28,
                  color: context.isDark
                      ? Colors.white.withAlpha(14)
                      : Colors.black.withAlpha(8),
                ),
              Expanded(
                child: Column(
                  children: [
                    Text(
                      items[i].$2,
                      style: Ty.h3.copyWith(fontSize: 15, color: items[i].$3),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      items[i].$1,
                      style: Ty.tiny.copyWith(color: context.t3),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// ★ 1014 需求1：关键词搜索（订单号 / 买家邮箱 / 买家昵称）
  Widget _searchRow() {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        context.pagePadding,
        2,
        context.pagePadding,
        4,
      ),
      child: Row(
        children: [
          Expanded(
            child: SizedBox(
              height: 40,
              child: TextField(
                controller: _kwCtrl,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _load(),
                style: const TextStyle(fontSize: 14),
                decoration: InputDecoration(
                  hintText: '搜索订单号 / 买家邮箱 / 昵称',
                  hintStyle: Ty.small.copyWith(color: context.t3),
                  isDense: true,
                  prefixIcon: const Icon(Lz.search, size: 18),
                  suffixIcon: _kwCtrl.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Lz.x, size: 16),
                          onPressed: () {
                            _kwCtrl.clear();
                            _load();
                          },
                        )
                      : null,
                  contentPadding: const EdgeInsets.symmetric(vertical: 8),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(R.md),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          SoftButton(
            label: '搜索',
            icon: Lz.search,
            height: 40,
            onPressed: _load,
          ),
          const SizedBox(width: 6),
          // 1213BATCH2：显式「批量」入口。之前只能长按订单卡才能进选择模式，
          // 没有任何提示，用户根本发现不了批量补单。
          SizedBox(
            height: 40,
            child: OutlinedButton.icon(
              onPressed: () {
                setState(() {
                  _selectMode = !_selectMode;
                  if (!_selectMode) _sel.clear();
                });
              },
              icon: Icon(
                _selectMode ? Lz.x : Lz.checkCircle2,
                size: 16,
                color: _selectMode ? C.danger : C.brand,
              ),
              label: Text(
                _selectMode ? '退出' : '批量',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: _selectMode ? C.danger : C.brand,
                ),
              ),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                side: BorderSide(
                  color: (_selectMode ? C.danger : C.brand).withAlpha(90),
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(R.md),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _filterRow() {
    const labels = ['全部', '待支付', '已支付'];
    return Padding(
      padding: EdgeInsets.fromLTRB(
        context.pagePadding,
        6,
        context.pagePadding,
        8,
      ),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++) ...[
            GestureDetector(
              onTap: () {
                setState(() => _status = i == 0 ? null : i - 1);
                _load();
              },
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 13,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: (_status == (i == 0 ? null : i - 1))
                      ? C.brand
                      : (context.isDark ? C.bg2 : Colors.white),
                  borderRadius: BorderRadius.circular(R.full),
                  border: Border.all(
                    color: (_status == (i == 0 ? null : i - 1))
                        ? C.brand
                        : (context.isDark
                              ? Colors.white.withAlpha(20)
                              : Colors.black.withAlpha(8)),
                  ),
                ),
                child: Text(
                  labels[i],
                  style: Ty.tiny.copyWith(
                    fontWeight: FontWeight.w800,
                    color: (_status == (i == 0 ? null : i - 1))
                        ? Colors.white
                        : context.t2,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
          const Spacer(),
          IconButton(
            onPressed: _load,
            icon: Icon(Lz.refreshCw, size: 20, color: context.t2),
            tooltip: '刷新',
          ),
        ],
      ),
    );
  }

  /// 买家展示名：优先昵称 → 邮箱 → 用户ID → 「游客」
  String _buyerName(Map<String, dynamic> o) {
    final nick = (o['nickname'] ?? '').toString().trim();
    if (nick.isNotEmpty) return nick;
    final mail = (o['email'] ?? '').toString().trim();
    if (mail.isNotEmpty) return mail;
    final uid = int.tryParse('${o['user_id'] ?? 0}') ?? 0;
    if (uid > 0) return '用户 #$uid';
    return '未知买家';
  }

  /// 买家副标题（邮箱 / ID）
  String _buyerSub(Map<String, dynamic> o) {
    final nick = (o['nickname'] ?? '').toString().trim();
    final mail = (o['email'] ?? '').toString().trim();
    final uid = int.tryParse('${o['user_id'] ?? 0}') ?? 0;
    final parts = <String>[];
    if (nick.isNotEmpty && mail.isNotEmpty) parts.add(mail);
    if (uid > 0) parts.add('ID $uid');
    return parts.join(' · ');
  }

  /// 订单类型：会员套餐 / 余额充值
  String _orderKind(Map<String, dynamic> o) {
    final plan = (o['plan_id'] ?? '').toString();
    if (plan == 'recharge') return '余额充值';
    return '会员套餐';
  }

  Widget _orderCard(Map<String, dynamic> o) {
    final paid = o['status'] == 1 || o['status'] == '1';
    final money = (o['money'] ?? '').toString();
    final name = (o['name'] ?? '').toString();
    final no = (o['out_trade_no'] ?? '').toString();
    final buyer = _buyerName(o);
    final buyerSub = _buyerSub(o);
    final kind = _orderKind(o);
    final payType =
        {'alipay': '支付宝', 'wxpay': '微信', 'qqpay': 'QQ'}[(o['pay_type'] ?? '')
            .toString()] ??
        (o['pay_type'] ?? '').toString();
    final time =
        (paid ? (o['paytime_text'] ?? '') : (o['createtime_text'] ?? ''))
            .toString();

    final checked = _sel.contains(no);
    final card = AdCard(
      radius: R.md,
      padding: const EdgeInsets.all(13),
      border: _selectMode && checked,
      onTap: () {
        if (_selectMode) {
          _toggle(no);
        } else {
          _showDetail(o);
        }
      },
      onLongPress: () {
        // ★ 1213BATCH2：长按任意订单进选择模式（原来已支付的订单长按无反应）
        setState(() {
          _selectMode = true;
          _sel.add(no);
        });
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  name,
                  style: Ty.h3.copyWith(fontSize: 14.5, color: context.t1),
                ),
              ),
              Text(
                '¥$money',
                style: Ty.h3.copyWith(fontSize: 16, color: C.gold),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Pill(
                paid ? '已支付' : '待支付',
                color: paid ? C.success : C.warning,
                small: true,
              ),
              const SizedBox(width: 6),
              Pill(
                kind,
                color: kind == '余额充值' ? C.cyan : C.violet,
                small: true,
              ),
              if (payType.isNotEmpty) ...[
                const SizedBox(width: 6),
                Pill(payType, color: C.brand, small: true),
              ],
              const Spacer(),
              Text(time, style: Ty.tiny.copyWith(color: context.t3)),
            ],
          ),
          const SizedBox(height: 9),
          // ★ 需求1：购买者信息（昵称/邮箱开头字母头像 + 昵称 + 邮箱/ID）
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: context.isDark
                  ? Colors.white.withAlpha(8)
                  : const Color(0xFFF6F7F9),
              borderRadius: BorderRadius.circular(R.sm),
            ),
            child: Row(
              children: [
                Container(
                  width: 26,
                  height: 26,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [C.brand.withAlpha(200), C.violet.withAlpha(180)],
                    ),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    buyer.characters.first.toUpperCase(),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '购买者：$buyer',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Ty.small.copyWith(
                          color: context.t1,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (buyerSub.isNotEmpty)
                        Text(
                          buyerSub,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Ty.tiny.copyWith(color: context.t3),
                        ),
                    ],
                  ),
                ),
                Icon(Lz.chevronRight, size: 18, color: context.t3),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '订单号 $no',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Ty.tiny.copyWith(color: context.t3),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              MiniAction(
                label: '复制订单号',
                icon: Lz.copy,
                color: C.t3,
                onTap: () async {
                  await Clipboard.setData(ClipboardData(text: no));
                  ToastUtil.success('订单号已复制');
                },
              ),
              if (!paid) ...[
                const SizedBox(width: 8),
                MiniAction(
                  label: '补单',
                  icon: Lz.checkCircle2,
                  color: C.success,
                  onTap: () => _deliver(no),
                ),
              ],
              const Spacer(),
              MiniAction(
                label: '详情',
                icon: Lz.info,
                color: C.brand,
                onTap: () => _showDetail(o),
              ),
              const SizedBox(width: 8),
              MiniAction(
                label: '删除',
                icon: Lz.trash2,
                color: C.danger,
                onTap: () => _delete((o['id'] ?? 0) as int),
              ),
            ],
          ),
        ],
      ),
    );

    if (!_selectMode) return card;
    return Row(
      children: [
        GestureDetector(
          onTap: () => _toggle(no),
          behavior: HitTestBehavior.opaque,
          child: Padding(
            padding: const EdgeInsets.only(right: 8, top: 14, bottom: 14),
            child: Icon(
              checked ? Lz.checkCircle2 : Lz.circle,
              size: 22,
              color: checked ? C.brand : context.t3,
            ),
          ),
        ),
        Expanded(child: card),
      ],
    );
  }

  /// ★ 1213BATCH2：当前已加载订单是否全部选中（含已支付）
  bool get _allLoadedSelected =>
      _list.isNotEmpty && _list.every((o) => _sel.contains('${o['out_trade_no'] ?? ''}'));

  /// ★ 1213BATCH2：全选 —— 覆盖当前筛选下「已加载」的全部订单（含已支付）
  void _selectAll() {
    setState(() {
      for (final o in _list) {
        final no = '${o['out_trade_no'] ?? ''}';
        if (no.isNotEmpty) _sel.add(no);
      }
    });
  }

  /// ★ 1213：勾选 / 取消勾选
  void _toggle(String no) {
    setState(() {
      if (!_sel.remove(no)) _sel.add(no);
    });
  }

  /// ★ 1213BATCH：批量操作栏
  ///   改为「两行 + 每个按钮可横向滚动」，彻底解决窄屏被裁掉的问题：
  ///   第一行 = 已选数量 + 全选/全不选 + 退出；第二行 = 批量补单 + 批量删除。
  ///   之前是单行 Row 塞了 5 个 MiniAction，1080p 屏上「批量补单」直接被挤出去。
  Widget _batchBar() {
    final n = _sel.length;
    // 已加载且订单号非空的订单数（含已支付，因为现在都能勾选）
    final allCount = _list
        .where((o) => '${o['out_trade_no'] ?? ''}'.isNotEmpty)
        .length;

    Widget chip(String label, IconData icon, Color color, VoidCallback onTap) =>
        MiniAction(label: label, icon: icon, color: color, onTap: onTap);

    return Padding(
      padding: EdgeInsets.fromLTRB(
        context.pagePadding,
        2,
        context.pagePadding,
        6,
      ),
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        decoration: BoxDecoration(
          color: C.brand.withAlpha(context.isDark ? 34 : 20),
          borderRadius: BorderRadius.circular(R.md),
          border: Border.all(color: C.brand.withAlpha(70)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── 第一行：数量 + 全选 + 退出
            Row(
              children: [
                Icon(Lz.checkCircle2, size: 14, color: C.brand),
                const SizedBox(width: 5),
                Text(
                  '已选 $n${n > 0 ? ' 笔' : ''}',
                  style: Ty.small.copyWith(
                    color: context.t1,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const Spacer(),
                chip(
                  _allLoadedSelected ? '取消全选' : '全选',
                  Lz.checkCircle2,
                  C.brand,
                  () {
                    if (_allLoadedSelected) {
                      setState(() => _sel.clear());
                    } else {
                      _selectAll();
                    }
                  },
                ),
                const SizedBox(width: 6),
                chip('退出', Lz.x, C.t3, () {
                  setState(() {
                    _selectMode = false;
                    _sel.clear();
                  });
                }),
              ],
            ),
            // ★ 1213BATCH2：全选只覆盖「已加载」的订单，提示一下免得以为删全了
            if (n > 0 && allCount > 0 && n >= allCount && _hasMore)
              Padding(
                padding: const EdgeInsets.only(top: 5),
                child: Text(
                  '已选 $n 笔（当前已加载的 ${_list.length} 笔）。'
                  '更早的订单请继续下滑加载后再全选。',
                  style: Ty.tiny.copyWith(color: context.t3),
                ),
              ),
            const SizedBox(height: 7),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  chip(
                    n > 0 ? '批量补单（$n）' : '批量补单',
                    Lz.checkCircle2,
                    n > 0 ? C.success : context.t3,
                    () {
                      if (n == 0) {
                        ToastUtil.error('请先勾选订单');
                        return;
                      }
                      _deliverBatch(_sel.toList());
                    },
                  ),
                  const SizedBox(width: 6),
                  chip(
                    n > 0 ? '批量删除（$n）' : '批量删除',
                    Lz.trash2,
                    n > 0 ? C.danger : context.t3,
                    () {
                      if (n == 0) {
                        ToastUtil.error('请先勾选订单');
                        return;
                      }
                      _deleteBatch();
                    },
                  ),
                  const SizedBox(width: 6),
                  chip('清空', Lz.x, C.t3, () => setState(() => _sel.clear())),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// ★ 1213BATCH：批量删除（逐笔 DELETE，已支付的也可删，仅删记录不回收会员）
  Future<void> _deleteBatch() async {
    final nos = _sel.toList();
    if (nos.isEmpty) return;
    // 把订单号换成 id
    final ids = <int>[];
    for (final no in nos) {
      for (final o in _list) {
        if ('${o['out_trade_no'] ?? ''}' == no) {
          final id = int.tryParse('${o['id'] ?? 0}') ?? 0;
          if (id > 0) ids.add(id);
          break;
        }
      }
    }
    if (ids.isEmpty) {
      ToastUtil.error('选中的订单缺少 ID，请刷新后重试');
      return;
    }
    final paidCnt = ids.length;
    final go = await Get.dialog<bool>(
      AlertDialog(
        title: Text('删除 $paidCnt 笔订单'),
        content: Text(
          '将删除 $paidCnt 笔订单记录。\n\n'
          '注意：只删除记录，不会回收已开通的会员或余额。此操作不可恢复。',
        ),
        actions: [
          TextButton(
            onPressed: () => Get.back(result: false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: C.danger),
            onPressed: () => Get.back(result: true),
            child: const Text('确认删除'),
          ),
        ],
      ),
    );
    if (go != true) return;

    // ★ 1213BATCH2：逐笔串行改成 4 路并发，每笔 25s 超时，30 笔不会卡 12 分钟
    var ok = 0;
    final failed = <String>[];
    final failedWhy = <String, String>{};
    final doneNos = <String>[];
    var cursor = 0;
    final noById = <int, String>{};
    for (final no in nos) {
      for (final o in _list) {
        if ('${o['out_trade_no'] ?? ''}' == no) {
          final id = int.tryParse('${o['id'] ?? 0}') ?? 0;
          if (id > 0) noById[id] = no;
          break;
        }
      }
    }
    Future<void> worker() async {
      while (true) {
        final i = cursor++;
        if (i >= ids.length) return;
        final id = ids[i];
        try {
          await _svc.deleteOrder(id);
          ok++;
          doneNos.add(noById[id] ?? '');
        } catch (e) {
          failed.add(noById[id] ?? '#$id');
          failedWhy['${noById[id] ?? '#$id'}'] = ErrText.of(e);
        }
      }
    }

    await Future.wait([for (var i = 0; i < 4; i++) worker()]);
    if (!mounted) return;
    setState(() {
      // 只清掉删成功的勾选，失败的保留方便重试
      for (final no in doneNos) {
        _sel.remove(no);
      }
      _selectMode = false;
    });
    // 先刷新列表再提示，避免提示弹完列表还是旧的（用户以为没删掉）
    await _load();
    if (!mounted) return;
    if (failed.isEmpty) {
      ToastUtil.success('已删除 $ok 笔订单');
    } else {
      final why = failedWhy.values.toSet().take(2).join(' / ');
      ToastUtil.error('成功 $ok 笔，失败 ${failed.length} 笔：$why');
    }
  }

  /// ★ 1213：批量补单（后端幂等，已支付自动跳过）
  Future<void> _deliverBatch(List<String> nos) async {
    if (nos.isEmpty) return;
    final go = await Get.dialog<bool>(
      AlertDialog(
        title: const Text('确认批量补单'),
        content: Text('将对 $nos.length 笔订单执行补单，已支付的会自动跳过。\n\n补单 = 标记已支付并开通对应会员，请确认已收到款项。'),
        actions: [
          TextButton(
            onPressed: () => Get.back(result: false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Get.back(result: true),
            child: const Text('确认补单'),
          ),
        ],
      ),
    );
    if (go != true) return;
    try {
      final r = await _svc.deliverOrdersBatch(nos);
      final ok = r['ok_count'] ?? 0;
      final skip = r['skip_count'] ?? 0;
      final fail = r['fail_count'] ?? 0;
      if (!mounted) return;
      setState(() {
        _selectMode = false;
        _sel.clear();
      });
      if ((fail as int) == 0) {
        ToastUtil.success('批量补单完成：成功 $ok，跳过 $skip');
      } else {
        final failed = (r['failed'] as List?) ?? const [];
        final first = failed.isNotEmpty && failed.first is Map
            ? (failed.first as Map)['reason'] ?? ''
            : '';
        ToastUtil.error('成功 $ok / 跳过 $skip / 失败 $fail${first == '' ? '' : '（$first）'}');
      }
      _load();
    } catch (e) {
      ToastUtil.error(ErrText.of(e));
    }
  }

  /// ★ 1014 需求1：订单详情（全量字段，便于对账）
  void _showDetail(Map<String, dynamic> o) {
    final paid = o['status'] == 1 || o['status'] == '1';
    final rows = <(String, String)>[
      ('订单号', '${o['out_trade_no'] ?? '-'}'),
      (
        '网关流水号',
        '${(o['trade_no'] ?? '').toString().isEmpty ? '—' : o['trade_no']}',
      ),
      ('商品名称', '${o['name'] ?? '-'}'),
      ('订单类型', _orderKind(o)),
      ('金额', '¥${o['money'] ?? '0.00'}'),
      ('状态', paid ? '已支付' : '待支付'),
      (
        '支付方式',
        {'alipay': '支付宝', 'wxpay': '微信', 'qqpay': 'QQ'}[(o['pay_type'] ?? '')
                .toString()] ??
            '${(o['pay_type'] ?? '').toString().isEmpty ? '—' : o['pay_type']}',
      ),
      (
        '会员天数',
        (int.tryParse('${o['days'] ?? 0}') == 0 ? '—（充值单）' : '${o['days']} 天'),
      ),
      ('购买者', _buyerName(o)),
      ('买家邮箱', (o['email'] ?? '').toString().isEmpty ? '—' : '${o['email']}'),
      (
        '用户 ID',
        '${int.tryParse('${o['user_id'] ?? 0}') == 0 ? '—' : o['user_id']}',
      ),
      ('下单时间', '${o['createtime_text'] ?? '-'}'),
      (
        '支付时间',
        '${(o['paytime_text'] ?? '').toString().isEmpty ? '—' : o['paytime_text']}',
      ),
    ];
    Get.bottomSheet(
      Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.78,
        ),
        decoration: BoxDecoration(
          color: context.isDark ? C.bg1 : Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(R.xl)),
        ),
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Lz.receipt, size: 20, color: C.brand),
                  const SizedBox(width: 8),
                  Text(
                    '订单详情',
                    style: Ty.h2.copyWith(fontSize: 17, color: context.t1),
                  ),
                  const Spacer(),
                  IconButton(
                    onPressed: () => Get.back(),
                    icon: Icon(
                      Lz.x,
                      size: 20,
                      color: context.t3,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: rows.length,
                  separatorBuilder: (_, __) => Divider(
                    height: 1,
                    color: context.isDark
                        ? Colors.white.withAlpha(12)
                        : Colors.black.withAlpha(6),
                  ),
                  itemBuilder: (_, i) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 84,
                          child: Text(
                            rows[i].$1,
                            style: Ty.small.copyWith(color: context.t3),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            rows[i].$2,
                            style: Ty.small.copyWith(
                              color: context.t1,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: SoftButton(
                      label: '复制订单号',
                      icon: Lz.copy,
                      height: 44,
                      onPressed: () async {
                        await Clipboard.setData(
                          ClipboardData(text: '${o['out_trade_no'] ?? ''}'),
                        );
                        ToastUtil.success('订单号已复制');
                      },
                    ),
                  ),
                  if (!paid) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      child: PrimaryButton(
                        label: '补单',
                        icon: Lz.checkCircle2,
                        height: 44,
                        color: C.success,
                        onPressed: () {
                          Get.back();
                          _deliver('${o['out_trade_no'] ?? ''}');
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _deliver(String no) async {
    final go = await Get.dialog<bool>(
      AlertDialog(
        title: const Text('确认补单'),
        content: Text('将把该订单标记为已支付，并给用户开通对应会员。\n订单号：$no'),
        actions: [
          TextButton(
            onPressed: () => Get.back(result: false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Get.back(result: true),
            child: const Text('确认补单'),
          ),
        ],
      ),
    );
    if (go != true) return;
    try {
      await _svc.deliverOrder(no);
      ToastUtil.success('补单成功，会员已到账');
      _load();
    } catch (e) {
      ToastUtil.error(ErrText.of(e));
    }
  }

  Future<void> _delete(int id) async {
    final go = await Get.dialog<bool>(
      AlertDialog(
        title: const Text('删除订单'),
        content: const Text('仅删除记录，不会回收已开通的会员。确认删除？'),
        actions: [
          TextButton(
            onPressed: () => Get.back(result: false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: C.danger),
            onPressed: () => Get.back(result: true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (go != true) return;
    try {
      await _svc.deleteOrder(id);
      ToastUtil.success('已删除');
      _load();
    } catch (e) {
      ToastUtil.error(ErrText.of(e));
    }
  }
}
