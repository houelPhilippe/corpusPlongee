#!/bin/bash
# Installe le service des comptes lecteurs de diving.phlight.fr.
#     sudo bash installer-vps.sh
# Peut etre relance sans risque, par exemple pour mettre a jour serveur.py.
# Pour l'arreter :  sudo systemctl disable --now diving-lecteurs
# Pour voir les lecteurs :  sudo python3 /opt/diving-lecteurs/serveur.py --liste /var/lib/diving-lecteurs/lecteurs.db
set -euo pipefail
SITE=diving.phlight.fr
PORT=8790
NGINX=/etc/nginx/sites-available/$SITE
ICI=$(cd "$(dirname "$0")" && pwd)
[ "$(id -u)" = 0 ] || { echo "A lancer avec sudo."; exit 1; }
[ -f "$NGINX" ] && [ -f "$ICI/serveur.py" ] || { echo "Fichier manquant : $NGINX ou serveur.py"; exit 1; }

echo "1. Service (base : /var/lib/diving-lecteurs/lecteurs.db)"
install -D -m 644 "$ICI/serveur.py" /opt/diving-lecteurs/serveur.py
cat > /etc/systemd/system/diving-lecteurs.service <<UNIT
[Unit]
Description=Comptes des lecteurs de $SITE
After=network.target

[Service]
ExecStart=/usr/bin/python3 /opt/diving-lecteurs/serveur.py $PORT /var/www/$SITE /var/lib/diving-lecteurs/lecteurs.db $SITE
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
SAUVEGARDE=/root/nginx-$SITE-$(date +%Y%m%d-%H%M%S).conf
cp -p "$NGINX" "$SAUVEGARDE"
echo 'limit_req_zone $binary_remote_addr zone=diving_lecteurs:1m rate=10r/m;' > /etc/nginx/conf.d/diving-lecteurs.conf
cat > /etc/nginx/snippets/diving-lecteurs.conf <<CONF
location = /api/lecteurs {
    limit_req zone=diving_lecteurs burst=20 nodelay;
    limit_req_status 429;
    client_max_body_size 2k;
    proxy_pass http://127.0.0.1:$PORT;
    proxy_set_header Host \$host;
}
CONF
# Une seule ligne ajoutee au site, dans le bloc qui sert les pages.
grep -q 'snippets/diving-lecteurs.conf' "$NGINX" || \
  sed -i '0,/^    index index.html;/s||    index index.html;\n    include snippets/diving-lecteurs.conf;|' "$NGINX"
if ! grep -q 'snippets/diving-lecteurs.conf' "$NGINX" || ! nginx -t; then
  cp -p "$SAUVEGARDE" "$NGINX"
  rm -f /etc/nginx/conf.d/diving-lecteurs.conf /etc/nginx/snippets/diving-lecteurs.conf
  echo "ECHEC : la configuration de Nginx a ete remise comme avant."; exit 1
fi
systemctl reload nginx
sleep 1

echo "3. Verification"
# Demande volontairement incorrecte : 400 prouve que le service repond, sans rien enregistrer.
CODE=$(curl -s -o /dev/null -w '%{http_code}' -X POST -H "Origin: https://$SITE" -H 'Content-Type: application/json' -d '{}' "https://$SITE/api/lecteurs" || true)
if [ "$CODE" = 400 ]; then echo "C'est bon : le service de connexion repond sur https://$SITE"
else echo "ATTENTION : reponse inattendue ($CODE). Sauvegarde de Nginx : $SAUVEGARDE"; exit 1; fi
