-- Guild Bank Watch - Statistiques de la guilde (2.7.0, les plus hauts niveaux et le filtre des barres en 2.10.0)
--
-- L'activité de la guilde et sa composition, lues dans la liste de guilde du jeu (pas dans le
-- journal de la banque) : combien de membres sont en ligne, actifs sur 8 h, sur 24 h, sur 7 jours,
-- inactifs depuis 30 jours ou plus ; puis la répartition par classe (de la plus nombreuse à la
-- moins nombreuse), par rang et par niveau. Un clic sur une case du haut ne montre que ces joueurs, dans
-- la liste et dans les répartitions. Chaque classe et chaque rang dit aussi combien de ses joueurs sont
-- au plus haut niveau de la guilde (la partie vive de sa barre) ; un clic sur une barre ne montre que
-- ses joueurs dans la liste, les plus hauts niveaux en tête. Le jeu donne la dernière connexion à l'heure près
-- (GetGuildRosterLastOnline) ; s'il ne la donne pas, l'onglet le dit et montre le reste.
-- Seuls ceux qui voient l'addon ont cet onglet (le chef et les officiers).
-- Les animations (les cartes qui montent, les chiffres qui comptent, les barres qui grandissent et
-- glissent à leur place) tournent sur un seul OnUpdate, retiré dès que tout est posé.

local ADDON, ns = ...
local GBW, W, T, UI = ns.GBW, ns.W, ns.T, ns.UI
local C, F = W.C, W.F
local Tr, Tf = ns.Tr, ns.Tf
local St = { sel = nil, mode = "classes", sort = "last", desc = false, ver = 0 }
ns.St = St
UI.V.stats = St

St.IDLE_H = 720           -- inactif : 30 jours sans connexion
St.REFRESH = 30           -- la liste de guilde redemandée toutes les 30 s tant que l'onglet est ouvert
St.OPEN_T = 0.7           -- l'ouverture : les chiffres comptent pendant 0,7 s
St.FADE_T = 0.2           -- la liste qui réapparaît après un changement de filtre

-- les cartes de l'activité. Leurs textes sont des clés, traduites au moment de les montrer ; ses joueurs
-- se disent en phrases entières (2.13.0) : none, aucun ; one, un seul ; some, plusieurs (leur nombre en %s) ;
-- all, tous ceux de la carte (« Les 12 joueurs en ligne »)
St.GROUPS = {
    { key = "online", title = "En ligne", dot = true, help = "Les membres connectés en ce moment.",
        none = "aucun joueur en ligne", one = "1 joueur en ligne", some = "%s joueurs en ligne",
        all = "Les %s joueurs en ligne" },
    { key = "h8", title = "Actifs sur 8 h", hours = 8, help = "Les membres en ligne ou connectés ces 8 dernières heures.",
        none = "aucun joueur connecté ces 8 dernières heures", one = "1 joueur connecté ces 8 dernières heures",
        some = "%s joueurs connectés ces 8 dernières heures", all = "Les %s joueurs connectés ces 8 dernières heures" },
    { key = "h24", title = "Actifs sur 24 h", hours = 24, help = "Les membres en ligne ou connectés ces 24 dernières heures.",
        none = "aucun joueur connecté ces 24 dernières heures", one = "1 joueur connecté ces 24 dernières heures",
        some = "%s joueurs connectés ces 24 dernières heures", all = "Les %s joueurs connectés ces 24 dernières heures" },
    { key = "d7", title = "Actifs sur 7 jours", hours = 168, help = "Les membres en ligne ou connectés ces 7 derniers jours.",
        none = "aucun joueur connecté ces 7 derniers jours", one = "1 joueur connecté ces 7 derniers jours",
        some = "%s joueurs connectés ces 7 derniers jours", all = "Les %s joueurs connectés ces 7 derniers jours" },
    { key = "idle", title = "Inactifs depuis 30 j", idle = true,
        help = "Les membres qui ne se sont pas connectés depuis 30 jours ou plus.",
        none = "aucun joueur absent depuis 30 jours ou plus", one = "1 joueur absent depuis 30 jours ou plus",
        some = "%s joueurs absents depuis 30 jours ou plus", all = "Les %s joueurs absents depuis 30 jours ou plus" },
}

-- les joueurs de la carte g (ou de toute la guilde, sans carte), n en nombre : « 12 joueurs en ligne »
function St.Count(g, n)
    if n == 0 then return Tr(g and g.none or "aucun joueur") end
    if n == 1 then return Tr(g and g.one or "1 joueur") end
    return Tf(g and g.some or "%s joueurs", W.Group(n))
end

