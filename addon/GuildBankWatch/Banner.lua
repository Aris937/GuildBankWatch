-- Guild Bank Watch : les bandeaux du jackpot (3.4.0), à l'écran de toute la guilde.
-- Quand un jackpot annoncé dans la guilde s'ouvre, puis quand son gagnant y est dit (à la fin du défilement),
-- l'officier qui le mène l'envoie à la guilde (message B3) ; chaque joueur qui a l'addon, membres compris, voit
-- un bandeau en haut au centre de l'écran, avec un son. Un seul style pour tous, celui du thème Simple (la
-- maquette validée : maquette/Bandeaux). Pas en instance ni en combat : le bandeau attend la sortie, s'il a moins
-- de 10 minutes ; celui de l'ouverture est oublié dès que le jackpot est fini (gagnant tiré, arrêté sans gagnant,
-- annulé : un B3 de fin le dit) ou que sa durée est passée.
-- Le mouvement reprend les courbes de la maquette (make_bandeaux.py, state()) : le code ne tourne que pendant
-- l'ouverture (0,45 s) et la fermeture (0,28 s) ; la lueur qui respire, le reflet et les étincelles sont des
-- animations du jeu. Le cadre est fait au premier bandeau, puis réutilisé. Les traits fins sont posés au pixel de
-- l'écran. Les images : Media/Banner.tga (Developpement/tools/banner_media.py), leur place dans BannerAtlas.lua.
-- /gbw bandeau on|off (banner) : les bandeaux ; /gbw son on|off (sound) : leur son.
-- (3.5.0) L'alerte galeux en direct (Analysis.lua) : le même bandeau en rouge (sorte « g »), seulement chez l'officier
-- qui l'a repérée, jamais envoyé ; son liseré, sa lueur et son aura clignotent doucement (toutes les 1,3 s) ; 10 s à
-- l'écran (la maquette : maquette/Galeux). Le bandeau du gagnant part 2 s après le message de guilde (L.WinBanner).

local ADDON, ns = ...
local GBW, W, UI = ns.GBW, ns.W, ns.UI
local Tr, Tf = ns.Tr, ns.Tf
local A = ns.BannerAtlas
local BN = {}
ns.Banner = BN

