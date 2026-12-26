// D279：应用内更新接蓝奏云（国内通道）的门禁。
//
// 盯住的四件事：
//  ① 能从分享页抠出文件列表接口需要的参数（蓝奏把变量名随机化，脚本不能写死名字；
//    接口地址也跟页面走：旧版 filemoreajax / 新版 apifile2 的 ajaxfolder）；
//  ② 能从文件列表 JSON 里读出「最新是哪一版 + 那个文件的下载页地址」；
//  ③ 查到就用浏览器下（蓝奏最后的 CDN 有阿里云反爬，App 内不硬算）；
//  ④ 蓝奏查不到即按无更新处理，不查 GitHub，不打扰阅读。
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:marxism_reader/config/app_meta.dart';
import 'package:marxism_reader/services/app_update.dart';
import 'package:marxism_reader/services/lanzou_update.dart';
import 'package:marxism_reader/widgets/update_dialog.dart';

/// 真·分享页结构（2026-12-10 抓取，变量名保持它当时的随机样子）。
const String _shareHtml = '''
<script>
	var pwd;
	var pgs;
	var ibhahh = '1796914145';
	var _hfmja = 'ef915c6c52b0782ba50c9581c474719f';
	pgs =1;
	function file(){
		var pwd = document.getElementById('pwd').value;
		\$.ajax({
			type : 'post',
			url : '/filemoreajax.php?file=14338738',
			data : {
			'lx':2,
			'fid':14338738,
			'uid':'5616287',
			'puid':'BTBRMAhkAGJVMQFvCmldcVswADIAZlNnVmhWYVQ7UGQJPQJgCnoAZlQyBmIBYwY3UDwCNwBp',
			'pg':pgs,
			'rep':'0',
			't':ibhahh,
			'k':_hfmja,
			'up':1,
						'ls':1,
			'pwd':pwd			}
	});
}
</script>
''';

/// 新版分享页（2026-12-26 实测抓取）：列表接口换到 apifile2 的 ajaxfolder.php。
const String _shareHtmlNew = '''
<script>
	var ingg3b ='唯物马哲精读App';
	document.getElementById('sp_name').innerHTML=ingg3b;	var pwd;
	var pgs;
	var ibjrzp = '1798300666';
	var _hi41i = 'fc6735b8423060bdc285e78ca78a31f4';
	pgs =1;
	function file(){
		var pwd = document.getElementById('pwd').value;
		\$.ajax({
			type : 'post',
			url : 'https://apifile2.woozooo.com/ajaxfolder.php?file=14338738',
			data : {
			'lx':2,
			'fid':14338738,
			'uid':'5616287',
			'puid':'BjMBYAllBWdSNgBuAGNUeFE6BjRUMgsxVmIGMFwwUmMCNFAxD39QNgJkBWEDYVZnVTlXYl82',
			'pg':pgs,
			'rep':'0',
			't':ibjrzp,
			'k':_hi41i,
			'up':1,
						'ls':1,
			'pwd':pwd			},
			dataType : 'json'
	});
}
</script>
''';

const String _listingJson = '''
{"zt":1,"info":"sucess","text":[
 {"icon":"zip","t":0,"id":"ia7HC4j8kapc?webpage=ATBaOgltVDYCbQRjVzdda1Q4AjEEJwIzVmJVZVM8U2VXZwFhWzJVMwErAmU_c",
  "name_all":"xxmz-1.7.15-web.zip","size":"26.3 M","time":"1 小时前","duan":"i4j8kap","p_ico":0},
 {"icon":"apk","t":0,"id":"ikX9x4j8k63g?webpage=AzJSMlo_bA2EIZ1YxAmIHMVA8ADNQcwMyVWFSYlE_bATcHN1EzCmAAYlJ4BmE_c",
  "name_all":"xxmz-1.7.15-android-universal.apk","size":"80.8 M","time":"1 小时前","duan":"i4j8k63","p_ico":0}]}
''';

