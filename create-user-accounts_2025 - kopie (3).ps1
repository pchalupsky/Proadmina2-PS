#requires -Modules ActiveDirectory

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Import-Module ActiveDirectory -ErrorAction Stop

# ==========================
# Nastavení a logování
# ==========================
$logPath = "$env:USERPROFILE\AD_UserCreation.log"
$DefaultOUPath = "OU=CZ520000,OU=CS-Users,DC=cs,DC=mfcr,DC=cz"
$DefaultHomeDrive = "H:"
$DefaultPassword = "VitejtevCS2025..."                # lze přetížit v XML
$DelayAfterUserCreationSeconds = 10                   # čekání po vytvoření účtu (replikace)

# Zámek pro thread-safe zápisy do logu
$LogLock = New-Object object

# Otevření perzistentního StreamWriteru s podporou sdílení pro čtení
# UTF-8 s BOM kvůli korektní diakritice v Notepadu
$utf8WithBom   = New-Object System.Text.UTF8Encoding($true)
$logFileStream = [System.IO.File]::Open($logPath,
    [System.IO.FileMode]::Append,
    [System.IO.FileAccess]::Write,
    [System.IO.FileShare]::ReadWrite
)
$logWriter = New-Object System.IO.StreamWriter($logFileStream, $utf8WithBom)
$logWriter.AutoFlush = $true

function Write-Log {
    param([Parameter(Mandatory)][string]$message)
    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    for ($i = 0; $i -lt 3; $i++) {
        try {
            [System.Threading.Monitor]::Enter($LogLock)
            $logWriter.WriteLine("$timestamp - $message")
            $logWriter.Flush()
            break
        } catch {
            Start-Sleep -Milliseconds 150
        }
        finally {
            [System.Threading.Monitor]::Exit($LogLock)
        }
    }
}

function Close-Log {
    try {
        if ($logWriter)     { $logWriter.Flush(); $logWriter.Dispose() }
        if ($logFileStream) { $logFileStream.Dispose() }
    } catch { }
}

# ==========================
# Pomocné funkce
# ==========================
function Test-UNCPathAvailable {
    param([Parameter(Mandatory)][string]$Path)
    try { return (Test-Path -LiteralPath $Path -PathType Container) } catch { return $false }
}

function Get-GroupListFromXmlNode {
    param($SkupinyNode)
    if (-not $SkupinyNode) { return @() }

    if ($SkupinyNode.Group) {
        return @($SkupinyNode.Group | ForEach-Object { $_.'#text' } | Where-Object { $_ -and $_.Trim() -ne "" } | ForEach-Object { $_.Trim() })
    }
    if ($SkupinyNode -is [string]) {
        return @($SkupinyNode -split ';' | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne "" })
    }
    $inner = ($SkupinyNode.'#text')
    if ($inner) {
        return @($inner -split ';' | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne "" })
    }
    return @()
}

function Ensure-HomeFolderAndAcl {
    param(
        [Parameter(Mandatory)][string]$HomeDirectory,
        [Parameter(Mandatory)][string]$SamAccountName,
        [switch]$WhatIfMode
    )

    if ($WhatIfMode) {
        Write-Log "WHATIF: Vytvořil bych domovskou složku '$HomeDirectory' (pokud neexistuje) a nastavil ACL pro '$env:USERDOMAIN\$SamAccountName'."
        return
    }

    if (-not (Test-Path -LiteralPath $HomeDirectory)) {
        New-Item -ItemType Directory -Path $HomeDirectory -Force | Out-Null
        Write-Log "Domovská složka '$HomeDirectory' byla vytvořena."
    } else {
        Write-Log "Domovská složka '$HomeDirectory' již existovala."
    }

    $acl = Get-Acl -LiteralPath $HomeDirectory
    $identity = "$env:USERDOMAIN\$SamAccountName"

    $rule = New-Object System.Security.AccessControl.FileSystemAccessRule(
        $identity, "FullControl",
        "ContainerInherit, ObjectInherit",
        "None", "Allow"
    )
    $acl.SetAccessRule($rule)

    try {
        $owner = New-Object System.Security.Principal.NTAccount($identity)
        $acl.SetOwner($owner)
    } catch {
        Write-Log "Nastavení vlastníka složky selhalo (pokračuji): $_"
    }

    Set-Acl -LiteralPath $HomeDirectory -AclObject $acl
    Write-Log "ACL nastavena pro '$identity' na '$HomeDirectory'."
}

