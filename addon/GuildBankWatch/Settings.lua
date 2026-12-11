-- Guild Bank Watch - Réglages (2.12.0, la langue en 2.13.0)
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
    b.tip = { "Réglages", "La langue, le thème de la fenêtre et les logs." }
    self.button = b
    return b
end

local BOX_W, X = 600, 20
local BOX_H = 372        -- (406 avec l'avertissement du jackpot)
local DY = 76            -- la langue, au-dessus du thème

function Set:Build(f)
    local p = CreateFrame("Frame", nil, f)
    p:SetAllPoints()
    p:SetFrameLevel((f:GetFrameLevel() or 1) + 60)
    p:EnableMouse(true)
    p:EnableMouseWheel(true)                       -- (la molette ne fait pas défiler la liste dessous)
    p:SetScript("OnMouseWheel", function() end)
    if T.dore then T.Round(p, 0, 6, "BACKGROUND"):SetColor({ 0, 0, 0, 0.72 }) else
        p.veil = W.Rect(p, { 0, 0, 0, 0.72 }, "BACKGROUND")
        p.veil:SetAllPoints()
    end
    local box = CreateFrame("Frame", nil, p)
    box:SetSize(BOX_W, BOX_H)
    box:SetPoint("CENTER", 0, 0)
    box:EnableMouse(true)
    if T.dore then T.CardBox(box) else
        box.bg = W.Rect(box, C.panel)
        box.bg:SetAllPoints()
        box.edge = W.Border(box, C.cardEdge)
    end
    p.box = box

    local title = W.Text(box, T.dore and F.card or F.head, C.accent)
    title:SetPoint("TOPLEFT", X, -18)
    W.Label(title, "Réglages")
    p.close = W.Button(box, "×", function() Set:Close() end, { w = 30, h = 30, bg = false, font = F.title, color = C.muted })
    p.close:SetPoint("TOPRIGHT", -6, -8)
    local line1 = W.Line(box)
    line1:SetPoint("TOPLEFT", X, -48)
    line1:SetPoint("TOPRIGHT", -X, -48)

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
    well.bg = W.Rect(well, C.input)
    well.bg:SetAllPoints()
    well.edge = W.Border(well, T.dore and T.WELL_EDGE or C.line)
    p.path = W.Text(well, F.small, T.dore and T.GOLD or C.accent)
    p.path:SetPoint("LEFT", 10, 0)
    p.path:SetPoint("RIGHT", -10, 0)
    if p.path.SetWordWrap then p.path:SetWordWrap(false) end
    W.Label(p.path, Set.PATH)
    p.logs = W.Button(box, "Créer les logs", function() Set:Logs() end,
        { h = T.dore and 28 or 26, font = T.dore and F.card or F.body, pad = 36 })
    p.logs:SetPoint("TOPLEFT", X, -250 - DY)
    p.logsNote = W.Text(box, F.small, C.muted)
    p.logsNote:SetPoint("LEFT", p.logs, "RIGHT", 12, 0)
    p.logsNote:SetWidth(BOX_W - 2 * X - 200)
    p.logsNote:SetJustifyH("LEFT")
    if p.logsNote.SetWordWrap then p.logsNote:SetWordWrap(false) end

    -- ce qu'un rechargement fait à un jackpot lancé ici
    p.warn = Wrap(W.Text(box, F.small, C.orange))
    p.warn:SetPoint("TOPLEFT", X, -292 - DY)
    p.warn:SetPoint("TOPRIGHT", -X, -292 - DY)
    W.Label(p.warn, "Un jackpot est en cours : recharger l'interface le met en pause jusqu'à ce que tu rouvres la banque.")

    p:Hide()
    self.panel = p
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
    p.box:SetHeight(warn and BOX_H + 34 or BOX_H)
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
    ["La langue, le thème de la fenêtre et les logs."] = "Language, window theme and logs.",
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
})
