# Corpus plongée

Documents, analyses, règles, tests et produits pour la plongée.

Bibliothèque de fiches pour apprendre, réviser et encadrer la plongée. Le site est en ligne sur **<https://diving.phlight.fr>**.

**Version actuelle : 1.0.0** (29 décembre 2026) · [Journal des nouveautés](conf/nouveautes.yaml) · [Évolutions prévues](EVOLUTIONS.md)

## Contenu de la version 1.0.0

Cette première version est consacrée à la préparation du **PA20** (plongeur autonome à 20 m), première étape du niveau 2 FSGT. Elle contient 29 documents, dans l'ordre du livret de certification.

| Partie | Fiches | Sujets |
|---|---|---|
| Parcours | 00 | Compétences du niveau 2 FSGT dans l'ordre, du PA20 au PE40 |
| Surface | 01 à 04 | Équipement, mise à l'eau et sortie, immersion, déplacement capelé |
| Savoir-faire | 05 à 16 | Embout, remontée en expirant, flottabilité, masque, signes, air de secours, remontée contrôlée, assistance, autonomie |
| Théorie | 17 à 25 | Pression, barotraumatismes, Archimède, désaturation, prévention des risques, déroulement d'une plongée, matériel, prérogatives, petits fonds |

Les fiches de compétence distinguent ce que demande la FSGT des repères généraux ajoutés pour la pratique.

## Fonctionnalités du site

- Page d'accueil avec une recherche sur toute la bibliothèque.
- Plein écran, conservé quand on passe d'un document à l'autre.
- Sigles expliqués au survol ou au toucher.
- Schémas dans les fiches, et animations dans les fiches 05 et 06.
- Fiches en HTML et en PDF.
- Connexion du lecteur avec son adresse mail, mémorisée par le navigateur, et avatar à personnaliser.

## Organisation du dépôt

| Dossier | Contenu |
|---|---|
| `niveau2/` | Texte des fiches, en Markdown |
| `resources/` | Schémas, animations et PDF |
| `conf/` | Gabarits, filtres Pandoc, références et service de connexion |
| `target/` | Site généré, tel qu'il est mis en ligne |

Les commandes de génération sont dans [ligne_de_compilation.md](ligne_de_compilation.md). Sous Windows, `Ouvrir-la-liseuse.bat` ouvre le site en local. Le modèle Word `conf/reference.docx` n'est pas fourni : la commande pour en créer un est dans `conf/defaults-docx.yaml`.

Les adresses des lecteurs ne sont ni dans ce dépôt ni dans le site publié.

## Sources et avertissement

Les fiches s'appuient sur les manuels et livrets de la commission plongée de la FSGT. Ces documents ne sont pas copiés ici : leurs liens officiels sont dans [conf/references.yaml](conf/references.yaml).

Ce corpus est une aide à la révision. Il ne remplace ni les manuels officiels, ni la formation avec un encadrant.
