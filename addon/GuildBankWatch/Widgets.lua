-- Guild Bank Watch - Briques de l'interface
--
-- Tout est dessiné avec des aplats de couleur et nos propres polices : aucun modèle
-- d'interface Blizzard (ils changent d'une version du jeu à l'autre).
-- La liste ne crée que les lignes visibles : 100 000 lignes défilent comme 20.

local ADDON, ns = ...
local W = {}
ns.W = W

local C = {
    bg     = { 0.051, 0.059, 0.074, 0.97 },
    bar    = { 0.071, 0.080, 0.098, 1 },
    panel  = { 0.090, 0.100, 0.122, 1 },
    input  = { 0.035, 0.040, 0.052, 1 },
    btn    = { 1, 1, 1, 0.055 },
    zebra  = { 1, 1, 1, 0.022 },
    hover  = { 1, 1, 1, 0.065 },
    line   = { 1, 1, 1, 0.075 },
    text   = { 0.91, 0.92, 0.94, 1 },
    muted  = { 0.58, 0.61, 0.67, 1 },
    faint  = { 0.40, 0.43, 0.49, 1 },
    accent = { 0.87, 0.71, 0.38, 1 },
    green  = { 0.42, 0.80, 0.55, 1 },
    red    = { 0.94, 0.44, 0.44, 1 },
    orange = { 0.97, 0.64, 0.32, 1 },
    blue   = { 0.50, 0.69, 0.96, 1 },
    -- les couleurs que le thème Doré change (dans le thème Simple, celles de toujours)
    repair = { 0.97, 0.64, 0.32, 1 },     -- l'action Réparation
    tabBuy = { 0.50, 0.69, 0.96, 1 },     -- l'action Achat d'onglet
    edge   = { 1, 1, 1, 0.075 },          -- le bord de la recherche
    focus  = { 0.87, 0.71, 0.38, 0.55 },  -- le bord de la recherche quand on y tape
    track  = { 1, 1, 1, 0.03 },           -- la barre de défilement
    thumb  = { 1, 1, 1, 0.16 },
    menuEdge = { 1, 1, 1, 0.12 },
}
W.C = C

-- ---------------------------------------------------------------------------
-- Polices
-- ---------------------------------------------------------------------------
local LATIN = { enUS = true, enGB = true, frFR = true, deDE = true, esES = true, esMX = true,
    itIT = true, ptBR = true }
local locale = GetLocale and GetLocale() or "enUS"
local HEAD = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
local BODY = LATIN[locale] and "Fonts\\ARIALN.TTF" or HEAD
W.HEAD, W.BODY = HEAD, BODY

local function MakeFont(name, path, size)
    local f = CreateFont(name)
    f:SetFont(path, size, "")
    f:SetShadowOffset(1, -1)
    f:SetShadowColor(0, 0, 0, 0.75)
    return f
end

W.F = {
    body  = MakeFont("GBWFontBody", BODY, 13),
    small = MakeFont("GBWFontSmall", BODY, 11),
    tiny  = MakeFont("GBWFontTiny", BODY, 10),
    num   = MakeFont("GBWFontNum", BODY, 20),
    head  = MakeFont("GBWFontHead", HEAD, 12),
    title = MakeFont("GBWFontTitle", HEAD, 16),
    name  = MakeFont("GBWFontName", HEAD, 18),
    -- celles du thème Doré seulement (onglets du bas, titres et chiffres des cartes)
    tab   = MakeFont("GBWFontTab", HEAD, 14),
    label = MakeFont("GBWFontLabel", HEAD, 12),
    card  = MakeFont("GBWFontCard", HEAD, 15),
    mid   = MakeFont("GBWFontMid", BODY, 15),
}
local F = W.F

-- ---------------------------------------------------------------------------
-- Formes de base
-- ---------------------------------------------------------------------------
function W.Rect(parent, c, layer, sub)
    local t = parent:CreateTexture(nil, layer or "BACKGROUND", nil, sub)
    t:SetColorTexture(c[1], c[2], c[3], c[4] or 1)
    return t
