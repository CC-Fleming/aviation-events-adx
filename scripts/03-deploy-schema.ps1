<#
.SYNOPSIS
    Deploy ADX database schema
.DESCRIPTION
    Creates tables, mappings, and update policies for Aviation Events demo
.NOTES
    Author: CC-Fleming
    Date: 2025-11-12 16:43:41
    Version: 2.0
#>

$ErrorActionPreference = "Stop"

Write-Host ""
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host "Deploy ADX Schema" -ForegroundColor Cyan
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "Date (UTC): 2025-11-12 16:43:41" -ForegroundColor Gray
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
$ClusterName = $config.ClusterName
$DatabaseName = $config.DatabaseName
$Location = $config.Location

Write-Host "Target Environment:" -ForegroundColor Yellow
Write-Host "  Cluster:  $ClusterName" -ForegroundColor White
Write-Host "  Database: $DatabaseName" -ForegroundColor White
Write-Host "  Location: $Location" -ForegroundColor White
Write-Host ""

# Get access token
Write-Host "Authenticating to ADX..." -ForegroundColor Yellow
$token = az account get-access-token `
    --resource "https://$ClusterName.$Location.kusto.windows.net" `
    --query accessToken -o tsv

if (-not $token) {
    Write-Host "  ❌ Authentication failed" -ForegroundColor Red
    Write-Host ""
    Write-Host "Try:" -ForegroundColor Yellow
    Write-Host "  az login" -ForegroundColor White
    Write-Host "  az account set --subscription <subscription-id>" -ForegroundColor White
    Write-Host ""
    exit 1
}

Write-Host "  ✅ Authenticated" -ForegroundColor Green
Write-Host ""

$headers = @{
    'Authorization' = "Bearer $token"
    'Content-Type'  = 'application/json; charset=utf-8'
}
$mgmtUrl = "https://$ClusterName.$Location.kusto.windows.net/v1/rest/mgmt"

# Function to execute KQL command
function Invoke-KustoCommand {
    param(
        [string]$Command,
        [string]$Description,
        [switch]$ContinueOnError
    )
    
    Write-Host "  $Description..." -ForegroundColor Gray
    
    $bodyObject = @{
        db = $DatabaseName
        csl = $Command
    }
    $body = $bodyObject | ConvertTo-Json -Depth 10
    
    try {
        $invokeParams = @{
            Uri = $mgmtUrl
            Method = 'Post'
            Headers = $headers
            Body = $body
            ContentType = 'application/json; charset=utf-8'
        }
        
        $null = Invoke-RestMethod @invokeParams
        
        Write-Host "    ✅ Success" -ForegroundColor Green
        return $true
    }
    catch {
        $errorMessage = $_.Exception.Message
        
        if ($_.Exception.Response) {
            try {
                $reader = New-Object System.IO.StreamReader($_.Exception.Response.GetResponseStream())
                $responseBody = $reader.ReadToEnd()
                $reader.Close()
                
                try {
                    $errorObj = $responseBody | ConvertFrom-Json
                    if ($errorObj.error -and $errorObj.error.message) {
                        $errorMessage = $errorObj.error.message
                    }
                }
                catch {
                    # Response wasn't JSON, use as-is
                }
            }
            catch { 
                # Couldn't read response body
            }
        }
        
        if ($ContinueOnError) {
            Write-Host "    ⚠️  Warning: $errorMessage" -ForegroundColor Yellow
            return $false
        } else {
            Write-Host "    ❌ Failed" -ForegroundColor Red
            Write-Host "    Error: $errorMessage" -ForegroundColor DarkGray
            return $false
        }
    }
}

$schemaStart = Get-Date
$successCount = 0
$totalSteps = 11

# Step 1: Create RawEvents table
Write-Host "[1/$totalSteps] Creating RawEvents table..." -ForegroundColor Yellow

$createRawEvents = '.create-merge table RawEvents (EventData: dynamic)'

if (Invoke-KustoCommand $createRawEvents "Creating table with dynamic column" -ContinueOnError) {
    $successCount++
}

