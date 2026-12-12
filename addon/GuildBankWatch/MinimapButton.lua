-- Guild Bank Watch - le bouton de la minicarte (2.6.1, demandé par la guilde)
--
-- Un bouton rond au bord de la minicarte, avec le logo du lanceur : un clic ouvre ou ferme la
-- fenêtre, comme /gbw. Seuls ceux qui voient l'addon (les rangs qui y ont accès) l'ont ; un membre
-- n'a rien. La première fois, il se pose à une place libre du bord, en évitant les boutons du jeu
-- et des autres addons ; on le glisse ensuite tout autour de la carte, et sa place est gardée (pour
-- tous les personnages du compte). /gbw bouton le cache ou le remet.
-- Une fois montré, il n'est plus touché tant que rien ne change : un addon qui range les boutons de
-- la minicarte peut le prendre (MinimapButtonButton le reconnaît à son nom).
--
-- Les barres de LibDataBroker (2.15.0 : Titan Panel, Bazooka...) : l'addon s'y propose
-- aussi, à part du bouton, si l'une d'elles est là. Rien n'est embarqué : LibDataBroker ne vient
-- que d'un autre addon, et sans lui rien ne change.

local ADDON, ns = ...
local GBW = ns.GBW
local MEDIA = "Interface\\AddOns\\" .. ADDON .. "\\Media\\"
local MB = {}
ns.MB = MB

