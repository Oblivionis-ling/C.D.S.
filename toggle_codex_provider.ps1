#requires -Version 5.1
<#
.SYNOPSIS
    Codex 提供方一键切换：DeepSeek <-> ChatGPT Plus (GPT)

.DESCRIPTION
    通过替换 %USERPROFILE%\.codex\config.toml 在 DeepSeek 与 ChatGPT Plus (GPT) 之间一键切换。

    切换规则：
    - 切到 DeepSeek：使用 config.deepseek.toml 模板，自动填入 API Key
    - 切回 GPT：使用 config.gptplus.toml 模板（安装 DeepSeek 前的原始 GPT 配置）
    - 每次切换前自动备份当前配置到 %USERPROFILE%\.codex\backup-toggle\
    - API Key 首次自动从现有配置提取，之后保存在 %USERPROFILE%\.codex\deepseek_api_key.txt

    切换完成后请完全退出并重新打开 Codex 客户端（或新开 CLI）才会生效。

.PARAMETER Action
    toggle   - 自动切换到当前相反的模式（默认）
    deepseek - 强制切换到 DeepSeek
    gpt      - 强制切回 ChatGPT Plus (GPT)
    status   - 只显示当前状态，不做任何修改

.EXAMPLE
    .\toggle_codex_provider.ps1
    .\toggle_codex_provider.ps1 -Action status
    .\toggle_codex_provider.ps1 -Action deepseek

.NOTES
    模板文件（与本脚本同目录）：
    config.gptplus.toml    GPT 模式配置
    config.deepseek.toml   DeepSeek 模式配置（API Key 用占位符 __DEEPSEEK_API_KEY__）
#>
[CmdletBinding()]
param(
    [ValidateSet('toggle', 'deepseek', 'gpt', 'status')]
    [string]$Action = 'toggle'
)

$ErrorActionPreference = 'Stop'
$utf8 = [System.Text.UTF8Encoding]::new($false)
try { [Console]::OutputEncoding = $utf8 } catch { }

$ScriptDir   = Split-Path -Parent $MyInvocation.MyCommand.Path
$ConfigDir   = Join-Path $env:USERPROFILE '.codex'
$ConfigPath  = Join-Path $ConfigDir 'config.toml'
$GptTemplate = Join-Path $ScriptDir 'config.gptplus.toml'
$DsTemplate  = Join-Path $ScriptDir 'config.deepseek.toml'
$BackupDir   = Join-Path $ConfigDir 'backup-toggle'
$KeyFile     = Join-Path $ConfigDir 'deepseek_api_key.txt'
$ModelsJson  = Join-Path $ConfigDir 'models.json'
$BundledModels = Join-Path $ScriptDir 'models.json'
$KeyPlaceholder    = '__DEEPSEEK_API_KEY__'
$ModelsPlaceholder = '__MODELS_JSON_PATH__'

function Write-Step([string]$Message) { Write-Host "==> $Message" -ForegroundColor Cyan }
function Write-Ok([string]$Message)   { Write-Host "    OK  $Message" -ForegroundColor Green }
function Write-Warn([string]$Message) { Write-Host "    注意 $Message" -ForegroundColor Yellow }
function Write-Fail([string]$Message) { Write-Host "    错误 $Message" -ForegroundColor Red }

function Get-CurrentMode {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return 'none' }
    $lines = Get-Content -LiteralPath $Path
    $sectionStart = $lines.Count
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -match '^\s*\[') { $sectionStart = $i; break }
    }
    for ($i = 0; $i -lt $sectionStart; $i++) {
        if ($lines[$i] -match '^\s*model_provider\s*=\s*"([^"]+)"') {
            $value = $matches[1].ToLowerInvariant()
            if ($value -eq 'deepseek') { return 'deepseek' }
            if ($value -eq 'chatgpt-http' -or $value -eq 'chatgpt_http' -or $value -eq 'chatgpt' -or $value -eq 'openai') { return 'gpt' }
            return $value
        }
    }
    return 'unknown'
}

