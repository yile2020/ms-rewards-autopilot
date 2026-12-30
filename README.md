# ms-rewards-autopilot

自动完成 [Microsoft Rewards](https://rewards.bing.com/earn) 网页上的每日任务。Windows 和 macOS 用同一个脚本 `rewards.sh`。

> ⚠️ Microsoft Rewards 的使用条款禁止用自动化方式赚取点数，账号可能被暂停或清空点数。使用风险自负。本项目不包含任何反检测手段。

## 常用命令（复制即用）

先进入仓库目录（按你实际放的位置改）：

```bash
cd ms-rewards-autopilot          # Windows 例：cd D:\CODE\ms-rewards-autopilot
```

| 想做什么 | 命令 |
| --- | --- |
| 只检查登录和当前页面进度，不点击任务 | `bash rewards.sh check` |
| 跑一次 | `bash rewards.sh run`（Windows 默认只做 App 签到和阅读，设 `WEB_TASKS=1` 才做网页任务；macOS 默认只做网页任务） |
| 只打开安卓模拟器（macOS） | `bash rewards.sh emulator`，也可以双击仓库里的 `启动模拟器.command` |
| 只跑手机部分（签到 + 阅读） | `bash rewards.sh phone`（默认 15 分钟，`phone 30` 改时长） |
| 只做必应 App 签到（Windows） | `bash rewards.sh checkin` |
| 设成每天 9 点自动跑 | `bash rewards.sh install 09:00` |
| 改成每天 8 点 | `bash rewards.sh install 08:00`（重新 install 会覆盖原来的时间） |
| 看定时任务状态 + 上次跑得怎么样 | `bash rewards.sh status` |
| 不想自动跑了 | `bash rewards.sh uninstall` |
| 更新到最新代码 | `git pull` |
| 看帮助 | `bash rewards.sh` |

- `check` 只打开一次积分赚取页，读取当前已加载的内容，不展开卡片、不启动模拟器，也不写运行日志。
- 日志在 `ego-script/logs/`，文件名是运行时间（如 `20261202-0900.log`）。如果运行中断，`status` 会显示最近的错误，正常结束时会显示[自检结果](#怎么判断跑得好不好)。
- 网页任务失败（例如断网）会隔 5 分钟重试，最多共 3 次；可用环境变量 `RETRY_TIMES`、`RETRY_WAIT`（秒）调整。没登录时不重试。
- 第一次在新电脑上用，先看下面的"快速开始"。

## 快速开始

**准备（每台电脑一次）**

1. 安装 ego lite 并完成首次引导，确认终端里能运行 `ego-browser skill`。
   - macOS 找不到命令时：`export PATH="$HOME/.local/bin:$PATH"`
2. 打开 ego 浏览器，登录 https://rewards.bing.com 。
3. Windows 需要 [Git for Windows](https://git-scm.com/download/win)（提供 Git Bash）；macOS 自带 bash。

**拉代码、跑一次、设定时**

```bash
git clone https://github.com/yile2020/ms-rewards-autopilot.git
cd ms-rewards-autopilot
bash rewards.sh check            # 先只读检查页面和今日积分
bash rewards.sh run              # 实际执行任务
bash rewards.sh install 09:00    # 每天 9 点自动跑
bash rewards.sh status           # 看定时任务状态 + 最近一次自检结果
bash rewards.sh uninstall        # 删除定时任务
```

Windows 上这些命令在 **PowerShell 或 Git Bash** 里都能直接敲：PowerShell 里的 `bash` 常常是 WSL，脚本检测到后会自动转交给 Git Bash 执行。

| | Windows | macOS |
| --- | --- | --- |
| 定时方式 | 任务计划程序 "MS Rewards Autopilot" | launchd `com.ms-rewards-autopilot` |
| 何时运行 | 每天定时 + 每次登录后 10 分钟 | 每天定时 |
| 错过时间 | 开机后补跑 | 唤醒后补跑 |
| 前提 | 你已登录 Windows（需要 ego 窗口） | 你已登录 macOS |

日志在 `ego-script/logs/`（保留 30 天）。放在哪个目录都可以；同一个账号不需要多台电脑同时跑，换电脑后在旧电脑上 `bash rewards.sh uninstall`。

## 怎么判断跑得好不好

每次运行结束，日志最后有一段自检（`bash rewards.sh status` 也会显示），读取的是页面上的真实进度：

```
===== 自检 =====
今天的点数: 300
✅ 繼續賺取卡片: 已完成 10 个
✅ Bing 搜尋連續達標: 搜尋: 1/1
✅ 每日設定連續達標: 活動: 3/3
➖ Bing 應用程式連續達標: 簽到: 0/1（网页做不了，由手机部分签到）
ℹ️ 任务 十二月流行趨勢探索…: 1/5 工作（后续步骤通常每天解锁一步）
```

✅ 完成；⚠️ 有未完成项需要看一下；➖ 脚本做不了（手机 App）；ℹ️ 多步任务进度。"Bing 搜尋連續達標"需要当天做过一次 Bing 搜索，脚本不会代为搜索。

## 能做什么

| 任务 | 处理方式 |
| --- | --- |
| "繼續賺取"里所有带 `+N` 的卡片（每日箴言、测验、拼图、搜索话题…） | 逐个点击；每次点击后重新加载页面（同一次页面加载只会记录第一次点击） |
| 每日設定連續達標（右侧面板里的 3 个 +10 任务） | 打开每张連續達標/晉級卡片的面板，点击其中未完成的任务 |
| 多步任务（quest，例如"十二月流行趨勢探索"） | 只处理带点数的；按顺序点当前可用的步骤，后续步骤一般隔 24 小时解锁，所以每天推进一步 |
| 儀表板 | 依次打开各区块（"查看您的新儀表板"任务要求），并领取"準備好領取"的点数 |

**不做的**：标"需要銀級會員"的锁定卡片；Bing App 签到（macOS；Windows 由手机部分完成）；桌面奖励应用每周任务；设为默认搜索引擎；Discord / Xbox Game Pass 等需要第三方注册或付费的任务；自动刷搜索（见下）。

## 为什么不自动刷搜索

GitHub 上类似项目（如 TheNetsky/Microsoft-Rewards-Script、charlesbel/Microsoft-Rewards-Farmer、QingJ01/Get-Microsoft-Rewards、"Microsoft Automatic Rewards" 插件）的主要功能是自动刷 PC / 手机 Bing 搜索，并配合随机延迟、热搜词库、伪装手机 UA/Cookie 等手段规避风控。本项目**有意不做**这部分：自动生成的搜索会给 Bing 制造虚假的搜索和广告流量，也是最容易被判定封号的行为。搜索积分建议在日常使用 Bing 时自然获得。

## 目录

```
rewards.sh                入口脚本（Windows Git Bash / macOS 通用），另有 macOS 专用的 emulator 命令
启动模拟器.command        macOS 双击打开安卓模拟器
ego-script/
  rewards-auto.mjs        核心逻辑，在 ego-browser 自带的 Node.js 里运行（与操作系统无关）
  logs/                   运行日志
extension/                浏览器扩展版（实验性，仅 Chrome，见下）
edge-browse/              Windows：在本地 Edge 里"浏览"30 分钟，用于 Edge 瀏覽連續達標
android-emulator/         Windows 用 PowerShell，macOS 用 Python 3 驱动安卓模拟器
test/                     离线回归测试和扩展页面函数测试
```

## 浏览器扩展版（实验性，仅 Chrome）

`extension/` 是同样功能的 Chrome 扩展（MV3），可以在 Chrome 里定时自动运行，弹窗里能选任务、看进度和連續達標状态。

> ⚠️ **Edge 不能用**：Edge 内置把 `rewards.bing.com`、`bing.com`、`account.microsoft.com` 等列为扩展不可注入的页面，运行会报 "The extensions gallery cannot be scripted"；在 Edge 中扩展会检测到并自动关闭"每天自动运行"。

安装：Chrome 打开 `chrome://extensions` → 开启"开发者模式" → "加载已解压的扩展程序" → 选择 `extension` 文件夹 → 在 Chrome 里登录 rewards.bing.com → 点扩展图标"立即运行"。

## Edge 瀏覽連續達標（Windows，每天 30 分钟）

前提：**Edge 浏览器本身**登录了 Rewards 账号（右上角头像，不只是网页登录），并在 Rewards 页面的"Edge 瀏覽連續達標"面板里点过"啟動連續達標"。

```powershell
powershell -ExecutionPolicy Bypass -File .\edge-browse\edge-browse.ps1 -Minutes 35
```

脚本每 5 分钟在 Edge 里打开一个网站，每 60 秒把 Edge 切到前台滚动一下。运行期间尽量不要操作电脑。是否被 Rewards 计入尚未验证。

## 安卓模拟器里读必应文章（Windows 和 macOS，实验性）

先用 Android Studio 创建虚拟设备，在里面安装必应 App（`com.microsoft.bing`），登录和网页端相同的微软账号并打开必应首页。模拟器和 ego 浏览器的登录状态相互独立。

可从 [Google Play](https://play.google.com/store/apps/details?id=com.microsoft.bing) 安装。Apple 芯片 Mac 上的 ARM64 模拟器也可以使用[微软必应官网](https://bingapp.microsoft.com/bing-china)的 Android 安装包，下载后把 APK 拖入模拟器窗口即可安装。

- `bash rewards.sh phone 15` 单独运行手机阅读，不受每天一次的限制。
- `run` 和定时任务在网页任务后按 `PHONE_MINUTES` 运行手机阅读，每天成功一次后跳过。设为 `0` 可关闭。Windows 默认 15 分钟，macOS 默认关闭，已有的 Mac 定时任务不用重装。
- 只操作安卓模拟器，不操作 USB 真机。Windows 上做完或出错后都会关闭模拟器，包括原本就开着的；macOS 只关闭脚本自己启动的。脚本按屏幕尺寸换算坐标，跳过本次已读文章和广告。

### macOS

手动启动模拟器和手机阅读需要 Python 3.9 或以上版本（只用标准库）、Android SDK Platform-Tools 和 Android Emulator。SDK 路径按 `ANDROID_HOME`、`ANDROID_SDK_ROOT`、`~/Library/Android/sdk` 的顺序查找。网页任务无需这些依赖。

#### 手动启动模拟器

在 Finder 中双击仓库根目录的 **启动模拟器.command**，或在终端运行 `bash rewards.sh emulator`。如果目标设备已在运行，命令会复用它。看到「模拟器已就绪」后可以关闭终端。这个命令无需安装必应或 ego，不会执行任务或改动定时配置。

有多台设备时，可以先列出设备，再用实际名称替换下面的 `Pixel_7_API_33`。

```bash
"${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}}/emulator/emulator" -list-avds
bash rewards.sh emulator Pixel_7_API_33   # 启动成功后记住这台设备
bash rewards.sh emulator                  # 下次直接打开
```

手动启动时依次采用命令行指定的设备、`PHONE_AVD`、上次手动指定的设备名。设备名只保存在本机的 `ego-script/logs/emulator-avd`，不影响手机阅读或定时任务。没有指定设备时，默认复用唯一运行中的模拟器，或启动唯一已配置的设备。

#### 手机阅读

有多台候选设备时，用 `PHONE_AVD` 指定要阅读的设备。

```bash
bash rewards.sh phone --dry-run    # 手动打开必应首页后检查识别结果，不开机、不点击、不记为已完成
PHONE_AVD=Pixel_7_API_33 bash rewards.sh phone 10
PHONE_AVD=Pixel_7_API_33 PHONE_MINUTES=15 bash rewards.sh run
```

只读检查只识别当前屏幕。如果显示 0 篇，请确认在必应主页，并向下浏览到露出文章标题和来源的位置。正式运行时脚本会自行滚动查找。中国版首页会分别显示标题和来源，脚本按标题定位，并排除带有视频或广告标识的卡片。

在 Apple 芯片 Mac、Pixel 7 API 33 模拟器和微软必应 32.6.2110003560 上，曾用 `phone 1` 实测打开 1 篇并返回主页，Rewards 的「阅读以赚取」进度从 0/30 变为 3/30。实际积分以 App 为准。

要让每天的任务也包含手机阅读，在安装时设置环境变量。安装会覆盖原定时配置，并保存当时的 SDK 路径、设备名、阅读时长以及 `RETRY_TIMES`、`RETRY_WAIT`。只改终端环境变量不会改变已安装的任务。

```bash
PHONE_AVD=Pixel_7_API_33 PHONE_MINUTES=15 bash rewards.sh install 09:00
# 恢复仅执行网页任务时运行 PHONE_MINUTES=0 bash rewards.sh install 09:00
```

### Windows

需要 PowerShell。adb 默认从 `ANDROID_HOME` 找，没装 SDK 时跳过手机阅读。没有运行中的模拟器时默认启动第一个，也可用 `-Avd 名称` 指定。之前注册的 Windows 任务限时 30 分钟，重新 `bash rewards.sh install 时间` 可更新为 90 分钟。

```powershell
.\android-emulator\bing-read.ps1 -DryRun       # 只列出当前屏幕识别到的文章，不点击
.\android-emulator\bing-read.ps1 -Minutes 10   # 默认 30 分钟
```

只想单独启动模拟器：

```powershell
& "$env:ANDROID_HOME\emulator\emulator.exe" -list-avds        # 查看虚拟设备名
& "$env:ANDROID_HOME\emulator\emulator.exe" -avd Pixel_8_API_35   # 启动
```

Windows 版实测过一次 30 分钟运行，打开了 31 篇，未验证计分。

## 测试

离线测试不登录、不点击真实任务、不修改系统定时配置。

```bash
python3 -B test/test_macos.py     # 手动启动、模拟器选择、屏幕识别、失败清理、重试和临时 plist
node test/web-check.mjs           # 多语言自检、空页面、登录跳转和断网
node test/load-background.mjs     # 加载扩展后台脚本
```

以下测试使用 ego 浏览器，其中第一条会实际点击任务。

```bash
ego-browser nodejs -e "await import('file:///<仓库路径>/test/page-functions.mjs')"   # 注意：会真的点击未完成任务
ego-browser nodejs -e "await import('file:///<仓库路径>/test/load-background.mjs')"  # 只检查扩展 background.js 能否加载
```

繁体中文界面（zh-TW）已有实际运行记录。简体中文界面（zh-Hans）在 macOS 上验证了只读自检，英文只做了离线匹配测试。Rewards 改版后可能需要更新 `ego-script/rewards-auto.mjs` 和扩展 `extension/tasks.js` 里的选择器。
