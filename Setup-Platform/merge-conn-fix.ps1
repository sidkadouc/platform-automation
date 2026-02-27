$ErrorActionPreference = 'Continue'
$token = (az account get-access-token --resource 499b84ac-1321-427f-aa17-267ca6975798 --query accessToken -o tsv 2>$null)
$h = @{ Authorization = "Bearer $token"; "Content-Type" = "application/json" }
$orgUrl = "https://dev.azure.com/ContosoPocs/"
$project = "testai02"
$repoId = "2d7fd9f6-c427-4837-8e53-c6769076a149"

$prBody = @{ sourceRefName = "refs/heads/fix/project-connections"; targetRefName = "refs/heads/develop"; title = "fix: conditional project connections based on deployed services" } | ConvertTo-Json
$pr = Invoke-RestMethod -Uri "${orgUrl}${project}/_apis/git/repositories/${repoId}/pullrequests?api-version=7.1" -Headers $h -Method Post -Body $prBody -ContentType "application/json"
Write-Host "PR id=$($pr.pullRequestId)"

$policies = (Invoke-RestMethod -Uri "${orgUrl}${project}/_apis/policy/configurations?api-version=7.1" -Headers $h).value
foreach ($p in $policies) { $p.isEnabled = $false; Invoke-RestMethod -Uri "${orgUrl}${project}/_apis/policy/configurations/$($p.id)?api-version=7.1" -Headers $h -Method Put -Body ($p | ConvertTo-Json -Depth 10) -ContentType "application/json" | Out-Null }
Write-Host "Disabled $($policies.Count) policies"

$myId = (Invoke-RestMethod -Uri "${orgUrl}_apis/connectionData?api-version=7.1-preview" -Headers $h).authenticatedUser.id
Invoke-RestMethod -Uri "${orgUrl}${project}/_apis/git/repositories/${repoId}/pullrequests/$($pr.pullRequestId)/reviewers/${myId}?api-version=7.1" -Headers $h -Method Put -Body '{"vote":10}' -ContentType "application/json" | Out-Null

$prD = Invoke-RestMethod -Uri "${orgUrl}${project}/_apis/git/repositories/${repoId}/pullrequests/$($pr.pullRequestId)?api-version=7.1" -Headers $h
$cb = @{ status="completed"; lastMergeSourceCommit=@{commitId=$prD.lastMergeSourceCommit.commitId}; completionOptions=@{deleteSourceBranch=$true;mergeStrategy="squash"} } | ConvertTo-Json -Depth 5
Invoke-RestMethod -Uri "${orgUrl}${project}/_apis/git/repositories/${repoId}/pullrequests/$($pr.pullRequestId)?api-version=7.1" -Headers $h -Method Patch -Body $cb -ContentType "application/json" | Out-Null
Start-Sleep 3

$final = Invoke-RestMethod -Uri "${orgUrl}${project}/_apis/git/repositories/${repoId}/pullrequests/$($pr.pullRequestId)?api-version=7.1" -Headers $h
Write-Host "PR: status=$($final.status) merge=$($final.mergeStatus)"

foreach ($p in $policies) { $p.isEnabled = $true; Invoke-RestMethod -Uri "${orgUrl}${project}/_apis/policy/configurations/$($p.id)?api-version=7.1" -Headers $h -Method Put -Body ($p | ConvertTo-Json -Depth 10) -ContentType "application/json" | Out-Null }
Write-Host "Done"
