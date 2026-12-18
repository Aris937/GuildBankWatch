-- Guild Bank Watch - Fenêtre
--
-- Quatre vues et une fiche :
--   Historique    toutes les lignes, filtres par type et par onglet, recherche
--   Membres       le bilan de chacun (déposé, retiré, solde), trié comme on veut
--   Gualeux       ceux dont le comportement ressemble à celui d'un preneur, avec les raisons
--                 (l'onglet « À surveiller » jusqu'à la 2.4.0)
--   Onglets       ce qui entre et sort de chaque onglet, qui y prend le plus
--   Loterie       un tirage au sort parmi ceux qui ont donné de l'or (Lottery.lua, 2.6.0)
--   Fiche         tout sur un joueur : son bilan, ses raisons, ce qu'il retire, son historique

local ADDON, ns = ...
local GBW, A, W, T = ns.GBW, ns.A, ns.W, ns.T        -- T : le thème de la fenêtre (Themes.lua)
local C, F = W.C, W.F
-- Les textes (2.13.0) : écrits en français, traduits au moment de les montrer (ns.Tr, Core.lua) ; les
-- textes fixes par W.Label et les boutons, qui les remettent au changement de langue. Les caches des
-- vues comptent la langue dans leur clé : ils se refont dans la nouvelle langue.
local Tr, Tf = ns.Tr, ns.Tf
local UI = {}
ns.UI = UI

local S = { view = "history", period = "30", search = "", kind = "all", tab = "all",
    sort = "risk", desc = true }
UI.S = S

local frame
local V = {}
UI.V = V
local navTabs, periodChips = {}, {}
local HEADER_H, NAV_H, FOOT_H, PAD = 52, 36, 28, 14     -- (PAD : selon le thème, posé par Build)
local GOLD_ICON = "Interface\\Icons\\INV_Misc_Coin_01"
-- la petite coche verte à côté du pseudo de ceux qui ont l'addon
local ADDON_MARK = "  |TInterface\\RaidFrame\\ReadyCheck-Ready:13:13:0:0|t"
local function Marked(name, key)
    return GBW.HasAddon(UI.guild, key) and (name .. ADDON_MARK) or name
end
local QUESTION_ICON = 134400

-- ---------------------------------------------------------------------------
-- Petites aides
-- ---------------------------------------------------------------------------
local classColors = {}
local function ClassColor(class)
    if not class then return C.text end
    local c = classColors[class]
    if c then return c end
    local rc = RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    c = rc and { rc.r, rc.g, rc.b, 1 } or C.text
    classColors[class] = c
    return c
end

local function ItemIcon(id)
    if not id then return QUESTION_ICON end
    local icon = C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(id)
    if not icon and GetItemIcon then icon = GetItemIcon(id) end
    return icon or QUESTION_ICON
end

local function ItemColor(id)
    local q = id and C_Item and C_Item.GetItemQualityByID and C_Item.GetItemQualityByID(id)
    local c = q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
    if c then return c.r, c.g, c.b end
    return C.text[1], C.text[2], C.text[3]
end

local function ItemString(id, ls)
    return "item:" .. (ls or tostring(id))
end

local function ItemLink(id, ls, name)
    local _, link = A.ItemInfo(ItemString(id, ls))
    if link then return link end
    return "|cffffffff|H" .. ItemString(id, ls) .. "|h[" .. (name or "?") .. "]|h|r"
end

-- Le nom d'un objet, dans la langue de celui qui regarde : celui que le jeu donne pour son numéro.
-- Le nom gardé avec la ligne est celui du joueur qui l'a lue, parfois dans une autre langue (les
-- versions d'avant la 2.3 l'envoyaient) : il ne sert que tant que le jeu ne connaît pas l'objet.
local function NameAt(E, i)
    local id = E.id[i]
    if id then
        local name
        if C_Item and C_Item.GetItemNameByID then name = C_Item.GetItemNameByID(id)
        else name = A.ItemInfo(id) end                 -- (un jeu sans C_Item.GetItemNameByID)
        if name then
            if not E.name[i] then E.name[i] = name end
            return name
        end
        if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
    end
    return E.name[i] or nil
end

-- le nom d'un onglet dans la langue choisie (« Onglet 3 », gardé en français, devient « Tab 3 »)
local function TabName(guild, tab)
    if not tab then return "?" end
    return GBW.TabLabel(guild.tabNames[tab] or ("Onglet " .. tab))
end

-- le nom d'un joueur tel qu'il est montré (celui que le jeu ne nommait pas encore : dans la langue choisie)
local function Who(key) return GBW.WhoLabel(GBW.Short(key)) end

