#!/usr/bin/env python3
"""从 Flutter Web 产物里剔掉「Web 端用不到的原生插件资源」。

背景（为什么需要这一步）
------------------------
2026-12 加入「本地语音包」后，App 依赖了 `sherpa_onnx`（原生离线语音合成）。
这个包除了 Android/Win/Linux 的 `.so`，还附带了 Web 版实现 `sherpa_onnx_web`：
17 MB 的 `.wasm` + `.js`，Flutter 构建 Web 时会**无条件**把这些资源拷进
`build/web/assets/packages/sherpa_onnx_web/`，哪怕我们的 Web 端一行都不调用它。

Web 端（浏览器）本来没有「本地语音包」这条能力（见 lib/services/sherpa/
sherpa_backend_stub.dart：supported 恒为 false，设置页只显示说明、不给下载按钮），
所以这 17 MB 是纯死重：电脑版网页 zip 会从 27.5 MB 涨到约 44 MB。

用法
----
    python scripts/prune_web_build.py <web 产物目录>

    # 例（发版时：--base-href=/ 的电脑版包）
    MSYS_NO_PATHCONV=1 flutter build web ... -o E:/xxmz/.local/web_local
    python scripts/prune_web_build.py E:/xxmz/.local/web_local

删的是**构建产物**，不是源码；下次构建又会生成，所以发版流程里要再跑一次
（或者自己改 flutter 的 asset 配置，但那属于 hack，不如这一步直白）。

安全口径：只删 `assets/packages/sherpa_onnx_web` 这一个目录，路径写死、
不递归扫描其它资源，删错了也只是「Web 端少了个用不到的功能」。
"""
import os
import shutil
import sys

# 只认这一条（相对 web 产物的路径），写死避免误删别的东西。
TARGET = os.path.join("assets", "packages", "sherpa_onnx_web")


def dir_size(path: str) -> int:
    total = 0
    for root, _dirs, files in os.walk(path):
        for name in files:
            fp = os.path.join(root, name)
            try:
                total += os.path.getsize(fp)
            except OSError:
                pass
    return total


def main(argv) -> int:
    if len(argv) != 2:
        print("用法：python scripts/prune_web_build.py <web 产物目录>")
        return 2
    root = argv[1]
    if not os.path.isdir(root):
        print(f"目录不存在：{root}")
        return 2
    # 兜底：确认这确实是 Flutter Web 产物（有 index.html），否则不碰。
    if not os.path.isfile(os.path.join(root, "index.html")):
        print(f"不像 Flutter Web 产物（没有 index.html）：{root}")
        return 2

    target = os.path.join(root, TARGET)
    if not os.path.isdir(target):
        print(f"没有 {TARGET}，无需处理。")
        return 0

    freed = dir_size(target)
    shutil.rmtree(target)
    print(f"已删除 {TARGET}：{freed} 字节（约 {freed / 1048576:.1f} MB）")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
