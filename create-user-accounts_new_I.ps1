#Skript zalozi uzivatele v AD, nastavi pozadovane parametry. Aktivace uctu v Exchange se musi provest dodatecne - po te, co se objevi ucet v Exchange

#Funkce zbaví řetězec diakritiky - staženo z internetu
function RemoveDiacritics {
	param ($s)
	
	$s = $s.Normalize([System.Text.NormalizationForm]::FormD);
	$sb = "";
	
	for ($i = 0; $i -lt $s.Length; $i++)
	{
		if ([System.Globalization.CharUnicodeInfo]::GetUnicodeCategory($s[$i]) -ne    [System.Globalization.UnicodeCategory]::NonSpacingMark)
		{
		$sb += $s[$i] ;
		}
	}
	return $sb;
}

#Zajistí uložení aktuálního adresáře se skriptem
$Cesta = Split-Path($MyInvocation.MyCommand.Definition)

#Zdrojový soubor vytvářím zpravidla ze souboru zdroje.xls v němž jsou jednotlivé listy s tabulkami. 
[xml]$Data= get-content($cesta + "\Data.xml") -Encoding UTF8
$radky=$Data.Root

foreach ($uzivatel in $radky.row) {
  #$password = Get-Content ($cesta + "\heslo.txt") | ConvertTo-SecureString
  #$password1 = 'VitejtevCS2020' | ConvertTo-SecureString -AsPlainText -Force | ConvertFrom-SecureString
  $heslo = Get-Content ($cesta + "\password.txt") | ConvertTo-SecureString
  $container = $uzivatel.Umisteni
  $upn = $uzivatel.Login + "@cs.mfcr.cz"
  $homeDir = "\\" + $uzivatel.Server + "\Home\" + (RemoveDiacritics ( $uzivatel.Prijmeni + $uzivatel.Jmeno.Substring(0,1)))
  $prikaz = "cacls"
  $parametr2 = $uzivatel.Login + ":F"

  write-host $uzivatel.Login;
  Remove-Variable 'user'
  $user = Get-ADUser $uzivatel.Login -Server G866017DC186
  if ($user)
  {
    write-host "######Uzivatel uz existuje!########"
  }
  else
  {
    #Vytvoření účtu a nastavení atributů
    new-aduser -name $uzivatel.Login -UserPrincipalName $upn -DisplayName ($uzivatel.Prijmeni + " " + $uzivatel.Jmeno) -samAccountName $uzivatel.Login `
     -givenName $uzivatel.Jmeno -Surname $uzivatel.Prijmeni -description $uzivatel.Description -company $uzivatel.company -Department $uzivatel.Department `
     -Office $uzivatel.Office -Path $container -AccountPassword $heslo -ChangePasswordAtLogon $True -Manager $uzivatel.Nadrizeny -Server G866017DC188
     set-aduser -Identity $uzivatel.login -EmailAddress $uzivatel.SMTP -HomeDrive H: -HomeDirectory $HomeDir -Server G866017DC188 -Enabled $True 
	md $homeDir
	& $prikaz $homeDir /E /G $parametr2
  }
}