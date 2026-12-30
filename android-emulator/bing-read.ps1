# 在安卓模拟器的必应应用里逐篇浏览首页文章。Ctrl+C 随时停止。
# 用法:  .\android-emulator\bing-read.ps1              读 30 分钟
#        .\android-emulator\bing-read.ps1 -Minutes 10
#        .\android-emulator\bing-read.ps1 -Avd Pixel_8_API_35    指定要启动的虚拟设备
#        .\android-emulator\bing-read.ps1 -CheckInOnly        只签到
#        .\android-emulator\bing-read.ps1 -DryRun      只列出当前屏幕识别到的文章，不点击
param(
    [int]$Minutes = 30,
    [switch]$DryRun,
    [switch]$CheckInOnly,  # 只签到，不读文章
    [string]$ShotDir,      # 失败时把截图存到这个目录
    [string]$Avd,         # 虚拟设备名，默认取第一个
    [switch]$CloseEmulator # 做完或出错后关闭模拟器（包括原本就开着的）
)

$adb = if ($env:ANDROID_HOME) { Join-Path $env:ANDROID_HOME 'platform-tools\adb.exe' } else { 'D:\AndroidSDK\platform-tools\adb.exe' }
$xmlPath = Join-Path $env:TEMP 'bing-read-ui.xml'
$package = 'com.microsoft.bing'

function Get-Screen {
    Remove-Item $xmlPath -ErrorAction SilentlyContinue
    & $adb shell rm -f /sdcard/ui.xml | Out-Null
    & $adb shell uiautomator dump /sdcard/ui.xml 2>&1 | Out-Null
    & $adb pull /sdcard/ui.xml $xmlPath 2>&1 | Out-Null
    if (-not (Test-Path $xmlPath)) { return @() }
    $xml = [xml](Get-Content $xmlPath -Raw -Encoding utf8)
    return @($xml.SelectNodes('//node'))
}

# 坐标以 1080x2400 为基准，按实际屏幕换算
$screenW = 1080; $screenH = 2400
function Get-ScaledX([int]$v) { [int]($v * $screenW / 1080) }
function Get-ScaledY([int]$v) { [int]($v * $screenH / 2400) }
function Set-ScreenSize {
    # 有 Override size 时它在最后一行，以它为准
    $m = & $adb shell wm size | Select-String '(\d+)x(\d+)' | Select-Object -Last 1
    if ($m) {
        $script:screenW = [int]$m.Matches[0].Groups[1].Value
        $script:screenH = [int]$m.Matches[0].Groups[2].Value
    }
}

# 底部"主页"按钮的中心；找不到时返回 $null
function Get-HomeButton($nodes) {
    foreach ($n in $nodes) {
        if ($n.'content-desc' -notmatch '^(主页|首页|主頁|首頁|Home)$') { continue }
        if ($n.bounds -notmatch '\[(\d+),(\d+)\]\[(\d+),(\d+)\]') { continue }
        $x = ([int]$Matches[1] + [int]$Matches[3]) / 2; $y = ([int]$Matches[2] + [int]$Matches[4]) / 2
        if ($y -gt $screenH * 0.8) { return [pscustomobject]@{ X = [int]$x; Y = [int]$y } }
    }
}

# 文章卡片的描述形如 "标题. 来源, · 6 小时"；带"广告"的跳过
function Get-Articles($nodes) {
    foreach ($n in $nodes) {
        $desc = $n.'content-desc'
        if ($desc -notmatch ', · \d+' -or $desc -match '广告|廣告|\bAd\b|Sponsored') { continue }
        if ($n.bounds -notmatch '\[(\d+),(\d+)\]\[(\d+),(\d+)\]') { continue }
        $top = [int]$Matches[2]; $bottom = [int]$Matches[4]
        $y = $bottom - (Get-ScaledY 90)   # 点卡片下部的标题，避开右上角"更多"
        if ($y -gt (Get-ScaledY 300) -and $y -lt (Get-ScaledY 2100) -and ($bottom - $top) -gt (Get-ScaledY 200)) {
            [pscustomobject]@{ Title = $desc; Key = ($desc -replace ', · .*$', ''); X = (Get-ScaledX 400); Y = $y }
        }
    }
}

function Move-Up {
    $x = Get-ScaledX 540
    & $adb shell input swipe $x (Get-ScaledY 1350) $x (Get-ScaledY 500) 300
    Start-Sleep 2
}

