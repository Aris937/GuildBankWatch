-- Guild Bank Watch - Réglages (2.12.0, la langue en 2.13.0, l'accès à l'addon en 2.14.0)
--
-- L'engrenage de la barre du titre ouvre ce panneau par-dessus la fenêtre :
--   Langue : français ou anglais, gardée dans la sauvegarde (settings.lang) ; elle change tout de suite,
--   sans recharger (ns.SetLang, Core.lua).
--   Thème : Simple ou Doré, gardé dans la sauvegarde (settings.theme). Appliquer recharge l'interface
--   et la fenêtre revient sur sa vue.
--   Logs : Créer les logs recharge l'interface (le jeu écrit alors la sauvegarde sur le disque) ; la
--   fenêtre revient avec ce panneau, qui le dit. Le chemin du fichier est écrit en mots, « ton
--   compte » à la place du nom du compte : l'addon ne connaît ni le PC ni les dossiers, et n'écrit
--   rien d'autre que sa sauvegarde.
--   Accès à l'addon (2.14.0), en colonne à droite : les rangs de la guilde à cocher, le réglage de
--   toute la guilde que faisait seul /gbw trust (voir BuildAccess).
-- Le lanceur écrit encore le choix fait chez lui dans ThemeChoice.lua (livré sans choix depuis la
-- 2.12.0) : quand ce fichier dit autre chose que la dernière fois, le lanceur vient d'y choisir, et
-- ce choix l'emporte. Le dernier choix gagne, qu'il soit fait en jeu ou dans le lanceur.

local ADDON, ns = ...
local W, T, GBW = ns.W, ns.T, ns.GBW
local C, F = W.C, W.F
local Set = { pick = nil }
ns.Set = Set

Set.LOGS_SHOWN = 600     -- « Logs créés » reste dit 10 minutes
Set.REOPEN = 120         -- la fenêtre revient si le rechargement demandé date de moins de 2 minutes
Set.REOPEN_TRIES = 30    -- (le rang du joueur peut manquer juste après le chargement : un essai par seconde)
Set.PATH = "World of Warcraft > _forever_ > WTF > Account > ton compte > SavedVariables > GuildBankWatch.lua"
local Tr, Tf = ns.Tr, ns.Tf

local function Valid(theme) return (theme == "dore" or theme == "simple") and theme or nil end
local function Saved() return GuildBankWatchDB and GuildBankWatchDB.settings end

