# GitHub Setup Guide — ProAdmina2 PowerShell Scripts

## Krok 1: Vytvoření Repo na GitHubu

### Pro Privátní Repo (doporučeno)

1. Jděte na https://github.com/new
2. **Repository Name**: `ProAdmina2-PS`
3. **Description**: "PowerShell Scripts for Windows Credential Manager Management"
4. **Visibility**: `Private` (privátní — jen MF ČR)
5. **Initialize**: Nezaškrtávejte (inicializujeme z příkazové řádky)
6. Click **Create repository**

---

## Krok 2: Inicializace Git Repo Lokálně

Na vašem serveru s skripty:

```powershell
# Navigujte do adresáře se skripty
cd \\10.7.64.66\ProAdmina2\PS\Pokus

# Inicializujte git repo
git init

# Přidejte remote GitHub repository
git remote add origin https://github.com/YOUR_USERNAME/ProAdmina2-PS.git

# Pokud máte SSH klíč nastaven:
# git remote add origin git@github.com:YOUR_USERNAME/ProAdmina2-PS.git

# Ověřte remote
git remote -v
```

---

## Krok 3: Konfigurace Git

```powershell
# Nastavte globální konfiguraci (pokud není)
git config --global user.email "admin@mfcr.cz"
git config --global user.name "ProAdmina2 Team"

# Nebo lokálně pro tento repo
git config user.email "admin@mfcr.cz"
git config user.name "ProAdmina2 Team"

# Ověřte konfiguraci
git config user.name
git config user.email
```

---

## Krok 4: Přidání Souborů do Git

```powershell
cd \\10.7.64.66\ProAdmina2\PS\Pokus

# Přidejte všechny soubory (kromě těch v .gitignore)
git add .

# Ověřte co bude přidáno
git status

# Commit - iniciální verze
git commit -m "Initial commit: ProAdmina2 PowerShell Scripts v2.0

- Remove-StoredCredentialsForUserProfiles_logged_v2.ps1
- Restore-StoredCredentialsFromBackup_logged_v1.ps1
- Complete documentation
- GitHub Actions workflows"

# Pushujte do GitHubu
git branch -M main
git push -u origin main
```

---

## Krok 5: Nastavení Branch Policies (GitHub)

1. Jděte do Settings → Branches
2. Klikněte na **Add rule**
3. **Branch name pattern**: `main`
4. Zaškrtněte:
   - ✅ Require a pull request before merging
   - ✅ Require status checks to pass before merging
   - ✅ Require code reviews before merging (min. 1)
5. Klikněte **Create**

---

## Krok 6: GitHub Actions Setup

### Aktivace Workflows

Workflows se aktivují automaticky, jakmile je repo pushnut na GitHub.

```powershell
# Zkontrolujte, zda se workflow spustil
# GitHub Actions → workflows/validate.yml → aktuální run
```

### Pro Self-Hosted Runner (na vaší stanici)

Pokud chcete spouštět deploy lokálně:

```powershell
# 1. Stáhněte Actions Runner
mkdir C:\actions-runner
cd C:\actions-runner
Invoke-WebRequest -Uri "https://github.com/actions/runner/releases/download/v2.310.0/actions-runner-win-x64-2.310.0.zip" -OutFile "runner.zip"
Expand-Archive -Path runner.zip

# 2. Konfigurujte runner
.\config.cmd --url https://github.com/YOUR_USERNAME/ProAdmina2-PS --token YOUR_TOKEN

# 3. Spusťte jako službu
.\svc.cmd install
.\svc.cmd start
```

---

## Krok 7: Tagging a Release

### Vytvoření nové Release (v2.0)

```powershell
# Vytvoření tagu
git tag -a v2.0 -m "Release v2.0: Production Ready

- Remove and Restore scripts fully functional
- SYSTEM session execution via ScheduledTask
- User filtering support
- Comprehensive logging
- GitHub Actions workflows included"

# Push tagu na GitHub
git push origin v2.0

# Nebo všechny tagy
git push origin --tags
```

GitHub Actions se automaticky spustí a vytvoří Release!

### Budoucí Releases

```powershell
# Verzování (semantic versioning)
v2.1 - Bug fixes
v2.2 - Minor improvements
v3.0 - Major feature (PowerShell 7 support)

# Vytvořit a pushnout
git tag -a v2.1 -m "Release v2.1: Bug fixes"
git push origin v2.1
```

