# Configuration systeme du kiosque sur Windows. A lancer UNE FOIS, en administrateur :
#     powershell -ExecutionPolicy Bypass -File .\configurer-windows.ps1
#
# La machine Linux du kiosque etant hors service, ses deux serveurs tournent desormais sur
# ce portable. Ce script remplace ce que faisaient systemd, wpa_supplicant et le pare-feu
# Linux : adresse fixe, ouverture des ports, profil WiFi de l'appareil photo.
#
# Tout est reversible, voir -Annuler en fin de fichier.

param(
    # Adresse que le kiosque doit porter : c'est celle qu'attendent les QR codes et les
    # telephones des invites. La reservation DHCP du routeur Xiaomi vise la carte de
    # l'ancienne machine, elle ne s'applique pas ici -- d'ou l'adresse forcee.
    [string]$AdresseKiosque = "192.168.31.135",
    [string]$Passerelle     = "192.168.31.1",
    [string]$ReseauInvites  = "192.168.31.0/24",
    [string]$ReseauAppareil = "192.168.0.0/24",
    # Reseau du tunnel WireGuard : le site des maries (hebergé sur une VM, hub 10.0.0.1)
    # imprime en poussant les photos vers le serveur d'impression a travers ce tunnel, car
    # il est derriere le NAT du lieu. Sans cette ouverture, ces envois seraient jetes.
    [string]$ReseauVPN      = "10.0.0.0/24",

    # Carte qui porte l'adresse du kiosque, cote invites. C'est la carte interne (Intel),
    # meilleur radio : elle fait face au routeur Xiaomi, ou le dongle USB avait un lien
    # catastrophique (56-66 % de perte, la panne qui a motive ce repli sur Windows).
    [string]$CarteInvites   = "Wi-Fi",

    # Carte qui rejoint l'AP de l'appareil photo : le dongle USB TP-Link, en DHCP (192.168.0.x).
    # Le profil de l'appareil est lie a CETTE carte seulement (voir plus bas) : sans ca, la
    # carte interne pourrait, si Mariage vacille une seconde, basculer sur l'AP Olympus et
    # abandonner les invites. Le dongle sur la courte portee de l'appareil, l'Intel sur Mariage.
    [string]$CarteAppareil  = "Wi-Fi 2",

    # SSID de l'appareil photo. La cle n'est PAS dans ce fichier : les depots sont publics.
    [string]$SsidAppareil   = "E-M10MKII-P-BHLB77178",
    [string]$CleAppareil    = "",

    [switch]$Annuler
)

$ErrorActionPreference = "Stop"

if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Error "A lancer dans une fenetre PowerShell ouverte en tant qu'administrateur."
    exit 1
}

$regles = @(
    @{ Nom = "Kiosque - serveur Olympus (5000/tcp)";   Port = 5000;  Protocole = "TCP"; Depuis = $ReseauInvites },
    # Impression joignable des invites (pastille locale) ET du VPN (le site des maries y
    # pousse les tirages a travers le tunnel WireGuard -- voir $ReseauVPN).
    @{ Nom = "Kiosque - serveur impression (5001/tcp)"; Port = 5001;  Protocole = "TCP"; Depuis = @($ReseauInvites, $ReseauVPN) },
    # Le liveview n'est pas servi par le kiosque : c'est l'appareil photo qui *pousse* du
    # RTP sur ce port. Sans cette regle, le flux est jete par le pare-feu et la visee reste
    # noire, sans le moindre message d'erreur cote serveur.
    @{ Nom = "Kiosque - liveview RTP (40000/udp)";      Port = 40000; Protocole = "UDP"; Depuis = $ReseauAppareil }
)

if ($Annuler) {
    foreach ($r in $regles) {
        Get-NetFirewallRule -DisplayName $r.Nom -ErrorAction SilentlyContinue | Remove-NetFirewallRule
        Write-Host "Regle retiree : $($r.Nom)"
    }
    Write-Host "Retour du $CarteInvites en DHCP..."
    netsh interface ipv4 set address name="$CarteInvites" dhcp | Out-Null
    netsh interface ipv4 set dnsservers name="$CarteInvites" dhcp | Out-Null
    # Metriques rendues automatiques sur les deux cartes.
    Set-NetIPInterface -InterfaceAlias $CarteInvites  -AutomaticMetric Enabled -ErrorAction SilentlyContinue
    Set-NetIPInterface -InterfaceAlias $CarteAppareil -AutomaticMetric Enabled -ErrorAction SilentlyContinue
    Write-Host "Configuration annulee." -ForegroundColor Green
    exit 0
}

# --- 1. Pare-feu ------------------------------------------------------------------------
# Portee limitee aux deux reseaux concernes : le kiosque n'a aucune raison d'etre joignable
# d'ailleurs, et il se retrouvera sur des reseaux inconnus avant et apres l'evenement.
foreach ($r in $regles) {
    Get-NetFirewallRule -DisplayName $r.Nom -ErrorAction SilentlyContinue | Remove-NetFirewallRule
    New-NetFirewallRule -DisplayName $r.Nom -Direction Inbound -Action Allow `
        -Protocol $r.Protocole -LocalPort $r.Port -RemoteAddress $r.Depuis `
        -Profile Any | Out-Null
    Write-Host "Ouvert : $($r.Protocole)/$($r.Port) depuis $($r.Depuis)" -ForegroundColor Green
}

