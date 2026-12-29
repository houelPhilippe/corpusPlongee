"""Serveur de la liseuse : les pages du site, et le compte des lecteurs.

    python serveur.py PORT DOSSIER_DU_SITE [BASE] [NOM_DU_SITE]
    python serveur.py --liste [BASE]        affiche les lecteurs enregistres

En local, il est lance par Ouvrir-la-liseuse.bat. Sur le VPS, il ecoute
toujours sur 127.0.0.1 : c'est le serveur web du site qui lui transmet les
adresses en /api/, et NOM_DU_SITE vaut alors diving.phlight.fr.
N'utilise que la bibliotheque standard de Python.

POST /api/lecteurs
    {"mail": "...", "accord": true ou false}   cree le compte s'il n'existe
                          pas, et note si le lecteur accepte les mails
    {"mail": "...", "supprimer": true}         efface le compte
Reponse : 204 (fait), 400 (demande incorrecte), 503 (base indisponible).
Elle ne dit jamais si une adresse etait deja connue.

Base SQLite, par defaut  donnees/lecteurs.db, HORS du dossier publie : aucune
adresse web ne permet de la lire. N'ecrire qu'aux lecteurs dont accord_mails
vaut 1. L'adresse saisie n'est pas verifiee.
"""
import json
import os
import re
import sqlite3
import sys
from contextlib import closing
from datetime import datetime
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlsplit

ADRESSE = "127.0.0.1"
PROJET = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BASE = os.path.join(PROJET, "donnees", "lecteurs.db")
# Commence par une lettre ou un chiffre : un tableur lirait « = » comme une formule.
MAIL = re.compile(r"[a-z0-9][a-z0-9.!#$%&'*+/=?^_`{|}~-]*@(?:[a-z0-9-]+\.)+[a-z]{2,}", re.I)
TABLE = """
CREATE TABLE IF NOT EXISTS lecteurs (
    id             INTEGER PRIMARY KEY,
    mail           TEXT NOT NULL UNIQUE COLLATE NOCASE,
    date_creation  TEXT NOT NULL,              -- 2026-12-29
    heure_creation TEXT NOT NULL,              -- 21:45:10
    accord_mails   INTEGER NOT NULL DEFAULT 0, -- 1 : accepte de recevoir des mails
    accord_le      TEXT                        -- date et heure de cet accord
)"""


def maintenant():
    """Heure de Paris ; a defaut (Windows sans tzdata), heure de l'ordinateur."""
    try:
        from zoneinfo import ZoneInfo
        return datetime.now(ZoneInfo("Europe/Paris"))
    except (ImportError, KeyError):
        return datetime.now()


class Lecteurs:
    def __init__(self, fichier):
        self.fichier = fichier
        os.makedirs(os.path.dirname(fichier), exist_ok=True)
        with closing(self._ouvrir()) as base, base:
            base.execute(TABLE)

    def _ouvrir(self):
        return sqlite3.connect(self.fichier, timeout=5)

    def enregistrer(self, mail, accord):
        t = maintenant()
        date, heure = t.strftime("%Y-%m-%d"), t.strftime("%H:%M:%S")
        with closing(self._ouvrir()) as base, base:
            base.execute(
                "INSERT INTO lecteurs (mail, date_creation, heure_creation) VALUES (?, ?, ?)"
                " ON CONFLICT (mail) DO NOTHING", (mail, date, heure))
            base.execute(
                "UPDATE lecteurs SET accord_mails = ?, accord_le = ? WHERE mail = ? AND accord_mails <> ?",
                (int(accord), date + " " + heure if accord else None, mail, int(accord)))

    def supprimer(self, mail):
        with closing(self._ouvrir()) as base, base:
            base.execute("DELETE FROM lecteurs WHERE mail = ?", (mail,))

    def liste(self):
        with closing(self._ouvrir()) as base:
            return base.execute("SELECT mail, date_creation, heure_creation, accord_mails"
                                " FROM lecteurs ORDER BY id").fetchall()


class Liseuse(SimpleHTTPRequestHandler):
    def __init__(self, *args, lecteurs, hotes, **kwargs):
        self.lecteurs, self.hotes = lecteurs, hotes
        super().__init__(*args, **kwargs)

    def do_POST(self):
        self.close_connection = True
        self.send_response(self._compte())
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", "0")
        self.send_header("Connection", "close")
        self.end_headers()

    def _compte(self):
        if self.path != "/api/lecteurs":
            return 404
        # Seules les pages de ce site peuvent creer ou effacer un compte.
        hote = self.headers.get("Host", "")
        if hote.rsplit(":", 1)[0] not in self.hotes:
            return 403
        if urlsplit(self.headers.get("Origin", "")).netloc != hote:
            return 403
        if self.headers.get_content_type() != "application/json":
            return 415
        try:
            taille = int(self.headers.get("Content-Length", ""))
            if not 0 < taille <= 2000:
                return 400
            demande = json.loads(self.rfile.read(taille))
            mail = demande["mail"].strip()
            supprimer, accord = demande.get("supprimer") is True, demande.get("accord")
        except (ValueError, KeyError, TypeError, AttributeError):
            return 400
        if len(mail) > 254 or not MAIL.fullmatch(mail):
            return 400
        if not supprimer and not isinstance(accord, bool):
            return 400
        try:
            if supprimer:
                self.lecteurs.supprimer(mail)
            else:
                self.lecteurs.enregistrer(mail, accord)
        except sqlite3.Error as e:
            self.log_error("base des lecteurs indisponible : %s", e)
            return 503
        return 204


def main():
    args = sys.argv[1:]
    if args and args[0] == "--liste":
        for mail, date, heure, accord in Lecteurs(os.path.abspath((args[1:] or [BASE])[0])).liste():
            print(date, heure, "mails : oui" if accord else "mails : non", mail, sep="  ")
        return
    if not 2 <= len(args) <= 4:
        sys.exit(__doc__)
    port, site = int(args[0]), os.path.abspath(args[1])
    fichier = os.path.abspath(args[2] if len(args) > 2 else BASE)
    hotes = {ADRESSE, "localhost", *args[3:]}
    if os.path.normcase(fichier).startswith(os.path.normcase(os.path.join(site, ""))):
        sys.exit("ERREUR : la base des lecteurs serait dans le dossier publie.")
    traite = partial(Liseuse, directory=site, lecteurs=Lecteurs(fichier), hotes=hotes)
    print("  Base des lecteurs :", fichier, flush=True)
    with ThreadingHTTPServer((ADRESSE, port), traite) as serveur:
        try:
            serveur.serve_forever()
        except KeyboardInterrupt:
            pass


if __name__ == "__main__":
    main()
