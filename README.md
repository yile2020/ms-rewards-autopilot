# ms-rewards-autopilot

自动完成 [Microsoft Rewards](https://rewards.bing.com/earn) 网页上的每日任务。Windows 和 macOS 用同一个脚本 `rewards.sh`。

> ⚠️ Microsoft Rewards 的使用条款禁止用自动化方式赚取点数，账号可能被暂停或清空点数。使用风险自负。本项目不包含任何反检测手段。

## 常用命令（复制即用）

先进入仓库目录（按你实际放的位置改）：

```bash
cd ms-rewards-autopilot          # Windows 例：cd D:\CODE\ms-rewards-autopilot
```

| 想做什么 | 命令（Windows PowerShell / Git Bash / macOS 终端都一样） |
| --- | --- |
| 跑一次（网页任务 + 手机阅读），看着它做 | `bash rewards.sh run` |
| 只跑手机阅读 | `bash rewards.sh phone`（默认 15 分钟，`phone 30` 改时长） |
| 设成每天 9 点自动跑 | `bash rewards.sh install 09:00` |
| 改成每天 8 点 | `bash rewards.sh install 08:00`（重新 install 会覆盖原来的时间） |
| 看定时任务状态 + 上次跑得怎么样 | `bash rewards.sh status` |
| 不想自动跑了 | `bash rewards.sh uninstall` |
| 更新到最新代码 | `git pull` |
| 看帮助 | `bash rewards.sh` |

- 日志在 `ego-script/logs/`，文件名是运行时间（如 `20261202-0900.log`）。最后一段"自检"就是这次的完成情况，说明见下文[怎么判断跑得好不好](#怎么判断跑得好不好)。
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
bash rewards.sh run              # 跑一次，3–5 分钟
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
➖ Bing 應用程式連續達標: 簽到: 0/1（需手机 App，脚本不处理）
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

**不做的**：标"需要銀級會員"的锁定卡片；Bing App 签到（手机）；桌面奖励应用每周任务；设为默认搜索引擎；Discord / Xbox Game Pass 等需要第三方注册或付费的任务；自动刷搜索（见下）。

## 为什么不自动刷搜索

GitHub 上类似项目（如 TheNetsky/Microsoft-Rewards-Script、charlesbel/Microsoft-Rewards-Farmer、QingJ01/Get-Microsoft-Rewards、"Microsoft Automatic Rewards" 插件）的主要功能是自动刷 PC / 手机 Bing 搜索，并配合随机延迟、热搜词库、伪装手机 UA/Cookie 等手段规避风控。本项目**有意不做**这部分：自动生成的搜索会给 Bing 制造虚假的搜索和广告流量，也是最容易被判定封号的行为。搜索积分建议在日常使用 Bing 时自然获得。

## 目录

```
rewards.sh                入口脚本（Windows Git Bash / macOS 通用）：run / phone / install / uninstall / status
ego-script/
  rewards-auto.mjs        核心逻辑，在 ego-browser 自带的 Node.js 里运行（与操作系统无关）
  logs/                   运行日志
extension/                浏览器扩展版（实验性，仅 Chrome，见下）
edge-browse/              Windows：在本地 Edge 里"浏览"30 分钟，用于 Edge 瀏覽連續達標
android-emulator/         Windows：在安卓模拟器的必应 App 里浏览文章
test/                     用 ego-browser 在真实页面上测试扩展的页面函数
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

## 安卓模拟器里读必应文章（Windows，实验性）

`bash rewards.sh run` 做完网页任务后会自动接着跑这部分，定时任务也一样：

- 每天只跑一次，默认 15 分钟；用环境变量 `PHONE_MINUTES` 改时长，设为 `0` 关闭。
- 模拟器如果是脚本启动的，读完会自动关掉；本来就开着的不动。
- 坐标按模拟器的实际分辨率换算；必应意外退到后台时会重新打开。
- 只操作模拟器，不碰 USB 连接的真机；没装 Android SDK 的电脑会自动跳过。
- 之前注册过定时任务的，请重新 `bash rewards.sh install 时间` 一次：旧任务限时 30 分钟，新的是 90 分钟。

前提：已用 Android Studio 建好虚拟设备，里面装了必应 App 并登录了 Rewards 账号。模拟器没开时脚本会自动启动它（默认取第一个虚拟设备，可用 `-Avd 名称` 指定），已经开着就直接用。需要 PowerShell；adb 默认从 `ANDROID_HOME` 找。

```powershell
.\android-emulator\bing-read.ps1 -DryRun       # 只列出当前屏幕识别到的文章，不点击
.\android-emulator\bing-read.ps1 -Minutes 10   # 默认 30 分钟
```

只想单独启动模拟器：

```powershell
& "$env:ANDROID_HOME\emulator\emulator.exe" -list-avds        # 查看虚拟设备名
& "$env:ANDROID_HOME\emulator\emulator.exe" -avd Pixel_8_API_35   # 启动
```

脚本逐篇打开首页文章、下滑、返回，跳过广告卡片。实测过一次 30 分钟运行，打开了 31 篇；是否计分尚未验证。

## 测试

```bash
ego-browser nodejs -e "await import('file:///<仓库路径>/test/page-functions.mjs')"   # 注意：会真的点击未完成任务
ego-browser nodejs -e "await import('file:///<仓库路径>/test/load-background.mjs')"  # 只检查扩展 background.js 能否加载
```

页面结构按繁体中文界面（zh-TW）编写并实际使用；简体和英文按文案做了匹配，但没有在真实页面上验证过；Rewards 改版后可能需要更新 `ego-script/rewards-auto.mjs`（以及扩展的 `extension/tasks.js`）里的选择器。
