-- Guild Bank Watch - Briques de l'interface
--
-- Tout est dessiné avec des aplats de couleur et nos propres polices : aucun modèle
-- d'interface Blizzard (ils changent d'une version du jeu à l'autre).
-- La liste ne crée que les lignes visibles : 100 000 lignes défilent comme 20.

local ADDON, ns = ...
local W = {}
ns.W = W
local Tr, TrQuiet, Tf = ns.Tr, ns.TrQuiet, ns.Tf

local C = {
    bg     = { 0.051, 0.059, 0.074, 0.97 },
    bar    = { 0.071, 0.080, 0.098, 1 },
    panel  = { 0.090, 0.100, 0.122, 1 },
    input  = { 0.035, 0.040, 0.052, 1 },
    btn    = { 1, 1, 1, 0.055 },
    zebra  = { 1, 1, 1, 0.022 },
    hover  = { 1, 1, 1, 0.065 },
    line   = { 1, 1, 1, 0.075 },
    text   = { 0.91, 0.92, 0.94, 1 },
    muted  = { 0.58, 0.61, 0.67, 1 },
    faint  = { 0.40, 0.43, 0.49, 1 },
    accent = { 0.87, 0.71, 0.38, 1 },
    green  = { 0.42, 0.80, 0.55, 1 },
    red    = { 0.94, 0.44, 0.44, 1 },
    orange = { 0.97, 0.64, 0.32, 1 },
    blue   = { 0.50, 0.69, 0.96, 1 },
    lottery = { 1, 0.86, 0.24, 1 },       -- un don d'or fait pendant un jackpot (l'historique, 2.19.2)
    -- les couleurs que le thème Doré change (dans le thème Simple, celles de toujours)
    repair = { 0.97, 0.64, 0.32, 1 },     -- l'action Réparation
    tabBuy = { 0.50, 0.69, 0.96, 1 },     -- l'action Achat d'onglet
    edge   = { 1, 1, 1, 0.075 },          -- le bord de la recherche
    focus  = { 0.87, 0.71, 0.38, 0.55 },  -- le bord de la recherche quand on y tape
    track  = { 1, 1, 1, 0.03 },           -- la barre de défilement
    thumb  = { 1, 1, 1, 0.16 },
    menuEdge = { 1, 1, 1, 0.12 },
    -- le thème Simple : un bord fin autour des boutons, des filtres, des cartes et des panneaux (2.13.0)
    btnEdge = { 1, 1, 1, 0.11 },          -- un bouton, un filtre
    btnEdgeHot = { 1, 1, 1, 0.26 },       -- au survol
    cardEdge = { 1, 1, 1, 0.07 },         -- une carte, un panneau
    -- le polish du thème Simple (2.18.1)
    sheen = { 1, 1, 1, 0.045 },           -- le reflet d'un pixel sous le bord du haut d'une carte, de l'en-tête
    mark = { 0.87, 0.71, 0.38, 0.85 },    -- le trait doré à gauche de la ligne survolée
    wash = { 0.87, 0.71, 0.38, 0.065 },   -- le voile doré derrière l'onglet ouvert
    washHot = { 1, 1, 1, 0.03 },          -- le voile d'un onglet survolé
    thumbHot = { 1, 1, 1, 0.30 },         -- la barre de défilement survolée
}
W.C = C

-- le thème Simple poli (3.1) : boutons remplis d'un dégradé et bordés d'un liseré doux, le doré des
-- choix allumés, les fonds groupés des filtres
local P = {
    btnTop = { 1, 1, 1, 0.075 }, btnBottom = { 1, 1, 1, 0.045 },
    btnEdge = { 1, 1, 1, 0.085 }, btnEdgeHot = { 1, 1, 1, 0.20 },
    goldFill = { 0.87, 0.71, 0.38, 0.17 }, goldEdge = { 0.87, 0.71, 0.38, 0.38 }, goldHot = { 0.87, 0.71, 0.38, 0.62 },
    group = { 1, 1, 1, 0.04 }, groupEdge = { 1, 1, 1, 0.05 },
    chipHot = { 1, 1, 1, 0.05 },
}
W.P = P
W.CARD_TOP, W.CARD_BOTTOM = { 0.102, 0.114, 0.137, 1 }, { 0.086, 0.098, 0.118, 1 }
W.CARD_HOT_TOP, W.CARD_HOT_BOTTOM = { 0.132, 0.144, 0.170, 1 }, { 0.112, 0.124, 0.148, 1 }

-- faux tant que Shapes.lua n'est pas chargé (un jeu qui n'a pas redémarré depuis la mise à jour ne
-- charge pas un fichier nouveau) ; Shapes.lua le remplace
function W.Poli() return false end

-- ---------------------------------------------------------------------------
-- Polices
-- ---------------------------------------------------------------------------
local LATIN = { enUS = true, enGB = true, frFR = true, deDE = true, esES = true, esMX = true,
    itIT = true, ptBR = true }
local locale = GetLocale and GetLocale() or "enUS"
local HEAD = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
local BODY = LATIN[locale] and "Fonts\\ARIALN.TTF" or HEAD
W.HEAD, W.BODY = HEAD, BODY

local function MakeFont(name, path, size)
    local f = CreateFont(name)
    f:SetFont(path, size, "")
    f:SetShadowOffset(1, -1)
    f:SetShadowColor(0, 0, 0, 0.75)
    return f
end

W.F = {
    body  = MakeFont("GBWFontBody", BODY, 13),
    small = MakeFont("GBWFontSmall", BODY, 11),
    tiny  = MakeFont("GBWFontTiny", BODY, 10),
    num   = MakeFont("GBWFontNum", BODY, 20),
    head  = MakeFont("GBWFontHead", HEAD, 12),
    title = MakeFont("GBWFontTitle", HEAD, 16),
    name  = MakeFont("GBWFontName", HEAD, 18),
    -- celles du thème Doré seulement (onglets du bas, titres et chiffres des cartes)
    tab   = MakeFont("GBWFontTab", HEAD, 14),
    label = MakeFont("GBWFontLabel", HEAD, 12),
    card  = MakeFont("GBWFontCard", HEAD, 15),
    mid   = MakeFont("GBWFontMid", BODY, 15),
}
local F = W.F

-- ---------------------------------------------------------------------------
-- Formes de base
-- ---------------------------------------------------------------------------
function W.Rect(parent, c, layer, sub)
    local t = parent:CreateTexture(nil, layer or "BACKGROUND", nil, sub)
    t:SetColorTexture(c[1], c[2], c[3], c[4] or 1)
    return t
end

function W.Paint(tex, c)
    tex:SetColorTexture(c[1], c[2], c[3], c[4] or 1)
end

