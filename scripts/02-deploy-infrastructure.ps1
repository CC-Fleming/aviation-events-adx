<#
.SYNOPSIS
    Deploy ADX and Event Hub infrastructure
.DESCRIPTION
    Creates resource group, ADX cluster, Event Hub, and database
.NOTES
    Author: CC-Fleming
    Date: 2025-11-12
    Version: 1.0
#>

param(
    [string]$Location = "eastus",
    [string]$ResourceGroupName = "rg-adx-eventhub-demo"
)

$ErrorActionPreference = "Stop"

Write-Host ""
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host "Deploy ADX & Event Hub Infrastructure" -ForegroundColor Cyan
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "Date (UTC): 2025-11-12 12:29:43" -ForegroundColor Gray
Write-Host "User: CC-Fleming" -ForegroundColor Gray
Write-Host ""

# Generate unique cluster name
$ClusterName = "adxdemo$(Get-Random -Minimum 10000000 -Maximum 99999999)"
$DatabaseName = "aviation-events-db"

Write-Host "Configuration:" -ForegroundColor Yellow
Write-Host "  Resource Group: $ResourceGroupName" -ForegroundColor White
Write-Host "  Location:       $Location" -ForegroundColor White
Write-Host "  Cluster Name:   $ClusterName" -ForegroundColor White
Write-Host "  Database Name:  $DatabaseName" -ForegroundColor White
Write-Host ""

# Check prerequisites
Write-Host "Checking prerequisites..." -ForegroundColor Yellow

# Check Azure login
$account = az account show --output json 2>$null | ConvertFrom-Json

if (-not $account) {
    Write-Host "  ❌ Not logged into Azure" -ForegroundColor Red
    Write-Host ""
    Write-Host "Please run: az login" -ForegroundColor Yellow
    Write-Host ""
    exit 1
}

Write-Host "  ✅ Logged in as: $($account.user.name)" -ForegroundColor Green
Write-Host "     Subscription: $($account.name)" -ForegroundColor Gray
Write-Host ""

# Check provider registration
Write-Host "Checking Azure providers..." -ForegroundColor Yellow
$kustoProvider = az provider show --namespace Microsoft.Kusto --output json 2>$null | ConvertFrom-Json

if ($kustoProvider.registrationState -ne "Registered") {
    Write-Host "  ⚠️  Registering Microsoft.Kusto provider..." -ForegroundColor Yellow
    az provider register --namespace Microsoft.Kusto --wait
    Write-Host "  ✅ Provider registered" -ForegroundColor Green
} else {
    Write-Host "  ✅ Microsoft.Kusto provider registered" -ForegroundColor Green
}

$eventHubProvider = az provider show --namespace Microsoft.EventHub --output json 2>$null | ConvertFrom-Json

if ($eventHubProvider.registrationState -ne "Registered") {
    Write-Host "  ⚠️  Registering Microsoft.EventHub provider..." -ForegroundColor Yellow
    az provider register --namespace Microsoft.EventHub --wait
    Write-Host "  ✅ Provider registered" -ForegroundColor Green
} else {
    Write-Host "  ✅ Microsoft.EventHub provider registered" -ForegroundColor Green
}

Write-Host ""

$startTime = Get-Date

# Step 1: Create Resource Group
Write-Host "[1/6] Creating resource group..." -ForegroundColor Yellow

$rgExists = az group exists --name $ResourceGroupName

