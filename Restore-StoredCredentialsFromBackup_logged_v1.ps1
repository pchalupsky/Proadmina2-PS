<#
.SYNOPSIS
    Obnoví uložené kredenciály (Windows Credential Manager) z vytvořené zálohy.

.DESCRIPTION
    Skript obnoví soubory Credential Manager z adresáře záloh (UserCredsBackup_*) zpět do originalních míst v uživatelských profilech.
    Běží jako SYSTEM, pokud není, sám se zaregistruje a spustí jako SYSTEM.
    
    Podporuje:
    - Obnovení všech profilů ze záloh
    - Obnovení konkrétních profilů
    - Dry-run režim (ověření, co by se obnovilo)

.PARAMETER BackupPath
    Absolutní cesta k zálohám (adresář UserCredsBackup_YYYYMMDD_HHMMSS).
    Pokud není zadáno, skript automaticky hledá nejnovější zálohu v C:\WINDOWS\TEMP\.

.PARAMETER TargetUsers
    Pole uživatelských jmen k obnovení (např. 'A228643','U028643').
    Pokud není zadáno, obnoví se všechny profily ze záloh.

.PARAMETER Execute
    Switch. Pokud je zadáno, provede skutečné obnovení. Bez něj běží v dry-run módu.

.EXAMPLES
    # Dry-run: prohlédnutí, co by se obnovilo
    powershell -NoProfile -ExecutionPolicy Bypass -File 'Restore-StoredCredentialsFromBackup_logged_v1.ps1' -BackupPath 'C:\WINDOWS\TEMP\UserCredsBackup_20251113_090554'

    # Obnovení všech profilů ze nejnovější zálohy
    powershell -NoProfile -ExecutionPolicy Bypass -File 'Restore-StoredCredentialsFromBackup_logged_v1.ps1' -Execute

    # Obnovení konkrétního uživatele
    powershell -NoProfile -ExecutionPolicy Bypass -File 'Restore-StoredCredentialsFromBackup_logged_v1.ps1' -TargetUsers 'A228643' -Execute

.NOTES
    - Spusťte PowerShell jako správce (Administrator).
    - Zálohy jsou umístěny v C:\WINDOWS\TEMP\UserCredsBackup_*
    - Skript automaticky najde nejnovější zálohu, pokud není cesta zadána.
#>

param(
    [string]$BackupPath,
    [switch]$Execute,
    [string[]]$TargetUsers
)

# Logging
$timestamp = (Get-Date).ToString('yyyyMMdd_HHmmss')
$logDir = 'C:\Windows\Temp\RestoreUserCredsLogs'
New-Item -Path $logDir -ItemType Directory -Force | Out-Null
$logFile = Join-Path $logDir "RestoreUserCreds_$timestamp.log"

function Write-Log {
    param([string]$Message)
    $ts = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    $line = "$ts - $Message"
    Write-Host $line
    Add-Content -Path $logFile -Value $line
}

