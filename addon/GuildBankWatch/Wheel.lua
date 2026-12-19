-- La roue du jackpot (3.2.0, PLAN_Roue.md ; maquette validée le 2026-12-17, maquette/Roue_Jackpot).
-- Chaque participant a une part à son nombre de tickets, dans un ordre et des couleurs tirés du tirage seul
-- (les mêmes chez tous) ; son nom écrit en rayon s'il tient dans sa part ; la flèche à 3 h. Le tirage la fait
-- tourner 8,5 s jusqu'à un point de la part du gagnant tiré de l'identifiant du tirage ; la loupe, à la
-- demande, grossit le bord sous la flèche.
-- Le jeu ne dessine pas de formes rondes : les parts sont des triangles faits d'une image blanche dont les
-- coins sont déplacés (SetVertexOffset, essayé en jeu le 2026-12-17) ; ce qui ne tourne pas (la jante, le
-- moyeu, la flèche, le verre de la loupe) est dans Media/Wheel_<thème>.tga (WheelAtlas.lua).
-- Repère : x vers la droite, y vers le BAS, angles en degrés dans le sens des aiguilles d'une montre, 0 à 3 h
-- (celui de la maquette) ; converti pour le jeu (y vers le haut) au seul endroit où les coins sont posés.
local ADDON, ns = ...
local W, T = ns.W, ns.T
local Wh = {}
ns.Wheel = Wh

