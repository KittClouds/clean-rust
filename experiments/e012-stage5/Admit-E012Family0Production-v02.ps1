#Requires -Version 5.1
#Requires -RunAsAdministrator
param([Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{64}$')][string]$AdmissionMetadataSha256)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$library = 'C:\ProgramData\Kammi-Library-Custody-v03'
$monitor = Join-Path $library 'live-v01\Invoke-KammiProtectedMonitor-v03.ps1'
$writerPath = Join-Path $library 'runtime\bin\kammi-ledgerd.exe'
$master = Join-Path $library 'live-v01\master.secret'
$base = 'C:\ProgramData\Kammi-E012-Stage5-Relay-Production-v01'
$custody = Join-Path $base 'custody'
$run = 'rdc.e012.pc.family0.stage5.v1'
$stage = 'rdc.e012.pc.family0.stage5.production.v1'
$actor = 'rdc.e012.family0.stage5.relay.v1'
$resource = 'rdc.e012.family0.stage5.cpu.v1'
$taskName = 'E012-Stage5-Relay-Production-Worker-v01'
$acceptance = 'sha256:e979e06d29b8d0412561fafea452c6349b046253152337b27e6a96f674c21fc7'
$systemSid = [Security.Principal.SecurityIdentifier]::new('S-1-5-18')
$adminSid = [Security.Principal.SecurityIdentifier]::new('S-1-5-32-544')
$port = 8765
$priorPath = Join-Path $library 'review\e012-family0-stage5-production-admission-v01.json'
$reportPath = Join-Path $library 'review\e012-family0-stage5-production-admission-v02.json'
$priorDigest = '14D726C36E3089451778B3BF27C626C2D2FA5CCB40B2045D51E979DF286AC75A'
$script:request_path = ''
$report = [ordered]@{schema='kammi.e012.family0.production-admission.v2';status='INCOMPLETE';run_id=$run;
    predecessor_sha256=$priorDigest.ToLowerInvariant();
    stage_id=$stage;role_actor=$actor;protected_panels_opened=0;worker_started=$false}

function Hash-Bytes([byte[]]$Bytes) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try { [BitConverter]::ToString($sha.ComputeHash($Bytes)).Replace('-','').ToLowerInvariant() }
    finally { $sha.Dispose() }
}

function Json-Bytes($Object) {
    return ,([Text.UTF8Encoding]::new($false).GetBytes(($Object | ConvertTo-Json -Depth 12 -Compress)))
}

function Assert-PrivateDirectory([string]$Path) {
    if (!(Get-Item -LiteralPath $Path).PSIsContainer) { throw 'ADMISSION_ROOT_NOT_DIRECTORY' }
    for ($p=Get-Item -LiteralPath $Path; $null -ne $p; $p=$p.Parent) {
        if ($p.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'ADMISSION_ROOT_REPARSE_POINT' }
    }
    $acl = Get-Acl -LiteralPath $Path
    if (!$acl.AreAccessRulesProtected -or $acl.GetOwner([Security.Principal.SecurityIdentifier]).Value -notin @($adminSid.Value,$systemSid.Value)) {
        throw 'ADMISSION_ROOT_OWNER_MISMATCH'
    }
    foreach ($rule in $acl.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier])) {
        if ($rule.AccessControlType -eq 'Allow' -and $rule.IdentityReference.Value -notin @($adminSid.Value,$systemSid.Value)) {
            throw 'ADMISSION_ROOT_ACL_MISMATCH'
        }
    }
}

function Write-PrivateFile([string]$File,[byte[]]$Bytes) {
    $stream = [IO.File]::Open($File,'CreateNew','Write','None')
    try { $stream.Write($Bytes,0,$Bytes.Length); $stream.Flush($true) }
    finally { $stream.Dispose() }
    $acl = [Security.AccessControl.FileSecurity]::new()
    $acl.SetOwner($adminSid)
    $acl.SetAccessRuleProtection($true,$false)
    foreach ($sid in @($adminSid,$systemSid)) {
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($sid,'FullControl','Allow'))
    }
    Set-Acl -LiteralPath $File -AclObject $acl
}

