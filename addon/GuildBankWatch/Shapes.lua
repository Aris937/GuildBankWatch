-- Guild Bank Watch - Les formes du thème Simple (coins arrondis, ronds, icônes, ombre)
--
-- Le jeu étire mal une image : réduite, elle est en escalier (ou floue avec un filtre). Ici chaque
-- coin, chaque rond et chaque icône est une image faite à sa taille exacte en pixels de l'écran
-- (Developpement/tools/simple_media.py, atlas Media/Simple_*, leur place dans ShapeAtlas.lua) et posée
-- sur exactement autant de pixels : un pixel de l'image sur un pixel de l'écran, à toutes les échelles.
-- Les traits font exactement un pixel. Tout est recalculé quand l'échelle de l'interface change.
-- Un jeu qui n'a pas redémarré depuis la mise à jour ne connaît pas encore ces fichiers : le thème
-- Simple garde alors ses formes d'avant (Sh.Ok).

local ADDON, ns = ...
local W = ns.W
local A = ns.ShapeAtlas
local Sh = {}
ns.Sh, W.Sh = Sh, Sh

local MEDIA = "Interface\\AddOns\\" .. ADDON .. "\\Media\\"
local WHITE = MEDIA .. "White"
local floor, max, min = math.floor, math.max, math.min

-- ---------------------------------------------------------------------------
-- Le pixel
-- ---------------------------------------------------------------------------
local function Factor()
    if PixelUtil and PixelUtil.GetPixelToUIUnitFactor then
        local f = PixelUtil.GetPixelToUIUnitFactor()
        if type(f) == "number" and f > 0 then return f end
    end
    if GetPhysicalScreenSize then
        local _, h = GetPhysicalScreenSize()
        if type(h) == "number" and h > 0 then return 768 / h end
    end
    return 1
end

-- la taille d'un pixel de l'écran, en unités de region
function Sh.Unit(region)
    local s = region and region.GetEffectiveScale and region:GetEffectiveScale()
    if type(s) ~= "number" or s <= 0 then s = 1 end
    return Factor() / s
end

-- v unités arrondies au pixel entier le plus proche (au moins lo pixels), et ce pixel
local function Px(v, u, lo)
    return max(lo or 0, floor(v / u + 0.5)), u
end

-- ---------------------------------------------------------------------------
-- Les images sont-elles chargées ?
-- ---------------------------------------------------------------------------
local ok
function Sh.Ok()
    if ok ~= nil then return ok end
    if type(A) ~= "table" or not A.corner or not UIParent then ok = false; return ok end
    local probe = UIParent:CreateTexture(nil, "BACKGROUND")
    probe:SetTexture(MEDIA .. A.corner.file)
    -- (GetTextureFileID : nil pour un fichier que le jeu ne trouve pas, mesuré en jeu le 2026-12-16)
    ok = not probe.GetTextureFileID or probe:GetTextureFileID() ~= nil
    probe:Hide()
    return ok
end

-- le thème Simple dessiné avec ces formes (Widgets.lua le dit faux tant que ce fichier n'est pas chargé :
-- un jeu qui n'a pas redémarré depuis la mise à jour ne charge pas un fichier nouveau)
function W.Poli()
    return not W.dore and Sh.Ok()
end

-- ---------------------------------------------------------------------------
-- Les cases des atlas
-- ---------------------------------------------------------------------------
local function Cell(fam, n)
    local a = A[fam]
    if n < a.min then n = a.min elseif n > a.max then n = a.max end
    local c = a.cells[n]
    return MEDIA .. a.file, c[1] / a.w, (c[1] + n) / a.w, c[2] / a.h, (c[2] + n) / a.h, n
end

local function SetCell(t, fam, n, fx, fy)
    local file, l, r, top, b, nn = Cell(fam, n)
    if t.gbwFile ~= file then t:SetTexture(file); t.gbwFile = file end
    if fx then l, r = r, l end
    if fy then top, b = b, top end
    t:SetTexCoord(l, r, top, b)
    return nn
end

local function Tint(t, c)
    if c then t:SetVertexColor(c[1], c[2], c[3], c[4] or 1) end
end

local function Plain(host, layer, sub)
    local t = host:CreateTexture(nil, layer, nil, sub)
    t:SetTexture(WHITE)
    return t
end

-- tout ce qui se recalcule quand l'échelle change
local all = setmetatable({}, { __mode = "k" })
function Sh.RefitAll()
    for o in pairs(all) do o:Refit() end
end

-- o:Refit() aussi quand l'échelle change (o gardé par celui qui l'appelle : la liste ne le retient pas)
function Sh.Track(o) all[o] = true; return o end
local events = CreateFrame("Frame")
events:RegisterEvent("UI_SCALE_CHANGED")
events:RegisterEvent("DISPLAY_SIZE_CHANGED")
events:SetScript("OnEvent", function() C_Timer.After(0, Sh.RefitAll) end)