local TEX = "Interface\\AddOns\\" .. ADDON .. "\\Media\\Banner"
-- les mesures de la maquette (en points de l'interface)
local TOP, PH = 25, 107                   -- le centre du médaillon sur le bord haut de la plaque ; la plaque
local K_Y, M_Y, S_Y = 33, 51, 79          -- le haut des trois lignes, depuis le haut de la plaque
local PAD, MIN_W, MAX_W = 44, 440, 620    -- la marge de chaque côté de la ligne la plus large ; la largeur
local K_SIZE, M_SIZE, S_SIZE = 11, 20, 13
local K_SPACE, K_RULE, K_GAP = 0.16, 26, 10   -- l'espace entre les lettres du titre (en tailles de police), ses filets
local SEP_GAP, COIN, COIN_GAP = 9, 13, 5
local SHEEN_IN = 0                        -- le reflet va jusqu'aux bouts arrondis (ses coins : presque rien)
BN.Y = -186                               -- le haut du bandeau, depuis le haut de l'écran
BN.OPEN, BN.CLOSE = 0.45, 0.28
BN.HOLD = { o = 6, w = 8, g = 10 }        -- ce qu'il reste à l'écran
BN.LATE = 600                             -- au-delà de 10 minutes, il ne s'affiche plus
-- les sons du jeu joués à l'ouverture du bandeau : l'hôtel des ventes qui s'ouvre, les pièces ramassées ; l'alerte
BN.SOUND = { o = SOUNDKIT and SOUNDKIT.AUCTION_WINDOW_OPEN or 5274, w = SOUNDKIT and SOUNDKIT.LOOT_WINDOW_COIN_SOUND or 120,
    g = SOUNDKIT and SOUNDKIT.RAID_WARNING or 8959 }

local INK = { 0.914, 0.922, 0.941 }
local MUTED = { 0.643, 0.667, 0.710 }
local GOLD = { 0.953, 0.780, 0.310 }
local KICK = { 0.871, 0.710, 0.380 }
local KICK_RED = { 0.910, 0.525, 0.486 }  -- (3.5.0) le titre de l'alerte

local function Hex(c)
    local f = math.floor
    return string.format("|cff%02x%02x%02x", f(c[1] * 255 + 0.5), f(c[2] * 255 + 0.5), f(c[3] * 255 + 0.5))
end

-- ---------------------------------------------------------------------------
-- Le mouvement : les courbes de la maquette
-- ---------------------------------------------------------------------------
local function Clamp(x) if x < 0 then return 0 elseif x > 1 then return 1 end return x end
local function OutCubic(x) return 1 - (1 - x) ^ 3 end
local function InCubic(x) return x * x * x end
local function OutQuad(x) return 1 - (1 - x) * (1 - x) end
local function InQuad(x) return x * x end
local function OutBack(x) local u = x - 1; return 1 + 2 * u * u * u + u * u end      -- (un rebond de 3,7 %)
local TWO_PI = 2 * math.pi
local function Breath(t) return 0.70 + 0.12 * math.cos(TWO_PI * (t - 0.45) / 2.6) end
local function GlowOpen(t)
    local r = OutCubic(Clamp((t - 0.05) / 0.30))
    local d = (t - 0.30) / 0.07
    return math.min(1, r * Breath(t) + 0.32 * math.exp(-d * d))   -- (l'éclat, fini avant 0,45 s)
end
local function AuraBreath(t) return 0.85 + 0.15 * math.cos(TWO_PI * (t - 0.45) / 2.6) end
BN.GLOW_HELD = Breath(BN.OPEN)            -- la lueur quand le jeu prend la suite (0,82)
-- (3.5.0) l'alerte : le clignotement (de 0 à 1, au plus fort à 0,45 s, toutes les 1,3 s), sa lueur, son liseré
local BLINK = 1.3
local function Blink(t) return 0.5 + 0.5 * math.cos(TWO_PI * (t - 0.45) / BLINK) end
local function GlowOpenAlert(t)
    local r = OutCubic(Clamp((t - 0.05) / 0.30))
    local d = (t - 0.30) / 0.07
    return math.min(1, r * (0.55 + 0.35 * Blink(t)) + 0.32 * math.exp(-d * d))
end
BN.GLOW_ALERT = 0.90                      -- sa lueur au plus fort (0,55 à 0,90)
BN.EDGE_HELD = 0.85                       -- son liseré au plus fort (0,30 à 0,85)
-- les étincelles du gagnant : leur direction (en degrés, 0 vers le haut) et leur course, depuis le bord du médaillon
local RIM = 22
local SPARKS = { { -100, 34 }, { -75, 44 }, { -50, 30 }, { -25, 48 }, { 0, 36 }, { 25, 46 }, { 50, 32 }, { 75, 42 }, { 100, 38 } }

-- ---------------------------------------------------------------------------
-- Le cadre (fait une seule fois)
-- ---------------------------------------------------------------------------
local F                                    -- le cadre et ses pièces

-- au pixel de l'écran : une valeur en points ramenée au pixel le plus proche ; un pixel en points (F.unit : la taille
-- d'un pixel de l'écran pour ce cadre, ns.Sh.Unit, comme Shapes.lua)
local function Snap(v) local u = F.unit or 1; return math.floor(v / u + 0.5) * u end
local function OnePx() return F.unit or 1 end

-- la place d'une pièce dans l'atlas. Le filtrage du jeu mêle chaque bord à ce qui l'entoure dans l'image : un bout de
-- plaque est lu sans ses colonnes de plus (elles sont là pour que son bord intérieur soit lu sur la plaque) ; un
-- milieu étiré, sur ses deux colonnes du centre ; un trait couché (H) ou debout (V), sans sa marge d'un pixel, de sa
-- propre couleur (toujours sur des pixels entiers)
local function Coords(name, mode)
    local p, s = A[name], A.size
    local x0, x1, y0, y1 = p[1], p[1] + p[3], p[2], p[2] + p[4]
    if mode == "L" then x1 = x1 - A.extra
    elseif mode == "R" then x0 = x0 + A.extra
    elseif mode == "M" then x0, x1 = p[1] + 1, p[1] + 3
    elseif mode == "H" then y0, y1 = p[2] + 1, p[2] + p[4] - 1
    elseif mode == "KL" then x1, y0, y1 = x1 - 1, p[2] + 1, p[2] + p[4] - 1      -- (filet de gauche : sa colonne de plus à droite)
    elseif mode == "KR" then x0, y0, y1 = x0 + 1, p[2] + 1, p[2] + p[4] - 1      -- (filet de droite : à gauche)
    elseif mode == "V" then x0, x1, y0, y1 = p[1] + 1, p[1] + p[3] - 1, p[2] + 1, p[2] + p[4] - 1 end
    return x0 / s, x1 / s, y0 / s, y1 / s
end

local function Piece(parent, layer, name, mode)
    local t = parent:CreateTexture(nil, layer)
    t:SetTexture(TEX)
    t:SetTexCoord(Coords(name, mode))
    return t
end

-- trois morceaux : deux bouts à leur largeur, le milieu étiré entre eux ; holder porte la largeur
local function ThreeSlice(holder, layer, prefix)
    local l = Piece(holder, layer, prefix .. "L", "L")
    local r = Piece(holder, layer, prefix .. "R", "R")
    local m = Piece(holder, layer, prefix .. "M", "M")
    local cap = A[prefix .. "L"][3] - A.extra
    l:SetPoint("TOPLEFT"); l:SetPoint("BOTTOMLEFT"); l:SetWidth(cap)
    r:SetPoint("TOPRIGHT"); r:SetPoint("BOTTOMRIGHT"); r:SetWidth(cap)
    m:SetPoint("TOPLEFT", l, "TOPRIGHT"); m:SetPoint("BOTTOMRIGHT", r, "BOTTOMLEFT")
    return 2 * cap
end

local function Font(fs, path, size)
    fs:SetFont(path, size, "")
    fs:SetShadowColor(0, 0, 0, 0.7)
    fs:SetShadowOffset(0, -1)
end

-- une animation de transparence qui va et vient (la lueur qui respire), jouée par le jeu ; (3.5.0) son plus bas et sa
-- demi-période se règlent avant chaque bandeau (Breathe)
local function BreathGroup(frame, low)
    local g = frame:CreateAnimationGroup()
    if not g then return nil end
    g:SetLooping("BOUNCE")
    local a = g:CreateAnimation("Alpha")
    a:SetFromAlpha(1); a:SetToAlpha(low)
    a:SetDuration(1.3); a:SetSmoothing("IN_OUT")
    g.fade = a
    return g
end

local function Breathe(g, low, half)
    if not g then return end
    if g.fade then g.fade:SetToAlpha(low); g.fade:SetDuration(half) end
    g:Play()
end

local function Build()
    if F then return F end
    F = { letters = {}, kx = {}, subs = {}, seps = {}, sparks = {} }
    local root = CreateFrame("Frame", nil, UIParent)
    root:SetFrameStrata("HIGH")
    root:SetSize(MIN_W, TOP + PH)
    root:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 0, BN.Y)
    if root.EnableMouse then root:EnableMouse(false) end
    root:Hide()
    F.root = root
    -- les étages, du fond vers le haut : chacun le sien, rien ne dépend de l'ordre de création
    local base = root:GetFrameLevel() or 1
    local function Child(parent, lvl, fill)
        local f = CreateFrame("Frame", nil, parent)
        f:SetFrameLevel(base + lvl)
        if fill then f:SetAllPoints(fill) end
        if f.EnableMouse then f:EnableMouse(false) end
        return f
    end
    -- 1. la lueur derrière le médaillon (elle respire)
    F.auraF = Child(root, 1, root)
    F.aura = Piece(F.auraF, "BACKGROUND", "aura")
    F.aura:SetSize(A.aura[3], A.aura[4])
    F.aura:SetPoint("TOP", root, "TOP", 0, 22)
    F.auraBreath = BreathGroup(F.auraF, 0.70)
    -- 2. l'ombre, 3. la plaque : trois morceaux qui suivent leur largeur
    F.shadow = Child(root, 2)
    F.shadowPad = 2 * A.shadow[1]
    F.shadow:SetHeight(A.shadow[2] + PH + A.shadow[3])
    F.shadow:SetPoint("TOP", root, "TOP", 0, -(TOP - A.shadow[2]))
    F.minShadow = ThreeSlice(F.shadow, "BACKGROUND", "shadow")
    F.plate = Child(root, 3)
    F.plate:SetHeight(PH)
    F.plate:SetPoint("TOP", root, "TOP", 0, -TOP)
    F.minPlate = ThreeSlice(F.plate, "BORDER", "plate")
    -- 4. le cadre qui coupe, 5. le reflet dedans (un cadre enfant : c'est lui que le jeu coupe sûrement)
    F.clip = Child(F.plate, 4)
    F.clip:SetPoint("TOPLEFT", F.plate, "TOPLEFT", SHEEN_IN, 0)
    F.clip:SetPoint("BOTTOMRIGHT", F.plate, "BOTTOMRIGHT", -SHEEN_IN, 0)
    if F.clip.SetClipsChildren then F.clip:SetClipsChildren(true) end
    F.sheenF = Child(F.clip, 5, F.clip)
    F.sheen = Piece(F.sheenF, "ARTWORK", "sheen")
    F.sheen:SetSize(A.sheen[3], PH)
    F.sheen:SetPoint("TOPLEFT", F.sheenF, "TOPLEFT", -A.sheen[3], 0)
    F.sheen:SetAlpha(0)
    local sg = F.sheen:CreateAnimationGroup()
    if sg then
        local tr = sg:CreateAnimation("Translation")
        tr:SetDuration(0.62); tr:SetSmoothing("IN_OUT")
        F.sheenMove = tr
        local fin = sg:CreateAnimation("Alpha")
        fin:SetFromAlpha(0); fin:SetToAlpha(1); fin:SetDuration(0.31); fin:SetOrder(1); fin:SetSmoothing("OUT")
        local fout = sg:CreateAnimation("Alpha")
        fout:SetFromAlpha(1); fout:SetToAlpha(0); fout:SetDuration(0.31); fout:SetStartDelay(0.31); fout:SetOrder(1); fout:SetSmoothing("IN")
        sg:SetScript("OnFinished", function() F.sheen:SetAlpha(0) end)
        F.sheenGroup = sg
    end
    -- 6. la lueur de la ligne (elle respire), 7. la ligne nette (elle ne respire pas)
    F.glowF = Child(root, 6, root)
    F.rglow = Piece(F.glowF, "ARTWORK", "rglow")
    F.rglow:SetHeight(40)
    F.rglow:SetPoint("TOP", root, "TOP", 0, -TOP)
    F.glowBreath = BreathGroup(F.glowF, 0.58 / BN.GLOW_HELD)
    -- (3.5.0) 6. le liseré rouge de l'alerte, sur la plaque : son apparition (edgeOut), son clignotement (edgeF)
    F.edgeOut = Child(root, 6, F.plate)
    F.edgeF = Child(F.edgeOut, 6, F.edgeOut)
    ThreeSlice(F.edgeF, "ARTWORK", "edge")
    F.edgeBlink = BreathGroup(F.edgeF, 0.30 / BN.EDGE_HELD)
    F.edgeOut:Hide()
    F.ruleF = Child(root, 7, root)
    F.rule = Piece(F.ruleF, "ARTWORK", "rule", "H")
    F.rule:SetPoint("TOP", root, "TOP", 0, -TOP)
    -- 8. les textes
    F.textF = Child(root, 8, root)
    F.krL = Piece(F.textF, "ARTWORK", "krL", "KL")
    F.krR = Piece(F.textF, "ARTWORK", "krR", "KR")
    F.main = F.textF:CreateFontString(nil, "OVERLAY")
    Font(F.main, W.HEAD, M_SIZE)
    F.main:SetTextColor(INK[1], INK[2], INK[3])
    F.coin = Piece(F.textF, "OVERLAY", "coin")
    F.coin:SetSize(COIN, COIN)
    F.measure = F.textF:CreateFontString(nil, "OVERLAY")    -- (pour mesurer, jamais montré)
    F.measure:Hide()
    -- 9. les étincelles, sous le médaillon
    F.sparkF = Child(root, 9, root)
    for i, s in ipairs(SPARKS) do
        local t = Piece(F.sparkF, "OVERLAY", "spark")
        t:SetSize(12, 12)
        local rad = math.rad(s[1] - 90)
        local cx, cy = math.cos(rad), math.sin(rad)
        t:SetPoint("CENTER", root, "TOP", cx * RIM, -TOP - cy * RIM)
        t:SetAlpha(0)
        local g = t:CreateAnimationGroup()
        if g then
            local mv = g:CreateAnimation("Translation")
            mv:SetOffset(cx * s[2], -cy * s[2] * 0.62); mv:SetDuration(0.6); mv:SetSmoothing("OUT")
            local ain = g:CreateAnimation("Alpha")
            ain:SetFromAlpha(0); ain:SetToAlpha(1); ain:SetDuration(0.09)
            local aout = g:CreateAnimation("Alpha")
            aout:SetFromAlpha(1); aout:SetToAlpha(0); aout:SetDuration(0.51); aout:SetStartDelay(0.09); aout:SetSmoothing("IN")
            local sc = g:CreateAnimation("Scale")
            if sc.SetScaleFrom then sc:SetScaleFrom(1, 1); sc:SetScaleTo(0.4, 0.4) else sc:SetScale(0.4, 0.4) end
            sc:SetDuration(0.6)
            g:SetScript("OnFinished", function() t:SetAlpha(0) end)
        end
        F.sparks[i] = { t = t, g = g }
    end
    -- 10. le médaillon, au-dessus de tout
    F.medF = Child(root, 10, root)
    F.medal = F.medF:CreateTexture(nil, "OVERLAY")
    F.medal:SetTexture(TEX)
    return F
end

-- la largeur d'un texte à cette taille (un espace seul : celle de « I I » moins « II », le jeu ne mesure pas un
-- espace seul sûrement)
local function Width(path, size, text)
    local m = F.measure
    m:SetFont(path, size, "")
    if text == " " then
        m:SetText("I I"); local a = m:GetStringWidth()
        m:SetText("II"); local b = m:GetStringWidth()
        return math.max(a - b, size * 0.25)
    end
    m:SetText(text)
    return m:GetStringWidth()
