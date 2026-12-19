# Defilade 观战指挥整合包 - 独立在线更新器 (GitHub Releases + jsDelivr CDN + 国内加速镜像 + SHA-256 校验)
# 作者：RyanGevin
# 退出码:
#   0 = 已更新成功，或当前已是最新版本
#   2 = 未配置仓库地址 / 离线或网络不可达 / 仅检查发现有新版但未确认
#   1 = 下载、校验或安装异常
param(
    [string]$GameDir = "",
    [string]$BaseUrlOverride = "",
    [switch]$CheckOnly,
    [switch]$AutoInstall
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 -bor [Net.SecurityProtocolType]::Tls13
} catch {
    try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch {}
}

function Load-JsonFile([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
    try { return (Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json) } catch { return $null }
}

function Get-FileSha256([string]$Path) {
    $sha = [Security.Cryptography.SHA256]::Create()
    $fs = [IO.File]::OpenRead($Path)
    $buf = New-Object byte[] (4 * 1024 * 1024)
    try {
        while (($r = $fs.Read($buf, 0, $buf.Length)) -gt 0) {
            [void]$sha.TransformBlock($buf, 0, $r, $null, 0)
        }
        [void]$sha.TransformFinalBlock($buf, 0, 0)
        return ([BitConverter]::ToString($sha.Hash).Replace('-', '').ToUpperInvariant())
    } finally {
        $fs.Dispose()
        $sha.Dispose()
    }
}

function Test-DefiladeDir([string]$Dir) {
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

function Get-SafeTempBase([string]$FallbackDir) {
    foreach ($cand in @($env:TEMP, $env:TMP, [IO.Path]::GetTempPath())) {
        if (-not [string]::IsNullOrWhiteSpace($cand)) {
            try {
                if (Test-Path -LiteralPath $cand -PathType Container) { return $cand }
            } catch {}
        }
    }
    return $FallbackDir
}

function Find-GameDirFallback {
    $cands = New-Object System.Collections.Generic.List[string]
    if ($PSScriptRoot) {
        $cur = $PSScriptRoot
        for ($i = 0; $i -lt 4; $i++) {
            if ([string]::IsNullOrWhiteSpace($cur)) { break }
            $cands.Add($cur)
            $cur = Split-Path -Parent $cur
        }
    }
    try { $cands.Add((Get-Location).Path) } catch {}

    # 扫描 Steam 注册表与 libraryfolders.vdf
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
        $cands.Add((Join-Path $sr 'steamapps\common\Defilade'))
        $vdf = Join-Path $sr 'steamapps\libraryfolders.vdf'
        try {
            if (Test-Path -LiteralPath $vdf -PathType Leaf) {
                $raw = Get-Content -LiteralPath $vdf -Raw -Encoding UTF8
                foreach ($m in [regex]::Matches($raw, '"path"\s+"([^"]+)"')) {
                    $lp = $m.Groups[1].Value.Replace('\\', '\')
                    $cands.Add((Join-Path $lp 'steamapps\common\Defilade'))
                }
            }
        } catch {}
    }

    foreach ($c in $cands) {
        if (Test-DefiladeDir $c) {
            try { return (Resolve-Path -LiteralPath $c).Path } catch {}
        }
    }
    return $null
}

function Build-CandidateUrls([object]$Cfg, [string]$AssetName) {
    $urls = New-Object System.Collections.Generic.List[string]
    $override = if ($BaseUrlOverride) { $BaseUrlOverride } elseif ($env:DEFILADE_SPEC_UPDATE_URL) { $env:DEFILADE_SPEC_UPDATE_URL } else { '' }
    $manifestName = if ($Cfg -and $Cfg.manifest_name) { [string]$Cfg.manifest_name } else { 'spec_manifest.json' }
    $isManifest = ($AssetName -eq $manifestName)
    $suffix = if ($isManifest) { ('?t=' + [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()) } else { '' }

    if (-not [string]::IsNullOrWhiteSpace($override)) {
        $trimmed = $override.Trim()
        if ($trimmed.StartsWith('file://', [StringComparison]::OrdinalIgnoreCase)) {
            $urls.Add($trimmed.TrimEnd('/') + '/' + $AssetName)
        } elseif (Test-Path -LiteralPath $trimmed -PathType Container) {
            $urls.Add(([Uri](Join-Path $trimmed $AssetName)).AbsoluteUri)
        } else {
            $urls.Add($trimmed.TrimEnd('/') + '/' + [Uri]::EscapeDataString($AssetName) + $suffix)
        }
        return ,$urls
    }
    if ($null -eq $Cfg -or [string]::IsNullOrWhiteSpace([string]$Cfg.repo)) { return ,$urls }

    $repo = ([string]$Cfg.repo).Trim().Trim('/')
    $branch = if ($Cfg.cdn_branch) { [string]$Cfg.cdn_branch } else { 'main' }
    $cpath = if ($Cfg.cdn_path) { ([string]$Cfg.cdn_path).Trim('/') } else { 'dist' }
    $tag = if ($Cfg.release_tag) { [string]$Cfg.release_tag } else { 'latest' }

    $rawUrl = if ($tag -eq 'latest') {
        "https://github.com/$repo/releases/latest/download/" + [Uri]::EscapeDataString($AssetName) + $suffix
    } else {
        "https://github.com/$repo/releases/download/$tag/" + [Uri]::EscapeDataString($AssetName) + $suffix
    }

    $cdnUrls = New-Object System.Collections.Generic.List[string]
    if ($Cfg.cdn_bases) {
        foreach ($tpl in @($Cfg.cdn_bases)) {
            $b = ([string]$tpl).Replace('{repo}', $repo).Replace('{branch}', $branch).Replace('{path}', $cpath).TrimEnd('/')
            if (-not [string]::IsNullOrWhiteSpace($b)) {
                $cdnUrls.Add($b + '/' + [Uri]::EscapeDataString($AssetName) + $suffix)
            }
        }
    }

    $mirrors = if ($Cfg.mirrors) { @($Cfg.mirrors) } else { @('', 'https://ghfast.top/', 'https://gh-proxy.com/') }
    $urls.Add($rawUrl)
    foreach ($cu in $cdnUrls) { $urls.Add($cu) }
    foreach ($m in $mirrors) {
        $prefix = [string]$m
        if ([string]::IsNullOrWhiteSpace($prefix)) { continue }
        $urls.Add($prefix.TrimEnd('/') + '/' + $rawUrl)
    }
    return ,$urls
}

function Get-MirrorLabel([string]$Url) {
    if ($Url.StartsWith('file://', [StringComparison]::OrdinalIgnoreCase)) { return '本地更新源' }
    if ($Url -match '^https?://([^/]+)/') {
        $h = $Matches[1]
        if ($h -eq 'github.com') { return 'GitHub 直连' }
        if ($h -like '*.jsdelivr.net') { return ("jsDelivr CDN ($h)") }
        return ("加速镜像 $h")
    }
    return '更新源'
}

$script:PreferredIdx = -1

function Download-WithMirrors([object]$Cfg, [string]$AssetName, [string]$OutFile, [bool]$ShowProgress = $false) {
    $urls = Build-CandidateUrls $Cfg $AssetName
    if ($urls.Count -eq 0) { return $false }

    $order = New-Object System.Collections.Generic.List[int]
    if ($script:PreferredIdx -ge 0 -and $script:PreferredIdx -lt $urls.Count) {
        $order.Add($script:PreferredIdx)
    }
    for ($i = 0; $i -lt $urls.Count; $i++) {
        if (-not $order.Contains($i)) { $order.Add($i) }
    }

    foreach ($idx in $order) {
        $u = $urls[$idx]
        $label = Get-MirrorLabel $u
        if ($ShowProgress) {
            Write-Host ("  [线路] 正在尝试 " + $label + " ……") -ForegroundColor Gray
        }
        try {
            if ($u.StartsWith('file://', [StringComparison]::OrdinalIgnoreCase)) {
                $localPath = ([Uri]$u).LocalPath
                if (Test-Path -LiteralPath $localPath -PathType Leaf) {
                    Copy-Item -LiteralPath $localPath -Destination $OutFile -Force
                    $script:PreferredIdx = $idx
                    return $true
                }
                continue
            }
            $req = [Net.HttpWebRequest]::Create($u)
            $req.Method = 'GET'
            $req.Timeout = 8000
            $req.ReadWriteTimeout = 15000
            $req.AllowAutoRedirect = $true
            $req.UserAgent = 'DefiladeSpectatorUpdater/1.0'
            $resp = $req.GetResponse()
            try {
                $total = $resp.ContentLength
                $inStream = $resp.GetResponseStream()
                $inStream.ReadTimeout = 15000
                $outStream = [IO.File]::Create($OutFile)
                $sw = [Diagnostics.Stopwatch]::StartNew()
                $lastMs = -500
                $done = [int64]0
                try {
                    $buf = New-Object byte[] 65536
                    while (($n = $inStream.Read($buf, 0, $buf.Length)) -gt 0) {
                        $outStream.Write($buf, 0, $n)
                        $done += $n
                        if ($ShowProgress -and ($sw.ElapsedMilliseconds - $lastMs -ge 350)) {
                            $lastMs = $sw.ElapsedMilliseconds
                            $sec = [Math]::Max(0.1, $sw.Elapsed.TotalSeconds)
                            $kbps = [int](($done / 1024.0) / $sec)
                            if ($total -gt 0) {
                                $pct = [int][Math]::Min(100, [Math]::Floor(($done * 100.0) / $total))
                                Write-Host ("`r  进度:{0,3}% {1:N1}/{2:N1}MB {3}KB/s   " -f $pct, ($done / 1MB), ($total / 1MB), $kbps) -NoNewline -ForegroundColor Gray
                            } else {
                                Write-Host ("`r  已下载:{0:N1}MB {1}KB/s   " -f ($done / 1MB), $kbps) -NoNewline -ForegroundColor Gray
                            }
                        }
                    }
                    if ($ShowProgress -and $done -gt 0) {
                        $sec = [Math]::Max(0.1, $sw.Elapsed.TotalSeconds)
                        $kbps = [int](($done / 1024.0) / $sec)
                        Write-Host ("`r  下载完成:{0:N1}MB ({1}KB/s)      " -f ($done / 1MB), $kbps) -ForegroundColor Gray
                    }
                } finally {
                    $outStream.Dispose()
                    $inStream.Dispose()
                }
            } finally {
                $resp.Close()
            }
            if ((Test-Path -LiteralPath $OutFile -PathType Leaf) -and (Get-Item -LiteralPath $OutFile).Length -gt 0) {
                $script:PreferredIdx = $idx
                return $true
            }
        } catch {
            if ($ShowProgress) {
                Write-Host ''
                Write-Host ("  [切换] " + $label + " 失败或超时，尝试下一条线路……") -ForegroundColor Yellow
            }
            if (Test-Path -LiteralPath $OutFile -PathType Leaf) {
                Remove-Item -LiteralPath $OutFile -Force -ErrorAction SilentlyContinue
            }
        }
    }
    return $false
}

try {
    if (-not (Test-DefiladeDir $GameDir)) {
        $GameDir = Find-GameDirFallback
    }
    if ([string]::IsNullOrWhiteSpace($GameDir)) {
        throw '未找到 Defilade.exe，请将更新脚本放入游戏目录，或传入 -GameDir 参数。'
    }

    $cfgPath = Join-Path $GameDir 'Defilade-spectator\spec_update_config.json'
    if (-not (Test-Path -LiteralPath $cfgPath -PathType Leaf)) {
        $cfgPath = Join-Path $GameDir 'Spectator\Defilade-spectator\spec_update_config.json'
    }
    if (-not (Test-Path -LiteralPath $cfgPath -PathType Leaf)) {
        $cfgPath = Join-Path $PSScriptRoot 'spec_update_config.json'
    }
    $cfg = Load-JsonFile $cfgPath
    $instPath = Join-Path $GameDir 'Defilade-spectator\spec_installed.json'
    if (-not (Test-Path -LiteralPath $instPath -PathType Leaf)) {
        $instPath = Join-Path $GameDir 'Spectator\Defilade-spectator\spec_installed.json'
    }
    $inst = Load-JsonFile $instPath

    $hasSource = (-not [string]::IsNullOrWhiteSpace($BaseUrlOverride)) -or (-not [string]::IsNullOrWhiteSpace($env:DEFILADE_SPEC_UPDATE_URL)) -or ($null -ne $cfg -and -not [string]::IsNullOrWhiteSpace([string]$cfg.repo))
    if (-not $hasSource) {
        Write-Host '============================================================' -ForegroundColor Yellow
        Write-Host '  尚未配置观战 Mod 在线更新仓库地址！' -ForegroundColor Yellow
        Write-Host '============================================================' -ForegroundColor Yellow
        Write-Host ("请编辑：" + $cfgPath) -ForegroundColor Cyan
        Write-Host '将 "repo" 填写为你的 GitHub 仓库（例如 "yourname/defilade-spectator-mod"），' -ForegroundColor Gray
        Write-Host '并将打包工具生成的 dist\ 内文件发布到 GitHub Releases (latest) 或 main/dist 分支。' -ForegroundColor Gray
        Write-Host '本地测试可设置环境变量：set DEFILADE_SPEC_UPDATE_URL=D:\你的\dist' -ForegroundColor DarkGray
        exit 2
    }

    $manifestName = if ($cfg -and $cfg.manifest_name) { [string]$cfg.manifest_name } else { 'spec_manifest.json' }
    $pkgKey = if ($cfg -and $cfg.package_key) { [string]$cfg.package_key } else { 'spectator_bundle' }

    $tempBase = Get-SafeTempBase $GameDir
    $tmpDir = Join-Path $tempBase ('defilade-spec-upd-' + [Guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory -Path $tmpDir -Force | Out-Null
    try {
        Write-Host '正在检查观战指挥 Mod 最新版本 (by RyanGevin)……' -ForegroundColor Cyan
        $mfPath = Join-Path $tmpDir $manifestName
        if (-not (Download-WithMirrors $cfg $manifestName $mfPath $false)) {
            Write-Host '  [提示] 无法连接到更新服务器（可能离线或网络受限）。' -ForegroundColor Yellow
            exit 2
        }
        $mf = Load-JsonFile $mfPath
        if ($null -eq $mf -or $null -eq $mf.packages) {
            throw '云端清单格式无效，缺少 packages 字段。'
        }

        $remoteVer = [string]$mf.version
        $remoteStamp = [string]$mf.build_stamp
        $remoteRel = [string]$mf.released_at
        $localVer = if ($inst) { [string]$inst.version } else { '' }
        $localStamp = if ($inst) { [string]$inst.build_stamp } else { '' }
        $localRel = if ($inst) { [string]$inst.released_at } else { '' }

        $needUpdate = ($localVer -eq '') -or ($remoteVer -ne $localVer) -or ($remoteStamp -ne $localStamp) -or ($remoteRel -gt $localRel)
        if (-not $needUpdate) {
            Write-Host ("当前已是最新版本：$localVer ($localStamp)，无需更新。") -ForegroundColor Green
            exit 0
        }

        Write-Host ''
        Write-Host ("发现新版本：$remoteVer ($remoteStamp)  [当前：$localVer]") -ForegroundColor Green
        if ($mf.game_version) {
            Write-Host ("适用游戏版本：" + [string]$mf.game_version) -ForegroundColor Gray
        }
        if ($mf.changelog) {
            Write-Host '更新说明：' -ForegroundColor Cyan
            foreach ($line in @($mf.changelog)) {
                Write-Host ("  - " + [string]$line) -ForegroundColor White
            }
        }
        if ($CheckOnly) { exit 2 }

        if (-not $AutoInstall -and [Environment]::UserInteractive -and -not [Console]::IsInputRedirected) {
            Write-Host ''
            $ans = Read-Host '是否立即下载并安装更新？[Y/n]'
            if ($ans -and -not ($ans -match '^(?i:y|yes)$')) {
                Write-Host '已取消更新。' -ForegroundColor Yellow
                exit 0
            }
        }

        $exePath = Join-Path $GameDir 'Defilade.exe'
        if (Get-Process -Name Defilade -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $exePath }) {
            throw '检测到游戏正在运行，请先彻底退出 Defilade 后再执行更新。'
        }

        $pkgInfo = $mf.packages.$pkgKey
        if ($null -eq $pkgInfo) {
            $firstProp = ($mf.packages.PSObject.Properties | Select-Object -First 1)
            if ($firstProp) { $pkgInfo = $firstProp.Value }
        }
        if ($null -eq $pkgInfo) {
            throw ("云端清单未包含更新包：" + $pkgKey)
        }

        $fname = [string]$pkgInfo.filename
        $expHash = ([string]$pkgInfo.sha256).ToUpperInvariant()
        $zipOut = Join-Path $tmpDir $fname
        Write-Host ("正在下载更新包：$fname ……") -ForegroundColor Cyan
        if (-not (Download-WithMirrors $cfg $fname $zipOut $true)) {
            throw ("下载更新包失败：" + $fname)
        }
        $gotHash = Get-FileSha256 $zipOut
        if ($expHash -and ($gotHash -ne $expHash)) {
            throw ("SHA-256 校验失败（期望 $expHash，实际 $gotHash），已中止安装。")
        }
        Write-Host '  [校验通过] SHA-256 匹配，正在解压安装……' -ForegroundColor Green

        $extDir = Join-Path $tmpDir 'extract'
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        [System.IO.Compression.ZipFile]::ExtractToDirectory($zipOut, $extDir, [Text.Encoding]::UTF8)

        # 保留用户自定义仓库配置，防止更新包空模板覆盖掉 repo
        $savedRepo = if ($cfg -and $cfg.repo) { [string]$cfg.repo } else { '' }
        $savedTag = if ($cfg -and $cfg.release_tag) { [string]$cfg.release_tag } else { '' }
        $savedBranch = if ($cfg -and $cfg.cdn_branch) { [string]$cfg.cdn_branch } else { '' }

        $instPs1 = Get-ChildItem -LiteralPath $extDir -Recurse -Filter 'install_mod.ps1' | Select-Object -First 1
        if ($instPs1) {
            & powershell.exe -STA -NoLogo -NoProfile -ExecutionPolicy Bypass -File $instPs1.FullName -Action Update -GameDir $GameDir -Silent | Out-Host
            if ($LASTEXITCODE -ne 0) { throw '执行安装包升级流程失败。' }
        } else {
            $srcRoot = $extDir
            $subMod = Get-ChildItem -LiteralPath $extDir -Directory | Where-Object {
                Test-Path -LiteralPath (Join-Path $_.FullName 'Defilade-spectator\spectator_hud.gd') -PathType Leaf
            } | Select-Object -First 1
            if ($subMod) { $srcRoot = $subMod.FullName }
            Copy-Item -Path (Join-Path $srcRoot '*') -Destination $GameDir -Recurse -Force
        }

        # 如新包的 spec_update_config.json 为空而旧配置填了 repo，则写回旧配置
        $newCfgPath = Join-Path $GameDir 'Defilade-spectator\spec_update_config.json'
        $newCfg = Load-JsonFile $newCfgPath
        if ($savedRepo -and $newCfg -and [string]::IsNullOrWhiteSpace([string]$newCfg.repo)) {
            $newCfg.repo = $savedRepo
            if ($savedTag) { $newCfg.release_tag = $savedTag }
            if ($savedBranch) { $newCfg.cdn_branch = $savedBranch }
            ($newCfg | ConvertTo-Json -Depth 5) | Set-Content -LiteralPath $newCfgPath -Encoding UTF8
        }

        Write-Host ''
        Write-Host '============================================================' -ForegroundColor Green
        Write-Host ("  更新成功！已升级至 $remoteVer ($remoteStamp)") -ForegroundColor Green
        Write-Host '============================================================' -ForegroundColor Green
        exit 0
    } finally {
        if (Test-Path -LiteralPath $tmpDir) {
            Remove-Item -LiteralPath $tmpDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}
catch {
    Write-Host ('[更新失败] ' + $_.Exception.Message) -ForegroundColor Red
    exit 1
}