end

function W.Paint(tex, c)
    tex:SetColorTexture(c[1], c[2], c[3], c[4] or 1)
end

function W.Border(f, c, layer)
    local b = {}
    local function edge(p1, p2, w, h)
        local t = W.Rect(f, c, layer or "BORDER")
        t:SetPoint(p1); t:SetPoint(p2)
        if w then t:SetWidth(w) else t:SetHeight(h) end
        b[#b + 1] = t
    end
    edge("TOPLEFT", "TOPRIGHT", nil, 1)
    edge("BOTTOMLEFT", "BOTTOMRIGHT", nil, 1)
    edge("TOPLEFT", "BOTTOMLEFT", 1, nil)
    edge("TOPRIGHT", "BOTTOMRIGHT", 1, nil)
    function b:SetColor(col) for i = 1, 4 do W.Paint(self[i], col) end end
    return b
end

function W.Line(parent, c, layer)
    local t = W.Rect(parent, c or C.line, layer or "BORDER")
    t:SetHeight(1)
    return t
end

function W.Text(parent, font, c, justify, layer)
    local fs = parent:CreateFontString(nil, layer or "OVERLAY")
    fs:SetFontObject(font or F.body)
    if c then fs:SetTextColor(c[1], c[2], c[3], c[4] or 1) end
    fs:SetJustifyH(justify or "LEFT")
    fs:SetWordWrap(false)
    return fs
end

function W.Color(fs, c)
    fs:SetTextColor(c[1], c[2], c[3], c[4] or 1)
end

function W.Hex(c)
    return string.format("|cff%02x%02x%02x", math.floor(c[1] * 255), math.floor(c[2] * 255), math.floor(c[3] * 255))
end

-- En majuscules, lettres accentuées comprises (string.upper ne connaît que les lettres sans accent :
-- « déposé » donnait « DéPOSé »).
function W.Upper(s)
    s = s:upper()
    s = s:gsub("\195([\160-\190])", function(b)
        local n = b:byte()
        if n ~= 183 then return "\195" .. string.char(n - 32) end   -- 183 : le signe de division
    end)
    return (s:gsub("\197\147", "\197\146"))
end

-- ---------------------------------------------------------------------------
-- Infobulle
-- ---------------------------------------------------------------------------
function W.Tip(owner, lines, anchor)
    if not GameTooltip then return end
    GameTooltip:SetOwner(owner, anchor or "ANCHOR_RIGHT")
    if type(lines) == "function" then
        lines(GameTooltip)
    else
        GameTooltip:SetText(lines[1], 1, 1, 1)
        for i = 2, #lines do GameTooltip:AddLine(lines[i], 0.80, 0.82, 0.86, true) end
    end
    GameTooltip:Show()
end

function W.Untip(owner)
    if GameTooltip and (not GameTooltip.IsOwned or GameTooltip:IsOwned(owner)) then GameTooltip:Hide() end
end

-- ---------------------------------------------------------------------------
-- Boutons
-- ---------------------------------------------------------------------------
-- opts : w, h, font, color, bg (couleur du fond, false = aucun), pad, tip, red (le bouton rouge du
-- thème Doré), chevron ("down" après le texte, "left" avant lui ; thème Doré)
-- Dans le thème Doré, un bouton avec fond est sombre et bordé, son bord doré au survol.
function W.Button(parent, label, onClick, opts)
    opts = opts or {}
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(opts.h or 24)
    local style = W.dore and opts.bg ~= false and (opts.red and "red" or "dark") or nil
    if style == "dark" then
        b.bg = W.Rect(b, W.DARK_TOP)
        b.bg:SetAllPoints()
        ns.T.Shade(b.bg, W.DARK_TOP, W.DARK_BOTTOM)
        b.edge = W.Border(b, W.DARK_EDGE)
    elseif style == "red" then
        b.bg = W.Rect(b, W.RED_TOP)
        b.bg:SetAllPoints()
        ns.T.Shade(b.bg, W.RED_TOP, W.RED_BOTTOM)
        b.edge = W.Border(b, W.RED_EDGE)
        b.outer = ns.T.Ring(b, { 0, 0, 0, 1 }, 1)
    elseif opts.bg ~= false then
        b.bg = W.Rect(b, opts.bg or C.btn)
        b.bg:SetAllPoints()
    end
    b.hl = W.Rect(b, C.hover, "ARTWORK")
    b.hl:SetAllPoints()
    b.hl:Hide()
    b.label = W.Text(b, opts.font or (style == "red" and F.head) or F.body,
        opts.color or (style == "red" and W.GOLD) or (style == "dark" and W.DARK_TEXT) or C.text, "CENTER")
    b.label:SetPoint("CENTER", 0, 0)
    b.pad, b.fixed, b.tip, b.style = opts.pad or (style and 24) or 22, opts.w, opts.tip, style
    if style and opts.chevron then ns.T.Chevron(b, opts.chevron) end
    b:SetScript("OnEnter", function(self)
        if self.style == "dark" then self.edge:SetColor(W.DARK_EDGE_HOT)
        elseif self.style == "red" then ns.T.Shade(self.bg, W.RED_HOT_TOP, W.RED_HOT_BOTTOM)
        else self.hl:Show() end
        if self.tip then W.Tip(self, self.tip, "ANCHOR_BOTTOM") end
    end)
    b:SetScript("OnLeave", function(self)
        if self.style == "dark" then self.edge:SetColor(self.on and ns.T.FRAME_GOLD or W.DARK_EDGE)
        elseif self.style == "red" then ns.T.Shade(self.bg, W.RED_TOP, W.RED_BOTTOM)
        else self.hl:Hide() end
        W.Untip(self)
    end)
    b:SetScript("OnClick", function(self, button) if onClick then onClick(self, button) end end)
    function b:SetLabel(text)
        self.label:SetText(text)
        if not self.fixed then self:SetWidth(math.floor((self.label:GetStringWidth() or 40) + self.pad)) end
    end
    b:SetLabel(label or "")
    if opts.w then b:SetWidth(opts.w) end
    return b
end

-- Un choix qu'on allume et qu'on éteint (Valider, Surveiller, Liste blanche) : allumé, il est doré
-- (thème Doré : bord et texte ; thème Simple : fond doré léger et texte doré).
function W.Choice(parent, label, onClick, opts)
    local b = W.Button(parent, label, onClick, opts)
    function b:SetOn(on)
        self.on = on
        if self.style == "dark" then
            self.edge:SetColor(on and ns.T.FRAME_GOLD or W.DARK_EDGE)
            W.Color(self.label, on and W.GOLD or W.DARK_TEXT)
        else
            W.Paint(self.bg, on and { C.accent[1], C.accent[2], C.accent[3], 0.16 } or C.btn)
            W.Color(self.label, on and C.accent or C.text)
        end
    end
    b:SetOn(false)
    return b
end

-- pastille de filtre : active = fond doré léger et texte doré
function W.Chip(parent, label, onClick)
    local b = W.Button(parent, label, onClick, { h = 22, font = F.small, color = C.muted, pad = 18 })
    function b:SetActive(on)
        self.active = on
        if on then
            W.Paint(self.bg, { C.accent[1], C.accent[2], C.accent[3], 0.16 })
            W.Color(self.label, C.accent)
        else
            W.Paint(self.bg, C.btn)
            W.Color(self.label, C.muted)
        end
    end
    b:SetActive(false)
    return b
end

-- onglet de navigation, souligné quand il est actif ; red : son texte en rouge (l'onglet des gualeux)
function W.NavTab(parent, label, onClick, red)
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(34)
    b.ink = red and { off = { C.red[1], C.red[2], C.red[3], 0.85 }, on = C.red } or { off = C.muted, on = C.text }
    b.label = W.Text(b, F.head, b.ink.off, "CENTER")
    b.label:SetPoint("CENTER", 0, 0)
    b.line = W.Rect(b, C.accent, "ARTWORK")
    b.line:SetPoint("BOTTOMLEFT", 8, 0)
    b.line:SetPoint("BOTTOMRIGHT", -8, 0)
    b.line:SetHeight(2)
    b.line:Hide()
    b.badge = CreateFrame("Frame", nil, b)
    b.badge:SetSize(18, 15)
    b.badge.bg = W.Rect(b.badge, { C.red[1], C.red[2], C.red[3], 0.22 })
    b.badge.bg:SetAllPoints()
    b.badge.text = W.Text(b.badge, F.tiny, C.red, "CENTER")
    b.badge.text:SetPoint("CENTER", 0, 0)
    b.badge:SetPoint("LEFT", b.label, "RIGHT", 6, 0)
    b.badge:Hide()
    b:SetScript("OnEnter", function(self) if not self.active then W.Color(self.label, self.ink.on) end end)
    b:SetScript("OnLeave", function(self) if not self.active then W.Color(self.label, self.ink.off) end end)
    b:SetScript("OnClick", function(self) onClick(self) end)
    function b:SetActive(on)
        self.active = on
        W.Color(self.label, on and self.ink.on or self.ink.off)
        if on then self.line:Show() else self.line:Hide() end
    end
    function b:SetLabel(text, count)
        self.label:SetText(text)
        local w = (self.label:GetStringWidth() or 60) + 28
        if count and count > 0 then
            self.badge.text:SetText(count)
            self.badge:SetWidth(math.max(18, (self.badge.text:GetStringWidth() or 8) + 10))
            self.badge:Show()
            w = w + self.badge:GetWidth() + 6
        else
            self.badge:Hide()
        end
        self:SetWidth(math.floor(w))
    end
    b:SetLabel(label)
    return b
end

-- ---------------------------------------------------------------------------
-- Barre de recherche
-- ---------------------------------------------------------------------------
function W.Search(parent, placeholder, onChange, onEnter)
    local box = CreateFrame("Frame", nil, parent)
    box:SetHeight(26)
    box.bg = W.Rect(box, C.input)
    box.bg:SetAllPoints()
    box.edge = W.Border(box, C.edge)
    local icon = box:CreateTexture(nil, "ARTWORK")
    icon:SetTexture("Interface\\Common\\UI-Searchbox-Icon")
    icon:SetSize(14, 14)
    icon:SetPoint("LEFT", 8, -1)
    icon:SetVertexColor(0.62, 0.65, 0.71)

    local eb = CreateFrame("EditBox", nil, box)
    eb:SetPoint("TOPLEFT", 27, 0)
    eb:SetPoint("BOTTOMRIGHT", -24, 0)
    eb:SetFontObject(F.body)
    eb:SetTextColor(C.text[1], C.text[2], C.text[3])
    eb:SetAutoFocus(false)
    eb:SetMaxLetters(48)
    box.edit = eb

    local ph = W.Text(box, F.body, C.faint)
    ph:SetPoint("LEFT", eb, "LEFT", 0, 0)
    ph:SetText(placeholder or "")

    local clear = W.Button(box, "×", function()
        eb:SetText("")
        eb:ClearFocus()
    end, { w = 20, h = 20, bg = false, color = C.muted })
    clear:SetPoint("RIGHT", -3, 0)
    clear:Hide()

    local token
    local function changed(self)
        local text = self:GetText() or ""
        if text == "" and not self:HasFocus() then ph:Show() else ph:Hide() end
        if text ~= "" then clear:Show() else clear:Hide() end
        local my = {}
        token = my
        C_Timer.After(0.25, function() if token == my then onChange(text) end end)
    end
    eb:SetScript("OnTextChanged", changed)
    eb:SetScript("OnEditFocusGained", function(self) ph:Hide(); box.edge:SetColor(C.focus) end)
    eb:SetScript("OnEditFocusLost", function(self)
        if (self:GetText() or "") == "" then ph:Show() end
        box.edge:SetColor(C.edge)
    end)
    eb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    eb:SetScript("OnEnterPressed", function(self)
        token = nil
        local text = self:GetText() or ""
        onChange(text)
        if onEnter then onEnter(text) end
        self:ClearFocus()
    end)
    function box:SetText(text)
        eb:SetText(text or "")
        changed(eb)
    end
    function box:GetText() return eb:GetText() or "" end
    return box
end

-- ---------------------------------------------------------------------------
-- Liste virtuelle
-- ---------------------------------------------------------------------------
-- make(row) construit une ligne, fill(row, item, index) la remplit.
function W.List(parent, rowH, make, fill)
    local L = CreateFrame("Frame", nil, parent)
    L.rowH, L.rows, L.data, L.offset = rowH, {}, {}, 0
    L:EnableMouseWheel(true)

    -- thème Doré : les lignes vont jusqu'au bord, la barre passe par-dessus, à 4 pixels du bord
    local dore = W.dore
    local track = CreateFrame("Button", nil, L)
    track:SetPoint("TOPRIGHT", dore and -3 or 0, dore and -4 or 0)
    track:SetPoint("BOTTOMRIGHT", dore and -3 or 0, dore and 4 or 0)
    track:SetWidth(8)
    if dore then track:SetFrameLevel((L:GetFrameLevel() or 1) + 5) end
    track.bg = W.Rect(track, C.track)
    track.bg:SetPoint("TOPLEFT", dore and 1 or 2, 0)
    track.bg:SetPoint("BOTTOMRIGHT", dore and -1 or -2, 0)
    local thumb = CreateFrame("Button", nil, track)
    thumb:SetWidth(8)
    thumb.bg = W.Rect(thumb, C.thumb, "ARTWORK")
    thumb.bg:SetPoint("TOPLEFT", dore and 1 or 2, 0)
    thumb.bg:SetPoint("BOTTOMRIGHT", dore and -1 or -2, 0)
    L.track, L.thumb = track, thumb

    function L:Visible()
        return math.max(1, math.floor((self:GetHeight() or 0) / self.rowH))
    end

    function L:MaxOffset()
        return math.max(0, #self.data - self:Visible())
    end

    function L:UpdateThumb()
        local total, vis = #self.data, self:Visible()
        if total <= vis then track:Hide(); return end
        track:Show()
        local h = track:GetHeight() or 0
        local th = math.max(24, h * vis / total)
        thumb:SetHeight(th)
        local max = self:MaxOffset()
        local y = (max > 0) and ((h - th) * self.offset / max) or 0
        thumb:ClearAllPoints()
        thumb:SetPoint("TOP", track, "TOP", 0, -y)
    end

    function L:Layout()
        local n = self:Visible()
        for i = #self.rows + 1, n do
            local row = CreateFrame("Button", nil, self)
            row:SetHeight(self.rowH)
            row:SetPoint("TOPLEFT", 0, -(i - 1) * self.rowH)
            row:SetPoint("TOPRIGHT", dore and 0 or -10, -(i - 1) * self.rowH)
            row.zebra = W.Rect(row, C.zebra)
            row.zebra:SetAllPoints()
            row.hl = W.Rect(row, C.hover, "BACKGROUND", 1)
            row.hl:SetAllPoints()
            row.hl:Hide()
            row.list = self
            make(row)
            self.rows[i] = row
        end
        self.offset = math.min(self.offset, self:MaxOffset())
        self:Update()
    end

    function L:Update()
        local n = self:Visible()
        for i, row in ipairs(self.rows) do
            local idx = self.offset + i
            local item = self.data[idx]
            if i <= n and item ~= nil then
                if idx % 2 == 0 then row.zebra:Show() else row.zebra:Hide() end
                row.datum, row.index = item, idx
                fill(row, item, idx)
                row:Show()
            else
                row.datum = nil
                row:Hide()
            end
        end
        self:UpdateThumb()
    end

    function L:SetData(data, keep)
        self.data = data or {}
        if not keep then self.offset = 0 end
        self.offset = math.min(self.offset, self:MaxOffset())
        self:Update()
    end

    function L:ScrollTo(o)
        o = math.max(0, math.min(math.floor(o + 0.5), self:MaxOffset()))
        if o ~= self.offset then self.offset = o; self:Update() end
    end

    L:SetScript("OnMouseWheel", function(self, delta) self:ScrollTo(self.offset - delta * 3) end)
    L:SetScript("OnSizeChanged", function(self) self:Layout() end)

    track:SetScript("OnClick", function()
        local _, cy = GetCursorPosition()
        cy = cy / (track:GetEffectiveScale() or 1)
        local top = thumb:GetTop() or 0
        local page = L:Visible() - 1
        if cy > top then L:ScrollTo(L.offset - page) else L:ScrollTo(L.offset + page) end
    end)
    thumb:SetScript("OnMouseDown", function(self)
        local _, cy = GetCursorPosition()
        self.startY = cy / (self:GetEffectiveScale() or 1)
        self.startOffset = L.offset
        self:SetScript("OnUpdate", function(me)
            local _, y = GetCursorPosition()
            y = y / (me:GetEffectiveScale() or 1)
            local h = (track:GetHeight() or 1) - (me:GetHeight() or 0)
            if h > 0 then L:ScrollTo(me.startOffset + (me.startY - y) / h * L:MaxOffset()) end
        end)
    end)
    thumb:SetScript("OnMouseUp", function(self) self:SetScript("OnUpdate", nil) end)
    thumb:SetScript("OnHide", function(self) self:SetScript("OnUpdate", nil) end)
    return L
end

-- ---------------------------------------------------------------------------
-- Petit menu déroulant (sans le menu Blizzard)
-- ---------------------------------------------------------------------------
local menu, catcher
function W.Menu(anchor, items, onPick)
    if not menu then
        catcher = CreateFrame("Button", nil, UIParent)
        catcher:SetAllPoints(UIParent)
        catcher:SetFrameStrata("FULLSCREEN_DIALOG")
        catcher:SetScript("OnClick", function() W.CloseMenu() end)
        catcher:Hide()
        menu = CreateFrame("Frame", "GuildBankWatchMenu", UIParent)
        menu:SetFrameStrata("FULLSCREEN_DIALOG")
        menu:SetFrameLevel(catcher:GetFrameLevel() + 10)
        menu.bg = W.Rect(menu, C.panel)
        menu.bg:SetAllPoints()
        menu.edge = W.Border(menu, C.menuEdge)
        menu.buttons = {}
        menu:Hide()
        menu:SetScript("OnHide", function() catcher:Hide() end)
        tinsert(UISpecialFrames, "GuildBankWatchMenu")
    end
    local width, inset = W.dore and 170 or 160, W.dore and 4 or 1
    for i, it in ipairs(items) do
        local b = menu.buttons[i]
        if not b then
            b = W.Button(menu, "", nil, { h = 24, bg = false, font = F.small, w = 160 })
            b.label:ClearAllPoints()
            b.label:SetPoint("LEFT", 10, 0)
            b:SetScript("OnClick", function(self) W.CloseMenu(); if menu.onPick then menu.onPick(self.value) end end)
            menu.buttons[i] = b
        end
        b.value = it.value
        b.label:SetText(it.text)
        W.Color(b.label, it.active and C.accent or C.text)
        width = math.max(width, (b.label:GetStringWidth() or 100) + 30)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", inset, -inset - (i - 1) * 24)
        b:Show()
    end
    for i = #items + 1, #menu.buttons do menu.buttons[i]:Hide() end
    for i = 1, #items do menu.buttons[i]:SetWidth(width - 2 * inset) end
    menu.onPick = onPick
    menu:SetSize(width, #items * 24 + 2 * inset)
    menu:ClearAllPoints()
    menu:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
    catcher:Show()
    menu:Show()
end

function W.CloseMenu()
    if menu then menu:Hide() end
end

-- ---------------------------------------------------------------------------
-- Mise en forme
-- ---------------------------------------------------------------------------
local GOLD   = "|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t"
local SILVER = "|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:2:0|t"
local COPPER = "|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:2:0|t"

-- 1234567 -> "1 234 567"
function W.Group(n)
    local s = tostring(math.floor(n))
    local out = s:reverse():gsub("(%d%d%d)", "%1 "):reverse()
    return (out:gsub("^ ", ""))
end

-- montant en pièces de cuivre ; compact = l'unité la plus grande seulement
function W.Money(c, compact)
    c = math.floor((c or 0) + 0.5)
    local neg = c < 0
    if neg then c = -c end
    local g, s, cu = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
    local out
    if compact then
        if g >= 1 then out = W.Group(g) .. GOLD
        elseif s >= 1 then out = s .. SILVER
        else out = cu .. COPPER end
    else
        local parts = {}
        if g > 0 then parts[#parts + 1] = W.Group(g) .. GOLD end
        if s > 0 then parts[#parts + 1] = s .. SILVER end
        if cu > 0 or #parts == 0 then parts[#parts + 1] = cu .. COPPER end
        out = table.concat(parts, " ")
    end
    return (neg and "-" or "") .. out
end

-- heures du journal : arrondies à l'heure par Blizzard
function W.Ago(t, now)
    local d = (now or GetServerTime()) - t
    if d < 3600 then return "moins d'1 h" end
    if d < 86400 then return "il y a " .. math.floor(d / 3600) .. " h" end
    local days = math.floor(d / 86400)
    if days == 1 then return "hier" end
    if days < 30 then return "il y a " .. days .. " j" end
    return date("%d/%m/%y", t)
end

-- heures exactes (dernière lecture)
function W.AgoExact(t, now)
    local d = (now or GetServerTime()) - t
    if d < 60 then return "à l'instant" end
    if d < 3600 then return "il y a " .. math.floor(d / 60) .. " min" end
    if d < 86400 then return "il y a " .. math.floor(d / 3600) .. " h" end
    return "le " .. date("%d/%m", t)
end

function W.When(t)
    return date("%d/%m/%Y", t) .. " vers " .. date("%H", t) .. " h"
end

-- recherche sans majuscules ni accents ("Élodie" se trouve en tapant "elo")
local FOLD = {}
do
    local groups = {
        a = { 0x80, 0x81, 0x82, 0x83, 0x84, 0x85, 0xA0, 0xA1, 0xA2, 0xA3, 0xA4, 0xA5 },
        ae = { 0x86, 0xA6 }, c = { 0x87, 0xA7 },
        e = { 0x88, 0x89, 0x8A, 0x8B, 0xA8, 0xA9, 0xAA, 0xAB },
        i = { 0x8C, 0x8D, 0x8E, 0x8F, 0xAC, 0xAD, 0xAE, 0xAF },
        n = { 0x91, 0xB1 }, o = { 0x92, 0x93, 0x94, 0x95, 0x96, 0x98, 0xB2, 0xB3, 0xB4, 0xB5, 0xB6, 0xB8 },
        u = { 0x99, 0x9A, 0x9B, 0x9C, 0xB9, 0xBA, 0xBB, 0xBC }, y = { 0x9D, 0xBD, 0xBF },
    }
    for to, list in pairs(groups) do
        for _, b in ipairs(list) do FOLD[string.char(0xC3, b)] = to end
    end
    FOLD[string.char(0xC5, 0x92)] = "oe"
    FOLD[string.char(0xC5, 0x93)] = "oe"
end
local foldCache = {}
function W.Fold(s)
    if not s then return "" end
    local f = foldCache[s]
    if f then return f end
    f = s:lower():gsub("[\195\197][\128-\191]", FOLD)
    foldCache[s] = f
    return f
end
