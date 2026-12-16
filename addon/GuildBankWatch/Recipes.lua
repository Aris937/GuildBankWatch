-- Guild Bank Watch - Les recettes d'un joueur (2.18.0)
--
-- La page de métier d'un membre, ouverte d'un clic sur lui dans Statistiques > Métiers : ses métiers à
-- recettes en onglets, puis les recettes du métier choisi, rangées par catégorie comme dans le jeu (dans
-- chacune, depuis la 2.19.0, dans l'ordre de sa fenêtre : du plus haut niveau au plus bas ; par nom quand
-- elles viennent d'une 2.18), chacune une seule fois, deux par ligne, et une recherche. Les recettes viennent de
-- RecipeShare.lua (guild.recipes : chaque joueur qui a l'addon lit les siennes quand il ouvre sa fenêtre
-- de métier, et les partage) ; sans elles, la page dit pourquoi et ce qu'il faut faire.

local ADDON, ns = ...
local GBW, W, T, UI = ns.GBW, ns.W, ns.T, ns.UI
local C, F = W.C, W.F
local Tr, Tf = ns.Tr, ns.Tf
local R = { q = "", cache = {}, want = { item = {}, spell = {} } }
ns.R = R
UI.V.recipes = R

R.ROW_H = 26              -- une ligne de la liste : une catégorie, ou deux recettes côte à côte
R.SEARCH_W = 250
R.TABS = 4                -- les métiers d'un joueur montrés en onglets, au plus
R.SHOW = 5                -- les noms de « Aussi connue de » ; les autres comptés
-- les métiers de récolte, sans recettes (herboristerie, dépeçage, pêche) : ni onglet, ni page
R.GATHER = { [182] = true, [393] = true, [356] = true }
local MARK = "  |TInterface\\RaidFrame\\ReadyCheck-Ready:13:13:0:0|t"

-- ---------------------------------------------------------------------------
-- Les données
-- ---------------------------------------------------------------------------
-- le nom et l'icône d'un sort, par ce que ce client du jeu a
local function SpellName(id)
    local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id)
    if not name and C_Spell and C_Spell.GetSpellInfo then
        local i = C_Spell.GetSpellInfo(id)
        name = type(i) == "table" and i.name or nil
    end
    if not name and GetSpellInfo then name = GetSpellInfo(id) end
    return (type(name) == "string" and name ~= "") and name or nil
end
local function SpellIcon(id)
    return (C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(id)) or (GetSpellTexture and GetSpellTexture(id))
end

-- ce que le jeu n'a pas encore chargé, demandé une seule fois dans la session (want[genre][numéro] : vrai
-- tant que la réponse n'est pas venue)
local function Ask(kind, id, fn)
    local w = R.want[kind]
    if w[id] ~= nil or not fn then return end
    w[id] = true
    pcall(fn, id)
end

-- Ce que le jeu dit d'une recette : son nom (dans notre langue), l'icône et la qualité de ce qu'elle fait
-- (item, envoyé avec elle), son lien. Ce que le jeu n'a pas encore chargé est demandé, et la fiche n'est pas
-- gardée : elle sera refaite quand il l'aura (R.Loaded). (Gardée pour la recette et son objet ensemble :
-- un objet faux envoyé par un joueur ne change pas la fiche des autres.)
function R.Info(id, item)
    local key = item and (id .. ":" .. item) or id
    local c = R.cache[key]
    if c then return c end
    local name = SpellName(id)
    if not name and item and C_Item.GetItemNameByID then name = C_Item.GetItemNameByID(item) end
    local q = item and C_Item.GetItemQualityByID and C_Item.GetItemQualityByID(item)
    local whole = name ~= nil and (q ~= nil or not item)
    if not whole then
        if item then Ask("item", item, C_Item.RequestLoadItemDataByID) end
        if not name then Ask("spell", id, C_Spell and C_Spell.RequestLoadSpellData) end
    end
    name = name or ("#" .. id)
    q = q or 1
    local col = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
    local function byte(x) return math.floor((tonumber(x) or 1) * 255 + 0.5) end
    local hex = col and string.format("ff%02x%02x%02x", byte(col.r), byte(col.g), byte(col.b)) or "ffffffff"
    c = { id = id, name = name, fold = W.Fold(name), q = q,
        icon = (item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(item)) or SpellIcon(id) or 134400,
        link = item and string.format("|c%s|Hitem:%d|h[%s]|h|r", hex, item, name) or string.format("|cff71d5ff|Hspell:%d|h[%s]|h|r", id, name) }
    if whole then R.cache[key] = c end
    return c
