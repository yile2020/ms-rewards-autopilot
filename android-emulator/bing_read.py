"""macOS 安卓模拟器入口。由 rewards.sh 的 emulator 和 phone 命令调用。"""
import os
import re
import subprocess
import sys
import time
import xml.etree.ElementTree as ET
from contextlib import contextmanager
from pathlib import Path

SDK = Path(os.getenv("ANDROID_HOME") or os.getenv("ANDROID_SDK_ROOT") or
           Path.home() / "Library/Android/sdk").expanduser()
ADB = SDK / "platform-tools/adb"
EMULATOR = SDK / "emulator/emulator"
BING = "com.microsoft.bing"


def run(*args, check=True):
    result = subprocess.run(args, capture_output=True, encoding="utf-8", timeout=25)
    if check and result.returncode:
        raise RuntimeError(result.stderr.strip() or f"{args[0]} 执行失败（{result.returncode}）")
    return result.stdout.strip()


def devices():
    # 从不把 USB 设备、网络设备或默认的 ANDROID_SERIAL 当作候选。
    return re.findall(r"^(emulator-\d+)[ \t]+device\b", run(ADB, "devices"), re.M)


def find_device(name):
    serials = devices()
    if name:
        for serial in serials:
            lines = run(ADB, "-s", serial, "emu", "avd", "name", check=False).splitlines()
            if lines and lines[0] == name:
                return serial
        return None
    if len(serials) > 1:
        raise RuntimeError("有多台模拟器正在运行，请设置 PHONE_AVD 指定一台")
    return serials[0] if serials else None


@contextmanager
def connect(name, dry_run, *, keep_open=False):
    if not os.access(ADB, os.X_OK):
        raise RuntimeError(f"找不到 {ADB}，请检查 ANDROID_HOME 和 Android SDK Platform-Tools")
    serial = find_device(name)
    process = None
    try:
        if not serial:
            if not os.access(EMULATOR, os.X_OK):
                raise RuntimeError(f"找不到 {EMULATOR}，请先安装 Android Emulator")
            names = [s for s in run(EMULATOR, "-list-avds").splitlines() if re.fullmatch(r"[\w.-]+", s)]
            if not names:
                raise RuntimeError("请先在 Android Studio 里创建虚拟设备")
            if name and name not in names:
                raise RuntimeError(f"没有名为 {name} 的虚拟设备，可用设备：{', '.join(names)}")
            if dry_run:
                raise RuntimeError(f"只读检查不会开机，请先启动 {name or ' / '.join(names)} 并打开必应首页")
            if not name and len(names) != 1:
                raise RuntimeError(f"请设置 PHONE_AVD 选择虚拟设备：{', '.join(names)}")
            name = name or names[0]
            print(f"正在启动模拟器 {name} ...")
            process = subprocess.Popen(
                [EMULATOR, "-avd", name],
                stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL if keep_open else None,
                start_new_session=keep_open,
            )

        deadline = time.monotonic() + (5 if dry_run else 240)
        while time.monotonic() < deadline:
            if process and process.poll() is not None:
                raise RuntimeError(f"模拟器 {name} 启动失败")
            if not serial:
                serial = find_device(name)
            if serial and run(ADB, "-s", serial, "shell", "getprop", "sys.boot_completed", check=False) == "1":
                print(f"已连接 {serial}" + (f"（{name}）" if name else ""))
                if keep_open:
                    # 确认开机后把窗口留给用户。启动失败或超时仍由 finally 清理。
                    process = None
                yield serial
                return
            time.sleep(2)
        raise RuntimeError("等待模拟器开机超时")
    finally:
        # 只关闭自己启动的进程，不能按设备列表顺序发送 emu kill。
        if process and process.poll() is None:
            process.terminate()
            try:
                process.wait(timeout=15)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait()


def bounds(node, width, height):
    match = re.fullmatch(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]", node.get("bounds", ""))
    if match:
        left, top, right, bottom = map(int, match.groups())
        if left < right <= width and top < bottom <= height:
            return left, top, right, bottom
    return None


def native_article(card, width, height):
    # 必应中国版把标题、来源、广告标记和播放按钮放在同一卡片的不同子节点里。
    prefix = BING + ":id/sa_hp_native_list_item_"
    fields = {n.get("resource-id")[len(prefix):]: n for n in card.iter("node")
              if n.get("resource-id", "").startswith(prefix)}
    if any(key.startswith(("ad_", "video_")) for key in fields):
        return None
    if "title" not in fields or "provider_title" not in fields:
        return None
    title = fields["title"].get("text", "").strip()
    provider = fields["provider_title"].get("text", "")
    box = bounds(fields["title"], width, height)
    if not title or not box or not re.search(r"·\s*\d+", provider):
        return None
    if re.search(r"广告|廣告|\bAd\b|Sponsored", provider, re.I):
        return None
    left, top, right, bottom = box
    # 标题居中点击，避开顶部悬浮搜索栏、底部导航和卡片的点赞/分享按钮。
    if top >= height * 0.18 and bottom <= height * 0.91:
        return title, (left + right) // 2, (top + bottom) // 2
    return None


