Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

# Cesta k log souboru
$logPath = "$env:USERPROFILE\AD_UserCreation.log"

function Write-Log {
    param ([string]$message)
    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    Add-Content -Path $logPath -Value "$timestamp - $message"
}

# Vytvoření formuláře
$form = New-Object System.Windows.Forms.Form
$form.Text = "Vytvoření AD uživatele"
$form.Size = New-Object System.Drawing.Size(420, 680)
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
    $textbox.Width = 200
    $form.Controls.Add($textbox)

    return $textbox
}

# Přidání polí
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
}

# Tlačítko pro vytvoření uživatele
$button = New-Object System.Windows.Forms.Button
$button.Text = "Vytvořit uživatele"
$button.Top = 330
$button.Left = 150
$button.Width = 120

$button.Add_Click({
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
    $homeDirectory = "$serverPath\$samAccountName"

    $userPrincipalName = "$samAccountName@cs.mfcr.cz"
    $displayName = "$surname $givenName"
    $name = "$surname $givenName"

    Write-Log "Zahájení procesu pro uživatele $samAccountName"

    # Kontrola existence podle loginu
    $existingUserByLogin = Get-ADUser -Filter "SamAccountName -eq '$samAccountName'" -ErrorAction SilentlyContinue
    if ($existingUserByLogin) {
        [System.Windows.Forms.MessageBox]::Show("Uživatel s loginem '$samAccountName' již existuje.", "Varování")
        Write-Log "Uživatel s loginem '$samAccountName' již existuje."
        return
    }

    # Kontrola existence podle emailu
    $existingUserByEmail = Get-ADUser -Filter "EmailAddress -eq '$email'" -ErrorAction SilentlyContinue
    if ($existingUserByEmail) {
        [System.Windows.Forms.MessageBox]::Show("Uživatel s emailem '$email' již existuje.", "Varování")
        Write-Log "Uživatel s emailem '$email' již existuje."
        return
    }

    # Kontrola dostupnosti UNC cesty
    if (-not (Test-Path $serverPath)) {
        [System.Windows.Forms.MessageBox]::Show("Cesta '$serverPath' není dostupná.", "Chyba")
        Write-Log "Cesta '$serverPath' není dostupná."
        return
    }

    try {
        # Vytvoření uživatele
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
            -AccountPassword (ConvertTo-SecureString "DočasnéHeslo123!" -AsPlainText -Force) `
            -Enabled $true

        Write-Log "Uživatel '$samAccountName' byl vytvořen v AD."

        # Vytvoření domovské složky
        if (-not (Test-Path $homeDirectory)) {
            New-Item -ItemType Directory -Path $homeDirectory -Force | Out-Null
            Write-Log "Domovská složka '$homeDirectory' byla vytvořena."
        }

        # Nastavení oprávnění
        $acl = Get-Acl $homeDirectory
        $identity = "$env:USERDOMAIN\$samAccountName"
        $accessRule = New-Object System.Security.AccessControl.FileSystemAccessRule($identity, "FullControl", "ContainerInherit,ObjectInherit", "None", "Allow")
        $acl.SetAccessRule($accessRule)
        Set-Acl -Path $homeDirectory -AclObject $acl

        Write-Log "Oprávnění NTFS pro '$identity' byla nastavena na '$homeDirectory'."

        [System.Windows.Forms.MessageBox]::Show("Uživatel byl úspěšně vytvořen a domovská složka nastavena.")
    } catch {
        [System.Windows.Forms.MessageBox]::Show("Chyba: $_", "Chyba")
        Write-Log "Chyba při vytváření uživatele nebo složky: $_"
    }
})

$form.Controls.Add($button)
$form.Topmost = $true
$form.ShowDialog()