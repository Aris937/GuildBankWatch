-- Guild Bank Watch - Ce que chacun coûte à la guilde (2.9.0)
--
-- Sur la période de la fenêtre (24 h, 7 jours, 30 jours, tout), ce que chaque joueur a coûté à la
-- banque : les réparations qu'elle a payées, l'or retiré et les objets pris (leur valeur estimée),
-- puis le total et sa part du coût de toute la guilde. Les chiffres viennent du même bilan que
-- l'onglet Or (Analysis.lua : seules les lignes vérifiées comptent), écrits comme lui (G.Coin).
-- Quatre cartes en haut ; un clic sur une carte change la courbe de droite et le tri du tableau.
-- La courbe : la mesure choisie par heure, par jour, par semaine ou par mois selon la période ; une
-- case incomplète (en cours, ou coupée par le début de la période) est plus pâle ; avant la première
-- ligne archivée de son journal, rien n'est connu (« pas d'archive ») ; un point orange marque un
-- trou possible dans le journal de la mesure (celui de l'or pour les réparations et l'or, ceux des
-- onglets pour les objets). Les barres sont posées au pixel près et ont toutes la même largeur.
-- Les animations (les cartes qui montent, les barres qui grandissent) tournent sur un seul OnUpdate,
-- retiré dès que tout est posé.

local ADDON, ns = ...
local GBW, W, T, UI = ns.GBW, ns.W, ns.T, ns.UI
local C, F = W.C, W.F
local Tr, Tf = ns.Tr, ns.Tf
local Co = { measure = nil, sort = nil, desc = true }
ns.Co = Co
UI.V.costs = Co

Co.PANEL_W = 270
Co.OPEN_T = 0.32          -- une carte qui monte à l'ouverture
Co.GROW_T = 0.55          -- une barre qui grandit
Co.GROW_LAG = 0.22        -- la dernière barre part 0,22 s après la première

local HOUR, DAY = 3600, 86400
local ADDON_MARK = "  |TInterface\\RaidFrame\\ReadyCheck-Ready:13:13:0:0|t"
local DAYS = { "dim.", "lun.", "mar.", "mer.", "jeu.", "ven.", "sam." }
local MONTHS = { "janv.", "févr.", "mars", "avr.", "mai", "juin", "juil.", "août", "sept.", "oct.", "nov.", "déc." }
local MONTHS_LONG = { "janvier", "février", "mars", "avril", "mai", "juin", "juillet", "août", "septembre", "octobre",
    "novembre", "décembre" }
-- en anglais (2.13.0), les jours et les mois dits à l'anglaise, comme W.Date
local DAYS_EN = { "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat" }
local MONTHS_EN = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" }
local MONTHS_LONG_EN = { "January", "February", "March", "April", "May", "June", "July", "August", "September",
    "October", "November", "December" }
local GAP_COLOR = { 0.88, 0.58, 0.24, 1 }

-- les quatre mesures : leur carte, leur colonne, leur courbe (des clés : traduites au moment de les montrer ;
-- since : la phrase d'une période sans rien depuis le début de l'archive, sa date en %s)
Co.MEASURES = {
    { key = "rep", title = "Réparations", since = "Aucune réparation depuis le %s, début de l'archive.",
        none = "Aucune réparation sur cette période.",
        help = "L'or de la banque que les joueurs ont utilisé pour réparer leur équipement." },
    { key = "gold", title = "Or retiré", since = "Aucun retrait depuis le %s, début de l'archive.",
        none = "Aucun retrait sur cette période.",
        help = "L'or que les joueurs ont sorti de la banque. Les réparations sont comptées à part." },
    { key = "obj", title = "Objets pris", since = "Aucun objet pris depuis le %s, début de l'archive.",
        none = "Aucun objet pris sur cette période.",
        help = "La valeur des objets retirés de la banque, estimée : le prix de l'hôtel des ventes avec Auctionator ou TSM, sinon le prix du marchand." },
    { key = "total", title = "Coût total", since = "Aucun coût depuis le %s, début de l'archive.",
        none = "Aucun coût sur cette période.",
        help = "Les réparations, l'or retiré et les objets pris, additionnés." },
}
local KIND = { rep = 1, gold = 2, obj = 3 }

Co.COLS = {
    { field = "name", label = "Joueur", flex = 1, min = 80, sort = "name" },
    { field = "rep", label = "Réparations", w = 72, justify = "RIGHT", sort = "rep",
        tip = { "Réparations", "L'or de la banque que ce joueur a utilisé pour réparer son équipement." } },
    { field = "gold", label = "Or retiré", w = 68, justify = "RIGHT", sort = "gold",
        tip = { "Or retiré", "L'or que ce joueur a sorti de la banque, réparations à part." } },
    { field = "obj", label = "Objets", w = 68, justify = "RIGHT", sort = "obj",
        tip = { "Objets pris", "La valeur estimée des objets que ce joueur a retirés de la banque." } },
    { field = "total", label = "Total", w = 68, justify = "RIGHT", sort = "total",
        tip = { "Total", "Réparations, or retiré et objets pris." } },
    { field = "part", label = "Part", w = 46, justify = "RIGHT", sort = "part",
        tip = { "Part", "Sa part du coût de toute la guilde sur la période." } },
}
T.Widths(Co.COLS, { 96, 70, 70, 70, 48 })

-- des objets comptés sur la courbe (même sans valeur connue)
function Co.Counted(cv)
    for _, b in ipairs(cv.list) do if b.n > 0 then return true end end
    return false
end

-- ce qui compte des objets est estimé : « ≈ » devant
function Co.About(est) return est and "≈ " or "" end

local function Coin(c) return UI.V.gold.Coin(c) end
local function Ease(x) x = 1 - x; return 1 - x * x * x end
local function Clamp(x) if x < 0 then return 0 elseif x > 1 then return 1 end return x end
local function EN() return ns.Lang() == "en" end
-- « 3 fois » (en anglais « 3 times », « once ») : la même clé que les cartes des onglets (Themes.lua)
local function Times(n) return string.format(Tr("%s fois", W.One(n) and "one" or nil), W.Group(n)) end

-- « 12,5 % » ; en anglais « 12.5% »
function Co.Pct(v)
    local s
    if v <= 0 then s = "0"
    elseif v >= 99.95 then s = "100"
    elseif v < 0.05 then s = "0.1"
    else s = string.format("%.1f", v) end
    if EN() then return s .. "%" end
    return (s:gsub("%.", ",")) .. " %"
end