function Add-UserToGroups {
    param(
        [Parameter(Mandatory)][string]$SamAccountName,
        [string[]]$Groups,
        [switch]$WhatIfMode
    )

    foreach ($g in ($Groups | Where-Object { $_ -and $_.Trim() -ne "" })) {
        $group = Get-ADGroup -Identity $g -ErrorAction SilentlyContinue
        if ($group) {
            if ($WhatIfMode) {
                Write-Log "WHATIF: Přidal bych uživatele '$SamAccountName' do skupiny '$g'."
            } else {
                try {
                    Add-ADGroupMember -Identity $g -Members $SamAccountName -ErrorAction Stop
                    Write-Log "Uživatel '$SamAccountName' přidán do skupiny '$g'."
                } catch {
                    Write-Log "Chyba při přidávání '$SamAccountName' do '$g': $_"
                }
            }
        } else {
            Write-Log "Skupina '$g' neexistuje v AD."
            [System.Windows.Forms.MessageBox]::Show("Skupina '$g' neexistuje v AD.", "Varování")
        }
    }
}

function Create-AdUser-Full {
    param(
        [Parameter(Mandatory)][string]$Sam,
        [Parameter(Mandatory)][string]$Given,
        [Parameter(Mandatory)][string]$Surname,
        [string]$Office,
        [string]$Department,
        [string]$ManagerDn,
        [Parameter(Mandatory)][string]$Email,
        [Parameter(Mandatory)][string]$ServerPath,
        [string]$Description,
        [string]$Company,
        [string[]]$Groups,
        [string]$OUPath = $DefaultOUPath,
        [string]$HomeDrive = $DefaultHomeDrive,
        [string]$Password = $DefaultPassword,
        [switch]$WhatIfMode
    )

    # Kontroly duplicity a dostupnost UNC – provádíme i v WhatIf
    if (Get-ADUser -Filter "SamAccountName -eq '$Sam'" -ErrorAction SilentlyContinue) {
        Write-Log "Uživatel s loginem '$Sam' již existuje."
        throw "Uživatel s loginem '$Sam' již existuje."
    }
    if (Get-ADUser -Filter "EmailAddress -eq '$Email'" -ErrorAction SilentlyContinue) {
        Write-Log "Uživatel s emailem '$Email' již existuje."
        throw "Uživatel s emailem '$Email' již existuje."
    }
    if (-not (Test-UNCPathAvailable -Path $ServerPath)) {
        Write-Log "Cesta '$ServerPath' není dostupná."
        throw "Cesta '$ServerPath' není dostupná."
    }

    $homeDirectory       = Join-Path -Path $ServerPath -ChildPath $Sam
    $userPrincipalName   = "$Sam@cs.mfcr.cz"
    $displayName         = "$Given $Surname"
    $name                = "$Surname $Given"

    if ($WhatIfMode) {
        Write-Log "WHATIF: Vytvořil bych AD uživatele '$Sam' v OU '$OUPath' s UPN '$userPrincipalName', HomeDrive '$HomeDrive' a HomeDirectory '$homeDirectory'."
    } else {
        Write-Log "Vytvářím AD uživatele '$Sam' v OU '$OUPath'…"
        New-ADUser `
            -SamAccountName $Sam `
            -UserPrincipalName $userPrincipalName `
            -Name $name `
            -GivenName $Given `
            -Surname $Surname `
            -DisplayName $displayName `
            -Office $Office `
            -Department $Department `
            -Manager $ManagerDn `
            -HomeDirectory $homeDirectory `
            -HomeDrive $HomeDrive `
            -EmailAddress $Email `
            -Description $Description `
            -Company $Company `
            -Path $OUPath `
            -AccountPassword (ConvertTo-SecureString $Password -AsPlainText -Force) `
            -Enabled $true

        Write-Log "Uživatel '$Sam' byl vytvořen v AD."
        Start-Sleep -Seconds $DelayAfterUserCreationSeconds
    }

    # Domovská složka + ACL
    Ensure-HomeFolderAndAcl -HomeDirectory $homeDirectory -SamAccountName $Sam -WhatIfMode:$WhatIfMode

    # Skupiny
    Add-UserToGroups -SamAccountName $Sam -Groups $Groups -WhatIfMode:$WhatIfMode

    return $homeDirectory
}

# ==========================
# GUI
# ==========================
$form = New-Object System.Windows.Forms.Form
$form.Text = "Vytvoření AD uživatele"
$form.Size = New-Object System.Drawing.Size(440, 900)
$form.StartPosition = "CenterScreen"
$form.add_FormClosed({ Close-Log })  # Bezpečné uzavření logu při zavření

function Add-Field {
    param([string]$labelText, [int]$top)
    $label = New-Object System.Windows.Forms.Label
    $label.Text = $labelText
    $label.AutoSize = $true
    $label.Top = $top
    $label.Left = 10
    $form.Controls.Add($label)

    $textbox = New-Object System.Windows.Forms.TextBox
    $textbox.Top = $top
    $textbox.Left = 180
    $textbox.Width = 220
    $form.Controls.Add($textbox)
    return $textbox
}

$fields = @{
    "Login"      = Add-Field "Přihlašovací jméno:" 20
    "Jmeno"      = Add-Field "Jméno:" 50
    "Prijmeni"   = Add-Field "Příjmení:" 80
    "Office"     = Add-Field "Office:" 110
    "Department" = Add-Field "Department:" 140
    "Manager"    = Add-Field "Nadřízený (DN):" 170
    "Email"      = Add-Field "Email:" 200
    "Server"     = Add-Field "Server (např. \\fileserver\home):" 230
    "Description"= Add-Field "Popis (Description):" 260
    "Company"    = Add-Field "Společnost (Company):" 290
    "Skupiny"    = Add-Field "Skupiny (oddělené středníkem):" 320
}

# WhatIf checkbox – NOVÉ
$whatIfCheckbox = New-Object System.Windows.Forms.CheckBox
$whatIfCheckbox.Text = "What If? (simulace bez změn)"
$whatIfCheckbox.Top = 480
$whatIfCheckbox.Left = 130
$whatIfCheckbox.Width = 220
$form.Controls.Add($whatIfCheckbox)

# Progress & status
$progressBar = New-Object System.Windows.Forms.ProgressBar
$progressBar.Top = 730
$progressBar.Left = 10
$progressBar.Width = 400
$progressBar.Style = 'Blocks'
$progressBar.Minimum = 0
$progressBar.Maximum = 100
$progressBar.Value = 0
$progressBar.Visible = $false
$form.Controls.Add($progressBar)

$progressLabel = New-Object System.Windows.Forms.Label
$progressLabel.Text = ""
$progressLabel.Top = 700
$progressLabel.Left = 10
$progressLabel.Width = 400
$progressLabel.Visible = $false
$form.Controls.Add($progressLabel)

$statusLabel = New-Object System.Windows.Forms.Label
$statusLabel.Text = ""
$statusLabel.Top = 760
$statusLabel.Left = 10
$statusLabel.Width = 400
$statusLabel.ForeColor = 'DarkBlue'
$statusLabel.Visible = $false
$form.Controls.Add($statusLabel)

# Timer pro "tečky" u single režimu
$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 500
$dotCount = 0
$timer.Add_Tick({
    $dotCount = ($dotCount + 1) % 4
    $progressLabel.Text = "Probíhá zpracování" + "." * $dotCount
})

# Tlačítko: Načíst XML do polí (single)
$loadButton = New-Object System.Windows.Forms.Button
$loadButton.Text = "Načíst ze souboru XML"
$loadButton.Top = 360
$loadButton.Left = 130
$loadButton.Width = 160
$loadButton.Add_Click({
    $ofd = New-Object System.Windows.Forms.OpenFileDialog
    $ofd.Filter = "XML soubory (*.xml)|*.xml"
    $ofd.Title = "Vyber soubor s daty"
    if ($ofd.ShowDialog() -eq "OK") {
        try {
            [xml]$xmlData = [System.IO.File]::ReadAllText($ofd.FileName, [System.Text.Encoding]::UTF8)
            foreach ($key in $fields.Keys) {
                if ($xmlData.UserData.$key) {
                    $fields[$key].Text = $xmlData.UserData.$key
                }
            }
            Write-Log "Načtena data ze souboru: $($ofd.FileName)"
            [System.Windows.Forms.MessageBox]::Show("Data byla načtena ze souboru.")
        } catch {
            [System.Windows.Forms.MessageBox]::Show("Chyba při načítání XML: $_")
            Write-Log "Chyba při načítání XML: $_"
        }
    }
})
$form.Controls.Add($loadButton)

# Tlačítko: Vytvořit jednoho uživatele
$createButton = New-Object System.Windows.Forms.Button
$createButton.Text = "Vytvořit uživatele"
$createButton.Top = 400
$createButton.Left = 130
$createButton.Width = 160
$createButton.Add_Click({
    $WhatIfMode = $whatIfCheckbox.Checked
    Write-Log "Režim WhatIf: " + ($(If($WhatIfMode){"ON"} else {"OFF"}))

    $progressBar.Visible = $true
    $progressLabel.Visible = $true
    $statusLabel.Visible = $true
    $statusLabel.Text = "Zahájení procesu..."
    $timer.Start()

    $samAccountName = $fields["Login"].Text
    $givenName      = $fields["Jmeno"].Text
    $surname        = $fields["Prijmeni"].Text
    $office         = $fields["Office"].Text
    $department     = $fields["Department"].Text
    $manager        = $fields["Manager"].Text
    $email          = $fields["Email"].Text
    $serverPath     = $fields["Server"].Text
    $description    = $fields["Description"].Text
    $company        = $fields["Company"].Text
    $groupText      = $fields["Skupiny"].Text

    Write-Log "Zahájení procesu pro uživatele $samAccountName"

    try {
        $groups = @()
        if ($groupText) { $groups = @($groupText -split ';' | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne "" }) }

        $homeDir = Create-AdUser-Full -Sam $samAccountName -Given $givenName -Surname $surname `
            -Office $office -Department $department -ManagerDn $manager `
            -Email $email -ServerPath $serverPath -Description $description -Company $company `
            -Groups $groups -OUPath $DefaultOUPath -HomeDrive $DefaultHomeDrive -Password $DefaultPassword `
            -WhatIfMode:$WhatIfMode

        if ($WhatIfMode) {
            $statusLabel.Text = "Simulace dokončena."
            [System.Windows.Forms.MessageBox]::Show("WHATIF: Proběhla simulace vytvoření uživatele.`nViz log: $logPath")
        } else {
            $statusLabel.Text = "Hotovo."
            [System.Windows.Forms.MessageBox]::Show("Uživatel byl úspěšně vytvořen, domovská složka nastavena a skupiny přidány.`n$homeDir")
        }
    } catch {
        [System.Windows.Forms.MessageBox]::Show("Chyba: $_", "Chyba")
        Write-Log "Chyba při vytváření uživatele nebo složky: $_"
    }

    $progressBar.Visible = $false
    $progressLabel.Visible = $false
    $statusLabel.Visible = $false
    $timer.Stop()
})
$form.Controls.Add($createButton)

