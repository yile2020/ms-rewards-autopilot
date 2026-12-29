# 在安卓模拟器的必应应用里逐篇浏览首页文章。Ctrl+C 随时停止。
# 用法:  .\android-emulator\bing-read.ps1              读 30 分钟
#        .\android-emulator\bing-read.ps1 -Minutes 10
#        .\android-emulator\bing-read.ps1 -Avd Pixel_8_API_35    指定要启动的虚拟设备
#        .\android-emulator\bing-read.ps1 -DryRun      只列出当前屏幕识别到的文章，不点击
param(
    [int]$Minutes = 30,
    [switch]$DryRun,
    [string]$Avd          # 虚拟设备名，默认取第一个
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

# 文章卡片的描述形如 "标题. 来源, · 6 小时"；带"广告"的跳过
function Get-Articles($nodes) {
    foreach ($n in $nodes) {
        $desc = $n.'content-desc'
        if ($desc -notmatch ', · \d+ ' -or $desc -match '广告') { continue }
        if ($n.bounds -notmatch '\[(\d+),(\d+)\]\[(\d+),(\d+)\]') { continue }
        $top = [int]$Matches[2]; $bottom = [int]$Matches[4]
        $y = $bottom - 90   # 点卡片下部的标题，避开右上角"更多"
        if ($y -gt 300 -and $y -lt 2100 -and ($bottom - $top) -gt 200) {
            [pscustomobject]@{ Title = $desc; Key = ($desc -replace ', · .*$', ''); X = 400; Y = $y }
        }
    }
}

function Move-Up { & $adb shell input swipe 540 1350 540 500 300; Start-Sleep 2 }

function Test-BingFront {
    [bool](& $adb shell dumpsys activity activities | Select-String 'topResumedActivity' | Select-String $package)
}

# 没有设备就启动模拟器，并等它开机完成
function Start-EmulatorIfNeeded {
    if ((& $adb devices) -match '\t(device|offline)$') {
        if ((& $adb devices) -match '\tdevice$') { return }
    } else {
        $emulator = Join-Path (Split-Path (Split-Path $adb)) 'emulator\emulator.exe'
        $name = if ($Avd) { $Avd } else { & $emulator -list-avds | Where-Object { $_ -and $_ -notmatch '^(INFO|WARNING)' } | Select-Object -First 1 }
        if (-not $name) { throw '没有找到任何虚拟设备，请先在 Android Studio 里创建一个。' }
        Write-Host "正在启动模拟器 $name ..."
        Start-Process $emulator -ArgumentList '-avd', $name -WindowStyle Minimized
    }

    $deadline = (Get-Date).AddMinutes(4)
    while ("$(& $adb shell getprop sys.boot_completed 2>$null)".Trim() -ne '1') {
        if ((Get-Date) -gt $deadline) { throw '模拟器 4 分钟内没有开机完成。' }
        Start-Sleep 5
    }
    Start-Sleep 10   # 开机后桌面还要几秒才稳定
}

Start-EmulatorIfNeeded

if ($DryRun) {
    Get-Articles (Get-Screen) | Format-Table Y, Title -Wrap
    return
}

& $adb shell monkey -p $package -c android.intent.category.LAUNCHER 1 | Out-Null
Start-Sleep 5
& $adb shell input tap 233 2262   # 底部"主页"
Start-Sleep 3

$seen = [System.Collections.Generic.HashSet[string]]::new()
$end = (Get-Date).AddMinutes($Minutes)
$misses = 0

while ((Get-Date) -lt $end) {
    if (-not (Test-BingFront)) { Write-Warning '必应不在前台，停止。'; break }

    $next = Get-Articles (Get-Screen) | Where-Object { -not $seen.Contains($_.Key) } | Select-Object -First 1
    if (-not $next) {
        if (++$misses -ge 15) { Write-Warning '连续多屏找不到新文章，停止（页面布局可能变了）。'; break }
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
