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

local function TabName(guild, tab)
    if not tab then return "?" end
    return guild.tabNames[tab] or ("Onglet " .. tab)
end

local ACTION = {
    deposit        = { "Dépôt", C.green },
    withdraw       = { "Retrait", C.red },
    move           = { "Déplacement", C.muted },
    repair         = { "Réparation", C.repair },
    withdrawForTab = { "Achat d'onglet", C.tabBuy },
    buyTab         = { "Achat d'onglet", C.tabBuy },
    depositSummary = { "Dépôt auto", C.green },
}

local DEFAULT_W, DEFAULT_H = 900, 560
-- les huit colonnes de Membres tiennent ; Statistiques (2.10.0) : la phrase d'une classe choisie avec
-- une case du haut et « Tous les membres » tiennent à côté de la recherche, dans le thème Doré
local MIN_W = 900
local MIN_H = 460      -- thème Doré : 560, les trois rangées de cartes des Onglets tiennent (posé par Build)

local function Plural(n, one, many)
    return W.Group(n) .. " " .. ((n > 1) and many or one)
end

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
local function Header(parent, spec, onSort)
    local h = CreateFrame("Frame", nil, parent)
    local hh = T.dore and 26 or 24
    h:SetHeight(hh)
    if T.dore then
        T.HeadBand(h)
    else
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
        b.label:SetText(T.dore and c.label or W.Upper(c.label))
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
        p.bg = W.Rect(p, C.btn)
        p.bg:SetAllPoints()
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
            self.text:SetText(label)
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
-- { clé, bouton, bouton allumé, titre de l'infobulle, ce qu'il fait }
local CHOICES = {
    { "ok", "Valider", "Validé", "Valider : vu, c'est normal",
        "Sort de la liste des gualeux et n'y revient qu'en cas de récidive : seules comptent alors ses actions d'après la validation." },
    { "watch", "Surveiller", "Surveillé", "Surveillance accrue",
        "Toujours en tête de la liste des gualeux, même sans rien de suspect." },
    { "white", "Liste blanche", "Liste blanche", "Liste blanche",
        "Pour un membre de confiance qui retire pour la guilde (consommables de raid, artisanat). Ne sort plus jamais en gualeux ; son historique reste visible." },
}

-- qui a fait le choix et quand : « par Aldric le 18/11 »
local function Said(v)
    local by = "par " .. GBW.Short(v.by or "?")
    if (v.t or 0) <= 0 then return by end
    return by .. " le " .. date("%d/%m", v.t)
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
            tt:SetText(c[4], 1, 1, 1)
            tt:AddLine(c[5], 0.80, 0.82, 0.86, true)
            tt:AddLine("Pour tous les officiers.", 0.55, 0.58, 0.64)
            local v = set.v
            if v and v.s == c[1] then
                tt:AddLine(" ")
                tt:AddLine(c[3] .. " " .. Said(v) .. ". Clic : annuler.", C.accent[1], C.accent[2], C.accent[3], true)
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
        b:SetLabel(on and c[3] or c[2])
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
            local lw = lowWho[w]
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
    local key = base .. "|" .. GBW.dataVersion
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
    if info.kind == "item" then
        local _, _, ls = GBW.DecodeEx(E.ex[i])
        if E.id[i] then GameTooltip:SetHyperlink(ItemString(E.id[i], ls)) else GameTooltip:SetText(E.name[i] or "Objet inconnu") end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine((ACTION[info.type] or { info.type })[1] .. " de " .. (E.n[i] or 0) .. " par " .. GBW.Short(key)
            .. ", le " .. W.When(E.t[i]), 0.8, 0.82, 0.86, true)
        GameTooltip:AddLine("Clic : fiche du joueur. Maj + clic : lien dans la discussion.", 0.55, 0.58, 0.64, true)
    else
        GameTooltip:SetText((ACTION[info.type] or { info.type })[1] .. " d'or", 1, 1, 1)
        GameTooltip:AddLine(W.Money(E.n[i]) .. " par " .. GBW.Short(key) .. ", le " .. W.When(E.t[i]), 0.8, 0.82, 0.86, true)
        GameTooltip:AddLine("Clic : fiche du joueur.", 0.55, 0.58, 0.64, true)
    end
    if E.v[i] == 1 and GBW.TrustCounts(guild, i) then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Vue par " .. GBW.Short(E.rd[i]) .. ", dans les rangs de confiance : elle compte.",
            0.8, 0.82, 0.86, true)
    elseif E.v[i] == 1 then
        local rd = E.rd[i] or "?"
        local text
        if rd:sub(1, 1) == "*" then
            text = "Non vérifiée : reçue dans l'historique de " .. GBW.Short(rd:sub(2))
                .. ". Elle sera vérifiée dès qu'un officier la verra, et ne compte pas dans les bilans d'ici là."
        else
            text = "Non vérifiée : vue seulement par " .. GBW.Short(rd)
                .. ". Elle sera vérifiée dès qu'un officier ou un autre joueur la verra, et ne compte pas dans les bilans d'ici là."
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(text, C.orange[1], C.orange[2], C.orange[3], true)
    elseif E.cf[i] then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Vue par deux joueurs : " .. GBW.Short(E.rd[i] or "?") .. " et " .. GBW.Short(E.cf[i]) .. ".",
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
    row.who:SetText(GBW.Short(key))
    W.Color(row.who, ClassColor(m and m.c))
    local a = ACTION[info.type] or { info.type, C.text }
    row.act:SetText(a[1])
    W.Color(row.act, a[2])
    if info.kind == "money" then
        row.icon:SetTexture(GOLD_ICON)
        row.item:SetText(W.Money(E.n[i]))
        W.Color(row.item, C.text)
        row.qty:SetText("")
        row.tab:SetText("Or")
    else
        local id = E.id[i]
        row.icon:SetTexture(ItemIcon(id))
        -- (sans numéro : une action lue sans son objet par un client qui ne le connaissait pas)
        local name = NameAt(E, i) or (id and ("Objet " .. id)) or "Objet inconnu"
        row.qty:SetText("x" .. (E.n[i] or 0))
        if info.type == "move" then
            local t1, t2 = GBW.DecodeEx(E.ex[i])
            row.tab:SetText(TabName(guild, t1))
            name = name .. W.Hex(C.muted) .. ", vers " .. TabName(guild, t2) .. "|r"
        else
            row.tab:SetText(TabName(guild, E.tab[i]))
        end
        row.item:SetText(name)
        row.item:SetTextColor(ItemColor(id))
    end
    -- une ligne qu'un seul témoin a vue : dite à la place de l'onglet (l'onglet reste dans l'infobulle) ;
    -- pas si ce témoin est dans les rangs de confiance
    if E.v[i] == 1 and not GBW.TrustCounts(guild, i) then
        row.tab:SetText("non vérifiée")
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
    local kinds = { { "all", "Tout" }, { "withdraw", "Retraits" }, { "deposit", "Dépôts" }, { "money", "Or" } }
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
            local c = W.Chip(bar, k[2], function() pick(key) end)
            if prev then c:SetPoint("LEFT", prev, "RIGHT", 4, 0) else c:SetPoint("LEFT", 0, 0) end
            self.kinds[key] = c
            prev = c
        end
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
    end