-- ---------------------------------------------------------------------------
-- Le temps de la courbe, en heure locale (comme l'horloge du joueur)
-- ---------------------------------------------------------------------------
-- « 8/12 » ; en anglais « Dec 8 »
local function DM(t)
    if EN() then return W.Date("%d/%m", t) end
    local d = date("*t", t)
    return d.day .. "/" .. d.month
end
-- le nom court d'un jour de la semaine (« lun. », « Mon »), d'un mois (« déc. », « Dec ») ou long (« décembre »)
local function DayName(wday) return (EN() and DAYS_EN or DAYS)[wday] end
local function MonthName(m, long)
    if long then return (EN() and MONTHS_LONG_EN or MONTHS_LONG)[m] end
    return (EN() and MONTHS_EN or MONTHS)[m]
end
-- une heure pleine : « 14 h » ; en anglais « 2 PM », ou « 14:00 » si l'horloge du jeu est sur 24 h
local function Hour(h)
    if not EN() then return h .. " h" end
    if GetCVarBool and GetCVarBool("timeMgrUseMilitaryTime") then return string.format("%02d:00", h) end
    local x = h % 12
    return (x == 0 and 12 or x) .. (h < 12 and " AM" or " PM")
end
-- « lun. 8/12 » ; en anglais « Mon Dec 8 »
local function WeekDay(t) return DayName(date("*t", t).wday) .. " " .. DM(t) end

-- le début de l'heure, du jour, de la semaine (du lundi) ou du mois qui contient t
function Co.Floor(t, unit)
    local d = date("*t", t)
    if unit == "hour" then return t - d.min * 60 - d.sec end
    if unit == "month" then return time({ year = d.year, month = d.month, day = 1, hour = 0 }) end
    local back = (unit == "week") and ((d.wday + 5) % 7) or 0
    return time({ year = d.year, month = d.month, day = d.day - back, hour = 0 })
end

-- le début de l'unité suivante
function Co.Next(t, unit)
    if unit == "hour" then return t + HOUR end
    local d = date("*t", t)
    if unit == "month" then return time({ year = d.year, month = d.month + 1, day = 1, hour = 0 }) end
    return time({ year = d.year, month = d.month, day = d.day + ((unit == "week") and 7 or 1), hour = 0 })
end

Co.UNIT_SECS = { hour = HOUR, day = DAY, week = 7 * DAY, month = 30.44 * DAY }
-- le titre de la courbe (« Réparations par jour », la mesure en %s) et la moyenne de la ligne du dessus
Co.UNIT_TITLE = { hour = "%s par heure", day = "%s par jour", week = "%s par semaine", month = "%s par mois" }
Co.UNIT_AVG = { hour = "par heure en moyenne", day = "par jour en moyenne", week = "par semaine en moyenne",
    month = "par mois en moyenne" }

-- l'unité de la courbe : par heure sur 24 h, par jour sur 7 et 30 jours ; sur tout l'historique,
-- selon ce qu'il couvre (49 heures, 46 jours, 31 semaines au plus, puis des mois)
function Co.Unit(period, from, now)
    if period == "1" then return "hour" end
    if period == "7" or period == "30" then return "day" end
    local span = now - from
    if span <= 2 * DAY then return "hour" end
    if span <= 45 * DAY then return "day" end
    if span <= 30 * 7 * DAY then return "week" end
    return "month"
end

-- le nom d'une case, sur la ligne du survol : court ; une case incomplète dit ce qu'elle couvre
function Co.Label(b, unit, from)
    local d = date("*t", b.s)
    if unit == "hour" then
        if b.part == "now" then return Tf("%s, en cours", Hour(d.hour)) end
        return DayName(d.wday) .. " " .. Hour(d.hour)
    elseif unit == "day" then
        if b.part == "now" then return Tr("aujourd'hui") end
        local s = WeekDay(b.s)
        if b.part == "cut" then s = Tf("%s depuis %s", s, Hour(date("*t", from).hour)) end
        return s
    elseif unit == "week" then
        if b.part == "now" then return Tr("cette semaine") end
        if b.part == "cut" then return Tf("du %s au %s", DM(from), DM(b.e - 1)) end
        return Tf("semaine du %s", DM(b.s))
    end
    if b.part == "now" then return Tr("ce mois-ci") end
    if b.part == "cut" then return Tf("depuis le %s", DM(from)) end
    return MonthName(d.month, true) .. " " .. d.year
end

-- le nom d'une case dans le repère du bas (« Jour le plus cher »)
function Co.Short(b, unit)
    local d = date("*t", b.s)
    if unit == "hour" then return DayName(d.wday) .. " " .. Hour(d.hour) end
    if unit == "day" then return b.part == "now" and Tr("aujourd'hui") or WeekDay(b.s) end
    if unit == "week" then return b.part == "now" and Tr("cette semaine") or Tf("du %s", DM(b.s)) end
    return b.part == "now" and Tr("ce mois-ci") or (MonthName(d.month) .. " " .. d.year)
end

-- la première ligne de chaque journal dans l'archive (avant, rien n'est connu) : celui de l'or, ceux
-- des onglets d'objets (un trou possible compte : le journal a été lu ce jour-là ; l'onglet d'une
-- ligne de l'or vaut false) ; et si la banque a déjà payé une réparation (comptée comme dans le
-- bilan : vérifiée, ou vue par un lecteur de confiance). Les débuts sont relus à chaque changement
-- (des lignes plus vieilles arrivent d'un autre officier, l'archive est rognée) : le parcours
-- s'arrête dès les deux trouvés. Une guilde qui n'a jamais réparé ferait lire toute l'archive :
-- cette recherche-là attend 30 s entre deux fois.
function Co.Starts(guild)
    local ver = GBW.dataVersion .. ":" .. GBW.infoVersion .. ":" .. tostring(GBW.TrustRank())
    local old = Co.starts
    if old and old.guild == guild and old.ver == ver then return old end
    local same = old and old.guild == guild and old.trust == GBW.TrustRank()
    local repaired = same and old.repaired or false
    local search = not repaired and not (same and GetTime() - old.at < 30)
    local E, KT, V = guild.E, GBW.KT, guild.E.v
    local money, item, trusted = nil, nil, {}
    for i = 1, #E.t do
        local info = KT[E.kt[i]]
        local kind = info.kind
        if kind == "gap" then kind = E.tab[i] and "item" or "money" end
        if kind == "money" then
            if not money then money = E.t[i] end
            if search and info.type == "repair" and (V[i] == 2 or (V[i] == 1 and GBW.TrustCounts(guild, i, trusted))) then
                repaired, search = true, false
            end
        elseif kind == "item" and not item then
            item = E.t[i]
        end
        if money and item and not search then break end
    end
    Co.starts = { guild = guild, ver = ver, trust = GBW.TrustRank(), money = money, item = item, repaired = repaired,
        at = (search or not same) and GetTime() or old.at }
    return Co.starts
end

-- si la banque a déjà payé une réparation : dans l'archive, ou sur la période (tout de suite)
function Co.EverRepaired(starts, r)
    return starts.repaired or ((r.gold and r.gold.repairN or 0) > 0)
end

