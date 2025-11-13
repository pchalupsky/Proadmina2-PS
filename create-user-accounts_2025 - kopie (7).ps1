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
$DefaultPassword = "VitejtevCS2025..."    # lze přetížit v XML
$DelayAfterUserCreationSeconds = 10       # čekání po vytvoření účtu (replikace)

# Zámek pro thread-safe zápisy do logu
$LogLock = New-Object object

# StreamWriter s FileShare ReadWrite + UTF-8 s BOM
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

    
    # Čekání na replikaci (např. 5 sekund)
    Start-Sleep -Seconds 10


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

    # Kontroly (provádíme i v WhatIf)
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

    Ensure-HomeFolderAndAcl -HomeDirectory $homeDirectory -SamAccountName $Sam -WhatIfMode:$WhatIfMode
    Add-UserToGroups -SamAccountName $Sam -Groups $Groups -WhatIfMode:$WhatIfMode

    return $homeDirectory
}

# ==========================
# GUI (auto-size layout)
# ==========================
$form = New-Object System.Windows.Forms.Form
$form.Text = "Vytvoření AD uživatele"
$form.StartPosition = "CenterScreen"
$form.TopMost = $true
$form.FormBorderStyle = 'FixedDialog'
$form.MaximizeBox = $false
$form.MinimizeBox = $true
$form.AutoSize = $true
$form.AutoSizeMode = 'GrowAndShrink'
$form.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::Dpi
$form.Padding = New-Object System.Windows.Forms.Padding(12)
$form.add_FormClosed({ Close-Log })  # Bezpečné uzavření logu při zavření

# --- TableLayoutPanel pro Label+TextBox ---
$table = New-Object System.Windows.Forms.TableLayoutPanel
$table.AutoSize = $true
$table.AutoSizeMode = 'GrowAndShrink'
$table.GrowStyle = 'AddRows'
$table.ColumnCount = 2
$table.RowCount = 0
$table.Margin = New-Object System.Windows.Forms.Padding(0,0,0,6)

# ColumnStyles vytvářím odděleně (žádné Add(New-Object ...) v jedné větě)
$table.ColumnStyles.Clear()
$cs0 = New-Object System.Windows.Forms.ColumnStyle
$cs0.SizeType = [System.Windows.Forms.SizeType]::AutoSize
[void]$table.ColumnStyles.Add($cs0)

$cs1 = New-Object System.Windows.Forms.ColumnStyle
$cs1.SizeType = [System.Windows.Forms.SizeType]::Percent
$cs1.Width = 100
[void]$table.ColumnStyles.Add($cs1)

# --- FlowLayoutPanel pro tlačítka a WhatIf ---
$fpButtons.FlowDirection = 'LeftToRight'
$fpButtons.WrapContents = $false
$fpButtons.AutoSize = $true
$fpButtons.AutoSizeMode = 'GrowAndShrink'
$fpButtons.Margin = New-Object System.Windows.Forms.Padding(0,0,0,6)

# --- TableLayoutPanel pro progress ---
$progressTable = New-Object System.Windows.Forms.TableLayoutPanel
$progressTable.AutoSize = $true
$progressTable.AutoSizeMode = 'GrowAndShrink'
$progressTable.ColumnCount = 1
$progressTable.RowCount = 3
$progressTable.Margin = New-Object System.Windows.Forms.Padding(0)
$ptcs = New-Object System.Windows.Forms.ColumnStyle
$ptcs.SizeType = [System.Windows.Forms.SizeType]::Percent
$ptcs.Width = 100
[void]$progressTable.ColumnStyles.Add($ptcs)

# --- Vytváření polí ---
function Add-FieldRow {
    param([string]$labelText, [int]$minTextboxWidth = 350) # Vráceno s upraveným názvem parametru a výchozí hodnotou
    $row = $table.RowCount
    $table.RowCount++

    $lbl = New-Object System.Windows.Forms.Label
    $lbl.Text = $labelText
    $lbl.AutoSize = $true
    $lbl.Margin = New-Object System.Windows.Forms.Padding(0,3,8,3)

    $tb = New-Object System.Windows.Forms.TextBox
    $tb.MinimumSize = New-Object System.Drawing.Size($minTextboxWidth, 0) # Nově: MinimumSize
    $tb.Anchor = 'Left, Right'
    $tb.Margin = New-Object System.Windows.Forms.Padding(0,0,0,4)

    $table.Controls.Add($lbl, 0, $row)
    $table.Controls.Add($tb,  1, $row)
    return $tb
}