Write-Log "Spouštím skript. Execute=$Execute; BackupPath=$BackupPath; TargetUsers=$($TargetUsers -join ',')"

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
        [string]$TaskName = 'RestoreUserCreds_Temp',
        [switch]$ExecuteSwitch,
        [string]$BackupPathArg,
        [string[]]$TargetUsersList
    )
    if (-not (Test-IsAdmin)) {
        Write-Log "ERROR: Pro vytvoření scheduled task s RU SYSTEM jsou potřeba administrátorská práva."
        return $false
    }

    # Zjistíme cestu ke skriptu
    $my = $PSCommandPath
    if (-not $my -or -not (Test-Path $my)) {
        $my = if ($PSScriptRoot) { Join-Path $PSScriptRoot (Split-Path -Leaf $PSCommandPath) } else { $MyInvocation.MyCommand.Definition }
    }
    if (-not $my -or -not (Test-Path $my)) { 
        Write-Log "ERROR: Nelze určit cestu ke skriptu."
        return $false 
    }

    Write-Log "Cesta ke skriptu: $my"

    # Sestavit argumenty - BEZ SINGLE QUOTES kolem cesty (PowerShell by měl interpretovat správně)
    $cmdArgs = "-NoProfile -ExecutionPolicy Bypass -File `"$my`""
    if ($ExecuteSwitch) { $cmdArgs += " -Execute" }
    if ($BackupPathArg) { $cmdArgs += " -BackupPath `"$BackupPathArg`"" }
    if ($TargetUsersList -and $TargetUsersList.Count -gt 0) {
        # Vytvoříme pole jako string ve formátu: -TargetUsers "user1","user2"
        # To se pak v SYSTEM session parsuje jako string array
        $usersQuoted = ($TargetUsersList | ForEach-Object { "`"$_`"" }) -join ','
        $cmdArgs += " -TargetUsers $usersQuoted"
    }

    # Použijeme ScheduledTasks cmdlety
    $schedCmd = Get-Command -Name Register-ScheduledTask -ErrorAction SilentlyContinue
    if ($schedCmd) {
        try {
            $psExe = 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe'
            if (-not (Test-Path $psExe)) { $psExe = 'powershell.exe' }
            
            $action = New-ScheduledTaskAction -Execute $psExe -Argument $cmdArgs
            $trigger = New-ScheduledTaskTrigger -AtStartup
            $principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -RunLevel Highest
            Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Principal $principal -Force | Out-Null
            Write-Log "Scheduled task '$TaskName' zaregistrován s -AtStartup triggerem."
            Start-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
            Write-Log "Scheduled task '$TaskName' spuštěn."
            return $true
        } catch {
            Write-Log "ERROR: Register-ScheduledTask failed: $($_)"
            return $false
        }
    }
    
    Write-Log "ERROR: ScheduledTasks modul není dostupný."
    return $false
}

function Remove-TempTask {
    param([string]$TaskName = 'RestoreUserCreds_Temp')
    try {
        Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue
        Write-Log "Dočasný scheduled task '$TaskName' smazán."
    } catch {
        Write-Log "WARNING: Nepodařilo se smazat scheduled task $TaskName : $($_)"
    }
}

function Find-LatestBackup {
    $backupRoot = 'C:\WINDOWS\TEMP'
    $backups = Get-ChildItem -Path $backupRoot -Filter 'UserCredsBackup_*' -Directory -ErrorAction SilentlyContinue | Sort-Object Name -Descending
    if ($backups) {
        return $backups[0].FullName
    }
    return $null
}

function Restore-UserCredentials {
    param(
        [string]$BackupRoot,
        [string[]]$TargetUsers
    )

    if (-not (Test-Path $BackupRoot)) {
        Write-Log "ERROR: Záloha adresář neexistuje: $BackupRoot"
        return $false
    }

    $backupItems = Get-ChildItem -Path $BackupRoot -Directory -ErrorAction SilentlyContinue
    if (-not $backupItems) {
        Write-Log "ERROR: Žádné zálohované položky v $BackupRoot"
        return $false
    }

    $restored = 0
    $failed = 0

    foreach ($item in $backupItems) {
        $itemName = $item.Name
        # Formát: {UserName}_{ItemType}, např. A228643_LocalCredentials
        if ($itemName -match '^(.+?)_(LocalCredentials|RoamingCredentials|RoamingVault)$') {
            $userName = $Matches[1]
            $itemType = $Matches[2]

            # Filtrujeme dle TargetUsers, pokud je zadáno
            if ($TargetUsers -and $TargetUsers.Count -gt 0) {
                # Normalizujeme: pokud je $TargetUsers jeden string s čárkami, splitneme ho
                $userList = @()
                foreach ($u in $TargetUsers) {
                    if ($u -match ',') {
                        $userList += @($u -split ',' | ForEach-Object { $_.Trim() })
                    } else {
                        $userList += $u
                    }
                }
                $t = $userList | ForEach-Object { $_.ToLower() }
                if (-not ($t -contains $userName.ToLower())) { 
                    Write-Log "Přeskakuji $itemName (není v TargetUsers)"
                    continue 
                }
            }

            # Najdeme profil
            $profilePath = "C:\Users\$userName"
            if (-not (Test-Path $profilePath)) {
                Write-Log "ERROR: Profil $userName neexistuje: $profilePath"
                $failed++
                continue
            }

            # Cílová složka
            $targetPath = $null
            switch ($itemType) {
                'LocalCredentials' { $targetPath = Join-Path $profilePath 'AppData\Local\Microsoft\Credentials' }
                'RoamingCredentials' { $targetPath = Join-Path $profilePath 'AppData\Roaming\Microsoft\Credentials' }
                'RoamingVault' { $targetPath = Join-Path $profilePath 'AppData\Roaming\Microsoft\Vault' }
            }

            Write-Log "--- Obnovení: $itemName ---"
            Write-Log "Zdrojové soubory: $($item.FullName)"
            Write-Log "Cílová složka: $targetPath"

            if ($Execute) {
                try {
                    # Smažeme cílovou složku, pokud existuje (abychom měli čisté obnovení)
                    if (Test-Path $targetPath) {
                        Remove-Item -Path $targetPath -Recurse -Force -ErrorAction Stop
                        Write-Log "Cílová složka smazána (příprava k obnovení)"
                    }

                    # Kopírujeme ze zálohy
                    Copy-Item -Path $item.FullName -Destination $targetPath -Recurse -Force -ErrorAction Stop
                    Write-Log "Obnovení OK: $itemName"
                    $restored++
                } catch {
                    Write-Log "ERROR: Obnovení selhalo: $($_)"
                    $failed++
                }
            } else {
                Write-Log "(dry-run) připraveno obnovit: $itemName"
                $restored++
            }
        } else {
            Write-Log "WARNING: Neznámý formát zálohy: $itemName"
        }
    }

    Write-Log "Obnovení dokončeno: úspěšně=$restored, chyby=$failed"
    return ($failed -eq 0)
}

# Main
if (-not (Test-IsSystem)) {
    Write-Log "Skript neběží jako SYSTEM. Naplánuji spuštění jako SYSTEM."
    $ok = Register-AndRunTaskAsSystem -ScriptPath "$PSCommandPath" -TaskName 'RestoreUserCreds_Temp' -ExecuteSwitch:$Execute -BackupPathArg $BackupPath -TargetUsersList $TargetUsers
    if ($ok) { 
        Write-Log 'Skript naplánován.'
        exit 0 
    } else { 
        Write-Log 'Nepodařilo se naplánovat.'
        exit 1 
    }
}

Write-Log "Běžíme jako SYSTEM - obnovuji kredenciály..."

# Najdeme zálohu
if (-not $BackupPath) {
    $BackupPath = Find-LatestBackup
    if (-not $BackupPath) {
        Write-Log "ERROR: Žádné zálohy v C:\WINDOWS\TEMP\UserCredsBackup_*"
        exit 1
    }
    Write-Log "Nejnovější záloha: $BackupPath"
} else {
    if (-not (Test-Path $BackupPath)) {
        Write-Log "ERROR: Zadaná záloha neexistuje: $BackupPath"
        exit 1
    }
    Write-Log "Užívám zadanou zálohu: $BackupPath"
}

# Obnovíme
$ok = Restore-UserCredentials -BackupRoot $BackupPath -TargetUsers $TargetUsers
if ($ok) {
    Write-Log "Hotovo. Záloha: $BackupPath; Log: $logFile"
} else {
    Write-Log "Hotovo s chybami. Záloha: $BackupPath; Log: $logFile"
}

Remove-TempTask -TaskName 'RestoreUserCreds_Temp'
Write-Output "Hotovo. Log: $logFile"