# Step 2: Create RawEvents mapping
Write-Host ""
Write-Host "[2/$totalSteps] Creating RawEventsMapping..." -ForegroundColor Yellow

$createRawEventsMapping = '.create-or-alter table RawEvents ingestion json mapping ''RawEventsMapping'' ''[{"column":"EventData","path":"$","datatype":"dynamic"}]'''

if (Invoke-KustoCommand $createRawEventsMapping "Creating JSON ingestion mapping" -ContinueOnError) {
    $successCount++
}

# Step 3: Create FlightEvents table
Write-Host ""
Write-Host "[3/$totalSteps] Creating FlightEvents table..." -ForegroundColor Yellow

$createFlightEvents = @'
.create-merge table FlightEvents (
    Timestamp: datetime,
    Topic: string,
    Partition: int,
    Command: string,
    CommandId: string,
    FlightID: string,
    CarrierCode: string,
    FlightNumber: string,
    OperationDate: datetime,
    OriginAirport: string,
    DestinationAirport: string,
    DepartureTimeScheduled: datetime,
    ArrivalTimeScheduled: datetime,
    AircraftID: string,
    SubfleetID: string,
    FlightState: string,
    FlightClass: string,
    ServiceType: string,
    IsCanceled: bool,
    ArrivalTerminal: string,
    DiagnosticId: string,
    SequenceNumber: long,
    EnqueuedTime: datetime
)
'@

if (Invoke-KustoCommand $createFlightEvents "Creating typed table with 23 columns" -ContinueOnError) {
    $successCount++
}

# Step 4: Create CommandResults table
Write-Host ""
Write-Host "[4/$totalSteps] Creating CommandResults table..." -ForegroundColor Yellow

$createCommandResults = @'
.create-merge table CommandResults (
    Timestamp: datetime,
    Topic: string,
    Partition: int,
    Command: string,
    CommandId: string,
    CommandTopic: string,
    ExtractedAt: datetime,
    EnqueuedAt: datetime,
    ProcessedAt: datetime,
    Level: string,
    Code: int,
    Message: string,
    ProcessingTimeMs: int,
    RetryCount: int,
    DiagnosticId: string,
    AgentId: string,
    SequenceNumber: long,
    EnqueuedTime: datetime
)
'@

if (Invoke-KustoCommand $createCommandResults "Creating typed table with 18 columns" -ContinueOnError) {
    $successCount++
}

# Step 5: Create PairingEvents table
Write-Host ""
Write-Host "[5/$totalSteps] Creating PairingEvents table..." -ForegroundColor Yellow

$createPairingEvents = @'
.create-merge table PairingEvents (
    Timestamp: datetime,
    Topic: string,
    Partition: int,
    Command: string,
    CommandId: string,
    PairingID: string,
    PairingName: string,
    PositionType: string,
    StartDate: datetime,
    BaseID: string,
    OriginAirport: string,
    DestinationAirport: string,
    AssignmentsCount: int,
    Assignments: dynamic,
    DiagnosticId: string,
    SequenceNumber: long,
    EnqueuedTime: datetime
)
'@

if (Invoke-KustoCommand $createPairingEvents "Creating typed table with 17 columns" -ContinueOnError) {
    $successCount++
}

# Step 6: Create DataProblems table
Write-Host ""
Write-Host "[6/$totalSteps] Creating DataProblems table..." -ForegroundColor Yellow

$createDataProblems = @'
.create-merge table DataProblems (
    Timestamp: datetime,
    Topic: string,
    Partition: int,
    UpdateType: string,
    Description: string,
    ProblemTimestamp: datetime,
    FoundInType: string,
    FoundInInstance: string,
    FoundByType: string,
    FoundByInstance: string,
    CausedByType: string,
    CausedByInstance: string,
    IsFixed: bool,
    DiagnosticId: string,
    SequenceNumber: long,
    EnqueuedTime: datetime
)
'@

if (Invoke-KustoCommand $createDataProblems "Creating typed table with 16 columns" -ContinueOnError) {
    $successCount++
}