local SIZE = 32           -- le bouton, de la taille de ceux des autres addons
local GAP = 5             -- son centre, au-delà du bord de la carte (comme les autres boutons d'addons)
local START = 225         -- la place préférée, en bas à gauche (degrés : 0 à droite, 90 en haut)
local STEP = 10           -- les places essayées autour de la carte, de 10 en 10 degrés
local WAIT = 3            -- secondes après la connexion : les autres addons ont posé leurs boutons
local GREEN = { 0.31, 0.88, 0.31 }
local atan2 = math.atan2 or math.atan        -- (Lua 5.3 : math.atan prend deux nombres)
-- les icônes du jeu au bord de la carte qui n'apparaissent que de temps en temps (courrier, file
-- d'attente...) : leur place est comptée même cachées, selon le client
local RIM = { "MiniMapMailFrame", "MiniMapBattlefieldFrame", "MiniMapLFGFrame", "MiniMapTracking",
    "MiniMapTrackingFrame", "MiniMapWorldMapButton", "MinimapZoomIn", "MinimapZoomOut", "GameTimeFrame",
    "TimeManagerClockButton", "QueueStatusMinimapButton", "ExpansionLandingPageMinimapButton",
    "GarrisonLandingPageMinimapButton" }

local button, icon, ready, dragging, moved, shown

-- les réglages du bouton, créés seulement pour qui en a un
local function Settings(create)
    local s = GuildBankWatchDB and GuildBankWatchDB.settings
    if not s then return nil end
    if type(s.minimap) ~= "table" then
        if not create then return nil end
        s.minimap = {}
    end
    return s.minimap
end

-- les formes de minicarte que donnent certains addons (GetMinimapShape) : quels quarts sont ronds,
-- en haut à droite, en haut à gauche, en bas à gauche, en bas à droite (sans réponse : ronde)
local SHAPES = {
    ROUND = { true, true, true, true },
    SQUARE = { false, false, false, false },
    ["CORNER-TOPRIGHT"] = { true, false, false, false },
    ["CORNER-TOPLEFT"] = { false, true, false, false },
    ["CORNER-BOTTOMLEFT"] = { false, false, true, false },
    ["CORNER-BOTTOMRIGHT"] = { false, false, false, true },
    ["SIDE-TOP"] = { true, true, false, false },
    ["SIDE-LEFT"] = { false, true, true, false },
    ["SIDE-BOTTOM"] = { false, false, true, true },
    ["SIDE-RIGHT"] = { true, false, false, true },
    ["TRICORNER-TOPRIGHT"] = { true, true, false, true },
    ["TRICORNER-TOPLEFT"] = { true, true, true, false },
    ["TRICORNER-BOTTOMLEFT"] = { false, true, true, true },
    ["TRICORNER-BOTTOMRIGHT"] = { true, false, true, true },
}

-- le centre du bouton par rapport à celui de la carte, pour un angle : sur le cercle autour d'un
-- quart rond, le long du bord droit autour d'un quart carré
local function Offset(angle)
    local a = math.rad(angle)
    local x, y = math.cos(a), math.sin(a)
    local w = Minimap:GetWidth() / 2 + GAP
    local h = Minimap:GetHeight() / 2 + GAP
    local shape = SHAPES[type(GetMinimapShape) == "function" and GetMinimapShape() or "ROUND"] or SHAPES.ROUND
    local q = (y >= 0) and (x >= 0 and 1 or 2) or (x < 0 and 3 or 4)
    if shape[q] then return x * w, y * h end
    local dw, dh = math.sqrt(2) * w - GAP, math.sqrt(2) * h - GAP
    return math.max(-w, math.min(x * dw, w)), math.max(-h, math.min(y * dh, h))
end

local function Place(angle)
    local x, y = Offset(angle)
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", x, y)
    MB.x, MB.y = x, y
end

-- ce qui occupe déjà le tour de la carte, en coordonnées de la carte depuis son centre : les petits
-- cadres visibles posés sur elle (boutons du jeu et des autres addons) et les icônes du jeu qui ne se
-- montrent que de temps en temps ; pas ce qui est sur la carte elle-même (les repères de quêtes et
-- de récolte des autres addons, qui bougent)
local function Taken()
    local cx, cy = Minimap:GetCenter()
    local out, seen = {}, {}
    if not cx then return out end
    local scale = Minimap:GetEffectiveScale()
    local inside = math.min(Minimap:GetWidth(), Minimap:GetHeight()) / 2 - 4
    local function add(f, always)
        if not f or seen[f] or f == button or f == Minimap or not f.GetCenter then return end
        seen[f] = true
        if not always and not f:IsVisible() then return end
        local x, y = f:GetCenter()
        if not x or not y then return end
        local k = f:GetEffectiveScale() / scale
        local w, h = f:GetWidth() * k, f:GetHeight() * k
        if w <= 4 or h <= 4 or w > 60 or h > 60 then return end
        x, y = x * k - cx, y * k - cy
        if x * x + y * y < inside * inside then return end
        out[#out + 1] = { x = x, y = y, r = math.max(w, h) / 2 }
    end
    for _, name in ipairs(RIM) do add(_G[name], true) end
    for _, parent in ipairs({ Minimap, MinimapBackdrop or false, MinimapCluster or false }) do
        if parent and parent.GetChildren then
            for _, f in ipairs({ parent:GetChildren() }) do add(f, false) end
        end
    end
    return out
end

-- la première place libre, en partant d'en bas à gauche et en s'en écartant de part et d'autre
-- (un pixel au moins entre deux boutons) ; tout est pris : en bas à gauche
function MB.FreeAngle()
    local taken = Taken()
    for i = 0, 360 / STEP - 1 do
        local a = (START + math.ceil(i / 2) * STEP * (i % 2 == 1 and 1 or -1)) % 360
        local x, y = Offset(a)
        local free = true
        for _, t in ipairs(taken) do
            local dx, dy, room = x - t.x, y - t.y, t.r + SIZE / 2 + 1
            if dx * dx + dy * dy < room * room then free = false; break end
        end
        if free then return a end
    end
    return START
end

-- l'angle du curseur autour du centre de la carte
local function CursorAngle()
    local mx, my = Minimap:GetCenter()
    local px, py = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    return math.deg(atan2(py / scale - my, px / scale - mx)) % 360
end

local function Follow()
    local m = Settings(true)
    m.angle = CursorAngle()
    Place(m.angle)
end

local function Tooltip(self)
    if dragging then return end
    -- l'infobulle du côté de l'écran où il y a la place (le bouton est à droite le plus souvent)
    local x = self:GetCenter()
    local right = false
    if x and UIParent then
        right = x * self:GetEffectiveScale() / UIParent:GetEffectiveScale() < UIParent:GetWidth() / 2
    end
    GameTooltip:SetOwner(self, right and "ANCHOR_RIGHT" or "ANCHOR_LEFT")
    GameTooltip:AddLine("Guild Bank Watch", 1, 1, 1)
    GameTooltip:AddLine(ns.Tr("Clic : ouvrir ou fermer la fenêtre"), GREEN[1], GREEN[2], GREEN[3])
    GameTooltip:AddLine(ns.Tr("Glisser : déplacer le bouton autour de la carte"), GREEN[1], GREEN[2], GREEN[3])
    GameTooltip:AddLine(ns.Tr("/gbw bouton : le cacher"), 0.62, 0.62, 0.62)
    if GBW.UpdateWaiting() then
        GameTooltip:AddLine(ns.Tr("Nouvelle mise à jour : quitte le jeu et passe par le lanceur ou CurseForge."), 1, 0.36, 0.32, true)
    end
    GameTooltip:Show()
end

-- L'addon dans les barres de LibDataBroker, proposé une fois à qui le voit (caché ou non, son bouton
-- de la minicarte n'y change rien). Un objet de LibDataBroker ne se retire pas : chez qui perd
-- l'accès pendant la partie, il reste jusqu'au /reload et son clic n'ouvre plus rien.
local broker
local function Broker()
    if broker ~= nil or type(LibStub) ~= "table" or not LibStub.GetLibrary then return end
    local ldb = LibStub:GetLibrary("LibDataBroker-1.1", true)
    if not ldb or not ldb.NewDataObject then return end
    -- protégé : une bibliothèque d'un autre addon qui planterait ne doit pas empêcher le bouton
    local ok, obj = pcall(ldb.NewDataObject, ldb, "GuildBankWatch", {
        type = "launcher",
        label = "Guild Bank Watch",
        icon = MEDIA .. "Logo",
        OnClick = function(_, mouse)
            -- le clic gauche seul, comme le bouton (le clic droit est souvent le menu de la barre)
            if mouse and mouse ~= "LeftButton" then return end
            if GBW.Viewer() and ns.UI and ns.UI.Toggle then ns.UI:Toggle() end
        end,
        OnTooltipShow = function(tip)
            if not tip or not tip.AddLine then return end
            tip:AddLine("Guild Bank Watch", 1, 1, 1)
            tip:AddLine(ns.Tr("Clic : ouvrir ou fermer la fenêtre"), GREEN[1], GREEN[2], GREEN[3])
            if GBW.Viewer() and GBW.UpdateWaiting() then
                tip:AddLine(ns.Tr("Nouvelle mise à jour : quitte le jeu et passe par le lanceur ou CurseForge."), 1, 0.36, 0.32, true)
            end
        end,
    })
    broker = ok and obj or false     -- (un objet du même nom déjà là, ou une erreur : on ne redemande pas)
end

-- enfoncé : le logo se resserre d'un pixel
local function Press(down)
    local d = down and 1 or 0
    icon:ClearAllPoints()
    icon:SetPoint("TOPLEFT", button, "TOPLEFT", d, -d)
    icon:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -d, d)
end

-- la fin d'un glisser (aussi quand le bouton disparaît pendant qu'on le glisse)
local function StopDrag(self)
    self:SetScript("OnUpdate", nil)
    dragging = false
    self:UnlockHighlight()
    Press(false)