# Google Play 更新必应时会盖住整个屏幕，等它装完
function Wait-PlayUpdate {
    foreach ($i in 1..36) {
        if (-not (& $adb shell dumpsys activity activities | Select-String 'topResumedActivity' | Select-String 'com.android.vending')) { return }
        if ($i -eq 1) { Write-Host '必应正在通过 Google Play 更新，等待完成。' }
        Start-Sleep 5
    }
}

function Save-Shot($name) {
    if (-not $ShotDir) { return }
    $file = Join-Path $ShotDir "$name-$(Get-Date -Format yyyyMMdd-HHmm).png"
    & $adb shell screencap -p /sdcard/shot.png
    & $adb pull /sdcard/shot.png $file 2>&1 | Out-Null
    & $adb shell rm -f /sdcard/shot.png
    Write-Host "已保存截图：$file"
}

function Get-Center($n) {
    if ($n.bounds -match '\[(\d+),(\d+)\]\[(\d+),(\d+)\]') {
        [pscustomobject]@{ X = [int](([int]$Matches[1] + [int]$Matches[3]) / 2); Y = [int](([int]$Matches[2] + [int]$Matches[4]) / 2) }
    }
}

# 从积分页读出签到状态：Done / Pending（附要点的坐标）/ Unknown
function Get-CheckIn($nodes) {
    # 签完后七天进度会收起，标题变成一个可展开的按钮
    if ($nodes | Where-Object { $_.clickable -eq 'true' -and $_.'content-desc' -match '^(签入|簽入|签到|簽到|Check-?in)$' }) {
        return [pscustomobject]@{ State = 'Done' }
    }
    $checked = @($nodes | Where-Object { $_.'content-desc' -eq 'checked' } | ForEach-Object { Get-Center $_ })
    $days = @($nodes | Where-Object { $_.text -match '^(Day \d|第 ?\d ?天)$' })
    foreach ($d in $days) {
        $c = Get-Center $d
        if ($checked | Where-Object { [math]::Abs($_.X - $c.X) -lt (Get-ScaledX 40) }) { continue }
        # 第一个没打勾的就是今天；圆圈在文字上方
        return [pscustomobject]@{ State = 'Pending'; Day = $d.text; X = $c.X; Y = $c.Y - (Get-ScaledY 74) }
    }
    [pscustomobject]@{ State = 'Unknown' }
}

# "阅读以赚取, …, 已赚取 3 积分(需要 30 积分)" -> "3/30"
function Get-ReadPoints($nodes) {
    foreach ($n in $nodes) {
        if ($n.'content-desc' -match '^(阅读以赚取|閱讀以賺取|Read to earn)\D*(\d+)\D+(\d+)') { return "$($Matches[2])/$($Matches[3])" }
    }
}

# 从首页进入积分页。网页内容要过几秒才能读到，所以轮询
function Open-Rewards {
    Open-BingHome
    $card = Get-Screen | Where-Object { $_.'content-desc' -eq 'Rewards' } | Select-Object -First 1
    if (-not $card) { return @() }
    $c = Get-Center $card
    & $adb shell input tap $c.X $c.Y
    foreach ($i in 1..10) {
        Start-Sleep 3
        $nodes = Get-Screen
        if ((Get-CheckIn $nodes).State -ne 'Unknown') { return $nodes }
    }
    return @()
}

# 返回是否已签到
function Invoke-CheckIn {
    $nodes = Open-Rewards
    $s = Get-CheckIn $nodes
    if ($s.State -eq 'Pending') {
        Start-Sleep 2   # 等页面排版稳定，再取一次坐标
        $s = Get-CheckIn (Get-Screen)
        if ($s.State -eq 'Pending') {
            & $adb shell input tap $s.X $s.Y
            foreach ($i in 1..5) {
                Start-Sleep 3
                $nodes = Get-Screen
                if ((Get-CheckIn $nodes).State -eq 'Done') { Write-Host "✅ App 签到成功（$($s.Day)）"; return $true }
            }
        }
    }
    if ($s.State -eq 'Done') { Write-Host '✅ App 签到: 今天已签过'; return $true }
    Write-Host '⚠️ App 签到没有成功，请手动检查。'
    Save-Shot 'checkin-failed'
    return $false
}

function Open-BingHome {
    Wait-PlayUpdate
    & $adb shell monkey -p $package -c android.intent.category.LAUNCHER 1 2>$null | Out-Null
    Start-Sleep 5
    $btn = Get-HomeButton (Get-Screen)
    if (-not $btn) { $btn = [pscustomobject]@{ X = (Get-ScaledX 233); Y = (Get-ScaledY 2262) } }
    & $adb shell input tap $btn.X $btn.Y
    Start-Sleep 3
}