$fields = @{
    "Login"      = Add-FieldRow "Přihlašovací jméno:"
    "Jmeno"      = Add-FieldRow "Jméno:"
    "Prijmeni"   = Add-FieldRow "Příjmení:"
    "Office"     = Add-FieldRow "Office:"
    "Department" = Add-FieldRow "Department:"
    "Manager"    = Add-FieldRow "Nadřízený (DN):"
    "Email"      = Add-FieldRow "Email:"
    "Server"     = Add-FieldRow "Server (např. \\fileserver\home):"
    "Description"= Add-FieldRow "Popis (Description):"
    "Company"    = Add-FieldRow "Společnost (Company):"
    "Skupiny"    = Add-FieldRow "Skupiny (oddělené středníkem):"
}

# --- Ovládací prvky: WhatIf + tlačítka ---
$whatIfCheckbox = New-Object System.Windows.Forms.CheckBox
$whatIfCheckbox.Text = "What If? (simulace bez změn)"
$whatIfCheckbox.AutoSize = $true
$whatIfCheckbox.Margin = New-Object System.Windows.Forms.Padding(0,4,16,0)

$loadButton = New-Object System.Windows.Forms.Button
$loadButton.Text = "Načíst ze souboru XML"
$loadButton.AutoSize = $true

$createButton = New-Object System.Windows.Forms.Button
$createButton.Text = "Vytvořit uživatele"
$createButton.AutoSize = $true

$bulkButton = New-Object System.Windows.Forms.Button
$bulkButton.Text = "Zpracovat dávku (XML)"
$bulkButton.AutoSize = $true
$loadButton.Margin = New-Object System.Windows.Forms.Padding(0,0,8,0)
$createButton.Margin = New-Object System.Windows.Forms.Padding(0,0,8,0)
$bulkButton.Margin = New-Object System.Windows.Forms.Padding(0,0,0,0)

# --- Panel pro zarovnání tlačítek na střed ---
$fpButtonsOnly = New-Object System.Windows.Forms.FlowLayoutPanel
$fpButtonsOnly.FlowDirection = 'LeftToRight'
$fpButtonsOnly.WrapContents = $false
$fpButtonsOnly.AutoSize = $true
$fpButtonsOnly.AutoSizeMode = 'GrowAndShrink'
$fpButtonsOnly.Anchor = 'Top'
$fpButtonsOnly.Margin = New-Object System.Windows.Forms.Padding(0,0,0,6)
$fpButtonsOnly.Padding = New-Object System.Windows.Forms.Padding(0)
$fpButtonsOnly.Dock = 'None'
$fpButtonsOnly.Controls.Add($loadButton)
$fpButtonsOnly.Controls.Add($createButton)
$fpButtonsOnly.Controls.Add($bulkButton)

# --- Panel pro checkbox zarovnaný na střed ---
$fpCheckbox = New-Object System.Windows.Forms.FlowLayoutPanel
$fpCheckbox.FlowDirection = 'LeftToRight'
$fpCheckbox.WrapContents = $false
$fpCheckbox.AutoSize = $true
$fpCheckbox.AutoSizeMode = 'GrowAndShrink'
$fpCheckbox.Anchor = 'Top'
$fpCheckbox.Dock = 'None'
$fpCheckbox.Controls.Add($whatIfCheckbox)

# --- Panel pro tlačítka a checkbox ---
$fpButtons = New-Object System.Windows.Forms.FlowLayoutPanel
$fpButtons.FlowDirection = 'TopDown'
$fpButtons.WrapContents = $false
$fpButtons.AutoSize = $true
$fpButtons.AutoSizeMode = 'GrowAndShrink'
$fpButtons.Controls.Add($fpButtonsOnly)
$fpButtons.Controls.Add($fpCheckbox)


# --- Progress prvky ---
$progressLabel = New-Object System.Windows.Forms.Label
$progressLabel.Text = ""
$progressLabel.AutoSize = $true
$progressLabel.Visible = $false
$progressLabel.Margin = New-Object System.Windows.Forms.Padding(0,0,0,2)

$progressBar = New-Object System.Windows.Forms.ProgressBar
$progressBar.Style = 'Blocks'
$progressBar.Minimum = 0
$progressBar.Maximum = 100
$progressBar.Value = 0
$progressBar.MinimumSize = New-Object System.Drawing.Size(420, 0) # Nově: MinimumSize, zachovává původní šířku
$progressBar.Anchor = 'Left, Right'
$progressBar.Visible = $false
$progressBar.Margin = New-Object System.Windows.Forms.Padding(0,0,0,2)

