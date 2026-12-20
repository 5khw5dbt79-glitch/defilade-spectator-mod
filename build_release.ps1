# Defilade 正式版 v0.1.256+ Mod - 双版本（完整整合包 + 老兵档案独立版）一键打包与 manifest 生成脚本
# 作者：RyanGevin
param(
    [string]$ConfigPath = "",
    [ValidateSet("All", "Bundle", "Veterans")]
    [string]$Edition = "All"
)

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
Add-Type -AssemblyName System.IO.Compression.FileSystem

$packRoot = $PSScriptRoot
if ([string]::IsNullOrWhiteSpace($ConfigPath)) {
    $ConfigPath = Join-Path $packRoot 'release_config.json'
}
if (-not (Test-Path -LiteralPath $ConfigPath -PathType Leaf)) {
    throw ('找不到打包配置：' + $ConfigPath)
}

$cfg = Get-Content -LiteralPath $ConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json
$gameRoot = [string]$cfg.source_game_dir
$specSrc = Join-Path $gameRoot 'Spectator'
if (-not (Test-Path -LiteralPath (Join-Path $specSrc 'Defilade-spectator\bootstrap.gd') -PathType Leaf)) {
    throw ('找不到正式版 Spectator 源目录或 bootstrap.gd：' + $specSrc)
}

$ver = [string]$cfg.version
$author = if ($cfg.author) { [string]$cfg.author } else { 'RyanGevin' }
$now = Get-Date
$buildStamp = $now.ToString('yyyy-MM-dd HH:mm')
$releasedAt = $now.ToString('yyyy-MM-ddTHH:mm:sszzz')

$distDir = Join-Path $packRoot 'dist'
if (-not (Test-Path -LiteralPath $distDir -PathType Container)) {
    New-Item -ItemType Directory -Path $distDir -Force | Out-Null
}

$srcInstaller = Join-Path $packRoot 'payload\install_mod.ps1'
$srcUpdater   = Join-Path $packRoot 'src\Defilade-spectator\spec_updater.ps1'
if (-not (Test-Path -LiteralPath $srcInstaller -PathType Leaf)) {
    throw ('缺少安装脚本：' + $srcInstaller)
}
if (-not (Test-Path -LiteralPath $srcUpdater -PathType Leaf)) {
    throw ('缺少更新脚本：' + $srcUpdater)
}

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$utf8Bom   = New-Object System.Text.UTF8Encoding($true)
$crlf      = "`r`n"

function Get-FileSha256Hex([string]$Path) {
    $sha = [Security.Cryptography.SHA256]::Create()
    $fs = [IO.File]::OpenRead($Path)
    try {
        return ([BitConverter]::ToString($sha.ComputeHash($fs)).Replace('-', '').ToUpperInvariant())
    } finally {
        $fs.Dispose()
        $sha.Dispose()
    }
}

