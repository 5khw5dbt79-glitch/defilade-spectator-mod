# Defilade 观战指挥整合包 - 一键安装 / 升级 / 卸载脚本
# 作者：RyanGevin
param(
    [ValidateSet("Install", "Update", "Uninstall")]
    [string]$Action = "Install",
    [string]$GameDir = "",
    [switch]$Silent,
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
$ModAuthor = 'RyanGevin'

function Test-DefiladeDir([string]$Dir) {
    if ([string]::IsNullOrWhiteSpace($Dir)) { return $false }
    try {
        if (-not (Test-Path -LiteralPath $Dir -PathType Container)) { return $false }
        return (Test-Path -LiteralPath (Join-Path $Dir 'Defilade.exe') -PathType Leaf)
    } catch {
        return $false
    }
}

function Find-DefiladeGameDirs {
    $found = New-Object System.Collections.Generic.List[string]
    $seen = @{}

    $addCand = {
        param([string]$p)
        if (-not (Test-DefiladeDir $p)) { return }
        try {
            $res = (Resolve-Path -LiteralPath $p).Path
            $key = $res.ToLowerInvariant()
            if (-not $seen.ContainsKey($key)) {
                $seen[$key] = $true
                $found.Add($res)
            }
        } catch {}
    }

    # 1. 若脚本所在目录或上两级就是游戏目录
    if ($PSScriptRoot) {
        & $addCand $PSScriptRoot
        & $addCand (Split-Path -Parent $PSScriptRoot)
        $gp = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
        if ($gp) { & $addCand $gp }
    }
    try { & $addCand (Get-Location).Path } catch {}

    # 2. 自动扫描 Steam 安装路径与所有库目录 (libraryfolders.vdf)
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
        & $addCand (Join-Path $sr 'steamapps\common\Defilade Demo')
        $vdf = Join-Path $sr 'steamapps\libraryfolders.vdf'
        try {
            if (Test-Path -LiteralPath $vdf -PathType Leaf) {
                $raw = Get-Content -LiteralPath $vdf -Raw -Encoding UTF8
                foreach ($m in [regex]::Matches($raw, '"path"\s+"([^"]+)"')) {
                    $lp = $m.Groups[1].Value.Replace('\\', '\')
                    & $addCand (Join-Path $lp 'steamapps\common\Defilade Demo')
                }
            }
        } catch {}
    }

    # 3. 常见盘符兜底（仅遍历本机实际存在且就绪的盘符，避免不存在盘符触发 DriveNotFoundException）
    try {
        foreach ($drive in [System.IO.DriveInfo]::GetDrives()) {
            try {
                if ($drive.DriveType -notin @('Fixed', 'Removable') -or -not $drive.IsReady) { continue }
                $root = $drive.RootDirectory.FullName
                foreach ($sub in @(
                    'SteamLibrary\steamapps\common\Defilade Demo',
                    'Program Files (x86)\Steam\steamapps\common\Defilade Demo',
                    'Steam\steamapps\common\Defilade Demo',
                    'steam\steamapps\common\Defilade Demo'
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
        Write-Host ("检测到游戏目录：" + $cand) -ForegroundColor Cyan
        if ($Silent) { return $cand }
        $ans = Read-Host '直接按 回车 确认使用该目录，或粘贴你的 Defilade Demo 目录路径'
        if ([string]::IsNullOrWhiteSpace($ans)) { return $cand }
        $ans = $ans.Trim().Trim('"')
        if (Test-DefiladeDir $ans) {
            return (Resolve-Path -LiteralPath $ans).Path
        }
        throw ("指定目录内未找到 Defilade.exe：" + $ans)
    }

    if ($Silent) {
        throw '未能自动定位 Defilade Demo 游戏目录，请通过 -GameDir 指定路径。'
    }

    Write-Host '未能自动找到 Defilade Demo 安装目录，请在弹窗中选择游戏根目录（含 Defilade.exe），或手动输入路径。' -ForegroundColor Yellow
    try {
        Add-Type -AssemblyName System.Windows.Forms
        $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
        $dlg.Description = '请选择 Defilade Demo 游戏根目录（包含 Defilade.exe）'
        $dlg.ShowNewFolderButton = $false
        if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
            $picked = $dlg.SelectedPath
            if (Test-DefiladeDir $picked) {
                return (Resolve-Path -LiteralPath $picked).Path
            }
            throw ("所选目录内未找到 Defilade.exe：" + $picked)
        }
    } catch {}

    $manual = Read-Host '请输入 Defilade Demo 目录完整路径'
    $manual = if ($manual) { $manual.Trim().Trim('"') } else { '' }
    if (Test-DefiladeDir $manual) {
        return (Resolve-Path -LiteralPath $manual).Path
    }
    throw '未找到有效的 Defilade Demo 目录。'
}

function Load-JsonFile([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
    try { return (Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json) } catch { return $null }
}

try {
    Write-Host '============================================================' -ForegroundColor DarkCyan
    Write-Host ("  Defilade 观战指挥 Mod 安装程序  by " + $ModAuthor) -ForegroundColor Cyan
    Write-Host '============================================================' -ForegroundColor DarkCyan
    $modSrc = Join-Path $PSScriptRoot 'mod_files'
    if ($Action -ne 'Uninstall' -and -not (Test-Path -LiteralPath $modSrc -PathType Container)) {
        throw ('缺少补丁文件目录：' + $modSrc)
    }

    if (-not (Test-DefiladeDir $GameDir)) {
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
        Write-Host ('正在从 ' + $GameDir + ' 卸载 Mod ……') -ForegroundColor Cyan
        if (Test-Path -LiteralPath $origPck -PathType Leaf) {
            if (Test-Path -LiteralPath $stockPck -PathType Leaf) {
                # Steam 可能已恢复原版 Defilade.pck，删除冗余备份以免覆盖 Steam 新版
                Remove-Item -LiteralPath $origPck -Force
            } else {
                [IO.File]::Move($origPck, $stockPck)
            }
        }

        $tracked = Load-JsonFile $manifestTrack
        $dirsToClean = @('Defilade-spectator', 'Defilade-zh-CN', 'Defilade-lan', 'Defilade-speed', 'Defilade-updater')
        foreach ($d in $dirsToClean) {
            $dp = Join-Path $GameDir $d
            if (Test-Path -LiteralPath $dp -PathType Container) {
                Remove-Item -LiteralPath $dp -Recurse -Force
            }
        }
        $rootFiles = @('project.binary', 'project.godot', '启用中文.cmd', '恢复英文.cmd', '检查更新.cmd', '检查Mod更新.cmd', '卸载mod.cmd')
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
        Write-Host '卸载完成，已恢复原版 Steam 客户端。' -ForegroundColor Green
        exit 0
    }

    Write-Host ''
    Write-Host ('目标目录：' + $GameDir) -ForegroundColor Cyan

    # 处理 Defilade.pck <-> Defilade.original.pck 引导切换
    if ((Test-Path -LiteralPath $stockPck -PathType Leaf) -and (Test-Path -LiteralPath $origPck -PathType Leaf)) {
        Write-Host '[提示] 检测到 Steam 恢复/更新了 Defilade.pck，正在更新原版数据包备份……' -ForegroundColor Yellow
        Remove-Item -LiteralPath $origPck -Force
        [IO.File]::Move($stockPck, $origPck)
    } elseif (Test-Path -LiteralPath $stockPck -PathType Leaf) {
        Write-Host '正在备份原版数据包 (Defilade.pck -> Defilade.original.pck)……' -ForegroundColor Gray
        [IO.File]::Move($stockPck, $origPck)
    } elseif (-not (Test-Path -LiteralPath $origPck -PathType Leaf)) {
        throw '目录中既无 Defilade.pck 也无 Defilade.original.pck，请先在 Steam 验证游戏文件完整性。'
    }

    # 保留用户先前填写好的 spec_update_config.json 仓库设置
    $userCfgPath = Join-Path $GameDir 'Defilade-spectator\spec_update_config.json'
    $oldCfg = Load-JsonFile $userCfgPath

    $isPure = (-not (Test-Path -LiteralPath (Join-Path $modSrc 'Defilade-lan') -PathType Container)) -and `
              (-not (Test-Path -LiteralPath (Join-Path $modSrc 'Defilade-zh-CN\localize.gd') -PathType Leaf))

    # 切换版本/覆盖升级前清理旧版残留文件，避免整合版与纯净版互切时遗留冗余模块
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
    if ($isPure) {
        foreach ($extraDir in @('Defilade-lan', 'Defilade-speed', 'Defilade-updater')) {
            $edp = Join-Path $GameDir $extraDir
            if (Test-Path -LiteralPath $edp -PathType Container) {
                Remove-Item -LiteralPath $edp -Recurse -Force
            }
        }
        foreach ($extraRel in @(
            'Defilade-zh-CN\localize.gd', 'Defilade-zh-CN\zh.json', 'Defilade-zh-CN\zh_util.gd',
            'Defilade-zh-CN\resources.zip', 'Defilade-zh-CN\switch.ps1',
            '启用中文.cmd', '恢复英文.cmd', '检查更新.cmd'
        )) {
            $efp = Join-Path $GameDir $extraRel
            if (Test-Path -LiteralPath $efp -PathType Leaf) {
                Remove-Item -LiteralPath $efp -Force
            }
        }
        Write-Host '正在写入观战纯净版文件（仅观战 HUD + 指挥链 + 无线电对话 + 最小引导）……' -ForegroundColor Gray
    } else {
        Write-Host '正在写入 Mod 整合包文件（汉化 + 联机解锁 + 倍速 + 观战指挥 + 在线更新）……' -ForegroundColor Gray
    }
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

    # 如果新包 repo 为空而用户之前配置过 repo，则保留用户配置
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

    # 记录覆盖的文件列表，方便安全卸载
    $trackObj = @{
        installed_at = (Get-Date).ToString('o')
        overlay_files = @($copiedList)
    }
    ($trackObj | ConvertTo-Json -Depth 4) | Set-Content -LiteralPath $manifestTrack -Encoding UTF8

    $instInfo = Load-JsonFile (Join-Path $GameDir 'Defilade-spectator\spec_installed.json')
    $verStr = if ($instInfo -and $instInfo.version) { [string]$instInfo.version } else { 'v3.0.1' }
    $titleStr = if ($instInfo -and $instInfo.mod_name) { [string]$instInfo.mod_name } elseif ($isPure) { 'Defilade 观战指挥纯净版' } else { 'Defilade 观战指挥整合包' }
    $authorStr = if ($instInfo -and $instInfo.author) { [string]$instInfo.author } else { $ModAuthor }

    Write-Host ''
    Write-Host '============================================================' -ForegroundColor Green
    Write-Host ("  安装成功！$titleStr ($verStr) by $authorStr 已就绪") -ForegroundColor Green
    Write-Host '  - 直接从 Steam 启动游戏即可生效' -ForegroundColor White
    if ($isPure) {
        Write-Host '  - 纯净版保持原版英文与原版规则（不含汉化 / 联机解锁 / 倍速模块）' -ForegroundColor White
        Write-Host '  - 如需恢复原版可运行「卸载mod.cmd」' -ForegroundColor White
    } else {
        Write-Host '  - 以后更新可运行游戏目录内的「检查Mod更新.cmd」' -ForegroundColor White
        Write-Host '  - 如需恢复英文原版可运行「恢复英文.cmd」或「卸载mod.cmd」' -ForegroundColor White
    }
    Write-Host '============================================================' -ForegroundColor Green
    exit 0
}
catch {
    Write-Host ('[操作失败] ' + $_.Exception.Message) -ForegroundColor Red
    exit 1
}
