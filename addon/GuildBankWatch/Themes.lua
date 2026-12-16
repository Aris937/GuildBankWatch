-- Guild Bank Watch - Thèmes de la fenêtre
--
-- Deux thèmes : Simple, celui de toujours, et Doré (cadre doré, titre en haut, onglets en bas,
-- comme les fenêtres du jeu). Le choix se fait dans les Réglages de la fenêtre et se garde dans la
-- sauvegarde (Settings.lua, depuis la 2.12.0 ; le lanceur peut encore l'écrire dans ThemeChoice.lua).
-- Il s'applique au chargement de l'addon, donc après un /reload : T.Apply une première fois ici, puis
-- avec le choix gardé quand la sauvegarde est lue (Set.Load). Les couleurs et les polices de
-- Widgets.lua sont changées sur place : la fenêtre, construite à sa première ouverture, les prend
-- telles quelles. Ce fichier dessine aussi tout ce qui n'existe que dans le
-- thème Doré (le cadre, le sceau, l'en-tête, les onglets du bas, les cartes, les pastilles).
-- Les formes rondes viennent de nos images (Media), teintées par le jeu.

local ADDON, ns = ...
local W = ns.W
local C, F = W.C, W.F
local T = { dore = false, name = "simple" }
ns.T = T

local MEDIA = "Interface\\AddOns\\" .. ADDON .. "\\Media\\"
local WHITE = MEDIA .. "White"

local function hex(h, a)
    return { tonumber(h:sub(1, 2), 16) / 255, tonumber(h:sub(3, 4), 16) / 255, tonumber(h:sub(5, 6), 16) / 255, a or 1 }
end
T.hex = hex

-- les couleurs du thème Simple, gardées telles qu'au chargement
local SIMPLE = {}
local Tr = ns.Tr
local segments, tabs = {}, {}     -- (relus au changement de langue, plus bas)
for k, v in pairs(C) do SIMPLE[k] = { v[1], v[2], v[3], v[4] } end

-- celles du thème Doré (d'après la maquette validée le 2026-11-17)
local DORE = {
    bg = hex("111113"), bar = hex("1a191c"), panel = hex("151517"), input = hex("0a0a0c"),
    btn = { 1, 1, 1, 0.05 }, zebra = hex("0e0e11"), hover = { 1, 0.82, 0, 0.08 }, line = hex("26262b"),
    text = hex("e8e8e8"), muted = hex("9d9da3"), faint = hex("85858b"), accent = hex("ffd100"),
    green = hex("66d063"), red = hex("ff6b5b"), orange = hex("ffa040"), blue = hex("8fb8ff"), lottery = hex("ffe14d"),
    repair = hex("8fb8ff"), tabBuy = hex("c59bff"),
    edge = hex("3a3a3f"), focus = hex("a07d32"), track = { 1, 1, 1, 0.04 }, thumb = hex("5c4720"),
    menuEdge = hex("5c4720"),
}

-- les polices : { famille, taille } ; HEAD, la police des titres du jeu, BODY celle du texte
local FONTS = {
    simple = { body = { "BODY", 13 }, small = { "BODY", 11 }, tiny = { "BODY", 10 }, num = { "BODY", 20 },
        head = { "HEAD", 12 }, title = { "HEAD", 16 }, name = { "HEAD", 18 }, tab = { "HEAD", 14 }, label = { "HEAD", 12 },
        mid = { "BODY", 15 }, card = { "HEAD", 15 } },
    dore = { body = { "BODY", 14 }, small = { "BODY", 13 }, tiny = { "BODY", 12 }, num = { "BODY", 21 },
        head = { "HEAD", 13 }, title = { "HEAD", 14 }, name = { "HEAD", 18 }, tab = { "HEAD", 14 }, label = { "HEAD", 12 },
        mid = { "BODY", 15 }, card = { "HEAD", 15 } },
}

-- les mesures de la fenêtre dans le thème Doré
T.TITLE_H, T.HEAD_H, T.TOOLS_H, T.FOOT_H, T.PAD = 28, 56, 40, 32, 18
T.SEARCH_W = 252
T.TOOL_X = T.PAD + T.SEARCH_W + 8          -- là où les outils d'une vue commencent, après la recherche
T.CARD_H = 76

-- couleurs du thème Doré qui ne sont pas des réglages de Widgets
T.GOLD       = hex("ffd100")
T.GOLD_HOT   = hex("fff0a0")
T.GOLD_DIM   = hex("c9a24a")
T.FRAME_GOLD = hex("a07d32")
T.FRAME_DARK = hex("5c4720")
T.WELL       = hex("0a0a0c")
T.WELL_EDGE  = hex("26262b")
T.HEAD_BG    = hex("141417")
T.HEAD_LINE  = hex("3a2d12")
T.CARD_EDGE  = hex("2c2c31")
T.ROW_SEP    = hex("1f1f24")
T.EXPORT_BG  = hex("0d0d10")
T.CSV_BG     = hex("070708")
T.WHITE      = { 1, 1, 1, 1 }
T.BLACK      = { 0, 0, 0, 1 }

-- les colonnes des listes, avec leurs largeurs de chaque thème (T.Widths) : remises à chaque T.Apply,
-- car le thème gardé dans la sauvegarde n'est connu qu'après le chargement des fichiers (2.12.0)
local columns = {}
local function SetWidths(e)
    local list, i = T.dore and e.dore or e.base, 0
    for _, c in ipairs(e.spec) do
        if not c.flex then i = i + 1; c.w = list[i] or e.base[i] end
    end
end

function T.Apply(name)
    local dore = (name == "dore")
    T.dore, T.name = dore, dore and "dore" or "simple"
    for k, v in pairs(dore and DORE or SIMPLE) do
        local c = C[k]
        if c then c[1], c[2], c[3], c[4] = v[1], v[2], v[3], v[4] end
    end
    for k, spec in pairs(FONTS[T.name]) do
        local f = F[k]
        if f and f.SetFont then f:SetFont(spec[1] == "HEAD" and W.HEAD or W.BODY, spec[2], "") end
    end
    W.dore = dore
    -- une ligne de liste : où sa première colonne commence, et ce que ses marges prennent en largeur
    T.LEFT, T.EDGE = dore and 12 or 8, dore and 30 or 26
    -- le titre d'une colonne : trié, au repos, survolé
    T.HEAD_ON = dore and T.WHITE or C.accent
    T.HEAD_OFF = dore and T.GOLD or C.faint
    T.HEAD_HOT = dore and T.GOLD_HOT or C.text
    -- le message d'une liste vide
    T.EMPTY = dore and C.muted or C.faint
    -- les boutons du thème Doré : sombres et bordés, ou rouges (dégradés du haut vers le bas)
    W.GOLD, W.DARK_TEXT = T.GOLD, hex("f2f2f2")
    W.DARK_TOP, W.DARK_BOTTOM = hex("222226"), hex("19191c")
    W.DARK_EDGE, W.DARK_EDGE_HOT = hex("3a3a3f"), T.FRAME_DARK
    W.RED_TOP, W.RED_BOTTOM = hex("8e2219"), hex("651510")
    W.RED_HOT_TOP, W.RED_HOT_BOTTOM = hex("a32a1f"), hex("761a13")
    W.RED_EDGE = hex("a8853a")
    for _, e in ipairs(columns) do SetWidths(e) end
end

-- ---------------------------------------------------------------------------
-- Formes
-- ---------------------------------------------------------------------------
-- un dégradé vertical sur une texture (une couleur moyenne si le jeu ne sait pas faire de dégradé)
function T.Shade(tex, top, bottom)
    tex:SetTexture(WHITE)
    local ok = CreateColor and tex.SetGradient and pcall(tex.SetGradient, tex, "VERTICAL",
        CreateColor(bottom[1], bottom[2], bottom[3], bottom[4] or 1), CreateColor(top[1], top[2], top[3], top[4] or 1))
    if not ok then
        tex:SetVertexColor((top[1] + bottom[1]) / 2, (top[2] + bottom[2]) / 2, (top[3] + bottom[3]) / 2, top[4] or 1)
    end
end

-- (3.1.0) le même, de gauche (left) à droite (right)
function T.ShadeH(tex, left, right)
    tex:SetTexture(WHITE)
    local ok = CreateColor and tex.SetGradient and pcall(tex.SetGradient, tex, "HORIZONTAL",
        CreateColor(left[1], left[2], left[3], left[4] or 1), CreateColor(right[1], right[2], right[3], right[4] or 1))
    if not ok then
        tex:SetVertexColor((left[1] + right[1]) / 2, (left[2] + right[2]) / 2, (left[3] + right[3]) / 2,
            ((left[4] or 1) + (right[4] or 1)) / 2)
    end
end

-- le disque qui couvre size pixels sans être réduit plus de deux fois
local function CircleFile(size)
    return MEDIA .. ((size <= 16 and "Circle16") or (size <= 32 and "Circle32") or "Circle64")
end

local function Tint(tex, c) tex:SetVertexColor(c[1], c[2], c[3], c[4] or 1) end

function T.Disc(parent, size, color, layer, sub)
    -- (thème Simple poli : un disque fait à sa taille exacte en pixels, Shapes.lua)
    if W.Poli and W.Poli() then return W.Sh.Tex(parent, "disc", size, color, layer, sub) end
    local t = parent:CreateTexture(nil, layer or "ARTWORK", nil, sub)
    t:SetSize(size, size)
    t:SetTexture(CircleFile(size))
    Tint(t, color)
    return t
end

-- Un rectangle aux coins arrondis, en morceaux opaques qui ne se chevauchent pas : une colonne au
-- milieu, une bande de chaque côté, un quart de disque dans chaque coin arrondi.
-- out : de combien il dépasse de host, un nombre ou { gauche, droite, haut, bas } (négatif : en
-- retrait) ; r : le rayon ; which : nil (tous les coins), "top" ou "bottom" (les coins de ce côté).
function T.Round(host, out, r, layer, sub, which)
    local L, R, U, D
    if type(out) == "table" then L, R, U, D = out[1], out[2], out[3], out[4] else L, R, U, D = out, out, out, out end
    local top, bottom = which ~= "bottom", which ~= "top"
    layer = layer or "BACKGROUND"
    local shape = { rects = {}, tops = {}, bottoms = {} }
    local function rect(a1, x1, y1, a2, x2, y2)
        local t = host:CreateTexture(nil, layer, nil, sub)
        t:SetTexture(WHITE)
        t:SetPoint("TOPLEFT", host, a1, x1, y1)
        t:SetPoint("BOTTOMRIGHT", host, a2, x2, y2)
        shape.rects[#shape.rects + 1] = t
    end
    rect("TOPLEFT", -L + r, U, "BOTTOMRIGHT", R - r, -D)
    rect("TOPLEFT", -L, U - (top and r or 0), "BOTTOMLEFT", -L + r, -D + (bottom and r or 0))
    rect("TOPRIGHT", R - r, U - (top and r or 0), "BOTTOMRIGHT", R, -D + (bottom and r or 0))
    local file = CircleFile(2 * r)
    local function corner(point, x, y, l, rr, t, b, list)
        local q = host:CreateTexture(nil, layer, nil, sub)
        q:SetTexture(file)
        q:SetTexCoord(l, rr, t, b)
        q:SetSize(r, r)
        q:SetPoint(point, host, point, x, y)
        list[#list + 1] = q
    end
    if top then
        corner("TOPLEFT", -L, U, 0, 0.5, 0, 0.5, shape.tops)
        corner("TOPRIGHT", R, U, 0.5, 1, 0, 0.5, shape.tops)
    end
    if bottom then
        corner("BOTTOMLEFT", -L, -D, 0, 0.5, 0.5, 1, shape.bottoms)
        corner("BOTTOMRIGHT", R, -D, 0.5, 1, 0.5, 1, shape.bottoms)
    end
    function shape:SetColor(c)
        for _, list in ipairs({ self.rects, self.tops, self.bottoms }) do
            for _, t in ipairs(list) do Tint(t, c) end
        end
    end
    -- un dégradé du haut vers le bas : les coins prennent la couleur de leur bord
    function shape:Shade(topC, bottomC)
        for _, t in ipairs(self.rects) do T.Shade(t, topC, bottomC) end
        for _, t in ipairs(self.tops) do Tint(t, topC) end
        for _, t in ipairs(self.bottoms) do Tint(t, bottomC) end
    end
    return shape
end

-- un trait d'un pixel tout autour de anchor (f par défaut), à "out" pixels au-dehors (1 : juste contre lui)
function T.Ring(f, c, out, layer, anchor)
    -- (thème Simple poli : d'un pixel exact, Shapes.lua ; SetColor, Show, Hide comme avant)
    if W.Poli and W.Poli() then
        return W.Sh.Box(f, { at = anchor, r = 0, insetPx = -out, edge = c, edgeLayer = layer or "BACKGROUND", edgeSub = -8 }).edge
    end
    anchor = anchor or f
    local edges = {}
    local function edge(a1, x1, y1, a2, x2, y2, w, h)
        local t = W.Rect(f, c, layer or "BACKGROUND", -8)
        t:SetPoint(a1, anchor, a1, x1, y1)
        t:SetPoint(a2, anchor, a2, x2, y2)
        if w then t:SetWidth(w) else t:SetHeight(h) end
        edges[#edges + 1] = t
    end
    edge("TOPLEFT", -out, out, "TOPRIGHT", out, out, nil, 1)
    edge("BOTTOMLEFT", -out, -out, "BOTTOMRIGHT", out, -out, nil, 1)
    edge("TOPLEFT", -out, out, "BOTTOMLEFT", -out, -out, 1, nil)
    edge("TOPRIGHT", out, out, "BOTTOMRIGHT", out, -out, 1, nil)
    function edges:SetColor(col) for i = 1, 4 do W.Paint(self[i], col) end end
    function edges:Show() for i = 1, 4 do self[i]:Show() end end
    function edges:Hide() for i = 1, 4 do self[i]:Hide() end end
    return edges
end

-- une petite image teintée : la flèche de tri, les chevrons, le losange
-- (thème Simple poli : celles qui existent à chaque taille, faites au pixel exact, Shapes.lua)
local POLI_ICON = { Gear = "gear", Chevron = "chevron", ChevronLeft = "chevronleft", Check = "check" }
function T.Icon(parent, file, size, color, layer)
    if POLI_ICON[file] and W.Poli and W.Poli() then return W.Sh.Tex(parent, POLI_ICON[file], size, color, layer) end
    local t = parent:CreateTexture(nil, layer or "ARTWORK")
    t:SetTexture(MEDIA .. file)
    t:SetSize(size, size)
    Tint(t, color)
    return t
end

-- le chevron d'un bouton : en bas après le texte (un menu), ou à gauche avant lui (Retour)
function T.Chevron(b, kind)
    local left = (kind == "left")
    b.chevron = T.Icon(b, left and "ChevronLeft" or "Chevron", 9, T.dore and T.GOLD or W.C.accent, "OVERLAY")
    b.pad = 39                                   -- 12 de chaque côté, le chevron et son écart
    b.label:ClearAllPoints()
    b.label:SetPoint("CENTER", left and 7.5 or -7.5, 0)
    if left then b.chevron:SetPoint("RIGHT", b.label, "LEFT", -6, 0) else b.chevron:SetPoint("LEFT", b.label, "RIGHT", 6, 0) end
end

-- le fond d'une liste : noir, un liseré ; la liste et ses titres de colonnes posés dedans
function T.Well(parent)
    local w = CreateFrame("Frame", nil, parent)
    w.bg = W.Rect(w, T.WELL)
    w.bg:SetAllPoints()
    w.edge = W.Border(w, T.WELL_EDGE)
    return w
end

function T.InWell(well, header, list)
    if header then
        header:ClearAllPoints()
        header:SetPoint("TOPLEFT", well, "TOPLEFT", 1, -1)
        header:SetPoint("TOPRIGHT", well, "TOPRIGHT", -1, -1)
    end
    list:ClearAllPoints()
    if header then list:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, 0) else list:SetPoint("TOPLEFT", well, "TOPLEFT", 1, -1) end
    list:SetPoint("BOTTOMRIGHT", well, "BOTTOMRIGHT", -1, 1)
end

-- la bande des titres de colonnes : fond, filet doré sombre
function T.HeadBand(h)
    h.bg = W.Rect(h, T.HEAD_BG)
    h.bg:SetAllPoints()
    local line = W.Rect(h, T.HEAD_LINE, "BORDER")
    line:SetPoint("BOTTOMLEFT")
    line:SetPoint("BOTTOMRIGHT")
    line:SetHeight(1)
end

-- la flèche d'une colonne triée, juste après son titre (avant lui si la colonne est à droite)
function T.HeadArrow(b, justify)
    b.arrow = T.Icon(b, "Arrow", 8, T.WHITE, "OVERLAY")
    b.arrow:Hide()
    b.just = justify or "LEFT"
end

function T.HeadMark(b, on, desc)
    b.label:ClearAllPoints()
    b.arrow:ClearAllPoints()
    if not on then
        b.label:SetAllPoints()
        b.arrow:Hide()
        return
    end
    b.arrow:SetTexCoord(0, 1, desc and 0 or 1, desc and 1 or 0)     -- en bas : du plus grand au plus petit
    if b.just == "RIGHT" then
        b.label:SetPoint("TOPLEFT")
        b.label:SetPoint("BOTTOMRIGHT", -12, 0)
        b.arrow:SetPoint("RIGHT", b, "RIGHT", 0, 0)
    else
        b.label:SetAllPoints()
        local x = math.min((b.label:GetStringWidth() or 0) + 4, math.max(0, (b:GetWidth() or 60) - 8))
        b.arrow:SetPoint("LEFT", b, "LEFT", x, 0)
    end
    b.arrow:Show()
end

-- les colonnes du thème Doré : les largeurs fixes, dans l'ordre (la colonne souple garde la sienne) ;
-- celles du thème Simple sont celles de la liste telle qu'écrite. Gardées pour chaque T.Apply.
function T.Widths(spec, widths)
    local base = {}
    for _, c in ipairs(spec) do
        if not c.flex then base[#base + 1] = c.w end
    end
    local e = { spec = spec, base = base, dore = {} }
    for i = 1, #base do e.dore[i] = widths[i] or base[i] end
    columns[#columns + 1] = e
    SetWidths(e)
end

-- une carte : fond dégradé, liseré (doré au survol), un reflet clair sous le bord du haut
function T.CardBox(c)
    c.bg = W.Rect(c, T.WELL)
    c.bg:SetAllPoints()
    T.Shade(c.bg, hex("19191c"), hex("121214"))
    c.edge = W.Border(c, T.CARD_EDGE)
    local shine = W.Rect(c, hex("272524"), "BORDER", 1)
    shine:SetPoint("TOPLEFT", 1, -1)
    shine:SetPoint("TOPRIGHT", -1, -1)
    shine:SetHeight(1)
end

-- une carte de chiffres (l'Or, la fiche d'un joueur) : un titre, un montant, une petite ligne
function T.StatCard(parent)
    local c = CreateFrame("Frame", nil, parent)
    c:SetHeight(T.CARD_H)
    T.CardBox(c)
    c.label = W.Text(c, F.label, T.GOLD_DIM)
    c.label:SetPoint("TOPLEFT", 14, -11)
    c.label:SetPoint("TOPRIGHT", -14, -11)
    c.value = W.Text(c, F.num, T.WHITE)
    c.value:SetPoint("LEFT", c, "TOPLEFT", 14, -38)
    c.value:SetPoint("RIGHT", c, "TOPRIGHT", -14, -38)
    c.sub = W.Text(c, F.tiny, C.muted)
    c.sub:SetPoint("BOTTOMLEFT", 14, 10)
    c.sub:SetPoint("BOTTOMRIGHT", -14, 10)
    return c
end

-- les pastilles de risque : fond, liseré, texte (couleurs déjà mêlées au fond noir des listes)
local PILL = {
    high = { hex("2d1213"), hex("6d1f1f"), hex("ff8a80") },
    mid  = { hex("2a1e13"), hex("6c4621"), hex("ffb366") },
    low  = { hex("142016"), hex("2a4f2b"), hex("8fe08c") },
    ign  = { hex("161618"), hex("3a3a3f"), hex("a3a3a9") },
    watch = { hex("1f1828"), hex("4e3a70"), hex("c59bff") },
    ok   = { hex("142016"), hex("2a4f2b"), hex("8fe08c") },
}
-- et dans le thème Simple : un fond translucide de la couleur du texte
local function SimplePill(key)
    if key == "ign" then return C.btn, C.faint end
    if key == "watch" then return { 0.77, 0.61, 1, 0.18 }, { 0.77, 0.61, 1, 1 } end
    local c = (key == "high" and C.red) or (key == "mid" and C.orange) or C.green
    local a = (key == "high" and 0.20) or (key == "mid" and 0.18) or 0.14
    return { c[1], c[2], c[3], a }, c
end

function T.PillShape(p, h)
    p.ring = T.Round(p, 0, h / 2, "BACKGROUND", 1)
    p.fill = T.Round(p, -1, h / 2 - 1, "BACKGROUND", 2)
end

function T.PillColors(p, key)
    if p.ring then
        local c = PILL[key]
        p.fill:SetColor(c[1]); p.ring:SetColor(c[2]); W.Color(p.text, c[3])
    else
        local bg, fg = SimplePill(key)
        W.Paint(p.bg, bg); W.Color(p.text, fg)
        if p.edge then p.edge:SetColor(key == "ign" and C.btnEdge or { fg[1], fg[2], fg[3], 0.45 }) end
    end
end

-- Un groupe de boutons collés (la période, le type de ligne) : le bouton choisi est doré.
-- items : { { clé, texte, ctx = contexte } } ; le texte est une clé de traduction (ns.Tr, avec son
-- contexte) : au changement de langue, chaque bouton reprend son texte et sa largeur (Relabel).
-- group.buttons[clé]:SetActive(on)
local SEG_TEXT, SEG_ON, SEG_HOT = hex("c9c9ce"), hex("282310"), hex("1b1b1d")
function T.Segment(parent, items, onPick)
    local g = CreateFrame("Frame", nil, parent)
    g:SetHeight(26)
    g.bg = W.Rect(g, hex("101012"))
    g.bg:SetAllPoints()
    g.edge = W.Border(g, hex("34343a"))
    T.Ring(g, T.BLACK, 1)
    g.buttons, g.order = {}, {}
    for _, it in ipairs(items) do
        local key = it[1]
        local b = CreateFrame("Button", nil, g)
        b:SetHeight(26)
        b.bg = W.Rect(b, SEG_ON)
        b.bg:SetAllPoints()
        b.bg:Hide()
        b.edge = W.Border(b, T.FRAME_GOLD)
        b.edge:SetColor({ 0, 0, 0, 0 })
        b.label = W.Text(b, F.small, SEG_TEXT, "CENTER")
        b.label:SetPoint("CENTER", 0, 0)
        b.key, b.ctx = it[2], it.ctx
        function b:SetActive(on)
            self.active = on
            W.Paint(self.bg, on and SEG_ON or SEG_HOT)
            if on then self.bg:Show() else self.bg:Hide() end
            self.edge:SetColor(on and T.FRAME_GOLD or { 0, 0, 0, 0 })
            W.Color(self.label, on and T.GOLD or SEG_TEXT)
        end
        b:SetScript("OnEnter", function(self)
            if not self.active then W.Paint(self.bg, SEG_HOT); self.bg:Show(); W.Color(self.label, T.WHITE) end
        end)
        b:SetScript("OnLeave", function(self)
            if not self.active then self.bg:Hide(); W.Color(self.label, SEG_TEXT) end
        end)
        b:SetScript("OnClick", function() onPick(key) end)
        g.buttons[key] = b
        g.order[#g.order + 1] = b
    end
    -- les textes dans la langue choisie, chaque bouton à sa largeur, collés les uns aux autres
    function g:Relabel()
        local x = 0
        for _, b in ipairs(self.order) do
            b.label:SetText(Tr(b.key, b.ctx))
            local w = math.floor((b.label:GetStringWidth() or 30) + 22)
            b:SetWidth(w)
            b:ClearAllPoints()
            b:SetPoint("LEFT", self, "LEFT", x, 0)
            x = x + w
        end
        self:SetWidth(math.max(1, x))
    end
    g:Relabel()
    segments[#segments + 1] = g
    return g
end

-- la pastille rouge d'un compte (onglet Gualeux)
function T.Badge(parent)
    local b = CreateFrame("Frame", nil, parent)
    b:SetSize(18, 18)
    b.ring = T.Round(b, 0, 9, "ARTWORK", 0)
    b.ring:SetColor(T.BLACK)
    b.shine = T.Round(b, -1, 8, "ARTWORK", 1)
    b.shine:SetColor(hex("ce5b4f"))
    b.fill = T.Round(b, -2, 7, "ARTWORK", 2)
    b.fill:SetColor(hex("b3261e"))
    b.text = W.Text(b, F.tiny, T.WHITE, "CENTER")
    b.text:SetPoint("CENTER", 0, 0)
    function b:SetCount(n)
        self.text:SetText(n)
        self:SetWidth(math.max(18, math.floor((self.text:GetStringWidth() or 8) + 10)))
    end
    return b
end

-- Un onglet du bas, accroché sous la fenêtre (son haut passe sous le cadre) : le choisi est plus
-- haut, son bord doré et son texte blanc ; ses coins du bas arrondis.
local TAB_BG, TAB_ON, TAB_HOT = hex("141416"), hex("111113"), hex("18181b")
-- red : le texte en rouge (l'onglet des gualeux) au lieu de doré
function T.Tab(parent, label, onClick, red)
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(23)
    b.outline = T.Round(b, { 1, 1, 0, 1 }, 7, "BACKGROUND", 0, "bottom")
    b.outline:SetColor(T.BLACK)
    b.border = T.Round(b, 0, 6, "BACKGROUND", 1, "bottom")
    b.fill = T.Round(b, { -2, -2, 0, -2 }, 4, "BACKGROUND", 2, "bottom")
    b.ink = red and { off = hex("ff6b5b"), hot = hex("ff9a8e"), on = hex("ff8a80") }
        or { off = T.GOLD, hot = T.GOLD_HOT, on = T.WHITE }
    b.label = W.Text(b, F.tab, b.ink.off, "CENTER")
    b.badge = T.Badge(b)
    b.badge:SetPoint("LEFT", b.label, "RIGHT", 8, 0)
    b.badge:Hide()
    b:SetScript("OnEnter", function(self)
        if not self.active then W.Color(self.label, self.ink.hot); self.fill:SetColor(TAB_HOT) end
    end)
    b:SetScript("OnLeave", function(self)
        if not self.active then W.Color(self.label, self.ink.off); self.fill:SetColor(TAB_BG) end
    end)
    b:SetScript("OnClick", function(self) onClick(self) end)
    function b:SetActive(on)
        self.active = on
        self:SetHeight(on and 27 or 23)
        self.fill:SetColor(on and TAB_ON or TAB_BG)
        self.border:SetColor(on and T.FRAME_GOLD or T.FRAME_DARK)
        W.Color(self.label, on and self.ink.on or self.ink.off)
        self:SetLabel(self.text, self.count)
    end
    -- le texte (une clé de traduction, ns.Tr), et le compte dans sa pastille rouge (rien à zéro) ;
    -- centrés sur la hauteur entière de l'onglet, cadre compris
    function b:SetLabel(text, count)
        self.text, self.count = text, count
        self.label:SetText(Tr(text))
        local pad = self.active and 18 or 16
        local w = (self.label:GetStringWidth() or 60) + 2 * pad
        self.label:ClearAllPoints()
        if count and count > 0 then
            self.badge:SetCount(count)
            self.badge:Show()
            w = w + self.badge:GetWidth() + 8
            self.label:SetPoint("LEFT", self, "LEFT", pad, 1.5)
        else
            self.badge:Hide()
            self.label:SetPoint("CENTER", self, "CENTER", 0, 1.5)
        end
        self:SetWidth(math.floor(w + 0.5))
    end
    b:SetActive(false)
    b:SetLabel(label)
    tabs[#tabs + 1] = b
    return b
end

-- le bouton rouge « N gualeux détectés » de l'en-tête (caché à zéro)
local WATCH_BG, WATCH_RING, WATCH_HOT, WATCH_HOT_RING = hex("2c1a1c"), hex("74262a"), hex("3c1d1e"), hex("882a28")
function T.WatchPill(parent, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(28)
    b.ring = T.Round(b, 0, 14, "BACKGROUND", 1)
    b.fill = T.Round(b, -1, 13, "BACKGROUND", 2)
    b.ring:SetColor(WATCH_RING)
    b.fill:SetColor(WATCH_BG)
    b.dotRing = T.Disc(b, 12, hex("5a2222"), "ARTWORK", 0)
    b.dotRing:SetPoint("LEFT", 8, 0)
    b.dot = T.Disc(b, 8, hex("e53935"), "ARTWORK", 1)
    b.dot:SetPoint("CENTER", b.dotRing, "CENTER", 0, 0)
    b.label = W.Text(b, F.body, hex("f2f2f2"))
    b.label:SetPoint("LEFT", 26, 0)
    b:SetScript("OnEnter", function(self) self.fill:SetColor(WATCH_HOT); self.ring:SetColor(WATCH_HOT_RING) end)
    b:SetScript("OnLeave", function(self) self.fill:SetColor(WATCH_BG); self.ring:SetColor(WATCH_RING) end)
    b:SetScript("OnClick", function() onClick() end)
    function b:SetCount(n)
        if not n or n <= 0 then self:Hide(); return end
        self.label:SetText(W.Plural(n, "gualeux détecté", "gualeux détectés"))
        self:SetWidth(math.floor((self.label:GetStringWidth() or 120) + 38))
        self:Show()
    end
    return b
end

-- « Nouvelle mise à jour » (2.16.0) : un point rouge qui luit et clignote, et le mot, sans numéro (une
-- plus récente a pu sortir depuis). Caché tant qu'aucune mise à jour n'attend (GBW.UpdateWaiting).
-- Thème Doré : dans la barre du titre, à gauche de l'engrenage ; Simple : dans l'en-tête, avant la recherche.
local UPD_RED, UPD_RING = hex("e53935"), hex("5a2222")
local UPD_PERIOD = 1.4               -- un battement, en secondes
-- le battement : 0 (éteint) à 1 (plein), doux à l'aller comme au retour
function T.Pulse(t)
    local k = 0.5 - 0.5 * math.cos(((t or 0) % UPD_PERIOD) / UPD_PERIOD * 2 * math.pi)
    return k * k * (3 - 2 * k)
end
-- le point rouge, sa lueur et son battement (aussi sur le bouton de la minicarte, MinimapButton.lua)
function T.RedDot(parent, size)
    local d = {}
    d.glow = parent:CreateTexture(nil, "OVERLAY", nil, 2)
    d.glow:SetTexture(MEDIA .. "Halo")
    d.glow:SetSize(size * 3.6, size * 3.6)
    d.glow:SetBlendMode("ADD")
    d.glow:SetVertexColor(1, 0.20, 0.16, 1)
    d.ring = T.Disc(parent, size + 4, UPD_RING, "OVERLAY", 0)
    d.dot = T.Disc(parent, size, UPD_RED, "OVERLAY", 1)
    d.dot:SetPoint("CENTER", d.ring, "CENTER", 0, 0)
    d.glow:SetPoint("CENTER", d.ring, "CENTER", 0, 0)
    function d.Beat(t)
        local k = T.Pulse(t)
        d.glow:SetAlpha(0.10 + 0.90 * k)
        d.dot:SetAlpha(0.55 + 0.45 * k)
    end
    return d
end
function T.UpdateBadge(parent)
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(T.dore and 22 or 26)
    if T.dore then
        b.ring = T.Round(b, 0, 11, "BACKGROUND", 1)
        b.fill = T.Round(b, -1, 10, "BACKGROUND", 2)
        b.ring:SetColor(WATCH_RING)
        b.fill:SetColor(WATCH_BG)
    elseif W.Poli() then
        -- (thème Simple poli : une pilule)
        b.fill = W.Panel(b, { 0.94, 0.44, 0.44, 0.08 }, { 0.94, 0.44, 0.44, 0.34 }, 99)
    else
        b.fill = W.Rect(b, { 0.94, 0.44, 0.44, 0.08 }, "BACKGROUND")
        b.fill:SetAllPoints()
        W.Border(b, { 0.94, 0.44, 0.44, 0.38 })
    end
    b.red = T.RedDot(b, 8)
    b.red.ring:SetPoint("LEFT", b, "LEFT", 8, 0)
    b.label = W.Text(b, T.dore and F.small or F.body, hex("f2f2f2"))
    b.label:SetPoint("LEFT", b, "LEFT", 26, T.dore and 0.5 or 0)
    W.Label(b.label, "Nouvelle mise à jour")
    -- la largeur suit le mot tel qu'il est mesuré (la langue peut changer, la police arriver après)
    function b:Fit()
        local w = math.floor((self.label:GetStringWidth() or 0) + 38)
        if w < 80 then w = 160 end
        if w ~= self.fitted then self.fitted = w; self:SetWidth(w) end
    end
    b:SetScript("OnUpdate", function(self)
        self:Fit()
        self.red.Beat(GetTime())
    end)
    b:SetScript("OnEnter", function(self)
        if T.dore then self.fill:SetColor(WATCH_HOT); self.ring:SetColor(WATCH_HOT_RING) end
        W.Tip(self, { "Nouvelle mise à jour", "Une version plus récente de Guild Bank Watch est sortie.",
            "Quitte le jeu, mets l'addon à jour avec le lanceur ou CurseForge, puis relance le jeu." }, "ANCHOR_BOTTOM")
    end)
    b:SetScript("OnLeave", function(self)
        if T.dore then self.fill:SetColor(WATCH_BG); self.ring:SetColor(WATCH_RING) end
        W.Untip(self)
    end)
    b:Fit()
    b.red.Beat(0)
    b:Hide()
    return b
end


-- ---------------------------------------------------------------------------
-- La vue Onglets : une carte par onglet de la banque, et l'or
-- ---------------------------------------------------------------------------
function T.TabCard(parent, onClick)
    local c = CreateFrame("Button", nil, parent)
    T.CardBox(c)
    c.read = W.Text(c, F.tiny, C.faint, "RIGHT")
    c.read:SetPoint("RIGHT", c, "TOPRIGHT", -14, -20)
    c.title = W.Text(c, F.card, T.GOLD)
    c.title:SetPoint("LEFT", c, "TOPLEFT", 14, -20)
    c.title:SetPoint("RIGHT", c.read, "LEFT", -8, 0)
    c.barBg = W.Rect(c, hex("262628"), "ARTWORK")
    c.barBg:SetPoint("TOPLEFT", 14, -35)
    c.barBg:SetPoint("TOPRIGHT", -14, -35)
    c.barBg:SetHeight(5)
    c.barIn = W.Rect(c, hex("4caf50"), "ARTWORK", 1)
    c.barIn:SetPoint("TOPLEFT", c.barBg, "TOPLEFT")
    c.barIn:SetHeight(5)
    c.barOut = W.Rect(c, hex("d9473b"), "ARTWORK", 1)
    c.barOut:SetPoint("TOPRIGHT", c.barBg, "TOPRIGHT")
    c.barOut:SetHeight(5)
    c.stats = {}
    for i = 1, 3 do
        c.stats[i] = { label = W.Text(c, F.tiny, C.faint), value = W.Text(c, F.mid, T.WHITE), sub = W.Text(c, F.tiny, C.muted) }
    end
    c.top = W.Text(c, F.small, C.muted)
    c.top:SetPoint("LEFT", c, "TOPLEFT", 14, -107)
    c.top:SetPoint("RIGHT", c, "TOPRIGHT", -14, -107)
    c:SetScript("OnEnter", function(self) self.edge:SetColor(T.FRAME_GOLD) end)
    c:SetScript("OnLeave", function(self) self.edge:SetColor(T.CARD_EDGE) end)
    c:SetScript("OnClick", function(self) onClick(self) end)
    return c
end

-- la carte prend sa largeur : ses trois colonnes de chiffres se la partagent
function T.PlaceTabCard(c, cw)
    c.barW = cw - 28
    local colW = math.floor((cw - 28 - 12) / 3)
    for i, st in ipairs(c.stats) do
        local x = 14 + (i - 1) * (colW + 6)
        for _, part in ipairs({ { st.label, -53 }, { st.value, -70 }, { st.sub, -87 } }) do
            part[1]:ClearAllPoints()
            part[1]:SetPoint("LEFT", c, "TOPLEFT", x, part[2])
            part[1]:SetWidth(colW)
        end
    end
end

-- s : le bilan de l'onglet ; repairN : le nombre de réparations (l'or seulement)
function T.FillTabCard(c, title, s, read, takers, repairN)
    c.title:SetText(title)
    c.read:SetText(read)
    local inV, outV = s and s.inV or 0, s and s.outV or 0
    local total, bw = inV + outV, c.barW or 200
    if total > 0 then
        local wi = math.floor(bw * inV / total + 0.5)
        if wi > 0 then c.barIn:SetWidth(wi); c.barIn:Show() else c.barIn:Hide() end
        if bw - wi > 0 then c.barOut:SetWidth(bw - wi); c.barOut:Show() else c.barOut:Hide() end
    else
        c.barIn:Hide(); c.barOut:Hide()
    end
    local inN, outN = s and s.inN or 0, s and s.outN or 0
    local rows = {
        { Tr("Entré"), W.Money(inV, true), W.Plural(inN, "dépôt", "dépôts") },
        { Tr("Sorti"), W.Money(outV, true), W.Plural(outN, "retrait", "retraits") },
    }
    -- (« 1 fois » : en anglais « once »)
    if repairN and s and s.repair > 0 then
        rows[3] = { Tr("Réparations"), W.Money(s.repair, true),
            string.format(Tr("%s fois", W.One(repairN) and "one" or nil), W.Group(repairN)) }
    end
    for i, st in ipairs(c.stats) do
        local r = rows[i]
        for j, part in ipairs({ st.label, st.value, st.sub }) do
            if r then part:SetText(r[j]); part:Show() else part:Hide() end
        end
    end
    c.top:SetText(takers)
end

-- ---------------------------------------------------------------------------
-- La fiche d'un joueur : la boîte des raisons, un losange devant chacune
-- ---------------------------------------------------------------------------
local REASON_STEP, REASON_LINES = 19, 6
function T.ReasonBox(why)
    why.bg = W.Rect(why, T.WELL)
    why.bg:SetAllPoints()
    why.edge = W.Border(why, T.WELL_EDGE)
    why.lines, why.marks = {}, {}
    for i = 1, REASON_LINES do
        local y = -(8 + 7.5 + (i - 1) * REASON_STEP)
        local m = T.Icon(why, "Diamond", 9, hex("ffa040"))
        m:SetPoint("CENTER", why, "TOPLEFT", 14.5, y)
        local fs = W.Text(why, F.small, C.text)
        fs:SetPoint("LEFT", why, "TOPLEFT", 26, y)
        fs:SetPoint("RIGHT", why, "TOPRIGHT", -12, y)
        why.marks[i], why.lines[i] = m, fs
    end
end

-- alert : des raisons de surveiller ce joueur (orangé) ; n : le nombre de lignes montrées
function T.Reasons(why, alert, n)
    W.Paint(why.bg, alert and hex("231d19") or hex("1a1a1c"))
    why.edge:SetColor(alert and hex("5b3f23") or T.WELL_EDGE)
    local mark = alert and hex("ffa040") or hex("5e5e64")
    for i, m in ipairs(why.marks) do
        Tint(m, mark)
        if i <= n then m:Show() else m:Hide() end
    end
    why:SetHeight(REASON_STEP * math.max(1, n) + 12)
end

-- l'icône d'un objet de la fiche : un liseré noir, un anneau doré au survol
function T.IconFrame(b)
    b.ring = T.Ring(b, T.BLACK, 1, "BACKGROUND")
    b.hot = T.Ring(b, T.FRAME_GOLD, 2, "BACKGROUND")
    b.hot:Hide()
end

-- ---------------------------------------------------------------------------
-- Le cadre de la fenêtre dans le thème Doré
-- ---------------------------------------------------------------------------
-- ctx : close, dragStart, dragStop, setPeriod(clé), openWatch, open(vue), search(texte), find(texte),
-- export, resizeStart, resizeStop, statusTip, periods ({ clé, texte }), views ({ clé, texte }),
-- gear(parent) (le bouton des Réglages)
-- Renvoie : content, guild, sub, search, status, csv, watch, gear, tabs[clé], periods[clé], PlaceRight
function T.Chrome(f, ctx)
    local out = { tabs = {}, periods = {} }
    -- le cadre : trois anneaux (noir, doré, brun) et le fond, aux coins arrondis
    T.Round(f, 3, 9, "BACKGROUND", -8):SetColor(hex("2a1f0b"))
    T.Round(f, 2, 8, "BACKGROUND", -7):SetColor(T.FRAME_GOLD)
    T.Round(f, 1, 7, "BACKGROUND", -6):SetColor(T.BLACK)
    T.Round(f, 0, 6, "BACKGROUND", -5):Shade(hex("18181b"), hex("111113"))
    -- le sceau dépasse en haut à gauche, les onglets en bas : ils restent dans l'écran
    if f.SetClampRectInsets then f:SetClampRectInsets(-22, 3, 26, -30) end

    -- la barre du titre : on déplace la fenêtre en la tirant
    local tb = CreateFrame("Frame", nil, f)
    tb:SetPoint("TOPLEFT")
    tb:SetPoint("TOPRIGHT")
    tb:SetHeight(T.TITLE_H)
    T.Round(tb, 0, 6, "BACKGROUND", 0, "top"):Shade(hex("232226"), hex("1a191c"))
    local tline = W.Rect(tb, T.HEAD_LINE, "BORDER")
    tline:SetPoint("BOTTOMLEFT")
    tline:SetPoint("BOTTOMRIGHT")
    tline:SetHeight(1)
    local title = W.Text(tb, F.title, T.GOLD, "CENTER")
    title:SetPoint("CENTER", 0, 0)
    title:SetText("Guild Bank Watch")
    local close = W.Button(tb, "×", ctx.close, { w = 18, h = 18, red = true, font = F.title, color = hex("f3d27a") })
    close:SetPoint("RIGHT", -5, 0)
    -- l'engrenage des Réglages, à gauche de la croix
    if ctx.gear then
        out.gear = ctx.gear(tb)
        out.gear:SetPoint("RIGHT", close, "LEFT", -4, 0)
    end
    -- la mise à jour qui attend (2.16.0), à gauche de l'engrenage
    out.update = T.UpdateBadge(tb)
    out.update:SetPoint("RIGHT", out.gear or close, "LEFT", -10, 0)

    -- le sceau, à cheval sur le coin
    local seal = CreateFrame("Frame", nil, f)
    seal:SetSize(62, 62)
    seal:SetPoint("TOPLEFT", f, "TOPLEFT", -22, 26)
    seal:SetFrameLevel((f:GetFrameLevel() or 1) + 8)
    local sealTex = seal:CreateTexture(nil, "ARTWORK")
    sealTex:SetTexture(MEDIA .. "Seal")
    sealTex:SetAllPoints()

    -- l'en-tête : la guilde, la période, les gualeux
    local head = CreateFrame("Frame", nil, f)
    head:SetPoint("TOPLEFT", 0, -T.TITLE_H)
    head:SetPoint("TOPRIGHT", 0, -T.TITLE_H)
    head:SetHeight(T.HEAD_H)
    for _, d in ipairs({ tb, head }) do
        d:EnableMouse(true)
        d:RegisterForDrag("LeftButton")
        d:SetScript("OnDragStart", ctx.dragStart)
        d:SetScript("OnDragStop", ctx.dragStop)
    end
    out.watch = T.WatchPill(head, ctx.openWatch)
    out.watch:SetPoint("RIGHT", -T.PAD, 0)
    out.watch:Hide()
    local seg = T.Segment(head, ctx.periods, ctx.setPeriod)
    for k, b in pairs(seg.buttons) do out.periods[k] = b end
    local plabel = W.Text(head, F.small, C.muted, "RIGHT")
    W.Label(plabel, "Période")
    out.periodBox = { seg, plabel }          -- (cachés sur l'onglet Loterie, qui a sa propre période)
    out.guild = W.Text(head, F.name, T.GOLD)
    out.guild:SetPoint("TOPLEFT", 56, -10)
    out.guild:SetPoint("RIGHT", plabel, "LEFT", -16, 0)
    out.sub = W.Text(head, F.small, C.muted)
    out.sub:SetPoint("TOPLEFT", out.guild, "BOTTOMLEFT", 0, -3)
    out.sub:SetPoint("RIGHT", plabel, "LEFT", -16, 0)
    -- la période à droite, ou à gauche du bouton rouge quand il est là
    function out.PlaceRight(watchShown)
        seg:ClearAllPoints()
        if watchShown then seg:SetPoint("RIGHT", out.watch, "LEFT", -14, 0) else seg:SetPoint("RIGHT", head, "RIGHT", -T.PAD, 0) end
        plabel:ClearAllPoints()
        plabel:SetPoint("RIGHT", seg, "LEFT", -14, 0)
    end
    out.PlaceRight(false)

    -- la bande des outils : la recherche ; chaque vue y pose les siens après elle
    local tools = CreateFrame("Frame", nil, f)
    tools:SetPoint("TOPLEFT", 0, -(T.TITLE_H + T.HEAD_H))
    tools:SetPoint("TOPRIGHT", 0, -(T.TITLE_H + T.HEAD_H))
    tools:SetHeight(T.TOOLS_H)
    tools:SetFrameLevel((f:GetFrameLevel() or 1) + 4)
    out.search = W.Search(tools, "Rechercher un joueur ou un objet", ctx.search, ctx.find)
    out.search:SetSize(T.SEARCH_W, 28)
    out.search:SetPoint("LEFT", T.PAD, 0)

    -- le pied : d'où viennent les lignes, l'export, la poignée
    local foot = CreateFrame("Frame", nil, f)
    foot:SetPoint("BOTTOMLEFT")
    foot:SetPoint("BOTTOMRIGHT")
    foot:SetHeight(T.FOOT_H)
    out.status = W.Text(foot, F.small, hex("8c8c92"))
    out.status:SetPoint("LEFT", T.PAD, 0)
    local hit = CreateFrame("Frame", nil, foot)
    hit:SetPoint("TOPLEFT", foot, "TOPLEFT", 10, 0)
    hit:SetPoint("BOTTOMRIGHT", foot, "BOTTOMRIGHT", -200, 0)
    hit:EnableMouse(true)
    hit:SetScript("OnEnter", function(self) W.Tip(self, ctx.statusTip, "ANCHOR_TOP") end)
    hit:SetScript("OnLeave", function(self) W.Untip(self) end)
    local grip = CreateFrame("Button", nil, f)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", -3, 3)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", ctx.resizeStart)
    grip:SetScript("OnMouseUp", ctx.resizeStop)
    out.csv = W.Button(foot, "Exporter en CSV", ctx.export, { h = 24, red = true, pad = 28,
        tip = { "Exporter en CSV", "Les lignes affichées, pour un tableur." } })
    out.csv:SetPoint("RIGHT", foot, "RIGHT", -44, 0)

    -- les onglets, accrochés sous la fenêtre : leur haut passe sous les anneaux du cadre
    local nav = CreateFrame("Frame", nil, f)
    nav:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 16, -3)
    nav:SetSize(600, 27)
    local prev
    for _, v in ipairs(ctx.views) do
        local key = v[1]
        local b = T.Tab(nav, v[2], function() ctx.open(key) end, v.red)
        if prev then b:SetPoint("TOPLEFT", prev, "TOPRIGHT", 3, 0) else b:SetPoint("TOPLEFT", nav, "TOPLEFT", 0, 0) end
        out.tabs[key] = b
        prev = b
    end

    local content = CreateFrame("Frame", nil, f)
    content:SetPoint("TOPLEFT", 0, -(T.TITLE_H + T.HEAD_H))
    content:SetPoint("BOTTOMRIGHT", 0, T.FOOT_H)
    out.content = content
    return out
end


-- au changement de langue : les groupes de boutons reprennent leurs textes et leurs largeurs, les
-- onglets du bas leur texte (leur compte gardé). La fenêtre se refait ensuite (ns.SetLang).
ns.OnLang(function()
    for _, g in ipairs(segments) do g:Relabel() end
    for _, b in ipairs(tabs) do b:SetLabel(b.text, b.count) end
end)

ns.AddEN({
    ["Période"] = "Period",
    ["Entré"] = "In",
    ["Sorti"] = "Out",
    ["Réparations"] = "Repairs",
    ["dépôt"] = "deposit",
    ["dépôts"] = "deposits",
    ["retrait"] = "withdrawal",
    ["retraits"] = "withdrawals",
    ["%s fois"] = "%s times",
    ["one\1%s fois"] = "once",
    ["gualeux détecté"] = "leech detected",
    ["gualeux détectés"] = "leeches detected",
    ["Nouvelle mise à jour"] = "Update available",
    ["Une version plus récente de Guild Bank Watch est sortie."] = "A newer version of Guild Bank Watch is out.",
    ["Quitte le jeu, mets l'addon à jour avec le lanceur ou CurseForge, puis relance le jeu."] =
        "Quit the game, update the addon with the launcher or CurseForge, then start the game again.",
    ["Exporter en CSV"] = "Export to CSV",
    ["Les lignes affichées, pour un tableur."] = "The entries on screen, for a spreadsheet.",
    ["Rechercher un joueur ou un objet"] = "Search players or items",
})

T.Apply(ns.ThemeChoice)
