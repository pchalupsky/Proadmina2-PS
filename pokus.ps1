function Get-ClenySkupiny {
    param (
        [Parameter(Mandatory = $true)]
        [string]$NazevSkupiny
    )

    # Načtení členů skupiny
    $cleni = Get-ADGroupMember -Identity $NazevSkupiny -Recursive | Where-Object { $_.objectClass -eq 'user' }

    # Výpis informací o uživatelích
    foreach ($clen in $cleni) {
        $uzivatel = Get-ADUser -Identity $clen.SamAccountName -Properties GivenName, Surname, SamAccountName
        [PSCustomObject]@{
            Jmeno            = $uzivatel.GivenName
            Prijmeni         = $uzivatel.Surname
            PrihlasovaciJmeno = $uzivatel.SamAccountName
        }
    }
}
