# =====================================================================
#  下载并静默安装 Python 3 —— 由「一键安装.bat」在找不到可用 Python 时调用。
#
#  设计口径：
#   * 先试 winget（Win10 22H2 / Win11 自带，微软源，最省事）；
#     不行再直接下载官方安装包（华为云 → npmmirror → python.org 依次回退）。
#   * 用户级安装（InstallAllUsers=0），**不需要管理员权限**，装到
#     %LOCALAPPDATA%\Programs\Python\Python3xx，不动系统目录。
#   * 下载走两条路：curl.exe 失败（公司代理/被墙）就换 Invoke-WebRequest
#     —— 后者默认使用系统（WinINET）代理，两者覆盖面不同。
#   * 装完不依赖 PATH：把找到的 python.exe 绝对路径写进最后一行
#     `PYTHON=<路径>`，由 _python_cmd.bat 再按安装目录探测一次。
#   * 全过程写入 <仓库根>\.xxmz-install.log（脚本自己双写，不用 transcript），
#     失败时请把这个文件发出来即可定位。
#   * 调试开关：设 XXMZ_PY_DRYRUN=1 只下载校验、不真正安装。
#
#  退出码：0 = 已有一个可用的（或本次装好），1 = 失败（附原因）
# =====================================================================
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch { }

$Root = Split-Path -Parent $PSScriptRoot
$Log  = Join-Path $Root '.xxmz-install.log'

function Say([string]$m) {
    Write-Host $m
    try { Add-Content -LiteralPath $Log -Value $m -Encoding UTF8 } catch { }
}

function Start-Log {
    try {
        # 头部信息：排查时最需要的就是这几行
        $lines = @(
            '',
            '==================================================================',
            (" 时间   : " + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')),
            (" 主机   : " + $env:COMPUTERNAME + "  用户: " + $env:USERNAME),
            (" 系统   : " + [Environment]::OSVersion.VersionString + "  " + $env:PROCESSOR_ARCHITECTURE),
            (" PowerShell: " + $PSVersionTable.PSVersion),
            (" 代理   : HTTP_PROXY=" + $env:HTTP_PROXY + "  HTTPS_PROXY=" + $env:HTTPS_PROXY),
            '=================================================================='
        )
        Add-Content -LiteralPath $Log -Value $lines -Encoding UTF8
    } catch { }
}

function Stop-Log { }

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

function Test-Installer([string]$dest) {
    if (-not (Test-Path $dest)) { return $false }
    if ((Get-Item $dest).Length -lt 20MB) { return $false }
    # 必须是 PE 可执行文件（MZ 头），防止镜像返回 HTML 错误页
    try {
        $fs = [IO.File]::OpenRead($dest)
        $head = New-Object byte[] 2
        [void]$fs.Read($head, 0, 2)
        $fs.Close()
    } catch { return $false }
    return ($head[0] -eq 0x4D -and $head[1] -eq 0x5A)
}

function Download-File([string]$url, [string]$dest) {
    Remove-Item -LiteralPath $dest -Force -ErrorAction SilentlyContinue

    # 路线一：curl.exe（快，但默认不走 IE/系统代理）
    $curl = Get-Command curl.exe -ErrorAction SilentlyContinue
    if ($curl) {
        try {
            # --ssl-no-revoke: 部分机器 schannel 吊销检查会直接失败
            & $curl.Source -L --ssl-no-revoke --fail --retry 1 --connect-timeout 20 --max-time 600 -s -o $dest $url
            if ((Test-Installer $dest)) { return $true }
            Say "        curl 没拿到完整文件，改用系统代理下载再试。"
        } catch { Say "        curl 出错：$($_.Exception.Message)" }
    }

    # 路线二：Invoke-WebRequest（默认使用系统代理）
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest -Uri $url -OutFile $dest -UseBasicParsing -TimeoutSec 600
    } catch {
        Say "        Invoke-WebRequest 失败：$($_.Exception.Message)"
    }
    if (Test-Installer $dest) { return $true }

    Remove-Item -LiteralPath $dest -Force -ErrorAction SilentlyContinue
    return $false
}

function Try-Winget {
    $wg = Get-Command winget -ErrorAction SilentlyContinue
    if (-not $wg) { Say "  未安装 winget，跳过。"; return $null }
    Say "  尝试用 winget 安装（微软源）..."
    try {
        & $wg.Source install --id Python.Python.3.12 -e --silent --scope user `
            --accept-package-agreements --accept-source-agreements 2>&1 |
            ForEach-Object { Say "    $_" }
        Say "  winget 退出码：$LASTEXITCODE"
    } catch { Say "  winget 调用失败：$($_.Exception.Message)" }
    return (Find-Python)
}

function Show-ManualHelp {
    Say ""
    Say "  请手动安装（三步，2 分钟）："
    Say "    1) 下载安装包（任选其一，第二个是国内镜像，通常更快）："
    Say "       https://www.python.org/ftp/python/3.12.10/python-3.12.10-amd64.exe"
    Say "       https://mirrors.huaweicloud.com/python/3.12.10/python-3.12.10-amd64.exe"
    Say "    2) 双击安装包，**第一步就勾选**  Add python.exe to PATH ，然后 Install Now"
    Say "    3) 关掉所有命令行窗口，回来再双击「一键安装.bat」（会自动认出新装的 Python）"
    Say ""
}

Start-Log
try {
    $have = Find-Python
    if ($have) {
        Say "  已存在可用的 Python $($have.Ver)：$($have.Path)"
        Say "PYTHON=$($have.Path)"
        Stop-Log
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

    Say "  未找到可用的 Python 3，开始自动安装。"
    Say "  目标：Python $($versions[0])  $arch  （用户级安装，不需要管理员权限，约 27 MB）"
    Say "  日志：$Log"

    # ---- 方案一：winget ----
    $viaWinget = Try-Winget
    if ($viaWinget) {
        Say "  winget 装好了：Python $($viaWinget.Ver)"
        Say "PYTHON=$($viaWinget.Path)"
        Stop-Log
        exit 0
    }

    # ---- 方案二：直接下载官方安装包 ----
    $dest = Join-Path $env:TEMP ("xxmz-python-setup-" + [Guid]::NewGuid().ToString('N').Substring(0, 8) + ".exe")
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
        Say ""
        Say "[错误] 安装包下载失败：winget 和三个下载源都没成功。"
        Say "       日志里能看到每一步的具体报错：$Log"
        Show-ManualHelp
        Stop-Log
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
        Stop-Log
        exit 0
    }

    Say "  正在安装（约 1-2 分钟，请不要关闭窗口）..."
    $p = Start-Process -FilePath $dest -ArgumentList $installArgs -Wait -PassThru
    $code = $p.ExitCode
    Remove-Item -LiteralPath $dest -Force -ErrorAction SilentlyContinue
    Say "  安装程序退出码：$code（0 = 成功；3010 = 成功但需重启）"

    $found = Find-Python
    if ($found) {
        Say "  安装完成：Python $($found.Ver)"
        Say "PYTHON=$($found.Path)"
        Stop-Log
        exit 0
    }

    Say ""
    Say "[错误] 安装程序跑完了，但没在常见位置找到 python.exe（可能被安全软件拦下）。"
    Say "       日志：$Log"
    Show-ManualHelp
    Stop-Log
    exit 1
}
catch {
    Say ""
    Say "[错误] 自动安装过程异常：$($_.Exception.Message)"
    Say "       日志：$Log"
    Show-ManualHelp
    Stop-Log
    exit 1
}
finally {
    Stop-Log
}
