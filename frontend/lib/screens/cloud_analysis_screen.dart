// 云端对话分析（D311 / Phase 2 收尾）：设置 ↓ 上传脱敏对话 ↓ 查看证据 ↓ 由用户决定是否合并。
//
// 红线：
//   · 本地学习/分析永远免登录；这里只在用户填地址、明确同意并点「开始分析」后
//     才把脱敏后的用户消息与本机掌握度摘要发到用户自己配置的云端；
//   · 不上传 AI 回答、选中原文、被立场层拦截的消息；
//   · 云端返回的是带原话出处的证据与 updates 建议，**不自动覆盖**本机掌握度，
//     必须点「合并到本机」并继续走本地只升不降规则；
//   · 不在本机落盘原始云端响应（其中含原话 quote），离开页面即丢弃。
import 'package:flutter/material.dart';

import '../offline/local_db.dart';
import '../offline/local_mastery.dart';
import '../services/cloud/cloud_analysis.dart';
import '../services/cloud/cloud_analysis_apply.dart';
import '../services/cloud/cloud_identity.dart';
import '../services/cloud/cloud_identity_api.dart';
import '../services/cloud/usage_consent.dart';
import '../services/cloud/usage_report_service.dart';
import '../theme/app_theme.dart';
import '../widgets/anim.dart';

const _levelLabels = <String, String>{
  'exposure': '提到',
  'recognition': '复述',
  'application': '举例迁移',
  'misconception': '误解',
};

class CloudAnalysisScreen extends StatefulWidget {
  final String routeId;
  /// 测试可注入指向假客户端的 API；正式运行时按配置地址创建。
  final CloudAnalysisApi? api;
  /// 测试可注入身份 API（连接/检查/退出/删除云端数据）；正式运行时按配置地址创建。
  final CloudIdentityApi? identityApi;

  const CloudAnalysisScreen({
    super.key,
    this.routeId = 'route_A',
    this.api,
    this.identityApi,
  });

  @override
  State<CloudAnalysisScreen> createState() => _CloudAnalysisScreenState();
}

