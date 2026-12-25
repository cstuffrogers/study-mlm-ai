// 自动云备份设置页：WebDAV（坚果云 / 通用）与 S3 兼容对象存储。
//
// 多设备使用方式：每台设备填同一套存储配置（同一路径/对象），同步时
// 「拉取云端 → 与本机合并 → 只把有差异的最新快照上传」。
// 凭证只保存在本机，不进入备份 JSON（除用户主动勾选包含 API Key）。
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../services/cloud/cloud_backup_service.dart';
import '../services/cloud/cloud_config.dart';
import '../services/cloud/cloud_storage.dart';
import '../theme/app_theme.dart';

class CloudBackupScreen extends StatefulWidget {
  const CloudBackupScreen({super.key});

  @override
  State<CloudBackupScreen> createState() => _CloudBackupScreenState();
}

class _CloudBackupScreenState extends State<CloudBackupScreen> {
  final CloudBackupService _svc = CloudBackupService.instance;

  final _davUrl = TextEditingController();
  final _davUser = TextEditingController();
  final _davPass = TextEditingController();
  final _davPath = TextEditingController();
  final _s3Endpoint = TextEditingController();
  final _s3Region = TextEditingController();
  final _s3Bucket = TextEditingController();
  final _s3Access = TextEditingController();
  final _s3Secret = TextEditingController();
  final _s3Key = TextEditingController();