# Step 6.5: Create CrewFlightAssignments table
Write-Host ""
Write-Host "[6.5/10] Creating CrewFlightAssignments table..." -ForegroundColor Yellow

$createCrewFlightAssignments = @'
.create-merge table CrewFlightAssignments (
    Timestamp: datetime,
    PairingID: string,
    AssignmentId: string,
    CrewMemberId: string,
    CrewMemberName: string,
    EmployeeNumber: string,
    Position: string,
    BaseCode: string,
    CertificationType: string,
    CertificationNumber: string,
    CertificationExpiry: datetime,
    CertificationIssuer: string,
    CertificationCountry: string,
    CertificationRegion: string,
    EmergencyContactName: string,
    EmergencyContactPhone: string,
    EmergencyContactCity: string,
    EmergencyContactState: string,
    DutyPeriodId: string,
    FlightId: string,
    FlightNumber: string,
    DepartureAirport: string,
    ArrivalAirport: string,
    ScheduledDeparture: datetime,
    ScheduledArrival: datetime,
    AircraftId: string,
    AircraftType: string,
    BlockTime: real,
    CockpitCrewCount: int,
    CabinCrewCount: int,
    FirstOfficerName: string,
    LeadFAName: string,
    LeadFALanguages: dynamic,
    HotelName: string,
    HotelConfirmation: string,
    HotelCity: string,
    HotelLatitude: real,
    HotelLongitude: real,
    TransportationType: string,
    DiagnosticId: string,
    SequenceNumber: long,
    EnqueuedTime: datetime
)
'@

if (Invoke-KustoCommand $createCrewFlightAssignments "Creating typed table with 42 columns" -ContinueOnError) {
    $successCount++
}

# Step 7: Create FlightEvents update policy
Write-Host ""
Write-Host "[7/$totalSteps] Creating FlightEvents update policy..." -ForegroundColor Yellow

$flightPolicy = @'
.alter table FlightEvents policy update @'[{"IsEnabled":true,"Source":"RawEvents","Query":"RawEvents | where EventData.topic == \"load-command-topic\" and EventData.message.tloItem.tlot == \"Flight\" | project Timestamp = todatetime(EventData.timestamp), Topic = tostring(EventData.topic), Partition = toint(EventData.partition), Command = tostring(EventData.message.command), CommandId = tostring(EventData.message.commandId), FlightID = tostring(EventData.message.tloItem.tloid), CarrierCode = tostring(EventData.message.tloItem.tlo.carrierCode), FlightNumber = tostring(EventData.message.tloItem.tlo.flightNumber), OperationDate = todatetime(EventData.message.tloItem.tlo.operationDate), OriginAirport = tostring(EventData.message.tloItem.tlo.origAirportID), DestinationAirport = tostring(EventData.message.tloItem.tlo.destAirportID), DepartureTimeScheduled = todatetime(EventData.message.tloItem.tlo.dptDateTimeSch), ArrivalTimeScheduled = todatetime(EventData.message.tloItem.tlo.arrDateTimeSch), AircraftID = tostring(EventData.message.tloItem.tlo.aircraftID), SubfleetID = tostring(EventData.message.tloItem.tlo.subfleetID), FlightState = tostring(EventData.message.tloItem.tlo.flightState), FlightClass = tostring(EventData.message.tloItem.tlo.flightClass), ServiceType = tostring(EventData.message.tloItem.tlo.serviceType), IsCanceled = tobool(EventData.message.tloItem.tlo.isCanceled), ArrivalTerminal = tostring(EventData.message.tloItem.tlo.arrTerminal), DiagnosticId = tostring(EventData.headers.usr[\"Diagnostic-Id\"]), SequenceNumber = tolong(EventData.headers.sys[\"x-opt-sequence-number\"]), EnqueuedTime = todatetime(EventData.headers.sys[\"x-opt-enqueued-time\"])","IsTransactional":false,"PropagateIngestionProperties":false}]'
'@

if (Invoke-KustoCommand $flightPolicy "Creating update policy for flight events") {
    $successCount++
}

# Step 8: Create CommandResults update policy
Write-Host ""
Write-Host "[8/$totalSteps] Creating CommandResults update policy..." -ForegroundColor Yellow

