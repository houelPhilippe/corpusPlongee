"""Serveur de la liseuse : les pages du site, et le compte des lecteurs.

    python serveur.py PORT DOSSIER_DU_SITE [DOSSIER_DES_LECTEURS NOM_DU_SITE ENVOI]
    python serveur.py --liste [DOSSIER_DES_LECTEURS]     affiche les lecteurs
    python serveur.py --envoi [ENVOI]                    regle la boite mail d'envoi

En local, il est lance par Ouvrir-la-liseuse.bat. Sur le VPS, il ecoute
toujours sur 127.0.0.1 : c'est le serveur web du site qui lui transmet les
demandes en /api/, et NOM_DU_SITE vaut alors diving.phlight.fr.
N'utilise que la bibliotheque standard de Python.

ENVOI est le fichier JSON de la boite qui envoie les codes de connexion, par
defaut  donnees/envoi.json . Il contient un mot de passe : ne jamais le publier.
En local, s'il n'existe pas, aucun mail ne part : le code s'affiche dans cette
fenetre.

Un fichier JSON par lecteur, par defaut dans  donnees/lecteurs/ , HORS du
dossier publie : aucune adresse web ne permet de les lire. N'ecrire qu'aux
lecteurs dont accord_mails vaut true.

Connexion : le lecteur donne son adresse, y recoit un code, et le saisit. Son
navigateur garde alors un jeton (cookie illisible par les pages) ; le fichier du
lecteur n'en garde que l'empreinte. Sans ce jeton, rien n'est rendu ni modifie.

POST /api/lecteurs  {"mail": "...", "action": "...", ...}
    code          envoie un code a cette adresse
    confirmer     "code" ; cree le compte s'il n'existe pas ; "accord": true note
                  que le lecteur accepte les mails (false ne retire pas un accord)
  et, avec le jeton :
    lire          rend ce que le navigateur doit connaitre du compte
    changer       "accord" ou "avatar" et "reglages"
    deconnexion   oublie ce navigateur
    supprimer     efface le fichier du lecteur
Reponses : 200 avec du JSON, 204 (fait), 400 (demande incorrecte), 409 (page et service de versions differentes), 401 (pas
connecte), 422 (code faux ou perime), 429 (trop de codes demandes), 502 (mail
non parti), 503 (ecriture impossible). Aucune ne dit si une adresse est connue.
"""
import getpass
import hashlib
import hmac
import json
import os
import re
import secrets
import smtplib
import socket
import sqlite3
import ssl
import sys
import threading
import time
from contextlib import closing
from datetime import datetime
from email.message import EmailMessage
from email.utils import formataddr, formatdate, make_msgid
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlsplit

ADRESSE = "127.0.0.1"
PROJET = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DOSSIER = os.path.join(PROJET, "donnees", "lecteurs")
ENVOI = os.path.join(PROJET, "donnees", "envoi.json")
TAILLE_MAX = 40000
COOKIE = "lecteur"
SESSIONS_MAX = 20            # navigateurs connectes par lecteur ; au-dela, le plus ancien est oublie
CODE_DUREE = 15 * 60         # secondes
CODE_ESSAIS = 5              # essais par code
CODES_PAR_ADRESSE = 5        # par heure
CODES_EN_TOUT = 40           # par heure, toutes adresses confondues : protege la boite d'envoi
# Commence par une lettre ou un chiffre : un tableur lirait « = » comme une formule.
MAIL = re.compile(r"[a-z0-9][a-z0-9.!#$%&'*+/=?^_`{|}~-]*@(?:[a-z0-9-]+\.)+[a-z]{2,}", re.I | re.A)


def maintenant():
    """Heure de Paris ; a defaut (Windows sans tzdata), heure de l'ordinateur."""
    try:
        from zoneinfo import ZoneInfo
        return datetime.now(ZoneInfo("Europe/Paris"))
    except (ImportError, KeyError):
        return datetime.now()


PHOTO = re.compile(r"data:image/jpeg;base64,[A-Za-z0-9+/=]{1,30000}")