void main() {
  group('分享页参数', () {
    test('能抠出 fid/uid/puid/t/k（变量名是随机的，不能写死）', () {
      final p = parseShareParams(_shareHtml, origin: 'https://wwawm.lanzouv.com');
      expect(p, isNotNull);
      expect(p!.fid, '14338738');
      expect(p.uid, '5616287');
      expect(p.puid, startsWith('BTBRMAhk'));
      expect(p.t, '1796914145');
      expect(p.k, 'ef915c6c52b0782ba50c9581c474719f');
      expect(p.origin, 'https://wwawm.lanzouv.com');
      expect(p.apiUrl, 'https://wwawm.lanzouv.com/filemoreajax.php?file=14338738');
    });

    test('新版分享页（apifile2 的 ajaxfolder.php）也认得', () {
      final p = parseShareParams(_shareHtmlNew, origin: 'https://wwawm.lanzouv.com');
      expect(p, isNotNull);
      expect(p!.fid, '14338738');
      expect(p.uid, '5616287');
      expect(p.puid, startsWith('BjMBYAll'));
      expect(p.t, '1798300666');
      expect(p.k, 'fc6735b8423060bdc285e78ca78a31f4');
      expect(p.apiUrl,
          'https://apifile2.woozooo.com/ajaxfolder.php?file=14338738');
    });

    test('换了变量名也认得（蓝奏每次下发名字不同）', () {
      final html = _shareHtml
          .replaceAll('ibhahh', 'zz_qwe9')
          .replaceAll('_hfmja', 'k_tmp123');
      final p = parseShareParams(html, origin: 'https://wwawm.lanzouv.com');
      expect(p?.t, '1796914145');
      expect(p?.k, 'ef915c6c52b0782ba50c9581c474719f');
    });

    test('页面改版抠不全时返回 null，不抛异常', () {
      expect(parseShareParams('<html>502</html>'), isNull);
      final noPuid = _shareHtml.replaceAll("'puid':'", "'xxuid':'");
      expect(parseShareParams(noPuid), isNull);
    });

    test('没传 origin 时用 AppMeta 的分享地址兜底', () {
      final p = parseShareParams(_shareHtml);
      expect(p?.origin, Uri.parse(AppMeta.lanzouShareUrl).origin);
    });
  });

  group('文件列表 → 最新 APK', () {
    test('读出 1.7.15，并给出该 apk 的下载页地址', () {
      final info = pickLatestApk(_listingJson,
          origin: 'https://wwawm.lanzouv.com');
      expect(info, isNotNull);
      expect(info!.version, '1.7.15');
      expect(info.tagName, 'v1.7.15');
      expect(info.sourceLabel, '蓝奏云');
      expect(info.downloadPageUrl,
          startsWith('https://wwawm.lanzouv.com/ikX9x4j8k63g?webpage='));
      // 80.8 M ≈ 84.7 MB（与 APK 实际 84,735,396 B 同一量级）
      expect(info.apkSize, greaterThan(80 * 1024 * 1024));
      expect(info.hasApk, isFalse, reason: '没有直链，必须走浏览器');
      expect(info.viaBrowser, isTrue);
    });

    test('多个 apk 同时躺着时取版本最高的那个', () {
      final json = jsonEncode({
        'zt': 1,
        'text': [
          {'id': 'aaaa?webpage=x', 'name_all': 'xxmz-1.7.9-android-universal.apk', 'size': '70 M'},
          {'id': 'bbbb?webpage=y', 'name_all': 'xxmz-1.7.16-android-universal.apk', 'size': '81 M'},
          {'id': 'cccc?webpage=z', 'name_all': 'xxmz-1.7.10-android-universal.apk', 'size': '71 M'},
        ],
      });
      final info = pickLatestApk(json, origin: 'https://h');
      expect(info?.version, '1.7.16');
      expect(info?.downloadPageUrl, 'https://h/bbbb?webpage=y');
    });

    test('密码错 / 空文件夹 / 非 JSON 一律 null', () {
      expect(pickLatestApk('{"zt":3,"info":"密码不正确"}', origin: 'https://h'),
          isNull);
      expect(pickLatestApk('{"zt":2,"text":[]}', origin: 'https://h'), isNull);
      expect(pickLatestApk('<html>', origin: 'https://h'), isNull);
    });

    test('同版本同时有通用包与 64 位包：优先通用包（谁装都能用）', () {
      final json = jsonEncode({
        'zt': 1,
        'text': [
          {'id': 'arm', 'name_all': 'xxmz-1.7.20-android-arm64-v8a.apk', 'size': '66.9 M'},
          {'id': 'uni', 'name_all': 'xxmz-1.7.20-android-universal.apk', 'size': '107.7 M'},
        ],
      });
      expect(pickLatestApk(json, origin: 'https://h')?.downloadPageUrl,
          'https://h/uni');
      // 反着排也一样，顺序不影响结论
      final reversed = jsonEncode({
        'zt': 1,
        'text': [
          {'id': 'uni', 'name_all': 'xxmz-1.7.20-android-universal.apk', 'size': '107.7 M'},
          {'id': 'arm', 'name_all': 'xxmz-1.7.20-android-arm64-v8a.apk', 'size': '66.9 M'},
        ],
      });
      expect(pickLatestApk(reversed, origin: 'https://h')?.downloadPageUrl,
          'https://h/uni');
    });

    test('32 位机：只含 64 位的包当没查到（拿不到能装的包即无更新）', () {
      final json = jsonEncode({
        'zt': 1,
        'text': [
          {'id': 'arm', 'name_all': 'xxmz-1.7.20-android-arm64-v8a.apk', 'size': '66.9 M'},
        ],
      });
      expect(pickLatestApk(json, origin: 'https://h', deviceIs64Bit: false),
          isNull);
      expect(pickLatestApk(json, origin: 'https://h')?.version, '1.7.20');
    });

    test('32 位机 + 只有 32 位能装的旧版通用包：仍给出那个旧版', () {
      final json = jsonEncode({
        'zt': 1,
        'text': [
          {'id': 'old', 'name_all': 'xxmz-1.7.18-android-universal.apk', 'size': '60 M'},
          {'id': 'arm', 'name_all': 'xxmz-1.7.20-android-arm64-v8a.apk', 'size': '66.9 M'},
        ],
      });
      final info = pickLatestApk(json, origin: 'https://h', deviceIs64Bit: false);
      expect(info?.version, '1.7.18');
      expect(info?.downloadPageUrl, 'https://h/old');
    });

    test('只有 web zip、没有 apk 时返回 null（更新只认安装包）', () {
      final json = jsonEncode({
        'zt': 1,
        'text': [
          {'id': 'ia7', 'name_all': 'xxmz-1.7.15-web.zip', 'size': '26.3 M'},
        ],
      });
      expect(pickLatestApk(json, origin: 'https://h'), isNull);
    });
  });

  group('小工具', () {
    test('文件名读版本号', () {
      expect(versionFromApkName('xxmz-1.7.15-android-universal.apk'), '1.7.15');
      expect(versionFromApkName('xxmz-1.7.15.apk'), '1.7.15');
      expect(versionFromApkName('app-release.apk'), isNull);
      expect(versionFromApkName('xxmz-web.zip'), isNull);
    });

    test('蓝奏的大小文案换算', () {
      expect(sizeLabelToBytes('80.8 M'), (80.8 * 1024 * 1024).round());
      expect(sizeLabelToBytes('512 K'), 512 * 1024);
      expect(sizeLabelToBytes(''), 0);
    });
  });

  group('联网取列表（MockClient）', () {
    test('两步请求成功后拿到最新版本', () async {
      var calls = 0;
      final client = MockClient((req) async {
        calls++;
        if (req.method == 'GET') {
          expect(req.url.toString(), AppMeta.lanzouShareUrl);
          return http.Response.bytes(utf8.encode(_shareHtml), 200,
              headers: {'content-type': 'text/html; charset=utf-8'});
        }
        // 第二步：文件列表，必须带上密码，否则等于白查
        expect(req.url.path, '/filemoreajax.php');
        expect(req.url.queryParameters['file'], '14338738');
        expect(req.body, contains('pwd=${AppMeta.lanzouSharePwd}'));
        return http.Response.bytes(utf8.encode(_listingJson), 200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      });
      final info = await fetchLanzouRelease(client: client);
      expect(calls, 2);
      expect(info?.version, '1.7.15');
      expect(info?.viaBrowser, isTrue);
    });

    test('分享页抠不到参数时直接放弃，不再发第二个请求', () async {
      var calls = 0;
      final client = MockClient((_) async {
        calls++;
        // 用 bytes 回，string 形式的 Response 按 latin1 编码会先抛错，测不到解析分支
        return http.Response.bytes(utf8.encode('<html>改了</html>'), 200,
            headers: {'content-type': 'text/html; charset=utf-8'});
      });
      expect(await fetchLanzouRelease(client: client), isNull);
      expect(calls, 1);
    });

    test('新版分享页：第二步发到页面里写的 apifile2 接口', () async {
      var calls = 0;
      final client = MockClient((req) async {
        calls++;
        if (req.method == 'GET') {
          return http.Response.bytes(utf8.encode(_shareHtmlNew), 200,
              headers: {'content-type': 'text/html; charset=utf-8'});
        }
        expect(req.url.toString(),
            'https://apifile2.woozooo.com/ajaxfolder.php?file=14338738');
        expect(req.body, contains('pwd=${AppMeta.lanzouSharePwd}'));
        expect(req.body, contains('k=fc6735b8423060bdc285e78ca78a31f4'));
        return http.Response.bytes(utf8.encode(_listingJson), 200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      });
      final info = await fetchLanzouRelease(client: client);
      expect(calls, 2);
      expect(info?.version, '1.7.15');
    });

    test('网络异常返回 null（调用方按无更新处理）', () async {
      final client = MockClient((_) async => throw const SocketLikeError());
      expect(await fetchLanzouRelease(client: client), isNull);
    });
  });

  group('更新来源顺序与展示', () {
    test('checkUpdate 只查蓝奏云，不查 GitHub', () {
      final src = File('lib/services/app_update.dart').readAsStringSync();
      final iLanzou = src.indexOf('fetchLanzouRelease(');
      expect(iLanzou, greaterThan(-1),
          reason: '更新来源只有蓝奏云，必须查它');
      // 不查 GitHub：蓝奏查不到即按无更新处理，不留兜底
      expect(src, isNot(contains('fetchLatestRelease')));
      expect(src, isNot(contains('api.github.com')));
      // 蓝奏给不出列表就直接返回 null，不回退
      expect(src, contains('if (lanzou == null) return null;'));
    });

    test('蓝奏地址与提取码写死在 AppMeta，且是真实可用的 https', () {
      expect(AppMeta.isValidUrl(AppMeta.lanzouShareUrl), isTrue);
      expect(AppMeta.lanzouShareUrl, contains('lanzouv.com'));
      expect(AppMeta.lanzouSharePwd, isNotEmpty);
    });

    test('viaBrowser 的三个分支', () {
      const direct = ReleaseInfo(
          version: '1.0.0', tagName: 'v1.0.0', apkUrl: 'https://x/a.apk',
          apkSize: 1, notes: '');
      const browser = ReleaseInfo(
          version: '1.0.0', tagName: 'v1.0.0', apkUrl: null, apkSize: 1, notes: '',
          downloadPageUrl: 'https://y/page', sourceLabel: '蓝奏云');
      const nothing = ReleaseInfo(
          version: '1.0.0', tagName: 'v1.0.0', apkUrl: null, apkSize: 0, notes: '');
      expect(direct.viaBrowser, isFalse);
      expect(browser.viaBrowser, isTrue);
      expect(nothing.viaBrowser, isFalse);
      expect(browser.sourceLabel, '蓝奏云');
    });

    testWidgets('蓝奏来源时按钮是「去蓝奏云下载」，没有后台下载按钮', (tester) async {
      const info = ReleaseInfo(
        version: '1.7.16',
        tagName: 'v1.7.16',
        apkUrl: null,
        apkSize: 84 * 1024 * 1024,
        notes: '',
        downloadPageUrl: 'https://wwawm.lanzouv.com/ikX9x',
        sourceLabel: '蓝奏云',
      );
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () => showUpdateDialog(ctx, info),
              child: const Text('打开'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('打开'));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('发现新版本 1.7.16'), findsOneWidget);
      expect(find.text('去蓝奏云下载'), findsOneWidget);
      expect(find.text('下载更新'), findsNothing,
          reason: '蓝奏没有直链，不能给一个点了会失败的按钮');
      expect(find.text('稍后'), findsOneWidget);
      // 正文要说清「交给浏览器」，不能沿用「后台下载」那套话
      expect(find.textContaining('浏览器'), findsWidgets);
    });
  });
}

/// 模拟 SocketException（不引入 dart:io 依赖，测试跑在任意平台上都行）。
class SocketLikeError implements Exception {
  const SocketLikeError();
  @override
  String toString() => 'SocketLikeError: 网络不通';
}
