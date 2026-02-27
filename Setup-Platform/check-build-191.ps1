$token = (az account get-access-token --resource 499b84ac-1321-427f-aa17-267ca6975798 --query accessToken -o tsv 2>$null)
$h = @{ Authorization = "Bearer $token"; Accept = "text/plain" }
$hj = @{ Authorization = "Bearer $token" }

$tl = Invoke-RestMethod -Uri "https://dev.azure.com/ContosoPocs/testai02/_apis/build/builds/191/timeline?api-version=7.1" -Headers $hj
$task = $tl.records | Where-Object { $_.name -eq 'Terraform Init + Plan' -and $_.type -eq 'Task' }
Write-Host "Plan task result: $($task.result)"

if ($task.log) {
    $r = Invoke-WebRequest -Uri "https://dev.azure.com/ContosoPocs/testai02/_apis/build/builds/191/logs/$($task.log.id)?api-version=7.1" -Headers $h
    $lines = $r.Content -split "`n"
    Write-Host "Total lines: $($lines.Count)"
    
    # Find all error lines
    $errLines = @()
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -match 'Error:') { $errLines += "[$i] $($lines[$i].Trim())" }
    }
    Write-Host "Error lines: $($errLines.Count)"
    $errLines | ForEach-Object { Write-Host $_ }
    
    # Show last 30 lines
    Write-Host "`n--- Last 30 lines ---"
    $lines[-30..-1] | ForEach-Object { Write-Host $_ }
} else {
    Write-Host "No plan task log found. Checking all failed tasks..."
    $failed = $tl.records | Where-Object { $_.result -eq 'failed' }
    $failed | ForEach-Object { Write-Host "Failed: $($_.name) type=$($_.type) logId=$($_.log.id)" }
}
