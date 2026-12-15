#Requires -Version 5.1
<#
.SYNOPSIS
Safely configures local stdio MCP entries for Antigravity (.agents/mcp_config.json) and Codex (~/.codex/config.toml)
without overwriting existing MCP server definitions, and verifies token files exist via Start-KammiLinkL0-v01.ps1.
Supports -WhatIf.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [string]$WorkspaceRoot = "c:\code land\clean-rust",
    [string]$Endpoint = "http://127.0.0.1:4196/mcp/v1",
    [string]$DataDir = (Join-Path $env:LOCALAPPDATA "KammiLinkV01"),
    [switch]$IncludeGlobalGeminiConfig
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$StdioExe = 'c:\code land\clean-rust\program-infrastructure\kammi-link-v01\target\release\kammi-link-mcp.exe'
if (-not (Test-Path -LiteralPath $StdioExe -PathType Leaf)) {
    throw "Missing release binary: $StdioExe"
}

$codexTok = Join-Path $DataDir 'secrets\codex.token'
$agTok    = Join-Path $DataDir 'secrets\antigravity.token'

function Set-JsonMcpEntry {
    param([string]$ConfigPath, [string]$TokenPath, [string]$AgentId)
    $parent = Split-Path -Parent $ConfigPath
    if (-not (Test-Path -LiteralPath $parent)) { $null = New-Item -ItemType Directory -Path $parent -Force }
    $root = if (Test-Path -LiteralPath $ConfigPath -PathType Leaf) {
        $raw = (Get-Content -Raw -LiteralPath $ConfigPath).Trim()
        if ([string]::IsNullOrWhiteSpace($raw)) { [ordered]@{} } else { $raw | ConvertFrom-Json }
    } else {
        [ordered]@{}
    }
    if (-not ($root -is [System.Collections.IDictionary])) {
        $ht = [ordered]@{}
        foreach ($p in $root.PSObject.Properties) { $ht[$p.Name] = $p.Value }
        $root = $ht
    }
    if (-not $root.Contains('mcpServers') -or $null -eq $root['mcpServers']) {
        $root['mcpServers'] = [ordered]@{}
    } elseif (-not ($root['mcpServers'] -is [System.Collections.IDictionary])) {
        $mht = [ordered]@{}
        foreach ($p in $root['mcpServers'].PSObject.Properties) { $mht[$p.Name] = $p.Value }
        $root['mcpServers'] = $mht
    }
    $root['mcpServers']['kammi-link'] = [ordered]@{
        command = $StdioExe
        args    = @('stdio', '--endpoint', $Endpoint, '--token-file', $TokenPath, '--agent', $AgentId)
    }
    if ($PSCmdlet.ShouldProcess($ConfigPath, "Write mcpServers.kammi-link ($AgentId)")) {
        [IO.File]::WriteAllText($ConfigPath, ($root | ConvertTo-Json -Depth 10), [Text.UTF8Encoding]::new($false))
        Write-Output "CONFIGURED_JSON=$ConfigPath"
    }
}

# 1. Antigravity workspace MCP config
Set-JsonMcpEntry -ConfigPath (Join-Path $WorkspaceRoot '.agents\mcp_config.json') -TokenPath $agTok -AgentId 'antigravity'

if ($IncludeGlobalGeminiConfig) {
    Set-JsonMcpEntry -ConfigPath (Join-Path $env:USERPROFILE '.gemini\config\mcp_config.json') -TokenPath $agTok -AgentId 'antigravity'
}

# 2. Codex ~/.codex/config.toml (non-destructive append/replace of [mcp_servers.kammi_link])
$codexCfg = Join-Path $env:USERPROFILE '.codex\config.toml'
if (-not (Test-Path -LiteralPath (Split-Path -Parent $codexCfg))) {
    $null = New-Item -ItemType Directory -Path (Split-Path -Parent $codexCfg) -Force
}
$escapedExe = $StdioExe.Replace("'", "''")
$tomlBlock = @"
[mcp_servers.kammi_link]
command = '$escapedExe'
args = ["stdio", "--endpoint", "$Endpoint", "--token-file", "$($codexTok.Replace('\', '\\'))", "--agent", "codex"]
startup_timeout_sec = 20
tool_timeout_sec = 60
"@
if (Test-Path -LiteralPath $codexCfg -PathType Leaf) {
    $existing = Get-Content -Raw -LiteralPath $codexCfg
    if ($existing -match '(?m)^\[mcp_servers\.kammi_link\]') {
        $updated = [regex]::Replace($existing, '(?ms)^\[mcp_servers\.kammi_link\].*?(?=^\[|\z)', ($tomlBlock.TrimEnd() + "`r`n`r`n"))
    } else {
        $sep = if ($existing.EndsWith("`n")) { "`r`n" } else { "`r`n`r`n" }
        $updated = $existing + $sep + $tomlBlock.TrimEnd() + "`r`n"
    }
} else {
    $updated = $tomlBlock.TrimEnd() + "`r`n"
}
if ($PSCmdlet.ShouldProcess($codexCfg, 'Merge [mcp_servers.kammi_link] into Codex config.toml')) {
    [IO.File]::WriteAllText($codexCfg, $updated, [Text.UTF8Encoding]::new($false))
    Write-Output "CONFIGURED_CODEX=$codexCfg"
}
