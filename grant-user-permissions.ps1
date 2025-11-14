<#
.SYNOPSIS
    Grant Event Hub permissions to current user
.DESCRIPTION
    Grants Event Hubs Data Sender and Receiver roles to current user
.NOTES
    Author: CC-Fleming
    Date: 2025-11-12 16:23:21
    Version: 1.0
#>

$ErrorActionPreference = "Stop"

Write-Host ""
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host "Grant Event Hub Permissions" -ForegroundColor Cyan
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "Date (UTC): 2025-11-12 16:23:21" -ForegroundColor Gray
Write-Host "User: CC-Fleming" -ForegroundColor Gray
Write-Host ""

# Load configuration
if (-not (Test-Path ".\deployment-config.json")) {
    Write-Host "❌ deployment-config.json not found" -ForegroundColor Red
    Write-Host ""
    Write-Host "Please run deployment first:" -ForegroundColor Yellow
    Write-Host "  .\deploy-all.ps1" -ForegroundColor White
    Write-Host ""
    exit 1
}

$config = Get-Content ".\deployment-config.json" | ConvertFrom-Json
$ResourceGroupName = $config.ResourceGroupName
$EventHubNamespace = $config.EventHubNamespace
$EventHubName = $config.EventHubName

# Get current user
$currentUser = az account show --query user.name -o tsv

Write-Host "Granting permissions to: $currentUser" -ForegroundColor Yellow
Write-Host "  Event Hub Namespace: $EventHubNamespace" -ForegroundColor White
Write-Host ""

# Get Event Hub namespace resource ID
$namespaceJson = az eventhubs namespace show `
    --resource-group $ResourceGroupName `
    --name $EventHubNamespace `
    --output json

$namespace = $namespaceJson | ConvertFrom-Json
$namespaceId = $namespace.id

Write-Host "[1/2] Granting 'Azure Event Hubs Data Sender' role..." -ForegroundColor Yellow

az role assignment create `
    --role "Azure Event Hubs Data Sender" `
    --assignee $currentUser `
    --scope $namespaceId `
    --output none 2>$null

if ($LASTEXITCODE -eq 0) {
    Write-Host "  ✅ Data Sender role granted" -ForegroundColor Green
} else {
    Write-Host "  ℹ️  Role may already exist or assignment failed" -ForegroundColor Cyan
}

Write-Host ""
Write-Host "[2/2] Granting 'Azure Event Hubs Data Receiver' role..." -ForegroundColor Yellow

az role assignment create `
    --role "Azure Event Hubs Data Receiver" `
    --assignee $currentUser `
    --scope $namespaceId `
    --output none 2>$null

if ($LASTEXITCODE -eq 0) {
    Write-Host "  ✅ Data Receiver role granted" -ForegroundColor Green
} else {
    Write-Host "  ℹ️  Role may already exist or assignment failed" -ForegroundColor Cyan
}

Write-Host ""
Write-Host "=========================================" -ForegroundColor Green
Write-Host "✅ Permissions Granted!" -ForegroundColor Green
Write-Host "=========================================" -ForegroundColor Green
Write-Host ""
Write-Host "User: $currentUser" -ForegroundColor White
Write-Host "Roles:" -ForegroundColor Cyan
Write-Host "  • Azure Event Hubs Data Sender" -ForegroundColor White
Write-Host "  • Azure Event Hubs Data Receiver" -ForegroundColor White
Write-Host ""
Write-Host "⏳ Wait 2-3 minutes for permissions to propagate" -ForegroundColor Yellow
Write-Host ""
Write-Host "Then try sending events via Azure Portal:" -ForegroundColor Cyan
Write-Host "  1. Refresh the Event Hub Explorer page" -ForegroundColor White
Write-Host "  2. Paste your test event" -ForegroundColor White
Write-Host "  3. Click Send" -ForegroundColor White
Write-Host ""

# Verify permissions
Write-Host "Verifying role assignments..." -ForegroundColor Yellow

$roleAssignmentsJson = az role assignment list `
    --assignee $currentUser `
    --scope $namespaceId `
    --output json

$roleAssignments = $roleAssignmentsJson | ConvertFrom-Json

Write-Host ""
Write-Host "Current role assignments:" -ForegroundColor Cyan

$hasSender = $false
$hasReceiver = $false

foreach ($assignment in $roleAssignments) {
    if ($assignment.roleDefinitionName -eq "Azure Event Hubs Data Sender") {
        Write-Host "  ✅ Azure Event Hubs Data Sender" -ForegroundColor Green
        $hasSender = $true
    }
    if ($assignment.roleDefinitionName -eq "Azure Event Hubs Data Receiver") {
        Write-Host "  ✅ Azure Event Hubs Data Receiver" -ForegroundColor Green
        $hasReceiver = $true
    }
}

if (-not $hasSender) {
    Write-Host "  ⚠️  Azure Event Hubs Data Sender (not found)" -ForegroundColor Yellow
}

if (-not $hasReceiver) {
    Write-Host "  ⚠️  Azure Event Hubs Data Receiver (not found)" -ForegroundColor Yellow
}

Write-Host ""

if ($hasSender -and $hasReceiver) {
    Write-Host "✅ All required permissions are in place!" -ForegroundColor Green
} else {
    Write-Host "⚠️  Some permissions may be missing or still propagating" -ForegroundColor Yellow
    Write-Host "   Wait 2-3 minutes and try again" -ForegroundColor Gray
}

Write-Host ""

exit 0