function Copy-FilteredTree([string]$FromDir, [string]$ToDir, [string[]]$ExcludeNames) {
    if (-not (Test-Path -LiteralPath $FromDir -PathType Container)) {
        throw ('缺少必须目录：' + $FromDir)
    }
    $fromLen = $FromDir.TrimEnd('\').Length + 1
    Get-ChildItem -LiteralPath $FromDir -Recurse -File | ForEach-Object {
        if ($ExcludeNames -contains $_.Name) { return }
        if ($_.Extension -eq '.tmp' -or $_.Extension -eq '.pyc') { return }
        $rel = $_.FullName.Substring($fromLen)
        $toPath = Join-Path $ToDir $rel
        $toParent = Split-Path -Parent $toPath
        if (-not (Test-Path -LiteralPath $toParent -PathType Container)) {
            New-Item -ItemType Directory -Path $toParent -Force | Out-Null
        }
        Copy-Item -LiteralPath $_.FullName -Destination $toPath -Force
    }
}

function Build-EditionPackage([hashtable]$Spec) {
    $mode       = [string]$Spec.mode        # 'bundle' | 'veterans'
    $isVet      = ($mode -eq 'veterans')
    $modTitle   = [string]$Spec.mod_name
    $pkgKey     = [string]$Spec.package_key
    $zipPrefix  = [string]$Spec.zip_prefix
    $zipName    = "$zipPrefix-$ver.zip"
    $staging    = Join-Path $packRoot ("staging_" + $mode)
    $modDest    = Join-Path $staging 'payload\mod_files'

    Write-Host ''
    Write-Host ("=== 开始构建 [$modTitle] ($zipName) ===") -ForegroundColor Magenta
    Write-Host ('[1/5] 清理构建目录：' + $staging) -ForegroundColor Cyan
    if (Test-Path -LiteralPath $staging) { Remove-Item -LiteralPath $staging -Recurse -Force }
    New-Item -ItemType Directory -Path $modDest -Force | Out-Null

    Copy-Item -LiteralPath $srcInstaller -Destination (Join-Path $staging 'payload\install_mod.ps1') -Force

    Write-Host '[2/5] 复制对应版本模块文件（不含任何原版 exe/dll/pck）……' -ForegroundColor Cyan
    $excludeNames = @('probe.on', 'dump.on', 'veterans_only.on', '.installed_files.json', 'desktop.ini', 'Thumbs.db')

    # 共享最小启动引导（.godot 仅保留 extension_list.cfg，不打包易过期的 global_script_class_cache.cfg / uid_cache.bin，
    # 启动时由 Godot 自动直读玩家本地 Defilade.original.pck 内的新版类缓存，彻底免疫后续游戏更新新增 class_name 崩溃）
    $godotExcludes = $excludeNames + @('global_script_class_cache.cfg', 'uid_cache.bin')
    Copy-FilteredTree (Join-Path $specSrc '.godot') (Join-Path $modDest '.godot') $godotExcludes
    Copy-FilteredTree (Join-Path $specSrc 'addons') (Join-Path $modDest 'addons') $excludeNames
    foreach ($rf in @('project.binary', 'project.godot')) {
        $rfp = Join-Path $specSrc $rf
        if (-not (Test-Path -LiteralPath $rfp -PathType Leaf)) {
            throw ('缺少必须引导文件：' + $rfp)
        }
        Copy-Item -LiteralPath $rfp -Destination (Join-Path $modDest $rf) -Force
    }

    $specModDest = Join-Path $modDest 'Defilade-spectator'
    New-Item -ItemType Directory -Path $specModDest -Force | Out-Null

    if ($isVet) {
        # 纯老兵档案 & 赛后战报独立版（零观战 HUD、零 AI 指挥链、零倍速悬浮条）
        $vetFiles = @(
            'bootstrap.gd',
            'veteran_standalone.gd',
            'hud_veteran_ui.gd',
            'hud_aar_summary.gd',
            'hud_killfeed.gd',
            'veteran_mgr.gd',
            'commissar_mgr.gd',
            'map_intel.gd',
            'commissar.cfg'
        )
        foreach ($vf in $vetFiles) {
            $vfp = Join-Path $specSrc ('Defilade-spectator\' + $vf)
            if (-not (Test-Path -LiteralPath $vfp -PathType Leaf)) {
                throw ('缺少独立版必须文件：' + $vfp)
            }
            Copy-Item -LiteralPath $vfp -Destination (Join-Path $specModDest $vf) -Force
        }
        [IO.File]::WriteAllText((Join-Path $specModDest 'veterans_only.on'), '1', $utf8NoBom)
    } else {
        # 完整整合版：观战 HUD + AI 指挥链 + 工事/任务单 + 动态编制 + 19 图战区对话 + 独立老兵档案 + 赛后战报 + 倍速 + 性能监控
        Copy-FilteredTree (Join-Path $specSrc 'Defilade-spectator') $specModDest $excludeNames
        Copy-FilteredTree (Join-Path $specSrc 'Defilade-speed') (Join-Path $modDest 'Defilade-speed') $excludeNames
    }

    # 随包附带安装器与在线更新器副本（删掉压缩包后仍可随时卸载/更新）
    Copy-Item -LiteralPath $srcInstaller -Destination (Join-Path $specModDest 'install_mod.ps1') -Force
    Copy-Item -LiteralPath $srcUpdater   -Destination (Join-Path $specModDest 'spec_updater.ps1') -Force

    Write-Host '[3/5] 写入版本信息与在线更新配置……' -ForegroundColor Cyan
    $specCfgObj = [ordered]@{
        repo          = [string]$cfg.repo
        release_tag   = if ($cfg.release_tag) { [string]$cfg.release_tag } else { 'latest' }
        cdn_branch    = if ($cfg.cdn_branch) { [string]$cfg.cdn_branch } else { 'main' }
        cdn_path      = if ($cfg.cdn_path) { [string]$cfg.cdn_path } else { 'dist' }
        manifest_name = 'spec_manifest.json'
        package_key   = $pkgKey
        cdn_bases     = @(
            'https://cdn.jsdelivr.net/gh/{repo}@{branch}/{path}',
            'https://fastly.jsdelivr.net/gh/{repo}@{branch}/{path}'
        )
        mirrors       = @(
            '',
            'https://ghfast.top/',
            'https://gh-proxy.com/',
            'https://ghproxy.net/'
        )
        _comment      = '支持 GitHub Releases 直连、jsDelivr CDN 与国内加速镜像在线更新。'
    }
    [IO.File]::WriteAllText(
        (Join-Path $specModDest 'spec_update_config.json'),
        ($specCfgObj | ConvertTo-Json -Depth 5),
        $utf8NoBom
    )

    $specInstObj = [ordered]@{
        mod_name     = $modTitle
        author       = $author
        edition      = $mode
        version      = $ver
        build_stamp  = $buildStamp
        released_at  = $releasedAt
        game_version = [string]$cfg.game_version
        packages     = @($pkgKey)
    }
    [IO.File]::WriteAllText(
        (Join-Path $specModDest 'spec_installed.json'),
        ($specInstObj | ConvertTo-Json -Depth 4),
        $utf8NoBom
    )

    Write-Host '[4/5] 生成纯 ASCII 头一键安装 / 卸载 / 更新入口脚本……' -ForegroundColor Cyan
    $modeArg = if ($isVet) { 'Veterans' } else { 'Full' }
    $installCmd = @(
        '@echo off',
        'chcp 65001 >nul',
        "title Defilade Mod ($ver) by $author - Install",
        "powershell.exe -STA -NoLogo -NoProfile -ExecutionPolicy Bypass -File `"%~dp0payload\install_mod.ps1`" -Action Install -Mode $modeArg",
        'pause'
    ) -join $crlf
    [IO.File]::WriteAllText((Join-Path $staging '一键安装mod.cmd'), $installCmd, $utf8NoBom)

    $uninstallTopCmd = @(
        '@echo off',
        'chcp 65001 >nul',
        "title Defilade Mod ($ver) by $author - Uninstall",
        'powershell.exe -STA -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0payload\install_mod.ps1" -Action Uninstall',
        'pause'
    ) -join $crlf
    [IO.File]::WriteAllText((Join-Path $staging '卸载mod.cmd'), $uninstallTopCmd, $utf8NoBom)

    $updateTopCmd = @(
        '@echo off',
        'chcp 65001 >nul',
        "title Defilade Mod ($ver) by $author - Update",
        'powershell.exe -STA -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0payload\mod_files\Defilade-spectator\spec_updater.ps1"',
        'pause'
    ) -join $crlf
    [IO.File]::WriteAllText((Join-Path $staging '检查Mod更新.cmd'), $updateTopCmd, $utf8NoBom)

    if ($isVet) {
        $readmeLines = @(
            "============================================================",
            "  $modTitle ($ver) by $author  适用正式版: $($cfg.game_version)",
            "============================================================",
            "",
            "【版本定位：老兵档案 & 赛后战报独立版】",
            "零观战 HUD、零 AI 指挥链、零倍速悬浮条，极致轻量化，专注老兵成长与战报体验：",
            "  - 独立可拖动老兵服役档案窗（Alt+J）：王牌名册 / 现役老兵 / 阵亡纪念墙 / 战斗日志",
            "  - 9 大战区 315 个地区专属中文王牌呼号（首都/工业/灰城/沙漠/渡桥/秋林/雪原/乡野/商场）",
            "  - 实时战术击杀播报（Alt+K 切换 4 档过滤）+ 迷雾安全 3D 原版军衔徽章",
            "  - 单机可选经验加速（1.0x/1.5x/2.5x）、老兵压制恢复加成与督战机制（commissar.cfg）",
            "  - 优化版赛后战报（MVP 勋章 / 2-3 阵营精锐 TOP 6 / 阵亡英雄纪念 / 自动归档 battle_reports.txt）",
            "",
            "【一键安装与使用】",
            "1. 将本压缩包解压到任意文件夹（无需放入游戏目录）。",
            "2. 双击「一键安装mod.cmd」，自动识别 Steam 正式版目录并备份原版 Defilade.pck -> Defilade.original.pck。",
            "3. 直接在 Steam 点击「开始游戏」即可默认进入纯老兵档案 + 赛后战报模式（无需改启动项）。",
            "4. 恢复原版：运行「卸载mod.cmd」即可自动还原 Defilade.original.pck -> Defilade.pck 并清理全部文件。",
            ""
        )
    } else {
        $readmeLines = @(
            "============================================================",
            "  $modTitle ($ver) by $author  适用正式版: $($cfg.game_version)",
            "============================================================",
            "",
            "【版本定位：正式版完整整合包（安装即 Steam 直启）】",
            "安装后直接点 Steam「开始游戏」即默认进入完整观战指挥版，也可随时一键切换纯老兵模式：",
            "  - 默认启动：完整观战指挥 + AI指挥链 + 动态对话 + 独立老兵档案 + 赛后战报 + 倍速",
            "  - 切换纯老兵模式.cmd / 切换完整观战模式.cmd ：一键在完整版与纯老兵轻量版间切换",
            "",
            "【核心特性】",
            "  - 全面支持 2/3 阵营（蓝方 / 红方 / 叛军）",
            "  - 原版暖烟熏玻璃风格 HUD、RankInsignia/OfficerInsignia 军衔、任务单面板、指挥电台、3D 射程圈",
            "  - 19 张正式版地图专属战区称号、9 大战区 315 个地区王牌呼号、动态地标/天气/王牌目击/三方混战对话",
            "  - AI 连-排-班三级指挥链 + 动态编制演进（班→排→连→营→团）+ 据点固定工事与紧急野战筑垒",
            "  - 独立 4 页老兵档案窗（Alt+J）+ 优化版赛后战报自动归档（asset_dump/battle_reports.txt）",
            "  - 独立性能监测（perf_monitor.gd）+ T0-T3 FPS 动态降频 + 卡顿现场记录器（hitch_log.txt）",
            "",
            "【一键安装与使用】",
            "1. 将本压缩包解压到任意文件夹（无需放入游戏目录）。",
            "2. 双击「一键安装mod.cmd」，自动识别 Steam 正式版目录并备份原版 Defilade.pck -> Defilade.original.pck。",
            "3. 直接在 Steam 点击「开始游戏」即默认挂载 Mod（无需改启动项、无需找 .cmd）。",
            "4. 后续升级/卸载：运行游戏目录内「检查Mod更新.cmd」或「卸载mod.cmd」（卸载会自动还原原版 .pck）。",
            ""
        )
    }
    [IO.File]::WriteAllText((Join-Path $staging 'README使用与发布说明.txt'), ($readmeLines -join $crlf), $utf8Bom)

    Write-Host ('[5/5] 打包压缩（UTF-8 EFS） -> ' + $zipName) -ForegroundColor Cyan
    $zipPath = Join-Path $distDir $zipName
    if (Test-Path -LiteralPath $zipPath) { Remove-Item -LiteralPath $zipPath -Force }
    [System.IO.Compression.ZipFile]::CreateFromDirectory(
        $staging,
        $zipPath,
        [System.IO.Compression.CompressionLevel]::Optimal,
        $false,
        [Text.Encoding]::UTF8
    )

    if (Test-Path -LiteralPath $staging) { Remove-Item -LiteralPath $staging -Recurse -Force }

    $hashStr = Get-FileSha256Hex $zipPath
    $zipSize = (Get-Item -LiteralPath $zipPath).Length
    return [ordered]@{
        key      = $pkgKey
        filename = $zipName
        path     = $zipPath
        size     = $zipSize
        sha256   = $hashStr
    }
}

$targets = New-Object System.Collections.Generic.List[hashtable]
if ($Edition -eq 'All' -or $Edition -eq 'Bundle') {
    $targets.Add(@{
        mode        = 'bundle'
        mod_name    = [string]$cfg.mod_name
        package_key = if ($cfg.package_key) { [string]$cfg.package_key } else { 'spectator_bundle' }
        zip_prefix  = if ($cfg.zip_prefix) { [string]$cfg.zip_prefix } else { 'Defilade-Spectator-ModPack' }
    })
}
if ($Edition -eq 'All' -or $Edition -eq 'Veterans') {
    $targets.Add(@{
        mode        = 'veterans'
        mod_name    = 'Defilade 老兵档案 & 赛后战报独立版'
        package_key = 'veterans_standalone'
        zip_prefix  = 'Defilade-Veterans-Standalone'
    })
}

$packagesMap = [ordered]@{}
$builtList = New-Object System.Collections.Generic.List[hashtable]
foreach ($t in $targets) {
    $res = Build-EditionPackage $t
    $builtList.Add($res)
    $packagesMap[$res.key] = [ordered]@{
        filename = $res.filename
        size     = $res.size
        sha256   = $res.sha256
    }
}

$mfPath = Join-Path $distDir 'spec_manifest.json'
if ($Edition -ne 'All' -and (Test-Path -LiteralPath $mfPath -PathType Leaf)) {
    try {
        $oldMf = Get-Content -LiteralPath $mfPath -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($oldMf -and $oldMf.packages) {
            foreach ($prop in $oldMf.packages.PSObject.Properties) {
                if (-not $packagesMap.Contains($prop.Name)) {
                    $packagesMap[$prop.Name] = $prop.Value
                }
            }
        }
    } catch {}
}

$manifestObj = [ordered]@{
    mod_name     = [string]$cfg.mod_name
    author       = $author
    version      = $ver
    build_stamp  = $buildStamp
    released_at  = $releasedAt
    game_version = [string]$cfg.game_version
    changelog    = @($cfg.changelog)
    packages     = $packagesMap
}
[IO.File]::WriteAllText($mfPath, ($manifestObj | ConvertTo-Json -Depth 6), $utf8NoBom)

Write-Host ''
Write-Host '============================================================' -ForegroundColor Green
Write-Host "  打包完成！成品已输出到：$distDir" -ForegroundColor Green
foreach ($b in $builtList) {
    Write-Host ("  - [$($b.key)] $($b.filename) ($([Math]::Round($b.size / 1KB, 1)) KB) | SHA256: $($b.sha256)") -ForegroundColor White
}
Write-Host '  - 更新清单：spec_manifest.json' -ForegroundColor White
Write-Host '============================================================' -ForegroundColor Green
