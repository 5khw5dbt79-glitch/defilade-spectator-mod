# Defilade 观战指挥整合包 - 发布打包与 manifest 生成脚本
param(
    [string]$ConfigPath = ""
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
$now = Get-Date
$buildStamp = $now.ToString('yyyy-MM-dd HH:mm')
$releasedAt = $now.ToString('yyyy-MM-ddTHH:mm:sszzz')
$zipPrefix = if ($cfg.zip_prefix) { [string]$cfg.zip_prefix } else { 'Defilade-Spectator-ModPack' }
$zipName = "$zipPrefix-$ver.zip"

$staging = Join-Path $packRoot 'staging'
$distDir = Join-Path $packRoot 'dist'
$modDest = Join-Path $staging 'payload\mod_files'

Write-Host ('[1/5] 清理构建目录：' + $staging) -ForegroundColor Cyan
if (Test-Path -LiteralPath $staging) { Remove-Item -LiteralPath $staging -Recurse -Force }
if (-not (Test-Path -LiteralPath $distDir)) { New-Item -ItemType Directory -Path $distDir -Force | Out-Null }
New-Item -ItemType Directory -Path $modDest -Force | Out-Null

# 复制 install_mod.ps1 到安装包 payload/ 以及游戏目录内卸载兜底副本
$srcInstaller = Join-Path $packRoot 'payload\install_mod.ps1'
Copy-Item -LiteralPath $srcInstaller -Destination (Join-Path $staging 'payload\install_mod.ps1') -Force

Write-Host '[2/5] 同步全部 Mod 模块与引导文件……' -ForegroundColor Cyan
$copyDirs = @('Defilade-spectator', 'Defilade-zh-CN', 'Defilade-lan', 'Defilade-speed', 'Defilade-updater', '.godot', 'addons')
$excludeNames = @('probe.on', 'dump.on', '.installed_files.json', 'desktop.ini', 'Thumbs.db')

foreach ($d in $copyDirs) {
    $fromDir = Join-Path $srcDir $d
    if (-not (Test-Path -LiteralPath $fromDir -PathType Container)) {
        throw ('缺少必须目录：' + $fromDir)
    }
    $fromLen = $fromDir.TrimEnd('\').Length + 1
    Get-ChildItem -LiteralPath $fromDir -Recurse -File | ForEach-Object {
        if ($excludeNames -contains $_.Name) { return }
        if ($_.Extension -eq '.tmp' -or $_.Extension -eq '.pyc') { return }
        $rel = $_.FullName.Substring($fromLen)
        $toPath = Join-Path (Join-Path $modDest $d) $rel
        $toParent = Split-Path -Parent $toPath
        if (-not (Test-Path -LiteralPath $toParent -PathType Container)) {
            New-Item -ItemType Directory -Path $toParent -Force | Out-Null
        }
        Copy-Item -LiteralPath $_.FullName -Destination $toPath -Force
    }
}

$copyFiles = @('project.binary', 'project.godot', '启用中文.cmd', '恢复英文.cmd', '检查更新.cmd', '检查Mod更新.cmd')
foreach ($f in $copyFiles) {
    $fp = Join-Path $srcDir $f
    if (Test-Path -LiteralPath $fp -PathType Leaf) {
        Copy-Item -LiteralPath $fp -Destination (Join-Path $modDest $f) -Force
    }
}

# 游戏目录内放置 install_mod.ps1 副本，让「卸载mod.cmd」即使在原压缩包删除后也能单独运行
Copy-Item -LiteralPath $srcInstaller -Destination (Join-Path $modDest 'Defilade-spectator\install_mod.ps1') -Force

Write-Host '[3/5] 写入版本信息与在线更新配置……' -ForegroundColor Cyan
$specCfgObj = [ordered]@{
    repo = [string]$cfg.repo
    release_tag = if ($cfg.release_tag) { [string]$cfg.release_tag } else { 'latest' }
    cdn_branch = if ($cfg.cdn_branch) { [string]$cfg.cdn_branch } else { 'main' }
    cdn_path = if ($cfg.cdn_path) { [string]$cfg.cdn_path } else { 'dist' }
    manifest_name = 'spec_manifest.json'
    package_key = if ($cfg.package_key) { [string]$cfg.package_key } else { 'spectator_bundle' }
    cdn_bases = @(
        'https://cdn.jsdelivr.net/gh/{repo}@{branch}/{path}',
        'https://fastly.jsdelivr.net/gh/{repo}@{branch}/{path}'
    )
    mirrors = @(
        '',
        'https://ghfast.top/',
        'https://gh-proxy.com/',
        'https://ghproxy.net/'
    )
    _comment = '填入你的 GitHub 仓库（如 owner/repo）后重新打包即可启用在线更新；支持 GitHub Releases 直连、jsDelivr CDN 与国内加速镜像。'
}
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$utf8Bom   = New-Object System.Text.UTF8Encoding($true)
[IO.File]::WriteAllText(
    (Join-Path $modDest 'Defilade-spectator\spec_update_config.json'),
    ($specCfgObj | ConvertTo-Json -Depth 5),
    $utf8NoBom
)

$specInstObj = [ordered]@{
    mod_name = [string]$cfg.mod_name
    version = $ver
    build_stamp = $buildStamp
    released_at = $releasedAt
    game_version = [string]$cfg.game_version
    packages = @([string]$specCfgObj.package_key)
}
[IO.File]::WriteAllText(
    (Join-Path $modDest 'Defilade-spectator\spec_installed.json'),
    ($specInstObj | ConvertTo-Json -Depth 4),
    $utf8NoBom
)

Write-Host '[4/5] 生成一键安装 / 卸载 / 在线更新入口脚本……' -ForegroundColor Cyan
$crlf = "`r`n"

$installCmd = @(
    '@echo off',
    'chcp 65001 >nul',
    'title Defilade Spectator ModPack - Install',
    'powershell.exe -STA -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0payload\install_mod.ps1" -Action Install',
    'pause'
) -join $crlf
[IO.File]::WriteAllText((Join-Path $staging '一键安装mod.cmd'), $installCmd, $utf8NoBom)

$uninstallTopCmd = @(
    '@echo off',
    'chcp 65001 >nul',
    'title Defilade Spectator ModPack - Uninstall',
    'powershell.exe -STA -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0payload\install_mod.ps1" -Action Uninstall',
    'pause'
) -join $crlf
[IO.File]::WriteAllText((Join-Path $staging '卸载mod.cmd'), $uninstallTopCmd, $utf8NoBom)

$uninstallInGameCmd = @(
    '@echo off',
    'chcp 65001 >nul',
    'title Defilade Spectator ModPack - Uninstall',
    'powershell.exe -STA -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0Defilade-spectator\install_mod.ps1" -Action Uninstall -GameDir "%~dp0."',
    'pause'
) -join $crlf
[IO.File]::WriteAllText((Join-Path $modDest '卸载mod.cmd'), $uninstallInGameCmd, $utf8NoBom)

$updateTopCmd = @(
    '@echo off',
    'chcp 65001 >nul',
    'title Defilade Spectator ModPack - Update',
    'powershell.exe -STA -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0payload\mod_files\Defilade-spectator\spec_updater.ps1"',
    'pause'
) -join $crlf
[IO.File]::WriteAllText((Join-Path $staging '检查Mod更新.cmd'), $updateTopCmd, $utf8NoBom)

$readmeTxt = @(
    "============================================================",
    "  $($cfg.mod_name) ($ver)  适用游戏版本: $($cfg.game_version)",
    "============================================================",
    "",
    "【玩家使用方法】",
    "1. 将本压缩包解压到任意位置（不需要提前放进游戏目录）。",
    "2. 双击运行「一键安装mod.cmd」，脚本会自动识别 Steam 游戏目录并完成安装。",
    "3. 正常从 Steam 启动 Defilade Demo 即可体验：",
    "   - 简体中文汉化 + 联机解锁 + 倍速悬浮条",
    "   - AI 连-排-班三级指挥链（5 套连长战术风格、落后抢点、背水一战、直升机经济调度）",
    "   - 观战全视角 HUD、3D 攻击射程圈、军衔/车组战绩卡、阵营描边、动态无线电对话",
    "   - 3D 自由视角 (Alt+C，不占用 Steam F12 截屏)、指挥官世系图 (Alt+L)、UI 面板选择器 (U / × 关闭)",
    "   - 顶部实时「指挥条」（蓝/红方切换、合兵攻点、集结、攻A/B/C点、援选中、交还AI）",
    "4. 后续升级：直接运行游戏目录内的「检查Mod更新.cmd」即可在线更新（自动校验 SHA-256）。",
    "5. 恢复原版：运行「卸载mod.cmd」即可恢复为干净 Steam 原版。",
    "",
    "【作者发布在线更新指南（仅需 2 步）】",
    "1. 编辑 release_config.json，把 `"repo`" 改成你的 GitHub 仓库（例如 `"yourname/defilade-spectator-mod`"）。",
    "2. 双击「打包发布与生成更新清单.cmd」，把 dist\ 里生成的文件上传到：",
    "   - GitHub Releases（标签 latest，上传 $zipName 和 spec_manifest.json），或者",
    "   - 仓库 main 分支的 dist/ 目录（jsDelivr CDN 自动免梯子加速分发）。",
    "",
    "【本地免仓库测试在线更新】",
    "在 cmd 中执行：",
    "  set DEFILADE_SPEC_UPDATE_URL=$distDir",
    "  检查Mod更新.cmd",
    ""
) -join $crlf
[IO.File]::WriteAllText((Join-Path $staging 'README使用与发布说明.txt'), $readmeTxt, $utf8Bom)

Write-Host ('[5/5] 打包压缩并生成 spec_manifest.json -> ' + $distDir) -ForegroundColor Cyan
$zipPath = Join-Path $distDir $zipName
if (Test-Path -LiteralPath $zipPath) { Remove-Item -LiteralPath $zipPath -Force }
[System.IO.Compression.ZipFile]::CreateFromDirectory(
    $staging,
    $zipPath,
    [System.IO.Compression.CompressionLevel]::Optimal,
    $false,
    [Text.Encoding]::UTF8
)

$sha = [Security.Cryptography.SHA256]::Create()
$fs = [IO.File]::OpenRead($zipPath)
try {
    $hashStr = ([BitConverter]::ToString($sha.ComputeHash($fs)).Replace('-', '').ToUpperInvariant())
} finally {
    $fs.Dispose()
    $sha.Dispose()
}
$zipSize = (Get-Item -LiteralPath $zipPath).Length

$pkgKey = [string]$specCfgObj.package_key
$manifestObj = [ordered]@{
    mod_name = [string]$cfg.mod_name
    version = $ver
    build_stamp = $buildStamp
    released_at = $releasedAt
    game_version = [string]$cfg.game_version
    changelog = @($cfg.changelog)
    packages = [ordered]@{
        $pkgKey = [ordered]@{
            filename = $zipName
            size = $zipSize
            sha256 = $hashStr
        }
    }
}
$mfPath = Join-Path $distDir 'spec_manifest.json'
[IO.File]::WriteAllText($mfPath, ($manifestObj | ConvertTo-Json -Depth 6), $utf8NoBom)

Write-Host ''
Write-Host '============================================================' -ForegroundColor Green
Write-Host "  打包完成！成品已输出到：$distDir" -ForegroundColor Green
Write-Host ("  - 安装/更新包：$zipName ($([Math]::Round($zipSize / 1MB, 2)) MB)") -ForegroundColor White
Write-Host ("  - 更新清单   ：spec_manifest.json (SHA256: $hashStr)") -ForegroundColor White
Write-Host '============================================================' -ForegroundColor Green