function W.Border(f, c, layer)
    -- (thème Simple poli : un liseré d'exactement un pixel, coins carrés ; les cadres arrondis passent
    -- par W.Panel)
    if W.Poli and W.Poli() then
        return W.Sh.Box(f, { r = 0, edge = c, edgeLayer = layer or "BORDER" }).edge
    end
    local b = {}
    local function edge(p1, p2, w, h)
        local t = W.Rect(f, c, layer or "BORDER")
        t:SetPoint(p1); t:SetPoint(p2)
        if w then t:SetWidth(w) else t:SetHeight(h) end
        b[#b + 1] = t
    end
    edge("TOPLEFT", "TOPRIGHT", nil, 1)
    edge("BOTTOMLEFT", "BOTTOMRIGHT", nil, 1)
    edge("TOPLEFT", "BOTTOMLEFT", 1, nil)
    edge("TOPRIGHT", "BOTTOMRIGHT", 1, nil)
    function b:SetColor(col) for i = 1, 4 do W.Paint(self[i], col) end end
    -- (2.18.1) thème Simple : une carte ou un panneau (son bord est C.cardEdge) a un reflet clair d'un
    -- pixel sous son bord du haut
    if c == C.cardEdge and not W.dore then
        b.sheen = W.Rect(f, C.sheen, layer or "BORDER", 1)
        b.sheen:SetPoint("TOPLEFT", 1, -1)
        b.sheen:SetPoint("TOPRIGHT", -1, -1)
        b.sheen:SetHeight(1)
    end
    return b
end

function W.Line(parent, c, layer)
    if W.Poli and W.Poli() then return W.Sh.Line(parent, c or C.line, layer or "BORDER") end
    local t = W.Rect(parent, c or C.line, layer or "BORDER")
    t:SetHeight(1)
    return t
end

-- Un fond et son liseré. Thème Simple poli : un rectangle aux coins arrondis (rayon r) ; sinon, comme
-- avant, un aplat sur tout le cadre et W.Border. Rend le fond, le liseré (nil sans edge) et la forme.
-- o : layer, sub, corners, inset, at (voir Shapes.lua).
function W.Panel(host, fill, edge, r, o)
    o = o or {}
    if W.Poli and W.Poli() then
        local b = W.Sh.Box(host, { r = r or 6, fill = fill, edge = edge, layer = o.layer, sub = o.sub,
            corners = o.corners, inset = o.inset, at = o.at })
        return b.fill, edge and b.edge or nil, b
    end
    local bg
    if fill then
        bg = W.Rect(host, fill, o.layer, o.sub)
        bg:SetAllPoints()
    end
    return bg, edge and W.Border(host, edge) or nil
end

-- le fond d'un bouton du thème Simple poli : doré (allumé) ou le dégradé de repos
function W.PaintButton(b, on)
    if on then b.bg:SetColor(P.goldFill) else b.bg:Shade(P.btnTop, P.btnBottom) end
    b.rest = on and P.goldEdge or P.btnEdge
    b.hot = on and P.goldHot or P.btnEdgeHot
    if b.edge then b.edge:SetColor(b.rest) end
end

function W.Text(parent, font, c, justify, layer)
    local fs = parent:CreateFontString(nil, layer or "OVERLAY")
    fs:SetFontObject(font or F.body)
    if c then fs:SetTextColor(c[1], c[2], c[3], c[4] or 1) end
    fs:SetJustifyH(justify or "LEFT")
    fs:SetWordWrap(false)
    return fs
end

function W.Color(fs, c)
    fs:SetTextColor(c[1], c[2], c[3], c[4] or 1)
end

function W.Hex(c)
    return string.format("|cff%02x%02x%02x", math.floor(c[1] * 255), math.floor(c[2] * 255), math.floor(c[3] * 255))
end

-- En majuscules, lettres accentuées comprises (string.upper ne connaît que les lettres sans accent :
-- « déposé » donnait « DéPOSé »).
function W.Upper(s)
    s = s:upper()
    s = s:gsub("\195([\160-\190])", function(b)
        local n = b:byte()
        if n ~= 183 then return "\195" .. string.char(n - 32) end   -- 183 : le signe de division
    end)
    return (s:gsub("\197\147", "\197\146"))
end

-- ---------------------------------------------------------------------------
-- Les textes fixes, relus quand la langue change (2.13.0)
-- ---------------------------------------------------------------------------
-- Un texte posé une fois pour toutes à la construction (un titre, une étiquette) passe par W.Label :
-- il est traduit, puis retenu. Au changement de langue (ns.SetLang), W.Relabel le remet dans la
-- nouvelle langue, s'il est encore à l'écran tel qu'il a été posé : un texte que le code a changé
-- depuis (une valeur, un compte) est remis par le rafraîchissement de sa vue.
-- Les boutons (W.Button, W.Choice, W.Chip), les onglets (W.NavTab), le texte d'attente de la
-- recherche et les infobulles (W.Tip) traduisent eux-mêmes ce qu'on leur donne.
local fixed = {}      -- { objet, clé, contexte, mise en forme, texte montré, sorte }
-- fn : une mise en forme après la traduction (W.Upper) ; ctx : le contexte de la traduction (ns.Tr)
function W.Label(fs, key, fn, ctx)
    local text = Tr(key, ctx)
    if fn then text = fn(text) end
    fs:SetText(text)
    fixed[#fixed + 1] = { fs, key, ctx, fn, text, "text" }
    return fs
end

local function Remember(b, key, ctx)
    fixed[#fixed + 1] = { b, key, ctx, nil, b.label:GetText(), "button" }
end

function W.Relabel()
    for _, e in ipairs(fixed) do
        local obj, kind = e[1], e[6]
        local text = Tr(e[2], e[3])
        if e[4] then text = e[4](text) end
        if kind == "button" then
            if obj.label:GetText() == e[5] then obj:SetLabel(text); e[5] = obj.label:GetText() end
        elseif kind == "nav" then
            obj:SetLabel(obj.key, obj.count)
        elseif obj:GetText() == e[5] then
            obj:SetText(text)
            e[5] = text
        end
    end
end

-- Le nombre décide du singulier : en français 0 et 1 (« 0 objet »), en anglais 1 seulement (« 0 items »).
function W.One(n) if ns.Lang() == "en" then return n == 1 end return n <= 1 end
-- « 3 objets » : le nombre groupé, puis le mot dans la langue choisie (deux clés, le singulier et le pluriel)
function W.Plural(n, one, many) return W.Group(n) .. " " .. Tr(W.One(n) and one or many) end

-- ---------------------------------------------------------------------------
-- Infobulle
-- ---------------------------------------------------------------------------
function W.Tip(owner, lines, anchor)
    if not GameTooltip then return end
    GameTooltip:SetOwner(owner, anchor or "ANCHOR_RIGHT")
    if type(lines) == "function" then
        lines(GameTooltip)
    else
        GameTooltip:SetText(TrQuiet(lines[1]), 1, 1, 1)
        for i = 2, #lines do GameTooltip:AddLine(TrQuiet(lines[i]), 0.80, 0.82, 0.86, true) end
    end
    GameTooltip:Show()
end

function W.Untip(owner)
    if GameTooltip and (not GameTooltip.IsOwned or GameTooltip:IsOwned(owner)) then GameTooltip:Hide() end
end

-- ---------------------------------------------------------------------------
-- Boutons
-- ---------------------------------------------------------------------------
-- opts : w, h, font, color, bg (couleur du fond, false = aucun), pad, tip, red (le bouton rouge du
-- thème Doré), chevron ("down" après le texte, "left" avant lui ; thème Doré), ctx (le contexte de la
-- traduction du texte, ns.Tr)
-- Dans le thème Doré, un bouton avec fond est sombre et bordé, son bord doré au survol.
function W.Button(parent, label, onClick, opts)
    opts = opts or {}
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(opts.h or 24)
    local style = W.dore and opts.bg ~= false and (opts.red and "red" or "dark") or nil
    if style == "dark" then
        b.bg = W.Rect(b, W.DARK_TOP)
        b.bg:SetAllPoints()
        ns.T.Shade(b.bg, W.DARK_TOP, W.DARK_BOTTOM)
        b.edge = W.Border(b, W.DARK_EDGE)
    elseif style == "red" then
        b.bg = W.Rect(b, W.RED_TOP)
        b.bg:SetAllPoints()
        ns.T.Shade(b.bg, W.RED_TOP, W.RED_BOTTOM)
        b.edge = W.Border(b, W.RED_EDGE)
        b.outer = ns.T.Ring(b, { 0, 0, 0, 1 }, 1)
    elseif opts.bg ~= false and W.Poli() then
        -- (thème Simple poli : arrondi, rempli d'un dégradé, un liseré doux ; doré pour opts.red)
        local gold = opts.red
        local box = W.Sh.Box(b, { r = opts.r or 6 })
        b.box, b.bg, b.edge = box, box.fill, box.edge
        if opts.bg then
            b.bg:SetColor(opts.bg)
            b.rest, b.hot = P.btnEdge, P.btnEdgeHot
            b.edge:SetColor(b.rest)
        else
            W.PaintButton(b, gold)
        end
        if gold and not opts.color then opts.color = C.accent end
    elseif opts.bg ~= false then
        local gold = opts.red
        b.bg = W.Rect(b, opts.bg or (gold and { C.accent[1], C.accent[2], C.accent[3], 0.14 }) or C.btn)
        b.bg:SetAllPoints()
        b.rest = gold and { C.accent[1], C.accent[2], C.accent[3], 0.55 } or C.btnEdge
        b.hot = gold and { C.accent[1], C.accent[2], C.accent[3], 0.85 } or C.btnEdgeHot
        b.edge = W.Border(b, b.rest)
        if gold and not opts.color then opts.color = C.accent end
    end
    if not style and W.Poli() then
        -- (le survol arrondi comme le bouton ; un bouton sans fond, la croix ou une ligne d'un menu, aussi)
        b.hl = W.Sh.Box(b, { r = opts.r or 6, layer = "ARTWORK", fill = C.hover }).fill
    else
        b.hl = W.Rect(b, C.hover, "ARTWORK")
        b.hl:SetAllPoints()
    end
    b.hl:Hide()
    b.label = W.Text(b, opts.font or (style == "red" and F.head) or F.body,
        opts.color or (style == "red" and W.GOLD) or (style == "dark" and W.DARK_TEXT) or C.text, "CENTER")
    b.label:SetPoint("CENTER", 0, 0)
    b.pad, b.fixed, b.tip, b.style = opts.pad or (style and 24) or 22, opts.w, opts.tip, style
    if (style or (opts.chevron and W.Poli())) and opts.chevron then ns.T.Chevron(b, opts.chevron) end
    b:SetScript("OnEnter", function(self)
        if self.style == "dark" then self.edge:SetColor(W.DARK_EDGE_HOT)
        elseif self.style == "red" then ns.T.Shade(self.bg, W.RED_HOT_TOP, W.RED_HOT_BOTTOM)
        else self.hl:Show(); if self.rest then self.edge:SetColor(self.hot) end end
        if self.tip then W.Tip(self, self.tip, "ANCHOR_BOTTOM") end
    end)
    b:SetScript("OnLeave", function(self)
        if self.style == "dark" then self.edge:SetColor(self.on and ns.T.FRAME_GOLD or W.DARK_EDGE)
        elseif self.style == "red" then ns.T.Shade(self.bg, W.RED_TOP, W.RED_BOTTOM)
        else self.hl:Hide(); if self.rest then self.edge:SetColor(self.rest) end end
        W.Untip(self)
    end)
    b:SetScript("OnClick", function(self, button) if onClick then onClick(self, button) end end)
    function b:SetLabel(text)
        self.label:SetText(text)
        if not self.fixed then self:SetWidth(math.floor((self.label:GetStringWidth() or 40) + self.pad)) end
    end
    b:SetLabel(label and Tr(label, opts.ctx) or "")
    if opts.w then b:SetWidth(opts.w) end
    if label and label ~= "" then Remember(b, label, opts.ctx) end
    return b
end

-- Un choix qu'on allume et qu'on éteint (Valider, Surveiller, Liste blanche) : allumé, il est doré
-- (thème Doré : bord et texte ; thème Simple : fond doré léger et texte doré).
function W.Choice(parent, label, onClick, opts)
    local b = W.Button(parent, label, onClick, opts)
    function b:SetOn(on)
        self.on = on
        if self.style == "dark" then
            self.edge:SetColor(on and ns.T.FRAME_GOLD or W.DARK_EDGE)
            W.Color(self.label, on and W.GOLD or W.DARK_TEXT)
        elseif self.box then
            W.PaintButton(self, on)
            W.Color(self.label, on and C.accent or C.text)
        else
            W.Paint(self.bg, on and { C.accent[1], C.accent[2], C.accent[3], 0.14 } or C.btn)
            W.Color(self.label, on and C.accent or C.text)
            self.rest = on and { C.accent[1], C.accent[2], C.accent[3], 0.55 } or C.btnEdge
            self.hot = on and { C.accent[1], C.accent[2], C.accent[3], 0.85 } or C.btnEdgeHot
            self.edge:SetColor(self.rest)
        end
    end
    b:SetOn(false)
    return b
end

-- pastille de filtre : active = fond doré léger et texte doré
-- ctx : le contexte de la traduction du texte (ns.Tr)
function W.Chip(parent, label, onClick, ctx)
    local b = W.Button(parent, label, onClick, { h = 22, font = F.small, color = C.muted, pad = 18, ctx = ctx, r = 5 })
    function b:SetActive(on)
        self.active = on
        if self.box then
            -- (thème Simple poli : le filtre choisi doré, les autres sans fond ni liseré sur le fond du groupe)
            if on then self.bg:SetColor(P.goldFill) else self.bg:SetColor({ 0, 0, 0, 0 }) end
            self.rest = on and P.goldEdge or { 0, 0, 0, 0 }
            self.hot = on and P.goldHot or { 0, 0, 0, 0 }
            self.edge:SetColor(self.rest)
            W.Color(self.label, on and C.accent or C.muted)
            return
        end
        if on then
            W.Paint(self.bg, { C.accent[1], C.accent[2], C.accent[3], 0.14 })
            W.Color(self.label, C.accent)
            self.rest = { C.accent[1], C.accent[2], C.accent[3], 0.55 }
            self.hot = { C.accent[1], C.accent[2], C.accent[3], 0.85 }
        else
            W.Paint(self.bg, C.btn)
            W.Color(self.label, C.muted)
            self.rest, self.hot = C.btnEdge, C.btnEdgeHot
        end
        if self.edge and not self.style then self.edge:SetColor(self.rest) end
    end
    b:SetActive(false)
    return b
end

-- Thème Simple poli : un fond arrondi, plus sombre, derrière ce qui va du haut de top au bas de bottom
-- (une liste et ses titres de colonnes, une carte) ; o : r, fill, edge, out = { gauche, droite, haut, bas }
-- (ce qu'il déborde, en unités). Ailleurs, rien. Rend la forme.
function W.Backdrop(parent, top, bottom, o)
    if not (W.Poli and W.Poli()) then return nil end
    o = o or {}
    local out = o.out or { 0, 0, 2, 4 }
    local at = CreateFrame("Frame", nil, parent)
    at:SetPoint("TOPLEFT", top, "TOPLEFT", -out[1], out[3])
    at:SetPoint("BOTTOMRIGHT", bottom, "BOTTOMRIGHT", out[2], -out[4])
    local box = W.Sh.Box(parent, { at = at, r = o.r or 8, fill = o.fill or { 0, 0, 0, 0.22 },
        edge = o.edge or { 1, 1, 1, 0.045 }, layer = o.layer, sub = o.sub })
    box.frame = at
    return box
end

-- l'écart entre deux filtres côte à côte : collés sur leur fond groupé dans le thème Simple poli
function W.ChipGap()
    return (W.Poli and W.Poli()) and 2 or 4
end

-- Thème Simple poli : un fond arrondi sous des filtres posés côte à côte (chips, de gauche à droite),
-- deux unités autour d'eux. Ailleurs, rien. Rend le cadre qui les entoure (g.box : sa forme ; g.Place()
-- le replace quand des filtres sont montrés ou cachés).
function W.ChipGroup(parent, chips)
    if not (W.Poli and W.Poli()) or #chips == 0 then return nil end
    local g = CreateFrame("Frame", nil, parent)
    g:SetFrameLevel(math.max(0, (chips[1]:GetFrameLevel() or 1) - 1))
    -- (chips donnés de gauche à droite : le fond va du premier montré au dernier montré)
    local function Place()
        local first, last
        for _, c in ipairs(chips) do
            if c:IsShown() then first = first or c; last = c end
        end
        first, last = first or chips[1], last or chips[#chips]
        g:ClearAllPoints()
        g:SetPoint("TOPLEFT", first, "TOPLEFT", -2, 2)
        g:SetPoint("BOTTOMRIGHT", last, "BOTTOMRIGHT", 2, -2)
    end
    g.Place = Place
    Place()
    g.box = W.Sh.Box(parent, { at = g, r = 7, fill = P.group, edge = P.groupEdge })
    for _, c in ipairs(chips) do c.group = g end
    return g
end

-- onglet de navigation, souligné quand il est actif ; red : son texte en rouge (l'onglet des galeux)
function W.NavTab(parent, label, onClick, red)
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(34)
    b.ink = red and { off = { C.red[1], C.red[2], C.red[3], 0.85 }, on = C.red } or { off = C.muted, on = C.text }
    b.label = W.Text(b, F.head, b.ink.off, "CENTER")
    b.label:SetPoint("CENTER", 0, 0)
    if W.Poli() then
        -- (thème Simple poli : le soulignement en pilule, le voile aux coins du haut arrondis, la pastille ronde)
        local line = CreateFrame("Frame", nil, b)
        line:SetPoint("BOTTOMLEFT", 10, 0)
        line:SetPoint("BOTTOMRIGHT", -10, 0)
        line:SetHeight(2)
        b.line = W.Sh.Box(line, { r = 1, layer = "ARTWORK", fill = C.accent }).fill
        b.wash = W.Sh.Box(b, { r = 6, corners = "top", inset = { 8, 8, 6, 0 }, fill = C.wash }).fill
    else
        b.line = W.Rect(b, C.accent, "ARTWORK")
        b.line:SetPoint("BOTTOMLEFT", 8, 0)
        b.line:SetPoint("BOTTOMRIGHT", -8, 0)
        b.line:SetHeight(2)
        -- (2.18.1) un voile derrière l'onglet : doré quand il est ouvert, à peine clair au survol
        b.wash = W.Rect(b, C.wash, "BACKGROUND")
        b.wash:SetPoint("TOPLEFT", 8, -6)
        b.wash:SetPoint("BOTTOMRIGHT", -8, 0)
    end
    b.line:Hide()
    b.wash:Hide()
    b.badge = CreateFrame("Frame", nil, b)
    b.badge:SetSize(18, 15)
    if W.Poli() then
        b.badge:SetSize(17, 17)
        b.badge.bg, b.badge.edge = W.Panel(b.badge, { C.red[1], C.red[2], C.red[3], 0.18 }, { C.red[1], C.red[2], C.red[3], 0.34 }, 99)
        -- (3.5.0) un rond d'une seule pièce au pixel exact, disque et anneau : la pilule ci-dessus, en sept morceaux
        -- translucides, laissait un trait au milieu ; elle ne sert plus qu'à trois chiffres
        b.badge.disc = W.Sh.Tex(b.badge, "disc", 17, { C.red[1], C.red[2], C.red[3], 0.18 }, "BACKGROUND", 0)
        b.badge.disc:SetPoint("CENTER")
        b.badge.ring = W.Sh.Tex(b.badge, "ring1", 17, { C.red[1], C.red[2], C.red[3], 0.34 }, "BORDER", 0)
        b.badge.ring:SetPoint("CENTER")
        -- (l'échelle de l'interface change : l'onglet refait sa largeur et recentre sa pastille ; le suivi
        -- gardé par l'onglet)
        b.gbwRefit = W.Sh.Track({ Refit = function() if b.key then b:SetLabel(b.key, b.count) end end })
    else
        b.badge.bg = W.Rect(b.badge, { C.red[1], C.red[2], C.red[3], 0.18 })
        b.badge.bg:SetAllPoints()
        b.badge.edge = W.Border(b.badge, { C.red[1], C.red[2], C.red[3], 0.45 })
    end
    b.badge.text = W.Text(b.badge, F.tiny, C.red, "CENTER")
    b.badge.text:SetPoint("CENTER", 0, 0)
    -- (thème Simple poli : le chiffre de la pastille sans ombre, comme sur la maquette ; son ombre d'un
    -- pixel en bas à droite le faisait paraître décentré)
    if W.Poli() then b.badge.text:SetShadowOffset(0, 0); b.badge.text:SetShadowColor(0, 0, 0, 0) end
    b.badge:SetPoint("LEFT", b.label, "RIGHT", 6, 0)
    b.badge:Hide()
    b:SetScript("OnEnter", function(self)
        if not self.active then W.Color(self.label, self.ink.on); W.Paint(self.wash, C.washHot); self.wash:Show() end
    end)
    b:SetScript("OnLeave", function(self)
        if not self.active then W.Color(self.label, self.ink.off); self.wash:Hide() end
    end)
    b:SetScript("OnClick", function(self) onClick(self) end)
    function b:SetActive(on)
        self.active = on
        W.Color(self.label, on and self.ink.on or self.ink.off)
        if on then self.line:Show() else self.line:Hide() end
        W.Paint(self.wash, C.wash)
        if on then self.wash:Show() else self.wash:Hide() end
    end
    -- text : la clé du nom de l'onglet (traduite ici, et relue au changement de langue)
    function b:SetLabel(text, count)
        self.key, self.count = text, count
        self.label:SetText(Tr(text))
        local w = (self.label:GetStringWidth() or 60) + 28
        if count and count > 0 then
            self.badge.text:SetText(count)
            if W.Poli() then
                -- (3.5.0) en pixels entiers : le chiffre centré par son encre (W.Center ôtait deux dixièmes de la taille de
                -- la police et le décalait d'un pixel à droite), de la même parité que la pastille ;
                -- un rond aussi haut que large tant qu'il ne dépasse pas 21 unités (deux chiffres), au-delà la pilule
                local u = W.Sh.Unit(self.badge)
                local tw = math.floor((self.badge.text:GetStringWidth() or 0) / u + 0.5)
                local th = math.floor((self.badge.text:GetStringHeight() or 0) / u + 0.5)
                -- (l'encre des chiffres : la police laisse environ un dixième de sa taille après le dernier, mesuré en jeu le
                -- 2026-12-19 : le « 2 » encré sur les 5 premiers de ses 6 pixels)
                -- (en hauteur, le demi-pixel qui reste vers le bas : l'encre d'un chiffre est plus près du haut de sa ligne)
                local _, size = self.badge.text:GetFont()
                local ink = math.max(1, tw - math.floor(0.1 * (size or 10) / u + 0.5))
                local px = math.max(math.floor(17 / u + 0.5), ink + 2 * math.floor(4 / u + 0.5))
                if (px - ink) % 2 == 1 then px = px + 1 end
                -- (le rond jamais plus grand que ses cases de l'atlas, 48 pixels : sur un écran très fin, 4K à l'échelle 1,
                -- deux chiffres en demandent plus ; la pilule alors)
                local A = ns.ShapeAtlas
                local round = px * u <= 21 and self.badge.disc ~= nil and A ~= nil and px <= math.min(A.disc.max, A.ring1.max)
                local ph = round and px or math.floor(18 / u + 0.5)
                if not round then
                    -- (la pilule : une hauteur paire, sans rang du milieu, jamais plus haute que large)
                    if ph % 2 == 1 then ph = ph + 1 end
                    if px < ph then px = ph; if (px - ink) % 2 == 1 then px = px + 1 end end
                end
                self.badge:SetSize(px * u, ph * u)
                self.badge.text:ClearAllPoints()
                self.badge.text:SetPoint("TOPLEFT", self.badge, "TOPLEFT", (px - ink) / 2 * u, -math.floor((ph - th) / 2 + 0.5) * u)
                if self.badge.disc then
                    self.badge.disc:SetUnits(px * u); self.badge.ring:SetUnits(px * u)
                    self.badge.disc:SetShown(round); self.badge.ring:SetShown(round)
                end
                self.badge.bg:SetShown(not round)
                if self.badge.edge then self.badge.edge:SetShown(not round) end
            else
            self.badge:SetWidth(math.max(18, (self.badge.text:GetStringWidth() or 8) + 10)) end
            self.badge:Show()
            w = w + self.badge:GetWidth() + 6
            self.label:SetPoint("CENTER", -math.floor((self.badge:GetWidth() + 6) / 2), 0)
        else
            self.badge:Hide()
            self.label:SetPoint("CENTER", 0, 0)
        end
        self:SetWidth(math.floor(w))
        -- (3.5.0) thème Simple poli : la pastille posée sur des pixels entiers de l'onglet, là où le bout du nom la
        -- mettait à un demi-pixel près (accrochée à lui, elle tombait à cheval sur deux pixels, en largeur comme en hauteur)
        if count and count > 0 and W.Poli() then
            local u = W.Sh.Unit(self)
            local x = math.floor((math.floor(w) / 2 - math.floor((self.badge:GetWidth() + 6) / 2)
                + (self.label:GetStringWidth() or 60) / 2 + 6) / u + 0.5)
            local y = math.floor((math.floor(self:GetHeight() / u + 0.5) - math.floor(self.badge:GetHeight() / u + 0.5)) / 2)
            self.badge:ClearAllPoints()
            self.badge:SetPoint("TOPLEFT", self, "TOPLEFT", x * u, -y * u)
        end
    end
    b:SetLabel(label)
    fixed[#fixed + 1] = { b, label, nil, nil, nil, "nav" }
    return b
end

-- ---------------------------------------------------------------------------
-- Barre de recherche
-- ---------------------------------------------------------------------------
function W.Search(parent, placeholder, onChange, onEnter)
    local box = CreateFrame("Frame", nil, parent)
    box:SetHeight(26)
    box.bg, box.edge = W.Panel(box, C.input, C.edge, 6)
    local icon
    if W.Poli() then
        icon = W.Sh.Tex(box, "search", 13, C.muted)
        icon:SetPoint("LEFT", 9, 0)
    else
        icon = box:CreateTexture(nil, "ARTWORK")
        icon:SetTexture("Interface\\Common\\UI-Searchbox-Icon")
        icon:SetSize(14, 14)
        icon:SetPoint("LEFT", 8, -1)
        icon:SetVertexColor(0.62, 0.65, 0.71)
    end

    local eb = CreateFrame("EditBox", nil, box)
    eb:SetPoint("TOPLEFT", 27, 0)
    eb:SetPoint("BOTTOMRIGHT", -24, 0)
    eb:SetFontObject(F.body)
    eb:SetTextColor(C.text[1], C.text[2], C.text[3])
    eb:SetAutoFocus(false)
    eb:SetMaxLetters(48)
    box.edit = eb

    local ph = W.Text(box, F.body, C.faint)
    ph:SetPoint("LEFT", eb, "LEFT", 0, 0)
    W.Label(ph, placeholder or "")

    local clear = W.Button(box, W.Poli() and "" or "×", function()
        eb:SetText("")
        eb:ClearFocus()
    end, { w = 20, h = 20, bg = false, color = C.muted, r = 5 })
    if W.Poli() then
        clear.icon = W.Sh.Tex(clear, "close", 9, C.muted, "OVERLAY")
        clear.icon:SetPoint("CENTER", 0, 0)
    end
    clear:SetPoint("RIGHT", -3, 0)
    clear:Hide()

    local token
    local function changed(self)
        local text = self:GetText() or ""
        if text == "" and not self:HasFocus() then ph:Show() else ph:Hide() end
        if text ~= "" then clear:Show() else clear:Hide() end
        local my = {}
        token = my
        C_Timer.After(0.25, function() if token == my then onChange(text) end end)
    end
    eb:SetScript("OnTextChanged", changed)
    eb:SetScript("OnEditFocusGained", function(self) ph:Hide(); box.edge:SetColor(C.focus) end)
    eb:SetScript("OnEditFocusLost", function(self)
        if (self:GetText() or "") == "" then ph:Show() end
        box.edge:SetColor(C.edge)
    end)
    eb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    eb:SetScript("OnEnterPressed", function(self)
        token = nil
        local text = self:GetText() or ""
        onChange(text)
        if onEnter then onEnter(text) end
        self:ClearFocus()
    end)
    function box:SetText(text)
        eb:SetText(text or "")
        changed(eb)
    end
    function box:GetText() return eb:GetText() or "" end
    return box
end

-- ---------------------------------------------------------------------------
-- Liste virtuelle
-- ---------------------------------------------------------------------------
-- make(row) construit une ligne, fill(row, item, index) la remplit.
function W.List(parent, rowH, make, fill)
    local L = CreateFrame("Frame", nil, parent)
    L.rowH, L.rows, L.data, L.offset = rowH, {}, {}, 0
    L:EnableMouseWheel(true)

    -- thème Doré : les lignes vont jusqu'au bord, la barre passe par-dessus, à 4 pixels du bord
    local dore = W.dore
    local track = CreateFrame("Button", nil, L)
    track:SetPoint("TOPRIGHT", dore and -3 or 0, dore and -4 or 0)
    track:SetPoint("BOTTOMRIGHT", dore and -3 or 0, dore and 4 or 0)
    track:SetWidth(8)
    if dore then track:SetFrameLevel((L:GetFrameLevel() or 1) + 5) end
    local poli = W.Poli()
    local thumb = CreateFrame("Button", nil, track)
    thumb:SetWidth(8)
    if poli then
        track.bg = W.Sh.Box(track, { r = 99, inset = { 2, 2, 0, 0 }, fill = C.track }).fill
        thumb.bg = W.Sh.Box(thumb, { r = 99, inset = { 2, 2, 0, 0 }, layer = "ARTWORK", fill = C.thumb }).fill
    else
        track.bg = W.Rect(track, C.track)
        track.bg:SetPoint("TOPLEFT", dore and 1 or 2, 0)
        track.bg:SetPoint("BOTTOMRIGHT", dore and -1 or -2, 0)
        thumb.bg = W.Rect(thumb, C.thumb, "ARTWORK")
        thumb.bg:SetPoint("TOPLEFT", dore and 1 or 2, 0)
        thumb.bg:SetPoint("BOTTOMRIGHT", dore and -1 or -2, 0)
    end
    L.track, L.thumb = track, thumb
    -- (2.18.1) thème Simple : la barre s'éclaire sous la souris
    if not dore then
        thumb:SetScript("OnEnter", function(self) W.Paint(self.bg, C.thumbHot) end)
        thumb:SetScript("OnLeave", function(self) W.Paint(self.bg, C.thumb) end)
    end

    function L:Visible()
        return math.max(1, math.floor((self:GetHeight() or 0) / self.rowH))
    end

    function L:MaxOffset()
        return math.max(0, #self.data - self:Visible())
    end

    function L:UpdateThumb()
        local total, vis = #self.data, self:Visible()
        if total <= vis then track:Hide(); return end
        track:Show()
        local h = track:GetHeight() or 0
        local th = math.max(24, h * vis / total)
        thumb:SetHeight(th)
        local max = self:MaxOffset()
        local y = (max > 0) and ((h - th) * self.offset / max) or 0
        thumb:ClearAllPoints()
        thumb:SetPoint("TOP", track, "TOP", 0, -y)
    end

    function L:Layout()
        local n = self:Visible()
        for i = #self.rows + 1, n do
            local row = CreateFrame("Button", nil, self)
            row:SetHeight(self.rowH)
            row:SetPoint("TOPLEFT", 0, -(i - 1) * self.rowH)
            row:SetPoint("TOPRIGHT", dore and 0 or -10, -(i - 1) * self.rowH)
            if poli then
                -- (thème Simple poli : la ligne arrondie, en retrait de quatre pixels à gauche ; le
                -- trait doré du survol en pilule, au milieu de sa hauteur)
                row.zebra = W.Sh.Box(row, { r = 4, inset = { 4, 0, 0, 0 }, fill = C.zebra }).fill
                row.hl = W.Sh.Box(row, { r = 4, inset = { 4, 0, 0, 0 }, sub = 1, fill = C.hover }).fill
                local hold = CreateFrame("Frame", nil, row)
                hold:SetPoint("TOPLEFT", 4, -math.floor(self.rowH * 0.25 + 0.5))
                hold:SetPoint("BOTTOMLEFT", 4, math.floor(self.rowH * 0.25 + 0.5))
                hold:SetWidth(2)
                local mark = W.Sh.Box(hold, { r = 1, sub = 2, fill = C.mark }).fill
                mark:Hide()
                row.mark = mark
                local hl, show, hide = row.hl, row.hl.Show, row.hl.Hide
                function hl:Show() show(self); mark:Show() end
                function hl:Hide() hide(self); mark:Hide() end
            else
                row.zebra = W.Rect(row, C.zebra)
                row.zebra:SetAllPoints()
                row.hl = W.Rect(row, C.hover, "BACKGROUND", 1)
                row.hl:SetAllPoints()
            end
            row.hl:Hide()
            -- (2.18.1) thème Simple : un trait doré à gauche de la ligne survolée ; il suit le survol
            -- (row.hl montré ou caché par chaque vue), sans rien changer dans les vues
            if not dore and not poli then
                local hl, mark = row.hl, W.Rect(row, C.mark, "BACKGROUND", 2)
                mark:SetPoint("TOPLEFT")
                mark:SetPoint("BOTTOMLEFT")
                mark:SetWidth(2)
                mark:Hide()
                row.mark = mark
                local show, hide = hl.Show, hl.Hide
                function hl:Show() show(self); mark:Show() end
                function hl:Hide() hide(self); mark:Hide() end
            end
            row.list = self
            make(row)
            self.rows[i] = row
        end
        self.offset = math.min(self.offset, self:MaxOffset())
        self:Update()
    end

    function L:Update()
        local n = self:Visible()
        for i, row in ipairs(self.rows) do
            local idx = self.offset + i
            local item = self.data[idx]
            if i <= n and item ~= nil then
                if idx % 2 == 0 then row.zebra:Show() else row.zebra:Hide() end
                row.datum, row.index = item, idx
                fill(row, item, idx)
                row:Show()
            else
                row.datum = nil
                row:Hide()
            end
        end
        self:UpdateThumb()
    end

    function L:SetData(data, keep)
        self.data = data or {}
        if not keep then self.offset = 0 end
        self.offset = math.min(self.offset, self:MaxOffset())
        self:Update()
    end

    function L:ScrollTo(o)
        o = math.max(0, math.min(math.floor(o + 0.5), self:MaxOffset()))
        if o ~= self.offset then self.offset = o; self:Update() end
    end

    L:SetScript("OnMouseWheel", function(self, delta) self:ScrollTo(self.offset - delta * 3) end)
    L:SetScript("OnSizeChanged", function(self) self:Layout() end)

    track:SetScript("OnClick", function()
        local _, cy = GetCursorPosition()
        cy = cy / (track:GetEffectiveScale() or 1)
        local top = thumb:GetTop() or 0
        local page = L:Visible() - 1
        if cy > top then L:ScrollTo(L.offset - page) else L:ScrollTo(L.offset + page) end
    end)
    thumb:SetScript("OnMouseDown", function(self)
        local _, cy = GetCursorPosition()
        self.startY = cy / (self:GetEffectiveScale() or 1)
        self.startOffset = L.offset
        self:SetScript("OnUpdate", function(me)
            local _, y = GetCursorPosition()
            y = y / (me:GetEffectiveScale() or 1)
            local h = (track:GetHeight() or 1) - (me:GetHeight() or 0)
            if h > 0 then L:ScrollTo(me.startOffset + (me.startY - y) / h * L:MaxOffset()) end
        end)
    end)
    thumb:SetScript("OnMouseUp", function(self) self:SetScript("OnUpdate", nil) end)
    thumb:SetScript("OnHide", function(self) self:SetScript("OnUpdate", nil) end)
    return L
end

-- ---------------------------------------------------------------------------
-- Petit menu déroulant (sans le menu Blizzard)
-- ---------------------------------------------------------------------------
local menu, catcher
function W.Menu(anchor, items, onPick)
    if not menu then
        catcher = CreateFrame("Button", nil, UIParent)
        catcher:SetAllPoints(UIParent)
        catcher:SetFrameStrata("FULLSCREEN_DIALOG")
        catcher:SetScript("OnClick", function() W.CloseMenu() end)
        catcher:Hide()
        menu = CreateFrame("Frame", "GuildBankWatchMenu", UIParent)
        menu:SetFrameStrata("FULLSCREEN_DIALOG")
        menu:SetFrameLevel(catcher:GetFrameLevel() + 10)
        menu.bg, menu.edge = W.Panel(menu, C.panel, C.menuEdge, 7)
        if W.Poli() then menu.shadow = W.Sh.Shadow(menu, 7) end
        menu.buttons = {}
        menu:Hide()
        menu:SetScript("OnHide", function() catcher:Hide() end)
        tinsert(UISpecialFrames, "GuildBankWatchMenu")
    end
    local width, inset = W.dore and 170 or 160, (W.dore and 4) or (W.Poli() and 4) or 1
    for i, it in ipairs(items) do
        local b = menu.buttons[i]
        if not b then
            b = W.Button(menu, "", nil, { h = 24, bg = false, font = F.small, w = 160, r = 5 })
            b.label:ClearAllPoints()
            b.label:SetPoint("LEFT", 10, 0)
            b:SetScript("OnClick", function(self) W.CloseMenu(); if menu.onPick then menu.onPick(self.value) end end)
            menu.buttons[i] = b
        end
        b.value = it.value
        b.label:SetText(it.text)
        W.Color(b.label, it.active and C.accent or C.text)
        width = math.max(width, (b.label:GetStringWidth() or 100) + 30)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", inset, -inset - (i - 1) * 24)
        b:Show()
    end
    for i = #items + 1, #menu.buttons do menu.buttons[i]:Hide() end
    for i = 1, #items do menu.buttons[i]:SetWidth(width - 2 * inset) end
    menu.onPick = onPick
    menu:SetSize(width, #items * 24 + 2 * inset)
    menu:ClearAllPoints()
    menu:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
    catcher:Show()
    menu:Show()
end

function W.CloseMenu()
    if menu then menu:Hide() end
end

-- Thème Simple poli : une pastille à la largeur de son texte (un nombre), centrée au pixel sur le dessin
-- des chiffres. Mesuré en jeu le 2026-12-16 : la largeur que le jeu donne au texte compte, après le
-- dessin, l'espace qui suit le dernier chiffre (deux dixièmes de la taille de la police) et le
-- décalage de l'ombre (« 3 » en taille 10 : 7 pixels comptés avec l'ombre, 6 sans, 4 dessinés, le dessin
-- au début) ; posé au milieu de sa hauteur, il est centré en hauteur. La largeur de la pastille a la
-- parité du dessin, pour qu'il ait autant de place à gauche qu'à droite. lo : la plus petite largeur,
-- pad : la marge de chaque côté (unités).
function W.Center(box, text, lo, pad)
    local u = W.Sh.Unit(box)
    local tw = math.floor((text:GetStringWidth() or 0) / u + 0.5)
    local _, size = text:GetFont()
    local sx = text.GetShadowOffset and text:GetShadowOffset() or 0
    local ink = math.max(1, tw - math.floor(0.2 * (size or 10) / u + 0.5) - math.floor(math.abs(sx or 0) / u + 0.5))
    local w = math.max(math.floor(lo / u + 0.5), ink + 2 * math.floor(pad / u + 0.5))
    if (w - ink) % 2 == 1 then w = w + 1 end
    box:SetWidth(w * u)
    text:ClearAllPoints()
    text:SetPoint("LEFT", box, "LEFT", (w - ink) / 2 * u, 0)
    return w * u
end

-- ---------------------------------------------------------------------------
-- Mise en forme
-- ---------------------------------------------------------------------------
local GOLD   = "|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t"
local SILVER = "|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:2:0|t"
local COPPER = "|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:2:0|t"

-- 1234567 -> "1 234 567" (en anglais "1,234,567")
function W.Group(n)
    local s = tostring(math.floor(n))
    if ns.Lang() == "en" then
        local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
        return (out:gsub("^,", ""):gsub("^%-,", "-"))
    end
    local out = s:reverse():gsub("(%d%d%d)", "%1 "):reverse()
    return (out:gsub("^ ", ""))
end

-- montant en pièces de cuivre ; compact = l'unité la plus grande seulement
function W.Money(c, compact)
    c = math.floor((c or 0) + 0.5)
    local neg = c < 0
    if neg then c = -c end
    local g, s, cu = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
    local out
    if compact then
        if g >= 1 then out = W.Group(g) .. GOLD
        elseif s >= 1 then out = s .. SILVER
        else out = cu .. COPPER end
    else
        local parts = {}
        if g > 0 then parts[#parts + 1] = W.Group(g) .. GOLD end
        if s > 0 then parts[#parts + 1] = s .. SILVER end
        if cu > 0 or #parts == 0 then parts[#parts + 1] = cu .. COPPER end
        out = table.concat(parts, " ")
    end
    return (neg and "-" or "") .. out
end

-- Les dates : W.Date prend le même format que date() ; en anglais, les formats de l'addon sont dits à
-- l'anglaise (« Dec 8 », « Dec 8, 2026 at 10:41 PM »), l'heure sur 24 h si le jeu l'est (son horloge).
local MONTHS = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" }
local function Clock(t, hourOnly)
    local d = date("*t", t)
    if GetCVarBool and GetCVarBool("timeMgrUseMilitaryTime") then
        return hourOnly and string.format("%02d:00", d.hour) or string.format("%02d:%02d", d.hour, d.min)
    end
    local h = d.hour % 12
    if h == 0 then h = 12 end
    local half = (d.hour < 12) and "AM" or "PM"
    return hourOnly and (h .. " " .. half) or string.format("%d:%02d %s", h, d.min, half)
end
-- year : true toujours, "auto" seulement si ce n'est pas l'année en cours
local function Day(t, year)
    local d = date("*t", t)
    local s = MONTHS[d.month] .. " " .. d.day
    if year == true or (year == "auto" and d.year ~= date("*t", GetServerTime()).year) then s = s .. ", " .. d.year end
    return s
end
local EN_DATE = {
    ["%d/%m"]              = function(t) return Day(t) end,
    ["%d/%m/%y"]           = function(t) return Day(t, "auto") end,
    ["%d/%m/%Y"]           = function(t) return Day(t, true) end,
    ["%H:%M"]              = function(t) return Clock(t) end,
    ["%d/%m %H:%M"]        = function(t) return Day(t) .. ", " .. Clock(t) end,
    ["%d/%m à %H h %M"]    = function(t) return Day(t) .. " at " .. Clock(t) end,
    ["%d/%m/%Y à %H h %M"] = function(t) return Day(t, true) .. " at " .. Clock(t) end,
}
function W.Date(fmt, t)
    if ns.Lang() == "en" then
        local f = EN_DATE[fmt]
        if f then return f(t or GetServerTime()) end
    end
    return date(fmt, t)
end

-- heures du journal : arrondies à l'heure par Blizzard
function W.Ago(t, now)
    local d = (now or GetServerTime()) - t
    if d < 3600 then return Tr("moins d'1 h") end
    if d < 86400 then return Tf("il y a %d h", math.floor(d / 3600)) end
    local days = math.floor(d / 86400)
    if days == 1 then return Tr("hier") end
    if days < 30 then return Tf("il y a %d j", days) end
    return W.Date("%d/%m/%y", t)
end

-- heures exactes (dernière lecture)
function W.AgoExact(t, now)
    local d = (now or GetServerTime()) - t
    if d < 60 then return Tr("à l'instant") end
    if d < 3600 then return Tf("il y a %d min", math.floor(d / 60)) end
    if d < 86400 then return Tf("il y a %d h", math.floor(d / 3600)) end
    return Tf("le %s", W.Date("%d/%m", t))
end

function W.When(t)
    if ns.Lang() == "en" then return Day(t, true) .. ", around " .. Clock(t, true) end
    return date("%d/%m/%Y", t) .. " vers " .. date("%H", t) .. " h"
end

-- recherche sans majuscules ni accents ("Élodie" se trouve en tapant "elo")
local FOLD = {}
do
    local groups = {
        a = { 0x80, 0x81, 0x82, 0x83, 0x84, 0x85, 0xA0, 0xA1, 0xA2, 0xA3, 0xA4, 0xA5 },
        ae = { 0x86, 0xA6 }, c = { 0x87, 0xA7 },
        e = { 0x88, 0x89, 0x8A, 0x8B, 0xA8, 0xA9, 0xAA, 0xAB },
        i = { 0x8C, 0x8D, 0x8E, 0x8F, 0xAC, 0xAD, 0xAE, 0xAF },
        n = { 0x91, 0xB1 }, o = { 0x92, 0x93, 0x94, 0x95, 0x96, 0x98, 0xB2, 0xB3, 0xB4, 0xB5, 0xB6, 0xB8 },
        u = { 0x99, 0x9A, 0x9B, 0x9C, 0xB9, 0xBA, 0xBB, 0xBC }, y = { 0x9D, 0xBD, 0xBF },
    }
    for to, list in pairs(groups) do
        for _, b in ipairs(list) do FOLD[string.char(0xC3, b)] = to end
    end
    FOLD[string.char(0xC5, 0x92)] = "oe"
    FOLD[string.char(0xC5, 0x93)] = "oe"
end
local foldCache = {}
function W.Fold(s)
    if not s then return "" end
    local f = foldCache[s]
    if f then return f end
    f = s:lower():gsub("[\195\197][\128-\191]", FOLD)
    foldCache[s] = f
    return f
end

-- Au changement de langue : le menu ouvert se ferme, l'infobulle se cache, les textes fixes sont relus.
ns.OnLang(function()
    W.CloseMenu()
    if GameTooltip and GameTooltip:IsShown() then GameTooltip:Hide() end
    W.Relabel()
end)

ns.AddEN({
    ["moins d'1 h"] = "under 1h ago",
    ["il y a %d h"] = "%dh ago",
    ["hier"] = "yesterday",
    ["il y a %d j"] = "%dd ago",
    ["à l'instant"] = "just now",
    ["il y a %d min"] = "%d min ago",
    ["le %s"] = "on %s",
})
