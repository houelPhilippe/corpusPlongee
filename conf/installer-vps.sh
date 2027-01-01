#!/bin/bash
# Installe le service des comptes lecteurs de diving.phlight.fr.
#     sudo bash installer-vps.sh
# Peut etre relance sans risque, par exemple pour mettre a jour serveur.py.
# La premiere fois, demande la boite mail qui envoie les codes de connexion. Pour
# en changer :  sudo rm /etc/diving-lecteurs/envoi.json  puis relancer ce script.
# Pour l'arreter :  sudo systemctl disable --now diving-lecteurs
# Pour voir les lecteurs :  sudo python3 /opt/diving-lecteurs/serveur.py --liste /var/lib/diving-lecteurs/lecteurs
# Les comptes de l'ancienne base SQLite sont repris au premier demarrage ; elle
# reste a cote, sous le nom lecteurs.db.repris : a effacer apres verification.
set -euo pipefail
SITE=diving.phlight.fr
PORT=8790
NGINX=/etc/nginx/sites-available/$SITE
ICI=$(cd "$(dirname "$0")" && pwd)
[ "$(id -u)" = 0 ] || { echo "A lancer avec sudo."; exit 1; }
[ -f "$NGINX" ] && [ -f "$ICI/serveur.py" ] || { echo "Fichier manquant : $NGINX ou serveur.py"; exit 1; }

ENVOI=/etc/diving-lecteurs/envoi.json
# La boite d'abord : si elle ne s'ouvre pas, rien n'est change sur le site.
if [ ! -f "$ENVOI" ]; then
  python3 "$ICI/serveur.py" --envoi "$ENVOI"
fi

echo "1. Service (un fichier JSON par lecteur dans /var/lib/diving-lecteurs/lecteurs)"
install -D -m 644 "$ICI/serveur.py" /opt/diving-lecteurs/serveur.py
cat > /etc/systemd/system/diving-lecteurs.service <<UNIT
[Unit]
Description=Comptes des lecteurs de $SITE
After=network.target

[Service]
ExecStart=/usr/bin/python3 /opt/diving-lecteurs/serveur.py $PORT /var/www/$SITE /var/lib/diving-lecteurs/lecteurs $SITE %d/envoi.json
LoadCredential=envoi.json:$ENVOI
DynamicUser=yes
StateDirectory=diving-lecteurs
StateDirectoryMode=0700
UMask=0077
ProtectHome=yes
Restart=on-failure
RestartSec=3

[Install]
WantedBy=multi-user.target
UNIT
systemctl daemon-reload
systemctl enable diving-lecteurs
systemctl restart diving-lecteurs
sleep 2
systemctl is-active --quiet diving-lecteurs || { journalctl -u diving-lecteurs -n 20 --no-pager; exit 1; }

echo "2. Nginx transmet /api/lecteurs au service"
ZONE=/etc/nginx/conf.d/diving-lecteurs.conf
RELAIS=/etc/nginx/snippets/diving-lecteurs.conf
SAUVEGARDE=/root/nginx-$SITE-$(date +%Y%m%d-%H%M%S)
mkdir "$SAUVEGARDE"
cp -p "$NGINX" "$SAUVEGARDE/site"
if [ -f "$ZONE" ]; then cp -p "$ZONE" "$SAUVEGARDE/zone"; fi
if [ -f "$RELAIS" ]; then cp -p "$RELAIS" "$SAUVEGARDE/relais"; fi
remettre() { if [ -f "$SAUVEGARDE/$1" ]; then cp -p "$SAUVEGARDE/$1" "$2"; else rm -f "$2"; fi; }
echo 'limit_req_zone $binary_remote_addr zone=diving_lecteurs:1m rate=30r/m;' > "$ZONE"
cat > "$RELAIS" <<CONF
location = /api/lecteurs {
    limit_req zone=diving_lecteurs burst=30 nodelay;
    limit_req_status 429;
    client_max_body_size 40k;
    proxy_pass http://127.0.0.1:$PORT;
    proxy_set_header Host \$host;
}
CONF
# Une seule ligne ajoutee au site, dans le bloc qui sert les pages.
grep -q 'snippets/diving-lecteurs.conf' "$NGINX" || \
  sed -i '0,/^    index index.html;/s||    index index.html;\n    include snippets/diving-lecteurs.conf;|' "$NGINX"
if ! grep -q 'snippets/diving-lecteurs.conf' "$NGINX" || ! nginx -t; then
  remettre site "$NGINX"; remettre zone "$ZONE"; remettre relais "$RELAIS"
  echo "ECHEC : la configuration de Nginx a ete remise comme avant."; exit 1
fi
systemctl reload nginx
sleep 1

echo "3. Verification"
# Lecture d'une adresse qui n'existe pas : 401 prouve que le nouveau service repond, sans rien enregistrer.
CODE=$(curl -s -o /dev/null -w '%{http_code}' -X POST -H "Origin: https://$SITE" -H 'Content-Type: application/json' -d '{"mail":"verification@exemple.invalid","action":"lire"}' "https://$SITE/api/lecteurs" || true)
if [ "$CODE" = 401 ]; then echo "C'est bon : le service de connexion repond sur https://$SITE"
else echo "ATTENTION : reponse inattendue ($CODE). Sauvegarde de Nginx : $SAUVEGARDE"; exit 1; fi
