# Restore-StoredCredentialsFromBackup_logged_v1.ps1

## Účel
Skript obnoví uložené Windows Credential Manager (správce pověření) ze zálohy do původních profilů. Použijte jej, pokud kredenciály byly omylem smazány a potřebujete je obnovit.

Běží jako systémový účet (NT AUTHORITY\SYSTEM), což umožňuje obnovení ke všem profileům.

## Instalace
1. Umístěte skript do stejné složky jako `Remove-StoredCredentialsForUserProfiles_logged_v2.ps1`.
2. **Spusťte PowerShell jako správce (Administrator)**.

## Použití

### Dry-Run: Prohlédnutí nejnovější zálohy (DOPORUČENO NEJPRVE)
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "C:\Temp\Restore-StoredCredentialsFromBackup_logged_v1.ps1"
```

### Dry-Run: Prohlédnutí konkrétní zálohy
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "C:\Temp\Restore-StoredCredentialsFromBackup_logged_v1.ps1" -BackupPath "C:\WINDOWS\TEMP\UserCredsBackup_20251113_090554"
```

### Obnovení ze nejnovější zálohy
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "C:\Temp\Restore-StoredCredentialsFromBackup_logged_v1.ps1" -Execute
```

### Obnovení konkrétních uživatelů
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "C:\Temp\Restore-StoredCredentialsFromBackup_logged_v1.ps1" -TargetUsers 'A228643','U028643' -Execute
```

### Obnovení ze specifické zálohy
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "C:\Temp\Restore-StoredCredentialsFromBackup_logged_v1.ps1" -BackupPath "C:\WINDOWS\TEMP\UserCredsBackup_20251113_090554" -Execute
```

## Parametry
- `-Execute`: Zapíná skutečné obnovení. Bez něj běží v dry-run módu.
- `-BackupPath 'cesta'`: Absolutní cesta k adresáři zálohy. Pokud není zadáno, skript automaticky použije nejnovější zálohu.
- `-TargetUsers 'user1','user2'`: Obnoví pouze vybrané uživatele. Pokud není zadáno, obnoví se všechny.

## Výstupy

### Logy
- Umístění: `C:\Windows\Temp\RestoreUserCredsLogs\`
- Soubory: `RestoreUserCreds_YYYYMMDD_HHMMSS.log`
- Obsahují: Detailní průběh obnovení pro každý profil a položku.

## Důležité

### Bezpečnost
- Skript vyžaduje administrátorská práva.
- Vždy nejprve spusťte bez `-Execute` a zkontrolujte log, abyste viděli, co by se obnovilo.
- Obnovení **přepíše existující soubory** — pokud jste po smazání přidali nové kredenciály, budou ztraceny!

### Kam se hledají zálohy?
Automaticky se hledá nejnovější záloha v:
```
C:\WINDOWS\TEMP\UserCredsBackup_*
```

Seznam všech dostupných záloh:
```powershell
Get-ChildItem -Path 'C:\WINDOWS\TEMP' -Filter 'UserCredsBackup_*' -Directory | Sort-Object Name -Descending
```

## Příklady

### Příklad 1: Prohlídka nejnovější zálohy
```powershell
cd C:\Temp
.\Restore-StoredCredentialsFromBackup_logged_v1.ps1
# Zkontrolujte C:\Windows\Temp\RestoreUserCredsLogs\*.log
```

### Příklad 2: Obnovení konkrétního uživatele po verifikaci
```powershell
# Nejprve dry-run
.\Restore-StoredCredentialsFromBackup_logged_v1.ps1 -TargetUsers 'jmeno.uziv'

# Zkontrolujte log, pak spusťte s -Execute
.\Restore-StoredCredentialsFromBackup_logged_v1.ps1 -TargetUsers 'jmeno.uziv' -Execute
```

### Příklad 3: Obnovení ze staré zálohy (ne nejnovější)
```powershell
# Nejprve najdeme starou zálohu
Get-ChildItem -Path 'C:\WINDOWS\TEMP' -Filter 'UserCredsBackup_*' -Directory | Sort-Object Name -Descending

# Obnovíme ze staré zálohy
.\Restore-StoredCredentialsFromBackup_logged_v1.ps1 -BackupPath 'C:\WINDOWS\TEMP\UserCredsBackup_20251112_153000' -Execute
```

## Monitorování

Po spuštění skriptu s `-Execute`:
1. Skript se spustí v administrátorské sekci a zaregistruje ScheduledTask.
2. Task se spustí **jako SYSTEM** v pozadí.
3. **Počkejte alespoň 60 sekund** na dokončení tasku.
4. Zkontrolujte nejnovější log soubor v `C:\Windows\Temp\RestoreUserCredsLogs\`.

### Klíčové řádky v logu
- `"Běžíme jako SYSTEM"` — task se spustil správně
- `"Obnovení OK"` — položka byla úspěšně obnovena
- `"Hotovo."` — skript úspěšně skončil

## Řešení problémů

### Nejsou dostupné žádné zálohy
- Zkontrolujte: `Get-ChildItem -Path 'C:\WINDOWS\TEMP' -Filter 'UserCredsBackup_*' -Directory`
- Pokud je seznam prázdný, zálohy byly smazány. Obnovení není možné.

### Obnovení se nespustilo
- Zkontrolujte: Počkali jste alespoň 60 sekund?
- Zkontrolujte: Jste v PowerShellu spuštěném jako správce?
- Řešení: Opakujte spuštění skriptu.

### Log je prázdný
- Zkontrolujte, zda máte práva k zápisu do `C:\Windows\Temp\`.

## Poznámky
- Skript automaticky čistí po sobě (smaže dočasný ScheduledTask).
- Logy jsou uchovány po dobu neomezené — můžete je smazat ručně.
- Zálohy se **automaticky neodstraňují** — musíte je smazat ručně, pokud již nejsou potřebné.

## Verze
- **1.0** (2025-11-13): Iniciální verze s plnou funkcionalitou.
  - Obnovení ze záloh
  - Automatické hledání nejnovější zálohy
  - Obnovení jednotlivých nebo všech profilů
  - Dry-run režim
  - Detailní logování
  - Spuštění jako SYSTEM prostřednictvím ScheduledTask

## Status

- **Status**: ✅ Produkčně připraveno
- **Poslední testování**: 2025-11-13 09:22:10 — Úspěšně
- **Poslední úprava**: 09:21:12 (oprava parsování parametrů)
- **Poznámka**: Skript byl testován a je připraven pro produkční nasazení. Podrobnosti v `TESTOVANI_SHRNUTÍ.md`

## Autor

[ProAdmina2 PS Team]

## License

[Interní použití MF ČR]