function Get-DeepSeekKey {
    if (Test-Path -LiteralPath $KeyFile) {
        $key = (Get-Content -LiteralPath $KeyFile -Raw).Trim()
        if ($key) { return $key }
    }
    if (Test-Path -LiteralPath $ConfigPath) {
        $raw = Get-Content -LiteralPath $ConfigPath -Raw
        $m = [regex]::Match($raw, 'experimental_bearer_token\s*=\s*"([^"]+)"')
        if ($m.Success -and $m.Groups[1].Value) { return $m.Groups[1].Value }
    }
    return $null
}

function Get-MaskedKey([string]$Key) {
    if ([string]::IsNullOrEmpty($Key)) { return '(空)' }
    if ($Key.Length -le 8) { return '****' }
    return $Key.Substring(0, 6) + '****' + $Key.Substring($Key.Length - 2)
}

function ConvertTo-DeviceConfig {
    param([string]$Content)
    # 1) 占位符 -> 当前设备的用户目录
    $Content = $Content.Replace('__USERPROFILE__', $env:USERPROFILE)
    # 2) 兼容旧模板里写死的用户目录（如 C:\Users\xxx）
    $m = [regex]::Match($Content, '(?i)[a-z]:\\users\\[^\\]+')
    if ($m.Success) {
        $pattern = '(?i)' + [regex]::Escape($m.Value)
        $Content = [regex]::Replace($Content, $pattern, $env:USERPROFILE)
    }
    return $Content
}

function ConvertTo-CanonicalProviderId {
    param([string]$Content)
    # GPT history is keyed by provider ID. Keep the hyphenated ID used by
    # existing Codex records, while accepting the legacy underscore alias.
    $Content = [regex]::Replace(
        $Content,
        '(?m)(^\s*model_provider\s*=\s*")chatgpt_http(")',
        '$1chatgpt-http$2'
    )
    return [regex]::Replace(
        $Content,
        '(?m)(^\s*\[model_providers\.)chatgpt_http(\])',
        '$1chatgpt-http$2'
    )
}

function ConvertTo-CanonicalTemplate {
    param([string]$Content)
    # 把当前设备的用户目录还原为占位符，保证模板不依赖任何具体设备
    $pattern = '(?i)' + [regex]::Escape($env:USERPROFILE) + '(?=\\|''|"|$)'
    $Content = [regex]::Replace($Content, $pattern, '__USERPROFILE__')
    return ConvertTo-CanonicalProviderId -Content $Content
}

function Backup-Config {
    param([string]$CurrentMode)
    if (-not (Test-Path -LiteralPath $ConfigPath)) { return }
    New-Item -ItemType Directory -Force -Path $BackupDir | Out-Null
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $dest = Join-Path $BackupDir ("config.{0}-{1}.toml" -f $CurrentMode, $stamp)
    Copy-Item -LiteralPath $ConfigPath -Destination $dest
    Copy-Item -LiteralPath $ConfigPath -Destination (Join-Path $BackupDir 'config.previous.toml') -Force
    Write-Ok "已备份当前配置: $dest"
}

function Test-Toml {
    param([string]$Path)
    $raw = Get-Content -LiteralPath $Path -Raw
    if ([string]::IsNullOrWhiteSpace($raw)) {
        Write-Fail "配置文件为空。"
        return $false
    }
    $openCount  = ([regex]::Matches($raw, '\[')).Count
    $closeCount = ([regex]::Matches($raw, '\]')).Count
    if ($openCount -ne $closeCount) {
        Write-Fail ("TOML 结构校验失败：方括号不配对（[ {0} 个 / ] {1} 个）。" -f $openCount, $closeCount)
        return $false
    }
    foreach ($line in ($raw -split "`r?`n")) {
        if ($line -match '^\s*\[.*[^\]]$') {
            Write-Fail "TOML 结构校验失败：存在未闭合的 section：$line"
            return $false
        }
    }
    return $true
}

