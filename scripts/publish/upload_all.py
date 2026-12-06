# -*- coding: utf-8 -*-
"""自动上传的总调度：构建（可选）→ 蓝奏云 → 夸克网盘 → 汇总。

为什么把中文输出全放在这个 Python 文件里，而不是写在 .bat 里：
  .bat 里的中文会被 cmd 按「读文件时的代码页」解释。文件是 UTF-8、而
  cmd 默认是 GBK 时会逐字节错位，`echo` 出来的中文被劈成碎片，连
  `(...)` 块里的命令都会被当成新行解析——实测会报
  `'程）----' is not recognized`。所以 .bat 只留纯 ASCII 当壳子，
  中文一律从这里 print（Python 走 WriteConsoleW，跟代码页无关）。

两个网盘是「各跑各的」：一个失败不影响另一个，最后汇总。
"""
from __future__ import annotations

import argparse
import shutil
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from upload_common import (  # noqa: E402
    CONF_DIR,
    RESULT_PATH,
    ROOT,
    human,
    resolve_apk,
    say,
)

DEFAULT_APK = ROOT / "frontend" / "build" / "app" / "outputs" / "flutter-apk" / "app-release.apk"


def read_version() -> str:
    """读 pubspec 里的版本号，只用于显示。"""
    p = ROOT / "frontend" / "pubspec.yaml"
    if not p.exists():
        return "未知"
    for line in p.read_text(encoding="utf-8", errors="replace").splitlines():
        if line.startswith("version:"):
            return line.split(":", 1)[1].strip()
    return "未知"


def _flutter_exe() -> str | None:
    """找 flutter 可执行文件。

    Windows 上 subprocess 传裸 "flutter" 不会像 shell 那样去 PATH 里匹配
    .bat/.cmd 扩展名，会直接 FileNotFoundError（实测）。所以先 shutil.which，
    再补 .bat/.cmd 候选。
    """
    for name in ("flutter", "flutter.bat", "flutter.cmd", "flutter.exe"):
        p = shutil.which(name)
        if p:
            return p
    return None


def build_apk() -> bool:
    say()
    say("[构建] flutter build apk --release …（约 2 分钟）")
    exe = _flutter_exe()
    if not exe:
        say("[失败] 找不到 flutter 命令：把它加进 PATH，或先手动构建安装包。")
        return False
    try:
        rc = subprocess.call(
            [exe, "build", "apk", "--release"],
            cwd=str(ROOT / "frontend"),
        )
    except OSError as e:
        say(f"[失败] 调用 flutter 失败：{e}")
        return False
    if rc != 0:
        say(f"[失败] 构建失败（退出码 {rc}），未上传。")
        return False
    if not DEFAULT_APK.exists():
        say(f"[失败] 构建结束了但没找到 {DEFAULT_APK}")
        return False
    return True


def run_step(title: str, script: str, apk: Path) -> tuple[bool, str]:
    """跑单个上传脚本，返回 (是否成功, 失败摘要)。"""
    say()
    say(f"---- {title} ----")
    rc = subprocess.call([sys.executable, str(HERE / script), "--apk", str(apk)])
    if rc == 0:
        return True, ""
    if rc == 2:
        return False, "配置或 Cookie 有问题（见上方提示）"
    return False, f"上传失败（退出码 {rc}）"


def main() -> int:
    ap = argparse.ArgumentParser(description="构建并上传安装包到蓝奏云与夸克网盘")
    ap.add_argument("apk", nargs="?", help="要上传的文件（默认构建产物）")
    ap.add_argument("--build", action="store_true", help="先重新构建安装包")
    args = ap.parse_args()

    say("============================================================")
    say(f"  自动上传   版本 {read_version()}")
    say("============================================================")

    # 1) 配置模板（已存在就不覆盖）
    from init_conf import main as init_conf_main  # noqa: E402
    init_conf_main()

    # 2) 决定要传哪个文件
    apk_path = Path(args.apk) if args.apk else DEFAULT_APK
    need_build = args.build or not apk_path.exists()
    if need_build:
        if args.apk:
            say(f"[失败] 指定的文件不存在：{apk_path}")
            return 2
        if not build_apk():
            return 2

    apk = resolve_apk(str(apk_path))
    say()
    say(f"[安装包] {apk}")
    say(f"         大小 {human(apk.stat().st_size)}")
    if CONF_DIR.glob("*.txt"):
        say(f"         配置 {CONF_DIR}")

    # 3) 两个网盘依次上传（互不影响）
    lz_ok, lz_err = run_step("蓝奏云", "lanzou_upload.py", apk)
    qk_ok, qk_err = run_step("夸克网盘", "quark_upload.py", apk)

    # 4) 汇总
    say()
    say("============================================================")
    say(f"  蓝奏云    {'成功' if lz_ok else '失败 - ' + lz_err}")
    say(f"  夸克网盘  {'成功' if qk_ok else '失败 - ' + qk_err}")
    if RESULT_PATH.exists():
        say()
        say(f"  上传记录：{RESULT_PATH}")
        say("  （记录里有文件名、大小、文件 id 与分享页，可用来核对）")
    if not (lz_ok and qk_ok):
        say()
        say("  说明：两个网盘分开跑，一个失败不影响另一个。")
        say("        Cookie 过期是最常见原因，重新复制一次再跑即可。")
    say("============================================================")

    if lz_ok and qk_ok:
        return 0
    return 3


if __name__ == "__main__":
    sys.exit(main())
