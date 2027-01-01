# Corpus plongée

Documents, analyses, règles, tests et produits pour la plongée.

Bibliothèque de fiches pour apprendre, réviser et encadrer la plongée. Le site est en ligne sur **<https://diving.phlight.fr>**.

**Version actuelle : 1.1.0** (1er janvier 2027) · [Journal des nouveautés](conf/nouveautes.yaml) · [Évolutions prévues](EVOLUTIONS.md)

## Nouveautés de la version 1.1.0

- **Nouveau document** : certification PA20, les compétences module par module, à imprimer pour réviser et cocher ses acquis.
- **Animations** dans toutes les fiches de savoir-faire (07 à 16, en plus des 05 et 06) et dans la fiche 01 sur l'équipement.
- **Nouvelle présentation** du site, sur ordinateur et téléphone.
- **Réglages** dans une grande fenêtre à quatre rubriques, avec les espacements et l'affichage de l'ascenseur.
- **Sigles** expliqués par des notes de bas de page, lisibles aussi au survol.
- **Connexion obligatoire** avec un code reçu par mail. Les réglages et l'avatar suivent le lecteur d'un appareil à l'autre.
- **Numéro de version cliquable** : il affiche les nouveautés de la version et des précédentes.
- **PDF** de tous les documents, à jour.

Le détail est dans le [journal des nouveautés](conf/nouveautes.yaml).

## Contenu

Le corpus est consacré pour l'instant à la préparation du **PA20** (plongeur autonome à 20 m), première étape du niveau 2 FSGT. Il contient 30 documents, dans l'ordre du livret de certification.

| Partie | Fiches | Sujets |
|---|---|---|
| Parcours | 00 et 00b | Compétences du niveau 2 FSGT dans l'ordre, du PA20 au PE40, et certification PA20 module par module |
| Surface | 01 à 04 | Équipement, mise à l'eau et sortie, immersion, déplacement capelé |
| Savoir-faire | 05 à 16 | Embout, remontée en expirant, flottabilité, masque, signes, air de secours, remontée contrôlée, assistance, autonomie |
| Théorie | 17 à 25 | Pression, barotraumatismes, Archimède, désaturation, prévention des risques, déroulement d'une plongée, matériel, prérogatives, petits fonds |

Les fiches de compétence distinguent ce que demande la FSGT des repères généraux ajoutés pour la pratique.

## Fonctionnalités du site

- Page d'accueil avec une recherche sur toute la bibliothèque.
- Plein écran, conservé quand on passe d'un document à l'autre.
- Sigles expliqués par des notes de bas de page, lisibles aussi au survol.
- Schémas dans les fiches, et animations dans les fiches 01, 05, 06, 07, 08, 09, 10, 11, 12, 13, 14, 15 et 16.
- Fiches en HTML et en PDF.
- Connexion obligatoire du lecteur avec son adresse mail, confirmée par un code reçu par mail, puis mémorisée par le navigateur. Ses réglages de lecture et son avatar sont enregistrés sur le serveur et le suivent d'un appareil à l'autre.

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
