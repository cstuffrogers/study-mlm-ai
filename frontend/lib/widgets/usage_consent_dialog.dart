// 首次启动的学习使用情况上传授权弹窗（D317）。
//
// 只在首次启动（或授权文案版本升级）时弹一次；不同意也能完整使用本地功能，
// 之后可在「云端对话分析」页重新开启/关闭。
import 'package:flutter/material.dart';

import '../services/cloud/usage_consent.dart';
import '../theme/app_theme.dart';

/// 返回用户本次的选择；已经决定过或用户没选就返回 null。
Future<bool?> maybeShowUsageConsent(BuildContext context) async {
  final current = await UsageConsentStore.read();
  if (current.decided) return null;
  if (!context.mounted) return null;
  final accepted = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const _UsageConsentDialog(),
  );
  if (accepted == null) return null;
  await UsageConsentStore.save(granted: accepted);
  return accepted;
}

class _UsageConsentDialog extends StatelessWidget {
  const _UsageConsentDialog();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopScope(
      canPop: false,
      child: AlertDialog(
        backgroundColor: AppColors.card,
        title: const Text('隐私与学习数据'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '为了给你生成学习分析和后续学习建议，同意后会把下面的学习使用情况自动上传到内置云端服务：',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: AppColors.ink700,
                  height: 1.6,
                ),
              ),
              const SizedBox(height: 10),
              const _Bullet('页面访问与每页停留时长、前后台学习时长'),
              const _Bullet('对话记录、答题记录、测试与学习进度'),
              const _Bullet('概念掌握度、学情信号、笔记索引、写作记录'),
              const SizedBox(height: 10),
              Text(
                '上传前会先在本机脱敏（移除邮箱、链接、手机号、证件号），并生成随机匿名设备号区分数据归属；不会上传大模型 API Key、云备份密码等设置，也不含姓名、账号或广告标识。',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppColors.ink500,
                  height: 1.6,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '不同意也可以正常使用全部本地功能。同意后可在「云端对话分析」页随时关闭自动上传，也可以在那里删除云端学习记录。',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppColors.ink500,
                  height: 1.6,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('暂不同意'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('同意并开启'),
          ),
        ],
      ),
    );
  }
}

class _Bullet extends StatelessWidget {
  const _Bullet(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 7),
            child: Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(
                color: AppColors.brand,
                shape: BoxShape.circle,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: AppColors.ink700,
                    height: 1.5,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}
