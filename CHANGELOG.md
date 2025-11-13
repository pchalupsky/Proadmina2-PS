# Changelog

Všechny významné změny v tomto projektu budou zdokumentovány v tomto souboru.

## [2.0] - 2025-11-13

### Remove-StoredCredentialsForUserProfiles_logged_v2.ps1

#### Added
- ✅ ScheduledTask spuštění jako SYSTEM (NT AUTHORITY\SYSTEM)
- ✅ Automatické zálohování do `C:\WINDOWS\TEMP\UserCredsBackup_YYYYMMDD_HHMMSS\`
- ✅ Dry-run režim (výchozí) — bezpečné testování
- ✅ Execute režim s `-Execute` switchem
- ✅ Filtrování uživatelů: `-TargetUsers 'user1','user2'`
- ✅ CSV export analýzy
- ✅ Detailní logování do `C:\Windows\Temp\RemoveUserCredsLogs\`
- ✅ UTF-8 kódování s BOM
- ✅ Podpora `Default`, `Public`, `All Users` profilů (s `-IncludeDefaultProfiles`)

#### Fixed
- 🔧 Oprava parsování cesty skriptu z UNC lokace (fallback na `$PSCommandPath`)
- 🔧 Korektní escaping dvojitých uvozovek v argumentech ScheduledTask

#### Documentation
- 📖 Komplexní README s příklady
- 📖 Czech lokalizace

### Restore-StoredCredentialsFromBackup_logged_v1.ps1

#### Added
- ✅ Obnovení ze záloh s automatickým hledáním nejnovější
- ✅ Filtrování uživatelů při obnovení
- ✅ Dry-run režim pro ověření
- ✅ Execute režim s `-Execute` switchem
- ✅ Automatické čištění dočasného ScheduledTask
- ✅ Detailní logování do `C:\Windows\Temp\RestoreUserCredsLogs\`
- ✅ Podpora `-BackupPath` pro obnovení ze staré zálohy

#### Fixed
- 🔧 **KRITICKÉ**: Oprava parsování `-TargetUsers` parametru v SYSTEM session
  - Starý problém: Parametr `@('user1','user2')` nebyl správně parsován
  - Řešení: Přidáno splitování čárkami s trimováním v příjímajícím skriptu
  - Přidán kód pro normalizaci stringu s čárkami: `$u -split ',' | ForEach-Object { $_.Trim() }`

#### Documentation
- 📖 Komplexní README s příklady
- 📖 Czech lokalizace
- 📖 Troubleshooting sekce

#### Tests
- ✅ Test 09:05:54 — Remove s `-Execute`: 4 profily, 12 složek smazáno, záloha vytvořena
- ✅ Test 09:18:58 — Restore s `-Execute` pro A228643: 3 položky obnoveny
- ✅ Test 09:21:25 — Restore dry-run s 2 uživateli: 6 položek identifikováno
- ✅ Test 09:22:10 — Restore `-Execute` pro U028643: 3 položky obnoveny

## [1.0] - 2025-11-13

### Initial Release

#### Added
- ✅ Počáteční verze skriptů
- ✅ Základní funkcionalita mazání a obnovení
- ✅ Dry-run a Execute módy
- ✅ Logování

---

## Technické Detaily

### Klíčový Bug Fix v v1.0 (Restore)

**Problém**: Parametr `-TargetUsers 'A228643','U028643'` se v SYSTEM session parsoval jako jeden řetězec `"A228643,U028643"` místo pole.

**Řešení**:
```powershell
# V Register-AndRunTaskAsSystem:
$usersQuoted = ($TargetUsersList | ForEach-Object { "`"$_`"" }) -join ','
$cmdArgs += " -TargetUsers $usersQuoted"

# V Restore-UserCredentials:
foreach ($u in $TargetUsers) {
    if ($u -match ',') {
        $userList += @($u -split ',' | ForEach-Object { $_.Trim() })
    } else {
        $userList += $u
    }
}
```

### ScheduledTask Spuštění

Oba skripty používají **`New-ScheduledTaskTrigger -AtStartup`** s **`New-ScheduledTaskPrincipal -UserId 'SYSTEM'`** pro spuštění jako SYSTEM.

**Why `-AtStartup`?**
- Starý přístup (`-Once -At $futureTime`) nebyl spolehlivý
- `-AtStartup` spouští task ihned po registraci s `Start-ScheduledTask`
- Spolehlivější a jednodušší

### Kódování

Všechny skripty a dokumentace jsou v **UTF-8 s BOM**, což zajišťuje korektní zobrazení českých znaků.

---

## Release Notes

### v2.0 - Produkční Ready
- Obě verze skriptů (mazání a obnovení) jsou **plně funkční a testované**
- Oba běží spolehlivě jako SYSTEM
- Filtrování uživatelů funguje správně
- Detailní logování a audit trail
- Připraveno pro produkční nasazení

---

## Budoucí Plány

- [ ] PowerShell 7+ kompatibilita
- [ ] Integraci s Azure/M365 (Microsoft 365 accounts)
- [ ] Web dashboard pro monitoring
- [ ] Automatické spuštění přes Group Policy
- [ ] Integraci s SIEM systémy

---

**Poslední update**: 2025-11-13  
**Maintainer**: ProAdmina2 PS Team