end

function H:TabMenu(anchor)
    local guild = UI.guild
    if not guild then return end
    local items = { { text = "Tous les onglets", value = "all", active = S.tab == "all" } }
    local idx = {}
    for n in pairs(guild.tabNames) do idx[#idx + 1] = n end
    table.sort(idx)
    for _, n in ipairs(idx) do items[#items + 1] = { text = guild.tabNames[n], value = n, active = S.tab == n } end
    items[#items + 1] = { text = "Or", value = "money", active = S.tab == "money" }
    W.Menu(anchor, items, function(v) S.tab = v; UI:Refresh() end)
end

function H:Layout() LayoutHistory(self) end

function H:Busy()
    self.count:SetText("Recherche...")
end

function H:AfterFill(out)
    self.count:SetText(Plural(#out, "ligne", "lignes"))
    if #out > 0 then
        self.empty:Hide()
    else
        self.empty:SetText((GBW:Count(UI.guild) == 0)
            and "Rien d'archivé pour l'instant. Ouvre la banque de guilde : l'addon lit les journaux de tous les onglets tout seul."
            or "Aucune ligne ne correspond à ces filtres sur cette période.")
        self.empty:Show()
    end
end

function H:Refresh(guild)
    for k, c in pairs(self.kinds) do c:SetActive(S.kind == k) end
    if not guild then
        self.list:SetData({})
        self.count:SetText("")
        self.empty:SetText("Tu n'es pas dans une guilde.")
        self.empty:Show()
        return
    end
    local label = (S.tab == "all" and "tous") or (S.tab == "money" and "Or") or TabName(guild, S.tab)
    self.tabBtn:SetLabel("Onglet : " .. label)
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
    name    = function(a, b) return a.name:lower() < b.name:lower() end,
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
        tt:SetText(m.name, c[1], c[2], c[3])
        if m.rank then tt:AddLine(m.rank, 0.6, 0.62, 0.68) end
        local v = m.verdict
        if v then
            local word = (v.s == "white" and "En liste blanche, ") or (v.s == "watch" and "Surveillé ") or "Validé "
            tt:AddLine(word .. Said(v) .. (m.relapse and ", a recommencé depuis" or ""), C.accent[1], C.accent[2], C.accent[3])
        end
        if GBW.HasAddon(UI.guild, m.key) then tt:AddLine("A l'addon", 0.35, 0.8, 0.45)
        else tt:AddLine("Pas d'addon vu (ou pas encore connecté avec)", 0.55, 0.58, 0.64) end
        tt:AddLine(" ")
        tt:AddDoubleLine("Objets déposés", Plural(m.inItems, "objet", "objets") .. ", valeur " .. W.Money(m.inObj, true), 0.8, 0.82, 0.86, 1, 1, 1)
        tt:AddDoubleLine("Objets retirés", Plural(m.outItems, "objet", "objets") .. ", valeur " .. W.Money(m.outObj, true), 0.8, 0.82, 0.86, 1, 1, 1)
        tt:AddDoubleLine("Or déposé", W.Money(m.inGold), 0.8, 0.82, 0.86, 1, 1, 1)
        tt:AddDoubleLine("Or retiré", W.Money(m.outGold), 0.8, 0.82, 0.86, 1, 1, 1)
        if m.last > 0 then tt:AddDoubleLine("Dernière action", W.Ago(m.last, UI.now), 0.8, 0.82, 0.86, 1, 1, 1) end
        if m.repair > 0 then tt:AddDoubleLine("Réparations payées par la banque", W.Money(m.repair, true), 0.8, 0.82, 0.86, 1, 1, 1) end
        if #m.shownReasons > 0 and not m.ignored and not m.validated then
            tt:AddLine(" ")
            for _, r in ipairs(m.shownReasons) do tt:AddLine(r, C.orange[1], C.orange[2], C.orange[3], true) end
        end
        tt:AddLine(" ")
        tt:AddLine("Clic : ouvrir la fiche.", 0.55, 0.58, 0.64)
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
    row.name:SetText(Marked(m.name, m.key))
    W.Color(row.name, ClassColor(m.class))
    if m.left then
        row.rank:SetText("Parti le " .. date("%d/%m", m.left))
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
        self.summary:SetText(guild and "Calcul en cours..." or "")
        self.empty:SetText(guild and "" or "Tu n'es pas dans une guilde.")
        return
    end
    local key = tostring(r) .. "|" .. S.search .. "|" .. S.sort .. "|" .. tostring(S.desc)
    if self.key ~= key then
        local q, list = S.search, {}
        for _, m in ipairs(r.list) do
            local info = guild.members[m.key]
            m.rankIndex = info and info.r
            if q == "" or W.Fold(m.name):find(q, 1, true) or W.Fold(m.key):find(q, 1, true) then list[#list + 1] = m end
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
    self.summary:SetText(Plural(#r.list, "membre actif", "membres actifs") .. " sur la période"
        .. "      Entré " .. W.Money(r.totalIn, true) .. "      Sorti " .. W.Money(r.totalOut, true)
        .. (T.dore and "" or ("      " .. W.Hex(C.faint) .. "valeurs estimées, clic sur une colonne pour trier|r")))
    if self.count == 0 then
        self.empty:SetText(#r.list == 0 and "Personne n'a déposé ni retiré sur cette période." or "Aucun membre ne correspond à la recherche.")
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
    row.sep = W.Line(row, T.dore and T.ROW_SEP or nil)
    row.sep:SetPoint("BOTTOMLEFT", 0, 0)
    row.sep:SetPoint("BOTTOMRIGHT", 0, 0)
    row.zebra:Hide()
    row.zebra.Show = row.zebra.Hide
    row:SetScript("OnEnter", function(self) self.hl:Show() end)
    row:SetScript("OnLeave", function(self) self.hl:Hide() end)
    row:SetScript("OnClick", function(self) if self.datum then UI:Open("profile", self.datum.key) end end)
end

local function WatchFill(row, m)
    row.name:SetText(Marked(m.name, m.key))
    W.Color(row.name, ClassColor(m.class))
    local meta = m.rank or ""
    if m.left then meta = W.Hex(C.red) .. "parti le " .. date("%d/%m", m.left) .. "|r" end
    -- surveillé, ou validé qui a recommencé : dit à côté du nom
    if m.watched then meta = meta .. "      " .. W.Hex(C.accent) .. "Surveillé " .. Said(m.verdict) .. "|r"
    elseif m.relapse then meta = meta .. "      " .. W.Hex(C.orange) .. "Validé " .. Said(m.verdict) .. ", a recommencé depuis|r" end
    row.meta:SetText(meta)
    row.why:SetText(#m.shownReasons > 0 and (table.concat(m.shownReasons, ".  ") .. ".") or "Rien de suspect sur la période.")
    row.pill:Set(m.shownLevel, nil, true)
    row.score:SetText(m.shownScore .. " / 100")
    MarkChoice(row.choices, m.verdict)
    row.bal:SetText("Valeur retirée " .. W.Money(m.outV, true) .. "    déposée " .. W.Money(m.inV, true))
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
    self.intro:SetText("Ceux qui prennent beaucoup plus qu'ils ne rendent, retirent par rafales, reprennent ce que "
        .. "d'autres viennent de déposer, ou partent après avoir retiré. Ce sont des indices, pas des preuves : "
        .. "ouvre la fiche pour voir le détail avant d'agir.")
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
        self.empty:SetText(guild and "Calcul en cours..." or "Tu n'es pas dans une guilde.")
        self.empty:Show()
        return
    end
    local q, list = S.search, {}
    for _, m in ipairs(r.watch) do
        if q == "" or W.Fold(m.name):find(q, 1, true) then list[#list + 1] = m end
    end
    local key = tostring(r) .. "|" .. q
    if self.key ~= key then self.list:SetData(list, self.key ~= nil); self.key = key else self.list:Update() end
    if #list == 0 then
        self.empty:SetText((#r.watch == 0) and "Aucun gualeux sur cette période." or "Personne ne correspond à la recherche.")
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
    c.bg = W.Rect(c, C.panel)
    c.bg:SetAllPoints()
    c.edge = W.Border(c, C.line)
    c.hl = W.Rect(c, C.hover, "ARTWORK")
    c.hl:SetAllPoints()
    c.hl:Hide()
    c.title = W.Text(c, F.head, C.text)
    c.title:SetPoint("TOPLEFT", 14, -12)
    c.title:SetPoint("TOPRIGHT", -14, -12)
    c.counts = W.Text(c, F.small, C.muted)
    c.counts:SetPoint("TOPLEFT", c.title, "BOTTOMLEFT", 0, -6)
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
    if not top or #top == 0 then return "Personne n'y a retiré sur la période." end
    local names = {}
    for i, t in ipairs(top) do names[i] = GBW.Short(t.key) end
    return "Retirent le plus : " .. table.concat(names, ", ")
end

-- repairN : le nombre de réparations, pour la carte de l'or
local function FillCard(c, title, s, readAt, money, repairN)
    if T.dore then
        return T.FillTabCard(c, title, s, readAt and ("Lu " .. W.AgoExact(readAt)) or "Pas encore lu",
            Takers(s and s.top), money and repairN)
    end
    c.title:SetText(title)
    local inN, outN = s and s.inN or 0, s and s.outN or 0
    c.counts:SetText(Plural(inN, "dépôt", "dépôts") .. "      " .. Plural(outN, "retrait", "retraits"))
    local inV, outV = s and s.inV or 0, s and s.outV or 0
    local total = inV + outV
    local bw = c.barW or 200
    if total > 0 then
        local wi = math.floor(bw * inV / total + 0.5)
        if wi > 0 then c.barIn:SetWidth(wi); c.barIn:Show() else c.barIn:Hide() end
        if bw - wi > 0 then c.barOut:SetWidth(bw - wi); c.barOut:Show() else c.barOut:Hide() end
    else
        c.barIn:Hide(); c.barOut:Hide()
    end
    local v = "Entré " .. W.Money(inV, true) .. "      Sorti " .. W.Money(outV, true)
    if money and s and s.repair > 0 then v = v .. "      Réparations " .. W.Money(s.repair, true) end
    c.values:SetText(v)
    c.top:SetText(Takers(s and s.top))
    local read = readAt and ("Lu " .. W.AgoExact(readAt)) or "Pas encore lu"
    c.read:SetText(read)
end

function Tv:Refresh(guild, r)
    if not guild or not r then
        for _, c in ipairs(self.cards) do c:Hide() end
        self.empty:SetText(guild and "Calcul en cours..." or "Tu n'es pas dans une guilde.")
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
        self.empty:SetText("Aucun onglet lu pour l'instant. Ouvre la banque de guilde une fois.")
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
            FillCard(c, "Or", r.tabs.money, guild.readAt.money, true, r.gold and r.gold.repairN)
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
    c.bg = W.Rect(c, C.panel)
    c.bg:SetAllPoints()
    c.label = W.Text(c, F.tiny, C.faint)
    c.label:SetPoint("TOPLEFT", 12, -10)
    c.value = W.Text(c, F.num, C.text)
    c.value:SetPoint("TOPLEFT", c.label, "BOTTOMLEFT", 0, -4)
    c.value:SetPoint("RIGHT", c, "RIGHT", -10, 0)
    c.sub = W.Text(c, F.tiny, C.muted, "RIGHT")
    c.sub:SetPoint("TOPRIGHT", -10, -10)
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
        self.why.mark = W.Rect(self.why, C.orange, "ARTWORK")
        self.why.mark:SetPoint("TOPLEFT")
        self.why.mark:SetPoint("BOTTOMLEFT")
        self.why.mark:SetWidth(2)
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
    self.itemsLabel:SetText(T.dore and "Retire le plus" or W.Upper("Retire le plus"))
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
            GameTooltip:AddLine("Retiré " .. self.n .. " fois sur la période (en nombre d'objets)", 0.8, 0.82, 0.86, true)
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
        self.empty:SetText("Aucune ligne pour ce joueur sur cette période.")
        self.empty:Show()
    else
        self.empty:Hide()
    end
end

local function SetStat(c, label, value, sub)
    c.label:SetText(T.dore and label or W.Upper(label))
    c.value:SetText(value)
    c.sub:SetText(sub or "")
end

function P:Refresh(guild, r)
    local key = S.profile
    if not guild or not key then return end
    local info = guild.members[key]
    local m = r and r.members[key]
    local col = ClassColor(info and info.c)
    self.name:SetText(Marked(GBW.Short(key), key))
    W.Color(self.name, col)
    local meta = info and info.rn or ""
    if info and info.left then meta = W.Hex(C.red) .. "N'est plus dans la guilde depuis le " .. date("%d/%m", info.left) .. "|r"
    elseif not info then meta = W.Hex(C.faint) .. "pas vu dans le roster|r" end
    self.meta:SetText(meta)
    local v = GBW.Verdict(guild, key)
    MarkChoice(self.choices, v)
    local state
    if m then state = StateOf(m) else state = v and v.s end
    self.pill:Set(m and m.shownLevel or "low", state, true)

    if m then
        SetStat(self.stats[1], "Valeur déposée", W.Money(m.inV, true), Plural(m.inN, "dépôt", "dépôts"))
        SetStat(self.stats[2], "Valeur retirée", W.Money(m.outV, true), Plural(m.outN, "retrait", "retraits"))
        SetStat(self.stats[3], "Solde", Signed(m.balance), "valeur estimée")
        -- le même solde que dans l'onglet Or : dépôts, moins retraits, réparations et achats d'onglet
        SetStat(self.stats[4], "Or", V.gold.Signed(m.goldNet),
            m.repair > 0 and ("dont réparations " .. W.Money(m.repair, true)) or "dépôts moins retraits")
        SetStat(self.stats[5], "Dernière action", W.Ago(m.last, UI.now), m.shownScore > 0 and ("risque " .. m.shownScore .. " / 100") or "")
    else
        SetStat(self.stats[1], "Valeur déposée", W.Money(0, true), "")
        SetStat(self.stats[2], "Valeur retirée", W.Money(0, true), "")
        SetStat(self.stats[3], "Solde", Signed(0), "")
        SetStat(self.stats[4], "Or", Signed(0), "")
        SetStat(self.stats[5], "Dernière action", r and "aucune" or "...", "sur la période")
    end

    -- le choix des officiers d'abord, puis les raisons qui comptent encore
    local lines = {}
    local white = v and v.s == "white"
    local quiet = m and m.validated
    if v and v.s == "white" then
        lines[1] = "En liste blanche, " .. Said(v) .. " : ne sort plus en gualeux, son historique reste visible."
    elseif v and v.s == "watch" then
        lines[1] = "Surveillé " .. Said(v) .. " : toujours en tête de la liste des gualeux."
    elseif v and v.s == "ok" then
        lines[1] = (m and m.relapse) and ("Validé " .. Said(v) .. ", mais a recommencé depuis :")
            or ("Validé " .. Said(v) .. " : revient dans les gualeux en cas de récidive.")
    end
    if not r then
        lines[#lines + 1] = "Calcul en cours..."
    elseif not m then
        lines[#lines + 1] = "Aucun dépôt ni retrait sur la période choisie."
    elseif not white and not quiet then
        if #m.shownReasons == 0 then
            lines[#lines + 1] = (v and v.s == "watch") and "Rien de suspect sur la période."
                or "Rien d'inhabituel : ses retraits restent dans la moyenne de la guilde ou sont compensés par ses dépôts."
        else
            for _, reason in ipairs(m.shownReasons) do lines[#lines + 1] = reason end
        end
    end
    if m and m.sharedN > 0 and not white and not quiet then
        lines[#lines + 1] = W.Hex(C.faint) .. Plural(m.sharedN, "retrait", "retraits")
            .. " dans un stock partagé (que beaucoup retirent et que peu déposent), compté" .. (m.sharedN > 1 and "s" or "") .. " au quart.|r"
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
    name     = function(a, b) return a.name:lower() < b.name:lower() end,
    rank     = function(a, b) return (a.rankIndex or 99) < (b.rankIndex or 99) end,
    inGold   = function(a, b) return a.inGold < b.inGold end,
    outGold  = function(a, b) return a.outGold < b.outGold end,
    repair   = function(a, b) return a.repair < b.repair end,
    goldNet  = function(a, b) return a.goldNet < b.goldNet end,
    goldLast = function(a, b) return a.goldLast < b.goldLast end,
}

-- les cartes du haut : leur titre, et ce que dit leur infobulle sous le montant exact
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
        c.bg = W.Rect(c, C.panel)
        c.bg:SetAllPoints()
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
        tt:SetText(card.title, 1, 1, 1)
        if card.exact then tt:AddLine(card.exact, 1, 1, 1) end
        tt:AddLine(card.help, 0.80, 0.82, 0.86, true)
    end, "ANCHOR_BOTTOM")
end

-- la carte i : son montant, sa petite ligne, et le montant exact pour l'infobulle
function G.Set(card, i, value, sub, exact)
    local def = G.CARDS[i]
    card.label:SetText(T.dore and def[1] or W.Upper(def[1]))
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
        tt:SetText(m.name, c[1], c[2], c[3])
        if m.rank then tt:AddLine(m.rank, 0.6, 0.62, 0.68) end
        tt:AddLine(" ")
        -- ici les montants au cuivre près
        if m.inGold > 0 then
            tt:AddDoubleLine("Or déposé", W.Money(m.inGold) .. "  (" .. Plural(m.goldInN, "dépôt", "dépôts") .. ")", 0.8, 0.82, 0.86, 1, 1, 1)
        end
        if m.outGold > 0 then
            tt:AddDoubleLine("Or retiré", W.Money(m.outGold) .. "  (" .. Plural(m.goldOutN, "retrait", "retraits") .. ")", 0.8, 0.82, 0.86, 1, 1, 1)
            if m.goldOutN > 1 then
                tt:AddDoubleLine("Plus gros retrait", W.Money(m.goldMax) .. "  (" .. W.Ago(m.goldMaxT, UI.now) .. ")", 0.8, 0.82, 0.86, 1, 1, 1)
            end
        end
        if m.repair > 0 then
            tt:AddDoubleLine("Réparations", W.Money(m.repair) .. "  (" .. W.Group(m.repairN) .. " fois)", 0.8, 0.82, 0.86, 1, 1, 1)
        end
        if m.tabBuy > 0 then tt:AddDoubleLine("Achat d'onglet", W.Money(m.tabBuy), 0.8, 0.82, 0.86, 1, 1, 1) end
        tt:AddDoubleLine("Solde", G.Signed(m.goldNet, true), 0.8, 0.82, 0.86, 1, 1, 1)
        tt:AddLine(" ")
        tt:AddLine("Clic : ouvrir la fiche.", 0.55, 0.58, 0.64)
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
    row.name:SetText(Marked(m.name, m.key))
    W.Color(row.name, ClassColor(m.class))
    if m.left then
        row.rank:SetText("Parti le " .. date("%d/%m", m.left))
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
    if bank then G.Set(self.cards[5], 5, G.Coin(bank.v), "vu " .. W.AgoExact(bank.t, UI.now), W.Money(bank.v)) end
    if not r then
        for i = 1, 4 do G.Set(self.cards[i], i) end
        self.list:SetData({})
        self.key = nil
        self.summary:SetText(guild and "Calcul en cours..." or "")
        self.empty:SetText(guild and "" or "Tu n'es pas dans une guilde.")
        self.empty:Show()
        return
    end

    local key = tostring(r) .. "|" .. S.search .. "|" .. S.goldSort .. "|" .. tostring(S.goldDesc)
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
                if q == "" or W.Fold(m.name):find(q, 1, true) or W.Fold(m.key):find(q, 1, true) then list[#list + 1] = m end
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
        and (Plural(g.inN, "dépôt", "dépôts") .. ", " .. Plural(self.dep_n, "joueur", "joueurs")) or "aucun dépôt", W.Money(g.inV))
    G.Set(self.cards[2], 2, G.Coin(g.outV), g.outN > 0
        and (Plural(g.outN, "retrait", "retraits") .. ", " .. Plural(self.ret_n, "joueur", "joueurs")) or "aucun retrait", W.Money(g.outV))
    G.Set(self.cards[3], 3, G.Coin(g.repair), g.repairN > 0
        and (W.Group(g.repairN) .. " fois, " .. Plural(self.rep_n, "joueur", "joueurs")) or "aucune", W.Money(g.repair))
    local net = g.inV - g.outV - g.repair - g.tabBuy
    G.Set(self.cards[4], 4, G.Signed(net), g.tabBuy > 0 and ("dont onglets " .. G.Coin(g.tabBuy)) or "entrées moins sorties",
        G.Signed(net, true))

    if self.all_n == 0 then
        self.summary:SetText("")
        self.empty:SetText("Aucun mouvement d'or sur cette période.")
        self.empty:Show()
    else
        self.summary:SetText(Plural(self.all_n, "joueur a", "joueurs ont") .. " des mouvements d'or sur la période"
            .. (T.dore and "" or ("      " .. W.Hex(C.faint) .. "clic sur une colonne pour trier|r")))
        if self.count == 0 then
            self.empty:SetText("Aucun joueur ne correspond à la recherche.")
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
        box.bg = W.Rect(box, d and T.CSV_BG or C.input)
        box.bg:SetAllPoints()
        W.Border(box, d and C.edge or C.line)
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
    local lines = { "date,joueur,action,objet,id_objet,quantite,or_po,onglet" }
    local E = guild.E
    for j = n, 1, -1 do                -- du plus ancien au plus récent
        local i = data[j]
        local info = GBW.KT[E.kt[i]]
        local when = date("%Y-%m-%d %H:%M", E.t[i])
        local cols
        if info.kind == "money" then
            cols = { when, GBW.Short(GBW.Key(E.who[i])), info.type, "", "", "", string.format("%.4f", (E.n[i] or 0) / 10000), "Or" }
        else
            cols = { when, GBW.Short(GBW.Key(E.who[i])), info.type, NameAt(E, i) or "", E.id[i] or "", E.n[i] or 0, "", TabName(guild, E.tab[i]) }
        end
        for x = 1, #cols do cols[x] = Csv(cols[x]) end
        lines[#lines + 1] = table.concat(cols, ",")
    end
    exportFrame.title:SetText("Export CSV : " .. Plural(n, "ligne", "lignes"))
    exportFrame.hint:SetText(((#data > EXPORT_MAX) and ("Seules les " .. W.Group(EXPORT_MAX) .. " plus récentes sont exportées : réduis la période pour le reste. ") or "")
        .. "Le texte est sélectionné : Ctrl+C pour copier, puis colle dans Excel ou Google Sheets.")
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

local STATUS_TIP = { "D'où viennent ces lignes",
    "L'addon lit le journal de chaque onglet quand tu ouvres la banque, puis toutes les 20 secondes tant qu'elle reste ouverte. "
    .. "Les autres joueurs qui ont l'addon lisent aussi la banque quand ils l'ouvrent et envoient ce qu'ils lisent "
    .. "aux officiers connectés ; eux ne voient ni la fenêtre ni aucun message.",
    "Une ligne vue par un seul joueur hors des officiers reste non vérifiée, et ne compte pas dans les bilans, "
    .. "jusqu'à ce qu'un officier ou un autre joueur la voie. Une ligne qu'un officier ne trouve pas dans le journal est démentie.",
    "Blizzard ne garde que les 25 dernières actions par onglet, et donne l'heure à l'heure près. "
    .. "Plus il y a de joueurs avec l'addon, plus rien ne passe entre deux lectures." }

-- les vues, dans l'ordre des onglets
-- l'onglet des gualeux s'écrit en rouge (Widgets.NavTab, Themes.Tab : red)
local NAV_VIEWS = { { "history", "Historique" }, { "members", "Membres" }, { "watch", "Gualeux", red = true }, { "gold", "Or" },
    { "costs", "Coûts" }, { "tabs", "Onglets" }, { "lottery", "Loterie" }, { "stats", "Statistiques" } }
-- ce dont les vues Loterie, Statistiques et Coûts se servent (Lottery.lua, Stats.lua, Costs.lua : ce
-- fichier approche des 200 variables locales de Lua)
UI.PAD, UI.Header, UI.PlaceCells, UI.ColumnPos, UI.ClassColor = PAD, Header, PlaceCells, ColumnPos, ClassColor

local function Build()
    local s = GuildBankWatchDB.settings
    -- (le thème est choisi quand la sauvegarde est lue, après le chargement de ce fichier)
    PAD = T.dore and T.PAD or 14
    UI.PAD = PAD
    MIN_H = T.dore and 560 or 460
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
        local periods = {}
        for _, p in ipairs(A.PERIODS) do periods[#periods + 1] = { p.key, p.label } end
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
        navTabs, periodChips = ch.tabs, ch.periods
    else
        f.bg = W.Rect(f, C.bg)
        f.bg:SetAllPoints()
        W.Border(f, { 1, 1, 1, 0.10 })

        -- en-tête : on déplace la fenêtre en le tirant
        local head = CreateFrame("Frame", nil, f)
        head:SetPoint("TOPLEFT")
        head:SetPoint("TOPRIGHT")
        head:SetHeight(HEADER_H)
        head:EnableMouse(true)
        head:RegisterForDrag("LeftButton")
        head:SetScript("OnDragStart", function() f:StartMoving() end)
        head:SetScript("OnDragStop", function() f:StopMovingOrSizing(); SavePos() end)
        head.bg = W.Rect(head, C.bar)
        head.bg:SetAllPoints()
        local mark = W.Rect(head, C.accent, "ARTWORK")
        mark:SetSize(3, 24)
        mark:SetPoint("LEFT", 16, 0)
        local title = W.Text(head, F.title, C.text)
        title:SetPoint("TOPLEFT", mark, "TOPRIGHT", 11, 1)
        title:SetText("Banque de guilde")
        f.sub = W.Text(head, F.small, C.muted)
        f.sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -3)
        local close = W.Button(head, "×", function() f:Hide() end, { w = 34, h = 34, bg = false, font = F.title, color = C.muted })
        close:SetPoint("RIGHT", -8, 0)
        local gear = ns.Set and ns.Set:Button(head, { w = 34, h = 34, bg = false, icon = 16, iconColor = C.muted })
        if gear then gear:SetPoint("RIGHT", close, "LEFT", -2, 0) end
        f.search = W.Search(head, "Rechercher un joueur ou un objet", function(text) UI:SetSearch(text) end,
            function(text) UI:Find(text, true) end)
        f.search:SetWidth(300)
        f.search:SetPoint("RIGHT", gear or close, "LEFT", -6, 0)

        -- navigation et période
        local nav = CreateFrame("Frame", nil, f)
        nav:SetPoint("TOPLEFT", head, "BOTTOMLEFT")
        nav:SetPoint("TOPRIGHT", head, "BOTTOMRIGHT")
        nav:SetHeight(NAV_H)
        local navLine = W.Line(nav)
        navLine:SetPoint("BOTTOMLEFT")
        navLine:SetPoint("BOTTOMRIGHT")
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
            local c = W.Chip(nav, p.label, function() UI:SetPeriod(p.key) end)
            if prev then c:SetPoint("RIGHT", prev, "LEFT", -4, 0) else c:SetPoint("RIGHT", -PAD, 0) end
            periodChips[p.key] = c
            prev = c
        end
        local plabel = W.Text(nav, F.tiny, C.faint, "RIGHT")
        plabel:SetPoint("RIGHT", prev, "LEFT", -10, 0)
        plabel:SetText(W.Upper("Période"))
        f.periodBox = { plabel }
        for _, c in pairs(periodChips) do f.periodBox[#f.periodBox + 1] = c end

        -- pied
        local foot = CreateFrame("Frame", nil, f)
        foot:SetPoint("BOTTOMLEFT")
        foot:SetPoint("BOTTOMRIGHT")
        foot:SetHeight(FOOT_H)
        foot.bg = W.Rect(foot, C.bar)
        foot.bg:SetAllPoints()
        f.status = W.Text(foot, F.small, C.muted)
        f.status:SetPoint("LEFT", 16, 0)
        local hit = CreateFrame("Frame", nil, foot)
        hit:SetPoint("TOPLEFT", foot, "TOPLEFT", 10, 0)
        hit:SetPoint("BOTTOMRIGHT", foot, "BOTTOMRIGHT", -200, 0)
        hit:EnableMouse(true)
        hit:SetScript("OnEnter", function(self) W.Tip(self, STATUS_TIP, "ANCHOR_TOP") end)
        hit:SetScript("OnLeave", function(self) W.Untip(self) end)
        local grip = CreateFrame("Button", nil, f)
        grip:SetSize(16, 16)
        grip:SetPoint("BOTTOMRIGHT", -3, 3)
        grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
        grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
        grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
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
    for _, key in ipairs({ "history", "members", "watch", "gold", "costs", "tabs", "lottery", "stats", "profile" }) do V[key]:Build(f.content) end
    if ns.Set then ns.Set:Build(f) end            -- les Réglages, par-dessus tout

    f:SetScript("OnShow", function()
        if C_GuildInfo and C_GuildInfo.GuildRoster then C_GuildInfo.GuildRoster() end
        UI:Layout()
        UI:Open(S.view, S.profile)
    end)
    f:SetScript("OnHide", function() W.CloseMenu(); UI:CloseExport() end)
    f:SetScript("OnSizeChanged", function() UI:Layout() end)
end

-- Le thème Doré qui ne se construit pas laisse la place au thème Simple jusqu'au prochain
-- chargement (le choix gardé ne change pas : il est retenté au chargement suivant).
local function SafeBuild()
    if not T.dore then return Build() end
    local ok, err = pcall(Build)
    if ok then return end
    if frame then frame:Hide() end
    frame, exportFrame = nil, nil
    T.Apply("simple")
    navTabs, periodChips = {}, {}
    GBW.Print("Le thème Doré n'a pas pu s'ouvrir, la fenêtre reprend le thème Simple : " .. tostring(err))
    Build()
end

function UI:Layout()
    if not frame then return end
    for _, v in pairs(V) do v:Layout() end
    for _, v in pairs(V) do if v.list then v.list:Layout() end end
    UI.FitPeriod()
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
    S.view = view
    if ns.Set then ns.Set:Close() end      -- (changer de vue ferme les Réglages)
    for k, b in pairs(navTabs) do b:SetActive(k == view or (view == "profile" and k == S.back)) end
    for k, v in pairs(V) do if k == view then v.root:Show() else v.root:Hide() end end
    if view == "history" or view == "profile" then frame.csv:Show() else frame.csv:Hide() end
    -- la Loterie a sa propre période, les Statistiques n'en ont pas : celle de la fenêtre n'y sert pas
    for _, p in ipairs(frame.periodBox or {}) do if view == "lottery" or view == "stats" then p:Hide() else p:Show() end end
    UI.FitPeriod()
    -- thème Doré : pas de recherche sur la fiche (sa bande d'outils est la ligne du joueur) ni sur les onglets
    if frame.chrome then
        if view == "tabs" or view == "profile" then frame.search:Hide() else frame.search:Show() end
    end
    UI:CloseExport()
    self:Refresh()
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
        local short, full = W.Fold(GBW.Short(key)), W.Fold(key)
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
    if not GBW.Viewer() then frame:Hide(); return end       -- sorti des rangs de confiance
    local guild = GBW:GetGuild()
    UI.guild, UI.now = guild, GetServerTime()
    -- la guilde, combien de membres ont l'addon, le partage coupé ; thème Doré : le nom de la guilde à part
    local gname = GetGuildInfo("player")
    local parts = {}
    if gname then
        local total, with = UI:AddonCount(guild)
        if total > 0 then
            parts[1] = Plural(total, "membre", "membres") .. " : " .. W.Group(with) .. " avec l'addon, "
                .. W.Group(total - with) .. " sans"
        end
        if not GuildBankWatchDB.settings.sync then parts[#parts + 1] = W.Hex(C.orange) .. "partage coupé|r" end
    end
    if frame.chrome then
        frame.chrome.guild:SetText(gname or "Pas de guilde")
        frame.sub:SetText(table.concat(parts, "      "))
    elseif gname then
        table.insert(parts, 1, gname)
        frame.sub:SetText(table.concat(parts, "      "))
    else
        frame.sub:SetText("Pas de guilde")
    end
    for k, c in pairs(periodChips) do c:SetActive(k == S.period) end
    local r = guild and A.Get(S.period, function() UI:Refresh() end) or nil
    local watching = 0
    if r then for _, m in ipairs(r.watch) do if m.shownLevel ~= "low" then watching = watching + 1 end end end
    navTabs.watch:SetLabel(navTabs.watch.text, watching)
    UI.FitPeriod()          -- (la pastille des gualeux élargit les onglets : le titre « PÉRIODE » y tient-il encore ?)
    if frame.chrome then
        frame.chrome.watch:SetCount(watching)
        frame.chrome.PlaceRight(watching > 0)
    end
    if guild then
        local parts = { Plural(GBW:Count(guild), "ligne archivée", "lignes archivées") }
        parts[2] = guild.lastScan and ("Dernière lecture de la banque " .. W.AgoExact(guild.lastScan, UI.now))
            or "Banque jamais lue : ouvre-la une fois pour commencer"
        if r and r.unverified > 0 then
            parts[#parts + 1] = W.Hex(C.orange) .. Plural(r.unverified, "ligne non vérifiée", "lignes non vérifiées") .. "|r"
        end
        if S.view == "stats" and V.stats then
            V.stats:Prepare()
            parts[#parts + 1] = V.stats:Fresh()
        end
        frame.status:SetText(table.concat(parts, "      "))
    else
        frame.status:SetText("")
    end
    local v = V[S.view]
    if v then v:Refresh(guild, r) end
end

-- un objet vient d'être connu du jeu : on redessine les lignes visibles (nom, couleur, icône)
local itemPending = false
function UI:ItemLoaded()
    if itemPending or not frame or not frame:IsShown() then return end
    itemPending = true
    C_Timer.After(0.5, function()
        itemPending = false
        local v = V[S.view]
        if v and v.list and frame:IsShown() then v.list:Update() end
    end)
end

function UI:Show()
    if not frame then SafeBuild() end
    frame:Show()
end

function UI:IsShown() return frame ~= nil and frame:IsShown() end

function UI:Toggle()
    if not frame then SafeBuild() end
    if frame:IsShown() then frame:Hide() else frame:Show() end
end

function UI:ResetPosition()
    if not frame then return end
    frame:ClearAllPoints()
    frame:SetSize(DEFAULT_W, DEFAULT_H)
    frame:SetPoint("CENTER")
end

function UI:SetFilter(text) UI:Find(text) end