$statusLabel = New-Object System.Windows.Forms.Label
$statusLabel.Text = ""
$statusLabel.AutoSize = $true
$statusLabel.ForeColor = 'DarkBlue'
$statusLabel.Visible = $false

$progressTable.Controls.Add($progressLabel, 0, 0)
$progressTable.Controls.Add($progressBar,  0, 1)
$progressTable.Controls.Add($statusLabel,  0, 2)

# --- Sestavení formuláře v pořadí shora dolů ---
# Vytvoříme hlavní FlowLayoutPanel pro uspořádání všech sekcí
$mainLayout = New-Object System.Windows.Forms.FlowLayoutPanel
$mainLayout.FlowDirection = 'TopDown'
$mainLayout.WrapContents = $false
$mainLayout.AutoSize = $true
$mainLayout.AutoSizeMode = 'GrowAndShrink'
$mainLayout.Dock = 'Fill'

# Přidáme jednotlivé panely do hlavního layoutu
$mainLayout.Controls.Add($table)
$mainLayout.Controls.Add($fpButtons)
$mainLayout.Controls.Add($progressTable)

# A hlavní layout panel přidáme do formuláře
$form.Controls.Add($mainLayout)

# ==========================
# Chování (timer, akce)
# ==========================
$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 500
$dotCount = 0
$timer.Add_Tick({
    $dotCount = ($dotCount + 1) % 4
    $progressLabel.Text = "Probíhá zpracování" + "." * $dotCount
})

# Pomocná rutina pro zobrazení/skrytí progress části
function Show-Progress($show, [string]$statusText = "") {
    $progressLabel.Visible = $show
    $progressBar.Visible   = $show
    $statusLabel.Visible   = $show
    if ($statusText) { $statusLabel.Text = $statusText }
    $form.PerformLayout()
}

# Načtení XML do polí (single)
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

# Vytvořit jednoho uživatele
$createButton.Add_Click({
    $WhatIfMode = $whatIfCheckbox.Checked
    Write-Log "Režim WhatIf: $(If($WhatIfMode){"ON"} else {"OFF"})"

    Show-Progress $true "Zahájení procesu..."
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

    $timer.Stop()
    Show-Progress $false
})

# Zpracovat dávku (XML)
$bulkButton.Add_Click({
    $WhatIfMode = $whatIfCheckbox.Checked
    Write-Log "Režim WhatIf: $(If($WhatIfMode){"ON"} else {"OFF"})"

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
    if     ($xml.Users.User) { $users = @($xml.Users.User) }
    elseif ($xml.UserData)   { $users = @($xml.UserData) }
    else {
        [System.Windows.Forms.MessageBox]::Show("XML neobsahuje uzly <Users><User>… nebo <UserData>…", "Chyba")
        return
    }

    $total = $users.Count
    if ($total -eq 0) {
        [System.Windows.Forms.MessageBox]::Show("V XML nejsou žádní uživatelé.", "Informace")
        return
    }

    $progressBar.Minimum = 0
    $progressBar.Maximum = $total
    $progressBar.Value   = 0
    Show-Progress $true "Zahájení dávky..."
    $timer.Start()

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
            $ou   = if ($u.OUPath)    { [string]$u.OUPath }    else { $DefaultOUPath }
            $hd   = if ($u.HomeDrive) { [string]$u.HomeDrive } else { $DefaultHomeDrive }
            $pwd  = if ($u.Password)  { [string]$u.Password }  else { $DefaultPassword }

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
            $form.PerformLayout()
        }
    }

    Write-Log "==== Dávka dokončena: OK=$ok, FAIL=$fail ===="
    $timer.Stop()
    Show-Progress $false

    if ($WhatIfMode) {
        [System.Windows.Forms.MessageBox]::Show("WHATIF: Simulace dokončena.`nOK: $ok`nNeúspěšné: $fail`nViz log: $logPath", "Výsledek (WhatIf)")
    } else {
        [System.Windows.Forms.MessageBox]::Show("Dávka dokončena.`nOK: $ok`nNeúspěšné: $fail", "Výsledek")
    }
})

# Zobraz GUI
$form.ShowDialog()

# Fallback úklid
Close-Log