def avatar_valide(a):
    return (isinstance(a, dict) and set(a) == {"dessin", "couleur", "photo"}
            and all(isinstance(v, str) for v in a.values())
            and len(a["dessin"]) <= 20 and len(a["couleur"]) <= 20
            and (not a["photo"] or PHOTO.fullmatch(a["photo"]) is not None))


def reglages_valides(r):
    """Les trois reglages memorises par les pages, tels quels ; null : non touche."""
    return (isinstance(r, dict) and set(r) == {"settings", "espacements", "ascenseur"}
            and all(r[k] is None or isinstance(r[k], dict) for k in ("settings", "espacements"))
            and r["ascenseur"] in (None, "hide"))


class TropDeCodes(Exception):
    pass


class Codes:
    """Codes de connexion en attente, en memoire : un redemarrage les annule."""

    def __init__(self, envoyer):
        self.envoyer = envoyer
        self.verrou = threading.Lock()
        self.attente = {}   # adresse -> [code, heure limite, essais restants]
        self.envois = []    # [heure, adresse] de la derniere heure

    def demander(self, mail):
        cle, t = mail.lower(), time.monotonic()
        with self.verrou:
            self.envois = [e for e in self.envois if t - e[0] < 3600]
            self.attente = {k: v for k, v in self.attente.items() if v[1] > t}
            if len(self.envois) >= CODES_EN_TOUT or sum(e[1] == cle for e in self.envois) >= CODES_PAR_ADRESSE:
                raise TropDeCodes
            code = "%06d" % secrets.randbelow(1000000)
            self.envois.append([t, cle])
            self.attente[cle] = [code, t + CODE_DUREE, CODE_ESSAIS]
        self.envoyer(mail, code)

    def verifier(self, mail, code):
        cle = mail.lower()
        with self.verrou:
            a = self.attente.get(cle)
            if a is None or a[1] < time.monotonic() or a[2] <= 0:
                return False
            a[2] -= 1
            if not hmac.compare_digest(a[0].encode(), code.encode()):
                return False
            del self.attente[cle]
            return True


def ouvrir_boite(envoi):
    contexte = ssl.create_default_context()
    if envoi["port"] == 465:
        boite = smtplib.SMTP_SSL(envoi["serveur"], 465, timeout=15, context=contexte)
    else:
        boite = smtplib.SMTP(envoi["serveur"], envoi["port"], timeout=15)
        boite.starttls(context=contexte)
    try:
        boite.login(envoi["adresse"], envoi["mot_de_passe"])
    except Exception:
        boite.close()
        raise
    return boite


