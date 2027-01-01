-- citations.lua — les appels bibliographiques, après --citeproc.
--
-- Lancé par l'Éditeur Markdown juste après --citeproc, quand le projet règle un
-- fichier des références : il voit donc les appels déjà mis en forme — le lien
-- « [1] » vers l'entrée #ref-bernard2018 de la bibliographie.
--
-- En HTML, l'appel montre la clé de chaque référence et son repère, à la place
-- de son numéro : « [@bernard2018, p. 50] » ; la bulle du gabarit donne
-- l'entrée complète. Il est réécrit entier, d'après les références citées :
-- le style regroupe trois numéros consécutifs en « [2–4] », et remplacer les
-- numéros un à un y perdrait la référence du milieu.
--
-- Chaque référence y est un lien : vers son champ URL quand elle en a un —
-- une adresse web, ou un chemin **relatif à la racine du projet**
-- (resources/pdf/…) —, sinon vers son entrée de la bibliographie. Un chemin
-- relatif est recalé sur le dossier du document : filesLOT08/X.md devient
-- filesLOT08/X.html, d'où resources/… se dit ../resources/…. Les adresses de
-- la bibliographie (« Disponible à l'adresse : … ») le sont de même. Le lien
-- porte data-ref="ref-<clé>" : la bulle du gabarit y lit quelle entrée montrer.
-- Un lien vers un PDF s'ouvre dans un nouvel onglet, comme la « Version PDF »
-- de la page : on ne quitte pas le document qu'on lisait. Une référence peut
-- en décider elle-même par son champ link-target — « _blank » pour un nouvel
-- onglet, « _self » pour le même —, que l'Éditeur Markdown écrit d'après le
-- choix « Ouverture » du formulaire ; le style CSL l'ignore.
--
-- En Word, il donne à chaque lien d'appel une info-bulle : la référence
-- complète, que Word montre au survol. Pandoc n'écrit pas d'info-bulle d'après
-- le titre d'un lien ; le lien est donc réécrit en OpenXML, son texte restant
-- du texte Pandoc, au style « Hyperlink » du modèle de document.
--
-- Le PDF garde l'appel numérique tel que le style l'écrit.

local html = FORMAT:match('html') ~= nil
local docx = FORMAT == 'docx'

if not html and not docx then
  return {}
end

-- ------------------------------------------------------------------ HTML

-- L'adresse de chaque référence, par clé : celles du fichier des références,
-- que --bibliography a mis dans les métadonnées.
local function known(doc)
  local out = {}
  for _, ref in ipairs(pandoc.utils.references(doc)) do
    if ref.id then
      out[ref.id] = {
        url = ref.URL and pandoc.utils.stringify(ref.URL) or nil,
        target = ref['link-target'] and pandoc.utils.stringify(ref['link-target']) or nil,
      }
    end
  end
  return out
end

-- Autant de « ../ » que le document compilé a de dossiers au-dessus de lui :
-- la page produite reprend son chemin sous la destination.
local UP = (function()
  local input = PANDOC_STATE.input_files[1] or ''
  local dir = pandoc.path.directory(pandoc.path.normalize(input))
  if dir == '' or dir == '.' then
    return ''
  end
  return string.rep('../', #pandoc.path.split(dir))
end)()

-- Une adresse, telle que la page la suit. Une adresse web, absolue ou vers une
-- ancre reste telle quelle ; un chemin relatif au projet est recalé sur le
-- dossier du document, et ses caractères que le navigateur couperait sont
-- encodés — un nom de PDF porte volontiers des espaces.
local function resolve(url)
  if url:match('^%a[%w+.-]*:') or url:match('^/') or url:match('^#') then
    return url
  end
  local path = url:gsub('^%./', '')
  path = path:gsub('[ %%()\"<>]', function(c) return string.format('%%%02X', c:byte()) end)
  return UP .. path
end

-- Un PDF s'ouvre dans un nouvel onglet, comme les autres PDF des pages — à
-- moins que la référence n'en dise autrement : « _blank » ouvre tout lien dans
-- un nouvel onglet, « _self » garde même un PDF dans l'onglet courant.
local function newtab(link, choice)
  if choice == '_self' then
    return link
  end
  local path = link.target:gsub('[?#].*$', '')
  if choice == '_blank' or path:lower():match('%.pdf$') then
    link.attributes.target = '_blank'
    link.attributes.rel = 'noopener'
  end
  return link
end

-- Un appel réécrit : [préfixe @clé repère ; …], chaque référence liée à son
-- entrée de la bibliographie.
local function rewrite(cite, refs)
  local out = pandoc.Inlines({ pandoc.Str('[') })
  for i, c in ipairs(cite.citations) do
    if i > 1 then
      out:extend({ pandoc.Str(';'), pandoc.Space() })
    end
    if #c.prefix > 0 then
      out:extend(c.prefix)
      out:insert(pandoc.Space())
    end
    local ref = refs[c.id] or {}
    local label = pandoc.Inlines({ pandoc.Span(pandoc.Inlines('@' .. c.id), { class = 'cite-key' }) })
    local target = ref.url and ref.url ~= '' and resolve(ref.url) or ('#ref-' .. c.id)
    out:insert(newtab(pandoc.Link(label, target, '', { ['data-ref'] = 'ref-' .. c.id }), ref.target))
    if #c.suffix > 0 then
      out:extend(c.suffix)
    end
  end
  out:insert(pandoc.Str(']'))
  return out
end

-- ------------------------------------------------------------------ Word

-- Word tronque une info-bulle trop longue ; on coupe avant lui, proprement.
local MAX = 250

local function escape(text)
  return (text:gsub('&', '&amp;'):gsub('<', '&lt;'):gsub('>', '&gt;'):gsub('"', '&quot;'))
end

local function shorten(text)
  text = text:gsub('[ \t\r\n]+', ' '):gsub('^ ', ''):gsub(' $', '')
  if utf8.len(text) and utf8.len(text) > MAX then
    text = text:sub(1, utf8.offset(text, MAX) - 1) .. '…'
  end
  return text
end

local function tooltips(doc)
  -- Le texte de chaque entrée de la bibliographie, par identifiant.
  local entries = {}
  doc:walk({
    Div = function(div)
      if div.identifier:match('^ref%-') then
        entries[div.identifier] = shorten(pandoc.utils.stringify(div))
      end
    end,
  })
  if next(entries) == nil then
    return nil
  end

  local function link(el)
    local id = el.target:match('^#(ref%-.+)$')
    local tip = id and entries[id]
    if not tip then
      return nil
    end
    return {
      pandoc.RawInline('openxml', string.format(
        '<w:hyperlink w:anchor="%s" w:tooltip="%s" w:history="1">', escape(id), escape(tip))),
      pandoc.Span(el.content, { ['custom-style'] = 'Hyperlink' }),
      pandoc.RawInline('openxml', '</w:hyperlink>'),
    }
  end

  return doc:walk({
    Cite = function(cite)
      cite.content = cite.content:walk({ Link = link })
      return cite
    end,
  })
end

function Pandoc(doc)
  if docx then
    return tooltips(doc)
  end
  local refs = known(doc)
  -- Les adresses relatives au projet que la bibliographie affiche.
  -- La valeur est le choix d'ouverture de la référence, ou false.
  local urls = {}
  for _, ref in pairs(refs) do
    if ref.url then
      urls[ref.url] = ref.target or false
    end
  end
  return doc:walk({
    Cite = function(cite)
      cite.content = rewrite(cite, refs)
      return cite
    end,
    Div = function(div)
      if div.identifier ~= 'refs' then
        return nil
      end
      return div:walk({
        Link = function(link)
          -- citeproc prend un chemin relatif pour une adresse sans protocole,
          -- et lui ajoute « https:// » : on retrouve le chemin d'origine.
          local url = link.target:gsub('^https?://', '')
          if urls[link.target] ~= nil then
            url = link.target
          elseif urls[url] == nil then
            return nil
          end
          link.target = resolve(url)
          return newtab(link, urls[url] or nil)
        end,
      })
    end,
  })
end