local MEDIA = "Interface\\AddOns\\" .. ADDON .. "\\Media\\"
local WHITE = "Interface\\Buttons\\WHITE8X8"
local R, HUB, GAP, LR = 134, 30, 12, 60       -- la roue, le moyeu, l'écart du nom au bord, le verre de la loupe
local LC = R                                  -- le verre est centré sur le bord de la roue, sous la flèche
local S = 200                                 -- la boîte de chaque image déplacée : un carré de 2 S autour du centre
local STEP = 6                                -- un triangle couvre 6° au plus
local SHADE = 0.14                            -- l'ombre du bord des parts, au bord
local K_SPIN, K_MAX, NAME_ROOM = 10, 400, 30
local FONT, SIZE = "Fonts\\ARIALN.TTF", 12
-- (3.3.1) un nom dans la loupe : la pointe de la flèche est 6 points avant le bord de la roue (wheel_media.py,
-- tip = R - 6) ; le nom finit 4 points avant elle (son ombre comprise), LENS_END avant le bord. Sa place jusqu'au
-- bord du verre, à la hauteur d'un nom (7 de part et d'autre du milieu), moins les 5 points du bord : là, il est
-- écrit en entier, sans fondu (un nom qui glisse vers le bord s'efface dans ces 5 points, en LENS_FADE : la police
-- étroite du jeu ne rétrécit presque pas en petite taille, « Joueur257 » fait 43 points en taille 12, 42 en 10) ;
-- sa plus petite taille
local LENS_END, LENS_FADE, LENS_MIN = 6 + 4, 4, 9.5
local LENS_ROOM = math.floor(math.sqrt(LR * LR - 7 * 7) - 5 - LENS_END)
Wh.LENS_END, Wh.LENS_ROOM = LENS_END, LENS_ROOM      -- (pour les essais)
Wh.R, Wh.SPIN, Wh.TURNS = R, 8.5, 5
-- (retour du 2026-12-17 : pendant la rotation, la loupe grossit toujours 10 fois, ce qu'elle montre va à
-- la même vitesse que la roue ; l'arrêt se fait en fondu, 0,6 s : les autres parts s'assombrissent, le
-- gagnant s'éclaire, la loupe grossit sur lui, la roue immobile)
local SETTLE, LIT = 0.6, 0.45
Wh.SETTLE, Wh.DONE = SETTLE, 8.5 + SETTLE
Wh.SIZE = 2 * 146                             -- le cadre de la roue (la jante, la flèche et la loupe dedans)

local sin, cos, rad, floor, abs, sqrt, min, max = math.sin, math.cos, math.rad, math.floor, math.abs, math.sqrt, math.min, math.max
local atan2 = math.atan2 or math.atan
local function Clamp(x) if x < 0 then return 0 elseif x > 1 then return 1 end return x end
local function Smooth(x) x = Clamp(x); return x * x * (3 - 2 * x) end

-- ---------------------------------------------------------------------------
-- Les couleurs (celles de la maquette, make_wheel3.THEMES)
-- ---------------------------------------------------------------------------
local function Hex(h) return { tonumber(h:sub(1, 2), 16) / 255, tonumber(h:sub(3, 4), 16) / 255, tonumber(h:sub(5, 6), 16) / 255 } end
local function Hexes(list) local out = {}; for i, h in ipairs(list) do out[i] = Hex(h) end; return out end
local PAL = {
    simple = { mid = Hexes({ "d4ad62", "3f6c9e", "7fbf98", "a8563f", "a59bdb", "2a736f" }),
        deep = Hexes({ "6e5730", "2c4a6d", "3a6650", "6e3a2c", "4c4682", "1f5754" }),
        dark = Hex("14161a"), light = Hex("f4f6f8"), sep = Hex("0b0d10"), lit = Hex("fff3cf"),
        rimLine = { 222 / 255, 181 / 255, 97 / 255, 0.28 } },
    dore = { mid = Hexes({ "c9a24a", "8f2f28", "d8c79c", "24596b", "d29858", "5a4185" }),
        deep = Hexes({ "5e4a1e", "4d1a16", "6b5f44", "173847", "5c3a1c", "33264f" }),
        dark = Hex("1a1408"), light = Hex("f6eedb"), sep = Hex("0a0a0c"), lit = Hex("fff1b8"),
        rimLine = { 0x2a / 255, 0x1f / 255, 0x08 / 255, 1 } },
}
local function Lin(v) if v <= 0.04045 then return v / 12.92 end return ((v + 0.055) / 1.055) ^ 2.4 end
local function Lum(c) return 0.2126 * Lin(c[1]) + 0.7152 * Lin(c[2]) + 0.0722 * Lin(c[3]) end
local function Contrast(a, b)
    local x, y = Lum(a), Lum(b)
    if x < y then x, y = y, x end
    return (x + 0.05) / (y + 0.05)
end
local function Mix(a, b, t) return { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t } end
local function Dim(c, k) return { c[1] * k, c[2] * k, c[3] * k } end
local BLACK, WHITE_C = { 0, 0, 0 }, { 1, 1, 1 }
-- l'encre d'un nom sur une couleur : la sombre ou la claire, celle qui contraste le plus ; la claire a son ombre
local function Ink(pal, c)
    if Contrast(c, pal.dark) >= Contrast(c, pal.light) then return pal.dark, false end
    return pal.light, true
end
Wh.Contrast, Wh.Ink, Wh.PAL = Contrast, Ink, PAL

-- ---------------------------------------------------------------------------
-- L'ordre des parts, leurs couleurs, l'arrêt (le même chez tous : tiré du tirage seul)
-- ---------------------------------------------------------------------------
-- Les plus gros joueurs (deux fois la part moyenne ou plus, douze au plus ; au moins trois) à angles égaux :
-- le plus gros d'abord, chacun sur la place libre la plus loin de ceux déjà posés. Les autres, du plus gros au
-- plus petit, dans l'intervalle à qui il manque le plus pour garder ces angles ; dans un intervalle, son plus
-- gros près du gros joueur, puis un petit, un gros.
local function Spread(ranked, total)
    local avg = total / #ranked
    local anchors = {}
    for _, p in ipairs(ranked) do
        if p.tickets >= 2 * avg and #anchors < 12 then anchors[#anchors + 1] = p end
    end
    if #anchors < 3 then anchors = { ranked[1], ranked[2], ranked[3] } end
    local k = #anchors
    local big = {}
    for _, p in ipairs(anchors) do big[p.key] = true end
    local seq, placed = {}, {}
    for _, p in ipairs(anchors) do
        local best, far
        for i = 0, k - 1 do
            if not seq[i] then
                local d = k
                if #placed > 0 then
                    d = math.huge
                    for _, j in ipairs(placed) do d = min(d, abs(i - j), k - abs(i - j)) end
                end
                if not best or d > far then best, far = i, d end
            end
        end
        seq[best] = p
        placed[#placed + 1] = best
    end
    local gaps, need = {}, {}
    for i = 0, k - 1 do
        gaps[i] = {}
        need[i] = total / k - (seq[i].tickets + seq[(i + 1) % k].tickets) / 2
    end
    for _, p in ipairs(ranked) do
        if not big[p.key] then
            local j
            for i = 0, k - 1 do if not j or need[i] > need[j] then j = i end end
            local g = gaps[j]
            g[#g + 1] = p
            need[j] = need[j] - p.tickets
        end
    end
    local out = {}
    for i = 0, k - 1 do
        out[#out + 1] = seq[i]
        local g = gaps[i]                     -- (déjà du plus gros au plus petit)
        local lo, hi = 1, #g
        while lo <= hi do
            out[#out + 1] = g[lo]; lo = lo + 1
            if lo <= hi then out[#out + 1] = g[hi]; hi = hi - 1 end
        end
    end
    return out, big
end

-- les tons : les gros joueurs et ceux de 1,5 % ou plus prennent les tons moyens, les autres les profonds ;
-- chaque famille passe à sa couleur suivante à chaque usage, deux voisines jamais pareilles (la dernière
-- vérifiée contre la première)
local function Tones(order, big, total)
    local out, km, kd = {}, 0, 0
    local function same(a, b) return a.fam == b.fam and a.idx == b.idx end
    for i, p in ipairs(order) do
        local c
        if big[p.key] or p.tickets / total >= 0.015 then c = { fam = "mid", idx = km % 6 + 1 }; km = km + 1
        else c = { fam = "deep", idx = kd % 6 + 1 }; kd = kd + 1 end
        if out[i - 1] and same(c, out[i - 1]) then c.idx = c.idx % 6 + 1 end
        out[i] = c
    end
    local n = #out
    if n > 2 and (same(out[n], out[1]) or same(out[n], out[n - 1])) then
        for idx = 1, 6 do
            local c = { fam = out[n].fam, idx = idx }
            if not same(c, out[1]) and not same(c, out[n - 1]) then out[n] = c; break end
        end
    end
    return out
end

-- players : { key, tickets, name } ; nil s'il y a moins de deux joueurs avec un ticket
function Wh.Model(players)
    local ranked, total = {}, 0
    for _, p in ipairs(players or {}) do
        if (p.tickets or 0) > 0 then ranked[#ranked + 1] = p; total = total + p.tickets end
    end
    if #ranked < 2 then return nil end
    table.sort(ranked, function(a, b)
        if a.tickets ~= b.tickets then return a.tickets > b.tickets end
        return a.key < b.key
    end)
    local order, big = Spread(ranked, total)
    local m = { order = order, big = big, n = #order, total = total, a0 = {}, a1 = {}, index = {} }
    local cum = 0
    for i, p in ipairs(order) do
        m.a0[i] = cum / total * 360
        cum = cum + p.tickets
        m.a1[i] = cum / total * 360
        m.index[p.key] = i
    end
    m.tones = Tones(order, big, total)
    return m
end

-- au repos, la flèche au milieu de la part du plus gros joueur
function Wh.Rest(m) return -(m.a0[1] + m.a1[1]) / 2 end

-- la course d'un tirage : le point d'arrêt dans la part du gagnant (au milieu sur une part fine, sinon entre
-- 30 et 70 % de sa largeur, tiré de l'identifiant du tirage), et le chemin depuis le repos, cinq tours et plus
function Wh.Course(m, winKey, id)
    local w = m and m.index[winKey]
    if not w then return nil end
    local a0, a1 = m.a0[w], m.a1[w]
    local f = 0.5
    if rad(a1 - a0) * R >= 14 then
        local seed = 7
        for i = 1, #id do seed = (seed * 31 + id:byte(i)) % 2147483647 end
        f = 0.3 + 0.4 * (seed % 1000) / 999
    end
    local rest = Wh.Rest(m)
    local target = -(a0 + f * (a1 - a0))
    return { win = w, key = winKey, f = f, rest = rest, target = target, d = (target - rest) % 360 + 360 * Wh.TURNS }
end

-- la rotation à t secondes du départ : vite, puis de plus en plus lentement, arrêtée à 8,5 s
function Wh.Rot(c, t)
    if t <= 0 then return c.rest end
    if t >= Wh.SPIN then return c.rest + c.d end
    local u = 1 - t / Wh.SPIN
    return c.rest + c.d * (1 - u * u * u)
end

-- la part sous la flèche pour une rotation : son rang, où la flèche est dans elle (0 à 1), le tour
local function Find(m, a)
    local lo, hi = 1, m.n
    while lo < hi do
        local mid = floor((lo + hi + 1) / 2)
        if m.a0[mid] <= a then lo = mid else hi = mid - 1 end
    end
    return lo
end
function Wh.Under(m, rot)
    local th = -rot
    local turn = floor(th / 360)
    local a = th - 360 * turn
    local s = Find(m, a)
    local span = m.a1[s] - m.a0[s]
    return s, (span > 0) and (a - m.a0[s]) / span or 0.5, turn
end

-- la liste qui défile suit la roue : une place de nom par part que la flèche passe, le nom au milieu du cadre
-- quand la flèche est au milieu de sa part (au point d'arrêt pour le gagnant). Rend une place qui diminue
-- quand la roue tourne.
function Wh.Track(m, c, rot)
    local s, f, turn = Wh.Under(m, rot)
    local g = f
    if s == c.win then
        local fs = c.f
        g = (f < fs) and 0.5 * f / fs or 0.5 + 0.5 * (f - fs) / (1 - fs)
    end
    return turn * m.n + (s - 1) + g
end

-- le grossissement de la loupe : 10 fois pendant la rotation ; la roue arrêtée, juste assez pour que la part
-- du gagnant fasse 30 pixels de haut (400 fois au plus), atteint en 0,6 s
function Wh.Final(m, w) return max(K_SPIN, min(K_MAX, NAME_ROOM / (rad(m.a1[w] - m.a0[w]) * LC))) end
function Wh.Zoom(m, c, t)
    if not c or t <= Wh.SPIN then return K_SPIN end
    local kf = Wh.Final(m, c.win)
    if t >= Wh.DONE then return kf end
    return K_SPIN * (kf / K_SPIN) ^ Smooth((t - Wh.SPIN) / SETTLE)
end

-- ---------------------------------------------------------------------------
-- Le dessin
-- ---------------------------------------------------------------------------
-- une image dont les quatre coins sont posés sur quatre points (depuis le centre de la roue, y vers le bas) :
-- 1 haut gauche, 2 bas gauche, 3 haut droite, 4 bas droite (sa boîte, un carré de 2 S, centrée sur la roue)
local function Quad(t, x1, y1, x2, y2, x3, y3, x4, y4)
    t:SetVertexOffset(1, x1 + S, -y1 - S)
    t:SetVertexOffset(2, x2 + S, -y2 + S)
    t:SetVertexOffset(3, x3 - S, -y3 - S)
    t:SetVertexOffset(4, x4 - S, -y4 + S)
end
local function Tri(t, x1, y1, x2, y2, x3, y3) Quad(t, x1, y1, x2, y2, x3, y3, x3, y3) end

-- (la couleur reposée seulement si elle change : pendant la rotation, chaque image reprend les mêmes images)
local function Color(t, c, a)
    a = a or 1
    local r, g, b = c[1], c[2], c[3]
    if t.cr == r and t.cg == g and t.cb == b and t.ca == a then return end
    t.cr, t.cg, t.cb, t.ca = r, g, b, a
    t:SetVertexColor(r, g, b, a)
end

-- un trait de (x0, y0) à (x1, y1) : la pièce de son profil posée en travers, sur sa largeur plus deux pixels
local LINE_T = { line10 = 3, line14 = 3.4, line32 = 5.2 }
local function Line(t, x0, y0, x1, y1, ext)
    local dx, dy = x1 - x0, y1 - y0
    local l = sqrt(dx * dx + dy * dy)
    if l < 1e-6 then t:Hide(); return end
    local ux, uy = dx / l, dy / l
    if ext then x0, y0, x1, y1 = x0 - ux * ext, y0 - uy * ext, x1 + ux * ext, y1 + uy * ext end
    local h = t.thick / 2
    local nx, ny = -uy * h, ux * h
    Quad(t, x0 + nx, y0 + ny, x0 - nx, y0 - ny, x1 + nx, y1 + ny, x1 - nx, y1 - ny)
    t:Show()
end

-- les réserves d'images d'un cadre : prises dans l'ordre, les autres cachées à la fin du dessin
local function Pool(frame, make)
    local p = { frame = frame, make = make, used = 0 }
    function p:Take()
        self.used = self.used + 1
        local t = self[self.used]
        if not t then t = self.make(self.frame); self[self.used] = t end
        return t
    end
    function p:Begin() self.used = 0 end
    function p:End() for i = self.used + 1, #self do self[i]:Hide() end end
    return p
end

-- (vu en jeu : les parts tremblaient et se chevauchaient pendant la rotation. Le jeu cale chaque coin
-- d'une image sur le pixel le plus proche, chacun de son côté ; ce qui tourne ne l'est plus, ni ses noms)
local function NoSnap(r)
    if r.SetSnapToPixelGrid then r:SetSnapToPixelGrid(false) end
    if r.SetTexelSnappingBias then r:SetTexelSnappingBias(0) end
end

local function Region(frame, layer, sub)
    local t = frame:CreateTexture(nil, layer or "ARTWORK", nil, sub or 0)
    NoSnap(t)
    t:SetSize(2 * S, 2 * S)
    t:SetPoint("CENTER", frame, "CENTER", 0, 0)
    return t
end

local function Fill(layer, sub)
    return function(frame)
        local t = Region(frame, layer, sub)
        t:SetTexture(WHITE)
        return t
    end
end

-- un nom écrit (police étroite de la maquette)
local function Name(frame)
    local fs = frame:CreateFontString(nil, "OVERLAY")
    NoSnap(fs)
    fs:SetFont(FONT, SIZE, "")
    fs:SetJustifyH("CENTER")
    fs:SetJustifyV("MIDDLE")
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    return fs
end
-- l'encre d'un nom et son ombre (shadow : true pour l'ombre de l'encre claire, ou sa transparence)
local function Ink2(fs, ink, shadow)
    local sa = (shadow == true and 0.55) or (type(shadow) == "number" and shadow) or 0
    local r, g, b = ink[1], ink[2], ink[3]
    if fs.ir ~= r or fs.ig ~= g or fs.ib ~= b then
        fs.ir, fs.ig, fs.ib = r, g, b
        fs:SetTextColor(r, g, b, 1)
    end
    if fs.sa ~= sa then
        fs.sa = sa
        if sa > 0 then fs:SetShadowColor(0, 0, 0, sa); fs:SetShadowOffset(1, -1)
        else fs:SetShadowColor(0, 0, 0, 0); fs:SetShadowOffset(0, 0) end
    end
end

-- ce qui fait marcher la roue : ses images et la fonction qui déplace les coins (nil sinon : le jeu ne lit un
-- fichier ajouté par une mise à jour qu'après un redémarrage, et GetTextureFileID rend nil pour un fichier
-- qu'il ne trouve pas, comme pour le podium)
local function Usable(parent, set)
    local probe = parent:CreateTexture(nil, "BACKGROUND")
    probe:SetTexture(MEDIA .. set.file)
    local found = (not probe.GetTextureFileID or probe:GetTextureFileID() ~= nil) and probe.SetVertexOffset ~= nil
    probe:Hide()
    return found
end

-- l'icône blanche d'un bouton de la roue (list, pie, glass, replay), à teinter ; nil sans l'atlas
function Wh.Icon(parent, name)
    local atlas = ns.WheelAtlas
    local set = atlas and (T.dore and atlas.dore or atlas.simple)
    local c = set and name and set["icon_" .. name]
    if not c then return nil end
    local t = parent:CreateTexture(nil, "OVERLAY")
    t:SetTexture(MEDIA .. set.file)
    t:SetTexCoord(c[1] / atlas.w, (c[1] + c[3]) / atlas.w, c[2] / atlas.h, (c[2] + c[4]) / atlas.h)
    t:SetSize(c[3], c[4])
    return t
end

-- parent : le cadre où elle est posée ; opts.tip(part, y) montre l'infobulle d'une part (y : la hauteur de la
-- souris depuis le haut du cadre parent), opts.untip() la cache ; opts.width(nom) : la largeur d'un nom
function Wh.New(parent, opts)
    local atlas = ns.WheelAtlas
    local set = atlas and (T.dore and atlas.dore or atlas.simple)
    if not set or not Usable(parent, set) then return nil end
    local pal = T.dore and PAL.dore or PAL.simple
    local v = CreateFrame("Frame", nil, parent)
    v:SetSize(Wh.SIZE, Wh.SIZE)
    v.pal, v.set, v.opts = pal, set, opts or {}

    -- une pièce de l'atlas, à sa taille, son centre à (x, y) du centre de la roue (y vers le bas)
    local function Piece(frame, name, layer, sub, x, y)
        local c = set[name]
        local t = frame:CreateTexture(nil, layer or "ARTWORK", nil, sub or 0)
        t:SetTexture(MEDIA .. set.file)
        t:SetTexCoord(c[1] / atlas.w, (c[1] + c[3]) / atlas.w, c[2] / atlas.h, (c[2] + c[4]) / atlas.h)
        t:SetSize(c[3], c[4])
        t:SetPoint("CENTER", frame, "CENTER", x or 0, -(y or 0))
        return t
    end
    -- un trait : le profil, sa colonne du milieu seule (rien du bord de la pièce n'est lu)
    local function LineMaker(name, layer, sub)
        return function(frame)
            local c = set[name]
            local t = Region(frame, layer, sub)
            t:SetTexture(MEDIA .. set.file)
            t:SetTexCoord((c[1] + 1.5) / atlas.w, (c[1] + 2.5) / atlas.w, c[2] / atlas.h, (c[2] + c[4]) / atlas.h)
            t.thick = LINE_T[name]
            return t
        end
    end

    -- les étages : les parts, les noms, la part marquée, la jante, la loupe, son verre, la flèche
    v.base = CreateFrame("Frame", nil, v)
    v.words = CreateFrame("Frame", nil, v)
    v.marked = CreateFrame("Frame", nil, v)
    v.rim = CreateFrame("Frame", nil, v)
    v.lens = CreateFrame("Frame", nil, v)
    v.glass = CreateFrame("Frame", nil, v)
    v.pin = CreateFrame("Frame", nil, v)
    v.layers = { v.base, v.words, v.marked, v.rim, v.lens, v.glass, v.pin }
    for _, f in ipairs(v.layers) do f:SetAllPoints() end
    v.tris = Pool(v.base, Fill("ARTWORK", 0))
    v.seps = Pool(v.base, LineMaker("line10", "ARTWORK", 1))
    v.face = Piece(v.base, "face", "OVERLAY", 0)
    v.labels = Pool(v.words, Name)
    v.mtris = Pool(v.marked, Fill("ARTWORK", 0))
    v.mdark = Pool(v.marked, LineMaker("line32", "ARTWORK", 1))
    v.mline = Pool(v.marked, LineMaker("line14", "ARTWORK", 2))
    v.mname = Name(v.marked)
    v.mname:Hide()
    v.top = Piece(v.rim, "top", "ARTWORK", 0)
    v.under = Piece(v.lens, "under", "BACKGROUND", 0, LC, 0)
    v.ltris = Pool(v.lens, Fill("BORDER", 0))
    v.lseps = Pool(v.lens, LineMaker("line10", "ARTWORK", 0))
    v.ldark = Pool(v.lens, LineMaker("line32", "ARTWORK", 1))
    v.lline = Pool(v.lens, LineMaker("line14", "ARTWORK", 2))
    v.lnames = Pool(v.lens, function(frame) local fs = Name(frame); fs:SetJustifyH("RIGHT"); return fs end)
    v.over = Piece(v.glass, "over", "ARTWORK", 0, LC, 0)
    local pb = atlas.pointer
    local pc = set.pointer
    v.pointer = Piece(v.pin, "pointer", "ARTWORK", 0, pb[1] + pc[3] / 2, pb[2] + pc[4] / 2)
    v.lens:Hide()
    v.glass:Hide()
    v.meter = Name(v.words)
    v.meter:Hide()

    -- deux cadres frères au même niveau n'ont pas d'ordre sûr dans le jeu : chaque niveau est donné
    function v:Order()
        local base = (self:GetFrameLevel() or 0) + 1
        for i, f in ipairs(self.layers) do f:SetFrameLevel(base + i - 1) end
    end

    -- la largeur d'un nom à la police des parts
    function v:Width(s)
        if self.opts.width then return self.opts.width(s) end
        self.meter:SetText(s)
        local w = (self.meter.GetUnboundedStringWidth and self.meter:GetUnboundedStringWidth()) or self.meter:GetStringWidth() or 0
        self.meter:SetText("")
        return w
    end
    -- (3.3.1) le nom d'une part dans la loupe : sa taille, son texte et sa largeur. Il tient entre la pointe et le
    -- bord du verre, sans fondu (LENS_ROOM) : à sa taille s'il y tient, sinon un demi-point plus petit à chaque
    -- essai jusqu'à 9,5, sinon raccourci, coupé entre deux lettres (un pseudo peut avoir des accents). Chaque
    -- largeur mesurée à sa taille (les tailles proches ne sont pas proportionnelles à l'écran)
    function v:LensWidth(s, size)
        if self.opts.width then return self.opts.width(s) * size / SIZE end
        if size == SIZE then return self:Width(s) end
        self.meter:SetFont(FONT, size, "")
        local w = self:Width(s)
        self.meter:SetFont(FONT, SIZE, "")
        return w
    end
    function v:LensName(p)
        local c = p.lens
        if c then return c end
        local text = p.name or p.key or "?"
        local size, w = SIZE, p.w or self:Width(text)
        while w > LENS_ROOM and size > LENS_MIN do
            size = size - 0.5
            w = self:LensWidth(text, size)
        end
        if w > LENS_ROOM then
            local chars = {}
            for ch in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do chars[#chars + 1] = ch end
            for n = #chars - 1, 1, -1 do
                local cut = table.concat(chars, "", 1, n):gsub("%s+$", "") .. "…"
                local cw = self:LensWidth(cut, size)
                if cw <= LENS_ROOM or n == 1 then text, w = cut, cw; break end
            end
        end
        c = { text = text, size = size, w = w }
        p.lens = c
        return c
    end

    -- les parts d'un tirage ou du jackpot en cours (le modèle de Wh.Model) : leurs triangles, leurs traits
    -- et les noms qui tiennent
    function v:SetModel(m)
        self.m = m
        self.mark, self.markKey = nil, nil
        -- (les parts ont pu changer d'ordre : l'infobulle est retirée, le survol relu à l'image suivante)
        if self.hover then self.hover = nil; if self.opts.untip then self.opts.untip() end end
        if not m then
            self.tris:Begin(); self.tris:End(); self.seps:Begin(); self.seps:End()
            self.labels:Begin(); self.labels:End(); self:Unmark(); self:LensClear()
            return
        end
        self.cols = {}
        self.seams, self.bright, self.lcols, self.lseams, self.lblend, self.fc = {}, {}, {}, {}, {}, {}
        for i, tn in ipairs(m.tones) do self.cols[i] = self.pal[tn.fam][tn.idx] end
        -- les noms : écrits seulement s'ils tiennent entiers dans leur part (leur largeur mesurée une fois)
        self.fit = {}
        local r_end = R - GAP
        for i, p in ipairs(m.order) do
            local w = self:Width(p.name or p.key)
            local r0 = r_end - w
            local span = m.a1[i] - m.a0[i]
            p.w = w
            if r0 >= HUB + 7 and 2 * r0 * sin(rad(min(span, 179) / 2)) >= SIZE + 1 then self.fit[i] = true end
        end
    end

    -- la couleur d'une part (assombrie quand le gagnant est éclairé ; les couleurs assombries gardées)
    v.dark = {}
    function v:Dark(c)
        local d = self.dark[c]
        if not d then d = Dim(c, 0.45); self.dark[c] = d end
        return d
    end
    -- (pendant l'arrêt en fondu, l'assombrissement change à chaque image : écrit dans une table de travail
    -- gardée, slot, au lieu d'une table neuve)
    function v:Shade(c, slot)
        local k = self.dim or 1
        if k >= 0.999 then return c end
        if k == LIT then return self:Dark(c) end
        slot = slot or {}
        slot[1], slot[2], slot[3] = c[1] * k, c[2] * k, c[3] * k
        return slot
    end
    v.fc, v.sepSlot, v.inkSlots = {}, {}, {}
    function v:Col(i)
        local slot = self.fc[i]
        if not slot then slot = {}; self.fc[i] = slot end
        return self:Shade(self.cols[i], slot)
    end
    function v:InkShade(ink)
        local slot = self.inkSlots[ink]
        if not slot then slot = {}; self.inkSlots[ink] = slot end
        return self:Shade(ink, slot)
    end
    -- la couleur d'un bord sans trait : entre celles des deux parts (gardée tant que rien ne s'assombrit)
    v.seams = {}
    function v:Seam(p, i)
        local key = p * 4096 + i
        local c = self.seams[key]
        if not c then c = {}; self.seams[key] = c end
        local d = self.dim or 1
        if c.dim ~= d then
            local a, b = self:Col(p), self:Col(i)
            c[1], c[2], c[3], c.dim = (a[1] + b[1]) / 2, (a[2] + b[2]) / 2, (a[3] + b[3]) / 2, d
        end
        return c
    end

    -- un nom en rayon dans sa part, à l'angle a de son milieu (lu à l'endroit : il bascule à 12 h et 6 h)
    local function Ray(fs, p, a, ink, light)
        if fs.p ~= p then
            fs.p = p
            fs:SetText(p.name or p.key)
            fs:SetSize(p.w + 4, SIZE + 6)
        end
        local rm = R - GAP - p.w / 2
        fs:ClearAllPoints()
        fs:SetPoint("CENTER", v, "CENTER", rm * cos(rad(a)), -rm * sin(rad(a)))
        if fs.SetRotation then fs:SetRotation(-rad((cos(rad(a)) >= 0) and a or (a + 180))) end
        Ink2(fs, ink, light)
        fs:Show()
    end

    -- la roue tournée de rot degrés
    function v:Pose(rot)
        local m = self.m
        if not m then return end
        self.rot = rot
        self.tris:Begin()
        for i = 1, m.n do
            local a0, a1 = m.a0[i] + rot, m.a1[i] + rot
            local steps = max(1, math.ceil((a1 - a0) / STEP - 1e-9))
            local c = self:Col(i)
            for s = 0, steps - 1 do
                local b0, b1 = a0 + (a1 - a0) * s / steps, a0 + (a1 - a0) * (s + 1) / steps
                local r = R / cos(rad((b1 - b0) / 2))      -- (le milieu du bord droit sur le cercle, les coins sous la jante)
                local t = self.tris:Take()
                Tri(t, 0, 0, r * cos(rad(b0)), r * sin(rad(b0)), r * cos(rad(b1)), r * sin(rad(b1)))
                Color(t, c)
                t:Show()
            end
        end
        self.tris:End()
        -- chaque bord entre deux parts : un trait sombre entre deux parts assez larges (une part plus fine qu'un
        -- trait reste un filet de couleur), ailleurs un trait doux de la couleur entre les deux. Le jeu dessine le
        -- bord d'une forme pixel par pixel, en escalier : en tournant, l'escalier bougeait et les parts fines
        -- clignotaient (vu en jeu) ; le trait doux, lu entre les pixels, le couvre et glisse avec la roue.
        self.seps:Begin()
        for i = 1, m.n do
            local p = (i == 1) and m.n or i - 1
            local a = rad(m.a0[i] + rot)
            local t = self.seps:Take()
            Line(t, (HUB - 3) * cos(a), (HUB - 3) * sin(a), (R + 1) * cos(a), (R + 1) * sin(a))
            if rad(m.a1[i] - m.a0[i]) * R >= 2.5 and rad(m.a1[p] - m.a0[p]) * R >= 2.5 then
                Color(t, self:Shade(self.pal.sep, self.sepSlot))
            else
                Color(t, self:Seam(p, i))
            end
        end
        self.seps:End()
        self.labels:Begin()
        for i = 1, m.n do
            if self.fit[i] and not self:UnderLens(m.order[i], (m.a0[i] + m.a1[i]) / 2 + rot) then
                local ink, light = Ink(self.pal, self.cols[i])
                ink = self:InkShade(ink)
                Ray(self.labels:Take(), m.order[i], (m.a0[i] + m.a1[i]) / 2 + rot, ink, light)
            end
        end
        self.labels:End()
        if self.mark then self:Mark(self.mark.i, self.mark.kind) end
        if self.lensOpen then self:Lens() end
    end

    -- un nom tout entier sous le verre de la loupe ouverte : pas écrit (le verre le couvre)
    function v:UnderLens(p, a)
        if not self.lensOpen then return false end
        local c, s = cos(rad(a)), sin(rad(a))
        local far = (LR + 4) * (LR + 4)
        local r = R - GAP
        if (r * c - LC) ^ 2 + (r * s) ^ 2 > far then return false end
        r = R - GAP - (p.w or 0)
        return (r * c - LC) ^ 2 + (r * s) ^ 2 <= far
    end

    -- une part marquée, redessinée éclaircie et cernée : survolée (kind « hover ») ou gagnante (« lit »)
    -- (la même part au même endroit : seule sa transparence change, pendant l'arrêt en fondu)
    local DARK_PASS, LINE_PASS, PTS = { 0.8, 1.6 }, { 1, 0.7 }, {}
    v.bright = {}
    function v:Bright(i, kind)
        local key = i * 2 + ((kind == "lit") and 1 or 0)
        local c = self.bright[key]
        if not c then c = Mix(self.cols[i], WHITE_C, (kind == "lit") and 0.12 or 0.18); self.bright[key] = c end
        return c
    end
    function v:Mark(i, kind)
        local m = self.m
        local rot = self.rot or 0
        local alpha = (kind == "lit") and (self.lift or 1) or 1
        local mk = self.mark
        if not mk then mk = {}; self.mark = mk end
        mk.i, mk.kind = i, kind
        if self.markKey == i and self.markKind == kind and self.markRot == rot then
            self.marked:SetAlpha(alpha)
            return
        end
        self.markKey, self.markKind, self.markRot = i, kind, rot
        local a0, a1 = m.a0[i] + rot, m.a1[i] + rot
        local c = self:Bright(i, kind)
        local edge = (kind == "lit") and self.pal.lit or WHITE_C
        local r = R - 1.2
        self.mtris:Begin()
        local steps = max(1, math.ceil((a1 - a0) / STEP - 1e-9))
        for s = 0, steps - 1 do
            local b0, b1 = a0 + (a1 - a0) * s / steps, a0 + (a1 - a0) * (s + 1) / steps
            local rr = r / cos(rad((b1 - b0) / 2))
            local t = self.mtris:Take()
            Tri(t, 0, 0, rr * cos(rad(b0)), rr * sin(rad(b0)), rr * cos(rad(b1)), rr * sin(rad(b1)))
            Color(t, c)
            t:Show()
        end
        self.mtris:End()
        -- son contour : du centre au bord, l'arc, et retour (le noir large dessous, la couleur fine dessus)
        local pts, n = PTS, 2
        pts[1], pts[2] = 0, 0
        local arc = max(1, math.ceil((a1 - a0) / 3))
        for s = 0, arc do
            local b = rad(a0 + (a1 - a0) * s / arc)
            pts[n + 1], pts[n + 2] = r * cos(b), r * sin(b)
            n = n + 2
        end
        pts[n + 1], pts[n + 2] = 0, 0
        n = n + 2
        for pass = 1, 2 do
            local pool, col, spec = (pass == 1) and self.mdark or self.mline, (pass == 1) and BLACK or edge, (pass == 1) and DARK_PASS or LINE_PASS
            pool:Begin()
            for j = 1, n - 2, 2 do
                local t = pool:Take()
                Line(t, pts[j], pts[j + 1], pts[j + 2], pts[j + 3], spec[2])
                Color(t, col, spec[1])
            end
            pool:End()
        end
        if self.fit[i] then
            local ink, light = Ink(self.pal, c)
            Ray(self.mname, m.order[i], (a0 + a1) / 2, ink, light)
        else
            self.mname:Hide()
        end
        self.marked:SetAlpha((kind == "lit") and (self.lift or 1) or 1)
        self.marked:Show()
    end
    function v:Unmark()
        self.mark, self.markKey = nil, nil
        self.mtris:Begin(); self.mtris:End(); self.mdark:Begin(); self.mdark:End(); self.mline:Begin(); self.mline:End()
        self.mname:Hide()
    end

    -- ---------------------------------------------------------------- la loupe
    -- Le verre (rayon 60) centré sur le bord de la roue sous la flèche ; dedans, la roue agrandie k fois autour
    -- de ce point : les parts proches (découpées par le verre et par le bord de la roue agrandi), leurs traits,
    -- le filet de la jante, les noms qui tiennent à gauche de la pointe. À l'arrêt, le gagnant seul éclairé.
    -- Tout est calculé dans le repère de la roue ; rien ne sort du verre que son anneau ne couvre.
    local CIRCLE = 40
    -- (les polygones de travail, réutilisés d'une image à l'autre : rien de neuf à chaque image)
    local function Poly() return { x = {}, y = {}, e = {}, n = 0 } end
    local function Copy(src, dst)
        for i = 1, src.n do dst.x[i], dst.y[i], dst.e[i] = src.x[i], src.y[i], src.e[i] end
        dst.n = src.n
    end
    -- src coupé par le demi-plan nx x + ny y + c >= 0, dans dst ; les côtés nés de la coupe portent lab
    local function Clip(src, dst, nx, ny, c, lab)
        local n, k = src.n, 0
        local sx, sy, se, ox, oy, oe = src.x, src.y, src.e, dst.x, dst.y, dst.e
        for i = 1, n do
            local j = (i % n) + 1
            local x0, y0, x1, y1 = sx[i], sy[i], sx[j], sy[j]
            local d0, d1 = nx * x0 + ny * y0 + c, nx * x1 + ny * y1 + c
            if d0 >= 0 then
                k = k + 1
                ox[k], oy[k], oe[k] = x0, y0, se[i]
                if d1 < 0 then
                    local f = d0 / (d0 - d1)
                    k = k + 1
                    ox[k], oy[k], oe[k] = x0 + (x1 - x0) * f, y0 + (y1 - y0) * f, lab
                end
            elseif d1 >= 0 then
                local f = d0 / (d0 - d1)
                k = k + 1
                ox[k], oy[k], oe[k] = x0 + (x1 - x0) * f, y0 + (y1 - y0) * f, se[i]
            end
        end
        dst.n = k
    end
    -- le verre découpé par le cercle de rayon rho autour du sommet (ax, 0), en cordes au-dedans du cercle :
    -- dans out (tmp sert de brouillon)
    local function Base(out, tmp, ax, rho, half)
        for i = 1, CIRCLE do
            local a = 2 * math.pi * (i - 1) / CIRCLE
            out.x[i], out.y[i], out.e[i] = LC + (LR + 1) * cos(a), (LR + 1) * sin(a), 1
        end
        out.n = CIRCLE
        local cur, other = out, tmp
        local H, N = half + 1, 8
        local qx, qy
        for i = 0, N do
            local a = rad(-H + 2 * H * i / N)
            local x, y = ax + rho * cos(a), rho * sin(a)
            if qx then
                local nx, ny = -(y - qy), (x - qx)
                local c = -(nx * qx + ny * qy)
                if nx * ax + c < 0 then nx, ny, c = -nx, -ny, -c end
                Clip(cur, other, nx, ny, c, 2)
                cur, other = other, cur
            end
            qx, qy = x, y
        end
        if cur ~= out then Copy(cur, out) end
    end
    -- une part dans le verre : le polygone de base coupé par ses deux bords quand ils passent dans le verre ;
    -- rend celui de w1 ou w2 qui la porte
    local function Wedge(base, w1, w2, ax, b0, b1, half)
        local cur = base
        if b0 > -half - 0.5 then
            local dx, dy = cos(rad(b0)), sin(rad(b0))
            Clip(cur, w1, -dy, dx, dy * ax, 3)
            cur = w1
        end
        if b1 < half + 0.5 then
            local dx, dy = cos(rad(b1)), sin(rad(b1))
            local dst = (cur == w1) and w2 or w1
            Clip(cur, dst, dy, -dx, -(dy * ax), 3)
            cur = dst
        end
        return cur
    end
    local function Fan(pool, P, c, a)
        local x, y = P.x, P.y
        for j = 2, P.n - 1 do
            local t = pool:Take()
            Tri(t, x[1], y[1], x[j], y[j], x[j + 1], y[j + 1])
            Color(t, c, a)
            t:Show()
        end
    end
    v.lb, v.lq, v.lt, v.w1, v.w2 = Poly(), Poly(), Poly(), Poly(), Poly()
    v.lcols, v.lseams = {}, {}
    local LENS_SHADE = 1 - 0.135                             -- (l'ombre du bord des parts, là où est le verre)
    function v:LensCol(i)
        local c = self.lcols[i]
        if not c then c = {}; self.lcols[i] = c end
        local d = self.dim or 1
        if c.dim ~= d then
            local s = self:Col(i)
            c[1], c[2], c[3], c.dim = s[1] * LENS_SHADE, s[2] * LENS_SHADE, s[3] * LENS_SHADE, d
        end
        return c
    end
    function v:LensSeam(p, i)
        local key = p * 4096 + i
        local c = self.lseams[key]
        if not c then c = {}; self.lseams[key] = c end
        local d = self.dim or 1
        if c.dim ~= d then
            local s = self:Seam(p, i)
            c[1], c[2], c[3], c.dim = s[1] * LENS_SHADE, s[2] * LENS_SHADE, s[3] * LENS_SHADE, d
        end
        return c
    end
    -- (5, relecture) un bord dans le verre passe du trait doux au trait sombre en fondu quand le grossissement
    -- élargit les deux parts (entre 2 et 3 pixels de large), au lieu de basculer d'un coup
    v.lblend = {}
    function v:LensEdge(p, i, f)
        if f >= 1 then return self:Shade(self.pal.sep, self.sepSlot) end
        local soft = self:LensSeam(p, i)
        if f <= 0 then return soft end
        local dark = self:Shade(self.pal.sep, self.sepSlot)
        local key = p * 4096 + i
        local c = self.lblend[key]
        if not c then c = {}; self.lblend[key] = c end
        c[1], c[2], c[3] = soft[1] + (dark[1] - soft[1]) * f, soft[2] + (dark[2] - soft[2]) * f, soft[3] + (dark[3] - soft[3]) * f
        return c
    end
    v.near = {}

    function v:LensClear()
        for _, p in ipairs({ self.ltris, self.lseps, self.ldark, self.lline, self.lnames }) do p:Begin(); p:End() end
    end
    function v:SetLens(open)
        self.lensOpen = open and true or false
        if open then self.lens:Show(); self.glass:Show() else self.lens:Hide(); self.glass:Hide() end
        if self.m and self.rot then self:Pose(self.rot) end          -- (les noms sous le verre, et lui)
    end

    -- dans le verre, la roue grossie k fois autour du bord sous la flèche. L'arrêt (litIndex, son avancée lift de
    -- 0 à 1) : le gagnant éclairé et cerné en fondu, les noms des autres effacés. Un nom suit sa part ; il
    -- s'efface près du bord du verre et quand sa bande devient trop fine, au lieu de disparaître d'un coup ;
    -- la roue arrêtée (centre à 1), il vient sur la ligne de la pointe si sa part la couvre.
    function v:Lens()
        local m = self.m
        if not m then self:LensClear(); return end
        local k, lit, rot = self.k or K_SPIN, self.litIndex, self.rot or 0
        local lift, centre = self.lift or 0, self.centre or 1
        local ax = LC - k * LC                               -- (le centre de la roue, grossi)
        local half = math.deg(atan2(LR / k, LC - LR / k)) + 1.5
        self.ltris:Begin(); self.lseps:Begin(); self.ldark:Begin(); self.lline:Begin(); self.lnames:Begin()
        if self.lbK ~= k then                                -- (le même tant que le grossissement ne change pas)
            self.lbK = k
            Base(self.lb, self.lt, ax, k * R, half)
            Base(self.lq, self.lt, ax, k * R - 1.2, half)
        end
        -- les parts proches de la pointe, rangées par leur angle (des enregistrements gardés)
        local near, nn = self.near, 0
        for i = 1, m.n do
            local a0, a1 = m.a0[i] + rot, m.a1[i] + rot
            local mid = (a0 + a1) / 2
            local off = (((mid + 180) % 360) - 180) - mid
            local b0, b1 = a0 + off, a1 + off
            -- (une part de plus de 180° peut passer des deux côtés de la pointe : chacun de ses morceaux)
            for shift = -360, 360, 360 do
                local c0, c1 = b0 + shift, b1 + shift
                if c1 >= -half and c0 <= half and (shift == 0 or b1 - b0 > 180) then
                    nn = nn + 1
                    local r = near[nn] or {}
                    near[nn] = r
                    r.i, r.b0, r.b1 = i, c0, c1
                    local j = nn                              -- (tri par insertion : peu de parts)
                    while j > 1 and near[j - 1].b0 > r.b0 do near[j] = near[j - 1]; j = j - 1 end
                    near[j] = r
                end
            end
        end
        self.nearN = nn
        for j = 1, nn do
            local s = near[j]
            local P = Wedge(self.lb, self.w1, self.w2, ax, s.b0, s.b1, half)
            if P.n >= 3 then Fan(self.ltris, P, self:LensCol(s.i)) end
        end
        -- chaque bord dans le verre : un trait sombre entre deux parts assez larges, sinon un trait doux de la
        -- couleur entre les deux (les bords, presque à plat dans le verre, avançaient d'un pixel d'un coup quand la
        -- roue ralentissait : le trait doux glisse entre les pixels)
        local D = k * LC
        for j = 2, nn do
            local s, p = near[j], near[j - 1]
            local b = rad(s.b0)
            local q = D * D * cos(b) * cos(b) - D * D + LR * LR
            if q > 0 then
                local s1, s2 = D * cos(b) - sqrt(q), min(D * cos(b) + sqrt(q), k * R)
                if s2 > s1 then
                    local t = self.lseps:Take()
                    Line(t, ax + s1 * cos(b), s1 * sin(b), ax + s2 * cos(b), s2 * sin(b))
                    local narrow = min(rad(s.b1 - s.b0), rad(p.b1 - p.b0)) * LC * k
                    Color(t, self:LensEdge(p.i, s.i, Clamp(narrow - 2)))
                end
            end
        end
        -- le filet du bord de la jante, à un demi-pixel des parts
        local rho = k * R + 0.5
        local cmax = (rho * rho + D * D - LR * LR) / (2 * rho * D)
        if cmax < 1 then
            local fm = math.acos(max(-1, cmax))
            local N = 6
            local lx, ly
            local rl = self.pal.rimLine
            for i = 0, N do
                local a = -fm + 2 * fm * i / N
                local x, y = ax + rho * cos(a), rho * sin(a)
                if lx then
                    local t = self.lseps:Take()
                    Line(t, lx, ly, x, y, 0.5)
                    Color(t, rl, rl[4])
                end
                lx, ly = x, y
            end
        end
        -- le gagnant, éclairé et cerné en fondu (sans l'ombre du bord, comme sur la roue)
        if lit and lift > 0.001 then
            for j = 1, nn do
                local s = near[j]
                if s.i == lit then
                    local P = Wedge(self.lq, self.w1, self.w2, ax, s.b0, s.b1, half)
                    if P.n >= 3 then
                        Fan(self.ltris, P, self:Bright(lit, "lit"), lift)
                        for pass = 1, 2 do
                            local pool, col, spec = (pass == 1) and self.ldark or self.lline, (pass == 1) and BLACK or self.pal.lit, (pass == 1) and DARK_PASS or LINE_PASS
                            for e = 1, P.n do
                                if P.e[e] ~= 1 then
                                    local f = (e % P.n) + 1
                                    local t = pool:Take()
                                    Line(t, P.x[e], P.y[e], P.x[f], P.y[f], spec[2])
                                    Color(t, col, spec[1] * lift)
                                end
                            end
                        end
                    end
                end
            end
        end
        -- les noms, alignés 4 points à gauche de la pointe (LENS_END avant le bord), chacun au milieu de sa bande (une
        -- fois par part)
        local named = self.named or {}
        self.named = named
        for j = 1, nn do named[near[j].i] = nil end
        for j = 1, nn do
            local s = near[j]
            local fade = (lit and s.i ~= lit) and (1 - lift) or 1
            if fade > 0.01 and not named[s.i] then
                local p = m.order[s.i]
                local ln = self:LensName(p)
                local w = ln.w
                local u1 = -LENS_END
                local u0 = u1 - w
                local t0, t1 = math.tan(rad(max(-89, s.b0))), math.tan(rad(min(89, s.b1)))
                local top = max((k * LC + u0) * t0, (k * LC + u1) * t0)
                local bot = min((k * LC + u0) * t1, (k * LC + u1) * t1)
                local a = fade * Clamp((bot - top - 14) / 4)
                if a > 0.01 then
                    local ym = (top + bot) / 2
                    local y = (top <= -7 and bot >= 7) and ym * (1 - centre) or ym
                    local e = abs(y) + 7
                    a = a * Clamp((LR - 2 - e) / 6)
                    if a > 0.01 then a = a * Clamp((u0 + sqrt(max(0, LR * LR - e * e)) - 5) / LENS_FADE + 1) end
                    if a > 0.01 then
                        -- (le gagnant : son encre passe en fondu à celle de sa part éclaircie, sans changer d'un coup)
                        local ink, light = Ink(self.pal, self.cols[s.i])
                        local sa = light and 0.55 or 0
                        if lit == s.i then
                            local inkB, lightB = Ink(self.pal, self:Bright(s.i, "lit"))
                            if inkB ~= ink then
                                local w = self.winInk or {}
                                self.winInk = w
                                w[1], w[2], w[3] = ink[1] + (inkB[1] - ink[1]) * lift, ink[2] + (inkB[2] - ink[2]) * lift, ink[3] + (inkB[3] - ink[3]) * lift
                                ink = w
                            end
                            sa = sa * (1 - lift) + (lightB and 0.55 or 0) * lift
                        end
                        light = sa
                        local fs = self.lnames:Take()
                        if fs.p ~= p then
                            fs.p = p
                            if fs.size ~= ln.size then fs.size = ln.size; fs:SetFont(FONT, ln.size, "") end
                            fs:SetText(ln.text)
                            fs:SetSize(w + 4, ln.size + 6)
                        end
                        fs:ClearAllPoints()
                        fs:SetPoint("RIGHT", self, "CENTER", LC + u1, -y)
                        fs:SetAlpha(a)
                        Ink2(fs, ink, light)
                        fs:Show()
                        named[s.i] = true
                    end
                end
            end
        end
        self.ltris:End(); self.lseps:End(); self.ldark:End(); self.lline:End(); self.lnames:End()
    end

    -- ---------------------------------------------------------------- les états
    -- arrêtée : à la rotation rot, le gagnant éclairé ou non, la loupe à son grossissement
    function v:Still(rot, litIndex, k)
        self:SetScript("OnUpdate", nil)
        self.running = nil
        self.litIndex = litIndex
        self.lift, self.dim, self.centre = litIndex and 1 or 0, litIndex and LIT or 1, 1
        self.k = k or K_SPIN
        self:Unmark()
        if litIndex then self.mark = { i = litIndex, kind = "lit" } end
        self:Pose(rot)
        -- (la même roue redessinée, la souris dessus : la part survolée reste marquée, son infobulle ouverte)
        if self.hover and self.m and self.m.order[self.hover] then self:Mark(self.hover, "hover") end
    end

    -- la course c (Wh.Course) partie à t0 (GetTime) : chaque image jusqu'à l'arrêt à 8,5 s, puis l'arrêt en
    -- fondu jusqu'à 9,1 s, la roue immobile ; done() à la fin
    function v:Run(c, t0, done)
        self.course, self.t0, self.done = c, t0, done
        self.running = true
        self:Untip(true)                            -- (une infobulle ouverte ne reste pas pendant la course)
        self:Unmark()                               -- (le gagnant éclairé ne tourne pas avec la roue)
        local function step()
            local t = GetTime() - self.t0
            local m = self.m
            if t >= Wh.DONE then
                self:Still(Wh.Rot(c, Wh.SPIN), c.win, Wh.Final(m, c.win))
                local f = self.done
                self.done = nil
                if f then f() end
                return
            end
            if t >= Wh.SPIN then
                local p = Smooth((t - Wh.SPIN) / SETTLE)
                self.litIndex, self.lift, self.dim, self.centre = c.win, p, 1 - (1 - LIT) * p, p
                local mk = self.mark or {}
                mk.i, mk.kind = c.win, "lit"
                self.mark = mk
            else
                self.litIndex, self.lift, self.dim, self.centre = nil, 0, 1, 0
            end
            self.k = Wh.Zoom(m, c, t)
            self:Pose(Wh.Rot(c, t))
        end
        self:SetScript("OnUpdate", step)
        step()
    end
    function v:Halt() self:SetScript("OnUpdate", nil); self.running = nil; self.done = nil end

    -- ---------------------------------------------------------------- le survol
    function v:Untip(force)
        if self.hover or force then
            self.hover = nil
            if self.mark and self.mark.kind == "hover" then
                self:Unmark()
                if self.litIndex then self:Mark(self.litIndex, "lit") end
            end
            if self.opts.untip then self.opts.untip() end
        end
    end
    local function Look(self)
        if self.running or not self.m or not GetCursorPosition then return self:Untip() end
        local x, y = GetCursorPosition()
        local cx, cy = self:GetCenter()
        local es = self:GetEffectiveScale() or 1
        if not cx then return self:Untip() end
        local dx, dy = x / es - cx, -(y / es - cy)
        local r = sqrt(dx * dx + dy * dy)
        local inLens = self.lensOpen and ((dx - LC) ^ 2 + dy * dy <= (LR + 6) ^ 2)
        if r < HUB or r > R + 2 or inLens then return self:Untip() end
        local a = math.deg(atan2(dy, dx))
        local i = Find(self.m, (a - (self.rot or 0)) % 360)
        if self.hover ~= i then
            self.hover = i
            self:Mark(i, "hover")
            if self.opts.tip then
                local parent = self:GetParent()
                local top, ps = parent:GetTop(), parent:GetEffectiveScale() or 1
                self.opts.tip(self.m.order[i], top and (top - y / ps) or 0)
            end
        end
    end
    v:EnableMouse(true)
    v:SetScript("OnEnter", function(self) self.watching = true; self.look = self.look or CreateFrame("Frame", nil, self)
        self.look:SetScript("OnUpdate", function() Look(self) end) end)
    v:SetScript("OnLeave", function(self) self.watching = nil; if self.look then self.look:SetScript("OnUpdate", nil) end; self:Untip() end)
    v:SetScript("OnHide", function(self) self:Halt(); if self.look then self.look:SetScript("OnUpdate", nil) end; self:Untip() end)

    v:Order()
    return v
end