def parse_screen(xml, width, height):
    end = xml.rfind("</hierarchy>")
    if end < 0:
        raise RuntimeError("无法读取模拟器界面，请确认屏幕已解锁")
    root = ET.fromstring(xml[xml.index("<hierarchy"):end + len("</hierarchy>")])
    home, articles = None, []
    for node in root.iter("node"):
        if node.get("package") != BING:
            continue
        if node.get("resource-id") == BING + ":id/sa_hp_native_list_item_container":
            item = native_article(node, width, height)
            if item:
                articles.append(item)
            continue
        box = bounds(node, width, height)
        if not box:
            continue
        left, top, right, bottom = box
        desc = node.get("content-desc", "")
        x, y = (left + right) // 2, (top + bottom) // 2
        if re.fullmatch("主页|首页|主頁|首頁|Home", desc, re.I) and y > height * 0.8:
            home = (x, y)
        article = re.match(r"(.+?), · \d+", desc)
        if not article or re.search(r"广告|廣告|\bAd\b|Sponsored", desc, re.I):
            continue
        # 与 Windows 版一样按屏高缩放，横坐标用卡片中心，兼容窄屏和分栏。
        y = bottom - round(height * 90 / 2400)
        if height * 300 / 2400 < y < height * 2100 / 2400 and bottom - top > height * 200 / 2400:
            articles.append((article[1], x, y))
    return home, articles


def read(serial, minutes):
    def shell(*args):
        return run(ADB, "-s", serial, "shell", *map(str, args))

    def in_bing():
        return any(BING + "/" in line and re.search("topResumedActivity|mResumedActivity", line)
                   for line in shell("dumpsys", "activity", "activities").splitlines())

    def screen():
        # 模拟器刚开机或 App 切换时 uiautomator 偶尔返回空内容。
        for attempt in range(3):
            xml = run(ADB, "-s", serial, "exec-out", "uiautomator", "dump", "/dev/tty", check=False)
            if "</hierarchy>" in xml or attempt == 2:
                break
            time.sleep(1)
        return parse_screen(xml, width, height)

    def open_home():
        if in_bing() and screen()[1]:
            return
        shell("monkey", "-p", BING, "-c", "android.intent.category.LAUNCHER", 1)
        time.sleep(5)
        if not in_bing():
            raise RuntimeError("必应不在前台，请检查模拟器是否已解锁")
        home, articles = screen()
        if home and in_bing():
            shell("input", "tap", *home)
            time.sleep(3)
        elif not articles:
            raise RuntimeError("未识别到必应首页，请先在模拟器里登录并打开首页")

    def swipe():
        shell("input", "swipe", width // 2, round(height * 1350 / 2400),
              width // 2, round(height * 500 / 2400), 300)
        time.sleep(2)

    if not run(ADB, "-s", serial, "shell", "pm", "path", BING, check=False).startswith("package:"):
        raise RuntimeError("此模拟器未安装必应 App（com.microsoft.bing）")
    sizes = re.findall(r"(\d+)x(\d+)", shell("wm", "size"))
    if not sizes:
        raise RuntimeError("无法读取设备分辨率")
    width, height = map(int, sizes[-1])
    if not minutes:
        if not in_bing():
            raise RuntimeError("只读检查不会切换应用，请先打开必应首页")
        _, articles = screen()
        print(f"只读检查：{width}x{height}，当前屏幕识别到 {len(articles)} 篇文章")
        for title, _, _ in articles:
            print(title)
        return

    print(f"===== 手机阅读（{minutes} 分钟）=====")
    shell("input", "keyevent", 224)  # 仅点亮屏幕
    open_home()
    seen = set()
    misses = reopens = 0
    end = time.monotonic() + minutes * 60
    while time.monotonic() < end:
        if not in_bing():
            reopens += 1
            if reopens > 3:
                raise RuntimeError("必应多次退到后台，停止")
            open_home()
            continue
        _, articles = screen()
        article = next((item for item in articles if item[0] not in seen), None)
        if not article:
            misses += 1
            if misses >= 15:
                print("连续多屏找不到新文章，停止")
                break
            if in_bing():
                swipe()
            continue
        misses = 0
        title, x, y = article
        if not in_bing():
            continue
        shell("input", "tap", x, y)
        time.sleep(5)
        if not in_bing():
            continue
        seen.add(title)
        print(f"{len(seen)}. {title}")
        for _ in range(6):
            if time.monotonic() >= end or not in_bing():
                break
            swipe()
            time.sleep(5)
        if in_bing():
            shell("input", "keyevent", 4)
            time.sleep(3)
    if not seen:
        raise RuntimeError("没有打开任何文章")
    print(f"结束，共打开 {len(seen)} 篇。")


def main(args):
    arg = args[0] if args else "15"
    if len(args) > 1 or (arg not in ("--dry-run", "--start-only") and not re.fullmatch(r"0*[1-9][0-9]*", arg)):
        raise ValueError("请输入正整数分钟数、--dry-run 或 --start-only")
    start_only = arg == "--start-only"
    with connect(os.getenv("PHONE_AVD"), arg == "--dry-run", keep_open=start_only) as device:
        if start_only:
            print("模拟器已就绪，可以关闭终端。")
        else:
            read(device, 0 if arg == "--dry-run" else int(arg))


if __name__ == "__main__":
    try:
        main(sys.argv[1:])
    except (OSError, ValueError, RuntimeError, ET.ParseError, subprocess.SubprocessError) as exc:
        sys.exit(f"安卓模拟器：{exc}")
