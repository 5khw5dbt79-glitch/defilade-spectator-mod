# Defilade 观战指挥 Mod - 双版本（整合版 + 纯净版）打包与 manifest 生成脚本
# 作者：RyanGevin
param(
    [string]$ConfigPath = "",
    [ValidateSet("All", "Bundle", "Pure")]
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
$srcDir = [string]$cfg.source_game_dir
if (-not (Test-Path -LiteralPath (Join-Path $srcDir 'Defilade.exe') -PathType Leaf)) {
    throw ('找不到源游戏目录或 Defilade.exe：' + $srcDir)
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
if (-not (Test-Path -LiteralPath $srcInstaller -PathType Leaf)) {
    throw ('缺少安装脚本：' + $srcInstaller)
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
    $mode       = [string]$Spec.mode        # 'bundle' | 'pure'
    $isPure     = ($mode -eq 'pure')
    $modTitle   = [string]$Spec.mod_name
    $pkgKey     = [string]$Spec.package_key
    $zipPrefix  = [string]$Spec.zip_prefix
    $zipName    = "$zipPrefix-$ver.zip"
    $staging    = Join-Path $packRoot ("staging_" + $mode)
    $modDest    = Join-Path $staging 'payload\mod_files'

    Write-Host ''
    Write-Host ("=== 开始构建 [$modTitle] ($zipName) ===" ) -ForegroundColor Magenta
    Write-Host ('[1/5] 清理构建目录：' + $staging) -ForegroundColor Cyan
    if (Test-Path -LiteralPath $staging) { Remove-Item -LiteralPath $staging -Recurse -Force }
    New-Item -ItemType Directory -Path $modDest -Force | Out-Null

    Copy-Item -LiteralPath $srcInstaller -Destination (Join-Path $staging 'payload\install_mod.ps1') -Force

    Write-Host '[2/5] 复制对应版本模块文件……' -ForegroundColor Cyan
    $excludeNames = @('probe.on', 'dump.on', '.installed_files.json', 'desktop.ini', 'Thumbs.db')

    if ($isPure) {
        # 纯净版：仅 Defilade-spectator + 最小引导（bootstrap.gd + boot_cover.png + .godot + addons + project.*）
        Copy-FilteredTree (Join-Path $srcDir 'Defilade-spectator') (Join-Path $modDest 'Defilade-spectator') $excludeNames
        Copy-FilteredTree (Join-Path $srcDir '.godot') (Join-Path $modDest '.godot') $excludeNames
        Copy-FilteredTree (Join-Path $srcDir 'addons') (Join-Path $modDest 'addons') $excludeNames

        # 从纯净版 .godot/global_script_class_cache.cfg 移除未随包的 ZhUtil 声明
        $clsCache = Join-Path $modDest '.godot\global_script_class_cache.cfg'
        if (Test-Path -LiteralPath $clsCache -PathType Leaf) {
            $rawCls = [IO.File]::ReadAllText($clsCache, $utf8NoBom)
            $cleanCls = [regex]::Replace($rawCls, ',\s*\{[^}]*"res://Defilade-zh-CN/zh_util\.gd"[^}]*\}', '')
            [IO.File]::WriteAllText($clsCache, $cleanCls, $utf8NoBom)
        }

        # 仅保留最小引导（autoload 指向 res://Defilade-zh-CN/bootstrap.gd，boot_splash 指向 boot_cover.png）
        $bootDestDir = Join-Path $modDest 'Defilade-zh-CN'
        New-Item -ItemType Directory -Path $bootDestDir -Force | Out-Null
        foreach ($bootFile in @('bootstrap.gd', 'boot_cover.png')) {
            $bfPath = Join-Path $srcDir ('Defilade-zh-CN\' + $bootFile)
            if (-not (Test-Path -LiteralPath $bfPath -PathType Leaf)) {
                throw ('缺少必须引导文件：' + $bfPath)
            }
            Copy-Item -LiteralPath $bfPath -Destination (Join-Path $bootDestDir $bootFile) -Force
        }
        $copyFiles = @('project.binary', 'project.godot')
    } else {
        # 整合版：观战 + 汉化 + 联机解锁 + 倍速 + 更新提示
        $copyDirs = @('Defilade-spectator', 'Defilade-zh-CN', 'Defilade-lan', 'Defilade-speed', 'Defilade-updater', '.godot', 'addons')
        foreach ($d in $copyDirs) {
            Copy-FilteredTree (Join-Path $srcDir $d) (Join-Path $modDest $d) $excludeNames
        }
        $copyFiles = @('project.binary', 'project.godot', '启用中文.cmd', '恢复英文.cmd', '检查更新.cmd', '检查Mod更新.cmd')
    }

    foreach ($f in $copyFiles) {
        $fp = Join-Path $srcDir $f
        if (Test-Path -LiteralPath $fp -PathType Leaf) {
            Copy-Item -LiteralPath $fp -Destination (Join-Path $modDest $f) -Force
        }
    }

    # 游戏目录内保留 install_mod.ps1 与卸载脚本副本，删除原压缩包后仍可一键卸载
    Copy-Item -LiteralPath $srcInstaller -Destination (Join-Path $modDest 'Defilade-spectator\install_mod.ps1') -Force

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
        (Join-Path $modDest 'Defilade-spectator\spec_update_config.json'),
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
        (Join-Path $modDest 'Defilade-spectator\spec_installed.json'),
        ($specInstObj | ConvertTo-Json -Depth 4),
        $utf8NoBom
    )

    Write-Host '[4/5] 生成一键安装 / 卸载 / 更新入口脚本……' -ForegroundColor Cyan
    $installCmd = @(
        '@echo off',
        'chcp 65001 >nul',
        "title $modTitle by $author - Install",
        'powershell.exe -STA -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0payload\install_mod.ps1" -Action Install',
        'pause'
    ) -join $crlf
    [IO.File]::WriteAllText((Join-Path $staging '一键安装mod.cmd'), $installCmd, $utf8NoBom)

    $uninstallTopCmd = @(
        '@echo off',
        'chcp 65001 >nul',
        "title $modTitle by $author - Uninstall",
        'powershell.exe -STA -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0payload\install_mod.ps1" -Action Uninstall',
        'pause'
    ) -join $crlf
    [IO.File]::WriteAllText((Join-Path $staging '卸载mod.cmd'), $uninstallTopCmd, $utf8NoBom)

    $uninstallInGameCmd = @(
        '@echo off',
        'chcp 65001 >nul',
        "title $modTitle by $author - Uninstall",
        'powershell.exe -STA -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0Defilade-spectator\install_mod.ps1" -Action Uninstall -GameDir "%~dp0."',
        'pause'
    ) -join $crlf
    [IO.File]::WriteAllText((Join-Path $modDest '卸载mod.cmd'), $uninstallInGameCmd, $utf8NoBom)

    if (-not $isPure) {
        $updateTopCmd = @(
            '@echo off',
            'chcp 65001 >nul',
            "title $modTitle by $author - Update",
            'powershell.exe -STA -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0payload\mod_files\Defilade-spectator\spec_updater.ps1"',
            'pause'
        ) -join $crlf
        [IO.File]::WriteAllText((Join-Path $staging '检查Mod更新.cmd'), $updateTopCmd, $utf8NoBom)
    } else {
        $updateInGameCmd = @(
            '@echo off',
            'chcp 65001 >nul',
            "title $modTitle by $author - Update",
            'powershell.exe -STA -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0Defilade-spectator\spec_updater.ps1" -GameDir "%~dp0."',
            'pause'
        ) -join $crlf
        [IO.File]::WriteAllText((Join-Path $modDest '检查Mod更新.cmd'), $updateInGameCmd, $utf8NoBom)
    }

    if ($isPure) {
        $readmeLines = @(
            "============================================================",
            "  $modTitle ($ver) by $author  适用游戏版本: $($cfg.game_version)",
            "============================================================",
            "",
            "【版本定位：纯净版】",
            "仅包含 Defilade-spectator 核心观战、AI 指挥链与动态无线电对话（及最小启动引导）：",
            "  - 不包含简体中文汉化补丁（保留 Steam 原版英文界面与原生文本）",
            "  - 不包含联机与地图/阵营解锁补丁（保留 Demo 原版菜单规则）",
            "  - 不包含外部倍速悬浮条插件（倍速使用观战 HUD 原生控制）",
            "",
            "【包含功能】",
            "  - AI 连-排-班三级指挥链（5 套连长战术风格、落后抢点、背水一战重修、直升机调度）",
            "  - 观战全视角 HUD、3D 贴地攻击射程圈、军衔/车组战绩卡、阵营描边、动态无线电对话",
            "  - 3D 自由视角 (Alt+C，不占用 Steam F12 截屏) + 跟随镜头 3 层防穿墙/防钻地保护",
            "  - 指挥官世系图面板 (Alt+L)、UI 面板选择器 (U / × 关闭 / F2 复位)",
            "  - 顶部实时指挥条（蓝/红方切换、合兵攻点、集结、攻 A/B/C 点、援选中、交还 AI）",
            "",
            "【玩家安装与卸载】",
            "1. 将本压缩包解压到任意位置（无需提前放进游戏目录）。",
            "2. 双击运行「一键安装mod.cmd」，自动识别 Steam 游戏目录完成安装（若之前装过整合版，会自动清理多余模块）。",
            "3. 直接从 Steam 启动 Defilade Demo 即可。",
            "4. 如需恢复原版：运行游戏目录内或安装包里的「卸载mod.cmd」即可恢复为干净 Steam 原版。",
            ""
        )
    } else {
        $readmeLines = @(
            "============================================================",
            "  $modTitle ($ver) by $author  适用游戏版本: $($cfg.game_version)",
            "============================================================",
            "",
            "【版本定位：整合版】",
            "包含全部增强模块，解压即享完整体验：",
            "  - 简体中文汉化 (Defilade-zh-CN)",
            "  - 联机直连 + 地图/阵营/战争迷雾解锁 (Defilade-lan)",
            "  - 10 档倍速悬浮条 (Defilade-speed)",
            "  - 观战全视角 HUD + AI 指挥链 + 无线电对话 + 世系图 + 3D 自由视角与射程圈 (Defilade-spectator)",
            "",
            "【玩家使用方法】",
            "1. 将本压缩包解压到任意位置（不需要提前放进游戏目录）。",
            "2. 双击运行「一键安装mod.cmd」，脚本会自动识别 Steam 游戏目录并完成安装。",
            "3. 正常从 Steam 启动 Defilade Demo 即可体验。",
            "4. 后续升级：直接运行游戏目录内的「检查Mod更新.cmd」即可在线更新（自动校验 SHA-256）。",
            "5. 恢复原版：运行「卸载mod.cmd」即可恢复为干净 Steam 原版。",
            ""
        )
    }
    [IO.File]::WriteAllText((Join-Path $staging 'README使用与发布说明.txt'), ($readmeLines -join $crlf), $utf8Bom)

    Write-Host ('[5/5] 打包压缩 -> ' + $zipName) -ForegroundColor Cyan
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
if ($Edition -eq 'All' -or $Edition -eq 'Pure') {
    $targets.Add(@{
        mode        = 'pure'
        mod_name    = 'Defilade 观战指挥纯净版'
        package_key = 'spectator_pure'
        zip_prefix  = 'Defilade-Spectator-Pure'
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

# 若仅单编某一个版本，保留 spec_manifest.json 中另一版本的已有条目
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
    Write-Host ("  - [$($b.key)] $($b.filename) ($([Math]::Round($b.size / 1MB, 2)) MB) | SHA256: $($b.sha256)") -ForegroundColor White
}
Write-Host '  - 更新清单：spec_manifest.json' -ForegroundColor White
Write-Host '============================================================' -ForegroundColor Green
