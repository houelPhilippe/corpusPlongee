-- Les blocs de code Mermaid et PlantUML : leur dessin à la place du code.
--
-- Pandoc ne sait dessiner ni l'un ni l'autre. L'Éditeur Markdown, si : avant
-- de lancer Pandoc, il dessine chaque bloc et range le dessin dans
-- `.veille/diagrammes/<clé>.svg` et `<clé>.png`, à la racine du projet — d'où
-- Pandoc est lancé. La clé est le SHA-1 du moteur et du texte du bloc, lu
-- comme l'application le lit (`src/js/diagrams.js`), précédé de la version
-- des dessins (`VERSION`, la même des deux côtés) : fins de ligne Unix,
-- tabulations développées sur 4 colonnes, blancs de fin retirés.
--
-- Le dessin prend la place du bloc **dans l'habit d'un bloc de code** — le
-- même fond gris : en HTML un `<pre>`, que le gabarit habille comme les
-- autres, le SVG embarqué dedans (une adresse `data:`, rien à copier vers la
-- destination) ; en PDF l'environnement `Shaded` des blocs de code, le PNG
-- dedans ; en Word le style de paragraphe « Source Code ». Les dessins sont
-- rangés sur fond transparent, pour que ce gris paraisse autour d'eux.
--
-- L'alignement est celui des accolades du bloc, l'attribut d'une image :
-- ```` ```mermaid {fig-align="right"} ```` — `left`, `center` ou `right`, le
-- centré à défaut. En Word, il passe par trois styles de paragraphe fondés
-- sur « Source Code » — « Diagramme gauche », « Diagramme centre »,
-- « Diagramme droite » — que porte le `reference.docx` des modèles.
--
-- La taille est celle d'une image, `width`, en pour cent de la largeur du
-- texte : ```` ```mermaid {width="60%"} ````. Sans elle, le dessin garde sa
-- taille propre, bornée à la largeur du texte.
--
-- La légende est celle de Quarto, `fig-cap`, dans les mêmes accolades :
-- ```` ```mermaid {fig-cap="La légende"} ```` — du Markdown, liens compris.
-- Elle va sous le dessin, hors du fond gris, et **centrée sous lui** quel que
-- soit son alignement — sur une largeur égale à la sienne : en HTML une
-- `<figure>` et son `<figcaption>`, en PDF un `\captionof{figure}` numéroté
-- comme la légende d'une image, dans une `minipage` à la largeur du dessin,
-- en Word un paragraphe « Image Caption » centré, retiré du côté libre de ce
-- que le dessin laisse de la largeur du texte (ses liens en champs
-- `HYPERLINK`, qui n'ont pas besoin des relations du document).
--
-- Un bloc sans dessin rangé — compilé hors de l'application, ou dont le
-- dessin a échoué — reste du code, avec un avertissement.

local ENGINES = { mermaid = 'mermaid', plantuml = 'plantuml', puml = 'plantuml', uml = 'plantuml' }

-- Version des dessins, au début de la clé : la changer fait refaire ceux
-- d'avant. 2 : fond transparent.
local VERSION = '2'

-- Largeur du texte d'une page, en pouces, pour borner un dessin en PDF.
local TEXT_WIDTH_IN = 6.3

-- La taille `width="60%"` des accolades, en pour cent (5 à 100), ou nil.
local function percent_of(block)
  local value = tonumber((block.attributes.width or ''):match('^(%d+%.?%d*)%%$'))
  if not value then return nil end
  return math.min(100, math.max(5, math.floor(value + 0.5)))
end

local function engine_of(classes)
  for _, class in ipairs(classes) do
    local name = class:gsub('^[{.]+', ''):gsub('}$', ''):lower()
    if ENGINES[name] then return ENGINES[name] end
  end
  return nil
end

local function expand(line)
  if not line:find('\t', 1, true) then return line end
  local out, col = {}, 0
  for _, code in utf8.codes(line) do
    if code == 9 then
      local n = 4 - (col % 4)
      out[#out + 1] = string.rep(' ', n)
      col = col + n
    else
      out[#out + 1] = utf8.char(code)
      col = col + 1
    end
  end
  return table.concat(out)
end

local function normalize(text)
  text = text:gsub('\r\n?', '\n')
  local lines = {}
  for line in (text .. '\n'):gmatch('(.-)\n') do lines[#lines + 1] = expand(line) end
  return (table.concat(lines, '\n'):gsub('%s+$', ''))
end

local function read(path)
  local file = io.open(path, 'rb')
  if not file then return nil end
  local data = file:read('a')
  file:close()
  return data
end

local function percent(text)
  return (text:gsub('[^%w%-%._~]', function(c) return string.format('%%%02X', c:byte()) end))
end

-- La légende `fig-cap`, lue comme du Markdown : ses éléments en ligne, ou nil.
local function caption_of(block)
  local text = block.attributes['fig-cap']
  if not text or not text:match('%S') then return nil end
  return pandoc.utils.blocks_to_inlines(pandoc.read(text, 'markdown').blocks)
end

local function inline_to(inlines, format)
  return pandoc.write(pandoc.Pandoc({ pandoc.Plain(inlines) }), format):gsub('[ \t\r\n]+$', '')
end

local function xml_escape(text)
  return (text:gsub('&', '&amp;'):gsub('<', '&lt;'):gsub('>', '&gt;'):gsub('"', '&quot;'))
end

-- Les éléments en ligne d'une légende en runs OpenXML : texte, italique,
-- gras, code, liens. Le reste n'en garde que son texte.
local function openxml_runs(inlines, props)
  local out = {}
  local function run(text)
    local rpr = ''
    if props.i or props.b or props.link then
      -- Le lien en bleu souligné, d'une mise en forme directe : le style
      -- « Hyperlink » n'est pas toujours dans le `reference.docx`.
      rpr = '<w:rPr>' .. (props.b and '<w:b/>' or '') .. (props.i and '<w:i/>' or '')
        .. (props.link and '<w:color w:val="0563C1"/><w:u w:val="single"/>' or '') .. '</w:rPr>'
    end
    out[#out + 1] = '<w:r>' .. rpr .. '<w:t xml:space="preserve">' .. xml_escape(text) .. '</w:t></w:r>'
  end
  local function with(extra)
    local p = {}
    for k, v in pairs(props) do p[k] = v end
    for k, v in pairs(extra) do p[k] = v end
    return p
  end
  for _, el in ipairs(inlines) do
    if el.t == 'Str' then run(el.text)
    elseif el.t == 'Space' or el.t == 'SoftBreak' or el.t == 'LineBreak' then run(' ')
    elseif el.t == 'Emph' then out[#out + 1] = openxml_runs(el.content, with({ i = not props.i }))
    elseif el.t == 'Strong' then out[#out + 1] = openxml_runs(el.content, with({ b = true }))
    elseif el.t == 'Link' then
      out[#out + 1] = '<w:fldSimple w:instr="HYPERLINK &quot;' .. xml_escape(el.target) .. '&quot;">'
        .. openxml_runs(el.content, with({ link = true })) .. '</w:fldSimple>'
    else run(pandoc.utils.stringify(el)) end
  end
  return table.concat(out)
end

local ALIGNS = { left = true, center = true, right = true }
local LATEX_ENV = { left = 'flushleft', center = 'center', right = 'flushright' }
local DOCX_STYLE = { left = 'Diagramme gauche', center = 'Diagramme centre', right = 'Diagramme droite' }

function CodeBlock(block)
  local engine = engine_of(block.classes)
  if not engine then return nil end
  local align = block.attributes['fig-align']
  if not ALIGNS[align] then align = 'center' end

  local key = pandoc.utils.sha1(VERSION .. '\n' .. engine .. '\n' .. normalize(block.text))
  local base = pandoc.path.join({ pandoc.system.get_working_directory(), '.veille', 'diagrammes', key })
  local svg = read(base .. '.svg')
  if not svg then
    io.stderr:write('[WARNING] Diagramme ' .. engine .. ' non dessiné : le bloc reste du code.\n')
    return nil
  end

  local caption = caption_of(block)
  local size = percent_of(block)

  if FORMAT:match('html') or FORMAT:match('epub') then
    local id = block.identifier:match('^[%w%-_:.]+$') and (' id="' .. block.identifier .. '"') or ''
    local alt = caption and pandoc.utils.stringify(caption):gsub('&', '&amp;'):gsub('"', '&quot;'):gsub('<', '&lt;') or 'Diagramme'
    local pre = '<pre class="diagramme"' .. (caption and '' or id) .. ' style="text-align: ' .. align .. '; white-space: normal">'
      .. '<img src="data:image/svg+xml,' .. percent(svg) .. '" alt="' .. alt .. '"'
      .. ' style="' .. (size and ('width: ' .. size .. '%; ') or '')
      .. 'max-width: 100%; height: auto; vertical-align: top"></pre>'
    if not caption then return pandoc.RawBlock('html', pre) end
    -- La légende sur la largeur du dessin, posée du même côté que lui : elle
    -- se centre sous lui.
    local width = tonumber(svg:match('<svg[^>]-%swidth="(%d+)'))
    local justify = ({ left = 'flex-start', center = 'center', right = 'flex-end' })[align]
    return pandoc.RawBlock('html',
      '<figure class="diagramme"' .. id .. ' style="margin-left: 0; margin-right: 0">'
        .. pre .. '<figcaption style="display: flex; justify-content: ' .. justify .. '">'
        .. '<span style="' .. (size and ('width: ' .. size .. '%; ')
          or width and ('width: ' .. width .. 'px; ') or '')
        .. 'max-width: 100%; text-align: center">'
        .. inline_to(caption:walk({
          -- Les liens de la légende s'ouvrent dans un nouvel onglet : elle
          -- désigne d'ordinaire l'image du dessin, qu'on regarde à part.
          Link = function(link)
            link.attributes.target = '_blank'
            link.attributes.rel = 'noopener'
            return link
          end,
        }), 'html') .. '</span></figcaption></figure>')
  end

  -- Barres obliques partout : LaTeX lirait l'antislash d'un chemin Windows
  -- comme une commande.
  local png = (base .. '.png'):gsub('\\', '/')
  if not read(png) then
    io.stderr:write('[WARNING] Diagramme ' .. engine .. ' sans PNG : le bloc reste du code.\n')
    return nil
  end

  local attr = pandoc.Attr(block.identifier, { 'diagramme' })
  local latex = FORMAT:match('latex') or FORMAT:match('beamer')
  -- La largeur propre du dessin, celle de son SVG : le PNG est au double,
  -- pour rester net.
  local width = tonumber(svg:match('<svg[^>]-%swidth="(%d+)'))
  -- La part de la largeur du texte que prend le dessin, bornée à toute la
  -- largeur : celle de sa légende.
  -- Une taille dite dans les accolades l'emporte.
  local share = size or (width and math.min(100, math.floor(width / 96 / TEXT_WIDTH_IN * 100 + 0.5))) or 100
  if size then
    -- En LaTeX la part de la largeur du texte ; ailleurs — Word — des
    -- pouces, Pandoc n'y lisant pas les pour cent.
    attr.attributes.width = latex and (size .. '%') or string.format('%.2fin', size / 100 * TEXT_WIDTH_IN)
  elseif width then
    if latex then
      -- Une largeur en pixels déborderait de la page : en LaTeX, la part de
      -- la largeur du texte, bornée à toute la largeur.
      attr.attributes.width = share .. '%'
    else
      attr.attributes.width = width .. 'px'
    end
  end
  local image = pandoc.Para({ pandoc.Image({}, png, '', attr) })

  if latex then
    -- `Shaded` n'existe que si le préambule ou la coloration l'ont défini :
    -- sans lui, le dessin est seulement aligné.
    local out = {
      pandoc.RawBlock('latex', '\\ifcsname Shaded\\endcsname\\begin{Shaded}\\fi\\begin{' .. LATEX_ENV[align] .. '}'),
      image,
      pandoc.RawBlock('latex', '\\end{' .. LATEX_ENV[align] .. '}\\ifcsname Shaded\\endcsname\\end{Shaded}\\fi'),
    }
    if caption then
      -- Hors du fond gris, alignée comme le dessin. `\captionof` est celui
      -- de KOMA-Script (ou du paquet `caption`) ; à défaut, la légende en
      -- italique.
      local text = inline_to(caption, 'latex')
      out[#out + 1] = pandoc.RawBlock('latex',
        '\\begin{' .. LATEX_ENV[align] .. '}\\begin{minipage}{' .. string.format('%.2f', share / 100)
          .. '\\linewidth}\\centering\\ifdefined\\captionof\\captionof{figure}{' .. text
          .. '}\\else\\emph{' .. text .. '}\\fi\\end{minipage}\\end{' .. LATEX_ENV[align] .. '}')
    end
    return out
  end
  if FORMAT:match('docx') then
    local out = { pandoc.Div({ image }, pandoc.Attr('', {}, { ['custom-style'] = DOCX_STYLE[align] })) }
    if caption then
      -- Centrée, et retirée du côté que le dessin laisse libre : la
      -- largeur qui reste est la sienne. En twips, 1440 au pouce.
      local free = math.floor((100 - share) / 100 * TEXT_WIDTH_IN * 1440 + 0.5)
      local ind = ''
      if align == 'right' and free > 0 then ind = '<w:ind w:left="' .. free .. '"/>' end
      if align == 'left' and free > 0 then ind = '<w:ind w:right="' .. free .. '"/>' end
      out[2] = pandoc.RawBlock('openxml',
        '<w:p><w:pPr><w:pStyle w:val="ImageCaption"/>' .. ind .. '<w:jc w:val="center"/></w:pPr>'
          .. openxml_runs(caption, {}) .. '</w:p>')
    end
    return out
  end
  if caption then return { image, pandoc.Para({ pandoc.Emph(caption) }) } end
  return image
end
