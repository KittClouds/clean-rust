$ErrorActionPreference = 'Stop'
$bin = 'C:\ma-reality-vi-20261210\release\phoenix-embedd.exe'
$model = 'D:\phoenix-models\jina-embeddings-v5-text-nano-retrieval'
$pipe = 'orraenix-r03-first-breath-v01'
$runtime = 'D:\phoenix-target-overgraph\forge-enoch-f01-gpu-runtime-20261128'
$native = Join-Path $runtime 'ort130-gpu-nuget\extracted\runtimes\win-x64\native'
$gpu = Join-Path $runtime 'ort130-gpu-python\nvidia'
$nodeOrt = 'C:\code land\clean-rust\node_modules\@huggingface\transformers\node_modules\onnxruntime-node\bin\napi-v6\win32\x64\onnxruntime.dll'
$ort = if (Test-Path -LiteralPath $nodeOrt) { $nodeOrt } else { Join-Path $native 'onnxruntime.dll' }
$lock = [Threading.Mutex]::new($false, 'Local\OrraenixR03FirstBreathBootstrapV01')
$held = $false
try {
    $held = $lock.WaitOne(8000)
    if (!$held) { throw 'Encoder startup already in progress' }
    $existing = Get-CimInstance Win32_Process -Filter "Name = 'phoenix-embedd.exe'" |
        Where-Object { $_.ExecutablePath -eq $bin -and $_.CommandLine -match "--pipe-name\s+$pipe(?:\s|$)" } |
        Select-Object -First 1
    if ($existing) { return }
    if ((Get-FileHash -LiteralPath $bin).Hash -ne 'F71AE3A177020109CB29BDA7D5659E5CA2677EE1DBEE68F4343C1E6AC3A14A0B') {
        throw 'First Breath encoder binary changed'
    }
    $env:PATH = "$native;$gpu\cu13\bin\x64;$gpu\cu13\bin\x86_64;$gpu\cudnn\bin;$env:PATH"
    $tag = [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssfff')
    $argv = @('--model-root', $model, '--ort-dylib', ('"' + $ort + '"'), '--dim', '768',
        '--ep', 'cuda', '--pipe-name', $pipe, '--warm')
    $p = Start-Process -FilePath $bin -ArgumentList $argv -WindowStyle Hidden -PassThru `
        -RedirectStandardOutput (Join-Path $PSScriptRoot "encoder-$tag.out") `
        -RedirectStandardError (Join-Path $PSScriptRoot "encoder-$tag.err")
    $p.Id | Set-Content -LiteralPath (Join-Path $PSScriptRoot 'last-encoder.pid')
} finally {
    if ($held) { $lock.ReleaseMutex() }
    $lock.Dispose()
}
