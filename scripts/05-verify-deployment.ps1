<#
.SYNOPSIS
    Verify ADX deployment health
.DESCRIPTION
    Checks all components are correctly deployed and configured
.NOTES
    Author: CC-Fleming
    Date: 2025-11-12 12:33:48
    Version: 1.0
#>

$ErrorActionPreference = "Stop"

Write-Host ""
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host "Verify ADX Deployment" -ForegroundColor Cyan
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "Date (UTC): 2025-11-12 12:33:48" -ForegroundColor Gray
Write-Host "User: CC-Fleming" -ForegroundColor Gray
Write-Host ""

# Load configuration
if (-not (Test-Path ".\deployment-config.json")) {
    Write-Host "❌ deployment-config.json not found" -ForegroundColor Red
    Write-Host ""
    Write-Host "No deployment to verify. Run deployment first:" -ForegroundColor Yellow
    Write-Host "  .\deploy-all.ps1" -ForegroundColor White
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

Write-Host "Verifying deployment:" -ForegroundColor Yellow
Write-Host "  Resource Group: $ResourceGroupName" -ForegroundColor White
Write-Host "  ADX Cluster:    $ClusterName" -ForegroundColor White
Write-Host "  Database:       $DatabaseName" -ForegroundColor White
Write-Host ""

$issuesFound = 0
$checksTotal = 0

# Helper function for checks
function Test-Component {
    param(
        [string]$Name,
        [scriptblock]$Test,
        [string]$SuccessMessage,
        [string]$FailureMessage
    )
    
    $script:checksTotal++
    Write-Host "[$script:checksTotal] Checking $Name..." -ForegroundColor Yellow
    
    try {
        $result = & $Test
        if ($result) {
            Write-Host "  ✅ $SuccessMessage" -ForegroundColor Green
            return $true
        } else {
            Write-Host "  ❌ $FailureMessage" -ForegroundColor Red
            $script:issuesFound++
            return $false
        }
    }
    catch {
        Write-Host "  ❌ Error: $_" -ForegroundColor Red
        $script:issuesFound++
        return $false
    }
}

# Check 1: Resource Group
Test-Component -Name "Resource Group" -Test {
    $rg = az group show --name $ResourceGroupName --output json 2>$null | ConvertFrom-Json
    return $rg -ne $null
} -SuccessMessage "Resource group exists" -FailureMessage "Resource group not found"

# Check 2: ADX Cluster
Test-Component -Name "ADX Cluster" -Test {
    $cluster = az kusto cluster show --resource-group $ResourceGroupName --name $ClusterName --output json 2>$null | ConvertFrom-Json
    if ($cluster) {
        Write-Host "     State: $($cluster.state)" -ForegroundColor DarkGray
        Write-Host "     SKU: $($cluster.sku.name)" -ForegroundColor DarkGray
        return $cluster.state -eq "Running"
    }
    return $false
} -SuccessMessage "Cluster is running" -FailureMessage "Cluster not running or not found"

# Check 3: Database
Test-Component -Name "Database" -Test {
    $db = az kusto database show --resource-group $ResourceGroupName --cluster-name $ClusterName --database-name $DatabaseName --output json 2>$null | ConvertFrom-Json
    if ($db) {
        Write-Host "     Provisioning State: $($db.provisioningState)" -ForegroundColor DarkGray
        return $db.provisioningState -eq "Succeeded"
    }
    return $false
} -SuccessMessage "Database provisioned successfully" -FailureMessage "Database not found or failed to provision"

# Check 4: Event Hub Namespace
Test-Component -Name "Event Hub Namespace" -Test {
    $ehns = az eventhubs namespace show --resource-group $ResourceGroupName --name $EventHubNamespace --output json 2>$null | ConvertFrom-Json
    if ($ehns) {
        Write-Host "     Status: $($ehns.status)" -ForegroundColor DarkGray
        return $ehns.status -eq "Active"
    }
    return $false
} -SuccessMessage "Event Hub namespace is active" -FailureMessage "Event Hub namespace not active or not found"

# Check 5: Event Hub
Test-Component -Name "Event Hub" -Test {
    $eh = az eventhubs eventhub show --resource-group $ResourceGroupName --namespace-name $EventHubNamespace --name $EventHubName --output json 2>$null | ConvertFrom-Json
    if ($eh) {
        Write-Host "     Partitions: $($eh.partitionCount)" -ForegroundColor DarkGray
        Write-Host "     Status: $($eh.status)" -ForegroundColor DarkGray
        return $eh.status -eq "Active"
    }
    return $false
} -SuccessMessage "Event Hub is active" -FailureMessage "Event Hub not active or not found"

# Check 6: Data Connection
Test-Component -Name "Data Connection" -Test {
    $dc = az kusto data-connection show --resource-group $ResourceGroupName --cluster-name $ClusterName --database-name $DatabaseName --data-connection-name "aviation-events-dc" --output json 2>$null | ConvertFrom-Json
    if ($dc) {
        Write-Host "     Provisioning State: $($dc.provisioningState)" -ForegroundColor DarkGray
        Write-Host "     Table: $($dc.tableName)" -ForegroundColor DarkGray
        Write-Host "     Mapping: $($dc.mappingRuleName)" -ForegroundColor DarkGray
        return $dc.provisioningState -eq "Succeeded"
    }
    return $false
} -SuccessMessage "Data connection is ready" -FailureMessage "Data connection not ready or not found"

# Check 7: Cluster Identity
Test-Component -Name "Cluster Managed Identity" -Test {
    $cluster = az kusto cluster show --resource-group $ResourceGroupName --name $ClusterName --output json 2>$null | ConvertFrom-Json
    if ($cluster.identity -and $cluster.identity.principalId) {
        Write-Host "     Principal ID: $($cluster.identity.principalId)" -ForegroundColor DarkGray
        return $true
    }
    return $false
} -SuccessMessage "System-assigned identity configured" -FailureMessage "Managed identity not configured"

# Check 8: Event Hub Permissions
Test-Component -Name "Event Hub Permissions" -Test {
    $cluster = az kusto cluster show --resource-group $ResourceGroupName --name $ClusterName --output json 2>$null | ConvertFrom-Json
    $clusterIdentity = $cluster.identity.principalId
    
    $eventHub = az eventhubs eventhub show --resource-group $ResourceGroupName --namespace-name $EventHubNamespace --name $EventHubName --output json 2>$null | ConvertFrom-Json
    $eventHubResourceId = $eventHub.id
    
    $roleAssignments = az role assignment list --assignee $clusterIdentity --scope $eventHubResourceId --output json 2>$null | ConvertFrom-Json
    $hasDataReceiver = $roleAssignments | Where-Object { $_.roleDefinitionName -eq "Azure Event Hubs Data Receiver" }
    
    if ($hasDataReceiver) {
        Write-Host "     Role: Azure Event Hubs Data Receiver" -ForegroundColor DarkGray
        return $true
    }
    return $false
} -SuccessMessage "Permissions configured correctly" -FailureMessage "Missing 'Azure Event Hubs Data Receiver' role"

# Check 9: ADX Tables (via REST API)
Write-Host "[9] Checking ADX Tables..." -ForegroundColor Yellow

$token = az account get-access-token --resource "https://$ClusterName.$Location.kusto.windows.net" --query accessToken -o tsv

if ($token) {
    $headers = @{
        'Authorization' = "Bearer $token"
        'Content-Type'  = 'application/json; charset=utf-8'
    }
    
    $mgmtUrl = "https://$ClusterName.$Location.kusto.windows.net/v1/rest/mgmt"
    
    $body = @{
        db = $DatabaseName
        csl = ".show tables | project TableName"
    } | ConvertTo-Json
    
    try {
        $response = Invoke-RestMethod -Uri $mgmtUrl -Method Post -Headers $headers -Body $body -ContentType "application/json; charset=utf-8"
        
        $tables = $response.Tables[0].Rows | ForEach-Object { $_[0] }
        $expectedTables = @("RawEvents", "FlightEvents", "CommandResults", "PairingEvents", "DataProblems")
        
        $allTablesExist = $true
        foreach ($expectedTable in $expectedTables) {
            if ($tables -contains $expectedTable) {
                Write-Host "  ✅ $expectedTable" -ForegroundColor Green
            } else {
                Write-Host "  ❌ $expectedTable (missing)" -ForegroundColor Red
                $allTablesExist = $false
                $issuesFound++
            }
        }
        
        if (-not $allTablesExist) {
            $checksTotal++
        }
    }
    catch {
        Write-Host "  ❌ Could not query tables: $_" -ForegroundColor Red
        $issuesFound++
    }
} else {
    Write-Host "  ⚠️  Could not authenticate to ADX" -ForegroundColor Yellow
    $issuesFound++
}

# Check 10: Update Policies
Write-Host ""
Write-Host "[10] Checking Update Policies..." -ForegroundColor Yellow

if ($token) {
    $body = @{
        db = $DatabaseName
        csl = ".show tables | where TableName != 'RawEvents' | project TableName"
    } | ConvertTo-Json
    
    try {
        $response = Invoke-RestMethod -Uri $mgmtUrl -Method Post -Headers $headers -Body $body -ContentType "application/json; charset=utf-8"
        $tables = $response.Tables[0].Rows | ForEach-Object { $_[0] }
        
        foreach ($table in $tables) {
            $policyBody = @{
                db = $DatabaseName
                csl = ".show table $table policy update"
            } | ConvertTo-Json
            
            try {
                $policyResponse = Invoke-RestMethod -Uri $mgmtUrl -Method Post -Headers $headers -Body $policyBody -ContentType "application/json; charset=utf-8"
                
                if ($policyResponse.Tables[0].Rows.Count -gt 0) {
                    $policy = $policyResponse.Tables[0].Rows[0][0] | ConvertFrom-Json
                    if ($policy.IsEnabled) {
                        Write-Host "  ✅ $table (enabled)" -ForegroundColor Green
                    } else {
                        Write-Host "  ⚠️  $table (disabled)" -ForegroundColor Yellow
                    }
                } else {
                    Write-Host "  ❌ $table (no policy found)" -ForegroundColor Red
                    $issuesFound++
                }
            }
            catch {
                Write-Host "  ❌ $table (error checking policy)" -ForegroundColor Red
                $issuesFound++
            }
        }
    }
    catch {
        Write-Host "  ❌ Could not query update policies: $_" -ForegroundColor Red
        $issuesFound++
    }
}

# Summary
Write-Host ""
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host "Verification Summary" -ForegroundColor Cyan
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host ""

if ($issuesFound -eq 0) {
    Write-Host "✅ All checks passed! ($checksTotal/$checksTotal)" -ForegroundColor Green
    Write-Host ""
    Write-Host "Deployment is healthy and ready to use." -ForegroundColor White
    Write-Host ""
    Write-Host "Next Steps:" -ForegroundColor Yellow
    Write-Host "  1. Send a test event:" -ForegroundColor White
    Write-Host "     .\test\send-test-event.ps1" -ForegroundColor Gray
    Write-Host ""
    Write-Host "  2. Open ADX Web UI:" -ForegroundColor White
    Write-Host "     https://dataexplorer.azure.com/clusters/$ClusterName.$Location" -ForegroundColor Gray
    Write-Host ""
    Write-Host "  3. Run sample queries:" -ForegroundColor White
    Write-Host "     RawEvents | count" -ForegroundColor Gray
    Write-Host "     FlightEvents | take 10" -ForegroundColor Gray
    Write-Host ""
} else {
    Write-Host "⚠️  Found $issuesFound issue(s) out of $checksTotal checks" -ForegroundColor Yellow
    Write-Host ""
    Write-Host "Review the errors above and:" -ForegroundColor Yellow
    Write-Host "  1. Check Azure Portal for detailed error messages" -ForegroundColor White
    Write-Host "  2. Review deployment logs" -ForegroundColor White
    Write-Host "  3. See docs\TROUBLESHOOTING.md for common issues" -ForegroundColor White
    Write-Host ""
    Write-Host "To redeploy:" -ForegroundColor Cyan
    Write-Host "  .\scripts\01-cleanup.ps1" -ForegroundColor Gray
    Write-Host "  .\deploy-all.ps1" -ForegroundColor Gray
    Write-Host ""
    exit 1
}

exit 0