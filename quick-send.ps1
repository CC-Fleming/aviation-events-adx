<#
.SYNOPSIS
    Quick test event generator with clipboard copy
.DESCRIPTION
    Generates a flight event, copies to clipboard, and opens Portal
.NOTES
    Author: CC-Fleming
    Date: 2025-11-12 16:55:38
    Version: 1.0
#>

$ErrorActionPreference = "Stop"

# Load configuration
if (-not (Test-Path ".\deployment-config.json")) {
    Write-Host "❌ deployment-config.json not found" -ForegroundColor Red
    exit 1
}

$config = Get-Content ".\deployment-config.json" | ConvertFrom-Json
$EventHubNamespace = $config.EventHubNamespace
$EventHubName = if ($config.EventHubName) { $config.EventHubName } else { "aviation-events" }
$ResourceGroupName = $config.ResourceGroupName
$ClusterName = $config.ClusterName
$Location = $config.Location

# Generate event
$timestamp = (Get-Date).ToUniversalTime().ToString("yyyyMMddHHmmss")
$flightId = "FL-TEST-$timestamp"
$commandId = [guid]::NewGuid().ToString()
$diagnosticId = [guid]::NewGuid().ToString()
$traceId = [guid]::NewGuid().ToString('N')
$spanId = [guid]::NewGuid().ToString('N').Substring(0, 16)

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

# Copy to clipboard
try {
    $eventJson | Set-Clipboard
    Write-Host "✅ Event copied to clipboard!" -ForegroundColor Green
} catch {
    Write-Host "⚠️  Could not copy to clipboard" -ForegroundColor Yellow
}

Write-Host ""
Write-Host "Flight ID: $flightId" -ForegroundColor Cyan
Write-Host "Route: JFK → LAX (AA100)" -ForegroundColor White
Write-Host ""

# Open Portal
$subscriptionId = az account show --query id -o tsv 2>$null
if ($subscriptionId) {
    $portalUrl = "https://portal.azure.com/#@/resource/subscriptions/$subscriptionId/resourceGroups/$ResourceGroupName/providers/Microsoft.EventHub/namespaces/$EventHubNamespace/eventhubs/$EventHubName"
    
    Write-Host "Opening Azure Portal Event Hub..." -ForegroundColor Yellow
    Start-Process $portalUrl
    Write-Host ""
    Write-Host "Instructions:" -ForegroundColor Cyan
    Write-Host "  1. Click 'Generate Data' or 'Event Hub Explorer'" -ForegroundColor White
    Write-Host "  2. Paste the JSON (Ctrl+V)" -ForegroundColor White
    Write-Host "  3. Click 'Send'" -ForegroundColor White
    Write-Host "  4. Wait 60-90 seconds" -ForegroundColor White
    Write-Host ""
    Write-Host "Verify in ADX:" -ForegroundColor Cyan
    Write-Host "  https://dataexplorer.azure.com/clusters/$ClusterName.$Location" -ForegroundColor Gray
    Write-Host ""
    Write-Host "  FlightEvents | where FlightID == '$flightId'" -ForegroundColor White
    Write-Host ""
} else {
    Write-Host "Portal URL:" -ForegroundColor Yellow
    Write-Host "  https://portal.azure.com" -ForegroundColor Gray
    Write-Host "  → Event Hubs → $EventHubNamespace → $EventHubName" -ForegroundColor Gray
    Write-Host ""
}

# Save verification query to clipboard option
Write-Host "Copy verification query to clipboard? (Y/N)" -ForegroundColor Yellow
$copyQuery = Read-Host

if ($copyQuery -eq 'Y' -or $copyQuery -eq 'y') {
    $verifyQuery = "FlightEvents | where FlightID == '$flightId' | project Timestamp, FlightID, CarrierCode, FlightNumber, OriginAirport, DestinationAirport, FlightState"
    try {
        $verifyQuery | Set-Clipboard
        Write-Host ""
        Write-Host "✅ Verification query copied!" -ForegroundColor Green
        Write-Host "   Paste into ADX Web UI after sending event" -ForegroundColor Gray
        Write-Host ""
    } catch {
        Write-Host ""
        Write-Host "Query: $verifyQuery" -ForegroundColor Gray
        Write-Host ""
    }
}

exit 0