function Sync-TemplateFromLiveConfig {
    param([string]$CurrentMode)
    if (-not (Test-Path -LiteralPath $ConfigPath)) { return }
    $raw = Get-Content -LiteralPath $ConfigPath -Raw
    if ($CurrentMode -eq 'gpt') {
        $raw = ConvertTo-CanonicalTemplate $raw
        [System.IO.File]::WriteAllText($GptTemplate, $raw.TrimEnd() + "`r`n", $utf8)
        Write-Ok "已把当前 GPT 配置同步回模板 config.gptplus.toml（保留最近改动）"
    } elseif ($CurrentMode -eq 'deepseek') {
        $key = Get-DeepSeekKey
        if ($key) {
            $raw = $raw.Replace($key, $KeyPlaceholder)
            [System.IO.File]::WriteAllText($KeyFile, $key.Trim() + "`r`n", $utf8)
            Write-Ok "已把 DeepSeek API Key 保存到 $KeyFile（下次切换无需再输入）"
        }
        $raw = [regex]::Replace($raw, 'model_catalog_json\s*=\s*"[^"]*"', "model_catalog_json = ""$ModelsPlaceholder""")
        $raw = ConvertTo-CanonicalTemplate $raw
        [System.IO.File]::WriteAllText($DsTemplate, $raw.TrimEnd() + "`r`n", $utf8)
        Write-Ok "已把当前 DeepSeek 配置同步回模板 config.deepseek.toml（API Key 已替换为占位符）"
    }
}

$mode = Get-CurrentMode -Path $ConfigPath
$modeName = switch ($mode) {
    'deepseek'  { 'DeepSeek' }
    'gpt'       { 'ChatGPT Plus (GPT)' }
    'none'      { '(尚未创建 config.toml)' }
    default     { $mode }
}
Write-Host ("`n当前 Codex 提供方: {0}`n" -f $modeName) -ForegroundColor Magenta

if ($Action -eq 'status') { exit 0 }

foreach ($template in @($GptTemplate, $DsTemplate)) {
    if (-not (Test-Path -LiteralPath $template)) {
        Write-Fail "缺少模板文件: $template"
        exit 1
    }
}

if ($Action -eq 'toggle') {
    $Target = switch ($mode) {
        'deepseek' { 'gpt' }
        'gpt'      { 'deepseek' }
        default    { $null }
    }
} else {
    $Target = $Action
}

if (-not $Target) {
    Write-Fail "无法自动判断切换方向，请改用: -Action deepseek 或 -Action gpt"
    exit 1
}

$TargetName = switch ($Target) { 'deepseek' { 'DeepSeek' } default { 'ChatGPT Plus (GPT)' } }
if ($mode -eq $Target) {
    if ($mode -eq 'deepseek' -and -not (Test-Path -LiteralPath $KeyFile)) {
        $savedKey = Get-DeepSeekKey
        if ($savedKey) {
            [System.IO.File]::WriteAllText($KeyFile, $savedKey.Trim() + "`r`n", $utf8)
            Write-Ok "已把 DeepSeek API Key 保存到 $KeyFile"
        }
    }
    Write-Host "已经处于 $TargetName 模式，无需切换。" -ForegroundColor Yellow
    exit 0
}

Write-Step "正在切换到 $TargetName ..."

if (-not (Test-Path -LiteralPath $ConfigDir)) { New-Item -ItemType Directory -Force -Path $ConfigDir | Out-Null }

Backup-Config -CurrentMode $mode
Sync-TemplateFromLiveConfig -CurrentMode $mode

$prevBackup = Join-Path $BackupDir 'config.previous.toml'