function Test-BingFront {
    [bool](& $adb shell dumpsys activity activities | Select-String 'topResumedActivity' | Select-String $package)
}

# 没有设备就启动模拟器，并等它开机完成
function Start-EmulatorIfNeeded {
    # 只认模拟器，不操作通过 USB 连接的真机
    $line = (& $adb devices) -match '^emulator-\d+\t' | Select-Object -First 1
    if (-not $line) {
        $emulator = Join-Path (Split-Path (Split-Path $adb)) 'emulator\emulator.exe'
        $name = if ($Avd) { $Avd } else { & $emulator -list-avds | Where-Object { $_ -and $_ -notmatch '^(INFO|WARNING)' } | Select-Object -First 1 }
        if (-not $name) { throw '没有找到任何虚拟设备，请先在 Android Studio 里创建一个。' }
        Write-Host "正在启动模拟器 $name ..."
        Start-Process $emulator -ArgumentList '-avd', $name -WindowStyle Minimized
        # 由 -CloseEmulator 决定结束后是否关闭
    }

    $deadline = (Get-Date).AddMinutes(4)
    while (-not $line) {
        if ((Get-Date) -gt $deadline) { throw '模拟器 4 分钟内没有连上 adb。' }
        Start-Sleep 3
        $line = (& $adb devices) -match '^emulator-\d+\t' | Select-Object -First 1
    }
    $env:ANDROID_SERIAL = ($line -split "`t")[0]   # 之后所有 adb 命令都只发给它
    if ("$(& $adb shell getprop sys.boot_completed 2>$null)".Trim() -eq '1') { return }
    while ("$(& $adb shell getprop sys.boot_completed 2>$null)".Trim() -ne '1') {
        if ((Get-Date) -gt $deadline) { throw '模拟器 4 分钟内没有开机完成。' }
        Start-Sleep 5
    }
    Start-Sleep 10   # 开机后桌面还要几秒才稳定
}

function Stop-Emulator {
    if ($CloseEmulator -and $env:ANDROID_SERIAL -like 'emulator-*') {
        & $adb emu kill 2>&1 | Out-Null
        Write-Host '已关闭模拟器。'
    }
}
# 中途出错也要关掉
trap { Stop-Emulator; break }

$env:ANDROID_SERIAL = $null
Start-EmulatorIfNeeded
Set-ScreenSize

if ($DryRun) {
    Get-Articles (Get-Screen) | Format-Table Y, Title -Wrap
    return
}

& $adb shell input keyevent 224      # 点亮屏幕
& $adb shell wm dismiss-keyguard
$checkedIn = Invoke-CheckIn
if ($CheckInOnly) {
    if (-not $checkedIn) { throw '签到没有成功。' }
    Stop-Emulator
    return
}
Open-BingHome

$seen = [System.Collections.Generic.HashSet[string]]::new()
$end = (Get-Date).AddMinutes($Minutes)
$misses = 0
$reopens = 0

while ((Get-Date) -lt $end) {
    if (-not (Test-BingFront)) {
        if (++$reopens -gt 3) { Write-Warning '必应多次退到后台，停止。'; break }
        Write-Host '必应不在前台，重新打开。'
        Open-BingHome
        continue
    }

    $next = Get-Articles (Get-Screen) | Where-Object { -not $seen.Contains($_.Key) } | Select-Object -First 1
    if (-not $next) {
        if (++$misses -ge 15) { Write-Warning '连续多屏找不到新文章，停止（页面布局可能变了）。'; Save-Shot 'read-failed'; break }
        if ($misses % 5 -eq 0) { Open-BingHome; continue }   # 可能停在别的页面或被弹窗挡住
        Move-Up
        continue
    }
    $misses = 0
    [void]$seen.Add($next.Key)
    Write-Host ('[{0:HH:mm:ss}] {1}. {2}' -f (Get-Date), $seen.Count, $next.Title)

    & $adb shell input tap $next.X $next.Y
    Start-Sleep 5
    foreach ($i in 1..6) { Move-Up; Start-Sleep 5 }   # 每篇约 45 秒
    & $adb shell input keyevent 4                     # 返回列表
    Start-Sleep 3
}

Write-Host "结束，共打开 $($seen.Count) 篇。"
$page = Open-Rewards
$points = Get-ReadPoints $page
if ($points) { Write-Host "阅读积分: $points" }
elseif ($page) { Write-Host '阅读积分: 已读满（积分页不再显示未完成的阅读进度）' }
else { Write-Host '阅读积分: 没有打开积分页，未能读取' }
if ($seen.Count -eq 0) { throw '一篇文章都没打开。' }
Stop-Emulator
