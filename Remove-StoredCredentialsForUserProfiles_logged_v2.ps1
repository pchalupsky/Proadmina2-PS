<#
.SYNOPSIS
    Odstraní uložené kredenciály (Windows Credential Manager) v uživatelských profilech na stanici.

.DESCRIPTION
    Skript běží pod systémovým účtem (NT AUTHORITY\SYSTEM). Pokud neběží jako SYSTEM, vytvoří dočasný Scheduled Task a sám se spustí jako SYSTEM.
    Pro každý profil v C:\Users provede:
      - zálohu složek obsahujících kredenciály do %TEMP%\UserCredsBackup_YYYYMMDD_HHMMSS
      - volitelně odstraní původní soubory (při použití -Execute)

.PARAMETER Execute
    Pokud je zadáno, skript provede zálohu a odstraní nalezené soubory. Výchozí režim je "dry-run" (pouze loguje).

.PARAMETER IncludeDefaultProfiles
    Pokud je zadáno, zahrne i profily jako Default či Public (obvykle vypnuto).

.PARAMETER TargetUsers
    Pokud je zadáno, zpracují se pouze vybraní uživatelé (např. -TargetUsers 'user1','user2'). Pokud není zadáno, zpracují se všichni (kromě výchozích profilů).

.EXAMPLES
    # Dry-run pro všechny uživatele
    powershell -NoProfile -ExecutionPolicy Bypass -File 'Remove-StoredCredentialsForUserProfiles_logged_v2.ps1'

    # Smazání pro konkrétního uživatele (skript běží jako SYSTEM)
    powershell -NoProfile -ExecutionPolicy Bypass -File 'Remove-StoredCredentialsForUserProfiles_logged_v2.ps1' -TargetUsers 'A228643' -Execute

    # Smazání pro více uživatelů
    powershell -NoProfile -ExecutionPolicy Bypass -File 'Remove-StoredCredentialsForUserProfiles_logged_v2.ps1' -TargetUsers 'A228643','Administrator','U028643' -Execute

.NOTES
    - Spusťte PowerShell jako správce. Pro vytvoření a spuštění tasku jako SYSTEM je potřeba administrátorská práva.
    - Nejprve spusťte bez -Execute (dry-run) a zkontrolujte log a CSV.
#>

param(
    [switch]$Execute,
    [switch]$IncludeDefaultProfiles,
    [string[]]$TargetUsers
)

# Logging
$timestamp = (Get-Date).ToString('yyyyMMdd_HHmmss')
# Použijeme C:\Windows\Temp místo $env:TEMP (aby logy byly na jednom místě, i když skript běží pod různými účty)
$logDir = 'C:\Windows\Temp\RemoveUserCredsLogs'
New-Item -Path $logDir -ItemType Directory -Force | Out-Null
$logFile = Join-Path $logDir "RemoveUserCreds_$timestamp.log"
$csvPath = Join-Path $logDir "RemoveUserCreds_$timestamp.csv"
$script:CsvRecords = @()

function Write-Log {
    param([string]$Message)
    $ts = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    $line = "$ts - $Message"
    Add-Content -Path $logFile -Value $line
}

Write-Log "Spouštím skript. Execute=$Execute; IncludeDefaultProfiles=$IncludeDefaultProfiles; TargetUsers=$($TargetUsers -join ',')"

function Test-IsSystem {
    $id = [System.Security.Principal.WindowsIdentity]::GetCurrent()
    return $id.IsSystem
}