end

-- le nom d'une catégorie dans notre langue, sinon celui envoyé avec elle
function R.CatName(cat)
    local api = C_TradeSkillUI
    local info = api and api.GetCategoryInfo and api.GetCategoryInfo(cat.cat)
    local name = type(info) == "table" and info.name
    if type(name) == "string" and name ~= "" then return name end
    return (cat.name and cat.name ~= "") and cat.name or "?"
end

-- un métier gardé, lu (fait une fois par entrée : une nouvelle réception remplace l'entrée) : { at, lvl,
-- max, cats, set = { [recette] = true }, o (dans l'ordre du jeu) } ; rien s'il ne se lit pas
R.decoded = setmetatable({}, { __mode = "k" })
function R.Entry(stored)
    if type(stored) ~= "table" then return nil end
    local d = R.decoded[stored]
    if d == nil then
        local cats = ns.RS and ns.RS.Unpack(stored.v)
        if cats then
            d = { at = stored.at, lvl = stored.lvl, max = stored.max, cats = cats, set = {}, o = stored.o == true }
            for _, c in ipairs(cats) do for _, id in ipairs(c.ids) do d.set[id] = true end end
        else
            d = false
        end
        R.decoded[stored] = d
    end
    return d or nil
end

-- de nouvelles recettes reçues (ou les nôtres relues) : la page, si elle montre ce joueur, se refait bientôt
function R.Changed(key)
    local s = UI.S and UI.S.recipes
    if R.root and R.root:IsShown() and s and s.key == key and not R.soon then
        R.soon = true
        C_Timer.After(0.5, function() R.soon = nil; if R.root:IsShown() then UI:Refresh() end end)
    end
end

-- le jeu a chargé un objet ou un sort (kind : « item » ou « spell ») : seulement ce que la page a demandé,
-- et chargé ; les fiches incomplètes sont alors refaites (au plus une fois toutes les 0,3 s)
function R.Loaded(kind, id, ok)
    local w = R.want[kind]
    if not w or w[id] ~= true then return end
    w[id] = false
    if ok == false or not (R.root and R.root:IsShown()) or R.loading then return end
    R.loading = true
    C_Timer.After(0.3, function()
        R.loading = nil
        if R.root:IsShown() then UI:Refresh() end
    end)
end

-- le joueur de la liste de guilde (Statistiques) et ses métiers à recettes, dans l'ordre du jeu (un métier
-- qu'il a quitté n'y est plus, même si ses recettes d'avant sont gardées)
function R.Profs(guild, key)
    local St = ns.St
    local p
    for _, x in ipairs(St.snap and St.snap.list or {}) do if x.key == key then p = x break end end
    local out, seen = {}, {}
    for _, x in ipairs(p and p.prof or {}) do
        if not seen[x.id] and not R.GATHER[x.id] then seen[x.id] = true; out[#out + 1] = x.id end
    end
    return out, p
end

-- sa version de l'addon est-elle d'avant les recettes ? (les versions dites avec la présence, Core.lua)
function R.Old(guild, key)
    local v = guild and guild.vers and guild.vers[key]
    return v ~= nil and not (ns.RS and ns.RS.Speaks(guild, key))
end

-- Statistiques > Métiers : le métier dont un clic sur le joueur p ouvre les recettes (celui de la barre
-- choisie, sinon son premier métier à recettes) ; rien s'il n'en a pas, ou si la barre choisie est un
-- métier de récolte (le clic ouvre alors la fiche, comme avant)
function ns.St.RecipeProf(p)
    local St = ns.St
    local part = St.part
    if part and part.mode == "profs" and R.GATHER[part.id] then return nil end
    local first
    for _, x in ipairs(p and p.prof or {}) do
        if not R.GATHER[x.id] then
            first = first or x.id
            if part and part.mode == "profs" and part.id == x.id then return x.id end
        end
    end
    return first
end

function R.ProfName(id)
    local St = ns.St
    return St.profName and St.profName[id] or "?"
end

-- les lignes de la liste : { head, n } puis { recette, recette } ; chaque recette une seule fois (la
-- première catégorie qui la donne), dans l'ordre du jeu dans sa catégorie (par nom pour une 2.18), en deux
-- colonnes lues de haut en bas ; q : la recherche
local function ByName(a, b)
    if a.fold ~= b.fold then return a.fold < b.fold end
    return a.id < b.id
end
function R.Rows(e, q)
    local rows, total, shown, seen = {}, 0, 0, {}
    for _, cat in ipairs(e.cats or {}) do
        local list = {}
        for _, id in ipairs(cat.ids or {}) do
            if not seen[id] then
                seen[id] = true
                total = total + 1
                local info = R.Info(id, cat.made and cat.made[id])
                if q == "" or info.fold:find(q, 1, true) then list[#list + 1] = info end
            end
        end
        if #list > 0 then
            if not e.o then table.sort(list, ByName) end
            rows[#rows + 1] = { head = R.CatName(cat), n = #list }
            -- (2.19.0 : en colonnes, la gauche puis la droite, chacune de haut en bas, comme la liste du jeu)
            local half = math.ceil(#list / 2)
            for i = 1, half do rows[#rows + 1] = { list[i], list[i + half] } end
            shown = shown + #list
        end
    end
    return rows, total, shown
end

-- les autres joueurs encore dans la guilde, et encore dans ce métier (la liste de guilde), qui connaissent
-- la recette id du métier prof (parmi ceux qui ont partagé les leurs)
function R.Others(guild, key, prof, id)
    local out, here = {}, {}
    for _, x in ipairs(ns.St.snap and ns.St.snap.list or {}) do
        for _, p in ipairs(x.prof or {}) do if p.id == prof then here[x.key] = true end end
    end
    for k, profs in pairs(guild and guild.recipes or {}) do
        local e = k ~= key and here[k] and type(profs) == "table" and R.Entry(profs[prof])
        if e and e.set[id] then out[#out + 1] = GBW.WhoLabel(GBW.Short(k)) end
    end
    table.sort(out)
    return out
end

-- ---------------------------------------------------------------------------
-- L'écran
-- ---------------------------------------------------------------------------
local function CellTip(self)
    local info = self.info
    if not info then return end
    self.hl:Show()
    local s = UI.S.recipes
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if not pcall(GameTooltip.SetHyperlink, GameTooltip, info.link) then GameTooltip:SetText(info.name or "?") end
    GameTooltip:AddLine(" ")
    local others = R.Others(UI.guild, s.key, s.prof, info.id)
    if #others == 0 then
        GameTooltip:AddLine(Tr("Personne d'autre ne la connaît parmi ceux qui ont partagé leurs recettes."), 0.55, 0.58, 0.64, true)
    else
        local names = {}
        for i = 1, math.min(#others, R.SHOW) do names[i] = others[i] end
        local text = table.concat(names, ", ")
        local more = #others - #names
        if more > 0 then text = Tf(W.One(more) and "%s et %s autre" or "%s et %s autres", text, W.Group(more)) end
        GameTooltip:AddLine(Tf("Aussi connue de : %s", text), 0.80, 0.82, 0.86, true)
    end
    GameTooltip:Show()
end

function R.Make(row)
    row.hl:SetAlpha(0)            -- (chaque recette a son propre survol)
    if row.mark then row.mark:SetAlpha(0) end
    row.band = W.Rect(row, T.dore and T.HEAD_BG or { 0, 0, 0, 0 }, "BACKGROUND", 1)
    row.band:SetAllPoints()
    if W.Poli() then
        row.line = W.Sh.Line(row, C.line)
    else
        row.line = W.Rect(row, T.dore and T.HEAD_LINE or C.line, "BORDER")
        row.line:SetHeight(1)
    end
    row.line:SetPoint("BOTTOMLEFT")
    row.line:SetPoint("BOTTOMRIGHT")
    row.head = W.Text(row, T.dore and F.head or F.tiny, T.dore and T.GOLD or C.faint)
    row.head:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", T.dore and 10 or 8, T.dore and 7 or 6)
    row.headN = W.Text(row, F.small, C.faint)
    row.headN:SetPoint("LEFT", row.head, "RIGHT", 8, 0)
    row.cells = {}
    for i = 1, 2 do
        local b = CreateFrame("Button", nil, row)
        if i == 1 then
            b:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
            b:SetPoint("BOTTOMRIGHT", row, "BOTTOM", -3, 0)
        else
            b:SetPoint("TOPLEFT", row, "TOP", 3, 0)
            b:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 0)
        end
        if W.Poli() then
            b.hl = W.Sh.Box(b, { r = 5, sub = 2, fill = C.hover }).fill
        else
            b.hl = W.Rect(b, C.hover, "BACKGROUND", 2)
            b.hl:SetAllPoints()
        end
        b.hl:Hide()
        local holder = CreateFrame("Frame", nil, b)
        holder:SetSize(18, 18)
        holder:SetPoint("LEFT", b, "LEFT", T.dore and 10 or 8, 0)
        b.icon = holder:CreateTexture(nil, "ARTWORK")
        b.icon:SetAllPoints()
        b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        b.ring = T.Ring(holder, T.BLACK, 1, "BACKGROUND")      -- (la qualité de l'objet : sa couleur)
        b.holder = holder
        b.name = W.Text(b, F.body, C.text)
        b.name:SetPoint("LEFT", holder, "RIGHT", 8, 0)
        b.name:SetPoint("RIGHT", b, "RIGHT", -8, 0)
        b:SetScript("OnEnter", CellTip)
        b:SetScript("OnLeave", function(self) self.hl:Hide(); W.Untip(self) end)
        row.cells[i] = b
    end
end

function R.Fill(row, item)
    row.zebra:Hide()
    if item.head then
        row.band:Show(); row.line:Show()
        row.head:SetText(T.dore and item.head or W.Upper(item.head))
        row.headN:SetText(W.Group(item.n))
        row.head:Show(); row.headN:Show()
        for _, b in ipairs(row.cells) do b.info = nil; b:Hide() end
        return
    end
    row.band:Hide(); row.line:Hide(); row.head:Hide(); row.headN:Hide()
    for i, b in ipairs(row.cells) do
        local info = item[i]
        b.info = info
        if info then
            b.icon:SetTexture(info.icon)
            b.name:SetText(info.name)
            local col = info.q >= 2 and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[info.q]
            b.ring:SetColor(col and { col.r, col.g, col.b, 1 } or (T.dore and T.BLACK or { 1, 1, 1, 0.10 }))
            b:Show()
        else
            b:Hide()
        end
    end
end

-- les onglets des métiers : des pastilles (Simple), un sélecteur (Doré), chacun le nom du métier et, s'il
-- l'a partagé, son niveau
local function Tabs(root, y)
    local g = CreateFrame("Frame", nil, root)
    g:SetHeight(T.dore and 26 or 22)
    g:SetPoint("TOPRIGHT", root, "TOPRIGHT", -UI.PAD, y - (T.dore and 0 or 1))
    g.buttons = {}
    if T.dore then
        g.bg = W.Rect(g, T.hex("101012"))
        g.bg:SetAllPoints()
        g.edge = W.Border(g, T.hex("34343a"))
        T.Ring(g, T.BLACK, 1)
    end
    for i = 1, R.TABS do
        local b
        local function pick() local s = UI.S.recipes; if s and b.prof then s.prof, s.keep = b.prof, nil; R.q = ""; R.search:SetText(""); UI:Refresh() end end
        if T.dore then
            b = CreateFrame("Button", nil, g)
            b:SetHeight(26)
            b.bg = W.Rect(b, T.hex("2a2418"))
            b.bg:SetAllPoints()
            b.edge = W.Border(b, T.FRAME_GOLD)
            b.label = W.Text(b, F.small, T.hex("b9b9bd"), "CENTER")
            b.label:SetPoint("CENTER", 0, 0)
            function b:SetActive(on)
                self.active = on
                if on then self.bg:Show() else self.bg:Hide() end
                self.edge:SetColor(on and T.FRAME_GOLD or { 0, 0, 0, 0 })
                W.Color(self.label, on and T.GOLD or T.hex("b9b9bd"))
            end
            function b:SetLabel(text)
                self.label:SetText(text)
                self:SetWidth(math.floor((self.label:GetStringWidth() or 30) + 22))
            end
            b:SetScript("OnEnter", function(self) if not self.active then W.Color(self.label, T.WHITE) end end)
            b:SetScript("OnLeave", function(self) if not self.active then W.Color(self.label, T.hex("b9b9bd")) end end)
            b:SetScript("OnClick", pick)
        else
            b = W.Chip(g, "", pick)
        end
        g.buttons[i] = b
    end
    if not T.dore then g.group = W.ChipGroup(g, g.buttons) end
    -- profs : les métiers du joueur ; level(id) : son niveau partagé, s'il y en a un
    function g:Set(profs, cur, level)
        local x = 0
        for i, b in ipairs(self.buttons) do
            local id = profs[i]
            b.prof = id
            if id then
                local lv = level(id)
                b:SetLabel(lv and (R.ProfName(id) .. "  " .. lv) or R.ProfName(id))
                b:SetActive(id == cur)
                b:ClearAllPoints()
                b:SetPoint("LEFT", self, "LEFT", x + ((not T.dore and W.Poli()) and 2 or 0), 0)
                x = x + (b:GetWidth() or 40) + (T.dore and 0 or W.ChipGap())
                b:Show()
            else
                b:Hide()
            end
        end
        self:SetWidth(math.max(1, x - (T.dore and 0 or W.ChipGap()) + (self.group and 4 or 0)))
        if self.group then self.group.Place() end
    end
    return g
end

function R:Build(parent)
    local root = CreateFrame("Frame", nil, parent)
    root:SetAllPoints()
    root:Hide()
    self.root = root
    local PAD = UI.PAD

    -- la ligne du joueur (thème Doré : dans la bande des outils, comme la fiche) ; ses métiers à droite
    local y = T.dore and -7 or -12
    self.back = W.Button(root, "Retour", function() UI:Open(UI.S.back or "stats") end,
        { h = T.dore and 26 or 24, font = F.small, chevron = "left" })
    self.back:SetPoint("TOPLEFT", PAD, y)
    self.name = W.Text(root, F.name, C.text)
    self.name:SetPoint("LEFT", self.back, "RIGHT", 14, 0)
    self.meta = W.Text(root, F.small, C.muted)
    self.meta:SetPoint("LEFT", self.name, "RIGHT", 12, -1)
    self.tabs = Tabs(root, y)

    -- combien de recettes, depuis quand ; la recherche
    local y2 = T.dore and -T.TOOLS_H or -48
    self.search = W.Search(root, "Rechercher une recette", function(text)
        R.q = W.Fold((text or ""):gsub("^%s+", ""):gsub("%s+$", ""))
        if UI.S.recipes then UI.S.recipes.keep = nil end      -- (une autre recherche : la liste repart du haut)
        UI:Refresh()
    end)
    R.search = self.search
    self.search:SetWidth(R.SEARCH_W)
    self.search:SetPoint("TOPRIGHT", root, "TOPRIGHT", -PAD, y2)
    self.count = W.Text(root, F.body, C.text)
    self.count:SetPoint("LEFT", root, "TOPLEFT", PAD, y2 - 13)
    self.when = W.Text(root, F.small, C.faint)
    self.when:SetPoint("LEFT", self.count, "RIGHT", 12, 0)

    -- la liste (thème Doré : dans un puits)
    local top = y2 - 26 - (T.dore and 8 or 10)
    if T.dore then
        self.well = T.Well(root)
        self.well:SetPoint("TOPLEFT", PAD, top)
        self.well:SetPoint("BOTTOMRIGHT", -PAD, 0)
        self.host = self.well
    else
        self.host = CreateFrame("Frame", nil, root)
        self.host:SetPoint("TOPLEFT", PAD, top)
        self.host:SetPoint("BOTTOMRIGHT", -PAD, 8)
    end
    self.list = W.List(self.host, R.ROW_H, R.Make, R.Fill)
    if T.dore then T.InWell(self.well, nil, self.list) else self.list:SetAllPoints() end

    -- rien à montrer : pourquoi, et ce qu'il faut faire
    local e = CreateFrame("Frame", nil, self.host)
    e:SetPoint("LEFT", self.host, "LEFT", 40, 0)
    e:SetPoint("RIGHT", self.host, "RIGHT", -40, 0)
    e:SetPoint("CENTER", self.host, "CENTER", 0, 10)
    e:SetHeight(80)
    e.title = W.Text(e, T.dore and F.card or F.mid, T.dore and T.GOLD or C.text, "CENTER")
    e.title:SetPoint("TOPLEFT", e, "TOPLEFT", 0, 0)
    e.title:SetPoint("TOPRIGHT", e, "TOPRIGHT", 0, 0)
    e.body = W.Text(e, F.body, C.muted, "CENTER")
    e.body:SetPoint("TOP", e.title, "BOTTOM", 0, -10)
    e.body:SetWidth(460)
    e.body:SetWordWrap(true)
    e.body:SetSpacing(3)
    self.empty = e
end

function R:Layout() end

function R:Refresh(guild)
    local s = UI.S.recipes
    if not guild or not s then return end
    if R.last ~= s then R.last = s; R.q = ""; self.search:SetText("") end      -- (un autre joueur : la recherche vidée)
    if ns.St and ns.St.Prepare then ns.St:Prepare() end      -- (la liste de guilde : ses métiers, son rang)
    local key = s.key
    local profs, p = R.Profs(guild, key)
    local found = false
    for _, id in ipairs(profs) do if id == s.prof then found = true end end
    if not found then s.prof = profs[1] end

    local name = GBW.WhoLabel(GBW.Short(key))
    self.name:SetText(GBW.HasAddon(guild, key) and (name .. MARK) or name)
    W.Color(self.name, UI.ClassColor(p and p.file))
    self.meta:SetText(p and p.rank or "")
    local mine = guild.recipes and guild.recipes[key] or {}
    -- (2.19.0 : le niveau partagé le plus récent, celui de sa présence ou de ses recettes, RS.Level ; aussi
    -- pour un métier dont il n'a pas encore partagé les recettes)
    self.tabs:Set(profs, s.prof, function(id)
        local lvl, max = ns.RS.Level(guild, key, id)
        return lvl and (max and (lvl .. " / " .. max) or tostring(lvl)) or nil
    end)

    local e = s.prof and R.Entry(mine[s.prof])
    local rows, total, shown = {}, 0, 0
    if e then rows, total, shown = R.Rows(e, R.q) end
    if e and total > 0 then
        self.empty:Hide()
        self.search:Show()
        if R.q ~= "" then
            self.count:SetText(Tf("%s sur %s", W.Plural(shown, "recette", "recettes"), W.Group(total)))
        else
            self.count:SetText(Tf(W.One(total) and "%s recette connue" or "%s recettes connues", W.Group(total)))
        end
        self.when:SetText(Tf(W.One(total) and "mise à jour %s" or "mises à jour %s", W.Ago(e.at, UI.now)))
        self.count:Show(); self.when:Show()
        if R.q ~= "" and shown == 0 then
            self.empty.title:SetText(Tr("Aucune recette ne correspond à la recherche."))
            self.empty.body:SetText("")
            self.empty:Show()
        end
    else
        self.search:Hide(); self.count:Hide(); self.when:Hide()
        -- la fenêtre à ouvrir, nommée (le minage : sa fenêtre est celle de la fonte)
        local window = s.prof == 186 and Tr("Fonte") or R.ProfName(s.prof)
        if not s.prof then
            self.empty.title:SetText(Tr("Aucun métier à recettes"))
            self.empty.body:SetText("")
        elseif e then
            self.empty.title:SetText(Tr("Aucune recette connue"))
            self.empty.body:SetText("")
        elseif GBW.HasAddon(guild, key) and R.Old(guild, key) then
            self.empty.title:SetText(Tr("Aucune info disponible pour l'instant"))
            self.empty.body:SetText(Tf("Ce joueur a une ancienne version de Guild Bank Watch : il doit la mettre à jour, puis ouvrir une fois sa fenêtre %s dans le jeu.", window))
        elseif GBW.HasAddon(guild, key) then
            self.empty.title:SetText(Tr("Aucune info disponible pour l'instant"))
            self.empty.body:SetText(Tf("Ce joueur a Guild Bank Watch, mais n'a pas encore ouvert sa fenêtre %s : ses recettes apparaîtront ici dès qu'il l'ouvrira.", window))
        else
            self.empty.title:SetText(Tr("Aucune info disponible pour l'instant"))
            self.empty.body:SetText(Tf("Pour voir ses recettes ici, ce joueur doit installer Guild Bank Watch, puis ouvrir une fois sa fenêtre %s dans le jeu.", window))
        end
        self.empty:Show()
    end
    self.list:SetData(rows, s.keep)
    s.keep = true
end

ns.AddEN({
    ["Retour"] = "Back",
    ["Rechercher une recette"] = "Search recipes",
    ["%s recette connue"] = "%s known recipe",
    ["%s recettes connues"] = "%s known recipes",
    ["recette"] = "recipe",
    ["recettes"] = "recipes",
    ["%s sur %s"] = "%s of %s",
    ["mise à jour %s"] = "updated %s",
    ["mises à jour %s"] = "updated %s",
    ["Aucune recette ne correspond à la recherche."] = "No recipes match your search.",
    ["Aucune recette connue"] = "No known recipes",
    ["Aucun métier à recettes"] = "No crafting profession",
    ["Aucune info disponible pour l'instant"] = "No information yet",
    ["Ce joueur a une ancienne version de Guild Bank Watch : il doit la mettre à jour, puis ouvrir une fois sa fenêtre %s dans le jeu."] =
        "This player has an old version of Guild Bank Watch. They need to update it, then open their %s window once in the game.",
    ["Ce joueur a Guild Bank Watch, mais n'a pas encore ouvert sa fenêtre %s : ses recettes apparaîtront ici dès qu'il l'ouvrira."] =
        "This player has Guild Bank Watch but hasn't opened their %s window yet. Their recipes will show up here as soon as they do.",
    ["Pour voir ses recettes ici, ce joueur doit installer Guild Bank Watch, puis ouvrir une fois sa fenêtre %s dans le jeu."] =
        "For their recipes to show up here, this player needs to install Guild Bank Watch, then open their %s window once in the game.",
    ["Fonte"] = "Smelting",
    ["Clic : voir ses recettes."] = "Click to see their recipes.",
    ["Personne d'autre ne la connaît parmi ceux qui ont partagé leurs recettes."] = "Nobody else who shared their recipes knows it.",
    ["Aussi connue de : %s"] = "Also known by: %s",
    ["%s et %s autre"] = "%s and %s other",
    ["%s et %s autres"] = "%s and %s others",
})
