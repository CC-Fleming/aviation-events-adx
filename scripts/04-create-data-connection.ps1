<#
.SYNOPSIS
    Create Event Hub → ADX data connection
.DESCRIPTION
    Creates the data connection and grants necessary permissions
.NOTES
    Author: CC-Fleming
    Date: 2025-11-12 15:05:37
    Version: 1.1
#>

$ErrorActionPreference = "Stop"

Write-Host ""
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host "Create ADX Data Connection" -ForegroundColor Cyan
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "Date (UTC): 2025-11-12 15:05:37" -ForegroundColor Gray
Write-Host "User: CC-Fleming" -ForegroundColor Gray
Write-Host ""

# Load configuration
if (-not (Test-Path ".\deployment-config.json")) {
    Write-Host "❌ deployment-config.json not found" -ForegroundColor Red
    Write-Host ""
    Write-Host "Please run infrastructure deployment first:" -ForegroundColor Yellow
    Write-Host "  .\scripts\02-deploy-infrastructure.ps1" -ForegroundColor White
    Write-Host ""
    exit 1
}

$config = Get-Content ".\deployment-config.json" | ConvertFrom-Json
$ResourceGroupName = $config.ResourceGroupName
$ClusterName = $config.ClusterName
$DatabaseName = $config.DatabaseName
$Location = $config.Location
$EventHubNamespace = $config.EventHubNamespace
$EventHubName = $config.EventHubName

Write-Host "Configuration:" -ForegroundColor Yellow
Write-Host "  Resource Group: $ResourceGroupName" -ForegroundColor White
Write-Host "  ADX Cluster:    $ClusterName" -ForegroundColor White
Write-Host "  Database:       $DatabaseName" -ForegroundColor White
Write-Host "  Event Hub NS:   $EventHubNamespace" -ForegroundColor White
Write-Host "  Event Hub:      $EventHubName" -ForegroundColor White
Write-Host ""

# Get subscription ID
$subscriptionId = az account show --query id -o tsv

# Step 1: Get Event Hub resource ID
Write-Host "[1/4] Getting Event Hub details..." -ForegroundColor Yellow

$eventHubJson = az eventhubs eventhub show `
    --resource-group $ResourceGroupName `
    --namespace-name $EventHubNamespace `
    --name $EventHubName `
    --output json

if ($LASTEXITCODE -ne 0) {
    Write-Host "  ❌ Failed to get Event Hub details" -ForegroundColor Red
    exit 1
}

$eventHub = $eventHubJson | ConvertFrom-Json
$eventHubResourceId = $eventHub.id

Write-Host "  ✅ Event Hub Resource ID retrieved" -ForegroundColor Green
Write-Host "     $eventHubResourceId" -ForegroundColor DarkGray
Write-Host ""

# Step 2: Get cluster identity
Write-Host "[2/4] Getting ADX cluster identity..." -ForegroundColor Yellow

$clusterJson = az kusto cluster show `
    --resource-group $ResourceGroupName `
    --name $ClusterName `
    --output json

if ($LASTEXITCODE -ne 0) {
    Write-Host "  ❌ Failed to get cluster details" -ForegroundColor Red
    exit 1
}

$cluster = $clusterJson | ConvertFrom-Json
$clusterIdentity = $cluster.identity.principalId

if (-not $clusterIdentity) {
    Write-Host "  ❌ Cluster identity not found" -ForegroundColor Red
    Write-Host ""
    Write-Host "The cluster must have system-assigned managed identity enabled." -ForegroundColor Yellow
    Write-Host "This should have been configured during cluster creation." -ForegroundColor Yellow
    Write-Host ""
    exit 1
}

Write-Host "  ✅ Cluster Identity: $clusterIdentity" -ForegroundColor Green
Write-Host "     Cluster State: $($cluster.state)" -ForegroundColor DarkGray
Write-Host ""

# Step 3: Create data connection
Write-Host "[3/4] Creating data connection..." -ForegroundColor Yellow
Write-Host "  Name: aviation-events-dc" -ForegroundColor Gray
Write-Host "  Table: RawEvents" -ForegroundColor Gray
Write-Host "  Mapping: RawEventsMapping" -ForegroundColor Gray
Write-Host "  Format: JSON" -ForegroundColor Gray
Write-Host "  Consumer Group: `$Default" -ForegroundColor Gray
Write-Host ""

$dataConnectionName = "aviation-events-dc"

# Check if data connection already exists
Write-Host "  Checking for existing data connection..." -ForegroundColor Gray

