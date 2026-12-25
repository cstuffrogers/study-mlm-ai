// 本机数据发生变化时的通知钩子（供自动云备份做防抖上传）。
//
// 单独成文件避免 LocalDb 直接依赖云备份服务（循环依赖 + 保持离线层纯粹）。
class DataChangeHook {
  DataChangeHook._();

  static final List<void Function()> _listeners = <void Function()>[];

  static void add(void Function() listener) {
    if (!_listeners.contains(listener)) _listeners.add(listener);
  }

  static void remove(void Function() listener) {
    _listeners.remove(listener);
  }

  static void notify() {
    for (final l in List<void Function()>.from(_listeners)) {
      try {
        l();
      } catch (_) {
        // 通知失败不能影响正常保存数据
      }
    }
  }
}