end

-- le titre espacé : une lettre par texte (le jeu n'espace pas les lettres), placées une fois par bandeau ; c : sa couleur
local function Letters(text, c)
    local space = K_SPACE * K_SIZE
    local x, k, total = 0, 0, 0
    local chars = {}
    for ch in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do chars[#chars + 1] = ch end
    for i, ch in ipairs(chars) do
        local w = Width(W.BODY, K_SIZE, ch)
        if ch ~= " " then
            k = k + 1
            local fs = F.letters[k]
            if not fs then
                fs = F.textF:CreateFontString(nil, "OVERLAY")
                Font(fs, W.BODY, K_SIZE)
                F.letters[k] = fs
            end
            fs:SetTextColor(c[1], c[2], c[3])
            fs:SetText(ch)
            fs:Show()
            F.kx[k] = x
        end
        x = x + w + (i < #chars and space or 0)
    end
    total = x
    for i = k + 1, #F.letters do F.letters[i]:Hide() end
    F.kn = k
    return total
end

-- ce qui change d'un bandeau à l'autre : ses textes, sa largeur, son médaillon
local function Lay(q)
    F.unit = (ns.Sh and ns.Sh.Unit and ns.Sh.Unit(F.root)) or 1
    if type(F.unit) ~= "number" or F.unit <= 0 then F.unit = 1 end
    -- la ligne principale
    local size = M_SIZE
    Font(F.main, W.HEAD, size)
    F.main:SetText(q.main)
    local function MainW() return F.main:GetStringWidth() + (q.coin and (COIN_GAP + COIN) or 0) end
    local mainW = MainW()
    -- la ligne du bas : ses parties et leurs traits
    local subSize = S_SIZE
    local function Sub()
        local w = 0
        for i, s in ipairs(q.sub) do
            local fs = F.subs[i]
            if not fs then
                fs = F.textF:CreateFontString(nil, "OVERLAY")
                F.subs[i] = fs
            end
            Font(fs, W.BODY, subSize)
            fs:SetTextColor(MUTED[1], MUTED[2], MUTED[3])
            fs:SetText(s)
            fs:Show()
            fs.w = fs:GetStringWidth()
            w = w + fs.w + (i > 1 and (2 * SEP_GAP + 1) or 0)
        end
        for i = #q.sub + 1, #F.subs do F.subs[i]:Hide() end
        return w
    end
    local subW = Sub()
    local alert = q.kind == "g"
    F.alert = alert
    local kickW = Letters(q.kicker, alert and KICK_RED or KICK) + 2 * (K_RULE + K_GAP)
    -- trop large (un nom « Prénom Nom » de WoW Forever et un gros lot) : la ligne en plus petit, jusqu'à 14
    local room = MAX_W - 2 * PAD
    while mainW > room and size > 14 do
        size = size - 1
        Font(F.main, W.HEAD, size)
        mainW = MainW()
    end
    -- (3.5.0) les deux raisons d'une alerte qui ne tiennent pas : la seconde n'est pas dite
    while q.drop and subW > room and #q.sub > 1 do table.remove(q.sub); subW = Sub() end
    while subW > room and subSize > 11 do subSize = subSize - 1; subW = Sub() end
    -- la largeur : de 440 à 620, plus large seulement si un texte ne tiendrait pas (jamais coupé) ; un nombre pair de
    -- pixels, pour que son milieu tombe sur un pixel
    local need = math.max(mainW, subW, kickW) + 2 * PAD
    local w = (need > MAX_W) and need or math.max(MIN_W, need)
    local px = 2 * math.floor(w / F.unit / 2 + 0.5)
    w = px * F.unit
    F.w = w
    F.root:SetWidth(w)
    -- posé par son coin gauche, au pixel (sans la largeur de l'écran, par son milieu)
    local uiW = UIParent.GetWidth and UIParent:GetWidth()
    F.x = (type(uiW) == "number" and uiW > 0) and Snap((uiW - w) / 2) or nil
    F.root:ClearAllPoints()
    -- le titre : filet, lettres, filet ; centré
    local one = OnePx()
    F.kLeft = Snap(-kickW / 2)
    F.kyBase = -(TOP + K_Y) - 1
    F.krL:SetSize(K_RULE, one)
    F.krR:SetSize(K_RULE, one)
    F.kRuleR = Snap(F.kLeft + K_RULE + K_GAP + (kickW - 2 * (K_RULE + K_GAP)) + K_GAP)
    -- la ligne principale et sa pièce, centrées
    F.main:ClearAllPoints()
    F.mainX = -mainW / 2
    F.mainY = -(TOP + M_Y) - (24 - size) / 2
    F.coin:SetShown(q.coin and true or false)
    -- la ligne du bas, centrée
    F.subX = -subW / 2
    F.subY = -(TOP + S_Y) - (16 - subSize) / 2
    -- la ligne dorée : deux points de haut, au pixel
    F.rule:SetHeight(math.max(F.unit, Snap(2)))
    -- le médaillon de ce bandeau
    local p, s = A[(q.kind == "w" and "medal_win") or (alert and "medal_alert") or "medal_start"], A.size
    F.medal:SetTexCoord(p[1] / s, (p[1] + p[3]) / s, p[2] / s, (p[2] + p[4]) / s)
    F.medalW, F.medalH = p[3], p[4]
    -- (3.5.0) ses couleurs : dorées, ou rouges pour l'alerte (la ligne, sa lueur, l'aura, les filets ; le liseré)
    local red = alert and "_red" or ""
    F.rule:SetTexCoord(Coords("rule" .. red, "H"))
    F.rglow:SetTexCoord(Coords("rglow" .. red))
    F.aura:SetTexCoord(Coords("aura" .. red))
    F.krL:SetTexCoord(Coords("krL" .. red, "KL"))
    F.krR:SetTexCoord(Coords("krR" .. red, "KR"))
    F.edgeOut:SetShown(alert)
end

-- le titre posé (il glisse avec son apparition)
local function PlaceKicker(dy, alpha)
    local y = F.kyBase + dy
    local x0 = F.kLeft + K_RULE + K_GAP
    for i = 1, F.kn do
        local fs = F.letters[i]
        fs:SetPoint("TOPLEFT", F.root, "TOP", x0 + F.kx[i], y)
        fs:SetAlpha(alpha)
    end
    F.krL:SetPoint("TOPLEFT", F.root, "TOP", F.kLeft, Snap(y - 6))
    F.krR:SetPoint("TOPLEFT", F.root, "TOP", F.kRuleR, Snap(y - 6))
    F.krL:SetAlpha(alpha); F.krR:SetAlpha(alpha)
end

-- la ligne du bas posée (elle glisse avec son apparition) ; ses traits au pixel
local function PlaceSub(dy, alpha)
    local x = F.subX
    local one = OnePx()
    local shown = 0
    for i, fs in ipairs(F.subs) do
        if not fs:IsShown() then break end
        shown = i
        if i > 1 then
            local sep = F.seps[i - 1]
            if not sep then
                sep = Piece(F.textF, "ARTWORK", "sep", "V")
                F.seps[i - 1] = sep
            end
            x = x + SEP_GAP
            sep:SetSize(one, 10)
            sep:SetPoint("TOPLEFT", F.root, "TOP", Snap(x), Snap(F.subY + dy - 4))
            sep:SetAlpha(alpha)
            sep:Show()
            x = x + 1 + SEP_GAP
        end
        fs:SetPoint("TOPLEFT", F.root, "TOP", x, F.subY + dy)
        fs:SetAlpha(alpha)
        x = x + fs.w
    end
    for i = math.max(shown, 1), #F.seps do F.seps[i]:Hide() end
end

-- le mouvement à un instant : ouverture (open) ou fermeture, t secondes après son départ (make_bandeaux.py,
-- state()). y : le décalage du bandeau vers le haut ; tx : les trois lignes, { transparence, décalage vers le haut }.
-- (3.5.0) alert : l'alerte galeux (make_galeux.py, state()) : sa lueur et son aura clignotent, son liseré (edge)
local function Motion(t, open, alert)
    local v = { tx = {}, edge = 0 }
    if open then
        local a = Clamp(t / 0.30)
        v.a, v.y = OutQuad(Clamp(t / 0.16)), 12 * (1 - OutCubic(a))          -- (part de 12 plus haut, descend)
        v.plate = 0.18 + 0.82 * OutCubic(a)
        v.rule = OutCubic(Clamp((t - 0.05) / 0.30))
        v.glow = alert and GlowOpenAlert(t) or GlowOpen(t)
        local m = Clamp((t - 0.08) / 0.26)
        v.medA = OutQuad(Clamp((t - 0.08) / 0.12))
        v.medK = 0.72 + 0.28 * OutBack(m)
        v.aura = v.medA * (alert and (0.55 + 0.45 * Blink(t)) or AuraBreath(t))
        if alert then v.edge = OutQuad(Clamp((t - 0.10) / 0.30)) * (0.30 + 0.55 * Blink(t)) end
        for i, d in ipairs({ { 0.14, 0.20 }, { 0.18, 0.22 }, { 0.23, 0.20 } }) do
            local x = Clamp((t - d[1]) / d[2])
            v.tx[i] = { OutQuad(x), -6 * (1 - OutCubic(x)) }                  -- (part de 6 plus bas, monte)
        end
    else
        local c = Clamp(t / 0.12)
        v.a, v.y = 1 - InQuad(Clamp((t - 0.12) / 0.16)), 10 * InCubic(Clamp((t - 0.06) / 0.22))   -- (remonte)
        v.plate = 1 - 0.82 * InCubic(Clamp((t - 0.06) / 0.22))
        v.rule = 1 - InCubic(Clamp((t - 0.02) / 0.22))
        v.glow = (alert and BN.GLOW_ALERT or BN.GLOW_HELD) * (1 - InQuad(Clamp(t / 0.16)))
        v.medA, v.medK = 1 - InQuad(c), 1 - 0.08 * InQuad(c)
        v.aura = 1 - InQuad(c)
        if alert then v.edge = BN.EDGE_HELD * (1 - InQuad(c)) end
        for i = 1, 3 do v.tx[i] = { 1 - InQuad(c), 4 * InQuad(c) } end
    end
    return v
end
BN.Motion = Motion

-- une image du mouvement
local function Frame(t, open)
    local w = F.w
    local v = Motion(t, open, F.alert)
    if F.alert then F.edgeOut:SetAlpha(v.edge) end
    local rootA, rootY, plate, rule, glow, aura, medA, medK, tx = v.a, v.y, w * v.plate, v.rule, v.glow, v.aura, v.medA, v.medK, v.tx
    F.root:SetAlpha(rootA)
    if F.x then F.root:SetPoint("TOPLEFT", UIParent, "TOPLEFT", F.x, Snap(BN.Y + rootY))
    else F.root:SetPoint("TOP", UIParent, "TOP", 0, Snap(BN.Y + rootY)) end
    F.plate:SetWidth(math.max(plate, F.minPlate))
    F.shadow:SetWidth(math.max(math.max(plate, F.minPlate) + F.shadowPad, F.minShadow))
    F.rule:SetWidth(math.max(rule * w, 1)); F.rule:SetAlpha(rule > 0 and 1 or 0)
    F.rglow:SetWidth(math.max(rule * w, 1)); F.rglow:SetAlpha(glow)
    F.aura:SetAlpha(aura)
    F.medal:SetSize(F.medalW * medK, F.medalH * medK)
    F.medal:SetPoint("TOPLEFT", F.root, "TOP", -A.medal[1] * medK, -TOP + A.medal[2] * medK)
    F.medal:SetAlpha(medA)
    PlaceKicker(tx[1][2], tx[1][1])
    F.main:SetPoint("TOPLEFT", F.root, "TOP", F.mainX, F.mainY + tx[2][2])
    F.main:SetAlpha(tx[2][1])
    if F.coin:IsShown() then
        F.coin:SetPoint("LEFT", F.main, "RIGHT", COIN_GAP, 0)
        F.coin:SetAlpha(tx[2][1])
    end
    PlaceSub(tx[3][2], tx[3][1])
end

-- ---------------------------------------------------------------------------
-- Montrer, attendre, fermer
-- ---------------------------------------------------------------------------
local queue, seen, showing = {}, {}, nil
local ticker

local function On()
    local s = GuildBankWatchDB and GuildBankWatchDB.settings
    return not (s and s.banner == false)
end

local function Busy()
    if InCombatLockdown and InCombatLockdown() then return true end
    if UnitAffectingCombat and UnitAffectingCombat("player") then return true end
    if IsInInstance and IsInInstance() then return true end
    return false
end
BN.Busy = Busy

local function Stale(q, now)
    if now - q.t > BN.LATE then return true end
    -- l'ouverture : plus d'actualité dès que le jackpot est fini ou que sa durée est passée
    if q.kind == "o" and (seen["w" .. q.id] or now > q.t + q.dur) then return true end
    return false
end

local Pump

local function Done()
    local f = F
    f.root:SetScript("OnUpdate", nil)
    f.root:Hide()
    if f.glowBreath then f.glowBreath:Stop() end
    if f.auraBreath then f.auraBreath:Stop() end
    if f.edgeBlink then f.edgeBlink:Stop() end
    if f.sheenGroup then f.sheenGroup:Stop() end
    for _, s in ipairs(f.sparks) do if s.g then s.g:Stop() end; s.t:SetAlpha(0) end
    f.sheen:SetAlpha(0)
    showing = nil
    Pump()
end

local function Close()
    local f = F
    if not showing or showing.closing then return end
    showing.closing = true
    local start = GetTime()
    f.root:SetScript("OnUpdate", function()
        local t = GetTime() - start
        if t >= BN.CLOSE then Done(); return end
        Frame(t, false)
    end)
end
BN.Close = Close

local function Show(q)
    Build()
    local f = F
    showing = q
    BN.count = (BN.count or 0) + 1
    BN.shownAt = GetTime()
    Lay(q)
    Frame(0, true)
    f.root:Show()
    local s = GuildBankWatchDB and GuildBankWatchDB.settings
    if not (s and s.bannerSound == false) and PlaySound then PlaySound(BN.SOUND[q.kind], "SFX") end
    local start, sheen, sparks = GetTime(), false, false
    f.root:SetScript("OnUpdate", function()
        local t = GetTime() - start
        if not sparks and t >= 0.16 then
            sparks = true
            if q.kind == "w" then for _, sp in ipairs(f.sparks) do if sp.g then sp.g:Play() end end end
        end
        if not sheen and t >= 0.42 then
            sheen = true
            if f.sheenGroup then
                f.sheenMove:SetOffset(f.w - 2 * SHEEN_IN + A.sheen[3], 0)
                f.sheenGroup:Play()
            end
        end
        if t >= BN.OPEN then
            -- le jeu prend la suite : la lueur respire, le reflet et les étincelles finissent seuls ; (3.5.0) l'alerte
            -- clignote : sa lueur, son aura et son liseré, toutes les 1,3 s
            Frame(BN.OPEN, true)
            f.aura:SetAlpha(1)
            f.root:SetScript("OnUpdate", nil)
            if f.alert then
                f.rglow:SetAlpha(BN.GLOW_ALERT)
                f.edgeOut:SetAlpha(BN.EDGE_HELD)
                Breathe(f.glowBreath, 0.55 / BN.GLOW_ALERT, BLINK / 2)
                Breathe(f.auraBreath, 0.55, BLINK / 2)
                Breathe(f.edgeBlink, 0.30 / BN.EDGE_HELD, BLINK / 2)
            else
                f.rglow:SetAlpha(BN.GLOW_HELD)
                Breathe(f.glowBreath, 0.58 / BN.GLOW_HELD, 1.3)
                Breathe(f.auraBreath, 0.70, 1.3)
            end
            return
        end
        Frame(t, true)
    end)
    C_Timer.After(BN.HOLD[q.kind], function() if showing == q then Close() end end)
end

local function Empty() for i = #queue, 1, -1 do queue[i] = nil end end

-- le suivant de la file : montré s'il est encore d'actualité et qu'on n'est ni en instance ni en combat
Pump = function()
    if not On() then Empty() end
    if showing then return end
    local now = GetServerTime()
    while queue[1] do
        local q = queue[1]
        if Stale(q, now) then
            table.remove(queue, 1)
        elseif Busy() then
            if not ticker then ticker = C_Timer.NewTicker(2, function() Pump() end) end
            return
        else
            table.remove(queue, 1)
            Show(q)
            break
        end
    end
    if #queue == 0 and ticker then ticker:Cancel(); ticker = nil end
end
BN.Pump = Pump

-- le réglage vient de changer (/gbw bandeau off) : ce qui attend est oublié, ce qui est à l'écran se ferme
function BN.Setting()
    if On() then return end
    Empty()
    if showing then Close() end
end

-- (pour le simulateur : le cadre, le bandeau à l'écran, la file)
function BN.Frame() return F end
function BN.Showing() return showing end
function BN.Queued() return #queue end

-- à la sortie d'un combat ou d'une instance, ce qui attendait
if CreateFrame then
    local waiter = CreateFrame("Frame")
    waiter:RegisterEvent("PLAYER_REGEN_ENABLED")
    waiter:RegisterEvent("PLAYER_ENTERING_WORLD")
    waiter:SetScript("OnEvent", function() if queue[1] then C_Timer.After(1, Pump) end end)
end

-- ---------------------------------------------------------------------------
-- Les textes
-- ---------------------------------------------------------------------------
local function Gold(c)
    c = math.floor((c or 0) + 0.5)
    if c >= 10000 then return W.Group(math.floor(c / 10000)), true end
    return ns.L.Po(c), false
end

-- un bandeau d'après les champs du message (les mêmes chez celui qui l'envoie) ; nil s'il est mal formé.
-- o : l'ouverture ; w : le gagnant ; x : la fin d'un jackpot sans gagnant (rien à montrer)
function BN.FromFields(f)
    local kind, id, t = f[2], f[3], tonumber(f[4])
    if (kind ~= "o" and kind ~= "w" and kind ~= "x") or not id or id == "" or #id > 40 or not t then return nil end
    local q = { kind = kind, id = id, t = t }
    if kind == "x" then return q end
    q.kicker = Tr("JACKPOT DE LA GUILDE")
    if kind == "o" then
        local dur, price, part = tonumber(f[5]), tonumber(f[6]), tonumber(f[7])
        if not dur or dur <= 0 or not price or price <= 0 or not part or part <= 0 or part > 100 then return nil end
        q.dur = dur
        q.main = Tf("Jackpot ouvert pour %s", ns.L.Minutes(dur))
        q.sub = { Tf("donne de l'or à la banque de guilde : %s po = 1 ticket", W.Group(price)) }
        if part < 100 then q.sub[2] = Tf("%s %% du pot au gagnant", part) end
        return q
    end
    local key, prize, tk, total, n, by = f[5], tonumber(f[6]), tonumber(f[7]), tonumber(f[8]), tonumber(f[9]), f[10]
    if not key or key == "" or #key > 64 or not prize or prize <= 0 or not total or not n or n < 1 then return nil end
    local guild = GBW:GetGuild()
    local m = guild and guild.members and guild.members[key]
    local amount, coin = Gold(prize)
    q.coin = coin
    local gold = Hex(GOLD) .. amount .. "|r"
    if key == GBW.Me() then
        q.main = Tf("Tu gagnes %s", gold)
    else
        q.main = Tf("%s gagne %s", Hex(UI.ClassColor(m and m.c)) .. GBW.Short(key) .. "|r", gold)
    end
    q.sub = {}
    if tk and tk > 0 and total > 0 then q.sub[1] = Tf("avec %s de chances", ns.L.Pct(tk / total)) end
    if key == GBW.Me() then
        if by and by ~= "" and by ~= key and #by <= 64 then
            local bm = guild and guild.members and guild.members[by]
            q.sub[#q.sub + 1] = Tf("%s te remettra l'or", Hex(UI.ClassColor(bm and bm.c)) .. GBW.Short(by) .. "|r")
        end
    else
        q.sub[#q.sub + 1] = W.Plural(n, "participant", "participants")
    end
    if #q.sub == 0 then q.sub[1] = W.Plural(n, "participant", "participants") end
    return q
end

-- ---------------------------------------------------------------------------
-- Recevoir, envoyer
-- ---------------------------------------------------------------------------
-- un bandeau à montrer (reçu, ou le nôtre) : une seule fois par jackpot et par sorte ; la fin d'un jackpot (x)
-- oublie son ouverture
function BN.Take(q)
    if not q then return end
    local function Forget(id) for i = #queue, 1, -1 do if queue[i].kind == "o" and queue[i].id == id then table.remove(queue, i) end end end
    -- (la fin ou le gagnant d'un jackpot ferme son ouverture si elle est à l'écran)
    if (q.kind == "x" or q.kind == "w") and showing and showing.kind == "o" and showing.id == q.id then Close() end
    if q.kind == "x" then seen["w" .. q.id] = true; Forget(q.id); return end
    if not On() then return end
    local k = q.kind .. q.id
    if seen[k] then return end
    seen[k] = true
    if q.kind == "w" then Forget(q.id) end
    if GetServerTime() - q.t > BN.LATE then return end
    queue[#queue + 1] = q
    Pump()
end

-- le message reçu d'un joueur de la guilde : seulement d'un rang qui a accès à l'addon
function GBW.TakeBanner(sender, f)
    if not GBW.CanSee(sender) then return end
    BN.Take(BN.FromFields(f))
end

local function Send(fields)
    for i, v in ipairs(fields) do fields[i] = (tostring(v):gsub("[\t\n|]", "")) end
    if GBW.TellGuild then GBW.TellGuild(table.concat(fields, "\t"), BN.LATE) end
    BN.Take(BN.FromFields(fields))
end

-- l'ouverture d'un jackpot annoncé (Lottery.lua, L.Open)
function BN.SendOpen(live)
    if not live or not live.announce then return end
    Send({ "B3", "o", live.id, live.start or GetServerTime(), math.floor((live.dur or 0) + 0.5), live.price or 1,
        live.all and 100 or (live.part or 100) })
end

-- son gagnant, au moment où il est dit à la guilde (Lottery.lua, L.SayEnd)
function BN.SendWin(dr)
    if not dr or dr.kind ~= "j" or not dr.rules or not dr.rules.announce then return end
    local w = dr.winners and dr.winners[1]
    if not w or (dr.winners[2]) then return end
    local tk = 0
    for _, p in ipairs(dr.players or {}) do if p.key == w.key then tk = p.tickets or 0 end end
    Send({ "B3", "w", dr.id, GetServerTime(), w.key, math.floor((w.prize or 0) + 0.5), tk, dr.tickets or 0, dr.n or 0, dr.by or "" })
end

-- sa fin sans gagnant (arrêté sans dons, annulé) : son ouverture, gardée ailleurs, n'est plus montrée (L.Finish, L.Cancel)
function BN.SendEnd(live)
    if not live or not live.announce or not live.id then return end
    Send({ "B3", "x", live.id, GetServerTime() })
end

-- (3.5.0) l'alerte galeux en direct (Analysis.lua) : un bandeau rouge chez soi seulement, jamais envoyé. key : le joueur ;
-- class : sa classe ; reasons : ses deux raisons qui pèsent le plus (la seconde n'est pas dite si elles ne tiennent pas)
function BN.Alert(key, class, reasons)
    if not key or key == "" then return end
    local now = GetServerTime()
    local q = { kind = "g", id = key .. ":" .. now, t = now, kicker = Tr("BANQUE DE GUILDE"), drop = true,
        main = Tf("Galeux détecté : %s", Hex(UI.ClassColor(class)) .. GBW.Short(key) .. "|r"), sub = {} }
    for i = 1, math.min(2, #(reasons or {})) do q.sub[i] = reasons[i] end
    BN.Take(q)
end

ns.AddEN({
    ["BANQUE DE GUILDE"] = "GUILD BANK",
    ["Galeux détecté : %s"] = "Leech detected: %s",
    ["JACKPOT DE LA GUILDE"] = "GUILD JACKPOT",
    ["Jackpot ouvert pour %s"] = "Jackpot open for %s",
    ["donne de l'or à la banque de guilde : %s po = 1 ticket"] = "deposit gold in the guild bank: %sg = 1 ticket",
    ["%s %% du pot au gagnant"] = "%s%% of the pot to the winner",
    ["Tu gagnes %s"] = "You win %s",
    ["%s gagne %s"] = "%s wins %s",
    ["avec %s de chances"] = "with a %s chance",
    ["%s te remettra l'or"] = "%s will hand you the gold",
})
