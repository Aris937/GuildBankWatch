-- Guild Bank Watch : les trophées de la loterie (3.3.0), dans l'onglet Loterie.
-- Douze trophées : des exploits, gardés pour toujours par le premier qui les réussit (ceux qui les refont
-- après sont listés), et des records, au meilleur et rendus dès qu'ils sont battus. Chacun a une rareté, comme
-- les objets du jeu (Légendaire, Épique, Rare, Peu commun). Un trophée que personne n'a réussi est secret : noir,
-- un point d'interrogation, seule sa rareté se devine.
-- Un trophée débloqué que ce PC n'a pas encore découvert est posé face cachée : la lumière de sa rareté déborde de
-- ses bords, un sceau à sa couleur. Un clic le retourne (0,9 s), une seule fois par carte et par PC, même si son
-- détenteur change ensuite.
-- À gauche, la carte phare : le trophée gagné le plus prestigieux, une lueur douce de sa rareté qui sort de sa
-- médaille et des anneaux de lumière qui s'en échappent. À droite, le mur qui défile, en deux sections. Un clic sur
-- un trophée découvert ouvre sa fiche (ce qu'il est, comment l'obtenir, qui le détient, le classement) ; « Voir sa
-- carte » et « Ma carte » ouvrent la carte d'un joueur, par-dessus le mur assombri.
-- Les données viennent de L.Trophies et L.Card (Lottery.lua) ; les images de Media/Trophy_<thème>.tga et
-- Trophy_<thème>2.tga (Developpement/tools/trophy_media.py, d'après la maquette validée), leur place dans
-- TrophyAtlas.lua. Tout bouge par les animations du jeu (déplacement, fondu, taille), sans calcul à chaque image
-- (seul le défilement de la molette, 0,15 s, en demande) ; tout s'arrête quand l'onglet est caché.

local ADDON, ns = ...
local GBW, W, T, UI = ns.GBW, ns.W, ns.T, ns.UI
local C, F = W.C, W.F
local Tr, Tf = ns.Tr, ns.Tf
local TR = {}
ns.Trophies = TR

local MEDIA = "Interface\\AddOns\\" .. ADDON .. "\\Media\\"
local PW, PH, GAP, HEAD, HW, PAD = 150, 147, 10, 18, 200, 10     -- (PW : 148 en Doré, posé par TR.New)
local HH = 2 * HEAD + 8 + 12 + 2 * PH          -- la carte phare : la hauteur de deux rangées et de leurs titres
local WIN_W, SHEET_H, CARD_H = 560, 332, 318   -- la fiche d'un trophée et la carte d'un joueur
TR.ENTER, TR.STEP = 0.06, 0.03                 -- l'apparition des plaques : le départ, l'écart entre deux
TR.FLIP, TR.POP = 0.9, 1.07                    -- le retournement d'une carte, la médaille qui y arrive plus grande
TR.AURA = 0.52                                 -- (la lueur ajoutée à l'image : la moitié de la maquette, qui l'éclaircit)

local function Hex(s) return { tonumber(s:sub(1, 2), 16) / 255, tonumber(s:sub(3, 4), 16) / 255, tonumber(s:sub(5, 6), 16) / 255, 1 } end

-- les raretés : la couleur du jeu (filet, nom), celle de son texte, du métal de l'anneau (sa lueur), sa lumière ;
-- la lumière de ses effets (fx) : son cœur (près de la médaille, les anneaux, le sceau), son milieu (les bords d'un
-- dos), sa queue. Celle de la légendaire est un or saturé (son orange virait au brun à faible opacité)
TR.RARITY = {
    leg = { name = "Légendaire", c = Hex("ff8000"), text = Hex("ff8a1a"), light = Hex("ffc98a"), glow = 0.9,
        fx = { Hex("ffc23d"), Hex("e9a326"), Hex("c98318") }, back = Hex("ffa531"), halo = Hex("e9a326") },
    epic = { name = "Épique", c = Hex("a335ee"), text = Hex("b25cf3"), light = Hex("d9b0ff"), glow = 0.9 },
    rare = { name = "Rare", c = Hex("0070dd"), text = Hex("3a92f0"), light = Hex("86bdff"), glow = 0.55 },
    unc = { name = "Peu commun", c = Hex("1eff00"), text = Hex("3fdc2a"), ring = Hex("2cc218"), light = Hex("9fe592"), glow = 0.55 },
}
-- (back : les traits d'un dos, ses bords, sa lumière qui déborde, ses anneaux, son cadre ; halo : la lueur d'une
-- médaille sur une plaque. Ceux de la légendaire, dorés : son orange virait au brun ou au kaki à faible opacité)
for _, R in pairs(TR.RARITY) do
    R.fx = R.fx or { R.light, R.c, R.c }
    R.halo = R.halo or R.ring or R.c
end
-- chaque trophée : sa rareté, son emblème, sa sorte, son nom, comment l'obtenir (la fiche et l'infobulle de la carte
-- d'un joueur) ; dans l'ordre de prestige, L.TROPHIES
TR.INFO = {
    triple = { rar = "leg", icon = "crowns3", kind = "exploit", title = "Le triplé",
        how = "Gagner trois tirages d'affilée." },
    double = { rar = "leg", icon = "crowns", kind = "exploit", title = "Le doublé",
        how = "Gagner deux tirages d'affilée." },
    holdup = { rar = "epic", icon = "ticket", kind = "exploit", title = "Le hold-up",
        how = "Gagner un tirage avec un seul ticket." },
    first = { rar = "rare", icon = "flag", kind = "exploit", title = "Le pionnier",
        how = "Gagner le tout premier tirage de la guilde." },
    hundred = { rar = "rare", icon = "laurel", kind = "exploit", title = "Le centenaire",
        how = "Jouer %s tirages." },
    lot = { rar = "epic", icon = "chest", kind = "record", title = "Le gros lot",
        how = "Gagner le plus gros lot jamais tiré dans la guilde." },
    luck = { rar = "epic", icon = "clover", kind = "record", title = "Le coup de chance",
        how = "Gagner avec la plus petite chance de toute la guilde." },
    patron = { rar = "rare", icon = "purse", kind = "record", title = "Le mécène",
        how = "Miser plus d'or que tout le monde, tous tirages confondus." },
    profit = { rar = "rare", icon = "chart", kind = "record", title = "Le fortuné",
        how = "Avoir le meilleur bilan : ce qu'on a gagné, moins ce qu'on a misé." },
    loyal = { rar = "unc", icon = "flame", kind = "record", title = "Le fidèle",
        how = "Jouer plus de tirages que tout le monde." },
    stake = { rar = "unc", icon = "ingots", kind = "record", title = "La grosse mise",
        how = "Miser plus d'or que tout le monde en un seul tirage." },
    unlucky = { rar = "unc", icon = "cloud", kind = "record", title = "Le malchanceux",
        how = "Prendre le plus de tickets sans jamais gagner." },
}

-- les couleurs des textes, par thème
local function Ink()
    if T.dore then
        return { white = Hex("e8e8e8"), grey = Hex("9d9da3"), dim = Hex("85858b"), gold = Hex("ffd100"), title = Hex("ffd100"),
            green = Hex("5fd16f"), red = Hex("e5675f"), head = Hex("ffd100"), secret = Hex("8a8a90"), secret2 = Hex("66666c") }
    end
    return { white = Hex("e8eaef"), grey = Hex("8b919d"), dim = Hex("747b8a"), gold = Hex("deb561"), title = Hex("eef0f4"),
        green = Hex("62c87a"), red = Hex("e06a6a"), head = Hex("8b919d"), secret = Hex("7b818d"), secret2 = Hex("5c626d") }
end

-- les polices des trophées, à eux (les thèmes changent la taille des leurs) : [nom] = { tête ?, Simple, Doré }
local FONT_SPEC = {
    label = { false, 10, 11 }, title = { true, 12, 12 }, name = { false, 12, 13 }, value = { false, 16, 16 }, ctx = { false, 10, 11 },
    htitle = { true, 17, 18 }, hname = { false, 15, 16 }, hvalue = { false, 19, 20 }, hctx = { false, 11, 12 },
    small = { false, 10, 12, dore = true }, row = { false, 11, 13 }, section = { true, 12, 13 }, sechint = { false, 10, 11 },
    cname = { true, 18, 19 }, csub = { false, 11, 12 }, tile = { false, 10, 11, dore = true }, tval = { false, 17, 18 },
    line = { false, 11, 12 }, pill = { false, 9, 9 }, button = { false, 11, 13 },
    stitle = { true, 20, 21 }, what = { false, 14, 15 }, shead = { false, 10, 12, dore = true }, bigv = { false, 20, 21 },
    bname = { false, 16, 17 }, back = { true, 12, 12 }, backsub = { false, 10, 11 }, summary = { false, 11, 12 },
}
local FONT = {}
for k in pairs(FONT_SPEC) do
    local f = CreateFont("GBWFontTrophy_" .. k)
    f:SetShadowOffset(1, -1)
    f:SetShadowColor(0, 0, 0, 0.75)
    FONT[k] = f
end
local function SizeFonts()
    for k, s in pairs(FONT_SPEC) do
        local head = s[1] or (T.dore and s.dore)
        FONT[k]:SetFont(head and W.HEAD or W.BODY, T.dore and s[3] or s[2], "")
    end
end

-- les nombres et les dates comme le reste de la loterie
local function Coin(c)
    c = math.floor((c or 0) + 0.5)
    if c <= 0 then return "0" end                  -- (rien : « 0 », sans pièce de cuivre)
    return UI.V.gold.Coin(c)
end
local function Signed(c)
    c = math.floor((c or 0) + 0.5)
    if c < 0 then return "-" .. Coin(-c) end
    if c == 0 then return "0" end
    return "+" .. Coin(c)
end
local function Gold(c) return W.Group(math.floor((c or 0) / 10000 + 0.5)) end
local function Date(t) return W.Date("%d/%m", t) end
-- (3.3.1) sous 10 %, et de 99,5 à 100, comme la liste du jackpot (L.PctDigits) : jamais 0 pour une chance, même
-- de 1 sur 300 000, ni 100 tant qu'elle n'est pas entière
local function Pct(x)
    local v = (x or 0) * 100
    local s = (v < 9.95 or (v >= 99.5 and v < 100)) and ns.L.PctDigits(v) or string.format("%.0f", v)
    if ns.Lang() == "en" then return s .. "%" end
    return s:gsub("%.", ",") .. " %"
end
local function Color(key) return ns.L.WinnerColor({ key = key }) end
-- les dates d'un doublé ou d'un triplé (« 12/11 et 14/11 », « 08/12 au 12/12 »), une seule le même jour (vu en jeu :
-- deux jackpots gagnés le 15/12 se lisaient « 15/12 et 15/12 ») ; d'un autre exploit, sa date
local function Span(id, t1, t2)
    local a, b = Date(t1), Date(t2 or t1)
    if (id ~= "double" and id ~= "triple") or a == b then return a end
    return Tf(id == "double" and "%s et %s" or "%s au %s", a, b)
end
-- comment obtenir un trophée (la fiche, l'infobulle d'une médaille de la carte d'un joueur)
local function How(id)
    if id == "hundred" then return Tf(TR.INFO.hundred.how, W.Group(ns.L.CENT)) end
    return Tr(TR.INFO[id].how)
end
-- le nom d'un trophée dans une phrase (« le gros lot », « the jackpot »)
local function Low(s) return s:sub(1, 1):lower() .. s:sub(2) end
-- la classe et le rang d'un joueur de la guilde (ou « parti de la guilde »)
local function Who(key)
    local m = UI.guild and UI.guild.members[key]
    if m and m.left then return Tr("parti de la guilde") end
    local cls = m and m.c and LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[m.c] or nil
    local rank = m and type(m.rn) == "string" and m.rn ~= "" and m.rn or nil
    return (cls and rank) and (cls .. ", " .. rank) or (cls or rank or "")
end

-- ---------------------------------------------------------------------------
-- Les pièces des deux atlas et les animations (comme Podium.lua)
-- ---------------------------------------------------------------------------
-- une pièce sur une texture : son fichier, sa case (top et bottom : la part de sa hauteur, pour la couper)
local function Apply(t, name, top, bottom)
    local atlas = ns.TrophyAtlas
    local set = T.dore and atlas.dore or atlas.simple
    local c, s = set[name], atlas.size
    if not c then return false end
    top, bottom = top or 0, bottom or 1
    t:SetTexture(MEDIA .. set.files[c[5] or 1])
    t:SetTexCoord(c[1] / s, (c[1] + c[3]) / s, (c[2] + c[4] * top) / s, (c[2] + c[4] * bottom) / s)
    t:SetSize(c[3], c[4] * (bottom - top))
    return true
end
local function Piece(parent, name, layer, sub)
    local t = parent:CreateTexture(nil, layer or "ARTWORK", nil, sub or 0)
    Apply(t, name)
    return t
end
local function SetPiece(t, name) Apply(t, name) end
local function Crop(t, name, top, bottom) Apply(t, name, top, bottom) end
local function Tint(t, c, a) t:SetVertexColor(c[1], c[2], c[3], a or 1) end
local function Light(t) t:SetBlendMode("ADD") end

local function Group(f, loop)
    local g = f.CreateAnimationGroup and f:CreateAnimationGroup()
    if not g or not g.CreateAnimation then return nil end
    if loop and g.SetLooping then g:SetLooping(loop) end
    return g
end
local function Anim(g, kind, order, dur, delay, smooth)
    local ok, a = pcall(g.CreateAnimation, g, kind)
    if not ok or not a then return nil end
    a:SetOrder(order)
    a:SetDuration(dur)
    if delay and delay > 0 then a:SetStartDelay(delay) end
    if smooth and a.SetSmoothing then a:SetSmoothing(smooth) end
    return a
end
local function Move(g, order, x, y, dur, delay, smooth)
    local a = Anim(g, "Translation", order, dur, delay, smooth)
    if a then a:SetOffset(x, y) end
    return a
end
local function Fade(g, order, from, to, dur, delay, smooth)
    local a = Anim(g, "Alpha", order, dur, delay, smooth)
    if a then a:SetFromAlpha(from); a:SetToAlpha(to) end
    return a
end
-- une taille relative (les tailles des ordres successifs se multiplient) : sur les deux axes, ou sur la largeur
local function Grow(g, order, from, to, dur, delay, smooth)
    local a = Anim(g, "Scale", order, dur, delay, smooth)
    if a then a:SetScale(to / from, to / from) end
    return a
end
local function Widen(g, order, from, to, dur, delay, smooth)
    local a = Anim(g, "Scale", order, dur, delay, smooth)
    if a then a:SetScale(to / from, 1) end
    return a
end
local function Wait(g, order, dur) return Move(g, order, 0, 0, dur) end
-- un cadre qui arrive : en fondu, de 8 pixels plus bas
local function Arrive(f, delay)
    local g = Group(f)
    if not g then return nil end
    Fade(g, 1, 1, 0, 0)
    Move(g, 1, 0, -8, 0)
    -- (les deux qui attendent leur tour : leur départ se règle à chaque apparition, Delay)
    g.wait = { Fade(g, 2, 0, 1, 0.24, delay, "OUT"), Move(g, 2, 0, 8, 0.24, delay, "OUT") }
    return g
end
-- une fenêtre qui s'ouvre : en fondu, de 6 pixels plus bas, en 0,18 s (rien ne la grandit : elle a des mots)
local function Rise(f)
    local g = Group(f)
    if not g then return nil end
    Fade(g, 1, 0, 0, 0)
    Move(g, 1, 0, -6, 0)
    Fade(g, 2, 0, 1, 0.18, 0, "OUT")
    Move(g, 2, 0, 6, 0.18, 0, "OUT")
    return g
end
local function Delay(g, d)
    if not g then return end
    for _, a in ipairs(g.wait or {}) do if a and a.SetStartDelay then a:SetStartDelay(d) end end
end
local function Stop(g) if g then g:Stop() end end
local function Play(g) if g and not g:IsPlaying() then g:Play() end end

-- ---------------------------------------------------------------------------
-- Ce qui vit en boucle (une lueur qui respire, la vague et l'éclat de la carte phare, le reflet d'un dos) : posé
-- ici à chaque image d'après l'heure du jeu, jamais par une animation en boucle. Dans WoW Forever, une taille
-- animée en boucle ne revient pas en arrière : la lueur de la carte phare et celle de la fiche grandissaient à
-- chaque respiration jusqu'à tout remplir (vu en jeu, le 2026-12-18). Une vie se joue (à une heure donnée : plus
-- tard, elle attend), s'arrête et dit si elle joue, comme un groupe d'animations. Elles vivent toutes sur un seul
-- cadre, montré tant que l'une d'elles joue.
-- ---------------------------------------------------------------------------
local LIVES, pulse = {}, nil
local Life = {}
Life.__index = Life
local function NewLife(step, rest) return setmetatable({ step = step, rest = rest }, Life) end
function Life:Play(at)
    self.at = at or GetTime()
    LIVES[self] = true
    if not pulse then
        pulse = CreateFrame("Frame", nil, UIParent)
        pulse:SetScript("OnUpdate", function(self)
            local now = GetTime()
            for life in pairs(LIVES) do life:step(now - life.at) end
            if next(LIVES) == nil then self:Hide() end
        end)
    end
    pulse:Show()
    self:step(GetTime() - self.at)
end
function Life:Stop()
    if not LIVES[self] then return end
    LIVES[self] = nil
    if self.rest then self:rest() end
end
function Life:IsPlaying() return LIVES[self] == true end
-- (pour les essais : combien de vies jouent)
function TR.Living() local n = 0; for _ in pairs(LIVES) do n = n + 1 end; return n end

local function Out(p) return 1 - (1 - p) * (1 - p) end
local function InOut(p) return p < 0.5 and 2 * p * p or 1 - 2 * (1 - p) * (1 - p) end
-- une lumière : sa couleur et sa force gardées sur elle, et la part que lui laisse sa respiration (Glow)
local function Lit(t, c, a)
    t.litC, t.litA = c, a
    t:SetVertexColor(c[1], c[2], c[3], a * (t.litK or 1))
end
local function Glow(t, k)
    t.litK = k
    if t.litC then t:SetVertexColor(t.litC[1], t.litC[2], t.litC[3], t.litA * k) end
end
-- une lueur qui respire en 4 s, de toute sa force à 0,82 et retour ; grow : elle enfle aussi (de 0,97 à 1,03 de
-- sa pièce, size : sa taille à 0,97). Au repos, à toute sa force
local function Breathe(t, grow)
    local life = NewLife(function(self, dt)
        local e = dt > 0 and (1 + math.cos(dt * math.pi / 2)) / 2 or 1
        Glow(t, 0.82 + 0.18 * e)
        if grow and self.size then local s = self.size * (0.97 + 0.06 * e) / 0.97; t:SetSize(s, s) end
    end, function(self)
        Glow(t, 1)
        if grow and self.size then local s = self.size * 1.03 / 0.97; t:SetSize(s, s) end
    end)
    return life
end

-- un texte posé par son centre (ou son bord : justify), à une hauteur depuis le haut du cadre
local function Text(parent, font, x, y, justify, width)
    local fs = W.Text(parent, FONT[font], nil, justify or "CENTER", "OVERLAY")
    local anchor = (justify == "LEFT") and "LEFT" or ((justify == "RIGHT") and "RIGHT" or "CENTER")
    fs:SetPoint(anchor, parent, "TOPLEFT", x, -y)
    if width then fs:SetWidth(width) end
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    return fs
end
-- un trait d'un pixel (de la largeur w, ou de la hauteur h)
local function Line(f, x, y, w, h, layer, sub)
    local t = W.Rect(f, { 1, 1, 1, 1 }, layer or "ARTWORK", sub or 0)
    t:SetSize(w or 1, h or 1)
    t:SetPoint("TOPLEFT", f, "TOPLEFT", x, -y)
    return t
end
-- un cadre d'un pixel, de (x0, y0) à (x1, y1) exclus (en pixels depuis le haut à gauche de f)
local function FrameAt(f, x0, y0, x1, y1, layer, sub)
    local s = { Line(f, x0, y0, x1 - x0, 1, layer, sub), Line(f, x0, y1 - 1, x1 - x0, 1, layer, sub),
        Line(f, x0, y0 + 1, 1, y1 - y0 - 2, layer, sub), Line(f, x1 - 1, y0 + 1, 1, y1 - y0 - 2, layer, sub) }
    function s:SetColor(c, a) for i = 1, 4 do self[i]:SetColorTexture(c[1], c[2], c[3], a or c[4] or 1) end end
    return s
end
local function Frame1(f, inset, layer, sub)
    return FrameAt(f, inset, inset, f:GetWidth() - inset, f:GetHeight() - inset, layer, sub)
end
-- les deux filets de part et d'autre du nom de la rareté
local function Rules(f, cx, y)
    local a = W.Rect(f, { 1, 1, 1, 1 }, "ARTWORK", 1)
    local b = W.Rect(f, { 1, 1, 1, 1 }, "ARTWORK", 1)
    for _, r in ipairs({ a, b }) do r:SetSize(17, 1) end
    return { a = a, b = b, cx = cx, y = y, f = f }
end
local function PlaceRules(r, label, rar, dim, hide)
    local R = TR.RARITY[rar]
    local half = (label:GetStringWidth() or 30) / 2
    local alpha = (T.dore and 0.45 or 0.5) * (dim and 0.45 or 1) * (rar == "unc" and 0.7 or 1)
    for _, x in ipairs({ { r.a, -half - 22 }, { r.b, half + 5 } }) do
        x[1]:ClearAllPoints()
        x[1]:SetPoint("TOPLEFT", r.f, "TOPLEFT", r.cx + x[2], -math.floor(r.y))
        x[1]:SetColorTexture(R.c[1], R.c[2], R.c[3], alpha)
        x[1]:SetShown(not hide)
    end
end

-- ---------------------------------------------------------------------------
-- Le dos d'une carte face cachée (une plaque du mur, big : la carte phare)
-- ---------------------------------------------------------------------------
-- Son fond, la lumière de sa rareté qui déborde de ses bords, une lueur le long de ses bords en dedans, des anneaux
-- fins autour du sceau, un cadre, le sceau et sa lueur qui respire, un reflet qui la traverse toutes les 5 s, et
-- « Nouveau trophée, clique pour le découvrir ». Les lumières sont blanches dans l'atlas, teintées ici.
-- la hauteur du sceau d'un dos (celui de la petite carte de Simple 5 pixels plus haut : son cadre commence plus bas)
function TR.SealAt(big) return big and 130 or (T.dore and 60 or 55) end

local function NewBack(host, w, h, big)
    local b = CreateFrame("Frame", nil, host)
    b:SetSize(w, h)
    b:SetPoint("TOPLEFT", host, "TOPLEFT", 0, 0)
    b.big = big
    local sfx = big and "Big" or ""
    local sy = TR.SealAt(big)                      -- (la hauteur du sceau)
    b.leak = Piece(b, "backLeak" .. sfx, "BACKGROUND", -8)
    b.leak:SetPoint("CENTER", b, "TOPLEFT", w / 2, -h / 2)
    Light(b.leak)
    -- (le fond et le cadre d'une face : la carte garde sa forme, sans carré dedans)
    b.base = Piece(b, big and "hero" or "plate", "BACKGROUND", 0)
    b.base:SetPoint("TOPLEFT", 0, 0)
    b.glow = Piece(b, "backEdge" .. sfx, "BORDER", 1)
    b.glow:SetPoint("TOPLEFT", 0, 0)
    b.rings = Piece(b, "backRings" .. sfx, "BORDER", 2)
    b.rings:SetPoint("TOPLEFT", 0, 0)
    local up = (big or T.dore) and 0 or 5          -- (le petit dos de Simple : 5 pixels plus haut, comme son sceau)
    local G = big and { title = 218, sub = 242 } or { title = 103 - up, sub = 121 - up }
    -- le sceau
    b.sealGlow = Piece(b, "glow", "ARTWORK", 0)
    local gs = math.floor((big and 24 or 15) * 5.2 + 0.5)
    b.sealGlow:SetSize(gs, gs)
    b.sealGlow:SetPoint("CENTER", b, "TOPLEFT", w / 2, -sy)
    Light(b.sealGlow)
    b.breathe = Breathe(b.sealGlow)
    b.seal = Piece(b, (big and "sealBig_" or "seal_") .. "leg", "ARTWORK", 1)
    b.seal:SetPoint("CENTER", b, "TOPLEFT", w / 2, -sy)
    -- le reflet, dans un cadre qui le coupe aux bords de la carte ; il passe toutes les 5 s (3,5 s d'attente, 1,5 s
    -- de passage)
    b.clip = CreateFrame("Frame", nil, b)
    b.clip:SetAllPoints(b)
    if b.clip.SetClipsChildren then b.clip:SetClipsChildren(true) end
    b.shineF = CreateFrame("Frame", nil, b.clip)
    b.shineF:SetAllPoints(b)
    b.shine = Piece(b.shineF, "shine" .. sfx, "ARTWORK", 3)
    Light(b.shine)
    local sw = b.shine:GetWidth() or 100
    local function Sheen(x)
        if b.shineX == x then return end
        b.shineX = x
        b.shine:ClearAllPoints()
        b.shine:SetPoint("CENTER", b.shineF, "TOPLEFT", -sw / 2 - 2 + x, -h / 2)
    end
    Sheen(0)
    b.sweep = NewLife(function(_, dt)
        local c = dt > 0 and dt % 5 or 0
        Sheen(c > 3.5 and (w + sw + 4) * InOut((c - 3.5) / 1.5) or 0)
    end, function() Sheen(0) end)
    -- ses mots, hors du dos : rien de ce qui se resserre au retournement n'a de texte (un texte resserré sur sa
    -- largeur, le jeu le dessine en grand : vu en jeu, le 2026-12-18). Le nom de la rareté est celui de la carte,
    -- au-dessus de ses deux faces (Top)
    b.words = CreateFrame("Frame", nil, host)
    b.words:SetSize(w, h)
    b.words:SetPoint("TOPLEFT", host, "TOPLEFT", 0, 0)
    b.title = Text(b.words, big and "htitle" or "back", w / 2, G.title, "CENTER", w - 12)
    b.sub = Text(b.words, big and "hctx" or "backsub", w / 2, G.sub, "CENTER", w - 12)
    return b
end

local function FillBack(b, rar, ink)
    local R = TR.RARITY[rar]
    b.rar = rar
    b.title:SetText(Tr("Nouveau trophée"))
    W.Color(b.title, ink.title)
    b.sub:SetText(Tr("Clique pour le découvrir"))
    SetPiece(b.seal, (b.big and "sealBig_" or "seal_") .. rar)
    Lit(b.sealGlow, R.fx[1], 0.17)
end

-- au repos, survolée (la lumière s'avive), ou au moment de se retourner (flare). Une lumière légère sur ses bords,
-- discrète au centre (« pas autant ni au centre », après la maquette)
local function LookBack(b, on, flare, ink)
    local R = TR.RARITY[b.rar or "leg"]
    local core, mid = R.back or R.fx[1], R.back or R.fx[2]
    local k = flare and 2 or (on and 1 or 0)
    Tint(b.leak, mid, ({ 0.08, 0.16, 0.58 })[k + 1])
    Tint(b.glow, mid, ({ 0.14, 0.24, 0.64 })[k + 1])
    Tint(b.rings, core, on and 0.06 or 0.045)
    SetPiece(b.base, b.big and (on and "heroHot" or "hero") or (on and "plateHot" or "plate"))
    Lit(b.sealGlow, R.fx[1], flare and 0.6 or (on and 0.28 or 0.17))
    W.Color(b.sub, on and ink.white or ink.grey)
end

-- le haut d'une carte, commun à ses deux faces et qui ne se retourne pas avec elles : le nom de sa rareté, ses deux
-- filets, et sa gemme en Doré
local function Top(host, w, y)
    local t = CreateFrame("Frame", nil, host)
    t:SetSize(w, 24)
    t:SetPoint("TOPLEFT", host, "TOPLEFT", 0, 0)
    t.label = Text(t, "label", w / 2, y)
    t.rules = Rules(t, w / 2, y)
    if T.dore then
        t.gem = Piece(t, "gem_leg", "OVERLAY", 2)
        t.gem:SetPoint("CENTER", t, "TOPLEFT", w / 2, -3.5)
    end
    return t
end

-- ce qui est montré d'une carte : la face (et ses mots), le dos (et les siens) ; les deux pendant son retournement
local function Sides(c)
    local face = c.state ~= "back" or c.flipping
    local back = c.state == "back" or c.flipping
    c.face:SetShown(face and true or false); c.words:SetShown(face and true or false)
    c.back:SetShown(back and true or false); c.back.words:SetShown(back and true or false)
end

-- ---------------------------------------------------------------------------
-- Le retournement : 0,9 s, comme la maquette
-- ---------------------------------------------------------------------------
-- Au clic, les mots du dos s'effacent en 0,07 s (le dos qui se resserre n'a aucun texte). De 0 à 0,2 s le dos se
-- resserre jusqu'à la tranche, sa lumière avivée ; de 0,2 à 0,4 s la face s'ouvre depuis la tranche. Un éclat de
-- lumière, par-dessus les deux et qui ne se resserre pas avec elles, couvre le passage (de 0,13 s, au plus fort à
-- 0,23 s, parti à 0,45 s). La médaille arrive un peu plus grande (1,07) puis se pose pendant qu'un anneau de lumière
-- doux s'en échappe, près d'elle et parti à 0,5 s ; de 0,5 à 0,72 s viennent le nom, le détenteur et la valeur. Le
-- nom de la rareté, au-dessus des deux faces, ne bouge pas. Pendant tout le retournement, la carte reste soulevée et
-- éclairée (la souris est dessus). L'éclat et l'anneau sont chacun dans un cadre transparent au repos (et caché) :
-- seule leur animation les montre, sans dépendre de leur teinte. Ses groupes sont faits une fois par carte (c : la
-- plaque ou la carte phare, avec back et ses words, face, medal, fx (l'éclat), ringF, words).
local D = TR.FLIP
local function MakeFlip(c)
    local f = {}
    f.b = Group(c.back)
    f.s = Group(c.back.words)
    f.f = Group(c.face)
    f.m = Group(c.medal)
    f.x = Group(c.fx)
    f.r = Group(c.ringF)
    f.w = Group(c.words)
    if not (f.b and f.s and f.f and f.m and f.x and f.r and f.w) then return nil end
    local t1, t2, t3 = 0.22 * D, 0.44 * D, 0.7 * D
    Fade(f.s, 1, 1, 0, 0.07)
    Fade(f.s, 2, 0, 0, 1.1 - 0.07)             -- (effacés jusqu'à la fin, comme le dos)
    Widen(f.b, 1, 1, 0.04, t1, 0, "IN")
    Fade(f.b, 2, 1, 0, 0)
    Wait(f.b, 3, 1.1 - t1)                     -- (caché jusqu'à la fin : EndFlip le range à 0,9 s)
    Fade(f.f, 1, 0, 0, t1)
    Widen(f.f, 1, 1, 0.04, 0)
    Fade(f.f, 2, 1, 1, t2 - t1)
    Widen(f.f, 2, 0.04, 1, t2 - t1, 0, "OUT")
    Grow(f.m, 1, 1, TR.POP, 0)
    Wait(f.m, 2, t2)
    Grow(f.m, 3, TR.POP, 1, t3 - t2, 0, "OUT")
    Fade(f.x, 1, 0, 0, 0.14 * D)
    Fade(f.x, 2, 0, 1, 0.11 * D)
    Fade(f.x, 3, 1, 0, 0.25 * D)
    Fade(f.r, 1, 0, 0, t2)
    Grow(f.r, 1, 1, 1.2 / 2.2, 0)
    Fade(f.r, 2, 0, 1, 0.03 * D)               -- (sa force, 0,55, est dans sa teinte)
    Grow(f.r, 2, 1.2 / 2.2, 0.827, 0.03 * D)
    Fade(f.r, 3, 1, 0, 0.08 * D)
    Grow(f.r, 3, 0.827, 1, 0.08 * D, 0, "OUT")
    Fade(f.w, 1, 0, 0, 0.55 * D)
    Fade(f.w, 2, 0, 1, 0.25 * D, 0, "OUT")
    return f
end

-- un cadre d'effet du retournement : transparent et caché au repos ; son animation seule le montre
local function FxFrame(parent, w, h, cx, cy)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(w, h)
    f:SetPoint("CENTER", parent, "TOPLEFT", cx, cy)
    f:SetAlpha(0)
    f:Hide()
    return f
end

-- ---------------------------------------------------------------------------
-- Une plaque du mur
-- ---------------------------------------------------------------------------
local function Geo()
    if T.dore then return { label = 17, med = 46, title = 77, name = 94, value = 111, ctx = 128, r = 19 } end
    return { label = 12, med = 41, title = 73, name = 91, value = 110, ctx = 128, r = 20 }
end

local function NewPlate(wall, id)
    local info = TR.INFO[id]
    local G = Geo()
    local p = CreateFrame("Button", nil, wall.content)
    p:SetSize(PW, PH)
    p.id, p.info = id, info
    p.body = CreateFrame("Frame", nil, p)           -- (ce qui monte de 2 pixels au survol)
    p.body:SetSize(PW, PH)
    p.body:SetPoint("TOPLEFT", 0, 0)
    -- la face (ou le secret) : rien que des images, elle se resserre au retournement
    p.face = CreateFrame("Frame", nil, p.body)
    p.face:SetSize(PW, PH)
    p.face:SetPoint("TOPLEFT", 0, 0)
    local b = p.face
    p.bg = Piece(b, "plate", "BACKGROUND", 0)
    p.bg:SetPoint("TOPLEFT", 0, 0)
    if not T.dore then
        p.rule = Piece(b, "rule", "BORDER", 0)
        p.rule:SetPoint("TOP", b, "TOP", 0, 0)
    end
    -- la médaille : sa lueur, l'anneau sombre d'un secret et son « ? », la médaille
    p.glow = Piece(b, "glow", "BORDER", 2)
    local gs = math.floor(G.r * 4.2 + 0.5)
    p.glow:SetSize(gs, gs)
    p.glow:SetPoint("CENTER", b, "TOPLEFT", PW / 2, -G.med)
    p.breathe = (info.rar == "epic" or info.rar == "leg") and Breathe(p.glow) or nil
    p.qring = Piece(b, "qring_" .. info.rar, "ARTWORK", 0)
    p.qring:SetPoint("CENTER", b, "TOPLEFT", PW / 2, -G.med)
    p.qmark = Piece(b, "qmark", "ARTWORK", 1)
    p.qmark:SetPoint("CENTER", b, "TOPLEFT", PW / 2, -G.med)
    p.medal = Piece(b, "m_" .. info.icon .. "_P", "ARTWORK", 2)
    p.medal:SetPoint("CENTER", b, "TOPLEFT", PW / 2, -G.med)
    -- le dos
    p.back = NewBack(p.body, PW, PH, false)
    -- l'anneau du retournement, qui s'échappe de la médaille (au-dessus de la face : transparent sur ses 70 %
    -- intérieurs, il ne touche le bord de la médaille que pendant ses 0,03 premières secondes)
    p.ringF = FxFrame(p.body, G.r * 4.4, G.r * 4.4, PW / 2, -G.med)
    p.ring = Piece(p.ringF, "ring", "BORDER", 4)
    p.ring:SetAllPoints(p.ringF)
    Light(p.ring)
    -- les mots de la face, hors d'elle (ils arrivent ensemble au retournement, une fois la face ouverte)
    p.words = CreateFrame("Frame", nil, p.body)
    p.words:SetSize(PW, PH)
    p.words:SetPoint("TOPLEFT", 0, 0)
    p.title = Text(p.words, "title", PW / 2, G.title, "CENTER", PW - 12)
    p.name = Text(p.words, "name", PW / 2, G.name, "CENTER", PW - 12)
    p.value = Text(p.words, "value", PW / 2, G.value, "CENTER", PW - 12)
    p.ctx = Text(p.words, "ctx", PW / 2, G.ctx, "CENTER", PW - 12)
    -- le haut, commun aux deux faces : la rareté, et « Battu », un record qui a changé de main depuis la dernière fois
    -- (« Nouveau » dit déjà une carte face cachée)
    p.top = Top(p.body, PW, G.label)
    p.label, p.rules, p.gem = p.top.label, p.top.rules, p.top.gem
    p.pill = Piece(p.top, "pill", "OVERLAY", 3)
    p.pillText = Text(p.top, "pill", 0, G.label)
    p.pill:SetPoint("RIGHT", p.top, "TOPLEFT", PW - 9, -G.label)
    p.pillText:SetDrawLayer("OVERLAY", 7)          -- (au-dessus de la pilule, posée en OVERLAY 3)
    p.pillText:ClearAllPoints()
    p.pillText:SetPoint("CENTER", p.pill, "CENTER", 0, 0)
    -- l'éclat du retournement, par-dessus tout
    p.fx = FxFrame(p.body, G.r * 5.2, G.r * 5.2, PW / 2, -G.med)  -- (2,6 rayons : il éclairait au-dessus de la carte)
    p.flash = Piece(p.fx, "glow", "OVERLAY", 0)
    p.flash:SetAllPoints(p.fx)
    Light(p.flash)
    -- l'apparition
    p.come = Arrive(p, 0)
    p:EnableMouseWheel(true)
    p:SetScript("OnMouseWheel", function(_, delta) wall:Wheel(delta) end)
    p:SetScript("OnEnter", function(self) wall:Hover(self, true) end)
    p:SetScript("OnLeave", function(self) wall:Hover(self, false) end)
    p:SetScript("OnClick", function(self) wall:Open(self) end)
    return p
end

-- ce qu'une plaque dit d'un trophée (t : son résultat de L.Trophies) ; secret si personne ne l'a
local function Say(id, t, tr)
    local h = t.holder
    if not h then return nil end
    local name = GBW.Short(h.key)
    local s = { key = h.key, name = name, color = Color(h.key) }
    if id == "double" then
        s.value = Span(id, h.t1, h.t2)
        s.ctx = (Date(h.t1) == Date(h.t2)) and Tr("deux victoires d'affilée, le même jour") or Tr("deux victoires d'affilée")
    elseif id == "triple" then
        s.value = Span(id, h.t1, h.t2)
        s.ctx = (Date(h.t1) == Date(h.t2)) and Tr("trois victoires d'affilée, le même jour") or Tr("trois victoires d'affilée")
    elseif id == "holdup" then
        -- (le prix du ticket quand le tirage est encore gardé ; sinon l'or donné : le prix n'est pas dans les listes
        -- partagées, et un ticket peut avoir coûté moins)
        s.value = Tf("1 ticket sur %s", W.Group(h.of))
        if h.price and h.price > 0 then s.ctx = Tf("ticket à %s, le %s", Coin(h.price * 10000), Date(h.t1))
        elseif h.a and h.a > 0 then s.ctx = Tf("mise de %s, le %s", Coin(h.a), Date(h.t1))
        else s.ctx = Tf("le %s", Date(h.t1)) end
    elseif id == "first" then
        s.value, s.ctx = Date(h.t1), Tf("premier gagnant, %s", Coin(h.a))
    elseif id == "hundred" then
        s.value, s.ctx = Date(h.t1), Tf("%s tirages joués", W.Group(ns.L.CENT))
    elseif id == "lot" then
        s.value, s.gold = Coin(h.best), true
        s.ctx = h.bestN and Tf("le %s, %s participants", Date(h.bestAt), W.Group(h.bestN)) or Tf("le %s", Date(h.bestAt))
    elseif id == "luck" then
        s.value = Pct(h.luck)
        s.ctx = Tf(W.One(h.luckT) and "%s ticket sur %s, le %s" or "%s tickets sur %s, le %s", W.Group(h.luckT), W.Group(h.luckOf), Date(h.luckAt))
    elseif id == "patron" then
        s.value, s.gold = Coin(h.staked), true
        s.ctx = Tf(W.One(h.played) and "misés en %s tirage" or "misés en %s tirages", W.Group(h.played))
    elseif id == "profit" then
        s.value, s.gold = Signed(h.profit), true
        s.ctx = Tf("%s gagnés, %s misés", Gold(h.wonL), Gold(h.staked))
    elseif id == "loyal" then
        s.value = Tf("%s sur %s", W.Group(h.played), W.Group(tr.lists))
        local miss = tr.lists - h.played
        s.ctx = (miss == 0 and Tr("tirages joués, aucun manqué")) or (miss == 1 and Tr("tirages joués, un seul manqué"))
            or Tf("tirages joués, %s manqués", W.Group(miss))
    elseif id == "stake" then
        s.value, s.gold = Coin(h.stake), true
        s.ctx = Tf("en un tirage, le %s", Date(h.stakeAt))
    elseif id == "unlucky" then
        s.value = Tf(W.One(h.tickets) and "%s ticket" or "%s tickets", W.Group(h.tickets))
        s.ctx = Tf(W.One(h.played) and "en %s tirage, aucune victoire" or "en %s tirages, aucune victoire", W.Group(h.played))
    end
    return s
end
TR.Say = Say

-- la valeur d'un joueur pour un record (le classement de la fiche)
local function Worth(id, p)
    if id == "lot" then return Coin(p.best) elseif id == "luck" then return Pct(p.luck)
    elseif id == "patron" then return Coin(p.staked) elseif id == "profit" then return Signed(p.profit)
    elseif id == "loyal" then return W.Group(p.played) elseif id == "stake" then return Coin(p.stake)
    elseif id == "unlucky" then return Tf(W.One(p.tickets) and "%s ticket" or "%s tickets", W.Group(p.tickets)) end
    return ""
end
TR.Worth = Worth

-- l'état d'un trophée pour ce PC : "secret" (personne ne l'a), "back" (débloqué, pas encore découvert ici), "face"
-- l'heure de la vie d'un dos (de 0 à 5 s), d'après la place de son trophée : le nombre d'or les espace (au moins
-- 0,27 s entre deux des douze)
function TR.Phase(id)
    for i, x in ipairs(ns.L.TROPHIES) do if x == id then return (i * 0.618034 % 1) * 5 end end
    return 0
end

local function State(id, t, seen)
    if not t.holder then return "secret" end
    if not seen.u[id] then return "back" end
    return "face"
end
TR.State = State

local function Fill(p, id, t, tr, ink, seen)
    local info = p.info
    local R = TR.RARITY[info.rar]
    local s = Say(id, t, tr)
    p.say = s
    p.state = State(id, t, seen)
    p.secret = p.state == "secret"
    local secret = p.secret
    -- (pendant son retournement, la face est déjà découverte et le dos reste montré jusqu'à sa fin, EndFlip)
    Sides(p)
    if p.state == "back" then FillBack(p.back, info.rar, ink) end
    p.label:SetText(Tr(R.name))
    W.Color(p.label, { R.text[1], R.text[2], R.text[3], secret and 0.6 or 1 })
    if p.rule then p.rule:SetVertexColor((R.ring or R.c)[1], (R.ring or R.c)[2], (R.ring or R.c)[3], (secret and 0.3 or 0.95) * (info.rar == "unc" and 0.6 or 1)) end
    if p.gem then SetPiece(p.gem, "gem_" .. info.rar); p.gem:SetVertexColor(1, 1, 1, secret and 0.45 or 1) end
    p.qring:SetShown(secret)
    p.qmark:SetShown(secret)
    p.medal:SetShown(not secret)
    p.glow:SetShown(not secret)
    Lit(p.glow, R.halo, R.glow)
    Tint(p.flash, { (R.fx[1][1] + 1) / 2, (R.fx[1][2] + 1) / 2, (R.fx[1][3] + 1) / 2 }, 0.9)
    Tint(p.ring, R.fx[1], 0.55)
    if secret then
        p.title:SetText(Tr("Trophée secret"))
        W.Color(p.title, ink.secret)
        p.name:SetText("")
        p.value:SetText("")
        p.ctx:SetText(Tr("pas encore débloqué"))
        W.Color(p.ctx, ink.secret2)
        p.ctx:ClearAllPoints()
        p.ctx:SetPoint("CENTER", p.words, "TOPLEFT", PW / 2, -(Geo().name + 6))
    else
        p.title:SetText(Tr(info.title))
        W.Color(p.title, ink.title)
        p.name:SetText(s.name)
        W.Color(p.name, s.color)
        p.value:SetText(s.value)
        W.Color(p.value, s.gold and ink.gold or ink.white)
        p.ctx:SetText(s.ctx)
        W.Color(p.ctx, ink.grey)
        p.ctx:ClearAllPoints()
        p.ctx:SetPoint("CENTER", p.words, "TOPLEFT", PW / 2, -Geo().ctx)
    end
    -- « Battu » : un record découvert dont le détenteur a changé depuis la dernière fois qu'on l'a regardé
    p.new = p.state == "face" and info.kind == "record" and seen.h[id] and seen.h[id] ~= s.key or false
    p.pillText:SetText(Tr("Battu"))
    W.Color(p.pillText, ink.gold)
    p.pill:SetShown(p.new)
    p.pillText:SetShown(p.new)
    PlaceRules(p.rules, p.label, info.rar, secret, p.new)
    SetPiece(p.bg, secret and "secret" or "plate")
end

-- ---------------------------------------------------------------------------
-- La carte phare
-- ---------------------------------------------------------------------------
local function HeroGeo()
    if T.dore then return { label = 18, med = 86, title = 154, name = 176, value = 199, ctx = 220, div = 240, r = 36 } end
    return { label = 15, med = 84, title = 152, name = 174, value = 197, ctx = 218, div = 240, r = 36 }
end

local function NewHero(wall)
    local G = HeroGeo()
    local h = CreateFrame("Button", nil, wall.panel)
    h:SetSize(HW, HH)
    -- la face : rien que des images, elle se resserre au retournement
    h.face = CreateFrame("Frame", nil, h)
    h.face:SetSize(HW, HH)
    h.face:SetPoint("TOPLEFT", 0, 0)
    local f = h.face
    h.bg = Piece(f, "hero", "BACKGROUND", 0)
    h.bg:SetPoint("TOPLEFT", 0, 0)
    if not T.dore then
        h.rule = Piece(f, "rule", "BORDER", 0)
        h.rule:SetSize(HW - 20, 2)
        h.rule:SetPoint("TOP", f, "TOP", 0, 0)
    end
    -- sa lumière : une lueur douce de sa rareté qui sort de la médaille et respire (en 4 s), et une vague de lumière
    -- très douce qui s'en échappe toutes les 7 s (de 1,25 à 2,5 rayons de médaille : elles restent dans la carte, et
    -- sont coupées à ses bords). Posées à chaque image d'après l'heure (NewLife), leur taille comprise
    h.clip = CreateFrame("Frame", nil, f)
    h.clip:SetAllPoints(f)
    if h.clip.SetClipsChildren then h.clip:SetClipsChildren(true) end
    h.auraF = CreateFrame("Frame", nil, h.clip)
    h.auraF:SetAllPoints(f)
    h.aura = Piece(h.auraF, "aura_leg", "BACKGROUND", 1)
    h.auraSize = (h.aura:GetWidth() or 168) * 0.97
    h.aura:SetSize(h.auraSize * 1.03 / 0.97, h.auraSize * 1.03 / 0.97)
    h.aura:SetPoint("CENTER", h.auraF, "TOPLEFT", HW / 2, -G.med)
    Light(h.aura)
    h.breathe = Breathe(h.aura, true)
    h.breathe.size = h.auraSize
    h.swell = Piece(h.auraF, "swell", "BORDER", 1)
    h.swell:SetSize(90, 90)                        -- (de 1,25 rayon de médaille ; deux fois plus grande à la fin)
    h.swell:SetPoint("CENTER", h.auraF, "TOPLEFT", HW / 2, -G.med)
    Light(h.swell)
    h.swell:Hide()                                 -- (montrée par sa vie seulement)
    -- (chaque 7 s : elle monte en 1,05 s jusqu'à 1,45 fois sa taille, puis s'éteint en 3,85 s jusqu'à 2 fois)
    h.wave = NewLife(function(_, dt)
        local c, k, z = dt > 0 and dt % 7 or 99, 0, 1
        if c < 1.05 then local e = Out(c / 1.05); k, z = e, 1 + 0.45 * e
        elseif c < 4.9 then local u = (c - 1.05) / 3.85; k, z = 1 - u, 1.45 + 0.55 * Out(u) end
        if k <= 0 then h.swell:Hide(); return end
        Glow(h.swell, k)
        h.swell:SetSize(90 * z, 90 * z)
        h.swell:Show()
    end, function() h.swell:Hide() end)
    -- la médaille et son éclat, au-dessus de sa lumière
    h.medalF = CreateFrame("Frame", nil, f)
    h.medalF:SetAllPoints(f)
    h.medal = Piece(h.medalF, "m_crowns_H", "ARTWORK", 0)
    h.medal:SetPoint("CENTER", h.medalF, "TOPLEFT", HW / 2, -G.med)
    h.glint = Piece(h.medalF, "glint", "OVERLAY", 4)
    Light(h.glint)
    h.glint:SetPoint("CENTER", h.medalF, "TOPLEFT", HW / 2, -G.med)
    h.glint:Hide()
    -- (l'éclat de la médaille part avec chaque vague, toutes les 7 s : 0,42 s pour monter, 0,7 s pour s'éteindre)
    h.gleam = NewLife(function(_, dt)
        local c, k = dt > 0 and dt % 7 or 99, 0
        if c < 0.42 then k = Out(c / 0.42) elseif c < 1.12 then local u = (c - 0.42) / 0.7; k = 1 - u * u end
        if k <= 0 then h.glint:Hide(); return end
        h.glint:SetVertexColor(1, 1, 1, k)
        h.glint:Show()
    end, function() h.glint:Hide() end)
    -- le dos
    h.back = NewBack(h, HW, HH, true)
    -- l'anneau du retournement (sous la médaille, ajouté à la lumière)
    h.ringF = FxFrame(h, G.r * 4.4, G.r * 4.4, HW / 2, -G.med)
    h.ring = Piece(h.ringF, "ring", "BORDER", 4)
    h.ring:SetAllPoints(h.ringF)
    Light(h.ring)
    -- les mots de la face, hors d'elle (au-dessus de la lumière : elle ne les éclaire pas)
    h.words = CreateFrame("Frame", nil, h)
    h.words:SetSize(HW, HH)
    h.words:SetPoint("TOPLEFT", 0, 0)
    local w = h.words
    h.title = Text(w, "htitle", HW / 2, G.title, "CENTER", HW - 16)
    h.name = Text(w, "hname", HW / 2, G.name, "CENTER", HW - 16)
    h.value = Text(w, "hvalue", HW / 2, G.value, "CENTER", HW - 16)
    h.ctx = Text(w, "hctx", HW / 2, G.ctx, "CENTER", HW - 16)
    h.div = W.Rect(w, { 1, 1, 1, 1 }, "ARTWORK", 1)
    h.div:SetSize(HW - 44, 1)
    h.div:SetPoint("TOPLEFT", w, "TOPLEFT", 22, -G.div)
    if T.dore then
        h.diamond = Piece(w, "diamond", "OVERLAY", 1)
        h.diamond:SetPoint("CENTER", w, "TOPLEFT", HW / 2, -G.div - 0.5)
    end
    h.head = Text(w, "small", HW / 2, G.div + 16)
    h.rows = {}
    for i = 1, 3 do
        local y = G.div + 36 + (i - 1) * 17
        -- (le rang à 22, le nom à 40, la valeur jusqu'à 178 : dans la largeur du filet au-dessus)
        local r = CreateFrame("Button", nil, w)
        r:SetSize(HW - 36, 17)
        r:SetPoint("LEFT", w, "TOPLEFT", 18, -y)
        r.rank = Text(r, "row", 4, 9, "LEFT")
        r.rank:ClearAllPoints(); r.rank:SetPoint("LEFT", r, "LEFT", 4, 0)
        r.name = Text(r, "row", 22, 9, "LEFT", 70)
        r.name:ClearAllPoints(); r.name:SetPoint("LEFT", r, "LEFT", 22, 0)
        r.value = Text(r, "row", HW - 40, 9, "RIGHT", 88)
        r.value:ClearAllPoints(); r.value:SetPoint("RIGHT", r, "RIGHT", -4, 0)
        -- (invisibles pendant le retournement de la carte phare : un clic n'y fait rien)
        r:SetScript("OnClick", function(self) if self.key and not h.flipping then wall:OpenCard(self.key) end end)
        -- (la carte phare reste survolée tant que la souris est sur ses lignes)
        r:SetScript("OnEnter", function(self)
            if self.key then self.name:SetAlpha(1); self.value:SetAlpha(1) end
            if wall.hot ~= h then wall:Hover(h, true) end
        end)
        r:SetScript("OnLeave", function(self)
            self.name:SetAlpha(0.92); self.value:SetAlpha(0.92)
            if not (h.IsMouseOver and h:IsMouseOver()) then wall:Hover(h, false) end
        end)
        r:EnableMouseWheel(false)
        h.rows[i] = r
    end
    h.foot = Text(w, "hctx", HW / 2, HH - 22)
    -- le haut, commun aux deux faces : la rareté
    h.top = Top(h, HW, G.label)
    h.label, h.rules, h.gem = h.top.label, h.top.rules, h.top.gem
    -- l'éclat du retournement, par-dessus tout
    h.fx = FxFrame(h, G.r * 5.2, G.r * 5.2, HW / 2, -G.med)
    h.flash = Piece(h.fx, "glow", "OVERLAY", 0)
    h.flash:SetAllPoints(h.fx)
    Light(h.flash)
    -- (son entrée, comme une plaque : en fondu, de 8 pixels plus bas ; rien qui la grandisse, elle a des mots)
    h.come = Arrive(h, 0)
    h.isHero = true
    h:SetScript("OnEnter", function(self) wall:Hover(self, true) end)
    h:SetScript("OnLeave", function(self)
        if self.IsMouseOver and self:IsMouseOver() then return end      -- (sur une de ses lignes : encore survolée)
        wall:Hover(self, false)
    end)
    h:SetScript("OnClick", function(self) wall:Open(self) end)
    return h
end

local function FillHero(h, id, t, tr, ink, seen)
    local info = TR.INFO[id]
    local R = TR.RARITY[info.rar]
    local s = Say(id, t, tr)
    h.id, h.info, h.say = id, info, s
    h.state = State(id, t, seen)
    Sides(h)
    if h.state == "back" then FillBack(h.back, info.rar, ink) end
    h.label:SetText(Tr(R.name))
    W.Color(h.label, R.text)
    PlaceRules(h.rules, h.label, info.rar, false, false)
    if h.rule then local c = R.ring or R.c; h.rule:SetVertexColor(c[1], c[2], c[3], 0.95 * (info.rar == "unc" and 0.6 or 1)) end
    if h.gem then SetPiece(h.gem, "gem_" .. info.rar) end
    SetPiece(h.medal, "m_" .. info.icon .. "_H")
    -- (sa lumière, dans les couleurs de sa rareté : dorée pour une légendaire)
    SetPiece(h.aura, "aura_" .. info.rar)
    if not h.breathe:IsPlaying() then h.aura:SetSize(h.auraSize * 1.03 / 0.97, h.auraSize * 1.03 / 0.97) end
    Lit(h.aura, { 1, 1, 1 }, TR.AURA)
    Lit(h.swell, R.fx[1], 0.24 * TR.AURA)           -- (additive comme la lueur : à sa force dans la maquette)
    Tint(h.flash, { (R.fx[1][1] + 1) / 2, (R.fx[1][2] + 1) / 2, (R.fx[1][3] + 1) / 2 }, 0.9)
    Tint(h.ring, R.fx[1], 0.55)
    h.title:SetText(Tr(info.title)); W.Color(h.title, ink.title)
    h.name:SetText(s.name); W.Color(h.name, s.color)
    h.value:SetText(s.value); W.Color(h.value, s.gold and ink.gold or ink.white)
    h.ctx:SetText(s.ctx); W.Color(h.ctx, ink.grey)
    if T.dore then h.div:SetColorTexture(1, 0.82, 0, 0.28) else h.div:SetColorTexture(1, 1, 1, 0.07) end
    -- dessous : ceux qui l'ont refait après (un exploit), ou les poursuivants (un record)
    local rows, first, head, foot = {}, 2, nil, nil
    if info.kind == "exploit" then
        for _, o in ipairs(t.others or {}) do
            rows[#rows + 1] = { key = o.key, value = Span(id, o.t1, o.t2) }
        end
        head = (#rows > 0) and Tr("Aussi réussi par") or nil
        if t.once then foot = Tr("un seul pionnier par guilde")
        elseif #rows == 0 then foot = Tr("personne d'autre ne l'a encore réussi")
        elseif #rows > 3 then
            foot = Tf((#rows - 3 == 1) and "et %s autre, réussi %s fois" or "et %s autres, réussi %s fois", W.Group(#rows - 3), W.Group(#rows + 1))
            for i = #rows, 4, -1 do rows[i] = nil end
        else foot = Tf("réussi %s fois dans la guilde", W.Group(#rows + 1)) end
    else
        for i = 2, math.min(4, #(t.board or {})) do rows[#rows + 1] = { key = t.board[i].key, value = Worth(id, t.board[i]) } end
        head = (#rows > 0) and Tr("Les poursuivants") or nil
    end
    h.head:SetText(head or "")
    W.Color(h.head, ink.head)
    h.foot:SetText(foot or "")
    W.Color(h.foot, ink.dim)
    for i, r in ipairs(h.rows) do
        local row = rows[i]
        r.key = row and row.key or nil
        r:SetShown(row ~= nil)
        if row then
            r.rank:SetText(ns.L.Nth(i - 1 + first)); W.Color(r.rank, ink.dim)
            r.name:SetText(GBW.Short(row.key)); W.Color(r.name, Color(row.key)); r.name:SetAlpha(0.92)
            r.value:SetText(row.value); W.Color(r.value, row.value:find("|T") and ink.gold or ink.white); r.value:SetAlpha(0.92)
        end
    end
end

-- ---------------------------------------------------------------------------
-- Les fenêtres par-dessus le mur : la fiche d'un trophée, la carte d'un joueur
-- ---------------------------------------------------------------------------
-- le fond d'une fenêtre (son ombre autour, 20 pixels) : la même pièce pour les deux hauteurs, en deux moitiés
local function Window(f, h)
    local atlas = ns.TrophyAtlas
    local set = T.dore and atlas.dore or atlas.simple
    local ph = set.window and set.window[4] or (h + 40)
    local half = (h + 40) / 2
    local top = Piece(f, "window", "BACKGROUND", -2)
    Crop(top, "window", 0, half / ph)
    top:SetPoint("TOPLEFT", f, "TOPLEFT", -20, 20)
    local bottom = Piece(f, "window", "BACKGROUND", -2)
    Crop(bottom, "window", 1 - half / ph, 1)
    bottom:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", -20, -20)
    -- (Simple : en haut, le filet lumineux d'une carte à la largeur de la fenêtre, qui s'éteint vers ses bouts, et sa
    -- lueur douce dessous ; de la couleur de la rareté ou de la classe, posée par TopTint)
    if not T.dore then
        f.topGlow = Piece(f, "ruleGlowWin", "BORDER", 0)
        f.topGlow:SetPoint("TOP", f, "TOP", 0, 0)
        Light(f.topGlow)
        f.top = Piece(f, "ruleWin", "BORDER", 1)
        f.top:SetPoint("TOP", f, "TOP", 0, 0)
    end
end
local function TopTint(f, c, a)
    if not f.top then return end
    Tint(f.top, c, a)
    Tint(f.topGlow, c, a * 0.22)
end
local function CloseButton(f, wall)
    local b = CreateFrame("Button", nil, f)
    b:SetSize(17, 17)
    b:SetPoint("CENTER", f, "TOPLEFT", WIN_W - 21, -21)
    b.tex = Piece(b, "close", "ARTWORK", 0)
    b.tex:SetAllPoints()
    b:SetScript("OnEnter", function(self) SetPiece(self.tex, "closeHot"); self.tex:SetAllPoints() end)
    b:SetScript("OnLeave", function(self) SetPiece(self.tex, "close"); self.tex:SetAllPoints() end)
    b:SetScript("OnClick", function() wall:CloseCard() end)
    f.close = b
end
local function Sep(f, x, y, w, h)
    local t = W.Rect(f, { 1, 1, 1, 1 }, "BORDER", 1)
    t:SetSize(w or 1, h or 1)
    t:SetPoint("TOPLEFT", f, "TOPLEFT", x, -y)
    if T.dore then t:SetColorTexture(1, 0.82, 0, 0.2) else t:SetColorTexture(1, 1, 1, 0.065) end
    return t
end
-- une ligne d'un classement (de la fiche) : son rang, son nom, sa valeur ; un clic ouvre la carte du joueur
local function Row(f, wall, x0, x1, y)
    local r = CreateFrame("Button", nil, f)
    r:SetSize(x1 - x0 + 8, 19)
    r:SetPoint("LEFT", f, "TOPLEFT", x0 - 4, -y)
    r.hl = W.Rect(r, { 1, 1, 1, 1 }, "BACKGROUND", 1)
    r.hl:SetAllPoints()
    r.rank = Text(r, "row", 8, 9.5, "LEFT", 24)
    r.name = Text(r, "row", 34, 9.5, "LEFT", 110)
    r.value = Text(r, "row", x1 - x0 + 4, 9.5, "RIGHT", 110)
    r:SetScript("OnClick", function(self) if self.key then wall:OpenCard(self.key) end end)
    r:SetScript("OnEnter", function(self) if self.key then self.name:SetAlpha(1); self.value:SetAlpha(1) end end)
    r:SetScript("OnLeave", function(self) self.name:SetAlpha(0.92); self.value:SetAlpha(0.92) end)
    return r
end

local SP = 22                                       -- (la marge des fenêtres)
local function NewSheet(wall, o)
    local s = CreateFrame("Frame", nil, o)
    s:Hide()
    s:SetSize(WIN_W, SHEET_H)
    s:SetPoint("CENTER", o, "CENTER", 0, 0)
    s:EnableMouse(true)
    Window(s, SHEET_H)
    CloseButton(s, wall)
    -- la médaille et sa lueur (coupée aux bords de la fenêtre)
    s.clip = CreateFrame("Frame", nil, s)
    s.clip:SetPoint("TOPLEFT", 1, -1)
    s.clip:SetPoint("BOTTOMRIGHT", -1, 1)
    if s.clip.SetClipsChildren then s.clip:SetClipsChildren(true) end
    s.auraF = CreateFrame("Frame", nil, s.clip)
    s.auraF:SetAllPoints(s)
    -- (la médaille sur la colonne des textes, au milieu du bloc du nom)
    local mx, my, tx = SP + 36, 61, 118
    s.aura = Piece(s.auraF, "aura_leg", "BACKGROUND", 1)
    s.auraSize = (s.aura:GetWidth() or 168) * 0.62 * 0.97    -- (51 pixels : éteinte avant les bords et le filet)
    s.aura:SetSize(s.auraSize * 1.03 / 0.97, s.auraSize * 1.03 / 0.97)
    s.aura:SetPoint("CENTER", s.auraF, "TOPLEFT", mx, -my)
    Light(s.aura)
    s.breathe = Breathe(s.aura, true)
    s.breathe.size = s.auraSize
    s.medal = Piece(s.auraF, "m_crowns_H", "ARTWORK", 0)
    s.medal:SetPoint("CENTER", s.auraF, "TOPLEFT", mx, -my)
    s.label = Text(s, "label", tx, 36, "LEFT", 200)
    s.title = Text(s, "stitle", tx, 60, "LEFT", 300)
    s.kind = Text(s, "csub", tx, 84, "LEFT", WIN_W - tx - 50)
    Sep(s, SP, 112, WIN_W - 2 * SP)
    s.howHead = Text(s, "shead", SP, 130, "LEFT", 200)
    s.how = Text(s, "what", SP, 152, "LEFT", WIN_W - 2 * SP)
    Sep(s, SP, 170, WIN_W - 2 * SP)
    Sep(s, 262, 178, 1, SHEET_H - 16 - 178)
    -- à gauche, le détenteur
    s.whoHead = Text(s, "shead", SP, 188, "LEFT", 220)
    s.name = Text(s, "bname", SP, 212, "LEFT", 220)
    s.sub = Text(s, "csub", SP, 230, "LEFT", 220)
    s.value = Text(s, "bigv", SP, 256, "LEFT", 220)
    s.ctx = Text(s, "line", SP, 276, "LEFT", 220)
    s.see = W.Button(s, "Voir sa carte", function() if s.key then wall:OpenCard(s.key) end end,
        { h = T.dore and 18 or 16, font = F.small, pad = 22 })    -- (comme « Ma carte »)
    s.see:SetPoint("LEFT", s, "TOPLEFT", SP, -(SHEET_H - 26))
    -- à droite, le classement (un record) ou ceux qui l'ont réussi après (un exploit)
    local x0, x1 = 282, WIN_W - SP
    s.listHead = Text(s, "shead", x0, 188, "LEFT", 200)
    s.rows = {}
    for i = 1, 5 do s.rows[i] = Row(s, wall, x0, x1, 210 + (i - 1) * 19) end
    s.note = Text(s, "line", x0, 212, "LEFT", x1 - x0)
    s.note2 = Text(s, "line", x0, 230, "LEFT", x1 - x0)
    s.mine = Text(s, "row", x0 + 4, SHEET_H - 26, "LEFT", 150)          -- (sur la ligne de « Voir sa carte »)
    s.mineValue = Text(s, "row", x1, SHEET_H - 26, "RIGHT", 110)
    s.open = Rise(s)
    return s
end

local function FillSheet(s, guild, id, ink)
    local L = ns.L
    local tr = L.Trophies(guild)
    local t = tr.by[id]
    local info = TR.INFO[id]
    local R = TR.RARITY[info.rar]
    local say = Say(id, t, tr)
    s.id, s.key = id, say and say.key or nil
    TopTint(s, R.ring or R.c, 0.95 * (info.rar == "unc" and 0.6 or 1))     -- (comme le filet de sa carte)
    SetPiece(s.aura, "aura_" .. info.rar)
    if not s.breathe:IsPlaying() then s.aura:SetSize(s.auraSize * 1.03 / 0.97, s.auraSize * 1.03 / 0.97) end
    Lit(s.aura, { 1, 1, 1 }, TR.AURA)
    SetPiece(s.medal, "m_" .. info.icon .. "_H")
    s.label:SetText(Tr(R.name)); W.Color(s.label, R.text)
    s.title:SetText(Tr(info.title)); W.Color(s.title, ink.title)
    s.kind:SetText(info.kind == "exploit" and Tr("Exploit : le premier qui le réussit le garde pour toujours.")
        or Tr("Record : il change de main dès qu'il est battu."))
    W.Color(s.kind, ink.grey)
    s.howHead:SetText(Tr("Pour l'obtenir")); W.Color(s.howHead, ink.head)
    s.how:SetText(How(id)); W.Color(s.how, ink.white)
    s.whoHead:SetText(info.kind == "record" and Tr("Détenu par") or Tr("Réussi en premier par")); W.Color(s.whoHead, ink.head)
    if say then
        s.name:SetText(say.name); W.Color(s.name, say.color)
        s.sub:SetText(Who(say.key)); W.Color(s.sub, ink.grey)
        s.value:SetText(say.value); W.Color(s.value, say.gold and ink.gold or ink.white)
        s.ctx:SetText(say.ctx); W.Color(s.ctx, ink.grey)
    end
    -- la liste de droite
    local rows, note, note2 = {}, nil, nil
    if info.kind == "record" then
        s.listHead:SetText(Tr("Le classement"))
        for i, p in ipairs(t.board or {}) do rows[i] = { rank = i, key = p.key, value = Worth(id, p) } end
    else
        s.listHead:SetText(Tr("Aussi réussi par"))
        local others = t.others or {}
        for i = 1, math.min(5, #others) do rows[i] = { rank = i + 1, key = others[i].key, value = Span(id, others[i].t1, others[i].t2) } end
        if t.once then
            note, note2 = Tr("Le tout premier tirage n'a lieu qu'une fois :"), Tr("un seul pionnier par guilde.")
        elseif #others == 0 then
            note = Tr("Personne d'autre ne l'a encore réussi.")
        else
            note = Tf("Réussi %s fois dans la guilde.", W.Group(#others + 1))
        end
    end
    W.Color(s.listHead, ink.head)
    for i, r in ipairs(s.rows) do
        local x = rows[i]
        r.key = x and x.key or nil
        r:SetShown(x ~= nil)
        if x then
            r.rank:SetText(L.Nth(x.rank)); W.Color(r.rank, (x.rank == 1) and ink.gold or ink.dim)
            r.name:SetText(GBW.Short(x.key)); W.Color(r.name, Color(x.key)); r.name:SetAlpha(0.92)
            r.value:SetText(x.value); W.Color(r.value, x.value:find("|T") and ink.gold or ink.white); r.value:SetAlpha(0.92)
            -- (le détenteur d'un record, sur un fond léger)
            r.hl:SetShown(x.rank == 1)
            if T.dore then r.hl:SetColorTexture(1, 0.82, 0, 0.07) else r.hl:SetColorTexture(R.c[1], R.c[2], R.c[3], 0.09) end
        end
    end
    -- (la note sous la liste d'un exploit : sous sa dernière ligne ; seule, en haut)
    local y = (#rows > 0) and (210 + #rows * 19 + 10 - 9.5) or 212
    s.note:ClearAllPoints()
    s.note:SetPoint("LEFT", s, "TOPLEFT", 282, -y)
    s.note:SetText(note or ""); W.Color(s.note, ink.grey)
    s.note2:SetText(note2 or ""); W.Color(s.note2, ink.grey)
    local mine = info.kind == "record" and t.mine and t.mine.rank > #rows and t.mine or nil
    s.mine:SetText(mine and Tf("Ta place : %s", L.Nth(mine.rank)) or ""); W.Color(s.mine, ink.grey)
    s.mineValue:SetText(mine and Worth(id, mine.p) or ""); W.Color(s.mineValue, ink.grey)
    s.see:SetShown(s.key ~= nil)
end

-- la carte d'un joueur
local function NewCard(wall, o)
    local c = CreateFrame("Frame", nil, o)
    c:Hide()
    c:SetSize(WIN_W, CARD_H)
    c:SetPoint("CENTER", o, "CENTER", 0, 0)
    c:EnableMouse(true)
    Window(c, CARD_H)
    CloseButton(c, wall)
    c.name = Text(c, "cname", SP, 31, "LEFT", 260)
    c.sub = Text(c, "csub", SP, 51, "LEFT", 260)
    c.since = Text(c, "csub", WIN_W - SP, 51, "RIGHT", 230)
    -- quatre tuiles
    c.tiles = {}
    local tw = (WIN_W - 2 * SP - 3 * 8) / 4
    for i = 1, 4 do
        local x = SP + (i - 1) * (tw + 8)
        local tile = CreateFrame("Frame", nil, c)
        tile:SetSize(tw, 54)
        tile:SetPoint("TOPLEFT", c, "TOPLEFT", x, -68)
        if T.dore then
            local bg = W.Rect(tile, Hex("0e0e10"), "BACKGROUND", 1)
            bg:SetAllPoints()
            Frame1(tile, 0, "BORDER", 2):SetColor(Hex("2c2c31"))
            local top = Line(tile, 6, 0, tw - 12, 1, "BORDER", 3)
            top:SetColorTexture(1, 0.82, 0, 0.35)
        elseif W.Poli and W.Poli() then
            W.Sh.Box(tile, { r = 5, fill = { 1, 1, 1, 0.03 }, edge = { 1, 1, 1, 0.07 }, layer = "BACKGROUND", sub = 1 })
        else
            local bg = W.Rect(tile, { 1, 1, 1, 0.03 }, "BACKGROUND", 1)
            bg:SetAllPoints()
            Frame1(tile, 0, "BORDER", 2):SetColor({ 1, 1, 1, 0.07 })
        end
        c.tiles[i] = { label = Text(tile, "tile", tw / 2, 16, "CENTER", tw - 8), value = Text(tile, "tval", tw / 2, 36, "CENTER", tw - 8) }
    end
    -- six lignes, en deux colonnes
    c.lines = {}
    local colw = (WIN_W - 2 * SP - 28) / 2
    for i = 1, 6 do
        local x = SP + ((i - 1) % 2) * (colw + 28)
        local y = 140 + math.floor((i - 1) / 2) * 19
        c.lines[i] = { label = Text(c, "line", x, y, "LEFT", colw * 0.6), value = Text(c, "line", x + colw, y, "RIGHT", colw * 0.4) }
        if i <= 4 then
            local u = Line(c, x, y + 9, colw, 1, "BORDER", 1)
            u:SetColorTexture(1, 1, 1, 0.045)
        end
    end
    -- ses trophées : les douze en rang
    Sep(c, SP, 196, WIN_W - 2 * SP)
    c.head = Text(c, "shead", SP, 214, "LEFT", 200)
    c.count = Text(c, "shead", WIN_W - SP, 214, "RIGHT", 120)
    c.medals = {}
    local n = #(ns.L and ns.L.TROPHIES or {})
    local step = (WIN_W - 2 * SP - 31.2) / math.max(1, n - 1)    -- (les médailles des bouts sur les bords de la colonne)
    for i, id in ipairs(ns.L and ns.L.TROPHIES or {}) do
        local info = TR.INFO[id]
        local m = CreateFrame("Button", nil, c)
        m:SetSize(36, 36)
        m:SetPoint("CENTER", c, "TOPLEFT", SP + 15.6 + step * (i - 1), -248)
        m.id = id
        m.body = CreateFrame("Frame", nil, m)
        m.body:SetSize(36, 36)
        m.body:SetPoint("CENTER", 0, 0)
        m.glow = Piece(m.body, "glow", "BACKGROUND", 0)
        m.glow:SetSize(63, 63)
        m.glow:SetPoint("CENTER", 0, 0)
        m.qring = Piece(m.body, "qringC_" .. info.rar, "ARTWORK", 0)
        m.qring:SetPoint("CENTER", 0, 0)
        m.qmark = Piece(m.body, "qmarkC", "ARTWORK", 1)
        m.qmark:SetPoint("CENTER", 0, 0)
        m.tex = Piece(m.body, "m_" .. info.icon .. "_C", "ARTWORK", 2)
        m.tex:SetPoint("CENTER", 0, 0)
        m.dot = W.Rect(c, { 1, 1, 1, 1 }, "ARTWORK", 0)
        m.dot:SetSize(3, 3)
        m.dot:SetPoint("CENTER", c, "TOPLEFT", SP + 15.6 + step * (i - 1), -270)
        -- (survolée, elle monte de 2 pixels et s'éclaire, même éteinte)
        m:SetScript("OnEnter", function(self)
            self.body:ClearAllPoints(); self.body:SetPoint("CENTER", 0, 2)
            self.body:SetAlpha(math.min(1, (self.rest or 1) + 0.3))
            wall:MedalTip(self)
        end)
        m:SetScript("OnLeave", function(self)
            self.body:ClearAllPoints(); self.body:SetPoint("CENTER", 0, 0)
            self.body:SetAlpha(self.rest or 1)
            W.Untip(self)
        end)
        c.medals[i] = m
    end
    c.summary = Text(c, "summary", SP, CARD_H - 26, "LEFT", WIN_W - 2 * SP)
    if c.summary.SetWordWrap then c.summary:SetWordWrap(true) end
    if c.summary.SetMaxLines then c.summary:SetMaxLines(2) end
    c.open = Rise(c)
    return c
end

-- la phrase qui dit les trophées d'un joueur ; seen : ce que ce PC a découvert (un trophée qu'il n'a pas encore
-- retourné n'est pas nommé)
local function Summary(card, tr, seen)
    local held, hidden, redone = {}, 0, {}
    for _, id in ipairs(card.held) do
        if seen.u[id] then held[#held + 1] = Low(Tr(TR.INFO[id].title)) else hidden = hidden + 1 end
    end
    for _, x in ipairs(card.redone) do
        if seen.u[x.id] then redone[#redone + 1] = { title = Low(Tr(TR.INFO[x.id].title)), first = tr.by[x.id].holder.key } end
    end
    local n = #held + hidden
    local out = {}
    if n > 0 then
        if hidden == 0 and n == 1 then out[#out + 1] = Tf("Détient %s.", held[1])
        elseif hidden == 0 and n == 2 then out[#out + 1] = Tf("Détient %s et %s.", held[1], held[2])
        elseif #held >= 2 then out[#out + 1] = Tf("Détient %s trophées, dont %s et %s.", W.Group(n), held[1], held[2])
        elseif #held == 1 then out[#out + 1] = Tf("Détient %s trophées, dont %s.", W.Group(n), held[1])
        else out[#out + 1] = Tf(W.One(n) and "Détient %s trophée, encore à découvrir." or "Détient %s trophées, encore à découvrir.", W.Group(n)) end
    end
    if #redone > 0 then
        local also = n > 0
        if #redone == 1 then
            out[#out + 1] = Tf(also and "A aussi réussi %s, après %s." or "A réussi %s, après %s.", redone[1].title, GBW.Short(redone[1].first))
        elseif #redone == 2 then
            out[#out + 1] = Tf(also and "A aussi réussi %s et %s." or "A réussi %s et %s.", redone[1].title, redone[2].title)
        else
            out[#out + 1] = Tf(also and "A aussi réussi %s exploits après leur détenteur." or "A réussi %s exploits après leur détenteur.", W.Group(#redone))
        end
    end
    if #out == 0 then
        local played = card.p and card.p.played or 0
        return (played == 0) and Tr("Pas encore de tirage joué.") or Tr("Aucun trophée pour l'instant.")
    end
    return table.concat(out, " ")
end
TR.Summary = Summary

local function FillCard(c, guild, key, ink, seen)
    local L = ns.L
    local card = L.Card(guild, key)
    local tr = L.Trophies(guild)
    local p = card.p
    c.key = key
    local col = Color(key)
    c.name:SetText(GBW.Short(key)); W.Color(c.name, col)
    TopTint(c, col, 0.95)
    c.sub:SetText(Who(key)); W.Color(c.sub, ink.grey)
    if card.lists < card.lines then
        c.since:SetText(Tf("listes connues pour %s tirages sur %s", W.Group(card.lists), W.Group(card.lines)))
    else
        c.since:SetText(p and p.firstAt and Tf("premier tirage le %s", Date(p.firstAt)) or "")
    end
    W.Color(c.since, ink.grey)
    local played, lists = p and p.played or 0, card.lists
    local tiles = {
        { Tr("Tirages joués"), Tf("%s sur %s", W.Group(played), W.Group(lists)), ink.white },
        { Tr("Or misé"), Coin(p and p.staked or 0), (p and p.staked or 0) > 0 and ink.gold or ink.white },
        { Tr("Victoires"), W.Group(p and p.wins or 0), ink.white },
        { Tr("Bilan"), Signed(p and p.profit or 0), ((p and p.profit or 0) > 0 and ink.green) or ((p and p.profit or 0) < 0 and ink.red) or ink.white },
    }
    for i, x in ipairs(tiles) do
        c.tiles[i].label:SetText(x[1]); W.Color(c.tiles[i].label, T.dore and ink.head or ink.grey)
        c.tiles[i].value:SetText(x[2]); W.Color(c.tiles[i].value, x[3])
    end
    local lines = {
        { Tr("Or gagné"), Coin(p and p.won or 0) },
        { Tr("Plus gros lot"), (p and p.best > 0) and Coin(p.best) or Tr("aucun") },
        { Tr("Chance moyenne"), (played > 0) and Pct(p.chance / played) or Tr("aucune") },
        { Tr("Dernière victoire"), (p and p.last > 0) and Date(p.last) or Tr("aucune") },
        { Tr("Meilleure série"), (p and p.run > 0) and Tf(W.One(p.run) and "%s victoire" or "%s victoires", W.Group(p.run)) or Tr("aucune") },
        { Tr("Classement"), card.rank and Tf("%s sur %s", L.Nth(card.rank), W.Group(card.of)) or Tr("pas classé") },
    }
    for i, x in ipairs(lines) do
        c.lines[i].label:SetText(x[1]); W.Color(c.lines[i].label, ink.grey)
        c.lines[i].value:SetText(x[2]); W.Color(c.lines[i].value, x[2]:find("|T") and ink.gold or ink.white)
    end
    -- les douze : les siens allumés et marqués d'un point, ceux qu'il a refaits après leur détenteur plus pâles, les
    -- autres éteints ; un secret, ou un trophée pas encore découvert sur ce PC, en noir avec son « ? »
    local held, redone = {}, {}
    for _, id in ipairs(card.held) do held[id] = true end
    for _, x in ipairs(card.redone) do redone[x.id] = x.rank end
    c.held, c.redone = held, redone
    for _, m in ipairs(c.medals) do
        local id = m.id
        local t = tr.by[id]
        local R = TR.RARITY[TR.INFO[id].rar]
        local state = State(id, t, seen)
        m.state = state
        local dark = state ~= "face"
        m.qring:SetShown(dark); m.qmark:SetShown(dark)
        m.tex:SetShown(not dark)
        m.glow:SetShown(state == "face" and held[id] == true)
        Tint(m.glow, R.halo, 0.6)
        m.rest = dark and 0.3 or (held[id] and 1 or (redone[id] and 0.6 or 0.2))
        m.body:SetAlpha(m.rest)
        m.dot:SetShown(held[id] == true)
        Tint(m.dot, R.c, 1)
    end
    local mine = 0
    for _ in pairs(held) do mine = mine + 1 end
    c.head:SetText(Tr("Ses trophées")); W.Color(c.head, ink.head)
    c.count:SetText(Tf("%s sur %s", W.Group(mine), W.Group(#c.medals))); W.Color(c.count, ink.dim)
    c.summary:SetText(Summary(card, tr, seen)); W.Color(c.summary, ink.grey)
end

-- le voile, la fiche et la carte, par-dessus le mur
local function NewOverlay(wall)
    local o = CreateFrame("Frame", nil, wall.panel)
    o:Hide()
    o:SetAllPoints(wall.panel)
    o:EnableMouse(true)
    o:EnableMouseWheel(true)
    o:SetScript("OnMouseWheel", function() end)
    o.veil = W.Rect(o, { 0, 0, 0, 0.72 }, "BACKGROUND")
    o.veil:SetPoint("TOPLEFT", 1, -1)
    o.veil:SetPoint("BOTTOMRIGHT", -1, 1)
    o:SetScript("OnMouseDown", function() wall:CloseCard() end)
    -- Échap ferme la fenêtre seule, les autres touches passent au jeu. Le jeu interdit à un addon de changer ce
    -- passage en combat : elle ne prend le clavier qu'ouverte hors combat, et le rend dès qu'un combat commence
    -- (Échap ferme alors toute la fenêtre, comme ailleurs dans l'addon)
    o.keys = o.SetPropagateKeyboardInput and o.EnableKeyboard and true or false
    if o.keys then
        o:SetScript("OnKeyDown", function(self, key)
            if InCombatLockdown and InCombatLockdown() then return end
            if key == "ESCAPE" then self:SetPropagateKeyboardInput(false); wall:CloseCard()
            else self:SetPropagateKeyboardInput(true) end
        end)
        o:RegisterEvent("PLAYER_REGEN_DISABLED")
        o:RegisterEvent("PLAYER_REGEN_ENABLED")
        o:SetScript("OnEvent", function(self, ev)
            if ev == "PLAYER_REGEN_DISABLED" then self:EnableKeyboard(false)
            elseif self:IsShown() then self:EnableKeyboard(true); self:SetPropagateKeyboardInput(true) end
        end)
    end
    o.sheet = NewSheet(wall, o)
    o.card = NewCard(wall, o)
    o.open = Group(o)
    if o.open then Fade(o.open, 1, 0, 1, 0.18, 0, "OUT") end
    return o
end

-- ---------------------------------------------------------------------------
-- Le mur
-- ---------------------------------------------------------------------------
-- nil si le jeu ne trouve pas les images (il ne lit un fichier ajouté par une mise à jour qu'après un
-- redémarrage ; GetTextureFileID donne nil pour un fichier qu'il ne trouve pas)
function TR.Ready(parent)
    if not ns.TrophyAtlas then return false end
    local set = T.dore and ns.TrophyAtlas.dore or ns.TrophyAtlas.simple
    if not set.files then return false end
    local found = true
    for _, file in ipairs(set.files) do
        local probe = parent:CreateTexture(nil, "BACKGROUND")
        probe:SetTexture(MEDIA .. file)
        if probe.GetTextureFileID and probe:GetTextureFileID() == nil then found = false end
        probe:Hide()
    end
    return found
end

function TR.New(parent)
    if not TR.Ready(parent) then return nil end
    SizeFonts()
    PW = T.dore and 148 or 150                     -- (comme la maquette : le panneau Doré a 8 pixels de moins)
    local wall = CreateFrame("Frame", nil, parent)
    wall:Hide()
    -- le panneau : le fond des tableaux de l'addon, une lumière douce venue d'en haut
    local panel = CreateFrame("Frame", nil, wall)
    panel:SetAllPoints()
    wall.panel = panel
    if T.dore then
        panel.well = T.Well(panel)
        panel.well:SetAllPoints()
    elseif W.Poli and W.Poli() then
        W.Sh.Box(panel, { at = panel, r = 8, fill = { 0, 0, 0, 0.22 }, edge = { 1, 1, 1, 0.045 } })
    else
        local bg = W.Rect(panel, { 0, 0, 0, 0.22 }, "BACKGROUND")
        bg:SetAllPoints()
    end
    panel.lightF = CreateFrame("Frame", nil, panel)
    panel.lightF:SetAllPoints()
    panel.light = Piece(panel.lightF, "glow", "BACKGROUND", 0)
    Crop(panel.light, "glow", 60 / 128, 1)
    panel.light:SetPoint("TOP", panel, "TOP", 0, 0)
    panel.light:SetVertexColor(1, 1, 1, T.dore and 0.055 or 0.08)
    -- la carte phare à gauche ; le mur à droite, dans une fenêtre qui coupe ce qui dépasse
    wall.hero = NewHero(wall)
    wall.hero:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, -PAD)
    wall.view = CreateFrame("Frame", nil, panel)
    wall.view:EnableMouseWheel(true)
    wall.view:SetScript("OnMouseWheel", function(_, delta) wall:Wheel(delta) end)
    -- (ce qui coupe le mur : 8 pixels de plus à gauche, dans l'écart avec la carte phare, pour que la lumière qui
    -- déborde d'un dos de la première colonne ne soit pas coupée net)
    wall.clip = CreateFrame("Frame", nil, panel)
    wall.clip:SetPoint("TOPLEFT", wall.view, "TOPLEFT", -8, 0)
    wall.clip:SetPoint("BOTTOMRIGHT", wall.view, "BOTTOMRIGHT", 0, 0)
    if wall.clip.SetClipsChildren then wall.clip:SetClipsChildren(true) end
    wall.content = CreateFrame("Frame", nil, wall.clip)
    wall.content:SetSize(1, 1)
    wall.fadeF = CreateFrame("Frame", nil, wall.view)
    wall.fadeF:SetAllPoints()
    wall.fade = Piece(wall.fadeF, "fade", "OVERLAY", 0)
    -- la barre de défilement, celle des listes de l'addon (W.List) : 4 pixels en Simple, 6 en Doré
    local bar = CreateFrame("Frame", nil, panel)
    bar:SetWidth(8)
    wall.bar = bar
    bar.thumb = CreateFrame("Button", nil, bar)
    bar.thumb:SetWidth(8)
    local inset = T.dore and 1 or 2
    if W.Poli and W.Poli() then
        bar.track = W.Sh.Box(bar, { r = 99, inset = { inset, inset, 0, 0 }, fill = C.track }).fill
        bar.thumb.tex = W.Sh.Box(bar.thumb, { r = 99, inset = { inset, inset, 0, 0 }, layer = "ARTWORK", fill = C.thumb }).fill
    else
        bar.track = W.Rect(bar, C.track)
        bar.track:SetPoint("TOPLEFT", inset, 0)
        bar.track:SetPoint("BOTTOMRIGHT", -inset, 0)
        bar.thumb.tex = W.Rect(bar.thumb, C.thumb, "ARTWORK")
        bar.thumb.tex:SetPoint("TOPLEFT", inset, 0)
        bar.thumb.tex:SetPoint("BOTTOMRIGHT", -inset, 0)
    end
    if not T.dore and C.thumbHot then
        bar.thumb:SetScript("OnEnter", function(self) W.Paint(self.tex, C.thumbHot) end)
        bar.thumb:SetScript("OnLeave", function(self) W.Paint(self.tex, C.thumb) end)
    end
    bar.thumb:SetScript("OnMouseDown", function(self)
        local _, y = GetCursorPosition()
        wall.drag = { y = y / (UIParent:GetEffectiveScale() or 1), off = wall.offset }
        self:SetScript("OnUpdate", function() wall:Drag() end)
    end)
    bar.thumb:SetScript("OnMouseUp", function(self) wall.drag = nil; self:SetScript("OnUpdate", nil) end)
    bar:EnableMouse(true)
    bar:SetScript("OnMouseDown", function(self)
        local _, y = GetCursorPosition()
        local top = self.thumb:GetTop() or 0
        wall:Wheel((y / (self:GetEffectiveScale() or 1) > top) and 1 or -1, 2)
    end)
    -- les sections et les plaques
    wall.sections = {}
    for i, s in ipairs({ { "exploit", "Exploits", "au premier qui les réussit" }, { "record", "Records", "au meilleur, mis à jour dès qu'ils sont battus" } }) do
        local f = CreateFrame("Frame", nil, wall.content)
        f:SetHeight(HEAD)
        f.kind, f.key, f.hint = s[1], s[2], s[3]
        f.title = W.Text(f, FONT.section, nil, "LEFT", "OVERLAY")
        f.title:SetPoint("LEFT", f, "LEFT", 2, 0)
        f.sub = W.Text(f, FONT.sechint, nil, "LEFT", "OVERLAY")
        f.sub:SetPoint("LEFT", f.title, "RIGHT", 10, -0.5)
        f.line = W.Rect(f, { 1, 1, 1, 1 }, "ARTWORK", 0)
        f.line:SetHeight(1)
        f.line:SetPoint("LEFT", f.sub, "RIGHT", 12, 0.5)
        f.line:SetPoint("RIGHT", f, "RIGHT", -2, 0)
        f.come = Arrive(f, 0)
        wall.sections[i] = f
    end
    wall.plates = {}
    for _, id in ipairs(ns.L and ns.L.TROPHIES or {}) do wall.plates[id] = NewPlate(wall, id) end
    wall.over = NewOverlay(wall)
    wall.card = wall.over                          -- (le voile et ses fenêtres ; IsCardOpen, CloseCard)
    wall.offset = 0

    -- (HookScript : SetScript ôterait les crochets déjà posés, celui qui arrondit le fond du thème Simple)
    wall:HookScript("OnSizeChanged", function(self) self:Layout() end)
    -- (chaque fois qu'il apparaît, l'onglet ouvert ou la fenêtre rouverte : l'apparition, comme le podium. La fenêtre
    -- rouverte remplit le mur avant de le montrer, l'onglet le montre avant de le remplir : Fill, qui suit alors, met
    -- les plaques à jour sans refaire l'apparition. La toute première fois, l'apparition attend le premier Fill)
    wall:HookScript("OnShow", function(self)
        self.shownAt = GetTime()
        if self.order then self:Play() else self.wantPlay = true end
    end)
    wall:HookScript("OnHide", function(self) self:Stop(); self:CloseCard() end)

    -- toutes les cartes de ce mur : les plaques et la carte phare
    function wall:Cards()
        local list = {}
        for _, p in pairs(self.plates) do list[#list + 1] = p end
        list[#list + 1] = self.hero
        return list
    end

    -- Remplit tout depuis les trophées de la guilde ; rend la ligne du bas
    function wall:Fill(guild)
        local L = ns.L
        self.guild = guild
        local tr = L.Trophies(guild)
        local d = L.Data(guild)
        local ink = Ink()
        self.ink = ink
        -- ce que ce PC a déjà découvert (u) et le détenteur de chaque record quand on l'a regardé (h). La première
        -- fois, rien : chaque trophée débloqué attend face cachée qu'on le retourne
        local seen = d.tseen
        if type(seen) ~= "table" or type(seen.u) ~= "table" or type(seen.h) ~= "table" then
            seen = { h = {}, u = {} }
            d.tseen = seen
        end
        self.seen = seen
        -- la carte phare : le premier trophée gagné dans l'ordre de prestige
        local heroId, was = nil, self.heroId
        for _, id in ipairs(L.TROPHIES) do if tr.by[id].holder then heroId = id break end end
        if heroId ~= was and self.hero.flipping then self:EndFlip(self.hero) end
        self.heroId = heroId
        if heroId then FillHero(self.hero, heroId, tr.by[heroId], tr, ink, seen) end
        self.hero:SetShown(heroId ~= nil)
        if heroId and seen.u[heroId] and TR.INFO[heroId].kind == "record" then seen.h[heroId] = tr.by[heroId].holder.key end
        -- (un premier trophée, ou un plus prestigieux, prend la carte phare sous nos yeux : elle entre et vit. Changé
        -- pendant que le mur était caché, à l'image même où il vient d'apparaître : l'apparition reprend, sur le mur
        -- d'aujourd'hui)
        if self.filled and heroId ~= was and self:IsVisible() then
            if self.shownAt == GetTime() then self.wantPlay = true
            elseif heroId then self:PlayHero() else self:StopHero() end
        end
        self.filled = true
        -- le mur : chaque section dans l'ordre de prestige, les secrets à la fin
        self.order = {}
        for _, kind in ipairs({ "exploit", "record" }) do
            local won, secret = {}, {}
            for _, id in ipairs(L.TROPHIES) do
                if TR.INFO[id].kind == kind and id ~= heroId then
                    if tr.by[id].holder then won[#won + 1] = id else secret[#secret + 1] = id end
                end
            end
            for _, id in ipairs(secret) do won[#won + 1] = id end
            self.order[kind] = won
        end
        for id, p in pairs(self.plates) do
            if id == heroId then
                -- (devenu la carte phare : la plaque cachée ne vit plus, son dos ni sa lueur)
                if p.flipping then self:EndFlip(p) end
                self:StopBack(p); Stop(p.breathe)
                p:Hide()
            else Fill(p, id, tr.by[id], tr, ink, seen) end
        end
        for _, f in ipairs(self.sections) do
            f.title:SetText(Tr(f.key)); W.Color(f.title, ink.title)
            f.sub:SetText(Tr(f.hint)); W.Color(f.sub, ink.grey)
            if T.dore then f.line:SetColorTexture(1, 0.82, 0, 0.2) else f.line:SetColorTexture(1, 1, 1, 0.06) end
        end
        self:Layout()
        -- (après Layout, qui remontre la plaque de l'ancienne carte phare : chaque carte montrée a sa teinte)
        for _, c in ipairs(self:Cards()) do
            if c:IsShown() then self:Look(c, self.hot == c) end
        end
        if self:IsVisible() then
            if self.wantPlay then self.wantPlay = nil; self:Play()
            else self:Live() end
        end
        -- (une fenêtre ouverte se met à jour avec le reste)
        local o = self.over
        if o:IsShown() then
            if o.sheet:IsShown() and o.sheet.id and tr.by[o.sheet.id].holder then FillSheet(o.sheet, guild, o.sheet.id, ink)
            elseif o.sheet:IsShown() then self:CloseCard() end
            if o.card:IsShown() and o.card.key then FillCard(o.card, guild, o.card.key, ink, seen) end
        end
        return self:Footer()
    end

    -- la ligne du bas : combien de trophées débloqués et de détenteurs, combien à découvrir ici
    function wall:Footer()
        local L = ns.L
        local tr = L.Trophies(self.guild)
        local won, holders, unseen = 0, {}, 0
        for _, id in ipairs(L.TROPHIES) do
            local t = tr.by[id]
            if t.holder then
                won = won + 1
                holders[t.holder.key] = true
                if not self.seen.u[id] then unseen = unseen + 1 end
            end
        end
        local nh = 0
        for _ in pairs(holders) do nh = nh + 1 end
        local n = W.Hex(C.text)
        local s = Tf(W.One(won) and "%s trophée débloqué sur %s" or "%s trophées débloqués sur %s", n .. W.Group(won) .. "|r", n .. W.Group(#L.TROPHIES) .. "|r")
        if nh > 0 then s = Tf(W.One(nh) and "%s, %s détenteur" or "%s, %s détenteurs", s, n .. W.Group(nh) .. "|r") end
        if unseen > 0 then
            s = s .. "      " .. Tf("%s à découvrir : clic sur une carte cachée pour la découvrir", n .. W.Group(unseen) .. "|r")
        end
        if tr.lines == 0 then
            -- (aucun tirage : le mur montre les douze secrets, la ligne du bas dit pourquoi)
            s = s .. "      " .. W.Hex(C.faint) .. Tr("Aucun tirage pour l'instant : les trophées viendront avec les premiers jackpots.") .. "|r"
        elseif tr.lists < tr.lines then s = s .. "      " .. Tf("listes connues pour %s tirages sur %s", W.Group(tr.lists), W.Group(tr.lines)) end
        if won > 0 and unseen == 0 and tr.lists >= tr.lines then
            s = s .. "      " .. W.Hex(C.faint) .. Tr("clic sur un trophée pour sa fiche") .. "|r"
        end
        return s
    end

    -- la place de chaque chose, selon la taille du panneau
    function wall:Layout()
        local pw, ph = self.panel:GetWidth() or 0, self.panel:GetHeight() or 0
        if pw <= 0 or ph <= 0 then return end
        local hero = self.hero:IsShown()
        local left = hero and (PAD + HW + GAP) or PAD
        self.view:ClearAllPoints()
        self.view:SetPoint("TOPLEFT", self.panel, "TOPLEFT", left, -PAD)
        self.view:SetPoint("BOTTOMRIGHT", self.panel, "BOTTOMRIGHT", -PAD, PAD)
        local vw, vh = pw - left - PAD, ph - 2 * PAD
        local bar = 12                                  -- (la place de la barre, à droite des plaques)
        local cols = math.max(1, math.floor((vw - bar + GAP) / (PW + GAP)))
        local width = cols * PW + (cols - 1) * GAP
        self.cols, self.vh = cols, vh
        self.x0 = math.max(0, math.floor((vw - bar - width) / 2))   -- (plus large que les colonnes : au milieu)
        self.content:SetSize(math.max(1, width), 1)
        local y = 0
        for _, f in ipairs(self.sections) do
            local list = self.order and self.order[f.kind] or {}
            f:SetShown(#list > 0)
            if #list > 0 then
                f:ClearAllPoints()
                f:SetPoint("TOPLEFT", self.content, "TOPLEFT", 0, -y)
                f:SetWidth(width)
                y = y + HEAD + 4
                for i, id in ipairs(list) do
                    local p = self.plates[id]
                    local c, r = (i - 1) % cols, math.floor((i - 1) / cols)
                    p:ClearAllPoints()
                    p.y = y + r * (PH + GAP)
                    p:SetPoint("TOPLEFT", self.content, "TOPLEFT", c * (PW + GAP), -p.y)
                    p:Show()
                end
                local rows = math.ceil(#list / cols)
                y = y + rows * PH + (rows - 1) * GAP + 12
            end
        end
        self.height = math.max(0, y - 12)
        self.content:SetHeight(math.max(1, self.height))
        self.fade:SetSize(width, 14)
        self:Scroll(self.offset or 0, true)
    end

    -- le défilement : au pixel, borné ; la barre, sa poignée, le fondu du bas
    function wall:Scroll(off, now)
        local most = math.max(0, (self.height or 0) - (self.vh or 0))
        off = math.max(0, math.min(most, off or 0))
        self.offset = off
        self.content:ClearAllPoints()
        self.content:SetPoint("TOPLEFT", self.view, "TOPLEFT", self.x0 or 0, math.floor(off + 0.5))
        self.fade:ClearAllPoints()
        self.fade:SetPoint("BOTTOMLEFT", self.view, "BOTTOMLEFT", self.x0 or 0, 0)
        local bar = self.bar
        bar:ClearAllPoints()
        bar:SetPoint("TOPRIGHT", self.view, "TOPRIGHT", -1, 0)
        bar:SetPoint("BOTTOMRIGHT", self.view, "BOTTOMRIGHT", -1, 0)
        bar:SetShown(most > 0)
        self.fade:SetShown(off < most - 1)
        -- (le mur coupe ce qui dépasse à l'image, pas à la souris : chaque plaque ne se survole et ne se clique que
        -- dans sa partie visible, sans quoi une plaque cachée sous le bas du mur prendrait le clic de « Ma carte »)
        local vh = self.vh or 0
        for _, p in pairs(self.plates) do
            if p:IsShown() and p.y then
                local top = p.y - off
                local cut, under = math.max(0, -top), math.max(0, top + PH - vh)
                if cut + under >= PH - 1 then p:EnableMouse(false); p:EnableMouseWheel(false)
                else
                    p:EnableMouse(true); p:EnableMouseWheel(true)
                    p:SetHitRectInsets(0, 0, math.floor(cut), math.floor(under))
                end
            end
        end
        if most > 0 then
            local h = self.vh or 1
            local th = math.max(24, math.floor(h * h / (self.height or h)))
            bar.thumb:SetHeight(th)
            bar.thumb:ClearAllPoints()
            bar.thumb:SetPoint("TOP", bar, "TOP", 0, -math.floor((h - th) * off / most + 0.5))
        end
    end
    -- une rangée par cran de la molette (n crans : un clic sur la barre en fait deux), glissée en 0,15 s
    function wall:Wheel(delta, n)
        local to = (self.target or self.offset or 0) - delta * (PH + GAP) * (n or 1)
        local most = math.max(0, (self.height or 0) - (self.vh or 0))
        to = math.max(0, math.min(most, to))
        self.target, self.from, self.slide = to, self.offset or 0, GetTime()
        self.view:SetScript("OnUpdate", function()
            local k = math.min(1, (GetTime() - self.slide) / 0.15)
            local e = 1 - (1 - k) * (1 - k)
            self:Scroll(self.from + (self.target - self.from) * e)
            if k >= 1 then self.view:SetScript("OnUpdate", nil); self.target = nil end
        end)
    end
    function wall:Drag()
        if not self.drag then return end
        local _, y = GetCursorPosition()
        y = y / (UIParent:GetEffectiveScale() or 1)
        local most = math.max(0, (self.height or 0) - (self.vh or 0))
        local h = self.vh or 1
        local th = math.max(24, math.floor(h * h / (self.height or h)))
        local room = math.max(1, h - th)
        self:Scroll(self.drag.off + (self.drag.y - y) * most / room)
    end

    -- le survol : la carte monte de 2 pixels et s'éclaire ; un dos avive sa lumière
    function wall:Look(p, on)
        if p.state == "back" and not p.flipping then
            LookBack(p.back, on, false, self.ink or Ink())
        elseif p.isHero then
            SetPiece(p.bg, on and "heroHot" or "hero")
        else
            SetPiece(p.bg, p.secret and (on and "secretHot" or "secret") or (on and "plateHot" or "plate"))
            if not p.secret then
                local R = TR.RARITY[p.info.rar]
                Lit(p.glow, R.halo, on and 1 or R.glow)
            end
        end
        if not p.isHero then
            p.body:ClearAllPoints()
            p.body:SetPoint("TOPLEFT", 0, on and 2 or 0)
        end
    end
    function wall:Hover(p, on)
        self.hot = on and p or nil
        self:Look(p, on)
        -- (plus d'infobulle sur le mur : la fiche dit tout, au clic)
        if on and p.state == "face" and p.new and p.say then
            self.seen.h[p.id] = p.say.key
            p.new = false
            p.pill:Hide(); p.pillText:Hide()
            PlaceRules(p.rules, p.label, p.info.rar, false, false)
        end
    end

    -- l'infobulle d'une médaille de la carte d'un joueur
    function wall:MedalTip(m)
        local c = self.over.card
        if not self.guild or not c.key then return end
        local tr = ns.L.Trophies(self.guild)
        local id = m.id
        local t = tr.by[id]
        local info = TR.INFO[id]
        local R = TR.RARITY[info.rar]
        local name = function(key) return W.Hex(Color(key)) .. GBW.Short(key) .. "|r" end
        -- (son état de maintenant, pas celui du remplissage de la carte : une donnée arrivée entre les deux)
        local state = State(id, t, self.seen or { u = {}, h = {} })
        local s = Say(id, t, tr)
        if not s then state = "secret" end
        W.Tip(m, function(tt)
            local grey = { 0.62, 0.64, 0.7 }
            if state == "secret" then
                tt:SetText(Tr("Trophée secret"), 0.85, 0.86, 0.9)
                tt:AddLine(Tr(R.name), R.text[1], R.text[2], R.text[3])
                tt:AddLine(Tr("Personne dans la guilde ne l'a encore débloqué."), grey[1], grey[2], grey[3])
                return
            end
            if state == "back" then
                tt:SetText(Tr("Trophée à découvrir"), 0.85, 0.86, 0.9)
                tt:AddLine(Tr(R.name), R.text[1], R.text[2], R.text[3])
                tt:AddLine(Tr("Retourne sa carte sur le mur pour le découvrir."), grey[1], grey[2], grey[3])
                return
            end
            tt:SetText(Tr(info.title), R.text[1], R.text[2], R.text[3])
            tt:AddLine(Tr(R.name), grey[1], grey[2], grey[3])
            tt:AddLine(How(id), 0.9, 0.9, 0.92)
            tt:AddLine(" ")
            -- (lui-même, ou sa place parmi ceux qui l'ont refait, d'après les données de maintenant)
            local mine, again = s.key == c.key, nil
            for i, o in ipairs(t.others or {}) do if o.key == c.key then again = i + 1 end end
            if again and not mine then
                tt:AddLine(Tf("Réussi par %s, en %s", name(c.key), ns.L.Nth(again)), 1, 1, 1)
            else
                tt:AddDoubleLine(Tf(info.kind == "record" and "Détenu par %s" or "Réussi en premier par %s", name(s.key)), s.value, 1, 1, 1, 1, 1, 1)
                if mine then tt:AddLine(s.ctx, grey[1], grey[2], grey[3]) end
            end
        end, "ANCHOR_TOP")
    end

    -- le clic : un dos se retourne ; un trophée découvert ouvre sa fiche ; un secret, rien
    function wall:Open(p)
        if p.flipping or not self.guild then return end
        if p.state == "back" then self:Discover(p)
        elseif p.state == "face" and p.id then self:OpenSheet(p.id) end
    end

    -- découvrir un trophée : noté pour ce PC (une seule fois : son détenteur peut changer ensuite), retourné
    function wall:Discover(p)
        local t = ns.L.Trophies(self.guild).by[p.id]
        if not t or not t.holder then return end
        self.seen.u[p.id], self.seen.h[p.id] = true, t.holder.key
        p.flipping = true
        local sum = self:Fill(self.guild)
        if self.sum then self.sum:SetText(sum) end
        -- (une donnée arrivée juste avant le clic a pu changer la carte phare : ce Fill a fini le retournement)
        if not p.flipping or not p:IsShown() or (p.isHero and self.heroId ~= p.id) then return end
        self:Flip(p)
    end
    function wall:Flip(p)
        p.flip = p.flip or MakeFlip(p)
        local f = p.flip
        self:StopBack(p)
        if not f then self:EndFlip(p); return end
        LookBack(p.back, true, true, self.ink or Ink())
        Sides(p)
        p.fx:Show(); p.ringF:Show()                  -- (transparents : leurs animations seules les montrent)
        for _, g in pairs(f) do g:Stop() end
        for _, g in pairs(f) do g:Play() end
        p.flipToken = (p.flipToken or 0) + 1
        local tk = p.flipToken
        C_Timer.After(TR.FLIP, function() if p.flipToken == tk and p.flipping then self:EndFlip(p) end end)
    end
    -- la fin du retournement (ou son arrêt) : la face seule, sa vie
    function wall:EndFlip(p)
        p.flipToken = (p.flipToken or 0) + 1
        p.flipping = nil
        if p.flip then for _, g in pairs(p.flip) do g:Stop() end end
        Sides(p)
        p.fx:Hide(); p.ringF:Hide()
        if p:IsShown() then self:Look(p, self.hot == p) end
        if self:IsVisible() then
            if p.isHero then self:PlayHeroLight() elseif p.breathe and p.state == "face" then Play(p.breathe) end
        end
    end

    -- les fenêtres
    function wall:Overlay(win)
        local o = self.over
        local other = (win == o.sheet) and o.card or o.sheet
        other:Hide()
        if other == o.sheet then Stop(o.sheet.breathe) end
        o:SetFrameLevel((self.panel:GetFrameLevel() or 0) + 40)
        win:SetFrameLevel(o:GetFrameLevel() + 2)
        if o.keys and not (InCombatLockdown and InCombatLockdown()) then
            o:EnableKeyboard(true)
            o:SetPropagateKeyboardInput(true)
        end
        local fresh = not o:IsShown()
        o:Show()
        win:Show()
        self:OrderOverlay()
        if fresh and o.open then o.open:Play() end
        if win.open then win.open:Play() end
    end
    function wall:OpenSheet(id)
        if not id or not self.guild then return end
        if not ns.L.Trophies(self.guild).by[id].holder then return end    -- (plus de détenteur : la mise à jour arrive)
        local s = self.over.sheet
        FillSheet(s, self.guild, id, self.ink or Ink())
        self:Overlay(s)
        Play(s.breathe)
    end
    function wall:OpenCard(key)
        if not key or not self.guild then return end
        local c = self.over.card
        FillCard(c, self.guild, key, self.ink or Ink(), self.seen or { u = {}, h = {} })
        self:Overlay(c)
    end
    function wall:CloseCard()
        local o = self.over
        if not o or not o:IsShown() then return end
        Stop(o.sheet.breathe)
        for _, m in ipairs(o.card.medals) do W.Untip(m) end
        o.sheet:Hide(); o.card:Hide()
        o:Hide()
    end
    function wall:IsCardOpen() return self.over and self.over:IsShown() end

    -- L'ordre de dessin, de bas en haut : le panneau, la carte phare et le mur, la barre, les fenêtres.
    -- Deux cadres frères au même niveau n'ont pas d'ordre sûr dans le jeu : chaque niveau est donné.
    local function Back(b, lv)
        b:SetFrameLevel(lv)
        b.clip:SetFrameLevel(lv + 1)
        b.shineF:SetFrameLevel(lv + 1)
    end
    function wall:Order()
        local base = (self:GetFrameLevel() or 0) + 1
        self.panel:SetFrameLevel(base)
        if self.panel.well then self.panel.well:SetFrameLevel(base) end
        self.panel.lightF:SetFrameLevel(base + 1)
        -- (une carte, de bas en haut : sa face, sa lumière et sa médaille, son dos, l'anneau du retournement, ses mots
        -- et son haut, l'éclat du retournement)
        local h = self.hero
        h:SetFrameLevel(base + 2)
        h.face:SetFrameLevel(base + 2)
        h.clip:SetFrameLevel(base + 3)
        h.auraF:SetFrameLevel(base + 3)
        h.medalF:SetFrameLevel(base + 4)
        Back(h.back, base + 5)
        h.ringF:SetFrameLevel(base + 3)             -- (avec sa lumière, sous la médaille ; ajoutée à elle, l'ordre n'y change rien)
        h.words:SetFrameLevel(base + 7)
        h.back.words:SetFrameLevel(base + 7)
        h.top:SetFrameLevel(base + 7)
        for _, r in ipairs(h.rows) do r:SetFrameLevel(base + 8) end
        h.fx:SetFrameLevel(base + 9)
        self.view:SetFrameLevel(base + 2)
        self.clip:SetFrameLevel(base + 2)
        self.content:SetFrameLevel(base + 3)
        for _, f in ipairs(self.sections) do f:SetFrameLevel(base + 4) end
        for _, p in pairs(self.plates) do
            p:SetFrameLevel(base + 4)
            p.body:SetFrameLevel(base + 4)
            p.face:SetFrameLevel(base + 4)
            Back(p.back, base + 5)
            p.ringF:SetFrameLevel(base + 7)
            p.words:SetFrameLevel(base + 8)
            p.back.words:SetFrameLevel(base + 8)
            p.top:SetFrameLevel(base + 8)
            p.fx:SetFrameLevel(base + 9)
        end
        self.fadeF:SetFrameLevel(base + 10)
        self.bar:SetFrameLevel(base + 10)
        self.bar.thumb:SetFrameLevel(base + 11)
        self.over:SetFrameLevel(base + 40)
        self:OrderOverlay()
    end
    function wall:OrderOverlay()
        local lv = self.over:GetFrameLevel() or 0
        for _, win in ipairs({ self.over.sheet, self.over.card }) do
            win:SetFrameLevel(lv + 2)
            win.close:SetFrameLevel(lv + 4)
        end
        local s = self.over.sheet
        s.clip:SetFrameLevel(lv + 3); s.auraF:SetFrameLevel(lv + 3)
        s.see:SetFrameLevel(lv + 4)
        for _, r in ipairs(s.rows) do r:SetFrameLevel(lv + 4) end
        for _, m in ipairs(self.over.card.medals) do m:SetFrameLevel(lv + 4); m.body:SetFrameLevel(lv + 4) end
    end

    -- l'apparition, puis ce qui vit ensuite (seulement si le jeu sait animer)
    function wall:Play()
        self:Stop()
        -- (la toute première fois, le mur est montré avant d'être rempli : son apparition attend Fill)
        if not self.order then self.wantPlay = true; return end
        self:Order()
        if self.hero:IsShown() then self:PlayHero() end
        local step = 0
        for _, f in ipairs(self.sections) do
            if f:IsShown() then
                Delay(f.come, TR.ENTER + step * TR.STEP)
                if f.come then f.come:Play() end
                step = step + 1
                for _, id in ipairs((self.order and self.order[f.kind]) or {}) do
                    local p = self.plates[id]
                    Delay(p.come, TR.ENTER + step * TR.STEP)
                    if p.come then p.come:Play() end
                    step = step + 1
                end
            end
        end
        self:Live()
    end
    -- ce qui vit sous nos yeux : la lueur des épiques et des légendaires découvertes respire ; un dos respire et un
    -- reflet le traverse (chacun à son heure) ; un secret ne bouge pas
    function wall:Live()
        for _, id in ipairs(ns.L.TROPHIES) do
            local p = self.plates[id]
            if p:IsShown() and not p.flipping then
                if p.breathe then
                    if p.state == "face" then Play(p.breathe) else Stop(p.breathe) end
                end
                if p.state == "back" then self:PlayBack(p) else self:StopBack(p) end
            end
        end
        local h = self.hero
        if h:IsShown() and not h.flipping then
            if h.state == "back" then self:StopHeroLight(); self:PlayBack(h) else self:StopBack(h); self:PlayHeroLight() end
        end
    end
    -- (chaque dos à son heure, d'après la place de son trophée : leurs reflets et leurs sceaux ne bougent jamais ensemble)
    function wall:PlayBack(p)
        local b = p.back
        if b.living then return end
        b.living = true
        local at = GetTime() + TR.Phase(p.id)
        b.breathe:Play(at); b.sweep:Play(at)
    end
    function wall:StopBack(p)
        local b = p.back
        b.living = nil
        Stop(b.breathe); Stop(b.sweep)
    end

    -- la carte phare : son entrée, puis sa lumière (si elle est découverte) ou la vie de son dos
    function wall:PlayHero()
        self:StopHero()
        local h = self.hero
        if h.come then h.come:Play() end
        if h.state == "back" then self:PlayBack(h) else self:PlayHeroLight() end
    end
    -- sa lumière : la lueur qui respire, l'éclat de la médaille, la vague toutes les 7 s
    function wall:PlayHeroLight()
        local h = self.hero
        if h.lit then return end
        h.lit = true
        -- (la vague et l'éclat partent ensemble)
        local at = GetTime()
        h.breathe:Play(at); h.gleam:Play(at); h.wave:Play(at)
    end
    function wall:StopHeroLight()
        local h = self.hero
        h.lit = nil
        Stop(h.breathe); Stop(h.gleam); Stop(h.wave)
    end
    function wall:StopHero()
        local h = self.hero
        Stop(h.come)
        self:StopHeroLight()
        self:StopBack(h)
    end

    function wall:Stop()
        -- (un retournement coupé par l'onglet quitté : fini, la face découverte ; d'abord, car sa fin rallume sa
        -- lumière si le mur est encore visible, puis tout s'éteint)
        for _, c in ipairs(self:Cards()) do if c.flipping then self:EndFlip(c) end end
        self:StopHero()
        -- (un glissé de la barre coupé par la fenêtre fermée : fini)
        self.drag = nil
        self.bar.thumb:SetScript("OnUpdate", nil)
        for _, f in ipairs(self.sections) do Stop(f.come) end
        for _, p in pairs(self.plates) do
            Stop(p.come); Stop(p.breathe)
            self:StopBack(p)
        end
        self.view:SetScript("OnUpdate", nil)
        self.target = nil
    end

    wall:Order()
    return wall
end

-- ---------------------------------------------------------------------------
-- L'anglais de chaque texte des trophées (la clé : le texte français)
-- ---------------------------------------------------------------------------
ns.AddEN({
    ["Trophées"] = "Trophies",
    ["Exploits"] = "Feats",
    ["Records"] = "Records",
    ["au premier qui les réussit"] = "kept by the first to do them",
    ["au meilleur, mis à jour dès qu'ils sont battus"] = "held by the best, updated as soon as they are beaten",
    ["Légendaire"] = "Legendary",
    ["Épique"] = "Epic",
    ["Rare"] = "Rare",
    ["Peu commun"] = "Uncommon",
    ["Le triplé"] = "The treble",
    ["Le doublé"] = "The double",
    ["Le hold-up"] = "The heist",
    ["Le pionnier"] = "The pioneer",
    ["Le centenaire"] = "The centenarian",
    ["Le gros lot"] = "The jackpot",
    ["Le coup de chance"] = "The lucky strike",
    ["Le mécène"] = "The patron",
    ["Le fortuné"] = "The fortunate",
    ["Le fidèle"] = "The faithful",
    ["La grosse mise"] = "The high roller",
    ["Le malchanceux"] = "The unlucky",
    ["Gagner trois tirages d'affilée."] = "Win three draws in a row.",
    ["Gagner deux tirages d'affilée."] = "Win two draws in a row.",
    ["Gagner un tirage avec un seul ticket."] = "Win a draw with a single ticket.",
    ["Gagner le tout premier tirage de la guilde."] = "Win the guild's very first draw.",
    ["Jouer %s tirages."] = "Play %s draws.",
    ["Gagner le plus gros lot jamais tiré dans la guilde."] = "Win the biggest prize ever drawn in the guild.",
    ["Gagner avec la plus petite chance de toute la guilde."] = "Win with the smallest chance in the whole guild.",
    ["Miser plus d'or que tout le monde, tous tirages confondus."] = "Stake more gold than anyone, all draws together.",
    ["Avoir le meilleur bilan : ce qu'on a gagné, moins ce qu'on a misé."] = "Have the best balance: what you won, minus what you staked.",
    ["Jouer plus de tirages que tout le monde."] = "Play more draws than anyone.",
    ["Miser plus d'or que tout le monde en un seul tirage."] = "Stake more gold than anyone in a single draw.",
    ["Prendre le plus de tickets sans jamais gagner."] = "Take the most tickets without ever winning.",
    ["Trophée secret"] = "Secret trophy",
    ["pas encore débloqué"] = "not unlocked yet",
    ["Battu"] = "Beaten",
    ["Nouveau trophée"] = "New trophy",
    ["Clique pour le découvrir"] = "Click to discover it",
    ["%s et %s"] = "%s and %s",
    ["%s au %s"] = "%s to %s",
    ["deux victoires d'affilée"] = "two wins in a row",
    ["trois victoires d'affilée"] = "three wins in a row",
    ["deux victoires d'affilée, le même jour"] = "two wins in a row, the same day",
    ["trois victoires d'affilée, le même jour"] = "three wins in a row, the same day",
    ["1 ticket sur %s"] = "1 ticket of %s",
    ["mise de %s, le %s"] = "stake of %s, on %s",
    ["ticket à %s, le %s"] = "ticket at %s, on %s",
    ["le %s"] = "on %s",
    ["premier gagnant, %s"] = "first winner, %s",
    ["%s tirages joués"] = "%s draws played",
    ["le %s, %s participants"] = "on %s, %s players",
    ["%s ticket sur %s, le %s"] = "%s ticket of %s, on %s",
    ["%s tickets sur %s, le %s"] = "%s tickets of %s, on %s",
    ["misés en %s tirage"] = "staked in %s draw",
    ["misés en %s tirages"] = "staked in %s draws",
    ["%s gagnés, %s misés"] = "%s won, %s staked",
    ["%s sur %s"] = "%s of %s",
    ["tirages joués, aucun manqué"] = "draws played, none missed",
    ["tirages joués, un seul manqué"] = "draws played, only one missed",
    ["tirages joués, %s manqués"] = "draws played, %s missed",
    ["en un tirage, le %s"] = "in one draw, on %s",
    ["%s ticket"] = "%s ticket",
    ["%s tickets"] = "%s tickets",
    ["en %s tirage, aucune victoire"] = "in %s draw, no win",
    ["en %s tirages, aucune victoire"] = "in %s draws, no win",
    ["Aussi réussi par"] = "Also done by",
    ["Les poursuivants"] = "The chasers",
    ["un seul pionnier par guilde"] = "only one pioneer per guild",
    ["personne d'autre ne l'a encore réussi"] = "nobody else has done it yet",
    ["réussi %s fois dans la guilde"] = "done %s times in the guild",
    ["et %s autres, réussi %s fois"] = "and %s more, done %s times",
    ["et %s autre, réussi %s fois"] = "and %s more, done %s times",
    ["Ta place : %s"] = "Your place: %s",
    ["Personne dans la guilde ne l'a encore débloqué."] = "Nobody in the guild has unlocked it yet.",
    ["Exploit : le premier qui le réussit le garde pour toujours."] = "Feat: the first to do it keeps it forever.",
    ["Record : il change de main dès qu'il est battu."] = "Record: it changes hands as soon as it is beaten.",
    ["Pour l'obtenir"] = "How to get it",
    ["Détenu par"] = "Held by",
    ["Réussi en premier par"] = "First done by",
    ["Voir sa carte"] = "See their card",
    ["Le classement"] = "The ranking",
    ["Le tout premier tirage n'a lieu qu'une fois :"] = "The very first draw happens only once:",
    ["un seul pionnier par guilde."] = "only one pioneer per guild.",
    ["Personne d'autre ne l'a encore réussi."] = "Nobody else has done it yet.",
    ["Réussi %s fois dans la guilde."] = "Done %s times in the guild.",
    ["Trophée à découvrir"] = "Trophy to discover",
    ["Retourne sa carte sur le mur pour le découvrir."] = "Turn its card over on the wall to discover it.",
    ["Réussi par %s, en %s"] = "Done by %s, %s",
    ["Détenu par %s"] = "Held by %s",
    ["Réussi en premier par %s"] = "First done by %s",
    ["parti de la guilde"] = "left the guild",
    ["premier tirage le %s"] = "first draw on %s",
    ["Tirages joués"] = "Draws played",
    ["Or misé"] = "Gold staked",
    ["Victoires"] = "Wins",
    ["Bilan"] = "Balance",
    ["Or gagné"] = "Gold won",
    ["Plus gros lot"] = "Biggest prize",
    ["aucun"] = "none",
    ["aucune"] = "none",
    ["Chance moyenne"] = "Average chance",
    ["Dernière victoire"] = "Last win",
    ["Meilleure série"] = "Best streak",
    ["%s victoire"] = "%s win",
    ["%s victoires"] = "%s wins",
    ["Classement"] = "Ranking",
    ["pas classé"] = "not ranked",
    ["Ses trophées"] = "Trophies",
    ["Détient %s."] = "Holds %s.",
    ["Détient %s et %s."] = "Holds %s and %s.",
    ["Détient %s trophées, dont %s et %s."] = "Holds %s trophies, including %s and %s.",
    ["Détient %s trophées, dont %s."] = "Holds %s trophies, including %s.",
    ["Détient %s trophée, encore à découvrir."] = "Holds %s trophy, still to discover.",
    ["Détient %s trophées, encore à découvrir."] = "Holds %s trophies, still to discover.",
    ["A aussi réussi %s, après %s."] = "Also did %s, after %s.",
    ["A réussi %s, après %s."] = "Did %s, after %s.",
    ["A aussi réussi %s et %s."] = "Also did %s and %s.",
    ["A réussi %s et %s."] = "Did %s and %s.",
    ["A aussi réussi %s exploits après leur détenteur."] = "Also did %s feats after their holder.",
    ["A réussi %s exploits après leur détenteur."] = "Did %s feats after their holder.",
    ["Pas encore de tirage joué."] = "No draw played yet.",
    ["Aucun trophée pour l'instant."] = "No trophy yet.",
    ["Aucun tirage pour l'instant : les trophées viendront avec les premiers jackpots."] = "No draw yet: trophies will come with the first jackpots.",
    ["%s trophée débloqué sur %s"] = "%s trophy unlocked of %s",
    ["%s trophées débloqués sur %s"] = "%s trophies unlocked of %s",
    ["%s, %s détenteur"] = "%s, %s holder",
    ["%s, %s détenteurs"] = "%s, %s holders",
    ["%s à découvrir : clic sur une carte cachée pour la découvrir"] = "%s to discover: click a hidden card to discover it",
    ["listes connues pour %s tirages sur %s"] = "lists known for %s draws of %s",
    ["clic sur un trophée pour sa fiche"] = "click a trophy for its sheet",
    ["Ma carte"] = "My card",
})
