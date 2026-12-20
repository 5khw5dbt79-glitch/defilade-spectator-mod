# Defilade 正式版 v0.1.256 (兼容 v0.1.250+) 观战指挥 & 老兵档案 Mod - 根目录一键安装 / 升级 / 卸载脚本
# 作者：RyanGevin
# 方式：备份 Defilade.pck -> Defilade.original.pck，安装后直接点 Steam「开始游戏」即默认挂载 Mod（不改启动项、不改 .pck 内容）
param(
    [ValidateSet("Install", "Update", "Uninstall")]
    [string]$Action = "Install",
    [string]$GameDir = "",
    [ValidateSet("Auto", "Full", "Veterans")]
    [string]$Mode = "Auto",
    [switch]$Silent,
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
$ModAuthor = 'RyanGevin'

function Test-DefiladeRetailDir([string]$Dir) {
    if ([string]::IsNullOrWhiteSpace($Dir)) { return $false }
    try {
        if (-not (Test-Path -LiteralPath $Dir -PathType Container)) { return $false }
        $leaf = Split-Path -Leaf $Dir.TrimEnd('\', '/')
        if ($leaf -ieq 'Spectator') { return $false }
        $hasExe = Test-Path -LiteralPath (Join-Path $Dir 'Defilade.exe') -PathType Leaf
        $hasPck = (Test-Path -LiteralPath (Join-Path $Dir 'Defilade.pck') -PathType Leaf) -or `
                  (Test-Path -LiteralPath (Join-Path $Dir 'Defilade.original.pck') -PathType Leaf)
        return ($hasExe -and $hasPck)
    } catch {
        return $false
    }
}

function Find-DefiladeGameDirs {
    $found = New-Object System.Collections.Generic.List[string]
    $seen = @{}

    $addCand = {
        param([string]$p)
        if (-not (Test-DefiladeRetailDir $p)) { return }
        try {
            $res = (Resolve-Path -LiteralPath $p).Path
            $key = $res.ToLowerInvariant()
            if (-not $seen.ContainsKey($key)) {
                $seen[$key] = $true
                $found.Add($res)
            }
        } catch {}
    }

    # 1. 脚本当前目录与上三级
    if ($PSScriptRoot) {
        $cur = $PSScriptRoot
        for ($i = 0; $i -lt 4; $i++) {
            if ([string]::IsNullOrWhiteSpace($cur)) { break }
            & $addCand $cur
            $cur = Split-Path -Parent $cur
        }
    }
    try { & $addCand (Get-Location).Path } catch {}

    # 2. 自动扫描 Steam 注册表与所有库目录 (libraryfolders.vdf)
    $steamRoots = New-Object System.Collections.Generic.List[string]
    foreach ($regPath in @('HKCU:\Software\Valve\Steam', 'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam', 'HKLM:\SOFTWARE\Steam')) {
        try {
            $item = Get-ItemProperty -LiteralPath $regPath -ErrorAction SilentlyContinue
            foreach ($prop in @('SteamPath', 'InstallPath')) {
                if ($item -and $item.$prop) {
                    $sp = ([string]$item.$prop).Replace('/', '\')
                    if (Test-Path -LiteralPath $sp -PathType Container) { $steamRoots.Add($sp) }
                }
            }
        } catch {}
    }
    foreach ($sr in $steamRoots) {
        & $addCand (Join-Path $sr 'steamapps\common\Defilade')
        $vdf = Join-Path $sr 'steamapps\libraryfolders.vdf'
        try {
            if (Test-Path -LiteralPath $vdf -PathType Leaf) {
                $raw = Get-Content -LiteralPath $vdf -Raw -Encoding UTF8
                foreach ($m in [regex]::Matches($raw, '"path"\s+"([^"]+)"')) {
                    $lp = $m.Groups[1].Value.Replace('\\', '\')
                    & $addCand (Join-Path $lp 'steamapps\common\Defilade')
                }
            }
        } catch {}
    }

    # 3. 常见盘符兜底（仅遍历本机实际存在且就绪的盘符，避免 DriveNotFoundException）
    try {
        foreach ($drive in [System.IO.DriveInfo]::GetDrives()) {
            try {
                if ($drive.DriveType -notin @('Fixed', 'Removable') -or -not $drive.IsReady) { continue }
                $root = $drive.RootDirectory.FullName
                foreach ($sub in @(
                    'SteamLibrary\steamapps\common\Defilade',
                    'Program Files (x86)\Steam\steamapps\common\Defilade',
                    'Steam\steamapps\common\Defilade',
                    'steam\steamapps\common\Defilade'
                )) {
                    & $addCand (Join-Path $root $sub)
                }
            } catch {}
        }
    } catch {}

    return ,$found
}

function Select-GameDirInteractive([System.Collections.Generic.List[string]]$Detected) {
    if ($Detected.Count -gt 0) {
        $cand = $Detected[0]
        Write-Host ("检测到正式版游戏目录：" + $cand) -ForegroundColor Cyan
        if ($Silent) { return $cand }
        $ans = Read-Host '直接按 回车 确认使用该目录，或粘贴你的 Defilade 正式版根目录路径'
        if ([string]::IsNullOrWhiteSpace($ans)) { return $cand }
        $ans = $ans.Trim().Trim('"')
        if (Test-DefiladeRetailDir $ans) {
            return (Resolve-Path -LiteralPath $ans).Path
        }
        throw ("指定目录内未找到正式版 Defilade.exe 与数据包：" + $ans)
    }

    if ($Silent) {
        throw '未能自动定位 Defilade 正式版目录，请通过 -GameDir 指定路径。'
    }

    Write-Host '未能自动找到 Defilade 正式版安装目录，请在弹窗中选择游戏根目录（含 Defilade.exe），或手动输入路径。' -ForegroundColor Yellow
    try {
        Add-Type -AssemblyName System.Windows.Forms
        $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
        $dlg.Description = '请选择 Defilade 正式版游戏根目录（包含 Defilade.exe）'
        $dlg.ShowNewFolderButton = $false
        if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
            $picked = $dlg.SelectedPath
            if (Test-DefiladeRetailDir $picked) {
                return (Resolve-Path -LiteralPath $picked).Path
            }
            throw ("所选目录内未找到 Defilade.exe 或数据包：" + $picked)
        }
    } catch {}

    $manual = Read-Host '请输入 Defilade 正式版根目录完整路径'
    $manual = if ($manual) { $manual.Trim().Trim('"') } else { '' }
    if (Test-DefiladeRetailDir $manual) {
        return (Resolve-Path -LiteralPath $manual).Path
    }
    throw '未找到有效的 Defilade 正式版根目录。'
}

function Load-JsonFile([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
    try { return (Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json) } catch { return $null }
}

try {
    Write-Host '============================================================' -ForegroundColor DarkCyan
    Write-Host ("  Defilade 正式版 v0.1.256+ Mod 一键安装程序  by " + $ModAuthor) -ForegroundColor Cyan
    Write-Host '============================================================' -ForegroundColor DarkCyan

    $modSrc = Join-Path $PSScriptRoot 'mod_files'
    if ($Action -ne 'Uninstall' -and -not (Test-Path -LiteralPath $modSrc -PathType Container)) {
        throw ('缺少补丁文件目录：' + $modSrc)
    }

    if (-not (Test-DefiladeRetailDir $GameDir)) {
        $detected = Find-DefiladeGameDirs
        $GameDir = Select-GameDirInteractive $detected
    } else {
        $GameDir = (Resolve-Path -LiteralPath $GameDir).Path
    }

    $exePath = Join-Path $GameDir 'Defilade.exe'
    $running = Get-Process -Name Defilade -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $exePath }
    if ($running) {
        throw '检测到 Defilade.exe 正在运行，请先完全退出游戏后再继续。'
    }

    $stockPck = Join-Path $GameDir 'Defilade.pck'
    $origPck  = Join-Path $GameDir 'Defilade.original.pck'
    $manifestTrack = Join-Path $GameDir 'Defilade-spectator\.installed_files.json'

    if ($Action -eq 'Uninstall') {
        Write-Host ('正在从 ' + $GameDir + ' 卸载 Mod 并恢复原版……') -ForegroundColor Cyan
        if (Test-Path -LiteralPath $origPck -PathType Leaf) {
            if (Test-Path -LiteralPath $stockPck -PathType Leaf) {
                # Steam 可能已通过验证完整性恢复了原版 Defilade.pck，直接清理旧备份
                Remove-Item -LiteralPath $origPck -Force
            } else {
                [IO.File]::Move($origPck, $stockPck)
            }
        }

        $tracked = Load-JsonFile $manifestTrack
        foreach ($d in @('Defilade-spectator', 'Defilade-speed')) {
            $dp = Join-Path $GameDir $d
            if (Test-Path -LiteralPath $dp -PathType Container) {
                Remove-Item -LiteralPath $dp -Recurse -Force
            }
        }
        $rootFiles = @(
            'project.binary', 'project.godot',
            '切换纯老兵模式.cmd', '切换完整观战模式.cmd',
            '检查Mod更新.cmd', '卸载mod.cmd'
        )
        foreach ($rf in $rootFiles) {
            $rp = Join-Path $GameDir $rf
            if (Test-Path -LiteralPath $rp -PathType Leaf) {
                Remove-Item -LiteralPath $rp -Force
            }
        }
        if ($tracked -and $tracked.overlay_files) {
            foreach ($rel in @($tracked.overlay_files)) {
                $fp = Join-Path $GameDir ([string]$rel)
                if (Test-Path -LiteralPath $fp -PathType Leaf) {
                    Remove-Item -LiteralPath $fp -Force
                }
            }
        }
        foreach ($ovDir in @('.godot', 'addons')) {
            $od = Join-Path $GameDir $ovDir
            if (Test-Path -LiteralPath $od -PathType Container) {
                Remove-Item -LiteralPath $od -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
        Write-Host '卸载完成！已恢复为干净 Steam 原版（Defilade.original.pck -> Defilade.pck）。' -ForegroundColor Green
        exit 0
    }

    Write-Host ''
    Write-Host ('目标游戏目录：' + $GameDir) -ForegroundColor Cyan

    # 1. 处理 Defilade.pck <-> Defilade.original.pck 无损引导切换（不改写 .pck 内容）
    if ((Test-Path -LiteralPath $stockPck -PathType Leaf) -and (Test-Path -LiteralPath $origPck -PathType Leaf)) {
        Write-Host '[1/3] 检测到 Steam 恢复/更新了 Defilade.pck，正在刷新原版数据包备份……' -ForegroundColor Yellow
        Remove-Item -LiteralPath $origPck -Force
        [IO.File]::Move($stockPck, $origPck)
    } elseif (Test-Path -LiteralPath $stockPck -PathType Leaf) {
        Write-Host '[1/3] 备份原版数据包 (Defilade.pck -> Defilade.original.pck)……' -ForegroundColor Cyan
        [IO.File]::Move($stockPck, $origPck)
    } elseif (-not (Test-Path -LiteralPath $origPck -PathType Leaf)) {
        throw '目录中既无 Defilade.pck 也无 Defilade.original.pck，请先在 Steam 验证游戏文件完整性。'
    } else {
        Write-Host '[1/3] 检测到已有原版备份 Defilade.original.pck，直接升级 Mod 文件……' -ForegroundColor Cyan
    }

    $isVeteransOnly = ($Mode -eq 'Veterans') -or `
        (($Mode -eq 'Auto') -and (-not (Test-Path -LiteralPath (Join-Path $modSrc 'Defilade-spectator\spectator_hud.gd') -PathType Leaf)))

    # 保留用户自定义 cfg 与更新配置
    $userCfgPath = Join-Path $GameDir 'Defilade-spectator\spec_update_config.json'
    $oldCfg = Load-JsonFile $userCfgPath
    $keepUserFiles = @{}
    foreach ($uc in @('Defilade-spectator\commissar.cfg', 'Defilade-spectator\formation.cfg')) {
        $ucp = Join-Path $GameDir $uc
        if (Test-Path -LiteralPath $ucp -PathType Leaf) {
            $keepUserFiles[$uc] = [IO.File]::ReadAllBytes($ucp)
        }
    }

    # 清理旧版易过期的全局类/UID 缓存（防止 Steam 升级游戏新增 class_name 后因旧缓存遮蔽 .pck 导致编译报错）
    foreach ($stale in @('.godot\global_script_class_cache.cfg', '.godot\uid_cache.bin')) {
        $sp = Join-Path $GameDir $stale
        if (Test-Path -LiteralPath $sp -PathType Leaf) {
            Remove-Item -LiteralPath $sp -Force -ErrorAction SilentlyContinue
        }
    }

    # 清理旧版追踪残留（完整版 <-> 老兵独立版互切不留脏文件）
    $oldTracked = Load-JsonFile $manifestTrack
    if ($oldTracked -and $oldTracked.overlay_files) {
        foreach ($oldRel in @($oldTracked.overlay_files)) {
            $oldRelStr = [string]$oldRel
            if ([string]::IsNullOrWhiteSpace($oldRelStr)) { continue }
            $srcEquiv = Join-Path $modSrc $oldRelStr
            $dstOld   = Join-Path $GameDir $oldRelStr
            if (-not (Test-Path -LiteralPath $srcEquiv -PathType Leaf) -and (Test-Path -LiteralPath $dstOld -PathType Leaf)) {
                Remove-Item -LiteralPath $dstOld -Force
            }
        }
    }
    if ($isVeteransOnly) {
        $spdOld = Join-Path $GameDir 'Defilade-speed'
        if (Test-Path -LiteralPath $spdOld -PathType Container) {
            Remove-Item -LiteralPath $spdOld -Recurse -Force
        }
    }

    Write-Host ('[2/3] 写入 ' + $(if ($isVeteransOnly) { '老兵档案 & 赛后战报独立版' } else { '观战指挥完整整合包' }) + ' 文件……') -ForegroundColor Cyan
    $copiedList = New-Object System.Collections.Generic.List[string]
    $modSrcLen = $modSrc.TrimEnd('\').Length + 1
    Get-ChildItem -LiteralPath $modSrc -Recurse -File | ForEach-Object {
        $rel = $_.FullName.Substring($modSrcLen)
        $dest = Join-Path $GameDir $rel
        $destDir = Split-Path -Parent $dest
        if (-not (Test-Path -LiteralPath $destDir -PathType Container)) {
            New-Item -ItemType Directory -Path $destDir -Force | Out-Null
        }
        Copy-Item -LiteralPath $_.FullName -Destination $dest -Force
        $copiedList.Add($rel)
    }

    # 恢复用户自定义 cfg
    foreach ($kv in $keepUserFiles.GetEnumerator()) {
        [IO.File]::WriteAllBytes((Join-Path $GameDir $kv.Key), $kv.Value)
    }

    # 同步 veterans_only.on 开关
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    $crlf = "`r`n"
    $vetFlag = Join-Path $GameDir 'Defilade-spectator\veterans_only.on'
    if ($isVeteransOnly) {
        [IO.File]::WriteAllText($vetFlag, '1', $utf8NoBom)
        if (-not $copiedList.Contains('Defilade-spectator\veterans_only.on')) {
            $copiedList.Add('Defilade-spectator\veterans_only.on')
        }
    } elseif (Test-Path -LiteralPath $vetFlag -PathType Leaf) {
        Remove-Item -LiteralPath $vetFlag -Force
    }

    # 保留用户仓库配置
    if ($oldCfg -and -not [string]::IsNullOrWhiteSpace([string]$oldCfg.repo)) {
        $newCfg = Load-JsonFile $userCfgPath
        if ($newCfg -and [string]::IsNullOrWhiteSpace([string]$newCfg.repo)) {
            $newCfg.repo = [string]$oldCfg.repo
            if ($oldCfg.release_tag) { $newCfg.release_tag = [string]$oldCfg.release_tag }
            if ($oldCfg.cdn_branch) { $newCfg.cdn_branch = [string]$oldCfg.cdn_branch }
            if ($oldCfg.cdn_path) { $newCfg.cdn_path = [string]$oldCfg.cdn_path }
            ($newCfg | ConvertTo-Json -Depth 5) | Set-Content -LiteralPath $userCfgPath -Encoding UTF8
        }
    }

    Write-Host '[3/3] 写入卸载/更新与模式切换快捷脚本……' -ForegroundColor Cyan
    $uninstCmd = @(
        '@echo off',
        'chcp 65001 >nul',
        "title Defilade Mod by $ModAuthor - Uninstall",
        'powershell.exe -STA -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0Defilade-spectator\install_mod.ps1" -Action Uninstall -GameDir "%~dp0."',
        'pause'
    ) -join $crlf
    [IO.File]::WriteAllText((Join-Path $GameDir '卸载mod.cmd'), $uninstCmd, $utf8NoBom)

    $updPs = Join-Path $GameDir 'Defilade-spectator\spec_updater.ps1'
    if (Test-Path -LiteralPath $updPs -PathType Leaf) {
        $updCmd = @(
            '@echo off',
            'chcp 65001 >nul',
            "title Defilade Mod by $ModAuthor - Update",
            'powershell.exe -STA -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0Defilade-spectator\spec_updater.ps1" -GameDir "%~dp0."',
            'pause'
        ) -join $crlf
        [IO.File]::WriteAllText((Join-Path $GameDir '检查Mod更新.cmd'), $updCmd, $utf8NoBom)
    }

    if (-not $isVeteransOnly) {
        $toVetCmd = @(
            '@echo off',
            'chcp 65001 >nul',
            "title Defilade Mod by $ModAuthor - Switch Veterans Mode",
            'echo 1 > "%~dp0Defilade-spectator\veterans_only.on"',
            'echo Switched to Veterans-Only mode. Launch from Steam directly.',
            'pause'
        ) -join $crlf
        [IO.File]::WriteAllText((Join-Path $GameDir '切换纯老兵模式.cmd'), $toVetCmd, $utf8NoBom)

        $toFullCmd = @(
            '@echo off',
            'chcp 65001 >nul',
            "title Defilade Mod by $ModAuthor - Switch Full Mode",
            'if exist "%~dp0Defilade-spectator\veterans_only.on" del /f /q "%~dp0Defilade-spectator\veterans_only.on"',
            'echo Switched to Full Spectator Command mode. Launch from Steam directly.',
            'pause'
        ) -join $crlf
        [IO.File]::WriteAllText((Join-Path $GameDir '切换完整观战模式.cmd'), $toFullCmd, $utf8NoBom)
    } else {
        foreach ($sw in @('切换纯老兵模式.cmd', '切换完整观战模式.cmd')) {
            $swp = Join-Path $GameDir $sw
            if (Test-Path -LiteralPath $swp -PathType Leaf) { Remove-Item -LiteralPath $swp -Force }
        }
    }

    $trackObj = @{
        installed_at  = (Get-Date).ToString('o')
        edition       = if ($isVeteransOnly) { 'veterans' } else { 'bundle' }
        overlay_files = @($copiedList)
    }
    ($trackObj | ConvertTo-Json -Depth 4) | Set-Content -LiteralPath $manifestTrack -Encoding UTF8

    $instInfo = Load-JsonFile (Join-Path $GameDir 'Defilade-spectator\spec_installed.json')
    $verStr = if ($instInfo -and $instInfo.version) { [string]$instInfo.version } else { 'v4.0.0' }
    $titleStr = if ($instInfo -and $instInfo.mod_name) { [string]$instInfo.mod_name } elseif ($isVeteransOnly) { 'Defilade 老兵档案 & 赛后战报独立版' } else { 'Defilade 正式版观战指挥整合包' }
    $authorStr = if ($instInfo -and $instInfo.author) { [string]$instInfo.author } else { $ModAuthor }

    Write-Host ''
    Write-Host '============================================================' -ForegroundColor Green
    Write-Host ("  安装成功！$titleStr ($verStr) by $authorStr 已就绪") -ForegroundColor Green
    Write-Host '  - 直接在 Steam 点击「开始游戏」即默认挂载 Mod（无需改启动项）' -ForegroundColor Yellow
    if ($isVeteransOnly) {
        Write-Host '  - 局内快捷键：Alt+J 老兵档案窗 | Alt+K 击杀播报过滤 | Space/Esc 关战报' -ForegroundColor White
    } else {
        Write-Host '  - 局内快捷键：U 面板开关 | Alt+J 老兵档案 | Alt+C 3D自由视角 | F7 显隐HUD' -ForegroundColor White
        Write-Host '  - 想临时切纯老兵轻量版可运行目录内「切换纯老兵模式.cmd」' -ForegroundColor White
    }
    Write-Host '  - 如需升级或恢复原版：运行「检查Mod更新.cmd」或「卸载mod.cmd」' -ForegroundColor White
    Write-Host '============================================================' -ForegroundColor Green
    exit 0
}
catch {
    Write-Host ('[操作失败] ' + $_.Exception.Message) -ForegroundColor Red
    exit 1
}
