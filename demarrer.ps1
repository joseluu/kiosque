# Demarre les deux serveurs du kiosque, chacun dans sa fenetre, et les relance s'ils tombent.
#     powershell -ExecutionPolicy Bypass -File .\demarrer.ps1
#
# Remplace les unites systemd de l'ancienne machine Linux. Deux fenetres separees plutot
# qu'un service en tache de fond : le jour de l'evenement, voir defiler le journal de chaque
# serveur vaut mieux que devoir aller le chercher, et fermer la fenetre suffit a l'arreter.

param(
    # Nom de la file Windows. Le pilote DNP nomme toujours l'imprimante "DP-DS620" au
    # branchement (cote kiosque Linux, CUPS l'appelait "DS620") : on vise donc le nom
    # que Windows cree reellement, sinon le serveur ne trouve pas l'imprimante.
    [string]$Imprimante = "DP-DS620",
    # Format papier, en notation CUPS (points PostScript) : w288h432 = 4x6 pouces = 10x15 cm,
    # soit le rapport 3:2 auquel l'appareil photo est regle. w432h576 pour du 15x20.
    [string]$Media      = "w288h432"
)

$ErrorActionPreference = "Stop"
$racine = Split-Path -Parent $MyInvocation.MyCommand.Path
$python = Join-Path $racine "venv\Scripts\python.exe"

if (-not (Test-Path $python)) {
    Write-Error "Environnement Python absent : $python. Voir README-windows.md."
    exit 1
}

# Un autre programme deja sur ces ports rendrait le kiosque injoignable de facon deroutante :
# la page repondrait, mais ce serait celle de l'autre. Mieux vaut le dire tout de suite.
foreach ($port in 5000, 5001) {
    $occupant = Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue |
        Select-Object -First 1
    if ($occupant) {
        $nom = (Get-Process -Id $occupant.OwningProcess -ErrorAction SilentlyContinue).ProcessName
        Write-Warning "Le port $port est deja ecoute par '$nom' (PID $($occupant.OwningProcess)) sur $($occupant.LocalAddress)."
    }
}

function Demarre($titre, $dossier, $variables) {
    # Boucle de relance : un serveur qui meurt (appareil photo debranche, imprimante qui
    # disparait) doit revenir tout seul, sans intervention. La pause evite de saturer la
    # machine si l'erreur est immediate et permanente.
    $prelude = ($variables.GetEnumerator() | ForEach-Object { "`$env:$($_.Key)='$($_.Value)'" }) -join "; "
    $commande = "$prelude; Set-Location '$dossier'; " +
                "while (`$true) { & '$python' app.py; Write-Host ''; " +
                "Write-Warning 'Serveur arrete, relance dans 5 s (Ctrl+C pour abandonner)'; Start-Sleep 5 }"
    Start-Process powershell -ArgumentList "-NoExit", "-ExecutionPolicy", "Bypass", "-Command", $commande
    Write-Host "Lance : $titre" -ForegroundColor Green
}

Demarre "serveur d'impression (5001)" (Join-Path $racine "serveur-impression") @{
    IMPRIMANTE = $Imprimante
    MEDIA      = $Media
}
Start-Sleep 2
Demarre "serveur Olympus (5000)" (Join-Path $racine "serveur-olympus") @{
    URL_IMPRESSION = "http://127.0.0.1:5001/api/impression"
}

$adresse = (Get-NetIPAddress -AddressFamily IPv4 |
    Where-Object { $_.IPAddress -like "192.168.31.*" } | Select-Object -First 1).IPAddress
Write-Host ""
Write-Host "Prise de vue   : http://$adresse:5000/" -ForegroundColor Cyan
Write-Host "Etat impression: http://$adresse:5001/" -ForegroundColor Cyan
