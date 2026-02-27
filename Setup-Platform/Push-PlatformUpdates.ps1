[CmdletBinding(SupportsShouldProcess)]
param(
  [string]$CommitMessage = ""
)

. "$PSScriptRoot\config.ps1"

$pat = $env:AZURE_DEVOPS_EXT_PAT
if (-not $pat) {
  $pat = Read-Host "Enter your Azure DevOps PAT"
  if (-not $pat) { throw "A PAT is required." }
  $env:AZURE_DEVOPS_EXT_PAT = $pat
}

$repoRoot  = Resolve-Path "$PSScriptRoot\..\PlatformManagement"
$orgBase   = $AdoOrgUrl.TrimEnd('/')
$remoteUrl = "${orgBase}/${PlatformProjectName}/_git/${PlatformRepoName}"
$b64       = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes(":$pat"))
$authHeader = "AUTHORIZATION: Basic $b64"

Write-Host ""
Write-Host "================================================================"
Write-Host "  Push PlatformManagement updates to ADO"
Write-Host "================================================================"
Write-Host "  Local path : $repoRoot"
Write-Host "  Remote URL : $remoteUrl"
Write-Host ""

$tempDir = Join-Path $env:TEMP "push-platform-$(Get-Random)"

$env:GIT_CONFIG_NOSYSTEM = "1"

try {
  Write-Host "[1] Cloning current ADO repo..."
  $ErrorActionPreference = 'Continue'
  git -c "credential.helper=" -c "http.extraheader=$authHeader" clone --depth 1 --branch main $remoteUrl $tempDir 2>&1 | Out-Null
  $ErrorActionPreference = 'Stop'
  if (-not (Test-Path "$tempDir\.git")) { throw "git clone failed" }
  Write-Host "  [+] Cloned"

  Write-Host "[2] Copying local changes into clone..."
  Get-ChildItem -Path $tempDir -Exclude ".git" -Force | Remove-Item -Recurse -Force
  Get-ChildItem -Path $repoRoot -Exclude ".git" -Force | ForEach-Object {
    Copy-Item -Path $_.FullName -Destination $tempDir -Recurse -Force
  }
  Write-Host "  [+] Files synced"

  Push-Location $tempDir

  $ErrorActionPreference = 'Continue'
  git add -A
  $ErrorActionPreference = 'Stop'

  $status = git status --porcelain
  if (-not $status) {
    Write-Host "  [i] No changes -- ADO repo is already up to date"
    Pop-Location
    return
  }

  if (-not $CommitMessage) {
    $CommitMessage = "platform-update $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
  }

  $changedFiles = ($status | Measure-Object).Count
  Write-Host "  $changedFiles file(s) changed:"
  $status | ForEach-Object { Write-Host "    $_" }
  Write-Host ""

  Write-Host "[3] Committing: $CommitMessage"
  git config user.email "platform-bootstrap@ingenico.com"
  git config user.name "Platform Bootstrap"
  $ErrorActionPreference = 'Continue'
  git commit -m $CommitMessage 2>&1 | Out-Null
  $ErrorActionPreference = 'Stop'
  Write-Host "  [+] Committed"

  Write-Host "[4] Pushing to ADO..."
  $ErrorActionPreference = 'Continue'
  git -c "credential.helper=" -c "http.extraheader=$authHeader" push origin main 2>&1 | Out-Null
  $ErrorActionPreference = 'Stop'

  if ($LASTEXITCODE -ne 0) {
    throw "git push failed (exit code $LASTEXITCODE)"
  }

  Write-Host "  [+] Pushed successfully"
  Write-Host ""
}
finally {
  $env:GIT_CONFIG_NOSYSTEM = $null
  if ((Get-Location).Path -eq $tempDir) { Pop-Location }
  if (Test-Path $tempDir) { Remove-Item -Recurse -Force $tempDir -ErrorAction SilentlyContinue }
}
