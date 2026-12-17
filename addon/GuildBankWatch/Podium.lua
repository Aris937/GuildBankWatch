-- Guild Bank Watch : le podium du classement des gagnants (3.2.0), dans l'onglet Loterie.
-- Les trois plus gros gagnants des loteries depuis le début, sur trois stèles : la plus haute au centre pour
-- le 1er, le 2e à gauche, le 3e à droite ; le pseudo dans la couleur de sa classe, ses lots en po, la médaille
-- gravée de sa place ; sur le 1er, une couronne entre deux branches de laurier sous un rai de lumière où
-- monte une poussière d'or. Les images sont dans Media/Podium_<thème>.tga (Developpement/tools/podium_media.py,
-- d'après la maquette validée), leur place dans PodiumAtlas.lua.
--
-- Tout bouge par les animations du jeu (déplacement, fondu, taille), sans calcul à chaque image :
-- l'apparition à chaque ouverture (les stèles sortent du sol, 3e, 2e puis 1er, en 0,62 s en tout), puis la
-- poussière, la lueur qui respire, le reflet qui passe sur la médaille d'or ; tout s'arrête quand l'onglet
-- est caché. Le podium est dessiné pour une scène de 442 sur 322 ; plus petite, elle est réduite d'un bloc.

local ADDON, ns = ...
local GBW, W, T, UI = ns.GBW, ns.W, ns.T, ns.UI
local C, F = W.C, W.F
local P = {}
ns.Podium = P

local MEDIA = "Interface\\AddOns\\" .. ADDON .. "\\Media\\"
local STAGE_W, STAGE_H = 442, 322
local FLOOR = STAGE_H - 34                 -- le sol, depuis le haut de la scène
local PW, SPACING, CAP, CORNICE, BASE = 110, 132, 7, 12, 10
local HEIGHT = { 126, 98, 82 }             -- du sol au haut de chaque stèle
local MEDAL_R = { 22, 19, 14 }
-- Un pseudo ou des lots, au plus, selon la place autour de chaque stèle : le 1er a toute la largeur ; le pseudo
-- du 2e passe au-dessus du dessus du 1er, ses lots non ; tout ce qui est du 3e est à la hauteur du 1er. La place
-- entre deux stèles : 2 x (132 - 126 / 2) - 4 = 134.
local NAME_W = { 260, 170, 134 }
local LOTS_W = { 260, 134, 134 }
P.RISE, P.STAGGER, P.TEXT_AFTER, P.CREST_AT = 0.26, 0.06, 0.2, 0.36
-- les grains de poussière autour de la couronne : décalage, taille, départ (s)
local MOTES = { { -30, -58, 1.6, 0.0 }, { 24, -46, 1.3, 1.3 }, { -8, -70, 1.1, 2.4 }, { 40, -64, 1.5, 3.3 }, { -44, -32, 1.2, 4.1 },
    { 6, -40, 1.4, 4.9 }, { 62, -4, 1.2, 0.7 }, { -66, 6, 1.5, 3.8 }, { 70, 26, 1.1, 2.0 }, { -74, 34, 1.3, 5.4 } }

-- les polices du podium, à elles (les thèmes changent la taille des leurs) : le pseudo et les lots du 1er,
-- puis ceux des deux autres ; un point de plus dans le thème Doré (P.New)
local function Font(name, path)
    local f = CreateFont(name)
    f:SetShadowOffset(1, -1)
    f:SetShadowColor(0, 0, 0, 0.75)
    return f
end
local NAME = { Font("GBWFontPodName1"), Font("GBWFontPodName"), Font("GBWFontPodNameSmall") }
local LOTS = { Font("GBWFontPodLots1"), Font("GBWFontPodLots") }
local function SizeFonts()
    local more = T.dore and 1 or 0
    NAME[1]:SetFont(W.HEAD, 17 + more, ""); NAME[2]:SetFont(W.HEAD, 15 + more, ""); NAME[3]:SetFont(W.HEAD, 13 + more, "")
    LOTS[1]:SetFont(W.BODY, 18 + more, ""); LOTS[2]:SetFont(W.BODY, 16 + more, "")