if ($rgExists -eq "true") {
    Write-Host "  ℹ️  Resource group already exists" -ForegroundColor Cyan
} else {
    az group create `
        --name $ResourceGroupName `
        --location $Location `
        --output none
    
    if ($LASTEXITCODE -eq 0) {
        Write-Host "  ✅ Resource group created" -ForegroundColor Green
    } else {
        Write-Host "  ❌ Failed to create resource group" -ForegroundColor Red
        exit 1
    }
}

# Step 2: Create ADX Cluster
Write-Host ""
Write-Host "[2/6] Creating ADX cluster..." -ForegroundColor Yellow
Write-Host "  ⏳ This takes 10-15 minutes. Please be patient..." -ForegroundColor Gray
Write-Host "  Cluster: $ClusterName" -ForegroundColor Gray
Write-Host "  SKU: Dev(No SLA)_Standard_E2a_v4" -ForegroundColor Gray
Write-Host "  Streaming Ingestion: Enabled" -ForegroundColor Gray
Write-Host ""

$clusterCreateStart = Get-Date

# Create cluster with system-assigned identity (fixed parameter format)
$clusterResult = az kusto cluster create `
    --resource-group $ResourceGroupName `
    --cluster-name $ClusterName `
    --location $Location `
    --sku name="Dev(No SLA)_Standard_E2a_v4" capacity=1 tier="Basic" `
    --enable-streaming-ingest true `
    --enable-purge true `
    --type SystemAssigned `
    --output json 2>&1

if ($LASTEXITCODE -eq 0) {
    $clusterCreateEnd = Get-Date
    $clusterDuration = ($clusterCreateEnd - $clusterCreateStart).TotalMinutes
    Write-Host "  ✅ ADX cluster created in $([math]::Round($clusterDuration, 1)) minutes" -ForegroundColor Green
} else {
    Write-Host "  ❌ Failed to create ADX cluster" -ForegroundColor Red
    Write-Host ""
    Write-Host "Error details:" -ForegroundColor Yellow
    Write-Host $clusterResult -ForegroundColor DarkGray
    Write-Host ""
    Write-Host "Troubleshooting:" -ForegroundColor Cyan
    Write-Host "  1. Try a different region:" -ForegroundColor White
    Write-Host "     .\scripts\02-deploy-infrastructure.ps1 -Location westus2" -ForegroundColor Gray
    Write-Host "  2. Check subscription quotas in Azure Portal" -ForegroundColor White
    Write-Host "  3. Verify Contributor permissions" -ForegroundColor White
    Write-Host ""
    exit 1
}

# Step 3: Create Database
Write-Host ""
Write-Host "[3/6] Creating database..." -ForegroundColor Yellow
Write-Host "  Database: $DatabaseName" -ForegroundColor Gray

az kusto database create `
    --resource-group $ResourceGroupName `
    --cluster-name $ClusterName `
    --database-name $DatabaseName `
    --read-write-database soft-delete-period=P365D hot-cache-period=P31D location=$Location `
    --output none

if ($LASTEXITCODE -eq 0) {
    Write-Host "  ✅ Database created" -ForegroundColor Green
} else {
    Write-Host "  ❌ Failed to create database" -ForegroundColor Red
    exit 1
}

# Step 4: Create Event Hub Namespace
Write-Host ""
Write-Host "[4/6] Creating Event Hub namespace..." -ForegroundColor Yellow

$EventHubNamespace = "$ClusterName-ehns"
Write-Host "  Namespace: $EventHubNamespace" -ForegroundColor Gray

az eventhubs namespace create `
    --resource-group $ResourceGroupName `
    --name $EventHubNamespace `
    --location $Location `
    --sku Standard `
    --output none

if ($LASTEXITCODE -eq 0) {
    Write-Host "  ✅ Event Hub namespace created" -ForegroundColor Green
} else {
    Write-Host "  ❌ Failed to create Event Hub namespace" -ForegroundColor Red
    exit 1
}

# Step 5: Create Event Hub
Write-Host ""
Write-Host "[5/6] Creating Event Hub..." -ForegroundColor Yellow

$EventHubName = "aviation-events"
Write-Host "  Event Hub: $EventHubName" -ForegroundColor Gray
Write-Host "  Partitions: 4" -ForegroundColor Gray
Write-Host "  Retention: 1 day" -ForegroundColor Gray

az eventhubs eventhub create `
    --resource-group $ResourceGroupName `
    --namespace-name $EventHubNamespace `
    --name $EventHubName `
    --partition-count 4 `
    --cleanup-policy Delete `
    --retention-time 1 `
    --output none

if ($LASTEXITCODE -eq 0) {
    Write-Host "  ✅ Event Hub created" -ForegroundColor Green
} else {
    Write-Host "  ❌ Failed to create Event Hub" -ForegroundColor Red
    
    # Fallback: Try with minimal parameters
    Write-Host "  Attempting with minimal parameters..." -ForegroundColor Yellow
    
    az eventhubs eventhub create `
        --resource-group $ResourceGroupName `
        --namespace-name $EventHubNamespace `
        --name $EventHubName `
        --partition-count 4 `
        --cleanup-policy Delete `
        --output none
    
    if ($LASTEXITCODE -eq 0) {
        Write-Host "  ✅ Event Hub created (with defaults)" -ForegroundColor Green
    } else {
        Write-Host "  ❌ Failed to create Event Hub" -ForegroundColor Red
        exit 1
    }
}

# Step 6: Enable Streaming Ingestion on Database
Write-Host ""
Write-Host "[6/6] Configuring database streaming ingestion..." -ForegroundColor Yellow

$token = az account get-access-token `
    --resource "https://$ClusterName.$Location.kusto.windows.net" `
    --query accessToken -o tsv

if (-not $token) {
    Write-Host "  ⚠️  Could not get access token" -ForegroundColor Yellow
} else {
    $headers = @{
        'Authorization' = "Bearer $token"
        'Content-Type'  = 'application/json; charset=utf-8'
    }
    
    $mgmtUrl = "https://$ClusterName.$Location.kusto.windows.net/v1/rest/mgmt"
    
    $body = @{
        db = $DatabaseName
        csl = ".alter database ['$DatabaseName'] policy streamingingestion enable"
    } | ConvertTo-Json
    
    try {
        Invoke-RestMethod -Uri $mgmtUrl -Method Post -Headers $headers -Body $body -ContentType "application/json; charset=utf-8" | Out-Null
        Write-Host "  ✅ Streaming ingestion enabled" -ForegroundColor Green
    }
    catch {
        Write-Host "  ⚠️  Could not enable streaming ingestion (may already be enabled)" -ForegroundColor Yellow
    }
}

$endTime = Get-Date
$duration = ($endTime - $startTime).TotalMinutes

Write-Host ""
Write-Host "=========================================" -ForegroundColor Green
Write-Host "✅ Infrastructure Deployed!" -ForegroundColor Green
Write-Host "=========================================" -ForegroundColor Green
Write-Host ""
Write-Host "Deployment completed in $([math]::Round($duration, 1)) minutes" -ForegroundColor White
Write-Host ""
Write-Host "Resources Created:" -ForegroundColor Cyan
Write-Host "  Resource Group:    $ResourceGroupName" -ForegroundColor White
Write-Host "  ADX Cluster:       $ClusterName" -ForegroundColor White
Write-Host "  Database:          $DatabaseName" -ForegroundColor White
Write-Host "  Event Hub NS:      $EventHubNamespace" -ForegroundColor White
Write-Host "  Event Hub:         $EventHubName" -ForegroundColor White
Write-Host "  Location:          $Location" -ForegroundColor White
Write-Host ""
Write-Host "ADX Web UI:" -ForegroundColor Cyan
Write-Host "  https://dataexplorer.azure.com/clusters/$ClusterName.$Location" -ForegroundColor Gray
Write-Host ""
Write-Host "Azure Portal:" -ForegroundColor Cyan
Write-Host "  https://portal.azure.com/#@/resource/subscriptions/$($account.id)/resourceGroups/$ResourceGroupName/overview" -ForegroundColor Gray
Write-Host ""

# Save configuration
$config = @{
    ResourceGroupName = $ResourceGroupName
    ClusterName = $ClusterName
    DatabaseName = $DatabaseName
    Location = $Location
    EventHubNamespace = $EventHubNamespace
    EventHubName = $EventHubName
    DeployedAt = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
    DeployedBy = "CC-Fleming"
} | ConvertTo-Json

$config | Out-File -FilePath ".\deployment-config.json" -Encoding UTF8

Write-Host "Configuration saved to: deployment-config.json" -ForegroundColor Gray
Write-Host ""
Write-Host "Next Step:" -ForegroundColor Yellow
Write-Host "  .\scripts\03-deploy-schema.ps1" -ForegroundColor White
Write-Host ""

exit 0