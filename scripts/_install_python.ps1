# =====================================================================
#  下载并静默安装 Python 3 —— 由「一键安装.bat」在找不到可用 Python 时调用。
#
#  设计口径：
#   * 用户级安装（InstallAllUsers=0），**不需要管理员权限**，装到
#     %LOCALAPPDATA%\Programs\Python\Python3xx，不动系统目录。
#   * 装完不依赖 PATH：把找到的 python.exe 绝对路径写进最后一行
#     `PYTHON=<路径>`，由 _python_cmd.bat 的「扫描安装目录」再探测一次
#     （当前 cmd 窗口的 PATH 是启动时快照，装完也不会变）。
#   * 官方站常被墙/很慢，所以先试国内镜像（华为云 → npmmirror → 官方）。
#   * 调试开关：设 XXMZ_PY_DRYRUN=1 只下载校验、不真正安装。
#
#  退出码：0 = 已有一个可用的（或本次装好），1 = 失败（附原因）
# =====================================================================
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch { }

$Script:Installer = $null

function Say([string]$m) { Write-Host $m }

function Get-PyVer([string]$exe) {
    try {
        $out = & $exe -c "import sys;v=sys.version_info;print(str(v[0])+'.'+str(v[1])+'.'+str(v[2]))" 2>$null
        if ($LASTEXITCODE -eq 0 -and $out) { return ([string]$out).Trim() }
    } catch { }
    return $null
}

function Find-Python {
    $roots = @(
        "$env:LOCALAPPDATA\Programs\Python",
        "$env:ProgramFiles\Python",
        "${env:ProgramFiles(x86)}\Python"
    )
    foreach ($root in $roots) {
        if (-not (Test-Path $root)) { continue }
        $dirs = Get-ChildItem -LiteralPath $root -Directory -Filter 'Python3*' -ErrorAction SilentlyContinue |
                Sort-Object Name -Descending
        foreach ($d in $dirs) {
            $exe = Join-Path $d.FullName 'python.exe'
            if (-not (Test-Path $exe)) { continue }
            $v = Get-PyVer $exe
            if ($v -and $v.StartsWith('3.')) { return @{ Path = $exe; Ver = $v } }
        }
    }
    return $null
}

function Download-File([string]$url, [string]$dest) {
    Remove-Item -LiteralPath $dest -Force -ErrorAction SilentlyContinue
    $curl = Get-Command curl.exe -ErrorAction SilentlyContinue
    if ($curl) {
        # --ssl-no-revoke: 有些机器上 schannel 吊销检查会直接失败
        & $curl.Source -L --ssl-no-revoke --fail --retry 1 --connect-timeout 20 --max-time 900 -# -o $dest $url
    } else {
        try {
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            Invoke-WebRequest -Uri $url -OutFile $dest -UseBasicParsing -TimeoutSec 900
        } catch { return $false }
    }
    if (-not (Test-Path $dest)) { return $false }
    if ((Get-Item $dest).Length -lt 20MB) {
        Remove-Item -LiteralPath $dest -Force -ErrorAction SilentlyContinue
        return $false
    }
    # 必须是 PE 可执行文件（MZ 头），防止镜像返回 HTML 错误页
    $fs = [IO.File]::OpenRead($dest)
    $head = New-Object byte[] 2
    [void]$fs.Read($head, 0, 2)
    $fs.Close()
    if (-not ($head[0] -eq 0x4D -and $head[1] -eq 0x5A)) {
        Remove-Item -LiteralPath $dest -Force -ErrorAction SilentlyContinue
        return $false
    }
    return $true
}

try {
    $have = Find-Python
    if ($have) {
        Say "  已存在可用的 Python $($have.Ver)：$($have.Path)"
        Say "PYTHON=$($have.Path)"
        exit 0
    }

    $arch = switch ("$env:PROCESSOR_ARCHITECTURE") {
        'ARM64' { 'arm64' }
        'x86'   { 'win32' }
        default { 'amd64' }
    }
    # 3.12 是当前依赖（asyncpg / numpy / pgvector）轮子最齐的一版
    $versions = @('3.12.10', '3.12.9', '3.12.8')
    $mirrors = @(
        'https://mirrors.huaweicloud.com/python/{0}/python-{0}-{1}.exe',
        'https://registry.npmmirror.com/-/binary/python/{0}/python-{0}-{1}.exe',
        'https://www.python.org/ftp/python/{0}/python-{0}-{1}.exe'
    )

    Say "  未找到可用的 Python 3，开始自动下载安装（用户级，不需要管理员权限）。"
    Say "  目标：Python $($versions[0])  $arch  安装包约 27 MB"

    $dest = Join-Path $env:TEMP ("xxmz-python-setup-" + [Guid]::NewGuid().ToString('N').Substring(0, 8) + ".exe")
    $Script:Installer = $dest
    $got = $false
    foreach ($v in $versions) {
        foreach ($m in $mirrors) {
            $url = ($m -f $v, $arch)
            Say "  下载：$url"
            if (Download-File $url $dest) { $got = $true; break }
            Say "        这个源不行，换下一个。"
        }
        if ($got) { break }
    }

    if (-not $got) {
        Say "[错误] 安装包下载失败：三个源都没能拿到完整的安装程序。"
        Say "       请检查网络/代理后重试，或手动安装："
        Say "       https://www.python.org/downloads/windows/   （安装时务必勾选 Add python.exe to PATH）"
        exit 1
    }
    Say "  下载完成：$([math]::Round((Get-Item $dest).Length / 1MB, 1)) MB"

    $installArgs = @(
        '/quiet',
        'InstallAllUsers=0',
        'PrependPath=1',
        'Include_pip=1',
        'Include_test=0',
        'Include_launcher=0',
        'Include_doc=0',
        'Include_tcltk=0',
        'Shortcuts=0'
    )

    if ("$env:XXMZ_PY_DRYRUN" -eq '1') {
        Say "  [dry-run] 不安装。将执行的命令："
        Say "  $dest $($installArgs -join ' ')"
        Say "PYTHON="
        exit 0
    }

    Say "  正在安装（约 1-2 分钟，请不要关闭窗口）..."
    $p = Start-Process -FilePath $dest -ArgumentList $installArgs -Wait -PassThru
    $code = $p.ExitCode
    Remove-Item -LiteralPath $dest -Force -ErrorAction SilentlyContinue

    if ($code -ne 0 -and $code -ne 3010) {
        Say "[警告] 安装程序返回 $code（0 才是成功；3010 = 成功但需重启，也算成功）。"
    }

    $found = Find-Python
    if ($found) {
        Say "  安装完成：Python $($found.Ver)"
        Say "PYTHON=$($found.Path)"
        exit 0
    }

    Say "[错误] 安装程序跑完了，但没有在常见位置找到 python.exe。"
    Say "       可能被安全软件拦下了。手动安装： https://www.python.org/downloads/windows/"
    Say "       安装时务必勾选「Add python.exe to PATH」，装完再点一次「一键安装」。"
    exit 1
}
finally {
    # 兜底清理，避免在 %TEMP% 留 27 MB 垃圾
    if ($Script:Installer -and (Test-Path $Script:Installer)) {
        Remove-Item -LiteralPath $Script:Installer -Force -ErrorAction SilentlyContinue
    }
}