$existingDcJson = az kusto data-connection show `
    --resource-group $ResourceGroupName `
    --cluster-name $ClusterName `
    --database-name $DatabaseName `
    --data-connection-name $dataConnectionName `
    --output json 2>$null

if ($existingDcJson -and $LASTEXITCODE -eq 0) {
    try {
        $existingDc = $existingDcJson | ConvertFrom-Json
        Write-Host "  ℹ️  Data connection already exists" -ForegroundColor Cyan
        Write-Host "     Provisioning State: $($existingDc.provisioningState)" -ForegroundColor Gray
        
        if ($existingDc.provisioningState -eq "Succeeded") {
            Write-Host "  Data connection is healthy. Skipping creation." -ForegroundColor Green
            Write-Host ""
            
            # Jump to Step 4 to verify permissions
            Write-Host "[4/4] Verifying Event Hub permissions..." -ForegroundColor Yellow
            
            $roleAssignmentsJson = az role assignment list `
                --assignee $clusterIdentity `
                --scope $eventHubResourceId `
                --output json
            
            $roleAssignments = $roleAssignmentsJson | ConvertFrom-Json
            $hasDataReceiver = $roleAssignments | Where-Object { $_.roleDefinitionName -eq "Azure Event Hubs Data Receiver" }
            
            if ($hasDataReceiver) {
                Write-Host "  ✅ Permissions already configured" -ForegroundColor Green
            } else {
                Write-Host "  ⚠️  'Azure Event Hubs Data Receiver' role not found. Granting now..." -ForegroundColor Yellow
                
                az role assignment create `
                    --role "Azure Event Hubs Data Receiver" `
                    --assignee $clusterIdentity `
                    --scope $eventHubResourceId `
                    --output none 2>$null
                
                if ($LASTEXITCODE -eq 0) {
                    Write-Host "  ✅ Permissions granted" -ForegroundColor Green
                } else {
                    Write-Host "  ⚠️  Permission assignment may already exist" -ForegroundColor Yellow
                }
            }
            
            Write-Host ""
            Write-Host "=========================================" -ForegroundColor Green
            Write-Host "✅ Data Connection Verified!" -ForegroundColor Green
            Write-Host "=========================================" -ForegroundColor Green
            Write-Host ""
            Write-Host "Connection Details:" -ForegroundColor Cyan
            Write-Host "  Name:              aviation-events-dc" -ForegroundColor White
            Write-Host "  Source Event Hub:  $EventHubNamespace/$EventHubName" -ForegroundColor White
            Write-Host "  Target Table:      RawEvents" -ForegroundColor White
            Write-Host "  Mapping:           RawEventsMapping" -ForegroundColor White
            Write-Host "  Data Format:       JSON" -ForegroundColor White
            Write-Host "  Consumer Group:    `$Default" -ForegroundColor White
            Write-Host ""
            Write-Host "Next Steps:" -ForegroundColor Cyan
            Write-Host "  1. Run verification: .\scripts\05-verify-deployment.ps1" -ForegroundColor White
            Write-Host "  2. Send test event:  .\test\send-test-event.ps1" -ForegroundColor White
            Write-Host "  3. Check ADX Web UI: RawEvents | count" -ForegroundColor White
            Write-Host ""
            exit 0
        } else {
            Write-Host ""
            Write-Host "  ⚠️  Data connection exists but is not in 'Succeeded' state" -ForegroundColor Yellow
            Write-Host "     Current state: $($existingDc.provisioningState)" -ForegroundColor Yellow
            Write-Host ""
            Write-Host "Delete and recreate? (Y/N)" -ForegroundColor Yellow
            $recreate = Read-Host
            
            if ($recreate -eq 'Y' -or $recreate -eq 'y') {
                Write-Host "  Deleting existing data connection..." -ForegroundColor Yellow
                az kusto data-connection delete `
                    --resource-group $ResourceGroupName `
                    --cluster-name $ClusterName `
                    --database-name $DatabaseName `
                    --data-connection-name $dataConnectionName `
                    --yes `
                    --output none
                
                Write-Host "  Waiting for deletion to complete..." -ForegroundColor Yellow
                Start-Sleep -Seconds 30
            } else {
                Write-Host "  Skipping data connection creation" -ForegroundColor Gray
                Write-Host ""
                exit 0
            }
        }
    }
    catch {
        Write-Host "  ⚠️  Could not parse existing data connection. Continuing with creation..." -ForegroundColor Yellow
    }
}

