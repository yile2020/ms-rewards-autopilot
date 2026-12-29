"""离线回归测试。macOS 下运行 python3 -B test/test_macos.py，无需账号、网络或模拟器。"""
import os
import plistlib
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "android-emulator"))
import bing_read as phone

XML = """<hierarchy>
  <node package="com.microsoft.bing" bounds="[0,1100][100,1190]" content-desc="首页"/>
  <node package="com.microsoft.bing" bounds="[20,200][500,510]" content-desc="文章. 来源, · 2 小时"/>
  <node package="com.microsoft.bing" bounds="[20,500][500,800]" content-desc="广告, · 1 小时"/>
  <node package="other" bounds="[20,500][500,800]" content-desc="其他应用, · 1 小时"/>
</hierarchy>UI hierchary dumped to: /dev/tty"""


class PhoneTests(unittest.TestCase):
    def test_native_feed(self):
        # 首页同一列表里混有正常文章、短视频和广告，只有正常文章的标题可点。
        def card(title, marker="", top=623):
            return f"""<node package="com.microsoft.bing" resource-id="com.microsoft.bing:id/sa_hp_native_list_item_container">
              <node resource-id="com.microsoft.bing:id/sa_hp_native_list_item_title"
                    text="{title}" bounds="[42,{top}][1038,{top+135}]"/>
              <node resource-id="com.microsoft.bing:id/sa_hp_native_list_item_provider_title" text="来源 · 14 天"/>
              <node resource-id="com.microsoft.bing:id/sa_hp_native_list_item_{marker}"/>
            </node>"""
        xml = ("<hierarchy>" + card("正常文章") + card("视频", "video_player_indicator")
               + card("广告", "ad_privacy_text") + card("被搜索栏遮挡", top=110)
               + card("被导航遮挡", top=2150) + "</hierarchy>")
        self.assertEqual(phone.parse_screen(xml, 1080, 2400)[1], [("正常文章", 540, 690)])

    def test_bounds_and_filter(self):
        self.assertEqual(phone.parse_screen(XML, 540, 1200),
                         ((50, 1145), [("文章. 来源", 260, 465)]))

    @patch.object(phone, "run")
    def test_serial_selection(self, run):
        run.return_value = "List of devices attached\nusb123\tdevice\nemulator-5554\toffline"
        self.assertIsNone(phone.find_device(None))
        run.return_value += "\nemulator-5556\tdevice\nemulator-5558\tdevice"
        with self.assertRaisesRegex(RuntimeError, "PHONE_AVD"):
            phone.find_device(None)
        run.side_effect = [run.return_value, "Other\nOK", "Pixel\nOK"]
        self.assertEqual(phone.find_device("Pixel"), "emulator-5558")

    @patch.dict(os.environ, {"PHONE_AVD": "Pixel"})
    @patch.object(phone, "read")
    @patch.object(phone.os, "access", return_value=True)
    @patch.object(phone.subprocess, "Popen")
    @patch.object(phone, "run")
    def test_start_only(self, run, popen, access, read):
        popen.return_value.poll.return_value = None
        run.side_effect = ["", "Pixel\nOther", "emulator-5554\tdevice", "Pixel\nOK", "1"]
        phone.main(["--start-only"])
        self.assertEqual(popen.call_args.args[0], [phone.EMULATOR, "-avd", "Pixel"])
        self.assertTrue(popen.call_args.kwargs["start_new_session"])
        popen.return_value.terminate.assert_not_called()
        run.side_effect = ["emulator-5554\tdevice", "Pixel\nOK", "1"]
        phone.main(["--start-only"])
        popen.assert_called_once()
        read.assert_not_called()

    @patch.object(phone.os, "access", return_value=True)
    @patch.object(phone.subprocess, "Popen")
    @patch.object(phone, "run")
    def test_ownership(self, run, popen, access):
        run.side_effect = ["", "Pixel"]
        with self.assertRaisesRegex(RuntimeError, "只读检查"):
            with phone.connect(None, True):
                self.fail()
        popen.assert_not_called()
        run.side_effect = ["emulator-5554\tdevice", "1"]
        with phone.connect(None, False) as serial:
            self.assertEqual(serial, "emulator-5554")
        popen.assert_not_called()
        popen.return_value.poll.return_value = None
        run.side_effect = ["", "Pixel", "emulator-5554\tdevice", "Pixel\nOK", "1"]
        with self.assertRaisesRegex(RuntimeError, "测试中断"):
            with phone.connect("Pixel", False):
                raise RuntimeError("测试中断")
        popen.return_value.terminate.assert_called_once()

    @patch.object(phone, "run")
    def test_dry_run_and_read(self, run):
        def adb(binary, flag, serial, *args, **kwargs):
            self.assertEqual((binary, flag, serial), (phone.ADB, "-s", "emulator-5554"))
            if args[0] == "exec-out":
                return XML
            return {"pm": "package:/app.apk", "wm": "Physical size: 1080x2400\nOverride size: 540x1200",
                    "dumpsys": "topResumedActivity=com.microsoft.bing/.Main"}.get(args[1], "")
        run.side_effect = adb
        phone.read("emulator-5554", 0)
        self.assertFalse(any("input" in c.args or "monkey" in c.args for c in run.call_args_list))
        with patch.object(phone.time, "sleep"), patch.object(phone.time, "monotonic", side_effect=[0, 1, 62, 63]):
            phone.read("emulator-5554", 1)
        self.assertIn(("tap", "260", "465"), [c.args[-3:] for c in run.call_args_list])