-- { nom de l'action, couleur, titre de l'infobulle d'une ligne d'or } (des clés : traduits à l'affichage)
local ACTION = {
    deposit        = { "Dépôt", C.green, "Dépôt d'or" },
    withdraw       = { "Retrait", C.red, "Retrait d'or" },
    move           = { "Déplacement", C.muted },
    repair         = { "Réparation", C.repair, "Réparation d'or" },
    withdrawForTab = { "Achat d'onglet", C.tabBuy, "Achat d'onglet d'or" },
    buyTab         = { "Achat d'onglet", C.tabBuy, "Achat d'onglet d'or" },
    depositSummary = { "Dépôt auto", C.green, "Dépôt auto d'or" },
}

local DEFAULT_W, DEFAULT_H = 900, 560
-- les huit colonnes de Membres tiennent ; Statistiques (2.10.0) : la phrase d'une classe choisie avec
-- une case du haut et « Tous les membres » tiennent à côté de la recherche, dans le thème Doré
local MIN_W = 900
local MIN_H = 560      -- les trois rangées de cartes des Onglets (Doré) et le mur des trophées (3.3.0) tiennent

-- « 3 objets » dans la langue choisie (Widgets.lua)
local Plural = W.Plural
-- une phrase qui commence par un nombre : sa clé au singulier ou au pluriel, le nombre groupé dedans
local function Count(n, one, many) return Tf(W.One(n) and one or many, W.Group(n)) end
-- « 3 fois » (en anglais « 3 times », « once »)
local function Times(n) return string.format(Tr("%s fois", W.One(n) and "one" or nil), W.Group(n)) end

-- colonnes : { field, label, w = largeur fixe ou flex = part du reste, min, justify }
local function ColumnPos(spec, width)
    local fixed, flex, gap = 0, 0, 10
    for _, c in ipairs(spec) do
        if c.flex then flex = flex + c.flex else fixed = fixed + c.w end
    end
    local free = width - fixed - gap * (#spec - 1)
    local x, pos = 0, {}
    for i, c in ipairs(spec) do
        local w = c.flex and math.max(c.min or 60, math.floor(free * c.flex / flex)) or c.w
        pos[i] = { x = x, w = w }
        x = x + w + gap
    end
    return pos
end

local function PlaceCells(row, spec, pos, left)
    for i, c in ipairs(spec) do
        local fs = row[c.field]
        local x, w = left + pos[i].x, pos[i].w
        if c.icon then
            local icon = row[c.icon]
            icon:ClearAllPoints()
            icon:SetPoint("LEFT", row, "LEFT", x, 0)
            x, w = x + 24, w - 24
        end
        fs:ClearAllPoints()
        fs:SetPoint("LEFT", row, "LEFT", x, 0)
        fs:SetWidth(math.max(10, w))
        fs:SetJustifyH(c.justify or "LEFT")
    end
end

-- en-tête de colonnes ; onSort(field) rend les colonnes cliquables
-- Thème Doré : une bande foncée, les titres dorés en police du jeu, une flèche sur la colonne triée.
-- Les titres (label) et les lignes de leur infobulle (tip) sont des clés, traduites ici (W.Label, W.Tip) ;
-- aussi pour les vues des autres fichiers (Loterie, Statistiques, Coûts).
local function Header(parent, spec, onSort)
    local h = CreateFrame("Frame", nil, parent)
    local hh = T.dore and 26 or 24
    h:SetHeight(hh)
    if T.dore then
        T.HeadBand(h)
    elseif not W.Poli() then
        local line = W.Line(h)
        line:SetPoint("BOTTOMLEFT")
        line:SetPoint("BOTTOMRIGHT", -10, 0)
    end
    h.cells = {}
    for i, c in ipairs(spec) do
        local b = CreateFrame("Button", nil, h)
        b:SetHeight(hh)
        b.label = W.Text(b, T.dore and F.head or F.tiny, T.HEAD_OFF, c.justify or "LEFT")
        b.label:SetAllPoints()
        W.Label(b.label, c.label, not T.dore and W.Upper or nil)
        b.field = c.sort
        if T.dore and onSort and c.sort then T.HeadArrow(b, c.justify) end
        if onSort and c.sort then
            b:SetScript("OnClick", function(self) onSort(self.field) end)
            b:SetScript("OnEnter", function(self) W.Color(self.label, T.HEAD_HOT); if c.tip then W.Tip(self, c.tip, "ANCHOR_TOP") end end)
            b:SetScript("OnLeave", function(self) W.Color(self.label, self.active and T.HEAD_ON or T.HEAD_OFF); W.Untip(self) end)
        elseif c.tip then
            b:SetScript("OnEnter", function(self) W.Tip(self, c.tip, "ANCHOR_TOP") end)
            b:SetScript("OnLeave", function(self) W.Untip(self) end)
        end
        h.cells[i] = b
    end
    -- le titre d'une colonne à icône : au-dessus du texte (Simple), de l'icône (Doré)
    local shift = T.dore and 0 or 24
    function h:Place(pos, left)
        for i, b in ipairs(self.cells) do
            b:ClearAllPoints()
            b:SetPoint("LEFT", self, "LEFT", left + pos[i].x + (spec[i].icon and shift or 0), 0)
            b:SetWidth(math.max(10, pos[i].w - (spec[i].icon and shift or 0)))
        end
    end
    -- desc : le tri du plus grand au plus petit (la flèche du thème Doré pointe alors en bas)
    function h:Mark(field, desc)
        for _, b in ipairs(self.cells) do
            b.active = (b.field ~= nil and b.field == field)
            W.Color(b.label, b.active and T.HEAD_ON or T.HEAD_OFF)
            if b.arrow then T.HeadMark(b, b.active, desc) end
        end
    end
    return h
end

-- pastille de risque ; big : celle de la fiche, plus haute (thème Doré : arrondie et bordée)
local function Pill(parent, big)
    local p = CreateFrame("Frame", nil, parent)
    local h = (T.dore and big) and 22 or 18
    p:SetSize(70, h)
    if T.dore then
        T.PillShape(p, h)
    else
        p.bg, p.edge = W.Panel(p, C.btn, C.btnEdge, 99)
    end
    p.text = W.Text(p, (T.dore and big) and F.small or F.tiny, C.text, "CENTER")
    p.text:SetPoint("CENTER", 0, 0)
    local pad = T.dore and (big and 22 or 18) or 16
    -- state : le choix des officiers ("white", "watch", "ok"), qui passe avant la note
    function p:Set(level, state, long)
        local key, label
        if state == "white" then key, label = "ign", "Liste blanche"
        elseif state == "watch" then key, label = "watch", "Surveillé"
        elseif state == "ok" then key, label = "ok", "Validé"
        elseif level == "high" then key, label = "high", long and "Gualeux confirmé" or "Gualeux"
        elseif level == "mid" then key, label = "mid", long and "Gualeux potentiel" or "Potentiel"
        elseif long then key, label = "low", "Rien à signaler" end
        if key then
            -- (contexte « pill » : un état, « Gualeux » y dit un joueur et non l'onglet)
            self.text:SetText(Tr(label, "pill"))
            T.PillColors(self, key)
            self:Show()
        else
            self:Hide()
        end
        self:SetWidth(math.floor((self.text:GetStringWidth() or 40) + pad))
    end
    return p
end

-- ---------------------------------------------------------------------------
-- Les choix des officiers sur un joueur, les mêmes chez tous les officiers
-- ---------------------------------------------------------------------------
-- { clé, bouton, bouton allumé, titre de l'infobulle, ce qu'il fait, le choix fait (son auteur dans %s) }
-- (des clés de traduction : traduites au moment de les montrer)
local CHOICES = {
    { "ok", "Valider", "Validé", "Valider : vu, c'est normal",
        "Sort de la liste des gualeux et n'y revient qu'en cas de récidive : seules comptent alors ses actions de plus d'une heure après la validation (le journal de la banque ne date qu'à l'heure près).",
        "Validé %s. Clic : annuler." },
    { "watch", "Surveiller", "Surveillé", "Surveillance accrue",
        "Toujours en tête de la liste des gualeux, même sans rien de suspect.",
        "Surveillé %s. Clic : annuler." },
    { "white", "Liste blanche", "Liste blanche", "Liste blanche",
        "Pour un membre de confiance qui retire pour la guilde (consommables de raid, artisanat). Ne sort plus jamais en gualeux ; son historique reste visible.",
        "Liste blanche %s. Clic : annuler." },
}

-- qui a fait le choix et quand : « par Aldric le 18/11 », glissé dans la phrase qui dit le choix
local function Said(v)
    local by = GBW.Short(v.by or "?")
    if (v.t or 0) <= 0 then return Tf("par %s", by) end
    return Tf("par %s le %s", by, W.Date("%d/%m", v.t))
end

-- l'état d'un joueur du bilan : son choix, sauf un validé qui a recommencé (sa note revient)
local function StateOf(m)
    if not m then return nil end
    if m.ignored then return "white" end
    if m.watched then return "watch" end
    if m.validated then return "ok" end
    return nil
end

-- Les trois boutons, de droite à gauche depuis le coin haut droit de parent (x, y) ; keyOf() rend le
-- joueur. set.v : le choix du joueur montré (pour l'infobulle).
local function ChoiceButtons(parent, h, font, keyOf, x, y)
    local set = {}
    local prev
    for i = #CHOICES, 1, -1 do
        local c = CHOICES[i]
        local b = W.Choice(parent, c[2], function() UI:Decide(keyOf(), c[1]) end, { h = h, font = font, pad = T.dore and 16 or 14 })
        b.tip = function(tt)
            tt:SetText(Tr(c[4]), 1, 1, 1)
            tt:AddLine(Tr(c[5]), 0.80, 0.82, 0.86, true)
            tt:AddLine(Tr("Pour tous les officiers."), 0.55, 0.58, 0.64)
            local v = set.v
            if v and v.s == c[1] then
                tt:AddLine(" ")
                tt:AddLine(Tf(c[6], Said(v)), C.accent[1], C.accent[2], C.accent[3], true)
            end
        end
        if prev then b:SetPoint("RIGHT", prev, "LEFT", -6, 0) else b:SetPoint("TOPRIGHT", parent, "TOPRIGHT", x, y) end
        set[c[1]] = b
        prev = b
    end
    set.first = prev
    return set
end

-- allume le bouton du choix v (nil : aucun)
local function MarkChoice(set, v)
    set.v = v
    for _, c in ipairs(CHOICES) do
        local on = v ~= nil and v.s == c[1]
        local b = set[c[1]]
        b:SetLabel(Tr(on and c[3] or c[2]))
        b:SetOn(on)
    end
end

-- le choix d'un officier : le même bouton une seconde fois l'annule
function UI:Decide(key, kind)
    local guild = UI.guild
    if not guild or not key then return end
    local v = GBW.Verdict(guild, key)
    GBW.SetVerdict(guild, key, (not v or v.s ~= kind) and kind or nil)
    UI:Refresh()
end

local function Signed(c)
    if c > 0 then return W.Hex(C.green) .. "+" .. W.Money(c, true) .. "|r" end
    if c < 0 then return W.Hex(C.red) .. W.Money(c, true) .. "|r" end
    return W.Hex(C.muted) .. "0|r"
end

local OBJECT_TIP = { "Valeur estimée des objets",
    "Ce que valent les objets déposés ou retirés : au prix de l'hôtel des ventes si Auctionator ou TSM est installé, sinon au prix chez le marchand. Ce n'est pas de l'or sorti de la banque." }
local GOLD_TIP = { "Or",
    "L'or vraiment déposé ou retiré à la banque. Les réparations payées par la banque n'y sont pas comptées." }
local VALUE_TIP = { "Valeur estimée",
    "Les objets sont comptés au prix de l'hôtel des ventes si Auctionator ou TSM est installé, sinon au prix chez le marchand. L'or compte pour sa valeur." }

-- ---------------------------------------------------------------------------
-- Filtre de l'historique
-- ---------------------------------------------------------------------------
local lowWho, lowName = {}, {}
local function Matcher(guild, member)
    local E = guild.E
    local KT, WHO, NM, TAB, ID, V = E.kt, E.who, E.name, E.tab, E.id, E.v
    local KTI, Key, Fold = GBW.KT, GBW.Key, W.Fold
    local kindF, tabF, q = S.kind, S.tab, S.search
    -- le joueur que le jeu ne nommait pas encore se cherche sous le nom montré, dans la langue choisie
    local unknown, unknownShown = GBW.UNKNOWN, Fold(GBW.WhoLabel(GBW.UNKNOWN))
    return function(i)
        if V[i] == -1 then return false end           -- une ligne démentie n'est plus montrée
        local info = KTI[KT[i]]
        local kind, ttype = info.kind, info.type
        if kind == "gap" then return false end            -- un trou possible n'est jamais montré
        if member and Key(WHO[i]) ~= member then return false end
        if kindF == "withdraw" then
            if ttype ~= "withdraw" and ttype ~= "repair" and ttype ~= "withdrawForTab" then return false end
        elseif kindF == "deposit" then
            if ttype ~= "deposit" and ttype ~= "depositSummary" then return false end
        elseif kindF == "money" then
            if kind ~= "money" then return false end
        end
        if tabF ~= "all" then
            if tabF == "money" then
                if kind ~= "money" then return false end
            elseif kind ~= "item" or TAB[i] ~= tabF then
                return false
            end
        end
        if q ~= "" then
            local w = WHO[i]
            local lw = (w == unknown) and unknownShown or lowWho[w]
            if not lw then lw = Fold(w); lowWho[w] = lw end
            if not lw:find(q, 1, true) then
                local nm = (ID[i] and NameAt(E, i)) or NM[i]
                if not nm or kind ~= "item" then return false end
                local ln = lowName[nm]
                if not ln then ln = Fold(nm); lowName[nm] = ln end
                if not ln:find(q, 1, true) then return false end
            end
        end
        return true
    end
end

-- remplit la liste d'une vue avec les lignes qui passent le filtre (les plus récentes d'abord)
local function FillHistory(view, guild, member)
    local base = table.concat({ tostring(guild), S.period, S.kind, tostring(S.tab), S.search, member or "" }, "|")
    -- (la langue : la liste se refait, ses textes aussi, sans revenir en haut)
    local key = base .. "|" .. GBW.dataVersion .. "|" .. ns.Lang()
    if view.key == key then view.list:Update(); return end
    if view.job then A.Cancel(view.job); view.job = nil end
    local keep = (view.base == base)
    local T = guild.E.t
    local since = A.Since(S.period)
    local first = since and GBW.LowerBound(T, since) or 1
    local last = #T
    local match = Matcher(guild, member)
    view.busy = true
    view.job = A.Spawn(last - first + 1, function(check)
        local out = {}
        for i = last, first, -1 do
            if check and i % 512 == 0 then check() end
            if match(i) then out[#out + 1] = i end
        end
        return out
    end, function(out)
        view.job, view.busy = nil, false
        view.key, view.base, view.data = key, base, out
        view.list:SetData(out, keep)
        if view.AfterFill then view:AfterFill(out) end
    end)
    if view.busy and view.Busy then view:Busy() end
end

-- ---------------------------------------------------------------------------
-- Lignes d'historique (vue Historique et fiche d'un joueur)
-- ---------------------------------------------------------------------------
-- L'objet est la dernière colonne (rien à sa droite : pas de vide entre un nom court et la suite),
-- sa quantité juste devant lui.
local HIST_COLS = {
    { field = "when", label = "Quand", w = 78 },
    { field = "who", label = "Joueur", w = 138 },
    { field = "act", label = "Action", w = 84 },
    { field = "tab", label = "Onglet", w = 104 },
    { field = "qty", label = "Qté", w = 40, justify = "RIGHT" },
    { field = "item", icon = "icon", label = "Objet", flex = 1, min = 160 },
}
local PROF_COLS = {
    { field = "when", label = "Quand", w = 78 },
    { field = "act", label = "Action", w = 84 },
    { field = "tab", label = "Onglet", w = 104 },
    { field = "qty", label = "Qté", w = 40, justify = "RIGHT" },
    { field = "item", icon = "icon", label = "Objet", flex = 1, min = 160 },
}
T.Widths(HIST_COLS, { 80, 128, 88, 108, 40 })
T.Widths(PROF_COLS, { 80, 88, 108, 40 })

local function HistEnter(row)
    row.hl:Show()
    local i, guild = row.datum, UI.guild
    if not i or not guild or not guild.E.t[i] then return end
    local E = guild.E
    local info = GBW.KT[E.kt[i]]
    local key = GBW.Key(E.who[i])
    GameTooltip:SetOwner(row, "ANCHOR_NONE")
    GameTooltip:ClearAllPoints()
    GameTooltip:SetPoint("BOTTOMLEFT", row.icon, "TOPLEFT", 0, 4)
    local a = ACTION[info.type]
    if info.kind == "item" then
        local _, _, ls = GBW.DecodeEx(E.ex[i])
        if E.id[i] then GameTooltip:SetHyperlink(ItemString(E.id[i], ls)) else GameTooltip:SetText(E.name[i] or Tr("Objet inconnu")) end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(Tf("%s de %s par %s, le %s", a and Tr(a[1]) or info.type, E.n[i] or 0, Who(key), W.When(E.t[i])),
            0.8, 0.82, 0.86, true)
        GameTooltip:AddLine(Tr("Clic : fiche du joueur. Maj + clic : lien dans la discussion."), 0.55, 0.58, 0.64, true)
    else
        GameTooltip:SetText(a and (a[3] and Tr(a[3]) or (a[1] .. " d'or")) or (info.type .. " d'or"), 1, 1, 1)
        GameTooltip:AddLine(Tf("%s par %s, le %s", W.Money(E.n[i]), Who(key), W.When(E.t[i])), 0.8, 0.82, 0.86, true)
        local s = info.type == "deposit" and ns.L and ns.L.GiftOf and ns.L.GiftOf(guild, i)
        if s then
            local c = C.lottery
            GameTooltip:AddLine(ns.L.GiftText(s), c[1], c[2], c[3], true)
        end
        GameTooltip:AddLine(Tr("Clic : fiche du joueur."), 0.55, 0.58, 0.64, true)
    end
    if E.v[i] == 1 and GBW.TrustCounts(guild, i) then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(Tf("Vue par %s, dans les rangs de confiance : elle compte.", GBW.Short(E.rd[i])),
            0.8, 0.82, 0.86, true)
    elseif E.v[i] == 1 then
        local rd = E.rd[i] or "?"
        local text
        if rd:sub(1, 1) == "*" then
            text = Tf("Non vérifiée : reçue dans l'historique de %s. Elle sera vérifiée dès qu'un officier la verra, et ne compte pas dans les bilans d'ici là.",
                GBW.Short(rd:sub(2)))
        else
            text = Tf("Non vérifiée : vue seulement par %s. Elle sera vérifiée dès qu'un officier ou un autre joueur la verra, et ne compte pas dans les bilans d'ici là.",
                GBW.Short(rd))
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(text, C.orange[1], C.orange[2], C.orange[3], true)
    elseif E.cf[i] then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(Tf("Vue par deux joueurs : %s et %s.", GBW.Short(E.rd[i] or "?"), GBW.Short(E.cf[i])),
            0.55, 0.58, 0.64, true)
    end
    GameTooltip:Show()
end

local function HistClick(row)
    local i, guild = row.datum, UI.guild
    if not i or not guild or not guild.E.t[i] then return end
    local E = guild.E
    local info = GBW.KT[E.kt[i]]
    if info.kind == "gap" then return end
    if info.kind == "item" and IsModifiedClick and IsModifiedClick("CHATLINK") then
        local _, _, ls = GBW.DecodeEx(E.ex[i])
        if E.id[i] then
            local link = ItemLink(E.id[i], ls, E.name[i])
            if HandleModifiedItemClick then HandleModifiedItemClick(link)
            elseif ChatEdit_InsertLink then ChatEdit_InsertLink(link) end
        end
        return
    end
    UI:Open("profile", GBW.Key(E.who[i]))
end

local function HistMake(row)
    row.when = W.Text(row, F.small, C.muted)
    row.who  = W.Text(row, F.body, C.text)
    row.act  = W.Text(row, F.small, C.text)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(18, 18)
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    if T.dore then T.Ring(row, T.BLACK, 1, "ARTWORK", row.icon) end
    row.item = W.Text(row, F.body, C.text)
    row.qty  = W.Text(row, F.body, C.text, "RIGHT")
    row.tab  = W.Text(row, F.small, C.muted)
    row:SetScript("OnEnter", HistEnter)
    row:SetScript("OnLeave", function(self) self.hl:Hide(); W.Untip(self) end)
    row:SetScript("OnClick", HistClick)
    local view = row.list.view
    if view.pos then PlaceCells(row, view.cols, view.pos, T.LEFT) end
end

local function HistFill(row, i)
    local guild = UI.guild
    local E = guild.E
    local info = GBW.KT[E.kt[i]]
    row.when:SetText(W.Ago(E.t[i], UI.now))
    local key = GBW.Key(E.who[i])
    local m = guild.members[key]
    row.who:SetText(Who(key))
    W.Color(row.who, ClassColor(m and m.c))
    local a = ACTION[info.type]
    row.act:SetText(a and Tr(a[1]) or info.type)
    W.Color(row.act, a and a[2] or C.text)
    if info.kind == "money" then
        row.icon:SetTexture(GOLD_ICON)
        -- un don fait pendant un jackpot (2.19.2) : dit après la somme, en jaune ; ses dons demandés à
        -- celui qui l'a tiré quand ils pourraient le dire
        local text = W.Money(E.n[i])
        local L = info.type == "deposit" and ns.L
        if L and L.GiftOf then
            local s, want = L.GiftOf(guild, i)
            if s then text = text .. "   " .. W.Hex(C.lottery) .. Tr("durant une loterie") .. "|r"
            elseif want then L.AskGifts(guild, want) end
        end
        row.item:SetText(text)
        W.Color(row.item, C.text)
        row.qty:SetText("")
        row.tab:SetText(Tr("Or"))
    else
        local id = E.id[i]
        row.icon:SetTexture(ItemIcon(id))
        -- (sans numéro : une action lue sans son objet par un client qui ne le connaissait pas)
        local name = NameAt(E, i) or (id and Tf("Objet %s", id)) or Tr("Objet inconnu")
        row.qty:SetText("x" .. (E.n[i] or 0))
        if info.type == "move" then
            local t1, t2 = GBW.DecodeEx(E.ex[i])
            row.tab:SetText(TabName(guild, t1))
            name = Tf("%s, vers %s", name .. W.Hex(C.muted), TabName(guild, t2)) .. "|r"
        else
            row.tab:SetText(TabName(guild, E.tab[i]))
        end
        row.item:SetText(name)
        row.item:SetTextColor(ItemColor(id))
    end
    -- une ligne qu'un seul témoin a vue : dite à la place de l'onglet (l'onglet reste dans l'infobulle) ;
    -- pas si ce témoin est dans les rangs de confiance
    if E.v[i] == 1 and not GBW.TrustCounts(guild, i) then
        row.tab:SetText(Tr("non vérifiée"))
        W.Color(row.tab, C.orange)
    else
        W.Color(row.tab, C.muted)
    end
end

-- thème Doré : la liste et ses titres dans un puits (view.well), que la vue place
local function HistoryList(view, parent, cols)
    view.cols = cols
    if T.dore then view.well = T.Well(parent); parent = view.well end
    view.header = Header(parent, cols)
    view.list = W.List(parent, 26, HistMake, HistFill)
    view.list.view = view
    if T.dore then T.InWell(view.well, view.header, view.list) end
    view.empty = W.Text(parent, F.body, T.EMPTY, "CENTER")
    view.empty:SetPoint("CENTER", view.list, "CENTER", 0, 0)
    view.empty:SetWordWrap(true)
    view.empty:SetWidth(460)
end

local function LayoutHistory(view)
    view.pos = ColumnPos(view.cols, (view.list:GetWidth() or 800) - T.EDGE)
    view.header:Place(view.pos, T.LEFT)
    for _, row in ipairs(view.list.rows) do PlaceCells(row, view.cols, view.pos, T.LEFT) end
end

-- ---------------------------------------------------------------------------
-- Vue : Historique
-- ---------------------------------------------------------------------------
local H = {}
V.history = H

function H:Build(parent)
    local root = CreateFrame("Frame", nil, parent)
    root:SetAllPoints()
    root:Hide()
    self.root = root

    -- les filtres ; thème Doré : dans la bande des outils, après la recherche
    local bar = CreateFrame("Frame", nil, root)
    bar:SetPoint("TOPLEFT", T.dore and T.TOOL_X or PAD, T.dore and -7 or -10)
    bar:SetPoint("TOPRIGHT", -PAD, T.dore and -7 or -10)
    bar:SetHeight(T.dore and 26 or 24)
    -- (« Tout » dit ici « toutes les lignes », pas « toute la période » : son propre contexte)
    local kinds = { { "all", "Tout", ctx = "kind" }, { "withdraw", "Retraits" }, { "deposit", "Dépôts" }, { "money", "Or" } }
    local function pick(key) S.kind = key; UI:Refresh() end
    local prev
    if T.dore then
        prev = T.Segment(bar, kinds, pick)
        prev:SetPoint("LEFT", 0, 0)
        self.kinds = prev.buttons
    else
        self.kinds = {}
        for _, k in ipairs(kinds) do
            local key = k[1]
            local c = W.Chip(bar, k[2], function() pick(key) end, k.ctx)
            if prev then c:SetPoint("LEFT", prev, "RIGHT", W.ChipGap(), 0) else c:SetPoint("LEFT", W.Poli() and 2 or 0, 0) end
            self.kinds[key] = c
            prev = c
        end
        local list = {}
        for _, k in ipairs(kinds) do list[#list + 1] = self.kinds[k[1]] end
        W.ChipGroup(bar, list)
    end
    self.tabBtn = W.Button(bar, "Onglet : tous", function(b) H:TabMenu(b) end,
        { h = T.dore and 26 or 22, font = F.small, chevron = "down" })
    self.tabBtn:SetPoint("LEFT", prev, "RIGHT", T.dore and 8 or 14, 0)
    self.count = W.Text(bar, F.small, C.muted, "RIGHT")
    self.count:SetPoint("RIGHT", 0, 0)

    HistoryList(self, root, HIST_COLS)
    if T.dore then
        self.well:SetPoint("TOPLEFT", PAD, -T.TOOLS_H)
        self.well:SetPoint("BOTTOMRIGHT", -PAD, 0)
    else
        self.header:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -10)
        self.header:SetPoint("TOPRIGHT", bar, "BOTTOMRIGHT", 0, -10)
        self.list:SetPoint("TOPLEFT", self.header, "BOTTOMLEFT", 0, -2)
        self.list:SetPoint("BOTTOMRIGHT", -PAD, 8)
        W.Backdrop(root, self.header, self.list)
    end
end

function H:TabMenu(anchor)
    local guild = UI.guild
    if not guild then return end
    local items = { { text = Tr("Tous les onglets"), value = "all", active = S.tab == "all" } }
    local idx = {}
    for n in pairs(guild.tabNames) do idx[#idx + 1] = n end
    table.sort(idx)
    for _, n in ipairs(idx) do items[#items + 1] = { text = TabName(guild, n), value = n, active = S.tab == n } end
    items[#items + 1] = { text = Tr("Or"), value = "money", active = S.tab == "money" }
    W.Menu(anchor, items, function(v) S.tab = v; UI:Refresh() end)
end

function H:Layout() LayoutHistory(self) end

function H:Busy()
    self.count:SetText(Tr("Recherche..."))
end

function H:AfterFill(out)
    self.count:SetText(Plural(#out, "ligne", "lignes"))
    if #out > 0 then
        self.empty:Hide()
    else
        self.empty:SetText(Tr((GBW:Count(UI.guild) == 0)
            and "Rien d'archivé pour l'instant. Ouvre la banque de guilde : l'addon lit les journaux de tous les onglets tout seul."
            or "Aucune ligne ne correspond à ces filtres sur cette période."))
        self.empty:Show()
    end
end

function H:Refresh(guild)
    for k, c in pairs(self.kinds) do c:SetActive(S.kind == k) end
    if not guild then
        self.list:SetData({})
        self.count:SetText("")
        self.empty:SetText(Tr("Tu n'es pas dans une guilde."))
        self.empty:Show()
        return
    end
    if S.tab == "all" then self.tabBtn:SetLabel(Tr("Onglet : tous"))
    else self.tabBtn:SetLabel(Tf("Onglet : %s", (S.tab == "money" and Tr("Or")) or TabName(guild, S.tab))) end
    FillHistory(self, guild, nil)
end

-- ---------------------------------------------------------------------------
-- Vue : Membres
-- ---------------------------------------------------------------------------
local M = {}
V.members = M

local MEM_COLS = {
    { field = "name", label = "Joueur", w = 140, sort = "name" },
    { field = "rank", label = "Rang", w = 96, sort = "rank" },
    -- les objets (leur valeur estimée) à part du vrai or : un membre sans droit sur l'or n'a rien en or
    { field = "objIn", label = "Obj. déposés", w = 84, justify = "RIGHT", sort = "inObj", tip = OBJECT_TIP },
    { field = "objOut", label = "Obj. retirés", w = 84, justify = "RIGHT", sort = "outObj", tip = OBJECT_TIP },
    { field = "goldIn", label = "Or déposé", w = 76, justify = "RIGHT", sort = "inGold", tip = GOLD_TIP },
    { field = "goldOut", label = "Or retiré", w = 76, justify = "RIGHT", sort = "outGold", tip = GOLD_TIP },
    { field = "bal", label = "Solde", w = 84, justify = "RIGHT", sort = "balance", tip = VALUE_TIP },
    { field = "risk", label = "Risque", flex = 1, min = 74, sort = "risk" },
}
T.Widths(MEM_COLS, { 120, 80, 88, 88, 78, 78, 84 })

local SORTERS = {
    name    = function(a, b) return GBW.WhoLabel(a.name):lower() < GBW.WhoLabel(b.name):lower() end,
    rank    = function(a, b) return (a.rankIndex or 99) < (b.rankIndex or 99) end,
    inV     = function(a, b) return a.inV < b.inV end,
    outV    = function(a, b) return a.outV < b.outV end,
    inObj   = function(a, b) return a.inObj < b.inObj end,
    outObj  = function(a, b) return a.outObj < b.outObj end,
    inGold  = function(a, b) return a.inGold < b.inGold end,
    outGold = function(a, b) return a.outGold < b.outGold end,
    balance = function(a, b) return a.balance < b.balance end,
    acts    = function(a, b) return (a.inN + a.outN) < (b.inN + b.outN) end,
    last    = function(a, b) return a.last < b.last end,
    -- les surveillés d'abord, la liste blanche et les validés en dernier
    risk    = function(a, b)
        local function rank(m)
            if m.ignored then return -2 end
            if m.validated then return -1 end
            return (m.watched and 1000 or 0) + (m.shownScore or m.score)
        end
        local sa, sb = rank(a), rank(b)
        if sa ~= sb then return sa < sb end
        return a.balance > b.balance
    end,
}

local function MemberEnter(row)
    row.hl:Show()
    local m = row.datum
    if not m then return end
    W.Tip(row, function(tt)
        local c = ClassColor(m.class)
        tt:SetText(GBW.WhoLabel(m.name), c[1], c[2], c[3])
        if m.rank then tt:AddLine(m.rank, 0.6, 0.62, 0.68) end
        local v = m.verdict
        if v then
            -- (seul un validé peut avoir recommencé)
            local said = (v.s == "white" and "En liste blanche, %s") or (v.s == "watch" and "Surveillé %s")
                or (m.relapse and "Validé %s, a recommencé depuis") or "Validé %s"
            tt:AddLine(Tf(said, Said(v)), C.accent[1], C.accent[2], C.accent[3])
        end
        if GBW.HasAddon(UI.guild, m.key) then tt:AddLine(Tr("A l'addon"), 0.35, 0.8, 0.45)
        else tt:AddLine(Tr("Pas d'addon vu (ou pas encore connecté avec)"), 0.55, 0.58, 0.64) end
        tt:AddLine(" ")
        tt:AddDoubleLine(Tr("Objets déposés"), Tf("%s, valeur %s", Plural(m.inItems, "objet", "objets"), W.Money(m.inObj, true)), 0.8, 0.82, 0.86, 1, 1, 1)
        tt:AddDoubleLine(Tr("Objets retirés"), Tf("%s, valeur %s", Plural(m.outItems, "objet", "objets"), W.Money(m.outObj, true)), 0.8, 0.82, 0.86, 1, 1, 1)
        tt:AddDoubleLine(Tr("Or déposé"), W.Money(m.inGold), 0.8, 0.82, 0.86, 1, 1, 1)
        tt:AddDoubleLine(Tr("Or retiré"), W.Money(m.outGold), 0.8, 0.82, 0.86, 1, 1, 1)
        if m.last > 0 then tt:AddDoubleLine(Tr("Dernière action"), W.Ago(m.last, UI.now), 0.8, 0.82, 0.86, 1, 1, 1) end
        if m.repair > 0 then tt:AddDoubleLine(Tr("Réparations payées par la banque"), W.Money(m.repair, true), 0.8, 0.82, 0.86, 1, 1, 1) end
        if #m.shownReasons > 0 and not m.ignored and not m.validated then
            tt:AddLine(" ")
            for _, r in ipairs(m.shownReasons) do tt:AddLine(A.ReasonText(r), C.orange[1], C.orange[2], C.orange[3], true) end
        end
        tt:AddLine(" ")
        tt:AddLine(Tr("Clic : ouvrir la fiche."), 0.55, 0.58, 0.64)
    end, "ANCHOR_CURSOR")
end

local function MemberMake(row)
    row.name = W.Text(row, F.body, C.text)
    row.rank = W.Text(row, F.small, C.muted)
    row.objIn = W.Text(row, F.body, C.text, "RIGHT")
    row.objOut = W.Text(row, F.body, C.text, "RIGHT")
    row.goldIn = W.Text(row, F.body, C.text, "RIGHT")
    row.goldOut = W.Text(row, F.body, C.text, "RIGHT")
    row.bal = W.Text(row, F.body, C.text, "RIGHT")
    row.risk = W.Text(row, F.tiny, C.text)   -- place réservée, la pastille s'y pose
    row.pill = Pill(row)
    row.pill:SetPoint("LEFT", row.risk, "LEFT", T.dore and 10 or 0, 0)
    row:SetScript("OnEnter", MemberEnter)
    row:SetScript("OnLeave", function(self) self.hl:Hide(); W.Untip(self) end)
    row:SetScript("OnClick", function(self) if self.datum then UI:Open("profile", self.datum.key) end end)
    if M.pos then PlaceCells(row, MEM_COLS, M.pos, T.LEFT) end
end

local function MemberFill(row, m)
    row.name:SetText(Marked(GBW.WhoLabel(m.name), m.key))
    W.Color(row.name, ClassColor(m.class))
    if m.left then
        row.rank:SetText(Tf("Parti le %s", W.Date("%d/%m", m.left)))
        W.Color(row.rank, C.red)
    else
        row.rank:SetText(m.rank or "")
        W.Color(row.rank, C.muted)
    end
    -- une case vide là où il n'y a rien : l'or ne s'affiche que pour qui en a vraiment déposé ou retiré
    row.objIn:SetText(m.inObj > 0 and W.Money(m.inObj, true) or "")
    row.objOut:SetText(m.outObj > 0 and W.Money(m.outObj, true) or "")
    row.goldIn:SetText(m.inGold > 0 and W.Money(m.inGold, true) or "")
    row.goldOut:SetText(m.outGold > 0 and W.Money(m.outGold, true) or "")
    row.bal:SetText(Signed(m.balance))
    row.pill:Set(m.shownLevel, StateOf(m), false)
end

function M:Build(parent)
    local root = CreateFrame("Frame", nil, parent)
    root:SetAllPoints()
    root:Hide()
    self.root = root
    self.summary = W.Text(root, F.small, C.muted)
    if T.dore then
        self.summary:SetPoint("LEFT", root, "TOPLEFT", T.TOOL_X + 6, -T.TOOLS_H / 2)
        self.summary:SetPoint("RIGHT", root, "TOPRIGHT", -PAD, -T.TOOLS_H / 2)
        self.well = T.Well(root)
        self.well:SetPoint("TOPLEFT", PAD, -T.TOOLS_H)
        self.well:SetPoint("BOTTOMRIGHT", -PAD, 0)
    else
        self.summary:SetPoint("TOPLEFT", PAD, -16)
        self.summary:SetPoint("TOPRIGHT", -PAD, -16)
    end
    local host = self.well or root
    self.header = Header(host, MEM_COLS, function(field)
        if S.sort == field then S.desc = not S.desc else S.sort = field; S.desc = (field ~= "name" and field ~= "rank") end
        self.key = nil
        UI:Refresh()
    end)
    self.list = W.List(host, 28, MemberMake, MemberFill)
    if T.dore then
        T.InWell(self.well, self.header, self.list)
    else
        self.header:SetPoint("TOPLEFT", PAD, -40)
        self.header:SetPoint("TOPRIGHT", -PAD, -40)
        self.list:SetPoint("TOPLEFT", self.header, "BOTTOMLEFT", 0, -2)
        self.list:SetPoint("BOTTOMRIGHT", -PAD, 8)
        W.Backdrop(root, self.header, self.list)
    end
    self.empty = W.Text(host, F.body, T.EMPTY, "CENTER")
    self.empty:SetPoint("CENTER", self.list, "CENTER", 0, 0)
end

function M:Layout()
    self.pos = ColumnPos(MEM_COLS, (self.list:GetWidth() or 800) - T.EDGE)
    self.header:Place(self.pos, T.LEFT)
    for _, row in ipairs(self.list.rows) do PlaceCells(row, MEM_COLS, self.pos, T.LEFT) end
end

function M:Refresh(guild, r)
    self.header:Mark(S.sort, S.desc)
    if not r then
        self.list:SetData({})
        self.summary:SetText(guild and Tr("Calcul en cours...") or "")
        self.empty:SetText(guild and "" or Tr("Tu n'es pas dans une guilde."))
        return
    end
    -- (la langue : la recherche compare au nom montré)
    local key = tostring(r) .. "|" .. S.search .. "|" .. S.sort .. "|" .. tostring(S.desc) .. "|" .. ns.Lang()
    if self.key ~= key then
        local q, list = S.search, {}
        for _, m in ipairs(r.list) do
            local info = guild.members[m.key]
            m.rankIndex = info and info.r
            if q == "" or W.Fold(GBW.WhoLabel(m.name)):find(q, 1, true) or W.Fold(m.key):find(q, 1, true) then list[#list + 1] = m end
        end
        local less, desc = SORTERS[S.sort] or SORTERS.risk, S.desc
        table.sort(list, function(a, b)
            if desc then return less(b, a) end
            return less(a, b)
        end)
        self.list:SetData(list, self.key ~= nil and self.lastSearch == q)
        self.key, self.lastSearch = key, q
        self.count = #list
    else
        self.list:Update()
    end
    -- thème Doré : la flèche des colonnes dit le tri, les titres des colonnes disent les valeurs estimées
    self.summary:SetText(Count(#r.list, "%s membre actif sur la période", "%s membres actifs sur la période")
        .. "      " .. Tf("Entré %s", W.Money(r.totalIn, true)) .. "      " .. Tf("Sorti %s", W.Money(r.totalOut, true))
        .. (T.dore and "" or ("      " .. W.Hex(C.faint) .. Tr("valeurs estimées, clic sur une colonne pour trier") .. "|r")))
    if self.count == 0 then
        self.empty:SetText(Tr(#r.list == 0 and "Personne n'a déposé ni retiré sur cette période." or "Aucun membre ne correspond à la recherche."))
        self.empty:Show()
    else
        self.empty:Hide()
    end
end

-- ---------------------------------------------------------------------------
-- Vue : Gualeux (ceux à surveiller)
-- ---------------------------------------------------------------------------
local Wv = {}
V.watch = Wv

local function WatchMake(row)
    row.name = W.Text(row, T.dore and F.card or F.head, C.text)
    row.name:SetPoint("TOPLEFT", 12, -9)
    row.meta = W.Text(row, F.small, C.muted)
    row.meta:SetPoint("LEFT", row.name, "RIGHT", 10, 0)
    row.why = W.Text(row, F.small, C.text)
    row.why:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -6)
    row.why:SetPoint("RIGHT", row, "RIGHT", T.dore and -240 or -210, 0)
    row.why:SetJustifyV("TOP")
    row.why:SetWordWrap(true)
    row.why:SetSpacing(T.dore and 5 or 3)
    row.pill = Pill(row)
    row.pill:SetPoint("TOPRIGHT", -14, T.dore and -9 or -8)
    row.score = W.Text(row, F.small, C.muted, "RIGHT")
    row.score:SetPoint("RIGHT", row.pill, "LEFT", -8, 0)
    row.bal = W.Text(row, F.small, C.text, "RIGHT")
    if T.dore then row.bal:SetPoint("TOPRIGHT", row, "TOPRIGHT", -14, -36) else row.bal:SetPoint("TOPRIGHT", row.pill, "BOTTOMRIGHT", 0, -6) end
    -- les trois choix, en bas à droite
    row.choices = ChoiceButtons(row, 20, F.tiny, function() return row.datum and row.datum.key end, -14, -56)
    row.zebra:Hide()
    row.zebra.Show = row.zebra.Hide
    if W.Poli() then
        -- (thème Simple poli : une carte arrondie par joueur, six pixels entre deux ; plus claire au survol)
        row.card = W.Sh.Box(row, { r = 8, inset = { 4, 0, 3, 3 }, fill = { 1, 1, 1, 0.022 }, edge = { 1, 1, 1, 0.055 } })
        row:SetScript("OnEnter", function(self)
            self.card.fill:SetColor({ 1, 1, 1, 0.045 }); self.card.edge:SetColor({ 1, 1, 1, 0.12 })
        end)
        row:SetScript("OnLeave", function(self)
            self.card.fill:SetColor({ 1, 1, 1, 0.022 }); self.card.edge:SetColor({ 1, 1, 1, 0.055 })
        end)
    else
        row.sep = W.Line(row, T.dore and T.ROW_SEP or nil)
        row.sep:SetPoint("BOTTOMLEFT", 0, 0)
        row.sep:SetPoint("BOTTOMRIGHT", 0, 0)
        row:SetScript("OnEnter", function(self) self.hl:Show() end)
        row:SetScript("OnLeave", function(self) self.hl:Hide() end)
    end
    row:SetScript("OnClick", function(self) if self.datum then UI:Open("profile", self.datum.key) end end)
end

local function WatchFill(row, m)
    row.name:SetText(Marked(GBW.WhoLabel(m.name), m.key))
    W.Color(row.name, ClassColor(m.class))
    local meta = m.rank or ""
    if m.left then meta = W.Hex(C.red) .. Tf("parti le %s", W.Date("%d/%m", m.left)) .. "|r" end
    -- surveillé, ou validé qui a recommencé : dit à côté du nom
    if m.watched then meta = meta .. "      " .. W.Hex(C.accent) .. Tf("Surveillé %s", Said(m.verdict)) .. "|r"
    elseif m.relapse then meta = meta .. "      " .. W.Hex(C.orange) .. Tf("Validé %s, a recommencé depuis", Said(m.verdict)) .. "|r" end
    row.meta:SetText(meta)
    local why = {}
    for i, r in ipairs(m.shownReasons) do why[i] = A.ReasonText(r) end
    row.why:SetText(#why > 0 and (table.concat(why, ".  ") .. ".") or Tr("Rien de suspect sur la période."))
    row.pill:Set(m.shownLevel, nil, true)
    row.score:SetText(m.shownScore .. " / 100")
    MarkChoice(row.choices, m.verdict)
    row.bal:SetText(Tf("Valeur retirée %s    déposée %s", W.Money(m.outV, true), W.Money(m.inV, true)))
end

function Wv:Build(parent)
    local root = CreateFrame("Frame", nil, parent)
    root:SetAllPoints()
    root:Hide()
    self.root = root
    self.intro = W.Text(root, F.small, C.muted)
    if T.dore then
        -- sous la recherche, sur deux lignes
        self.intro:SetPoint("TOPLEFT", PAD, -(T.TOOLS_H + 2))
        self.intro:SetWidth(760)
        self.intro:SetSpacing(5)
    else
        self.intro:SetPoint("TOPLEFT", PAD, -14)
        self.intro:SetPoint("TOPRIGHT", -PAD, -14)
    end
    self.intro:SetWordWrap(true)
    W.Label(self.intro, "Ceux qui prennent beaucoup plus qu'ils ne rendent, retirent par rafales, reprennent ce que d'autres viennent de déposer, ou partent après avoir retiré. Ce sont des indices, pas des preuves : ouvre la fiche pour voir le détail avant d'agir.")
    if T.dore then
        self.well = T.Well(root)
        self.well:SetPoint("TOPLEFT", self.intro, "BOTTOMLEFT", 0, -8)
        self.well:SetPoint("BOTTOMRIGHT", -PAD, 0)
    end
    self.list = W.List(self.well or root, 84, WatchMake, WatchFill)
    if T.dore then
        T.InWell(self.well, nil, self.list)
    else
        self.list:SetPoint("TOPLEFT", PAD, -54)
        self.list:SetPoint("BOTTOMRIGHT", -PAD, 8)
    end
    self.empty = W.Text(self.well or root, F.body, T.EMPTY, "CENTER")
    self.empty:SetPoint("CENTER", self.list, "CENTER", 0, 0)
end

function Wv:Layout() end

function Wv:Refresh(guild, r)
    if not r then
        self.list:SetData({})
        self.empty:SetText(Tr(guild and "Calcul en cours..." or "Tu n'es pas dans une guilde."))
        self.empty:Show()
        return
    end
    local q, list = S.search, {}
    for _, m in ipairs(r.watch) do
        if q == "" or W.Fold(GBW.WhoLabel(m.name)):find(q, 1, true) then list[#list + 1] = m end
    end
    local key = tostring(r) .. "|" .. q .. "|" .. ns.Lang()
    if self.key ~= key then self.list:SetData(list, self.key ~= nil); self.key = key else self.list:Update() end
    if #list == 0 then
        self.empty:SetText(Tr((#r.watch == 0) and "Aucun gualeux sur cette période." or "Personne ne correspond à la recherche."))
        self.empty:Show()
    else
        self.empty:Hide()
    end
end

-- ---------------------------------------------------------------------------
-- Vue : Onglets
-- ---------------------------------------------------------------------------
local Tv = {}
V.tabs = Tv

local function OpenTab(card)
    S.tab, S.kind = card.key, "all"
    UI:Open("history")
end

local function Card(parent)
    if T.dore then return T.TabCard(parent, OpenTab) end
    local c = CreateFrame("Button", nil, parent)
    local poli = W.Poli()
    c.bg, c.edge = W.Panel(c, C.panel, poli and C.cardEdge or C.line, 8)
    if poli then
        c.hl = W.Sh.Box(c, { r = 8, layer = "ARTWORK", fill = C.hover }).fill
    else
        c.hl = W.Rect(c, C.hover, "ARTWORK")
        c.hl:SetAllPoints()
    end
    c.hl:Hide()
    c.title = W.Text(c, F.head, C.text)
    c.title:SetPoint("TOPLEFT", 14, -12)
    c.title:SetPoint("TOPRIGHT", -14, -12)
    c.counts = W.Text(c, F.small, C.muted)
    c.counts:SetPoint("TOPLEFT", c.title, "BOTTOMLEFT", 0, -6)
    if poli then
        -- (la barre en pilule : le vert à gauche arrondi à gauche, le rouge à droite arrondi à droite)
        c.barBg = CreateFrame("Frame", nil, c)
        c.barBg:SetPoint("TOPLEFT", c.counts, "BOTTOMLEFT", 0, -9)
        c.barBg:SetPoint("RIGHT", c, "RIGHT", -14, 0)
        c.barBg:SetHeight(6)
        W.Sh.Box(c.barBg, { r = 99, layer = "ARTWORK", fill = { 1, 1, 1, 0.06 } })
        c.barIn = CreateFrame("Frame", nil, c.barBg)
        c.barIn:SetPoint("TOPLEFT", c.barBg, "TOPLEFT")
        c.barIn:SetHeight(6)
        c.barInBox = W.Sh.Box(c.barIn, { r = 99, corners = "left", layer = "ARTWORK", sub = 1, fill = C.green })
        c.barOut = CreateFrame("Frame", nil, c.barBg)
        c.barOut:SetPoint("TOPRIGHT", c.barBg, "TOPRIGHT")
        c.barOut:SetHeight(6)
        c.barOutBox = W.Sh.Box(c.barOut, { r = 99, corners = "right", layer = "ARTWORK", sub = 1, fill = C.red })
    else
        c.barBg = W.Rect(c, { 1, 1, 1, 0.06 }, "ARTWORK")
        c.barBg:SetPoint("TOPLEFT", c.counts, "BOTTOMLEFT", 0, -9)
        c.barBg:SetPoint("RIGHT", c, "RIGHT", -14, 0)
        c.barBg:SetHeight(5)
        c.barIn = W.Rect(c, C.green, "ARTWORK", 1)
        c.barIn:SetPoint("TOPLEFT", c.barBg, "TOPLEFT")
        c.barIn:SetHeight(5)
        c.barOut = W.Rect(c, C.red, "ARTWORK", 1)
        c.barOut:SetPoint("TOPRIGHT", c.barBg, "TOPRIGHT")
        c.barOut:SetHeight(5)
    end
    c.values = W.Text(c, F.small, C.text)
    c.values:SetPoint("TOPLEFT", c.barBg, "BOTTOMLEFT", 0, -8)
    c.values:SetPoint("RIGHT", c, "RIGHT", -14, 0)
    c.top = W.Text(c, F.small, C.muted)
    c.top:SetPoint("TOPLEFT", c.values, "BOTTOMLEFT", 0, -6)
    c.top:SetPoint("RIGHT", c, "RIGHT", -14, 0)
    c.read = W.Text(c, F.tiny, C.faint)
    c.read:SetPoint("BOTTOMLEFT", 14, 10)
    c.read:SetPoint("BOTTOMRIGHT", -14, 10)
    c:SetScript("OnEnter", function(self) self.hl:Show() end)
    c:SetScript("OnLeave", function(self) self.hl:Hide() end)
    c:SetScript("OnClick", OpenTab)
    return c
end

function Tv:Build(parent)
    local root = CreateFrame("Frame", nil, parent)
    root:SetAllPoints()
    root:Hide()
    self.root = root
    self.cards = {}
    self.empty = W.Text(root, F.body, T.EMPTY, "CENTER")
    self.empty:SetPoint("CENTER", 0, 0)
    self.empty:SetWordWrap(true)
    self.empty:SetWidth(460)
end

function Tv:Layout()
    if self.n then self:Place(self.n) end
end

function Tv:Place(n)
    self.n = n
    local w, h = self.root:GetWidth() or 900, self.root:GetHeight() or 480
    local cols = (w > 1100) and 4 or 3
    local rows = math.max(1, math.ceil(n / cols))
    local gap = 10
    local cw = math.floor((w - 2 * PAD - gap * (cols - 1)) / cols)
    -- thème Doré : des cartes de hauteur fixe, sous l'en-tête (cette vue n'a pas de bande d'outils)
    local ch = T.dore and 136 or math.floor(math.max(118, math.min(150, (h - 24 - gap * (rows - 1)) / rows)))
    local top = T.dore and 8 or 12
    for i = 1, n do
        local c = self.cards[i]
        local col, row = (i - 1) % cols, math.floor((i - 1) / cols)
        c:ClearAllPoints()
        c:SetSize(cw, ch)
        c:SetPoint("TOPLEFT", PAD + col * (cw + gap), -top - row * (ch + gap))
        c.barW = cw - 28
        if T.dore then T.PlaceTabCard(c, cw) end
    end
end

local function Takers(top)
    if not top or #top == 0 then return Tr("Personne n'y a retiré sur la période.") end
    local names = {}
    for i, t in ipairs(top) do names[i] = Who(t.key) end
    return Tf("Retirent le plus : %s", table.concat(names, ", "))
end

-- repairN : le nombre de réparations, pour la carte de l'or
local function FillCard(c, title, s, readAt, money, repairN)
    local read = readAt and Tf("Lu %s", W.AgoExact(readAt)) or Tr("Pas encore lu")
    if T.dore then
        return T.FillTabCard(c, title, s, read, Takers(s and s.top), money and repairN)
    end
    c.title:SetText(title)
    local inN, outN = s and s.inN or 0, s and s.outN or 0
    c.counts:SetText(Plural(inN, "dépôt", "dépôts") .. "      " .. Plural(outN, "retrait", "retraits"))
    local inV, outV = s and s.inV or 0, s and s.outV or 0
    local total = inV + outV
    local bw = c.barW or 200
    if total > 0 then
        local wi = math.floor(bw * inV / total + 0.5)
        if c.barInBox then
            -- (seul, le vert ou le rouge remplit toute la piste : arrondi aux deux bouts)
            c.barInBox:SetCorners(bw - wi > 0 and "left" or "all")
            c.barOutBox:SetCorners(wi > 0 and "right" or "all")
        end
        if wi > 0 then c.barIn:SetWidth(wi); c.barIn:Show() else c.barIn:Hide() end
        if bw - wi > 0 then c.barOut:SetWidth(bw - wi); c.barOut:Show() else c.barOut:Hide() end
    else
        c.barIn:Hide(); c.barOut:Hide()
    end
    local v = Tf("Entré %s", W.Money(inV, true)) .. "      " .. Tf("Sorti %s", W.Money(outV, true))
    if money and s and s.repair > 0 then v = v .. "      " .. Tf("Réparations %s", W.Money(s.repair, true)) end
    c.values:SetText(v)
    c.top:SetText(Takers(s and s.top))
    c.read:SetText(read)
end

function Tv:Refresh(guild, r)
    if not guild or not r then
        for _, c in ipairs(self.cards) do c:Hide() end
        self.empty:SetText(Tr(guild and "Calcul en cours..." or "Tu n'es pas dans une guilde."))
        self.empty:Show()
        return
    end
    local keys = {}
    for n in pairs(guild.tabNames) do keys[#keys + 1] = n end
    for k in pairs(r.tabs) do
        if type(k) == "number" and k > 0 and not guild.tabNames[k] then keys[#keys + 1] = k end
    end
    table.sort(keys)
    if #keys == 0 and not r.tabs.money then
        for _, c in ipairs(self.cards) do c:Hide() end
        self.empty:SetText(Tr("Aucun onglet lu pour l'instant. Ouvre la banque de guilde une fois."))
        self.empty:Show()
        return
    end
    self.empty:Hide()
    keys[#keys + 1] = "money"
    for i = #self.cards + 1, #keys do self.cards[i] = Card(self.root) end
    self:Place(#keys)
    for i, k in ipairs(keys) do
        local c = self.cards[i]
        c.key = k
        if k == "money" then
            FillCard(c, Tr("Or"), r.tabs.money, guild.readAt.money, true, r.gold and r.gold.repairN)
        else
            FillCard(c, TabName(guild, k), r.tabs[k], guild.readAt["tab" .. k], false)
        end
        c:Show()
    end
    for i = #keys + 1, #self.cards do self.cards[i]:Hide() end
end

-- ---------------------------------------------------------------------------
-- Fiche d'un joueur
-- ---------------------------------------------------------------------------
local P = {}
V.profile = P

local function StatCard(parent)
    if T.dore then return T.StatCard(parent) end
    local c = CreateFrame("Frame", nil, parent)
    c:SetHeight(58)
    c.bg, c.edge = W.Panel(c, C.panel, C.cardEdge, 8)
    if c.bg.Shade then c.bg:Shade({ 0.102, 0.114, 0.137, 1 }, { 0.086, 0.098, 0.118, 1 }) end
    c.label = W.Text(c, F.tiny, C.faint)
    c.label:SetPoint("TOPLEFT", 12, -10)
    c.value = W.Text(c, F.num, C.text)
    c.value:SetPoint("TOPLEFT", c.label, "BOTTOMLEFT", 0, -4)
    c.value:SetPoint("RIGHT", c, "RIGHT", -10, 0)
    c.sub = W.Text(c, F.tiny, C.muted, "RIGHT")
    c.sub:SetPoint("TOPRIGHT", -10, -10)
    if W.Poli() then
        local function H(fs, d) local h = fs:GetStringHeight(); return (h and h > 0) and h or d end
        -- (les largeurs arrondies au-dessus, plus 2 de marge : la place réservée contient toujours le texte,
        -- même quand l'échelle de l'interface arrondit les cadres au pixel)
        local function Wide(fs)
            return math.ceil((fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth()) or fs:GetStringWidth() or 0) + 2
        end
        function c:Fit()
            local w = self:GetWidth() or 0
            local room = w - 22 - Wide(self.label) - 8
            self.sub:SetText(self.long or "")
            if self.short and w > 0 and Wide(self.sub) > room then self.sub:SetText(self.short) end
            local sw = (self.sub:GetText() or "") ~= "" and Wide(self.sub) or 0
            self.sub:ClearAllPoints()
            -- (sur la ligne de la valeur : la forme longue si elle y tient, sinon la courte, sinon rien)
            if sw > room and w > 0 then
                local line = w - 22 - Wide(self.value) - 8
                self.sub:SetText(self.long or "")
                if Wide(self.sub) > line then self.sub:SetText(self.short or "") end
                sw = (self.sub:GetText() or "") ~= "" and Wide(self.sub) or 0
                if sw > line then self.sub:SetText(""); sw = 0 end
            end
            if sw == 0 or w <= 0 or sw <= room then
                self.sub:SetPoint("TOPRIGHT", -10, -10)
                self.value:SetPoint("RIGHT", self, "RIGHT", -10, 0)
            else
                -- (accroché à la valeur elle-même : sa ligne de base sur celle de la valeur, les deux textes
                -- centrés en hauteur dans leur cadre, moins la différence de leurs jambages)
                local _, big = self.value:GetFont()
                local _, small = self.sub:GetFont()
                local lift = math.floor(((big or 20) - (small or 10)) * 0.2 + 0.5)
                self.value:SetPoint("RIGHT", self, "RIGHT", -10 - sw - 8, 0)
                self.sub:SetPoint("RIGHT", self.value, "RIGHT", sw + 8,
                    math.floor(-(H(self.value, 20) - H(self.sub, 10)) / 2 + lift + 0.5))
            end
        end
        c:HookScript("OnSizeChanged", function(self) self:Fit() end)
    end
    return c
end

function P:Build(parent)
    local root = CreateFrame("Frame", nil, parent)
    root:SetAllPoints()
    root:Hide()
    self.root = root

    -- thème Doré : la ligne du joueur dans la bande des outils (la recherche n'y est pas)
    local y = T.dore and -7 or -12
    self.back = W.Button(root, "Retour", function() UI:Open(S.back or "members") end,
        { h = T.dore and 26 or 24, font = F.small, chevron = "left" })
    self.back:SetPoint("TOPLEFT", PAD, y)
    self.name = W.Text(root, F.name, C.text)
    self.name:SetPoint("LEFT", self.back, "RIGHT", 14, 0)
    self.meta = W.Text(root, F.small, C.muted)
    self.meta:SetPoint("LEFT", self.name, "RIGHT", 12, -1)
    -- les trois choix des officiers, à droite ; l'état du joueur juste avant
    self.choices = ChoiceButtons(root, T.dore and 26 or 24, F.small, function() return S.profile end, -PAD, y)
    self.pill = Pill(root, true)
    if not T.dore then self.pill:SetHeight(22) end
    self.pill:SetPoint("RIGHT", self.choices.first, "LEFT", T.dore and -8 or -10, 0)

    self.stats = {}
    for i = 1, 5 do
        local c = StatCard(root)
        if i == 1 then c:SetPoint("TOPLEFT", PAD, T.dore and -T.TOOLS_H or -50) else c:SetPoint("LEFT", self.stats[i - 1], "RIGHT", 8, 0) end
        self.stats[i] = c
    end

    -- ses raisons ; thème Doré : dans une boîte, un losange devant chacune
    self.why = CreateFrame("Frame", nil, root)
    self.why:SetPoint("TOPLEFT", self.stats[1], "BOTTOMLEFT", 0, T.dore and -8 or -10)
    self.why:SetPoint("RIGHT", root, "RIGHT", -PAD, 0)
    if T.dore then
        T.ReasonBox(self.why)
    else
        if W.Poli() then
            self.why.mark = CreateFrame("Frame", nil, self.why)
            self.why.mark:SetPoint("TOPLEFT", 0, -1)
            self.why.mark:SetPoint("BOTTOMLEFT", 0, 1)
            self.why.mark:SetWidth(2)
            local fill = W.Sh.Box(self.why.mark, { r = 1, layer = "ARTWORK", fill = C.orange }).fill
            -- (P:Refresh la peint comme une texture : orange ou grise)
            function self.why.mark:SetColorTexture(r, g, b, a) fill:SetColorTexture(r, g, b, a) end
        else
            self.why.mark = W.Rect(self.why, C.orange, "ARTWORK")
            self.why.mark:SetPoint("TOPLEFT")
            self.why.mark:SetPoint("BOTTOMLEFT")
            self.why.mark:SetWidth(2)
        end
        self.why.lines = {}
        for i = 1, 6 do
            local fs = W.Text(self.why, F.small, C.text)
            fs:SetPoint("TOPLEFT", 12, -(i - 1) * 17)
            fs:SetPoint("RIGHT", self.why, "RIGHT", 0, 0)
            self.why.lines[i] = fs
        end
    end

    self.itemsRow = CreateFrame("Frame", nil, root)
    self.itemsRow:SetHeight(T.dore and 32 or 30)
    self.itemsRow:SetPoint("TOPLEFT", self.why, "BOTTOMLEFT", 0, T.dore and -8 or -10)
    self.itemsRow:SetPoint("RIGHT", root, "RIGHT", -PAD, 0)
    self.itemsLabel = W.Text(self.itemsRow, T.dore and F.label or F.tiny, T.dore and T.GOLD_DIM or C.faint)
    self.itemsLabel:SetPoint("LEFT", 0, 0)
    W.Label(self.itemsLabel, "Retire le plus", not T.dore and W.Upper or nil)
    if T.dore then self.itemsLabel:SetWidth(104) end
    self.items = {}
    for i = 1, 7 do
        local b = CreateFrame("Button", nil, self.itemsRow)
        b:SetSize(26, 26)
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetAllPoints()
        b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        b.count = W.Text(b, F.small, C.text)
        b.count:SetPoint("LEFT", b, "RIGHT", T.dore and 5 or 4, 0)
        if T.dore then T.IconFrame(b) end
        if i == 1 then b:SetPoint("LEFT", self.itemsLabel, "RIGHT", T.dore and 14 or 12, 0)
        elseif T.dore then b:SetPoint("LEFT", self.items[i - 1].count, "RIGHT", 14, 0)
        else b:SetPoint("LEFT", self.items[i - 1], "RIGHT", 46, 0) end
        b:SetScript("OnEnter", function(self)
            if self.hot then self.hot:Show() end
            if not self.id then return end
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetHyperlink(ItemString(self.id))
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(Tf("Retiré %s fois sur la période (en nombre d'objets)", self.n), 0.8, 0.82, 0.86, true)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function(self) if self.hot then self.hot:Hide() end; W.Untip(self) end)
        self.items[i] = b
    end

    HistoryList(self, root, PROF_COLS)
    if T.dore then
        self.well:SetPoint("TOPLEFT", self.itemsRow, "BOTTOMLEFT", 0, -8)
        self.well:SetPoint("BOTTOMRIGHT", -PAD, 0)
    else
        self.header:SetPoint("TOPLEFT", self.itemsRow, "BOTTOMLEFT", 0, -8)
        self.header:SetPoint("RIGHT", root, "RIGHT", -PAD, 0)
        self.list:SetPoint("TOPLEFT", self.header, "BOTTOMLEFT", 0, -2)
        self.list:SetPoint("BOTTOMRIGHT", -PAD, 8)
        W.Backdrop(root, self.header, self.list)
    end
end

function P:Layout()
    local w = (self.root:GetWidth() or 900) - 2 * PAD
    local cw = math.floor((w - 4 * 8) / 5)
    for _, c in ipairs(self.stats) do c:SetWidth(cw) end
    LayoutHistory(self)
end

function P:AfterFill(out)
    if #out == 0 then
        self.empty:SetText(Tr("Aucune ligne pour ce joueur sur cette période."))
        self.empty:Show()
    else
        self.empty:Hide()
    end
end

-- label : une clé ; value et sub : déjà dans la langue choisie
local function SetStat(c, label, value, sub, short)
    label = Tr(label)
    c.label:SetText(T.dore and label or W.Upper(label))
    c.value:SetText(value)
    c.sub:SetText(sub or "")
    if c.Fit then c.long, c.short = sub or "", short; c:Fit() end
end

function P:Refresh(guild, r)
    local key = S.profile
    if not guild or not key then return end
    local info = guild.members[key]
    local m = r and r.members[key]
    local col = ClassColor(info and info.c)
    self.name:SetText(Marked(Who(key), key))
    W.Color(self.name, col)
    local meta = info and info.rn or ""
    if info and info.left then meta = W.Hex(C.red) .. Tf("N'est plus dans la guilde depuis le %s", W.Date("%d/%m", info.left)) .. "|r"
    elseif not info then meta = W.Hex(C.faint) .. Tr("pas vu dans le roster") .. "|r" end
    self.meta:SetText(meta)
    local v = GBW.Verdict(guild, key)
    MarkChoice(self.choices, v)
    local state
    if m then state = StateOf(m) else state = v and v.s end
    self.pill:Set(m and m.shownLevel or "low", state, true)

    if m then
        SetStat(self.stats[1], "Valeur déposée", W.Money(m.inV, true), Plural(m.inN, "dépôt", "dépôts"))
        SetStat(self.stats[2], "Valeur retirée", W.Money(m.outV, true), Plural(m.outN, "retrait", "retraits"))
        SetStat(self.stats[3], "Solde", Signed(m.balance), Tr("valeur estimée"))
        -- le même solde que dans l'onglet Or : dépôts, moins retraits, réparations et achats d'onglet
        SetStat(self.stats[4], "Or", V.gold.Signed(m.goldNet),
            m.repair > 0 and Tf("dont réparations %s", W.Money(m.repair, true)) or Tr("dépôts moins retraits"))
        SetStat(self.stats[5], "Dernière action", W.Ago(m.last, UI.now), m.shownScore > 0 and Tf("risque %s / 100", m.shownScore) or "",
            m.shownScore > 0 and (m.shownScore .. " / 100") or nil)
    else
        SetStat(self.stats[1], "Valeur déposée", W.Money(0, true), "")
        SetStat(self.stats[2], "Valeur retirée", W.Money(0, true), "")
        SetStat(self.stats[3], "Solde", Signed(0), "")
        SetStat(self.stats[4], "Or", Signed(0), "")
        SetStat(self.stats[5], "Dernière action", r and Tr("aucune") or "...", Tr("sur la période"))
    end

    -- le choix des officiers d'abord, puis les raisons qui comptent encore
    local lines = {}
    local white = v and v.s == "white"
    local quiet = m and m.validated
    if v and v.s == "white" then
        lines[1] = Tf("En liste blanche, %s : ne sort plus en gualeux, son historique reste visible.", Said(v))
    elseif v and v.s == "watch" then
        lines[1] = Tf("Surveillé %s : toujours en tête de la liste des gualeux.", Said(v))
    elseif v and v.s == "ok" then
        lines[1] = Tf((m and m.relapse) and "Validé %s, mais a recommencé depuis :"
            or "Validé %s : revient dans les gualeux en cas de récidive.", Said(v))
    end
    if not r then
        lines[#lines + 1] = Tr("Calcul en cours...")
    elseif not m then
        lines[#lines + 1] = Tr("Aucun dépôt ni retrait sur la période choisie.")
    elseif not white and not quiet then
        if #m.shownReasons == 0 then
            lines[#lines + 1] = Tr((v and v.s == "watch") and "Rien de suspect sur la période."
                or "Rien d'inhabituel : ses retraits restent dans la moyenne de la guilde ou sont compensés par ses dépôts.")
        else
            for _, reason in ipairs(m.shownReasons) do lines[#lines + 1] = A.ReasonText(reason) end
        end
    end
    if m and m.sharedN > 0 and not white and not quiet then
        lines[#lines + 1] = W.Hex(C.faint) .. Count(m.sharedN,
            "%s retrait dans un stock partagé (que beaucoup retirent et que peu déposent), compté au quart.",
            "%s retraits dans un stock partagé (que beaucoup retirent et que peu déposent), comptés au quart.") .. "|r"
    end
    local alert = m and #m.shownReasons > 0 and not white and not quiet
    if T.dore then
        T.Reasons(self.why, alert, math.min(#lines, #self.why.lines))
    else
        self.why.mark:SetColorTexture(alert and C.orange[1] or C.faint[1], alert and C.orange[2] or C.faint[2], alert and C.orange[3] or C.faint[3], 1)
        self.why:SetHeight(math.max(1, #lines) * 17)
    end
    for i, fs in ipairs(self.why.lines) do
        if lines[i] then fs:SetText(lines[i]); W.Color(fs, alert and C.text or C.muted); fs:Show() else fs:Hide() end
    end

    local top = {}
    if m then for id, n in pairs(m.top) do top[#top + 1] = { id = id, n = n } end end
    table.sort(top, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.id < b.id end)
    for i, b in ipairs(self.items) do
        local t = top[i]
        if t then
            b.id, b.n = t.id, t.n
            b.icon:SetTexture(ItemIcon(t.id))
            b.count:SetText("x" .. t.n)
            b:Show()
        else
            b.id = nil
            b:Hide()
        end
    end
    if #top == 0 then self.itemsRow:SetHeight(1); self.itemsRow:Hide() else self.itemsRow:SetHeight(T.dore and 32 or 30); self.itemsRow:Show() end
    -- thème Doré : sans objets retirés, la liste vient juste sous les raisons
    if T.dore then
        self.well:ClearAllPoints()
        self.well:SetPoint("TOPLEFT", (#top == 0) and self.why or self.itemsRow, "BOTTOMLEFT", 0, -8)
        self.well:SetPoint("BOTTOMRIGHT", -PAD, 0)
    end

    FillHistory(self, guild, key)
end

-- ---------------------------------------------------------------------------
-- Vue : Or
-- ---------------------------------------------------------------------------
-- Tout l'or de la banque sur la période : ce qui est entré, sorti, parti en réparations, le solde,
-- ce que la banque contient, et le détail par joueur. Les objets n'y sont pas (voir Membres).
-- Toute la vue tient dans une seule table : le fichier approche des 200 variables locales de Lua.
local G = { CARD_H = 68 }
V.gold = G

G.COLS = {
    { field = "name", label = "Joueur", w = 140, sort = "name" },
    { field = "rank", label = "Rang", w = 96, sort = "rank" },
    -- le texte à gauche, les montants à droite : la colonne du milieu prend la place qui reste
    { field = "last", label = "Dernier mouvement", flex = 1, min = 96, sort = "goldLast" },
    { field = "dep", label = "Or déposé", w = 96, justify = "RIGHT", sort = "inGold", tip = GOLD_TIP },
    { field = "ret", label = "Or retiré", w = 96, justify = "RIGHT", sort = "outGold", tip = GOLD_TIP },
    { field = "rep", label = "Réparations", w = 96, justify = "RIGHT", sort = "repair",
        tip = { "Réparations", "L'or de la banque que ce joueur a utilisé pour réparer son équipement." } },
    { field = "net", label = "Solde", w = 96, justify = "RIGHT", sort = "goldNet",
        tip = { "Solde en or", "L'or déposé, moins l'or retiré, les réparations et les achats d'onglet payés par la banque." } },
}
T.Widths(G.COLS, { 128, 84, 92, 92, 92, 96 })

G.SORT = {
    name     = function(a, b) return GBW.WhoLabel(a.name):lower() < GBW.WhoLabel(b.name):lower() end,
    rank     = function(a, b) return (a.rankIndex or 99) < (b.rankIndex or 99) end,
    inGold   = function(a, b) return a.inGold < b.inGold end,
    outGold  = function(a, b) return a.outGold < b.outGold end,
    repair   = function(a, b) return a.repair < b.repair end,
    goldNet  = function(a, b) return a.goldNet < b.goldNet end,
    goldLast = function(a, b) return a.goldLast < b.goldLast end,
}

-- les cartes du haut : leur titre, et ce que dit leur infobulle sous le montant exact (des clés)
G.CARDS = {
    { "Or déposé", "L'or que les joueurs ont mis dans la banque sur la période." },
    { "Or retiré", "L'or que les joueurs ont sorti de la banque sur la période. Les réparations sont comptées à part." },
    { "Réparations", "L'or de la banque que les joueurs ont utilisé pour réparer leur équipement." },
    { "Solde de la période", "L'or déposé, moins l'or retiré, les réparations et les achats d'onglet payés par la banque. En vert, la banque a gagné de l'or. En rouge, elle en a perdu." },
    { "Dans la banque", "L'or que la banque contenait la dernière fois que tu l'as ouverte." },
}

-- Un montant lisible d'un coup d'œil : l'or seul à partir de 1 000 pièces d'or, l'or et l'argent en
-- dessous, l'argent et le cuivre sous une pièce d'or. Le montant au cuivre près est dans les infobulles.
function G.Coin(c)
    c = math.floor((c or 0) + 0.5)
    if c >= 10000000 then return W.Money(c, true) end
    if c >= 10000 then c = c - c % 100 end
    return W.Money(c)
end

-- un solde : vert et « + » si la banque y gagne, rouge et « - » si elle y perd
function G.Signed(c, exact)
    local show = exact and W.Money or G.Coin
    if c > 0 then return W.Hex(C.green) .. "+" .. show(c) .. "|r" end
    if c < 0 then return W.Hex(C.red) .. "-" .. show(-c) .. "|r" end
    return W.Hex(C.muted) .. "0|r"
end

function G.Card(parent)
    local c
    if T.dore then
        c = T.StatCard(parent)
    else
        c = CreateFrame("Frame", nil, parent)
        c:SetHeight(G.CARD_H)
        c.bg, c.edge = W.Panel(c, C.panel, C.cardEdge, 8)
        if c.bg.Shade then c.bg:Shade({ 0.102, 0.114, 0.137, 1 }, { 0.086, 0.098, 0.118, 1 }) end
        -- trois lignes l'une sous l'autre, chacune sur toute la largeur : rien ne se touche à cinq cartes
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
    c:EnableMouse(true)
    c:SetScript("OnEnter", G.CardEnter)
    c:SetScript("OnLeave", function(self) if T.dore then self.edge:SetColor(T.CARD_EDGE) end; W.Untip(self) end)
    return c
end

-- thème Doré : le bord de la carte survolée devient doré
function G.CardEnter(card)
    if T.dore then card.edge:SetColor(T.FRAME_GOLD) end
    if not card.title then return end
    W.Tip(card, function(tt)
        tt:SetText(Tr(card.title), 1, 1, 1)
        if card.exact then tt:AddLine(card.exact, 1, 1, 1) end
        tt:AddLine(Tr(card.help), 0.80, 0.82, 0.86, true)
    end, "ANCHOR_BOTTOM")
end

-- la carte i : son montant, sa petite ligne, et le montant exact pour l'infobulle (déjà dans la langue choisie)
function G.Set(card, i, value, sub, exact)
    local def = G.CARDS[i]
    local label = Tr(def[1])
    card.label:SetText(T.dore and label or W.Upper(label))
    card.value:SetText(value or "")
    card.sub:SetText(sub or "")
    card.title, card.help, card.exact = def[1], def[2], exact
end

function G.Enter(row)
    row.hl:Show()
    local m = row.datum
    if not m then return end
    W.Tip(row, function(tt)
        local c = ClassColor(m.class)
        tt:SetText(GBW.WhoLabel(m.name), c[1], c[2], c[3])
        if m.rank then tt:AddLine(m.rank, 0.6, 0.62, 0.68) end
        tt:AddLine(" ")
        -- ici les montants au cuivre près
        if m.inGold > 0 then
            tt:AddDoubleLine(Tr("Or déposé"), W.Money(m.inGold) .. "  (" .. Plural(m.goldInN, "dépôt", "dépôts") .. ")", 0.8, 0.82, 0.86, 1, 1, 1)
        end
        if m.outGold > 0 then
            tt:AddDoubleLine(Tr("Or retiré"), W.Money(m.outGold) .. "  (" .. Plural(m.goldOutN, "retrait", "retraits") .. ")", 0.8, 0.82, 0.86, 1, 1, 1)
            if m.goldOutN > 1 then
                tt:AddDoubleLine(Tr("Plus gros retrait"), W.Money(m.goldMax) .. "  (" .. W.Ago(m.goldMaxT, UI.now) .. ")", 0.8, 0.82, 0.86, 1, 1, 1)
            end
        end
        if m.repair > 0 then
            tt:AddDoubleLine(Tr("Réparations"), W.Money(m.repair) .. "  (" .. Times(m.repairN) .. ")", 0.8, 0.82, 0.86, 1, 1, 1)
        end
        if m.tabBuy > 0 then tt:AddDoubleLine(Tr("Achat d'onglet"), W.Money(m.tabBuy), 0.8, 0.82, 0.86, 1, 1, 1) end
        tt:AddDoubleLine(Tr("Solde"), G.Signed(m.goldNet, true), 0.8, 0.82, 0.86, 1, 1, 1)
        tt:AddLine(" ")
        tt:AddLine(Tr("Clic : ouvrir la fiche."), 0.55, 0.58, 0.64)
    end, "ANCHOR_CURSOR")
end

function G.Make(row)
    row.name = W.Text(row, F.body, C.text)
    row.rank = W.Text(row, F.small, C.muted)
    row.dep = W.Text(row, F.body, C.text, "RIGHT")
    row.ret = W.Text(row, F.body, C.text, "RIGHT")
    row.rep = W.Text(row, F.body, C.text, "RIGHT")
    row.net = W.Text(row, F.body, C.text, "RIGHT")
    row.last = W.Text(row, F.small, C.muted)
    row:SetScript("OnEnter", G.Enter)
    row:SetScript("OnLeave", function(self) self.hl:Hide(); W.Untip(self) end)
    row:SetScript("OnClick", function(self) if self.datum then UI:Open("profile", self.datum.key) end end)
    if G.pos then PlaceCells(row, G.COLS, G.pos, T.LEFT) end
end

function G.Fill(row, m)
    row.name:SetText(Marked(GBW.WhoLabel(m.name), m.key))
    W.Color(row.name, ClassColor(m.class))
    if m.left then
        row.rank:SetText(Tf("Parti le %s", W.Date("%d/%m", m.left)))
        W.Color(row.rank, C.red)
    else
        row.rank:SetText(m.rank or "")
        W.Color(row.rank, C.muted)
    end
    -- une case vide là où il n'y a rien
    row.dep:SetText(m.inGold > 0 and G.Coin(m.inGold) or "")
    row.ret:SetText(m.outGold > 0 and G.Coin(m.outGold) or "")
    row.rep:SetText(m.repair > 0 and G.Coin(m.repair) or "")
    row.net:SetText(G.Signed(m.goldNet))
    row.last:SetText(m.goldLast > 0 and W.Ago(m.goldLast, UI.now) or "")
end

function G:Build(parent)
    local root = CreateFrame("Frame", nil, parent)
    root:SetAllPoints()
    root:Hide()
    self.root = root
    self.cards = {}
    for i = 1, 5 do self.cards[i] = G.Card(root) end
    self.shown = 4
    -- sous les cartes : combien de joueurs, et le chemin vers chaque mouvement d'or (l'Historique, filtre Or)
    -- thème Doré : cette ligne dans la bande des outils, après la recherche ; les cartes dessous
    local line = T.dore and -T.TOOLS_H / 2 or -(12 + G.CARD_H + 19)
    self.all = W.Button(root, "Voir chaque mouvement d'or", function()
        S.kind, S.tab = "money", "all"
        UI:Open("history")
    end, { h = T.dore and 26 or 22, font = F.small })
    self.all:SetPoint("RIGHT", root, "TOPRIGHT", -PAD, line)
    self.summary = W.Text(root, F.small, C.muted)
    self.summary:SetPoint("LEFT", root, "TOPLEFT", T.dore and (T.TOOL_X + 6) or PAD, line)
    self.summary:SetPoint("RIGHT", self.all, "LEFT", -12, 0)
    if T.dore then
        self.well = T.Well(root)
        self.well:SetPoint("TOPLEFT", PAD, -(T.TOOLS_H + T.CARD_H + 8))
        self.well:SetPoint("BOTTOMRIGHT", -PAD, 0)
    end
    local host = self.well or root
    self.header = Header(host, G.COLS, function(field)
        if S.goldSort == field then S.goldDesc = not S.goldDesc
        else S.goldSort = field; S.goldDesc = (field ~= "name" and field ~= "rank") end
        self.key = nil
        UI:Refresh()
    end)
    self.list = W.List(host, 28, G.Make, G.Fill)
    if T.dore then
        T.InWell(self.well, self.header, self.list)
    else
        self.header:SetPoint("TOPLEFT", PAD, line - 17)
        self.header:SetPoint("TOPRIGHT", -PAD, line - 17)
        self.list:SetPoint("TOPLEFT", self.header, "BOTTOMLEFT", 0, -2)
        self.list:SetPoint("BOTTOMRIGHT", -PAD, 8)
        W.Backdrop(root, self.header, self.list)
    end
    self.empty = W.Text(host, F.body, T.EMPTY, "CENTER")
    self.empty:SetPoint("CENTER", self.list, "CENTER", 0, 0)
end

function G:Layout()
    -- les cartes se partagent toute la largeur : quatre, ou cinq quand l'or en banque est connu
    local n = self.shown
    local total = (self.root:GetWidth() or 0) - 2 * PAD
    if total < 300 then total = DEFAULT_W - 2 * PAD end
    local cw = math.floor((total - (n - 1) * 8) / n)
    for i, c in ipairs(self.cards) do
        c:ClearAllPoints()
        if i <= n then
            c:SetPoint("TOPLEFT", PAD + (i - 1) * (cw + 8), T.dore and -T.TOOLS_H or -12)
            c:SetWidth(i < n and cw or (total - (n - 1) * (cw + 8)))   -- la dernière finit au bord
            c:Show()
        else
            c:Hide()
        end
    end
    self.pos = ColumnPos(G.COLS, (self.list:GetWidth() or 800) - T.EDGE)
    self.header:Place(self.pos, T.LEFT)
    for _, row in ipairs(self.list.rows) do PlaceCells(row, G.COLS, self.pos, T.LEFT) end
end

function G:Refresh(guild, r)
    S.goldSort = S.goldSort or "outGold"
    if S.goldDesc == nil then S.goldDesc = true end
    self.header:Mark(S.goldSort, S.goldDesc)
    -- ce que la banque contient : connu une fois la banque ouverte avec l'addon
    local bank = guild and guild.bankGold
    local n = bank and 5 or 4
    if n ~= self.shown then
        self.shown = n
        self:Layout()
    end
    if bank then G.Set(self.cards[5], 5, G.Coin(bank.v), Tf("vu %s", W.AgoExact(bank.t, UI.now)), W.Money(bank.v)) end
    if not r then
        for i = 1, 4 do G.Set(self.cards[i], i) end
        self.list:SetData({})
        self.key = nil
        self.summary:SetText(guild and Tr("Calcul en cours...") or "")
        self.empty:SetText(guild and "" or Tr("Tu n'es pas dans une guilde."))
        self.empty:Show()
        return
    end

    -- (la langue : la recherche compare au nom montré)
    local key = tostring(r) .. "|" .. S.search .. "|" .. S.goldSort .. "|" .. tostring(S.goldDesc) .. "|" .. ns.Lang()
    if self.key ~= key then
        local q, list = S.search, {}
        local dep, ret, rep, all = 0, 0, 0, 0
        for _, m in ipairs(r.list) do
            if m.inGold > 0 or m.outGold > 0 or m.repair > 0 or m.tabBuy > 0 then
                all = all + 1
                if m.inGold > 0 then dep = dep + 1 end
                if m.outGold > 0 then ret = ret + 1 end
                if m.repair > 0 then rep = rep + 1 end
                local info = guild.members[m.key]
                m.rankIndex = info and info.r
                if q == "" or W.Fold(GBW.WhoLabel(m.name)):find(q, 1, true) or W.Fold(m.key):find(q, 1, true) then list[#list + 1] = m end
            end
        end
        -- à égalité, toujours le même ordre (par nom complet)
        local less, desc = G.SORT[S.goldSort] or G.SORT.outGold, S.goldDesc
        table.sort(list, function(a, b)
            if less(a, b) then return not desc end
            if less(b, a) then return desc end
            return a.key < b.key
        end)
        self.list:SetData(list, self.key ~= nil and self.lastSearch == q)
        self.key, self.lastSearch = key, q
        self.count, self.all_n, self.dep_n, self.ret_n, self.rep_n = #list, all, dep, ret, rep
    else
        self.list:Update()
    end

    local g = r.gold
    G.Set(self.cards[1], 1, G.Coin(g.inV), g.inN > 0
        and (Plural(g.inN, "dépôt", "dépôts") .. ", " .. Plural(self.dep_n, "joueur", "joueurs")) or Tr("aucun dépôt"), W.Money(g.inV))
    G.Set(self.cards[2], 2, G.Coin(g.outV), g.outN > 0
        and (Plural(g.outN, "retrait", "retraits") .. ", " .. Plural(self.ret_n, "joueur", "joueurs")) or Tr("aucun retrait"), W.Money(g.outV))
    G.Set(self.cards[3], 3, G.Coin(g.repair), g.repairN > 0
        and (Times(g.repairN) .. ", " .. Plural(self.rep_n, "joueur", "joueurs")) or Tr("aucune"), W.Money(g.repair))
    local net = g.inV - g.outV - g.repair - g.tabBuy
    G.Set(self.cards[4], 4, G.Signed(net), g.tabBuy > 0 and Tf("dont onglets %s", G.Coin(g.tabBuy)) or Tr("entrées moins sorties"),
        G.Signed(net, true))

    if self.all_n == 0 then
        self.summary:SetText("")
        self.empty:SetText(Tr("Aucun mouvement d'or sur cette période."))
        self.empty:Show()
    else
        self.summary:SetText(Count(self.all_n, "%s joueur a des mouvements d'or sur la période", "%s joueurs ont des mouvements d'or sur la période")
            .. (T.dore and "" or ("      " .. W.Hex(C.faint) .. Tr("clic sur une colonne pour trier") .. "|r")))
        if self.count == 0 then
            self.empty:SetText(Tr("Aucun joueur ne correspond à la recherche."))
            self.empty:Show()
        else
            self.empty:Hide()
        end
    end
end

-- ---------------------------------------------------------------------------
-- Export CSV
-- ---------------------------------------------------------------------------
local EXPORT_MAX = 10000
local exportFrame

local function Csv(s)
    s = tostring(s or "")
    if s:find('[,"\n;]') then s = '"' .. s:gsub('"', '""') .. '"' end
    return s
end

function UI:Export()
    local view = V[S.view]
    local guild = UI.guild
    if not guild or not view or not view.data then return end
    if not exportFrame then
        -- thème Doré : un panneau bordé sous la bande des outils, dans les marges de la fenêtre
        local d = T.dore
        local x = d and 14 or PAD
        local f = CreateFrame("Frame", nil, frame)
        f:SetPoint("TOPLEFT", frame.content, "TOPLEFT", d and PAD or 0, d and -T.TOOLS_H or 0)
        f:SetPoint("BOTTOMRIGHT", frame.content, "BOTTOMRIGHT", d and -PAD or 0, 0)
        f:SetFrameLevel(frame.content:GetFrameLevel() + 50)
        f:EnableMouse(true)
        f.bg = W.Rect(f, d and T.EXPORT_BG or C.bg)
        f.bg:SetAllPoints()
        if d then W.Border(f, T.HEAD_LINE) end
        f.close = W.Button(f, "Fermer", function() f:Hide() end, { h = d and 26 or 24, font = F.small })
        f.close:SetPoint("TOPRIGHT", -x, -12)
        f.title = W.Text(f, d and F.card or F.head, d and T.GOLD or C.text)
        if d then f.title:SetPoint("LEFT", f, "TOPLEFT", x, -25) else f.title:SetPoint("TOPLEFT", PAD, -14) end
        f.hint = W.Text(f, F.small, C.muted)
        if d then f.hint:SetPoint("TOPLEFT", x, -46) else f.hint:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -6) end
        local box = CreateFrame("Frame", nil, f)
        box:SetPoint("TOPLEFT", x, d and -69 or -56)
        box:SetPoint("BOTTOMRIGHT", -x, d and 12 or 10)
        box.bg = W.Panel(box, d and T.CSV_BG or C.input, d and C.edge or C.line, 8)
        local scroll = CreateFrame("ScrollFrame", nil, box)
        scroll:SetPoint("TOPLEFT", 8, -8)
        scroll:SetPoint("BOTTOMRIGHT", -8, 8)
        scroll:EnableMouseWheel(true)
        scroll:SetScript("OnMouseWheel", function(self, d)
            local v = (self:GetVerticalScroll() or 0) - d * 60
            local max = self:GetVerticalScrollRange() or 0
            self:SetVerticalScroll(math.max(0, math.min(v, max)))
        end)
        local eb = CreateFrame("EditBox", nil, scroll)
        eb:SetMultiLine(true)
        eb:SetAutoFocus(false)
        eb:SetFontObject(F.small)
        eb:SetTextColor(C.text[1], C.text[2], C.text[3])
        eb:SetWidth(800)
        eb:SetScript("OnEscapePressed", function(self) self:ClearFocus(); f:Hide() end)
        scroll:SetScrollChild(eb)
        f.scroll, f.edit = scroll, eb
        f:SetScript("OnSizeChanged", function(self) self.edit:SetWidth(math.max(200, (self:GetWidth() or 800) - 2 * PAD - 20)) end)
        exportFrame = f
    end
    local data = view.data
    local n = math.min(#data, EXPORT_MAX)
    -- les titres des colonnes et les onglets dans la langue choisie ; la date (ISO) et le code de l'action
    -- (deposit, withdraw...) tels quels, les mêmes dans les deux langues pour un tableur
    local lines = { Tr("date,joueur,action,objet,id_objet,quantite,or_po,onglet") }
    local E = guild.E
    for j = n, 1, -1 do                -- du plus ancien au plus récent
        local i = data[j]
        local info = GBW.KT[E.kt[i]]
        local when = date("%Y-%m-%d %H:%M", E.t[i])
        local cols
        if info.kind == "money" then
            cols = { when, Who(GBW.Key(E.who[i])), info.type, "", "", "", string.format("%.4f", (E.n[i] or 0) / 10000), Tr("Or") }
        else
            cols = { when, Who(GBW.Key(E.who[i])), info.type, NameAt(E, i) or "", E.id[i] or "", E.n[i] or 0, "", TabName(guild, E.tab[i]) }
        end
        for x = 1, #cols do cols[x] = Csv(cols[x]) end
        lines[#lines + 1] = table.concat(cols, ",")
    end
    exportFrame.lang = ns.Lang()          -- (refait par UI:Refresh si la langue change pendant qu'il est ouvert)
    exportFrame.title:SetText(Tf("Export CSV : %s", Plural(n, "ligne", "lignes")))
    local hint = Tr("Le texte est sélectionné : Ctrl+C pour copier, puis colle dans Excel ou Google Sheets.")
    if #data > EXPORT_MAX then
        hint = Tf("Seules les %s plus récentes sont exportées : réduis la période pour le reste.", W.Group(EXPORT_MAX)) .. " " .. hint
    end
    exportFrame.hint:SetText(hint)
    exportFrame:Show()
    exportFrame.edit:SetWidth(math.max(200, (exportFrame:GetWidth() or 800) - 2 * PAD - 20))
    exportFrame.edit:SetText(table.concat(lines, "\n"))
    exportFrame.edit:SetFocus()
    exportFrame.edit:HighlightText()
    exportFrame.scroll:SetVerticalScroll(0)
end

function UI:CloseExport()
    if exportFrame then exportFrame:Hide() end
end

-- ---------------------------------------------------------------------------
-- Fenêtre
-- ---------------------------------------------------------------------------
local function SavePos()
    local s = GuildBankWatchDB.settings
    local point, _, rel, x, y = frame:GetPoint()
    s.ui = s.ui or {}
    s.ui.point, s.ui.rel, s.ui.x, s.ui.y = point, rel, x, y
    s.ui.w, s.ui.h = frame:GetWidth(), frame:GetHeight()
end

-- (des clés, comme les noms des vues : W.Tip et les onglets les traduisent au moment de les montrer)
local STATUS_TIP = { "D'où viennent ces lignes",
    "L'addon lit le journal de chaque onglet quand tu ouvres la banque, puis toutes les 20 secondes tant qu'elle reste ouverte. Les autres joueurs qui ont l'addon lisent aussi la banque quand ils l'ouvrent et envoient ce qu'ils lisent aux officiers connectés ; eux ne voient ni la fenêtre ni aucun message.",
    "Une ligne vue par un seul joueur hors des officiers reste non vérifiée, et ne compte pas dans les bilans, jusqu'à ce qu'un officier ou un autre joueur la voie. Une ligne qu'un officier ne trouve pas dans le journal est démentie.",
    "Blizzard ne garde que les 25 dernières actions par onglet, et donne l'heure à l'heure près. Plus il y a de joueurs avec l'addon, plus rien ne passe entre deux lectures." }

-- les vues, dans l'ordre des onglets
-- l'onglet des gualeux s'écrit en rouge (Widgets.NavTab, Themes.Tab : red)
local NAV_VIEWS = { { "history", "Historique" }, { "members", "Membres" }, { "watch", "Gualeux", red = true }, { "gold", "Or" },
    { "costs", "Coûts" }, { "tabs", "Onglets" }, { "lottery", "Loterie" }, { "stats", "Statistiques" } }
-- ce dont les vues Loterie, Statistiques et Coûts se servent (Lottery.lua, Stats.lua, Costs.lua : ce
-- fichier approche des 200 variables locales de Lua)
UI.PAD, UI.Header, UI.PlaceCells, UI.ColumnPos, UI.ClassColor = PAD, Header, PlaceCells, ColumnPos, ClassColor

-- (2.17.2) une vue qui casse : fn passe par UI.Try, qui rend ok, err. L'erreur va au gestionnaire
-- d'erreurs du jeu (BugSack, ou la fenêtre d'erreurs de /console scriptErrors 1 : rien sinon) depuis
-- l'endroit même où elle casse, pour que sa trace montre la ligne fautive, une seule fois par vue et par
-- session (une vue cassée le reste à chaque rafraîchissement) ; les cinq premières erreurs différentes
-- de la session sont gardées dans la sauvegarde (lastErrors, celles d'une session d'avant remplacées :
-- envoyées avec les logs). Jamais rien dans la discussion du jeu (elle ne doit pas se
-- remplir de messages d'erreur). quiet : seulement gardée (le thème, que SafeBuild remplace ou relance)
UI.said, UI.dead, UI.ghost, UI.seen = {}, {}, {}, {}
function UI.Keep(key, e)
    local msg = tostring(e)
    if type(GuildBankWatchDB) == "table" and (UI.kept or 0) < 5 and not UI.seen[msg] then
        UI.seen[msg] = true
        if not UI.kept then UI.kept = 0; GuildBankWatchDB.lastErrors = {} end
        UI.kept = UI.kept + 1
        GuildBankWatchDB.lastErrors[UI.kept] = { t = time(), version = GBW.VERSION, theme = T.name, view = key,
            msg = msg, stack = debugstack and debugstack() or nil }
    end
end
-- (2.18.1) les erreurs de l'addon qui ne passent pas par UI.Try (un script OnShow ou OnUpdate, une
-- minuterie, un évènement) : le gestionnaire d'erreurs du jeu les reçoit ; il est gardé tel quel et appelé
-- comme avant, on y lit seulement au passage celles qui nomment l'addon, gardées dans la sauvegarde sous
-- « jeu ». Rien si un autre addon tient déjà le gestionnaire (BugGrabber le verrouille) ou si le jeu ne le
-- permet pas. Jamais rien dans la discussion.
function UI.Watch()
    if UI.watching or not (geterrorhandler and seterrorhandler) then return end
    local old = geterrorhandler()
    if type(old) ~= "function" then return end
    UI.watching = true
    local function watch(...)
        pcall(function(e)
            local msg = tostring(e)
            if msg:find("GuildBankWatch", 1, true) then UI.Keep("jeu", msg) end
        end, ...)
        return old(...)
    end
    -- (un autre addon peut avoir remplacé seterrorhandler par une fonction qui ne fait rien : suivi
    -- seulement si le jeu rend bien notre fonction)
    local set = pcall(seterrorhandler, watch)
    local got, now = pcall(geterrorhandler)
    UI.watching = set and got and now == watch
end
function UI.Try(key, fn, quiet)
    local ok, err = xpcall(fn, function(e)
        UI.Keep(key, e)
        if not quiet and not UI.said[key] then
            local handler = geterrorhandler and geterrorhandler()
            if handler then pcall(handler, e) end
        end
        return e
    end)
    if not ok and not quiet then UI.said[key] = true end
    return ok, err
end

-- une vue qui ne s'est pas construite : un cadre à part montré à sa place, qui dit pourquoi (le sien,
-- peut-être commencé, reste caché : ses minuteries, qui regardent s'il est visible, ne tournent plus) ;
-- elle n'est plus rafraîchie ni mise en page jusqu'au prochain /reload. Son fichier peut aussi manquer
-- (V[key] nil : un fichier qui n'a pas chargé, ou ajouté jeu ouvert)
function UI.DeadView(key, parent)
    UI.dead[key] = true
    local v = V[key]
    if v and v.root then v.root:Hide() end
    local ghost = CreateFrame("Frame", nil, parent)
    ghost:SetAllPoints()
    ghost:Hide()
    local note = W.Text(ghost, F.body, C.muted, "CENTER")
    note:SetWordWrap(true)
    note:SetPoint("LEFT", 40, 0)
    note:SetPoint("RIGHT", -40, 0)
    W.Label(note, "Cet onglet n'a pas pu s'ouvrir à cause d'une erreur.")
    ghost.note = note
    UI.ghost[key] = ghost
end

local function Build()
    local s = GuildBankWatchDB.settings
    -- (le thème est choisi quand la sauvegarde est lue, après le chargement de ce fichier)
    PAD = T.dore and T.PAD or 14
    UI.PAD = PAD
    MIN_H = 560                                    -- (3.3.0 : le thème Simple aussi, pour le mur des trophées)
    S.period = s.period or S.period
    local f = CreateFrame("Frame", "GuildBankWatchFrame", UIParent)
    frame = f
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:SetResizable(true)
    if f.SetDontSavePosition then f:SetDontSavePosition(true) end
    if f.SetResizeBounds then f:SetResizeBounds(MIN_W, MIN_H, 1800, 1200) elseif f.SetMinResize then f:SetMinResize(MIN_W, MIN_H) end
    local ui = s.ui
    if ui and ui.w == 980 and ui.h == 620 then ui.w, ui.h = DEFAULT_W, DEFAULT_H end
    if ui and ui.w and ui.w < MIN_W then ui.w = MIN_W end
    if ui and ui.h and ui.h < MIN_H then ui.h = MIN_H end
    f:SetSize(ui and ui.w or DEFAULT_W, ui and ui.h or DEFAULT_H)
    if ui and ui.point then f:SetPoint(ui.point, UIParent, ui.rel or ui.point, ui.x or 0, ui.y or 0) else f:SetPoint("CENTER") end
    f:Hide()
    tinsert(UISpecialFrames, "GuildBankWatchFrame")
    if T.dore then
        -- le cadre doré, le titre, l'en-tête, la bande des outils, le pied et les onglets du bas
        -- (« Tout » y dit « toute la période » : son contexte, comme pour les boutons du thème Simple)
        local periods = {}
        for _, p in ipairs(A.PERIODS) do periods[#periods + 1] = { p.key, p.label, ctx = "period" } end
        local ch = T.Chrome(f, {
            close = function() f:Hide() end,
            dragStart = function() f:StartMoving() end,
            dragStop = function() f:StopMovingOrSizing(); SavePos() end,
            setPeriod = function(key) UI:SetPeriod(key) end,
            openWatch = function() UI:Open("watch") end,
            open = function(key) UI:Open(key) end,
            search = function(text) UI:SetSearch(text) end,
            find = function(text) UI:Find(text, true) end,
            export = function() UI:Export() end,
            resizeStart = function() f:StartSizing("BOTTOMRIGHT") end,
            resizeStop = function() f:StopMovingOrSizing(); SavePos(); UI:Layout() end,
            statusTip = STATUS_TIP, periods = periods, views = NAV_VIEWS,
            -- (pas d'engrenage si Settings.lua n'est pas chargé : le jeu ne lit un fichier ajouté par une
            -- mise à jour qu'après un redémarrage, pas au /reload)
            gear = ns.Set and function(parent) return ns.Set:Button(parent, { w = 18, h = 18, icon = 12, iconColor = T.hex("f3d27a") }) end,
        })
        f.chrome, f.sub, f.search, f.status, f.csv, f.content = ch, ch.sub, ch.search, ch.status, ch.csv, ch.content
        f.periodBox = ch.periodBox
        f.update = ch.update
        navTabs, periodChips = ch.tabs, ch.periods
    else
        local poli = W.Poli()
        if poli then
            -- (thème Simple poli : la fenêtre aux coins arrondis, son ombre douce, un trait sombre juste
            -- autour ; son liseré clair sur un cadre par-dessus tout ce qu'elle contient)
            f.shadow = W.Sh.Shadow(f, 8)
            W.Sh.Box(f, { r = 8, rPx = 1, insetPx = -1, edge = { 0, 0, 0, 0.55 }, edgeLayer = "BACKGROUND", edgeSub = -7 })
            f.bg = W.Sh.Box(f, { r = 8, fill = C.bg }).fill
            f.rim = CreateFrame("Frame", nil, f)
            f.rim:SetAllPoints()
            f.rim:SetFrameLevel((f:GetFrameLevel() or 1) + 40)
            W.Sh.Box(f.rim, { r = 8, edge = { 1, 1, 1, 0.075 }, edgeLayer = "OVERLAY" })
        else
            f.bg = W.Rect(f, C.bg)
            f.bg:SetAllPoints()
            W.Border(f, { 1, 1, 1, 0.10 })
            T.Ring(f, { 0, 0, 0, 0.55 }, 1)       -- (2.18.1) un liseré sombre autour : la fenêtre se détache du jeu
        end

        -- en-tête : on déplace la fenêtre en le tirant
        local head = CreateFrame("Frame", nil, f)
        head:SetPoint("TOPLEFT")
        head:SetPoint("TOPRIGHT")
        head:SetHeight(HEADER_H)
        head:EnableMouse(true)
        head:RegisterForDrag("LeftButton")
        head:SetScript("OnDragStart", function() f:StartMoving() end)
        head:SetScript("OnDragStop", function() f:StopMovingOrSizing(); SavePos() end)
        local mark
        if poli then
            -- (l'en-tête et la barre des onglets : une seule bande, aux coins du haut arrondis comme la
            -- fenêtre ; le trait doré en pilule)
            head.bg = W.Sh.Box(head, { r = 8, corners = "top" }).fill
            head.bg:Shade({ 0.082, 0.094, 0.114, 1 }, C.bar)
            mark = CreateFrame("Frame", nil, head)
            mark:SetSize(3, 24)
            W.Sh.Box(mark, { r = 99, layer = "ARTWORK", fill = C.accent })
        else
            head.bg = W.Rect(head, C.bar)
            head.bg:SetAllPoints()
            head.sheen = W.Rect(head, C.sheen, "BORDER")      -- (2.18.1) un reflet d'un pixel en haut de l'en-tête
            head.sheen:SetPoint("TOPLEFT", 1, -1)
            head.sheen:SetPoint("TOPRIGHT", -1, -1)
            head.sheen:SetHeight(1)
            mark = W.Rect(head, C.accent, "ARTWORK")
            mark:SetSize(3, 24)
        end
        mark:SetPoint("LEFT", 16, 0)
        local title = W.Text(head, F.title, C.text)
        title:SetPoint("TOPLEFT", mark, "TOPRIGHT", 11, 1)
        W.Label(title, "Banque de guilde")
        f.sub = W.Text(head, F.small, C.muted)
        f.sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -3)
        local close
        if poli then
            -- (la croix et l'engrenage : des icônes au pixel exact, un survol arrondi)
            close = W.Button(head, "", function() f:Hide() end, { w = 28, h = 28, bg = false, r = 6 })
            close.icon = W.Sh.Tex(close, "close", 10, C.muted, "OVERLAY")
            close.icon:SetPoint("CENTER", 0, 0)
            close:HookScript("OnEnter", function(self) self.icon:SetVertexColor(C.text[1], C.text[2], C.text[3], 1) end)
            close:HookScript("OnLeave", function(self) self.icon:SetVertexColor(C.muted[1], C.muted[2], C.muted[3], 1) end)
            close:SetPoint("RIGHT", -10, 0)
        else
            close = W.Button(head, "×", function() f:Hide() end, { w = 34, h = 34, bg = false, font = F.title, color = C.muted })
            close:SetPoint("RIGHT", -8, 0)
        end
        local gear = ns.Set and ns.Set:Button(head, poli and { w = 28, h = 28, bg = false, icon = 16, iconColor = C.muted, r = 6 }
            or { w = 34, h = 34, bg = false, icon = 16, iconColor = C.muted })
        if gear then gear:SetPoint("RIGHT", close, "LEFT", poli and -4 or -2, 0) end
        f.search = W.Search(head, "Rechercher un joueur ou un objet", function(text) UI:SetSearch(text) end,
            function(text) UI:Find(text, true) end)
        f.search:SetWidth(300)
        f.search:SetPoint("RIGHT", gear or close, "LEFT", -6, 0)
        -- la mise à jour qui attend (2.16.0), avant la recherche
        f.update = T.UpdateBadge(head)
        f.update:SetPoint("RIGHT", f.search, "LEFT", -12, 0)

        -- navigation et période
        local nav = CreateFrame("Frame", nil, f)
        nav:SetPoint("TOPLEFT", head, "BOTTOMLEFT")
        nav:SetPoint("TOPRIGHT", head, "BOTTOMRIGHT")
        nav:SetHeight(NAV_H)
        if poli then
            -- (la barre des onglets dans la même bande que l'en-tête, sans filet dessous)
            local band = W.Rect(nav, C.bar)
            band:SetAllPoints()
        else
            local navLine = W.Line(nav)
            navLine:SetPoint("BOTTOMLEFT")
            navLine:SetPoint("BOTTOMRIGHT")
        end
        local prev
        for _, v in ipairs(NAV_VIEWS) do
            local key = v[1]
            local b = W.NavTab(nav, v[2], function() UI:Open(key) end, v.red)
            b.text = v[2]
            if prev then b:SetPoint("LEFT", prev, "RIGHT", 2, 0) else b:SetPoint("LEFT", 8, 0) end
            navTabs[key] = b
            prev = b
        end
        prev = nil
        for i = #A.PERIODS, 1, -1 do
            local p = A.PERIODS[i]
            local c = W.Chip(nav, p.label, function() UI:SetPeriod(p.key) end, "period")
            if prev then c:SetPoint("RIGHT", prev, "LEFT", -W.ChipGap(), 0) else c:SetPoint("RIGHT", poli and -(PAD + 2) or -PAD, 0) end
            periodChips[p.key] = c
            prev = c
        end
        if poli then
            -- (les périodes sur un seul fond arrondi, de gauche à droite)
            local list = {}
            for _, p in ipairs(A.PERIODS) do list[#list + 1] = periodChips[p.key] end
            f.periodGroup = W.ChipGroup(nav, list)
        end
        local plabel = W.Text(nav, F.tiny, C.faint, "RIGHT")
        plabel:SetPoint("RIGHT", prev, "LEFT", poli and -12 or -10, 0)
        W.Label(plabel, "Période", W.Upper)
        f.periodBox = { plabel }
        for _, c in pairs(periodChips) do f.periodBox[#f.periodBox + 1] = c end
        -- (le fond groupé des périodes, caché avec elles dans la Loterie, les Statistiques, les Recettes)
        if f.periodGroup then f.periodBox[#f.periodBox + 1] = f.periodGroup.box end

        -- pied
        local foot = CreateFrame("Frame", nil, f)
        foot:SetPoint("BOTTOMLEFT")
        foot:SetPoint("BOTTOMRIGHT")
        foot:SetHeight(FOOT_H)
        if not poli then                                  -- (thème Simple poli : le pied sur le fond de la fenêtre)
            foot.bg = W.Rect(foot, C.bar)
            foot.bg:SetAllPoints()
            foot.line = W.Line(foot)                          -- (2.18.1) un filet au-dessus du pied
            foot.line:SetPoint("TOPLEFT")
            foot.line:SetPoint("TOPRIGHT")
        end
        f.status = W.Text(foot, F.small, C.muted)
        f.status:SetPoint("LEFT", 22, 0)
        local hit = CreateFrame("Frame", nil, foot)
        hit:SetPoint("TOPLEFT", foot, "TOPLEFT", 10, 0)
        hit:SetPoint("BOTTOMRIGHT", foot, "BOTTOMRIGHT", -200, 0)
        hit:EnableMouse(true)
        hit:SetScript("OnEnter", function(self) W.Tip(self, STATUS_TIP, "ANCHOR_TOP") end)
        hit:SetScript("OnLeave", function(self) W.Untip(self) end)
        local grip = CreateFrame("Button", nil, f)
        grip:SetSize(16, 16)
        grip:SetPoint("BOTTOMRIGHT", -3, 3)
        if poli then
            -- (la poignée : six points ronds, plus clairs sous la souris)
            grip.dots = W.Sh.Tex(grip, "grip", 11, { 1, 1, 1, 0.28 }, "OVERLAY")
            grip.dots:SetPoint("BOTTOMRIGHT", -2, 2)
            grip:SetScript("OnEnter", function(self) self.dots:SetVertexColor(1, 1, 1, 0.55) end)
            grip:SetScript("OnLeave", function(self) self.dots:SetVertexColor(1, 1, 1, 0.28) end)
        else
            grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
            grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
            grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
        end
        grip:SetScript("OnMouseDown", function() f:StartSizing("BOTTOMRIGHT") end)
        grip:SetScript("OnMouseUp", function() f:StopMovingOrSizing(); SavePos(); UI:Layout() end)
        f.csv = W.Button(foot, "Exporter en CSV", function() UI:Export() end, { h = 20, font = F.small,
            tip = { "Exporter en CSV", "Les lignes affichées, pour un tableur." } })
        f.csv:SetPoint("RIGHT", grip, "LEFT", -8, 0)

        local content = CreateFrame("Frame", nil, f)
        content:SetPoint("TOPLEFT", nav, "BOTTOMLEFT", 0, 0)
        content:SetPoint("BOTTOMRIGHT", foot, "TOPRIGHT", 0, 0)
        f.content = content
    end
    -- (2.17.2) chaque vue construite à part. Une vue qui cassait (une erreur que seul le jeu montre)
    -- laissait les suivantes sans cadre : chaque changement d'onglet s'arrêtait sur elles (UI:Open) et des
    -- onglets restaient vides. Thème Simple : la vue cassée a un cadre qui le dit, l'erreur va au
    -- gestionnaire d'erreurs du jeu et dans la sauvegarde (UI.Try), les autres vues marchent. Thème Doré : l'erreur est relancée une fois
    -- toutes les vues essayées, pour que SafeBuild reprenne le thème Simple comme avant
    UI.dead, UI.ghost = {}, {}
    local failed, why
    for _, key in ipairs({ "history", "members", "watch", "gold", "costs", "tabs", "lottery", "stats", "profile", "recipes" }) do
        local v = V[key]
        local ok, err = UI.Try(key, function() v:Build(f.content) end, T.dore)
        if not ok then
            if failed == nil then failed, why = true, err end
            if not T.dore and not pcall(UI.DeadView, key, f.content) then UI.dead[key] = true end
        end
    end
    if failed and T.dore then error(why ~= nil and why or "?", 0) end
    if ns.Set then                                -- les Réglages, par-dessus tout
        local ok, err = UI.Try("settings", function() ns.Set:Build(f) end, T.dore)
        if not ok and T.dore then error(err ~= nil and err or "?", 0) end
    end

    -- (2.18.1) la vue est ouverte même si ce qui la précède casse
    f:SetScript("OnShow", function()
        UI.Try("fenetre:ouverture", function()
            UI.Reseat()                                -- (2.18.2) la zone des vues placée par le jeu
            if C_GuildInfo and C_GuildInfo.GuildRoster then C_GuildInfo.GuildRoster() end
            UI:Layout()
        end)
        UI:Open(S.view, S.view == "recipes" and S.recipes or S.profile)
    end)
    f:SetScript("OnHide", function() W.CloseMenu(); UI:CloseExport() end)
    f:SetScript("OnSizeChanged", function() UI:Layout() end)
end

-- Le thème Doré qui ne se construit pas laisse la place au thème Simple jusqu'au prochain
-- chargement (le choix gardé ne change pas : il est retenté au chargement suivant).
-- (2.17.2 : sans rien dire dans la discussion ; l'erreur gardée dans la sauvegarde, UI.Try)
local function SafeBuild()
    if not T.dore then
        local ok, err = UI.Try("theme", Build, true)      -- (gardée, puis relancée comme avant)
        if not ok then error(err ~= nil and err or "?", 0) end
        return
    end
    local ok = UI.Try("theme", Build, true)
    if ok then return end
    if frame then frame:Hide() end
    frame, exportFrame = nil, nil
    T.Apply("simple")
    navTabs, periodChips = {}, {}
    Build()
end

-- (2.18.2) La zone des vues remise sur ses propres ancres, les mêmes. Dans WoW Forever, en thème Simple,
-- elle restait sans place ni taille dès la première ouverture (2 chargements sur 2 dans l'essai) (IsRectValid faux, largeur 0) alors que la barre des onglets et le pied, ses
-- ancres, étaient bien placés : aucune vue n'était dessinée, les onglets restaient vides (et la réparation
-- de la 2.18.1, qui raccrochait la vue à cette zone, ne pouvait rien). La raccrocher aux mêmes points
-- suffit pour que le jeu la place (essayé en jeu le 2026-12-13). Thème Simple et Doré : ses points sont
-- relus tels qu'ils sont.
function UI.Reseat()
    local c = frame and frame.content
    if not c or not c.GetNumPoints then return end
    local n = c:GetNumPoints()
    if type(n) ~= "number" or n < 1 then return end
    local pts = {}
    for i = 1, n do
        local p = { c:GetPoint(i) }
        if type(p[1]) ~= "string" then return end          -- (un point illisible : rien n'est touché)
        pts[i] = p
    end
    c:ClearAllPoints()
    for _, p in ipairs(pts) do c:SetPoint(p[1], p[2], p[3], p[4], p[5]) end
    return true
end

function UI:Layout()
    if not frame then return end
    -- (2.17.2) une vue qui casse ici ne prive plus les autres de leur mise en page (ni la fenêtre de
    -- l'ouverture de sa vue, qui suit dans son OnShow)
    for k, v in pairs(V) do
        if not UI.dead[k] then UI.Try(k, function() v:Layout(); if v.list then v.list:Layout() end end) end
    end
    UI.Try("fenetre:entete", function() UI.FitPeriod(); UI.FitHead() end)
end

-- Thème Simple : la ligne de la guilde, sous le titre, s'arrête avant le bandeau de la mise à jour ou la
-- recherche (un nom de guilde long finit en « ... » au lieu de passer dessous)
function UI.FitHead()
    if not frame or frame.chrome or not frame.sub or not frame.search then return end
    local b = frame.update
    local on = b and b:IsShown()
    if on and b.Fit then b:Fit() end           -- (sa largeur suit le mot : la langue a pu changer)
    -- depuis le bord droit de la recherche, qui ne bouge pas (son bord gauche peut ne pas être encore
    -- recalculé juste après un changement de largeur)
    local left, right = frame.sub:GetLeft(), frame.search:GetRight()
    if not left or not right then return end
    right = right - frame.search:GetWidth() - (on and (12 + b:GetWidth()) or 0)
    frame.sub:SetWidth(math.max(40, right - 12 - left))
end

-- Thème Simple : la période est à droite des onglets ; s'ils arrivent à moins de 16 pixels de son
-- titre « PÉRIODE », le titre s'efface (les boutons de la période restent et se lisent seuls).
function UI.FitPeriod()
    if not frame or frame.chrome or not frame.periodBox then return end
    local label, last, first = frame.periodBox[1], navTabs.stats, A.PERIODS[1] and periodChips[A.PERIODS[1].key]
    if not (label and last and first) then return end
    local right, left = last:GetRight(), first:GetLeft()
    if not right or not left then return end
    local room = left - 10 - (label:GetStringWidth() or 0) - right
    label:SetAlpha(room >= 16 and 1 or 0)
end

function UI:Open(view, arg)
    if not frame then return end
    if view == "profile" then
        if not arg then view = "members" else
            if S.view ~= "profile" then S.back = S.view end
            S.profile = arg
        end
    end
    -- (2.18.0) les recettes d'un joueur (Recipes.lua) : arg = { key, prof } ; Retour revient à la vue d'où
    -- l'on vient. Sans joueur : Statistiques
    if view == "recipes" then
        if not arg then view = "stats" else
            if S.view ~= "profile" and S.view ~= "recipes" then S.back = S.view end
            if arg ~= S.recipes then arg.keep = nil end
            S.recipes = arg
        end
    end
    S.view = view
    -- (2.18.1) chaque morceau à part (UI.Try) : la vue est montrée et rafraîchie même si les onglets, la
    -- période ou l'en-tête cassent, et leur erreur est gardée
    UI.Try("ouvrir:onglets", function()
        if ns.Set then ns.Set:Close() end      -- (changer de vue ferme les Réglages)
        for k, b in pairs(navTabs) do b:SetActive(k == view or ((view == "profile" or view == "recipes") and k == S.back)) end
    end)
    -- (2.17.2) les autres cachées d'abord, la vue montrée ensuite : rien ne dépend plus de l'ordre de pairs
    for k, v in pairs(V) do if k ~= view and v.root then pcall(v.root.Hide, v.root) end end
    for k, g in pairs(UI.ghost) do if k ~= view then pcall(g.Hide, g) end end
    UI.Try("ouvrir:vue", function()
        if UI.ghost[view] then UI.ghost[view]:Show()
        elseif not UI.dead[view] and V[view] and V[view].root then V[view].root:Show() end
    end)
    UI.Try("ouvrir:outils", function()
        if (view == "history" or view == "profile") and not UI.dead[view] then frame.csv:Show() else frame.csv:Hide() end
        -- la Loterie a sa propre période, les Statistiques n'en ont pas : celle de la fenêtre n'y sert pas
        for _, p in ipairs(frame.periodBox or {}) do if view == "lottery" or view == "stats" or view == "recipes" then p:Hide() else p:Show() end end
        UI.FitPeriod()
        -- thème Doré : pas de recherche sur la fiche (sa bande d'outils est la ligne du joueur) ni sur les onglets
        if frame.chrome then
            if view == "tabs" or view == "profile" or view == "recipes" then frame.search:Hide() else frame.search:Show() end
        end
        UI:CloseExport()
    end)
    UI.CheckSoon(view)          -- (avant le rafraîchissement : le relevé est fait même s'il casse)
    self:Refresh()
end

-- (2.18.1) Ce que la vue ouverte montre vraiment, regardé un instant après son ouverture (le jeu a alors
-- dessiné une image) : son cadre est-il montré, visible, à sa place dans la fenêtre et d'une vraie taille,
-- ce qu'il contient est-il visible, combien de lignes sa liste montre. Gardé dans la sauvegarde
-- (GuildBankWatchDB.diag, refait à chaque session : il part avec les logs), jamais dit dans la discussion.
-- Une vue qui n'est pas là où elle doit être est remise à sa place, montrée, mise en page et rafraîchie
-- (trois fois par vue et par session au plus), et le relevé dit si cela a suffi.
function UI.Diag()
    local d = UI.diag
    if not d then
        d = { version = GBW.VERSION, theme = T.name, t = time(), views = {} }
        UI.diag = d
        if type(GuildBankWatchDB) == "table" then GuildBankWatchDB.diag = d end
    end
    return d
end
-- ce qui ne va pas dans le cadre d'une vue (nil : rien), et ses mesures notées dans e
function UI.Look(view, e)
    local v, content = V[view], frame.content
    local root = UI.ghost[view] or (v and v.root)
    local function num(x) return type(x) == "number" and math.floor(x + 0.5) or nil end
    e.dead = UI.dead[view] and true or nil
    if content and content.IsRectValid then e.zone = content:IsRectValid() and true or false end
    if not root then return "sans cadre" end
    local why
    local function bad(s) why = why and (why .. ", " .. s) or s end
    local w, h = num(root:GetWidth()), num(root:GetHeight())
    e.w, e.h = w, h
    e.cw, e.ch = content and num(content:GetWidth()), content and num(content:GetHeight())
    e.left, e.top = num(root:GetLeft()), num(root:GetTop())
    e.shown, e.visible = root:IsShown() and true or false, root:IsVisible() and true or false
    local function pct(f)
        local a = f.GetEffectiveAlpha and f:GetEffectiveAlpha()
        return type(a) == "number" and math.floor(a * 100 + 0.5) or nil
    end
    e.alpha = pct(root)
    local lvl, base = num(root:GetFrameLevel()), num(frame:GetFrameLevel())
    e.level = lvl and base and (lvl - base) or nil
    -- (ce qui peut laisser un cadre montré sans être dessiné : la fenêtre qui le porte, sa strate, ses ancres)
    e.contentVisible = content and (content:IsVisible() and true or false)
    e.contentLevel = content and base and num(content:GetFrameLevel()) and (num(content:GetFrameLevel()) - base) or nil
    local strata, wstrata = root.GetFrameStrata and root:GetFrameStrata(), frame.GetFrameStrata and frame:GetFrameStrata()
    e.strata = type(strata) == "string" and type(wstrata) == "string" and strata ~= wstrata and (strata .. "/" .. wstrata) or nil
    e.points = root.GetNumPoints and num(root:GetNumPoints()) or nil
    if root.IsRectValid then e.rect = root:IsRectValid() and true or false end
    if not e.shown then bad("caché") elseif not e.visible then bad("invisible")
    elseif e.left == nil or e.top == nil then bad("sans place") end
    local parent = root.GetParent and root:GetParent()
    if parent and content and parent ~= content then bad("ailleurs") end
    if (w and w < 40) or (h and h < 40) then bad("sans taille") end
    if e.alpha and e.alpha < 50 then bad("transparent") end
    -- ce que le cadre contient : ses cadres enfants visibles, ses lignes
    -- (les huit premiers, chacun « largeur x hauteur » puis + visible ou - caché : un cadre visible
    -- sans taille n'a pas été mis en page)
    local kids = root.GetChildren and { root:GetChildren() } or {}
    local seen, sized, low, sizes = 0, 0, nil, {}
    for i, k in ipairs(kids) do
        if type(k) == "table" and k.IsVisible then
            local vis = k:IsVisible() and true or false
            local kw, kh = num(k:GetWidth()) or 0, num(k:GetHeight()) or 0
            if vis then
                seen = seen + 1
                if kw >= 2 and kh >= 2 then sized = sized + 1 end
                local a = pct(k)
                if a and (not low or a < low) then low = a end
            end
            if i <= 8 then sizes[#sizes + 1] = kw .. "x" .. kh .. (vis and "+" or "-") end
        end
    end
    e.kids, e.kidsVisible, e.kidsSized, e.kidsAlpha = #kids, seen, sized, low
    e.kidsSizes = #sizes > 0 and table.concat(sizes, " ") or nil
    if #kids > 0 and seen == 0 and e.visible then bad("vide")
    elseif seen > 0 and sized == 0 and e.visible then bad("pas mis en page") end
    local list = v and v.list
    if list and list.rows then
        local rows, first = 0, nil
        for _, r in ipairs(list.rows) do if r:IsShown() then rows = rows + 1; first = first or r end end
        e.rows, e.data = rows, list.data and #list.data or nil
        e.listSize = (num(list:GetWidth()) or 0) .. "x" .. (num(list:GetHeight()) or 0) .. (list:IsVisible() and "+" or "-")
        -- la première ligne montrée : sa taille, et combien de ses textes disent quelque chose
        e.row, e.rowTexts = nil, nil
        if first then
            e.row = (num(first:GetWidth()) or 0) .. "x" .. (num(first:GetHeight()) or 0) .. (first:IsVisible() and "+" or "-")
            local texts = 0
            for _, g in ipairs(first.GetRegions and { first:GetRegions() } or {}) do
                if type(g) == "table" and g.GetText and g.IsShown and g:IsShown() then
                    local t = g:GetText()
                    if type(t) == "string" and t ~= "" then texts = texts + 1 end
                end
            end
            e.rowTexts = texts
        end
        if e.data and e.data > 0 and rows == 0 and e.visible then bad("liste vide") end
    end
    return why
end
function UI.Check(view)
    local d = UI.Diag()
    d.opens = (d.opens or 0) + 1
    d.win = string.format("%d x %d", math.floor((frame:GetWidth() or 0) + 0.5), math.floor((frame:GetHeight() or 0) + 0.5))
    local scale = frame.GetEffectiveScale and frame:GetEffectiveScale()
    d.scale = type(scale) == "number" and math.floor(scale * 1000 + 0.5) / 1000 or nil
    d.watch = UI.watching and true or false       -- (le gestionnaire d'erreurs du jeu est-il suivi)
    local e = d.views[view]
    if not e then e = { n = 0 }; d.views[view] = e end
    e.n, e.t = e.n + 1, time()
    local why = UI.Look(view, e)
    e.why = why
    if not why then return end
    e.bad = (e.bad or 0) + 1
    e.first = e.first or why
    if (e.fix or 0) >= 3 then return end
    e.fix = (e.fix or 0) + 1
    local v, content = V[view], frame.content
    -- (2.18.2) une vue sans place parce que la zone qui la porte n'en a pas : la zone d'abord
    if content and content.IsRectValid and not content:IsRectValid() then
        e.seat = (e.seat or 0) + 1
        UI.Reseat()
    end
    local root = UI.ghost[view] or (v and v.root)
    if root and content then
        if root.GetParent and root:GetParent() ~= content then root:SetParent(content) end
        root:ClearAllPoints()
        root:SetAllPoints(content)
        root:SetAlpha(1)
        root:Show()
    end
    if v and v.root and not UI.dead[view] then
        UI.Try(view, function() v:Layout(); if v.list then v.list:Layout() end end)
        UI:Refresh()
    end
    -- (revue un instant après, quand le jeu a dessiné une image : « réparé » si plus rien ne va mal)
    e.after = "pas revue"
    if C_Timer and C_Timer.After then
        local id = UI.checking
        C_Timer.After(0.3, function()
            if id ~= UI.checking or not frame or not frame:IsShown() or S.view ~= view then return end
            UI.Try("releve", function() e.after = UI.Look(view, e) or "réparé" end, true)
        end)
    end
end
function UI.CheckSoon(view)
    UI.checking = (UI.checking or 0) + 1
    local id = UI.checking
    if not (C_Timer and C_Timer.After) then return end
    C_Timer.After(0.3, function()
        if id ~= UI.checking or not frame or not frame:IsShown() or S.view ~= view then return end
        UI.Try("releve", function() UI.Check(view) end, true)
    end)
end

function UI:SetPeriod(key)
    S.period = key
    GuildBankWatchDB.settings.period = key
    self:Refresh()
end

function UI:SetSearch(text)
    S.search = W.Fold((text or ""):gsub("^%s+", ""):gsub("%s+$", ""))
    self:Refresh()
end

-- cherche un membre par son nom ; un seul trouvé : sa fiche s'ouvre
function UI:Find(text, fromEnter)
    text = (text or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if not frame then return end
    if not fromEnter then frame.search:SetText(text); self:SetSearch(text) end
    if text == "" then return end
    local guild = GBW:GetGuild()
    if not guild then return end
    local q = W.Fold(text)
    local exact, prefix = nil, {}
    local function consider(key)
        local short, full = W.Fold(Who(key)), W.Fold(key)
        if short == q or full == q then exact = key
        elseif short:sub(1, #q) == q then prefix[key] = true end
    end
    for key in pairs(guild.members) do consider(key) end
    local r = A.Get(S.period)
    if r then for key in pairs(r.members) do consider(key) end end
    local only, n = nil, 0
    for k in pairs(prefix) do n = n + 1; only = k end
    local target = exact or (n == 1 and only) or nil
    if target then self:Open("profile", target)
    elseif not fromEnter then self:Open("history") end
end

-- membres de la guilde (roster, sans ceux qui sont partis) et combien ont l'addon ; recompté
-- au plus toutes les 5 secondes
local addonCount = { at = -100 }
function UI:AddonCount(guild)
    if not guild then return 0, 0 end
    local now = GetTime()
    if addonCount.guild == guild and now - addonCount.at < 5 then return addonCount.total, addonCount.with end
    local total, with = 0, 0
    for key, m in pairs(guild.members) do
        if not m.left then
            total = total + 1
            if GBW.HasAddon(guild, key) then with = with + 1 end
        end
    end
    addonCount.guild, addonCount.at, addonCount.total, addonCount.with = guild, now, total, with
    return total, with
end

function UI:Refresh()
    if not frame or not frame:IsShown() then return end
    -- (2.18.1) ce début aussi à part (UI.Try) : la guilde, le compte de ceux qui ont l'addon
    local seen, viewer = UI.Try("fenetre:acces", function() return GBW.Viewer() end)
    if seen and not viewer then frame:Hide(); return end    -- sorti des rangs de confiance
    local guild, gname
    local parts = {}
    UI.Try("fenetre:guilde", function()
        guild = GBW:GetGuild()
        UI.guild, UI.now = guild, GetServerTime()
        gname = GetGuildInfo("player")
    end)
    -- la guilde, combien de membres ont l'addon, le partage coupé ; thème Doré : le nom de la guilde à part
    UI.Try("fenetre:compte", function()
        if gname then
            local total, with = UI:AddonCount(guild)
            if total > 0 then
                parts[1] = string.format(Tr(W.One(total) and "%s membre : %s avec l'addon, %s sans" or "%s membres : %s avec l'addon, %s sans"),
                    W.Group(total), W.Group(with), W.Group(total - with))
            end
            if not GuildBankWatchDB.settings.sync then parts[#parts + 1] = W.Hex(C.orange) .. Tr("partage coupé") .. "|r" end
        end
    end)
    -- (2.18.1) l'en-tête, les onglets et la ligne d'état chacun à part (UI.Try) : la vue est rafraîchie
    -- même si l'un d'eux casse
    UI.Try("fenetre:titre", function()
        if frame.chrome then
            frame.chrome.guild:SetText(gname or Tr("Pas de guilde"))
            frame.sub:SetText(table.concat(parts, "      "))
        elseif gname then
            table.insert(parts, 1, gname)
            frame.sub:SetText(table.concat(parts, "      "))
        else
            frame.sub:SetText(Tr("Pas de guilde"))
        end
        UI.FitHead()
        for k, c in pairs(periodChips) do c:SetActive(k == S.period) end
    end)
    local got, r = UI.Try("fenetre:calcul", function() return guild and A.Get(S.period, function() UI:Refresh() end) or nil end)
    if not got then r = nil end
    UI.Try("fenetre:gualeux", function()
        local watching = 0
        if r then for _, m in ipairs(r.watch) do if m.shownLevel ~= "low" then watching = watching + 1 end end end
        navTabs.watch:SetLabel(navTabs.watch.text, watching)
        UI.FitPeriod()          -- (la pastille des gualeux élargit les onglets : le titre « PÉRIODE » y tient-il encore ?)
        if frame.chrome then
            frame.chrome.watch:SetCount(watching)
            frame.chrome.PlaceRight(watching > 0)
        end
    end)
    UI.Try("fenetre:etat", function()
    if guild then
        local parts = { Plural(GBW:Count(guild), "ligne archivée", "lignes archivées") }
        parts[2] = guild.lastScan and Tf("Dernière lecture de la banque %s", W.AgoExact(guild.lastScan, UI.now))
            or Tr("Banque jamais lue : ouvre-la une fois pour commencer")
        if r and r.unverified > 0 then
            parts[#parts + 1] = W.Hex(C.orange) .. Plural(r.unverified, "ligne non vérifiée", "lignes non vérifiées") .. "|r"
        end
        if S.view == "stats" and V.stats and not UI.dead.stats then
            local ok, fresh = UI.Try("stats:status", function() V.stats:Prepare(); return V.stats:Fresh() end)
            if ok then parts[#parts + 1] = fresh end
        end
        frame.status:SetText(table.concat(parts, "      "))
    else
        frame.status:SetText("")
    end
    end)
    -- (2.17.2) une erreur dans la vue n'arrête plus la fenêtre (UI.Try : au gestionnaire d'erreurs du jeu)
    local v = V[S.view]
    if v and not UI.dead[S.view] then
        UI.Try(S.view, function() v:Refresh(guild, r) end)
    end
    -- l'export ouvert pendant un changement de langue : refait dans la nouvelle
    if exportFrame and exportFrame:IsShown() and exportFrame.lang ~= ns.Lang() then UI:Export() end
end

-- un objet vient d'être connu du jeu : on redessine les lignes visibles (nom, couleur, icône)
local itemPending = false
function UI:ItemLoaded()
    if itemPending or not frame or not frame:IsShown() then return end
    itemPending = true
    C_Timer.After(0.5, function()
        itemPending = false
        local v = V[S.view]
        if v and v.list and not UI.dead[S.view] and frame:IsShown() then v.list:Update() end
    end)
end

-- « Nouvelle mise à jour » montré ou caché (Core.lua, GBW.UpdateChanged ; et à chaque ouverture).
-- Thème Simple : la recherche se resserre pour lui laisser la place (UI.FitHead).
function UI:ShowUpdate()
    local b = frame and frame.update
    if not b then return end
    local on = GBW.UpdateWaiting()
    if on then b:Show() else b:Hide() end
    if not frame.chrome and frame.search then frame.search:SetWidth(on and 240 or 300) end     -- (300 : sa largeur, voir Build)
    UI.FitHead()
end

function UI:UpdateBadge() return frame and frame.update end

function UI:Show()
    if not frame then SafeBuild() end
    UI.Try("fenetre:maj", function() UI:ShowUpdate() end)     -- (2.18.1) la fenêtre s'ouvre même s'il casse
    frame:Show()
end

function UI:IsShown() return frame ~= nil and frame:IsShown() end

function UI:Toggle()
    if not frame then SafeBuild() end
    if frame:IsShown() then frame:Hide() else UI.Try("fenetre:maj", function() UI:ShowUpdate() end); frame:Show() end
end

function UI:ResetPosition()
    if not frame then return end
    frame:ClearAllPoints()
    frame:SetSize(DEFAULT_W, DEFAULT_H)
    frame:SetPoint("CENTER")
end

function UI:SetFilter(text) UI:Find(text) end

-- ---------------------------------------------------------------------------
-- L'anglais de ce fichier (2.13.0). Les clés de Themes.lua (Période, Entré, Réparations, dépôt(s),
-- retrait(s), %s fois, Exporter en CSV...) n'y sont pas répétées.
-- ---------------------------------------------------------------------------
ns.AddEN({
    -- un don d'or fait pendant un jackpot, dans l'historique (2.19.2)
    ["durant une loterie"] = "during a lottery",
    -- une vue qui casse (2.17.2, UI.DeadView)
    ["Cet onglet n'a pas pu s'ouvrir à cause d'une erreur."] = "This tab couldn't open because of an error.",
    -- les actions (les mêmes clés que GBW.TYPE_LABEL de Core.lua : le même anglais)
    ["Dépôt"] = "Deposit",
    ["Retrait"] = "Withdrawal",
    ["Déplacement"] = "Move",
    ["Réparation"] = "Repair",
    ["Achat d'onglet"] = "Tab purchase",
    ["Dépôt auto"] = "Auto deposit",
    ["Dépôt d'or"] = "Gold deposit",
    ["Retrait d'or"] = "Gold withdrawal",
    ["Réparation d'or"] = "Guild repair",
    ["Achat d'onglet d'or"] = "Tab purchase",
    ["Dépôt auto d'or"] = "Gold auto deposit",

    -- les colonnes
    ["Quand"] = "When",
    ["Joueur"] = "Player",
    ["Action"] = "Action",
    ["Onglet"] = "Tab",
    ["Qté"] = "Qty",
    ["Objet"] = "Item",
    ["Rang"] = "Rank",
    ["Obj. déposés"] = "Items in",
    ["Obj. retirés"] = "Items out",
    ["Or déposé"] = "Gold in",
    ["Or retiré"] = "Gold out",
    ["Solde"] = "Balance",
    ["Risque"] = "Risk",
    ["Dernier mouvement"] = "Last activity",
    ["Valeur estimée des objets"] = "Estimated item value",
    ["Ce que valent les objets déposés ou retirés : au prix de l'hôtel des ventes si Auctionator ou TSM est installé, sinon au prix chez le marchand. Ce n'est pas de l'or sorti de la banque."] =
        "What the deposited or withdrawn items are worth: at auction house prices if Auctionator or TSM is installed, otherwise at vendor price. This is not gold taken from the bank.",
    ["L'or vraiment déposé ou retiré à la banque. Les réparations payées par la banque n'y sont pas comptées."] =
        "Gold actually deposited in or withdrawn from the bank. Repairs paid by the bank are not counted.",
    ["Valeur estimée"] = "Estimated value",
    ["Les objets sont comptés au prix de l'hôtel des ventes si Auctionator ou TSM est installé, sinon au prix chez le marchand. L'or compte pour sa valeur."] =
        "Items count at auction house prices if Auctionator or TSM is installed, otherwise at vendor price. Gold counts at face value.",
    ["L'or de la banque que ce joueur a utilisé pour réparer son équipement."] = "Guild bank gold this player used to repair their gear.",
    ["Solde en or"] = "Gold balance",
    ["L'or déposé, moins l'or retiré, les réparations et les achats d'onglet payés par la banque."] =
        "Gold deposited, minus gold withdrawn, repairs and tab purchases paid by the bank.",

    -- les états et les choix des officiers
    ["Liste blanche"] = "Whitelist",
    ["pill\1Liste blanche"] = "Whitelisted",
    ["Surveillé"] = "Watched",
    ["Validé"] = "Approved",
    ["Gualeux confirmé"] = "Confirmed leech",
    ["pill\1Gualeux"] = "Leech",
    ["Gualeux potentiel"] = "Possible leech",
    ["Potentiel"] = "Possible",
    ["Rien à signaler"] = "All clear",
    ["Valider"] = "Approve",
    ["Surveiller"] = "Watch",
    ["Valider : vu, c'est normal"] = "Approve: seen, it's fine",
    ["Sort de la liste des gualeux et n'y revient qu'en cas de récidive : seules comptent alors ses actions de plus d'une heure après la validation (le journal de la banque ne date qu'à l'heure près)."] =
        "Takes them off the leech list. They only come back if they do it again: from now on, only what happens more than an hour after the approval counts (the bank log only gives times to the hour).",
    ["Surveillance accrue"] = "Close watch",
    ["Toujours en tête de la liste des gualeux, même sans rien de suspect."] =
        "Always at the top of the leech list, even with nothing suspicious.",
    ["Pour un membre de confiance qui retire pour la guilde (consommables de raid, artisanat). Ne sort plus jamais en gualeux ; son historique reste visible."] =
        "For a trusted member who withdraws for the guild (raid consumables, crafting). Never flagged as a leech again; their history stays visible.",
    ["Pour tous les officiers."] = "Applies to all officers.",
    ["Validé %s. Clic : annuler."] = "Approved %s. Click to undo.",
    ["Surveillé %s. Clic : annuler."] = "Watched %s. Click to undo.",
    ["Liste blanche %s. Clic : annuler."] = "Whitelisted %s. Click to undo.",
    ["par %s"] = "by %s",
    ["par %s le %s"] = "by %s on %s",

    -- l'historique
    ["Or"] = "Gold",
    ["kind\1Tout"] = "All",
    ["Retraits"] = "Withdrawals",
    ["Dépôts"] = "Deposits",
    ["Objet inconnu"] = "Unknown item",
    ["Objet %s"] = "Item %s",
    ["%s de %s par %s, le %s"] = "%s of %s by %s on %s",
    ["%s par %s, le %s"] = "%s by %s on %s",
    ["Clic : fiche du joueur. Maj + clic : lien dans la discussion."] = "Click to open the profile. Shift-click to link in chat.",
    ["Clic : fiche du joueur."] = "Click to open the profile.",
    ["Vue par %s, dans les rangs de confiance : elle compte."] = "Seen by %s, in the trusted ranks: it counts.",
    ["Non vérifiée : reçue dans l'historique de %s. Elle sera vérifiée dès qu'un officier la verra, et ne compte pas dans les bilans d'ici là."] =
        "Unverified: received in %s's history. It will be verified as soon as an officer sees it, and doesn't count in the totals until then.",
    ["Non vérifiée : vue seulement par %s. Elle sera vérifiée dès qu'un officier ou un autre joueur la verra, et ne compte pas dans les bilans d'ici là."] =
        "Unverified: only seen by %s. It will be verified as soon as an officer or another player sees it, and doesn't count in the totals until then.",
    ["Vue par deux joueurs : %s et %s."] = "Seen by two players: %s and %s.",
    ["%s, vers %s"] = "%s, to %s",
    ["non vérifiée"] = "unverified",
    ["Onglet : tous"] = "Tab: all",
    ["Onglet : %s"] = "Tab: %s",
    ["Tous les onglets"] = "All tabs",
    ["Recherche..."] = "Searching...",
    ["ligne"] = "entry",
    ["lignes"] = "entries",
    ["Rien d'archivé pour l'instant. Ouvre la banque de guilde : l'addon lit les journaux de tous les onglets tout seul."] =
        "Nothing archived yet. Open the guild bank: the addon reads every tab's log on its own.",
    ["Aucune ligne ne correspond à ces filtres sur cette période."] = "No entries match these filters in this period.",
    ["Tu n'es pas dans une guilde."] = "You're not in a guild.",

    -- les membres
    ["En liste blanche, %s"] = "Whitelisted %s",
    ["Surveillé %s"] = "Watched %s",
    ["Validé %s"] = "Approved %s",
    ["Validé %s, a recommencé depuis"] = "Approved %s, has done it again since",
    ["A l'addon"] = "Has the addon",
    ["Pas d'addon vu (ou pas encore connecté avec)"] = "No addon seen (or not logged in with it yet)",
    ["Objets déposés"] = "Items deposited",
    ["Objets retirés"] = "Items withdrawn",
    ["objet"] = "item",
    ["objets"] = "items",
    ["%s, valeur %s"] = "%s, worth %s",
    ["Dernière action"] = "Last action",
    ["Réparations payées par la banque"] = "Repairs paid by the bank",
    ["Clic : ouvrir la fiche."] = "Click to open the profile.",
    ["Parti le %s"] = "Left %s",
    ["Calcul en cours..."] = "Calculating...",
    ["%s membre actif sur la période"] = "%s active member in this period",
    ["%s membres actifs sur la période"] = "%s active members in this period",
    ["Entré %s"] = "In %s",
    ["Sorti %s"] = "Out %s",
    ["valeurs estimées, clic sur une colonne pour trier"] = "estimated values, click a column to sort",
    ["Personne n'a déposé ni retiré sur cette période."] = "No one deposited or withdrew in this period.",
    ["Aucun membre ne correspond à la recherche."] = "No member matches your search.",

    -- les gualeux
    ["parti le %s"] = "left %s",
    ["Rien de suspect sur la période."] = "Nothing suspicious in this period.",
    ["Valeur retirée %s    déposée %s"] = "Value withdrawn %s    deposited %s",
    ["Ceux qui prennent beaucoup plus qu'ils ne rendent, retirent par rafales, reprennent ce que d'autres viennent de déposer, ou partent après avoir retiré. Ce sont des indices, pas des preuves : ouvre la fiche pour voir le détail avant d'agir."] =
        "Players who take far more than they give back, withdraw in bursts, take what others just deposited, or leave right after withdrawing. These are clues, not proof: open the profile to see the details before acting.",
    ["Aucun gualeux sur cette période."] = "No leeches in this period.",
    ["Personne ne correspond à la recherche."] = "No one matches your search.",

    -- les onglets
    ["Personne n'y a retiré sur la période."] = "No withdrawals here in this period.",
    ["Retirent le plus : %s"] = "Top takers: %s",
    ["Lu %s"] = "Read %s",
    ["Pas encore lu"] = "Not read yet",
    ["Réparations %s"] = "Repairs %s",
    ["Aucun onglet lu pour l'instant. Ouvre la banque de guilde une fois."] = "No tab read yet. Open the guild bank once.",

    -- la fiche
    ["Retour"] = "Back",
    ["Retire le plus"] = "Most withdrawn",
    ["Retiré %s fois sur la période (en nombre d'objets)"] = "%s withdrawn in this period (number of items)",
    ["Aucune ligne pour ce joueur sur cette période."] = "No entries for this player in this period.",
    ["N'est plus dans la guilde depuis le %s"] = "Left the guild on %s",
    ["pas vu dans le roster"] = "not seen in the roster",
    ["Valeur déposée"] = "Value deposited",
    ["Valeur retirée"] = "Value withdrawn",
    ["valeur estimée"] = "estimated value",
    ["dont réparations %s"] = "incl. %s in repairs",
    ["dépôts moins retraits"] = "deposits minus withdrawals",
    ["risque %s / 100"] = "risk %s / 100",
    ["aucune"] = "none",
    ["sur la période"] = "in this period",
    ["En liste blanche, %s : ne sort plus en gualeux, son historique reste visible."] =
        "Whitelisted %s: never flagged as a leech, their history stays visible.",
    ["Surveillé %s : toujours en tête de la liste des gualeux."] = "Watched %s: always at the top of the leech list.",
    ["Validé %s, mais a recommencé depuis :"] = "Approved %s, but has done it again since:",
    ["Validé %s : revient dans les gualeux en cas de récidive."] = "Approved %s: back on the leech list if they do it again.",
    ["Aucun dépôt ni retrait sur la période choisie."] = "No deposits or withdrawals in the chosen period.",
    ["Rien d'inhabituel : ses retraits restent dans la moyenne de la guilde ou sont compensés par ses dépôts."] =
        "Nothing unusual: their withdrawals stay within the guild average or are offset by their deposits.",
    ["%s retrait dans un stock partagé (que beaucoup retirent et que peu déposent), compté au quart."] =
        "%s withdrawal from a shared stock (many take, few refill), counted at a quarter.",
    ["%s retraits dans un stock partagé (que beaucoup retirent et que peu déposent), comptés au quart."] =
        "%s withdrawals from a shared stock (many take, few refill), counted at a quarter.",

    -- l'or
    ["L'or que les joueurs ont mis dans la banque sur la période."] = "Gold players put in the bank in this period.",
    ["L'or que les joueurs ont sorti de la banque sur la période. Les réparations sont comptées à part."] =
        "Gold players took out of the bank in this period. Repairs are counted separately.",
    ["L'or de la banque que les joueurs ont utilisé pour réparer leur équipement."] = "Guild bank gold players used to repair their gear.",
    ["Solde de la période"] = "Period balance",
    ["L'or déposé, moins l'or retiré, les réparations et les achats d'onglet payés par la banque. En vert, la banque a gagné de l'or. En rouge, elle en a perdu."] =
        "Gold deposited, minus gold withdrawn, repairs and tab purchases paid by the bank. Green: the bank gained gold. Red: it lost some.",
    ["Dans la banque"] = "In the bank",
    ["L'or que la banque contenait la dernière fois que tu l'as ouverte."] = "Gold in the bank the last time you opened it.",
    ["Plus gros retrait"] = "Largest withdrawal",
    ["Voir chaque mouvement d'or"] = "See every gold entry",
    ["vu %s"] = "seen %s",
    ["joueur"] = "player",
    ["joueurs"] = "players",
    ["aucun dépôt"] = "no deposits",
    ["aucun retrait"] = "no withdrawals",
    ["dont onglets %s"] = "incl. %s in tabs",
    ["entrées moins sorties"] = "in minus out",
    ["Aucun mouvement d'or sur cette période."] = "No gold activity in this period.",
    ["%s joueur a des mouvements d'or sur la période"] = "%s player with gold activity in this period",
    ["%s joueurs ont des mouvements d'or sur la période"] = "%s players with gold activity in this period",
    ["clic sur une colonne pour trier"] = "click a column to sort",
    ["Aucun joueur ne correspond à la recherche."] = "No players match your search.",

    -- l'export
    ["Fermer"] = "Close",
    ["date,joueur,action,objet,id_objet,quantite,or_po,onglet"] = "date,player,action,item,item_id,quantity,gold,tab",
    ["Export CSV : %s"] = "CSV export: %s",
    ["Seules les %s plus récentes sont exportées : réduis la période pour le reste."] =
        "Only the %s most recent entries are exported: shorten the period for the rest.",
    ["Le texte est sélectionné : Ctrl+C pour copier, puis colle dans Excel ou Google Sheets."] =
        "The text is selected: Ctrl+C to copy, then paste into Excel or Google Sheets.",

    -- la fenêtre
    ["D'où viennent ces lignes"] = "Where these entries come from",
    ["L'addon lit le journal de chaque onglet quand tu ouvres la banque, puis toutes les 20 secondes tant qu'elle reste ouverte. Les autres joueurs qui ont l'addon lisent aussi la banque quand ils l'ouvrent et envoient ce qu'ils lisent aux officiers connectés ; eux ne voient ni la fenêtre ni aucun message."] =
        "The addon reads each tab's log when you open the bank, then every 20 seconds while it stays open. Other players with the addon also read the bank when they open it and send what they read to the officers online; they never see the window or any message.",
    ["Une ligne vue par un seul joueur hors des officiers reste non vérifiée, et ne compte pas dans les bilans, jusqu'à ce qu'un officier ou un autre joueur la voie. Une ligne qu'un officier ne trouve pas dans le journal est démentie."] =
        "An entry seen by a single player outside the officers stays unverified, and doesn't count in the totals, until an officer or another player sees it. An entry an officer can't find in the log is disproved.",
    ["Blizzard ne garde que les 25 dernières actions par onglet, et donne l'heure à l'heure près. Plus il y a de joueurs avec l'addon, plus rien ne passe entre deux lectures."] =
        "Blizzard only keeps the last 25 actions per tab, and gives the time to the nearest hour. The more players run the addon, the less slips through between reads.",
    ["Historique"] = "History",
    ["Membres"] = "Members",
    ["Gualeux"] = "Leeches",
    ["Coûts"] = "Costs",
    ["Onglets"] = "Tabs",
    ["Loterie"] = "Lottery",
    ["Statistiques"] = "Statistics",
    ["Banque de guilde"] = "Guild bank",
    ["%s membre : %s avec l'addon, %s sans"] = "%s member: %s with the addon, %s without",
    ["%s membres : %s avec l'addon, %s sans"] = "%s members: %s with the addon, %s without",
    ["partage coupé"] = "sharing off",
    ["Pas de guilde"] = "No guild",
    ["ligne archivée"] = "archived entry",
    ["lignes archivées"] = "archived entries",
    ["Dernière lecture de la banque %s"] = "Bank last read %s",
    ["Banque jamais lue : ouvre-la une fois pour commencer"] = "Bank never read: open it once to get started",
    ["ligne non vérifiée"] = "unverified entry",
    ["lignes non vérifiées"] = "unverified entries",
})