# Tlačítko: Zpracovat dávku (XML)
$bulkButton = New-Object System.Windows.Forms.Button
$bulkButton.Text = "Zpracovat dávku (XML)"
$bulkButton.Top = 440
$bulkButton.Left = 130
$bulkButton.Width = 160
$bulkButton.Add_Click({
    $WhatIfMode = $whatIfCheckbox.Checked
    Write-Log "Režim WhatIf: " + ($(If($WhatIfMode){"ON"} else {"OFF"}))

    $ofd = New-Object System.Windows.Forms.OpenFileDialog
    $ofd.Filter = "XML soubory (*.xml)|*.xml"
    $ofd.Title = "Vyber XML se seznamem uživatelů"
    if ($ofd.ShowDialog() -ne "OK") { return }

    try {
        [xml]$xml = [System.IO.File]::ReadAllText($ofd.FileName, [System.Text.Encoding]::UTF8)
    } catch {
        [System.Windows.Forms.MessageBox]::Show("Chyba při načítání XML: $_", "Chyba")
        Write-Log "Chyba při načítání XML: $_"
        return
    }

    $users = @()
    if ($xml.Users.User) { $users = @($xml.Users.User) }
    elseif ($xml.UserData) { $users = @($xml.UserData) }
    else {
        [System.Windows.Forms.MessageBox]::Show("XML neobsahuje uzly <Users><User>… nebo <UserData>…", "Chyba")
        return
    }

    $total = $users.Count
    if ($total -eq 0) {
        [System.Windows.Forms.MessageBox]::Show("V XML nejsou žádní uživatelé.", "Informace")
        return
    }

    $progressBar.Visible = $true
    $progressLabel.Visible = $true
    $statusLabel.Visible  = $true
    $progressBar.Minimum  = 0
    $progressBar.Maximum  = $total
    $progressBar.Value    = 0

    $ok = 0; $fail = 0
    Write-Log "==== Dávkové zpracování zahájeno ($total) – soubor: $($ofd.FileName) ===="

    foreach ($u in $users) {
        try {
            $sam  = [string]$u.Login
            $given= [string]$u.Jmeno
            $sur  = [string]$u.Prijmeni
            $off  = [string]$u.Office
            $dept = [string]$u.Department
            $mgr  = [string]$u.Manager
            $mail = [string]$u.Email
            $srv  = [string]$u.Server
            $desc = [string]$u.Description
            $comp = [string]$u.Company
            $ou   = if ($u.OUPath)   { [string]$u.OUPath }   else { $DefaultOUPath }
            $hd   = if ($u.HomeDrive){ [string]$u.HomeDrive } else { $DefaultHomeDrive }
            $pwd  = if ($u.Password) { [string]$u.Password }  else { $DefaultPassword }

            $groups = Get-GroupListFromXmlNode -SkupinyNode $u.Skupiny

            $statusLabel.Text = "Zpracování: $sam…"
            $homeDir = Create-AdUser-Full -Sam $sam -Given $given -Surname $sur `
                -Office $off -Department $dept -ManagerDn $mgr `
                -Email $mail -ServerPath $srv -Description $desc -Company $comp `
                -Groups $groups -OUPath $ou -HomeDrive $hd -Password $pwd `
                -WhatIfMode:$WhatIfMode

            $ok++
            if ($WhatIfMode) {
                Write-Log "WHATIF OK: $sam → $homeDir (simulace)"
            } else {
                Write-Log "OK: $sam → $homeDir"
            }
        } catch {
            $fail++
            Write-Log "FAIL ($($u.Login)): $($_.Exception.Message)"
        } finally {
            $progressBar.Value = [Math]::Min($progressBar.Value + 1, $progressBar.Maximum)
            $progressLabel.Text = "Dokončeno: $($progressBar.Value)/$total"
            $form.Refresh()
        }
    }

    Write-Log "==== Dávka dokončena: OK=$ok, FAIL=$fail ===="
    $progressBar.Visible = $false
    $progressLabel.Visible = $false
    $statusLabel.Visible  = $false

    if ($WhatIfMode) {
        [System.Windows.Forms.MessageBox]::Show("WHATIF: Simulace dokončena.`nOK: $ok`nNeúspěšné: $fail`nViz log: $logPath", "Výsledek (WhatIf)")
    } else {
        [System.Windows.Forms.MessageBox]::Show("Dávka dokončena.`nOK: $ok`nNeúspěšné: $fail", "Výsledek")
    }
})
$form.Controls.Add($bulkButton)

$form.Topmost = $true
$form.ShowDialog()

# Fallback úklid (pokud by FormClosed neproběhl)
