param([string]$ProjectRoot = (Split-Path $PSScriptRoot -Parent))
$ErrorActionPreference='Stop'
$palBundledPython=Join-Path (Split-Path $PSScriptRoot -Parent) 'Python/python.exe'
$palPython=if (Test-Path -LiteralPath $palBundledPython) { $palBundledPython } else { (Get-Command python -ErrorAction Stop).Source }
$palWorker=Join-Path $PSScriptRoot 'model_catalog.py'
$palRuntime=Join-Path $ProjectRoot 'runtime'
New-Item -ItemType Directory -Force -Path $palRuntime | Out-Null
$palPidFile=Join-Path $palRuntime 'catalog-worker.pid'
$palVersionFile=Join-Path $palRuntime 'catalog-worker.version'
$palBuildFile=Join-Path (Split-Path $PSScriptRoot -Parent) 'build-id.txt'
$palVersion=(Get-FileHash -LiteralPath $palWorker -Algorithm SHA256).Hash
foreach ($palModuleName in @('network_client.py','multiplayer.py')) {
 $palModule=Join-Path (Split-Path $PSScriptRoot -Parent) ('palmodels/'+$palModuleName)
 if (Test-Path -LiteralPath $palModule) { $palVersion += (Get-FileHash -LiteralPath $palModule -Algorithm SHA256).Hash }
}
if (Test-Path -LiteralPath $palBuildFile) { $palVersion += (Get-Content -LiteralPath $palBuildFile -Raw).Trim() }
if (Test-Path -LiteralPath $palPidFile) {
 $palOldPid=0
 if ([int]::TryParse((Get-Content -LiteralPath $palPidFile -Raw).Trim(),[ref]$palOldPid)) {
  $palExisting=Get-CimInstance Win32_Process -Filter "ProcessId=$palOldPid" -ErrorAction SilentlyContinue
  if ($palExisting -and $palExisting.CommandLine -like '*model_catalog.py*--watch*') {
   if ((Test-Path -LiteralPath $palVersionFile) -and (Get-Content -LiteralPath $palVersionFile -Raw).Trim() -eq $palVersion) {
    Write-Output "Catalog watcher already running: $palOldPid"
    exit 0
   }
   Stop-Process -Id $palOldPid -ErrorAction Stop
  }
 }
}
$palArgs=@('-B','-u',('"'+$palWorker+'"'),'--watch','--root',('"'+$ProjectRoot+'"'))
$palWorkerProcess=Start-Process -FilePath $palPython -ArgumentList $palArgs -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $palRuntime 'catalog-worker.log') -RedirectStandardError (Join-Path $palRuntime 'catalog-worker-error.log')
$palWorkerProcess.Id | Set-Content -LiteralPath (Join-Path $palRuntime 'catalog-worker.pid')
$palVersion | Set-Content -LiteralPath $palVersionFile
Write-Output "Catalog watcher started: $($palWorkerProcess.Id)"
