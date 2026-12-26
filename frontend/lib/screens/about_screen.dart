// 功能中心 →「关于」页：软件版本、项目地址（GitHub）、作者/版权等信息。
//
// 设计口径：
// · 版本/名称/技术栈等有权威来源，直接展示（见 lib/config/app_meta.dart）。
// · 仓库地址与署名**只出自代码常量**（AppMeta），页面不提供修改入口：
//   分发出去的客户端不应能把「项目地址」改成本机任意的网址，否则来源无法核验。
//   fork 者请直接改 lib/config/app_meta.dart 后重新构建。
// · 打开外链复用项目已有的 services/open_url.dart 门面（Web 新标签页），不新增依赖。
// · 页面风格沿用功能中心 / LLM 配置页：AuroraBackground + GradientCard + 白卡。
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../config/app_meta.dart';
import '../config/changelog.dart';
import '../services/app_update.dart';
import '../services/update_download.dart';
import '../services/open_url.dart';
import '../theme/app_theme.dart';
import '../widgets/anim.dart';
import '../widgets/guide_dialog.dart';
import '../widgets/rich_bold.dart';
import '../widgets/update_dialog.dart';
import '../widgets/whats_new_dialog.dart';
import 'legal_screen.dart';

class AboutScreen extends StatefulWidget {
  const AboutScreen({super.key});

  @override
  State<AboutScreen> createState() => _AboutScreenState();
}

class _AboutScreenState extends State<AboutScreen> {
  /// 手动「检查更新」的结果提示（null = 没在检查）。
  ///
  /// 口径：手动查时**必须有反馈**——查到新版本弹更新框，没查到时明确说
  /// 「已是最新版本」，不能点了没动静（那和死按钮没区别）。
  bool _checking = false;

  /// 网盘下载地址（D280）：GitHub 在国内常连不上，这里给蓝奏云分享页。
  /// 地址与提取码都从 [AppMeta] 取，与应用内「检查更新」用的是同一份，
  /// 换分享时只改一处，不会出现「关于页写的旧链接、更新却查新链接」。
  static const String _panUrl = AppMeta.lanzouShareUrl;
  static const String _panPwd = AppMeta.lanzouSharePwd;