function Test-IsAdmin {
    $p = New-Object System.Security.Principal.WindowsPrincipal([System.Security.Principal.WindowsIdentity]::GetCurrent())
    return $p.IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Register-AndRunTaskAsSystem {
    param(
        [string]$ScriptPath,
        [string]$TaskName = 'RemoveUserCreds_Temp',
        [switch]$ExecuteSwitch,
        [string[]]$TargetUsersList
    )
    if (-not (Test-IsAdmin)) {
        Write-Error "Pro vytvoření scheduled task s RU SYSTEM jsou potřeba administrátorská práva."
        return $false
    }

    $runTime = (Get-Date).AddSeconds(2)

    # Sestavit argumenty - BEZ SINGLE QUOTES kolem cesty (PowerShell by měl interpretovat správně)
    $args = "-NoProfile -ExecutionPolicy Bypass -File `"$ScriptPath`""
    if ($ExecuteSwitch) { $args += " -Execute" }
    if ($TargetUsersList -and $TargetUsersList.Count -gt 0) {
        $usersQuoted = ($TargetUsersList | ForEach-Object { "'$_'" }) -join ','
        $args += " -TargetUsers $usersQuoted"
    }

    # Pokud je dostupný modul ScheduledTasks, použijeme cmdlety (robustnější)
    # POZNÁMKA: V některých případech cmdlety nefungují správně, proto se vždy používá fallback na schtasks
    $schedCmd = Get-Command -Name Register-ScheduledTask -ErrorAction SilentlyContinue
    if ($schedCmd) {
        try {
            # Absolutní cesta k powershell.exe
            $psExe = 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe'
            if (-not (Test-Path $psExe)) { $psExe = 'powershell.exe' }
            
            $action = New-ScheduledTaskAction -Execute $psExe -Argument $args
            # Použijeme -AtStartup trigger, který se spustí hned když ho spustíme Start-ScheduledTask
            $trigger = New-ScheduledTaskTrigger -AtStartup
            $principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -RunLevel Highest
            Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Principal $principal -Force | Out-Null
            Write-Log "Scheduled task '$TaskName' zaregistrován s -AtStartup triggerem."
            Start-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
            Write-Log "Scheduled task '$TaskName' spuštěn."
            return $true
        } catch {
            Write-Log "ERROR: Register-ScheduledTask failed: $($_)"
            # Pokračujeme do fallbacku níže
        }
    }

    # Fallback: zkopírujeme skript lokálně (aby /TR nebylo příliš dlouhé nebo obsahovalo UNC)
    try {
        $scriptName = Split-Path -Path $ScriptPath -Leaf
        $localPath = Join-Path $env:windir "Temp\$scriptName"
        # Pokud je skript již v Temp, nebudeme ho kopírovat
        if ((Resolve-Path $ScriptPath).Path -ne (Resolve-Path $localPath -ErrorAction SilentlyContinue).Path) {
            Copy-Item -Path $ScriptPath -Destination $localPath -Force -ErrorAction Stop
            Write-Log "Skript zkopírován lokálně: $localPath"
        } else {
            Write-Log "Skript je již v Temp: $localPath"
        }
    } catch {
        Write-Log "ERROR: Nelze zkopírovat skript lokálně: $($_)"
        return $false
    }

    $runTimeStr = $runTime.ToString('HH:mm')
    $args = "-NoProfile -ExecutionPolicy Bypass -File `"$localPath`""
    if ($ExecuteSwitch) { $args += " -Execute" }
    if ($TargetUsersList -and $TargetUsersList.Count -gt 0) {
        $usersQuoted = ($TargetUsersList | ForEach-Object { "'$_'" }) -join ','
        $args += " -TargetUsers $usersQuoted"
    }
    # Absolutní cesta k PowerShell s uvozovkami
    $psExe = 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe'
    if (-not (Test-Path $psExe)) { $psExe = 'powershell.exe' }
    $tr = "`"$psExe`" $args"
    Write-Log "Vytvářím dočasný scheduled task '$TaskName' (spuštění v $runTimeStr) a spouštím ho jako SYSTEM (fallback přes schtasks). TR: $tr"

    $createArgs = @('/Create','/SC','ONCE','/TN',$TaskName,'/TR',$tr,'/ST',$runTimeStr,'/RL','HIGHEST','/RU','SYSTEM','/F')
    $proc = Start-Process -FilePath (Join-Path $env:windir 'System32\schtasks.exe') -ArgumentList $createArgs -NoNewWindow -Wait -PassThru -ErrorAction SilentlyContinue
    if ($proc -and $proc.ExitCode -ne 0) {
        Write-Log "ERROR: schtasks create vrací non-zero exit code: $($proc.ExitCode). CreateArgs: $($createArgs -join ' ')"
        return $false
    }

    Start-Sleep -Seconds 1
    $runProc = Start-Process -FilePath (Join-Path $env:windir 'System32\schtasks.exe') -ArgumentList @('/Run','/TN',$TaskName) -NoNewWindow -Wait -PassThru -ErrorAction SilentlyContinue
    if ($runProc -and $runProc.ExitCode -ne 0) {
        Write-Log "ERROR: schtasks run vrací non-zero exit code: $($runProc.ExitCode)"
        return $false
    }

    Write-Log "Scheduled task vytvořen (fallback) a spuštěn."
    return $true
}

function Remove-TempTask {
    param([string]$TaskName = 'RemoveUserCreds_Temp')
    try {
        Invoke-Expression "schtasks /Delete /TN `"$TaskName`" /F" | Out-Null
        Write-Log "Dočasný scheduled task '$TaskName' smazán."
    } catch {
        Write-Log "WARNING: Nepodařilo se smazat scheduled task ${TaskName}: $($_)"
    }
}

function Get-UserProfilesToProcess {
    param(
        [switch]$IncludeDefault,
        [string[]]$TargetUsers
    )
    $excluded = @('Default','Default User','All Users','Public','defaultuser0')
    $profiles = @()
    $baseKey = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList'
    foreach ($k in Get-ChildItem -Path $baseKey -ErrorAction SilentlyContinue) {
        $p = (Get-ItemProperty -Path $k.PSPath -Name ProfileImagePath -ErrorAction SilentlyContinue).ProfileImagePath
        if (-not $p) { continue }
        $p = $p -replace '"',''
        if ($p -notlike 'C:\Users\*') { continue }
        $name = Split-Path -Path $p -Leaf
        if ($excluded -contains $name -and -not $IncludeDefault) { continue }
        if ($TargetUsers -and $TargetUsers.Count -gt 0) {
            # Normalize case-insensitive comparison
            $t = $TargetUsers | ForEach-Object { $_.ToLower() }
            if (-not ($t -contains $name.ToLower())) { continue }
        }
        if (-not (Test-Path $p)) { continue }
        $profiles += [PSCustomObject]@{ UserName = $name; ProfilePath = $p; SID = $k.PSChildName }
    }
    return $profiles
}