def envoyer_code(envoi, site, mail, code):
    m = EmailMessage()
    m["Subject"] = "%s : votre code de connexion au Corpus plongée" % code
    m["From"] = formataddr(("Corpus plongée", envoi["adresse"]))
    m["To"] = mail
    m["Date"] = formatdate(localtime=True)
    m["Message-ID"] = make_msgid(domain=envoi["adresse"].split("@")[1])
    m["Auto-Submitted"] = "auto-generated"
    m.set_content(
        "Bonjour,\n\nVotre code de connexion au Corpus plongée (%s) est :\n\n    %s\n\n"
        "Saisissez-le dans la page où vous l'avez demandé. Il est valable %d minutes.\n\n"
        "Si vous n'avez rien demandé, ignorez ce message et ne donnez ce code à personne :\n"
        "sans lui, personne ne peut se connecter avec votre adresse.\n" % (site, code, CODE_DUREE // 60))
    with ouvrir_boite(envoi) as boite:
        boite.send_message(m)


def afficher_code(mail, code):
    print("\n  >>> Code de connexion pour %s : %s\n" % (mail, code), flush=True)


def regler_envoi(fichier):
    """Demande la boite d'envoi, verifie qu'elle s'ouvre, et l'enregistre."""
    print("Boite mail qui enverra les codes de connexion.")
    envoi = {"serveur": input("  Serveur d'envoi [smtp.hostinger.com] : ").strip() or "smtp.hostinger.com",
             "port": int(input("  Port [465] : ").strip() or 465),
             "adresse": input("  Adresse de la boite : ").strip(),
             "mot_de_passe": getpass.getpass("  Mot de passe de la boite (rien ne s'affiche) : ")}
    if not MAIL.fullmatch(envoi["adresse"]):
        sys.exit("Cette adresse n'est pas valide.")
    try:
        ouvrir_boite(envoi).quit()
    except (OSError, smtplib.SMTPException) as e:
        sys.exit("La boite ne s'ouvre pas, rien n'a ete enregistre : %s" % e)
    os.makedirs(os.path.dirname(fichier), exist_ok=True)
    # Lisible par son seul proprietaire, des sa creation.
    with open(os.open(fichier, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w", encoding="utf-8") as f:
        json.dump(envoi, f, ensure_ascii=False, indent=2)
    print("  La boite s'ouvre. Enregistre dans", fichier)


def empreinte_jeton(jeton):
    return hashlib.sha256(jeton.encode()).hexdigest()


class Lecteurs:
    def __init__(self, dossier):
        self.dossier = dossier
        self.verrou = threading.Lock()

    def preparer(self):
        os.makedirs(self.dossier, exist_ok=True)
        self._reprendre_base()

    def _reprendre_base(self):
        """Une seule fois : reprend les comptes de l'ancienne base SQLite."""
        base = self.dossier + ".db"
        if not os.path.exists(base):
            return
        with closing(sqlite3.connect(base)) as b:
            lignes = b.execute("SELECT mail, date_creation, heure_creation, accord_mails, accord_le"
                               " FROM lecteurs ORDER BY id").fetchall()
        for mail, date, heure, accord, accord_le in lignes:
            if not os.path.exists(self._fichier(mail)):
                self._ecrire({"mail": mail, "date_creation": date, "heure_creation": heure,
                              "accord_mails": bool(accord), "accord_le": accord_le})
        os.replace(base, base + ".repris")
        print("  Comptes repris de l'ancienne base :", len(lignes), flush=True)

    def _fichier(self, mail):
        cle = mail.lower()
        lisible = re.sub(r"[^a-z0-9.-]", "_", cle)[:80]
        empreinte = hashlib.sha256(cle.encode()).hexdigest()[:16]
        return os.path.join(self.dossier, "lecteur-%s-%s.json" % (lisible, empreinte))

    def _lire(self, mail):
        try:
            with open(self._fichier(mail), encoding="utf-8") as f:
                return json.load(f)
        except FileNotFoundError:
            return None

    def _ecrire(self, lecteur):
        fichier = self._fichier(lecteur["mail"])
        with open(fichier + ".tmp", "w", encoding="utf-8") as f:
            json.dump(lecteur, f, ensure_ascii=False, indent=2)
        os.replace(fichier + ".tmp", fichier)

    @staticmethod
    def _public(lecteur):
        return {"accord": lecteur["accord_mails"], "avatar": lecteur.get("avatar"),
                "reglages": lecteur.get("reglages"), "version": lecteur.get("version", 0)}

    @staticmethod
    def _noter_accord(lecteur, accord):
        if lecteur["accord_mails"] != accord:
            lecteur["accord_mails"] = accord
            lecteur["accord_le"] = maintenant().strftime("%Y-%m-%d %H:%M:%S") if accord else None

    def connexion(self, mail, accord):
        """L'adresse vient d'etre verifiee. Rend le jeton du navigateur et le compte."""
        jeton, t = secrets.token_urlsafe(32), maintenant()
        with self.verrou:
            lecteur = self._lire(mail) or {
                "mail": mail, "date_creation": t.strftime("%Y-%m-%d"),
                "heure_creation": t.strftime("%H:%M:%S"), "accord_mails": False, "accord_le": None}
            if accord:
                self._noter_accord(lecteur, True)
            lecteur["sessions"] = (lecteur.get("sessions", []) + [empreinte_jeton(jeton)])[-SESSIONS_MAX:]
            self._ecrire(lecteur)
            return jeton, self._public(lecteur)

    def _connecte(self, mail, jeton):
        lecteur = self._lire(mail) if jeton else None
        return lecteur if lecteur and empreinte_jeton(jeton) in lecteur.get("sessions", []) else None

    def lire(self, mail, jeton):
        with self.verrou:
            lecteur = self._connecte(mail, jeton)
            return lecteur and self._public(lecteur)

    def changer(self, mail, jeton, accord=None, avatar=None, reglages=None):
        with self.verrou:
            lecteur = self._connecte(mail, jeton)
            if lecteur is None:
                return None
            if accord is not None:
                self._noter_accord(lecteur, accord)
            if avatar is not None:
                lecteur["avatar"] = avatar
            if reglages is not None:
                lecteur["reglages"] = reglages
                # Change a chaque enregistrement : un autre appareil voit ainsi qu'il est en retard.
                lecteur["version"] = max(lecteur.get("version", 0) + 1, int(time.time() * 1000))
            self._ecrire(lecteur)
            return {"version": lecteur.get("version", 0)}

    def deconnexion(self, mail, jeton):
        with self.verrou:
            lecteur = self._connecte(mail, jeton)
            if lecteur:
                lecteur["sessions"].remove(empreinte_jeton(jeton))
                self._ecrire(lecteur)

    def supprimer(self, mail, jeton):
        with self.verrou:
            if self._connecte(mail, jeton) is None:
                return False
            os.remove(self._fichier(mail))
            return True

    def tous(self):
        lecteurs = []
        for nom in os.listdir(self.dossier):
            if nom.endswith(".json"):
                with open(os.path.join(self.dossier, nom), encoding="utf-8") as f:
                    lecteurs.append(json.load(f))
        return sorted(lecteurs, key=lambda l: (l["date_creation"], l["heure_creation"]))


class Liseuse(SimpleHTTPRequestHandler):
    def __init__(self, *args, lecteurs, codes, hotes, essai, **kwargs):
        self.lecteurs, self.codes, self.hotes, self.essai = lecteurs, codes, hotes, essai
        super().__init__(*args, **kwargs)

    def end_headers(self):
        # Apres une compilation, le navigateur doit reprendre la nouvelle page.
        if self.command != "POST":
            self.send_header("Cache-Control", "no-cache")
        super().end_headers()

    def do_POST(self):
        self.close_connection = True
        self.cookie = None
        code, reponse = self._compte()
        corps = b"" if reponse is None else json.dumps(reponse, ensure_ascii=False).encode()
        self.send_response(code)
        self.send_header("Cache-Control", "no-store")
        if self.cookie is not None:
            self.send_header("Set-Cookie", self.cookie)
        if corps:
            self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(corps)))
        self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.write(corps)

    def _jeton(self):
        for morceau in self.headers.get("Cookie", "").split(";"):
            nom, _, valeur = morceau.strip().partition("=")
            if nom == COOKIE:
                return valeur
        return ""

    def _poser_jeton(self, jeton):
        """Un peu plus d'un an, la limite des navigateurs ; un jeton vide l'efface."""
        self.cookie = "%s=%s; Path=/api/; HttpOnly; SameSite=Strict; Max-Age=%d%s" % (
            COOKIE, jeton, 400 * 86400 if jeton else 0, "" if self._en_local() else "; Secure")

    def _en_local(self):
        return self.headers.get("Host", "").rsplit(":", 1)[0] in (ADRESSE, "localhost")

    def _compte(self):
        if self.path != "/api/lecteurs":
            return 404, None
        # Seules les pages de ce site peuvent toucher aux comptes.
        hote = self.headers.get("Host", "")
        if hote.rsplit(":", 1)[0] not in self.hotes:
            return 403, None
        if urlsplit(self.headers.get("Origin", "")).netloc != hote:
            return 403, None
        if self.headers.get_content_type() != "application/json":
            return 415, None
        try:
            taille = int(self.headers.get("Content-Length", ""))
            if not 0 < taille <= TAILLE_MAX:
                return 400, None
            demande = json.loads(self.rfile.read(taille))
            mail, action = demande["mail"].strip(), demande.get("action")
        except (ValueError, KeyError, TypeError, AttributeError, RecursionError):
            return 400, None
        if len(mail) > 254 or not MAIL.fullmatch(mail):
            return 400, None
        accord, avatar, reglages = (demande.get(k) for k in ("accord", "avatar", "reglages"))
        if not (accord is None or isinstance(accord, bool)) \
                or not (avatar is None or avatar_valide(avatar)) \
                or not (reglages is None or reglages_valides(reglages)):
            return 400, None
        try:
            if action == "code":
                self.codes.demander(mail)
                return 200, {"essai": self.essai}
            if action == "confirmer":
                code = demande.get("code")
                if not isinstance(code, str) or not self.codes.verifier(mail, code):
                    return 422, None
                jeton, reponse = self.lecteurs.connexion(mail, accord is True)
                self._poser_jeton(jeton)
                return 200, reponse
            jeton = self._jeton()
            if action == "deconnexion":
                self.lecteurs.deconnexion(mail, jeton)
                self._poser_jeton("")
                return 204, None
            if action == "supprimer":
                if not self.lecteurs.supprimer(mail, jeton):
                    return 401, None
                self._poser_jeton("")
                return 204, None
            if action == "lire":
                reponse = self.lecteurs.lire(mail, jeton)
            elif action == "changer":
                reponse = self.lecteurs.changer(mail, jeton, accord, avatar, reglages)
            else:
                return 409, None  # page d'une autre version que ce service
            return (401, None) if reponse is None else (200, reponse)
        except TropDeCodes:
            return 429, None
        except smtplib.SMTPRecipientsRefused:
            return 400, None
        except (smtplib.SMTPException, ssl.SSLError, ConnectionError, TimeoutError) as e:
            self.log_error("mail non parti : %s", e)
            return 502, None
        except (OSError, ValueError, KeyError) as e:
            self.log_error("fichier du lecteur indisponible : %s", e)
            return 503, None


class Serveur(ThreadingHTTPServer):
    # Windows laisse deux programmes ecouter sur le meme port, et l'ancien garde
    # les demandes : on exige donc d'y etre seul.
    if os.name == "nt":
        allow_reuse_address = False

        def server_bind(self):
            self.socket.setsockopt(socket.SOL_SOCKET, socket.SO_EXCLUSIVEADDRUSE, 1)
            super().server_bind()


def ouvrir_serveur(port, traite):
    try:
        return Serveur((ADRESSE, port), traite)
    except OSError as e:
        print("\n  ERREUR : le port %d est deja pris (%s)." % (port, e))
        print("  Un autre serveur tourne encore : fermez toutes les autres fenetres noires, puis relancez.")
        if sys.stdin.isatty():
            input("  Entree pour fermer cette fenetre. ")
        sys.exit(1)


def main():
    args = sys.argv[1:]
    if args and args[0] == "--liste":
        for l in Lecteurs(os.path.abspath((args[1:] or [DOSSIER])[0])).tous():
            print(l["date_creation"], l["heure_creation"],
                  "mails : oui" if l["accord_mails"] else "mails : non", l["mail"], sep="  ")
        return
    if args and args[0] == "--envoi":
        regler_envoi(os.path.abspath((args[1:] or [ENVOI])[0]))
        return
    if len(args) not in (2, 5):
        sys.exit(__doc__)
    port, site = int(args[0]), os.path.abspath(args[1])
    dossier = os.path.abspath(args[2] if args[2:] else DOSSIER)
    fichier_envoi = args[4] if args[4:] else ENVOI
    hotes = {ADRESSE, "localhost", *args[3:4]}
    if os.path.normcase(dossier).startswith(os.path.normcase(os.path.join(site, ""))):
        sys.exit("ERREUR : les fichiers des lecteurs seraient dans le dossier publie.")
    essai = not args[4:] and not os.path.exists(fichier_envoi)
    if essai:
        envoyer = afficher_code
    else:
        with open(fichier_envoi, encoding="utf-8") as f:
            envoyer = partial(envoyer_code, json.load(f), args[3] if args[3:] else "test local")
    lecteurs = Lecteurs(dossier)
    traite = partial(Liseuse, directory=site, lecteurs=lecteurs, codes=Codes(envoyer),
                     hotes=hotes, essai=essai)
    with ouvrir_serveur(port, traite) as serveur:
        lecteurs.preparer()
        print("  Fichiers des lecteurs :", dossier, flush=True)
        if essai:
            print("  Codes de connexion : affiches ici, aucun mail ne part.", flush=True)
        try:
            serveur.serve_forever()
        except KeyboardInterrupt:
            pass


if __name__ == "__main__":
    main()
