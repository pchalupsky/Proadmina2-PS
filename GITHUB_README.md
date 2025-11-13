# ProAdmina2 PowerShell Scripts

![Status](https://img.shields.io/badge/status-production%20ready-brightgreen)
![License](https://img.shields.io/badge/license-internal%20MF%20ČR-blue)
![PowerShell](https://img.shields.io/badge/powershell-5.1%2B-blue)

## Účel

Sada PowerShell skriptů pro správu Windows Credential Manager na stanicích v doméně. Skripty běží jako SYSTEM a umožňují:
- **Smazání** uložených kredenciálů z profilů (s automatickým zálohováním)
- **Obnovení** kredenciálů ze zálohy v případě chyby

## Features

✅ Spuštění jako SYSTEM (přes ScheduledTask)  
✅ Dry-run režim pro bezpečné testování  
✅ Filtrování jednotlivých nebo více uživatelů  
✅ Automatické zálohování před smazáním  
✅ Detailní logování všech operací  
✅ CSV export pro analýzu  
✅ UTF-8 kódování s BOM  

## Struktura

```
ProAdmina2-PS/
├── Remove-StoredCredentials/
│   ├── Remove-StoredCredentialsForUserProfiles_logged_v2.ps1
│   └── README_RemoveUserCreds.md
├── Restore-StoredCredentials/
│   ├── Restore-StoredCredentialsFromBackup_logged_v1.ps1
│   └── README_RestoreUserCreds.md
├── CHANGELOG.md
├── .gitignore
└── README.md
```

## Rychlý Start

### Instalace

```powershell
# Klonování repo
git clone https://github.com/mfcr/ProAdmina2-PS.git C:\ProAdmina2-PS
cd C:\ProAdmina2-PS

# Nebo ručně stáhněte z GitHub release
```

### Smazání Kredenciálů

```powershell
# Dry-run: Prohlídka, co by se smazalo
.\Remove-StoredCredentials\Remove-StoredCredentialsForUserProfiles_logged_v2.ps1

# Execute: Skutečné smazání (s zálohováním)
.\Remove-StoredCredentials\Remove-StoredCredentialsForUserProfiles_logged_v2.ps1 -Execute

# Pro konkrétní uživatele
.\Remove-StoredCredentials\Remove-StoredCredentialsForUserProfiles_logged_v2.ps1 -TargetUsers 'A228643','U028643' -Execute
```

### Obnovení Kredenciálů

```powershell
# Dry-run: Prohlídka nejnovější zálohy
.\Restore-StoredCredentials\Restore-StoredCredentialsFromBackup_logged_v1.ps1

# Execute: Obnovení ze nejnovější zálohy
.\Restore-StoredCredentials\Restore-StoredCredentialsFromBackup_logged_v1.ps1 -Execute

# Obnovení konkrétního uživatele ze záloh
.\Restore-StoredCredentials\Restore-StoredCredentialsFromBackup_logged_v1.ps1 -TargetUsers 'A228643' -Execute
```

## Dokumentace

- **[Smazání Kredenciálů](./Remove-StoredCredentials/README_RemoveUserCreds.md)** — Podrobný průvodce mazáním
- **[Obnovení Kredenciálů](./Restore-StoredCredentials/README_RestoreUserCreds.md)** — Průvodce obnovením ze zálohy
- **[Changelog](./CHANGELOG.md)** — Historie verzí a oprav

## Parametry

### Remove-StoredCredentialsForUserProfiles_logged_v2.ps1

- `-Execute` (switch) — Zapne skutečné smazání. Bez něj běží v dry-run módu.
- `-TargetUsers 'user1','user2'` (string array) — Zpracuje pouze vybrané uživatele (case-insensitive).
- `-IncludeDefaultProfiles` (switch) — Zahrne i profily `Default`, `Public`, `All Users`.

### Restore-StoredCredentialsFromBackup_logged_v1.ps1

- `-Execute` (switch) — Zapne skutečné obnovení. Bez něj běží v dry-run módu.
- `-TargetUsers 'user1','user2'` (string array) — Obnoví pouze vybrané uživatele.
- `-BackupPath 'cesta'` (string) — Absolutní cesta k adresáři zálohy. Pokud není zadáno, skript automaticky použije nejnovější zálohu.

## Logy

### Umístění

- **Mazání**: `C:\Windows\Temp\RemoveUserCredsLogs\RemoveUserCreds_YYYYMMDD_HHMMSS.log`
- **Obnovení**: `C:\Windows\Temp\RestoreUserCredsLogs\RestoreUserCreds_YYYYMMDD_HHMMSS.log`

### Zálohování

- **Cesta**: `C:\WINDOWS\TEMP\UserCredsBackup_YYYYMMDD_HHMMSS\`
- **Formát**: Složky `{UserName}_{ItemType}` (např. `A228643_LocalCredentials`)

## Bezpečnost

⚠️ **Důležité**:
- Skripty vyžadují **administrátorská práva**
- Vždy nejprve spusťte bez `-Execute` a zkontrolujte log
- Obnovení **přepíše existující soubory**
- Logy obsahují detailní audit trail operací
- Zálohy se automaticky neodstraňují — je vaší povinností je smazat

## Systémové Požadavky

- **OS**: Windows 10 / Windows 11 / Windows Server 2016+
- **PowerShell**: 5.1+
- **Oprávnění**: Administrator
- **Síť**: Přístup k Active Directory (volitelně)

## Příklady Workflow

### Příklad 1: Smazání pro jednoho uživatele

```powershell
# 1. Dry-run
.\Remove-StoredCredentials\Remove-StoredCredentialsForUserProfiles_logged_v2.ps1 -TargetUsers 'jmeno.uziv'

# 2. Zkontrolujte log v C:\Windows\Temp\RemoveUserCredsLogs\*.log

# 3. Execute (pokud je log OK)
.\Remove-StoredCredentials\Remove-StoredCredentialsForUserProfiles_logged_v2.ps1 -TargetUsers 'jmeno.uziv' -Execute

# 4. Čekej 60 sekund a zkontroluj log
```

### Příklad 2: Hromadné smazání a obnovení

```powershell
# Smazání pro více uživatelů
$users = 'A228643','U028643','A028643'
.\Remove-StoredCredentials\Remove-StoredCredentialsForUserProfiles_logged_v2.ps1 -TargetUsers $users -Execute

# Obnovení ze zálohy (pokud byl problém)
.\Restore-StoredCredentials\Restore-StoredCredentialsFromBackup_logged_v1.ps1 -TargetUsers $users -Execute
```

### Příklad 3: Automatizované smazání přes ScheduledTask

```powershell
$trigger = New-ScheduledTaskTrigger -Daily -At 2:00AM
$action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument @"
  -NoProfile -ExecutionPolicy Bypass -File "C:\ProAdmina2-PS\Remove-StoredCredentials\Remove-StoredCredentialsForUserProfiles_logged_v2.ps1" -Execute
"@
Register-ScheduledTask -TaskName 'ProAdminaClearCreds' -Action $action -Trigger $trigger -RunLevel Highest
```

## Troubleshooting

### Skript se nespustil

```powershell
# Zkontrolujte přístupová práva
Test-Path 'C:\ProAdmina2-PS'
Get-ExecutionPolicy

# Nastavte ExecutionPolicy pokud je potřeba
Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope CurrentUser
```

### Log je prázdný

```powershell
# Zkontrolujte zápis do C:\Windows\Temp
Test-Path 'C:\Windows\Temp'
Get-Acl 'C:\Windows\Temp'

# Zkontrolujte disk
Get-Volume
```

### Obnovení se nespustilo

```powershell
# Zkontrolujte dostupné zálohy
Get-ChildItem -Path 'C:\WINDOWS\TEMP' -Filter 'UserCredsBackup_*' -Directory | Sort-Object Name -Descending

# Pokud není žádná, smazaní se neprovedlo správně
```

## Verze

- **v2.0** (2025-11-13) — Remove: Produkční release
  - ScheduledTask spuštění jako SYSTEM
  - Dry-run a Execute módy
  - Filtrování uživatelů
  - CSV export
  - Detailní logování

- **v1.0** (2025-11-13) — Restore: Iniciální release
  - Obnovení ze záloh
  - Automatické hledání nejnovější zálohy
  - Dry-run režim
  - Detailní logování
  - **Fix**: Správné parsování parametrů v SYSTEM session

## Přispívání

Pro změny a vylepšení:
1. Vytvořte branch (`git checkout -b feature/nova-funkcionalita`)
2. Commitujte (`git commit -m 'Přidej novou funcionalitu'`)
3. Pushujte (`git push origin feature/nova-funkcionalita`)
4. Otevřete Pull Request

## Licence

**Interní použití MF ČR**

Tyto skripty jsou určeny výhradně pro interní použití v Ministerstvu financí České republiky.

## Autor

ProAdmina2 PS Team

## Kontakt

Technické otázky: [podpora@mfcr.cz]

---

**Poslední update**: 2025-11-13  
**Status**: ✅ Produkčně připraveno
