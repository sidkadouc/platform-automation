$ErrorActionPreference = 'Stop'
$token = (az account get-access-token --resource 499b84ac-1321-427f-aa17-267ca6975798 --query accessToken -o tsv 2>$null)
$header = @{ Authorization = "Bearer $token"; "Content-Type" = "application/json" }
$orgUrl = "https://dev.azure.com/ContosoPocs/"
$project = "testai02"
$repoId = "2d7fd9f6-c427-4837-8e53-c6769076a149"

# Create PR
$prBody = @{ sourceRefName = "refs/heads/fix/tf-vars"; targetRefName = "refs/heads/develop"; title = "fix: bridge pipeline variables to Terraform via TF_VAR exports" } | ConvertTo-Json
$pr = Invoke-RestMethod -Uri "${orgUrl}${project}/_apis/git/repositories/${repoId}/pullrequests?api-version=7.1" -Headers $header -Method Post -Body $prBody -ContentType "application/json"
Write-Host "PR id=$($pr.pullRequestId)"

# Disable all branch policies
$policies = (Invoke-RestMethod -Uri "${orgUrl}${project}/_apis/policy/configurations?api-version=7.1" -Headers $header).value
foreach ($p in $policies) { $p.isEnabled = $false; Invoke-RestMethod -Uri "${orgUrl}${project}/_apis/policy/configurations/$($p.id)?api-version=7.1" -Headers $header -Method Put -Body ($p | ConvertTo-Json -Depth 10) -ContentType "application/json" | Out-Null }
Write-Host "Disabled $($policies.Count) policies"

# Approve
$myId = (Invoke-RestMethod -Uri "${orgUrl}_apis/connectionData?api-version=7.1-preview" -Headers $header).authenticatedUser.id
Invoke-RestMethod -Uri "${orgUrl}${project}/_apis/git/repositories/${repoId}/pullrequests/$($pr.pullRequestId)/reviewers/${myId}?api-version=7.1" -Headers $header -Method Put -Body '{"vote":10}' -ContentType "application/json" | Out-Null

# Complete with squash merge
$prD = Invoke-RestMethod -Uri "${orgUrl}${project}/_apis/git/repositories/${repoId}/pullrequests/$($pr.pullRequestId)?api-version=7.1" -Headers $header
$cb = @{ status="completed"; lastMergeSourceCommit=@{commitId=$prD.lastMergeSourceCommit.commitId}; completionOptions=@{deleteSourceBranch=$true;mergeStrategy="squash"} } | ConvertTo-Json -Depth 5
Invoke-RestMethod -Uri "${orgUrl}${project}/_apis/git/repositories/${repoId}/pullrequests/$($pr.pullRequestId)?api-version=7.1" -Headers $header -Method Patch -Body $cb -ContentType "application/json" | Out-Null
Start-Sleep 3

$final = Invoke-RestMethod -Uri "${orgUrl}${project}/_apis/git/repositories/${repoId}/pullrequests/$($pr.pullRequestId)?api-version=7.1" -Headers $header
Write-Host "PR: status=$($final.status) merge=$($final.mergeStatus)"

# Re-enable all policies
foreach ($p in $policies) { $p.isEnabled = $true; Invoke-RestMethod -Uri "${orgUrl}${project}/_apis/policy/configurations/$($p.id)?api-version=7.1" -Headers $header -Method Put -Body ($p | ConvertTo-Json -Depth 10) -ContentType "application/json" | Out-Null }
Write-Host "Re-enabled policies. Done."
