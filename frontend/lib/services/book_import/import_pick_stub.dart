// 选本机文件：没有平台实现的场合（纯 VM 单测）。
import 'import_pick_types.dart';

bool get canPickDocument => false;

Future<PickedDocument?> pickDocument() async {
  throw ImportPickException('当前环境没有文件选择器，请在手机上或用浏览器打开后再导入。');
}
