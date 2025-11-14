# 1. Set execution policy
Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope CurrentUser

# 2. Login to Azure
az login

# 3. Deploy everything
.\deploy-all.ps1

# 4. Send test event
.\test\send-test-event.ps1

# 5. Verify
.\scripts\05-verify-deployment.ps1