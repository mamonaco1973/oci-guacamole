<powershell>
# ==============================================================================
# windows.ps1: join the Windows host to the mini-AD (cloudbase-init, once)
# ------------------------------------------------------------------------------
# Domain join, RDP rights for mcloud-users, a local fallback admin, then one
# reboot. NLA stays on: Guacamole's Windows connection uses it.
# Log: C:\ProgramData\userdata.log
# ==============================================================================
$ErrorActionPreference = 'Stop'
$ProgressPreference    = 'SilentlyContinue'
Start-Transcript -Path 'C:\ProgramData\userdata.log' -Append -Force

try {
    Write-Output "windows user-data start $(Get-Date -Format o)"

    Set-ItemProperty -Path 'HKLM:\System\CurrentControlSet\Control\Terminal Server\WinStations\RDP-Tcp' `
        -Name 'UserAuthentication' -Value 1

    # Break-glass local admin, in case the domain join fails.
    $localPassword = '${windows_local_admin_password}' | ConvertTo-SecureString -AsPlainText -Force
    New-LocalUser -Name 'windows_local_admin' -Password $localPassword -PasswordNeverExpires -ErrorAction SilentlyContinue
    Add-LocalGroupMember -Group 'Administrators' -Member 'windows_local_admin' -ErrorAction SilentlyContinue

    # OCI subnets here are IPv4-only.
    Get-NetAdapterBinding -ComponentID ms_tcpip6 | Disable-NetAdapterBinding

    # Windows Update competes for bandwidth and CPU during setup.
    Stop-Service wuauserv -Force -ErrorAction SilentlyContinue
    Set-Service wuauserv -StartupType Disabled

    Install-WindowsFeature -Name GPMC,RSAT-AD-PowerShell,RSAT-AD-AdminCenter,RSAT-ADDS-Tools,RSAT-DNS-Server

    # OCI's DHCP search suffix is the VCN's own domain; AD names need ours.
    # The registry SearchList outranks DHCP and survives the join reboot.
    Set-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters' `
        -Name 'SearchList' -Value '${domain_fqdn}'

    # --------------------------------------------------------------------------
    # Join. The DC can still be settling when this host boots, so retry.
    # --------------------------------------------------------------------------
    $password = '${admin_password}' | ConvertTo-SecureString -AsPlainText -Force
    $cred = New-Object System.Management.Automation.PSCredential('${netbios}\Admin', $password)
    for ($i = 1; $i -le 20; $i++) {
        try {
            Add-Computer -DomainName '${domain_fqdn}' -Credential $cred -Force -ErrorAction Stop
            Write-Output "Joined the domain on attempt $i"
            break
        } catch {
            Write-Output "Join attempt $i failed: $($_.Exception.Message)"
            if ($i -eq 20) { throw }
            Start-Sleep -Seconds 30
        }
    }

    # --------------------------------------------------------------------------
    # RDP rights for every mcloud-users member
    # --------------------------------------------------------------------------
    for ($i = 1; $i -le 10; $i++) {
        try {
            Add-LocalGroupMember -Group 'Remote Desktop Users' -Member '${netbios}\mcloud-users' -ErrorAction Stop
            Write-Output 'Added mcloud-users to Remote Desktop Users'
            break
        } catch {
            Write-Output "Attempt $i failed: $($_.Exception.Message)"
            Start-Sleep -Seconds 30
        }
    }

    Write-Output 'Rebooting to finish the domain join'
    shutdown /r /t 5 /c "Reboot to finish the domain join" /f /d p:4:1
}
finally {
    Write-Output "windows user-data end $(Get-Date -Format o)"
    Stop-Transcript | Out-Null
}
</powershell>