---

## Krok 8: Deployment Workflow

### Ruční Deploy do Testovacího Prostředí

1. Jděte na https://github.com/YOUR_USERNAME/ProAdmina2-PS
2. **Actions** tab
3. **Deploy to Workstations** workflow
4. **Run workflow**
5. Vyplňte:
   - `deployment_target`: `testovací`
   - `version_tag`: `v2.0`
   - `script_to_deploy`: `vše`
6. Click **Run workflow**

---

## Krok 9: Aktualizace na Stanicích

### Přes Git Pull

Na každé stanici s skripty:

```powershell
# Aktualizace na nejnovější verzi
cd C:\ProAdmina2-PS
git pull origin main

# Nebo konkrétní verzi
git checkout v2.0
```

### Automatizované Aktualizace (ScheduledTask)

```powershell
$trigger = New-ScheduledTaskTrigger -Daily -At 3:00AM
$action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument @"
  -NoProfile -Command {
    Push-Location 'C:\ProAdmina2-PS'
    git pull origin main
    Pop-Location
    Write-EventLog -LogName Application -Source ProAdmina2 -EventId 1000 -Message 'ProAdmina2 repo updated'
  }
"@
Register-ScheduledTask -TaskName 'UpdateProAdmina2Repo' -Action $action -Trigger $trigger -RunLevel Highest
```

---

## Krok 10: GitHub Notifications Setup

### Nastavení Email Notifikací

1. GitHub Settings → Notifications
2. Zaškrtněte:
   - ✅ Email notifications
   - ✅ Push notifications (pro Issues, PRs)
3. Nastavte pro repo:
   - Watching → All Activity

### Webhooks pro Slack (Volitelně)

1. GitHub Settings → Webhooks
2. **Add webhook**
3. **Payload URL**: `https://hooks.slack.com/services/YOUR/WEBHOOK/URL`
4. **Events**: Push, Pull Requests, Releases

---

## Cheat Sheet — Běžné Operace

```powershell
# 1. Kontrola stavu
git status

# 2. Prohlídka změn
git diff

# 3. Commit změn
git add .
git commit -m "Description of changes"

# 4. Push na GitHub
git push origin main

# 5. Vytažení nejnovější verze
git pull origin main

# 6. Vytvoření nové branch pro testování
git checkout -b feature/nova-funkcionalita

# 7. Merge branch do main
git checkout main
git merge feature/nova-funkcionalita

# 8. Smazání branch
git branch -d feature/nova-funkcionalita

# 9. Zobrazit commit historii
git log --oneline

# 10. Vrácení na starší verzi
git checkout v1.0
```

---

## Troubleshooting

### Git Push Selže — "Authentication Failed"

```powershell
# 1. Nastavte Personal Access Token (PAT)
# GitHub Settings → Developer settings → Personal access tokens → Generate new token

# 2. Nebo nastavte SSH klíč
# GitHub Settings → SSH and GPG keys → New SSH key

# 3. Otestujte konektivitu
git remote -v
ssh -T git@github.com

# 4. Zkuste znovu
git push origin main
```

### Soubory se Neupravují správně

```powershell
# Zkontrolujte .gitignore
cat .gitignore

# Pokud chcete přidat soubor, který je v .gitignore
git add -f C:\Cesta\k\souboru.ps1

# Nebo přidejte výjimku do .gitignore
echo "!Soubor_ktery_chceme.ps1" >> .gitignore
```

---

## Bezpečnost

⚠️ **Důležité**:

1. **Nikdy nepushujte hesla nebo API klíče**
2. **Všechny logy a dočasné soubory jsou v `.gitignore`** ✅
3. **Repo je privátní** — jen MF ČR přístup
4. **Používejte SSH nebo PAT, ne plain-text hesla**
5. **Pravidelně rotujte PAT** (30 dnů)

---

## Reference

- [Git Dokumentace](https://git-scm.com/doc)
- [GitHub Dokumentace](https://docs.github.com)
- [GitHub Actions Reference](https://docs.github.com/en/actions)
- [PowerShell with GitHub Actions](https://docs.github.com/en/actions/using-workflows/workflow-syntax-for-github-actions)

---

**Připraveno**: ProAdmina2 PS Team  
**Datum**: 2025-11-13  
**Verze**: 1.0