-- La courbe d'une mesure : ses cases (s, e : début et fin ; v : la valeur ; n : combien ; part :
-- "now" en cours, "cut" coupée par le début ; unread : avant l'archive ; gap : un trou possible),
-- l'unité, le début de ce qui est connu (from) et la somme. r.costs est dans l'ordre des heures.
function Co.Buckets(r, measure, period, now, starts)
    local kind = KIND[measure]
    local logStart
    if measure == "rep" or measure == "gold" then logStart = starts.money
    elseif measure == "obj" then logStart = starts.item
    else logStart = math.min(starts.money or math.huge, starts.item or math.huge) end
    if logStart == math.huge then logStart = nil end
    -- les mêmes cases pour les quatre mesures : sur tout l'historique, depuis la plus vieille ligne
    -- de l'archive (une carte qui change ne change pas l'unité)
    local oldest = math.min(starts.money or math.huge, starts.item or math.huge)
    if oldest == math.huge then oldest = nil end
    local first = r.since or oldest or now
    local from = math.max(first, logStart or first)
    local unit = Co.Unit(period, first, now)
    local list = {}
    local s = Co.Floor(first, unit)
    while s <= now and #list < 400 do
        local e = Co.Next(s, unit)
        local b = { s = s, e = e, v = 0, n = 0, est = false }
        b.unread = logStart == nil or e <= logStart
        if not b.unread then
            if e > now then b.part = "now" elseif s < from then b.part = "cut" end
        end
        list[#list + 1] = b
        s = e
    end
    -- les montants, case par case (les deux listes sont dans l'ordre des heures)
    local CT, CK, CV, CN = r.costs.t, r.costs.k, r.costs.v, r.costs.n
    local j, sum = 1, 0
    for i = 1, #CT do
        local k = CK[i]
        if kind == nil or k == kind then
            local t = CT[i]
            while list[j + 1] and t >= list[j + 1].s do j = j + 1 end
            local b = list[j]
            if b and t >= b.s then
                b.v = b.v + CV[i]
                b.n = b.n + ((k == 3) and CN[i] or 1)
                if k == 3 and CV[i] > 0 then b.est = true end       -- (une valeur estimée : « ≈ »)
                sum = sum + CV[i]
            end
        end
    end
    -- les trous possibles du journal de la mesure
    for i, t in ipairs(r.gapT or {}) do
        local item = r.gapItem[i]
        if measure == "total" or (item == (measure == "obj")) then
            for _, b in ipairs(list) do
                if t >= b.s and t < b.e and not b.unread then b.gap = true; break end
            end
        end
    end
    return { list = list, unit = unit, from = from, sum = sum, logStart = logStart }
end

-- le haut de l'échelle : le premier nombre rond au-dessus de la plus haute barre, en po entières,
-- dont la moitié est aussi un nombre entier
function Co.Nice(v)
    local g = v / 10000
    for e = 0, 9 do
        for _, f in ipairs({ 1, 1.2, 1.5, 2, 2.5, 3, 4, 5, 6, 8 }) do
            local x = math.floor(f * 10 ^ e + 0.5)
            if x >= 2 and x % 2 == 0 and x >= g then return x * 10000 end
        end
    end
    return v
end

-- La place des barres, en pixels de l'écran : toutes de la même largeur ; ce qui reste se partage
-- entre les espaces, d'un pixel de plus pour certains (invisible) ; au-delà de 28 pixels, centrées.
-- Rend { x, w } en pixels et le facteur pixels -> unités de l'interface.
function Co.Slots(width, n, scale)
    local px = math.floor(width * scale + 0.0001)
    local gap = (n > 40) and 1 or 2
    local bw = math.floor((px - gap * (n - 1)) / n)
    if bw < 1 then bw, gap = 1, 0 end
    if bw > 28 then bw = 28 end
    local free = px - bw * n
    local slots = {}
    if n == 1 then
        slots[1] = { x = math.floor((px - bw) / 2), w = bw }
        return slots
    end
    -- peu de barres : larges de 28 pixels au plus, à 14 pixels l'une de l'autre au plus, au milieu
    if bw == 28 and math.floor(free / (n - 1)) > 14 then
        local g = 14
        local x = math.floor((px - (bw * n + g * (n - 1))) / 2)
        for i = 1, n do slots[i] = { x = x + (i - 1) * (bw + g), w = bw } end
        return slots
    end
    -- l'espace de chaque intervalle : free réparti au plus juste
    local x = 0
    for i = 1, n do
        slots[i] = { x = x, w = bw }
        if i < n then
            local g = math.floor(free * i / (n - 1)) - math.floor(free * (i - 1) / (n - 1))
            x = x + bw + g
        end
    end
    return slots
end

-- le facteur entre les unités de l'interface et les pixels de l'écran, pour un cadre
local function PixelScale(frame)
    local k = 1
    if PixelUtil and PixelUtil.GetPixelToUIUnitFactor and frame.GetEffectiveScale then
        local f = PixelUtil.GetPixelToUIUnitFactor()
        local s = frame:GetEffectiveScale()
        if f and f > 0 and s and s > 0 then k = s / f end
    end
    return k
end

-- un texte qui passe à la ligne en lignes de même longueur (jamais un mot seul sur la dernière) :
-- le nombre de lignes qu'il lui faut dans room, puis la largeur la plus étroite qui le garde
function Co.Balance(fs, text, room)
    fs:SetText(text)
    fs:SetWidth(2000)
    local one = fs:GetStringHeight() or 0
    local w = fs:GetStringWidth() or 0
    if one <= 0 or w <= room then fs:SetWidth(math.min(room, math.ceil(w) + 4)); return end
    local function lines(width)
        fs:SetWidth(width)
        return math.floor((fs:GetStringHeight() or one) / one + 0.5)
    end
    local n = lines(room)
    local width = math.min(room, math.ceil(w / n))
    while width < room and lines(width) > n do width = math.min(room, width + 4) end
    fs:SetWidth(width)
end

-- ---------------------------------------------------------------------------
-- L'écran
-- ---------------------------------------------------------------------------
-- une carte : un titre, un montant, une petite ligne ; un clic la choisit
function Co.Card(parent, i)
    local c
    if T.dore then
        c = T.StatCard(parent)
        c.pick = W.Rect(c, { 1, 0.82, 0, 0.06 }, "BORDER")
        c.pick:SetPoint("TOPLEFT", 1, -1)
        c.pick:SetPoint("BOTTOMRIGHT", -1, 1)
    else
        c = CreateFrame("Frame", nil, parent)
        c:SetHeight(UI.V.gold.CARD_H)
        if W.Poli() then
            -- (thème Simple poli : la carte arrondie en dégradé, le voile doré de la carte choisie aussi)
            c.bg, c.edge = W.Panel(c, C.panel, C.cardEdge, 8)
            c.pick = W.Sh.Box(c, { r = 8, sub = 1, fill = { C.accent[1], C.accent[2], C.accent[3], 0.09 } }).fill
            c.bg:Shade(W.CARD_TOP, W.CARD_BOTTOM)
        else
            c.bg = W.Rect(c, C.panel)
            c.bg:SetAllPoints()
            c.pick = W.Rect(c, { C.accent[1], C.accent[2], C.accent[3], 0.09 }, "BORDER")
            c.pick:SetAllPoints()
            c.edge = W.Border(c, { C.accent[1], C.accent[2], C.accent[3], 0.5 })
        end
        c.label = W.Text(c, F.tiny, C.faint)
        c.label:SetPoint("TOPLEFT", 12, -10)
        c.label:SetPoint("TOPRIGHT", -10, -10)
        c.value = W.Text(c, F.num, C.text)
        c.value:SetPoint("TOPLEFT", 12, -24)
        c.value:SetPoint("TOPRIGHT", -10, -24)
        c.sub = W.Text(c, F.tiny, C.muted)
        c.sub:SetPoint("TOPLEFT", 12, -49)
        c.sub:SetPoint("TOPRIGHT", -10, -49)
    end
    c.pick:Hide()
    local m = Co.MEASURES[i]
    c.measure = m
    local hit = CreateFrame("Button", nil, c)
    hit:SetAllPoints()
    hit:SetScript("OnClick", function() Co:Pick(m.key) end)
    hit:SetScript("OnEnter", function()
        if T.dore then c.edge:SetColor(T.FRAME_GOLD)
        elseif c.bg.Shade and W.Poli() then c.bg:Shade(W.CARD_HOT_TOP, W.CARD_HOT_BOTTOM)
        else c.bg:SetColorTexture(C.panel[1] + 0.03, C.panel[2] + 0.03, C.panel[3] + 0.035, 1) end
        W.Tip(hit, function(tt)
            tt:SetText(Tr(m.title), 1, 1, 1)
            if c.exact then tt:AddLine(c.exact, 1, 1, 1) end
            tt:AddLine(Tr(m.help), 0.80, 0.82, 0.86, true)
            tt:AddLine(" ")
            tt:AddLine(Tr("Clic : voir sa courbe et trier le tableau par ce montant."), 0.55, 0.58, 0.64, true)
        end, "ANCHOR_BOTTOM")
    end)
    hit:SetScript("OnLeave", function()
        Co:PaintCard(c)
        W.Untip(hit)
    end)
    c.hit = hit
    return c
end

-- la carte choisie : un fond doré léger, un bord doré, un titre doré
function Co:PaintCard(c)
    local on = self.shownMeasure == c.measure.key
    if on then c.pick:Show() else c.pick:Hide() end
    if T.dore then
        c.edge:SetColor(on and T.FRAME_GOLD or T.CARD_EDGE)
        W.Color(c.label, on and T.GOLD or T.GOLD_DIM)
    else
        if c.bg.Shade and W.Poli() then c.bg:Shade(W.CARD_TOP, W.CARD_BOTTOM) else W.Paint(c.bg, C.panel) end
        c.edge:SetColor(on and { C.accent[1], C.accent[2], C.accent[3], 0.5 } or C.cardEdge)
        W.Color(c.label, on and C.accent or C.faint)
    end
end

-- une ligne du tableau
function Co.Make(row)
    row.name = W.Text(row, F.body, C.text)
    row.rep = W.Text(row, F.body, C.text, "RIGHT")
    row.gold = W.Text(row, F.body, C.text, "RIGHT")
    row.obj = W.Text(row, F.body, C.text, "RIGHT")
    row.total = W.Text(row, F.body, C.text, "RIGHT")
    row.part = W.Text(row, F.small, C.muted, "RIGHT")
    row:SetScript("OnEnter", Co.Enter)
    row:SetScript("OnLeave", function(self) self.hl:Hide(); W.Untip(self) end)
    row:SetScript("OnClick", function(self) if self.datum then UI:Open("profile", self.datum.m.key) end end)
    if Co.pos then UI.PlaceCells(row, Co.COLS, Co.pos, T.LEFT) end
end

function Co.Fill(row, x)
    local m = x.m
    row.name:SetText(GBW.HasAddon(UI.guild, m.key) and (m.name .. ADDON_MARK) or m.name)
    W.Color(row.name, UI.ClassColor(m.class))
    -- une case vide là où il n'y a rien
    row.rep:SetText(x.rep > 0 and Coin(x.rep) or "")
    row.gold:SetText(x.gold > 0 and Coin(x.gold) or "")
    row.obj:SetText(x.obj > 0 and Coin(x.obj) or (x.unknown and "?" or ""))
    row.total:SetText(x.total > 0 and Coin(x.total) or "?")
    row.part:SetText(Co.Pct(Co.all > 0 and x.total / Co.all * 100 or 0))
end

-- la bulle d'un joueur : l'or au cuivre près ; ce qui compte des objets, estimé, à l'argent près (≈)
function Co.Enter(row)
    row.hl:Show()
    local x = row.datum
    if not x then return end
    local m = x.m
    W.Tip(row, function(tt)
        local c = UI.ClassColor(m.class)
        tt:SetText(m.name, c[1], c[2], c[3])
        if m.left then tt:AddLine(Tf("Parti le %s", W.Date("%d/%m", m.left)), C.red[1], C.red[2], C.red[3])
        elseif m.rank then tt:AddLine(m.rank, 0.6, 0.62, 0.68) end
        tt:AddLine(" ")
        local function line(label, value) tt:AddDoubleLine(Tr(label), value, 0.8, 0.82, 0.86, 1, 1, 1) end
        if x.rep > 0 then
            line("Réparations", W.Money(x.rep) .. "  (" .. Times(m.repairN) .. ")")
            if m.repairN > 1 then line("Plus grosse réparation", W.Money(m.repairMax)) end
            if m.repairLast > 0 then line("Dernière réparation", W.Ago(m.repairLast, UI.now)) end
        end
        if x.gold > 0 then line("Or retiré", W.Money(x.gold) .. "  (" .. W.Plural(m.goldOutN, "retrait", "retraits") .. ")") end
        if x.obj > 0 then line("Objets pris", "≈ " .. Coin(x.obj) .. "  (" .. W.Plural(m.outItems, "objet", "objets") .. ")")
        elseif x.unknown then
            line("Objets pris", Tr("valeur pas encore connue") .. "  (" .. W.Plural(m.outItems, "objet", "objets") .. ")")
        end
        local share = Tf("%s du total", Co.Pct(Co.all > 0 and x.total / Co.all * 100 or 0))
        line("Coût total", (x.obj > 0 and ("≈ " .. Coin(x.total)) or W.Money(x.total)) .. "  (" .. share .. ")")
        local given = m.inGold + m.inObj
        if given <= 0 then line("Donné à la banque", Tr("rien"))
        elseif m.inObj > 0 then line("Donné à la banque", "≈ " .. Coin(given))
        else line("Donné à la banque", W.Money(given)) end
        tt:AddLine(" ")
        tt:AddLine(Tr("Clic : ouvrir la fiche."), 0.55, 0.58, 0.64)
    end, "ANCHOR_CURSOR")
end

-- une barre de la courbe : sa colonne se survole jusqu'au milieu des espaces voisins (rien ne
-- clignote en passant d'une barre à l'autre), la barre pousse du bas
function Co.Bar(host)
    local b = CreateFrame("Button", nil, host)
    if W.Poli() then
        -- (thème Simple poli : une barre au haut arrondi ; le reste du code la place et la peint comme une texture)
        local bar = CreateFrame("Frame", nil, b)
        bar:SetHeight(1)
        local fill = W.Sh.Box(bar, { r = 2, corners = "top", layer = "ARTWORK", sub = 1, fill = C.accent }).fill
        function bar:SetColorTexture(r, g, bb, a) fill:SetColorTexture(r, g, bb, a) end
        b.fill = bar
    else
        b.fill = W.Rect(b, C.accent, "ARTWORK", 1)
        b.fill:SetHeight(1)
    end
    b.dot = T.Disc(b, 5, GAP_COLOR, "OVERLAY")
    b.dot:Hide()
    b.cur, b.wait = 0, 0
    b:SetScript("OnEnter", function(self) Co:Hover(self.index) end)
    b:SetScript("OnLeave", function(self) if Co.hb == self.index then Co:Hover(nil) end end)
    return b
end

function Co:Build(parent)
    local root = CreateFrame("Frame", nil, parent)
    root:SetAllPoints()
    root:Hide()
    self.root = root
    local PAD = UI.PAD
    local cardH = T.dore and T.CARD_H or UI.V.gold.CARD_H
    self.cardTop = T.dore and T.TOOLS_H or 12
    self.cards = {}
    for i = 1, #Co.MEASURES do self.cards[i] = Co.Card(root, i) end

    -- combien de joueurs (thème Doré : dans la bande des outils, après la recherche)
    local line = T.dore and -T.TOOLS_H / 2 or -(12 + cardH + 19)
    self.summary = W.Text(root, F.body, C.text)
    self.summary:SetPoint("LEFT", root, "TOPLEFT", T.dore and (T.TOOL_X + 6) or PAD, line)
    self.hint = W.Text(root, F.small, C.faint)
    self.hint:SetPoint("LEFT", self.summary, "RIGHT", 12, 0)
    W.Label(self.hint, "clic sur une carte pour changer la courbe et le tri")

    -- le tableau
    local top = T.dore and -(T.TOOLS_H + cardH + 8) or (line - 17)
    if T.dore then
        self.well = T.Well(root)
        self.well:SetPoint("TOPLEFT", PAD, top)
        self.well:SetPoint("BOTTOMRIGHT", -(PAD + Co.PANEL_W + 12), 0)
        self.host = self.well
    else
        self.host = CreateFrame("Frame", nil, root)
        self.host:SetPoint("TOPLEFT", PAD, top)
        self.host:SetPoint("BOTTOMRIGHT", -(PAD + Co.PANEL_W + 14), 8)
    end
    self.header = UI.Header(self.host, Co.COLS, function(field)
        local now = self:SortKey()
        if now == field then Co.desc = not Co.desc
        else Co.desc = (field ~= "name") end
        Co.sort = field
        Co.key = nil
        UI:Refresh()
    end)
    self.list = W.List(self.host, 28, Co.Make, Co.Fill)
    if T.dore then
        T.InWell(self.well, self.header, self.list)
    else
        self.header:SetPoint("TOPLEFT", 0, 0)
        self.header:SetPoint("TOPRIGHT", 0, 0)
        self.list:SetPoint("TOPLEFT", self.header, "BOTTOMLEFT", 0, -2)
        self.list:SetPoint("BOTTOMRIGHT", 0, 0)
        W.Backdrop(self.host, self.header, self.list)
    end
    self.empty = W.Text(self.host, F.body, T.EMPTY, "CENTER")
    self.empty:SetPoint("CENTER", self.list, "CENTER", 0, 0)
    self.empty:SetPoint("LEFT", self.list, "LEFT", 20, 0)
    self.empty:SetPoint("RIGHT", self.list, "RIGHT", -20, 0)

    -- la courbe
    local panel
    if T.dore then
        panel = T.Well(root)
        panel:SetPoint("TOPRIGHT", -PAD, top)
        panel:SetPoint("BOTTOMRIGHT", -PAD, 0)
    else
        panel = CreateFrame("Frame", nil, root)
        panel.bg, panel.edge = W.Panel(panel, C.panel, C.cardEdge, 8)
        if W.Poli() then panel.bg:Shade(W.CARD_TOP, W.CARD_BOTTOM) end
        panel:SetPoint("TOPRIGHT", -PAD, top)
        panel:SetPoint("BOTTOMRIGHT", -PAD, 8)
    end
    panel:SetWidth(Co.PANEL_W)
    self.panel = panel
    self.title = W.Text(panel, T.dore and F.label or F.tiny, T.dore and T.GOLD_DIM or C.faint)
    self.title:SetPoint("TOPLEFT", 12, -11)
    self.legend = CreateFrame("Frame", nil, panel)
    self.legend:SetSize(90, 14)
    self.legend:SetPoint("TOPRIGHT", -12, -10)
    self.legend.text = W.Text(self.legend, F.tiny, C.muted, "RIGHT")
    self.legend.text:SetPoint("RIGHT", 0, 0)
    W.Label(self.legend.text, "trou possible")
    self.legend.dot = T.Disc(self.legend, 5, GAP_COLOR, "OVERLAY")
    self.legend.dot:SetPoint("RIGHT", self.legend.text, "LEFT", -5, 0)
    self.legend:EnableMouse(true)
    self.legend:SetScript("OnEnter", function(f)
        W.Tip(f, { "Trou possible", "Le journal de la banque a pu perdre des lignes juste avant ce point, entre deux lectures de l'addon : les montants juste avant peuvent être plus hauts." }, "ANCHOR_TOP")
    end)
    self.legend:SetScript("OnLeave", function(f) W.Untip(f) end)
    self.title:SetPoint("RIGHT", self.legend, "LEFT", -8, 0)
    self.read = W.Text(panel, F.small, C.muted)
    self.read:SetPoint("TOPLEFT", 12, -30)
    self.read:SetPoint("TOPRIGHT", -12, -30)
    self.read:SetWordWrap(false)

    -- le bas du panneau : deux repères sous un filet, les dates au-dessus
    local factH = T.dore and 22 or 20
    self.facts = {}
    for k = 2, 1, -1 do
        local f = CreateFrame("Frame", nil, panel)
        f:SetHeight(factH)
        f:SetPoint("BOTTOMLEFT", 12, 8 + (2 - k) * factH)
        f:SetPoint("BOTTOMRIGHT", -12, 8 + (2 - k) * factH)
        f.label = W.Text(f, F.small, C.muted)
        f.label:SetPoint("LEFT", 0, 0)
        f.value = W.Text(f, F.small, C.text, "RIGHT")
        f.value:SetPoint("RIGHT", 0, 0)
        f.value:SetPoint("LEFT", f.label, "RIGHT", 10, 0)
        f.value:SetWordWrap(false)
        self.facts[k] = f
    end
    self.rule = W.Line(panel, T.dore and T.WELL_EDGE or C.line)
    self.rule:SetPoint("BOTTOMLEFT", 12, 8 + 2 * factH + 8)
    self.rule:SetPoint("BOTTOMRIGHT", -12, 8 + 2 * factH + 8)
    self.ticksHost = CreateFrame("Frame", nil, panel)
    self.ticksHost:SetHeight(12)
    self.ticksHost:SetPoint("BOTTOMLEFT", 12, 8 + 2 * factH + 8 + 1 + 8)
    self.ticksHost:SetPoint("BOTTOMRIGHT", -12, 8 + 2 * factH + 8 + 1 + 8)
    self.ticks = {}
    self.chart = CreateFrame("Frame", nil, panel)
    self.chart:SetPoint("TOPLEFT", 12, -52)
    self.chart:SetPoint("BOTTOMRIGHT", self.ticksHost, "TOPRIGHT", 0, 4)
    -- la zone de tracé : sous la place du chiffre du haut de l'échelle
    self.plot = CreateFrame("Frame", nil, self.chart)
    self.plot:SetPoint("TOPLEFT", 0, -14)
    self.plot:SetPoint("BOTTOMRIGHT", 0, 0)
    local lineC = T.dore and { 1, 1, 1, 0.05 } or { 1, 1, 1, 0.045 }
    self.gridTop = W.Line(self.plot, lineC)
    self.gridTop:SetPoint("TOPLEFT")
    self.gridTop:SetPoint("TOPRIGHT")
    self.gridMid = W.Line(self.plot, lineC)
    self.base = W.Line(self.plot, T.dore and { 1, 1, 1, 0.16 } or { 1, 1, 1, 0.14 }, "ARTWORK")
    self.base:SetPoint("BOTTOMLEFT")
    self.base:SetPoint("BOTTOMRIGHT")
    self.topLabel = W.Text(self.chart, F.tiny, C.faint)
    self.topLabel:SetPoint("BOTTOMLEFT", self.plot, "TOPLEFT", 0, 2)
    self.unread = CreateFrame("Frame", nil, self.plot)
    self.unread.bg = W.Panel(self.unread, { 1, 1, 1, 0.035 }, nil, 4)
    self.unread.text = W.Text(self.unread, F.tiny, C.faint, "CENTER")
    self.unread.text:SetPoint("CENTER", 0, 0)
    W.Label(self.unread.text, "pas d'archive")
    self.unread:Hide()
    self.bars = {}
    -- rien à dessiner : un message au milieu du panneau
    self.msg = W.Text(panel, F.body, C.text, "CENTER")
    self.msg:SetWordWrap(true)
    self.msg2 = W.Text(panel, F.small, C.muted, "CENTER")
    self.msg2:SetPoint("TOP", self.msg, "BOTTOM", 0, -6)
    self.msg2:SetWordWrap(true)

    root:SetScript("OnShow", function()
        local back = Co.hiddenAt and GetTime() - Co.hiddenAt < 8
        Co.openAt = (not back) and GetTime() or nil
        Co.grow = not back
        Co.key = nil
        if back then for i, c in ipairs(Co.cards) do Co:PlaceCard(c, i) end end
        Co.hb, Co.relang = nil, nil
        if back and Co.curve then Co:PlaceBars(); Co:PaintBars(); Co:WriteRead() end
        Co:Animate()
    end)
    root:SetScript("OnHide", function()
        root:SetScript("OnUpdate", nil)
        Co.hiddenAt = GetTime()
        Co.hb = nil
    end)
end

-- la colonne du tri : celle choisie, sinon celle de la carte
function Co:SortKey()
    return self.sort or self.shownMeasure or "rep"
end

local scaleEvents = CreateFrame("Frame")
scaleEvents:RegisterEvent("UI_SCALE_CHANGED")
scaleEvents:RegisterEvent("DISPLAY_SIZE_CHANGED")
scaleEvents:SetScript("OnEvent", function()
    if Co.root and Co.root:IsVisible() then Co:PlaceBars() end
end)

function Co:Pick(key)
    if self.shownMeasure == key then
        if self.sort == nil and self.desc then return end
        self.sort, self.desc, self.key = nil, true, nil
        UI:Refresh()
        return
    end
    self.measure = key
    self.sort = nil
    self.desc = true
    self.grow = true
    self.key = nil
    UI:Refresh()
end

function Co:Layout()
    local PAD = UI.PAD
    local n = #self.cards
    local total = (self.root:GetWidth() or 0) - 2 * PAD
    if total < 300 then total = 860 - 2 * PAD end
    local cw = math.floor((total - (n - 1) * 8) / n)
    for i, c in ipairs(self.cards) do
        c.x = PAD + (i - 1) * (cw + 8)
        c:SetWidth(i < n and cw or (total - (n - 1) * (cw + 8)))
        self:PlaceCard(c, i)
    end
    Co.pos = UI.ColumnPos(Co.COLS, (self.list:GetWidth() or 480) - T.EDGE)
    self.header:Place(Co.pos, T.LEFT)
    for _, row in ipairs(self.list.rows) do UI.PlaceCells(row, Co.COLS, Co.pos, T.LEFT) end
    self:FitHint()
    if self.curve then self:PlaceBars() end
end

-- l'aide après le compte des joueurs : seulement si elle tient en entier
function Co:FitHint()
    if not self.hintWanted then self.hint:Hide(); return end
    local room = (self.root:GetWidth() or 0) - UI.PAD - ((T.dore and (T.TOOL_X + 6)) or UI.PAD)
    local need = (self.summary:GetStringWidth() or 0) + 12 + (self.hint:GetStringWidth() or 0)
    if need <= room then self.hint:Show() else self.hint:Hide() end
end

-- une carte à son instant de l'ouverture : elle monte de 7 pixels en apparaissant
function Co:PlaceCard(c, i)
    local k = 1
    if self.openAt then k = Clamp((GetTime() - self.openAt - (i - 1) * 0.045) / Co.OPEN_T) end
    local e = Ease(k)
    c:ClearAllPoints()
    c:SetPoint("TOPLEFT", c.x or 0, -(self.cardTop + 7 * (1 - e)))
    c:SetAlpha(e)
end

-- les barres à leur place, au pixel près ; leur hauteur suit leur animation (cur, de 0 à 1)
function Co:PlaceBars()
    local cv = self.curve
    if not cv or cv.message then return end
    local plot = self.plot
    local scale = PixelScale(plot)
    local width = plot:GetWidth() or 240
    local height = plot:GetHeight() or 120
    local pxH = math.floor(height * scale + 0.0001)
    local slots = Co.Slots(width, #cv.list, scale)
    self.slots = slots
    local n = #cv.list
    local px = math.floor(width * scale + 0.0001)
    for i, b in ipairs(cv.list) do
        local bar = self.bars[i]
        local sl = slots[i]
        -- la colonne survolée : du milieu de l'espace d'avant au milieu de l'espace d'après
        local left = (i == 1) and 0 or (sl.x - math.floor((sl.x - (slots[i - 1].x + slots[i - 1].w)) / 2))
        local right = (i == n) and px or (slots[i + 1].x - math.ceil((slots[i + 1].x - (sl.x + sl.w)) / 2))
        bar:ClearAllPoints()
        bar:SetPoint("TOPLEFT", plot, "TOPLEFT", left / scale, 0)
        bar:SetPoint("BOTTOMLEFT", plot, "BOTTOMLEFT", left / scale, 0)
        bar:SetWidth(math.max(1, right - left) / scale)
        local h = 0
        if b.v > 0 and cv.top > 0 then h = math.max(2, math.floor(b.v / cv.top * pxH + 0.5)) end
        h = math.floor(h * bar.cur + 0.5)
        bar.fill:ClearAllPoints()
        bar.fill:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", (sl.x - left) / scale, 0)
        bar.fill:SetWidth(sl.w / scale)
        if h > 0 then bar.fill:SetHeight(h / scale); bar.fill:Show() else bar.fill:Hide() end
        if bar.gap then
            bar.dot:ClearAllPoints()
            bar.dot:SetPoint("BOTTOM", bar, "BOTTOMLEFT", (sl.x - left + sl.w / 2) / scale, (h + 4) / scale)
        end
    end
    -- la zone d'avant l'archive, jusqu'au milieu de l'espace avant la première case connue
    local first = cv.firstRead
    if first and first > 1 and not cv.message then
        local x = slots[first].x - math.floor((slots[first].x - (slots[first - 1].x + slots[first - 1].w)) / 2)
        self.unread:ClearAllPoints()
        self.unread:SetPoint("TOPLEFT", plot, "TOPLEFT", 0, 0)
        self.unread:SetPoint("BOTTOMLEFT", plot, "BOTTOMLEFT", 0, 0)
        self.unread:SetWidth(math.max(1, x) / scale)
        if x / scale >= (self.unread.text:GetStringWidth() or 60) + 16 then self.unread.text:Show() else self.unread.text:Hide() end
        self.unread:Show()
    else
        self.unread:Hide()
    end
    self.gridMid:ClearAllPoints()
    self.gridMid:SetPoint("LEFT", plot, "TOPLEFT", 0, -math.floor(pxH / 2) / scale)
    self.gridMid:SetPoint("RIGHT", plot, "TOPRIGHT", 0, -math.floor(pxH / 2) / scale)
    self:PlaceTicks()
end

-- les dates sous la courbe : à leur barre, jamais l'une sur l'autre ni hors du cadre
function Co:PlaceTicks()
    local cv, slots = self.curve, self.slots
    local scale = PixelScale(self.plot)
    local width = self.plot:GetWidth() or 240
    local used, lastRight = 0, -1e9
    for _, i in ipairs(cv.ticks or {}) do
        local fs = self.ticks[used + 1]
        if not fs then
            fs = W.Text(self.ticksHost, F.tiny, C.faint, "CENTER")
            self.ticks[used + 1] = fs
        end
        fs:SetWidth(0)
        fs:SetText(cv.tickText[i])
        local w = math.ceil((fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth()) or fs:GetStringWidth() or 20)
        local cx = (slots[i].x + slots[i].w / 2) / scale
        local left = math.floor(math.max(0, math.min(width - w, cx - w / 2)))
        if left >= lastRight + 6 then
            used = used + 1
            fs:ClearAllPoints()
            fs:SetPoint("TOPLEFT", self.ticksHost, "TOPLEFT", left, 0)
            fs:SetWidth(w + 2)
            fs:Show()
            lastRight = left + w
        end
    end
    for k = used + 1, #self.ticks do self.ticks[k]:Hide() end
end

-- la couleur de chaque barre : la survolée plus claire, les autres un peu effacées ; une case
-- incomplète plus pâle
function Co:PaintBars()
    local cv = self.curve
    if not cv or cv.message then return end
    local base = T.dore and T.GOLD_DIM or C.accent
    local hot = T.dore and T.GOLD_HOT or { 1, 0.88, 0.54, 1 }
    for i, b in ipairs(cv.list) do
        local bar = self.bars[i]
        local a = (b.part and 0.45 or 1) * ((self.hb and self.hb ~= i) and 0.5 or 1)
        local c = (self.hb == i) and hot or base
        bar.fill:SetColorTexture(c[1], c[2], c[3], a)
    end
end

-- la ligne du dessus : la case survolée, sinon la moyenne
function Co:Hover(i)
    self.hb = i
    self:PaintBars()
    self:WriteRead()
end

function Co:WriteRead()
    local cv = self.curve
    if not cv or cv.message then self.read:SetText(""); return end
    local mute, text = W.Hex(C.muted), W.Hex(T.dore and T.WHITE or C.text)
    local b = self.hb and cv.list[self.hb]
    local s
    if b and b.unread then
        s = mute .. Tf("%s : pas d'archive", Co.Label(b, cv.unit, cv.from)) .. "|r"
    elseif b then
        s = mute .. Tf("%s :", Co.Label(b, cv.unit, cv.from)) .. "|r "
        if b.v > 0 then
            s = s .. text .. Co.About(b.est) .. Coin(b.v) .. "|r"
            if cv.count then s = s .. mute .. ", " .. cv.count(b.n) .. "|r" end
        elseif b.n > 0 and cv.count then
            s = s .. mute .. cv.count(b.n) .. ", " .. Tr("valeur pas encore connue") .. "|r"
        else
            s = s .. mute .. Tr("rien") .. "|r"
        end
    else
        local units = math.max(1, (cv.now - cv.from) / Co.UNIT_SECS[cv.unit])
        if cv.sum > 0 then
            s = text .. Co.About(cv.est) .. Coin(cv.sum / units) .. "|r" .. mute .. " " .. Tr(Co.UNIT_AVG[cv.unit]) .. "|r"
        else
            s = ""
        end
    end
    self.read:SetText(s)
end

-- un pas d'animation ; rend vrai tant que quelque chose bouge encore
function Co:Step(dt)
    local now = GetTime()
    local moving = false
    if self.openAt then
        for i, c in ipairs(self.cards) do self:PlaceCard(c, i) end
        if now - self.openAt > (#self.cards - 1) * 0.045 + Co.OPEN_T then self.openAt = nil else moving = true end
    end
    local cv = self.curve
    if cv and not cv.message then
        local changed = false
        for i = 1, #cv.list do
            local bar = self.bars[i]
            if bar.cur < 1 then
                if bar.wait > 0 then
                    bar.wait = bar.wait - dt
                else
                    bar.t = (bar.t or 0) + dt
                    bar.cur = Ease(Clamp(bar.t / Co.GROW_T))
                end
                changed, moving = true, true
            end
        end
        if changed then self:PlaceBars() end
    end
    return moving
end

function Co:Animate()
    local root = self.root
    if root:GetScript("OnUpdate") then return end
    root:SetScript("OnUpdate", function(_, dt)
        if not Co:Step(math.min(dt or 0.016, 0.05)) then root:SetScript("OnUpdate", nil) end
    end)
end

-- les dates sous la courbe : les barres qui en portent une, et leur texte
local function Ticks(cv)
    local list, unit = cv.list, cv.unit
    local idx, text = {}, {}
    local n = #list
    local every = 1
    if unit == "week" or unit == "month" then every = math.max(1, math.ceil(n / 6)) end
    for i, b in ipairs(list) do
        local d = date("*t", b.s)
        local show
        if unit == "hour" then show = d.hour % 6 == 0
        elseif unit == "day" then show = (n <= 8) or d.wday == 2
        else show = (n - i) % every == 0 end
        if show then
            idx[#idx + 1] = i
            if unit == "hour" then text[i] = Hour(d.hour)
            elseif unit == "day" then text[i] = (n <= 8) and DayName(d.wday) or DM(b.s)
            elseif unit == "week" then text[i] = DM(b.s)
            -- (« déc. 26 » ; en anglais « Dec '26 »)
            elseif n > 12 then text[i] = MonthName(d.month) .. (EN() and " '" or " ") .. string.format("%02d", d.year % 100)
            else text[i] = MonthName(d.month) end
        end
    end
    cv.ticks, cv.tickText = idx, text
end

function Co:Refresh(guild, r)
    if not guild or not r then
        for _, c in ipairs(self.cards) do c:Hide() end
        self.summary:SetText(guild and Tr("Calcul en cours...") or "")
        self.hintWanted = false
        self:FitHint()
        self.list:SetData({})
        self.empty:SetText(guild and "" or Tr("Tu n'es pas dans une guilde."))
        self.empty:Show()
        self.curve, self.curveKey = nil, nil
        self:ShowCurve(false)
        self.msg:SetText(""); self.msg2:SetText("")
        self.title:SetText("")
        self.legend:Hide()
        self.read:SetText("")
        for _, f in ipairs(self.facts) do f:Hide() end
        self.key = nil
        return
    end
    local now = UI.now or GetServerTime()
    local period = UI.S.period
    if self.lastPeriod ~= period then self.grow = true end
    self.lastPeriod = period
    -- une guilde qui ne paie jamais de réparations s'ouvre sur le coût total
    local starts = Co.Starts(guild)
    local everRepaired = Co.EverRepaired(starts, r)
    local measure = self.measure or (everRepaired and "rep" or "total")
    self.shownMeasure = measure
    local q = UI.S.search or ""
    local sortKey = self:SortKey()
    local key = tostring(r) .. "|" .. measure .. "|" .. q .. "|" .. sortKey .. "|" .. tostring(self.desc)
        .. "|" .. math.floor(now / 60)
    if self.key == key then return end
    self.key = key

    -- ce que chacun a coûté
    local people, sums = {}, { rep = 0, gold = 0, obj = 0, repN = 0, goldN = 0, objN = 0 }
    for _, m in ipairs(r.list) do
        local x = { m = m, rep = m.repair, gold = m.outGold, obj = m.outObj or (m.outV - m.outGold) }
        x.total = x.rep + x.gold + x.obj
        x.unknown = x.obj <= 0 and (m.outItems or 0) > 0
        if x.total > 0 or x.unknown then
            people[#people + 1] = x
            sums.rep, sums.gold, sums.obj = sums.rep + x.rep, sums.gold + x.gold, sums.obj + x.obj
            if x.rep > 0 then sums.repN = sums.repN + 1 end
            if x.gold > 0 then sums.goldN = sums.goldN + 1 end
        end
        sums.objN = sums.objN + (m.outItems or 0)
    end
    sums.total = sums.rep + sums.gold + sums.obj
    Co.all = sums.total
    local g = r.gold or {}

    -- les cartes
    local subs = {
        rep = (g.repairN or 0) > 0 and (Times(g.repairN) .. ", " .. W.Plural(sums.repN, "joueur", "joueurs")) or Tr("aucune réparation"),
        gold = (g.outN or 0) > 0 and (W.Plural(g.outN, "retrait", "retraits") .. ", " .. W.Plural(sums.goldN, "joueur", "joueurs"))
            or Tr("aucun retrait"),
        obj = sums.objN > 0 and (W.Plural(sums.objN, "objet", "objets") .. ", "
            .. Tr((sums.obj > 0) and "valeur estimée" or "valeur pas encore connue")) or Tr("aucun objet pris"),
        total = #people > 0 and W.Plural(#people, "joueur", "joueurs") or Tr("aucun coût"),
    }
    for i, mdef in ipairs(Co.MEASURES) do
        local c = self.cards[i]
        c:Show()
        local v = sums[mdef.key]
        local title = Tr(mdef.title)
        c.label:SetText(T.dore and title or W.Upper(title))
        c.value:SetText(v > 0 and Coin(v) or "0")
        W.Color(c.value, v > 0 and (T.dore and T.WHITE or C.text) or C.faint)
        c.sub:SetText(subs[mdef.key])
        c.exact = v > 0 and ((mdef.key == "obj" or (mdef.key == "total" and sums.obj > 0)) and ("≈ " .. Coin(v)) or W.Money(v)) or nil
        self:PaintCard(c)
    end

    -- le compte des joueurs
    local rows = {}
    for _, x in ipairs(people) do
        if q == "" or W.Fold(x.m.name):find(q, 1, true) or W.Fold(x.m.key):find(q, 1, true) then rows[#rows + 1] = x end
    end
    if #people == 0 then
        self.summary:SetText("")
    elseif q ~= "" then
        -- (« 3 joueurs sur 12 » ; en anglais « 3 of 12 players » : le mot s'accorde avec le total)
        local one = W.One(EN() and #people or #rows)
        self.summary:SetText(Tf(one and "%s joueur sur %s" or "%s joueurs sur %s", W.Group(#rows), W.Group(#people)))
    elseif #people == 1 then
        self.summary:SetText(Tr("Le seul joueur qui a coûté à la guilde"))
    else
        self.summary:SetText(Tf("Les %s joueurs qui ont coûté à la guilde", W.Group(#people)))
    end
    self.hintWanted = #people > 0 and q == ""
    self:FitHint()

    -- le tableau : la mesure choisie d'abord ; à égalité, le coût total, puis le nom
    local field = (sortKey == "part") and "total" or sortKey
    local desc = self.desc
    table.sort(rows, function(a, b)
        if field == "name" then
            local x, y = GBW.WhoLabel(a.m.name):lower(), GBW.WhoLabel(b.m.name):lower()
            if x ~= y then if desc then return x > y end return x < y end
        else
            local x, y = a[field], b[field]
            if x ~= y then if desc then return x > y end return x < y end
        end
        if a.total ~= b.total then return a.total > b.total end
        return a.m.key < b.m.key
    end)
    self.header:Mark(sortKey, desc)
    local view = measure .. "|" .. q .. "|" .. sortKey .. "|" .. tostring(desc)
    self.list:SetData(rows, view == self.listView)
    self.listView = view
    if #rows == 0 then
        self.empty:SetText(Tr((#people > 0) and "Aucun joueur ne correspond à la recherche." or "Aucun coût sur cette période."))
        self.empty:Show()
    else
        self.empty:Hide()
    end

    -- la courbe
    local curveKey = tostring(r) .. "|" .. measure .. "|" .. period .. "|" .. math.floor(now / 60) .. "|" .. tostring(everRepaired)
    if self.curveKey ~= curveKey or self.grow then
        self.curveKey = curveKey
        self:Curve(r, measure, period, now, starts, everRepaired)
    end
end

-- montre ou cache ce qui dessine la courbe
function Co:ShowCurve(on)
    local parts = { self.chart, self.ticksHost, self.rule }
    for _, p in ipairs(parts) do if on then p:Show() else p:Hide() end end
end

function Co:Curve(r, measure, period, now, starts, everRepaired)
    local grow = self.grow
    self.grow = false
    local mdef
    for _, d in ipairs(Co.MEASURES) do if d.key == measure then mdef = d end end
    local cv = Co.Buckets(r, measure, period, now, starts)
    cv.now = now
    local unit = cv.unit
    local title = Tf(Co.UNIT_TITLE[unit], Tr(mdef.title))
    self.title:SetText(T.dore and title or W.Upper(title))
    local peak = 0
    for _, b in ipairs(cv.list) do if b.v > peak then peak = b.v end end
    cv.top = peak > 0 and Co.Nice(peak) or 0
    local counts = {
        rep = Times,
        gold = function(n) return W.Plural(n, "retrait", "retraits") end,
        obj = function(n) return W.Plural(n, "objet", "objets") end,
    }
    cv.count = counts[measure]
    cv.firstRead = nil
    for i, b in ipairs(cv.list) do if not b.unread then cv.firstRead = i; break end end
    cv.est = false
    for _, b in ipairs(cv.list) do if b.est then cv.est = true end end
    -- rien à dessiner : le message seul
    if measure == "rep" and not everRepaired then
        cv.message = Tr("Aucune réparation payée par la banque pour l'instant.")
        cv.message2 = Tr("Si la guilde autorise ses membres à réparer avec la banque, elles s'afficheront ici.")
    elseif not cv.firstRead then
        cv.message = Tr("Pas encore d'archive sur cette période.")
    elseif peak <= 0 and (measure == "obj" or measure == "total") and Co.Counted(cv) then
        cv.message = Tr("La valeur de ces objets n'est pas encore connue : le jeu les charge.")
    elseif peak <= 0 then
        cv.message = (cv.firstRead > 1) and Tf(mdef.since, DM(cv.from)) or Tr(mdef.none)
    end
    local old = self.curve
    self.curve = cv
    -- (la barre survolée le reste si la souris y est encore ; la courbe refaite pour la langue a les
    -- mêmes barres : celle survolée le reste)
    local hb, relang = self.hb, self.relang
    self.relang = nil
    local hovered = hb and not cv.message and hb <= #cv.list and self.bars[hb] and self.bars[hb]:IsShown()
        and (relang or (self.bars[hb].IsMouseOver and self.bars[hb]:IsMouseOver()))
    self.hb = hovered and hb or nil
    if cv.message then
        self:ShowCurve(false)
        self.legend:Hide()
        for _, f in ipairs(self.facts) do f:Hide() end
        local room = Co.PANEL_W - 32
        Co.Balance(self.msg, cv.message, room)
        Co.Balance(self.msg2, cv.message2 or "", room)
        -- une ligne seule au milieu ; deux messages, le premier juste au-dessus du milieu
        self.msg:ClearAllPoints()
        if cv.message2 then self.msg:SetPoint("BOTTOM", self.panel, "CENTER", 0, 2)
        else self.msg:SetPoint("CENTER", self.panel, "CENTER", 0, 0) end
        self.read:SetText("")
        return
    end
    self.msg:SetText(""); self.msg2:SetText("")
    self:ShowCurve(true)
    self.topLabel:SetText(W.Money(cv.top, true))
    -- les barres : de zéro à l'ouverture et quand la mesure ou la période change ; sinon (des
    -- lignes arrivées) chacune garde où elle en est, une nouvelle case est posée tout de suite
    local had = (old and not old.message) and #old.list or 0
    for i = #self.bars + 1, #cv.list do self.bars[i] = Co.Bar(self.plot) end
    local hasGap = false
    for i, b in ipairs(cv.list) do
        local bar = self.bars[i]
        bar.index = i
        bar.gap = b.gap
        if b.gap then bar.dot:Show(); hasGap = true else bar.dot:Hide() end
        if grow then
            bar.cur, bar.t = 0, 0
            bar.wait = (#cv.list > 1 and (i - 1) / (#cv.list - 1) or 0) * Co.GROW_LAG + (self.openAt and 0.1 or 0)
        elseif i > had then
            bar.cur, bar.wait = 1, 0
        end
        bar:Show()
    end
    for i = #cv.list + 1, #self.bars do self.bars[i]:Hide() end
    if hasGap then self.legend:Show() else self.legend:Hide() end
    Ticks(cv)

    -- deux repères : le plus gros montant (ou la part des réparations), la case la plus chère
    local best
    for i, b in ipairs(cv.list) do if not best or b.v > cv.list[best].v then best = i end end
    local f1, f2 = self.facts[1], self.facts[2]
    if measure == "total" then
        f1.label:SetText(Tr("Part des réparations"))
        local rep = 0
        for i = 1, #r.costs.t do if r.costs.k[i] == 1 then rep = rep + r.costs.v[i] end end
        f1.value:SetText(Co.Pct(cv.sum > 0 and rep / cv.sum * 100 or 0))
    else
        local k = KIND[measure]
        f1.label:SetText(Tr(({ "Plus grosse réparation", "Plus gros retrait", "Plus grosse prise" })[k]))
        local big = r.biggest and r.biggest[k]
        if big then
            local info = UI.guild and UI.guild.members[big.key]
            local c = UI.ClassColor(info and info.c)
            f1.value:SetText(Co.About(k == 3) .. Coin(big.v) .. "|r, " .. W.Hex(c) .. GBW.Short(big.key) .. "|r")
        else
            f1.value:SetText("")
        end
    end
    local unitBest = ({ hour = "Heure la plus chère", day = "Jour le plus cher", week = "Semaine la plus chère", month = "Mois le plus cher" })[unit]
    f2.label:SetText(Tr(unitBest))
    f2.value:SetText(Co.Short(cv.list[best], unit) .. ", " .. Co.About(cv.list[best].est) .. Coin(cv.list[best].v))
    f1:Show(); f2:Show()
    self:PlaceBars()
    self:PaintBars()
    self:WriteRead()
    if grow or self.openAt then self:Animate() end
end

-- La langue change (2.13.0) : les cartes, le tableau et la courbe sont refaits au rafraîchissement qui
-- suit (leurs textes, leurs nombres groupés, les dates sous la courbe) ; les barres gardent leur hauteur,
-- celle survolée le reste
ns.OnLang(function() Co.key, Co.curveKey, Co.relang = nil, nil, Co.hb ~= nil or nil end)

ns.AddEN({
    -- les mesures (cartes, colonnes, courbe)
    ["Réparations"] = "Repairs",
    ["Aucune réparation depuis le %s, début de l'archive."] = "No repairs since %s, the start of the archive.",
    ["Aucune réparation sur cette période."] = "No repairs in this period.",
    ["L'or de la banque que les joueurs ont utilisé pour réparer leur équipement."] = "Guild bank gold players used to repair their gear.",
    ["Or retiré"] = "Gold out",
    ["Aucun retrait depuis le %s, début de l'archive."] = "No withdrawals since %s, the start of the archive.",
    ["Aucun retrait sur cette période."] = "No withdrawals in this period.",
    ["L'or que les joueurs ont sorti de la banque. Les réparations sont comptées à part."] = "Gold that players took out of the bank. Repairs are counted separately.",
    ["Objets pris"] = "Items taken",
    ["Aucun objet pris depuis le %s, début de l'archive."] = "No items taken since %s, the start of the archive.",
    ["Aucun objet pris sur cette période."] = "No items taken in this period.",
    ["La valeur des objets retirés de la banque, estimée : le prix de l'hôtel des ventes avec Auctionator ou TSM, sinon le prix du marchand."] = "The estimated value of items withdrawn from the bank: the auction house price with Auctionator or TSM, otherwise the vendor price.",
    ["Coût total"] = "Total cost",
    ["Aucun coût depuis le %s, début de l'archive."] = "No costs since %s, the start of the archive.",
    ["Aucun coût sur cette période."] = "No costs in this period.",
    ["Les réparations, l'or retiré et les objets pris, additionnés."] = "Repairs, gold withdrawn and items taken, added up.",
    -- les colonnes du tableau et leurs bulles
    ["Joueur"] = "Player",
    ["Objets"] = "Items",
    ["Total"] = "Total",
    ["Part"] = "Share",
    ["L'or de la banque que ce joueur a utilisé pour réparer son équipement."] = "Guild bank gold this player used to repair their gear.",
    ["L'or que ce joueur a sorti de la banque, réparations à part."] = "Gold this player took out of the bank, not counting repairs.",
    ["La valeur estimée des objets que ce joueur a retirés de la banque."] = "The estimated value of the items this player withdrew from the bank.",
    ["Réparations, or retiré et objets pris."] = "Repairs, gold withdrawn and items taken.",
    ["Sa part du coût de toute la guilde sur la période."] = "Their share of the whole guild's cost over the period.",
    -- les cases de la courbe
    ["%s, en cours"] = "%s, so far",
    ["aujourd'hui"] = "today",
    ["%s depuis %s"] = "%s from %s",
    ["cette semaine"] = "this week",
    ["du %s au %s"] = "%s to %s",
    ["semaine du %s"] = "week of %s",
    ["ce mois-ci"] = "this month",
    ["depuis le %s"] = "since %s",
    ["du %s"] = "week of %s",
    ["%s par heure"] = "%s per hour",
    ["%s par jour"] = "%s per day",
    ["%s par semaine"] = "%s per week",
    ["%s par mois"] = "%s per month",
    ["par heure en moyenne"] = "per hour on average",
    ["par jour en moyenne"] = "per day on average",
    ["par semaine en moyenne"] = "per week on average",
    ["par mois en moyenne"] = "per month on average",
    -- les comptes (aussi dans Themes.lua)
    ["%s fois"] = "%s times",
    ["one\1%s fois"] = "once",
    ["retrait"] = "withdrawal",
    ["retraits"] = "withdrawals",
    ["objet"] = "item",
    ["objets"] = "items",
    ["joueur"] = "player",
    ["joueurs"] = "players",
    -- les bulles
    ["Clic : voir sa courbe et trier le tableau par ce montant."] = "Click to see its chart and sort the table by this amount.",
    ["Parti le %s"] = "Left %s",
    ["Plus grosse réparation"] = "Largest repair",
    ["Dernière réparation"] = "Last repair",
    ["valeur pas encore connue"] = "value not known yet",
    ["%s du total"] = "%s of the total",
    ["Donné à la banque"] = "Given to the bank",
    ["rien"] = "nothing",
    ["Clic : ouvrir la fiche."] = "Click to open the profile.",
    -- l'écran
    ["clic sur une carte pour changer la courbe et le tri"] = "click a card to change the chart and the sort",
    ["trou possible"] = "possible gap",
    ["Trou possible"] = "Possible gap",
    ["Le journal de la banque a pu perdre des lignes juste avant ce point, entre deux lectures de l'addon : les montants juste avant peuvent être plus hauts."] = "The bank log may have lost entries just before this point, between two addon reads: the amounts just before it may be higher.",
    ["pas d'archive"] = "not archived",
    ["%s : pas d'archive"] = "%s: not archived",
    ["%s :"] = "%s:",
    ["Calcul en cours..."] = "Calculating...",
    ["Tu n'es pas dans une guilde."] = "You're not in a guild.",
    ["aucune réparation"] = "no repairs",
    ["aucun retrait"] = "no withdrawals",
    ["valeur estimée"] = "estimated value",
    ["aucun objet pris"] = "no items taken",
    ["aucun coût"] = "no costs",
    ["%s joueur sur %s"] = "%s of %s player",
    ["%s joueurs sur %s"] = "%s of %s players",
    ["Le seul joueur qui a coûté à la guilde"] = "The only player who took from the guild bank",
    ["Les %s joueurs qui ont coûté à la guilde"] = "The %s players who took from the guild bank",
    ["Aucun joueur ne correspond à la recherche."] = "No players match your search.",
    ["Aucune réparation payée par la banque pour l'instant."] = "The bank hasn't paid for any repairs yet.",
    ["Si la guilde autorise ses membres à réparer avec la banque, elles s'afficheront ici."] = "If the guild lets members repair with bank gold, they will show up here.",
    ["Pas encore d'archive sur cette période."] = "Nothing archived for this period yet.",
    ["La valeur de ces objets n'est pas encore connue : le jeu les charge."] = "The value of these items isn't known yet: the game is loading them.",
    ["Part des réparations"] = "Repair share",
    ["Plus gros retrait"] = "Largest withdrawal",
    ["Plus grosse prise"] = "Largest haul",
    ["Heure la plus chère"] = "Costliest hour",
    ["Jour le plus cher"] = "Costliest day",
    ["Semaine la plus chère"] = "Costliest week",
    ["Mois le plus cher"] = "Costliest month",
})