@unittest.skipUnless(sys.platform == "darwin", "测试 macOS 自带的 /bin/bash 和 plutil")
class ShellTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.home = Path(temp.name) / "测试 it's #1 ? 50% &"
        self.home.mkdir()
        self.logs = self.home / "ego-script/logs"
        self.ego = self.home / "ego-browser"
        shutil.copy(ROOT / "rewards.sh", self.home)
        shutil.copy(ROOT / "启动模拟器.command", self.home)
        self.ego.write_text("""#!/bin/bash
echo "$3" >> "$HOME/calls"
if [ "$SCENARIO" = login ]; then echo '未登录 Rewards'; exit 1; fi
if [ ! -f "$HOME/retry" ]; then touch "$HOME/retry"; echo "net::ERR_INTERNET_DISCONNECTED"; exit 1; fi
echo '===== 自检 ====='
""")
        self.ego.chmod(0o700)

    def cli(self, *args, expected=0, **settings):
        env = dict(HOME=str(self.home), PATH="/usr/bin:/bin", LANG="en_US.UTF-8",
                   EGO_BROWSER=str(self.ego), RETRY_WAIT="0")
        env.update(settings)
        # 拦截所有 launchctl 调用，仅让系统 plutil 验证临时目录中的 plist。
        cmd = ["/bin/bash", "-c", 'launchctl() { echo "mock $*"; }; source "$0" "$@"',
               str(self.home / "rewards.sh"), *args]
        p = subprocess.run(cmd, env=env, capture_output=True, text=True, timeout=10)
        self.assertEqual(p.returncode, expected, p.stdout + p.stderr)
        return p.stdout

    def test_retry_and_check(self):
        self.assertIn("第 2/3 次", self.cli("run"))
        self.assertIn("===== 自检", self.cli("status"))
        self.cli("check", PHONE_MINUTES="5")
        calls = (self.home / "calls").read_text().splitlines()
        self.assertEqual(len(calls), 3)
        self.assertIn("it%27s%20%231%20%3F%2050%25", calls[-1])
        self.assertIn("rewards-auto.mjs?check", calls[-1])
        self.assertFalse((self.logs / "phone-last-run").exists())

    def test_errors(self):
        self.cli("run", RETRY_TIMES="zero", expected=1)
        self.cli("phone", "15", "--dry-run", expected=1)
        self.cli("run", SCENARIO="login", expected=1)
        self.assertEqual(len((self.home / "calls").read_text().splitlines()), 1)
        self.assertIn("未登录 Rewards", self.cli("status"))

    def test_phone_daily(self):
        script = self.home / "android-emulator/bing_read.py"
        script.parent.mkdir()
        script.write_text('import sys; print("phone mode", sys.argv[1]); sys.exit(sys.argv[1] == "9")')
        mark = self.logs / "phone-last-run"
        self.assertNotIn("phone mode", self.cli("run"))
        self.assertIn("phone mode --dry-run", self.cli("phone", "--dry-run"))
        self.cli("phone", "9", expected=1)
        self.assertFalse(mark.exists())
        self.assertIn("phone mode 5", self.cli("run", PHONE_MINUTES="5"))
        self.assertTrue(mark.exists())
        self.assertIn("今天已跑过", self.cli("run", PHONE_MINUTES="5"))

    def test_manual_launcher(self):
        script = self.home / "android-emulator/bing_read.py"
        script.parent.mkdir()
        script.write_text('import os, sys\nname = os.getenv("PHONE_AVD")\n'
                          'print(sys.argv[1], name)\nsys.exit(name == "missing")\n')
        self.assertIn("--start-only Pixel", self.cli("emulator", "Pixel", PHONE_AVD="Other"))
        self.cli("emulator", "missing", expected=1)
        self.cli("emulator", "one", "two", expected=1)
        self.assertIn("--start-only Other", self.cli("emulator", PHONE_AVD="Other"))
        env = dict(HOME=str(self.home), PATH="/usr/bin:/bin", LANG="en_US.UTF-8")
        output = subprocess.check_output([self.home / "启动模拟器.command"], env=env, cwd="/", text=True)
        self.assertIn("--start-only Pixel", output)
        self.assertFalse((self.logs / "phone-last-run").exists())
        self.assertFalse((self.home / "calls").exists())

    def test_launchd(self):
        self.cli("install", "24:00", expected=1)
        self.assertIn("mock bootstrap", self.cli("install", "08:09", PHONE_AVD="Pixel",
                                                PHONE_MINUTES="5", ANDROID_HOME="/SDK & tools"))
        plist = self.home / "Library/LaunchAgents/com.ms-rewards-autopilot.plist"
        data = plistlib.loads(plist.read_bytes())
        self.assertEqual(data["StartCalendarInterval"], {"Hour": 8, "Minute": 9})
        self.assertEqual(data["ProgramArguments"], ["/bin/bash", str(self.home / "rewards.sh"), "run"])
        values = data["EnvironmentVariables"]
        self.assertEqual((values["PHONE_AVD"], values["PHONE_MINUTES"], values["ANDROID_HOME"]),
                         ("Pixel", "5", "/SDK & tools"))


if __name__ == "__main__":
    unittest.main()