end

local function Make()
    button = CreateFrame("Button", "GuildBankWatchMinimapButton", Minimap)
    button:SetSize(SIZE, SIZE)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(8)
    if button.SetFixedFrameStrata then button:SetFixedFrameStrata(true) end
    if button.SetFixedFrameLevel then button:SetFixedFrameLevel(true) end
    button:RegisterForClicks("LeftButtonUp")
    button:RegisterForDrag("LeftButton")
    icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(MEDIA .. "Logo")
    Press(false)
    -- au survol, un halo doré autour du logo
    local glow = button:CreateTexture(nil, "HIGHLIGHT")
    glow:SetTexture(MEDIA .. "Glow")
    glow:SetSize(SIZE * 1.75, SIZE * 1.75)
    glow:SetPoint("CENTER", button, "CENTER", 0, 0)
    glow:SetBlendMode("ADD")
    glow:SetVertexColor(1, 0.8, 0.4, 0.55)

    button:SetScript("OnMouseDown", function() moved = false; Press(true) end)
    button:SetScript("OnMouseUp", function() Press(false) end)
    button:SetScript("OnClick", function()
        if moved then return end            -- (un glisser n'ouvre rien)
        if ns.UI and ns.UI.Toggle then ns.UI:Toggle() end
    end)
    button:SetScript("OnDragStart", function(self)
        moved = true
        if self:GetParent() ~= Minimap then return end      -- (pris par un addon qui range les boutons)
        dragging = true
        GameTooltip:Hide()
        self:LockHighlight()
        self:SetScript("OnUpdate", Follow)
    end)
    button:SetScript("OnDragStop", function(self)
        if not dragging then return end
        StopDrag(self)
        Follow()
    end)
    button:SetScript("OnHide", function(self) if dragging then StopDrag(self) end end)
    button:SetScript("OnEnter", Tooltip)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- la mise à jour qui attend (2.16.0) : le point rouge qui clignote, en haut à droite du logo
    if ns.T and ns.T.RedDot then
        local mark = CreateFrame("Frame", nil, button)
        mark:SetSize(14, 14)
        mark:SetPoint("TOPRIGHT", button, "TOPRIGHT", 2, 2)
        mark:SetFrameLevel(button:GetFrameLevel() + 2)
        mark.red = ns.T.RedDot(mark, 8)
        mark.red.ring:SetPoint("CENTER", mark, "CENTER", 0, 0)
        mark:SetScript("OnUpdate", function(self) self.red.Beat(GetTime()) end)
        mark:Hide()
        button.mark = mark
    end
    MB.button = button
end

-- le point rouge montré ou caché (Core.lua, GBW.UpdateChanged ; et quand le bouton paraît)
function MB.ShowUpdate()
    if not button or not button.mark then return end
    if GBW.Viewer() and GBW.UpdateWaiting() then button.mark:Show() else button.mark:Hide() end
end

-- montré à qui voit l'addon et ne l'a pas caché. Relu à la connexion, quand le rang, la guilde ou
-- les rangs de confiance changent, et par /gbw bouton ; seul un changement de décision le touche
-- (un addon qui range les boutons de la minicarte le garde là où il l'a mis)
function MB.Update()
    if not ready or not Minimap then return end
    if GBW.Viewer() then Broker() end
    local m = Settings(false)
    if not GBW.Viewer() or (m and m.hide) then
        if button and shown then button:Hide() end
        shown = false
        return
    end
    if shown then return end
    m = Settings(true)
    if not button then Make() end
    if type(m.angle) ~= "number" then m.angle = MB.FreeAngle() end
    if button:GetParent() == Minimap then Place(m.angle) end
    MB.ShowUpdate()
    button:Show()
    shown = true
end

-- /gbw bouton : caché ou remis ; rend true s'il est caché, nil sans minicarte
function MB.Toggle()
    if not Minimap then return nil end
    local m = Settings(true)
    m.hide = (not m.hide) or nil
    ready = true
    MB.Update()
    return m.hide == true
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("GUILD_ROSTER_UPDATE")
pcall(events.RegisterEvent, events, "PLAYER_GUILD_UPDATE")
events:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        C_Timer.After(WAIT, function() ready = true; MB.Update() end)
    else
        MB.Update()
        -- sorti de la guilde : la fenêtre ouverte se ferme aussi
        if event == "PLAYER_GUILD_UPDATE" and ns.UI and ns.UI.Refresh then ns.UI:Refresh() end
    end
end)

ns.AddEN({
    ["Clic : ouvrir ou fermer la fenêtre"] = "Click: open or close the window",
    ["Nouvelle mise à jour : quitte le jeu et passe par le lanceur ou CurseForge."] =
        "Update available: quit the game and use the launcher or CurseForge.",
    ["Glisser : déplacer le bouton autour de la carte"] = "Drag: move the button around the minimap",
    ["/gbw bouton : le cacher"] = "/gbw button: hide it",
})
