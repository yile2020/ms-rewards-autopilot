# ms-rewards-autopilot

自动完成 [Microsoft Rewards](https://rewards.bing.com/earn) 网页上的每日任务。

> ⚠️ Microsoft Rewards 的使用条款禁止用自动化方式赚取点数，账号可能被暂停或清空点数。使用风险自负。本项目不包含任何反检测手段。

## 快速开始（Windows，推荐 ego-browser 脚本）

在一台新电脑上：

1. 安装 ego lite，确认 PowerShell 里能运行 `ego-browser skill`。
2. 打开 ego 浏览器，登录 https://rewards.bing.com （用你的 Rewards 账号）。
3. 拉代码并注册每天的计划任务：

   ```powershell
   git clone https://github.com/yile2020/ms-rewards-autopilot.git
   cd ms-rewards-autopilot
   powershell -ExecutionPolicy Bypass -File .\ego-script\install-schedule.ps1 -At 09:00
   Start-ScheduledTask -TaskName 'MS Rewards Autopilot'   # 立即试跑一次
   ```

4. 看日志：`ego-script\logs\` 下最新的 `.log` 文件。

放在哪个目录都可以，脚本按自身位置定位文件。同一个账号不需要在多台电脑上同时跑，换电脑后可以在旧电脑上用 `install-schedule.ps1 -Uninstall` 删除计划任务。

## 快速开始（macOS）

1. 安装 ego lite 并完成首次引导，确认终端里能运行 `ego-browser skill`（命令通常在 `~/.local/bin`，找不到时先 `export PATH="$HOME/.local/bin:$PATH"`）。
2. 打开 ego 浏览器，登录 https://rewards.bing.com 。
3. 拉代码，先手动跑一次：

   ```bash
   git clone https://github.com/yile2020/ms-rewards-autopilot.git
   cd ms-rewards-autopilot
   bash ego-script/run.sh
   ```

4. 注册每天的定时任务（launchd，只在你登录时运行；睡眠错过时间会在唤醒后补跑）：

   ```bash
   bash ego-script/install-schedule-mac.sh 09:00
   launchctl kickstart "gui/$(id -u)/com.ms-rewards-autopilot"   # 立即试跑一次
   bash ego-script/install-schedule-mac.sh --uninstall            # 删除
   ```

5. 看日志：`ego-script/logs/` 下最新的 `.log`；launchd 自身的输出在 `launchd.out.log` / `launchd.err.log`。

## 怎么判断跑得好不好

每次运行结束，日志最后会有一段自检，读取页面上的真实进度：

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

**不做的**：标"需要銀級會員"的锁定卡片；Bing App 签到（手机）；桌面奖励应用每周任务；设为默认搜索引擎；Discord / Xbox Game Pass 等需要第三方注册或付费的任务。

## 目录

```
extension/      Chrome 扩展：装好后每天在 Chrome 里自动运行（Edge 不支持，见下）
  manifest.json
  background.js 调度：定时、开窗口、执行任务、记录日志
  tasks.js      注入 rewards.bing.com 页面执行的函数（扩展和测试共用）
  popup.*       扩展弹窗：上次结果、立即运行、设置、日志
ego-script/     同样功能的 ego-browser 脚本版本（不用装扩展）
edge-browse/    在本地 Edge 里"浏览"30 分钟，用于 Edge 瀏覽連續達標
test/           用 ego-browser 在真实页面上测试 tasks.js
```

## 安装扩展（Chrome）

> ⚠️ **Edge 不能用**：Edge 内置把 `rewards.bing.com`、`bing.com`、`account.microsoft.com` 等列为扩展不可注入的页面，运行会报 "The extensions gallery cannot be scripted"。请在 Chrome（或其他 Chromium 浏览器）里使用；在 Edge 中扩展会检测到并自动关闭"每天自动运行"。

1. Chrome 地址栏打开 `chrome://extensions`。
2. 打开右上角"开发者模式"。
3. 点"加载已解压的扩展程序"，选择本仓库的 `extension` 文件夹。
4. 在 Chrome 里登录 https://rewards.bing.com（用你的 Rewards 账号）。
5. 点工具栏上的扩展图标 →"立即运行"试一次（约 3–5 分钟，会弹出一个不抢焦点的窗口，跑完自动关闭）。

之后只要 Chrome 开着，扩展每 30 分钟检查一次：当天还没跑过、且已过设置的起始时间（默认 8 点），就自动跑一遍。图标角标显示今天新增的点数，`!` 表示出错（看弹窗里的日志）。

弹窗里能看到：
- 上次运行时间、总点数（以及本次新增）、**今天的点数**
- **連續達標进度**（Bing 搜尋 1/1、每日設定 3/3、App 签到 0/1 …）
- 待之后解锁 / 未完成的任务
- 运行中的实时进度，可随时**停止**
- 日志

设置（弹窗里）：
- **要做的任务**：每日卡片 / 每日設定面板 / 多步任务 / 儀表板 + 领取点数，可分别勾选。
- **每天自动运行**：关掉后只能手动运行。
- **不早于 N 点**：每天的最早运行时间。
- **每个任务停留 N 秒**：点开任务后等待多久再继续（默认 6 秒）。
- **完成后通知**：运行结束（或出错）时弹系统通知。
- **在最小化窗口中运行**：更不打扰，但最小化页面可能不渲染，部分任务可能不被记录；如发现有任务没完成，关掉此项。

## 为什么不自动刷搜索

GitHub 上类似项目（如 TheNetsky/Microsoft-Rewards-Script、charlesbel/Microsoft-Rewards-Farmer、QingJ01/Get-Microsoft-Rewards、"Microsoft Automatic Rewards" 插件）的主要功能是自动刷 PC / 手机 Bing 搜索，并配合随机延迟、热搜词库、伪装手机 UA/Cookie 等手段规避风控。本项目**有意不做**这部分：自动生成的搜索会给 Bing 制造虚假的搜索和广告流量，也是最容易被判定封号的行为。搜索积分建议在日常使用 Bing 时自然获得。

## ego-browser 脚本版（推荐用于 Windows 每日定时）

需要安装 ego lite（`ego-browser` 命令行）并在其中登录 Rewards。

手动运行一次：

```powershell
.\ego-script\run.ps1
```

**每天自动运行**（Windows 计划任务，每天 9 点 + 每次登录后 10 分钟；关机错过会在开机后补跑）：

```powershell
powershell -ExecutionPolicy Bypass -File .\ego-script\install-schedule.ps1 -At 09:00
Start-ScheduledTask -TaskName 'MS Rewards Autopilot'      # 立即试跑一次
powershell -ExecutionPolicy Bypass -File .\ego-script\install-schedule.ps1 -Uninstall   # 删除
```

任务只在你登录 Windows 时运行（需要 ego 浏览器窗口），每次跑 3–5 分钟。日志写入 `ego-script\logs\`，保留 30 天。

## Edge 瀏覽連續達標（每天 30 分钟）

前提：**Edge 浏览器本身**登录了 Rewards 账号（右上角头像，不只是网页登录），并在 Rewards 页面的"Edge 瀏覽連續達標"面板里点过"啟動連續達標"。

```powershell
powershell -ExecutionPolicy Bypass -File .\edge-browse\edge-browse.ps1 -Minutes 35
```

脚本每 5 分钟在 Edge 里打开一个网站，每 60 秒把 Edge 切到前台滚动一下。运行期间尽量不要操作电脑。是否被 Rewards 计入尚未验证。

## 测试

```powershell
ego-browser nodejs -e "await import('file:///D:/CODE/ms-rewards-autopilot/test/page-functions.mjs')"   # 注意：会真的点击未完成任务
ego-browser nodejs -e "await import('file:///D:/CODE/ms-rewards-autopilot/test/load-background.mjs')"  # 只检查 background.js 能否加载
```

页面结构按繁体中文界面（zh-TW）编写，也匹配了部分简体/英文文案；Rewards 改版后可能需要更新 `extension/tasks.js` 里的选择器。
