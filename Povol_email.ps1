#Zajistí uložení aktuálního adresáře se skriptem
$Cesta = Split-Path($MyInvocation.MyCommand.Definition)

#Zdrojový soubor vytvářím zpravidla ze souboru zdroje.xls v němž jsou jednotlivé listy s tabulkami. 
[xml]$Data= get-content($cesta + "\Data.xml") -Encoding UTF8
$radky=$Data.Root

#Napojení se na Exchange server
$Session = New-PSSession -ConfigurationName Microsoft.Exchange -ConnectionUri http://G866021EX173.cs.mfcr.cz/powershell -Authentication Kerberos
Import-PSSession $Session

#Enable-DistributionGroupr -Identity "SUD_CZ52_MDM_Clenove" -Alias "SUD_CZ52_MDM_Clenove" -DisplayName "SUD_CZ52_MDM_Clenove" -PrimarySMTPAddress "CZ52_MDM_Clenove@cs.mfcr.cz"

enable-mailbox -identity "cs\U033812"
enable-mailbox -identity "cs\U033803"
enable-mailbox -identity "cs\U033804"
enable-mailbox -identity "cs\U033805"
#enable-mailbox -identity "cs\letisteCZ520201" -database "CZ520000" -PrimarySmtpAddress "letisteCZ520201@cs.mfcr.cz"
#enable-mailbox -identity "cs\HlidkaCZ520603" -database "CZ520000" -PrimarySmtpAddress "hlidkaCZ520603@cs.mfcr.cz"
#enable-mailbox -identity "cs\MytoCZ520604" -database "CZ520000" -PrimarySmtpAddress "mytoCZ520604@cs.mfcr.cz"
#Add-MailboxPermission -Identity "cs\MytoCZ520604" -User "cs\U028643" -AccessRights FullAccess -InheritanceType All
#Remove-MailboxPermission -Identity "cs\MytoCZ520604" -User "cs\U028643" -AccessRights FullAccess -InheritanceType All

<#
foreach ($uzivatel in $radky.row)
{

  #enable-mailbox  -identity ("cs\" + $Uzivatel.Login)  -database "CZ520000" -PrimarySmtpAddress $Uzivatel.SMTP -EmailAddressPolicyEnabled $True -DomainController R520301DC01V
  enable-mailbox  -identity ("cs\" + $Uzivatel.Login)  -database "CZ520000" 
  #enable-mailbox  -identity "cs\"U033419  -database "CZ520000" -DomainController R520301DC01V

  #set-mailbox -identity $Uzivatel.Login -EmailAddressPolicyEnabled $false
  #enable-mailbox -identity "cs\SUD_pohotovost128.2" -database "CZ520000" -PrimarySmtpAddress "SUD_pohotovost128.2@cs.mfcr.cz"
  #Enable-DistributionGroup -Identity "SU_CZ520200" -PrimarySmtpAddress "SU_CZ520200@cs.mfcr.cz"
  #Enable-DistributionGroup -Identity "SU_CZ520201" -PrimarySmtpAddress "SU_CZ520201@cs.mfcr.cz"
  #Enable-DistributionGroup -Identity "SU_CZ520202" -PrimarySmtpAddress "SU_CZ520202@cs.mfcr.cz"
  #Enable-DistributionGroup -Identity "SU_CZ520203" -PrimarySmtpAddress "SU_CZ520203@cs.mfcr.cz"
}
#>
Exit-PSSession $Session
Remove-PSSession *