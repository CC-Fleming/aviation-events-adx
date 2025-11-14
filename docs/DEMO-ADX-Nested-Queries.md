# Azure Data Explorer Demo Queries: Nested Aviation Events

**Author:** CC-Fleming  
**Date:** 2025-11-13

---

## Table of Contents

1. [Overview](#overview)
2. [Setup: Sending Demo Events](#setup-sending-demo-events)
3. [Demo Queries](#demo-queries)
   - [1. Show Nesting Depth Visually](#1-show-nesting-depth-visually)
   - [2. Extract Level 4: Certification Regions](#2-extract-level-4-certification-regions)
   - [3. Extract Level 5: Flight Crew Names](#3-extract-level-5-flight-crew-names)
   - [4. Extract Level 4: Hotel Coordinates](#4-extract-level-4-hotel-coordinates)
   - [5. Extract Level 4: Emergency Contact Address](#5-extract-level-4-emergency-contact-address)
   - [6. Show All Extracted Nested Data](#6-show-all-extracted-nested-data)
   - [7. Show CrewFlightAssignments (Automated Flattening)](#7-show-crewflightassignments-automated-flattening)
   - [8. Show Summary of CrewFlightAssignments](#8-show-summary-of-crewflightassignments)
   - [9. Show Only Unique Flights with Certifications](#9-show-only-unique-flights-with-certifications)
4. [Notes](#notes)

---

## Overview

This file contains demo queries for Azure Data Explorer, showing how to extract deeply nested information from aviation event JSON—especially from Pairing events—using powerful Kusto Query Language (KQL) operators like `mv-expand`, `project`, and update policies.

The example event (`PAIR-DEMO-001`) demonstrates up to five levels of nested data extraction and flattening into the `CrewFlightAssignments` table.

---

## Setup: Sending Demo Events

**Step 1:**  
Send the demo event (minified JSON) to Event Hub, then wait at least 90 seconds for ingestion.

**Step 2:**  
Run the following queries in ADX Web UI:

---

## Demo Queries

### 1. Show Nesting Depth Visually

```kql
RawEvents
| where EventData.message.tloItem.tloid == "PAIR-DEMO-001"
| project 
    Level1_PairingName = tostring(EventData.message.tloItem.tlo.name),
    Level2_CrewMember = tostring(EventData.message.tloItem.tlo.Assignments.Assignment[0].crewMemberName),
    Level3_FirstCert = tostring(EventData.message.tloItem.tlo.Assignments.Assignment[0].qualifications.certifications[0].type),
    Level4_CertRegion = tostring(EventData.message.tloItem.tlo.Assignments.Assignment[0].qualifications.certifications[0].issuer.region),
    Level5_FirstOfficer = tostring(EventData.message.tloItem.tlo.Assignments.Assignment[0].DutyPeriods.DutyPeriod[0].Flights.Flight[0].crew.cockpit[1].name)
```

---

### 2. Extract Level 4: Certification Regions

```kql
RawEvents
| where EventData.message.tloItem.tloid == "PAIR-DEMO-001"
| mv-expand Assignment = EventData.message.tloItem.tlo.Assignments.Assignment
| mv-expand Cert = Assignment.qualifications.certifications
| project 
    CrewMember = tostring(Assignment.crewMemberName),
    CertType = tostring(Cert.type),
    IssuerRegion = tostring(Cert.issuer.region)
```

---

### 3. Extract Level 5: Flight Crew Names

```kql
RawEvents
| where EventData.message.tloItem.tloid == "PAIR-DEMO-001"
| mv-expand Assignment = EventData.message.tloItem.tlo.Assignments.Assignment
| mv-expand DutyPeriod = Assignment.DutyPeriods.DutyPeriod
| mv-expand Flight = DutyPeriod.Flights.Flight
| project 
    FlightNumber = tostring(Flight.flightNumber),
    Route = strcat(tostring(Flight.departureAirport), " → ", tostring(Flight.arrivalAirport)),
    Captain = tostring(Flight.crew.cockpit[0].name),
    FirstOfficer = tostring(Flight.crew.cockpit[1].name),
    LeadFA = tostring(Flight.crew.cabin[0].name),
    LeadFALanguages = Flight.crew.cabin[0].languages
| order by FlightNumber
```

---

### 4. Extract Level 4: Hotel Coordinates

```kql
RawEvents
| where EventData.message.tloItem.tloid == "PAIR-DEMO-001"
| mv-expand Assignment = EventData.message.tloItem.tlo.Assignments.Assignment
| mv-expand DutyPeriod = Assignment.DutyPeriods.DutyPeriod
| project 
    HotelName = tostring(DutyPeriod.hotelInfo.name),
    City = tostring(DutyPeriod.hotelInfo.address.city),
    Latitude = toreal(DutyPeriod.hotelInfo.address.coordinates.latitude),
    Longitude = toreal(DutyPeriod.hotelInfo.address.coordinates.longitude)
```

---

### 5. Extract Level 4: Emergency Contact Address

```kql
RawEvents
| where EventData.message.tloItem.tloid == "PAIR-DEMO-001"
| mv-expand Assignment = EventData.message.tloItem.tlo.Assignments.Assignment
| project 
    CrewMember = tostring(Assignment.crewMemberName),
    EmergencyContact = tostring(Assignment.contactInfo.emergency.name),
    EmergencyCity = tostring(Assignment.contactInfo.emergency.address.city),
    EmergencyState = tostring(Assignment.contactInfo.emergency.address.state)
```

---

### 6. Show All Extracted Nested Data

```kql
RawEvents
| where EventData.message.tloItem.tloid == "PAIR-DEMO-001"
| mv-expand Assignment = EventData.message.tloItem.tlo.Assignments.Assignment
| mv-expand DutyPeriod = Assignment.DutyPeriods.DutyPeriod
| mv-expand Flight = DutyPeriod.Flights.Flight
| mv-expand Cert = Assignment.qualifications.certifications
| project 
    // Basic info
    PairingID = tostring(EventData.message.tloItem.tloid),
    PairingName = tostring(EventData.message.tloItem.tlo.name),
    CrewMember = tostring(Assignment.crewMemberName),
    FlightNumber = tostring(Flight.flightNumber),
    // Level 4: Certification
    CertType = tostring(Cert.type),
    CertRegion = tostring(Cert.issuer.region),
    // Level 4: Emergency
    EmergencyCity = tostring(Assignment.contactInfo.emergency.address.city),
    // Level 4: Hotel
    HotelLat = toreal(DutyPeriod.hotelInfo.address.coordinates.latitude),
    // Level 5: Crew
    FirstOfficer = tostring(Flight.crew.cockpit[1].name),
    LeadFALanguages = Flight.crew.cabin[0].languages
| order by FlightNumber, CertType
```

---

### 7. Show CrewFlightAssignments (Automated Flattening)

```kql
CrewFlightAssignments
| where PairingID == "PAIR-DEMO-001"
| project 
    CrewMemberName,
    FlightNumber,
    Route = strcat(DepartureAirport, " → ", ArrivalAirport),
    AircraftType,
    CertificationType,
    CertificationRegion,
    EmergencyContactCity,
    EmergencyContactState,
    HotelCity,
    HotelLatitude,
    HotelLongitude,
    TransportationType,
    FirstOfficerName,
    LeadFAName,
    LeadFALanguages,
    ScheduledDeparture,
    BlockTime
| order by FlightNumber asc, CertificationType asc
```

---

### 8. Show Summary of CrewFlightAssignments

```kql
CrewFlightAssignments
| where PairingID == "PAIR-DEMO-001"
| summarize 
    TotalRows = count(),
    FlightCount = dcount(FlightNumber),
    CertificationCount = dcount(CertificationType),
    UniqueCrewMembers = dcount(CrewMemberName)
| extend ExpectedRows = FlightCount * CertificationCount
```

---

### 9. Show Only Unique Flights with Certifications

```kql
CrewFlightAssignments
| where PairingID == "PAIR-DEMO-001"
| summarize 
    Certifications = make_set(CertificationType),
    CertRegions = make_set(CertificationRegion),
    LeadFALanguages = take_any(LeadFALanguages)
    by 
    CrewMemberName,
    FlightNumber,
    Route = strcat(DepartureAirport, " → ", ArrivalAirport),
    FirstOfficerName,
    LeadFAName,
    HotelCity,
    HotelLatitude,
    HotelLongitude
| order by FlightNumber asc
```

---

## Notes

- These queries illustrate the extraction of deeply nested data (up to 5 levels), joining, and flattening using ADX/KQL best practices.
- Send the event for `PAIR-DEMO-001` via Event Hub using Azure Portal, wait for ADX ingestion, then run these queries for your demo.
- `CrewFlightAssignments` table is populated automatically via update policy referencing a KQL function.
- All field names and values are customizable for your aviation use case.

---