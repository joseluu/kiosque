# kiosque -- deploiement Windows du kiosque photo

Scripts d'orchestration pour faire tourner le kiosque photo du mariage sur un
**portable Windows**, en secours de la machine Linux d'origine (hors service).

Le kiosque repose sur deux serveurs, chacun dans son propre depot, clones cote a
cote dans ce dossier :

- [`serveur-olympus`](https://github.com/joseluu/serveur-olympus) -- visee en
  direct et prise de vue depuis l'appareil Olympus (port 5000) ;
- [`serveur-impression`](https://github.com/joseluu/serveur-impression) -- envoi
  des tirages a l'imprimante DNP DS620 (port 5001).

## Scripts

### `configurer-windows.ps1` (a lancer une fois, en administrateur)

Remplace ce que faisaient systemd, wpa_supplicant et le pare-feu sous Linux :

- ouvre le pare-feu : 5000/5001 TCP cote invites, 40000 UDP (flux RTP de la
  visee) cote appareil, 5001 aussi depuis le VPN (le site des maries pousse les
  tirages a travers le tunnel WireGuard) ;
- fixe l'adresse `192.168.31.135` sur la carte cote invites ;
- enregistre le profil WiFi de l'appareil photo sur la carte du dongle et l'y
  connecte ;
- donne la priorite reseau a la carte invites (l'AP de l'appareil ne doit jamais
  devenir la route par defaut).

Tout est reversible : `.\configurer-windows.ps1 -Annuler`.

La cle WiFi de l'appareil n'est **pas** dans le script (depot public) : elle se
passe en parametre `-CleAppareil`, ou est demandee au lancement.

### `demarrer.ps1`

Lance les deux serveurs, chacun dans sa fenetre, et les relance s'ils tombent.
Remplace les unites systemd de la machine Linux.

## Note

La visee en direct depend d'un appareil Olympus dont la mise en veille tres
agressive coupe le flux ; en pratique l'usage retenu est l'**impression** des
photos deja prises (poussees par le site des maries via le VPN).