local CORNERS = {
    all = { true, true, true, true }, top = { true, true, false, false }, bottom = { false, false, true, true },
    left = { true, false, true, false }, right = { false, true, false, true }, none = { false, false, false, false },
}

-- ---------------------------------------------------------------------------
-- Un rectangle aux coins arrondis : un fond (uni ou en dégradé) et un liseré d'un pixel, dedans
-- ---------------------------------------------------------------------------
-- host : le cadre qui porte ses images. o : at (le cadre dont il prend la place, host par défaut :
-- le fond groupé de plusieurs boutons, dessiné sous eux), r (rayon en unités ; un grand nombre fait une pilule), layer, sub,
-- edgeLayer, edgeSub, corners ("all", "top", "bottom", "left", "right", "none"), inset (en unités,
-- un nombre ou { gauche, droite, haut, bas } ; négatif : il déborde du cadre), insetPx (le même en pixels
-- de l'écran : un trait juste autour, à toutes les échelles), rPx (des pixels ajoutés au rayon).
-- Le fond et le liseré ont chacun leur poignée, qui se conduit comme une texture pour le reste du code :
-- box.fill (SetColorTexture, SetVertexColor, Shade, Show, Hide, SetShown, IsShown), box.edge (SetColor, Show, Hide).
local Box = {}
Box.__index = Box

local Fill, Edge = {}, {}
Fill.__index, Edge.__index = Fill, Edge

function Sh.Box(host, o)
    o = o or {}
    local b = setmetatable({ host = host, at = o.at or host, r = o.r or 6, layer = o.layer or "BACKGROUND", sub = o.sub or 0,
        edgeLayer = o.edgeLayer or "BORDER", edgeSub = o.edgeSub or 0, inset = o.inset or 0,
        insetPx = o.insetPx, rPx = o.rPx or 0, corners = CORNERS[o.corners or "all"] or CORNERS.all }, Box)
    b.fill = setmetatable({ box = b, shown = true, gbwShape = true }, Fill)
    b.edge = setmetatable({ box = b, shown = true, gbwShape = true }, Edge)
    all[b] = true
    if o.fill then b.fill:SetColor(o.fill) end
    if o.edge then b.edge:SetColor(o.edge) end
    if b.at.HookScript then
        b.at:HookScript("OnSizeChanged", function() b:Refit() end)
    end
    return b
end

-- les morceaux du fond : trois bandes qui ne se recouvrent pas et quatre coins
function Box:MakeFill()
    if self.fp then return end
    local fp = { bands = {}, corners = {} }
    for i = 1, 3 do fp.bands[i] = Plain(self.host, self.layer, self.sub) end
    for i = 1, 4 do fp.corners[i] = self.host:CreateTexture(nil, self.layer, nil, self.sub) end
    self.fp = fp
    self.key = nil
    if self.fill.alpha then self.fill:SetAlpha(self.fill.alpha) end
    self:Refit()
end

-- les morceaux du liseré : quatre traits d'un pixel et quatre coins
function Box:MakeEdge()
    if self.ep then return end
    local ep = { lines = {}, corners = {} }
    for i = 1, 4 do ep.lines[i] = Plain(self.host, self.edgeLayer, self.edgeSub) end
    for i = 1, 4 do ep.corners[i] = self.host:CreateTexture(nil, self.edgeLayer, nil, self.edgeSub) end
    self.ep = ep
    self.key = nil
    if self.edge.alpha then self.edge:SetAlpha(self.edge.alpha) end
    self:Refit()
end

function Box:SetRadius(r) self.r = r; self.key = nil; self:Refit() end
-- les coins arrondis : "all", "top", "bottom", "left", "right", "none"
function Box:SetCorners(name)
    local c = CORNERS[name] or CORNERS.all
    if c ~= self.corners then self.corners = c; self.key = nil; self:Refit() end
end

-- un coin à sa place : sa case de l'atlas (fam, N pixels), retournée pour les autres coins que celui du haut à gauche
local function Corner(q, fam, N, u, host, point, x, y, fx, fy)
    local nn = SetCell(q, fam, N, fx, fy)
    q:SetSize(nn * u, nn * u)
    q:SetPoint(point, host, point, x, y)
end

function Box:Refit()
    local host = self.at
    local u = Sh.Unit(self.host)
    local ins = self.insetPx or self.inset
    local L, R, T, B
    if type(ins) == "table" then L, R, T, B = ins[1], ins[2], ins[3], ins[4] else L, R, T, B = ins, ins, ins, ins end
    if self.insetPx then
        L, R, T, B = L * u, R * u, T * u, B * u
    else
        -- (les retraits arrondis au pixel : les bords tombent sur des pixels entiers comme les coins)
        L, R, T, B = floor(L / u + 0.5) * u, floor(R / u + 0.5) * u, floor(T / u + 0.5) * u, floor(B / u + 0.5) * u
    end
    local N = Px(self.r, u, 0) + self.rPx
    -- (le rayon jamais plus grand que la moitié du côté le plus court : une pilule ; un cadre encore sans
    -- taille n'a pas de coins, il les prend quand il change de taille, OnSizeChanged)
    local w, h = host:GetWidth(), host:GetHeight()
    if type(w) == "number" and type(h) == "number" then
        local wp, hp = floor((w - L - R) / u + 0.5), floor((h - T - B) / u + 0.5)
        N = max(0, min(N, floor(min(wp, hp) / 2)))
    end
    N = min(N, A.corner.max)
    local c = self.corners
    -- (rien n'a changé depuis la dernière fois : les morceaux, accrochés au cadre, l'ont suivi d'eux-mêmes)
    local k = self.key
    if k and k[1] == N and k[2] == u and k[3] == L and k[4] == R and k[5] == T and k[6] == B and k[7] == c then return end
    if k then k[1], k[2], k[3], k[4], k[5], k[6], k[7] = N, u, L, R, T, B, c else self.key = { N, u, L, R, T, B, c } end
    local n = N * u
    local tl, tr, bl, br = c[1] and N > 0, c[2] and N > 0, c[3] and N > 0, c[4] and N > 0
    local any = tl or tr or bl or br
    local nb = any and n or 0                                      -- (la hauteur des bandes du haut et du bas)
    local fp = self.fp
    if fp then
        local top, mid, bot = fp.bands[1], fp.bands[2], fp.bands[3]
        top:ClearAllPoints(); mid:ClearAllPoints(); bot:ClearAllPoints()
        if any then
            top:SetPoint("TOPLEFT", host, "TOPLEFT", L + (tl and n or 0), -T)
            top:SetPoint("BOTTOMRIGHT", host, "TOPRIGHT", -R - (tr and n or 0), -T - nb)
            bot:SetPoint("TOPLEFT", host, "BOTTOMLEFT", L + (bl and n or 0), B + nb)
            bot:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", -R - (br and n or 0), B)
        end
        mid:SetPoint("TOPLEFT", host, "TOPLEFT", L, -T - nb)
        mid:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", -R, B + nb)
        self.fp.split = any
        local q = fp.corners
        for i = 1, 4 do q[i]:ClearAllPoints() end
        q[1].on, q[2].on, q[3].on, q[4].on = tl, tr, bl, br
        if tl then Corner(q[1], "corner", N, u, host, "TOPLEFT", L, -T, false, false) end
        if tr then Corner(q[2], "corner", N, u, host, "TOPRIGHT", -R, -T, true, false) end
        if bl then Corner(q[3], "corner", N, u, host, "BOTTOMLEFT", L, B, false, true) end
        if br then Corner(q[4], "corner", N, u, host, "BOTTOMRIGHT", -R, B, true, true) end
    end
    local ep = self.ep
    if ep then
        local top, bot, left, right = ep.lines[1], ep.lines[2], ep.lines[3], ep.lines[4]
        for _, t in ipairs(ep.lines) do t:ClearAllPoints() end
        top:SetPoint("TOPLEFT", host, "TOPLEFT", L + (tl and n or 0), -T)
        top:SetPoint("TOPRIGHT", host, "TOPRIGHT", -R - (tr and n or 0), -T)
        top:SetHeight(u)
        bot:SetPoint("BOTTOMLEFT", host, "BOTTOMLEFT", L + (bl and n or 0), B)
        bot:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", -R - (br and n or 0), B)
        bot:SetHeight(u)
        -- (un coin carré : le trait du côté s'arrête un pixel avant, sans repasser sur celui du haut)
        left:SetPoint("TOPLEFT", host, "TOPLEFT", L, -T - (tl and n or u))
        left:SetPoint("BOTTOMLEFT", host, "BOTTOMLEFT", L, B + (bl and n or u))
        left:SetWidth(u)
        right:SetPoint("TOPRIGHT", host, "TOPRIGHT", -R, -T - (tr and n or u))
        right:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", -R, B + (br and n or u))
        right:SetWidth(u)
        local q = ep.corners
        for i = 1, 4 do q[i]:ClearAllPoints() end
        q[1].on, q[2].on, q[3].on, q[4].on = tl, tr, bl, br
        if tl then Corner(q[1], "edge", N, u, host, "TOPLEFT", L, -T, false, false) end
        if tr then Corner(q[2], "edge", N, u, host, "TOPRIGHT", -R, -T, true, false) end
        if bl then Corner(q[3], "edge", N, u, host, "BOTTOMLEFT", L, B, false, true) end
        if br then Corner(q[4], "edge", N, u, host, "BOTTOMRIGHT", -R, B, true, true) end
    end
    self.fill:Apply()
    self.edge:Apply()
end

-- le fond : uni (c) ou en dégradé du haut (top) vers le bas (bottom)
function Fill:SetColor(c)
    self.c, self.top, self.bottom = c, nil, nil
    self.box:MakeFill()
    self:Apply()
end
function Fill:SetColorTexture(r, g, b, a) self:SetColor({ r, g, b, a or 1 }) end
function Fill:SetVertexColor(r, g, b, a) self:SetColor({ r, g, b, a or 1 }) end
function Fill:Shade(top, bottom)
    self.c, self.top, self.bottom = nil, top, bottom
    self.box:MakeFill()
    self:Apply()
end
function Fill:Apply()
    local fp = self.box.fp
    if not fp then return end
    local show = self.shown and (self.c or self.top) ~= nil
    local top, bottom = self.top or self.c, self.bottom or self.c
    for i, t in ipairs(fp.bands) do
        if show and (i == 2 or fp.split) then
            if i == 2 and self.top then
                t:SetVertexColor(1, 1, 1, 1)                -- (le dégradé remplace la teinte d'avant)
                ns.T.Shade(t, top, bottom)
            else
                t:SetTexture(WHITE)
                Tint(t, i == 3 and bottom or top)
            end
            t:Show()
        else
            t:Hide()
        end
    end
    for i, q in ipairs(fp.corners) do
        if show and q.on then Tint(q, i <= 2 and top or bottom); q:Show() else q:Hide() end
    end
end
-- (la transparence de toutes ses pièces, comme SetAlpha d'une texture)
function Fill:SetAlpha(a)
    self.alpha = a
    local fp = self.box.fp
    if not fp then return end
    for _, t in ipairs(fp.bands) do t:SetAlpha(a) end
    for _, q in ipairs(fp.corners) do q:SetAlpha(a) end
end
function Fill:GetAlpha() return self.alpha or 1 end
function Fill:Show() self.shown = true; self:Apply() end
function Fill:Hide() self.shown = false; self:Apply() end
function Fill:SetShown(v) if v then self:Show() else self:Hide() end end
function Fill:IsShown() return self.shown end

function Edge:SetColor(c)
    self.c = c
    if c then self.box:MakeEdge() end
    self:Apply()
end
function Edge:Apply()
    local ep = self.box.ep
    if not ep then return end
    local show = self.shown and self.c ~= nil and (self.c[4] or 1) > 0
    for _, t in ipairs(ep.lines) do
        if show then Tint(t, self.c); t:Show() else t:Hide() end
    end
    for _, q in ipairs(ep.corners) do
        if show and q.on then Tint(q, self.c); q:Show() else q:Hide() end
    end
end
function Edge:SetAlpha(a)
    self.alpha = a
    local ep = self.box.ep
    if not ep then return end
    for _, t in ipairs(ep.lines) do t:SetAlpha(a) end
    for _, q in ipairs(ep.corners) do q:SetAlpha(a) end
end
function Edge:Show() self.shown = true; self:Apply() end
function Edge:Hide() self.shown = false; self:Apply() end
function Edge:SetShown(v) if v then self:Show() else self:Hide() end end

function Box:Show() self.fill:Show(); self.edge:Show() end
function Box:Hide() self.fill:Hide(); self.edge:Hide() end
function Box:SetShown(v) if v then self:Show() else self:Hide() end end

-- ---------------------------------------------------------------------------
-- Une image d'une seule pièce : un rond, un anneau, une icône
-- ---------------------------------------------------------------------------
-- fam : "disc", "ring1", "ring2", ou une icône ("check", "close", "chevron", "chevronleft", "search",
-- "gear", "grip") ; units : son côté. Une vraie texture : SetPoint, SetVertexColor, Show, Hide.
-- t:SetFlip(fx, fy) la retourne (la flèche de tri vers le bas) ; t:SetUnits(units) change sa taille.
local function TexRefit(t)
    local parent = t:GetParent()
    local u = Sh.Unit(parent)
    local n = Px(t.gbwUnits, u, 1)
    -- (t:Match(o) : la même parité que o, en pixels, pour que deux images centrées l'une sur l'autre
    -- tombent pile au même centre)
    local o = t.gbwMatch
    if o then
        local m = type(o) == "number" and Px(o, u, 1) or Px(o.gbwUnits, Sh.Unit(o:GetParent()), 1)
        if (m - n) % 2 == 1 then n = n + 1 end
    end
    local nn = SetCell(t, t.gbwFam, n, t.gbwFx, t.gbwFy)
    t:SetSize(nn * u, nn * u)
end

function Sh.Tex(parent, fam, units, color, layer, sub)
    local t = parent:CreateTexture(nil, layer or "ARTWORK", nil, sub or 0)
    t.gbwFam, t.gbwUnits = fam, units
    t.Refit = TexRefit
    function t:SetUnits(v) self.gbwUnits = v; self:Refit() end
    function t:SetFlip(fx, fy) self.gbwFx, self.gbwFy = fx, fy; self:Refit() end
    -- (o : une autre de ces images, ou un côté en unités, celui du cadre où elle est centrée)
    function t:Match(o) self.gbwMatch = o; self:Refit() end
    t:Refit()
    Tint(t, color)
    all[t] = true
    return t
end

-- le côté en pixels entiers qu'aurait une image de units unités dans parent (pour centrer au pixel)
function Sh.PixelSize(parent, units)
    local u = Sh.Unit(parent)
    return Px(units, u, 1), u
end

-- ---------------------------------------------------------------------------
-- Un trait d'exactement un pixel ; vertical : en hauteur
-- ---------------------------------------------------------------------------
local function LineRefit(t)
    local u = Sh.Unit(t:GetParent())
    if t.gbwVertical then t:SetWidth(u) else t:SetHeight(u) end
end

function Sh.Line(parent, c, layer, sub, vertical)
    local t = Plain(parent, layer or "BORDER", sub or 0)
    Tint(t, c)
    t.gbwVertical = vertical
    t.Refit = LineRefit
    t:Refit()
    all[t] = true
    return t
end

-- ---------------------------------------------------------------------------
-- L'ombre douce autour d'une fenêtre aux coins de r unités
-- ---------------------------------------------------------------------------
local Shadow = {}
Shadow.__index = Shadow

function Sh.Shadow(host, r)
    local s = setmetatable({ host = host, r = r, corners = {}, sides = {} }, Shadow)
    for i = 1, 8 do
        local t = host:CreateTexture(nil, "BACKGROUND", nil, -8)
        t:SetVertexColor(0, 0, 0, 1)                   -- (l'image est blanche : l'ombre la teint en noir)
        if i <= 4 then s.corners[i] = t else s.sides[i - 4] = t end
    end
    all[s] = true
    s:Refit()
    return s
end

function Shadow:Refit()
    local a, host = A.shadow, self.host
    local u = Sh.Unit(host)
    local R = min(a.max, max(a.min, Px(self.r, u, 0)))
    local S, K = a.spread, a.reach
    local cell = a.cells[R]
    -- (le coin va jusqu'à R + K pixels le long des bords : plus loin que le flou de l'ombre, là où
    -- le bord droit a déjà son profil ; sans couture avec les bandes)
    local size = R + S + K
    local l, r, t, b = cell[1] / a.w, (cell[1] + size) / a.w, cell[2] / a.h, (cell[2] + size) / a.h
    local file = MEDIA .. a.file
    local spots = { { "TOPLEFT", -S, S, false, false }, { "TOPRIGHT", S, S, true, false },
        { "BOTTOMLEFT", -S, -S, false, true }, { "BOTTOMRIGHT", S, -S, true, true } }
    for i, sp in ipairs(spots) do
        local q = self.corners[i]
        q:SetTexture(file)
        local ll, rr, tt, bb = l, r, t, b
        if sp[4] then ll, rr = rr, ll end
        if sp[5] then tt, bb = bb, tt end
        q:SetTexCoord(ll, rr, tt, bb)
        q:SetSize(size * u, size * u)
        q:ClearAllPoints()
        q:SetPoint(sp[1], host, sp[1], sp[2] * u, sp[3] * u)
    end
    -- les bords : le profil (du bord de la fenêtre vers le dehors), pris sur la ligne du milieu de sa
    -- case, étiré le long du bord ; une case couchée (side) pour la droite et la gauche, une debout
    -- (sideV) pour le bas et le haut
    local x0, x1 = a.side[1] / a.w, (a.side[1] + S) / a.w
    local ym = (a.side[2] + 1) / a.h
    local y0, y1 = a.sideV[2] / a.h, (a.sideV[2] + S) / a.h
    local xm = (a.sideV[1] + 1) / a.w
    local n = (R + K) * u
    local left, right, top, bottom = self.sides[1], self.sides[2], self.sides[3], self.sides[4]
    for _, q in ipairs(self.sides) do q:SetTexture(file); q:ClearAllPoints() end
    right:SetTexCoord(x0, x1, ym, ym)
    right:SetPoint("TOPLEFT", host, "TOPRIGHT", 0, -n)
    right:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", S * u, n)
    left:SetTexCoord(x1, x0, ym, ym)
    left:SetPoint("TOPLEFT", host, "TOPLEFT", -S * u, -n)
    left:SetPoint("BOTTOMRIGHT", host, "BOTTOMLEFT", 0, n)
    top:SetTexCoord(xm, xm, y1, y0)
    top:SetPoint("TOPLEFT", host, "TOPLEFT", n, S * u)
    top:SetPoint("BOTTOMRIGHT", host, "TOPRIGHT", -n, 0)
    bottom:SetTexCoord(xm, xm, y0, y1)
    bottom:SetPoint("TOPLEFT", host, "BOTTOMLEFT", n, 0)
    bottom:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", -n, -S * u)
end