-- ---------------------------------------------------------------------------
-- Au chargement : le thème gardé, et la fenêtre qui revient après un rechargement demandé ici
-- ---------------------------------------------------------------------------
-- (ADDON_LOADED, la sauvegarde lue ; la fenêtre n'est pas encore construite)
function Set.Load()
    local s = Saved()
    if not s then return end
    local file = Valid(ns.ThemeChoice)
    if file and file ~= s.themeFile then s.theme = file end
    if file then s.themeFile = file end          -- (un fichier sans choix, livré, ne change rien)
    s.theme = Valid(s.theme)
    local want = s.theme or "simple"
    if want ~= T.name then T.Apply(want) end
end

-- (PLAYER_LOGIN) ; une seule fois : la demande est retirée de la sauvegarde
function Set.Login()
    local s = Saved()
    if not s then return end
    local r = s.reopen
    s.reopen = nil
    if type(r) ~= "table" or type(r.t) ~= "number" then return end
    local age = time() - r.t
    if age < 0 or age > Set.REOPEN then return end
    local UI, tries = ns.UI, 0
    local function try()
        tries = tries + 1
        if GBW.Viewer() then
            UI:Show()
            if type(r.view) == "string" and r.view ~= "profile" and UI.V[r.view] then UI:Open(r.view) end
            if r.settings then Set:Open() end
        elseif tries < Set.REOPEN_TRIES then
            C_Timer.After(1, try)
        end
    end
    C_Timer.After(0.5, try)
end

-- un jackpot lancé par ce personnage tourne : un rechargement le met en pause
function Set.JackpotRunning()
    local L = ns.L
    local live = L and L.Live(GBW:GetGuild())
    return live ~= nil and live.by == GBW.Me()
end

local function ViewNow()
    local S = ns.UI and ns.UI.S
    local v = S and S.view
    if v == "profile" then v = S.back end
    return v
end

-- ---------------------------------------------------------------------------
-- Le bouton et le panneau
-- ---------------------------------------------------------------------------
local function Label(parent, text)
    local t = W.Text(parent, T.dore and F.label or F.tiny, T.dore and T.GOLD_DIM or C.faint)
    return W.Label(t, text, not T.dore and W.Upper or nil)
end

local function Wrap(t)
    t:SetJustifyH("LEFT")
    t:SetJustifyV("TOP")
    if t.SetWordWrap then t:SetWordWrap(true) end
    return t
end

-- le bouton de la barre du titre ; opts : ceux de W.Button, icon (taille), iconColor
function Set:Button(parent, opts)
    local b = W.Button(parent, "", function() Set:Toggle() end, opts)
    b.icon = T.Icon(b, "Gear", opts.icon or 14, opts.iconColor or C.muted, "OVERLAY")
    b.icon:SetPoint("CENTER", 0, 0)
    b.tip = { "Réglages", "La langue, le thème de la fenêtre, les logs et qui voit l'addon." }
    self.button = b
    return b
end

local X = 20
local LW = 470           -- la colonne de gauche : la langue, le thème, les logs
local RW = 300           -- la colonne de droite : l'accès à l'addon
local BOX_W = X + LW + X + 1 + X + RW + X
local BOX_H = 372        -- (la hauteur de départ ; Refresh la règle sur la plus haute des deux colonnes)
local DY = 76            -- la langue, au-dessus du thème
local ROW_H = 24         -- une ligne de la liste des rangs

function Set:Build(f)
    local p = CreateFrame("Frame", nil, f)
    p:Hide()                                       -- (2.17.2 : un panneau qui casse en route ne voile pas la fenêtre)
    p:SetAllPoints()
    p:SetFrameLevel((f:GetFrameLevel() or 1) + 60)
    p:EnableMouse(true)
    p:EnableMouseWheel(true)                       -- (la molette ne fait pas défiler la liste dessous)
    p:SetScript("OnMouseWheel", function() end)
    if T.dore then T.Round(p, 0, 6, "BACKGROUND"):SetColor({ 0, 0, 0, 0.72 })
    elseif W.Poli() then
        p.veil = W.Sh.Box(p, { r = 8, fill = { 0, 0, 0, 0.72 } }).fill
    else
        p.veil = W.Rect(p, { 0, 0, 0, 0.72 }, "BACKGROUND")
        p.veil:SetAllPoints()
    end
    local box = CreateFrame("Frame", nil, p)
    box:SetSize(BOX_W, BOX_H)
    box:SetPoint("CENTER", 0, 0)
    box:EnableMouse(true)
    if T.dore then T.CardBox(box) else
        box.bg, box.edge = W.Panel(box, C.panel, C.cardEdge, 10)
        if W.Poli() then
            box.bg:Shade(W.CARD_TOP, W.CARD_BOTTOM)
            box.shadow = W.Sh.Shadow(box, 10)
        end
    end
    p.box = box

    local title = W.Text(box, T.dore and F.card or F.head, C.accent)
    title:SetPoint("TOPLEFT", X, -18)
    W.Label(title, "Réglages")
    if W.Poli() then
        p.close = W.Button(box, "", function() Set:Close() end, { w = 28, h = 28, bg = false, r = 6 })
        p.close.icon = W.Sh.Tex(p.close, "close", 10, C.muted, "OVERLAY")
        p.close.icon:SetPoint("CENTER", 0, 0)
        p.close:HookScript("OnEnter", function(self) self.icon:SetVertexColor(C.text[1], C.text[2], C.text[3], 1) end)
        p.close:HookScript("OnLeave", function(self) self.icon:SetVertexColor(C.muted[1], C.muted[2], C.muted[3], 1) end)
        p.close:SetPoint("TOPRIGHT", -10, -10)
    else
        p.close = W.Button(box, "×", function() Set:Close() end, { w = 30, h = 30, bg = false, font = F.title, color = C.muted })
        p.close:SetPoint("TOPRIGHT", -6, -8)
    end
    local line1 = W.Line(box)
    line1:SetPoint("TOPLEFT", X, -48)
    line1:SetPoint("TOPRIGHT", -X, -48)
    local outer = box
    box = CreateFrame("Frame", nil, outer)       -- (la colonne de gauche ; la suite s'y pose comme avant)
    box:SetPoint("TOPLEFT")
    box:SetPoint("BOTTOMLEFT")
    box:SetWidth(X + LW + X)

    -- la langue : chaque langue écrite dans la sienne ; elle change tout de suite
    local gl = Label(box, "Langue")
    gl:SetPoint("TOPLEFT", X, -64)
    p.langs = {}
    local prev
    for _, it in ipairs({ { "fr", "Français" }, { "en", "English" } }) do
        local key = it[1]
        local c = W.Choice(box, it[2], function() Set:Lang(key) end, { h = T.dore and 28 or 26, w = 96 })
        if prev then c:SetPoint("LEFT", prev, "RIGHT", 8, 0) else c:SetPoint("TOPLEFT", X, -84) end
        p.langs[key] = c
        prev = c
    end
    local line0 = W.Line(box)
    line0:SetPoint("TOPLEFT", X, -124)
    line0:SetPoint("TOPRIGHT", -X, -124)

    -- le thème
    local tl = Label(box, "Thème de la fenêtre")
    tl:SetPoint("TOPLEFT", X, -64 - DY)
    p.choices = {}
    prev = nil
    for _, it in ipairs({ { "simple", "Simple" }, { "dore", "Doré" } }) do
        local key = it[1]
        local c = W.Choice(box, it[2], function() Set:Pick(key) end, { h = T.dore and 28 or 26, w = 96 })
        if prev then c:SetPoint("LEFT", prev, "RIGHT", 8, 0) else c:SetPoint("TOPLEFT", X, -84 - DY) end
        p.choices[key] = c
        prev = c
    end
    p.apply = W.Button(box, "Appliquer", function() Set:Apply() end,
        { h = T.dore and 28 or 26, red = true, font = T.dore and F.card or F.body, pad = 44 })
    p.apply:SetPoint("TOPRIGHT", -X, -84 - DY)
    p.themeNote = Wrap(W.Text(box, F.small, C.muted))
    p.themeNote:SetPoint("TOPLEFT", X, -122 - DY)
    p.themeNote:SetPoint("TOPRIGHT", -X, -122 - DY)

    local line2 = W.Line(box)
    line2:SetPoint("TOPLEFT", X, -150 - DY)
    line2:SetPoint("TOPRIGHT", -X, -150 - DY)

    -- les logs
    local ll = Label(box, "Logs")
    ll:SetPoint("TOPLEFT", X, -166 - DY)
    p.logsText = Wrap(W.Text(box, F.small, C.text))
    p.logsText:SetPoint("TOPLEFT", X, -186 - DY)
    p.logsText:SetPoint("TOPRIGHT", -X, -186 - DY)
    W.Label(p.logsText, "En cas de problème, clique sur Créer les logs, puis envoie ce fichier avec ton message :")
    local well = CreateFrame("Frame", nil, box)
    well:SetPoint("TOPLEFT", X, -208 - DY)
    well:SetPoint("TOPRIGHT", -X, -208 - DY)
    well:SetHeight(30)
    well.bg, well.edge = W.Panel(well, C.input, T.dore and T.WELL_EDGE or C.line, 6)
    p.path = Wrap(W.Text(well, F.small, T.dore and T.GOLD or C.accent))
    p.path:SetPoint("TOPLEFT", 10, -8)          -- (sur deux lignes s'il le faut : la colonne est plus étroite)
    p.path:SetPoint("TOPRIGHT", -10, -8)
    W.Label(p.path, Set.PATH)
    p.well = well
    p.logs = W.Button(box, "Créer les logs", function() Set:Logs() end,
        { h = T.dore and 28 or 26, font = T.dore and F.card or F.body, pad = 36 })
    p.logs:SetPoint("TOPLEFT", well, "BOTTOMLEFT", 0, -12)
    p.logsNote = W.Text(box, F.small, C.muted)
    p.logsNote:SetPoint("LEFT", p.logs, "RIGHT", 12, 0)
    p.logsNote:SetWidth(LW - 140)
    p.logsNote:SetJustifyH("LEFT")
    if p.logsNote.SetWordWrap then p.logsNote:SetWordWrap(false) end

    -- ce qu'un rechargement fait à un jackpot lancé ici
    p.warn = Wrap(W.Text(box, F.small, C.orange))
    p.warn:SetPoint("TOPLEFT", p.logs, "BOTTOMLEFT", 0, -14)
    p.warn:SetWidth(LW)
    W.Label(p.warn, "Un jackpot est en cours : recharger l'interface le met en pause jusqu'à ce que tu rouvres la banque.")

    self:BuildAccess(p, outer)
    p:Hide()
    self.panel = p
end

-- ---------------------------------------------------------------------------
-- L'accès à l'addon : les rangs de la guilde, à cocher (2.14.0)
-- ---------------------------------------------------------------------------
-- Les rangs cochés voient l'addon, et leurs lectures comptent comme vérifiées : du chef jusqu'à un
-- rang (le réglage de la guilde, GBW.SetGuildTrust), et peuvent le changer. Cocher un rang coche ceux
-- du dessus, décocher décoche ceux du dessous. Le chef, et le rang de celui qui règle avec ceux du
-- dessus, ne se décochent pas : personne ne se retire l'accès à lui-même. Les rangs sans nom sont
-- numérotés comme /gbw trust (le chef au rang 0).
local function Box(parent)
    local b = CreateFrame("Frame", nil, parent)
    b:SetSize(16, 16)
    b.bg, b.edge = W.Panel(b, C.input, T.dore and W.DARK_EDGE or C.btnEdge, 4)
    b.check = T.Icon(b, "Check", W.Poli() and 10 or 14, C.accent, "OVERLAY")
    if b.check.Match then b.check:Match(16) end
    b.check:SetPoint("CENTER", 0, 0)
    return b
end

function Set:BuildAccess(p, box)
    local x0 = X + LW + X + 1 + X
    local div
    if W.Poli() then div = W.Sh.Line(box, C.line, nil, nil, true) else
    div = W.Line(box)
    div:SetWidth(1) end
    div:SetPoint("TOPLEFT", X + LW + X, -64)
    div:SetPoint("BOTTOMLEFT", X + LW + X, X)
    local al = Label(box, "Accès à l'addon")
    al:SetPoint("TOPLEFT", x0, -64)
    p.accessText = Wrap(W.Text(box, F.small, C.text))
    p.accessText:SetPoint("TOPLEFT", x0, -84)
    p.accessText:SetWidth(RW)
    W.Label(p.accessText, "Les rangs cochés voient la fenêtre de l'addon et tout l'historique, et peuvent changer ce réglage. Le changement vaut pour toute la guilde, tout de suite.")
    p.accessTip = Wrap(W.Text(box, F.small, T.dore and T.GOLD_DIM or C.accent))
    p.accessTip:SetPoint("TOPLEFT", p.accessText, "BOTTOMLEFT", 0, -8)
    p.accessTip:SetWidth(RW)
    W.Label(p.accessTip, "Conseil : seulement le chef et les officiers. Si tous les membres voient ce que les autres prennent, ça crée vite des histoires.")
    p.rows = {}
    p.accessBox, p.accessX = box, x0
    p.accessBy = Wrap(W.Text(box, F.small, C.muted))
    p.accessBy:SetWidth(RW)
end

local function Row(p, i)
    local row = p.rows[i]
    if row then return row end
    row = CreateFrame("Button", nil, p.accessBox)
    row:SetSize(RW, ROW_H)
    if W.Poli() then
        row.hl = W.Sh.Box(row, { r = 5, fill = C.hover }).fill
    else
        row.hl = W.Rect(row, C.hover, "BACKGROUND")
        row.hl:SetAllPoints()
    end
    row.hl:Hide()
    row.box = Box(row)
    row.box:SetPoint("LEFT", 4, 0)
    row.name = W.Text(row, F.body, C.text)
    row.name:SetPoint("LEFT", row.box, "RIGHT", 10, 0)
    row.name:SetJustifyH("LEFT")
    if row.name.SetWordWrap then row.name:SetWordWrap(false) end
    row.count = W.Text(row, F.small, C.muted)
    row.count:SetPoint("RIGHT", -6, 0)
    row.count:SetJustifyH("RIGHT")
    row:SetScript("OnEnter", function(self)
        if self.locked then
            W.Tip(self, self.locked, "ANCHOR_RIGHT")
        else
            self.hl:Show()
            self.box.edge:SetColor(T.dore and T.FRAME_GOLD or C.btnEdgeHot)
        end
    end)
    row:SetScript("OnLeave", function(self)
        self.hl:Hide()
        Set.PaintRow(self)
        W.Untip(self)
    end)
    row:SetScript("OnClick", function(self) if not self.locked then Set:Access(self.r, self.on) end end)
    p.rows[i] = row
    return row
end

function Set.PaintRow(row)
    local b, on = row.box, row.on
    if row.locked then
        W.Paint(b.bg, C.input)
        b.edge:SetColor(T.dore and W.DARK_EDGE or C.line)
        b.check:SetVertexColor(C.muted[1], C.muted[2], C.muted[3], 1)
        if on then b.check:Show() else b.check:Hide() end
        W.Color(row.name, C.text)
        return
    end
    local a = T.dore and T.GOLD or C.accent
    if not T.dore and W.Poli() then
        -- (thème Simple poli : cochée, la case dorée et sa coche sombre, comme celles du jackpot)
        W.Paint(b.bg, on and a or C.input)
        b.edge:SetColor(on and a or { 1, 1, 1, 0.22 })
        b.check:SetVertexColor(0.10, 0.08, 0.03, 1)
        if on then b.check:Show() else b.check:Hide() end
        W.Color(row.name, on and C.text or C.muted)
        return
    end
    W.Paint(b.bg, on and { a[1], a[2], a[3], 0.14 } or C.input)
    b.edge:SetColor(on and (T.dore and T.FRAME_GOLD or { a[1], a[2], a[3], 0.60 }) or (T.dore and W.DARK_EDGE or C.btnEdge))
    b.check:SetVertexColor(a[1], a[2], a[3], 1)
    if on then b.check:Show() else b.check:Hide() end
    W.Color(row.name, on and C.text or C.muted)
end

-- un clic sur un rang : coché, il est retiré avec ceux du dessous ; sinon il est ajouté avec ceux du
-- dessus (d'après la case telle qu'elle était montrée : un réglage arrivé entre-temps ne retourne pas le clic)
function Set:Access(r, on)
    local trust, mine = GBW.GuildTrust(GBW:GetGuild()), GBW.MyRank()
    if on == nil then on = r <= trust end
    local new = on and r - 1 or r
    if not mine or new < 0 or new == trust or new < mine then return end
    GBW.SetGuildTrust(new)
    self:Refresh()
end

function Set:RefreshAccess()
    local p = self.panel
    local guild = GBW:GetGuild()
    local trust, mine = GBW.GuildTrust(guild), GBW.MyRank()
    local can = GBW.CanSetTrust()
    local list = GBW.RankList()
    local y = -84 - (p.accessText:GetStringHeight() or 28) - 8 - (p.accessTip:GetStringHeight() or 28) - 12
    for i, it in ipairs(list) do
        local row = Row(p, i)
        row.r, row.on = it.r, it.r <= trust
        row.locked = nil
        if it.r == 0 then
            row.locked = { it.name or Tr("Chef de guilde"), "Le chef de guilde a toujours accès." }
        elseif not can or not mine then
            row.locked = { it.name or Tf("Rang %s", it.r), "Seuls les rangs cochés peuvent changer ce réglage." }
        elseif it.r == mine then
            row.locked = { it.name or Tf("Rang %s", it.r), "Ton rang : un rang au-dessus du tien peut te retirer l'accès, pas toi." }
        elseif it.r < mine then
            row.locked = { it.name or Tf("Rang %s", it.r), "Un rang au-dessus du tien : le décocher retirerait aussi le tien." }
        end
        row.name:SetText(it.name or Tf("Rang %s", it.r))
        row.count:SetText(W.Plural(it.count, "membre", "membres"))
        row.name:SetWidth(RW - 4 - 16 - 10 - (row.count:GetStringWidth() or 60) - 16)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", p.accessX, y)
        row:Show()
        Set.PaintRow(row)
        y = y - ROW_H
    end
    for i = #list + 1, #p.rows do p.rows[i]:Hide() end
    p.accessBy:ClearAllPoints()
    p.accessBy:SetPoint("TOPLEFT", p.accessX, y - 10)
    local s = guild and guild.trust
    if not (GuildBankWatchDB.settings and GuildBankWatchDB.settings.sync) then
        p.accessBy:SetText(Tr("Le partage avec la guilde est coupé : ce réglage ne partira qu'après /gbw sync on."))
        W.Color(p.accessBy, C.orange)
    elseif s then
        local by = s.by == GBW.Me() and Tr("toi") or GBW.Short(s.by or "?")
        p.accessBy:SetText(Tf("Réglé par %s le %s.", by, W.Date("%d/%m", s.t)))
        W.Color(p.accessBy, C.muted)
    else
        p.accessBy:SetText(Tr("Réglage par défaut : les trois premiers rangs."))
        W.Color(p.accessBy, C.muted)
    end
    return -(y - 10 - (p.accessBy:GetStringHeight() or 14)) + X
end

function Set:Refresh()
    local p = self.panel
    if not p then return end
    local cur = T.name
    self.pick = Valid(self.pick) or cur
    for key, c in pairs(p.langs) do c:SetOn(key == ns.Lang()) end
    for key, c in pairs(p.choices) do c:SetOn(key == self.pick) end
    if self.pick ~= cur then
        p.apply:Show()
        p.themeNote:SetText(Tr("Appliquer recharge l'interface, comme un /reload. La fenêtre revient ensuite."))
    else
        p.apply:Hide()
        p.themeNote:SetText(Tr("Le thème actuel. L'autre s'applique en rechargeant l'interface, comme un /reload."))
    end
    local s = Saved() or {}
    local at, now = s.logsAt, time()
    if type(at) == "number" and now - at >= 0 and now - at < Set.LOGS_SHOWN then
        p.logsNote:SetText(Tf("Logs créés à %s : le fichier est à jour.", W.Date("%H:%M", at)))
        W.Color(p.logsNote, C.green)
    else
        p.logsNote:SetText(Tr("Recharge l'interface, comme un /reload."))
        W.Color(p.logsNote, C.muted)
    end
    local warn = Set.JackpotRunning()
    if warn then p.warn:Show() else p.warn:Hide() end
    local wellH = math.max(30, math.floor((p.path:GetStringHeight() or 14) + 16.5))
    p.well:SetHeight(wellH)
    local left = 208 + DY + wellH + 12 + 26 + (warn and 14 + (p.warn:GetStringHeight() or 14) or 0) + X
    local right = self:RefreshAccess()
    p.box:SetHeight(math.max(left, right))
end

function Set:Open()
    if not self.panel then return end
    W.CloseMenu()
    if ns.UI and ns.UI.CloseExport then ns.UI:CloseExport() end
    self.pick = T.name
    self.panel:Show()
    self:Refresh()
end

function Set:Close() if self.panel then self.panel:Hide() end end
function Set:IsShown() return self.panel ~= nil and self.panel:IsShown() end
function Set:Toggle() if self:IsShown() then self:Close() else self:Open() end end

-- la langue : tout de suite, sans recharger (ns.SetLang relit la fenêtre ; ce panneau se refait par le
-- crochet plus bas)
function Set:Lang(key)
    if key == ns.Lang() then return end
    ns.SetLang(key)
end

-- (le thème déjà à l'écran : gardé tel quel, sans recharger ; utile si le Doré n'a pas pu s'ouvrir
-- et que la fenêtre a repris le Simple)
function Set:Pick(key)
    key = Valid(key)
    if not key then return end
    self.pick = key
    local s = Saved()
    if s and key == T.name then s.theme = key end
    self:Refresh()
end

-- le thème choisi, gardé dans la sauvegarde, puis le rechargement ; la fenêtre revient sur sa vue
function Set:Apply()
    local s, pick = Saved(), Valid(self.pick)
    if not s or not pick or pick == T.name then return end
    s.theme = pick
    s.reopen = { t = time(), view = ViewNow() }
    ReloadUI()
end

local function Client()
    if not GetBuildInfo then return nil end
    local ok, v, b, _, toc = pcall(GetBuildInfo)
    if not ok then return nil end
    return tostring(v) .. " (" .. tostring(b) .. ", " .. tostring(toc) .. ")"
end

-- les logs : le rechargement écrit la sauvegarde sur le disque ; le panneau revient le dire. La
-- sauvegarde garde aussi la version de l'addon et du jeu (rien sur le PC ni sur les dossiers).
function Set:Logs()
    local s = Saved()
    if not s then return end
    local now = time()
    s.logsAt = now
    s.reopen = { t = now, view = ViewNow(), settings = true }
    GuildBankWatchDB.logInfo = { t = now, version = GBW.VERSION, client = Client(), theme = T.name }
    ReloadUI()
end

-- au changement de langue, les textes de ce panneau qui changent avec son état
ns.OnLang(function() if Set:IsShown() then Set:Refresh() end end)

ns.AddEN({
    ["Réglages"] = "Settings",
    ["La langue, le thème de la fenêtre, les logs et qui voit l'addon."] = "Language, window theme, logs and who can see the addon.",
    ["Langue"] = "Language",
    -- (chaque langue écrite dans la sienne)
    ["Français"] = "Français",
    ["English"] = "English",
    ["Thème de la fenêtre"] = "Window theme",
    ["Simple"] = "Simple",
    ["Doré"] = "Gold",
    ["Appliquer"] = "Apply",
    ["Appliquer recharge l'interface, comme un /reload. La fenêtre revient ensuite."] =
        "Apply reloads your UI, like /reload. The window opens again right after.",
    ["Le thème actuel. L'autre s'applique en rechargeant l'interface, comme un /reload."] =
        "Your current theme. Switching reloads your UI, like /reload.",
    ["Logs"] = "Logs",
    ["En cas de problème, clique sur Créer les logs, puis envoie ce fichier avec ton message :"] =
        "If something goes wrong, click Create logs, then send this file along with your report:",
    ["World of Warcraft > _forever_ > WTF > Account > ton compte > SavedVariables > GuildBankWatch.lua"] =
        "World of Warcraft > _forever_ > WTF > Account > your account > SavedVariables > GuildBankWatch.lua",
    ["Créer les logs"] = "Create logs",
    ["Logs créés à %s : le fichier est à jour."] = "Logs created at %s: the file is up to date.",
    ["Recharge l'interface, comme un /reload."] = "Reloads your UI, like /reload.",
    ["Un jackpot est en cours : recharger l'interface le met en pause jusqu'à ce que tu rouvres la banque."] =
        "A jackpot is running: reloading your UI pauses it until you open the bank again.",
    ["Accès à l'addon"] = "Addon access",
    ["Les rangs cochés voient la fenêtre de l'addon et tout l'historique, et peuvent changer ce réglage. Le changement vaut pour toute la guilde, tout de suite."] =
        "Checked ranks can see the addon window and the whole history, and can change this setting. Changes apply to the whole guild right away.",
    ["Conseil : seulement le chef et les officiers. Si tous les membres voient ce que les autres prennent, ça crée vite des histoires."] =
        "Tip: only the Guild Master and officers. If every member can see what the others take, it quickly leads to drama.",
    ["Chef de guilde"] = "Guild Master",
    ["Rang %s"] = "Rank %s",
    ["Le chef de guilde a toujours accès."] = "The Guild Master always has access.",
    ["Seuls les rangs cochés peuvent changer ce réglage."] = "Only checked ranks can change this setting.",
    ["Ton rang : un rang au-dessus du tien peut te retirer l'accès, pas toi."] =
        "Your rank: a rank above yours can remove your access, you can't.",
    ["Un rang au-dessus du tien : le décocher retirerait aussi le tien."] =
        "A rank above yours: unchecking it would remove yours too.",
    ["membre"] = "member",
    ["membres"] = "members",
    ["Le partage avec la guilde est coupé : ce réglage ne partira qu'après /gbw sync on."] =
        "Sharing with the guild is off: this setting will only go out after /gbw sync on.",
    ["toi"] = "you",
    ["Réglé par %s le %s."] = "Set by %s on %s.",
    ["Réglage par défaut : les trois premiers rangs."] = "Default setting: the top three ranks.",
})