$commandPolicy = @'
.alter table CommandResults policy update @'[{"IsEnabled":true,"Source":"RawEvents","Query":"RawEvents | where EventData.topic == \"command-result-topic\" | project Timestamp = todatetime(EventData.timestamp), Topic = tostring(EventData.topic), Partition = toint(EventData.partition), Command = tostring(EventData.message.command), CommandId = tostring(EventData.message.commandId), CommandTopic = tostring(EventData.message.commandTopic), ExtractedAt = todatetime(EventData.message.extractedAt), EnqueuedAt = todatetime(EventData.message.enqueuedAt), ProcessedAt = todatetime(EventData.message.processedAt), Level = tostring(EventData.message.level), Code = toint(EventData.message.code), Message = tostring(EventData.message.message), ProcessingTimeMs = toint(EventData.message.details.processingTimeMs), RetryCount = toint(EventData.message.details.retryCount), DiagnosticId = tostring(EventData.headers.usr[\"Diagnostic-Id\"]), AgentId = tostring(EventData.headers.usr[\"x-opt-agent-id\"]), SequenceNumber = tolong(EventData.headers.sys[\"x-opt-sequence-number\"]), EnqueuedTime = todatetime(EventData.headers.sys[\"x-opt-enqueued-time\"])","IsTransactional":false,"PropagateIngestionProperties":false}]'
'@

if (Invoke-KustoCommand $commandPolicy "Creating update policy for command results") {
    $successCount++
}

# Step 9: Create PairingEvents update policy
Write-Host ""
Write-Host "[9/$totalSteps] Creating PairingEvents update policy..." -ForegroundColor Yellow

# Simplified version - avoid complex array handling for now
$pairingPolicy = @'
.alter table PairingEvents policy update @'[{"IsEnabled":true,"Source":"RawEvents","Query":"RawEvents | where EventData.topic == \"load-command-topic\" and EventData.message.tloItem.tlot == \"Pairing\" | project Timestamp = todatetime(EventData.timestamp), Topic = tostring(EventData.topic), Partition = toint(EventData.partition), Command = tostring(EventData.message.command), CommandId = tostring(EventData.message.commandId), PairingID = tostring(EventData.message.tloItem.tloid), PairingName = tostring(EventData.message.tloItem.tlo.name), PositionType = tostring(EventData.message.tloItem.tlo.positionType), StartDate = todatetime(EventData.message.tloItem.tlo.startDate), BaseID = tostring(EventData.message.tloItem.tlo.baseID), OriginAirport = tostring(EventData.message.tloItem.tlo.origAirportID), DestinationAirport = tostring(EventData.message.tloItem.tlo.destAirportID), AssignmentsCount = toint(0), Assignments = todynamic(\"{}\"), DiagnosticId = tostring(EventData.headers.usr[\"Diagnostic-Id\"]), SequenceNumber = tolong(EventData.headers.sys[\"x-opt-sequence-number\"]), EnqueuedTime = todatetime(EventData.headers.sys[\"x-opt-enqueued-time\"])","IsTransactional":false,"PropagateIngestionProperties":false}]'
'@

if (Invoke-KustoCommand $pairingPolicy "Creating update policy for pairing events") {
    $successCount++
}

# Step 10: Create DataProblems update policy
Write-Host ""
Write-Host "[10/$totalSteps] Creating DataProblems update policy..." -ForegroundColor Yellow

