# Troubleshooting Guide

**Azure Data Explorer - Aviation Events Demo**  
**Author:** CC-Fleming  
**Last Updated:** 2025-11-12 12:37:03 UTC

---

## Table of Contents

1. [Deployment Issues](#deployment-issues)
2. [Data Ingestion Problems](#data-ingestion-problems)
3. [Query Errors](#query-errors)
4. [Performance Issues](#performance-issues)
5. [Permission Errors](#permission-errors)
6. [Azure CLI Issues](#azure-cli-issues)
7. [Common Error Messages](#common-error-messages)

---

## Deployment Issues

### Issue: ADX Cluster Creation Fails

**Symptoms:**
```
❌ Failed to create ADX cluster
```

**Common Causes & Solutions:**

#### 1. Region Quota Exceeded

**Check:**
```powershell
az kusto cluster list --query "[].{Name:name, Location:location, SKU:sku.name}" -o table
```

**Solution:**
Try a different region:
```powershell
.\scripts\02-deploy-infrastructure.ps1 -Location westus2
```

Supported regions for Dev tier:
- `eastus`
- `westus2`
- `centralus`
- `northeurope`
- `westeurope`
- `southeastasia`

#### 2. Cluster Name Already Exists

ADX cluster names must be globally unique.

**Solution:**
The deployment script generates random names automatically. If you see this error, just run the script again - it will generate a new random name.

#### 3. Subscription Not Registered

**Check:**
```powershell
az provider show --namespace Microsoft.Kusto --query registrationState
```

**Solution:**
```powershell
az provider register --namespace Microsoft.Kusto --wait
az provider register --namespace Microsoft.EventHub --wait
```

Wait 2-3 minutes, then retry deployment.

#### 4. Insufficient Permissions

**Check:**
```powershell
az role assignment list --assignee CC-Fleming@microsoft.com --all --query "[?roleDefinitionName=='Contributor' || roleDefinitionName=='Owner']"
```

**Solution:**
You need **Contributor** or **Owner** role on the subscription. Contact your Azure administrator.

---

### Issue: Database Creation Fails

**Symptoms:**
```
❌ Failed to create database
```

**Solution:**

1. **Verify cluster is running:**
   ```powershell
   az kusto cluster show --resource-group rg-adx-eventhub-demo --name <cluster-name> --query state
   ```
   Should return: `"Running"`

2. **Check cluster provisioning:**
   ```powershell
   az kusto cluster show --resource-group rg-adx-eventhub-demo --name <cluster-name> --query provisioningState
   ```
   Should return: `"Succeeded"`

3. **Wait and retry:**
   Sometimes the cluster needs a few more minutes. Wait 5 minutes and retry.

---

### Issue: Event Hub Creation Fails

**Symptoms:**
```
❌ Failed to create Event Hub namespace
```

**Common Causes:**

1. **Namespace name conflict** - Namespace names must be globally unique
2. **Region unavailable** - Event Hub not available in selected region
3. **Quota exceeded** - Too many Event Hub namespaces in subscription

**Solution:**

Check existing namespaces:
```powershell
az eventhubs namespace list --query "[].{Name:name, Location:location}" -o table
```

Delete old ones if needed:
```powershell
az eventhubs namespace delete --resource-group <rg-name> --name <namespace-name>
```

---

## Data Ingestion Problems

### Issue: No Data Appearing in RawEvents

**Symptoms:**
- Event sent via Portal but `RawEvents | count` returns 0
- Data connection shows "Succeeded" but no data flows

**Diagnostic Steps:**

#### 1. Check Data Connection Status

In ADX Web UI:
```kql
.show database dataconnections
| project DataConnectionName, State, TableName, MappingRuleName
```

Expected:
- **State:** `Running`
- **TableName:** `RawEvents`
- **MappingRuleName:** `RawEventsMapping`

#### 2. Check Ingestion Failures

```kql
.show ingestion failures
| where FailedOn > ago(1h)
| where Table == "RawEvents"
| project FailedOn, IngestionSourcePath, Details, ErrorCode
| order by FailedOn desc
```

**Common Failures:**

| Error | Cause | Solution |
|-------|-------|----------|
| `Stream_WrongNumberOfFields` | Mapping mismatch | Verify mapping: `.show table RawEvents ingestion json mappings` |
| `Stream_ClosingQuoteMissing` | Invalid JSON | Validate JSON format |
| `Forbidden` | Permission missing | Grant "Azure Event Hubs Data Receiver" role |
| `Stream_NoDataToIngest` | Empty message | Check Event Hub has messages |

#### 3. Verify Event Hub Has Messages

In PowerShell:
```powershell
# Get Event Hub details
$config = Get-Content ".\deployment-config.json" | ConvertFrom-Json

az eventhubs eventhub show `
    --resource-group $config.ResourceGroupName `
    --namespace-name $config.EventHubNamespace `
    --name $config.EventHubName `
    --query "{Name:name, Status:status, Partitions:partitionCount}"
```

#### 4. Check Permissions

```kql
.show cluster principal roles
| where PrincipalDisplayName contains "adxdemo"
```

In PowerShell:
```powershell
$config = Get-Content ".\deployment-config.json" | ConvertFrom-Json

# Get cluster identity
$cluster = az kusto cluster show --resource-group $config.ResourceGroupName --name $config.ClusterName --output json | ConvertFrom-Json
$identity = $cluster.identity.principalId

# Get Event Hub ID
$eh = az eventhubs eventhub show --resource-group $config.ResourceGroupName --namespace-name $config.EventHubNamespace --name $config.EventHubName --output json | ConvertFrom-Json

# Check role assignments
az role assignment list --assignee $identity --scope $eh.id --query "[].roleDefinitionName"
```

Should return: `["Azure Event Hubs Data Receiver"]`

**Fix missing permission:**
```powershell
az role assignment create `
    --role "Azure Event Hubs Data Receiver" `
    --assignee $identity `
    --scope $eh.id
```

Wait 2-3 minutes for permission to propagate.

#### 5. Restart Data Connection

In ADX Web UI:
```kql
.alter-merge database aviation-events-db policy ingestionbatching @'{"MaximumBatchingTimeSpan":"00:00:10"}'
```

Or recreate data connection:
```powershell
.\scripts\04-create-data-connection.ps1
```

---

### Issue: Data in RawEvents but Not in FlightEvents

**Symptoms:**
- `RawEvents | count` returns 1+
- `FlightEvents | count` returns 0

**Cause:** Update policy not working

**Diagnostic Steps:**

#### 1. Check Update Policy Exists

```kql
.show table FlightEvents policy update
```

Should return a policy with `IsEnabled: true`

#### 2. Check Update Policy Query

```kql
.show table FlightEvents policy update
| project Policy
```

Verify the query filters correctly:
- `EventData.topic == "load-command-topic"`
- `EventData.message.tloItem.tlot == "Flight"`

#### 3. Test Update Policy Manually

```kql
RawEvents
| take 1
| where EventData.topic == "load-command-topic" and EventData.message.tloItem.tlot == "Flight"
| project
    Timestamp = todatetime(EventData.timestamp),
    Topic = tostring(EventData.topic),
    FlightID = tostring(EventData.message.tloItem.tloid),
    CarrierCode = tostring(EventData.message.tloItem.tlo.carrierCode)
```

If this returns no rows, your event structure doesn't match the expected format.

#### 4. Check Event Structure

```kql
RawEvents
| take 1
| project EventData
```

Verify JSON structure matches:
```json
{
  "topic": "load-command-topic",
  "message": {
    "tloItem": {
      "tlot": "Flight",
      "tlo": { ... }
    }
  }
}
```

#### 5. Recreate Update Policy

```powershell
.\scripts\03-deploy-schema.ps1
```

This will recreate all update policies.

---

### Issue: Ingestion Lag / Slow Ingestion

**Symptoms:**
- Events take 5+ minutes to appear
- Large backlog in Event Hub

**Check Ingestion Stats:**

```kql
.show commands
| where StartedOn > ago(1h)
| where CommandType == "DataIngestPull"
| project StartedOn, State, Duration, RootActivityId
| order by StartedOn desc
```

**Solutions:**

#### 1. Enable Streaming Ingestion (if not already)

```kql
.alter database aviation-events-db policy streamingingestion enable
```

#### 2. Reduce Batching Time

```kql
.alter-merge table RawEvents policy ingestionbatching @'{"MaximumBatchingTimeSpan":"00:00:10"}'
```

#### 3. Check Cluster Load

```kql
.show capacity
| project Resource, Total, Consumed, Remaining
```

If `Remaining` is low, consider scaling up.

---

## Query Errors

### Issue: "Semantic error: 'EventData' does not have property 'topic'"

**Cause:** Querying wrong table or event structure mismatch

**Solution:**

Check the event structure:
```kql
RawEvents
| take 1
| project EventData
| evaluate bag_unpack(EventData)
```

Adjust your query based on actual structure.

---

### Issue: "The request is invalid and cannot be executed"

**Cause:** Syntax error in KQL query

**Solution:**

Common mistakes:
- Missing pipe operator `|`
- Incorrect function name (e.g., `tostring()` not `toString()`)
- Using quotes incorrectly (use double quotes for strings)

Example fix:
```kql
// ❌ Wrong
FlightEvents | where CarrierCode = 'AA'

// ✅ Correct
FlightEvents | where CarrierCode == "AA"
```

---

### Issue: Update Policy Query Fails

**Symptoms:**
```kql
.show ingestion failures
```
Shows errors like:
- `Query_SyntaxError`
- `Query_SemanticError`

**Solution:**

1. **Check update policy query:**
   ```kql
   .show table FlightEvents policy update
   ```

2. **Test query manually:**
   Copy the `Query` field and run it directly on `RawEvents`

3. **Common issues:**
   - Missing `todatetime()`, `tostring()`, etc.
   - Accessing non-existent fields
   - Type conversion errors

4. **Recreate policy:**
   ```powershell
   .\scripts\03-deploy-schema.ps1
   ```

---

## Performance Issues

### Issue: Slow Queries

**Diagnostic:**

```kql
// Check table sizes
.show tables details
| project TableName, TotalExtentCount, TotalRowCount, TotalSize
| order by TotalSize desc
```

**Solutions:**

#### 1. Use Time Filters

```kql
// ❌ Slow
FlightEvents | where CarrierCode == "AA"

// ✅ Fast
FlightEvents
| where Timestamp > ago(1d)
| where CarrierCode == "AA"
```

#### 2. Use Summarize Instead of Count

```kql
// ❌ Slow
FlightEvents | where CarrierCode == "AA" | count

// ✅ Fast
FlightEvents
| where Timestamp > ago(1d)
| summarize count() by CarrierCode
| where CarrierCode == "AA"
```

#### 3. Create Materialized Views

For frequently-run queries:
```kql
.create materialized-view FlightsByCarrier on table FlightEvents
{
    FlightEvents
    | summarize count() by CarrierCode, bin(Timestamp, 1h)
}
```

---

## Permission Errors

### Issue: "Forbidden" or "Unauthorized" Errors

**Symptoms:**
- Cannot query tables
- Cannot run management commands
- Scripts fail with 403 errors

**Solutions:**

#### 1. Grant ADX Permissions

In ADX Web UI:
```kql
.add database aviation-events-db users ('aaduser=CC-Fleming@microsoft.com')
```

Or for admins:
```kql
.add database aviation-events-db admins ('aaduser=CC-Fleming@microsoft.com')
```

#### 2. Re-authenticate Azure CLI

```powershell
az logout
az login
az account set --subscription "<your-subscription>"
```

#### 3. Check Token Expiration

Tokens expire after 1 hour. Re-run the script to get a fresh token.

---

## Azure CLI Issues

### Issue: "az command not found"

**Solution:**

Install Azure CLI:
- Windows: https://aka.ms/installazurecliwindows
- Verify: `az --version`

### Issue: "No module named 'rpds.rpds'"

**Cause:** Azure CLI Python dependency issue

**Solution:**

**Option 1:** Update Azure CLI
```powershell
az upgrade
```

**Option 2:** Reinstall Azure CLI
Download latest from: https://aka.ms/installazurecliwindows

**Option 3:** Use PowerShell/Portal instead
- Send events via Azure Portal Event Hub Explorer
- Use PowerShell Az modules instead of Azure CLI

### Issue: PowerShell Execution Policy Error

**Symptoms:**
```
cannot be loaded. The file is not digitally signed
```

**Solution:**

```powershell
Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope CurrentUser
```

Or for current session only:
```powershell
Set-ExecutionPolicy -ExecutionPolicy Bypass -Scope Process
```

---

## Common Error Messages

### "The name 'RawEvents' does not refer to any known table"

**Cause:** Table not created or wrong database selected

**Solution:**

1. Verify database connection in ADX Web UI (check dropdown at top)
2. Check tables exist:
   ```kql
   .show tables
   ```
3. Recreate schema:
   ```powershell
   .\scripts\03-deploy-schema.ps1
   ```

---

### "Stream format is not supported"

**Cause:** Wrong data format in data connection

**Solution:**

Check data connection format:
```kql
.show database dataconnections
| project DataConnectionName, DataFormat
```

Should be: `JSON`

If wrong, recreate:
```powershell
.\scripts\04-create-data-connection.ps1
```

---

### "Principal 'xxx' is not authorized to access this resource"

**Cause:** Missing Event Hub permissions

**Solution:**

```powershell
$config = Get-Content ".\deployment-config.json" | ConvertFrom-Json

# Get cluster identity
$cluster = az kusto cluster show --resource-group $config.ResourceGroupName --name $config.ClusterName --output json | ConvertFrom-Json
$identity = $cluster.identity.principalId

# Get Event Hub resource ID
$eh = az eventhubs eventhub show --resource-group $config.ResourceGroupName --namespace-name $config.EventHubNamespace --name $config.EventHubName --output json | ConvertFrom-Json

# Grant permission
az role assignment create `
    --role "Azure Event Hubs Data Receiver" `
    --assignee $identity `
    --scope $eh.id
```

Wait 2-3 minutes for propagation.

---

### "Cluster is not in Running state"

**Cause:** Cluster still provisioning or stopped

**Check status:**
```powershell
az kusto cluster show --resource-group rg-adx-eventhub-demo --name <cluster-name> --query "{State:state, Provisioning:provisioningState}"
```

**Solution:**

If `Stopped`: Start the cluster
```powershell
az kusto cluster start --resource-group rg-adx-eventhub-demo --name <cluster-name>
```

If `Creating` or `Updating`: Wait for completion (can take 10-15 minutes)

---

## Diagnostic Commands Reference

### Check Full Deployment Health

```powershell
# Run verification script
.\scripts\05-verify-deployment.ps1
```

### ADX Diagnostics (in Web UI)

```kql
// Show all tables
.show tables

// Show data connections
.show database dataconnections

// Show ingestion failures (last hour)
.show ingestion failures
| where FailedOn > ago(1h)

// Show recent commands
.show commands
| where StartedOn > ago(1h)
| project StartedOn, CommandType, State, Duration

// Show table row counts
.show tables
| project TableName
| join (
    union RawEvents, FlightEvents, CommandResults, PairingEvents, DataProblems
    | summarize Count=count() by TableName=table_name()
) on TableName
| project TableName, Count
```

### Azure CLI Diagnostics

```powershell
# Load config
$config = Get-Content ".\deployment-config.json" | ConvertFrom-Json

# Check resource group
az group show --name $config.ResourceGroupName

# Check ADX cluster
az kusto cluster show --resource-group $config.ResourceGroupName --name $config.ClusterName --query "{Name:name, State:state, Location:location}"

# Check Event Hub
az eventhubs eventhub show --resource-group $config.ResourceGroupName --namespace-name $config.EventHubNamespace --name $config.EventHubName --query "{Name:name, Status:status, Partitions:partitionCount}"

# Check data connection
az kusto data-connection show --resource-group $config.ResourceGroupName --cluster-name $config.ClusterName --database-name $config.DatabaseName --data-connection-name aviation-events-dc --query "{Name:name, State:provisioningState, Table:tableName}"
```

---

## Getting Help

### In-Product Help

**ADX Web UI:**
- Press `F1` for query help
- Click `?` in top-right for documentation
- Use IntelliSense (Ctrl+Space) in query editor

**Azure Portal:**
- Click `Help + support` in left menu
- Search for your specific error message

### External Resources

- **ADX Documentation:** https://docs.microsoft.com/azure/data-explorer/
- **KQL Reference:** https://docs.microsoft.com/azure/data-explorer/kusto/query/
- **Event Hubs Documentation:** https://docs.microsoft.com/azure/event-hubs/
- **Azure CLI Reference:** https://docs.microsoft.com/cli/azure/

### Contact Support

**Microsoft Support:**
1. Go to Azure Portal
2. Click `Help + support`
3. Click `Create a support request`
4. Select service: `Azure Data Explorer`

**Include in support request:**
- Cluster name and region
- Error messages (full text)
- Steps to reproduce
- Output from `.\scripts\05-verify-deployment.ps1`

---

## Clean Start / Redeploy

If all else fails, start fresh:

```powershell
# 1. Complete cleanup
.\scripts\01-cleanup.ps1
# Type: DELETE
# Type: rg-adx-eventhub-demo

# 2. Wait for deletion
az group exists --name rg-adx-eventhub-demo
# Should return: false

# 3. Redeploy everything
.\deploy-all.ps1
```

Total time: ~20-25 minutes

---

**Last Updated:** 2025-11-12 12:37:03 UTC  
**Author:** CC-Fleming  
**Version:** 1.0