function Send-Ledger([string]$Method,[string]$Path,[System.Collections.IDictionary]$Data,[string]$ActorToken) {
    $script:request_path = $Path
    $client = [Net.Sockets.TcpClient]::new([Net.Sockets.AddressFamily]::InterNetwork)
    try {
        if (!$client.ConnectAsync([Net.IPAddress]::Loopback,$port).Wait(2500)) { throw 'ADMISSION_LEDGER_CONNECT_TIMEOUT' }
        if ((Assert-ConnectedWriter $client) -ne $expectedWriter) { throw 'ADMISSION_LEDGER_PEER_CHANGED' }
        $secret = if ($ActorToken) {$ActorToken} else {[IO.File]::ReadAllText($master).Trim()}
        if ($secret -cnotmatch '^[0-9a-f]{64}$') { throw 'ADMISSION_CREDENTIAL_FORMAT_MISMATCH' }
        $lines = @("$Method $Path HTTP/1.0",'Host: 127.0.0.1:8765',"Authorization: Bearer $secret",'Connection: close')
        if ($Data) {
            $content = Json-Bytes $Data
            $lines += 'Content-Type: application/json',"Content-Length: $($content.Length)"
        }
        $headers = [Text.Encoding]::ASCII.GetBytes((($lines + '','') -join "`r`n"))
        $stream = $client.GetStream()
        $stream.ReadTimeout = 5000
        $stream.WriteTimeout = 5000
        try { $stream.Write($headers,0,$headers.Length) }
        finally { [Array]::Clear($headers,0,$headers.Length); $lines = $null; $secret = $null }
        if ($Data) { $stream.Write($content,0,$content.Length) }
        Read-BoundedStatus $stream
    } finally { $client.Dispose() }
}

function Register-Artifact([byte[]]$Bytes,[string]$Kind) {
    $digest = Hash-Bytes $Bytes
    $result = Send-Ledger 'POST' '/v1/artifacts/base64' ([ordered]@{kind=$Kind;actor='chief-kammi';
        request_id="e012-family0-production:$Kind`:$digest";bytes_base64=[Convert]::ToBase64String($Bytes)})
    if ($result.artifact_id -cne "sha256:$digest") { throw 'ADMISSION_ARTIFACT_REGISTER_MISMATCH' }
    $result
}

