<#
.SYNOPSIS
    Master deployment script for ADX Aviation Events Demo
.DESCRIPTION
    Runs all deployment steps in sequence
.NOTES
    Author: CC-Fleming
    Date: 2025-11-12
    Version: 1.0
#>

param(
    [string]$Location = "eastus",
    [switch]$SkipCleanup,
    [switch]$SkipVerify
)

$ErrorActionPreference = "Stop"

Write-Host ""
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host "ADX Aviation Events - Complete Deployment" -ForegroundColor Cyan
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "Date (UTC): $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')" -ForegroundColor Gray
Write-Host "User: $env:USERNAME" -ForegroundColor Gray
Write-Host "Location: $Location" -ForegroundColor Gray
Write-Host ""

# Check prerequisites
Write-Host "Checking prerequisites..." -ForegroundColor Yellow

# Check Azure CLI
try {
    $azVersion = az --version 2>&1 | Select-String "azure-cli" | ForEach-Object { $_.ToString().Trim() }
    Write-Host "  ✅ Azure CLI: $azVersion" -ForegroundColor Green
} catch {
    Write-Host "  ❌ Azure CLI not found. Install from: https://aka.ms/installazurecliwindows" -ForegroundColor Red
    exit 1
}

# Check Azure login
$account = az account show 2>$null | ConvertFrom-Json
if (-not $account) {
    Write-Host "  ❌ Not logged into Azure. Run: az login" -ForegroundColor Red
    exit 1
}
Write-Host "  ✅ Logged in as: $($account.user.name)" -ForegroundColor Green
Write-Host "  Subscription: $($account.name)" -ForegroundColor Gray

Write-Host ""
Write-Host "This will deploy:" -ForegroundColor Yellow
Write-Host "  1. Resource Group" -ForegroundColor White
Write-Host "  2. ADX Cluster (~10 minutes)" -ForegroundColor White
Write-Host "  3. Event Hub" -ForegroundColor White
Write-Host "  4. Database Schema" -ForegroundColor White
Write-Host "  5. Data Connection" -ForegroundColor White
Write-Host ""
Write-Host "Estimated time: 15-20 minutes" -ForegroundColor Cyan
Write-Host "Estimated cost: ~$100-135/month" -ForegroundColor Yellow
Write-Host ""
Write-Host "Proceed? (Y/N)" -ForegroundColor Yellow
$response = Read-Host

if ($response -ne 'Y' -and $response -ne 'y') {
    Write-Host "Deployment canceled." -ForegroundColor Gray
    exit 0
}

$deploymentStart = Get-Date

# Step 1: Optional Cleanup
if (-not $SkipCleanup) {
    Write-Host ""
    Write-Host "=========================================" -ForegroundColor Cyan
    Write-Host "Step 0: Cleanup (Optional)" -ForegroundColor Cyan
    Write-Host "=========================================" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "Delete existing resources? (Y/N)" -ForegroundColor Yellow
    $cleanup = Read-Host
    
    if ($cleanup -eq 'Y' -or $cleanup -eq 'y') {
        & ".\scripts\01-cleanup.ps1"
        if ($LASTEXITCODE -ne 0) {
            Write-Host "Cleanup failed. Continuing anyway..." -ForegroundColor Yellow
        }
        Write-Host "Waiting for cleanup to complete (30 seconds)..." -ForegroundColor Yellow
        Start-Sleep -Seconds 30
    }
}

# Step 2: Deploy Infrastructure
Write-Host ""
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host "Step 1: Deploy Infrastructure" -ForegroundColor Cyan
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host ""

& ".\scripts\02-deploy-infrastructure.ps1" -Location $Location

if ($LASTEXITCODE -ne 0) {
    Write-Host ""
    Write-Host "❌ Infrastructure deployment failed!" -ForegroundColor Red
    exit 1
}

# Step 3: Deploy Schema
Write-Host ""
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host "Step 2: Deploy Schema" -ForegroundColor Cyan
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host ""

& ".\scripts\03-deploy-schema.ps1"

if ($LASTEXITCODE -ne 0) {
    Write-Host ""
    Write-Host "❌ Schema deployment failed!" -ForegroundColor Red
    exit 1
}

# Step 4: Create Data Connection
Write-Host ""
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host "Step 3: Create Data Connection" -ForegroundColor Cyan
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host ""

& ".\scripts\04-create-data-connection.ps1"

if ($LASTEXITCODE -ne 0) {
    Write-Host ""
    Write-Host "❌ Data connection creation failed!" -ForegroundColor Red
    exit 1
}

# Step 5: Verify Deployment
if (-not $SkipVerify) {
    Write-Host ""
    Write-Host "=========================================" -ForegroundColor Cyan
    Write-Host "Step 4: Verify Deployment" -ForegroundColor Cyan
    Write-Host "=========================================" -ForegroundColor Cyan
    Write-Host ""
    
    Write-Host "Waiting 60 seconds for resources to stabilize..." -ForegroundColor Yellow
    Start-Sleep -Seconds 60
    
    & ".\scripts\05-verify-deployment.ps1"
}

$deploymentEnd = Get-Date
$duration = ($deploymentEnd - $deploymentStart).TotalMinutes

Write-Host ""
Write-Host "=========================================" -ForegroundColor Green
Write-Host "🎉 DEPLOYMENT COMPLETE!" -ForegroundColor Green
Write-Host "=========================================" -ForegroundColor Green
Write-Host ""
Write-Host "Total Time: $([math]::Round($duration, 1)) minutes" -ForegroundColor White
Write-Host ""

# Load config
if (Test-Path ".\deployment-config.json") {
    $config = Get-Content ".\deployment-config.json" | ConvertFrom-Json
    
    Write-Host "Deployed Resources:" -ForegroundColor Cyan
    Write-Host "  Resource Group: $($config.ResourceGroupName)" -ForegroundColor White
    Write-Host "  ADX Cluster:    $($config.ClusterName)" -ForegroundColor White
    Write-Host "  Database:       $($config.DatabaseName)" -ForegroundColor White
    Write-Host "  Event Hub:      $($config.EventHubNamespace)/$($config.EventHubName)" -ForegroundColor White
    Write-Host "  Location:       $($config.Location)" -ForegroundColor White
    Write-Host ""
    Write-Host "ADX Web UI:" -ForegroundColor Cyan
    Write-Host "  https://dataexplorer.azure.com/clusters/$($config.ClusterName).$($config.Location)" -ForegroundColor Gray
    Write-Host ""
}

Write-Host "Next Steps:" -ForegroundColor Yellow
Write-Host "  1. Send a test event via Azure Portal" -ForegroundColor White
Write-Host "  2. Or run: .\test\send-test-event.ps1" -ForegroundColor White
Write-Host "  3. Wait 90 seconds" -ForegroundColor White
Write-Host "  4. Check ADX: RawEvents | count" -ForegroundColor White
Write-Host ""
Write-Host "Documentation: README.md" -ForegroundColor Cyan
Write-Host "Troubleshooting: docs\TROUBLESHOOTING.md" -ForegroundColor Cyan
Write-Host ""