# --- 2. Adresse fixe cote invites --------------------------------------------------------
# Attention : sous Windows l'adresse est attachee a la CARTE, pas au reseau. Tant que cette
# configuration est en place, ce portable portera 192.168.31.135 sur *tout* reseau WiFi qu'il
# rejoindra avec cette carte. Repasser en DHCP apres l'evenement :  .\configurer-windows.ps1 -Annuler
#
# On passe par netsh plutot que New-NetIPAddress : ce dernier echoue (erreur 87, "DefaultGateway
# already exists") tant qu'une passerelle DHCP subsiste sur la carte, alors que netsh remplace
# adresse, masque et passerelle en une seule operation atomique.
$existante = Get-NetIPAddress -InterfaceAlias $CarteInvites -AddressFamily IPv4 -ErrorAction SilentlyContinue
if ($existante.IPAddress -contains $AdresseKiosque -and $existante.PrefixOrigin -contains "Manual") {
    Write-Host "Adresse $AdresseKiosque deja fixee sur '$CarteInvites'." -ForegroundColor Green
} else {
    netsh interface ipv4 set address name="$CarteInvites" static $AdresseKiosque 255.255.255.0 $Passerelle | Out-Null
    netsh interface ipv4 set dnsservers name="$CarteInvites" static $Passerelle primary | Out-Null
    Write-Host "Adresse $AdresseKiosque fixee sur '$CarteInvites'." -ForegroundColor Green
}

# --- 2b. Priorite des cartes -------------------------------------------------------------
# L'AP de l'appareil photo s'annonce comme passerelle (192.168.0.10) en DHCP, avec un metrique
# plus bas que Mariage : sans correction il devient la route par defaut, et l'Internet du PC
# part dans un cul-de-sac (sondages reseau NCSI, horloge, DNS qui echouent par intermittence).
# On force la carte invites prioritaire ; le lien vers l'appareil n'est jamais route par defaut.
Set-NetIPInterface -InterfaceAlias $CarteInvites  -InterfaceMetric 10  -ErrorAction SilentlyContinue
Set-NetIPInterface -InterfaceAlias $CarteAppareil -InterfaceMetric 100 -ErrorAction SilentlyContinue
Write-Host "Priorite reseau : '$CarteInvites' (Mariage) avant '$CarteAppareil' (appareil)." -ForegroundColor Green

# --- 3. Profil WiFi de l'appareil photo ---------------------------------------------------
# L'appareil est lui-meme un point d'acces : il faut un profil enregistre pour que la carte
# s'y raccroche toute seule, y compris apres un redemarrage en pleine soiree.
if (-not $CleAppareil) {
    $CleAppareil = Read-Host "Cle WiFi de l'appareil photo ($SsidAppareil), vide pour passer"
}
if ($CleAppareil) {
    $xml = @"
<?xml version="1.0"?>
<WLANProfile xmlns="http://www.microsoft.com/networking/WLAN/profile/v1">
  <name>$SsidAppareil</name>
  <SSIDConfig><SSID><name>$SsidAppareil</name></SSID></SSIDConfig>
  <connectionType>ESS</connectionType>
  <connectionMode>auto</connectionMode>
  <MSM><security>
    <authEncryption><authentication>WPA2PSK</authentication><encryption>AES</encryption><useOneX>false</useOneX></authEncryption>
    <sharedKey><keyType>passPhrase</keyType><protected>false</protected><keyMaterial>$CleAppareil</keyMaterial></sharedKey>
  </security></MSM>
</WLANProfile>
"@
    # Fichier temporaire : la cle ne doit pas rester sur le disque, encore moins dans le depot.
    $fichier = Join-Path $env:TEMP "profil-appareil-photo.xml"
    Set-Content -Path $fichier -Value $xml -Encoding UTF8
    try {
        # Lie a la carte du dongle SEULEMENT (pas user=all) : la carte interne ne doit jamais
        # connaitre l'AP de l'appareil, sinon elle pourrait l'y rejoindre et lacher Mariage.
        netsh wlan add profile filename="$fichier" interface="$CarteAppareil" user=all | Out-Null
        Write-Host "Profil WiFi '$SsidAppareil' enregistre sur '$CarteAppareil'." -ForegroundColor Green
        # Connexion immediate si l'appareil est allume ; sinon le profil auto s'en chargera
        # des qu'il apparaitra. On ne considere pas l'absence comme une erreur : l'appareil
        # est souvent encore eteint au moment de preparer la machine.
        $vu = (netsh wlan show networks interface="$CarteAppareil" | Select-String -SimpleMatch $SsidAppareil)
        if ($vu) {
            netsh wlan connect name="$SsidAppareil" interface="$CarteAppareil" | Out-Null
            Write-Host "Dongle connecte a '$SsidAppareil'." -ForegroundColor Green
        } else {
            Write-Host "AP '$SsidAppareil' pas encore en portee (appareil eteint ?) : le dongle s'y connectera automatiquement." -ForegroundColor Yellow
        }
    } finally {
        Remove-Item $fichier -Force -ErrorAction SilentlyContinue
    }
}

Write-Host ""
Write-Host "Configuration terminee. Etat des cartes :" -ForegroundColor Cyan
Get-NetIPAddress -AddressFamily IPv4 | Where-Object { $_.IPAddress -notlike "127.*" -and $_.IPAddress -notlike "169.254.*" } |
    Select-Object InterfaceAlias, IPAddress, PrefixOrigin | Format-Table -AutoSize
