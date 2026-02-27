<#
.SYNOPSIS
    Updates a Jira ticket with provisioning results.

.DESCRIPTION
    Posts a comment to the Jira ticket with the provisioned resource details
    and transitions the ticket to "Done" (or a configured status).

.PARAMETER JiraTicketId
    Jira issue key (e.g. INFRA-1234).

.PARAMETER ProjectName
    Name of the provisioned project.

.PARAMETER ResourceGroupName
    Azure resource group name.

.PARAMETER AdoProjectUrl
    URL of the created Azure DevOps project.

.PARAMETER Environment
    Environment name.

.NOTES
    Requires environment variables:
    - JIRA_BASE_URL: Jira instance URL (e.g. https://mycompany.atlassian.net)
    - JIRA_API_TOKEN: Jira API token
    - JIRA_USER_EMAIL: Jira user email for authentication
#>

[CmdletBinding()]
param(
  [Parameter(Mandatory)][string]$JiraTicketId,
  [Parameter(Mandatory)][string]$ProjectName,
  [Parameter(Mandatory)][string]$ResourceGroupName,
  [Parameter(Mandatory)][string]$AdoProjectUrl,
  [string]$Environment = "dev"
)

$ErrorActionPreference = 'Stop'

$baseUrl  = $env:JIRA_BASE_URL
$apiToken = $env:JIRA_API_TOKEN
$email    = $env:JIRA_USER_EMAIL

if (-not $baseUrl -or -not $apiToken -or -not $email) {
  Write-Host "[!] Jira configuration missing. Skipping Jira update."
  Write-Host "    Set JIRA_BASE_URL, JIRA_API_TOKEN, JIRA_USER_EMAIL"
  return
}

# Build auth header
$pair = "${email}:${apiToken}"
$bytes = [System.Text.Encoding]::ASCII.GetBytes($pair)
$base64 = [Convert]::ToBase64String($bytes)
$headers = @{
  Authorization  = "Basic $base64"
  'Content-Type' = 'application/json'
}

Write-Host "=== Updating Jira ticket: $JiraTicketId ==="

# Post comment with results
$comment = @"
{
  "body": {
    "version": 1,
    "type": "doc",
    "content": [
      {
        "type": "heading",
        "attrs": { "level": 3 },
        "content": [{ "type": "text", "text": "AI Landing Zone Provisioned" }]
      },
      {
        "type": "table",
        "content": [
          {
            "type": "tableRow",
            "content": [
              { "type": "tableHeader", "content": [{ "type": "paragraph", "content": [{ "type": "text", "text": "Item" }] }] },
              { "type": "tableHeader", "content": [{ "type": "paragraph", "content": [{ "type": "text", "text": "Value" }] }] }
            ]
          },
          {
            "type": "tableRow",
            "content": [
              { "type": "tableCell", "content": [{ "type": "paragraph", "content": [{ "type": "text", "text": "Project" }] }] },
              { "type": "tableCell", "content": [{ "type": "paragraph", "content": [{ "type": "text", "text": "$ProjectName" }] }] }
            ]
          },
          {
            "type": "tableRow",
            "content": [
              { "type": "tableCell", "content": [{ "type": "paragraph", "content": [{ "type": "text", "text": "Environment" }] }] },
              { "type": "tableCell", "content": [{ "type": "paragraph", "content": [{ "type": "text", "text": "$Environment" }] }] }
            ]
          },
          {
            "type": "tableRow",
            "content": [
              { "type": "tableCell", "content": [{ "type": "paragraph", "content": [{ "type": "text", "text": "Resource Group" }] }] },
              { "type": "tableCell", "content": [{ "type": "paragraph", "content": [{ "type": "text", "text": "$ResourceGroupName" }] }] }
            ]
          },
          {
            "type": "tableRow",
            "content": [
              { "type": "tableCell", "content": [{ "type": "paragraph", "content": [{ "type": "text", "text": "Azure DevOps" }] }] },
              { "type": "tableCell", "content": [{ "type": "paragraph", "content": [{ "type": "text", "text": "$AdoProjectUrl", "marks": [{ "type": "link", "attrs": { "href": "$AdoProjectUrl" } }] }] }] }
            ]
          }
        ]
      }
    ]
  }
}
"@

$commentUrl = "$baseUrl/rest/api/3/issue/$JiraTicketId/comment"

try {
  Invoke-RestMethod -Uri $commentUrl -Method Post -Headers $headers -Body $comment
  Write-Host "[+] Comment posted to $JiraTicketId"
}
catch {
  Write-Host "[!] Failed to post comment: $($_.Exception.Message)"
}

# Transition ticket to "Done" (transition ID varies per Jira workflow)
# Get available transitions
try {
  $transitionsUrl = "$baseUrl/rest/api/3/issue/$JiraTicketId/transitions"
  $transitions = (Invoke-RestMethod -Uri $transitionsUrl -Headers $headers).transitions
  
  $doneTransition = $transitions | Where-Object { $_.name -match 'Done|Closed|Resolved' } | Select-Object -First 1
  
  if ($doneTransition) {
    $transitionBody = @{ transition = @{ id = $doneTransition.id } } | ConvertTo-Json
    Invoke-RestMethod -Uri $transitionsUrl -Method Post -Headers $headers -Body $transitionBody
    Write-Host "[+] Ticket transitioned to: $($doneTransition.name)"
  }
  else {
    Write-Host "[i] No 'Done' transition found. Available: $($transitions.name -join ', ')"
  }
}
catch {
  Write-Host "[!] Failed to transition ticket: $($_.Exception.Message)"
}

Write-Host "=== Jira update complete ==="
