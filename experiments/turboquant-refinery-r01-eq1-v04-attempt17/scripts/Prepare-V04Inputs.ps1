param(
    [Parameter(Mandatory=$true)][string]$ExperimentRoot,
    [Parameter(Mandatory=$true)][string]$RepositoryRoot,
    [Parameter(Mandatory=$true)][string]$PredecessorRoot,
    [Parameter(Mandatory=$true)][string]$OwnerDirectivePath
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$exp = [System.IO.Path]::GetFullPath($ExperimentRoot)
$repo = [System.IO.Path]::GetFullPath($RepositoryRoot)
$v03 = [System.IO.Path]::GetFullPath($PredecessorRoot)
$expectedRepository = [System.IO.Path]::GetFullPath('C:\code land\clean-rust')
$expectedExperiment = [System.IO.Path]::GetFullPath((Join-Path $expectedRepository 'experiments\turboquant-refinery-r01-eq1-v04-attempt17'))
if (-not [string]::Equals($repo,$expectedRepository,[System.StringComparison]::OrdinalIgnoreCase)) { throw "RepositoryRoot must be the pinned repository root: $expectedRepository" }
if (-not [string]::Equals($exp,$expectedExperiment,[System.StringComparison]::OrdinalIgnoreCase)) { throw "ExperimentRoot must be the pinned A17 root: $expectedExperiment" }
$expectedV03 = [System.IO.Path]::GetFullPath((Join-Path $expectedRepository 'experiments\turboquant-refinery-r01-eq1-v01'))
if (-not [string]::Equals($v03,$expectedV03,[System.StringComparison]::OrdinalIgnoreCase)) { throw "PredecessorRoot must be the frozen V03 root: $expectedV03" }
foreach ($manifestName in @('treatment-manifest-v03.json','domain-manifest-v03.json','fixtures-v03.json')) {
    $manifestPath = Join-Path (Join-Path $v03 'evidence') $manifestName
    if (!(Test-Path -LiteralPath $manifestPath -PathType Leaf)) { throw "Required frozen V03 parent manifest missing: $manifestPath" }
}
$expectedV03Hashes = [ordered]@{
    'treatment-manifest-v03.json'='50a293ccb51c1a23ac6afd18fb9590b84ad880d40f61e366eb6f3b9725c2fbb4'
    'domain-manifest-v03.json'='54c43efa6fff07437914a886f74c60b346aebd8ef99735469e5ca21affa3c22f'
    'fixtures-v03.json'='23cb4a63ea78cd56538e96d900a95a75c451c454e94552d9e3bc6f564f1cbcb3'
}
foreach ($manifestName in $expectedV03Hashes.Keys) {
    $manifestPath = Join-Path (Join-Path $v03 'evidence') $manifestName
    if ((Get-FileHash -LiteralPath $manifestPath -Algorithm SHA256).Hash.ToLowerInvariant() -cne [string]$expectedV03Hashes[$manifestName]) { throw "Frozen V03 parent manifest hash mismatch: $manifestName" }
}
$evidence = Join-Path $exp 'evidence'
$dependencies = Join-Path $evidence 'dependencies-v04'
$target = 'D:\phoenix-target-overgraph\turboquant-refinery-r01-eq1-v04-attempt17\target'
foreach ($requiredOutputDirectory in @('raw','receipts','bin','artifacts')) {
    $requiredPath = Join-Path $evidence $requiredOutputDirectory
    if (!(Test-Path -LiteralPath $requiredPath -PathType Container)) {
        throw "Required output directory must exist before Freeze A: $requiredPath"
    }
}
$guardRoot = Join-Path $evidence 'guard-synthetic'
$guardReceiptPath = Join-Path $guardRoot 'source-guard-wrapper-smoke-v04-attempt17-r1.json'
$guardQualificationPath = Join-Path $guardRoot 'Qualify-GuardWrapper-A17-R1.ps1'
$guardReceipt = Get-Content -LiteralPath $guardReceiptPath -Raw | ConvertFrom-Json -AsHashtable
$guardWrapperPath = Join-Path $exp 'scripts\Invoke-WithFrozenReadGuard-v04.ps1'
$guardCheckerPath = Join-Path $exp 'scripts\Test-FrozenInventory-v04.ps1'
$guardProbePath = Join-Path $guardRoot 'Probe-Guard-v04.ps1'
if ([string]$guardReceipt.status -cne 'PASS' -or [string]$guardReceipt.identity -cne 'tq-r01-eq1-source-guard-wrapper-v04-attempt17-r1') {
    throw 'Current A17 frozen-read wrapper has no passing A17-r1 synthetic qualification receipt.'
}
if ([string]$guardReceipt.wrapper_script_sha256 -cne (Get-FileHash -LiteralPath $guardWrapperPath -Algorithm SHA256).Hash.ToLowerInvariant() -or
    [string]$guardReceipt.inventory_checker_sha256 -cne (Get-FileHash -LiteralPath $guardCheckerPath -Algorithm SHA256).Hash.ToLowerInvariant() -or
    [string]$guardReceipt.probe_sha256 -cne (Get-FileHash -LiteralPath $guardProbePath -Algorithm SHA256).Hash.ToLowerInvariant() -or
    [string]$guardReceipt.qualification_script_sha256 -cne (Get-FileHash -LiteralPath $guardQualificationPath -Algorithm SHA256).Hash.ToLowerInvariant()) {
    throw 'A17-r1 guard qualification hashes do not match the active wrapper, checker, probe, or qualification script.'
}
$lineagePath = Join-Path $evidence 'prior-attempt-v04\attempt-lineage.json'
$lineage = Get-Content -LiteralPath $lineagePath -Raw | ConvertFrom-Json -AsHashtable
if ([string]$lineage.identity -cne 'tq-r01-eq1-v04-attempt-lineage-attempt17' -or [string]$lineage.current_attempt -cne 'tq-r01-eq1-v04-attempt17') {
    throw 'Attempt lineage identity/current-attempt binding does not match A17.'
}

function Get-Sha256([string]$Path) {
    (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Get-BytesSha256([byte[]]$Bytes) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try { ([Convert]::ToHexString($sha.ComputeHash($Bytes))).ToLowerInvariant() }
    finally { $sha.Dispose() }
}

function Get-EnvironmentFingerprint($Inputs) {
    $lines = foreach ($name in @($Inputs.Keys | Sort-Object)) {
        $entry = $Inputs[$name]
        if (!$entry.present) { '{0}|absent' -f $name }
        else { '{0}|present|{1}|{2}' -f $name,[int]$entry.length,[string]$entry.sha256 }
    }
    Get-BytesSha256 ([System.Text.Encoding]::UTF8.GetBytes(($lines -join [char]10) + [char]10))
}

function Write-NewJson([string]$Path, $Value) {
    if (Test-Path -LiteralPath $Path) { throw "Refusing to overwrite: $Path" }
    $json = ConvertTo-Json -InputObject $Value -Depth 64
    $bytes = [System.Text.UTF8Encoding]::new($false).GetBytes($json + "`n")
    $stream = [System.IO.File]::Open($Path,[System.IO.FileMode]::CreateNew,[System.IO.FileAccess]::Write,[System.IO.FileShare]::None)
    try { $stream.Write($bytes,0,$bytes.Length); $stream.Flush($true) }
    finally { $stream.Dispose() }
}

function Get-Entries([string]$Directory, [string]$LogicalRoot) {
    $rootPath = [System.IO.Path]::GetFullPath($Directory).TrimEnd('\') + '\'
    $entries = [System.Collections.Generic.List[object]]::new()
    foreach ($file in (Get-ChildItem -LiteralPath $Directory -Recurse -File -Force | Sort-Object FullName)) {
        if (($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw "Reparse point in frozen source tree: $($file.FullName)" }
        $relative = $file.FullName.Substring($rootPath.Length).Replace('\','/')
        $entries.Add([ordered]@{
            path = "$LogicalRoot/$relative"
            full_path = [System.IO.Path]::GetFullPath($file.FullName)
            bytes = [int64]$file.Length
            sha256 = Get-Sha256 $file.FullName
        })
    }
    return ,$entries.ToArray()
}

function Get-TreeHash($Entries) {
    $builder = [System.Text.StringBuilder]::new()
    foreach ($entry in $Entries) {
        [void]$builder.Append($entry.path).Append([char]0).Append($entry.bytes).Append([char]0).Append($entry.sha256).Append("`n")
    }
    Get-BytesSha256 ([System.Text.Encoding]::UTF8.GetBytes($builder.ToString()))
}

function Get-RegistryGraph($Metadata,[string]$LockPath) {
    # `cargo metadata` does not expose registry checksums in its package objects.
    # Bind them from the already-locked Cargo.lock instead of assuming the field exists.
    $lockText = Get-Content -LiteralPath $LockPath -Raw
    $checksums = [System.Collections.Generic.Dictionary[string,string]]::new([System.StringComparer]::Ordinal)
    foreach ($match in [regex]::Matches($lockText,'(?ms)^\[\[package\]\]\r?\n(.*?)(?=^\[\[package\]\]|\z)')) {
        $block = $match.Groups[1].Value
        $name = [regex]::Match($block,'(?m)^name = "([^"]+)"$')
        $version = [regex]::Match($block,'(?m)^version = "([^"]+)"$')
        $source = [regex]::Match($block,'(?m)^source = "([^"]+)"$')
        $checksum = [regex]::Match($block,'(?m)^checksum = "([^"]+)"$')
        if ($source.Success -and $source.Groups[1].Value -like 'registry+*') {
            if (!$name.Success -or !$version.Success -or !$checksum.Success) {
                throw "Registry lock entry is missing identity/checksum fields: $LockPath"
            }
            $key = '{0}|{1}|{2}' -f $name.Groups[1].Value,$version.Groups[1].Value,$source.Groups[1].Value
            if (!$checksums.TryAdd($key,$checksum.Groups[1].Value)) { throw "Duplicate registry lock identity: $key" }
        }
    }
    $records = foreach ($package in $Metadata.packages) {
        if ([string]$package.source -like 'registry+*') {
            $key = '{0}|{1}|{2}' -f $package.name,$package.version,$package.source
            if (!$checksums.ContainsKey($key)) { throw "Registry package missing from locked checksum inventory: $key" }
            '{0}|{1}|{2}|{3}' -f $package.name,$package.version,$package.source,$checksums[$key]
        }
    }
    $ordered = @($records | Sort-Object -Unique)
    [ordered]@{
        package_count = $ordered.Count
        sha256 = Get-BytesSha256 ([System.Text.Encoding]::UTF8.GetBytes(($ordered -join "`n") + "`n"))
    }
}

function Get-ResolvedGraph($Metadata,[string]$RootPackageId) {
    $packageKeys = [System.Collections.Generic.Dictionary[string,string]]::new([System.StringComparer]::Ordinal)
    foreach ($package in $Metadata.packages) {
        $id = [string]$package.id
        if ($id -ceq $RootPackageId) { $key = '<ROOT>' }
        else {
            $source = if ($null -eq $package.source) { '<path>' } else { [string]$package.source }
            $key = '{0}|{1}|{2}|{3}' -f [string]$package.name,[string]$package.version,$source,[string]$package.manifest_path
        }
        if (!$packageKeys.TryAdd($id,$key)) { throw "Duplicate package ID in resolved graph: $id" }
    }
    if (!$Metadata.resolve -or !$Metadata.resolve.nodes) { throw 'Cargo metadata has no resolved dependency graph.' }
    $rows = [System.Collections.Generic.List[string]]::new()
    $edgeCount = 0
    foreach ($node in $Metadata.resolve.nodes) {
        $nodeId = [string]$node.id
        if (!$packageKeys.ContainsKey($nodeId)) { throw "Resolved node has no package identity: $nodeId" }
        $features = @($node.features | ForEach-Object { [string]$_ } | Sort-Object -Unique)
        $edgeRows = [System.Collections.Generic.List[string]]::new()
        foreach ($dependency in $node.deps) {
            $targetId = [string]$dependency.pkg
            if (!$packageKeys.ContainsKey($targetId)) { throw "Resolved edge has no package identity: $targetId" }
            foreach ($depKind in $dependency.dep_kinds) {
                $kind = if ($null -eq $depKind.kind) { 'normal' } else { [string]$depKind.kind }
                $target = if ($null -eq $depKind.target) { '' } else { [string]$depKind.target }
                $edgeRows.Add(('{0}|{1}|{2}|{3}' -f [string]$dependency.name,$packageKeys[$targetId],$kind,$target))
                $edgeCount++
            }
        }
        $edges = @($edgeRows.ToArray())
        [Array]::Sort($edges,[System.StringComparer]::Ordinal)
        $row = [ordered]@{package=$packageKeys[$nodeId];features=$features;edges=$edges}
        $rows.Add((ConvertTo-Json -InputObject $row -Compress -Depth 8))
    }
    $orderedRows = @($rows.ToArray())
    [Array]::Sort($orderedRows,[System.StringComparer]::Ordinal)
    [ordered]@{
        node_count=$orderedRows.Count
        edge_count=$edgeCount
        sha256=Get-BytesSha256 ([System.Text.Encoding]::UTF8.GetBytes(($orderedRows -join [char]10) + [char]10))
    }
}

function Add-FileRecord([System.Collections.Generic.List[object]]$List,[System.Collections.Generic.HashSet[string]]$Seen,[string]$Path,[string]$Reason) {
    $full = [System.IO.Path]::GetFullPath($Path)
    if (!(Test-Path -LiteralPath $full -PathType Leaf)) { throw "Required input missing: $full" }
    # Indexed membership (A17): the former per-add list scan was quadratic over the prior-attempt archive.
    if (!$Seen.Add($full)) { return }
    $item = Get-Item -LiteralPath $full
    $List.Add([ordered]@{full_path=$full;bytes=[int64]$item.Length;sha256=Get-Sha256 $full;reason=$Reason})
}

# Validate the exact prepared process chain before copying or regenerating any inputs.
$rustup = (Get-Command rustup.exe -ErrorAction Stop).Source
$rustc = (& $rustup which rustc).Trim()
$cargo = (& $rustup which cargo).Trim()
$rustdoc = (& $rustup which rustdoc).Trim()
$rustfmt = (& $rustup which rustfmt).Trim()
$pwsh = (Get-Command pwsh.exe -ErrorAction Stop).Source
$currentProcessPath = [System.IO.Path]::GetFullPath((Get-Process -Id $PID -ErrorAction Stop).Path)
if ($currentProcessPath -cne [System.IO.Path]::GetFullPath($pwsh)) {
    throw "Preparation must execute inside the pinned PowerShell child. Current process: $currentProcessPath; pinned: $pwsh"
}
$vsInstallPath = 'C:\Program Files\Microsoft Visual Studio\18\Community'
$vsDevShellLauncher = Join-Path $vsInstallPath 'Common7\Tools\Launch-VsDevShell.ps1'
if (!(Test-Path -LiteralPath $vsDevShellLauncher -PathType Leaf)) { throw "Visual Studio developer-shell launcher is missing: $vsDevShellLauncher" }
$linkerCommand = Get-Command link.exe -ErrorAction Stop | Select-Object -First 1
$clCommand = Get-Command cl.exe -ErrorAction Stop | Select-Object -First 1
if ($linkerCommand.CommandType -ne 'Application' -or $clCommand.CommandType -ne 'Application') { throw 'MSVC linker/compiler did not resolve to executable files.' }
if (!$env:VCToolsInstallDir -or !$env:WindowsSdkDir -or !$env:LIB -or !$env:INCLUDE) { throw 'Visual Studio developer environment is incomplete (VC tools, Windows SDK, LIB, or INCLUDE missing).' }
$linkerDirectory = [IO.Path]::GetFullPath((Split-Path -Parent $linkerCommand.Source)).TrimEnd('\')
$pathDirectories = @($env:PATH -split ';' | Where-Object { $_ } | ForEach-Object { [IO.Path]::GetFullPath($_).TrimEnd('\') })
if ($pathDirectories -notcontains $linkerDirectory) { throw 'Resolved MSVC linker directory is not in the captured PATH.' }
$earlyEnvironmentNames = @('PATH','PSModulePath','VCToolsInstallDir','WindowsSdkDir','LIB','INCLUDE','CARGO_HOME','RUSTUP_HOME')
$earlyEnvironmentInputs = [ordered]@{}
foreach ($name in $earlyEnvironmentNames) {
    $value = [Environment]::GetEnvironmentVariable($name,'Process')
    $earlyEnvironmentInputs[$name] = if ($null -eq $value) { [ordered]@{present=$false} } else { [ordered]@{present=$true;length=$value.Length;sha256=Get-BytesSha256 ([System.Text.Encoding]::UTF8.GetBytes($value))} }
}
$earlyNamesJson = ConvertTo-Json -InputObject $earlyEnvironmentNames -Compress
$earlyNamesB64 = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($earlyNamesJson))
$earlyChildCode = @'
$names=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('__EARLY_NAMES_B64__')) | ConvertFrom-Json
$inputs=[ordered]@{}
foreach ($name in $names) {
  $value=[Environment]::GetEnvironmentVariable([string]$name,'Process')
  if ($null -eq $value) { $inputs[[string]$name]=[ordered]@{present=$false} }
  else {
    $hash=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($value))).ToLowerInvariant()
    $inputs[[string]$name]=[ordered]@{present=$true;length=$value.Length;sha256=$hash}
  }
}
ConvertTo-Json -InputObject ([ordered]@{process_path=[IO.Path]::GetFullPath((Get-Process -Id $PID).Path);inputs=$inputs}) -Compress -Depth 8
'@
$earlyChildCode = $earlyChildCode.Replace('__EARLY_NAMES_B64__',$earlyNamesB64)
$earlyEncoded = [Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($earlyChildCode))
$earlyOutput = @(& $pwsh -NoLogo -NoProfile -NonInteractive -EncodedCommand $earlyEncoded)
$earlyExit = $LASTEXITCODE
if ($earlyExit -ne 0 -or $earlyOutput.Count -ne 1) { throw "Pre-write nested environment probe failed (exit $earlyExit)." }
$earlyResult = ([string]$earlyOutput[0]) | ConvertFrom-Json -AsHashtable
if ([System.IO.Path]::GetFullPath([string]$earlyResult.process_path) -cne [System.IO.Path]::GetFullPath($pwsh)) { throw 'Pre-write nested probe did not use the pinned PowerShell executable.' }
foreach ($name in $earlyEnvironmentInputs.Keys) {
    $parentValue = $earlyEnvironmentInputs[$name]
    $childValue = $earlyResult.inputs[$name]
    if ($null -eq $childValue -or [bool]$childValue.present -ne [bool]$parentValue.present) { throw "Pre-write nested environment presence mismatch: $name" }
    if ($parentValue.present -and ([int]$childValue.length -ne [int]$parentValue.length -or [string]$childValue.sha256 -cne [string]$parentValue.sha256)) { throw "Pre-write nested environment value mismatch: $name" }
}

$directiveCopy = Join-Path $evidence 'owner-directive-v04.txt'
if (!(Test-Path -LiteralPath $directiveCopy)) { Copy-Item -LiteralPath $OwnerDirectivePath -Destination $directiveCopy }
$directiveHash = Get-Sha256 $directiveCopy
if ($directiveHash -ne (Get-Sha256 $OwnerDirectivePath)) { throw 'Owner directive copy differs from supplied authority.' }
if ($directiveHash -ne '46fbe1da8918ceda50da8fb6d7fff07c57500685b5a135e20f3651ce2ce49119') {
    throw "Unexpected owner directive hash: $directiveHash"
}
$ownerGoPath = Join-Path $evidence 'owner-go-issuance-v04.txt'
if (!(Test-Path -LiteralPath $ownerGoPath -PathType Leaf)) { throw 'Direct Owner GO issuance record is required before preparation.' }
$ownerGoText = [System.IO.File]::ReadAllText($ownerGoPath)
if ($ownerGoText -notmatch '(?m)^Exact user message: OWNER GO\s*$' -or $ownerGoText -notmatch [regex]::Escape($directiveHash)) { throw 'Owner GO issuance record does not bind the exact user message and directive hash.' }
$ownerGoHash = Get-Sha256 $ownerGoPath

$candidateObserved = Join-Path $dependencies 'candidate-lock-observed-v03.lock'
$candidateV03 = Join-Path $v03 'candidate\phoenix-turboquant-candidate\Cargo.lock'
if (!(Test-Path -LiteralPath $candidateObserved)) { Copy-Item -LiteralPath $candidateV03 -Destination $candidateObserved }
if ((Get-Sha256 $candidateObserved) -ne '92184e378ea725522f183ee266fe9b14d5472aa9d9d7a55375a479eb8752bba5') {
    throw 'The preserved V03 observed candidate lockfile is not the directive-bound 58,496-byte lock.'
}
if ((Get-Sha256 (Join-Path $exp 'candidate\phoenix-turboquant-candidate\Cargo.lock')) -ne (Get-Sha256 $candidateObserved)) {
    throw 'V04 candidate lock does not match the preserved V03 observed lock.'
}

$generator = Join-Path $repo 'experiments\memory-ascent-ii-02a-vector-anatomy-20261204\src\main.rs'
$generatorHash = Get-Sha256 $generator
$v03Evidence = Join-Path $v03 'evidence'
$v03TreatmentPath = Join-Path $v03Evidence 'treatment-manifest-v03.json'
$v03DomainPath = Join-Path $v03Evidence 'domain-manifest-v03.json'
$v03FixturesPath = Join-Path $v03Evidence 'fixtures-v03.json'
$v03TreatmentHash = Get-Sha256 $v03TreatmentPath
$v03DomainHash = Get-Sha256 $v03DomainPath
$v03FixturesHash = Get-Sha256 $v03FixturesPath

$fixture = Get-Content -LiteralPath $v03FixturesPath -Raw | ConvertFrom-Json -AsHashtable
if ([string]$fixture.generator_source_sha256 -ne $generatorHash) { throw 'Pinned fixture generator source no longer matches V03 fixture provenance.' }
$caseBytesBefore = [System.Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $fixture.cases -Compress -Depth 8))
$casesHashBefore = Get-BytesSha256 $caseBytesBefore
$fixture.v04_campaign_identity = 'tq-r01-eq1-fixtures-v04-attempt17'
$fixture.v04_frozen_utc = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
$fixture.v04_parent_v03_fixtures_sha256 = $v03FixturesHash
$fixture.v04_owner_directive_sha256 = $directiveHash
$fixture.v04_status = 'PREPARED_FOR_FREEZE_A_NOT_MEASURED'
if ((Get-BytesSha256 ([System.Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $fixture.cases -Compress -Depth 8)))) -ne $casesHashBefore) { throw 'V04 fixture provenance annotation changed fixture cases.' }
$fixturePath = Join-Path $evidence 'fixtures-v04.json'
Write-NewJson $fixturePath $fixture
$fixtureHash = Get-Sha256 $fixturePath

$invocations = @(
    [ordered]@{id='incumbent-standalone';manifest=(Join-Path $exp 'reference\compiled-incumbent\Cargo.toml');features=@();metadata='metadata-incumbent-standalone.json';tree='tree-incumbent-standalone.txt';expected_root='phoenix-turboquant-reference'},
    [ordered]@{id='candidate-standalone';manifest=(Join-Path $exp 'candidate\phoenix-turboquant-candidate\Cargo.toml');features=@();metadata='metadata-candidate-standalone.json';tree='tree-candidate-standalone.txt';expected_root='phoenix-turboquant-candidate'},
    [ordered]@{id='harness-runner-default';manifest=(Join-Path $exp 'harness\Cargo.toml');features=@();metadata='metadata-harness-runner.json';tree='tree-harness-runner.txt';expected_root='turboquant-r01-eq1-harness'},
    [ordered]@{id='harness-alloc-census';manifest=(Join-Path $exp 'harness\Cargo.toml');features=@('alloc-census');metadata='metadata-harness-alloc-census.json';tree='tree-harness-alloc-census.txt';expected_root='turboquant-r01-eq1-harness'},
    [ordered]@{id='candidate-package-tests';manifest=(Join-Path $exp 'harness\package-tests\candidate\Cargo.toml');features=@();metadata='metadata-candidate-package-tests.json';tree='tree-candidate-package-tests.txt';expected_root='tq-eq1-candidate-package-tests'},
    [ordered]@{id='reference-package-tests';manifest=(Join-Path $exp 'harness\package-tests\reference\Cargo.toml');features=@();metadata='metadata-reference-package-tests.json';tree='tree-reference-package-tests.txt';expected_root='tq-eq1-reference-package-tests'}
)
$dependencyRecords = [System.Collections.Generic.List[object]]::new()
$allResolvedLocal = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
$resolvedPackageNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
$registryGraphs = @{}
$resolvedGraphs = @{}
$cargoOutputEncoding = [System.Text.UTF8Encoding]::new($false)
foreach ($invocation in $invocations) {
    $metadataPath = Join-Path $dependencies $invocation.metadata
    $treePath = Join-Path $dependencies $invocation.tree
    $metadataErrorPath = Join-Path $dependencies ("metadata-{0}-attempt17.stderr.txt" -f $invocation.id)
    $treeErrorPath = Join-Path $dependencies ("tree-{0}-attempt17.stderr.txt" -f $invocation.id)
    if (!(Test-Path -LiteralPath $invocation.manifest -PathType Leaf)) { throw "Cargo manifest missing for $($invocation.id): $($invocation.manifest)" }
    $metadataArgs = @('metadata','--locked','--offline','--format-version','1','--manifest-path',[string]$invocation.manifest)
    $treeArgs = @('tree','--locked','--offline','--all-targets','-e','features','--manifest-path',[string]$invocation.manifest)
    if (@($invocation.features).Count -gt 0) {
        $featureArg = @($invocation.features) -join ','
        $metadataArgs += @('--features',$featureArg)
        $treeArgs += @('--features',$featureArg)
    }
    $metadataOutputLines = & $cargo @metadataArgs 2> $metadataErrorPath
    $metadataExitCode = $LASTEXITCODE
    if ($metadataExitCode -ne 0) { throw "cargo metadata failed for $($invocation.id) with exit $metadataExitCode." }
    $metadataText = [string]::Join([Environment]::NewLine,[string[]]@($metadataOutputLines))
    [System.IO.File]::WriteAllText($metadataPath,$metadataText.TrimEnd([char[]]@([char]13,[char]10)) + [Environment]::NewLine,$cargoOutputEncoding)
    $treeOutputLines = & $cargo @treeArgs 2> $treeErrorPath
    $treeExitCode = $LASTEXITCODE
    if ($treeExitCode -ne 0) { throw "cargo tree failed for $($invocation.id) with exit $treeExitCode." }
    $treeText = [string]::Join([Environment]::NewLine,[string[]]@($treeOutputLines))
    [System.IO.File]::WriteAllText($treePath,$treeText.TrimEnd([char[]]@([char]13,[char]10)) + [Environment]::NewLine,$cargoOutputEncoding)
    $metadata = Get-Content -LiteralPath $metadataPath -Raw | ConvertFrom-Json -AsHashtable
    $rootPackage = @($metadata.packages | Where-Object { [System.IO.Path]::GetFullPath([string]$_.manifest_path) -eq [System.IO.Path]::GetFullPath([string]$metadata.workspace_root + '\Cargo.toml') }) | Select-Object -First 1
    if (!$rootPackage) { $rootPackage = @($metadata.packages | Where-Object { $_.name -eq $invocation.expected_root }) | Select-Object -First 1 }
    if (!$rootPackage -or $rootPackage.name -ne $invocation.expected_root) { throw "Wrong Cargo root in $($invocation.id)." }
    $manifestPath = [System.IO.Path]::GetFullPath([string]$rootPackage.manifest_path)
    $lockPath = Join-Path (Split-Path -Parent $manifestPath) 'Cargo.lock'
    if (!(Test-Path -LiteralPath $treePath -PathType Leaf)) { throw "Missing dependency tree record: $treePath" }
    $lockText = Get-Content -LiteralPath $lockPath -Raw
    if ($lockText -notmatch ('(?m)^name = "' + [regex]::Escape($invocation.expected_root) + '"$')) { throw "Lockfile root package mismatch for $($invocation.id)." }
    $registry = Get-RegistryGraph $metadata $lockPath
    $registryGraphs[$invocation.id] = $registry.sha256
    $resolvedGraph = Get-ResolvedGraph $metadata ([string]$rootPackage.id)
    $resolvedGraphs[$invocation.id] = $resolvedGraph.sha256
    $activeFeatures = @()
    if ($metadata.resolve -and $metadata.resolve.nodes) {
        $rootId = [string]$rootPackage.id
        $node = @($metadata.resolve.nodes | Where-Object { [string]$_.id -eq $rootId }) | Select-Object -First 1
        if ($node) { $activeFeatures = @($node.features | Sort-Object) }
        foreach ($package in $metadata.packages) {
            [void]$resolvedPackageNames.Add([string]$package.name)
            if ($null -eq $package.source -and $package.name -notin @('phoenix-turboquant-candidate','phoenix-turboquant-reference','turboquant-r01-eq1-harness','tq-eq1-candidate-package-tests','tq-eq1-reference-package-tests')) {
                [void]$allResolvedLocal.Add([string]$package.manifest_path)
            }
        }
    }
    $expectedFeatures = switch ($invocation.id) {
        'harness-alloc-census' { @('alloc-census','default') }
        'candidate-package-tests' { @() }
        'reference-package-tests' { @() }
        default { @('default') }
    }
    if ((@($activeFeatures) -join ',') -ne ($expectedFeatures -join ',')) { throw "Unexpected active root feature set in $($invocation.id): $(@($activeFeatures) -join ',')" }
    $dependencyRecords.Add([ordered]@{
        id=$invocation.id
        root_package=$rootPackage.name
        root_manifest=$manifestPath
        active_root_features=$activeFeatures
        resolved_package_count=@($metadata.packages).Count
        registry_package_count=$registry.package_count
        registry_inventory_sha256=$registry.sha256
        resolved_graph_node_count=$resolvedGraph.node_count
        resolved_graph_edge_count=$resolvedGraph.edge_count
        resolved_graph_sha256=$resolvedGraph.sha256
        lock_path=[System.IO.Path]::GetFullPath($lockPath)
        lock_bytes=[int64](Get-Item -LiteralPath $lockPath).Length
        lock_sha256=Get-Sha256 $lockPath
        metadata_path=[System.IO.Path]::GetFullPath($metadataPath)
        metadata_sha256=Get-Sha256 $metadataPath
        metadata_arguments=@($metadataArgs)
        metadata_stderr_path=[System.IO.Path]::GetFullPath($metadataErrorPath)
        metadata_stderr_sha256=Get-Sha256 $metadataErrorPath
        dependency_tree_path=[System.IO.Path]::GetFullPath($treePath)
        dependency_tree_sha256=Get-Sha256 $treePath
        tree_arguments=@($treeArgs)
        tree_stderr_path=[System.IO.Path]::GetFullPath($treeErrorPath)
        tree_stderr_sha256=Get-Sha256 $treeErrorPath
        inspection='cargo metadata --locked --offline; cargo tree --locked --offline --all-targets -e features; both completed before Freeze A'
    })
}
if ($registryGraphs['incumbent-standalone'] -ne $registryGraphs['candidate-standalone']) { throw 'Standalone incumbent and candidate external dependency graphs differ.' }
if ($resolvedGraphs['incumbent-standalone'] -ne $resolvedGraphs['candidate-standalone']) { throw 'Standalone incumbent and candidate normalized resolved dependency graphs differ.' }
if ($registryGraphs['harness-runner-default'] -ne $registryGraphs['candidate-package-tests'] -or $registryGraphs['harness-runner-default'] -ne $registryGraphs['reference-package-tests']) { throw 'Harness and package-test external dependency inventories do not match.' }
foreach ($name in @('phoenix-embed','phoenix-chunker','phoenix-memory-contract')) {
    if ($resolvedPackageNames.Contains($name)) { throw "Optional path dependency unexpectedly resolved in the frozen feature set: $name" }
}

$activeLocalRoot = Join-Path $repo 'phoenix-native\crates\phoenix-memory-embeddings'
$activeLocalFiles = Get-Entries $activeLocalRoot 'local/phoenix-native/crates/phoenix-memory-embeddings'
$activeLocalTree = Get-TreeHash $activeLocalFiles
$activeWorkspaceManifest = Join-Path $repo 'phoenix-native\Cargo.toml'
$optionalManifests = @(
    [ordered]@{name='phoenix-embed';manifest=(Join-Path $repo 'rust-native\phoenix\crates\phoenix-embed\Cargo.toml');workspace=(Join-Path $repo 'rust-native\phoenix\Cargo.toml');activated_by='embedding-runner'},
    [ordered]@{name='phoenix-chunker';manifest=(Join-Path $repo 'rust-native\phoenix\crates\phoenix-chunker\Cargo.toml');workspace=(Join-Path $repo 'rust-native\phoenix\Cargo.toml');activated_by='embedding-qualification'},
    [ordered]@{name='phoenix-types';manifest=(Join-Path $repo 'rust-native\phoenix\crates\phoenix-types\Cargo.toml');workspace=(Join-Path $repo 'rust-native\phoenix\Cargo.toml');activated_by='transitive of inactive phoenix-chunker'},
    [ordered]@{name='phoenix-memory-contract';manifest=(Join-Path $repo 'phoenix-native\crates\phoenix-memory-contract\Cargo.toml');workspace=$activeWorkspaceManifest;activated_by='corpus-census or frozen-gate'},
    [ordered]@{name='phoenix-graph-generation-v2';manifest=(Join-Path $repo 'phoenix-native\crates\phoenix-graph-generation-v2\Cargo.toml');workspace=$activeWorkspaceManifest;activated_by='transitive of inactive phoenix-memory-contract'}
)
foreach ($optional in $optionalManifests) {
    if (!(Test-Path -LiteralPath $optional.manifest -PathType Leaf) -or !(Test-Path -LiteralPath $optional.workspace -PathType Leaf)) { throw "Missing optional path manifest/workspace for $($optional.name)." }
}

$configCandidates = [System.Collections.Generic.List[string]]::new()
foreach ($base in @($exp,$repo)) {
    $current = $base
    while ($current) {
        foreach ($name in @('config.toml','config')) { $configCandidates.Add((Join-Path $current ('.cargo\' + $name))) }
        $parent = Split-Path -Parent $current
        if ($parent -eq $current) { break }
        $current = $parent
    }
}
$cargoHome = if ($env:CARGO_HOME) { $env:CARGO_HOME } else { Join-Path $env:USERPROFILE '.cargo' }
$rustupHome = if ($env:RUSTUP_HOME) { $env:RUSTUP_HOME } else { Join-Path $env:USERPROFILE '.rustup' }
foreach ($name in @('config.toml','config')) { $configCandidates.Add((Join-Path $cargoHome $name)) }
$cargoConfigs = @($configCandidates | Sort-Object -Unique | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | ForEach-Object { [ordered]@{path=[System.IO.Path]::GetFullPath($_);bytes=[int64](Get-Item -LiteralPath $_).Length;sha256=Get-Sha256 $_} })

$rustup = (Get-Command rustup.exe -ErrorAction Stop).Source
$rustc = (& $rustup which rustc).Trim()
$cargo = (& $rustup which cargo).Trim()
$rustdoc = (& $rustup which rustdoc).Trim()
$vsInstallPath = 'C:\Program Files\Microsoft Visual Studio\18\Community'
$vsDevShellLauncher = Join-Path $vsInstallPath 'Common7\Tools\Launch-VsDevShell.ps1'
if (!(Test-Path -LiteralPath $vsDevShellLauncher -PathType Leaf)) { throw "Visual Studio developer-shell launcher is missing: $vsDevShellLauncher" }
$linkerCommand = Get-Command link.exe -ErrorAction Stop | Select-Object -First 1
$clCommand = Get-Command cl.exe -ErrorAction Stop | Select-Object -First 1
if ($linkerCommand.CommandType -ne 'Application' -or $clCommand.CommandType -ne 'Application') { throw 'MSVC linker/compiler did not resolve to executable files.' }
if (!$env:VCToolsInstallDir -or !$env:WindowsSdkDir -or !$env:LIB -or !$env:INCLUDE) { throw 'Visual Studio developer environment is incomplete (VC tools, Windows SDK, LIB, or INCLUDE missing).' }
$linkerDirectory = [IO.Path]::GetFullPath((Split-Path -Parent $linkerCommand.Source)).TrimEnd('\')
$pathDirectories = @($env:PATH -split ';' | Where-Object { $_ } | ForEach-Object { [IO.Path]::GetFullPath($_).TrimEnd('\') })
if ($pathDirectories -notcontains $linkerDirectory) { throw 'Resolved MSVC linker directory is not in the captured PATH.' }
$rustfmt = (& $rustup which rustfmt).Trim()
$pwsh = (Get-Command pwsh.exe -ErrorAction Stop).Source
$currentProcessPath = [System.IO.Path]::GetFullPath((Get-Process -Id $PID -ErrorAction Stop).Path)
if ($currentProcessPath -cne [System.IO.Path]::GetFullPath($pwsh)) {
    throw "Preparation must execute inside the pinned PowerShell child. Current process: $currentProcessPath; pinned: $pwsh"
}
$kammi = 'C:\Program Files\KammiV3\local-agent-v03\kammi.exe'
if (!(Test-Path -LiteralPath $kammi -PathType Leaf)) { throw "Authorized local Library CLI is missing: $kammi" }
$sysroot = (& $rustc --print sysroot).Trim()
$activeToolchain = (& $rustup show active-toolchain).Trim()
$rustcDetails = ((& $rustc -Vv) -join "`n").Trim()
$cargoVersion = (& $cargo -V).Trim()
$pwshVersion = (& $pwsh -NoLogo -NoProfile -Command '$PSVersionTable.PSVersion.ToString()').Trim()
$environmentInputs = [ordered]@{}
$fixedEnvironmentNames = @('PATH','SystemRoot','WINDIR','COMSPEC','PATHEXT','TEMP','TMP','USERPROFILE','HOMEDRIVE','HOMEPATH','HOME','APPDATA','LOCALAPPDATA','COMPUTERNAME','USERNAME','USERDOMAIN','OS','PROCESSOR_ARCHITECTURE','PROCESSOR_IDENTIFIER','NUMBER_OF_PROCESSORS','ProgramFiles','ProgramFiles(x86)','CommonProgramFiles','CommonProgramFiles(x86)','PSModulePath','RUST_LOG','RUSTFLAGS','CARGO_ENCODED_RUSTFLAGS','RUSTC_WRAPPER','RUSTC_WORKSPACE_WRAPPER','CARGO_HOME','RUSTUP_HOME','RUSTUP_TOOLCHAIN','CC','CXX','AR','CFLAGS','CXXFLAGS','LDFLAGS','LINK','LIB','INCLUDE','RUSTC','RUSTDOC','RUSTDOCFLAGS','RUSTC_BOOTSTRAP','CARGO_BUILD_TARGET','CARGO_BUILD_JOBS','CARGO_INCREMENTAL','CARGO_NET_OFFLINE','CARGO_TARGET_DIR')
$dynamicEnvironmentNames = @([Environment]::GetEnvironmentVariables('Process').Keys | ForEach-Object { [string]$_ } | Where-Object { $_ -match '^(CARGO_(PROFILE|BUILD|TARGET|REGISTRIES)_|RUST|VS|VC|VSCMD|WindowsSdk)' -and $_ -notmatch '(?i)(TOKEN|PASSWORD|SECRET|CREDENTIAL|AUTH|PRIVATE|LICENSE|KEY)' })
$environmentNames = @($fixedEnvironmentNames + $dynamicEnvironmentNames | Sort-Object -Unique)
foreach ($name in $environmentNames) {
    $value = [Environment]::GetEnvironmentVariable($name,'Process')
    $environmentInputs[$name] = if ($null -eq $value) { [ordered]@{present=$false} } else { [ordered]@{present=$true;length=$value.Length;sha256=Get-BytesSha256 ([System.Text.Encoding]::UTF8.GetBytes($value))} }
}
$namesJson = ConvertTo-Json -InputObject @($environmentNames) -Compress
$namesB64 = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($namesJson))
$childCode = @'
$ErrorActionPreference='Stop'
$names=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('__NAMES_B64__')) | ConvertFrom-Json
$inputs=[ordered]@{}
foreach ($name in $names) {
  $value=[Environment]::GetEnvironmentVariable([string]$name,'Process')
  if ($null -eq $value) { $inputs[[string]$name]=[ordered]@{present=$false} }
  else {
    $bytes=[Text.Encoding]::UTF8.GetBytes($value)
    $hash=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes)).ToLowerInvariant()
    $inputs[[string]$name]=[ordered]@{present=$true;length=$value.Length;sha256=$hash}
  }
}
$lines=foreach ($name in @($inputs.Keys | Sort-Object)) {
  $entry=$inputs[$name]
  if (!$entry.present) { '{0}|absent' -f $name } else { '{0}|present|{1}|{2}' -f $name,[int]$entry.length,[string]$entry.sha256 }
}
$fingerprint=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes(($lines -join [char]10) + [char]10))).ToLowerInvariant()
$processPath=[IO.Path]::GetFullPath((Get-Process -Id $PID).Path)
ConvertTo-Json -InputObject ([ordered]@{process_path=$processPath;inputs=$inputs;fingerprint_sha256=$fingerprint}) -Compress -Depth 8
'@
$childCode = $childCode.Replace('__NAMES_B64__',$namesB64)
$encodedChildCode = [Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($childCode))
$childParityOutput = @(& $pwsh -NoLogo -NoProfile -NonInteractive -EncodedCommand $encodedChildCode)
$childParityExit = $LASTEXITCODE
if ($childParityExit -ne 0 -or $childParityOutput.Count -ne 1) {
    throw "Nested PowerShell environment parity probe failed (exit $childParityExit)."
}
$childParity = ([string]$childParityOutput[0]) | ConvertFrom-Json -AsHashtable
if ([System.IO.Path]::GetFullPath([string]$childParity.process_path) -cne [System.IO.Path]::GetFullPath($pwsh)) {
    throw 'Nested parity probe did not run in the pinned PowerShell executable.'
}
$parentFingerprint = Get-EnvironmentFingerprint $environmentInputs
if ([string]$childParity.fingerprint_sha256 -cne $parentFingerprint) {
    throw 'Nested PowerShell environment differs from the preparation environment.'
}
foreach ($name in $environmentInputs.Keys) {
    $parentValue = $environmentInputs[$name]
    $childValue = $childParity.inputs[$name]
    if ($null -eq $childValue -or [bool]$childValue.present -ne [bool]$parentValue.present) {
        throw "Nested PowerShell environment presence mismatch: $name"
    }
    if ($parentValue.present -and ([int]$childValue.length -ne [int]$parentValue.length -or [string]$childValue.sha256 -cne [string]$parentValue.sha256)) {
        throw "Nested PowerShell environment value mismatch: $name"
    }
}
$environmentParity = [ordered]@{
    status='PASS'
    variable_count=$environmentInputs.Count
    parent_fingerprint_sha256=$parentFingerprint
    child_fingerprint_sha256=[string]$childParity.fingerprint_sha256
    pinned_process_path=$currentProcessPath
    nested_process_path=[string]$childParity.process_path
}
$toolPaths = [System.Collections.Generic.List[object]]::new()
foreach ($entry in @(@{name='cargo';path=$cargo},@{name='rustc';path=$rustc},@{name='rustdoc';path=$rustdoc},@{name='rustfmt';path=$rustfmt},@{name='rustup';path=$rustup},@{name='pwsh';path=$pwsh},@{name='kammi-library-cli';path=$kammi},@{name='vs-dev-shell-launcher';path=$vsDevShellLauncher},@{name='msvc-linker';path=$linkerCommand.Source},@{name='msvc-compiler';path=$clCommand.Source})) {
    $toolPaths.Add([ordered]@{name=$entry.name;path=$entry.path;bytes=[int64](Get-Item -LiteralPath $entry.path).Length;sha256=Get-Sha256 $entry.path})
}
$systemLinkers = [System.Collections.Generic.List[object]]::new()
foreach ($name in @('link.exe','cl.exe','lib.exe','lld-link.exe')) {
    $command = Get-Command $name -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($command) { $systemLinkers.Add([ordered]@{name=$name;available=$true;path=$command.Source;sha256=Get-Sha256 $command.Source}) }
    else { $systemLinkers.Add([ordered]@{name=$name;available=$false;path=$null;sha256=$null}) }
}
$toolchain = [ordered]@{
    schema='tq-eq1-toolchain-manifest/v1';identity='tq-r01-eq1-toolchain-v04-attempt17';recorded_utc=[DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
    active_toolchain=$activeToolchain;cargo_version=$cargoVersion;rustc_details=$rustcDetails;sysroot=$sysroot;host_target='x86_64-pc-windows-msvc';powershell_version=$pwshVersion
    installed_targets=@((& $rustup target list --installed) | ForEach-Object { $_.Trim() })
    attempt_id='tq-r01-eq1-v04-attempt17';tools=@($toolPaths.ToArray());visual_studio_developer_environment=[ordered]@{installation_path=$vsInstallPath;launch_script=$vsDevShellLauncher;architecture='amd64';host_architecture='amd64';selected_linker_path=$linkerCommand.Source;selected_linker_sha256=Get-Sha256 $linkerCommand.Source;selected_compiler_path=$clCommand.Source;selected_compiler_sha256=Get-Sha256 $clCommand.Source};system_linker_resolution=@($systemLinkers.ToArray());environment_inputs=$environmentInputs;environment_child_parity=$environmentParity;cargo_configs=$cargoConfigs
    applicable_configuration='Per-package [profile.release] binds opt-level=3, fat LTO, one codegen unit, panic=abort; V04 guard sets build jobs=1, incremental=0, offline=true; no RUSTFLAGS override. MSVC x64/amd64 Developer PowerShell environment is captured and reloaded for every planned command.'
}
$toolchainPath = Join-Path $evidence 'toolchain-manifest-v04.json'
Write-NewJson $toolchainPath $toolchain
$toolchainHash = Get-Sha256 $toolchainPath

$os = Get-CimInstance Win32_OperatingSystem
$cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
$dVolume = Get-Volume -DriveLetter D
if (!(Test-Path -LiteralPath $target -PathType Container)) { throw "Authorized Cargo target is missing: $target" }
if ([int64]$dVolume.SizeRemaining -lt 1GB) { throw 'D: is below the inherited Cargo start floor.' }
if ([int64]$os.FreePhysicalMemory * 1KB -lt 2GB) { throw 'Available memory is below the inherited 2 GiB operational stop threshold.' }
$resource = [ordered]@{
    schema='tq-eq1-resource-passport/v1';identity='tq-r01-eq1-resource-passport-v04-attempt17';recorded_utc=[DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
    host=$env:COMPUTERNAME;os_caption=$os.Caption;os_version=$os.Version;os_build=$os.BuildNumber;processor=$cpu.Name;logical_processors=$cpu.NumberOfLogicalProcessors;cores=$cpu.NumberOfCores
    available_physical_memory_bytes=[int64]$os.FreePhysicalMemory*1KB;D_free_bytes=[int64]$dVolume.SizeRemaining;authorized_target=$target;authorized_target_exists=$true
    authorized_target_write_boundary='D: Cargo target only';source_storage='C: experiment workspace';G_redirected=$false;browser_intervention='none'
}
$resourcePath = Join-Path $evidence 'resource-passport-v04.json'
Write-NewJson $resourcePath $resource
$resourceHash = Get-Sha256 $resourcePath

$depReport = [ordered]@{
    schema='tq-eq1-dependency-reconciliation/v4';identity='tq-r01-eq1-dependency-reconciliation-v04-attempt17';status='PREPARED_FOR_FREEZE_A';recorded_utc=[DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
    v03_parent=[ordered]@{library_run='research:run:turboquant-refinery-r01-eq1:v03-complete-nonpromotable-20261205-045309z-r2:a001';candidate_observed_lock_sha256='92184e378ea725522f183ee266fe9b14d5472aa9d9d7a55375a479eb8752bba5';candidate_observed_lock_bytes=58496;directive_start_file='dependencies-v04/candidate-lock-observed-v03.lock'}
    incumbent_reconciliation=[ordered]@{pre_repair_sha256=Get-Sha256 (Join-Path $dependencies 'incumbent-lock-before-repair.lock');pre_repair_root='phoenix-turboquant';post_repair_root='phoenix-turboquant-reference';post_repair_sha256=Get-Sha256 (Join-Path $exp 'reference\compiled-incumbent\Cargo.lock');change='V04-copy-only root package name correction; no registry record changed';v03_untouched=$true}
    commands=@($dependencyRecords.ToArray())
    resolved_local_path_manifests=@($allResolvedLocal | Sort-Object)
    resolved_package_names=@($resolvedPackageNames | Sort-Object)
    graph_comparisons=[ordered]@{standalone_registry_inventory_equals=($registryGraphs['incumbent-standalone'] -eq $registryGraphs['candidate-standalone']);standalone_resolved_graph_equals=($resolvedGraphs['incumbent-standalone'] -eq $resolvedGraphs['candidate-standalone']);harness_registry_inventory_equals_candidate_adapter=($registryGraphs['harness-runner-default'] -eq $registryGraphs['candidate-package-tests']);harness_registry_inventory_equals_reference_adapter=($registryGraphs['harness-runner-default'] -eq $registryGraphs['reference-package-tests']);note='Standalone incumbent and candidate normalized resolved graphs must match; registry inventories and Cargo feature-tree outputs are separately bound for all six command families. Harness and adapter families intentionally retain their separately measured resolutions.'}
    active_local_path_dependency=[ordered]@{package='phoenix-memory-embeddings';root=$activeLocalRoot;workspace_manifest=$activeWorkspaceManifest;workspace_manifest_sha256=Get-Sha256 $activeWorkspaceManifest;file_count=$activeLocalFiles.Count;tree_sha256=$activeLocalTree;files=@($activeLocalFiles)}
    optional_path_dependencies=@($optionalManifests | ForEach-Object { [ordered]@{name=$_.name;manifest=$_.manifest;manifest_sha256=Get-Sha256 $_.manifest;workspace_manifest=$_.workspace;workspace_manifest_sha256=Get-Sha256 $_.workspace;activated_by=$_.activated_by;active_in_v04=$false} })
    dormant_feature_statement='Only default features are enabled for incumbent/candidate; harness alloc-census is enabled only for its instrument build. embedding-runner, embedding-qualification, corpus-census, and frozen-gate are inactive.'
    cargo_configuration=[ordered]@{found_count=$cargoConfigs.Count;files=$cargoConfigs;all_discovered_configs_recorded=$true}
    pre_freeze_fetch=[ordered]@{status='COMPLETE';commands='cargo fetch --locked for incumbent, candidate, harness and both package-test adapters';lock_mutation_after_fetch='none observed; all following metadata/tree inspections used --locked --offline'}
    toolchain_manifest_sha256=$toolchainHash
    limitations=@('This report binds the resolved graph for the six intended command families; dormant optional dependency source code is not compiled or treated as active evidence.','System linker tools not found by command resolution are recorded as unavailable; actual build output will establish whether the selected Rust toolchain link path works.')
}
$dependencyPath = Join-Path $evidence 'dependency-reconciliation-v04.json'
Write-NewJson $dependencyPath $depReport
$dependencyHash = Get-Sha256 $dependencyPath

$v03Treatment = Get-Content -LiteralPath $v03TreatmentPath -Raw | ConvertFrom-Json -AsHashtable
$referenceEntries = Get-Entries (Join-Path $exp 'reference\compiled-incumbent') 'reference/compiled-incumbent'
$candidateEntries = Get-Entries (Join-Path $exp 'candidate\phoenix-turboquant-candidate') 'candidate/phoenix-turboquant-candidate'
$harnessEntries = Get-Entries (Join-Path $exp 'harness') 'harness'
$v03Treatment.identity = 'tq-r01-eq1-treatments-v04-attempt17'
$v03Treatment.schema = 'tq-eq1-treatment-manifest/v4'
$v03Treatment.frozen_utc = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
$v03Treatment.authority = 'owner-go-issued-2026-12-05'
$v03Treatment.status = 'PREPARED_FOR_FREEZE_A'
$v03Treatment.parent.owner_directive_sha256 = $directiveHash
$v03Treatment.parent.ii02a_generator_sha256 = $generatorHash
$v03Treatment.parent.v03_treatment_manifest_sha256 = $v03TreatmentHash
$v03Treatment.parent.v03_domain_manifest_sha256 = $v03DomainHash
$v03Treatment.parent.v03_fixture_manifest_sha256 = $v03FixturesHash
$v03Treatment.parent.v04_dependency_reconciliation_sha256 = $dependencyHash
$v03Treatment.parent.v04_toolchain_manifest_sha256 = $toolchainHash
$v03Treatment.parent.package_tree_sha256 = 'e6ecca016efbdf632d73f49e4ff8781e4650c0affab8cac0ca4b9b64f64f0118'
$v03Treatment.parent.package_file_count = 37
$v03Treatment.parent.source_snapshot_manifest_sha256 = Get-Sha256 (Join-Path $exp 'reference\frozen-incumbent\SOURCE-MANIFEST.json')
foreach ($treatment in $v03Treatment.treatments) {
    if ($treatment.id -eq 'ENC-BASELINE') { $files=$referenceEntries }
    elseif ($treatment.id -eq 'ENC-DIRECT') { $files=$candidateEntries }
    else { throw "Unexpected treatment identity: $($treatment.id)" }
    $treatment.package_files = @($files | ForEach-Object { [ordered]@{path=$_.path;bytes=$_.bytes;sha256=$_.sha256} })
    $treatment.package_tree_sha256 = Get-TreeHash $files
}
$v03Treatment.shared_harness.files = @($harnessEntries | ForEach-Object { [ordered]@{path=$_.path;bytes=$_.bytes;sha256=$_.sha256} })
$v03Treatment.shared_harness.tree_sha256 = Get-TreeHash $harnessEntries
$v03Treatment.lineage_v04 = [ordered]@{run_identity='tq-r01-eq1-v04-clean-reconciliation-attempt17';dependency_reconciliation_sha256=$dependencyHash;toolchain_manifest_sha256=$toolchainHash;owner_directive_sha256=$directiveHash;v03_measurements_pooled=$false}
$treatmentPath = Join-Path $evidence 'treatment-manifest-v04.json'
Write-NewJson $treatmentPath $v03Treatment
$treatmentHash = Get-Sha256 $treatmentPath

$domain = Get-Content -LiteralPath $v03DomainPath -Raw | ConvertFrom-Json -AsHashtable
$domain.schema = 'tq-eq1-domain-manifest/v4'
$domain.identity = 'tq-r01-eq1-domain-v04-attempt17'
$domain.frozen_utc = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
$domain.source_treatment_manifest_sha256 = $treatmentHash
$domain.parent_v03_domain_manifest_sha256 = $v03DomainHash
$domain.owner_directive_sha256 = $directiveHash
foreach ($pair in @(@{list='timing_identities';count='timing_identity_count';hash='timing_domain_sha256'},@{list='allocation_identities';count='allocation_identity_count';hash='allocation_domain_sha256'},@{list='lifecycle_identities';count='lifecycle_identity_count';hash='lifecycle_domain_sha256'})) {
    $values = @($domain[$pair.list])
    $digest = Get-BytesSha256 ([System.Text.Encoding]::UTF8.GetBytes(($values -join "`n") + "`n"))
    if ($values.Count -ne [int]$domain[$pair.count] -or $digest -ne [string]$domain[$pair.hash]) { throw "V03 ordered domain failed independent hash check: $($pair.list)" }
}
if ([int]$domain.timing_identity_count -ne 784 -or [int]$domain.allocation_identity_count -ne 84 -or [int]$domain.lifecycle_identity_count -ne 24) { throw 'Unexpected inherited domain counts.' }
$domain.status = 'PREPARED_FOR_FREEZE_A_NOT_MEASURED'
$domainPath = Join-Path $evidence 'domain-manifest-v04.json'
Write-NewJson $domainPath $domain
$domainHash = Get-Sha256 $domainPath

$sourceManifest = [ordered]@{
    schema='tq-eq1-clean-source-manifest/v1';identity='tq-r01-eq1-source-manifest-v04-clean';status='PREPARED_FOR_FREEZE_A';recorded_utc=[DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
    authority=[ordered]@{directive_sha256=$directiveHash;directive_copy='evidence/owner-directive-v04.txt';owner_go_issuance_sha256=$ownerGoHash;owner_go_issuance_record='evidence/owner-go-issuance-v04.txt'}
    predecessor=[ordered]@{run=$depReport.v03_parent.library_run;treatment_manifest_sha256=$v03TreatmentHash;domain_manifest_sha256=$v03DomainHash;fixture_manifest_sha256=$v03FixturesHash;historical_metrics_pooled=$false}
    current_inputs=[ordered]@{treatment_manifest_sha256=$treatmentHash;domain_manifest_sha256=$domainHash;fixture_manifest_sha256=$fixtureHash;dependency_reconciliation_sha256=$dependencyHash;toolchain_manifest_sha256=$toolchainHash;resource_passport_sha256=$resourceHash;active_local_dependency_tree_sha256=$activeLocalTree;active_local_workspace_manifest_sha256=(Get-Sha256 $activeWorkspaceManifest)}
    code_trees=@([ordered]@{root='reference/compiled-incumbent';sha256=(Get-TreeHash $referenceEntries);file_count=$referenceEntries.Count},[ordered]@{root='candidate/phoenix-turboquant-candidate';sha256=(Get-TreeHash $candidateEntries);file_count=$candidateEntries.Count},[ordered]@{root='harness';sha256=(Get-TreeHash $harnessEntries);file_count=$harnessEntries.Count},[ordered]@{root='local/phoenix-memory-embeddings';sha256=$activeLocalTree;file_count=$activeLocalFiles.Count})
    scope_note='Fresh V04 assembly and domain manifests; inherited V03 lists define domain only. V03 outcomes remain non-promotable history.'
}
$sourceManifestPath = Join-Path $evidence 'source-manifest-clean-v04.json'
Write-NewJson $sourceManifestPath $sourceManifest
$sourceManifestHash = Get-Sha256 $sourceManifestPath

$premeasurementFiles = [System.Collections.Generic.List[object]]::new()
$premeasurementSeen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
$historicalV01Contract = Join-Path $exp 'TQ-EQ1-EXECUTION-CONTRACT-V01.md'
Add-FileRecord $premeasurementFiles $premeasurementSeen $historicalV01Contract 'historical V01 execution-contract template retained byte-for-byte; not V04 authority'
foreach ($path in @($directiveCopy,$ownerGoPath,(Join-Path $evidence 'TQ-EQ1-V04-EXECUTION-CONTRACT.md'),$fixturePath,$treatmentPath,$domainPath,$dependencyPath,$toolchainPath,$resourcePath,$sourceManifestPath,(Join-Path $evidence 'guard-synthetic\source-guard-verification-v04.json'),(Join-Path $evidence 'guard-synthetic\source-guard-wrapper-smoke-v04.json'),(Join-Path $evidence 'guard-synthetic\source-guard-wrapper-smoke-v04-r2.json'),(Join-Path $evidence 'guard-synthetic\source-guard-wrapper-smoke-v04-r3.json'),(Join-Path $evidence 'guard-synthetic\Probe-Guard-v04.ps1'),(Join-Path $evidence 'guard-synthetic\input\held.txt'),(Join-Path $evidence 'guard-synthetic\input\replacement.bin'),$generator,(Join-Path $repo 'phoenix-native\Cargo.toml'),(Join-Path $exp 'scripts\Invoke-WithFrozenReadGuard-v04.ps1'),(Join-Path $exp 'scripts\Test-FrozenInventory-v04.ps1'))) {
    Add-FileRecord $premeasurementFiles $premeasurementSeen $path 'current V04 input or declared source/tooling parent'
}
$currentGuardFiles = Get-ChildItem -LiteralPath $guardRoot -Recurse -File -Force | Sort-Object FullName
foreach ($guardFile in $currentGuardFiles) {
    Add-FileRecord $premeasurementFiles $premeasurementSeen $guardFile.FullName 'complete A17-r1 synthetic guard qualification and immutable guard evidence'
}
$priorEvidenceDir = Join-Path $evidence 'prior-attempt-v04'
foreach ($priorFile in (Get-ChildItem -LiteralPath $priorEvidenceDir -Recurse -File -Force | Sort-Object FullName)) { Add-FileRecord $premeasurementFiles $premeasurementSeen $priorFile.FullName 'immutable prior V04 attempt evidence' }
$premeasurement = [ordered]@{
    schema='tq-eq1-premeasurement-bindings/v4';identity='tq-r01-eq1-premeasurement-v04-attempt17';status='BOUND_BEFORE_FREEZE_A';recorded_utc=[DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
    owner_directive_sha256=$directiveHash;owner_go_issuance_sha256=$ownerGoHash;historical_templates=[ordered]@{v01_execution_contract_sha256=(Get-Sha256 $historicalV01Contract);v01_is_v04_authority=$false};v03_historical_inputs=[ordered]@{treatment_manifest_sha256=$v03TreatmentHash;domain_manifest_sha256=$v03DomainHash;fixture_manifest_sha256=$v03FixturesHash}
    current_bindings=[ordered]@{treatment_manifest_sha256=$treatmentHash;domain_manifest_sha256=$domainHash;fixture_manifest_sha256=$fixtureHash;dependency_reconciliation_sha256=$dependencyHash;toolchain_manifest_sha256=$toolchainHash;source_manifest_sha256=$sourceManifestHash;guard_wrapper_receipt_sha256=(Get-Sha256 $guardReceiptPath);guard_wrapper_script_sha256=(Get-Sha256 $guardWrapperPath)}
    domain_counts=[ordered]@{timing_identities=$domain.timing_identity_count;allocation_identities=$domain.allocation_identity_count;lifecycle_identities=$domain.lifecycle_identity_count;timing_measured=684;warmups=100;correctness=336;numeric_boundaries=48;invalid_inputs=6}
    files=@($premeasurementFiles.ToArray());measurements_started=$false;integration_authority='none';scientific_promotion=$false
}
$premeasurementPath = Join-Path $evidence 'premeasurement-bindings-v04.json'
Write-NewJson $premeasurementPath $premeasurement
$premeasurementHash = Get-Sha256 $premeasurementPath

$scopeDefinitions = @(
    [ordered]@{id='reference-compiled';full_path=(Join-Path $exp 'reference\compiled-incumbent')},
    [ordered]@{id='candidate';full_path=(Join-Path $exp 'candidate\phoenix-turboquant-candidate')},
    [ordered]@{id='harness';full_path=(Join-Path $exp 'harness')},
    [ordered]@{id='scripts';full_path=(Join-Path $exp 'scripts')},
    [ordered]@{id='frozen-incumbent-archive';full_path=(Join-Path $exp 'reference\frozen-incumbent')},
    [ordered]@{id='dependency-reconciliation-records';full_path=$dependencies},
    [ordered]@{id='source-guard-qualification';full_path=(Join-Path $evidence 'guard-synthetic')},
    [ordered]@{id='active-local-path-crate';full_path=$activeLocalRoot},
    [ordered]@{id='prior-attempt-lineage';full_path=(Join-Path $evidence 'prior-attempt-v04')}
)
$frozenFiles = [System.Collections.Generic.List[object]]::new()
foreach ($scope in $scopeDefinitions) {
    foreach ($file in (Get-ChildItem -LiteralPath $scope.full_path -Recurse -File -Force | Sort-Object FullName)) {
        if (($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw "Reparse point in scope: $($file.FullName)" }
        $frozenFiles.Add([ordered]@{scope=$scope.id;full_path=[System.IO.Path]::GetFullPath($file.FullName);bytes=[int64]$file.Length;sha256=Get-Sha256 $file.FullName})
    }
}
$individualPaths = [System.Collections.Generic.List[string]]::new()
foreach ($path in @(
    (Join-Path $exp 'TQ-EQ1-EXECUTION-CONTRACT-V01.md'),
    (Join-Path $evidence 'TQ-EQ1-V04-EXECUTION-CONTRACT.md'),$directiveCopy,$ownerGoPath,$fixturePath,$treatmentPath,$domainPath,$dependencyPath,$toolchainPath,$resourcePath,$sourceManifestPath,$premeasurementPath,$generator,$activeWorkspaceManifest,
    (Join-Path $repo 'rust-native\phoenix\Cargo.toml'),
    (Join-Path $repo 'rust-native\phoenix\crates\phoenix-embed\Cargo.toml'),
    (Join-Path $repo 'rust-native\phoenix\crates\phoenix-chunker\Cargo.toml'),
    (Join-Path $repo 'rust-native\phoenix\crates\phoenix-types\Cargo.toml'),
    (Join-Path $repo 'phoenix-native\crates\phoenix-memory-contract\Cargo.toml'),
    (Join-Path $repo 'phoenix-native\crates\phoenix-graph-generation-v2\Cargo.toml')
)) { $individualPaths.Add([System.IO.Path]::GetFullPath($path)) }
foreach ($config in $cargoConfigs) { $individualPaths.Add([System.IO.Path]::GetFullPath($config.path)) }
foreach ($tool in $toolPaths) { $individualPaths.Add([System.IO.Path]::GetFullPath($tool.path)) }
$frozenPathSet = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
foreach ($entry in $frozenFiles) { [void]$frozenPathSet.Add([System.IO.Path]::GetFullPath($entry.full_path)) }
foreach ($path in ($individualPaths | Sort-Object -Unique)) {
    if (!$frozenPathSet.Contains($path)) {
        $item = Get-Item -LiteralPath $path
        $frozenFiles.Add([ordered]@{scope='individual-input';full_path=$path;bytes=[int64]$item.Length;sha256=Get-Sha256 $path})
        [void]$frozenPathSet.Add($path)
    }
}
$scopedPaths = @{}
foreach ($entry in $frozenFiles) {
    $key = [System.IO.Path]::GetFullPath($entry.full_path)
    if ($scopedPaths.ContainsKey($key)) { throw "Duplicate file across Freeze A scopes: $key" }
    $scopedPaths[$key] = $true
}

$plannedOutputs = [System.Collections.Generic.List[string]]::new()
$plannedOutputSet = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
function Add-V04Output([string]$RelativePath) {
    $normalized = $RelativePath.Replace([char]92,[char]47).TrimStart('/')
    if ($normalized -match '(^|/)\.\.?(/|$)' -or $normalized -match '^[A-Za-z]:') { throw "Unsafe planned output path: $RelativePath" }
    if (!$plannedOutputSet.Add($normalized)) { throw "Duplicate planned output path: $normalized" }
    $plannedOutputs.Add($normalized)
}
$commandPlans = [System.Collections.Generic.List[object]]::new()
function Add-V04CommandPlan([string]$Id,[string]$Executable,[string]$WorkingDirectory,[string[]]$ArgList,[string[]]$PayloadOutputs=@()) {
    $stdout = "evidence/raw/$Id.stdout.log"
    $stderr = "evidence/raw/$Id.stderr.log"
    $receipt = "evidence/receipts/$Id.json"
    Add-V04Output $stdout
    Add-V04Output $stderr
    Add-V04Output $receipt
    foreach ($output in $PayloadOutputs) { Add-V04Output $output }
    $commandPlans.Add([ordered]@{
        command_id=$Id;executable=[System.IO.Path]::GetFullPath($Executable);working_directory=[System.IO.Path]::GetFullPath($WorkingDirectory)
        arguments=@($ArgList);stdout_path=$stdout;stderr_path=$stderr;command_receipt_path=$receipt;payload_output_paths=@($PayloadOutputs)
    })
}
$harnessManifest = Join-Path $exp 'harness\Cargo.toml'
$candidateTestManifest = Join-Path $exp 'harness\package-tests\candidate\Cargo.toml'
$referenceTestManifest = Join-Path $exp 'harness\package-tests\reference\Cargo.toml'
$fixtureArg = $fixturePath
$runnerArchive = Join-Path $evidence 'bin\eq1-runner-v04.exe'
$allocArchive = Join-Path $evidence 'bin\eq1-alloc-v04.exe'
$guardProbeScript = Join-Path $evidence 'guard-synthetic\Probe-Guard-v04.ps1'
$guardProbeHeld = Join-Path $evidence 'guard-synthetic\input\held.txt'
$guardProbeReplacement = Join-Path $evidence 'guard-synthetic\input\replacement.bin'
Add-V04CommandPlan 'guard-probe-v10' $pwsh $exp @('-NoLogo','-NoProfile','-NonInteractive','-File',$guardProbeScript,'-ProtectedPath',$guardProbeHeld,'-ReplacementPath',$guardProbeReplacement)
Add-V04CommandPlan 'build-runner-v04' $cargo (Join-Path $exp 'harness') @('build','--release','--frozen','--manifest-path',$harnessManifest,'--bin','eq1-runner')
Add-V04CommandPlan 'build-alloc-v04' $cargo (Join-Path $exp 'harness') @('build','--release','--frozen','--manifest-path',$harnessManifest,'--features','alloc-census','--bin','eq1-alloc')
$runnerSource=Join-Path $target 'release\eq1-runner.exe'
$allocSource=Join-Path $target 'release\eq1-alloc.exe'
$archiveScript=Join-Path $exp 'scripts\Archive-V04Executables.ps1'
$copyReceiptOutput='evidence/receipts/freeze-b-copy-verification-v04.json'
$freezeBManifestOutput='evidence/freeze-b-v04.json'
$freezeBReceiptOutput='evidence/freeze-b-v04-receipt.json'
Add-V04CommandPlan 'archive-executables-v04' $pwsh $exp @('-NoLogo','-NoProfile','-NonInteractive','-File',$archiveScript,'-FreezeManifestPath',(Join-Path $evidence 'freeze-a-v04.json'),'-FreezeReceiptPath',(Join-Path $evidence 'freeze-a-v04-receipt.json'),'-RunnerSourcePath',$runnerSource,'-AllocationSourcePath',$allocSource,'-RunnerArchivePath',$runnerArchive,'-AllocationArchivePath',$allocArchive,'-CopyReceiptPath',(Join-Path $exp $copyReceiptOutput),'-FreezeBManifestPath',(Join-Path $exp $freezeBManifestOutput),'-FreezeBReceiptPath',(Join-Path $exp $freezeBReceiptOutput)) @('evidence/bin/eq1-runner-v04.exe','evidence/bin/eq1-alloc-v04.exe',$copyReceiptOutput,$freezeBManifestOutput,$freezeBReceiptOutput)
Add-V04CommandPlan 'test-candidate-contracts-v04' $cargo (Join-Path $exp 'harness\package-tests\candidate') @('test','--release','--frozen','--manifest-path',$candidateTestManifest,'--test','contracts')
Add-V04CommandPlan 'test-candidate-allocations-v04' $cargo (Join-Path $exp 'harness\package-tests\candidate') @('test','--release','--frozen','--manifest-path',$candidateTestManifest,'--test','allocations')
Add-V04CommandPlan 'test-reference-contracts-v04' $cargo (Join-Path $exp 'harness\package-tests\reference') @('test','--release','--frozen','--manifest-path',$referenceTestManifest,'--test','contracts')
Add-V04CommandPlan 'test-reference-allocations-v04' $cargo (Join-Path $exp 'harness\package-tests\reference') @('test','--release','--frozen','--manifest-path',$referenceTestManifest,'--test','allocations')
Add-V04CommandPlan 'test-harness-v04' $cargo (Join-Path $exp 'harness') @('test','--release','--frozen','--manifest-path',$harnessManifest)
$verificationOutput = 'evidence/receipts/verification-v04.json'
$timingOutput = 'evidence/raw/timing-v04.jsonl'
$allocationOutput = 'evidence/raw/allocations-v04.jsonl'
$lifecycleOutput = 'evidence/raw/lifecycle-v04.jsonl'
$artifactOutput = @('evidence/artifacts/4096-isotropic-d768-2bit-enc-baseline.phxq1','evidence/artifacts/4096-isotropic-d768-2bit-enc-direct.phxq1','evidence/artifacts/4096-isotropic-d768-4bit-enc-baseline.phxq1','evidence/artifacts/4096-isotropic-d768-4bit-enc-direct.phxq1')
$phaseOutput = 'evidence/raw/phases-v04.jsonl'
$memoryOutput = 'evidence/raw/memory-v04.json'
Add-V04CommandPlan 'verify-v04' $runnerArchive $exp @('verify',(Join-Path $exp $verificationOutput)) @($verificationOutput)
Add-V04CommandPlan 'timing-v04' $runnerArchive $exp @('timing',$fixtureArg,(Join-Path $exp $timingOutput),'--extended') @($timingOutput)
Add-V04CommandPlan 'allocations-v04' $allocArchive $exp @($fixtureArg,(Join-Path $exp $allocationOutput),'--extended') @($allocationOutput)
Add-V04CommandPlan 'lifecycle-v04' $runnerArchive $exp @('lifecycle',$fixtureArg,(Join-Path $exp $lifecycleOutput),(Join-Path $exp 'evidence\artifacts')) (@($lifecycleOutput)+$artifactOutput)
Add-V04CommandPlan 'phases-v04' $runnerArchive $exp @('phases',$fixtureArg,(Join-Path $exp $phaseOutput)) @($phaseOutput)
Add-V04CommandPlan 'process-memory-v04' $pwsh $exp @('-NoLogo','-NoProfile','-NonInteractive','-File',(Join-Path $exp 'scripts\Sample-ProcessMemory.ps1'),'-Runner',$runnerArchive,'-FixtureManifest',$fixtureArg,'-OutputPath',(Join-Path $exp $memoryOutput),'-IncludeExtended') @($memoryOutput)
$finalizerPath=Join-Path $evidence 'execution-finalizer-v04.json'
$finalizerScript=Join-Path $exp 'scripts\Finalize-V04Execution.ps1'
Add-V04CommandPlan 'finalize-v04' $pwsh $exp @('-NoLogo','-NoProfile','-NonInteractive','-File',$finalizerScript,'-FreezeManifestPath',(Join-Path $evidence 'freeze-a-v04.json'),'-FreezeReceiptPath',(Join-Path $evidence 'freeze-a-v04-receipt.json'),'-OutputPath',$finalizerPath) @('evidence/execution-finalizer-v04.json')
$reportScript=Join-Path $exp 'scripts\Write-V04Reports.ps1'
$reportPath=Join-Path $evidence 'TQ-EQ1-V04-RECONCILIATION-REPORT.md'
$closeoutPath=Join-Path $evidence 'TQ-EQ1-V04-SCIENTIFIC-CLOSEOUT.md'
Add-V04CommandPlan 'reports-v04' $pwsh $exp @('-NoLogo','-NoProfile','-NonInteractive','-File',$reportScript,'-FinalizerPath',$finalizerPath,'-ReconciliationReportPath',$reportPath,'-ScientificCloseoutPath',$closeoutPath) @('evidence/TQ-EQ1-V04-RECONCILIATION-REPORT.md','evidence/TQ-EQ1-V04-SCIENTIFIC-CLOSEOUT.md')
$libraryScript=Join-Path $exp 'scripts\Write-V04LibraryManifest.ps1'
$libraryManifestPath=Join-Path $evidence 'library-registration-manifest-v04.json'
Add-V04CommandPlan 'library-manifest-v04' $pwsh $exp @('-NoLogo','-NoProfile','-NonInteractive','-File',$libraryScript,'-FreezeManifestPath',(Join-Path $evidence 'freeze-a-v04.json'),'-FinalizerPath',$finalizerPath,'-OutputPath',$libraryManifestPath) @('evidence/library-registration-manifest-v04.json','evidence/library-artifact-preflight-v04.json')
$freezeUtc = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
$libraryStamp = ([DateTime]::Parse($freezeUtc).ToUniversalTime()).ToString('yyyyMMdd-HHmmssZ')
$libraryRunSlug = "v04-clean-reconciliation-$libraryStamp"
$libraryRunKey = "research:run:turboquant-refinery-r01-eq1:$libraryRunSlug"
Add-V04CommandPlan 'library-register-v04' $kammi $exp @('library','register','--manifest',$libraryManifestPath) @('evidence/library-registration-manifest-v04.json.kammi-request.json')
Add-V04CommandPlan 'library-readback-v04' $kammi $exp @('library','receipt',$libraryRunKey)
$readbackAuditScript=Join-Path $exp 'scripts\Verify-V04LibraryReadback.ps1'
$operationEvidencePaths=@(
    (Join-Path $exp 'evidence\raw\library-manifest-v04.stdout.log'),(Join-Path $exp 'evidence\raw\library-manifest-v04.stderr.log'),(Join-Path $exp 'evidence\receipts\library-manifest-v04.json'),
    (Join-Path $exp 'evidence\raw\library-register-v04.stdout.log'),(Join-Path $exp 'evidence\raw\library-register-v04.stderr.log'),(Join-Path $exp 'evidence\receipts\library-register-v04.json'),
    (Join-Path $exp 'evidence\library-registration-manifest-v04.json.kammi-request.json'),
    (Join-Path $exp 'evidence\raw\library-readback-v04.stderr.log'),(Join-Path $exp 'evidence\receipts\library-readback-v04.json')
)
$operationEvidenceJson=ConvertTo-Json -InputObject $operationEvidencePaths -Compress
Add-V04CommandPlan 'library-readback-audit-v04' $pwsh $exp @('-NoLogo','-NoProfile','-NonInteractive','-File',$readbackAuditScript,'-ReadbackPath',(Join-Path $exp 'evidence\raw\library-readback-v04.stdout.log'),'-OperationArtifactsJson',$operationEvidenceJson,'-ManifestPath',$libraryManifestPath,'-OutputPath',(Join-Path $evidence 'receipts\library-registration-readback-v04.json')) @('evidence/receipts/library-registration-readback-v04.json')
foreach ($path in @('evidence/freeze-a-v04.json','evidence/freeze-a-v04-receipt.json')) { Add-V04Output $path }
foreach ($relativeOutput in $plannedOutputs) {
    $fullOutput = [System.IO.Path]::GetFullPath((Join-Path $exp $relativeOutput.Replace('/',[IO.Path]::DirectorySeparatorChar)))
    $parentDirectory = Split-Path -Parent $fullOutput
    if (!(Test-Path -LiteralPath $parentDirectory -PathType Container)) { throw "Planned output parent does not exist before Freeze A: $parentDirectory" }
    if (Test-Path -LiteralPath $fullOutput) { throw "Planned output already exists before Freeze A: $fullOutput" }
}

$freezeManifest = [ordered]@{
    attempt_id='tq-r01-eq1-v04-attempt17';supersedes_attempts=@('tq-r01-eq1-v04-attempt01','tq-r01-eq1-v04-attempt02','tq-r01-eq1-v04-attempt03','tq-r01-eq1-v04-attempt04','tq-r01-eq1-v04-attempt05','tq-r01-eq1-v04-attempt08','tq-r01-eq1-v04-attempt09','tq-r01-eq1-v04-attempt10','tq-r01-eq1-v04-attempt11','tq-r01-eq1-v04-attempt12','tq-r01-eq1-v04-attempt13')
    schema='tq-eq1-freeze-a/v1';identity='tq-r01-eq1-freeze-a-v04-attempt17';status='FROZEN_BEFORE_BUILD_AND_MEASUREMENTS';frozen_utc=$freezeUtc
    authority_directive_sha256=$directiveHash;authority_issuance_record_sha256=$ownerGoHash;owner_run_identity='tq-r01-eq1-v04-clean-reconciliation-attempt17';library_run_key=$libraryRunKey;experiment_root=$exp
    parent_bindings=[ordered]@{prior_attempt_lineage_sha256=(Get-Sha256 (Join-Path $evidence "prior-attempt-v04\attempt-lineage.json"));premeasurement_bindings_sha256=$premeasurementHash;source_manifest_sha256=$sourceManifestHash;treatment_manifest_sha256=$treatmentHash;domain_manifest_sha256=$domainHash;fixture_manifest_sha256=$fixtureHash;dependency_reconciliation_sha256=$dependencyHash;toolchain_manifest_sha256=$toolchainHash;source_guard_manual_receipt_sha256=(Get-Sha256 (Join-Path $evidence 'guard-synthetic\source-guard-verification-v04.json'));source_guard_wrapper_receipt_sha256=(Get-Sha256 (Join-Path $evidence 'guard-synthetic\source-guard-wrapper-smoke-v04-attempt17-r1.json'));source_guard_wrapper_script_sha256=(Get-Sha256 $guardWrapperPath);owner_go_issuance_sha256=$ownerGoHash}
    domain=[ordered]@{timing_identity_count=$domain.timing_identity_count;timing_domain_sha256=$domain.timing_domain_sha256;allocation_identity_count=$domain.allocation_identity_count;allocation_domain_sha256=$domain.allocation_domain_sha256;lifecycle_identity_count=$domain.lifecycle_identity_count;lifecycle_domain_sha256=$domain.lifecycle_domain_sha256}
    execution=[ordered]@{
        target_directory=$target
        environment=[ordered]@{CARGO_HOME=$cargoHome;RUSTUP_HOME=$rustupHome;RUSTC=$rustc;RUSTDOC=$rustdoc;RUST_LOG=$(if($env:RUST_LOG){$env:RUST_LOG}else{'warn'})}
        cargo_build_jobs=1;cargo_incremental=0;cargo_net_offline=$true
        drive_guard=[ordered]@{enabled=$true;letter='D';minimum_start_bytes=1073741824;minimum_run_bytes=536870912}
        memory_guard=[ordered]@{enabled=$true;stop_bytes=2147483648;sample_interval_seconds=2}
        commands=@($commandPlans.ToArray())
        allowed_new_outputs=@($plannedOutputs.ToArray())
    }
    inventory_scopes=@($scopeDefinitions)
    file_count=$frozenFiles.Count
    files=@($frozenFiles.ToArray())
    input_inventory_sha256=Get-BytesSha256 ([System.Text.Encoding]::UTF8.GetBytes((($frozenFiles | ForEach-Object { '{0}|{1}|{2}' -f $_.full_path,$_.bytes,$_.sha256 } | Sort-Object) -join "`n") + "`n"))
    write_surface_note='File-share guard blocks edits/deletes/replacements to listed files; recursive scope comparison detects added/removed paths. Output paths are restricted by this contract.'
}
$freezePath = Join-Path $evidence 'freeze-a-v04.json'
$freezeReceiptPath = Join-Path $evidence 'freeze-a-v04-receipt.json'
Write-NewJson $freezePath $freezeManifest
$freezeHash = Get-Sha256 $freezePath
$freezeReceipt = [ordered]@{
    schema='tq-eq1-freeze-a-receipt/v1';identity='tq-r01-eq1-freeze-a-receipt-v04-attempt17';attempt_id='tq-r01-eq1-v04-attempt17';status='SEALED'
    frozen_utc=$freezeManifest.frozen_utc;freeze_manifest_path=$freezePath;freeze_manifest_sha256=$freezeHash
    input_inventory_sha256=$freezeManifest.input_inventory_sha256;file_count=$freezeManifest.file_count;domain_sha256=$domainHash
    owner_directive_sha256=$directiveHash;owner_go_issuance_sha256=$ownerGoHash;premeasurement_bindings_sha256=$premeasurementHash;measurements_started=$false
}
Write-NewJson $freezeReceiptPath $freezeReceipt

Write-Output (ConvertTo-Json -InputObject ([ordered]@{status='FREEZE_A_SEALED';freeze_manifest_sha256=$freezeHash;freeze_receipt_sha256=(Get-Sha256 $freezeReceiptPath);frozen_file_count=$freezeManifest.file_count;input_inventory_sha256=$freezeManifest.input_inventory_sha256;domain_identity_count=$domain.timing_identity_count;timing_measured=684;allocation_records=84;lifecycle_records=24}) -Compress)