try {
    if ($Target -eq 'deepseek') {
        $key = Get-DeepSeekKey
        if (-not $key) {
            Write-Host "未找到已保存的 DeepSeek API Key，请粘贴（sk- 开头）：" -ForegroundColor Yellow
            $keyInput = Read-Host
            $key = if ($null -eq $keyInput) { '' } else { $keyInput.Trim() }
        }
        if ($key -notmatch '^sk-') {
            throw "API Key 应以 sk- 开头，已中止。"
        }

        $content = Get-Content -LiteralPath $DsTemplate -Raw
        if ($content -notmatch [regex]::Escape($KeyPlaceholder)) {
            throw "DeepSeek 模板中未找到占位符 $KeyPlaceholder，已中止。"
        }
        $content = $content.Replace($KeyPlaceholder, $key)
        $modelsPath = ($ConfigDir -replace '\\', '/') + '/models.json'
        if ($content -notmatch [regex]::Escape($ModelsPlaceholder)) {
            throw "DeepSeek 模板中未找到占位符 $ModelsPlaceholder，已中止。"
        }
        $content = $content.Replace($ModelsPlaceholder, $modelsPath)
        $content = ConvertTo-CanonicalProviderId -Content $content
        $content = ConvertTo-DeviceConfig $content
        [System.IO.File]::WriteAllText($ConfigPath, $content.TrimEnd() + "`r`n", $utf8)

        if ($content -match [regex]::Escape($KeyPlaceholder) -or $content -match [regex]::Escape($ModelsPlaceholder)) {
            throw "写入后仍存在占位符，已中止。"
        }
        [System.IO.File]::WriteAllText($KeyFile, $key.Trim() + "`r`n", $utf8)
        Write-Ok ("DeepSeek API Key 已就绪: {0}（完整 Key 不会显示）" -f (Get-MaskedKey $key))
        Write-Ok "API Key 已保存到 $KeyFile，下次切换无需再输入。"
    } else {
        $content = (Get-Content -LiteralPath $GptTemplate -Raw).TrimEnd() + "`r`n"
        $content = ConvertTo-CanonicalProviderId -Content $content
        $content = ConvertTo-DeviceConfig $content
        [System.IO.File]::WriteAllText($ConfigPath, $content, $utf8)
    }

    if (-not (Test-Toml -Path $ConfigPath)) { throw "配置未通过 TOML 校验。" }

    $expectedProvider = if ($Target -eq 'deepseek') { 'deepseek' } else { 'chatgpt-http' }
    $written = Get-Content -LiteralPath $ConfigPath -Raw
    if ($written -notmatch ('model_provider\s*=\s*"' + [regex]::Escape($expectedProvider) + '"')) {
        throw "写入后的配置中未找到 model_provider = `"$expectedProvider`"，校验失败。"
    }

    if ($Target -eq 'deepseek' -and -not (Test-Path -LiteralPath $ModelsJson)) {
        if (Test-Path -LiteralPath $BundledModels) {
            New-Item -ItemType Directory -Force -Path $ConfigDir | Out-Null
            Copy-Item -LiteralPath $BundledModels -Destination $ModelsJson -Force
            Write-Ok "本机缺少 models.json，已从脚本目录自动复制到 $ModelsJson"
        } else {
            Write-Warn "未找到 $ModelsJson 且脚本目录也没有 models.json，DeepSeek 模型可能无法识别，建议重新运行官方安装脚本。"
        }
    }

    Write-Ok "切换完成！当前 config.toml 的 model_provider = `"$expectedProvider`""
}
catch {
    Write-Fail $_.Exception.Message
    if (Test-Path -LiteralPath $prevBackup) {
        Copy-Item -LiteralPath $prevBackup -Destination $ConfigPath -Force
        Write-Ok "已自动恢复切换前的配置。"
    }
    exit 1
}

Write-Warn "请完全退出并重新打开 Codex 客户端（或新开 CLI 终端）后才会生效。"
Write-Warn "GPT 配置现在固定使用 chatgpt-http，已有 GPT 历史会话应继续显示；DeepSeek 会话仍按独立 provider 分组。"
exit 0
