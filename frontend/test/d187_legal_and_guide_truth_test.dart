// D187 —— 法务页与使用说明不许说和实现不符的话。
//
// 本轮实测到的四件事：
//   1. 隐私政策写「唯一可能的外发请求」只有在线模型调用 —— 安卓冷启动还会去
//      GitHub 查一次更新（main.dart `_checkUpdateAfterLaunch`）。
//   2. 隐私政策写「只申请网络权限」—— merged manifest 里还有
//      `REQUEST_INSTALL_PACKAGES`（应用内更新装包用）。
//   3. 著作权保护期写死「至 2026-12-31」，2027-01-01 起这句话就成了错话，
//      而发版不会跟着日期走 → 改为按当天日期算。
//   4. 使用说明还留着 D176 之前的出题口径（「每个知识点配 3 道客观题…从中选题」），
//      并且有一句「下完再单独问一句『现在装吗』」重复了两遍。

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:marxism_reader/config/app_meta.dart';

String _src(String p) => File(p).readAsStringSync();

void main() {
  group('著作权保护期按日期算', () {
    test('保护期内仍是 75 部', () {
      expect(AppMeta.copyrightPendingCountAt(DateTime(2026, 12, 1)), 75);
      expect(AppMeta.copyrightPendingCountAt(DateTime(2026, 12, 31)), 75);
    });

    test('届满后自动归零，不用改代码也不用发版', () {
      expect(AppMeta.copyrightPendingCountAt(DateTime(2027, 1, 1)), 0);
      expect(AppMeta.copyrightPendingCountAt(DateTime(2030, 6, 1)), 0);
    });

    test('法律页用的是按日期算的那一支，不是写死的常量', () {
      final legal = _src('lib/screens/legal_screen.dart');
      expect(legal, contains('AppMeta.copyrightPendingCountAt(DateTime.now())'));
      expect(legal, contains('if (pending > 0)'));
    });
  });

  group('隐私政策与实现对齐', () {
    final legal = _src('lib/screens/legal_screen.dart');

    test('外发请求要写明「检查更新」这一类，不再是「唯一」', () {
      // D203：朗读合成也是一处外发请求，原来写「只有两类」然后又补一句朗读，自相矛盾
      expect(legal, contains('只有下面六处'));
      expect(legal, contains('④ **自动云备份**'),
          reason: '可选的云备份会上传备份文件，必须单独列出');
      expect(legal, contains('⑤ **云端对话分析**'),
          reason: '云端分析会上传脱敏对话与匿名令牌，必须单独列出');
      expect(legal, contains('⑥ **学习使用情况自动上传**'),
          reason: 'D317 首次启动同意后会自动上传学习行为，必须单独列出');
      expect(legal, contains('内置云端服务'),
          reason: '云端地址已内置，隐私政策不能再写让用户自己填写服务地址');
      expect(legal, isNot(contains('填写自己部署的服务地址')));
      expect(legal, isNot(contains('向你配置的云端服务')));
      expect(legal, contains('③ **网页版朗读**'),
          reason: '朗读请求把正文发出去，必须单独成条');
      // D196：查询更新与下载安装包也是外发请求，要一并写明；
      // D294：更新只走蓝奏云、不再查 GitHub，法务页必须如实写蓝奏云
      expect(legal, contains('安卓版查更新'));
      expect(legal, contains('下载安装包'));
      expect(legal, contains('蓝奏云'));
      expect(legal, isNot(contains('向 GitHub')));
      expect(legal, isNot(contains('唯一可能的外发请求')));
    });

    test('权限段落要如实列出安装未知应用', () {
      expect(legal, contains('安装未知应用'));
      expect(legal, isNot(contains('只申请网络权限')));
      // 仍然要守住「不申请这些」的清单
      expect(legal, contains('不申请相机、麦克风、通讯录、位置、存储、后台自启'));
      // D295：连续朗读后台保活用到前台服务与唤醒锁，隐私政策必须如实写明
      expect(legal, contains('前台服务与唤醒锁'));
      expect(legal, contains('连续朗读中'));
      expect(legal, isNot(contains('只申请两项系统权限')));
    });

    test('备份是文件导出，不是「一段文本」', () {
      expect(legal, contains('导出成备份文件'));
      expect(legal, isNot(contains('备份成一段文本')));
    });
  });

  group('使用说明与现行口径一致', () {
    final guide = _src('lib/widgets/guide_dialog.dart');

    test('出题口径是「每个知识点只出一道」，不是「3 道客观题里挑」', () {
      expect(guide, contains('每个知识点只出一道题'));
      expect(guide, isNot(contains('3 道客观题')));
      expect(guide, isNot(contains('章节测试的出题口径：每个知识点配')));
    });

    test('更新流程按现行口径写：只走蓝奏云与浏览器，不再说后台下载', () {
      expect(guide, contains('只走蓝奏云'));
      expect(guide, contains('去蓝奏云下载'));
      expect(guide, isNot(contains('后台下载')));
      expect(guide, isNot(contains('现在装吗')));
    });
  });
}