end
-- (un pseudo trop long pour sa place : la police d'en dessous, puis coupé avec « ... » s'il l'est encore)
local NAME_FONTS = { { NAME[1], NAME[2] }, { NAME[2], NAME[3] }, { NAME[2], NAME[3] } }
local function Wide(fs)
    return (fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth()) or fs:GetStringWidth() or 0
end

-- la place du centre de chaque stèle, depuis le milieu de la scène
local function X(r) return (r == 1) and 0 or ((r == 2) and -SPACING or SPACING) end
-- le haut d'une stèle (son dessus compris), depuis le haut de la scène
local function Top(r) return FLOOR - HEIGHT[r] - CAP end

-- une pièce de l'atlas du thème, à sa taille
local function Piece(parent, name, layer, sub)
    local atlas = ns.PodiumAtlas
    local set = T.dore and atlas.dore or atlas.simple
    local c = set[name]
    local s = atlas.size
    local t = parent:CreateTexture(nil, layer or "ARTWORK", nil, sub or 0)
    t:SetTexture(MEDIA .. set.file)
    t:SetTexCoord(c[1] / s, (c[1] + c[3]) / s, c[2] / s, (c[2] + c[4]) / s)
    t:SetSize(c[3], c[4])
    return t
end

-- un trait plein d'un pixel (le creux du panneau, les filets dorés)
local function Bar(parent, c, x, y, w, h, layer, sub)
    local t = W.Rect(parent, c, layer or "ARTWORK", sub or 2)
    t:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
    t:SetSize(w, h)
    return t
end

-- ---------------------------------------------------------------------------
-- Les animations : chacune posée une fois, jouée à l'ouverture
-- ---------------------------------------------------------------------------
-- (un groupe d'animations, s'il y en a dans ce jeu ; sinon rien ne bouge et tout est à sa place)
local function Group(f, loop)
    local g = f.CreateAnimationGroup and f:CreateAnimationGroup()
    if not g or not g.CreateAnimation then return nil end
    if loop and g.SetLooping then g:SetLooping(loop) end
    return g
end
local function Move(g, order, x, y, dur, delay, smooth)
    local a = g:CreateAnimation("Translation")
    a:SetOrder(order)
    a:SetOffset(x, y)
    a:SetDuration(dur)
    if delay and delay > 0 then a:SetStartDelay(delay) end
    if smooth and a.SetSmoothing then a:SetSmoothing(smooth) end
    return a
end
local function Fade(g, order, from, to, dur, delay, smooth)
    local a = g:CreateAnimation("Alpha")
    a:SetOrder(order)
    a:SetFromAlpha(from)
    a:SetToAlpha(to)
    a:SetDuration(dur)
    if delay and delay > 0 then a:SetStartDelay(delay) end
    if smooth and a.SetSmoothing then a:SetSmoothing(smooth) end
    return a
end
-- (une taille relative : le jeu multiplie entre elles les animations de taille d'un groupe, celles qui sont
-- finies gardant la leur jusqu'à sa fin ; de from à to, c'est donc grandir de to / from)
local function Grow(g, order, from, to, dur, delay, smooth)
    local a = g:CreateAnimation("Scale")
    a:SetOrder(order)
    a:SetScale(to / from, to / from)
    a:SetDuration(dur)
    if delay and delay > 0 then a:SetStartDelay(delay) end
    if smooth and a.SetSmoothing then a:SetSmoothing(smooth) end
    return a
end

-- une stèle qui sort du sol : d'abord sous le sol (caché par la coupe), puis elle monte un peu trop haut et
-- se pose ; son reflet fait l'inverse sous le sol
local function Rise(f, h, delay, down)
    local g = Group(f)
    if not g then return nil end
    local s = down and -1 or 1
    Move(g, 1, 0, -s * h, 0)
    Move(g, 2, 0, s * (h + 2), P.RISE * 0.82, delay, "OUT")
    Move(g, 3, 0, -s * 2, P.RISE * 0.18, 0, "IN_OUT")
    return g
end

-- un texte ou une image qui arrive : en fondu, de 6 pixels plus bas
local function Arrive(f, delay)
    local g = Group(f)
    if not g then return nil end
    Fade(g, 1, 1, 0, 0)
    Move(g, 1, 0, -6, 0)
    Fade(g, 2, 0, 1, 0.16, delay, "OUT")
    Move(g, 2, 0, 6, 0.16, delay, "OUT")
    return g
end

-- ---------------------------------------------------------------------------
-- Une stèle
-- ---------------------------------------------------------------------------
local function Stone(stage, r)
    local dore = T.dore
    local H = HEIGHT[r]
    local s = CreateFrame("Frame", nil, stage.above)
    s:SetSize(PW + 16, H + CAP)
    s:SetPoint("BOTTOM", stage.above, "BOTTOM", X(r), 0)
    -- le dessus, la corniche et son filet de métal, le fût, le socle
    s.cap = Piece(s, "cap", "ARTWORK", 0)
    s.cap:SetPoint("TOP", s, "TOP", 0, 0)
    s.cornice = Piece(s, "cornice" .. r, "ARTWORK", 0)
    s.cornice:SetPoint("TOP", s, "TOP", 0, -CAP)
    local shaftH = H - CORNICE - BASE
    s.shaft = Piece(s, "shaft", "BACKGROUND", 0)
    s.shaft:SetSize(PW, shaftH)
    s.shaft:SetPoint("TOP", s, "TOP", 0, -(CAP + CORNICE))
    s.foot = Piece(s, "foot" .. r, "ARTWORK", 0)
    s.foot:SetPoint("BOTTOM", s, "BOTTOM", 0, 0)
    -- le panneau en creux : son fond, son bord sombre en haut et à gauche, clair en bas et à droite
    local px, py = 8 + 10, CAP + CORNICE + 8
    local pw, ph = PW - 20, shaftH - 16
    s.panel = Piece(s, "panel", "BORDER", 0)
    s.panel:SetSize(pw, ph)
    s.panel:SetPoint("TOPLEFT", s, "TOPLEFT", px, -py)
    Bar(s, { 0, 0, 0, 0.6 }, px, py, pw, 1)
    Bar(s, { 0, 0, 0, 0.6 }, px, py + 1, 1, ph - 1)
    local light = { 1, 1, 1, dore and 0.05 or 0.07 }
    Bar(s, light, px + 1, py + ph - 1, pw - 1, 1)
    Bar(s, light, px + pw - 1, py + 1, 1, ph - 2)
    if dore then
        -- un filet doré dans le panneau, et une équerre dorée à chaque coin
        local gold = { 0.86, 0.69, 0.3, 0.55 }
        Bar(s, gold, px + 3, py + 3, pw - 6, 1)
        Bar(s, gold, px + 3, py + ph - 4, pw - 6, 1)
        Bar(s, gold, px + 3, py + 4, 1, ph - 8)
        Bar(s, gold, px + pw - 4, py + 4, 1, ph - 8)
        local solid = { 0.93, 0.77, 0.37, 1 }
        for _, k in ipairs({ { 0, 0, 1, 1 }, { 1, 0, -1, 1 }, { 0, 1, 1, -1 }, { 1, 1, -1, -1 } }) do
            local cx = (k[1] == 0) and (px + 3) or (px + pw - 3)
            local cy = (k[2] == 0) and (py + 3) or (py + ph - 3)
            Bar(s, solid, (k[3] > 0) and cx or (cx - 7), (k[4] > 0) and cy or (cy - 2), 7, 2, "ARTWORK", 3)
            Bar(s, solid, (k[3] > 0) and cx or (cx - 2), (k[4] > 0) and cy or (cy - 7), 2, 7, "ARTWORK", 3)
        end
    end
    -- la médaille, au milieu du panneau
    s.medal = Piece(s, "medal" .. r, "ARTWORK", 4)
    s.medal:SetPoint("CENTER", s, "TOPLEFT", px + pw / 2, -(py + ph / 2))
    if r == 1 then
        -- le rai de lumière tombe sur le 1er : son dessus, sa corniche et le haut de son fût le prennent
        s.lit = {}
        for _, part in ipairs({ { s.cap, 1 }, { s.cornice, 0.6 } }) do
            local t = Piece(s, "lit", "ARTWORK", 5)
            t:SetAllPoints(part[1])
            t:SetAlpha(part[2])
            s.lit[#s.lit + 1] = t
        end
        local top = Piece(s, "lit", "BORDER", 1)
        top:SetSize(PW, 34)
        top:SetPoint("TOP", s.shaft, "TOP", 0, 0)
        top:SetAlpha(0.55)
        -- toutes les 5 s, la médaille d'or s'illumine un instant : sa propre image en lumière ajoutée, de sa forme
        -- exacte (un reflet qui passait sous un masque rond ne se voyait pas dans WoW Forever, le 2026-12-17)
        s.glint = Piece(s, "medal1", "ARTWORK", 6)
        s.glint:SetAllPoints(s.medal)
        s.glint:SetBlendMode("ADD")
        s.glint:SetAlpha(0)
        s.sweep = Group(s.glint, "REPEAT")
        if s.sweep then
            Fade(s.sweep, 1, 0, 0.4, 0.3, 4.4, "OUT")
            Fade(s.sweep, 2, 0.4, 0, 0.5, 0, "IN")
        end
    end
    -- au survol : toute la stèle s'éclaire (ses pièces redessinées en lumière ajoutée, à leur forme exacte) ;
    -- l'infobulle du joueur, à droite du podium, à la hauteur de la stèle
    s.hover = CreateFrame("Frame", nil, s)
    s.hover:SetAllPoints(s)
    for _, part in ipairs({ { s.cap, "cap" }, { s.cornice, "cornice" .. r }, { s.shaft, "shaft" }, { s.foot, "foot" .. r } }) do
        local t = Piece(s.hover, part[2], "OVERLAY", 7)
        t:SetAllPoints(part[1])
        t:SetBlendMode("ADD")
        t:SetAlpha(0.14)
    end
    s.hover:Hide()
    s:EnableMouse(true)
    s:SetScript("OnEnter", function(self)
        if not self.who then return end
        self.hover:Show()
        if stage.onTip then stage.onTip(self, self.who) end
    end)
    s:SetScript("OnLeave", function(self) self.hover:Hide(); W.Untip(self) end)
    -- son reflet dans le sol ; la stèle sort du sol et son reflet s'y enfonce (sans coupe, ils arrivent en
    -- fondu : ce qui monte se verrait sous le sol)
    s.reflect = Piece(stage.below, "reflect" .. r, "ARTWORK", 0)
    s.reflect:SetPoint("TOP", stage.below, "TOP", X(r), 0)
    if stage.clips then
        s.rise = Rise(s, H + CAP + 2, P.STAGGER * (3 - r))
        s.sink = Rise(s.reflect, H + CAP + 2, P.STAGGER * (3 - r), true)
    else
        s.rise = Arrive(s, P.STAGGER * (3 - r))
        s.sink = Arrive(s.reflect, P.STAGGER * (3 - r))
    end
    -- son ombre au pied
    s.shadow = Piece(stage.rig, "floor", "BORDER", 2)
    s.shadow:SetSize(PW + 32, 9)
    s.shadow:SetPoint("CENTER", stage.rig, "TOPLEFT", STAGE_W / 2 + X(r), -(FLOOR + 1))
    -- le pseudo et les lots, sur une ombre douce
    local cx = STAGE_W / 2 + X(r)
    s.shade = Piece(stage.rig, "shade", "BORDER", 3)
    -- (jamais plus larges que la place entre deux stèles : un pseudo plus long est coupé)
    s.name = W.Text(stage.rig, NAME[(r == 1) and 1 or 2], C.text, "CENTER", "OVERLAY")
    s.name:SetPoint("CENTER", stage.rig, "TOPLEFT", cx, -(Top(r) - 40))
    s.name:SetWidth(NAME_W[r])
    s.lots = W.Text(stage.rig, LOTS[(r == 1) and 1 or 2], dore and T.GOLD or C.accent, "CENTER", "OVERLAY")
    s.lots:SetPoint("CENTER", stage.rig, "TOPLEFT", cx, -(Top(r) - 19))
    s.lots:SetWidth(LOTS_W[r])
    for _, fs in ipairs({ s.name, s.lots }) do if fs.SetWordWrap then fs:SetWordWrap(false) end end
    s.shade:SetPoint("CENTER", stage.rig, "TOPLEFT", cx, -(Top(r) - 29.5))
    -- (le pseudo, ses lots et leur ombre arrivent ensemble : un cadre pour les trois)
    s.words = CreateFrame("Frame", nil, stage.rig)
    s.words:SetAllPoints(stage.rig)
    for _, part in ipairs({ s.shade, s.name, s.lots }) do part:SetParent(s.words) end
    s.come = Arrive(s.words, P.STAGGER * (3 - r) + P.TEXT_AFTER)
    return s
end

-- ---------------------------------------------------------------------------
-- La scène
-- ---------------------------------------------------------------------------
-- parent : le cadre du podium (son fond est celui des tableaux de l'addon) ; onTip(stèle, joueur) : son
-- infobulle
-- (nil si le jeu ne trouve pas ses images : il ne lit un fichier ajouté par une mise à jour qu'après un
-- redémarrage ; GetTextureFileID donne nil pour un fichier qu'il ne trouve pas, comme pour Shapes.lua)
function P.New(parent, onTip)
    local set = T.dore and ns.PodiumAtlas.dore or ns.PodiumAtlas.simple
    local probe = parent:CreateTexture(nil, "BACKGROUND")
    probe:SetTexture(MEDIA .. set.file)
    local found = not probe.GetTextureFileID or probe:GetTextureFileID() ~= nil
    probe:Hide()
    if not found then return nil end
    SizeFonts()
    local pod = CreateFrame("Frame", nil, parent)
    if T.dore then
        pod.well = T.Well(pod)
        pod.well:SetAllPoints()
    elseif W.Poli and W.Poli() then
        pod.box = W.Sh.Box(pod, { at = pod, r = 8, fill = { 0, 0, 0, 0.22 }, edge = { 1, 1, 1, 0.045 } })
    end
    local stage = CreateFrame("Frame", nil, pod)
    stage:SetPoint("TOPLEFT", 1, -1)
    stage:SetPoint("BOTTOMRIGHT", -1, 1)
    if stage.SetClipsChildren then stage:SetClipsChildren(true) end
    stage.onTip = onTip
    pod.stage = stage
    -- la scène dessinée pour 442 sur 322, posée en bas au milieu, réduite d'un bloc si la place manque
    local rig = CreateFrame("Frame", nil, stage)
    rig:SetSize(STAGE_W, STAGE_H)
    rig:SetPoint("BOTTOM", stage, "BOTTOM", 0, 0)
    stage.rig = rig
    -- le sol : une bande sombre, la lumière de son bord
    -- (sur toute la largeur de la scène, même réduite : Fit l'étire jusqu'à ses bords)
    local floor = W.Rect(rig, { 0, 0, 0, 0.22 }, "BACKGROUND", 1)
    floor:SetPoint("TOPLEFT", rig, "TOPLEFT", 0, -FLOOR)
    floor:SetPoint("BOTTOMRIGHT", rig, "BOTTOMRIGHT", 0, 0)
    stage.floor = floor
    local edge = W.Rect(rig, { 1, 1, 1, 1 }, "BACKGROUND", 2)
    local acc = T.dore and T.GOLD or C.accent
    T.ShadeH(edge, { acc[1], acc[2], acc[3], 0 }, { acc[1], acc[2], acc[3], T.dore and 0.34 or 0.26 })
    edge:SetSize(230, 1)
    edge:SetPoint("TOPRIGHT", rig, "TOPLEFT", STAGE_W / 2, -FLOOR)
    local edge2 = W.Rect(rig, { 1, 1, 1, 1 }, "BACKGROUND", 2)
    T.ShadeH(edge2, { acc[1], acc[2], acc[3], T.dore and 0.34 or 0.26 }, { acc[1], acc[2], acc[3], 0 })
    edge2:SetSize(230, 1)
    edge2:SetPoint("TOPLEFT", rig, "TOPLEFT", STAGE_W / 2, -FLOOR)
    -- le rai de lumière sur le 1er, sa lueur derrière la couronne
    local crestY = Top(1) - 40 - 40
    stage.light = CreateFrame("Frame", nil, rig)
    stage.light:SetAllPoints(rig)
    stage.beam = Piece(stage.light, "beam", "BACKGROUND", 3)
    -- (du haut du podium jusqu'au sol : dans une fenêtre plus haute, la scène reste en bas et le rai s'allonge)
    stage.beam:SetWidth(256)
    stage.beam:SetPoint("TOP", stage, "TOP", 0, 0)
    stage.beam:SetPoint("BOTTOM", rig, "TOPLEFT", STAGE_W / 2, -FLOOR)
    stage.halo = Piece(stage.light, "halo", "BACKGROUND", 4)
    stage.halo:SetSize(124, 124)
    stage.halo:SetPoint("CENTER", rig, "TOPLEFT", STAGE_W / 2, -(crestY + 6))
    stage.lightIn = Arrive(stage.light, P.CREST_AT)
    stage.breathe = Group(stage.halo, "BOUNCE")
    if stage.breathe then Fade(stage.breathe, 1, 0.78, 1, 2, 0, "IN_OUT") end
    -- ce que la coupe du sol laisse voir : les stèles au-dessus, leurs reflets dessous
    stage.above = CreateFrame("Frame", nil, rig)
    stage.above:SetPoint("TOPLEFT", rig, "TOPLEFT", 0, 0)
    stage.above:SetPoint("BOTTOMRIGHT", rig, "TOPRIGHT", 0, -FLOOR)
    stage.clips = stage.above.SetClipsChildren ~= nil
    if stage.clips then stage.above:SetClipsChildren(true) end
    stage.below = CreateFrame("Frame", nil, rig)
    stage.below:SetPoint("TOPLEFT", rig, "TOPLEFT", 0, -FLOOR)
    stage.below:SetPoint("BOTTOMRIGHT", rig, "BOTTOMRIGHT", 0, 0)
    if stage.below.SetClipsChildren then stage.below:SetClipsChildren(true) end
    stage.stones = {}
    for r = 3, 1, -1 do stage.stones[r] = Stone(stage, r) end
    -- la couronne, puis la poussière d'or
    stage.crest = CreateFrame("Frame", nil, rig)
    stage.crest:SetSize(112, 50)
    stage.crest:SetPoint("CENTER", rig, "TOPLEFT", STAGE_W / 2, -(crestY + 1))
    stage.crest.tex = Piece(stage.crest, "crest", "OVERLAY", 0)
    stage.crest.tex:SetAllPoints()
    local cg = Group(stage.crest)
    if cg then
        Fade(cg, 1, 1, 0, 0)
        Grow(cg, 1, 1, 0.55, 0)
        Fade(cg, 2, 0, 1, 0.18, P.CREST_AT, "OUT")
        Grow(cg, 2, 0.55, 1.07, 0.18, P.CREST_AT, "OUT")
        Grow(cg, 3, 1.07, 1, 0.08, 0, "IN_OUT")
    end
    stage.crestIn = cg
    stage.motes = {}
    stage.dust = CreateFrame("Frame", nil, rig)
    stage.dust:SetAllPoints(rig)
    for i, m in ipairs(MOTES) do
        local t = Piece(stage.dust, "mote", "OVERLAY", 1)
        local size = math.floor(m[3] * 6.8 + 0.5)
        t:SetSize(size, size)
        t:SetPoint("CENTER", rig, "TOPLEFT", STAGE_W / 2 + m[1], -(crestY + m[2]))
        t:SetAlpha(0)
        local g = Group(t, "REPEAT")
        if g then
            Fade(g, 1, 0, 0.9, 1.5, m[4] + P.CREST_AT + 0.2, "IN")
            Move(g, 1, 0, 8.5, 1.5, m[4] + P.CREST_AT + 0.2)
            Fade(g, 2, 0.9, 0.55, 2.7, 0)
            Move(g, 2, 0, 15.3, 2.7, 0)
            Fade(g, 3, 0.55, 0, 1.8, 0, "OUT")
            Move(g, 3, 0, 10.2, 1.8, 0)
        end
        stage.motes[i] = { tex = t, anim = g }
    end
    -- (HookScript : SetScript ôterait les crochets déjà posés, celui qui arrondit le fond du thème Simple)
    pod:HookScript("OnSizeChanged", function(self) self:Fit() end)
    -- (chaque fois qu'il apparaît, l'onglet ouvert ou la fenêtre rouverte : l'apparition ; caché, tout s'arrête)
    pod:HookScript("OnShow", function(self) self:Play() end)
    pod:HookScript("OnHide", function(self) self:Stop() end)

    -- la scène réduite d'un bloc quand le cadre est plus petit qu'elle
    function pod:Fit()
        local w, h = self.stage:GetWidth() or STAGE_W, self.stage:GetHeight() or STAGE_H
        local k = math.min(1, w / STAGE_W, h / STAGE_H)
        if k <= 0 then k = 1 end
        k = math.max(0.5, k)
        self.stage.rig:SetScale(k)
        local extra = math.max(0, (w / k - STAGE_W) / 2)
        local floor = self.stage.floor
        floor:ClearAllPoints()
        floor:SetPoint("TOPLEFT", self.stage.rig, "TOPLEFT", -extra, -FLOOR)
        floor:SetPoint("BOTTOMRIGHT", self.stage.rig, "BOTTOMRIGHT", extra, 0)
    end

    -- les trois premiers (list : le classement de L.Ranking), leur couleur de classe par color(joueur)
    function pod:Fill(list, color, coin)
        local st = self.stage
        for r = 1, 3 do
            local s, p = st.stones[r], list[r]
            s.who = p
            local on = p ~= nil
            for _, part in ipairs({ s, s.reflect, s.shadow, s.words }) do if on then part:Show() else part:Hide() end end
            if on then
                local fonts = NAME_FONTS[r]
                s.name:SetText(GBW.Short(p.key))
                for i, font in ipairs(fonts) do
                    s.name:SetFontObject(font)
                    if i == #fonts or Wide(s.name) <= NAME_W[r] then break end
                end
                W.Color(s.name, color(p))
                s.lots:SetText(coin(p.total))
                local w = math.max(math.min(Wide(s.name), NAME_W[r]), math.min(Wide(s.lots), LOTS_W[r]))
                s.shade:SetSize(math.floor(w + 56), 56)
            end
        end
        local first = list[1] ~= nil
        for _, f in ipairs({ st.light, st.crest }) do if first then f:Show() else f:Hide() end end
        for _, m in ipairs(st.motes) do if first then m.tex:Show() else m.tex:Hide() end end
    end

    -- L'ordre de dessin, de bas en haut : le fond du podium (le puits en Doré), le sol et les ombres, le rai de
    -- lumière, les stèles et leurs reflets, les pseudos, la couronne et la poussière. Deux cadres frères au même
    -- niveau n'ont pas d'ordre sûr dans le jeu : chaque niveau est donné, ici et à chaque apparition (la
    -- fenêtre a pu changer de niveau).
    function pod:Order()
        local st = self.stage
        local base = ((self.well and self.well:GetFrameLevel()) or self:GetFrameLevel() or 0) + 1
        st:SetFrameLevel(base)
        st.rig:SetFrameLevel(base + 1)
        st.light:SetFrameLevel(base + 2)
        st.above:SetFrameLevel(base + 3)
        st.below:SetFrameLevel(base + 3)
        for r = 1, 3 do
            local s = st.stones[r]
            s:SetFrameLevel(base + 4)
            s.hover:SetFrameLevel(base + 5)
            s.words:SetFrameLevel(base + 6)
        end
        st.crest:SetFrameLevel(base + 7)
        st.dust:SetFrameLevel(base + 7)
    end

    -- l'apparition, puis ce qui vit ensuite (seulement si le jeu sait animer)
    function pod:Play()
        local st = self.stage
        self:Stop()
        self:Order()
        for r = 3, 1, -1 do
            local s = st.stones[r]
            for _, g in ipairs({ s.rise, s.sink, s.come }) do if g then g:Play() end end
            if s.sweep then s.sweep:Play() end
        end
        for _, g in ipairs({ st.lightIn, st.crestIn, st.breathe }) do if g then g:Play() end end
        for _, m in ipairs(st.motes) do if m.anim then m.anim:Play() end end
    end

    function pod:Stop()
        local st = self.stage
        local function stop(g) if g then g:Stop() end end
        stop(st.lightIn); stop(st.crestIn); stop(st.breathe)
        for r = 1, 3 do
            local s = st.stones[r]
            stop(s.rise); stop(s.sink); stop(s.come); stop(s.sweep)
        end
        for _, m in ipairs(st.motes) do stop(m.anim) end
    end

    pod:Order()
    return pod
end
