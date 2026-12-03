<#
.SYNOPSIS
    Retrieves and optionally removes Exchange Online inbox rules.

.DESCRIPTION
    Searches an Active Directory forest for a specified user, resolves
    their User Principal Name (UPN), and retrieves their Exchange Online
    inbox rules, including hidden rules.

    Supports detailed rule inspection and interactive rule removal.

.REQUIREMENTS
    ActiveDirectory PowerShell module
    ExchangeOnlineManagement PowerShell module
    PowerShell remoting access to domain controllers
    Appropriate Active Directory and Exchange Online permissions

.NOTES
    Modify the administrative domain and domain controller naming
    filter to match your environment.
#>

# Import required modules
Import-Module ActiveDirectory
Import-Module ExchangeOnlineManagement

# Configure administrative account
$adminDomain = "example.com"
$admin = "$($env:USERNAME)@$adminDomain"

# Request target username
$userName = Read-Host -Prompt "Input the username"

# Discover designated domain controllers across the forest
$domains = (Get-ADForest).Domains
$Controllers = @()

foreach ($domain in $domains) {

    $Controller = Get-ADComputer -Filter 'OperatingSystem -like "*Server*" -and Name -like "*DC01*"' -Server $domain
    $Controllers += $Controller.DNSHostName

}

# Retrieve user information
$user = Invoke-Command -ComputerName $Controllers -ArgumentList $userName -ScriptBlock {
    Get-ADUser -Identity $Using:userName
} -ErrorAction SilentlyContinue

# Resolve and validate a unique UPN
$userAddr = $user.UserPrincipalName | Select-Object -Unique

if (@($userAddr).Count -ne 1 -or -not $userAddr) {
    Write-Host "Unable to resolve a unique UPN for $userName." -ForegroundColor Red
    return
}

$userAddr = [string]$userAddr

Clear-Host

# Connect to Exchange Online
Write-Host "Getting rules for $userName." -ForegroundColor Green
Connect-ExchangeOnline -UserPrincipalName $admin

# Display inbox rules, including hidden rules
Get-InboxRule -Mailbox $userAddr -IncludeHidden |
    Select-Object Priority, Name, RuleIdentity, Description |
    Format-List

Start-Sleep -Seconds 5

# Request a rule for detailed inspection
$choice = Read-Host "Input the RuleIdentity that you want to see specifics for (or enter N for none)"

if ($choice -eq "N") {
    break
}
else {

    # Display detailed rule information
    Get-InboxRule -Mailbox $userAddr -IncludeHidden -Identity $choice |
        Format-List

    # Offer optional rule removal
    $delOption = Read-Host "Does this rule need deletion? (Y or N)"

    if ($delOption -eq "Y") {
        Get-InboxRule -Mailbox $userAddr -IncludeHidden -Identity $choice |
            Remove-InboxRule -Confirm
    }
}