  Future<void> _checkUpdateManual() async {
    if (_checking) return;
    setState(() => _checking = true);
    final info = await checkUpdate();
    if (!mounted) {
      _checking = false;
      return;
    }
    setState(() => _checking = false);
    if (info != null) {
      await showUpdateDialog(context, info);
      return;
    }
    final local = canSelfUpdate()
        ? (await currentVersionName() ?? AppMeta.clientVersion.split('+').first)
        : AppMeta.clientVersion.split('+').first;
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(canSelfUpdate()
            ? '已是最新版本（$local），或暂时连不上下载站'
            : '当前版本 $local。自动更新只在安卓版提供，'
                '其他平台请到下载页取最新安装包'),
        duration: const Duration(seconds: 4),
      ),
    );
  }

  void _openGithub(BuildContext context) {
    if (!AppMeta.isValidUrl(AppMeta.githubUrl)) return;
    openExternal(AppMeta.githubUrl);
  }

  void _openReleases() => openExternal(_panUrl);

  void _copyReleases(BuildContext context) {
    Clipboard.setData(ClipboardData(text: '$_panUrl\n提取码：$_panPwd'));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已复制下载地址与提取码'), duration: Duration(seconds: 1)),
    );
  }

  void _copyGithub(BuildContext context) {
    Clipboard.setData(const ClipboardData(text: AppMeta.githubUrl));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已复制项目地址'), duration: Duration(seconds: 1)),
    );
  }

  void _copyGroup(BuildContext context) {
    Clipboard.setData(ClipboardData(text: AppMeta.discussionGroup));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已复制群号'), duration: Duration(seconds: 1)),
    );
  }

  void _openPan() {
    if (!AppMeta.isValidUrl(_panUrl)) return;
    openExternal(_panUrl);
  }

  /// 复制「链接 + 提取码」两行：只复制链接的话，用户到浏览器里还得回头找密码。
  void _copyPan(BuildContext context) {
    Clipboard.setData(ClipboardData(text: '$_panUrl\n提取码：$_panPwd'));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已复制网盘链接与提取码'), duration: Duration(seconds: 1)),
    );
  }

  /// 更新说明：默认展示**当前这版**改了什么（数据源 lib/config/changelog.dart）。
  /// 升级后第一次启动还会自动弹一次（见 widgets/whats_new_dialog.dart）。
  Widget _changelogCard() {
    final cur = currentChangelog;
    return _card('更新说明', [
      if (cur == null)
        Text(
          '本版本未登记更新说明（发布前会补）。',
          style: TextStyle(fontSize: 12, color: AppColors.ink400),
        )
      else ...[
        Row(children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: AppColors.brand.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              'v${cur.version}',
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.brand),
            ),
          ),
          const SizedBox(width: 8),
          Text(cur.date,
              style: TextStyle(fontSize: 11.5, color: AppColors.ink400)),
          const Spacer(),
          Text('共 ${cur.itemCount} 条',
              style: TextStyle(fontSize: 11.5, color: AppColors.ink400)),
        ]),
        const SizedBox(height: 10),
        for (final g in cur.groups) ...[
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 4),
            child: Text(g.title,
                style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink700)),
          ),
          for (final item in g.items)
            Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: EdgeInsets.only(top: 6, right: 6),
                      child: SizedBox(
                        width: 4,
                        height: 4,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                              color: AppColors.ink400, shape: BoxShape.circle),
                        ),
                      ),
                    ),
                    Expanded(
                      child: RichBold(item,
                          style: TextStyle(
                              fontSize: 12.5,
                              height: 1.55,
                              color: AppColors.ink700)),
                    ),
                  ]),
            ),
        ],
        const SizedBox(height: 8),
        Row(children: [
          OutlinedButton.icon(
            onPressed: () => showAllChangelog(context),
            icon: const Icon(Icons.history, size: 18),
            label: const Text('历史版本'),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: () => showWhatsNewDialog(context, entries: [cur]),
            child: const Text('弹框看一遍'),
          ),
        ]),
      ],
    ]);
  }

  Widget _card(String title, List<Widget> children) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(AppRadius.card),
          border: Border.all(color: AppColors.line),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(title, style: TextStyle(
                fontSize: 14.5, fontWeight: FontWeight.w800, color: AppColors.ink700)),
          ),
          ...children,
        ]),
      );

  Widget _row(String label, String value, {Widget? trailing}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            width: 96,
            child: Text(label, style: TextStyle(fontSize: 12, color: AppColors.ink400)),
          ),
          Expanded(
            child: Text(value, style: TextStyle(
                fontSize: 12.5, height: 1.5, color: AppColors.ink700)),
          ),
          ?trailing,
        ]),
      );

  /// 后台下载进度：在「关于」页点「下载更新」后框立刻关掉、下载转到后台，
  /// 这里能看到进展，但**不挡操作** —— 用户可以继续翻别的卡片、读原文。
  ///
  /// 为什么下好后不在这里放「立即安装」：下完的确认框由全局的
  /// widgets/update_host.dart 统一弹一次，两个入口各弹一次会撞车。
  Widget _downloadStrip() {
    return ValueListenableBuilder<UpdateState>(
      valueListenable: updateState,
      builder: (context, s, _) {
        final failed = s.phase == UpdatePhase.failed;
        if (!failed && s.phase != UpdatePhase.downloading) {
          return const SizedBox.shrink();
        }
        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: failed ? AppColors.brandSoft : AppColors.card,
            borderRadius: BorderRadius.circular(AppRadius.card),
            border: Border.all(color: AppColors.line),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(failed ? Icons.error_outline : Icons.cloud_download_outlined,
                  size: 18, color: failed ? AppColors.danger : AppColors.brand),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  failed
                      ? '更新包没下成'
                      : '正在后台下载更新 ${s.version}'
                          '${s.percentLabel == null ? '' : ' · ${s.percentLabel}'}',
                  style: TextStyle(
                      fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.ink700),
                ),
              ),
            ]),
            if (!failed) ...[
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(value: s.progress, minHeight: 4),
              ),
            ],
            const SizedBox(height: 6),
            Text(
              failed
                  ? (s.error ?? '可以改用浏览器下载。')
                  : '可以继续用 App，下完会问你要不要装；不装也不影响现在的版本。',
              style: TextStyle(
                  fontSize: 11.5,
                  height: 1.5,
                  color: failed ? AppColors.danger : AppColors.ink400),
            ),
          ]),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    AppThemeMode.watch(context);
    final hasGithub = AppMeta.isValidUrl(AppMeta.githubUrl);
    final hasAuthor = AppMeta.author.trim().isNotEmpty;

    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(title: const Text('关于')),
      body: AuroraBackground(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
          children: [
            AnimatedEntrance(
              child: GradientCard(
                radius: AppRadius.hero,
                gradient: AppColors.heroGradient,
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                child: Row(children: [
                  const Icon(Icons.info_outline, color: Colors.white, size: 26),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text(AppMeta.appName, style: TextStyle(
                          color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 3),
                      Text('客户端版本 ${AppMeta.clientVersionLabel} · ${AppMeta.tagline}',
                          style: const TextStyle(color: Colors.white70, fontSize: 12)),
                    ]),
                  ),
                ]),
              ),
            ),
            const SizedBox(height: 14),

            _card('软件信息', [
              _row('应用名称', AppMeta.appName),
              _row('产品全名', AppMeta.productName),
              _row('客户端版本', AppMeta.clientVersionLabel),
              _row('内容数据版本', '${AppMeta.serverVersion}（随安装包内置）'),
              _row('包名', AppMeta.packageName),
              _row('技术栈', AppMeta.stack),
              _row('数据存放', AppMeta.localUrls),
              Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  '客户端版本随安装包发布；内容数据版本是安装包内置资料的版本号，两者编号体系不同。',
                  style: TextStyle(fontSize: 11.5, height: 1.6, color: AppColors.ink400),
                ),
              ),
            ]),

            _downloadStrip(),

            _card('项目地址与作者', [
              _row('项目地址（GitHub）', hasGithub ? AppMeta.githubUrl : '未配置',
                  trailing: hasGithub
                      ? IconButton(
                          tooltip: '复制项目地址',
                          icon: Icon(Icons.copy_all_outlined, size: 18, color: AppColors.brand),
                          onPressed: () => _copyGithub(context),
                          constraints: const BoxConstraints(),
                          padding: EdgeInsets.zero,
                        )
                      : null),
              _row('最新版本下载', _panUrl.replaceFirst('https://', ''),
                  trailing: IconButton(
                    tooltip: '复制下载页地址',
                    icon: Icon(Icons.copy_all_outlined, size: 18, color: AppColors.brand),
                    onPressed: () => _copyReleases(context),
                    constraints: const BoxConstraints(),
                    padding: EdgeInsets.zero,
                  )),
              _row('网盘下载（蓝奏云）',
                  '${_panUrl.replaceFirst('https://', '')}\n（提取码 $_panPwd）',
                  trailing: IconButton(
                    tooltip: '复制网盘链接与提取码',
                    icon: Icon(Icons.copy_all_outlined, size: 18, color: AppColors.brand),
                    onPressed: () => _copyPan(context),
                    constraints: const BoxConstraints(),
                    padding: EdgeInsets.zero,
                  )),
              _row('作者 / 版权', hasAuthor ? AppMeta.author : '未声明'),
              _row('软件许可', '${AppMeta.licenseName}（代码与自撰材料，禁止商用）'),
              const SizedBox(height: 8),
              Text(
                '本项目为个人非官方学习工具，与任何政党、政府机关、出版社或研究机构'
                '均无隶属关系。仓库内 ${AppMeta.contentWorkCount} 部原著正文的著作权'
                '不属于本项目，归各作者、译者与出版者；权利状态与异议处理见仓库根目录 '
                '${AppMeta.contentNoticeDoc}。',
                style: TextStyle(fontSize: 11.5, height: 1.65, color: AppColors.ink500),
              ),
              const SizedBox(height: 12),
              Wrap(spacing: 8, runSpacing: 8, children: [
                FilledButton.icon(
                  onPressed: _checking ? null : _checkUpdateManual,
                  icon: _checking
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh, size: 18),
                  label: Text(_checking ? '检查中…' : '检查更新'),
                ),
                OutlinedButton.icon(
                  onPressed: _openReleases,
                  icon: const Icon(Icons.system_update_alt, size: 18),
                  label: const Text('去下载页'),
                ),
                OutlinedButton.icon(
                  onPressed: _openPan,
                  icon: const Icon(Icons.cloud_download_outlined, size: 18),
                  label: const Text('打开网盘（蓝奏云）'),
                ),
                OutlinedButton.icon(
                  onPressed: hasGithub ? () => _openGithub(context) : null,
                  icon: const Icon(Icons.open_in_new, size: 18),
                  label: const Text('打开 GitHub'),
                ),
              ]),
            ]),

            _card('交流群', [
              _row('读者交流群', AppMeta.discussionGroup,
                  trailing: IconButton(
                    tooltip: '复制群号',
                    icon: Icon(Icons.copy_all_outlined, size: 18, color: AppColors.brand),
                    onPressed: () => _copyGroup(context),
                    constraints: const BoxConstraints(),
                    padding: EdgeInsets.zero,
                  )),
              const SizedBox(height: 8),
              Text(
                '使用上的问题、学习心得都可以在群里交流；群号复制后到 QQ 加群即可。',
                style: TextStyle(fontSize: 11.5, height: 1.6, color: AppColors.ink400),
              ),
            ]),

            _changelogCard(),

            _card('关于本系统', [
              Text(
                '正统马哲深度学习系统：三条学习路线、逐章精读、章节测验与学情分析。'
                '章节正文随安装包内置，按段落切分、可逐段对照原著；'
                '延伸阅读用不同颜色标注经典原文 / 历史文献 / 民间理论 / 争议版本，'
                '红色争议版本仅供批判；未入正文库的条目只作导读，不冒充原文。',
                style: TextStyle(fontSize: 12.5, height: 1.65, color: AppColors.ink500),
              ),
              const SizedBox(height: 8),
              Text(
                'Flutter 单机应用 · 无外部 CDN 与字体依赖；'
                '安卓版不需要后端（本机引擎读书与测试），'
                '网页版只有朗读合成一项走部署它的那台服务；'
                '默认离线可用：对话由本机检索式生成，不联网、不需要模型密钥。'
                '如需更强生成能力，可在「功能 → LLM 大模型 API 配置」里填入自己的'
                ' API Key（默认只存本机，不上传；自动云备份默认不含），断网或调用失败自动回落本机引擎。',
                style: TextStyle(fontSize: 12.5, height: 1.65, color: AppColors.ink500),
              ),
            ]),

            const SizedBox(height: 4),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => showUsageGuide(context),
                  icon: const Icon(Icons.help_outline_rounded, size: 18),
                  label: const Text('查看软件使用说明'),
                ),
              ),
            ]),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const LegalScreen())),
              icon: const Icon(Icons.privacy_tip_outlined, size: 18),
              label: const Text('隐私政策 · 用户协议 · 免责声明'),
            ),
            const SizedBox(height: 8),
            Text(
              '项目地址与署名来自代码内置常量，客户端不提供修改入口；'
              '需要换仓库地址只能改源码后重新构建。',
              style: TextStyle(fontSize: 11.5, height: 1.6, color: AppColors.ink400),
            ),
          ],
        ),
      ),
    );
  }
}
