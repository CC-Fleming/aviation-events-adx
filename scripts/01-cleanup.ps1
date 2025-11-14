<#
.SYNOPSIS
    Cleanup all ADX and Event Hub resources
.DESCRIPTION
    Deletes the entire resource group to start fresh
.NOTES
    Author: CC-Fleming
    Date: 2025-11-12
    Version: 1.0
#>

param(
    [string]$ResourceGroupName = "rg-adx-eventhub-demo"
)

$ErrorActionPreference = "Stop"

Write-Host ""
Write-Host "=========================================" -ForegroundColor Red
Write-Host "⚠️  CLEANUP - DELETE ALL RESOURCES" -ForegroundColor Red
Write-Host "=========================================" -ForegroundColor Red
Write-Host ""
Write-Host "Date (UTC): 2025-11-12 12:29:43" -ForegroundColor Gray
Write-Host "User: CC-Fleming" -ForegroundColor Gray
Write-Host ""
Write-Host "This will DELETE the entire resource group:" -ForegroundColor Yellow
Write-Host "  $ResourceGroupName" -ForegroundColor White
Write-Host ""
Write-Host "This includes:" -ForegroundColor Yellow
Write-Host "  - ADX Cluster (all data will be lost)" -ForegroundColor Gray
Write-Host "  - Event Hub Namespace" -ForegroundColor Gray
Write-Host "  - All databases and configurations" -ForegroundColor Gray
Write-Host "  - All stored events and analytics" -ForegroundColor Gray
Write-Host ""
Write-Host "⚠️  THIS CANNOT BE UNDONE!" -ForegroundColor Red
Write-Host ""
Write-Host "Are you ABSOLUTELY SURE? (Type 'DELETE' to confirm)" -ForegroundColor Red
$confirmation = Read-Host

if ($confirmation -ne 'DELETE') {
    Write-Host ""
    Write-Host "Cleanup canceled." -ForegroundColor Green
    Write-Host ""
    exit 0
}

Write-Host ""
Write-Host "Final confirmation - Type the resource group name to proceed:" -ForegroundColor Yellow
Write-Host "  $ResourceGroupName" -ForegroundColor White
$rgConfirm = Read-Host

if ($rgConfirm -ne $ResourceGroupName) {
    Write-Host ""
    Write-Host "Resource group name doesn't match. Cleanup canceled." -ForegroundColor Green
    Write-Host ""
    exit 0
}

Write-Host ""
Write-Host "Checking if resource group exists..." -ForegroundColor Yellow

$rgExists = az group exists --name $ResourceGroupName

if ($rgExists -eq "false") {
    Write-Host "  ℹ️  Resource group does not exist" -ForegroundColor Cyan
    Write-Host ""
    exit 0
}

Write-Host "  ✅ Resource group found" -ForegroundColor Green
Write-Host ""
Write-Host "Deleting resource group: $ResourceGroupName..." -ForegroundColor Yellow
Write-Host "  (This will take 10-15 minutes)" -ForegroundColor Gray
Write-Host ""

az group delete --name $ResourceGroupName --yes --no-wait

if ($LASTEXITCODE -eq 0) {
    Write-Host ""
    Write-Host "=========================================" -ForegroundColor Green
    Write-Host "✅ Deletion Initiated" -ForegroundColor Green
    Write-Host "=========================================" -ForegroundColor Green
    Write-Host ""
    Write-Host "Resource group deletion has been started in the background." -ForegroundColor White
    Write-Host ""
    Write-Host "⏳ Estimated completion time: 10-15 minutes" -ForegroundColor Yellow
    Write-Host ""
    Write-Host "Check deletion status:" -ForegroundColor Cyan
    Write-Host "  az group exists --name $ResourceGroupName" -ForegroundColor Gray
    Write-Host ""
    Write-Host "When it returns 'false', cleanup is complete." -ForegroundColor White
    Write-Host ""
    Write-Host "You can then proceed with redeployment:" -ForegroundColor Cyan
    Write-Host "  .\deploy-all.ps1" -ForegroundColor Gray
    Write-Host ""
    
    # Remove local config file
    if (Test-Path ".\deployment-config.json") {
        Remove-Item ".\deployment-config.json" -Force
        Write-Host "Local configuration file removed." -ForegroundColor Gray
        Write-Host ""
    }
} else {
    Write-Host ""
    Write-Host "❌ Failed to delete resource group" -ForegroundColor Red
    Write-Host ""
    Write-Host "Common causes:" -ForegroundColor Yellow
    Write-Host "  - Resource locks preventing deletion" -ForegroundColor White
    Write-Host "  - Insufficient permissions" -ForegroundColor White
    Write-Host "  - Resources with dependencies" -ForegroundColor White
    Write-Host ""
    Write-Host "Try manual deletion via Azure Portal:" -ForegroundColor Cyan
    Write-Host "  https://portal.azure.com/#blade/HubsExtension/BrowseResourceGroups" -ForegroundColor Gray
    Write-Host ""
    exit 1
}