if (Test-Path -LiteralPath $reportPath) { throw 'ADMISSION_RECEIPT_ALREADY_EXISTS' }
try {
    Assert-PrivateDirectory $base
    Assert-PrivateDirectory $custody
    if ((Get-FileHash -LiteralPath $priorPath).Hash -cne $priorDigest) { throw 'ADMISSION_PREDECESSOR_DIGEST_MISMATCH' }
    $prior = Get-Content -LiteralPath $priorPath -Raw | ConvertFrom-Json
    if ($prior.status -cne 'INCOMPLETE' -or $prior.run_id -cne $run -or $prior.role_actor -cne $actor -or
        $prior.protected_panels_opened -ne 0 -or $prior.worker_started -or
        $prior.PSObject.Properties.Name -contains 'resource') { throw 'ADMISSION_PREDECESSOR_SCOPE_MISMATCH' }
    if ((Get-FileHash -LiteralPath $monitor).Hash -cne '7260B2054B1E639852291D20310989D9AF9BEC3257CF7765EBECB26A439267D8' -or
        (Get-FileHash -LiteralPath $writerPath).Hash -cne '407129CB327E4776F1A0D7F66F0F9774B243F17796E6422C26A7C848188451FC') {
        throw 'ADMISSION_LEDGER_CODE_IDENTITY_MISMATCH'
    }
    $ast = [Management.Automation.Language.Parser]::ParseFile($monitor,[ref]$null,[ref]$null)
    foreach ($name in 'Assert-ConnectedWriter','Read-BoundedStatus') {
        $helper = $ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name},$false)
        . ([ScriptBlock]::Create($helper.Extent.Text))
    }
    $health = Get-Content -LiteralPath (Join-Path $library 'review\live-health-v01.json') -Raw | ConvertFrom-Json
    if ($health.status -cne 'HEALTHY') { throw 'ADMISSION_LIBRARY_UNHEALTHY' }
    $expectedWriter = [int]$health.writer_pid
    $live = Send-Ledger 'GET' '/v1/status' $null
    if ($live.acceptance_identity -cne $acceptance -or $live.flight_gate -cne 'OPEN' -or $live.projection_lag -ne 0) {
        throw 'ADMISSION_LIBRARY_FENCE_MISMATCH'
    }

    $metaPath = 'D:\kammi-preservation\20261121-e012-stage5-production-admission-metadata-v01.json'
    $metaBytes = [IO.File]::ReadAllBytes($metaPath)
    if ((Hash-Bytes $metaBytes) -cne $AdmissionMetadataSha256.ToLowerInvariant()) { throw 'ADMISSION_METADATA_DIGEST_MISMATCH' }
    $meta = [Text.Encoding]::UTF8.GetString($metaBytes) | ConvertFrom-Json
    if ($meta.schema -cne 'kammi.e012.family0.production-admission-metadata.v1' -or $meta.run_id -cne $run -or
        $meta.writer_nominee -cne 'e012_independent_writer_clean' -or $meta.timeout_seconds -ne 1200 -or
        $meta.worker_sid -cnotmatch '^S-1-5-21-(?:[0-9]+-){3}[0-9]+$' -or
        $meta.worker_task_xml_sha256 -cnotmatch '^[0-9a-f]{64}$' -or
        $meta.package_manifest_sha256 -cnotmatch '^[0-9a-f]{64}$') { throw 'ADMISSION_METADATA_SCOPE_MISMATCH' }
    $bootstrap = Join-Path $library 'E012Stage5ProductionPackage-v01'
    $wrapper = Join-Path $bootstrap 'Invoke-E012ProtectedRelay-v06.ps1'
    if ((Get-FileHash -LiteralPath $wrapper).Hash.ToLowerInvariant() -cne $meta.relay_wrapper_sha256 -or
        (Get-FileHash -LiteralPath (Join-Path $bootstrap 'RELAY-PACKAGE-v03.json')).Hash.ToLowerInvariant() -cne $meta.package_manifest_sha256) {
        throw 'ADMISSION_PROTECTED_RELAY_SOURCE_DRIFT'
    }
    $prepared = Join-Path $base 'review\prepared-host-receipt.json'
    if ((Get-FileHash -LiteralPath $prepared).Hash.ToLowerInvariant() -cne $meta.prepared_host_receipt_sha256) {
        throw 'ADMISSION_PROTECTED_PREP_RECEIPT_DRIFT'
    }
    $preparedStatus = Get-Content -LiteralPath $prepared -Raw | ConvertFrom-Json
    if ($preparedStatus.status -cne 'PRODUCTION_TASK_PREPARED_NO_INPUTS' -or $preparedStatus.worker_sid -cne $meta.worker_sid -or
        $preparedStatus.worker_task.xml_sha256 -cne $meta.worker_task_xml_sha256) { throw 'ADMISSION_PROTECTED_PREP_RECEIPT_MISMATCH' }
    $renderReview = 'D:\kammi-preservation\20261121-e012-family0-corrected-prism-independent-review-v01.json'
    if ((Get-FileHash -LiteralPath $renderReview).Hash.ToLowerInvariant() -cne $meta.evaluator_review_sha256) {
        throw 'ADMISSION_RENDER_REVIEW_IDENTITY_MISMATCH'
    }
    $renderDecision = Get-Content -LiteralPath $renderReview -Raw | ConvertFrom-Json
    if ($renderDecision.disposition -cne 'PASS_CORRECTED_PUBLIC_RENDER_ONLY') {
        throw 'ADMISSION_RENDER_REVIEW_NOT_CLEARED'
    }
    $relayReview = 'D:\kammi-preservation\20261121-e012-family0-production-relay-independent-review-v01.json'
    if ((Get-FileHash -LiteralPath $relayReview).Hash.ToLowerInvariant() -cne $meta.worker_review_sha256) {
        throw 'ADMISSION_WORKER_REVIEW_IDENTITY_MISMATCH'
    }
    $workerDecision = Get-Content -LiteralPath $relayReview -Raw | ConvertFrom-Json
    if ($workerDecision.disposition -cne 'PASS_RELAY_SYNTHETIC_BOUND_WORKER' -or
        $workerDecision.worker_sid -cne $meta.worker_sid -or
        $workerDecision.package_manifest_sha256 -cne $meta.package_manifest_sha256) {
        throw 'ADMISSION_WORKER_REVIEW_NOT_CLEARED'
    }
    foreach ($pair in @(@($meta.evaluator_clearance_seal,$meta.evaluator_review_sha256),@($meta.worker_qualification_seal,$meta.worker_review_sha256))) {
        if ($pair[0] -cnotmatch '^sha256:[0-9a-f]{64}$' -or $pair[1] -cnotmatch '^[0-9a-f]{64}$') { throw 'ADMISSION_REVIEW_IDENTITY_INVALID' }
        $lineage = Send-Ledger 'GET' "/v1/seals/$($pair[0])/lineage" $null
        if ($lineage.root -cne $pair[0] -or ('sha256:'+ $pair[1]) -notin $lineage.closure) { throw 'ADMISSION_REVIEW_SEAL_MISMATCH' }
    }
    $svc = New-Object -ComObject 'Schedule.Service'
    $svc.Connect()
    $task = $svc.GetFolder('\').GetTask($taskName)
    $definition = $task.Definition
    $taskUser = $definition.Principal.UserId
    $taskSid = if ($taskUser -like 'S-1-*') {$taskUser} else {
        ([Security.Principal.NTAccount]::new($taskUser)).Translate([Security.Principal.SecurityIdentifier]).Value
    }
    $placeholder = Join-Path $base 'work'
    if ((Hash-Bytes ([Text.Encoding]::UTF8.GetBytes($task.Xml))) -cne $meta.worker_task_xml_sha256 -or
        $taskSid -cne $meta.worker_sid -or
        $task.State -in @(2,4) -or $definition.Triggers.Count -ne 0 -or $definition.Actions.Count -ne 1 -or
        $definition.Principal.LogonType -ne 1 -or $definition.Principal.RunLevel -ne 0 -or
        $definition.Actions.Item(1).WorkingDirectory -cne $placeholder) { throw 'ADMISSION_PRODUCTION_TASK_DRIFT' }
    $workingDirectory = Get-Item -LiteralPath $placeholder
    $workingAcl = Get-Acl -LiteralPath $placeholder
    if (!$workingDirectory.PSIsContainer -or ($workingDirectory.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
        !$workingAcl.AreAccessRulesProtected -or $workingAcl.GetOwner([Security.Principal.SecurityIdentifier]).Value -notin @($adminSid.Value,$systemSid.Value)) {
        throw 'ADMISSION_SCHEDULER_DIRECTORY_UNQUALIFIED'
    }
    $readMask = [int]([Security.AccessControl.FileSystemRights]'ReadAndExecute,Synchronize')
    $allowedWorkerRules = 0
    foreach ($rule in $workingAcl.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier])) {
        if ($rule.AccessControlType -ne 'Allow' -or $rule.IdentityReference.Value -in @($adminSid.Value,$systemSid.Value)) { continue }
        if ($rule.IdentityReference.Value -cne $meta.worker_sid -or (([int]$rule.FileSystemRights) -band (-bnot $readMask))) {
            throw 'ADMISSION_SCHEDULER_DIRECTORY_ACL_MISMATCH'
        }
        $allowedWorkerRules++
    }
    if ($allowedWorkerRules -lt 1) { throw 'ADMISSION_SCHEDULER_DIRECTORY_WORKER_READ_MISSING' }

    $panelMap = [ordered]@{
        bea451c31f077e5d130a969af322d7cd='35677e3fc0d2f3783f0f20a8eab0ce40d1047e7f5595b6674f32f1798430a44d'
        '945b957329a25fd9f17c88d0475f3ea1'='4d3ddc2d5c421b789f2bd7d4c148fee17d0062a4d12ba52ee3a10b83c606b263'
        '0853c564a8856a6a2aec1abf73c663a0'='5bcaa9fe0168c7b70dcf9641fa4f1ef214eab221aa6532d8f394df52b261e951'
        e746771b06dcc6b36232b3bcafd215a6='43955be166352108e3357a2408f006cb10ee6d436c13b53ce494ef723ac6a37a'
    }
    $panels = @(foreach ($taskId in $panelMap.Keys) {
        $panel = "rdc.e012.stage5.family0.$taskId"
        $exposure = Send-Ledger 'GET' "/v1/panels/$panel/exposure" $null
        if ($exposure.panel_id -cne $panel -or $exposure.count -ne 0) { throw 'ADMISSION_PANEL_EXPOSURE_NOT_FRESH' }
        [ordered]@{task_id=$taskId;panel_id=$panel;artifact_id=('sha256:'+$panelMap[$taskId])}
    })
    $scientificPath = 'C:\rd-c\selective-cognition-action-region-program\e012-readonly-anatomy-addendum\E012-POSITIVE-CONTROL-BANK-CONSTRUCTION-SPEC-v1.3.md'
    $scientific = [IO.File]::ReadAllBytes($scientificPath)
    if ((Hash-Bytes $scientific) -cne '7d4be952441f9619c876a2080d19d0d1d7ce57bf52d59f7f12a84a4ac7a3b254') {
        throw 'ADMISSION_FROZEN_SCIENTIFIC_SPEC_MISMATCH'
    }
    $report.scientific = Register-Artifact $scientific 'e012-frozen-scientific-contract'
    $execution = [ordered]@{schema='kammi.e012.family0.production-execution-spec.v1';run_id=$run;stage_id=$stage;
        actor_id=$actor;resource_id=$resource;host=$env:COMPUTERNAME;worker_sid=$meta.worker_sid;worker_task=$taskName;
        worker_task_xml_sha256=$meta.worker_task_xml_sha256;relay_package_manifest_sha256=$meta.package_manifest_sha256;
        relay_wrapper_sha256=$meta.relay_wrapper_sha256;prepared_host_receipt_sha256=$meta.prepared_host_receipt_sha256;
        visible_input_binding='sha256:aedacc233dcf782af150ac1e9c436a84131004db746f3ab8190a09af3dec4b8a';
        matrix_runner='sha256:db319f36f02377d24cd341374cf29756ebbecd0c8e9b80b7d8d2a2ed6335b977';
        panels=$panels;timeout_seconds=$meta.timeout_seconds;protected_receipt_root=(Join-Path $base 'sealed')}
    $report.execution = Register-Artifact (Json-Bytes $execution) 'e012-protected-execution-spec'
    $report.appointment = Register-Artifact (Json-Bytes ([ordered]@{schema='kammi.e012.family0.label-writer-appointment.v1';
        run_id=$run;nominee=$meta.writer_nominee;worker_sid=$meta.worker_sid;role='independent-execution-only';
        allowed_scope='frozen Stage 5 task execution and protected receipt';relay_actor=$actor;
        worker_qualification_seal=$meta.worker_qualification_seal})) 'e012-independent-label-writer-appointment'
    $report.admission_seal = Send-Ledger 'POST' '/v1/seals' ([ordered]@{actor='chief-kammi';request_id='e012-family0-production-v1:seal';
        parents=@($meta.evaluator_clearance_seal,$meta.worker_qualification_seal);
        direct_members=@($report.scientific.artifact_id,$report.execution.artifact_id,$report.appointment.artifact_id)})

    if ($report.admission_seal.root -cne $prior.admission_seal.root -or $report.appointment.event_id -cne $prior.appointment.event_id) {
        throw 'ADMISSION_PREDECESSOR_SEAL_REPLAY_MISMATCH'
    }
    $token = [IO.File]::ReadAllText((Join-Path $custody 'actor.secret')).Trim()
    if ($token -cnotmatch '^[0-9a-f]{64}$') { throw 'ADMISSION_EXISTING_ACTOR_TOKEN_INVALID' }
    $tokenBytes = [Text.Encoding]::ASCII.GetBytes($token)
    try {
        $credentialDigest = Hash-Bytes $tokenBytes
    } finally { [Array]::Clear($tokenBytes,0,$tokenBytes.Length) }
    $report.actor = Send-Ledger 'POST' '/v1/actors' ([ordered]@{actor_id=$actor;kind='service';lab='rdc';
        credential_sha256=$credentialDigest;request_id='e012-family0-production-v1:actor'})
    if ($report.actor.event_id -cne $prior.actor.event_id) { throw 'ADMISSION_ACTOR_REPLAY_MISMATCH' }
    $report.resource = Send-Ledger 'POST' '/v1/resources' ([ordered]@{resource_id=$resource;kind='CPU_POOL';host=$env:COMPUTERNAME;
        constraints=[ordered]@{production_worker_sid=$meta.worker_sid;job_timeout_seconds=[string]$meta.timeout_seconds;scope=$run};request_id='e012-family0-production-v1:resource'})
    $policy = [ordered]@{schema='KAMMI_POLICY_V1';stage_id=$stage;version='1';
        requires=[ordered]@{scientific_spec='SEALED';execution_spec='SEALED';predecessor_seal='VERIFIED';actor='AUTHORIZED'};
        forbids=[ordered]@{truth_label_contact=$true}}
    $report.policy = Send-Ledger 'POST' '/v1/policies' ([ordered]@{policy=$policy;request_id='e012-family0-production-v1:policy'})
    $expires = [DateTime]::UtcNow.AddMinutes(30).ToString('yyyy-MM-ddTHH:mm:ssZ')
    $report.grants = @(foreach ($action in 'bind_spec','authorize_stage','open_panel','acquire_lease','execute_local') {
        $grant = "e012-family0-production-v1:$action"
        Send-Ledger 'POST' '/v1/grants' ([ordered]@{grant_id=$grant;actor_id=$actor;action=$action;run_id=$run;stage_id=$stage;
            policy_hash=$report.policy.policy_hash;expires_utc=$expires;request_id=$grant})
    })
    $report.spec_bindings = @(foreach ($pair in @(@('SCIENTIFIC',$report.scientific.artifact_id),@('EXECUTION',$report.execution.artifact_id))) {
        Send-Ledger 'POST' '/v1/specs/bind' ([ordered]@{actor_id=$actor;run_id=$run;stage_id=$stage;spec_kind=$pair[0];
            artifact_id=$pair[1];seal_root=$report.admission_seal.root;request_id="e012-family0-production-v1:bind-$($pair[0])"}) $token
    })
    $report.seal_verification = Send-Ledger 'POST' "/v1/seals/$($report.admission_seal.root)/verify-for-run" ([ordered]@{
        actor_id=$actor;run_id=$run;stage_id=$stage;request_id='e012-family0-production-v1:verify-seal'}) $token
    $auth = Send-Ledger 'POST' '/v1/authorize' ([ordered]@{actor_id=$actor;run_id=$run;stage_id=$stage;
        request_id='e012-family0-production-v1:authorize';expires_utc=$expires}) $token
    if ($auth.receipt.decision -cne 'AUTHORIZED') { throw 'ADMISSION_LIBRARY_AUTHORIZATION_REFUSED' }
    $report.authorization_event = $auth.event_id
    $lease = Send-Ledger 'POST' '/v1/leases/acquire' ([ordered]@{actor_id=$actor;run_id=$run;stage_id=$stage;
        resource_id=$resource;purpose='e012-stage5';ttl_seconds=1500;request_id='e012-family0-production-v1:cpu-lease'}) $token
    if ($lease.receipt.decision -cne 'GRANTED') { throw 'ADMISSION_PRODUCTION_CPU_LEASE_REFUSED' }
    $report.lease_event = $lease.event_id
    Write-PrivateFile (Join-Path $custody 'lease.json') (Json-Bytes $lease.receipt)
    $approval = [ordered]@{schema='kammi.e012.stage5-approved-production-handoff.v1';worker_sid=$meta.worker_sid;
        worker_task_xml_sha256=$meta.worker_task_xml_sha256;writer_appointment=$report.appointment.artifact_id;
        evaluator_clearance_seal=$meta.evaluator_clearance_seal;worker_qualification_seal=$meta.worker_qualification_seal;
        timeout_seconds=$meta.timeout_seconds;scope=[ordered]@{run_id=$run;stage_id=$stage;actor_id=$actor;authorization_id=$auth.event_id;
            purpose='terminal';panels=$panels}}
    $approvalBytes = Json-Bytes $approval
    Write-PrivateFile (Join-Path $custody 'production-handoff.json') $approvalBytes
    $report.approval_sha256 = Hash-Bytes $approvalBytes
    $report.package_manifest_sha256 = $meta.package_manifest_sha256
    $report.status = 'PRODUCTION_HANDOFF_ADMITTED'
} catch {
    $errorRoot = $_.Exception.GetBaseException()
    $report.failure_code = if ($errorRoot.Message -cmatch '^[A-Z][A-Z_]{3,99}$') { $errorRoot.Message } else { $errorRoot.GetType().Name }
    $report.failure_line = $_.InvocationInfo.ScriptLineNumber
    $report.last_request_path = $script:request_path
} finally {
    if (Get-Variable -Name token -ErrorAction SilentlyContinue) { $token = $null }
    $report.utc = [DateTime]::UtcNow.ToString('o')
    $file = [IO.File]::Open($reportPath,'CreateNew','Write','None')
    try { $bytes=Json-Bytes $report; $file.Write($bytes,0,$bytes.Length); $file.Flush($true) }
    finally { $file.Dispose() }
}
if ($report.status -ne 'PRODUCTION_HANDOFF_ADMITTED') { exit 1 }