-- (les noms de WoW Forever sont « Prénom Nom » : la colonne des joueurs garde la place ; celle de la
-- connexion, « il y a moins d'1 h » au plus, a un titre court)
St.COLS = {
    { field = "name", label = "Joueur", flex = 1, min = 110, sort = "name" },
    { field = "rank", label = "Rang", w = 112, sort = "rank" },
    { field = "level", label = "Niveau", w = 66, justify = "RIGHT", sort = "level" },
    { field = "last", label = "Connexion", w = 112, justify = "RIGHT", sort = "last",
        tip = { "Dernière connexion", "Donnée par le jeu à l'heure près." } },
}
St.PANEL_W = 336
-- une ligne de la répartition : le nom, la barre, sa part, le nombre de joueurs et, pour les classes et
-- les rangs, combien sont au plus haut niveau ; HEAD_H : la ligne des titres de ces colonnes
St.PCT_W, St.COUNT_W, St.TOP_W, St.COL_GAP, St.HEAD_H = 40, 38, 52, 8, 16

local ADDON_MARK = "  |TInterface\\RaidFrame\\ReadyCheck-Ready:13:13:0:0|t"

-- ---------------------------------------------------------------------------
-- La liste de guilde
-- ---------------------------------------------------------------------------
-- Toute la guilde lue d'un coup : { list, at, max (le plus haut niveau), noLast (le jeu ne donne pas
-- la dernière connexion) } ; chaque membre : key, name, class (le nom affiché), file (la classe),
-- rank (son nom), r (son numéro), lvl, on, h (heures pleines depuis sa dernière connexion, 0 en ligne)
-- Le jeu donne la dernière connexion en années, mois, jours et heures arrondies vers le bas ; rien
-- ou des zéros : moins d'1 h (comme la liste de guilde du jeu). Si aucun joueur hors ligne n'a de
-- date, le jeu ne la donne pas : aucune n'est gardée (« moins d'1 h » pour tous serait faux).
function St.Read()
    local total = GetNumGuildMembers and GetNumGuildMembers() or 0
    local lastFn = GetGuildRosterLastOnline
    if type(lastFn) ~= "function" then lastFn = nil end
    local snap = { list = {}, at = GetServerTime(), max = 0 }
    local offline, dated = 0, 0
    for i = 1, total do
        local name, rankName, rankIndex, level, className, _, _, _, online, _, classFile = GetGuildRosterInfo(i)
        if name and rankIndex then
            local key = GBW.FullName(name)
            local p = { key = key, name = GBW.Short(key), class = className or classFile or "?", file = classFile,
                rank = rankName or "", r = rankIndex, lvl = level or 0, on = online and true or false }
            if p.on then
                p.h = 0
            else
                offline = offline + 1
                if lastFn then
                    local y, mo, d, h = lastFn(i)
                    p.h = (((y or 0) * 12 + (mo or 0)) * 30.44 + (d or 0)) * 24 + (h or 0)
                    if p.h > 0 then dated = dated + 1 end
                end
            end
            if p.lvl > snap.max then snap.max = p.lvl end
            snap.list[#snap.list + 1] = p
        end
    end
    snap.noLast = offline > 0 and dated == 0
    if snap.noLast then for _, p in ipairs(snap.list) do if not p.on then p.h = nil end end end
    return snap
end

-- p fait-il partie de la carte g ? (des heures pleines : « 7 h » va jusqu'à 7 h 59, dans les 8 h)
function St.In(g, p)
    if g.key == "online" then return p.on end
    if g.hours then return p.on or (p.h ~= nil and p.h < g.hours) end
    return not p.on and p.h ~= nil and p.h >= St.IDLE_H
end

-- « il y a 3 h » ; vide quand le jeu ne la donne pas
function St.Ago(p)
    if p.on then return Tr("en ligne") end
    local h = p.h
    if not h then return "" end
    if h < 1 then return Tr("il y a moins d'1 h") end
    if h < 24 then return Tf("il y a %d h", math.floor(h)) end
    if h < 48 then return Tr("hier") end
    local d = math.floor(h / 24)
    if d < 30 then return Tf("il y a %d j", d) end
    local m = math.floor(d / 30.44)
    if m < 12 then return Tf("il y a %d mois", math.max(1, m)) end
    local y = math.floor(m / 12)
    return Tf(y > 1 and "il y a %d ans" or "il y a %d an", y)
end

-- « 12,5 % » ; en anglais « 12.5% »
function St.Pct(v)
    local s
    if v <= 0 then s = "0"
    elseif v >= 99.95 then s = "100"
    else s = string.format("%.1f", v) end
    if ns.Lang() == "en" then return s .. "%" end
    return (s:gsub("%.", ",")) .. " %"
end

-- les tranches de niveaux, du plus haut au plus bas : le niveau max seul, puis par dizaines (« 50 à 59 »,
-- en anglais « 50-59 ») ; slot : la tranche, dans toutes les langues
function St.Levels(max)
    local out = {}
    if max <= 0 then return out end
    out[1] = { label = tostring(max), lo = max, hi = max, slot = max .. ":" .. max }
    for d = math.floor((max - 1) / 10), 0, -1 do
        local lo, hi = math.max(1, d * 10), math.min(d * 10 + 9, max - 1)
        if hi >= lo then
            out[#out + 1] = { label = (lo == hi) and tostring(lo) or Tf("%d à %d", lo, hi), lo = lo, hi = hi, slot = lo .. ":" .. hi }
        end
    end
    return out
end

-- la répartition des joueurs de set : { label, n, color, fill, id (ce qui la désigne : la classe, le
-- numéro du rang, le bas de la tranche), top (combien au plus haut niveau, classes et rangs) } ; les
-- classes rangées de la plus nombreuse à la moins nombreuse, les rangs du chef au dernier, les niveaux
-- du plus haut au plus bas
function St.Split(set, mode, max)
    local items = {}
    max = max or 0
    if mode == "classes" then
        local by = {}
        for _, p in ipairs(set) do
            local k = p.file or p.class
            local it = by[k]
            if not it then
                it = { label = p.class, n = 0, top = 0, file = p.file, id = k }
                by[k] = it
                items[#items + 1] = it
            end
            it.n = it.n + 1
            if max > 0 and p.lvl == max then it.top = it.top + 1 end
        end
        table.sort(items, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.label < b.label end)
        for _, it in ipairs(items) do it.color = UI.ClassColor(it.file); it.fill = it.color end
    elseif mode == "ranks" then
        local by = {}
        for _, p in ipairs(set) do
            local it = by[p.r]
            if not it then
                it = { label = p.rank, n = 0, top = 0, r = p.r, id = p.r }
                by[p.r] = it
                items[#items + 1] = it
            end
            it.n = it.n + 1
            if max > 0 and p.lvl == max then it.top = it.top + 1 end
        end
        table.sort(items, function(a, b) return a.r < b.r end)
    else
        for _, b in ipairs(St.Levels(max)) do
            local n = 0
            for _, p in ipairs(set) do if p.lvl >= b.lo and p.lvl <= b.hi then n = n + 1 end end
            items[#items + 1] = { label = b.label, n = n, id = b.lo, lo = b.lo, hi = b.hi, slot = b.slot }
        end
    end
    return items
end

-- le filtre de droite, part = { mode, id, label, lo, hi } : une classe, un rang ou une tranche de niveaux
function St.InPart(part, p)
    if part.mode == "classes" then return (p.file or p.class) == part.id end
    if part.mode == "ranks" then return p.r == part.id end
    return p.lvl >= part.lo and p.lvl <= part.hi
end

-- la phrase au-dessus de la liste quand une barre est choisie : la longue, et la courte (sans les plus
-- hauts niveaux) pour une fenêtre où la longue ne tient pas. group : la case du haut choisie, ou rien
function St.Sentence(part, group, n, top, max)
    local who = part.label
    if part.mode == "levels" then
        who = (part.lo == part.hi) and Tf("Niveau %d", part.lo) or Tf("Niveaux %d à %d", part.lo, part.hi)
    end
    local short = Tf("%s : %s", who, St.Count(group, n))
    if part.mode == "levels" or n == 0 or (max or 0) <= 0 then return short, short end
    if top > 0 then return Tf("%s, dont %s niveau %d", short, W.Group(top), max), short end
    return Tf("%s, dont aucun niveau %d", short, max), short
end

-- les couleurs de la répartition : la piste d'une barre telle qu'on la voit, la partie d'une barre qui
-- n'est pas au plus haut niveau (sa couleur fondue dans la piste), une ligne estompée quand une autre
-- est choisie, la couleur des plus hauts niveaux
function St.Track()
    if T.dore then return T.hex("1d1c19") end
    return { C.panel[1] + (1 - C.panel[1]) * 0.07, C.panel[2] + (1 - C.panel[2]) * 0.07, C.panel[3] + (1 - C.panel[3]) * 0.07, 1 }
end

function St.Blend(c, to, k)
    return { c[1] + (to[1] - c[1]) * k, c[2] + (to[2] - c[2]) * k, c[3] + (to[3] - c[3]) * k, 1 }
end

function St.Tone(c) return St.Blend(c, St.Track(), 0.68) end

function St.Fade(c, faded)
    if not faded then return c end
    return St.Blend(c, T.dore and T.WELL or C.panel, 0.62)
end

function St.Gold() return T.dore and T.GOLD or C.accent end

local SORTERS = {
    name = function(a, b) return a.name < b.name end,
    rank = function(a, b) if a.r ~= b.r then return a.r < b.r end return a.name < b.name end,
    level = function(a, b) if a.lvl ~= b.lvl then return a.lvl < b.lvl end return a.name < b.name end,
    -- (en ligne d'abord, puis moins d'1 h... ; une dernière connexion inconnue après toutes les autres)
    last = function(a, b)
        local x, y = a.on and -1 or (a.h or 1e9), b.on and -1 or (b.h or 1e9)
        if x ~= y then return x < y end
        return a.name < b.name
    end,
}

-- ---------------------------------------------------------------------------
-- L'écran
-- ---------------------------------------------------------------------------
local function Ease(x) x = 1 - x; return 1 - x * x * x end
local function Clamp(x) if x < 0 then return 0 elseif x > 1 then return 1 end return x end

-- une carte : un titre, un chiffre, une petite ligne ; cliquable
function St.Card(parent, i)
    local c
    if T.dore then
        c = T.StatCard(parent)
        c.pick = W.Rect(c, { 1, 0.82, 0, 0.06 }, "BORDER")
        c.pick:SetPoint("TOPLEFT", 1, -1)
        c.pick:SetPoint("BOTTOMRIGHT", -1, 1)
    else
        c = CreateFrame("Frame", nil, parent)
        c:SetHeight(UI.V.gold.CARD_H)
        c.bg = W.Rect(c, C.panel)
        c.bg:SetAllPoints()
        c.pick = W.Rect(c, { C.accent[1], C.accent[2], C.accent[3], 0.09 }, "BORDER")
        c.pick:SetAllPoints()
        c.edge = W.Border(c, { C.accent[1], C.accent[2], C.accent[3], 0.5 })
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
    local g = St.GROUPS[i]
    c.group = g
    -- le point vert de « En ligne », devant son titre (le titre décalé d'autant)
    if g.dot then
        local x, y = T.dore and 14 or 12, T.dore and -11 or -10
        c.dot = T.Disc(c, 7, C.green, "OVERLAY")
        c.dot:SetPoint("TOPLEFT", c, "TOPLEFT", x, y - 3)
        c.label:ClearAllPoints()
        c.label:SetPoint("TOPLEFT", x + 12, y)
        c.label:SetPoint("TOPRIGHT", -10, y)
    end
    local hit = CreateFrame("Button", nil, c)
    hit:SetAllPoints()
    hit:SetScript("OnClick", function() St:Pick(g.key) end)
    hit:SetScript("OnEnter", function()
        if T.dore then c.edge:SetColor(T.FRAME_GOLD) else c.bg:SetColorTexture(C.panel[1] + 0.03, C.panel[2] + 0.03, C.panel[3] + 0.035, 1) end
        W.Tip(hit, function(tt)
            tt:SetText(Tr(g.title), 1, 1, 1)
            tt:AddLine(Tr(g.help), 0.80, 0.82, 0.86, true)
            if St.snap and St.snap.noLast and not g.dot then
                tt:AddLine(Tr("Le jeu ne donne pas la dernière connexion des membres : ce chiffre n'est pas connu."), 1, 0.63, 0.25, true)
                return
            end
            if not g.dot then tt:AddLine(Tr("Le jeu donne la dernière connexion à l'heure près."), 0.55, 0.58, 0.64, true) end
            tt:AddLine(" ")
            tt:AddLine(Tr(St.sel == g.key and "Clic : revoir tous les membres." or "Clic : ne voir que ces joueurs."), 0.55, 0.58, 0.64)
        end, "ANCHOR_BOTTOM")
    end)
    hit:SetScript("OnLeave", function()
        St:PaintCard(c)
        W.Untip(hit)
    end)
    c.hit = hit
    return c
end

-- la carte choisie : un fond doré léger, un bord doré, un titre doré
function St:PaintCard(c)
    local on = self.sel == c.group.key
    if on then c.pick:Show() else c.pick:Hide() end
    if T.dore then
        c.edge:SetColor(on and T.FRAME_GOLD or T.CARD_EDGE)
        W.Color(c.label, on and T.GOLD or T.GOLD_DIM)
    else
        W.Paint(c.bg, C.panel)
        c.edge:SetColor(on and { C.accent[1], C.accent[2], C.accent[3], 0.5 } or C.cardEdge)
        W.Color(c.label, on and C.accent or C.faint)
    end
end

-- une ligne de la liste des joueurs
function St.Make(row)
    row.name = W.Text(row, F.body, C.text)
    row.rank = W.Text(row, F.small, C.muted)
    row.level = W.Text(row, F.body, C.text, "RIGHT")
    row.last = W.Text(row, F.small, C.muted, "RIGHT")
    row:SetScript("OnEnter", function(self)
        self.hl:Show()
        local p = self.datum
        if not p then return end
        W.Tip(self, function(tt)
            local c = UI.ClassColor(p.file)
            tt:SetText(p.name, c[1], c[2], c[3])
            tt:AddLine(Tf("%s niveau %s, %s", p.class, p.lvl, p.rank), 0.8, 0.82, 0.86)
            local ago = St.Ago(p)
            if ago ~= "" then tt:AddLine(p.on and Tr("En ligne") or Tf("Dernière connexion %s", ago), 0.8, 0.82, 0.86) end
            tt:AddLine(" ")
            tt:AddLine(Tr("Clic : ouvrir la fiche."), 0.55, 0.58, 0.64)
        end, "ANCHOR_CURSOR")
    end)
    row:SetScript("OnLeave", function(self) self.hl:Hide(); W.Untip(self) end)
    row:SetScript("OnClick", function(self) if self.datum then UI:Open("profile", self.datum.key) end end)
    if St.pos then UI.PlaceCells(row, St.COLS, St.pos, T.LEFT) end
end

function St.Fill(row, p)
    row.name:SetText(GBW.HasAddon(UI.guild, p.key) and (p.name .. ADDON_MARK) or p.name)
    W.Color(row.name, UI.ClassColor(p.file))
    row.rank:SetText(p.rank)
    row.level:SetText(p.lvl > 0 and p.lvl or "")
    W.Color(row.level, (St.snap and p.lvl == St.snap.max) and C.text or C.muted)
    row.last:SetText(St.Ago(p))
    local c = C.muted
    if p.on then c = C.green
    elseif p.h and p.h < 24 then c = C.text
    elseif p.h and p.h >= St.IDLE_H then c = C.orange end
    W.Color(row.last, c)
end

-- le cadre d'une ligne de la répartition : doré quand elle est choisie, un fond léger sous la souris
function St.PaintBox(b)
    local g = St.Gold()
    if b.picked or b.hot then b.box:Show() else b.box:Hide() end
    W.Paint(b.box, { g[1], g[2], g[3], b.picked and (T.dore and 0.07 or 0.09) or 0.04 })
    local edge = T.dore and T.FRAME_GOLD or { g[1], g[2], g[3], 0.5 }
    for i = 1, 4 do
        W.Paint(b.edges[i], edge)
        if b.picked then b.edges[i]:Show() else b.edges[i]:Hide() end
    end
end

-- une ligne de la répartition : son nom, la barre (sa partie vive : les joueurs au plus haut niveau),
-- sa part, le nombre de joueurs et, pour les classes et les rangs, combien sont au plus haut niveau
function St.Bar(host)
    local b = CreateFrame("Button", nil, host)
    b.box = W.Rect(b, { 0, 0, 0, 0 }, "BACKGROUND")
    b.box:SetPoint("TOPLEFT", b, "TOPLEFT", -6, -1)
    b.box:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 6, 1)
    b.edges = {}
    for i, e in ipairs({ { "TOPLEFT", "TOPRIGHT", -1, -1 }, { "BOTTOMLEFT", "BOTTOMRIGHT", 1, 1 },
        { "TOPLEFT", "BOTTOMLEFT", -1, 1 }, { "TOPRIGHT", "BOTTOMRIGHT", -1, 1 } }) do
        local t = W.Rect(b, { 0, 0, 0, 0 }, "BORDER")
        t:SetPoint(e[1], b, e[1], (e[1]:find("LEFT") and -6 or 6), e[3])
        t:SetPoint(e[2], b, e[2], (e[2]:find("LEFT") and -6 or 6), e[4])
        if i <= 2 then t:SetHeight(1) else t:SetWidth(1) end
        b.edges[i] = t
    end
    b.label = W.Text(b, F.body, C.text)
    b.top = W.Text(b, F.body, C.text, "RIGHT")
    b.top:SetWidth(St.TOP_W)
    b.top:SetPoint("RIGHT", b, "RIGHT", 0, 0)
    b.count = W.Text(b, F.body, C.text, "RIGHT")
    b.count:SetWidth(St.COUNT_W)
    b.count:SetPoint("RIGHT", b, "RIGHT", 0, 0)
    b.pct = W.Text(b, F.small, C.muted, "RIGHT")
    b.pct:SetWidth(St.PCT_W)
    b.pct:SetPoint("RIGHT", b.count, "LEFT", -St.COL_GAP, 0)
    b.track = CreateFrame("Frame", nil, b)
    b.track:SetHeight(7)
    b.track:SetPoint("RIGHT", b.pct, "LEFT", -8, 0)
    b.trackBg = W.Rect(b.track, T.dore and T.hex("1d1c19") or { 1, 1, 1, 0.07 }, "ARTWORK", 0)
    b.trackBg:SetAllPoints()
    b.fill = CreateFrame("Frame", nil, b.track)
    b.fill:SetPoint("TOPLEFT")
    b.fill:SetPoint("BOTTOMLEFT")
    b.fill:SetWidth(6)
    b.fillBg = W.Rect(b.fill, C.accent, "ARTWORK", 1)
    b.fillBg:SetAllPoints()
    b.topBg = W.Rect(b.fill, C.accent, "ARTWORK", 2)
    b.topBg:SetPoint("TOPLEFT")
    b.topBg:SetPoint("BOTTOMLEFT")
    b.topBg:SetWidth(3)
    b.cur, b.target, b.y, b.ty, b.wait, b.ratio = 0, 0, 0, 0, 0, 0
    b:EnableMouse(true)
    b:SetScript("OnEnter", function(self)
        if not self.item then return end
        self.over = true
        self.hot = self.item.n > 0 or self.picked
        St.PaintBox(self)
        W.Tip(self, function(tt)
            local it = self.item
            tt:SetText(it.label, (it.color or C.text)[1], (it.color or C.text)[2], (it.color or C.text)[3])
            -- (« 6 joueurs sur 60 » ; en anglais « 6 of 60 players » : le mot s'accorde avec le total)
            local setN = St.setN or 0
            local one = W.One(ns.Lang() == "en" and setN or it.n)
            tt:AddLine(Tf(one and "%s joueur sur %s" or "%s joueurs sur %s", W.Group(it.n), W.Group(setN))
                .. " (" .. St.Pct(setN > 0 and it.n / setN * 100 or 0) .. ")", 0.8, 0.82, 0.86)
            if self.two and it.n > 0 and St.snap and St.snap.max > 0 then
                local g = St.Gold()
                local line = (it.top or 0) > 0 and Tf("dont %s niveau %d", W.Group(it.top), St.snap.max)
                    or Tf("dont aucun niveau %d", St.snap.max)
                tt:AddLine(line, g[1], g[2], g[3])
            end
            if it.n > 0 or self.picked then
                tt:AddLine(" ")
                tt:AddLine(Tr(self.picked and "Clic : retirer ce filtre." or "Clic : ne voir que ces joueurs."), 0.55, 0.58, 0.64)
            end
        end, "ANCHOR_LEFT")
    end)
    b:SetScript("OnLeave", function(self)
        self.over, self.hot = false, false
        St.PaintBox(self)
        W.Untip(self)
    end)
    -- (une barre sans joueur ne se choisit pas ; choisie, elle se retire toujours)
    b:SetScript("OnClick", function(self)
        if not (self.item and (self.item.n > 0 or self.picked)) then return end
        St:PickPart(self.item)
        -- (la bulle dit ce que fera le prochain clic)
        if self.over and self.item then self:GetScript("OnEnter")(self) end
    end)
    return b
end

function St:Build(parent)
    local root = CreateFrame("Frame", nil, parent)
    root:SetAllPoints()
    root:Hide()
    self.root = root
    local PAD = UI.PAD
    local cardH = T.dore and T.CARD_H or UI.V.gold.CARD_H
    self.cardTop = T.dore and T.TOOLS_H or 12
    self.cardH = cardH
    self.cards = {}
    for i = 1, #St.GROUPS do self.cards[i] = St.Card(root, i) end

    -- sur quoi portent la liste et les répartitions (thème Doré : dans la bande des outils, après la recherche)
    local line = T.dore and -T.TOOLS_H / 2 or -(12 + cardH + 19)
    self.summary = W.Text(root, F.body, C.text)
    self.probe = W.Text(root, F.body, C.text)       -- (jamais montré : il mesure la phrase, sans largeur imposée)
    self.probe:Hide()
    self.summary:SetPoint("LEFT", root, "TOPLEFT", T.dore and (T.TOOL_X + 6) or PAD, line)
    self.all = W.Button(root, "Tous les membres", function() St:All() end, { h = T.dore and 26 or 22, font = F.small })
    self.all:SetPoint("LEFT", self.summary, "RIGHT", 12, 0)
    self.hint = W.Text(root, F.small, C.faint)
    self.hint:SetPoint("LEFT", self.summary, "RIGHT", 12, 0)
    W.Label(self.hint, "clic sur une case ou sur une barre pour ne voir que ces joueurs")

    -- la liste des joueurs
    local top = T.dore and -(T.TOOLS_H + cardH + 8) or (line - 17)
    if T.dore then
        self.well = T.Well(root)
        self.well:SetPoint("TOPLEFT", PAD, top)
        self.well:SetPoint("BOTTOMRIGHT", -(PAD + St.PANEL_W + 12), 0)
        self.host = self.well
    else
        self.host = CreateFrame("Frame", nil, root)
        self.host:SetPoint("TOPLEFT", PAD, top)
        self.host:SetPoint("BOTTOMRIGHT", -(PAD + St.PANEL_W + 14), 8)
    end
    self.header = UI.Header(self.host, St.COLS, function(field)
        if St.sort == field then St.desc = not St.desc
        else St.sort = field; St.desc = (field == "level") end
        St.back = nil           -- (un tri choisi à la main reste, même le filtre d'une barre retiré)
        St.key = nil
        UI:Refresh()
    end)
    self.list = W.List(self.host, 28, St.Make, St.Fill)
    if T.dore then
        T.InWell(self.well, self.header, self.list)
    else
        self.header:SetPoint("TOPLEFT", 0, 0)
        self.header:SetPoint("TOPRIGHT", 0, 0)
        self.list:SetPoint("TOPLEFT", self.header, "BOTTOMLEFT", 0, -2)
        self.list:SetPoint("BOTTOMRIGHT", 0, 0)
    end
    self.empty = W.Text(self.host, F.body, T.EMPTY, "CENTER")
    self.empty:SetPoint("CENTER", self.list, "CENTER", 0, 0)
    self.empty:SetPoint("LEFT", self.list, "LEFT", 20, 0)
    self.empty:SetPoint("RIGHT", self.list, "RIGHT", -20, 0)

    -- la répartition : classes, rangs, niveaux
    local panel
    if T.dore then
        panel = T.Well(root)
        panel:SetPoint("TOPRIGHT", -PAD, top)
        panel:SetPoint("BOTTOMRIGHT", -PAD, 0)
    else
        panel = CreateFrame("Frame", nil, root)
        panel.bg = W.Rect(panel, C.panel)
        panel.bg:SetAllPoints()
        panel.edge = W.Border(panel, C.cardEdge)
        panel:SetPoint("TOPRIGHT", -PAD, top)
        panel:SetPoint("BOTTOMRIGHT", -PAD, 8)
    end
    panel:SetWidth(St.PANEL_W)
    self.panel = panel
    self.seg = ns.L.Seg(panel, { { "classes", "Classes" }, { "ranks", "Rangs" }, { "levels", "Niveaux" } }, function(key)
        if St.mode == key then return end
        St.mode = key           -- (une barre choisie ne vaut que dans sa répartition : St:CheckPart la retire)
        St.key = nil
        St.grow = true          -- (les barres repartent de zéro)
        UI:Refresh()
    end)
    self.seg:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, -9)
    self.barsTop = 9 + (T.dore and 26 or 22) + 10 + St.HEAD_H
    self.bars = {}
    self.barsHost = CreateFrame("Frame", nil, panel)
    self.barsHost:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -self.barsTop)
    self.barsHost:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -12, 8)
    -- les titres des deux colonnes de nombres, au-dessus d'elles
    self.colN = W.Text(panel, F.small, C.muted, "RIGHT")
    W.Label(self.colN, "Joueurs")
    self.colTop = W.Text(panel, F.small, St.Gold(), "RIGHT")
    self.colTop:SetPoint("BOTTOMRIGHT", self.barsHost, "TOPRIGHT", 0, 6)
    self.panelEmpty = W.Text(panel, F.small, T.EMPTY, "CENTER")
    self.panelEmpty:SetPoint("CENTER", self.barsHost, "CENTER", 0, 0)

    -- l'ouverture de l'onglet : la liste de guilde demandée au jeu, puis toutes les 30 s ; les
    -- animations rejouées (pas au retour d'une fiche ouverte d'ici quelques secondes plus tôt)
    root:SetScript("OnShow", function()
        if C_GuildInfo and C_GuildInfo.GuildRoster then C_GuildInfo.GuildRoster() end
        St.dirty = true
        local back = St.hiddenAt and GetTime() - St.hiddenAt < 8
        St.openAt = (not back) and GetTime() or nil
        St.grow, St.fadeAt = not back, nil
        St.key = nil
        St.list:SetAlpha(1)
        if back then for i, c in ipairs(St.cards) do St:PlaceCard(c, i) end end
        if not St.ticker and C_Timer and C_Timer.NewTicker then
            St.ticker = C_Timer.NewTicker(St.REFRESH, function()
                if C_GuildInfo and C_GuildInfo.GuildRoster then C_GuildInfo.GuildRoster() end
            end)
        end
        St:Animate()
    end)
    root:SetScript("OnHide", function()
        if St.ticker then St.ticker:Cancel(); St.ticker = nil end
        root:SetScript("OnUpdate", nil)
        St.hiddenAt = GetTime()
    end)
end

-- la liste de guilde a changé : relue à la prochaine mise à jour de l'écran (le jeu l'envoie à
-- chaque connexion, changement de zone ou de niveau d'un membre : regroupées sur 1,5 s)
local events = CreateFrame("Frame")
events:RegisterEvent("GUILD_ROSTER_UPDATE")
events:SetScript("OnEvent", function()
    St.dirty = true
    if not (St.root and St.root:IsVisible()) or St.pending then return end
    St.pending = true
    C_Timer.After(1.5, function()
        St.pending = false
        if St.root and St.root:IsVisible() then UI:Refresh() end
    end)
end)

-- le filtre d'une barre retiré : la liste reprend le tri qu'elle avait avant lui
function St:DropPart()
    self.part = nil
    if self.back then
        self.sort, self.desc = self.back[1], self.back[2]
        self.back = nil
    end
end

-- un clic sur une barre : ne voir que ses joueurs dans la liste (un second clic : les revoir tous). Une
-- classe ou un rang met les plus hauts niveaux en tête ; une tranche de niveaux ne change pas le tri
function St:PickPart(it)
    if it and self.part and self.part.mode == self.mode and self.part.id == it.id then it = nil end
    if it then
        self.part = { mode = self.mode, id = it.id, label = it.label, lo = it.lo, hi = it.hi, file = it.file }
        self.partVer = nil
        if self.mode ~= "levels" then
            if not self.back then self.back = { self.sort, self.desc } end
            self.sort, self.desc = "level", true
        end
    else
        self:DropPart()
    end
    self.key = nil
    self.fadeAt = GetTime()
    UI:Refresh()
end

-- la barre choisie vaut-elle encore, la liste de guilde relue ? Un rang renommé, déplacé ou vidé, une
-- classe qui n'a plus personne, une tranche de niveaux disparue : elle est retirée. Une tranche dont
-- les bornes ont bougé (le plus haut niveau de la guilde a monté) : elle les suit
function St:CheckPart(snap)
    local part = self.part
    if not part then return end
    if part.mode ~= self.mode then self:DropPart() return end
    if self.partVer == self.ver then return end
    self.partVer = self.ver
    local found
    for _, it in ipairs(St.Split(snap.list, part.mode, snap.max)) do
        if it.id == part.id then found = it break end
    end
    if not found or (part.mode == "ranks" and found.label ~= part.label) then self:DropPart() return end
    if part.mode == "levels" then part.lo, part.hi, part.label = found.lo, found.hi, found.label end
end

-- « Tous les membres » : ni case du haut, ni barre
function St:All()
    self:DropPart()
    if self.sel then self:Pick(nil) return end
    self.key = nil
    self.fadeAt = GetTime()
    UI:Refresh()
end

function St:Pick(key)
    if key and St.snap and St.snap.noLast and key ~= "online" then return end
    if self.sel == key then key = nil end
    self.sel = key
    -- les inactifs : le plus longtemps absent d'abord ; les autres : le plus récent d'abord
    if self.sort == "last" then self.desc = (key == "idle") end
    if self.back and self.back[1] == "last" then self.back[2] = (key == "idle") end
    self.key = nil
    self.fadeAt = GetTime()
    for _, c in ipairs(self.cards) do self:PaintCard(c) end
    UI:Refresh()
end

-- la liste de guilde relue si le jeu en a envoyé une nouvelle (avant le pied de la fenêtre, qui dit
-- quand elle a été lue)
function St:Prepare()
    if self.dirty or not self.snap then
        self.snap = St.Read()
        self.dirty = false
        self.ver = self.ver + 1
        self.key = nil
    end
    return self.snap
end

function St:Fresh()
    if not self.snap then return nil end
    return Tf("Liste de guilde lue %s", W.AgoExact(self.snap.at, UI.now))
end

function St:Layout()
    -- les cartes se partagent la largeur (comme celles de l'Or)
    local PAD = UI.PAD
    local n = #self.cards
    local total = (self.root:GetWidth() or 0) - 2 * PAD
    if total < 300 then total = 900 - 2 * PAD end
    local cw = math.floor((total - (n - 1) * 8) / n)
    for i, c in ipairs(self.cards) do
        c.x = PAD + (i - 1) * (cw + 8)
        c:SetWidth(i < n and cw or (total - (n - 1) * (cw + 8)))
        self:PlaceCard(c, i)
    end
    St.pos = UI.ColumnPos(St.COLS, (self.list:GetWidth() or 480) - T.EDGE)
    self.header:Place(St.pos, T.LEFT)
    for _, row in ipairs(self.list.rows) do UI.PlaceCells(row, St.COLS, St.pos, T.LEFT) end
    -- la hauteur des barres suit celle de la fenêtre
    local shown = 0
    for _, b in ipairs(self.bars) do if b.item then shown = shown + 1 end end
    if shown > 0 then
        self.rowH = self:RowH(shown)
        for _, b in ipairs(self.bars) do if b.item then b.ty = (b.index or 0) * self.rowH end end
    end
    self:PlaceBars(true)
    self:FitSummary()
end

-- la phrase et son bouton tiennent dans la fenêtre : sinon la phrase courte, puis la phrase coupée
function St:FitSummary()
    local s = self.summary
    local long, short = self.sumLong or "", self.sumShort or self.sumLong or ""
    local w = self.root:GetWidth() or 0
    if w < 300 then w = 900 end
    local room = w - (T.dore and (T.TOOL_X + 6) or UI.PAD) - UI.PAD
    if self.all:IsShown() then room = room - 12 - (self.all:GetWidth() or 0) end
    local probe = self.probe
    local function wide(text)
        probe:SetText(text)
        return (probe.GetUnboundedStringWidth and probe:GetUnboundedStringWidth() or probe:GetStringWidth()) or 0
    end
    local text, w = long, wide(long)
    self.sumCut = nil
    if w > room and short ~= long then
        text, w = short, wide(short)
        self.sumCut = "short"
    end
    s:SetText(text)
    -- (la largeur toujours posée : celle de la phrase, deux pixels de marge, ou la place qui reste)
    if w > room then
        s:SetWidth(math.max(60, room))
        self.sumCut = "cut"
    else
        s:SetWidth(math.ceil(w) + 2)
    end
end

-- une carte à son instant de l'ouverture : elle monte de 7 pixels en apparaissant
function St:PlaceCard(c, i)
    local k = 1
    if self.openAt then k = Clamp((GetTime() - self.openAt - (i - 1) * 0.045) / 0.32) end
    local e = Ease(k)
    c:ClearAllPoints()
    c:SetPoint("TOPLEFT", c.x or 0, -(self.cardTop + 7 * (1 - e)))
    c:SetAlpha(e)
end

-- la hauteur d'une barre : toutes tiennent sans défiler, entre 16 et 26 pixels
function St:RowH(n)
    local h = (self.barsHost:GetHeight() or 200)
    if n <= 0 then return 26 end
    return math.max(16, math.min(26, math.floor(h / n)))
end

-- les barres à leur place : snap pose tout de suite (un changement de taille de la fenêtre)
function St:PlaceBars(snap)
    local width = (self.barsHost:GetWidth() or 280)
    for _, b in ipairs(self.bars) do
        if b.item then
            if snap then b.y = b.ty end
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", self.barsHost, "TOPLEFT", 0, -b.y)
            b:SetPoint("TOPRIGHT", self.barsHost, "TOPRIGHT", 0, -b.y)
            b:SetHeight(self.rowH or 26)
            b.label:ClearAllPoints()
            b.label:SetPoint("LEFT", b, "LEFT", 0, 0)
            b.label:SetWidth(self.labelW or 84)
            b.track:ClearAllPoints()
            b.track:SetPoint("LEFT", b.label, "RIGHT", 8, 0)
            b.track:SetPoint("RIGHT", b.pct, "LEFT", -8, 0)
            -- le nombre de joueurs : à gauche des plus hauts niveaux, ou au bord (les niveaux)
            b.count:ClearAllPoints()
            if b.two then b.count:SetPoint("RIGHT", b.top, "LEFT", -St.COL_GAP, 0) else b.count:SetPoint("RIGHT", b, "RIGHT", 0, 0) end
            local right = St.PCT_W + St.COL_GAP + St.COUNT_W + (b.two and (St.COL_GAP + St.TOP_W) or 0)
            local tw = math.max(10, width - (self.labelW or 84) - 8 - 8 - right)
            -- (un nombre qui n'est pas zéro se voit toujours : 6 pixels au moins)
            if b.target <= 0 and b.cur < 0.01 then b.fill:Hide()
            else
                local fw = math.max(6, tw * b.cur)
                b.fill:Show(); b.fill:SetWidth(fw)
                -- (la partie vive : les joueurs au plus haut niveau, 3 pixels au moins s'il y en a)
                if b.two and b.ratio > 0 then b.topBg:Show(); b.topBg:SetWidth(math.min(fw, math.max(3, fw * b.ratio)))
                else b.topBg:Hide() end
            end
        end
    end
end

-- un pas d'animation ; rend vrai tant que quelque chose bouge encore
function St:Step(dt)
    local now = GetTime()
    local moving = false
    -- les cartes et leurs chiffres
    if self.openAt then
        local t = (now - self.openAt) / St.OPEN_T
        for i, c in ipairs(self.cards) do self:PlaceCard(c, i) end
        local e = Ease(Clamp(t))
        for _, c in ipairs(self.cards) do
            if c.n then c.value:SetText(W.Group(math.floor(c.n * e + 0.5))) end
        end
        if t >= 1 and (now - self.openAt) > (#self.cards - 1) * 0.045 + 0.32 then self.openAt = nil else moving = true end
    end
    -- la liste qui réapparaît
    if self.fadeAt then
        local k = Clamp((now - self.fadeAt) / St.FADE_T)
        self.list:SetAlpha(0.15 + 0.85 * Ease(k))
        if k >= 1 then self.fadeAt = nil else moving = true end
    end
    -- les barres : leur longueur et leur place suivent leur cible en douceur
    local a = 1 - math.exp(-dt * 10)
    for _, b in ipairs(self.bars) do
        if b.item then
            if b.wait > 0 then
                b.wait = b.wait - dt
                moving = true
            else
                if math.abs(b.target - b.cur) > 0.002 then b.cur = b.cur + (b.target - b.cur) * a; moving = true else b.cur = b.target end
            end
            if math.abs(b.ty - b.y) > 0.3 then b.y = b.y + (b.ty - b.y) * a; moving = true else b.y = b.ty end
        end
    end
    self:PlaceBars(false)
    return moving
end

function St:Animate()
    local root = self.root
    if root:GetScript("OnUpdate") then return end
    root:SetScript("OnUpdate", function(_, dt)
        if not St:Step(math.min(dt or 0.016, 0.05)) then root:SetScript("OnUpdate", nil) end
    end)
end

function St:Refresh(guild)
    if not guild then
        self.snap = nil
        for _, c in ipairs(self.cards) do c:Hide() end
        self.summary:SetText("")
        self.sumLong, self.sumShort = "", ""
        self:DropPart()
        self.hint:Hide(); self.all:Hide()
        self.colN:Hide(); self.colTop:Hide()
        self.list:SetData({})
        self.empty:SetText(Tr("Tu n'es pas dans une guilde."))
        self.empty:Show()
        for _, b in ipairs(self.bars) do b:Hide(); b.item = nil end
        return
    end
    local snap = self:Prepare()
    if snap.noLast and self.sel and self.sel ~= "online" then self.sel = nil end
    local q = UI.S.search or ""
    self:CheckPart(snap)
    local part = self.part
    local pkey = part and (part.mode .. ":" .. tostring(part.id)) or ""
    local key = self.ver .. "|" .. tostring(self.sel) .. "|" .. self.mode .. "|" .. q .. "|" .. self.sort .. "|" .. tostring(self.desc) .. "|" .. pkey
    if self.key == key then return end
    self.key = key
    local all = snap.list
    local N = #all

    -- les cartes
    local group
    for i, g in ipairs(St.GROUPS) do
        local c = self.cards[i]
        c:Show()
        if g.key == self.sel then group = g end
        local title = Tr(g.title)
        c.label:SetText(T.dore and title or W.Upper(title))
        local unknown = snap.noLast and not g.dot
        local n = 0
        if not unknown then for _, p in ipairs(all) do if St.In(g, p) then n = n + 1 end end end
        c.n = (not unknown and N > 0) and n or nil
        if N == 0 then
            c.value:SetText("?")
            c.sub:SetText(Tr("liste pas encore reçue"))
        elseif unknown then
            c.value:SetText("?")
            c.sub:SetText(Tr("pas donné par le jeu"))
        else
            if not self.openAt then c.value:SetText(W.Group(n)) end
            c.sub:SetText(Tf("%d %% des membres", N > 0 and math.floor(n / N * 100 + 0.5) or 0))
        end
        self:PaintCard(c)
    end

    -- les joueurs choisis
    local set = {}
    if group then for _, p in ipairs(all) do if St.In(group, p) then set[#set + 1] = p end end else set = all end
    local n = #set
    -- ceux de la barre choisie, parmi eux ; top : combien sont au plus haut niveau
    local shown, top = set, 0
    if part then
        shown = {}
        for _, p in ipairs(set) do
            if St.InPart(part, p) then
                shown[#shown + 1] = p
                if snap.max > 0 and p.lvl == snap.max then top = top + 1 end
            end
        end
    end
    if part then
        self.sumLong, self.sumShort = St.Sentence(part, group, #shown, top, snap.max)
        self.all:Show(); self.hint:Hide()
    elseif group then
        -- (« Aucun joueur en ligne » : la phrase de la carte, sa première lettre en majuscule)
        if n == 0 then self.sumLong = (St.Count(group, 0):gsub("^%l", string.upper))
        elseif n == 1 then self.sumLong = St.Count(group, 1)
        else self.sumLong = Tf(group.all, W.Group(n)) end
        self.sumShort = self.sumLong
        self.all:Show(); self.hint:Hide()
    else
        self.sumLong = N > 0 and Tf("Les %s membres de la guilde", W.Group(N)) or Tr("La liste de guilde n'est pas encore arrivée")
        self.sumShort = self.sumLong
        self.all:Hide()
        if N > 0 then self.hint:Show() else self.hint:Hide() end
    end
    self:FitSummary()

    -- la liste : la recherche, puis le tri
    local rows = {}
    for _, p in ipairs(shown) do
        if q == "" or W.Fold(p.name):find(q, 1, true) then rows[#rows + 1] = p end
    end
    local cmp = SORTERS[self.sort] or SORTERS.last
    local desc = self.desc
    if self.sort == "level" then
        -- (à niveau égal : le plus récemment connecté d'abord, dans les deux sens)
        local last = SORTERS.last
        table.sort(rows, function(a, b)
            if a.lvl ~= b.lvl then if desc then return a.lvl > b.lvl end return a.lvl < b.lvl end
            return last(a, b)
        end)
    else
        table.sort(rows, function(a, b) if desc then return cmp(b, a) end return cmp(a, b) end)
    end
    self.header:Mark(self.sort, self.desc)
    -- (la liste de guilde relue toutes les 30 s : la liste garde l'endroit où on l'a fait défiler)
    local view = tostring(self.sel) .. "|" .. pkey .. "|" .. q .. "|" .. self.sort .. "|" .. tostring(self.desc)
    self.list:SetData(rows, view == self.listView)
    self.listView = view
    if #rows == 0 then
        self.empty:SetText(q ~= "" and Tr("Aucun joueur ne correspond à la recherche.") or (N > 0 and Tr("Aucun joueur ici.") or ""))
        self.empty:Show()
    else
        self.empty:Hide()
    end

    -- la répartition (de tous ceux de la case du haut : la barre choisie y reste parmi les autres)
    self.seg:Set(self.mode)
    local items = St.Split(set, self.mode, snap.max)
    St.setN = n
    -- la barre choisie reste parmi les autres, même sans joueur dans la case du haut : un clic la retire
    if part and part.mode == self.mode and self.mode ~= "levels" then
        local there = false
        for _, it in ipairs(items) do if it.id == part.id then there = true break end end
        if not there then
            local ghost = { label = part.label, n = 0, top = 0, id = part.id, file = part.file, r = part.id }
            if self.mode == "classes" then
                ghost.color = UI.ClassColor(part.file)
                ghost.fill = ghost.color
                items[#items + 1] = ghost
            else
                local at = #items + 1
                for k, it in ipairs(items) do if it.r > part.id then at = k break end end
                table.insert(items, at, ghost)
            end
        end
    end
    local two = self.mode ~= "levels" and snap.max > 0
    self.colN:ClearAllPoints()
    self.colN:SetPoint("BOTTOMRIGHT", self.barsHost, "TOPRIGHT", -(two and (St.TOP_W + St.COL_GAP) or 0), 6)
    if #items > 0 then self.colN:Show() else self.colN:Hide() end
    if two and #items > 0 then
        self.colTop:SetText(Tf("Niveau %d", snap.max))
        self.colTop:Show()
    else
        self.colTop:Hide()
    end
    local peak = 1
    for _, it in ipairs(items) do if it.n > peak then peak = it.n end end
    self.rowH = self:RowH(#items)
    -- la colonne des noms : la place du plus long (entre 60 et 120 pixels)
    local widest = 0
    for i = #self.bars + 1, #items do self.bars[i] = St.Bar(self.barsHost) end
    -- (mesuré sans largeur : celle d'avant borne la mesure dans le jeu)
    -- une barre garde sa place d'avant quand on change de carte : elle y glisse (les valeurs d'avant
    -- copiées d'abord : chaque barre est réutilisée par un autre nom)
    local before = {}
    -- (une tranche de niveaux par ses bornes, pas par son nom : une barre garde sa place quand la langue change)
    for _, b in ipairs(self.bars) do if b.item then before[b.item.slot or b.item.label] = { cur = b.cur, y = b.y } end end
    for i, it in ipairs(items) do
        local b = self.bars[i]
        b.label:SetWidth(0)
        b.label:SetText(it.label)
        local w = b.label.GetUnboundedStringWidth and b.label:GetUnboundedStringWidth() or b.label:GetStringWidth()
        widest = math.max(widest, w or 0)
    end
    -- (avec la colonne des plus hauts niveaux, un nom très long laisse 50 pixels à la barre)
    self.labelW = math.max(60, math.min(two and 100 or 120, math.floor(widest + 6)))
    local grow = self.grow
    self.grow = false
    for i, it in ipairs(items) do
        local b = self.bars[i]
        local old = before[it.slot or it.label]
        local cur, y = 0, (i - 1) * self.rowH
        if not grow and old then cur, y = old.cur, old.y end
        b.item = it
        b.two = two
        b.picked = (part ~= nil and part.id == it.id) or false
        local faded = part ~= nil and not b.picked
        local col = it.fill or (T.dore and T.GOLD_DIM or C.accent)
        b.label:SetText(it.label)
        W.Color(b.label, St.Fade(it.color or C.text, faded))
        W.Paint(b.fillBg, St.Fade(two and St.Tone(col) or col, faded))
        W.Paint(b.topBg, St.Fade(col, faded))
        b.pct:SetText(St.Pct(n > 0 and it.n / n * 100 or 0))
        W.Color(b.pct, St.Fade(C.muted, faded))
        b.count:SetText(W.Group(it.n))
        W.Color(b.count, St.Fade(C.text, faded))
        if two then
            b.top:SetText(W.Group(it.top or 0))
            W.Color(b.top, St.Fade(St.Gold(), faded))
            b.top:Show()
        else
            b.top:Hide()
        end
        b.ratio = (two and it.n > 0) and (it.top or 0) / it.n or 0
        b.hot = (b.over and (it.n > 0 or b.picked)) or false
        St.PaintBox(b)
        b.target = it.n / peak
        b.index = i - 1
        b.ty = (i - 1) * self.rowH
        b.cur, b.y = cur, y
        b.wait = grow and ((i - 1) * 0.035 + (self.openAt and 0.1 or 0)) or 0
        b:Show()
    end
    for i = #items + 1, #self.bars do self.bars[i]:Hide(); self.bars[i].item = nil; self.bars[i].picked = false end
    if #items == 0 then
        self.panelEmpty:SetText(N > 0 and Tr("Personne ici.") or "")
        self.panelEmpty:Show()
    else
        self.panelEmpty:Hide()
    end
    self:PlaceBars(false)
    self:Animate()
end

-- La langue change (2.13.0) : les cartes, la phrase, la liste et la répartition sont refaites au
-- rafraîchissement qui suit (leurs textes, leurs nombres groupés, les tranches de niveaux) ; la barre
-- choisie reprend le nom de sa tranche dans la nouvelle langue
ns.OnLang(function() St.key, St.partVer = nil, nil end)

ns.AddEN({
    -- les cartes
    ["En ligne"] = "Online",
    ["Les membres connectés en ce moment."] = "Members online right now.",
    ["aucun joueur en ligne"] = "no players online",
    ["1 joueur en ligne"] = "1 player online",
    ["%s joueurs en ligne"] = "%s players online",
    ["Les %s joueurs en ligne"] = "The %s players online",
    ["Actifs sur 8 h"] = "Active in last 8h",
    ["Les membres en ligne ou connectés ces 8 dernières heures."] = "Members online now or in the last 8 hours.",
    ["aucun joueur connecté ces 8 dernières heures"] = "no players active in the last 8 hours",
    ["1 joueur connecté ces 8 dernières heures"] = "1 player active in the last 8 hours",
    ["%s joueurs connectés ces 8 dernières heures"] = "%s players active in the last 8 hours",
    ["Les %s joueurs connectés ces 8 dernières heures"] = "The %s players active in the last 8 hours",
    ["Actifs sur 24 h"] = "Active in last 24h",
    ["Les membres en ligne ou connectés ces 24 dernières heures."] = "Members online now or in the last 24 hours.",
    ["aucun joueur connecté ces 24 dernières heures"] = "no players active in the last 24 hours",
    ["1 joueur connecté ces 24 dernières heures"] = "1 player active in the last 24 hours",
    ["%s joueurs connectés ces 24 dernières heures"] = "%s players active in the last 24 hours",
    ["Les %s joueurs connectés ces 24 dernières heures"] = "The %s players active in the last 24 hours",
    ["Actifs sur 7 jours"] = "Active in last 7 days",
    ["Les membres en ligne ou connectés ces 7 derniers jours."] = "Members online now or in the last 7 days.",
    ["aucun joueur connecté ces 7 derniers jours"] = "no players active in the last 7 days",
    ["1 joueur connecté ces 7 derniers jours"] = "1 player active in the last 7 days",
    ["%s joueurs connectés ces 7 derniers jours"] = "%s players active in the last 7 days",
    ["Les %s joueurs connectés ces 7 derniers jours"] = "The %s players active in the last 7 days",
    ["Inactifs depuis 30 j"] = "Inactive 30+ days",
    ["Les membres qui ne se sont pas connectés depuis 30 jours ou plus."] = "Members who haven't logged in for 30 days or more.",
    ["aucun joueur absent depuis 30 jours ou plus"] = "no players away for 30 days or more",
    ["1 joueur absent depuis 30 jours ou plus"] = "1 player away for 30 days or more",
    ["%s joueurs absents depuis 30 jours ou plus"] = "%s players away for 30 days or more",
    ["Les %s joueurs absents depuis 30 jours ou plus"] = "The %s players away for 30 days or more",
    ["aucun joueur"] = "no players",
    ["1 joueur"] = "1 player",
    ["%s joueurs"] = "%s players",
    ["Le jeu ne donne pas la dernière connexion des membres : ce chiffre n'est pas connu."] = "The game doesn't give members' last online time, so this number isn't known.",
    ["Le jeu donne la dernière connexion à l'heure près."] = "The game gives the last online time to the nearest hour.",
    ["Clic : revoir tous les membres."] = "Click to show all members again.",
    ["Clic : ne voir que ces joueurs."] = "Click to show only these players.",
    ["liste pas encore reçue"] = "roster not received yet",
    ["pas donné par le jeu"] = "not given by the game",
    ["%d %% des membres"] = "%d%% of members",
    -- les colonnes de la liste
    ["Joueur"] = "Player",
    ["Rang"] = "Rank",
    ["Niveau"] = "Level",
    ["Connexion"] = "Last online",
    ["Dernière connexion"] = "Last online",
    ["Donnée par le jeu à l'heure près."] = "Given by the game to the nearest hour.",
    -- la dernière connexion (comme W.Ago)
    ["en ligne"] = "online",
    ["il y a moins d'1 h"] = "under 1h ago",
    ["il y a %d h"] = "%dh ago",
    ["hier"] = "yesterday",
    ["il y a %d j"] = "%dd ago",
    ["il y a %d mois"] = "%dmo ago",
    ["il y a %d an"] = "%dy ago",
    ["il y a %d ans"] = "%dy ago",
    -- les tranches de niveaux et la phrase d'une barre choisie
    ["%d à %d"] = "%d-%d",
    ["Niveau %d"] = "Level %d",
    ["Niveaux %d à %d"] = "Levels %d-%d",
    ["%s : %s"] = "%s: %s",
    ["%s, dont %s niveau %d"] = "%s, %s at level %d",
    ["%s, dont aucun niveau %d"] = "%s, none at level %d",
    -- les bulles
    ["%s niveau %s, %s"] = "%s, level %s, %s",
    ["Dernière connexion %s"] = "Last online %s",
    ["Clic : ouvrir la fiche."] = "Click to open the profile.",
    ["%s joueur sur %s"] = "%s of %s player",
    ["%s joueurs sur %s"] = "%s of %s players",
    ["dont %s niveau %d"] = "%s at level %d",
    ["dont aucun niveau %d"] = "none at level %d",
    ["Clic : retirer ce filtre."] = "Click to remove this filter.",
    -- l'écran
    ["Tous les membres"] = "All members",
    ["clic sur une case ou sur une barre pour ne voir que ces joueurs"] = "click a card or a bar to show only these players",
    ["Classes"] = "Classes",
    ["Rangs"] = "Ranks",
    ["Niveaux"] = "Levels",
    ["Joueurs"] = "Players",
    ["Liste de guilde lue %s"] = "Guild roster read %s",
    ["Tu n'es pas dans une guilde."] = "You're not in a guild.",
    ["Les %s membres de la guilde"] = "All %s guild members",
    ["La liste de guilde n'est pas encore arrivée"] = "The guild roster hasn't arrived yet",
    ["Aucun joueur ne correspond à la recherche."] = "No players match your search.",
    ["Aucun joueur ici."] = "No players here.",
    ["Personne ici."] = "Nobody here.",
})