function Backup-AndRemove-UserCredentials {
    param(
        [string]$ProfilePath,
        [string]$UserName,
        [string]$BackupRoot
    )

    $items = @{
        'RoamingCredentials' = Join-Path $ProfilePath 'AppData\\Roaming\\Microsoft\\Credentials'
        'RoamingVault'        = Join-Path $ProfilePath 'AppData\\Roaming\\Microsoft\\Vault'
        'LocalCredentials'    = Join-Path $ProfilePath 'AppData\\Local\\Microsoft\\Credentials'
    }

    foreach ($key in $items.Keys) {
        $path = $items[$key]
        $found=$false; $backedUp=$false; $removed=$false; $err=''
            if (Test-Path $path) {
            $found = $true
            $dest = Join-Path $BackupRoot "$($UserName)_$key"
            Write-Log "Profil ${UserName}: nalezen $key -> $path; záloha do $dest"
            try { Copy-Item -Path $path -Destination $dest -Recurse -Force -ErrorAction Stop; $backedUp=$true; Write-Log "Záloha OK" } catch { $err = "Chyba zálohy: $($_)"; Write-Log $err }
            if ($Execute) {
                try { Get-ChildItem -Path $path -Force -Recurse -ErrorAction SilentlyContinue | ForEach-Object { Remove-Item -LiteralPath $_.FullName -Force -Recurse -ErrorAction Stop } ; $removed=$true; Write-Log "Smazání dokončeno" } catch { $err = "Chyba mazání: $($_)"; Write-Log $err }
            } else {
                Write-Log "(dry-run) připraveno smazat: $path"
            }
        } else {
            Write-Log "Nenalezeno: $path"
        }
        $rec = [PSCustomObject]@{
            TimeStamp = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
            UserName = $UserName
            ProfilePath = $ProfilePath
            ItemKey = $key
            Path = $path
            Found = $found
            BackedUp = $backedUp
            Removed = $removed
            BackupPath = (if ($backedUp) { $dest } else { '' })
            Error = $err
        }
        $script:CsvRecords += $rec
    }
}

# Main
if (-not (Test-IsSystem)) {
    Write-Log "Skript neběží jako SYSTEM. Naplánuji spuštění jako SYSTEM."
    # Zjistíme cestu ke skriptu - nejprve pokusíme $PSCommandPath, pak fallback na $PSScriptRoot či $MyInvocation
    $my = $PSCommandPath
    if (-not $my -or -not (Test-Path $my)) {
        $my = if ($PSScriptRoot) { Join-Path $PSScriptRoot (Split-Path -Leaf $PSCommandPath) } else { $MyInvocation.MyCommand.Definition }
    }
    if (-not $my -or -not (Test-Path $my)) { Write-Log "Nelze určit cestu ke skriptu (PSCommandPath='$PSCommandPath', PSScriptRoot='$PSScriptRoot', Definition='$($MyInvocation.MyCommand.Definition)')."; exit 1 }
    Write-Log "Cesta ke skriptu: $my"
    $ok = Register-AndRunTaskAsSystem -ScriptPath $my -TaskName 'RemoveUserCreds_Temp' -ExecuteSwitch:$Execute -TargetUsersList $TargetUsers
    if ($ok) { Write-Log 'Skript naplánován.'; exit 0 } else { Write-Log 'Nepodařilo se naplánovat.'; exit 1 }
}

Write-Log "Běžíme jako SYSTEM - zpracovávám profily..."
$profiles = Get-UserProfilesToProcess -IncludeDefault:$IncludeDefaultProfiles -TargetUsers $TargetUsers
if (-not $profiles -or $profiles.Count -eq 0) { Write-Log 'Nenalezeny žádné profily.'; exit 0 }

$timestamp = (Get-Date).ToString('yyyyMMdd_HHmmss')
$backupRoot = Join-Path $env:TEMP "UserCredsBackup_$timestamp"
New-Item -Path $backupRoot -ItemType Directory -Force | Out-Null
Write-Log "Zálohy budou uloženy do: $backupRoot"

foreach ($p in $profiles) {
    Write-Log "--- Profil: $($p.UserName) ---"
    Backup-AndRemove-UserCredentials -ProfilePath $p.ProfilePath -UserName $p.UserName -BackupRoot $backupRoot
}

if ($script:CsvRecords -and $script:CsvRecords.Count -gt 0) {
    try { $script:CsvRecords | Export-Csv -Path $csvPath -NoTypeInformation -Force; Write-Log "CSV uložen: $csvPath" } catch { Write-Log "ERROR: Nepodařilo se uložit CSV: $($_)" }
} else { Write-Log "CSV prázdný." }

Write-Log "Hotovo. Zálohy: $backupRoot; Log: $logFile; CSV: $csvPath"
Remove-TempTask -TaskName 'RemoveUserCreds_Temp'
Write-Output "Hotovo. Zálohy: $backupRoot; Log: $logFile; CSV: $csvPath"