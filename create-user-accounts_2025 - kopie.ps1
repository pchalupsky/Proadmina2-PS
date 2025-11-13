
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$logPath = "$env:USERPROFILE\AD_UserCreation.log"

function Write-Log {
    param ([string]$message)
    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    Add-Content -Path $logPath -Value "$timestamp - $message"
}

$form = New-Object System.Windows.Forms.Form
$form.Text = "Vytvoření AD uživatele"
$form.Size = New-Object System.Drawing.Size(440, 820)
$form.StartPosition = "CenterScreen"

function Add-Field {
    param (
        [string]$labelText,
        [int]$top
    )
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

$progressBar = New-Object System.Windows.Forms.ProgressBar
$progressBar.Top = 700
$progressBar.Left = 10
$progressBar.Width = 400
$progressBar.Style = 'Marquee'
$progressBar.Visible = $false
$form.Controls.Add($progressBar)

$progressLabel = New-Object System.Windows.Forms.Label
$progressLabel.Text = ""
$progressLabel.Top = 670
$progressLabel.Left = 10
$progressLabel.Width = 400
$progressLabel.Visible = $false
$form.Controls.Add($progressLabel)

$statusLabel = New-Object System.Windows.Forms.Label
$statusLabel.Text = ""
$statusLabel.Top = 730
$statusLabel.Left = 10
$statusLabel.Width = 400
$statusLabel.ForeColor = 'DarkBlue'
$statusLabel.Visible = $false
$form.Controls.Add($statusLabel)

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 500
$dotCount = 0
$timer.Add_Tick({
    $dotCount = ($dotCount + 1) % 4
    $progressLabel.Text = "Probíhá zpracování" + "." * $dotCount
})

$loadButton = New-Object System.Windows.Forms.Button
$loadButton.Text = "Načíst ze souboru XML"
$loadButton.Top = 360
$loadButton.Left = 130
$loadButton.Width = 160
$loadButton.Add_Click({
    $openFileDialog = New-Object System.Windows.Forms.OpenFileDialog
    $openFileDialog.Filter = "XML soubory (*.xml)|*.xml"
    $openFileDialog.Title = "Vyber soubor s daty"

    if ($openFileDialog.ShowDialog() -eq "OK") {
        try {
            [xml]$xmlData = [System.IO.File]::ReadAllText($openFileDialog.FileName, [System.Text.Encoding]::UTF8)
            foreach ($key in $fields.Keys) {
                if ($xmlData.UserData.$key) {
                    $fields[$key].Text = $xmlData.UserData.$key
                }
            }
            Write-Log "Načtena data ze souboru: $($openFileDialog.FileName)"
            [System.Windows.Forms.MessageBox]::Show("Data byla načtena ze souboru.")
        } catch {
            [System.Windows.Forms.MessageBox]::Show("Chyba při načítání XML: $_")
            Write-Log "Chyba při načítání XML: $_"
        }
    }
})
$form.Controls.Add($loadButton)

$createButton = New-Object System.Windows.Forms.Button
$createButton.Text = "Vytvořit uživatele"
$createButton.Top = 400
$createButton.Left = 130
$createButton.Width = 160

$createButton.Add_Click({
    $progressBar.Visible = $true
    $progressLabel.Visible = $true
    $statusLabel.Visible = $true
    $statusLabel.Text = "Zahájení procesu..."
    $timer.Start()

    $samAccountName = $fields["Login"].Text
    $givenName = $fields["Jmeno"].Text
    $surname = $fields["Prijmeni"].Text
    $office = $fields["Office"].Text
    $department = $fields["Department"].Text
    $manager = $fields["Manager"].Text
    $email = $fields["Email"].Text
    $serverPath = $fields["Server"].Text
    $description = $fields["Description"].Text
    $company = $fields["Company"].Text
    $groupText = $fields["Skupiny"].Text
    $homeDirectory = "$serverPath\$samAccountName"

    $userPrincipalName = "$samAccountName@cs.mfcr.cz"
    $displayName = "$givenName $surname"
    $name = "$surname $givenName"

    Write-Log "Zahájení procesu pro uživatele $samAccountName"
    $statusLabel.Text = "Kontrola existence uživatele..."

    $existingUserByLogin = Get-ADUser -Filter "SamAccountName -eq '$samAccountName'" -ErrorAction SilentlyContinue
    if ($existingUserByLogin) {
        [System.Windows.Forms.MessageBox]::Show("Uživatel s loginem '$samAccountName' již existuje.", "Varování")
        Write-Log "Uživatel s loginem '$samAccountName' již existuje."
        $progressBar.Visible = $false
        $progressLabel.Visible = $false
        $statusLabel.Visible = $false
        $timer.Stop()
        return
    }

    $existingUserByEmail = Get-ADUser -Filter "EmailAddress -eq '$email'" -ErrorAction SilentlyContinue
    if ($existingUserByEmail) {
        [System.Windows.Forms.MessageBox]::Show("Uživatel s emailem '$email' již existuje.", "Varování")
        Write-Log "Uživatel s emailem '$email' již existuje."
        $progressBar.Visible = $false
        $progressLabel.Visible = $false
        $statusLabel.Visible = $false
        $timer.Stop()
        return
    }

    if (-not (Test-Path $serverPath)) {
        [System.Windows.Forms.MessageBox]::Show("Cesta '$serverPath' není dostupná.", "Chyba")
        Write-Log "Cesta '$serverPath' není dostupná."
        $progressBar.Visible = $false
        $progressLabel.Visible = $false
        $statusLabel.Visible = $false
        $timer.Stop()
        return
    }

    try {
        $statusLabel.Text = "Vytváření uživatele v AD..."
        New-ADUser `
            -SamAccountName $samAccountName `
            -UserPrincipalName $userPrincipalName `
            -Name $name `
            -GivenName $givenName `
            -Surname $surname `
            -DisplayName $displayName `
            -Office $office `
            -Department $department `
            -Manager $manager `
            -HomeDirectory $homeDirectory `
            -HomeDrive "H:" `
            -EmailAddress $email `
            -Description $description `
            -Company $company `
            -Path "OU=CZ520000,OU=CS-Users,DC=cs,DC=mfcr,DC=cz" `
            -AccountPassword (ConvertTo-SecureString "VitejtevCS2025..." -AsPlainText -Force) `
            -Enabled $true

        Write-Log "Uživatel '$samAccountName' byl vytvořen v AD."

        $statusLabel.Text = "Vytváření domovské složky..."
        if (-not (Test-Path $homeDirectory)) {
            New-Item -ItemType Directory -Path $homeDirectory -Force | Out-Null
            Write-Log "Domovská složka '$homeDirectory' byla vytvořena."
        }

        Start-Sleep -Seconds 20

        $statusLabel.Text = "Nastavení oprávnění NTFS..."
        $acl = Get-Acl $homeDirectory
        $identity = "$env:USERDOMAIN\$samAccountName"
        $accessRule = New-Object System.Security.AccessControl.FileSystemAccessRule($identity, "FullControl", "ContainerInherit,ObjectInherit", "None", "Allow")
        $acl.SetAccessRule($accessRule)
        Set-Acl -Path $homeDirectory -AclObject $acl

        Write-Log "Oprávnění NTFS pro '$identity' byla nastavena na '$homeDirectory'."

        $statusLabel.Text = "Přidávání do skupin..."
        $groupList = $groupText -split ";" | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne "" }
        foreach ($groupName in $groupList) {
            $group = Get-ADGroup -Identity $groupName -ErrorAction SilentlyContinue
            if ($group) {
                try {
                    Add-ADGroupMember -Identity $groupName -Members $samAccountName
                    Write-Log "Uživatel '$samAccountName' byl přidán do skupiny '$groupName'."
                } catch {
                    Write-Log "Chyba při přidávání uživatele '$samAccountName' do skupiny '$groupName': $_"
                }
            } else {
                Write-Log "Skupina '$groupName' neexistuje v AD."
                [System.Windows.Forms.MessageBox]::Show("Skupina '$groupName' neexistuje v AD.", "Varování")
            }
        }

        $statusLabel.Text = "Hotovo."
        [System.Windows.Forms.MessageBox]::Show("Uživatel byl úspěšně vytvořen, domovská složka nastavena a skupiny přidány.")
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
$form.Topmost = $true
$form.ShowDialog()