class _CloudAnalysisScreenState extends State<CloudAnalysisScreen> {
  final _baseUrl = TextEditingController();
  bool _consent = false;
  bool _loading = true;
  bool _analyzing = false;
  bool _applying = false;
  bool _applied = false;
  String? _error;
  String? _notice;
  Map<String, int> _counts = const {'dialogues': 0, 'messages': 0, 'nodes': 0};
  Map<String, dynamic>? _result;
  CloudIdentity _identity = const CloudIdentity();
  bool _identityBusy = false;
  UsageConsent _usageConsent = const UsageConsent();
  bool _usageBusy = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    _baseUrl.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    try {
      await LocalDb.ensure();
      final cfg = CloudAnalysisConfigStore.load();
      final identity = await CloudIdentityStore.load();
      final usageConsent = await UsageConsentStore.read();
      if (!mounted) return;
      setState(() {
        _baseUrl.text = cfg.baseUrl;
        _consent = cfg.consent;
        _identity = identity;
        _usageConsent = usageConsent;
        _loading = false;
      });
      await _refreshPreview();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '读取本机配置失败：$e';
      });
    }
  }

  Map<String, dynamic> _localPayload() {
    final docs = LocalDb.dialogues.values
        .whereType<Map>()
        .map((e) => e.cast<String, dynamic>())
        .toList();
    // D313：与 CloudAnalysisPayload.fromLocal 同口径，共享知识点要展开后再上传。
    final mastery = LocalMastery.masteryMap(widget.routeId);
    return CloudAnalysisPayload.build(
      dialogues: docs,
      mastery: mastery.map((k, v) => MapEntry(k, v is Map ? v.cast<String, dynamic>() : v)),
      routeId: widget.routeId,
      consent: true,
    );
  }

  Future<void> _refreshPreview() async {
    try {
      final counts = CloudAnalysisPayload.previewCounts(_localPayload());
      if (!mounted) return;
      setState(() => _counts = counts);
    } catch (_) {
      // 预览失败不影响设置与保存
    }
  }

  Future<bool> _saveConfig({bool quiet = false}) async {
    try {
      final cfg = await CloudAnalysisConfigStore.save(
        baseUrl: _baseUrl.text,
        consent: _consent,
      );
      if (!mounted) return true;
      setState(() {
        _baseUrl.text = cfg.baseUrl;
        _consent = cfg.consent;
        _error = null;
        if (!quiet) _notice = '设置已保存';
      });
      return true;
    } on CloudAnalysisError catch (e) {
      if (!mounted) return false;
      setState(() {
        _error = e.message;
        _notice = null;
      });
      return false;
    } catch (e) {
      if (!mounted) return false;
      setState(() {
        _error = '保存失败：$e';
        _notice = null;
      });
      return false;
    }
  }

  Future<void> _run() async {
    if (_analyzing) return;
    final saved = await _saveConfig(quiet: true);
    if (!saved) return;
    if (!mounted) return;
    if (_baseUrl.text.trim().isEmpty) {
      setState(() {
        _error = '请先填写云端分析地址';
        _notice = null;
      });
      return;
    }
    if (!_consent) {
      setState(() {
        _error = '请先勾选同意上传脱敏后的对话';
        _notice = null;
      });
      return;
    }
    setState(() {
      _analyzing = true;
      _error = null;
      _notice = null;
      _applied = false;
      _result = null;
    });
    try {
      final payload = CloudAnalysisPayload.fromLocal(
        routeId: widget.routeId,
        consent: true,
      );
      final api = widget.api ??
          CloudAnalysisApi(baseUrl: Uri.parse(_baseUrl.text.trim()));
      final res = await api.analyze(payload);
      if (!mounted) return;
      setState(() {
        _analyzing = false;
        if (res.ok) {
          _result = res.data;
          _error = null;
        } else {
          _error = res.message.isEmpty ? '分析失败，请稍后再试' : res.message;
        }
      });
    } on CloudAnalysisError catch (e) {
      if (!mounted) return;
      setState(() {
        _analyzing = false;
        _error = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _analyzing = false;
        _error = '分析失败：$e';
      });
    }
  }

  Future<void> _apply() async {
    final data = _result;
    if (data == null || _applying) return;
    setState(() {
      _applying = true;
      _error = null;
    });
    try {
      final r = await CloudAnalysisApply.apply(widget.routeId, data);
      if (!mounted) return;
      setState(() {
        _applying = false;
        _applied = true;
        _notice = '已写入本机：新增 ${r.signalsAdded} 条对话证据，'
            '更新 ${r.masteryUpdated} 个知识点'
            '${r.masterySkipped > 0 ? '（${r.masterySkipped} 个以本机更高分为准）' : ''}';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _applying = false;
        _error = '合并失败：$e';
      });
    }
  }

  CloudIdentityApi? _identityApiFor(String baseUrl) {
    if (widget.identityApi != null) return widget.identityApi;
    final uri = Uri.tryParse(baseUrl.trim());
    if (uri == null ||
        !(uri.scheme == 'http' || uri.scheme == 'https') ||
        uri.host.isEmpty) {
      return null;
    }
    return CloudIdentityApi(baseUrl: uri);
  }

  Future<void> _connectIdentity({bool force = false}) async {
    if (_identityBusy) return;
    final saved = await _saveConfig(quiet: true);
    if (!saved) return;
    if (!mounted) return;
    final api = _identityApiFor(_baseUrl.text);
    if (api == null) {
      setState(() {
        _error = '请先填写正确的云端分析地址';
        _notice = null;
      });
      return;
    }
    setState(() {
      _identityBusy = true;
      _error = null;
      _notice = null;
    });
    final res = force ? await api.register() : await api.ensureRegistered();
    if (!mounted) return;
    setState(() {
      _identityBusy = false;
      _identity = res.identity;
      if (res.ok) {
        _notice = res.fromCache ? '本机已有有效的云端身份' : '已连接云端匿名身份';
      } else {
        _error = res.message.isEmpty ? '连接云端身份失败' : res.message;
      }
    });
  }

  Future<void> _checkIdentity() async {
    if (_identityBusy) return;
    final api = _identityApiFor(_baseUrl.text);
    if (api == null) {
      if (!mounted) return;
      setState(() {
        _error = '请先填写正确的云端分析地址';
        _notice = null;
      });
      return;
    }
    setState(() {
      _identityBusy = true;
      _error = null;
      _notice = null;
    });
    final res = await api.me();
    if (!mounted) return;
    setState(() {
      _identityBusy = false;
      _identity = res.identity;
      if (res.ok) {
        _notice = '云端身份有效';
      } else {
        _error = res.message.isEmpty ? '检查云端身份失败' : res.message;
      }
    });
  }

  Future<void> _signOutIdentity() async {
    if (_identityBusy) return;
    final ok = await _confirmDialog(
      title: '退出云端身份？',
      content: '只清除本机保存的云端令牌，随机设备号与本机学习记录都会保留。'
          '下次使用云端分析时会重新自动连接。',
      confirmLabel: '确认退出',
    );
    if (ok != true) return;
    await CloudIdentityStore.clearRegistration();
    final cur = await CloudIdentityStore.load();
    if (!mounted) return;
    setState(() {
      _identity = cur;
      _error = null;
      _notice = '已退出云端身份（本机学习记录不受影响）';
    });
  }

  Future<void> _deleteCloudData() async {
    if (_identityBusy) return;
    final ok = await _confirmDialog(
      title: '删除云端数据？',
      content: '将删除当前匿名身份在云端保存的学习记录（掌握度、证据、档案、进度、推荐与勋章等）。'
          '本机数据不受影响，删除后无法恢复。',
      confirmLabel: '确认删除',
      danger: true,
    );
    if (ok != true) return;
    final api = _identityApiFor(_baseUrl.text);
    if (api == null) {
      if (!mounted) return;
      setState(() {
        _error = '请先填写正确的云端分析地址';
        _notice = null;
      });
      return;
    }
    if (!mounted) return;
    setState(() {
      _identityBusy = true;
      _error = null;
      _notice = null;
    });
    final res = await api.deleteCloudData();
    if (!mounted) return;
    setState(() {
      _identityBusy = false;
      _identity = res.identity;
      if (res.ok) {
        _notice = '${res.message}（本机数据不受影响）';
      } else {
        _error = res.message.isEmpty ? '删除云端数据失败' : res.message;
      }
    });
  }

  Future<bool?> _confirmDialog({
    required String title,
    required String content,
    required String confirmLabel,
    bool danger = false,
  }) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(content, style: const TextStyle(height: 1.55)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: danger
                ? FilledButton.styleFrom(backgroundColor: AppColors.danger)
                : null,
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    AppThemeMode.watch(context);
    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(
        title: const Text('云端对话分析'),
        backgroundColor: AppColors.brand,
        foregroundColor: Colors.white,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                AnimatedEntrance(child: _buildConfigCard()),
                const SizedBox(height: 12),
                AnimatedEntrance(child: _buildUsageCard()),
                const SizedBox(height: 12),
                AnimatedEntrance(child: _buildIdentityCard()),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  _banner(_error!, danger: true),
                ],
                if (_notice != null) ...[
                  const SizedBox(height: 12),
                  _banner(_notice!, danger: false),
                ],
                if (_result != null) ...[
                  const SizedBox(height: 12),
                  AnimatedEntrance(child: _buildResult()),
                ],
              ],
            ),
    );
  }

  Widget _banner(String text, {required bool danger}) {
    final color = danger ? AppColors.danger : AppColors.success;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(danger ? Icons.error_outline : Icons.check_circle_outline,
            size: 18, color: color),
        const SizedBox(width: 8),
        Expanded(child: Text(text, style: TextStyle(fontSize: 13, height: 1.5, color: AppColors.ink700))),
      ]),
    );
  }

  Widget _buildConfigCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: AppColors.line),
        boxShadow: AppShadows.soft,
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('云端分析设置',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        const SizedBox(height: 8),
        Text(
          '本机学习与分析始终可用、无需登录。只有你填写自己部署的服务地址并明确同意后，'
          '才会把对话内容发到云端做进一步分析。',
          style: TextStyle(fontSize: 12, height: 1.6, color: AppColors.ink500),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _baseUrl,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(
            labelText: '云端分析地址',
            hintText: 'https://你的服务地址',
            prefixIcon: Icon(Icons.cloud_outlined),
          ),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.info.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.info.withValues(alpha: 0.2)),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              '本次将上传：${_counts['dialogues']} 段对话中的 ${_counts['messages']} 条用户消息，'
              '以及 ${_counts['nodes']} 个知识点的掌握度摘要。',
              style: TextStyle(fontSize: 12, height: 1.5, color: AppColors.ink700),
            ),
            const SizedBox(height: 6),
            Text(
              '不会上传：AI 回答、选中原文、被拦截的消息。'
              '邮箱、链接、手机号、证件号会先替换成占位符再上传。'
              '云端不保存原始对话；分析结果只保存在本页，点「合并到本机」后才写入本机学情。',
              style: TextStyle(fontSize: 11.5, height: 1.55, color: AppColors.ink500),
            ),
          ]),
        ),
        const SizedBox(height: 6),
        Material(
          color: Colors.transparent,
          child: CheckboxListTile(
            value: _consent,
            onChanged: (v) => setState(() => _consent = v == true),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: const Text('我同意上传脱敏后的对话与掌握度摘要用于分析',
                style: TextStyle(fontSize: 13)),
          ),
        ),
        const SizedBox(height: 6),
        Wrap(spacing: 10, runSpacing: 8, children: [
          OutlinedButton.icon(
            onPressed: _analyzing ? null : () => _saveConfig(),
            icon: const Icon(Icons.save_outlined, size: 18),
            label: const Text('保存设置'),
          ),
          FilledButton.icon(
            onPressed: _analyzing || !_consent ? null : _run,
            icon: _analyzing
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : const Icon(Icons.auto_awesome_outlined, size: 18),
            label: Text(_analyzing ? '分析中…' : '开始分析'),
          ),
        ]),
        if (!_consent)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('勾选同意后才能开始分析。',
                style: TextStyle(fontSize: 11.5, color: AppColors.ink400)),
          ),
      ]),
    );
  }

  Future<void> _toggleUsageConsent() async {
    if (_usageBusy) return;
    setState(() => _usageBusy = true);
    try {
      final next = !_usageConsent.granted;
      final saved = await UsageConsentStore.save(granted: next);
      await UsageReportService.instance.syncConsent();
      if (!mounted) return;
      setState(() {
        _usageConsent = saved;
        _usageBusy = false;
        _notice = next ? '已开启学习使用情况自动上传' : '已关闭学习使用情况自动上传';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _usageBusy = false;
        _error = '保存自动上传设置失败：$e';
      });
    }
  }

  Widget _buildUsageCard() {
    final decided = _usageConsent.decided;
    final granted = decided && _usageConsent.granted;
    final color = granted ? AppColors.success : AppColors.warning;
    final status = !decided ? '尚未选择' : (granted ? '已开启' : '已关闭');
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: AppColors.line),
        boxShadow: AppShadows.soft,
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Expanded(
            child: Text('学习使用情况自动上传',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(status,
                style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: color)),
          ),
        ]),
        const SizedBox(height: 8),
        Text(
          '开启后会把脱敏后的学习使用情况（页面访问与时长、对话、答题、学习进度、掌握度等）'
          '自动上传到内置云端服务，用于生成学习分析和学习建议。'
          '关闭只停止后续上传，不删除云端已有记录；删除请用下方「删除云端数据」。',
          style: TextStyle(fontSize: 12, height: 1.6, color: AppColors.ink500),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: _usageBusy ? null : _toggleUsageConsent,
          icon: Icon(granted ? Icons.pause_circle_outline : Icons.cloud_upload_outlined,
              size: 18),
          label: Text(granted ? '关闭自动上传' : '同意并开启自动上传'),
        ),
      ]),
    );
  }

  String _identityExpiryText() {
    final raw = _identity.tokenExpiresAt.trim();
    if (raw.isEmpty) return '未设置到期时间';
    final dt = DateTime.tryParse(raw);
    if (dt == null) return raw;
    final local = dt.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)}';
  }

  Widget _buildIdentityCard() {
    final registered = _identity.registered;
    final expired = registered && _identity.isTokenExpired();
    final statusText = !registered ? '未连接' : (expired ? '令牌已过期' : '已连接');
    final statusColor =
        !registered || expired ? AppColors.warning : AppColors.success;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: AppColors.line),
        boxShadow: AppShadows.soft,
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Expanded(
            child: Text('云端匿名身份与数据',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(statusText,
                style: TextStyle(
                    fontSize: 11, color: statusColor, fontWeight: FontWeight.w700)),
          ),
        ]),
        const SizedBox(height: 8),
        Text(
          '不需要注册账号。首次使用云端功能时，会在本机生成随机匿名设备号并向云端领取临时身份，'
          '仅用于区分数据归属；不展示设备号，也不进备份。本地学习与本地分析始终不需要连接。',
          style: TextStyle(fontSize: 12, height: 1.6, color: AppColors.ink500),
        ),
        if (registered) ...[
          const SizedBox(height: 8),
          Text(
            '当前身份有效期至 ${_identityExpiryText()}。',
            style: TextStyle(fontSize: 12, color: AppColors.ink700),
          ),
        ],
        const SizedBox(height: 12),
        Wrap(spacing: 10, runSpacing: 8, children: [
          if (!registered)
            FilledButton.icon(
              onPressed: _identityBusy ? null : () => _connectIdentity(),
              icon: const Icon(Icons.link, size: 18),
              label: const Text('连接云端身份'),
            )
          else ...[
            OutlinedButton.icon(
              onPressed: _identityBusy ? null : _checkIdentity,
              icon: const Icon(Icons.wifi_tethering, size: 18),
              label: const Text('检查连接'),
            ),
            OutlinedButton.icon(
              onPressed: _identityBusy ? null : () => _connectIdentity(force: true),
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('重新连接'),
            ),
            OutlinedButton.icon(
              onPressed: _identityBusy ? null : _signOutIdentity,
              icon: const Icon(Icons.logout, size: 18),
              label: const Text('退出云端身份'),
            ),
            OutlinedButton.icon(
              onPressed: _identityBusy ? null : _deleteCloudData,
              style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
              icon: const Icon(Icons.delete_outline, size: 18),
              label: const Text('删除云端数据'),
            ),
          ],
        ]),
        const SizedBox(height: 6),
        Text(
          '退出只清除本机保存的令牌，随机设备号与本地学习记录保留；'
          '删除云端数据只清理该匿名身份在云端的记录，不影响本机。',
          style: TextStyle(fontSize: 11.5, height: 1.55, color: AppColors.ink400),
        ),
      ]),
    );
  }

  Widget _sectionCard({required String title, required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5)),
        const SizedBox(height: 10),
        child,
      ]),
    );
  }

  Widget _buildResult() {
    final data = _result!;
    final summary = (data['summary'] as Map?)?.cast<String, dynamic>() ?? const {};
    final updates = (data['updates'] as List?) ?? const [];
    final evidence = (data['evidence'] as List?) ?? const [];
    final concepts = (data['concepts'] as List?) ?? const [];
    final root = (data['root_cause'] as Map?)?.cast<String, dynamic>();
    final next = (data['next_step'] as Map?)?.cast<String, dynamic>();
    final confidence = (summary['confidence'] as num?)?.toDouble() ?? 0.0;
    final evidenceCount = summary['evidence_count'] ?? 0;
    final nodeCount = summary['node_count'] ?? 0;
    final userMessages = summary['user_messages'] ?? 0;

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _sectionCard(
        title: '分析概览',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 8, runSpacing: 8, children: [
            _statChip('用户消息', '$userMessages'),
            _statChip('命中证据', '$evidenceCount'),
            _statChip('涉及知识点', '$nodeCount'),
            _statChip('可升级知识点', '${updates.length}'),
          ]),
          const SizedBox(height: 10),
          Text(
            evidenceCount == 0
                ? '这段对话里没有找到能明确归到知识点上的表述，可以多说说自己的理解或举例。'
                : '证据置信度 ${(confidence * 100).toStringAsFixed(0)}%（按命中条数估算，仅供参考；这不等于“精准测出理解”，请结合原话与后续验证题判断）。',
            style: TextStyle(fontSize: 12, height: 1.55, color: AppColors.ink500),
          ),
          if (concepts.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final c in concepts.take(12))
                if (c is Map)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text('${c['name'] ?? ''} ×${c['count'] ?? 1}',
                        style: const TextStyle(fontSize: 12)),
                  ),
            ]),
          ],
        ]),
      ),
      const SizedBox(height: 12),
      if (root != null || next != null)
        _sectionCard(
          title: '根因与下一步',
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (root != null)
              Text(
                '最基础的未掌握缺口：${root['name'] ?? ''}'
                '（${_kindLabel('${root['kind'] ?? ''}')}）',
                style: const TextStyle(fontSize: 13.5, height: 1.5, fontWeight: FontWeight.w700),
              ),
            if (next != null) ...[
              const SizedBox(height: 6),
              Text(
                '下一步建议：先补「${next['name'] ?? ''}」。'
                '${next['reason'] ?? ''}',
                style: TextStyle(fontSize: 13, height: 1.55, color: AppColors.ink700),
              ),
            ],
            const SizedBox(height: 6),
            Text('建议只能作为参考，是否合并与何时学习由你决定。',
                style: TextStyle(fontSize: 11.5, color: AppColors.ink400)),
          ]),
        ),
      if (updates.isNotEmpty) ...[
        const SizedBox(height: 12),
        _sectionCard(
          title: '可能提升的知识点（${updates.length}）',
          child: Column(children: [
            for (final u in updates.take(12))
              if (u is Map) _updateRow(u),
            const SizedBox(height: 4),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _applying || _applied ? null : _apply,
                icon: _applying
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : Icon(_applied ? Icons.check : Icons.merge_type, size: 18),
                label: Text(_applying
                    ? '合并中…'
                    : _applied
                        ? '已合并到本机'
                        : '合并到本机（只升不降）'),
              ),
            ),
            const SizedBox(height: 6),
            Text('合并只更新对话证据分项，不会降低本机已有的更高掌握度。',
                style: TextStyle(fontSize: 11.5, color: AppColors.ink400)),
          ]),
        ),
      ],
      if (evidence.isNotEmpty) ...[
        const SizedBox(height: 12),
        _sectionCard(
          title: '原话证据（展示前 ${evidence.take(30).length} 条，共 ${evidence.length} 条）',
          child: Column(children: [
            for (final e in evidence.take(30))
              if (e is Map) _evidenceRow(e),
          ]),
        ),
      ],
      const SizedBox(height: 12),
      Text(
        '以上结果来自本次对话内容的统计与原文比对，只作为学习参考，不代表对个人理解程度的最终判断。',
        style: TextStyle(fontSize: 11.5, height: 1.5, color: AppColors.ink400),
      ),
    ]);
  }

  Widget _statChip(String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.brandSoft,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text('$label $value',
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
    );
  }

  String _kindLabel(String kind) {
    switch (kind) {
      case 'weak':
        return '测过但未达标';
      case 'misconception':
        return '对话中出现过误解';
      default:
        return '尚未评估';
    }
  }

  Widget _updateRow(Map u) {
    final name = '${u['node_name'] ?? u['node_id'] ?? ''}';
    final before = (u['score_before'] as num?)?.toDouble() ?? 0.0;
    final after = (u['score_after'] as num?)?.toDouble() ?? 0.0;
    final quotes = (u['quotes'] as List?) ?? const [];
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text(name,
                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
          ),
          Text('${(before * 100).toStringAsFixed(0)}% → ${(after * 100).toStringAsFixed(0)}%',
              style: TextStyle(fontSize: 12.5, color: AppColors.success, fontWeight: FontWeight.w700)),
        ]),
        if (quotes.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '“${quotes.first is Map ? '${(quotes.first as Map)['quote'] ?? ''}' : ''}”',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, height: 1.5, color: AppColors.ink500),
            ),
          ),
      ]),
    );
  }

  Widget _evidenceRow(Map e) {
    final level = '${e['level'] ?? ''}';
    final direction = '${e['direction'] ?? ''}';
    final label = _levelLabels[level] ?? level;
    final color = direction == 'negative' ? AppColors.danger : AppColors.info;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text('${e['node_name'] ?? e['node_id'] ?? ''}',
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(label, style: TextStyle(fontSize: 11, color: color)),
          ),
        ]),
        const SizedBox(height: 4),
        Text('“${e['quote'] ?? ''}”',
            style: TextStyle(fontSize: 12.5, height: 1.5, color: AppColors.ink700)),
      ]),
    );
  }
}
