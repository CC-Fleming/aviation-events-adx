<#
.SYNOPSIS
    Send test event to Event Hub
.DESCRIPTION
    Generates and sends a sample flight event to Event Hub using Azure CLI
.NOTES
    Author: CC-Fleming
    Date: 2025-11-12 16:50:25
    Version: 2.0
#>

$ErrorActionPreference = "Stop"

Write-Host ""
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host "Send Test Event to Event Hub" -ForegroundColor Cyan
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "Date (UTC): 2025-11-12 16:50:25" -ForegroundColor Gray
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
$ClusterName = $config.ClusterName
$DatabaseName = $config.DatabaseName
$Location = $config.Location
$EventHubNamespace = $config.EventHubNamespace
$EventHubName = $config.EventHubName

if (-not $EventHubName) {
    $EventHubName = "aviation-events"
    Write-Host "⚠️  EventHubName not in config, using default: $EventHubName" -ForegroundColor Yellow
}

Write-Host "Target Environment:" -ForegroundColor Yellow
Write-Host "  Event Hub: $EventHubNamespace/$EventHubName" -ForegroundColor White
Write-Host "  ADX Cluster: $ClusterName" -ForegroundColor White
Write-Host "  Database: $DatabaseName" -ForegroundColor White
Write-Host ""

# Generate GUIDs for test event
$commandId = [guid]::NewGuid().ToString()
$diagnosticId = [guid]::NewGuid().ToString()
$traceId = [guid]::NewGuid().ToString('N')
$spanId = [guid]::NewGuid().ToString('N').Substring(0, 16)
$timestamp = (Get-Date).ToUniversalTime().ToString("yyyyMMddHHmmss")
$flightId = "FL-TEST-$timestamp"

# Generate test event
$testEvent = @{
    timestamp = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ss.fffZ")
    topic = "load-command-topic"
    partition = 0
    message = @{
        command = "CREATE"
        commandId = $commandId
        tloItem = @{
            tlot = "Flight"
            tloid = $flightId
            tlo = @{
                carrierCode = "AA"
                flightNumber = "100"
                operationDate = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddT00:00:00Z")
                origAirportID = "AP-JFK"
                destAirportID = "AP-LAX"
                dptDateTimeSch = (Get-Date).AddHours(2).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ss.fffZ")
                arrDateTimeSch = (Get-Date).AddHours(8).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ss.fffZ")
                aircraftID = "N12345"
                subfleetID = "737-800"
                flightState = "SCHEDULED"
                flightClass = "J"
                serviceType = "PASSENGER"
                isCanceled = $false
                arrTerminal = "4"
            }
        }
    }
    headers = @{
        usr = @{
            "Diagnostic-Id" = $diagnosticId
            traceparent = "00-$traceId-$spanId-01"
        }
        sys = @{
            "x-opt-sequence-number" = 1
            "x-opt-enqueued-time" = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ss.fffZ")
        }
    }
}

$eventJson = $testEvent | ConvertTo-Json -Depth 10 -Compress

Write-Host "Test Event Generated:" -ForegroundColor Cyan
Write-Host "  Event Type: Flight (AA100 JFK→LAX)" -ForegroundColor White
Write-Host "  Flight ID:  $flightId" -ForegroundColor White
Write-Host "  Command ID: $commandId" -ForegroundColor Gray
Write-Host ""

# Save to file
$testDir = ".\test-events"
if (-not (Test-Path $testDir)) {
    New-Item -ItemType Directory -Path $testDir -Force | Out-Null
}

$testEventFile = Join-Path $testDir "test-event-$timestamp.json"
$eventJson | Out-File -FilePath $testEventFile -Encoding UTF8 -NoNewline

Write-Host "Event saved to: $testEventFile" -ForegroundColor Green
Write-Host ""

# Method 1: Try using Azure CLI to send (may not work reliably)
Write-Host "=========================================" -ForegroundColor Yellow
Write-Host "Attempting to Send Event" -ForegroundColor Yellow
Write-Host "=========================================" -ForegroundColor Yellow
Write-Host ""