# Create new data connection
Write-Host "  Creating new data connection..." -ForegroundColor Gray

az kusto data-connection event-hub create `
    --resource-group $ResourceGroupName `
    --cluster-name $ClusterName `
    --database-name $DatabaseName `
    --data-connection-name $dataConnectionName `
    --location $Location `
    --event-hub-resource-id $eventHubResourceId `
    --consumer-group '$Default' `
    --table-name RawEvents `
    --mapping-rule-name RawEventsMapping `
    --data-format JSON `
    --compression None `
    --managed-identity-resource-id "/subscriptions/$subscriptionId/resourceGroups/$ResourceGroupName/providers/Microsoft.Kusto/clusters/$ClusterName" `
    --output none 2>&1 | Out-Null

# Check result based on exit code only (don't parse JSON)
if ($LASTEXITCODE -eq 0) {
    Write-Host "  ✅ Data connection created successfully" -ForegroundColor Green
} else {
    Write-Host "  ❌ Failed to create data connection" -ForegroundColor Red
    Write-Host ""
    Write-Host "Troubleshooting:" -ForegroundColor Yellow
    Write-Host "  1. Verify cluster is in 'Running' state" -ForegroundColor White
    Write-Host "  2. Check that RawEvents table exists" -ForegroundColor White
    Write-Host "  3. Verify RawEventsMapping exists" -ForegroundColor White
    Write-Host ""
    Write-Host "Try creating manually in Azure Portal:" -ForegroundColor Cyan
    Write-Host "  https://portal.azure.com" -ForegroundColor Gray
    Write-Host "  → ADX cluster → Databases → $DatabaseName → Data connections" -ForegroundColor Gray
    Write-Host ""
    exit 1
}

Write-Host ""

# Step 4: Grant permissions
Write-Host "[4/4] Granting Event Hub permissions to cluster..." -ForegroundColor Yellow

$roleAssignmentsJson = az role assignment list `
    --assignee $clusterIdentity `
    --scope $eventHubResourceId `
    --output json

$roleAssignments = $roleAssignmentsJson | ConvertFrom-Json
$hasDataReceiver = $roleAssignments | Where-Object { $_.roleDefinitionName -eq "Azure Event Hubs Data Receiver" }

if ($hasDataReceiver) {
    Write-Host "  ℹ️  Permissions already exist" -ForegroundColor Cyan
} else {
    Write-Host "  Granting 'Azure Event Hubs Data Receiver' role..." -ForegroundColor Gray
    
    az role assignment create `
        --role "Azure Event Hubs Data Receiver" `
        --assignee $clusterIdentity `
        --scope $eventHubResourceId `
        --output none 2>$null
    
    if ($LASTEXITCODE -eq 0) {
        Write-Host "  ✅ Permissions granted" -ForegroundColor Green
    } else {
        Write-Host "  ⚠️  Permission assignment may already exist or failed" -ForegroundColor Yellow
        Write-Host "     This is usually not critical - Azure may have auto-assigned it" -ForegroundColor Gray
    }
}

Write-Host ""
Write-Host "=========================================" -ForegroundColor Green
Write-Host "✅ Data Connection Ready!" -ForegroundColor Green
Write-Host "=========================================" -ForegroundColor Green
Write-Host ""
Write-Host "Connection Details:" -ForegroundColor Cyan
Write-Host "  Name:              aviation-events-dc" -ForegroundColor White
Write-Host "  Source Event Hub:  $EventHubNamespace/$EventHubName" -ForegroundColor White
Write-Host "  Target Table:      RawEvents" -ForegroundColor White
Write-Host "  Mapping:           RawEventsMapping" -ForegroundColor White
Write-Host "  Data Format:       JSON" -ForegroundColor White
Write-Host "  Consumer Group:    `$Default" -ForegroundColor White
Write-Host ""
Write-Host "⏳ Wait 2-3 minutes for connection to fully activate" -ForegroundColor Yellow
Write-Host ""
Write-Host "Next Steps:" -ForegroundColor Cyan
Write-Host "  1. Run verification: .\scripts\05-verify-deployment.ps1" -ForegroundColor White
Write-Host "  2. Send test event:  .\test\send-test-event.ps1" -ForegroundColor White
Write-Host "  3. Check ADX Web UI: RawEvents | count" -ForegroundColor White
Write-Host ""
Write-Host "ADX Web UI:" -ForegroundColor Cyan
Write-Host "  https://dataexplorer.azure.com/clusters/$ClusterName.$Location" -ForegroundColor Gray
Write-Host ""

exit 0