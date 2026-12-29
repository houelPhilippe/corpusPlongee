--[[
include-html.lua — filtre pandoc
Remplace un bloc de code de classe "include" par le contenu d'un fichier.

Syntaxe dans le Markdown :

    ```{.include file="globe_embed.html"}
    ```

Options du bloc :
  file="chemin"     fichier à inclure (obligatoire) : cherché relativement au
                    fichier Markdown, puis à la racine du projet (dossier d'où
                    Pandoc est lancé), puis dans le --resource-path
  format="html"     format brut du contenu (par défaut : html)
  fallback="texte"  texte affiché à la place si la sortie n'est pas en HTML

Utilisation :
    pandoc rapport.md -t html5 --standalone --lua-filter=conf/include-html.lua ...
  À placer en premier parmi les --lua-filter : le HTML inclus est alors
  déjà en place quand les autres filtres passent.

  conf/filtre.lua le charge et l'exécute en première passe : toute commande
  qui nomme filtre.lua (HTML, PDF, Word, book) l'a donc sans autre option.
  Le nommer en plus reste sans effet — le bloc est déjà remplacé.
]]

local function dossier_source()
  local f = PANDOC_STATE.input_files[1]
  if f and f ~= "-" then
    return pandoc.path.directory(f)
  end
  return "."
end

local function existe(chemin)
  local h = io.open(chemin, "r")
  if h then h:close() return true end
  return false
end

-- Le fichier inclus : relatif au document d'abord, puis tel quel (la racine
-- du projet, d'où Pandoc est lancé), puis dans chaque dossier du
-- --resource-path. Un document rangé dans un sous-dossier peut ainsi nommer
-- resources/html/… comme celui de la racine.
local function trouver(fichier)
  if pandoc.path.is_absolute(fichier) then return fichier end
  local essais = { pandoc.path.join({ dossier_source(), fichier }), fichier }
  for _, dir in ipairs((PANDOC_STATE and PANDOC_STATE.resource_path) or {}) do
    essais[#essais + 1] = pandoc.path.join({ dir, fichier })
  end
  for _, chemin in ipairs(essais) do
    if existe(chemin) then return chemin end
  end
  return essais[1]
end

local function lire(chemin)
  local h, err = io.open(chemin, "r")
  if not h then return nil, err end
  local texte = h:read("a")
  h:close()
  return texte
end

function CodeBlock(bloc)
  if not bloc.classes:includes("include") then return nil end

  local fichier = bloc.attributes.file
  if not fichier then
    io.stderr:write("[include-html] attribut file= manquant, bloc ignoré\n")
    return nil
  end

  local format_brut = bloc.attributes.format or "html"
  local chemin = trouver(fichier)

  -- Sortie non HTML (PDF, docx…) : texte de remplacement ou rien
  if format_brut == "html" and not FORMAT:match("html") then
    local msg = bloc.attributes.fallback
    if msg then return pandoc.Para({ pandoc.Emph(pandoc.Str(msg)) }) end
    return {}
  end

  local contenu, err = lire(chemin)
  if not contenu then
    io.stderr:write("[include-html] lecture impossible : " .. chemin .. " (" .. tostring(err) .. ")\n")
    return pandoc.Para({ pandoc.Strong(pandoc.Str("Fichier introuvable : " .. fichier)) })
  end

  return pandoc.RawBlock(format_brut, contenu)
end

-- Rendu à qui charge ce fichier par dofile (conf/filtre.lua) ; Pandoc, lui,
-- lit la fonction globale CodeBlock quand on le nomme en --lua-filter.
return { CodeBlock = CodeBlock }
