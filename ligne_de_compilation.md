## Modèle de commande HTML

```
pandoc {fichier} -f markdown -t html5 --standalone --toc --toc-depth=6 
--lua-filter=conf/filtre.lua --template=conf/modele.template.html 
--metadata-file=conf/bibliotheque.yaml -o {sortie} --citeproc 
--bibliography=conf/references.yaml --csl=conf/iso690-numeric-fr.csl 
--metadata=link-citations --lua-filter=conf/citations.lua --lua-conf/diagrammes.lua
```

Modèle de commande HTML pour le fichier index.md

```
pandoc {fichier} -f markdown -t html5 --standalone --template=conf/modele-accueil.template.html 
--metadata-file=conf/bibliotheque.yaml --metadata-file=conf/nouveautes.yaml -o {sortie}
```

## Modèle de commande PDF

```
pandoc {fichier} --defaults=conf/defaults-single.yaml -o {sortie}
```

## Modèle de commande WORD

```
pandoc {fichier} --defaults=conf/defaults-docx.yaml --resource-path={dossier} 
--reference-doc=conf/reference.docx -o {sortie}
```