$problemPolicy = @'
.alter table DataProblems policy update @'[{"IsEnabled":true,"Source":"RawEvents","Query":"RawEvents | where EventData.topic == \"data-problem-topic\" | project Timestamp = todatetime(EventData.timestamp), Topic = tostring(EventData.topic), Partition = toint(EventData.partition), UpdateType = tostring(EventData.message.updateType), Description = tostring(EventData.message.template.description), ProblemTimestamp = todatetime(EventData.message.template.timestamp), FoundInType = tostring(EventData.message.template.foundInType), FoundInInstance = tostring(EventData.message.template.foundInInstance), FoundByType = tostring(EventData.message.template.foundByType), FoundByInstance = tostring(EventData.message.template.foundByInstance), CausedByType = tostring(EventData.message.template.causedByType), CausedByInstance = tostring(EventData.message.template.causedByInstance), IsFixed = tobool(EventData.message.template.isFixed), DiagnosticId = tostring(EventData.headers.usr[\"Diagnostic-Id\"]), SequenceNumber = tolong(EventData.headers.sys[\"x-opt-sequence-number\"]), EnqueuedTime = todatetime(EventData.headers.sys[\"x-opt-enqueued-time\"])","IsTransactional":false,"PropagateIngestionProperties":false}]'
'@

if (Invoke-KustoCommand $problemPolicy "Creating update policy for data problems") {
    $successCount++
}

# Step 10.5: Create ExtractCrewFlightAssignments function
Write-Host ""
Write-Host "[10.5/11] Creating ExtractCrewFlightAssignments function..." -ForegroundColor Yellow

$createFunction = @'
.create-or-alter function ExtractCrewFlightAssignments() {
    RawEvents
    | where EventData.topic == "load-command-topic" 
    | where EventData.message.tloItem.tlot == "Pairing"
    | mv-expand Assignment = EventData.message.tloItem.tlo.Assignments.Assignment
    | mv-expand DutyPeriod = Assignment.DutyPeriods.DutyPeriod
    | mv-expand Flight = DutyPeriod.Flights.Flight
    | mv-expand Certification = Assignment.qualifications.certifications
    | project 
        Timestamp = todatetime(EventData.timestamp),
        PairingID = tostring(EventData.message.tloItem.tloid),
        AssignmentId = tostring(Assignment.assignmentId),
        CrewMemberId = tostring(Assignment.crewMemberId),
        CrewMemberName = tostring(Assignment.crewMemberName),
        EmployeeNumber = tostring(Assignment.employeeNumber),
        Position = tostring(Assignment.position),
        BaseCode = tostring(Assignment.baseCode),
        CertificationType = tostring(Certification.type),
        CertificationNumber = tostring(Certification.number),
        CertificationExpiry = todatetime(Certification.expiryDate),
        CertificationIssuer = tostring(Certification.issuer.name),
        CertificationCountry = tostring(Certification.issuer.country),
        CertificationRegion = tostring(Certification.issuer.region),
        EmergencyContactName = tostring(Assignment.contactInfo.emergency.name),
        EmergencyContactPhone = tostring(Assignment.contactInfo.emergency.phone),
        EmergencyContactCity = tostring(Assignment.contactInfo.emergency.address.city),
        EmergencyContactState = tostring(Assignment.contactInfo.emergency.address.state),
        DutyPeriodId = tostring(DutyPeriod.dutyPeriodId),
        FlightId = tostring(Flight.flightId),
        FlightNumber = tostring(Flight.flightNumber),
        DepartureAirport = tostring(Flight.departureAirport),
        ArrivalAirport = tostring(Flight.arrivalAirport),
        ScheduledDeparture = todatetime(Flight.scheduledDeparture),
        ScheduledArrival = todatetime(Flight.scheduledArrival),
        AircraftId = tostring(Flight.aircraftId),
        AircraftType = tostring(Flight.aircraftType),
        BlockTime = toreal(Flight.blockTime),
        CockpitCrewCount = toint(array_length(Flight.crew.cockpit)),
        CabinCrewCount = toint(array_length(Flight.crew.cabin)),
        FirstOfficerName = tostring(Flight.crew.cockpit[1].name),
        LeadFAName = tostring(Flight.crew.cabin[0].name),
        LeadFALanguages = Flight.crew.cabin[0].languages,
        HotelName = tostring(DutyPeriod.hotelInfo.name),
        HotelConfirmation = tostring(DutyPeriod.hotelInfo.confirmationNumber),
        HotelCity = tostring(DutyPeriod.hotelInfo.address.city),
        HotelLatitude = toreal(DutyPeriod.hotelInfo.address.coordinates.latitude),
        HotelLongitude = toreal(DutyPeriod.hotelInfo.address.coordinates.longitude),
        TransportationType = tostring(DutyPeriod.hotelInfo.transportation.type),
        DiagnosticId = tostring(EventData.headers.usr['Diagnostic-Id']),
        SequenceNumber = tolong(EventData.headers.sys['x-opt-sequence-number']),
        EnqueuedTime = todatetime(EventData.headers.sys['x-opt-enqueued-time'])
}
'@

