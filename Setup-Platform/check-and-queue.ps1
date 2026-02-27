$token = (az account get-access-token --resource 499b84ac-1321-427f-aa17-267ca6975798 --query accessToken -o tsv 2>$null)
$h = @{ Authorization = "Bearer $token" }

$builds = (Invoke-RestMethod -Uri "https://dev.azure.com/ContosoPocs/testai02/_apis/build/builds?definitions=28&`$top=3&api-version=7.1" -Headers $h).value
Write-Host "Recent builds:"
$builds | ForEach-Object { Write-Host "  Build $($_.id): status=$($_.status) result=$($_.result)" }

# Check if we need to queue a new build
$latest = $builds[0]
if ($latest.result -eq 'failed' -and $latest.id -eq 189) {
    Write-Host "`nQueuing new build..."
    $h2 = @{ Authorization = "Bearer $token"; "Content-Type" = "application/json" }
    $body = '{"definition":{"id":28},"sourceBranch":"refs/heads/develop"}'
    $build = Invoke-RestMethod -Uri "https://dev.azure.com/ContosoPocs/testai02/_apis/build/builds?api-version=7.1" -Headers $h2 -Method Post -Body $body
    Write-Host "Queued Build $($build.id)"
} elseif ($latest.status -eq 'inProgress') {
    Write-Host "`nBuild $($latest.id) is already in progress"
} else {
    Write-Host "`nLatest build is $($latest.id) with status=$($latest.status) result=$($latest.result)"
    if ($latest.id -gt 189) {
        Write-Host "Build already queued after merge"
    }
}