Write-Host "[Method 1] Trying Azure CLI..." -ForegroundColor Cyan

# Get Event Hub connection string
$connectionString = az eventhubs namespace authorization-rule keys list `
    --resource-group $ResourceGroupName `
    --namespace-name $EventHubNamespace `
    --name RootManageSharedAccessKey `
    --query primaryConnectionString -o tsv 2>$null

if ($connectionString -and $LASTEXITCODE -eq 0) {
    Write-Host "  Got connection string" -ForegroundColor Gray
    
    # Try to send using az eventhubs eventhub message send (may not exist in all CLI versions)
    Write-Host "  Attempting to send event..." -ForegroundColor Gray
    
    # Create temp file for event data
    $tempEventFile = [System.IO.Path]::GetTempFileName()
    $eventJson | Out-File -FilePath $tempEventFile -Encoding UTF8 -NoNewline
    
    # Try sending (this command may not exist)
    $sendResult = az eventhubs eventhub message send `
        --resource-group $ResourceGroupName `
        --namespace-name $EventHubNamespace `
        --eventhub-name $EventHubName `
        --body "@$tempEventFile" `
        2>&1
    
    Remove-Item $tempEventFile -ErrorAction SilentlyContinue
    
    if ($LASTEXITCODE -eq 0) {
        Write-Host "  ✅ Event sent via Azure CLI!" -ForegroundColor Green
        $sentViaAzCli = $true
    } else {
        Write-Host "  ⚠️  Azure CLI send not available or failed" -ForegroundColor Yellow
        $sentViaAzCli = $false
    }
} else {
    Write-Host "  ⚠️  Could not get connection string" -ForegroundColor Yellow
    $sentViaAzCli = $false
}

Write-Host ""

# Method 2: PowerShell with Azure.Messaging.EventHubs (check if available)
if (-not $sentViaAzCli) {
    Write-Host "[Method 2] Checking for PowerShell Event Hubs module..." -ForegroundColor Cyan
    
    $hasEventHubsModule = Get-Module -ListAvailable -Name Azure.Messaging.EventHubs -ErrorAction SilentlyContinue
    
    if ($hasEventHubsModule) {
        Write-Host "  Azure.Messaging.EventHubs module found" -ForegroundColor Gray
        Write-Host "  (Sending via PowerShell is complex - skipping for now)" -ForegroundColor Gray
    } else {
        Write-Host "  Azure.Messaging.EventHubs module not installed" -ForegroundColor Gray
    }
    
    Write-Host ""
}

# Method 3: Manual instructions (always show as fallback)
if (-not $sentViaAzCli) {
    Write-Host "=========================================" -ForegroundColor Yellow
    Write-Host "📋 Manual Send Required" -ForegroundColor Yellow
    Write-Host "=========================================" -ForegroundColor Yellow
    Write-Host ""
    Write-Host "Please send the event manually via Azure Portal:" -ForegroundColor White
    Write-Host ""
    
    Write-Host "Step 1: Open Azure Portal" -ForegroundColor Cyan
    Write-Host "  https://portal.azure.com" -ForegroundColor Gray
    Write-Host ""
    
    Write-Host "Step 2: Navigate to Event Hub" -ForegroundColor Cyan
    Write-Host "  Resource Groups > $ResourceGroupName >" -ForegroundColor Gray
    Write-Host "  $EventHubNamespace > Event Hubs > $EventHubName" -ForegroundColor Gray
    Write-Host ""
    
    Write-Host "Step 3: Open Event Hub Explorer" -ForegroundColor Cyan
    Write-Host "  Click 'Generate Data' or 'Send Events' in the left menu" -ForegroundColor Gray
    Write-Host ""
    
    Write-Host "Step 4: Paste JSON Event" -ForegroundColor Cyan
    Write-Host "  Copy the JSON below and paste into the 'Content' box:" -ForegroundColor Gray
    Write-Host ""
    
    Write-Host "----------------------------------------" -ForegroundColor DarkGray
    Write-Host $eventJson -ForegroundColor White
    Write-Host "----------------------------------------" -ForegroundColor DarkGray
    Write-Host ""
    
    Write-Host "Step 5: Send Event" -ForegroundColor Cyan
    Write-Host "  Click the 'Send' button" -ForegroundColor Gray
    Write-Host ""
    
    # Offer to copy to clipboard
    Write-Host "Copy JSON to clipboard? (Y/N)" -ForegroundColor Yellow
    $copyToClipboard = Read-Host
    
    if ($copyToClipboard -eq 'Y' -or $copyToClipboard -eq 'y') {
        try {
            $eventJson | Set-Clipboard
            Write-Host ""
            Write-Host "✅ JSON copied to clipboard!" -ForegroundColor Green
            Write-Host "   Ready to paste into Azure Portal" -ForegroundColor Gray
            Write-Host ""
        }
        catch {
            Write-Host ""
            Write-Host "⚠️  Could not copy to clipboard" -ForegroundColor Yellow
            Write-Host "   Manually copy the JSON above" -ForegroundColor Gray
            Write-Host ""
        }
    }
    
    Write-Host ""
    Write-Host "Open Azure Portal now? (Y/N)" -ForegroundColor Yellow
    $openPortal = Read-Host
    
    if ($openPortal -eq 'Y' -or $openPortal -eq 'y') {
        $subscriptionId = az account show --query id -o tsv
        $portalUrl = "https://portal.azure.com/#@/resource/subscriptions/$subscriptionId/resourceGroups/$ResourceGroupName/providers/Microsoft.EventHub/namespaces/$EventHubNamespace/eventhubs/$EventHubName"
        
        try {
            Start-Process $portalUrl
            Write-Host ""
            Write-Host "✅ Opening Azure Portal..." -ForegroundColor Green
            Write-Host ""
        }
        catch {
            Write-Host ""
            Write-Host "⚠️  Could not open browser automatically" -ForegroundColor Yellow
            Write-Host "   URL: $portalUrl" -ForegroundColor Gray
            Write-Host ""
        }
    }
}

# Verification instructions
Write-Host ""
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host "Verification Steps" -ForegroundColor Cyan
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host ""

if ($sentViaAzCli) {
    Write-Host "Wait 60-90 seconds for ADX to ingest the data" -ForegroundColor Yellow
    Write-Host ""
}

Write-Host "Then verify in ADX Web UI:" -ForegroundColor White
Write-Host "  https://dataexplorer.azure.com/clusters/$ClusterName.$Location" -ForegroundColor Gray
Write-Host ""

Write-Host "Run these queries:" -ForegroundColor Cyan
Write-Host ""

Write-Host "// Check raw event received" -ForegroundColor DarkGray
Write-Host "RawEvents" -ForegroundColor White
Write-Host "| where ingestion_time() > ago(5m)" -ForegroundColor White
Write-Host "| count" -ForegroundColor White
Write-Host ""

Write-Host "// Check parsed flight event" -ForegroundColor DarkGray
Write-Host "FlightEvents" -ForegroundColor White
Write-Host "| where FlightID == '$flightId'" -ForegroundColor White
Write-Host "| project Timestamp, FlightID, CarrierCode, FlightNumber, OriginAirport, DestinationAirport" -ForegroundColor White
Write-Host ""

Write-Host "Expected Results:" -ForegroundColor Yellow
Write-Host "  ✅ RawEvents count: 1 (or more)" -ForegroundColor Green
Write-Host "  ✅ FlightEvents: 1 row with flight $flightId" -ForegroundColor Green
Write-Host "  ✅ Route: JFK → LAX, Carrier: AA, Flight: 100" -ForegroundColor Green
Write-Host ""

Write-Host "If no data appears:" -ForegroundColor Yellow
Write-Host "  1. Wait another 60 seconds" -ForegroundColor White
Write-Host "  2. Check: .show ingestion failures" -ForegroundColor White
Write-Host "  3. Verify data connection: .\scripts\05-verify-deployment.ps1" -ForegroundColor White
Write-Host "  4. Check Event Hub has messages: Azure Portal > Event Hub > Metrics" -ForegroundColor White
Write-Host ""

exit 0