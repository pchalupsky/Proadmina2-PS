# Remove-StoredCredentialsForUserProfiles_logged_v2.ps1

## Účel
Skript odstraňuje uložené Windows Credential Manager (správce pověření) v uživatelských profilech na stanici. Běží jako systémový účet (NT AUTHORITY\SYSTEM), což umožňuje přístup ke všem profileům bez ohledu na přihlášeného uživatele.

## Režimy
- **Dry-Run** (výchozí): Simuluje mazání, pouze zaznamenává, co by bylo smazáno. Bezpečné testování.
- **Execute**: Opravdu smaže kredenciály (vytvoří zálohu předem).

## Instalace
1. Umístěte skript na stanici do libovolného místa (např. `C:\Temp` nebo síťová cesta).
2. **Spusťte PowerShell jako správce (Administrator)**.

## Použití - Dry-Run (Testování)

### Pro všechny uživatele (DOPORUČENO NEJPRVE)
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "C:\Temp\Remove-StoredCredentialsForUserProfiles_logged_v2.ps1"
```

### Pro konkrétní uživatele
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "C:\Temp\Remove-StoredCredentialsForUserProfiles_logged_v2.ps1" -TargetUsers 'A228643','Administrator'
```

## Použití - Execute (Skutečné Smazání)

### Smazání pro konkrétního uživatele
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "C:\Temp\Remove-StoredCredentialsForUserProfiles_logged_v2.ps1" -TargetUsers 'A228643' -Execute
```

### Smazání pro více uživatelů
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "C:\Temp\Remove-StoredCredentialsForUserProfiles_logged_v2.ps1" -TargetUsers 'A228643','U028643' -Execute
```

### Smazání pro všechny uživatele
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "C:\Temp\Remove-StoredCredentialsForUserProfiles_logged_v2.ps1" -Execute
```

## Parametry
- `-Execute`: Zapíná skutečné mazání. Bez tohoto parametru skript běží v dry-run módu.
- `-IncludeDefaultProfiles`: Zahrne i profily `Default`, `Public`, `All Users`.
- `-TargetUsers 'user1','user2'`: Zpracuje pouze vybrané uživatele (case-insensitive).

## Výstupy

### Logy
- Umístění: `C:\Windows\Temp\RemoveUserCredsLogs\`
- Soubory: `RemoveUserCreds_YYYYMMDD_HHMMSS.log`
- Obsahují: Detailní průběh zpracování

### Zálohy
- Umístění: `C:\WINDOWS\TEMP\UserCredsBackup_YYYYMMDD_HHMMSS\`
- Struktura: `{UserName}_{ItemType}` (např. `A228643_LocalCredentials`)

### CSV Export
- Umístění: `C:\Windows\Temp\RemoveUserCredsLogs\RemoveUserCreds_YYYYMMDD_HHMMSS.csv`
- Informační přehled zpracovaných položek

## Bezpečnost
- Skript vyžaduje administrátorská práva
- Vždy vytváří zálohu před smazáním
- Dry-run testování je doporučeno
- Počkejte 60 sekund na spuštění background tasku

## Status
- **Verze**: 2.0 (2025-11-13)
- **Status**: ✅ Produkčně připraveno
- **Poslední testování**: 2025-11-13 09:05:54 — Úspěšně
- **Poznámka**: Skript byl testován a je připraven pro produkční nasazení. Podrobnosti v `TESTOVANI_SHRNUTÍ.md`
