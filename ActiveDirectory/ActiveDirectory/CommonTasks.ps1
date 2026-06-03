<#
.SYNOPSIS
    Interactive helper for common Active Directory account support tasks.

.DESCRIPTION
    Provides quick menu-driven actions for common AD support work:
    - Check a user's last password set date
    - Trigger AD replication and Azure AD Connect delta sync
    - Review recent account lockout events
    - Find a user's manager

.NOTES
    Sanitized for public/employer-facing portfolio use.
    Replace example server names with environment-specific values before use.
#>

Import-Module ActiveDirectory

# Common infrastructure targets - replace with environment-specific systems
$PrimaryDomainController = "DC01.corp.example.com"
$BranchDomainController  = "BRANCH-DC01.branch.example.com"
$AzureAdConnectServer    = "AADCONNECT01.corp.example.com"

# Get the desired task
Write-Host "`nDo you want to find a user and their last password reset date" -NoNewline
Write-Host " (1), " -ForegroundColor Green -NoNewline
Write-Host "are you trying to sync AD and Azure AD" -NoNewline
Write-Host " (2), " -ForegroundColor Yellow -NoNewline
Write-Host "are you trying to find a cause of their account lockouts" -NoNewline
Write-Host " (3)" -ForegroundColor Cyan
Write-Host "or are you trying to find their manager" -NoNewline
Write-Host " (4)" -ForegroundColor Red

$choice = Read-Host -Prompt "?"

# If choice is sync
If ($choice -eq "2") {
    Invoke-Command -ComputerName $PrimaryDomainController -ScriptBlock {
        repadmin /syncall /AdePq
    }

    Invoke-Command -ComputerName $AzureAdConnectServer -ScriptBlock {
        Start-ADSyncSyncCycle -Policy Delta
    }
}
Else {
    # If choice is working with a user account
    $Username = Read-Host -Prompt "Please enter the username you're working on"

    If ($choice -eq "1") {
        # Get last time user's password was changed
        # Query multiple domains/DCs and suppress "not found" errors so any valid result still displays.
        Invoke-Command -ComputerName $PrimaryDomainController -ArgumentList $Username -ScriptBlock {
            Get-ADUser $using:Username -Properties PasswordLastSet, Description |
                Select-Object Name, PasswordLastSet, Description, DistinguishedName
        } -ErrorAction SilentlyContinue

        Invoke-Command -ComputerName $BranchDomainController -ArgumentList $Username -ScriptBlock {
            Get-ADUser $using:Username -Properties PasswordLastSet, Description |
                Select-Object Name, PasswordLastSet, Description, DistinguishedName
        } -ErrorAction SilentlyContinue
    }
ElseIf ($choice -eq "3") {
  # Trace lockouts for the user

  # Discover the PDC Emulator role holder, which receives account lockout events
  $PdcEmulator = Invoke-Command -ComputerName $PrimaryDomainController -ScriptBlock {
      Get-ADDomainController -Discover -Service PrimaryDC
  }

  # Collect lockout events for user from last 24 hours
  Get-WinEvent -ComputerName $PdcEmulator `
      -LogName Security `
      -FilterXPath "*[System[EventID=4740 and TimeCreated[timediff(@SystemTime) <= 86400]] and EventData[Data[@Name='TargetUserName']='$Username']]" |
      Select-Object TimeCreated,
          @{Name = 'User Name'; Expression = {$_.Properties[0].Value}},
          @{Name = 'Source Host'; Expression = {$_.Properties[1].Value}} -ErrorAction SilentlyContinue
  }
  ElseIf ($choice -eq "4") {
    # Find the user's manager in AD
    # Query multiple domains/DCs and suppress "not found" errors so any valid result still displays.
    $Supervisor = "None Found"

    Invoke-Command -ComputerName $PrimaryDomainController -ArgumentList $Username, $Supervisor -ScriptBlock {
        $manager = $using:Supervisor
        $temp = Get-ADUser $using:Username -Properties Manager
        $supervisor = Get-ADUser $temp.Manager
        $supervisor = $supervisor.Name

        If ($supervisor -eq $null) {
            $supervisor = $manager
        }

        If ($temp -ne $null) {
            $supervisor
        }
    } -ErrorAction SilentlyContinue

    Invoke-Command -ComputerName $BranchDomainController -ArgumentList $Username, $Supervisor -ScriptBlock {
        $manager = $using:Supervisor
        $temp = Get-ADUser $using:Username -Properties Manager
        $supervisor = Get-ADUser $temp.Manager
        $supervisor = $supervisor.Name

        If ($supervisor -eq $null) {
            $supervisor = $manager
        }

        If ($temp -ne $null) {
            $supervisor
        }
    } -ErrorAction SilentlyContinue
  }
  Else {
      # If an invalid choice was made
      Write-Host "Invalid selection" -ForegroundColor Red
  }
}