  bool _loading = true;
  bool _saving = false;
  bool _testing = false;
  bool _obscureDav = true;
  bool _obscureS3 = true;
  bool _enabled = false;
  bool _autoSync = true;
  bool _includeApiKey = false;
  bool _s3PathStyle = true;
  CloudProvider _provider = CloudProvider.webdav;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    await _svc.load();
    final c = _svc.config;
    if (!mounted) return;
    setState(() {
      _davUrl.text = c.webdavUrl;
      _davUser.text = c.webdavUser;
      _davPass.text = c.webdavPassword;
      _davPath.text = c.webdavPath;
      _s3Endpoint.text = c.s3Endpoint;
      _s3Region.text = c.s3Region;
      _s3Bucket.text = c.s3Bucket;
      _s3Access.text = c.s3AccessKey;
      _s3Secret.text = c.s3SecretKey;
      _s3Key.text = c.s3Key;
      _enabled = c.enabled;
      _autoSync = c.autoSync;
      _includeApiKey = c.includeApiKey;
      _provider = c.provider;
      _s3PathStyle = c.s3PathStyle;
      _loading = false;
    });
  }

  @override
  void dispose() {
    for (final c in [
      _davUrl,
      _davUser,
      _davPass,
      _davPath,
      _s3Endpoint,
      _s3Region,
      _s3Bucket,
      _s3Access,
      _s3Secret,
      _s3Key,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  CloudBackupConfig _draft() => CloudBackupConfig(
        enabled: _enabled,
        provider: _provider,
        autoSync: _autoSync,
        includeApiKey: _includeApiKey,
        webdavUrl: _davUrl.text.trim().isEmpty
            ? CloudBackupConfig.jianguoyunUrl
            : _davUrl.text.trim(),
        webdavUser: _davUser.text.trim(),
        webdavPassword: _davPass.text.trim(),
        webdavPath:
            _davPath.text.trim().isEmpty ? 'xxmz/backup.json' : _davPath.text.trim(),
        s3Endpoint: _s3Endpoint.text.trim(),
        s3Region: _s3Region.text.trim().isEmpty ? 'us-east-1' : _s3Region.text.trim(),
        s3Bucket: _s3Bucket.text.trim(),
        s3AccessKey: _s3Access.text.trim(),
        s3SecretKey: _s3Secret.text.trim(),
        s3Key: _s3Key.text.trim().isEmpty ? 'xxmz/backup.json' : _s3Key.text.trim(),
        s3PathStyle: _s3PathStyle,
      );

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
          SnackBar(content: Text(msg), duration: const Duration(seconds: 3)));
  }

  Future<void> _test() async {
    final draft = _draft().copyWith(enabled: true);
    final err = draft.validate();
    if (err != null) {
      _toast(err);
      return;
    }
    setState(() => _testing = true);
    try {
      final msg = await _svc.testConnection(draft);
      _toast(msg);
    } on CloudException catch (e) {
      _toast(e.message);
    } catch (e) {
      _toast('连接测试失败：$e');
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _save({required bool sync}) async {
    final draft = _draft();
    if (draft.enabled) {
      final err = draft.validate();
      if (err != null) {
        _toast(err);
        return;
      }
    }
    setState(() => _saving = true);
    try {
      await _svc.configure(draft);
      if (sync && draft.enabled && draft.autoSync) {
        final res = await _svc.syncNow(manual: true);
        _toast(res.message);
      } else if (sync && draft.enabled) {
        final res = await _svc.syncNow(manual: true);
        _toast(res.message);
      } else {
        _toast(draft.enabled ? '已保存配置' : '已保存（自动云备份未开启）');
      }
    } catch (e) {
      _toast('保存失败：$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _clear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清除云备份配置？'),
        content: const Text('会删除本机保存的服务器地址与凭证，并关闭自动同步。\n\n'
            '云端已有的备份文件不会被删除；其他设备不受影响。'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true), child: const Text('清除')),
        ],
      ),
    );
    if (ok != true) return;
    await _svc.clearConfig();
    if (!mounted) return;
    setState(() {
      _enabled = false;
      _davUser.text = '';
      _davPass.text = '';
      _s3Access.text = '';
      _s3Secret.text = '';
    });
    _toast('已清除云备份配置');
  }

  String _fmtTs(int? ms) {
    if (ms == null) return '尚未同步';
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    AppThemeMode.watch(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('云备份'),
        backgroundColor: AppColors.brand,
        foregroundColor: Colors.white,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : AnimatedBuilder(
              animation: _svc,
              builder: (context, _) {
                return ListView(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                  children: [
                    _introCard(),
                    const SizedBox(height: 12),
                    _statusCard(),
                    const SizedBox(height: 12),
                    _section(
                      title: '基本设置',
                      children: [
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          value: _enabled,
                          onChanged: _saving
                              ? null
                              : (v) => setState(() => _enabled = v),
                          title: const Text('启用自动云备份',
                              style: TextStyle(fontSize: 14)),
                          subtitle: const Text(
                            '开启后按下面的配置同步；关闭后仍保留已填写的配置。',
                            style: TextStyle(fontSize: 12, height: 1.5),
                          ),
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          value: _autoSync,
                          onChanged: _saving
                              ? null
                              : (v) => setState(() => _autoSync = v),
                          title: const Text('自动同步', style: TextStyle(fontSize: 14)),
                          subtitle: const Text(
                            '启动后、学习数据变化后（约 30 秒防抖）、每 10 分钟以及从后台回来后自动同步；'
                            '关闭后只能点「立即同步」。',
                            style: TextStyle(fontSize: 12, height: 1.5),
                          ),
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          value: _includeApiKey,
                          onChanged: _saving
                              ? null
                              : (v) => setState(() => _includeApiKey = v),
                          title: const Text('备份里包含 API Key',
                              style: TextStyle(fontSize: 14)),
                          subtitle: const Text(
                            '默认不带。云端备份是明文文件，勾选后大模型密钥也会上传到你的存储空间；'
                            '换机后可免重填。',
                            style: TextStyle(fontSize: 12, height: 1.5),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    _section(
                      title: '存储位置',
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            ChoiceChip(
                              label: const Text('WebDAV（坚果云等）'),
                              selected: _provider == CloudProvider.webdav,
                              onSelected: _saving
                                  ? null
                                  : (_) => setState(
                                      () => _provider = CloudProvider.webdav),
                            ),
                            ChoiceChip(
                              label: const Text('S3 兼容'),
                              selected: _provider == CloudProvider.s3,
                              onSelected: _saving
                                  ? null
                                  : (_) => setState(
                                      () => _provider = CloudProvider.s3),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        ...(_provider == CloudProvider.webdav
                            ? _webdavFields()
                            : _s3Fields()),
                      ],
                    ),
                    if (kIsWeb) ...[
                      const SizedBox(height: 12),
                      _hintCard('网页版受浏览器跨域限制，可能无法连接云存储；'
                          '建议在安卓 App 或电脑版里使用云备份。'),
                    ],
                    const SizedBox(height: 16),
                    ..._buildActions(),
                  ],
                );
              },
            ),
    );
  }

  Widget _introCard() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border.all(color: AppColors.line),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('多设备自动云备份',
              style: TextStyle(
                  fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.ink700)),
          const SizedBox(height: 8),
          Text(
            '把学习数据自动备份到你自己的云存储（坚果云 / 通用 WebDAV / S3 兼容对象存储），'
            '换机或重装后填同一套配置即可恢复并合并。\n\n'
            '同步规则：每次先读取云端备份，与本机数据合并（同名记录以较新的为准，'
            '原文笔记/书签/划线尽量两边并集），再把最新快照上传；本机与云端一致时不重复上传。\n\n'
            '服务器地址、账号与密钥只保存在本机，不会写进备份文件，也不会发送给本应用以外的其他服务；'
            '同步时只用于连接你填写的云存储。',
            style: TextStyle(fontSize: 13, height: 1.7, color: AppColors.ink500),
          ),
        ],
      ),
    );
  }

  Widget _statusCard() {
    final st = _svc.state;
    final color = st.lastOk ? AppColors.ink500 : Colors.red.shade700;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border.all(color: AppColors.line),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('同步状态',
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink700)),
              ),
              if (_svc.syncing)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            _svc.statusLine,
            style: TextStyle(fontSize: 13, height: 1.5, color: color),
          ),
          const SizedBox(height: 4),
          Text(
            '上次成功同步：${_fmtTs(st.lastSyncMs)}',
            style: TextStyle(fontSize: 12, color: AppColors.ink500),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: (_svc.syncing || !_svc.config.usable)
                    ? null
                    : () async {
                        final res = await _svc.syncNow(manual: true);
                        _toast(res.message);
                      },
                icon: const Icon(Icons.sync, size: 18),
                label: const Text('立即同步'),
              ),
              OutlinedButton.icon(
                onPressed: _svc.syncing ? null : _clear,
                icon: const Icon(Icons.delete_outline, size: 18),
                label: const Text('清除配置'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  List<Widget> _webdavFields() {
    return [
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          ActionChip(
            label: const Text('填入坚果云地址'),
            onPressed: _saving
                ? null
                : () => setState(() {
                      _davUrl.text = CloudBackupConfig.jianguoyunUrl;
                      if (_davPath.text.trim().isEmpty) {
                        _davPath.text = 'xxmz/backup.json';
                      }
                    }),
          ),
        ],
      ),
      const SizedBox(height: 10),
      _field(_davUrl, 'WebDAV 服务器地址',
          hint: 'https://dav.jianguoyun.com/dav/'),
      const SizedBox(height: 10),
      _field(_davUser, '账号', hint: '坚果云填登录邮箱'),
      const SizedBox(height: 10),
      _field(_davPass, '应用密码', obscure: _obscureDav,
          hint: '坚果云需在「安全选项」生成应用密码，不是登录密码',
          onToggleObscure: () => setState(() => _obscureDav = !_obscureDav)),
      const SizedBox(height: 10),
      _field(_davPath, '备份文件路径', hint: 'xxmz/backup.json'),
      const SizedBox(height: 8),
      Text(
        '坚果云：网页版右上角头像 → 账户信息 → 安全选项 → 添加应用密码；'
        '服务器地址保持默认，账号填登录邮箱，密码填刚生成的应用密码。\n'
        '其他 WebDAV（Nextcloud、群晖、自建服务）：填对应服务器地址与账号密码；'
        '备份路径会自动创建所需文件夹。',
        style: TextStyle(fontSize: 12, height: 1.6, color: AppColors.ink500),
      ),
    ];
  }

  List<Widget> _s3Fields() {
    return [
      _field(_s3Endpoint, 'Endpoint',
          hint: '如 https://s3.amazonaws.com 或自建 MinIO 地址'),
      const SizedBox(height: 10),
      _field(_s3Region, 'Region', hint: 'us-east-1'),
      const SizedBox(height: 10),
      _field(_s3Bucket, 'Bucket', hint: '存储桶名称'),
      const SizedBox(height: 10),
      _field(_s3Access, 'Access Key', hint: '访问密钥 ID'),
      const SizedBox(height: 10),
      _field(_s3Secret, 'Secret Key', obscure: _obscureS3,
          onToggleObscure: () => setState(() => _obscureS3 = !_obscureS3)),
      const SizedBox(height: 10),
      _field(_s3Key, '对象路径', hint: 'xxmz/backup.json'),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        value: _s3PathStyle,
        onChanged:
            _saving ? null : (v) => setState(() => _s3PathStyle = v),
        title: const Text('使用 Path-style 地址', style: TextStyle(fontSize: 14)),
        subtitle: const Text(
          '地址形如 endpoint/bucket/key。MinIO 等自建服务通常需要开启；'
          'AWS S3 / Cloudflare R2 也可开启，关闭则使用 bucket.endpoint/key。',
          style: TextStyle(fontSize: 12, height: 1.5),
        ),
      ),
      Text(
        '支持任意 S3 兼容对象存储（AWS S3、Cloudflare R2、MinIO、阿里云 OSS S3 兼容等）；'
        '需先自行创建 Bucket，并给 Access Key 读写该对象的权限。',
        style: TextStyle(fontSize: 12, height: 1.6, color: AppColors.ink500),
      ),
    ];
  }

  List<Widget> _buildActions() {
    return [
      SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          onPressed: (_saving || _testing) ? null : () => _save(sync: true),
          icon: const Icon(Icons.cloud_upload_outlined),
          label: Text(_saving ? '处理中…' : '保存并立即同步'),
        ),
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          OutlinedButton.icon(
            onPressed: (_saving || _testing) ? null : () => _save(sync: false),
            icon: const Icon(Icons.save_outlined, size: 18),
            label: const Text('仅保存配置'),
          ),
          OutlinedButton.icon(
            onPressed: (_saving || _testing) ? null : _test,
            icon: const Icon(Icons.wifi_tethering_outlined, size: 18),
            label: Text(_testing ? '测试中…' : '测试连接'),
          ),
        ],
      ),
      const SizedBox(height: 8),
      Text(
        '提示：多台设备请填同一套存储配置（同一路径/对象）。'
        '同步是合并式的，不会因为旧设备同步而清空新设备的记录。',
        style: TextStyle(fontSize: 12, height: 1.6, color: AppColors.ink500),
      ),
    ];
  }

  Widget _section({required String title, required List<Widget> children}) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border.all(color: AppColors.line),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title,
                style: TextStyle(
                    fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.ink700)),
            const SizedBox(height: 8),
            ...children,
          ],
        ),
      ),
    );
  }

  Widget _hintCard(String text) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.brandSoft,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(text,
          style: TextStyle(fontSize: 12, height: 1.6, color: AppColors.brandDeep)),
    );
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    String? hint,
    bool obscure = false,
    VoidCallback? onToggleObscure,
  }) {
    return TextField(
      controller: controller,
      obscureText: obscure,
      enableSuggestions: !obscure,
      autocorrect: false,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        isDense: true,
        suffixIcon: obscure && onToggleObscure != null
            ? IconButton(
                onPressed: onToggleObscure,
                icon: Icon(
                    obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                    size: 20),
                tooltip: obscure ? '显示' : '隐藏',
              )
            : null,
      ),
    );
  }
}