if (Invoke-KustoCommand $createFunction "Creating KQL function for nested extraction") {
    $successCount++
}

# Step 11: Create CrewFlightAssignments update policy
Write-Host ""
Write-Host "[11/11] Creating CrewFlightAssignments update policy..." -ForegroundColor Yellow

$crewPolicy = @'
.alter table CrewFlightAssignments policy update 
@'[{"IsEnabled":true,"Source":"RawEvents","Query":"ExtractCrewFlightAssignments()","IsTransactional":false,"PropagateIngestionProperties":false}]'
'@

if (Invoke-KustoCommand $crewPolicy "Creating update policy using function") {
    $successCount++
}

$schemaEnd = Get-Date
$duration = ($schemaEnd - $schemaStart).TotalSeconds

Write-Host ""
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host "Schema Deployment Summary" -ForegroundColor Cyan
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "Completed in $([math]::Round($duration, 1)) seconds" -ForegroundColor White
Write-Host "Success: $successCount / $totalSteps steps" -ForegroundColor $(if ($successCount -eq $totalSteps) { "Green" } else { "Yellow" })
Write-Host ""

if ($successCount -eq $totalSteps) {
    Write-Host "✅ All schema objects deployed successfully!" -ForegroundColor Green
    Write-Host ""
    Write-Host "Created Objects:" -ForegroundColor Cyan
    Write-Host "  Tables:" -ForegroundColor Yellow
    Write-Host "    • RawEvents (1 dynamic column)" -ForegroundColor White
    Write-Host "    • FlightEvents (23 columns)" -ForegroundColor White
    Write-Host "    • CommandResults (18 columns)" -ForegroundColor White
    Write-Host "    • PairingEvents (17 columns)" -ForegroundColor White
    Write-Host "    • DataProblems (16 columns)" -ForegroundColor White
    Write-Host "    • CrewFlightAssignments (42 columns)" -ForegroundColor White
    Write-Host ""
    Write-Host "  Functions:" -ForegroundColor Yellow
    Write-Host "    • ExtractCrewFlightAssignments()" -ForegroundColor White
    Write-Host ""
    Write-Host "  Update Policies:" -ForegroundColor Yellow
    Write-Host "    • FlightEvents → from RawEvents" -ForegroundColor White
    Write-Host "    • CommandResults → from RawEvents" -ForegroundColor White
    Write-Host "    • PairingEvents → from RawEvents" -ForegroundColor White
    Write-Host "    • DataProblems → from RawEvents" -ForegroundColor White
    Write-Host "    • CrewFlightAssignments → from RawEvents (via function)" -ForegroundColor White
    Write-Host ""
    Write-Host "Next Step:" -ForegroundColor Cyan
    Write-Host "  .\scripts\04-create-data-connection.ps1" -ForegroundColor White
    Write-Host ""
    exit 0
} else {
    Write-Host "⚠️  Some steps failed or were skipped" -ForegroundColor Yellow
    Write-Host ""
    Write-Host "This is usually OK if objects already existed." -ForegroundColor Gray
    Write-Host "Check the errors above for details." -ForegroundColor Gray
    Write-Host ""
    Write-Host "To verify schema is correct:" -ForegroundColor Cyan
    Write-Host "  Open ADX Web UI and run:" -ForegroundColor White
    Write-Host "  .show tables" -ForegroundColor Gray
    Write-Host "  .show tables policy update" -ForegroundColor Gray
    Write-Host ""
    Write-Host "Next Step:" -ForegroundColor Cyan
    Write-Host "  .\scripts\04-create-data-connection.ps1" -ForegroundColor White
    Write-Host ""
    exit 0
}