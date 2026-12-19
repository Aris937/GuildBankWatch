-- Guild Bank Watch - Core
--
-- Le journal Blizzard ne garde que les ~25 dernières lignes par onglet, avec une
-- heure approximative ("il y a X heures"). Cet addon :
--   1. interroge chaque onglet un par un quand la banque est ouverte (et toutes les 20 s),
--      et lit chaque journal dès qu'il arrive,
--   2. recolle chaque nouveau journal sur ce qu'il a déjà vu (alignement de séquence),
--      donc pas de doublon, même pour des actions identiques répétées,
--   3. signale un "trou" si plus de 25 actions ont eu lieu entre deux lectures,
--   4. partage les nouvelles lignes avec les officiers connectés (en messages privés d'addon,
--      recollées de la même façon, donc pas de doublon même si 10 officiers voient la même ligne),
--   5. range l'historique en colonnes (peu de mémoire) et l'écrit en lignes compactes
--      dans la sauvegarde (fichier léger, chargement rapide),
--   6. suit le roster de la guilde (classe, rang, arrivées et départs) pour l'analyse,
--   7. envoie l'historique à qui l'installe ou revient après une absence (History.lua),
--   8. fait de chaque joueur qui a l'addon un témoin : ce qu'il lit est partagé, marqué
--      "non vérifié" tant qu'un officier ou un second témoin ne l'a pas vu, et démenti si un
--      lecteur de confiance lit ce passage du journal sans y trouver la ligne,
--   9. ne montre rien aux joueurs hors des rangs de confiance de la guilde : ni fenêtre, ni
--      /gbw, ni message. Leur addon lit la banque quand ils l'ouvrent et l'envoie aux officiers
--      connectés (gardé jusqu'à ce qu'il y en ait un), sans rien recevoir des autres.

local ADDON, ns = ...
local VERSION = "3.5.0"
local GBW = CreateFrame("Frame")
ns.GBW = GBW

-- ---------------------------------------------------------------------------
-- Langues (2.13.0)
-- ---------------------------------------------------------------------------
-- Chaque texte est écrit en français dans le code, et ce texte sert de clé : en anglais, Tr le
-- cherche dans ns.EN, que chaque fichier remplit de ses propres textes, à sa fin (ns.AddEN). En
-- français, Tr rend sa clé telle quelle : rien ne change. Un texte sans traduction reste en français.
-- Un même texte qui se dit autrement selon l'endroit porte un contexte : Tr("Tout", "period") cherche
-- d'abord ns.EN["period\1Tout"], puis ns.EN["Tout"].
-- La langue est gardée dans la sauvegarde (settings.lang, posée par InitDB) ; la changer (ns.SetLang)
-- relit aussitôt chaque texte de la fenêtre, sans recharger l'interface.
-- (ns.OnMiss, ns.Audit et ns.OnClash ne sont posés que par le simulateur : ils relèvent un texte sans
-- traduction, en anglais comme en français, et deux traductions différentes d'un même texte.)
-- (dans un bloc : le fichier est à la limite de 200 variables locales de Lua ; ici, ns.Tr)
do
    local LANG = "fr"
    local EN = {}
    ns.EN = EN
    local function Tr(s, ctx)
        if type(s) ~= "string" then return s end
        if LANG == "fr" then
            if ns.Audit then ns.Audit(s, ctx) end
            return s
        end
        local t = (ctx and EN[ctx .. "\1" .. s]) or EN[s]
        if t then return t end
        if ns.OnMiss then ns.OnMiss(s, ctx) end
        return s
    end
    ns.Tr = Tr
    -- un texte qui peut être une clé ou déjà un texte à montrer (une infobulle faite de l'un et de l'autre)
    function ns.TrQuiet(s, ctx)
        if LANG == "fr" or type(s) ~= "string" then return s end
        return (ctx and EN[ctx .. "\1" .. s]) or EN[s] or s
    end
    -- Tr, puis string.format
    function ns.Tf(s, ...) return string.format(Tr(s), ...) end
    function ns.AddEN(t)
        for k, v in pairs(t) do
            if EN[k] ~= nil and EN[k] ~= v and ns.OnClash then ns.OnClash(k, EN[k], v) end
            EN[k] = v
        end
    end
    function ns.Lang() return LANG end
    -- Ce qui doit être refait quand la langue change (ce qui garde un texte calculé d'avance) ; la fenêtre
    -- est redessinée après tous, par ns.SetLang.
    local langHooks = {}
    function ns.OnLang(fn) langHooks[#langHooks + 1] = fn end
    function ns.SetLang(lang)
        if lang ~= "fr" and lang ~= "en" then return end
        local db = GuildBankWatchDB
        if db and db.settings then db.settings.lang = lang end
        if lang == LANG then return end
        LANG = lang
        local function guarded(fn, ...)
            local ok, err = pcall(fn, ...)
            if not ok then local handler = geterrorhandler and geterrorhandler(); if handler then handler(err) end end
        end
        for _, fn in ipairs(langHooks) do guarded(fn, lang) end
        local UI = ns.UI
        if UI and UI.IsShown and UI:IsShown() then
            guarded(function() UI:Layout(); UI:Refresh() end)
        end
    end
    -- la langue de la sauvegarde, posée par InitDB avant que rien ne soit montré
    function ns.InitLang(lang) LANG = lang end
end

local PREFIX        = "GBWatch3"
local HPREFIX       = "GBWatchH"   -- l'historique envoyé à un joueur, en privé (History.lua)
local MAX_ENTRIES   = 100000   -- historique local max
local MAX_OUTBOX    = 10000    -- lignes en attente pour Discord (si activé)
local SEQ_KEEP      = 400      -- lignes de journal gardées par onglet pour recoller
local MAX_SEGMENTS  = 40
local MOVES_KEEP    = 300
local ANCHORS       = 3        -- lignes d'ancrage envoyées autour des nouvelles lignes
local RESCAN_EVERY  = 20       -- secondes, tant que la banque est ouverte
local QUERY_TIMEOUT = 4
local SEND_INTERVAL = 1.1      -- 1 message de synchro par seconde (limite Blizzard)
local MAX_QUEUE_AGE = 6 * 3600 -- messages de synchro plus vieux : abandonnés
local MEMBER_WAIT   = 3 * 86400 -- les lectures d'un membre attendent un officier connecté, 3 jours au plus
local VIEWER_WAIT   = 120      -- celles d'un officier, le temps que les autres se fassent connaître
local POST_MAX      = 400      -- morceaux de journal en attente au plus (le plus vieux part d'abord)
local WSEQ_KEEP     = 1000     -- lignes des témoins gardées par onglet : celles d'un membre arrivent parfois tard
local SLACK         = 120      -- marge pour la latence : deux lectures d'une même ligne diffèrent de moins d'une heure
local FULL_LOG      = 25       -- lignes gardées par Blizzard dans chaque journal
local ROSTER_EVERY  = 60       -- relecture du roster au plus toutes les 60 s
local FRESH_ALERT   = 3 * 3600 -- on n'alerte que sur des lignes récentes
local DEFAULT_TRUST = 2        -- rangs de confiance sans réglage : du chef aux officiers (rang 2 chez nous)
local MAX_RANK      = 9        -- le jeu a 10 rangs de guilde au plus : 0 à 9

GBW.dataVersion = 0   -- change à chaque ligne archivée
GBW.linked = {}       -- les guildes dont les séquences ont retrouvé leurs lignes d'archive depuis la connexion
GBW.infoVersion = 0   -- change quand le roster, les prix ou les réglages changent

local bankOpen = false
local ticker
local scanQueue, scanPending, scanToken = {}, nil, nil
local visitAdded = 0
local sendQueue = {}
local postQueue = {}         -- les morceaux de journal, envoyés en privé
local sendTicker
local rosterRank, rosterBuiltAt = {}, -1000
local rosterOnline = {}
local rx = {}                 -- morceaux de synchro en cours de réception
local refreshPending, infoPending = false, false
local alertBudget, alertReset = 0, 0

GBW.TYPE_LABEL = {
    deposit        = "Dépôt",
    withdraw       = "Retrait",
    move           = "Déplacement",
    repair         = "Réparation",
    withdrawForTab = "Achat d'onglet",
    buyTab         = "Achat d'onglet",
    depositSummary = "Dépôt auto",
    gap            = "Trou possible",
}
-- le nom d'une action, dans la langue choisie
function GBW.TypeLabel(t) return ns.Tr(GBW.TYPE_LABEL[t]) end

local talking = false        -- une commande tapée par quelqu'un qui voit l'addon : elle lui répond jusqu'au bout
local function Print(msg)
    if not talking and GBW.Viewer and not GBW.Viewer() then return end      -- un membre ne voit rien de l'addon
    DEFAULT_CHAT_FRAME:AddMessage("|cffd9b35cGuild Bank Watch|r " .. tostring(msg))
end
GBW.Print = Print
-- un nombre écrit dans la discussion : tel quel en français (comme avant la 2.13.0), groupé à
-- l'anglaise en anglais (« 12,345 ») ; ns.W n'existe qu'une fois Widgets.lua chargé
function GBW.Num(n)
    local v = tonumber(n)
    if v and v == math.floor(v) and ns.Lang() == "en" and ns.W then return ns.W.Group(v) end
    return tostring(n)
end

-- ---------------------------------------------------------------------------
-- Utilitaires
-- ---------------------------------------------------------------------------
local function Realm()
    local r = GetNormalizedRealmName and GetNormalizedRealmName()
    if not r or r == "" then r = (GetRealmName() or ""):gsub("[%s%-]", "") end
    return r
end

local function FullName(name)
    if not name or name == "" then return nil end
    if name:find("-", 1, true) then return name end
    return name .. "-" .. Realm()
end
GBW.FullName = FullName
GBW.VERSION = VERSION
-- (2.18.1) une version d'essai, donnée par le lanceur seulement : elle se dit « 2.18.0 » aux autres, pour
-- que ceux qui ne peuvent pas la recevoir (CurseForge) ne voient pas « Nouvelle mise à jour ». false : une
-- version comme les autres, qui dit son vrai numéro (false et pas nil : GBW est un cadre du jeu). À
-- remettre à false dès qu'elle sort partout (fait en 2.18.2, publiée partout).
GBW.SAID = false

-- La mise à jour qui attend (2.16.0). Chaque addon dit sa version avec sa présence ; la plus haute
-- dite par quelqu'un dont le rang a accès à l'addon est gardée pour le compte (GuildBankWatchDB.newest,
-- GBW.NoteVersion plus bas). Plus haute que la nôtre, la fenêtre et le bouton de la minicarte le
-- disent ; une fois à jour, plus rien. Le numéro n'est jamais montré : une plus récente a pu sortir.
-- (un champ et non une variable locale : ce fichier est à la limite des 200 de Lua)
function GBW.Newer(a, b)          -- « 2.16.0 » plus récente que « 2.15.0 » ?
    if type(a) ~= "string" or type(b) ~= "string" then return false end
    local a1, a2, a3 = a:match("^(%d+)%.(%d+)%.(%d+)$")
    local b1, b2, b3 = b:match("^(%d+)%.(%d+)%.(%d+)$")
    if not a1 or not b1 then return false end
    a1, a2, a3, b1, b2, b3 = tonumber(a1), tonumber(a2), tonumber(a3), tonumber(b1), tonumber(b2), tonumber(b3)
    if a1 ~= b1 then return a1 > b1 end
    if a2 ~= b2 then return a2 > b2 end
    return a3 > b3
end
function GBW.UpdateWaiting()
    local db = GuildBankWatchDB
    return db ~= nil and GBW.Newer(db.newest, VERSION)
end
-- la version gardée n'a plus été redite depuis 14 jours (ou son heure est fausse) : oubliée. Une version
-- qui ne sort jamais (un essai, un numéro abandonné) ne reste donc pas affichée sans fin.
function GBW.UpdateStale()
    local db = GuildBankWatchDB
    if not db or db.newest == nil then return false end
    local at, now = db.newestAt, GetServerTime()
    if type(now) ~= "number" or now < 1600000000 then return false end     -- (l'heure du serveur pas encore sûre)
    return type(at) ~= "number" or now - at > 14 * 86400 or at - now > 86400
end
-- dit à la fenêtre et au bouton qu'une mise à jour attend (ou plus) ; protégé : une erreur de
-- l'interface est montrée mais n'arrête pas la lecture du message qui l'a apprise
function GBW.UpdateChanged()
    for _, call in ipairs({ { ns.UI, "ShowUpdate" }, { ns.MB, "ShowUpdate" } }) do
        local m = call[1] and call[1][call[2]]
        if m then
            local ok, err = pcall(m, call[1])
            if not ok and geterrorhandler then geterrorhandler()(err) end
        end
    end
end

-- Sur WoW Forever, UnitName("player") ne rend que le prénom (« Prénom ») alors que la liste de
-- guilde, le journal de la banque et les expéditeurs des messages disent « Prénom Nom ». Notre
-- nom est donc celui que la guilde nous donne (GBW.fullName : retrouvé par ReadRoster, gardé dans
-- la sauvegarde pour la connexion suivante). Sans lui, tout ce qui nous compare aux autres se
-- trompait : notre confiance (l'historique servi comme un simple témoin), nos propres messages
-- pris pour ceux d'un autre, nos lectures envoyées à nous-même.
local function Me() return GBW.fullName or FullName(UnitName("player")) or "?" end
-- sous quoi ce nom est gardé dans la sauvegarde : l'identifiant du personnage si le jeu le donne
-- (deux personnages d'un même compte peuvent avoir le même prénom), sinon le prénom
local function MeKey()
    return (UnitGUID and UnitGUID("player")) or FullName(UnitName("player")) or "?"
end

-- clé d'un joueur (avec son royaume), mise en cache : appelée pour chaque ligne analysée
local keyCache = {}
function GBW.Key(who)
    local k = keyCache[who]
    if not k then
        k = FullName(who) or "?"
        keyCache[who] = k
    end
    return k
end

-- nom affiché : sans le royaume quand c'est le nôtre
local shortCache = {}
function GBW.Short(name)
    if not name or name == "" then return "?" end
    local s = shortCache[name]
    if not s then
        local base, realm = name:match("^([^%-]+)%-(.+)$")
        if base and realm == Realm() then s = base else s = name end
        -- (2.18.1) un royaume vide (WoW Forever n'en donne plus : les clés sont « Prénom Nom- ») : sans
        -- le tiret qui reste
        if #s > 1 and s:sub(-1) == "-" then s = s:sub(1, -2) end
        shortCache[name] = s
    end
    return s
end

-- retire les caractères qui casseraient la synchro, la sauvegarde ou le fichier Discord
local function Clean(s, maxLen)
    s = tostring(s == nil and "" or s):gsub("[;\t\"\\|\r\n]", " ")
    if maxLen and #s > maxLen then
        local cut = maxLen
        while cut > 0 do               -- ne pas couper un caractère accentué en deux
            local b = s:byte(cut + 1)
            if not b or b < 0x80 or b >= 0xC0 then break end
            cut = cut - 1
        end
        s = s:sub(1, cut)
    end
    return s
end
GBW.Clean = Clean

local function Split(s, sep)
    local out, start = {}, 1
    while true do
        local i = s:find(sep, start, true)
        if not i then out[#out + 1] = s:sub(start); return out end
        out[#out + 1] = s:sub(start, i - 1)
        start = i + 1
    end
end

local function TrimFront(list, max)
    local n = #list
    local extra = n - max
    if extra <= 0 then return end
    for i = 1, n - extra do list[i] = list[i + extra] end
    for i = n - extra + 1, n do list[i] = nil end
end

local function ItemID(link)
    if not link then return nil end
    return tonumber(link:match("item:(%d+)"))
end

local function ItemName(link)
    if not link then return nil end
    return link:match("%[(.-)%]")
end
GBW.ItemName = ItemName

local function ItemSig(ttype, who, id, name, n, tab1, tab2)
    return table.concat({ ttype, who or "?", tostring(id or name or "?"), tostring(n or 0),
        tostring(tab1 or ""), tostring(tab2 or "") }, "|")
end

local function MoneySig(ttype, who, amount)
    return table.concat({ ttype, who or "?", tostring(amount or 0) }, "|")
end

local function Offset(y, mo, d, h)
    return (y or 0) * 31536000 + (mo or 0) * 2592000 + (d or 0) * 86400 + (h or 0) * 3600
end

-- précision de l'heure donnée par Blizzard selon l'âge de la ligne
local function Granularity(o)
    if not o then return 86400 + 3600 end
    if o >= 28 * 86400 then return 31 * 86400 end
    if o >= 86400 then return 86400 + 3600 end
    return 3600
end
GBW.Granularity = Granularity

-- Une ligne lue avant que le jeu connaisse le nom du joueur ("Inconnu") est la même que cette
-- ligne relue avec son nom : seules les autres parties de la signature comptent.
-- De même pour l'objet : le jeu ne donne pas le lien d'un objet que ce client n'a jamais vu, même
-- après l'attente de NAME_WAIT. La ligne est alors lue sans numéro ni nom d'objet ("?" dans sa
-- signature), et c'est la même ligne que celle qu'un autre client lit avec son objet. Jusqu'à la
-- 2.5.1 elle ne se recollait sur rien : elle entrait en double, empêchait tout son journal de se
-- recoller (ses autres lignes entraient une seconde fois), et la lecture d'un officier la
-- démentait chez le membre qui l'avait envoyée.
local UNKNOWN = "Inconnu"
GBW.UNKNOWN = UNKNOWN
-- Ce que l'addon garde en français dans la sauvegarde et dans ses signatures (le joueur que le jeu ne
-- nommait pas encore, l'onglet sans nom, l'or), montré dans la langue choisie
function GBW.WhoLabel(who)
    if who == UNKNOWN then return ns.Tr(UNKNOWN) end
    return who
end
function GBW.TabLabel(name)
    if name == "Or" then return ns.Tr("Or") end
    -- (seulement le nom que l'addon donne à un onglet sans nom, « Onglet 3 » : pas « Onglet 07 », choisi par la guilde)
    local n = type(name) == "string" and name:match("^Onglet ([1-9]%d*)$")
    if n then return ns.Tf("Onglet %d", tonumber(n)) end
    return name
end
local NOITEM = "|?|"
local function SameButWho(x, y)
    local a1, a3 = x:match("^([^|]*)|[^|]*|(.*)$")
    local b1, b3 = y:match("^([^|]*)|[^|]*|(.*)$")
    return a1 ~= nil and a1 == b1 and a3 == b3
end

-- deux signatures de lignes d'objet, à un nom de joueur ou à un objet pas encore connus près
local function SameLoose(x, y)
    local a1, a2, a3, a4 = x:match("^([^|]*)|([^|]*)|([^|]*)|(.*)$")
    if not a1 then return false end
    local b1, b2, b3, b4 = y:match("^([^|]*)|([^|]*)|([^|]*)|(.*)$")
    return b1 ~= nil and a1 == b1 and a4 == b4
        and (a2 == b2 or a2 == UNKNOWN or b2 == UNKNOWN)
        and (a3 == b3 or a3 == "?" or b3 == "?")
end

-- deux signatures sont celles d'une même ligne, à un nom ou à un objet pas encore connus près
local function SameSig(x, y)
    if x == y then return true end
    if x:find(NOITEM, 1, true) or y:find(NOITEM, 1, true) then return SameLoose(x, y) end
    if not (x:find("|Inconnu|", 1, true) or y:find("|Inconnu|", 1, true)) then return false end
    return SameButWho(x, y)
end

GBW.SameSig = SameSig

local function Same(a, b)
    if not SameSig(a.sig, b.sig) then return false end
    local tol = math.max(Granularity(a.o), Granularity(b.o)) + SLACK
    return math.abs(a.t - b.t) <= tol
end

local function MoneyTabIndex()
    return (MAX_GUILDBANK_TABS or 8) + 1
end

local function Secret(v)
    return issecretvalue and issecretvalue(v)
end

-- ---------------------------------------------------------------------------
-- Rangement de l'historique
-- ---------------------------------------------------------------------------
-- En mémoire, l'historique d'une guilde est rangé en colonnes (guild.E.t[i], .kt[i]...),
-- triées par heure : une seule table par colonne au lieu d'une table par ligne.
--   t    heure (epoch, approximative)
--   kt   sorte et type en code court : "iw" objet retiré, "md" or déposé, "g" trou...
--   who  joueur tel que donné par le journal
--   id   numéro de l'objet (false pour l'or)
--   n    quantité, ou montant en pièces de cuivre pour l'or
--   tab  onglet (false pour l'or)
--   name nom de l'objet, ou nom de l'onglet pour un trou
--   ex   "onglet1,onglet2" pour un déplacement, "#chaîne d'objet" si le lien porte plus que l'id
--   at   heure à laquelle la ligne est entrée dans NOTRE archive (pour envoyer à un joueur ce
--        qui est arrivé pendant son absence)
--   v    2 vérifiée (lue par nous, par un officier, ou par deux témoins), 1 non vérifiée
--        (un seul témoin), -1 démentie (un lecteur de confiance a lu ce passage sans elle)
--   rd   le témoin qui l'a rapportée, tant qu'elle n'est pas vérifiée par un officier
--   cf   le second témoin qui l'a confirmée (une ligne vérifiée par deux témoins peut encore
--        être démentie : les deux en répondent)
--   u    numéro de la ligne dans notre archive (pour la retrouver depuis une séquence)
-- Dans la sauvegarde, chaque ligne devient une seule chaîne "t;kt;who;id;n;tab;name;ex;at;v;rd;cf;u".

local COLS = { "t", "kt", "who", "id", "n", "tab", "name", "ex", "at", "v", "rd", "cf", "u" }

local TYPE_CODE = { deposit = "d", withdraw = "w", move = "v", repair = "r",
    withdrawForTab = "x", buyTab = "b", depositSummary = "s" }
local CODE_TYPE = {}
for k, v in pairs(TYPE_CODE) do CODE_TYPE[v] = k end

-- GBW.KT[kt] -> { kind = "item"|"money"|"gap", type = "withdraw"... }
GBW.KT = setmetatable({}, { __index = function(t, kt)
    local kind, ttype
    local k = kt:sub(1, 1)
    if k == "g" then
        kind, ttype = "gap", "gap"
    else
        kind = (k == "m") and "money" or "item"
        local rest = kt:sub(2)
        if #rest == 1 then ttype = CODE_TYPE[rest] or rest else ttype = rest:sub(2) end
    end
    local v = { kind = kind, type = ttype }
    rawset(t, kt, v)
    return v
end })

local function EncodeKT(kind, ttype)
    if kind == "gap" then return "g" end
    local k = (kind == "money") and "m" or "i"
    return k .. (TYPE_CODE[ttype] or (":" .. Clean(ttype, 30)))
end

-- (3.5.0) Une ligne qu'aucune action de la banque ne peut donner : un objet sans onglet, sans quantité ou en plus de
-- 1 000 d'un coup (un paquet en fait au plus 200 dans ce jeu) ; de l'or avec un onglet, un objet ou un montant de 0 (sauf un
-- « Dépôt auto ») ; un trou avec une quantité ou un objet. Vu le 2026-12-19 chez plusieurs officiers : des lignes reçues par l'historique dont la quantité
-- et l'onglet venaient d'une ligne voisine (« 50 000 Potions de mana majeure », « 3 502 Peaux immaculées »), recopiées
-- d'officier en officier. Elles n'entrent plus (History.lua) et celles déjà là sont démenties (GBW.Neutralize).
function GBW.Impossible(kt, id, n, tab)
    if type(kt) ~= "string" then return false end
    local k = kt:sub(1, 1)
    n = tonumber(n) or 0
    if k == "i" then return type(tab) ~= "number" or tab < 1 or n < 1 or n > 1000 end
    if k == "m" then return (tab ~= nil and tab ~= false) or (id ~= nil and id ~= false) or (n < 1 and kt ~= "ms") end
    if k == "g" then return n ~= 0 or (id ~= nil and id ~= false) end
    return false
end

-- (3.5.0) les lignes impossibles de l'archive deviennent démenties (v = -1), une fois par session : gardées, mais ni
-- montrées, ni comptées, ni renvoyées par l'historique, comme une ligne que la banque a démentie ; personne n'en est
-- accusé (guild.liars ne bouge pas). Une ligne non vérifiée ne compte plus dans ce que son témoin a en attente.
function GBW.Neutralize(g)
    local E = g.E
    if not E then return 0 end
    local T, KT, ID, N, TAB, V, RD, U = E.t, E.kt, E.id, E.n, E.tab, E.v, E.rd, E.u
    -- (leurs numéros : /gbw status ne les compte pas comme démenties ; la table créée à la première, une sauvegarde
    -- sans ligne impossible reste celle de la 3.4.0)
    local NU = g.neutralU
    local done = 0
    for i = 1, #T do
        if V[i] ~= -1 and GBW.Impossible(KT[i], ID[i], N[i], TAB[i]) then
            local rd = RD[i]
            if V[i] == 1 and rd and g.wcount and g.wcount[rd] then g.wcount[rd] = math.max(0, g.wcount[rd] - 1) end
            V[i] = -1
            if not NU then NU = {}; g.neutralU = NU end
            NU[U[i]] = true
            done = done + 1
        end
    end
    if done > 0 then GBW.dataVersion = GBW.dataVersion + 1 end
    return done
end

-- partie utile d'un lien d'objet, gardée seulement si elle dit plus que le numéro
-- (suffixe "de l'ours", enchantement, châsses, bonus)
local function ExtraLink(link)
    if not link then return nil end
    local s = link:match("|Hitem:([^|]+)|h") or link:match("item:([%-%d:]+)")
    if not s then return nil end
    local i = 0
    for part in (s .. ":"):gmatch("([^:]*):") do
        i = i + 1
        if ((i >= 2 and i <= 8) or i >= 13) and part ~= "" and part ~= "0" then return s end
    end
    return nil
end

local function EncodeEx(e)
    local ex = ""
    if e.type == "move" then ex = tostring(e.tab1 or "") .. "," .. tostring(e.tab2 or "") end
    local ls = ExtraLink(e.link)
    if ls then ex = ex .. "#" .. ls end
    return ex ~= "" and ex or false
end

-- renvoie onglet1, onglet2, chaîne d'objet
function GBW.DecodeEx(ex)
    if not ex then return nil, nil, nil end
    local moves, ls = ex:match("^([^#]*)#?(.*)$")
    local t1, t2 = (moves or ""):match("^(%d*),(%d*)$")
    return tonumber(t1), tonumber(t2), (ls and ls ~= "") and ls or nil
end

local function NewStore()
    local E = {}
    for _, c in ipairs(COLS) do E[c] = {} end
    return E
end

-- premier index dont l'heure est > t
local function UpperBound(T, t)
    local lo, hi = 1, #T + 1
    while lo < hi do
        local mid = math.floor((lo + hi) / 2)
        if T[mid] <= t then lo = mid + 1 else hi = mid end
    end
    return lo
end
GBW.UpperBound = UpperBound

-- premier index dont l'heure est >= t
local function LowerBound(T, t)
    local lo, hi = 1, #T + 1
    while lo < hi do
        local mid = math.floor((lo + hi) / 2)
        if T[mid] < t then lo = mid + 1 else hi = mid end
    end
    return lo
end
GBW.LowerBound = LowerBound

-- range une ligne à sa place ; renvoie son numéro
local function Store(E, t, kt, who, id, n, tab, name, ex, at, v, rd, cf)
    local T = E.t
    local last = #T
    at = at or 0
    local u = (E.nextU or 0) + 1
    E.nextU = u
    if last == 0 or T[last] <= t then
        local p = last + 1
        T[p] = t; E.kt[p] = kt; E.who[p] = who; E.id[p] = id
        E.n[p] = n; E.tab[p] = tab; E.name[p] = name; E.ex[p] = ex; E.at[p] = at
        E.v[p] = v or 2; E.rd[p] = rd or false; E.cf[p] = cf or false; E.u[p] = u
    else
        local p = UpperBound(T, t)
        table.insert(T, p, t); table.insert(E.kt, p, kt); table.insert(E.who, p, who)
        table.insert(E.id, p, id); table.insert(E.n, p, n); table.insert(E.tab, p, tab)
        table.insert(E.name, p, name); table.insert(E.ex, p, ex); table.insert(E.at, p, at)
        table.insert(E.v, p, v or 2); table.insert(E.rd, p, rd or false)
        table.insert(E.cf, p, cf or false); table.insert(E.u, p, u)
    end
    if at > (E.maxAt or 0) then E.maxAt = at end
    if #T > MAX_ENTRIES + 500 then
        for _, c in ipairs(COLS) do TrimFront(E[c], MAX_ENTRIES) end
    end
    return u
end

-- retrouve une ligne par son heure exacte et son numéro
local function FindU(E, t, u)
    local T, U = E.t, E.u
    local i = LowerBound(T, t)
    while i <= #T and T[i] == t do
        if U[i] == u then return i end
        i = i + 1
    end
    return nil
end
GBW.FindU = FindU

-- (3.0) Des lignes qui prennent une heure plus tôt (moves : [numéro] = heure ; from : [numéro] =
-- son heure actuelle, quand on la connaît) : chacune garde son numéro et son heure d'arrivée, est
-- proposée à nouveau (guild.again : elle repart vers les autres officiers avec son heure plus juste) et
-- se range à sa nouvelle heure, après les lignes de cette seconde ; les éléments de séquence qui la
-- tiennent suivent. Jamais plus tôt que ce que nos propres lectures de cette action permettent : une
-- lecture date une action à son heure ou après, à sa précision près (Granularity) ; une heure plus tôt
-- vient d'un officier qui a rapproché une autre action de la nôtre, et la déplacer la sortait de nos
-- lectures (les suivantes ne s'en rapprochaient plus : elles entraient en double). Seule la plage de
-- l'archive entre la nouvelle place et l'ancienne est réécrite, en place : refaire toute l'archive à
-- chaque message d'historique coûtait 0,2 s sur 50 000 lignes.
function GBW.Retime(guild, moves, from)
    local E = guild.E
    local T, U = E.t, E.u
    -- (ce que nos lectures disent de chaque ligne à déplacer : pas avant floor[u])
    local floor = {}
    for _, list in ipairs({ guild.seq or {}, guild.wseq or {} }) do
        for _, seq in pairs(list) do
            for _, seg in ipairs(seq) do
                for q = 1, #seg do
                    local el = seg[q]
                    if el.u and moves[el.u] and el.t then
                        local f = el.t - Granularity(el.o) - SLACK
                        if not floor[el.u] or f > floor[el.u] then floor[el.u] = f end
                    end
                end
            end
        end
    end
    local idx = {}
    if from then
        for u in pairs(moves) do
            local i = from[u] and FindU(E, from[u], u)
            if i then idx[#idx + 1] = i end
        end
    else
        for i = 1, #T do if moves[U[i]] then idx[#idx + 1] = i end end
    end
    local rows, isMoved, hi = {}, {}, 0
    for _, i in ipairs(idx) do
        local u = U[i]
        local nt = moves[u]
        if nt and nt < T[i] and not isMoved[i] and not (floor[u] and nt < floor[u]) then
            local row = {}
            for _, c in ipairs(COLS) do row[c] = E[c][i] end
            row.t = nt
            rows[#rows + 1], isMoved[i] = row, true
            if i > hi then hi = i end
        end
    end
    if #rows == 0 then return 0 end
    table.sort(rows, function(a, b)
        if a.t ~= b.t then return a.t < b.t end
        return a.u < b.u
    end)
    -- (de la fin de la plage vers son début : une ligne qui reste ne descend jamais, chaque ligne
    -- déplacée passant avant elle si elle était avant elle)
    local lo = UpperBound(T, rows[1].t)
    local w, r, k = hi, hi, #rows
    while w >= lo do
        while r >= lo and isMoved[r] do r = r - 1 end
        local row = rows[k]
        if row and (r < lo or row.t >= T[r]) then
            for _, c in ipairs(COLS) do E[c][w] = row[c] end
            k = k - 1
        else
            if w ~= r then
                for _, c in ipairs(COLS) do E[c][w] = E[c][r] end
            end
            r = r - 1
        end
        w = w - 1
    end
    local now = GetServerTime()
    local again = guild.again
    if not again then again = {}; guild.again = again end
    local newT = {}
    for _, row in ipairs(rows) do
        again[row.u] = now
        newT[row.u] = row.t
    end
    if now > (E.maxAt or 0) then E.maxAt = now end
    for _, list in ipairs({ guild.seq or {}, guild.wseq or {} }) do
        for _, seq in pairs(list) do
            for _, seg in ipairs(seq) do
                for q = 1, #seg do
                    local el = seg[q]
                    local nt = el.u and newT[el.u]
                    if nt then el.et = nt end
                end
            end
        end
    end
    GBW.dataVersion = GBW.dataVersion + 1
    if GBW.ScheduleRefresh then GBW.ScheduleRefresh() end
    return #rows
end

local function StoreEntry(guild, e, v, rd)
    local kind = e.kind
    local name, tab, n, id, ex = false, false, 0, false, false
    if kind == "gap" then
        name = e.tabName and Clean(e.tabName, 40) or false
        tab = (type(e.tab) == "number") and e.tab or false
    elseif kind == "money" then
        n = e.amount or 0
    else
        name = e.name and Clean(e.name, 80) or false
        tab = (type(e.tab) == "number") and e.tab or false
        n = e.n or 0
        id = e.id or false
        ex = EncodeEx(e)
        if tab and e.tabName and e.tabName ~= "" then guild.tabNames[tab] = Clean(e.tabName, 40) end
    end
    local u = Store(guild.E, e.t, EncodeKT(kind, e.type), e.who or "", id, n, tab, name, ex, GetServerTime(), v, rd)
    -- (3.0) lue à un jour ou plus : datée au jour près (1), au mois près à 28 jours (2). Dit avec la
    -- ligne quand elle part par l'historique, voir History.lua (Encode, H.Resolve).
    if kind ~= "gap" and (e.o or 0) >= 86400 then
        guild.coarse = guild.coarse or {}
        guild.coarse[u] = (e.o >= 28 * 86400) and 2 or 1
    end
    return u
end

-- une ligne vue comme une table (pour l'export, les tests, l'interface)
function GBW:Entry(guild, i)
    local E = guild.E
    local info = GBW.KT[E.kt[i]]
    local t1, t2, ls = GBW.DecodeEx(E.ex[i])
    local e = { t = E.t[i], kind = info.kind, type = info.type, who = E.who[i], id = E.id[i] or nil,
        tab = E.tab[i] or nil, tab1 = t1, tab2 = t2, ls = ls, at = E.at[i], v = E.v[i],
        rd = E.rd[i] or nil, cf = E.cf[i] or nil, u = E.u[i] }
    if info.kind == "money" then e.amount = E.n[i] else e.n = E.n[i] end
    if info.kind == "gap" then e.tabName = E.name[i] or nil else e.name = E.name[i] or nil end
    if info.kind == "item" and e.tab then e.tabName = guild.tabNames[e.tab] end
    return e
end

function GBW:Entries(guild)
    local out = {}
    for i = 1, #guild.E.t do out[i] = self:Entry(guild, i) end
    return out
end

local function PackGuild(g)
    local E = g.E
    if not E then return end
    local T, KT, WHO, ID, N, TAB, NM, EX, AT = E.t, E.kt, E.who, E.id, E.n, E.tab, E.name, E.ex, E.at
    local V, RD, CF, U = E.v, E.rd, E.cf, E.u
    local out = {}
    for i = 1, #T do
        out[i] = T[i] .. ";" .. KT[i] .. ";" .. WHO[i] .. ";" .. (ID[i] or "") .. ";" .. (N[i] or 0)
            .. ";" .. (TAB[i] or "") .. ";" .. (NM[i] or "") .. ";" .. (EX[i] or "") .. ";" .. (AT[i] or 0)
            .. ";" .. (V[i] or 2) .. ";" .. (RD[i] or "") .. ";" .. (CF[i] or "") .. ";" .. (U[i] or 0)
    end
    g.packed = out          -- la table entière n'est remplacée qu'une fois prête
    -- (le dernier numéro donné : sans lui, la ligne retirée qui portait le plus grand rendait le sien
    -- à la connexion suivante, et une ligne neuve passait pour celle qu'une série d'historique en
    -- cours avait déjà prise, ou qu'une ligne de séquence tenait encore)
    g.nextU = math.max(g.nextU or 0, E.nextU or 0)
    g.E = nil
end

local function SortStore(E)
    local T = E.t
    for i = 2, #T do
        if T[i] < T[i - 1] then
            local idx = {}
            for j = 1, #T do idx[j] = j end
            table.sort(idx, function(a, b) if T[a] ~= T[b] then return T[a] < T[b] end return a < b end)
            for _, c in ipairs(COLS) do
                local col, new = E[c], {}
                for j = 1, #idx do new[j] = col[idx[j]] end
                E[c] = new
            end
            return
        end
    end
end

local function UnpackGuild(g)
    local E = NewStore()
    local T, KT, WHO, ID, N, TAB, NM, EX, AT = E.t, E.kt, E.who, E.id, E.n, E.tab, E.name, E.ex, E.at
    local V, RD, CF, U = E.v, E.rd, E.cf, E.u
    local n, maxAt, maxU = 0, 0, 0
    if g.packed then
        local split = strsplit
        for _, s in ipairs(g.packed) do
            local t, kt, who, id, cnt, tab, name, ex, at, v, rd, cf, u
            if split then
                t, kt, who, id, cnt, tab, name, ex, at, v, rd, cf, u = split(";", s)
            else
                local f = Split(s, ";")
                t, kt, who, id, cnt, tab, name, ex, at = f[1], f[2], f[3], f[4], f[5], f[6], f[7], f[8], f[9]
                v, rd, cf, u = f[10], f[11], f[12], f[13]
            end
            t = tonumber(t)
            if t and kt and kt ~= "" then
                n = n + 1
                T[n] = t; KT[n] = kt; WHO[n] = who or ""; ID[n] = tonumber(id) or false
                N[n] = tonumber(cnt) or 0; TAB[n] = tonumber(tab) or false
                NM[n] = (name and name ~= "") and name or false
                EX[n] = (ex and ex ~= "") and ex or false
                local a = tonumber(at) or 0          -- absent avant la version 2.1
                AT[n] = a
                if a > maxAt then maxAt = a end
                V[n] = tonumber(v) or 2              -- absents avant la version 2.2
                RD[n] = (rd and rd ~= "") and rd or false
                CF[n] = (cf and cf ~= "") and cf or false
                local num = tonumber(u)
                if not num or num <= 0 then num = maxU + 1 end
                U[n] = num
                if num > maxU then maxU = num end
            end
        end
        g.packed = nil
    end
    E.maxAt = maxAt
    E.nextU = math.max(maxU, g.nextU or 0)
    g.E = E
    if g.entries then          -- historique de la version 1.0 (une table par ligne)
        for _, e in ipairs(g.entries) do
            if e.t and e.kind then
                if e.kind == "item" and not e.link and e.ls then e.link = "item:" .. e.ls end
                StoreEntry(g, e)
            end
        end
        g.entries = nil
    end
    SortStore(E)
end

-- ---------------------------------------------------------------------------
-- Base de données
-- ---------------------------------------------------------------------------
local function InitDB()
    local fresh = GuildBankWatchDB == nil
    GuildBankWatchDB = GuildBankWatchDB or {}
    local db = GuildBankWatchDB
    db.guilds = db.guilds or {}
    db.settings = db.settings or {}
    -- (à jour, ou plus redite depuis 14 jours : plus rien)
    if db.newest ~= nil and (not GBW.Newer(db.newest, VERSION) or GBW.UpdateStale()) then db.newest = nil end
    if db.newest == nil then db.newestAt = nil end
    local s = db.settings
    -- La langue : une sauvegarde d'avant la 2.13.0 est celle de notre guilde, en français ; une
    -- première installation prend la langue du jeu (le français pour un jeu en français, sinon l'anglais).
    if s.lang ~= "fr" and s.lang ~= "en" then
        s.lang = (fresh and not (GetLocale and GetLocale() == "frFR")) and "en" or "fr"
    end
    ns.InitLang(s.lang)
    if s.alertGold == nil then s.alertGold = 500 end
    if s.alertItemCount == nil then s.alertItemCount = 0 end
    if s.sync == nil then s.sync = true end
    if s.discord == nil then s.discord = false end   -- file pour le futur script Discord
    if s.notify == nil then s.notify = true end      -- prévenir des galeux (ceux de l'onglet Galeux)
    db.outbox = db.outbox or {}
    db.sendQueue = db.sendQueue or {}
    db.postQueue = db.postQueue or {}
    db.vendor = db.vendor or {}                       -- prix marchand des objets déjà vus
    db.uidCounter = db.uidCounter or 0
    db.chunkCounter = db.chunkCounter or 0
    db.fullNames = db.fullNames or {}                 -- [prénom-royaume] = notre nom dans la guilde
    GBW.fullName = db.fullNames[MeKey()]
    sendQueue = db.sendQueue
    postQueue = db.postQueue
end

local function GuildKey()
    local name, _, _, realm = GetGuildInfo("player")
    if not name then return nil end
    return name .. " - " .. (realm or Realm())
end

-- Avant la 2.2.1, un nom pas encore chargé s'écrivait "Inconnu" : chacune de ces lignes est le
-- doublon d'une ligne relue avec son nom. Elles sont retirées ; les démentis et les accusations de
-- cette période, nés de ces doublons, sont annulés (les lignes redeviennent non vérifiées et seront
-- rejugées à la prochaine lecture d'un officier).
local function FixUnknown(g)
    local E = g.E
    local keep, n = {}, #E.t
    for i = 1, n do keep[i] = E.who[i] ~= UNKNOWN end
    for _, c in ipairs(COLS) do
        local col, out = E[c], {}
        for i = 1, n do if keep[i] then out[#out + 1] = col[i] end end
        E[c] = out
    end
    g.liars, g.wcount = {}, {}
    local V, RD = E.v, E.rd
    for i = 1, #E.t do
        if V[i] == -1 then V[i] = 1 end
        if V[i] == 1 and RD[i] then g.wcount[RD[i]] = (g.wcount[RD[i]] or 0) + 1 end
    end
    g.unknownFixed = true
    GBW.dataVersion = GBW.dataVersion + 1
end

-- Jusqu'à la 2.5.1, une ligne d'objet lue sans son lien (voir Same) entrait dans l'archive sans
-- numéro ni nom d'objet : presque toujours le doublon de la vraie ligne, lue par un autre avec son
-- objet. Venue d'un membre, la lecture d'un officier la démentait et la comptait contre lui ; lue
-- par un officier, c'est elle qui faisait démentir la vraie ligne du membre. Une fois :
-- - une ligne sans objet qui double une ligne vérifiée avec objet (même joueur, même quantité,
--   même onglet, à moins d'une heure) est retirée ;
-- - si la seule ligne avec objet de la même action avait été démentie et que la ligne sans objet
--   vient d'un lecteur de confiance, c'est lui qui l'avait vue : la ligne démentie redevient
--   vraie et la ligne sans objet part ; si un autre officier avait lu l'action avec le même objet,
--   la ligne démentie est son double : elle part, et son démenti est décompté ;
-- - si la seule autre trace est la ligne d'un témoin avec l'objet, elle devient vérifiée (le
--   lecteur de confiance a vu l'action) et la ligne sans objet part ;
-- - une ligne sans objet venue d'un témoin part dans tous les cas (non vérifiée ou démentie, elle
--   ne comptait pas) ;
-- - une ligne sans objet lue par un lecteur de confiance et sans autre trace vérifiée reste :
--   c'est la seule trace sûre de cette action (« objet inconnu »). Une seule par action : les
--   relectures d'avant l'avaient souvent rangée plusieurs fois, à moins d'une heure ;
-- - les démentis nés de ces lignes sont décomptés ;
-- - plus aucune ligne de séquence ne tient une ligne sans objet : celles qui restent ne sont
--   plus que des lignes d'archive, et l'action entrera avec son objet le jour où une lecture le
--   donnera.
-- Depuis la 2.5.2 l'archive ne reçoit plus de ligne d'objet sans objet (voir ProcessWindow).
-- Plusieurs lignes sans objet proches d'une même ligne avec objet partent toutes : ce sont presque
-- toujours les relectures d'une même action, que rien ne permet de compter.
local function FixBlank(g)
    local E = g.E
    local T, KT, V, RD, CF, U = E.t, E.kt, E.v, E.rd, E.cf, E.u
    local n, tol = #T, 3600 + 2 * SLACK
    local drop, back, gone, dropped = {}, {}, {}, 0
    local loose, any, kept = {}, false, {}
    local seen = {}        -- les lignes de témoin que ce nettoyage tient pour vérifiées
    for i = 1, n do
        local info = GBW.KT[KT[i]]
        if info and info.kind == "item" and info.type ~= "move" and not E.id[i] then
            loose[U[i]], any = true, true
            -- les lignes avec objet de la même action autour d'elle : best, vérifiée ; den, démentie ;
            -- wit, rapportée par un témoin et pas encore vérifiée ; claimed : une ligne que ce
            -- nettoyage a déjà rétablie ou tenue pour vérifiée, pour une autre ligne sans objet
            local best, bd, den, dd, wit, wd, claimed
            local j = LowerBound(T, T[i] - tol)
            while j <= n and T[j] <= T[i] + tol do
                if j ~= i and E.id[j] and not drop[j] and KT[j] == KT[i] and E.who[j] == E.who[i]
                    and E.n[j] == E.n[i] and E.tab[j] == E.tab[i] then
                    local d = math.abs(T[j] - T[i])
                    if back[j] or seen[j] then
                        claimed = true
                    elseif V[j] == 2 then
                        if not bd or d < bd then best, bd = j, d end
                    elseif V[j] == -1 then
                        if not dd or d < dd then den, dd = j, d end
                    elseif V[j] == 1 then
                        if not wd or d < wd then wit, wd = j, d end
                    end
                end
                j = j + 1
            end
            local sure = (V[i] == 2 and not RD[i])
            if not sure then
                drop[i] = true
            elseif best then
                drop[i] = true
                -- (la même action, rapportée avec le même objet par un membre et démentie par cette
                -- ligne sans objet : son double part aussi, et le démenti est décompté)
                if den and E.id[den] == E.id[best] then drop[den] = true end
            elseif den then
                back[den] = true
                drop[i] = true
            elseif wit then
                -- seule autre trace, la ligne d'un témoin avec l'objet : le lecteur de confiance a vu
                -- l'action, le témoin en dit l'objet. Sa ligne devient vérifiée, celle-ci part.
                seen[wit] = true
                drop[i] = true
            elseif claimed then
                -- (la relecture d'une ligne sans objet déjà réglée : il ne reste rien d'autre autour d'elle)
                drop[i] = true
            else
                -- la seule trace de l'action : une seule est gardée (l'archive est dans l'ordre du temps)
                local key = KT[i] .. "|" .. E.who[i] .. "|" .. tostring(E.n[i]) .. "|" .. tostring(E.tab[i])
                if kept[key] and T[i] - kept[key] <= tol then drop[i] = true else kept[key] = T[i] end
            end
        end
    end
    -- (les démentis et les lignes en attente de ces lignes : décomptés)
    local function less(count, who)
        if who and who:sub(1, 1) ~= "*" and count[who] then
            count[who] = count[who] - 1
            if count[who] <= 0 then count[who] = nil end
        end
    end
    for j in pairs(back) do
        less(g.liars, RD[j]); less(g.liars, CF[j])
        V[j], RD[j], CF[j] = 2, false, false
    end
    for j in pairs(seen) do
        local rd = RD[j]
        if rd and g.wcount[rd] then g.wcount[rd] = math.max(0, g.wcount[rd] - 1) end
        V[j], RD[j], CF[j] = 2, false, false
    end
    for i in pairs(drop) do
        if V[i] == -1 then less(g.liars, RD[i]); less(g.liars, CF[i])
        elseif V[i] == 1 and RD[i] and g.wcount[RD[i]] then g.wcount[RD[i]] = math.max(0, g.wcount[RD[i]] - 1) end
        gone[U[i]] = true
        dropped = dropped + 1
    end
    if dropped > 0 then
        for _, c in ipairs(COLS) do
            local col, out = E[c], {}
            for i = 1, n do if not drop[i] then out[#out + 1] = col[i] end end
            E[c] = out
        end
        g.dedup = (g.dedup or 0) + dropped
    end
    -- les lignes de séquence qui tenaient une ligne sans objet, retirée ou gardée, ne tiennent plus rien
    if any then
        for _, all in ipairs({ g.seq or {}, g.wseq or {} }) do
            for bucket, seq in pairs(all) do
                if bucket == "money" or tostring(bucket):find("^tab%d+$") then
                    for _, seg in ipairs(seq) do
                        for q = 1, #seg do
                            local el = seg[q]
                            if el.u and loose[el.u] then el.u, el.et = nil, nil end
                        end
                    end
                end
            end
        end
    end
    g.blankDone = true
    GBW.dataVersion = GBW.dataVersion + 1
end

-- Jusqu'à la 2.9.0, l'historique envoyé par un officier pouvait apporter deux fois la même ligne
-- (voir H.Next et H.OnLines dans History.lua) : la seconde entrait comme une nouvelle action, à la
-- même seconde que la première, puis repartait chez les autres officiers par leur propre historique.
-- Chez un officier, le 30/11/2026 : 475 lignes en trop sur 9 784, presque toutes par paires exactes
-- (1 et 1, 3 et 3, 14 et 14 : un groupe entier arrivé une seconde fois). Une fois par archive, parmi
-- les lignes d'une même action rangées à la même seconde, celles qui portent la marque d'un tour
-- d'historique partent : entrées au moins dix minutes après la première de leur groupe (TWIN_LATE),
-- dans un lot d'au moins vingt lignes entrées à la même seconde, à une seconde près (TWIN_LOT), et
-- qu'aucune séquence ne dit être une autre action : ni une des nôtres, qui la tient, ni celle d'un
-- témoin qui tient à la fois cette copie et une ligne gardée (il a lu les deux). Dans la sauvegarde,
-- ces copies sont entrées de 21 minutes à plusieurs jours après leur première ligne, par lots de
-- 300 à 745.
-- Deux actions identiques de la même seconde arrivent, elles, à quelques secondes d'écart (deux
-- lectures d'un même joueur dans la seconde, envoyées à part : 17 lignes dans la même sauvegarde,
-- à 20 s au plus) : elles restent, comme celles entrées ensemble (cinq dépôts d'une même pile lus
-- d'un coup) et celles que nos séquences tiennent. Une copie retirée qui était vérifiée vérifie une
-- ligne gardée qui ne l'était pas, avec ses témoins. Ni les trous ni les lignes démenties ne sont
-- touchés.
local function FixTwins(g)
    local TWIN_LATE, TWIN_LOT = 600, 20     -- (ici : le fichier est à la limite des 200 variables locales de Lua)
    local E = g.E
    local T, KT, V, RD, CF, U, AT = E.t, E.kt, E.v, E.rd, E.cf, E.u, E.at
    local n = #T
    local held = {}
    for bucket, seq in pairs(g.seq or {}) do
        if bucket == "money" or tostring(bucket):find("^tab%d+$") then
            for _, seg in ipairs(seq) do
                for q = 1, #seg do
                    local u = seg[q].u
                    if u then held[u] = true end
                end
            end
        end
    end
    -- (un témoin dont une même lecture tient deux lignes du groupe a vu deux actions)
    local inSeg = {}
    for bucket, seq in pairs(g.wseq or {}) do
        if bucket == "money" or tostring(bucket):find("^tab%d+$") then
            for _, seg in ipairs(seq) do
                for q = 1, #seg do
                    local u = seg[q].u
                    if u then
                        local l = inSeg[u]
                        if not l then l = {}; inSeg[u] = l end
                        l[seg] = true
                    end
                end
            end
        end
    end
    local function both(k, grp)
        local mine = inSeg[U[k]]
        if not mine then return false end
        for _, o in ipairs(grp) do
            local theirs = (o ~= k) and inSeg[U[o]]
            if theirs then
                for seg in pairs(mine) do if theirs[seg] then return true end end
            end
        end
        return false
    end
    -- le nombre de lignes entrées à chaque seconde (un lot : cette seconde et ses deux voisines)
    local entered = {}
    for k = 1, n do entered[AT[k]] = (entered[AT[k]] or 0) + 1 end
    local function lot(at) return (entered[at - 1] or 0) + entered[at] + (entered[at + 1] or 0) end
    local drop, moved, dropped = {}, {}, 0
    local function waits(k, by)             -- (les lignes en attente au nom d'un témoin)
        local rd = RD[k]
        if V[k] == 1 and rd and g.wcount and g.wcount[rd] then g.wcount[rd] = math.max(0, g.wcount[rd] + by) end
    end
    local i = 1
    while i <= n do
        local j = i
        while j < n and T[j + 1] == T[i] do j = j + 1 end
        if j > i then
            local groups, order = {}, {}
            for k = i, j do
                local info = GBW.KT[KT[k]]
                if info and info.kind ~= "gap" and V[k] ~= -1 then
                    local key = KT[k] .. "|" .. E.who[k] .. "|" .. tostring(E.id[k]) .. "|" .. tostring(E.n[k])
                        .. "|" .. tostring(E.tab[k]) .. "|" .. ((E.ex[k] or ""):match("^([^#]*)") or "")
                    local grp = groups[key]
                    if not grp then grp = {}; groups[key] = grp; order[#order + 1] = grp end
                    grp[#grp + 1] = k
                end
            end
            for _, grp in ipairs(order) do
                if #grp > 1 then
                    table.sort(grp, function(a, b)
                        if AT[a] ~= AT[b] then return AT[a] < AT[b] end
                        return a < b
                    end)
                    local first, keep, gone = AT[grp[1]], {}, {}
                    for x = 1, #grp do
                        local k = grp[x]
                        if AT[k] - first >= TWIN_LATE and lot(AT[k]) >= TWIN_LOT and not held[U[k]] and not both(k, grp) then
                            gone[#gone + 1] = k
                        else
                            keep[#keep + 1] = k
                        end
                    end
                    local w = 1
                    for _, k in ipairs(gone) do
                        -- (sa vérification passe à une ligne gardée qui n'en avait pas)
                        if V[k] == 2 then
                            while keep[w] and V[keep[w]] ~= 1 do w = w + 1 end
                            local to = keep[w]
                            if to then
                                waits(to, -1)
                                V[to], RD[to], CF[to] = 2, RD[k], CF[k]
                            end
                        end
                        waits(k, -1)
                        drop[k], moved[U[k]] = true, U[keep[1]]
                        dropped = dropped + 1
                    end
                end
            end
        end
        i = j + 1
    end
    if dropped > 0 then
        for _, c in ipairs(COLS) do
            local col, out = E[c], {}
            for k = 1, n do if not drop[k] then out[#out + 1] = col[k] end end
            E[c] = out
        end
        -- une ligne de séquence d'un témoin qui tenait une copie retirée tient la première ligne
        -- gardée de son groupe, rangée à la même seconde (nos séquences de confiance n'en tenaient
        -- aucune : une copie qu'elles tiennent reste)
        for bucket, seq in pairs(g.wseq or {}) do
            if bucket == "money" or tostring(bucket):find("^tab%d+$") then
                for _, seg in ipairs(seq) do
                    for q = 1, #seg do
                        local el = seg[q]
                        if el.u and moved[el.u] then el.u = moved[el.u] end
                    end
                end
            end
        end
        -- ((3.0) et sa marque de ligne datée au jour ou au mois près, voir StoreEntry)
        if g.coarse then
            for from, to in pairs(moved) do
                local c = g.coarse[from]
                if c and (c == 1 or c == 2) and c > (g.coarse[to] or 0) then g.coarse[to] = c end
                g.coarse[from] = nil
            end
        end
        g.dedup = (g.dedup or 0) + dropped
        -- (2.19.2) un don d'un jackpot sur une copie retirée passe à la ligne gardée (Lottery.lua)
        if ns.L and ns.L.Moved then ns.L.Moved(g, moved) end
    end
    -- (les lignes d'historique qu'une série en cours gardait en attente : reçues sous une version
    -- d'avant, donc d'une version d'avant ; voir H.Resolve, la seconde déjà connue)
    local series = g.hist and g.hist.series
    for _, p in ipairs(series and series.pending or {}) do p.old = true end
    g.twinsDone, g.twins = true, dropped
    GBW.dataVersion = GBW.dataVersion + 1
end

function GBW:GetGuild()
    if not GuildBankWatchDB then return nil end
    local key = GuildKey()
    if not key then return nil end
    local g = GuildBankWatchDB.guilds[key]
    if not g then g = {}; GuildBankWatchDB.guilds[key] = g end
    if not g.E then
        g.tabNames = g.tabNames or {}
        UnpackGuild(g)
        -- (3.0) les lignes proposées à nouveau (GBW.Retime, Verify) : celles encore là, depuis moins
        -- de 62 jours (au-delà, l'historique ne les demande plus)
        if g.again then
            local have, keep, old, top = {}, {}, GetServerTime() - 62 * 86400, g.E.maxAt or 0
            for _, u in ipairs(g.E.u) do have[u] = true end
            for u, at in pairs(g.again) do
                if have[u] and type(at) == "number" and at > old then
                    keep[u] = at
                    if at > top then top = at end
                end
            end
            g.again, g.E.maxAt = keep, top
        end
        -- (3.0) les lignes reçues comme sûrement datées à l'heure près (GBW.MarkFine) : des suites de
        -- numéros, en ordre ; une table abîmée est oubliée (ces lignes passent pour inconnues)
        if g.fine then
            local f, ok = g.fine, type(g.fine) == "table" and #g.fine % 2 == 0
            if ok then
                for k = 1, #f do
                    if type(f[k]) ~= "number" or (k > 1 and f[k] < f[k - 1]) then ok = false break end
                end
            end
            if not ok then g.fine = nil end
        end
        -- (3.0) les lignes datées au jour ou au mois près (voir StoreEntry) : celles encore là
        if g.coarse then
            local have, keep = {}, {}
            for _, u in ipairs(g.E.u) do have[u] = true end
            for u, c in pairs(g.coarse) do
                if have[u] and (c == 1 or c == 2) then keep[u] = c end
            end
            g.coarse = keep
        end
        GBW.dataVersion = GBW.dataVersion + 1
    end
    g.seq      = g.seq or {}
    g.moves    = g.moves or {}
    g.lastRaw  = g.lastRaw or {}
    g.tabNames = g.tabNames or {}
    g.members  = g.members or {}
    g.ignore   = g.ignore or {}
    -- le choix des officiers sur un joueur : { s = "ok" (validé), "watch" (surveillé) ou "white"
    -- (liste blanche), t = quand, by = qui } ; les « Ne plus signaler » d'avant deviennent la liste blanche
    g.verdicts = g.verdicts or {}
    for who in pairs(g.ignore) do
        if not g.verdicts[who] then g.verdicts[who] = { s = "white", t = 0, by = Me() } end
        g.ignore[who] = nil
    end
    -- une annulation n'est gardée que le temps de passer chez les autres officiers (90 jours)
    for who, v in pairs(g.verdicts) do
        if v.s == "none" and GetServerTime() - (v.t or 0) > 90 * 86400 then g.verdicts[who] = nil end
    end
    g.readAt   = g.readAt or {}
    g.notified = g.notified or {}
    -- (3.5.0) l'alerte galeux en direct : [joueur] = son heure (Analysis.lua, qui la crée à la première alerte ; ni
    -- créée ni gardée vide ici : une sauvegarde sans alerte reste celle de la 3.4.0)
    if g.alerted then
        for who, t in pairs(g.alerted) do if GetServerTime() - t > 90 * 86400 then g.alerted[who] = nil end end
        if next(g.alerted) == nil then g.alerted = nil end
    end
    g.pool     = nil
    g.hist     = g.hist or {}
    g.wseq     = g.wseq or {}      -- séquences de journal vues par les témoins
    g.wcount   = g.wcount or {}    -- lignes non vérifiées en attente, par témoin
    g.liars    = g.liars or {}     -- lignes démenties, par témoin qui les a rapportées
    g.addon    = g.addon or {}     -- qui a l'addon : [nom complet] = dernière fois qu'on l'a entendu
    -- jusqu'à la 2.2.5, les rangs de confiance n'étaient réglés que pour ce PC : ce réglage le reste,
    -- jusqu'au premier réglage de la guilde (g.trust, l'heure 0 le laisse passer devant)
    if not g.trustMoved then
        g.trustMoved = true
        local old = GuildBankWatchDB.settings.trustRank
        if type(old) == "number" and old ~= 1 and not g.trust and not g.trustLocal then   -- 1 : le défaut d'alors
            g.trustLocal = { r = old, t = 0 }
        end
    end
    if not g.unknownFixed then FixUnknown(g) end
    if not g.blankDone then FixBlank(g) end
    if not g.twinsDone then FixTwins(g) end
    -- (3.5.0) une fois par session et par guilde : les lignes impossibles de l'archive (GBW.Neutralize)
    GBW.neutral = GBW.neutral or {}
    if not GBW.neutral[key] then
        GBW.neutral[key] = true
        GBW.Neutralize(g)
    end
    g.vers = g.vers or {}          -- la version que chaque addon dit avec sa présence (2.5.2)
    -- une fois par session : les lignes de séquence d'avant la 2.5.1 retrouvent leur ligne d'archive
    if not GBW.linked[key] then
        GBW.linked[key] = true
        GBW.LinkAll(g)
    end
    -- reprise des données de la toute première version
    if g.recent then
        for bucket, list in pairs(g.recent) do
            if bucket ~= "moves" and #list > 0 and not g.seq[bucket] then
                local seg = {}
                for _, r in ipairs(list) do seg[#seg + 1] = { sig = r.sig, t = r.t, o = r.o } end
                g.seq[bucket] = { seg }
            end
        end
        g.recent, g.synced = nil, nil
    end
    return g, key
end

function GBW:Count(guild)
    return guild and guild.E and #guild.E.t or 0
end

local function NewUid()
    GuildBankWatchDB.uidCounter = GuildBankWatchDB.uidCounter + 1
    return Clean(Me(), 60) .. ":" .. GetServerTime() .. ":" .. GuildBankWatchDB.uidCounter
end

local function PushOutbox(e)
    if e.type == "move" or not GuildBankWatchDB.settings.discord then return end
    local f = { NewUid(), e.t, e.kind, e.type, Clean(e.who, 60), Clean(e.name, 80), e.n or 0,
        Clean(e.tabName, 40), e.amount or 0, Clean(e.by, 60) }
    for i = 1, #f do f[i] = Clean(f[i]) end
    local ob = GuildBankWatchDB.outbox
    ob[#ob + 1] = "GBW1;" .. table.concat(f, ";")
    if #ob > MAX_OUTBOX + 200 then TrimFront(ob, MAX_OUTBOX) end
end

local function ScheduleRefresh()
    if refreshPending then return end
    refreshPending = true
    C_Timer.After(1, function()
        refreshPending = false
        if ns.UI and ns.UI.Refresh then ns.UI:Refresh() end
    end)
end

-- Le choix des officiers sur un joueur ({ s, t, by }), ou nil (aucun, ou annulé : une annulation
-- garde son heure, s = "none", pour passer aussi chez les autres officiers).
function GBW.Verdict(guild, key)
    local v = guild and guild.verdicts and guild.verdicts[key]
    if v and v.s ~= "none" then return v end
    return nil
end

-- s : "ok" (validé : ne revient qu'en cas de récidive), "watch" (surveillé), "white" (liste blanche),
-- nil (plus de choix). Dit aussitôt aux officiers connectés (GBW.ShareVerdict) ; les autres l'ont en
-- revenant (GBW.ShareVerdicts).
function GBW.SetVerdict(guild, key, s)
    if not guild or not key then return end
    local v = { s = s or "none", t = GetServerTime(), by = Me() }
    local old = guild.verdicts[key]
    if old and (old.t or 0) >= v.t then v.t = old.t + 1 end     -- deux clics dans la même seconde
    guild.verdicts[key] = v
    GBW.infoVersion = GBW.infoVersion + 1
    if GBW.ShareVerdict then GBW.ShareVerdict(key, v) end
    if GBW.LiveTouch then GBW.LiveTouch(guild, key) end                       -- (3.5.0)
end

-- roster, prix ou réglage changé : regroupé en une seule mise à jour
function GBW:InfoChanged()
    if infoPending then return end
    infoPending = true
    C_Timer.After(1.5, function()
        infoPending = false
        GBW.infoVersion = GBW.infoVersion + 1
        if ns.UI and ns.UI.Refresh then ns.UI:Refresh() end
        if ns.MB then ns.MB.Update() end        -- (le bouton de la minicarte suit les rangs de confiance)
        if ns.Set and ns.Set:IsShown() then ns.Set:Refresh() end   -- (l'accès réglé par un autre officier)
    end)
end

local TOL = 3600 + 2 * SLACK      -- deux lectures d'une même ligne, par deux joueurs

-- v : 2 vérifiée (par défaut), 1 rapportée par le témoin rd
local function AddEntry(guild, e, v, rd)
    v = v or 2
    local u = StoreEntry(guild, e, v, rd)
    GBW.dataVersion = GBW.dataVersion + 1
    if v == 2 then          -- une ligne non vérifiée n'alerte personne et ne part pas vers Discord
        PushOutbox(e)
        GBW:CheckAlert(e)
    end
    ScheduleRefresh()
    return 1, u
end
GBW.AddEntry = AddEntry
GBW.StoreRaw = function(guild, t, kt, who, id, n, tab, name, ex, at, v, rd, cf)
    return Store(guild.E, t, kt, who, id, n, tab, name, ex, at, v, rd, cf)
end

-- ---------------------------------------------------------------------------
-- Confiance des lignes : témoins, confirmations, démentis
-- ---------------------------------------------------------------------------
local WITNESS_CAP = 300     -- lignes non vérifiées en attente au plus par témoin

-- (3.0) Les lignes reçues par l'historique avec la marque « datée à l'heure près », plus d'un jour après
-- leur heure (les autres se reconnaissent seules, voir History.lua, Encode) : guild.fine, des suites de
-- numéros de ligne { premier, dernier, premier, dernier... }. Les numéros ne font que monter et un
-- rattrapage entre d'un bloc : quelques nombres pour des milliers de lignes.
function GBW.MarkFine(guild, u)
    local FINE_MAX = 20000     -- (dans la fonction : le fichier est à sa limite de 200 variables locales)
    local f = guild.fine
    if not f then f = {}; guild.fine = f end
    local n = #f
    if n > 0 and u >= f[n - 1] and u <= f[n] + 1 then
        if u > f[n] then f[n] = u end
    elseif (n == 0 or u > f[n]) and n < FINE_MAX then
        f[n + 1], f[n + 2] = u, u
    end
end
function GBW.IsFine(guild, u)
    local f = guild.fine
    if not f or not u then return false end
    local lo, hi = 1, math.floor(#f / 2)
    while lo <= hi do
        local mid = math.floor((lo + hi) / 2)
        if u < f[2 * mid - 1] then hi = mid - 1
        elseif u > f[2 * mid] then lo = mid + 1
        else return true end
    end
    return false
end

-- (3.0) Le plafond ne compte que les lignes de ce témoin que nos lectures peuvent encore vérifier.
-- Un membre honnête qui lit souvent pendant qu'aucun officier ne lit voit ses lignes sortir du
-- journal avant toute lecture d'officier : elles restent non vérifiées, comptaient pour toujours, et
-- une fois 300 atteint tout ce qu'il lisait ensuite était jeté sans trou signalé. Au plafond, ses
-- lignes sont recomptées (une fois par minute au plus) : seules celles datées dans ce que chaque
-- journal montre encore, d'après la lecture la plus récente que nous en connaissons (les 25 lignes
-- les plus récentes de la séquence, de confiance ou des témoins, qui finit le plus tard), à une heure
-- près. Un témoin démenti garde l'ancien compte. (Ces lignes ne comptent dans aucun bilan.)
-- (Le compte total reste le total : recompté à sa place, il laissait passer 300 lignes de plus après
-- chaque recompte, sans limite pour un client modifié qui date ses lignes dans le passé. Le recompte
-- sert une minute, les lignes ajoutées depuis comptées en plus ; au-delà du plafond, WITNESS_DAY
-- lignes par jour au plus, quel que soit le recompte.)
function GBW.WitnessRoom(guild, sender)
    local WITNESS_DAY = 1000    -- (au-delà du plafond, lignes nouvelles par jour au plus de ce témoin)
    local total = guild.wcount[sender] or 0
    if total < WITNESS_CAP then return true end
    if (guild.liars[sender] or 0) > 0 then return false end
    local now = GetServerTime()
    local day = math.floor(now / 86400)
    guild.wday = guild.wday or {}
    local dn = guild.wday[sender]
    if not dn or dn.day ~= day then dn = { day = day, n = 0 }; guild.wday[sender] = dn end
    if dn.n >= WITNESS_DAY then return false end
    GBW.wroom = GBW.wroom or {}
    local last = GBW.wroom[sender]
    if last and last.at > now - 60 then
        local ok = last.n + (total - last.total) < WITNESS_CAP
        if ok then dn.n = dn.n + 1 end
        return ok
    end
    local horizon, best = {}, {}
    for _, all in ipairs({ guild.seq, guild.wseq or {} }) do
        for bucket, seq in pairs(all) do
            for _, seg in ipairs(seq) do
                local top, b = seg[#seg], best[bucket]
                if top and #seg >= FULL_LOG and (not b or top.t > b[#b].t) then best[bucket] = seg end
            end
        end
    end
    for bucket, seg in pairs(best) do
        local lo = seg[#seg].t
        for q = #seg - FULL_LOG + 1, #seg do if seg[q].t < lo then lo = seg[q].t end end
        horizon[bucket] = lo - TOL
    end
    local E, n = guild.E, 0
    local V, RD, T, KT, TAB = E.v, E.rd, E.t, E.kt, E.tab
    for i = 1, #T do
        if V[i] == 1 and RD[i] == sender then
            local info = GBW.KT[KT[i]]
            local h = horizon[(info.kind == "money") and "money" or ("tab" .. tostring(TAB[i]))]
            if not h or T[i] >= h then n = n + 1 end
        end
    end
    GBW.wroom[sender] = { at = now, n = n, total = total }
    if n < WITNESS_CAP then dn.n = dn.n + 1 end
    return n < WITNESS_CAP
end

-- ce qui identifie une action, tel que rangé dans l'archive
local function Fields(d)
    if d.kind == "money" then return EncodeKT("money", d.type), d.who or "", false, d.amount or 0, false, false end
    local tab = (type(d.tab) == "number") and d.tab or false
    return EncodeKT(d.kind, d.type), d.who or "", d.id or false, d.n or 0, tab, EncodeEx(d)
end

-- la partie "déplacement" d'ex (le reste, la chaîne d'objet, dépend de qui a lu)
local function MovesOf(ex)
    if not ex then return "" end
    return ex:match("^([^#]*)") or ""
end
GBW.MovesOf = MovesOf

-- La ligne de l'archive qui correspond à cette action, à "window" secondes près, pas encore
-- prise (claims, par numéro de ligne) ; want(i) filtre en plus. Renvoie son index.
-- newest : la plus récente possible (sinon la plus proche en heure).
local function Match(E, t, kt, who, id, n, tab, ex, claims, window, want, newest)
    local T, U = E.t, E.u
    local i = LowerBound(T, t - window)
    local last, hi, mv = #T, t + window, MovesOf(ex)
    local best, bd
    while i <= last and T[i] <= hi do
        if E.kt[i] == kt and E.who[i] == who and E.id[i] == id and E.n[i] == n and E.tab[i] == tab
            and MovesOf(E.ex[i]) == mv and not (claims and claims[U[i]]) and (not want or want(i)) then
            local dt = math.abs(T[i] - t)
            if newest or not bd or dt < bd then best, bd = i, dt end
        end
        i = i + 1
    end
    if best and claims then claims[U[best]] = true end
    return best
end
GBW.Match = Match

-- Apparie deux listes d'heures, chacune dans l'ordre du temps (TA : les lignes, TC : les copies
-- possibles) : une paire ne se fait qu'à TOL près (et si ok(x, y) le permet), deux paires ne se
-- croisent jamais, le plus de paires possible puis les plus proches en heure.
-- Renvoie pair[x] = y.
local function Assign(TA, TC, ok)
    local a, r, pair = #TA, #TC, {}
    if a == 0 or r == 0 then return pair end
    -- M : nombre de paires, D : écart total, sur les x premières lignes et y premières copies
    local M, D, S = {}, {}, {}
    local w1 = r + 1
    for x = 0, a do M[x * w1] = 0; D[x * w1] = 0 end
    for y = 0, r do M[y] = 0; D[y] = 0 end
    for x = 1, a do
        local tx = TA[x]
        for y = 1, r do
            local k = x * w1 + y
            local up, left = k - w1, k - 1
            local m, d, s = M[up], D[up], 1                  -- 1 : la ligne x reste seule
            if M[left] > m or (M[left] == m and D[left] < d) then m, d, s = M[left], D[left], 2 end
            local dt = math.abs(TC[y] - tx)
            if dt <= TOL and (not ok or ok(x, y)) then
                local dg = k - w1 - 1
                local m2, d2 = M[dg] + 1, D[dg] + dt
                if m2 > m or (m2 == m and d2 < d) then m, d, s = m2, d2, 3 end
            end
            M[k], D[k], S[k] = m, d, s
        end
    end
    local x, y = a, r
    while x > 0 and y > 0 do
        local s = S[x * w1 + y]
        if s == 3 then pair[x] = y; x, y = x - 1, y - 1
        elseif s == 2 then y = y - 1
        else x = x - 1 end
    end
    -- (3.0) Sans croiser deux paires, on en perd parfois une : une copie connue par deux lectures
    -- éloignées n'accepte que des lignes proches de la plus tardive, et rangée avant une copie de même
    -- heure connue par une seule lecture, la seule paire juste se croise. La ligne restée seule entrait
    -- comme une action de plus. Chaque ligne seule cherche donc encore une copie qui l'accepte, quitte
    -- à déplacer une paire déjà faite vers une autre copie qui accepte sa ligne (chemin augmentant) :
    -- les paires du calcul restent où elles peuvent, et leur nombre est le plus grand possible.
    -- (les copies à moins de TOL seulement, trouvées dans la liste triée ; et un plafond de travail,
    -- pour qu'une très longue série d'actions identiques ne fige jamais le jeu)
    if ok then
        local owner, budget = {}, 20000
        for px, py in pairs(pair) do owner[py] = px end
        local function augment(px, seen)
            local tx, cand = TA[px], {}
            local lo, hi = 1, r + 1
            while lo < hi do
                local mid = math.floor((lo + hi) / 2)
                if TC[mid] < tx - TOL then lo = mid + 1 else hi = mid end
            end
            for py = lo, r do
                if TC[py] > tx + TOL then break end
                budget = budget - 1
                if not seen[py] and ok(px, py) then cand[#cand + 1] = py end
            end
            table.sort(cand, function(p, q)
                if (owner[p] == nil) ~= (owner[q] == nil) then return owner[p] == nil end
                local dp, dq = math.abs(TC[p] - tx), math.abs(TC[q] - tx)
                if dp ~= dq then return dp < dq end
                return p < q
            end)
            for _, py in ipairs(cand) do
                if budget <= 0 then return false end
                if not seen[py] then
                    seen[py] = true
                    local was = owner[py]
                    if not was or augment(was, seen) then
                        owner[py], pair[px] = px, py
                        return true
                    end
                end
            end
            return false
        end
        for px = 1, a do
            if budget <= 0 then break end
            if not pair[px] then augment(px, {}) end
        end
    end
    return pair
end
GBW.Assign = Assign

-- ---------------------------------------------------------------------------
-- Une action, une ligne
-- ---------------------------------------------------------------------------
-- Une même action nous arrive par plusieurs chemins : nos lectures, celles des autres officiers,
-- celles des membres, l'historique qu'un officier nous envoie. Nos séquences de confiance (le
-- journal de chaque onglet, recollé) disent combien de fois une action a eu lieu ; l'archive ne
-- doit pas en tenir plus.

-- la signature, celle des séquences de journal, d'une ligne de l'archive (hors déplacements)
local function SigOf(kt, who, id, name, n)
    local info = GBW.KT[kt]
    if info.kind == "money" then return MoneySig(info.type, who, n) end
    return ItemSig(info.type, who, id or nil, name or nil, n)
end

-- les heures, triées, des lignes de cette signature dans nos séquences de confiance de l'onglet,
-- entre lo et hi (skip : des éléments à ne pas compter ; bare : seulement celles qui ne tiennent
-- pas de ligne d'archive par son numéro)
local function SeqTimes(guild, bucket, sig, lo, hi, skip, bare)
    local out = {}
    for _, seg in ipairs(guild.seq[bucket] or out) do
        for q = 1, #seg do
            local el = seg[q]
            if el.sig == sig and el.t >= lo and el.t <= hi and not (skip and skip[el]) and not (bare and el.u) then
                out[#out + 1] = el.t
            end
        end
    end
    table.sort(out)
    return out
end
GBW.SigOf = SigOf
GBW.SeqTimes = SeqTimes

-- les numéros des lignes d'archive que tiennent les lignes de nos séquences de confiance de l'onglet
local function Taken(guild, bucket)
    local out = {}
    for _, seg in ipairs(guild.seq[bucket] or out) do
        for q = 1, #seg do
            local u = seg[q].u
            if u then out[u] = true end
        end
    end
    return out
end
GBW.Taken = Taken

-- Toutes les heures connues d'une ligne d'archive : la sienne, et celles que lui ont données les
-- lectures qui la tiennent (lignes de nos séquences de confiance et de celles des témoins). Chaque
-- lecture date une action entre son heure vraie et une heure plus tard : deux lectures de la même
-- action ne diffèrent donc jamais de plus d'une heure, et une ligne à plus de TOL d'une seule de
-- ces heures est une autre action, même si elle est proche de la ligne d'archive.
-- Renvoie span[u] = { la plus petite, la plus grande } pour les lignes tenues par une séquence.
local function Spans(guild, bucket)
    local span = {}
    local function take(seq)
        if not seq then return end
        for _, seg in ipairs(seq) do
            for q = 1, #seg do
                local el = seg[q]
                if el.u then
                    local s = span[el.u]
                    if not s then span[el.u] = { el.t, el.t }
                    else
                        if el.t < s[1] then s[1] = el.t end
                        if el.t > s[2] then s[2] = el.t end
                    end
                end
            end
        end
    end
    take(guild.seq[bucket])
    take(guild.wseq[bucket])
    return span
end
GBW.Spans = Spans

-- Pour ranger deux lignes d'archive de même heure (deux actions identiques lues ensemble) dans
-- l'ordre où elles ont eu lieu : la plus petite heure que nos lectures connaissent à chacune.
local function Rank(span, u, tc)
    local s = span[u]
    return (s and s[1] < tc) and s[1] or tc
end
GBW.Rank = Rank

-- la ligne d'heure t peut-elle être la même action que la ligne d'archive (son heure tc, son numéro u) ?
-- g : la précision de la ligne lue (Granularity de son âge) quand on la connaît. (3.0) Une lecture date
-- une action à son heure ou après, jamais avant : l'action d'une ligne lue datée t a eu lieu après
-- t - g - SLACK, et toute heure connue de sa ligne d'archive est à cette heure ou après. TOL (deux
-- latences) laissait une ligne neuve d'une seconde rafale, lue à moins d'une heure, prendre la ligne
-- d'une action identique de la première, 3798 s plus tôt.
local function Fits(span, u, tc, t, g)
    local s = span[u]
    local lo, hi = tc, tc
    if s then
        if s[1] < lo then lo = s[1] end
        if s[2] > hi then hi = s[2] end
    end
    if g and lo <= t - g - SLACK then return false end
    return t <= lo + TOL and t >= hi - TOL
end
GBW.Fits = Fits

-- Les lignes neuves d'un morceau de journal (W[i] pour i dans idx, dans l'ordre du journal),
-- rapprochées des copies que l'archive a déjà : celles qui ne sont sûres que par des témoins, et
-- les lignes vérifiées qu'aucune ligne de nos séquences de confiance ne tient déjà (elles sont
-- venues par l'historique d'un autre : sans cela, la lecture suivante les compterait deux fois).
-- Une ligne de séquence tient sa ligne d'archive par son numéro (el.u, et son heure el.et : posés
-- quand elle y entre ou y est reconnue, ou retrouvés par LinkSeq) ; celles qui n'en ont pas
-- encore tiennent chacune la ligne vérifiée encore libre la plus proche en heure.
-- fresh : les éléments de séquence de ces lignes neuves, qui ne tiennent encore aucune copie.
-- Pour chaque sorte d'action, une paire ne se fait qu'à TOL près et deux paires ne se croisent
-- jamais (deux actions identiques gardent leur ordre des deux côtés) ; on fait le plus de
-- paires possible, puis les plus proches en heure. Rapprocher ligne par ligne se trompe quand
-- une seule de deux actions identiques est déjà connue : la première prendrait sa copie.
-- Renvoie found[i] = index de la copie dans l'archive.
-- loose : même les copies que nos séquences tiennent sont à prendre (voir Rematch).
local function MatchAll(guild, bucket, W, idx, claims, fresh, loose, allow)
    local E = guild.E
    local found, groups, keys = {}, {}, {}
    for _, i in ipairs(idx) do
        local kt, who, id, n, tb, ex = Fields(W[i].data)
        local key = table.concat({ kt, who, tostring(id), tostring(n), tostring(tb), MovesOf(ex) }, "|")
        local g = groups[key]
        if not g then
            g = { kt = kt, who = who, id = id, n = n, tab = tb, mv = MovesOf(ex), lo = W[i].t, hi = W[i].t,
                sig = W[i].sig, move = W[i].data.type == "move" }
            groups[key] = g
            keys[#keys + 1] = key
        end
        g[#g + 1] = i
        if W[i].t < g.lo then g.lo = W[i].t end
        if W[i].t > g.hi then g.hi = W[i].t end
    end
    local T, U, V, CF = E.t, E.u, E.v, E.cf
    local taken, span = Taken(guild, bucket), Spans(guild, bucket)
    for _, key in ipairs(keys) do
        local g = groups[key]
        -- les copies de cette sorte d'action autour de ces lignes, dans l'ordre du temps ;
        -- held : celles qu'une ligne de nos séquences de confiance tient déjà
        local near, held, free, freeT = {}, {}, {}, {}
        local j, last, far = LowerBound(T, g.lo - 3 * TOL), #T, g.hi + 3 * TOL
        while j <= last and T[j] <= far do
            if E.kt[j] == g.kt and E.who[j] == g.who and E.id[j] == g.id and E.n[j] == g.n
                and E.tab[j] == g.tab and MovesOf(E.ex[j]) == g.mv and V[j] ~= -1 then
                local k = #near + 1
                near[k] = j
                if taken[U[j]] then
                    if not loose then held[k] = true end
                elseif V[j] == 2 and CF[j] == false and not loose then
                    -- (un déplacement se lit dans deux onglets : ses lignes vérifiées ne sont jamais reprises)
                    if g.move then held[k] = true else free[#free + 1] = k; freeT[#freeT + 1] = T[j] end
                end
            end
            j = j + 1
        end
        if #free > 0 then
            local els = SeqTimes(guild, bucket, g.sig, g.lo - 2 * TOL, g.hi + 2 * TOL, fresh, true)
            for x in pairs(Assign(freeT, els)) do held[free[x]] = true end
        end
        local C, TC = {}, {}
        for k, c in ipairs(near) do
            if ((allow and allow[U[c]]) or (not held[k] and not claims[U[c]])) and T[c] >= g.lo - TOL and T[c] <= g.hi + TOL then
                C[#C + 1] = c
            end
        end
        -- (deux copies de même heure : dans l'ordre des heures que nos lectures leur connaissent)
        table.sort(C, function(a, b)
            if T[a] ~= T[b] then return T[a] < T[b] end
            local ra, rb = Rank(span, U[a], T[a]), Rank(span, U[b], T[b])
            if ra ~= rb then return ra < rb end
            return a < b
        end)
        for y = 1, #C do TC[y] = T[C[y]] end
        if #C > 0 then
            local TA = {}
            for x = 1, #g do TA[x] = W[g[x]].t end
            local pair = Assign(TA, TC, function(x, y)
                return Fits(span, U[C[y]], TC[y], TA[x], Granularity(W[g[x]].o))
            end)
            for x, y in pairs(pair) do
                found[g[x]] = C[y]
                claims[U[C[y]]] = true
            end
        end
    end
    return found
end

-- un objet que le jeu n'a pas donné (voir Same) : la ligne n'a ni numéro ni nom d'objet
local function Blank(d)
    return d.kind == "item" and d.type ~= "move" and not d.id
end

-- Un journal qui ne se recolle sur rien de connu (unglued) alors que l'archive a déjà presque
-- toutes ses lignes est un journal déjà lu, que quelque chose a empêché de recoller (un client qui
-- lit une ligne autrement, une version d'avant). Jusqu'à la 2.5.1, toutes ses lignes entraient
-- alors une seconde fois, vérifiées : les copies que nos séquences tiennent étaient écartées,
-- comme « d'autres actions du même journal ». Dans ce cas seulement, ses lignes sont rapprochées
-- de toutes les copies, et seul ce que l'archive n'a pas entre.
-- (au moins quatre lignes sur cinq déjà là ; toutes, pour un journal de moins de cinq lignes)
local REREAD_MIN, REREAD_SHARE = 5, 0.8
local function Rematch(guild, bucket, W, list, claims, fresh, unglued)
    if unglued and #list > 0 then
        local c = {}
        for u in pairs(claims) do c[u] = true end
        local found, n = MatchAll(guild, bucket, W, list, c, fresh, true), 0
        for _ in pairs(found) do n = n + 1 end
        if n >= ((#list >= REREAD_MIN) and REREAD_SHARE * #list or #list) then
            for u in pairs(c) do claims[u] = true end
            return found
        end
    end
    return MatchAll(guild, bucket, W, list, claims, fresh)
end

-- (3.0) Après tous les rapprochements des lignes neuves d'un morceau de journal (list) : pour
-- chaque sorte d'action dont une ligne reste sans copie, une autre répartition des copies entre les
-- lignes de cette sorte (celles qu'elles tiennent, et les libres) en donne-t-elle à plus de lignes ?
-- Elle est prise si chaque ligne qui en avait une en garde une. Un rapprochement par la place des
-- lignes chez un témoin (GBW.WitnessLink) peut donner à une ligne la seule copie possible d'une
-- autre (un lien du témoin croisé plus tôt, quand il était seul à lire l'une des deux) : l'autre
-- entrerait en double. (une fonction de GBW : ce fichier a atteint ses 200 variables locales)
function GBW.MorePairs(guild, bucket, W, list, found, claims, fresh)
    local groups, keys = {}, {}
    for _, i in ipairs(list) do
        local kt, who, id, n, tb, ex = Fields(W[i].data)
        local key = table.concat({ kt, who, tostring(id), tostring(n), tostring(tb), MovesOf(ex) }, "|")
        local g = groups[key]
        if not g then g = { open = 0, got = 0 }; groups[key] = g; keys[#keys + 1] = key end
        g[#g + 1] = i
        if found[i] then g.got = g.got + 1 else g.open = g.open + 1 end
    end
    local U = guild.E.u
    for _, key in ipairs(keys) do
        local g = groups[key]
        if g.open > 0 and g.got > 0 then
            local allow, c = {}, {}
            for u in pairs(claims) do c[u] = true end
            for x = 1, #g do
                local j = found[g[x]]
                if j then allow[U[j]] = true; c[U[j]] = nil end
            end
            local alt, n, keep = MatchAll(guild, bucket, W, g, c, fresh, nil, allow), 0, true
            for x = 1, #g do
                if alt[g[x]] then n = n + 1 elseif found[g[x]] then keep = false end
            end
            if keep and n > g.got then
                for x = 1, #g do
                    local j = found[g[x]]
                    if j then claims[U[j]] = nil end
                end
                for x = 1, #g do
                    local i = g[x]
                    found[i] = alt[i]
                    if alt[i] then claims[U[alt[i]]] = true end
                end
            end
        end
    end
end

-- Les lignes « en retard » d'un morceau de journal (lues avant sans leur objet, qui le reçoivent)
-- rapprochées de leurs copies. Une ligne en retard est plus ancienne que les lignes neuves du même
-- morceau : seule, elle prendrait la copie la plus proche en heure, qui peut être celle d'une
-- action identique plus récente lue dans ce même morceau, et la ligne neuve de cette action
-- entrerait une seconde fois (3.0). Elles sont donc rapprochées avec les lignes neuves de la
-- même action, dans l'ordre du journal ; pour chaque action, ce rangement commun n'est gardé que
-- s'il donne aux lignes en retard autant de copies que seules. Seules les copies des lignes en
-- retard sont prises ici (claims) : les lignes neuves passent ensuite par Rematch.
-- (une fonction de GBW : ce fichier a atteint les 200 variables locales permises à son niveau)
function GBW.MatchLate(guild, bucket, W, late, list, claims, fresh, barred)
    local lateSig, isLate, joint = {}, {}, {}
    for _, i in ipairs(late) do lateSig[W[i].sig] = true; isLate[i] = true; joint[#joint + 1] = i end
    local extra = false
    for _, i in ipairs(list) do
        if lateSig[W[i].sig] then joint[#joint + 1] = i; extra = true end
    end
    -- ((3.0) barred : les copies que les séquences des témoins tiennent à une autre ligne de W,
    -- voir GBW.WitnessRows ; elles ne sont prises ici par aucune ligne)
    local c1 = {}
    for u in pairs(claims) do c1[u] = true end
    if barred then for u in pairs(barred) do c1[u] = true end end
    local found = MatchAll(guild, bucket, W, late, c1, fresh, true)
    if extra then
        table.sort(joint)
        local c2 = {}
        for u in pairs(claims) do c2[u] = true end
        if barred then for u in pairs(barred) do c2[u] = true end end
        local both = MatchAll(guild, bucket, W, joint, c2, fresh, true)
        local n1, n2 = {}, {}
        for i in pairs(found) do local s = W[i].sig; n1[s] = (n1[s] or 0) + 1 end
        for i in pairs(both) do
            if isLate[i] then local s = W[i].sig; n2[s] = (n2[s] or 0) + 1 end
        end
        local f = {}
        for _, i in ipairs(late) do
            local s = W[i].sig
            if (n2[s] or 0) >= (n1[s] or 0) then f[i] = both[i] else f[i] = found[i] end
        end
        found = f
    end
    for _, j in pairs(found) do claims[guild.E.u[j]] = true end
    return found
end

-- Une ligne recollée sur une ligne de séquence lue sans son objet lui donne son objet.
-- Renvoie les lignes de W (leurs index) qui viennent d'en donner un.
local function GiveItems(W)
    local given = {}
    for i = 1, #W do
        local w = W[i]
        local el = w.el
        if el and el.sig ~= w.sig and el.sig:find(NOITEM, 1, true) and not w.sig:find(NOITEM, 1, true) then
            local a1, a2, _, a4 = el.sig:match("^([^|]*)|([^|]*)|([^|]*)|(.*)$")
            local item = w.sig:match("^[^|]*|[^|]*|([^|]*)|")
            if a1 and item then
                el.sig = a1 .. "|" .. a2 .. "|" .. item .. "|" .. a4
                given[#given + 1] = i
            end
        end
    end
    return given
end

-- Une ligne est confirmée : par un lecteur de confiance (by absent) ou par un second témoin
-- (by, différent de celui qui l'a rapportée). Une ligne vérifiée par deux témoins et vue
-- ensuite par un lecteur de confiance ne peut plus être démentie.
-- Une ligne relayée (rd commence par "*" : reçue dans l'historique d'un témoin, qui la tient
-- peut-être d'un autre) ne se vérifie que par un lecteur de confiance : sinon un tricheur
-- ferait valider sa fausse ligne en la renvoyant après qu'un témoin honnête l'a relayée.
local function Verify(guild, i, by)
    local E = guild.E
    local v, rd = E.v[i], E.rd[i]
    if v == 2 and E.cf[i] and not by then
        E.rd[i], E.cf[i] = false, false
        return true
    end
    if v ~= 1 or (by and by == rd) then return false end
    if by and rd and rd:sub(1, 1) == "*" then return false end
    if rd and guild.wcount[rd] then guild.wcount[rd] = math.max(0, guild.wcount[rd] - 1) end
    E.v[i] = 2
    if by then E.cf[i] = by else E.rd[i], E.cf[i] = false, false end
    -- (3.0) proposée à nouveau par l'historique : un officier qui l'a reçue non vérifiée avant
    -- ce changement l'apprend à sa prochaine demande (guild.again, voir GBW.Retime : son heure
    -- d'arrivée ne change pas, Reconcile s'en sert)
    do
        local now = GetServerTime()
        guild.again = guild.again or {}
        guild.again[E.u[i]] = now
        if now > (E.maxAt or 0) then E.maxAt = now end
    end
    GBW.dataVersion = GBW.dataVersion + 1
    -- (GBW.noOutbox : la vérification de l'historique confirme de vieilles lignes d'un coup, History.lua)
    if not GBW.noOutbox then PushOutbox(GBW:Entry(guild, i)) end
    ScheduleRefresh()
    return true
end
GBW.Verify = Verify

-- Un journal lu par un lecteur de confiance montre tout ce qui s'est passé dans l'onglet
-- entre sa première et sa dernière ligne. Une ligne de témoin placée à coup sûr dans cet
-- intervalle (les heures du jeu sont arrondies à l'heure) et qui n'y est pas est fausse :
-- elle est démentie, et ceux qui l'ont rapportée ou confirmée en répondent.
local function Contradict(guild, bucket, W)
    local n = #W
    if n < 2 then return end
    local lo, hi = W[1].t + 3600 + SLACK, W[n].t - 3600 - SLACK
    if lo >= hi then return end
    local E = guild.E
    local T, V, KT, TAB, CF, RD = E.t, E.v, E.kt, E.tab, E.cf, E.rd
    local money = (bucket == "money")
    local tab = (not money) and tonumber(bucket:match("^tab(%d+)$")) or nil
    local i, last, changed = LowerBound(T, lo), #T, false
    while i <= last and T[i] <= hi do
        local v = V[i]
        if v == 1 or (v == 2 and CF[i]) then
            local kt = KT[i]
            local info = GBW.KT[kt]
            local here = (money and info.kind == "money") or (not money and info.kind == "item" and TAB[i] == tab)
            -- (une ligne lue sans son objet, voir Same : jamais démentie ; et si c'est le journal
            -- du lecteur de confiance qui a une ligne sans objet, elle peut être celle du témoin)
            if here and info.type ~= "move" and (money or E.id[i]) then
                local seen = false
                for _, w in ipairs(W) do
                    if math.abs(w.t - T[i]) <= TOL then
                        local wkt, wwho, wid, wn, wtab = Fields(w.data)
                        if wkt == kt and (wwho == E.who[i] or wwho == UNKNOWN or E.who[i] == UNKNOWN)
                            and (wid == E.id[i] or (not money and not wid)) and wn == E.n[i] and wtab == TAB[i] then
                            seen = true
                            break
                        end
                    end
                end
                if not seen then
                    V[i] = -1
                    local rd, cf = RD[i], CF[i]
                    if rd and rd:sub(1, 1) ~= "*" then      -- qui l'a seulement relayée n'en répond pas
                        guild.liars[rd] = (guild.liars[rd] or 0) + 1
                        if v == 1 and guild.wcount[rd] then guild.wcount[rd] = math.max(0, guild.wcount[rd] - 1) end
                    end
                    if cf then guild.liars[cf] = (guild.liars[cf] or 0) + 1 end
                    changed = true
                end
            end
        end
        i = i + 1
    end
    if changed then
        GBW.dataVersion = GBW.dataVersion + 1
        GBW:InfoChanged()
        ScheduleRefresh()
    end
end
-- Les lignes de séquence sans numéro (celles d'avant la 2.5.1, les fins de séquence reçues d'un
-- officier) : chacune prend la ligne d'archive de la même action rangée à la même seconde
-- qu'elle (celle que sa lecture a créée), si aucune autre ne la tient.
local function LinkSeq(guild, bucket)
    local seq = guild.seq[bucket]
    if not seq then return end
    local E = guild.E
    local T, KT, V, TAB, U = E.t, E.kt, E.v, E.tab, E.u
    local money = (bucket == "money")
    local tab = (not money) and tonumber(bucket:match("^tab(%d+)$")) or nil
    local taken, last = Taken(guild, bucket), #T
    for _, seg in ipairs(seq) do
        for q = 1, #seg do
            local el = seg[q]
            -- (une ligne de séquence lue sans son objet ne tient aucune ligne d'archive : voir FixBlank)
            if not el.u and not el.sig:find(NOITEM, 1, true) then
                local i = LowerBound(T, el.t)
                while i <= last and T[i] == el.t do
                    if V[i] ~= -1 and not taken[U[i]] then
                        local info = GBW.KT[KT[i]]
                        if ((money and info.kind == "money") or (not money and info.kind == "item" and TAB[i] == tab))
                            and SigOf(KT[i], E.who[i], E.id[i], E.name[i], E.n[i]) == el.sig then
                            el.u, el.et = U[i], T[i]
                            taken[U[i]] = true
                            break
                        end
                    end
                    i = i + 1
                end
            end
        end
    end
end

-- à la connexion, et après un tour d'historique (les lignes des fins de séquence viennent d'arriver)
-- (3.0) La ligne de nos séquences de confiance d'heure t et de cette sorte, qui ne tient encore
-- aucune ligne d'archive (la fin de séquence d'un officier, son heure celle de sa ligne d'archive),
-- tient désormais la ligne u (d'heure et) : l'historique de cet officier vient de la reconnaître.
function GBW.LinkTo(guild, bucket, sig, t, u, et)
    local target
    for _, seg in ipairs(guild.seq[bucket] or {}) do
        for q = 1, #seg do
            local el = seg[q]
            -- (une ligne d'archive déjà tenue par une ligne de nos séquences ne l'est pas par une seconde :
            -- deux lignes du même journal sont deux actions)
            if el.u == u then return false end
            if not target and el.t == t and not el.u and el.sig == sig then target = el end
        end
    end
    if not target then return false end
    target.u, target.et = u, et
    return true
end

function GBW.LinkAll(guild)
    for bucket in pairs(guild.seq) do
        if bucket == "money" or bucket:find("^tab%d+$") then LinkSeq(guild, bucket) end
    end
end

-- Un morceau de journal lu par un lecteur de confiance montre tout ce qui s'est passé dans
-- l'onglet entre sa première et sa dernière ligne. L'archive ne peut donc pas y tenir plus de
-- lignes d'une action que ce morceau n'en montre. Celles en trop sont la même action entrée
-- plusieurs fois (jusqu'à la 2.5.0 : par l'historique d'un officier et par la lecture d'un membre
-- arrivée pendant son envoi, puis recopiée d'officier en officier) : elles sont retirées, la moins
-- sûre d'abord, sans accuser personne.
-- Seulement d'après le morceau lui-même, tel qu'il a été lu, compté ligne par ligne : jamais
-- d'après nos séquences gardées, dont le recollage peut cacher un trou (deux actions identiques
-- à moins d'une heure prises pour une seule), ce qui ferait retirer une vraie ligne. Et seulement
-- là où c'est prouvé : à plus d'une heure de ses deux bouts (les heures du jeu sont arrondies à
-- l'heure), pour une action qu'il montre au moins une fois, datée à l'heure près.
-- upTo : une lecture entière, que le serveur vient de nous donner, montre tout jusqu'à son instant.
-- Renvoie le nombre de lignes retirées.
local function Reconcile(guild, bucket, W, upTo)
    local n = #W
    if n < 2 then return 0 end
    -- les lignes du morceau par sorte d'action ; vague : datées au jour près
    local lines, vague = {}, {}
    local first, newest = W[1], W[1]
    for i = 1, n do
        local w = W[i]
        if w.t < first.t then first = w end
        if w.t > newest.t then newest = w end
        local d = w.data
        -- un nom que le jeu n'a pas encore donné : cette ligne pourrait être n'importe laquelle
        if d.who == UNKNOWN and d.type ~= "depositSummary" then return 0 end
        if Blank(d) then return 0 end        -- de même : un objet que le jeu n'a pas donné
        if d.type ~= "move" then
            local l = lines[w.sig]
            if not l then l = {}; lines[w.sig] = l end
            l[#l + 1] = w.t
            if not w.o or w.o >= 86400 then vague[w.sig] = true end
        end
    end
    local start = first.t + SLACK
    local lo = start + 3600
    local hi = newest.t - Granularity(newest.o) - SLACK
    if upTo and upTo > hi then hi = upTo end
    if lo > hi then return 0 end
    local E = guild.E
    local T, KT, V, TAB, AT, CF, U = E.t, E.kt, E.v, E.tab, E.at, E.cf, E.u
    local money = (bucket == "money")
    local tab = (not money) and tonumber(bucket:match("^tab(%d+)$")) or nil
    -- les lignes de l'onglet dans cet intervalle, par sorte d'action
    local groups, order = {}, {}
    local i, last = LowerBound(T, lo), #T
    while i <= last and T[i] <= hi do
        if V[i] ~= -1 then
            local info = GBW.KT[KT[i]]
            local here = (money and info.kind == "money") or (not money and info.kind == "item" and TAB[i] == tab)
            -- (une ligne entrée plus d'un jour après son heure a peut-être été datée au jour près :
            -- elle ne compte que si elle reste après le début du morceau avec cette marge)
            if here and info.type ~= "move" and (AT[i] - T[i] < 86400 or T[i] - 86400 - 3600 >= start) then
                local sig = SigOf(KT[i], E.who[i], E.id[i], E.name[i], E.n[i])
                if lines[sig] and not vague[sig] then
                    local g = groups[sig]
                    if not g then g = {}; groups[sig] = g; order[#order + 1] = sig end
                    g[#g + 1] = i
                end
            end
        end
        i = i + 1
    end
    local drop, dropped = {}, 0
    local taken
    for _, sig in ipairs(order) do
        local g = groups[sig]
        if #g > 1 then
            local els = lines[sig]
            table.sort(els)
            local function paired(skip)
                local TC, m = {}, 0
                for x = 1, #g do if x ~= skip and not drop[g[x]] then TC[#TC + 1] = T[g[x]] end end
                for _ in pairs(Assign(TC, els)) do m = m + 1 end
                return m, #TC
            end
            local m, left = paired(nil)
            if left > m then
                -- d'abord celles qu'aucune ligne de nos séquences ne tient par son numéro, la moins
                -- sûre d'abord, puis la dernière entrée ; jamais une ligne dont le retrait en
                -- laisserait une autre sans sa place dans le morceau
                taken = taken or Taken(guild, bucket)
                local cand = {}
                for x = 1, #g do cand[x] = x end
                local function rank(x)
                    local j = g[x]
                    return (taken[U[j]] and 3 or 0) + ((V[j] == 1) and 0 or ((CF[j] ~= false) and 1 or 2))
                end
                table.sort(cand, function(a, b)
                    local ra, rb = rank(a), rank(b)
                    if ra ~= rb then return ra < rb end
                    if AT[g[a]] ~= AT[g[b]] then return AT[g[a]] > AT[g[b]] end
                    return g[a] > g[b]
                end)
                for _, x in ipairs(cand) do
                    if left <= m then break end
                    if paired(x) == m then
                        drop[g[x]] = true
                        dropped, left = dropped + 1, left - 1
                    end
                end
            end
        end
    end
    if dropped == 0 then return 0 end
    for j in pairs(drop) do
        local rd = E.rd[j]
        if V[j] == 1 and rd and guild.wcount[rd] then guild.wcount[rd] = math.max(0, guild.wcount[rd] - 1) end
    end
    local total = #T
    for _, c in ipairs(COLS) do
        local col, out = E[c], {}
        for j = 1, total do if not drop[j] then out[#out + 1] = col[j] end end
        E[c] = out
    end
    guild.dedup = (guild.dedup or 0) + dropped        -- pour /gbw status
    GBW.dataVersion = GBW.dataVersion + 1
    ScheduleRefresh()
    return dropped
end

GBW.PushOutbox = PushOutbox
GBW.ScheduleRefresh = ScheduleRefresh
GBW.TOL = TOL
GBW.SLACK = SLACK
GBW.Me = Me
GBW.HPREFIX = HPREFIX
GBW.PREFIX = PREFIX               -- (les recettes, RecipeShare.lua)

-- Un déplacement entre onglets peut apparaître dans le journal des 2 onglets.
local function IsMoveMirror(guild, s, tab)
    local moves = guild.moves
    for i = #moves, 1, -1 do
        local mv = moves[i]
        if not mv.mirrored and mv.tab ~= tab and Same(mv, s) then
            mv.mirrored = true
            return true
        end
    end
    moves[#moves + 1] = { sig = s.sig, t = s.t, o = s.o, tab = tab }
    TrimFront(moves, MOVES_KEEP)
    return false
end

-- ---------------------------------------------------------------------------
-- Recollage des journaux
-- ---------------------------------------------------------------------------
-- Pour chaque onglet on garde une copie du journal (les SEQ_KEEP dernières lignes),
-- découpée en "segments" continus. Chaque nouveau journal lu (par nous ou reçu d'un
-- autre officier) est recollé dessus : ce qui recouvre est déjà connu, le reste est nouveau.

local function SeqCount(seq)
    local n = 0
    for _, seg in ipairs(seq) do n = n + #seg end
    return n
end

-- L'élément q du segment correspond à W[q + k]. Renvoie k et la taille du recouvrement.
-- Le journal est une file (on ajoute à la fin, on retire au début) et une lecture à nous le
-- montre en entier : rien d'inconnu ne peut y précéder une ligne qui était déjà en tête d'une
-- lecture précédente (seg.head). Un recollage qui l'exigerait est un faux, dû au hasard
-- (des actions identiques à moins d'une heure d'écart, après un débordement).
-- Sans aucun recollage exact, une ligne qui ne ressemble pas est tolérée sur au moins PLACE_MIN
-- lignes recollées. Une ligne de séquence peut porter une heure fausse (de deux actions identiques
-- du même joueur à une heure d'écart, l'une a pris l'heure de l'autre : les heures du jeu sont
-- arrondies à l'heure) : à elle seule, elle empêchait tout journal qui la recouvre de se recoller,
-- chez nous et chez ceux à qui nous envoyons notre fin de séquence, et toutes les lignes de ce
-- journal entraient une seconde fois.
-- Renvoie aussi, pour un recollage toléré, la place dans le segment de la ligne tolérée quand ce
-- n'est pas seulement son heure qui diffère : celle du journal est alors une autre ligne, neuve.
local PLACE_MIN = 6
local function Place(seg, W, whole)
    local L, n = #seg, #W
    local bestK, bestOv = nil, 0
    local lastK = n - 1
    if whole == true and seg.head == true then lastK = 0 end
    -- (3.0) Une lecture date une ligne en retard de moins de sa précision, jamais en avance : ce
    -- qui vient avant le journal n'est pas daté après lui, ce qui vient après n'est pas daté avant lui,
    -- au-delà de cette précision. Un recollage qui l'exigerait est un faux (une lecture à nous d'une
    -- rafale, 24 lignes dans la même heure, était placée au milieu d'un long segment : 23 éléments plus
    -- anciens restaient après notre ligne la plus récente).
    local wLate, wEarly = -math.huge, math.huge
    for i = 1, n do
        local v = W[i].t - Granularity(W[i].o) - SLACK
        if v > wLate then wLate = v end
        if W[i].t < wEarly then wEarly = W[i].t end
    end
    local after, before = {}, {}
    local m = math.huge
    for q = L, 1, -1 do
        if seg[q].t < m then m = seg[q].t end
        after[q] = m
    end
    m = -math.huge
    for q = 1, L do
        local v = seg[q].t - Granularity(seg[q].o) - SLACK
        if v > m then m = v end
        before[q] = m
    end
    local function inOrder(k)
        local q = n - k + 1                   -- le premier élément après le journal
        if q <= L and after[q] < wLate then return false end
        q = -k                                -- le dernier élément avant le journal
        if q >= 1 and before[q] > wEarly then return false end
        return true
    end
    for k = -(L - 1), lastK do
        local qa = math.max(1, 1 - k)
        local qb = math.min(L, n - k)
        local ov = qb - qa + 1
        if ov > bestOv and inOrder(k) then
            local ok = true
            for q = qa, qb do
                if not Same(seg[q], W[q + k]) then ok = false; break end
            end
            if ok then bestK, bestOv = k, ov end
        end
    end
    if bestK or L < PLACE_MIN or n < PLACE_MIN then return bestK, bestOv end
    local other
    for k = -(L - 1), lastK do
        local qa = math.max(1, 1 - k)
        local qb = math.min(L, n - k)
        local ov = qb - qa + 1
        if ov >= PLACE_MIN and ov > bestOv and inOrder(k) then
            local bad, diff = 0, nil
            for q = qa, qb do
                if not Same(seg[q], W[q + k]) then
                    bad = bad + 1
                    if bad > 1 then break end
                    if not SameSig(seg[q].sig, W[q + k].sig) then diff = q end
                end
            end
            if bad <= 1 then bestK, bestOv, other = k, ov, diff end
        end
    end
    return bestK, bestOv, other
end

local function Reverse(t)
    local r = {}
    for i = #t, 1, -1 do r[#r + 1] = t[i] end
    return r
end

-- On veut la plus ancienne ligne en premier. Dès qu'un journal couvre plusieurs heures,
-- on apprend dans quel sens Blizzard le renvoie, et on s'en sert ensuite quand toutes
-- les lignes sont dans la même heure (sens impossible à deviner sinon).
local function Orient(W, guild)
    local n = #W
    if n < 2 then return W end
    local db = GuildBankWatchDB
    if W[1].t ~= W[n].t then
        local order = (W[1].t < W[n].t) and "asc" or "desc"
        if db.apiOrder == nil then
            db.apiOrder = order
            if order == "desc" then
                -- ce qu'on a rangé avant de connaître le sens l'a été à l'envers
                for _, seq in pairs(guild.seq) do
                    for _, seg in ipairs(seq) do
                        local r = Reverse(seg)
                        for i = 1, #r do seg[i] = r[i] end
                        seg.head = nil
                    end
                end
            end
        end
        if order == "desc" then return Reverse(W) end
        return W
    end
    if db.apiOrder == "desc" then return Reverse(W) end
    return W
end

-- le sens appris dans l'ordre : les têtes "à confirmer" sont sûres
local function ConfirmHeads(guild)
    if GuildBankWatchDB.apiOrder ~= "asc" or guild.headsConfirmed then return end
    for _, seq in pairs(guild.seq) do
        for _, seg in ipairs(seq) do
            if seg.head == "maybe" then seg.head = true end
        end
    end
    guild.headsConfirmed = true
end

local function TrimSeq(seq, keep)
    while #seq > MAX_SEGMENTS do table.remove(seq, 1) end
    local extra = SeqCount(seq) - (keep or SEQ_KEEP)
    while extra > 0 and #seq > 0 do
        local first = seq[1]
        if #first <= extra then
            extra = extra - #first
            table.remove(seq, 1)
        else
            TrimFront(first, #first - extra)
            extra = 0
        end
    end
end

-- Recolle W (plus ancienne ligne en premier) sur seq.
-- Renvoie les index de W qui sont nouveaux, true si un trou vient d'apparaître, et true si
-- le recollage avec le plus récent ne tient qu'à une seule ligne, la plus ancienne de W :
-- après un débordement, elle peut ressembler par hasard à la dernière connue.
-- (3.0) De même s'il ne tient qu'à des lignes identiques en tête de W : décalé d'une ligne, le
-- recollage tient aussi (une de ces actions identiques peut être neuve). Les lignes entrées ne
-- changent pas (jamais de doublon) ; un trou possible est signalé (vu au banc d'essai : un membre qui
-- lit toutes les heures a perdu en silence le troisième de trois retraits identiques).
function GBW.Shifts(seg, W, k, ov)
    local L = #seg
    for q = L - ov + 2, L do
        if not Same(seg[q], W[q + k - 1]) then return false end
    end
    return true
end

-- (3.0) Où la fin d'un segment, depuis sa ligne q0, se pose sur notre lecture entière W : la plus
-- longue suite de ses lignes qui sont des lignes de W, dans l'ordre du journal. Elle s'y pose vraiment
-- avec deux lignes au moins, au plus une ligne sur huit (et une) qui n'est pas de W, et, si le segment
-- commence avant, à partir d'une des trois premières lignes de W : deux lectures du même journal se
-- suivent ligne à ligne. « La même ligne » (Same) laisse une heure : une action identique d'avant notre
-- lecture, seule, y ressemble. Renvoie la première ligne du segment qui est une ligne de W (rien sinon),
-- et si le trou entre les deux est sûrement fermé (trois lignes de deux sortes : une rafale d'actions
-- identiques peut être une rafale plus ancienne).
function GBW.Lies(sg, q0, W)
    local L, n = #sg, #W
    local g = {}
    local row = {}
    for i = 0, n do row[i] = 0 end
    g[q0 - 1] = row
    for a = q0, L do
        local prev, el = g[a - 1], sg[a]
        row = { [0] = 0 }
        for i = 1, n do
            local v = prev[i]
            if row[i - 1] > v then v = row[i - 1] end
            if prev[i - 1] + 1 > v and Same(el, W[i]) then v = prev[i - 1] + 1 end
            row[i] = v
        end
        g[a] = row
    end
    local m = g[L][n]
    if m < 2 then
        -- (une seule ligne commune, la dernière du segment : la fin de séquence d'un autre officier, d'une
        -- ligne, ou qui touche notre lecture par sa dernière ligne ; sans ligne d'archive, l'historique
        -- venait la remplir au lieu de reconnaître notre copie. Jamais « sûr » : le trou reste signalé.
        -- Un segment plus long ne touche ainsi que le début de notre lecture.)
        if m == 1 then
            for i = 1, n do
                if Same(sg[L], W[i]) then
                    if L > 1 and i > 3 then return nil end
                    return L, false
                end
            end
        end
        return nil
    end
    -- (en remontant, chaque ligne de W prend la ligne du segment la plus tardive qui lui convient)
    local a, i, q1, i1 = L, n, nil, nil
    local seen, kinds = {}, 0
    while a >= q0 and i >= 1 do
        if g[a][i] == g[a - 1][i - 1] + 1 and Same(sg[a], W[i]) then
            q1, i1 = a, i
            if not seen[W[i].sig] then seen[W[i].sig] = true; kinds = kinds + 1 end
            a, i = a - 1, i - 1
        elseif g[a][i - 1] == g[a][i] then
            i = i - 1
        else
            a = a - 1
        end
    end
    if (L - q1 + 1) - m > 1 + math.floor(m / 8) then return nil end
    if q1 > 1 and i1 > 3 then return nil end
    return q1, (m >= 3 and kinds >= 2)
end

local function Merge(seq, W, whole, keep)
    local n = #W
    local newest = seq[#seq]
    -- (son heure de fin, avant qu'il soit coupé plus bas)
    local newestT = newest and newest[#newest] and newest[#newest].t
    local matches = {}
    for _, seg in ipairs(seq) do
        local k, ov, other = Place(seg, W, whole)
        if ov > 0 then matches[#matches + 1] = { k = k, ov = ov, seg = seg, other = other } end
    end
    -- les segments recollés doivent se suivre dans W dans le même ordre que dans le temps
    local changed = true
    while changed do
        changed = false
        for i = 1, #matches - 1 do
            local a, b = matches[i], matches[i + 1]
            if #a.seg + a.k >= 1 + b.k then
                table.remove(matches, (a.ov < b.ov) and i or (i + 1))
                changed = true
                break
            end
        end
    end

    local covered = {}
    local touchedNewest, weak = false, false
    for _, m in ipairs(matches) do
        if m.seg == newest then
            touchedNewest = true
            weak = (#m.seg + m.k == m.ov) and GBW.Shifts(m.seg, W, m.k, m.ov)
        end
        for q = 1, #m.seg do
            local i = q + m.k
            if i >= 1 and i <= n and q ~= m.other then covered[i] = m.seg[q] end
        end
    end

    local merged, newIdx = {}, {}
    local first, last = matches[1], matches[#matches]
    -- la tête du nouveau segment : celle du segment recollé s'il commence avant W, sinon W[1]
    -- (sûre si W est un journal entier lu par nous ; "maybe" tant que son sens n'est pas appris)
    merged.head = whole or nil
    if first then
        if first.k < 0 then merged.head = first.seg.head end
        for q = 1, #first.seg do
            if q + first.k < 1 then merged[#merged + 1] = first.seg[q] end
        end
    end
    for i = 1, n do
        -- W[i].el : l'élément de séquence de cette ligne (pour retrouver sa ligne d'archive)
        if covered[i] then
            merged[#merged + 1] = covered[i]
            W[i].el = covered[i]
        else
            local el = { sig = W[i].sig, t = W[i].t, o = W[i].o }
            merged[#merged + 1] = el
            W[i].el = el
            newIdx[#newIdx + 1] = i
        end
    end
    if last then
        for q = 1, #last.seg do
            if q + last.k > n then merged[#merged + 1] = last.seg[q] end
        end
    end

    local out = {}
    if first then
        local gone = {}
        for _, m in ipairs(matches) do gone[m.seg] = true end
        local placed = false
        for _, seg in ipairs(seq) do
            if gone[seg] then
                if not placed then out[#out + 1] = merged; placed = true end
            else
                out[#out + 1] = seg
            end
        end
    else
        local placed = false
        for _, seg in ipairs(seq) do
            if not placed and seg[1] and W[n].t < seg[1].t then
                out[#out + 1] = merged; placed = true
            end
            out[#out + 1] = seg
        end
        if not placed then out[#out + 1] = merged end
    end
    -- (3.0) Notre lecture d'un journal entier est le seul récit des heures qu'elle montre. Un autre
    -- segment de ce journal (souvent la fin de séquence d'un officier, reçue avant notre lecture, à
    -- laquelle il manque une de plusieurs actions identiques : rien ne s'y recolle) garde, depuis son
    -- premier élément qui est une ligne de notre lecture, des éléments sans ligne d'archive ; chacun
    -- attendait sa ligne, et l'historique venait les remplir au lieu de reconnaître nos copies : les
    -- lignes entraient une seconde fois, puis chez tous. Ce segment est coupé avant cet élément (tout ce
    -- qui suit est dans nos heures, ou après) ; ses lignes arrivent quand même par l'historique.
    if whole == true and n > 0 then
        -- (les lignes de notre lecture par signature ; une signature à un nom ou un objet pas encore
        -- connus se compare à toutes)
        local bySig, loose = {}, {}
        for i = 1, n do
            local sig = W[i].sig
            if sig:find(NOITEM, 1, true) or sig:find("|Inconnu|", 1, true) then loose[#loose + 1] = i
            else
                local l = bySig[sig]
                if not l then l = {}; bySig[sig] = l end
                l[#l + 1] = i
            end
        end
        local function InReading(el)
            if el.sig:find(NOITEM, 1, true) or el.sig:find("|Inconnu|", 1, true) then
                for i = 1, n do if Same(el, W[i]) then return true end end
                return false
            end
            for _, i in ipairs(bySig[el.sig] or loose) do if Same(el, W[i]) then return true end end
            if bySig[el.sig] then for _, i in ipairs(loose) do if Same(el, W[i]) then return true end end end
            return false
        end
        for x = #out, 1, -1 do
            local sg = out[x]
            if sg ~= merged and sg[1] then
                local q0
                for q = 1, #sg do
                    if InReading(sg[q]) then q0 = q; break end
                end
                -- (seulement là où il se pose vraiment sur notre lecture, GBW.Lies ; et une ligne que
                -- l'historique peut remplir : un déplacement vu dans les deux onglets, une ligne lue sans
                -- son objet n'ont jamais de ligne d'archive. Coupé à tort, notre segment d'avant un
                -- débordement du journal ne signalait plus le trou, et la ligne d'une action identique
                -- plus ancienne, lâchée, était prise par la neuve, qui n'entrait pas.)
                local q1, sure
                if q0 then q1, sure = GBW.Lies(sg, q0, W) end
                local bare = false
                if q1 then
                    for q = q1, #sg do
                        local e = sg[q]
                        if not e.u and e.sig:sub(1, 5) ~= "move|" and not e.sig:find(NOITEM, 1, true) then
                            bare = true
                            break
                        end
                    end
                end
                if bare then
                    for q = #sg, q1, -1 do sg[q] = nil end
                    if #sg == 0 then table.remove(out, x) end
                    -- (notre lecture recouvre ce segment : pas de trou entre lui et elle)
                    if sure and sg == newest then touchedNewest = true end
                end
            end
        end
    end
    -- (3.0) Dans l'ordre où ils finissent : le dernier segment est toujours celui qui finit le plus
    -- tard. Un segment qui ne se recollait sur rien était rangé après tous ceux qui commencent avant
    -- lui, même s'il finissait plus tôt : il passait pour le plus récent, la lecture suivante, recollée
    -- sur notre vrai segment, signalait un trou, et la fin de séquence envoyée était la sienne.
    for a = 2, #out do
        local sg, b = out[a], a - 1
        local t = sg[#sg] and sg[#sg].t or -math.huge
        while b >= 1 and (out[b][#out[b]] and out[b][#out[b]].t or -math.huge) > t do
            out[b + 1] = out[b]
            b = b - 1
        end
        out[b + 1] = sg
    end
    for i = #seq, 1, -1 do seq[i] = nil end
    for i = 1, #out do seq[i] = out[i] end
    TrimSeq(seq, keep)

    local gap = newestT ~= nil and not touchedNewest and #newIdx > 0
        and W[n].t >= newestT
    return newIdx, gap, weak and #newIdx > 0, merged
end

-- Deux séquences de confiance d'un même onglet peuvent couvrir la même heure : l'une faite de nos
-- lectures, l'autre recollée des morceaux d'autres officiers ou de la fin de séquence reçue avec
-- l'historique, sans qu'aucun journal les ait encore jointes (l'une a sauté une ligne de deux
-- actions identiques, et plus aucun journal ne se recolle sur elle en entier). Un journal se
-- recolle sur l'une ; ses lignes que seule l'autre connaît paraissaient neuves et entraient une
-- seconde fois (3.0, vu au banc d'essai : quatre retraits identiques chez un officier, puis
-- recopiés d'officier en officier par l'historique).
-- Depuis chaque ligne du journal déjà tenue par une ligne d'archive (anchor[i], une ancre), les
-- séquences de confiance qui tiennent cette même ligne d'archive (sauf skip, celle où le journal
-- vient d'entrer) sont parcourues le long du journal, dans les deux sens, tant que chacun de
-- leurs éléments est la même ligne (Same), quelques lignes du journal sautées au besoin. Une ligne ouverte du journal (open[i] : sans ligne
-- d'archive) rencontrée ainsi est l'action que cet élément tient déjà, sauf si une autre ligne du
-- journal tient déjà cette ligne d'archive (deux actions identiques côte à côte, où le parcours
-- peut se décaler d'une ligne : elle ne prend jamais la ligne d'une autre).
-- Renvoie link[i] = l'élément de séquence reconnu.
function GBW.Bridge(seq, skip, W, anchor, open)
    local BRIDGE_SKIP = 3
    local link = {}
    if not seq or not next(open) or not next(anchor) then return link end
    local pos = {}
    for _, seg in ipairs(seq) do
        if seg ~= skip then
            for q = 1, #seg do
                local u = seg[q].u
                if u then
                    local l = pos[u]
                    if not l then l = {}; pos[u] = l end
                    l[#l + 1] = { seg, q }
                end
            end
        end
    end
    if not next(pos) then return link end
    local held = {}
    for _, u in pairs(anchor) do held[u] = true end
    local n = #W
    for i = 1, n do
        local at = anchor[i] and pos[anchor[i]]
        if at then
            for _, p in ipairs(at) do
                local seg, q = p[1], p[2]
                for dir = -1, 1, 2 do
                    local a, b = i + dir, q + dir
                    while a >= 1 and a <= n and b >= 1 and b <= #seg do
                        -- (la séquence a pu sauter des lignes que le journal montre, souvent l'une de
                        -- plusieurs actions identiques à la suite : jusqu'à BRIDGE_SKIP d'affilée)
                        local hop = 0
                        while hop <= BRIDGE_SKIP and a + dir * hop >= 1 and a + dir * hop <= n
                            and not Same(seg[b], W[a + dir * hop]) do
                            hop = hop + 1
                        end
                        if hop > BRIDGE_SKIP or a + dir * hop < 1 or a + dir * hop > n then break end
                        a = a + dir * hop
                        local e = seg[b]
                        if open[a] and not link[a] and e.u and e.et and not held[e.u] then
                            link[a], held[e.u] = e, true
                        end
                        a, b = a + dir, b + dir
                    end
                end
            end
        end
    end
    return link
end

-- whole : W est un journal entier lu par nous, dans un sens déjà connu
-- La fin de la séquence de journal d'un onglet (les lignes du dernier journal lu), envoyée avec
-- l'historique : celui qui la reçoit recolle ensuite ses lectures et la synchro dessus, comme
-- s'il les avait lues lui-même. Ses lignes à elle arrivent par l'historique.
function GBW.SeqTail(guild, bucket, n)
    local seq = guild.seq[bucket]
    local seg = seq and seq[#seq]
    local out = {}
    if not seg then return out end
    for q = math.max(1, #seg - n + 1), #seg do out[#out + 1] = seg[q] end
    return out
end

-- Une fin de séquence qui ne se recolle sur rien alors que l'archive a déjà presque toutes ses
-- lignes (comme Rematch) est laissée de côté : gardée, ses lignes resteraient « sans ligne
-- d'archive », et chaque ligne de l'historique viendrait les remplir, donc entrer une seconde fois.
function GBW.MergeSeed(guild, bucket, W)
    if #W == 0 then return end
    -- (3.0) une fin de séquence qui remonte le temps plus que ses lectures ne le permettent (une
    -- version d'avant y met l'heure de la ligne d'archive d'une action identique une heure plus tôt)
    -- ferait recoller nos lectures de travers : laissée de côté, ses lignes arrivent par l'historique
    local late = -math.huge
    for i = 1, #W do
        if W[i].t < late then return end
        local v = W[i].t - Granularity(W[i].o) - SLACK
        if v > late then late = v end
    end
    local seq = guild.seq[bucket]
    if not seq then seq = {}; guild.seq[bucket] = seq end
    local newIdx, _, _, merged = Merge(seq, W, nil)
    -- (3.0) Recollée sur rien, alors qu'un de nos segments couvre déjà une partie de ses heures : les
    -- deux récits des mêmes heures diffèrent (dans une rafale d'actions identiques, l'un a une ligne de
    -- plus ou de moins). Gardée à côté, chacune de ses lignes attendait une ligne d'archive, et les
    -- lignes de l'historique venaient la remplir au lieu de reconnaître nos copies : elles entraient une
    -- seconde fois. Notre récit reste le seul ; ses lignes arrivent quand même par l'historique.
    if #newIdx == #W then
        local lo, hi = W[1].t, W[1].t
        for i = 2, #W do
            if W[i].t < lo then lo = W[i].t end
            if W[i].t > hi then hi = W[i].t end
        end
        for _, sg in ipairs(seq) do
            if sg ~= merged and sg[1] and sg[1].t <= hi and sg[#sg].t >= lo then
                for k = #seq, 1, -1 do
                    if seq[k] == merged then table.remove(seq, k) end
                end
                return
            end
        end
    end
    -- (3.0) Recollée en partie : ses lignes neuves qu'une autre de nos séquences tient déjà (les deux
    -- couvrent la même heure sans qu'aucun journal les ait jointes) sont ces lignes-là, voir GBW.Bridge.
    -- Laissées sans ligne d'archive, chaque ligne de l'historique venait les remplir au lieu de
    -- reconnaître nos copies : elle entrait une seconde fois, puis l'historique la répandait (vu au banc
    -- d'essai : trois retraits identiques tenus par une séquence, deux d'entre eux aussi par une autre,
    -- où la fin de séquence reçue ajoutait le premier).
    if #newIdx > 0 and #newIdx < #W and #seq > 1 then
        local anchor, open = {}, {}
        for _, i in ipairs(newIdx) do open[i] = true end
        for i = 1, #W do
            local el = W[i].el
            if not open[i] and el and el.u then anchor[i] = el.u end
        end
        local link = GBW.Bridge(seq, merged, W, anchor, open)
        for _, i in ipairs(newIdx) do
            local e = link[i]
            local j = e and FindU(guild.E, e.et, e.u)
            if j and guild.E.v[j] ~= -1 then W[i].el.u, W[i].el.et = e.u, e.et end
        end
    end
    if #newIdx < #W or #W < REREAD_MIN then return end
    local E = guild.E
    local T, KT, V, TAB = E.t, E.kt, E.v, E.tab
    local money = (bucket == "money")
    local tab = (not money) and tonumber(bucket:match("^tab(%d+)$")) or nil
    local lo, hi = W[1].t, W[1].t
    for i = 2, #W do
        if W[i].t < lo then lo = W[i].t end
        if W[i].t > hi then hi = W[i].t end
    end
    local bySig = {}
    local i, last = LowerBound(T, lo - TOL), #T
    while i <= last and T[i] <= hi + TOL do
        if V[i] ~= -1 then
            local info = GBW.KT[KT[i]]
            if info.type ~= "move" and ((money and info.kind == "money")
                or (not money and info.kind == "item" and TAB[i] == tab)) then
                local sig = SigOf(KT[i], E.who[i], E.id[i], E.name[i], E.n[i])
                local l = bySig[sig]
                if not l then l = {}; bySig[sig] = l end
                l[#l + 1] = T[i]
            end
        end
        i = i + 1
    end
    local known = 0
    for q = 1, #W do
        local l = bySig[W[q].sig]
        if l then
            for x = 1, #l do
                if l[x] and math.abs(l[x] - W[q].t) <= TOL then
                    l[x] = false
                    known = known + 1
                    break
                end
            end
        end
    end
    if known >= REREAD_SHARE * #W then
        for k = #seq, 1, -1 do
            if seq[k] == merged then table.remove(seq, k) end
        end
    end
end

-- (3.0) Les lignes neuves d'une lecture de confiance (list, index de W) que les séquences des
-- témoins tiennent à leur place dans le journal : chaque segment des témoins est recollé sur W
-- (au moins trois lignes, ou tout le segment s'il est plus court), et une ligne de W qui tombe sur
-- une ligne de témoin tenant une ligne d'archive est cette ligne-là, si son heure lui convient.
-- Rapprochées par l'heure seule, de deux actions identiques à moins d'une heure, la mauvaise prenait
-- la copie du membre et l'autre entrait en plus. Renvoie les lignes restées sans copie ; found[i]
-- reçoit l'index de la copie, claims son numéro.
-- (3.0) Les lignes que les séquences des témoins tiennent à une ligne de W, aux mêmes conditions
-- que GBW.WitnessLink (le segment placé sur W, hors de son élément toléré, la ligne encore là et
-- d'une heure qui convient à cette ligne de W) : ligne d'archive (son numéro) -> index dans W, et
-- ligne d'archive -> sa place dans l'archive.
-- Avant elles, les lignes plus anciennes du journal prennent leur copie par l'heure seule
-- (GBW.MatchLate) : elles ne prennent pas celles-ci, qui sont d'autres lignes du même journal.
function GBW.WitnessRows(guild, bucket, W)
    local wseq = guild.wseq[bucket]
    if not wseq or not wseq[1] then return nil end
    local E, n, rows, at, span = guild.E, #W, nil, nil, nil
    for _, seg in ipairs(wseq) do
        local k, ov, other = Place(seg, W, nil)
        if k and ov >= math.min(3, #seg) then
            for q = 1, #seg do
                local i = q + k
                local el = seg[q]
                if i >= 1 and i <= n and q ~= other and el.u and el.et then
                    local j = FindU(E, el.et, el.u)
                    span = span or Spans(guild, bucket)
                    if j and E.v[j] ~= -1 and Fits(span, el.u, E.t[j], W[i].t, Granularity(W[i].o)) then
                        rows, at = rows or {}, at or {}
                        rows[el.u], at[el.u] = i, j
                    end
                end
            end
        end
    end
    return rows, at
end

function GBW.WitnessLink(guild, bucket, W, list, claims, found)
    local wseq = guild.wseq[bucket]
    if not wseq or not wseq[1] or #list == 0 then return list end
    local E, n = guild.E, #W
    local open, got, span = {}, {}, nil
    for _, i in ipairs(list) do open[i] = true end
    for _, seg in ipairs(wseq) do
        local k, ov, other = Place(seg, W, nil)
        if k and ov >= math.min(3, #seg) then
            for q = 1, #seg do
                local i = q + k
                local el = seg[q]
                if i >= 1 and i <= n and q ~= other and open[i] and not got[i] and el.u and el.et and not claims[el.u] then
                    local j = FindU(E, el.et, el.u)
                    span = span or Spans(guild, bucket)
                    if j and E.v[j] ~= -1 and Fits(span, el.u, E.t[j], W[i].t, Granularity(W[i].o)) then
                        got[i] = j
                        claims[el.u] = true
                    end
                end
            end
            -- ((3.0) ce que ce segment tient avant la première ligne de W, ou après la dernière, n'est
            -- aucune ligne de W, comme pour le segment de confiance où W est placé (voir ProcessWindow) :
            -- rapprochée par l'heure seule, une ligne neuve de W prenait la copie d'une action identique
            -- une heure plus tôt, tenue par ce segment avant W, et son action n'entrait jamais)
            for q = 1, #seg do
                local i = q + k
                if (i < 1 or i > n) and seg[q].u then claims[seg[q].u] = true end
            end
        end
    end
    if not next(got) then return list end
    local rest = {}
    for _, i in ipairs(list) do
        if got[i] then found[i] = got[i] else rest[#rest + 1] = i end
    end
    return rest
end

-- (3.0) L'âge d'une ligne du jeu ne fait que grandir. Une ligne d'archive qu'une séquence de témoin
-- tient d'une lecture où elle était plus vieille (son âge d'alors, au moins le plus que peut avoir la
-- ligne neuve aujourd'hui), faite au moins 30 s avant la lecture de W, n'est aucune des lignes neuves de
-- W encore à rapprocher par l'heure seule (rest) : claims. La marge de l'heure (SLACK) cachait ce que
-- disent les deux lectures : la seconde de deux actions identiques à une heure et demie d'écart, lue
-- « il y a moins d'une heure », prenait la copie qu'un membre tenait de la première, lue « il y a une
-- heure » 90 secondes plus tôt. Elle entrait datée une heure trop tôt, puis en plus chez les autres
-- officiers. (30 s : une lecture est datée de l'instant où son contenu est vu, à la réponse du jeu, au
-- pire 20 s après.) Pas si un autre élément de témoin de la même ligne peut être la ligne neuve : l'un
-- des deux liens est faux, et rien n'est su. Et seulement pour une ligne encore non vérifiée, la copie
-- d'un membre : la parole d'un témoin n'écarte jamais une ligne vérifiée de la ligne du journal qui
-- est son action (une ligne forgée, plus vieille par son âge, faisait entrer une seconde ligne vérifiée).
-- Ni une ligne relayée par l'historique (son témoin commence par « * ») : aucun élément honnête n'en
-- est tenu ici pour dire le contraire.
function GBW.WitnessAges(guild, bucket, W, rest, claims)
    local wseq = guild.wseq[bucket]
    if not wseq or not wseq[1] or #rest == 0 then return end
    -- (les lignes neuves rangées par signature : un élément ne regarde que les siennes, et celles dont
    -- le nom ou l'objet manquent ; 1 000 éléments comparés à chaque ligne neuve coûtaient des dizaines
    -- de millisecondes à chaque lecture)
    local exact, loose, soft = {}, nil, {}
    local function isSoft(sig)
        local v = soft[sig]
        if v == nil then
            v = (sig:find(NOITEM, 1, true) or sig:find("|Inconnu|", 1, true)) and true or false
            soft[sig] = v
        end
        return v
    end
    for _, i in ipairs(rest) do
        local sig = W[i].sig
        local l = exact[sig]
        if not l then l = {}; exact[sig] = l end
        l[#l + 1] = i
        if isSoft(sig) then
            loose = loose or {}
            loose[#loose + 1] = i
        end
    end
    -- cette ligne du journal est-elle forcément plus jeune que l'élément lu à read, vieux alors de eo ?
    local function younger(eo, read, r)
        local ro = r.o or 0
        return eo >= ro + Granularity(ro) and (r.t + ro) - read >= 30
    end
    local bad, good = nil, {}
    for _, seg in ipairs(wseq) do
        for q = 1, #seg do
            local e = seg[q]
            local u = e.u
            if u and not claims[u] and not good[u] then
                local eo = e.o or 0
                local read = e.t + eo
                local any, never = false, true
                if isSoft(e.sig) then
                    for _, i in ipairs(rest) do
                        local r = W[i]
                        if SameSig(e.sig, r.sig) then
                            any = true
                            if not younger(eo, read, r) then never = false; break end
                        end
                    end
                else
                    local l = exact[e.sig]
                    if l then
                        any = true
                        for x = 1, #l do
                            if not younger(eo, read, W[l[x]]) then never = false; break end
                        end
                    end
                    if never and loose then
                        for x = 1, #loose do
                            local r = W[loose[x]]
                            if r.sig ~= e.sig and SameSig(e.sig, r.sig) then
                                any = true
                                if not younger(eo, read, r) then never = false; break end
                            end
                        end
                    end
                end
                if any then
                    if never then
                        bad = bad or {}
                        bad[u] = true
                    else
                        good[u] = true
                        if bad then bad[u] = nil end
                    end
                end
            end
        end
    end
    if bad then
        local E = guild.E
        for _, seg in ipairs(wseq) do
            for q = 1, #seg do
                local e = seg[q]
                if e.u and bad[e.u] and not claims[e.u] then
                    local j = FindU(E, e.et, e.u)
                    local rd = j and E.v[j] == 1 and E.rd[j]
                    if rd and rd ~= "" and rd:sub(1, 1) ~= "*" then claims[e.u] = true end
                end
            end
        end
    end
end

-- (3.0) Ce que les lectures des membres tiennent avant deux lignes d'archive que notre séquence de
-- confiance (merged, où W est placé) tient elle aussi avant la ligne i0 de W, dans le même ordre, deux
-- actions différentes : plus ancien que la ligne i0, ce n'est aucune ligne de W à partir d'elle (claims).
-- Seulement pour une ligne encore non vérifiée, faite ici de la lecture d'un membre (voir GBW.WitnessAges).
-- Le journal a un seul ordre ; la lecture d'un membre et la nôtre le suivent toutes les deux. Rapprochée
-- par l'heure seule, la seconde de deux actions identiques à une heure et demie d'écart prenait la copie
-- qu'un membre tenait de la première, lue vieille d'une heure deux minutes plus tôt (GBW.WitnessLink le
-- sait quand la lecture du membre se place sur W ; ici, même quand elle s'arrête avant W).
function GBW.WitnessBefore(guild, bucket, merged, W, i0, found, claims)
    local wseq = guild.wseq[bucket]
    local el0 = W[i0] and W[i0].el
    if not wseq or not wseq[1] or not merged or not el0 then return end
    local pos0
    for q = #merged, 1, -1 do
        if merged[q] == el0 then pos0 = q; break end
    end
    if not pos0 then return end
    local held, any = {}, false
    for q = math.max(1, pos0 - 80), pos0 - 1 do
        local u = merged[q].u
        if u then held[u], any = q, true end
    end
    -- (les lignes de W avant i0 qui viennent de prendre leur ligne d'archive dans cette lecture)
    for i = 1, i0 - 1 do
        local j = found[i]
        local u = j and guild.E.u[j]
        if u and pos0 - (i0 - i) >= 1 then held[u], any = pos0 - (i0 - i), true end
    end
    if not any then return end
    for _, seg in ipairs(wseq) do
        local q1, p2, s2
        for q = #seg, 1, -1 do
            local e = seg[q]
            local at = e.u and held[e.u]
            if at then
                if not p2 then p2, s2 = at, e.sig
                elseif at < p2 and e.sig ~= s2 then q1 = q; break end
            end
        end
        if q1 then
            for q = 1, q1 - 1 do
                local u = seg[q].u
                if u and not claims[u] then
                    local j = FindU(guild.E, seg[q].et, u)
                    local rd = j and guild.E.v[j] == 1 and guild.E.rd[j]
                    if rd and rd ~= "" and rd:sub(1, 1) ~= "*" then claims[u] = true end
                end
            end
        end
    end
end

-- fresh : une lecture à nous, que le serveur vient de donner pour cet onglet
-- (3.0) le journal W est-il le même décalé de p lignes (1 <= p <= sa moitié), lignes et âges ?
function GBW.Repeats(W)
    local n = #W
    for p = 1, math.floor(n / 2) do
        local same = true
        for i = 1, n - p do
            if W[i].sig ~= W[i + p].sig or W[i].o ~= W[i + p].o then same = false; break end
        end
        if same then return true end
    end
    return false
end

local function ProcessWindow(guild, bucket, W, own, tab, label, whole, fresh)
    local seq = guild.seq[bucket]
    if not seq then seq = {}; guild.seq[bucket] = seq end
    local newIdx, gap, weak, merged = Merge(seq, W, whole)
    local added = 0

    -- un journal qui n'est pas plein n'a rien pu perdre : pas de trou possible
    -- (la taille pleine est apprise : la plus grande jamais vue)
    local db = GuildBankWatchDB
    if own and #W > (db.maxLog or 0) then db.maxLog = #W end
    local full = #W >= (db.maxLog or 0)
    if weak then full = #W >= math.max(db.maxLog or 0, FULL_LOG) end
    local gapAt
    if own and (gap or weak) and full then
        gapAt = W[newIdx[1]].t - 1
        AddEntry(guild, { t = gapAt, kind = "gap", type = "gap", who = "",
            tab = tab, tabName = label, by = Me() })
    elseif own and #W >= math.max(db.maxLog or 0, FULL_LOG) and #newIdx > 0 and GBW.Repeats(W) then
        -- ((3.0) plein pour de bon : la plus grande taille vue par ce jeu peut n'être que de deux lignes,
        -- chez un officier qui vient d'installer l'addon)
        -- (3.0) un journal plein qui se répète (la même action, ou quelques-unes en boucle, plus de
        -- 25 fois d'affilée) reste le même après une action identique de plus : les suivantes passeraient
        -- inaperçues. Un trou possible est signalé, une fois, après sa ligne la plus récente.
        gapAt = W[#W].t + 1
        AddEntry(guild, { t = gapAt, kind = "gap", type = "gap", who = "",
            tab = tab, tabName = label, by = Me() })
    end

    -- Une ligne lue sans son objet (voir Same) ne sert qu'à recoller : elle n'entre pas dans
    -- l'archive (qui n'en garde que d'avant la 2.5.2, voir FixBlank). Elle y entre le jour où une lecture
    -- donne son objet : une ligne déjà connue du journal, restée sans ligne d'archive pour cela,
    -- est alors traitée comme une ligne neuve.
    local list, late, born, unglued = {}, {}, {}, #newIdx == #W
    for _, i in ipairs(newIdx) do
        local w = W[i]
        born[w.el] = true
        -- ((3.0) reçue d'un autre officier, une ligne « Inconnu » ne sert qu'à recoller ; elle entre
        -- quand une lecture la donne avec son nom, voir plus bas. Une lecture à nous la garde comme
        -- avant, et un « Dépôt auto », qui n'a jamais de nom, entre toujours)
        if not own and w.data.who == UNKNOWN and w.data.type ~= "depositSummary" then
            w.el.unk = true
        elseif not Blank(w.data) and not (w.data.type == "move" and IsMoveMirror(guild, w, tab)) then
            list[#list + 1] = i
        end
    end
    for _, i in ipairs(GiveItems(W)) do
        local el = W[i].el
        if not el.u and not born[el] and (own or W[i].data.who ~= UNKNOWN) then
            el.unk = nil
            born[el] = true
            late[#late + 1] = i
        end
    end
    -- (3.0) Les autres lignes connues du journal dont l'élément ne tient encore aucune ligne
    -- d'archive (une fin de séquence reçue, dont les lignes sont arrivées à une autre seconde) prennent
    -- leur copie avant les lignes neuves, avec les lignes en retard : plus anciennes, elles la prenaient
    -- sinon à la ligne neuve d'une action identique une heure plus tard, qui la gardait, et l'historique
    -- faisait ensuite entrer leur action une seconde fois. Elles n'ajoutent rien : leur ligne arrive par
    -- l'historique. Sauf une ligne reçue sans son nom (unk), jamais entrée : elle entre maintenant.
    local orphan = {}
    for i = 1, #W do
        local w = W[i]
        local el = w.el
        if el and not el.u and not born[el] and not Blank(w.data) and w.data.type ~= "move"
            and not el.sig:find(NOITEM, 1, true)
            and (own or w.data.who ~= UNKNOWN or w.data.type == "depositSummary") then
            born[el] = true
            if el.unk then
                el.unk = nil
                late[#late + 1] = i
            else
                orphan[#orphan + 1] = i
            end
        end
    end
    -- déjà dans l'archive (rapportées par un témoin, ou reçues par l'historique d'un autre) : on
    -- les confirme au lieu de les archiver deux fois
    -- (les confirmations d'abord : une ligne ajoutée décale les numéros de l'archive)
    -- (late : sa ligne est le plus souvent déjà là, lue par un autre avec son objet, et tenue par
    -- une autre partie de nos séquences : toute copie est à prendre, sauf celles que tiennent les
    -- autres lignes de ce même journal recollé, qui sont d'autres actions, par exemple le même
    -- retrait refait une heure après. Ces lignes sont plus anciennes que les neuves du journal :
    -- elles prennent leur copie d'abord, sinon la ligne neuve d'une action identique la prendrait.)
    local claims, found = {}, {}
    -- (3.0) une ligne neuve n'est aucune de celles que tient déjà la séquence où ce morceau est
    -- placé : deux lignes d'un même journal sont deux actions (voir WitnessWindow ; GBW.WitnessLink
    -- donnait à une ligne neuve la ligne d'archive d'une ligne plus ancienne du même morceau)
    for q = 1, #(merged or {}) do
        local u = merged[q].u
        if u then claims[u] = true end
    end
    if #late > 0 or #orphan > 0 then
        local early = {}
        for _, i in ipairs(late) do early[#early + 1] = i end
        for _, i in ipairs(orphan) do early[#early + 1] = i end
        table.sort(early)
        -- (3.0) une copie que les séquences des témoins tiennent à une autre ligne de ce journal est
        -- l'action de cette ligne : rapprochée par l'heure seule, une ligne plus ancienne la prenait,
        -- et l'action de l'autre ligne entrait une seconde fois. Une ligne plus ancienne qu'elles
        -- placent prend la sienne d'abord. (GBW.WitnessRows ; dans l'ordre du journal, pour que
        -- chaque machine fasse le même choix)
        local barred, given = nil, nil
        local rows, at = GBW.WitnessRows(guild, bucket, W)
        if rows then
            local isEarly, us = {}, {}
            for _, i in ipairs(early) do isEarly[i] = true end
            for u in pairs(rows) do us[#us + 1] = u end
            table.sort(us, function(x, y)
                if rows[x] ~= rows[y] then return rows[x] < rows[y] end
                return x < y
            end)
            for _, u in ipairs(us) do
                local i = rows[u]
                local el = W[i].el
                if isEarly[i] and not claims[u] and not (given and given[i]) then
                    given = given or {}
                    given[i] = at[u]
                    claims[u] = true
                elseif not isEarly[i] and el and not born[el] and el.u and el.u ~= u and el.et and FindU(guild.E, el.et, el.u) then
                    -- ((3.0) cette ligne du journal tient déjà une autre ligne d'archive, prise à l'heure
                    -- seule par un morceau plus court : elle ne prendra jamais celle-ci, qui reste à prendre
                    -- par une ligne plus ancienne de la même action ; la garder de côté faisait entrer
                    -- l'action une seconde fois)
                else
                    barred = barred or {}
                    barred[u] = true
                end
            end
            if given then
                local rest = {}
                for _, i in ipairs(early) do if not given[i] then rest[#rest + 1] = i end end
                early = rest
            end
        end
        found = GBW.MatchLate(guild, bucket, W, early, list, claims, born, barred)
        if given then for i, j in pairs(given) do found[i] = j end end
    end
    -- (3.0) les lignes neuves qu'une autre de nos séquences tient déjà, voir GBW.Bridge
    local rest = list
    if #seq > 1 and #list > 0 then
        local anchor, open = {}, {}
        for _, i in ipairs(list) do open[i] = true end
        for i = 1, #W do
            local el = W[i].el
            if found[i] then anchor[i] = guild.E.u[found[i]]
            elseif not born[el] and el.u then anchor[i] = el.u end
        end
        local link = GBW.Bridge(seq, merged, W, anchor, open)
        if next(link) then
            rest = {}
            for _, i in ipairs(list) do
                local e = link[i]
                local j = e and not claims[e.u] and FindU(guild.E, e.et, e.u)
                if j and guild.E.v[j] == -1 then j = nil end
                if j then found[i] = j; claims[e.u] = true else rest[#rest + 1] = i end
            end
        end
    end
    -- (3.0) puis celles que les séquences des témoins tiennent à leur place, voir GBW.WitnessLink
    rest = GBW.WitnessLink(guild, bucket, W, rest, claims, found)
    -- (3.0) et aucune n'est ce que les lectures des membres tiennent avant deux lignes que nous tenons
    -- déjà avant elles, voir GBW.WitnessBefore (avant la plus ancienne des lignes encore à rapprocher)
    if #rest > 0 then
        local i0 = rest[1]
        for _, i in ipairs(rest) do if i < i0 then i0 = i end end
        for _, i in ipairs(late) do if i < i0 then i0 = i end end
        GBW.WitnessBefore(guild, bucket, merged, W, i0, found, claims)
    end
    -- (3.0) et aucune n'est une ligne qu'un témoin a lue plus vieille, plus tôt, voir GBW.WitnessAges
    -- (pas pour une lecture à nous que le jeu ne vient pas de donner : montrée de sa mémoire, elle est
    -- datée en retard, et ses âges sont plus vieux qu'ils n'en ont l'air)
    if not own or fresh then GBW.WitnessAges(guild, bucket, W, rest, claims) end
    for i, j in pairs(Rematch(guild, bucket, W, rest, claims, born, unglued)) do found[i] = j end
    if #late > 0 then
        for _, i in ipairs(late) do list[#list + 1] = i; W[i].late = true end     -- (3.5.0, l'alerte galeux : en retard)
        table.sort(list)
    end
    GBW.MorePairs(guild, bucket, W, list, found, claims, born)
    for _, i in ipairs(orphan) do list[#list + 1] = i; W[i].late = true end     -- (3.5.0, de même)
    -- (3.0) Une ligne neuve pour nous, reçue d'un officier qui l'a lue, prend chez nous une ligne déjà
    -- vérifiée, à une autre heure : la même action lue par un autre, ou une action identique plus ancienne
    -- dont il tient, lui, la ligne à part. Rien ne change ici ; il est redemandé par l'historique, qui
    -- apporte sa ligne s'il en a une (H.Doubt).
    if not own and #list > #orphan and ns.H and ns.H.Doubt then
        for k = 1, #list - #orphan do
            local i = list[k]
            local j = found[i]
            if j and born[W[i].el] and guild.E.v[j] == 2 and not guild.E.cf[j] and guild.E.t[j] ~= W[i].t
                and W[i].data.by then
                ns.H.Doubt(W[i].data.by)
                break
            end
        end
    end
    for _, i in ipairs(list) do
        local j = found[i]
        if j then
            W[i].el.u, W[i].el.et = guild.E.u[j], guild.E.t[j]
            local was = guild.E.v[j]
            Verify(guild, j, nil)
            if was == 1 and guild.E.v[j] == 2 and GBW.LiveLine then GBW.LiveLine(guild, W[i]) end   -- (3.5.0)
        end
    end
    for k = #list, #list - #orphan + 1, -1 do list[k] = nil end
    for _, i in ipairs(list) do
        if not found[i] then
            local _, u = AddEntry(guild, W[i].data)
            if GBW.LiveLine then GBW.LiveLine(guild, W[i]) end                -- (3.5.0) une ligne en direct
            W[i].el.u, W[i].el.et = u, W[i].data.t
            W[i].made = u          -- (2.19.2) la ligne que cette lecture a créée pour cette ligne du journal (TakeRead)
            -- (3.0) la ligne née d'une ligne qu'un officier a lue et nous envoie : il tient la sienne à
            -- cette heure (cette session seulement ; voir H.Resolve et H.Doubt)
            if not own and W[i].data.by then
                local made = GBW.madeBy
                if not made or (GBW.madeN or 0) >= 4000 then made = {}; GBW.madeBy, GBW.madeN = made, 0 end
                made[u], GBW.madeN = W[i].data.by, (GBW.madeN or 0) + 1
            end
            added = added + 1
        end
    end
    Contradict(guild, bucket, W)
    -- ce que ce morceau de journal prouve compté plusieurs fois est retiré ; une lecture entière,
    -- que le serveur vient de nous donner, montre tout jusqu'à l'instant où elle a été faite
    Reconcile(guild, bucket, W, (own and fresh) and (W[1].t + (W[1].o or 0) - SLACK) or nil)

    if own and #newIdx > 0 then GBW:BroadcastWindow(W, newIdx[1], newIdx[#newIdx], tab, label, gapAt ~= nil, merged) end
    if gapAt then GBW.ShareGap(gapAt, tab, label) end
    return added
end

-- (3.0) Un trou possible que notre lecture vient de signaler, à chaque officier connecté : il ne
-- passait que par l'historique, qui ne tourne qu'à l'arrivée d'un officier ; un officier connecté toute
-- la soirée sans lire n'apprenait jamais une perte qu'un autre avait vue.
function GBW.ShareGap(t, tab, label)
    if not GuildBankWatchDB.settings.sync or not IsInGuild() or not GBW.IsTrusted(Me()) then return end
    local kind = (tab == "money") and "money" or "item"
    GBW.QueuePost({ msgs = { table.concat({ "G3", tostring(t), kind, (kind == "item") and tostring(tab) or "",
        Clean(label, 40) }, "\t") }, at = GetServerTime() })
end

-- un trou reçu d'un officier : le même, à la même seconde, si ce journal n'en a pas déjà un à cette seconde
function GBW.TakeGap(sender, f)
    local t, tab = tonumber(f[2]), tonumber(f[4])
    if not t or (f[3] ~= "money" and (f[3] ~= "item" or not tab)) then return end
    local now = GetServerTime()
    if t > now + 300 or t < 1e9 then return end            -- (une heure à venir, ou qui n'en est pas une)
    local guild = GBW:GetGuild()
    if not guild then return end
    if f[3] == "money" then tab = false end
    local E = guild.E
    local i = LowerBound(E.t, t)
    while E.t[i] == t do
        if GBW.KT[E.kt[i]].kind == "gap" and E.tab[i] == tab then return end
        i = i + 1
    end
    AddEntry(guild, { t = t, kind = "gap", type = "gap", who = "", tab = tab or nil,
        tabName = (f[5] and f[5] ~= "") and f[5] or nil, by = sender })
end

-- Les lignes de W que nos séquences de confiance connaissent déjà (sans toucher à ces séquences) :
-- covered[i] = true. Une ligne qu'elles ne connaissent que sans son objet, restée pour cela sans
-- ligne d'archive (voir ProcessWindow), n'est pas connue : celle du témoin doit entrer.
local function CoveredBy(seq, W)
    local covered, held, from = {}, {}, {}
    if not seq then return covered, held, from end
    local n = #W
    for _, seg in ipairs(seq) do
        local k, ov, other = Place(seg, W, nil)
        if ov == 1 then
            -- Un seul point de recollage : deux lectures d'une même ligne ne diffèrent jamais d'une
            -- heure entière (la marge de latence n'est là que pour les recollages sûrs). À une
            -- heure ou plus, c'est une autre action identique, que le témoin a bien vue.
            local q = math.max(1, 1 - k)
            local a, b = seg[q], W[q + k]
            if math.abs(a.t - b.t) >= math.max(Granularity(a.o), Granularity(b.o)) then ov = 0 end
        end
        if ov > 0 then
            for q = 1, #seg do
                local i = q + k
                if i >= 1 and i <= n and q ~= other and (seg[q].u or not seg[q].sig:find(NOITEM, 1, true)) then
                    covered[i] = seg[q].u or true
                    -- ((3.0) jamais d'une ligne tolérée par Place à une autre heure : son élément de
                    -- témoin tenait sinon la ligne d'archive d'une action identique une heure plus tôt,
                    -- l'heure de cette ligne (Spans) ne convenait plus à sa propre ligne d'historique,
                    -- et l'historique la faisait entrer une seconde fois)
                    -- (from : la ligne de W où commence ce segment de confiance, voir WitnessWindow)
                    if seg[q].u and Same(seg[q], W[i]) then held[i] = seg[q]; from[i] = 1 + k end
                end
            end
        end
    end
    return covered, held, from
end

-- Un morceau de journal envoyé par un témoin (un joueur hors des rangs de confiance) :
-- recollé sur les séquences des témoins, à part de celles des lecteurs de confiance. Ce qu'un
-- autre témoin avait déjà vu est confirmé ; ce que nos séquences de confiance connaissent déjà
-- est laissé tel quel (recollé dans l'ordre du journal, deux actions identiques restent deux
-- lignes) ; le reste entre "non vérifié" au nom de ce témoin, sauf s'il est déjà là par un
-- autre témoin ou par l'historique d'un officier.
local function WitnessWindow(guild, bucket, W, sender)
    local wseq = guild.wseq[bucket]
    if not wseq then wseq = {}; guild.wseq[bucket] = wseq end
    local known, held, from = CoveredBy(guild.seq[bucket], W)
    local newIdx, _, _, seg = Merge(wseq, W, nil, WSEQ_KEEP)
    local isNew = {}
    for _, i in ipairs(newIdx) do isNew[i] = true end
    -- (3.0) Deux lignes de la même sorte dans ce même morceau, la plus ancienne placée avant la première
    -- ligne que notre segment de confiance montre, et dont l'élément de témoin tient la ligne d'archive
    -- que notre segment tient pour la plus récente : deux actions identiques, à moins d'une heure et de
    -- la marge de latence, pour une seule ligne. Sans rien d'autre, une des deux restait sans ligne,
    -- sans trou signalé. Jamais une ligne vérifiée de plus sur la parole d'un témoin, ni ici ni chez un
    -- autre officier, et la ligne vérifiée ne change pas (un morceau forgé qui répète une vraie ligne ne
    -- donne qu'une ligne non vérifiée au nom de celui qui l'envoie, une fois au plus par élément de
    -- confiance, même son plafond atteint). L'action qui reste sans ligne reçoit la sienne, non vérifiée,
    -- à son heure :
    --   la ligne porte l'heure de la plus ancienne (celle d'un témoin, que notre lecture de la plus
    --   récente a prise et vérifiée) : elle reste à la plus ancienne, et la plus récente, la nôtre,
    --   reçoit une ligne à l'heure de notre lecture ;
    --   sinon la ligne est celle de notre lecture, que l'élément du témoin avait prise : il la lâche, et
    --   la plus ancienne repasse par le chemin ordinaire d'une ligne de témoin (late) : une copie
    --   libre, sinon une ligne à son heure.
    for i = 1, #W do
        local el0, el, i0 = held[i], W[i].el, from[i]
        if el0 and isNew[i] and el and not el.u and el.sig == el0.sig and i0 and i0 > 1
            and not Blank(W[i].data) and W[i].data.who ~= UNKNOWN and W[i].data.type ~= "move" then
            local older, near = {}, nil
            for ih = 1, math.min(i0, i) - 1 do
                local h = W[ih].el
                if h and h ~= el and h.u == el0.u and h.sig == el0.sig and not isNew[ih] and not known[ih]
                    and not Blank(W[ih].data) and W[ih].data.who ~= UNKNOWN then
                    older[#older + 1] = h
                    if not near or h.t > near then near = h.t end
                end
            end
            if older[1] then
                local E = guild.E
                local j = FindU(E, el0.et, el0.u)
                if j and math.abs(E.t[j] - near) < math.abs(E.t[j] - el0.t) then
                    -- (quelle que soit la place qui reste à ce témoin, WitnessRoom : sans cette ligne,
                    -- l'action que notre lecture a vue restait sans ligne et sans trou signalé. Une
                    -- fois au plus par élément de confiance : il tient ensuite une ligne à son heure.)
                    do
                        local e = {}
                        for key, value in pairs(W[i].data) do e[key] = value end
                        e.t, e.o = el0.t, el0.o
                        local _, u = AddEntry(guild, e, 1, sender)
                        guild.wcount[sender] = (guild.wcount[sender] or 0) + 1
                        el0.u, el0.et = u, e.t
                        el.u, el.et = u, e.t
                        known[i] = u
                        held[i] = nil
                        GBW.split = (GBW.split or 0) + 1
                    end
                else
                    for _, h in ipairs(older) do h.u, h.et = nil, nil end
                    GBW.split = (GBW.split or 0) + 1
                end
            end
        end
    end
    -- (3.0) une ligne que nos séquences de confiance tiennent avec sa ligne d'archive la tient aussi
    -- dans celles des témoins : restée sans, elle revenait plus tard « en retard » (déjà vue, sans
    -- ligne) et prenait la copie libre d'une action identique une heure plus tard, que cette heure
    -- trop tôt empêchait ensuite de reconnaître (Spans, Fits) : cette action entrait une seconde fois.
    for i, el0 in pairs(held) do
        local el = W[i].el
        if el and not el.u and el.sig == el0.sig then el.u, el.et = el0.u, el0.et end
    end
    local E, claims, list, late = guild.E, {}, {}, {}
    -- Une ligne neuve n'est aucune de celles déjà placées dans ce morceau de journal : le
    -- recollage l'a mise à part (souvent juste après elles). Une action identique vue une
    -- heure plus tôt par un autre témoin garde donc sa ligne.
    for q = 1, #seg do
        local u = seg[q].u
        if u then claims[u] = true end
    end
    -- (3.0) la ligne d'archive qu'une ligne connue de nos séquences de confiance représente n'est
    -- à aucune autre ligne de ce morceau : sinon une seule ligne tiendrait deux actions
    for i = 1, #W do if type(known[i]) == "number" then claims[known[i]] = true end end
    for i = 1, #W do
        local el = W[i].el
        if not isNew[i] and el and el.u then
            -- déjà vue par un témoin : confirmée si c'en est un autre ; sa copie n'est plus à prendre
            -- (une ligne lue sans son objet ne confirme rien : elle ressemble à tout retrait du
            -- même joueur en même quantité, et un tricheur s'en servirait pour valider une fausse ligne)
            claims[el.u] = true
            local j = (not Blank(W[i].data)) and W[i].data.who ~= UNKNOWN and FindU(E, el.et, el.u)
            -- ((3.0) jamais la ligne que nos séquences de confiance tiennent pour cette ligne du journal :
            -- ce qu'un officier a lu n'est pas à confirmer par un témoin. Après le partage de deux lignes
            -- identiques ci-dessus, notre élément tient la ligne non vérifiée au nom du témoin : la lecture
            -- d'un second témoin, recollée sur l'élément du premier, la vérifiait, et un morceau forgé
            -- donnait ainsi deux lignes vérifiées pour une action.)
            if j and known[i] ~= el.u then
                local was = E.v[j]
                Verify(guild, j, sender)
                if was == 1 and E.v[j] == 2 and GBW.LiveLine then GBW.LiveLine(guild, W[i]) end   -- (3.5.0)
            end
        elseif not known[i] and W[i].data.type ~= "move" and not Blank(W[i].data) and W[i].data.who ~= UNKNOWN then
            -- (ce que nos séquences de confiance connaissent déjà n'est ni ajouté ni confirmé ;
            -- une ligne lue sans son objet, voir Same, ne sert qu'à recoller : elle n'entre jamais
            -- dans l'archive et ne compte ni pour ni contre personne. Une ligne déjà vue par un
            -- témoin mais restée sans ligne d'archive, parce qu'il l'avait lue sans son objet,
            -- entre ici : late, rapprochée de toute copie déjà là.)
            if isNew[i] then list[#list + 1] = i else late[#late + 1] = i end
        end
    end
    GiveItems(W)
    -- une copie déjà là (rapportée par un autre témoin, ou vérifiée et reçue par l'historique)
    -- est confirmée ; le reste entre à son nom
    -- (les lignes déjà vues d'abord, voir ProcessWindow)
    local found = {}
    if #late > 0 then found = GBW.MatchLate(guild, bucket, W, late, list, claims, nil) end
    -- (3.0) une ligne neuve que nos séquences de confiance tiennent sans qu'aucune ne se recolle sur
    -- ce morceau en entier, reconnue depuis ses voisines (GBW.Bridge) : connue, ni ajoutée ni confirmée
    local trusted = guild.seq[bucket]
    if trusted and trusted[1] and #list > 0 then
        local anchor, open = {}, {}
        for _, i in ipairs(list) do open[i] = true end
        for i = 1, #W do
            local el = W[i].el
            if type(known[i]) == "number" then anchor[i] = known[i]
            elseif found[i] then anchor[i] = E.u[found[i]]
            elseif el and el.u and not isNew[i] then anchor[i] = el.u end
        end
        local link = GBW.Bridge(trusted, nil, W, anchor, open)
        if next(link) then
            local rest = {}
            for _, i in ipairs(list) do
                local e = link[i]
                if e then
                    known[i] = e.u
                    claims[e.u] = true
                    local el = W[i].el
                    if el and not el.u then el.u, el.et = e.u, e.et end
                else
                    rest[#rest + 1] = i
                end
            end
            list = rest
        end
    end
    for i, j in pairs(Rematch(guild, bucket, W, list, claims, nil, #newIdx == #W and next(known) == nil)) do found[i] = j end
    if #late > 0 then
        for _, i in ipairs(late) do list[#list + 1] = i; W[i].late = true end     -- (3.5.0, l'alerte galeux : en retard)
        table.sort(list)
    end
    for _, i in ipairs(list) do
        local j = found[i]
        if j then
            W[i].el.u, W[i].el.et = E.u[j], E.t[j]
            local was = E.v[j]
            Verify(guild, j, sender)
            if was == 1 and E.v[j] == 2 and GBW.LiveLine then GBW.LiveLine(guild, W[i]) end   -- (3.5.0)
        end
    end
    for _, i in ipairs(list) do
        if not found[i] and GBW.WitnessRoom(guild, sender) then
            local _, u = AddEntry(guild, W[i].data, 1, sender)
            guild.wcount[sender] = (guild.wcount[sender] or 0) + 1
            W[i].el.u, W[i].el.et = u, W[i].data.t
        end
    end
end

-- ---------------------------------------------------------------------------
-- Lecture des journaux
-- ---------------------------------------------------------------------------
local function ReadItemTab(tab, scanTime, me)
    local W, raw = {}, {}
    local n = GetNumGuildBankTransactions(tab) or 0
    local tabName = GetGuildBankTabInfo(tab)
    if not tabName or tabName == "" then tabName = "Onglet " .. tab end
    local missing, noLink = false, false
    for i = 1, n do
        local ttype, who, link, count, tab1, tab2, y, mo, d, h = GetGuildBankTransaction(tab, i)
        if ttype then
            if not who or who == "" then missing = true end
            if not link then noLink = true end
            if not who or who == "" then who = UNKNOWN end
            local o = Offset(y, mo, d, h)
            local id, name = ItemID(link), ItemName(link)
            raw[#raw + 1] = table.concat({ ttype, who, tostring(link), tostring(count),
                tostring(tab1), tostring(tab2), tostring(o) }, "~")
            W[#W + 1] = {
                sig = ItemSig(ttype, who, id, name, count, tab1, tab2), t = scanTime - o, o = o,
                data = {
                    t = scanTime - o, o = o, kind = "item", type = ttype, who = who,
                    link = link, id = id, name = name, n = count or 0,
                    tab = tab, tabName = tabName, tab1 = tab1, tab2 = tab2, by = me,
                },
            }
        end
    end
    return W, table.concat(raw, "\n"), tabName, missing, noLink
end

local function ReadMoney(scanTime, me)
    local W, raw = {}, {}
    local n = GetNumGuildBankMoneyTransactions and GetNumGuildBankMoneyTransactions() or 0
    local missing = false
    for i = 1, n do
        local ttype, who, amount, y, mo, d, h = GetGuildBankMoneyTransaction(i)
        if ttype then
            if (not who or who == "") and ttype ~= "depositSummary" then missing = true end
            if not who or who == "" then who = UNKNOWN end
            local o = Offset(y, mo, d, h)
            raw[#raw + 1] = table.concat({ ttype, who, tostring(amount), tostring(o) }, "~")
            W[#W + 1] = {
                sig = MoneySig(ttype, who, amount), t = scanTime - o, o = o, api = i,
                data = { t = scanTime - o, o = o, kind = "money", type = ttype, who = who,
                    amount = amount or 0, tabName = "Or", by = me },
            }
        end
    end
    return W, table.concat(raw, "\n"), "Or", missing
end

-- un journal lu par nous, rangé (r : which, bucket, W avec ses heures du moment de la lecture, fp, label)
local function TakeRead(guild, r)
    guild.lastRaw[r.bucket] = r.fp
    guild.seq[r.bucket] = guild.seq[r.bucket] or {}
    local W = Orient(r.W, guild)
    -- (3.5.0) une lecture rejouée après un historique, ou la première de ce journal dans l'heure qui suit la connexion
    -- (ses lignes de « 0 h » ont pu précéder la connexion) : un rattrapage, pas du direct (l'alerte galeux, Analysis.lua ;
    -- GBW.readOnce : les journaux déjà lus cette session)
    local once = GBW.readOnce
    if not once then once = {}; GBW.readOnce = once end
    local late = r.late or (not once[r.bucket] and GetServerTime() - (GBW.loginAt or 0) < 3600)
    for _, w in ipairs(W) do w.own = true; if late then w.late = true end end
    once[r.bucket] = once[r.bucket] or GetServerTime()
    ConfirmHeads(guild)
    -- tant que le sens du journal n'est pas appris, W est peut-être à l'envers
    local whole = (GuildBankWatchDB.apiOrder ~= nil or #W == 1) or "maybe"
    local added = ProcessWindow(guild, r.bucket, W, true, r.which, r.label, whole, r.fresh)
    visitAdded = visitAdded + added
    -- (2.19.2) la ligne d'archive de chaque ligne de ce journal de l'or, par sa place dans la réponse du
    -- jeu (api) : le jackpot, qui lit le même journal dans le même événement, y trouve celle de chacun
    -- de ses dons (Lottery.lua, L.GiftLine). fresh : une ligne que cette lecture vient de créer avec cette
    -- ligne du journal même ; sinon, la séquence l'a prise pour une ligne déjà là, peut-être à tort : une
    -- copie venue par l'historique d'un autre (après une absence, celle d'une autre action de la même
    -- somme), ou, dans un journal qui se répète (deux joueurs qui donnent la même somme à tour de rôle),
    -- toute la lecture calée quelques lignes trop loin, sur la ligne d'un dépôt d'avant
    if r.bucket == "money" then
        local list = {}
        for _, w in ipairs(W) do
            if w.api and w.el and w.el.u and w.el.et and w.data then
                list[w.api] = { who = w.data.who, type = w.data.type, a = w.data.amount, u = w.el.u, t = w.el.et,
                    fresh = (w.made ~= nil and w.made == w.el.u) or nil }
            end
        end
        -- (ev : l'événement où ce journal a été lu, pour qui le reprendra, GBW.MoneyLines)
        GBW.moneyLast = { fp = r.fp, list = list, ev = r.ev }
        -- (une lecture gardée le temps d'un historique, rangée maintenant : les dons qu'elle a apportés)
        if r.held and ns.L and ns.L.Late then ns.L.Late(r.held, list) end
    end
end

-- ce journal de l'or, lu à l'instant dans cet événement (OnLogUpdate), a sa ligne d'archive pour chaque
-- place (GBW.moneyNew, lu par le jackpot) : celui que l'archive vient de ranger, ou le même que le
-- dernier rangé (from : l'événement où celui-là a été lu ; dans un journal qui se répète, un journal
-- identique peut avoir glissé depuis, et le jackpot ne le prend que lu depuis sa lecture d'avant)
function GBW.MoneyLines(fp)
    local last = GBW.moneyLast
    if last and last.fp == fp then GBW.moneyNew = { ev = GBW.logEvent, list = last.list, from = last.ev } end
end

-- Le jeu donne le nom d'un joueur seulement une fois chargé : avant, il le laisse vide. Un journal
-- où il manque un nom est relu chaque seconde, NAME_WAIT secondes au plus ; passé ce délai (un
-- personnage supprimé), il est rangé tel quel et le recollage reconnaît la ligne une fois le nom venu.
-- De même pour le lien d'un objet, à part : un client qui n'a jamais vu l'objet ne l'aura jamais
-- (voir Same). La première fois, on attend comme pour un nom ; ensuite, pour ce journal,
-- LINK_WAIT secondes seulement, tant qu'un lien y manque encore.
local NAME_WAIT, LINK_WAIT = 10, 2
local nameWait = { link = {}, cold = {}, seen = {} }
local proved = {}        -- journaux inchangés déjà comptés face à l'archive depuis la connexion
local QuerySoon

function GBW:ReadOne(which)
    local guild = self:GetGuild()
    if not guild then return end
    local scanTime, me = GetServerTime(), Me()
    local W, fp, label, bucket, missing, noLink
    if which == "money" then
        W, fp, label, missing = ReadMoney(scanTime, me)
        bucket = "money"
    else
        W, fp, label, missing, noLink = ReadItemTab(which, scanTime, me)
        bucket = "tab" .. which
        if label and not label:find("^Onglet %d+$") then guild.tabNames[which] = Clean(label, 40) end
    end
    if which == "money" then GBW.moneyNew = nil end
    -- journal vide, ou identique à la dernière lecture (rien de neuf, ou cache périmé)
    if #W == 0 then return end
    if fp == guild.lastRaw[bucket] then
        -- (3.5.0) notre demande, et le journal revenu tel qu'il était : rien de neuf, mais lu (GBW.readOnce, l'alerte
        -- galeux : ce qui y entrera ensuite viendra après)
        if scanPending == which then
            local once = GBW.readOnce
            if not once then once = {}; GBW.readOnce = once end
            once[bucket] = once[bucket] or GetServerTime()
        end
        if which == "money" then GBW.MoneyLines(fp) end
        -- rien de neuf, mais le serveur vient de le redonner à notre demande : ce journal prouve
        -- encore ce que l'archive compte en trop (une fois par session et par journal ; la
        -- lecture d'avant la 2.5.1 ne nettoyait rien)
        if scanPending == which and not missing and proved[bucket] ~= fp then
            proved[bucket] = fp
            Reconcile(guild, bucket, W, scanTime - SLACK)
        end
        return
    end
    -- Ce journal est daté de l'instant où ce contenu a été vu pour la première fois : ses « il y a
    -- N heures » comptent depuis l'arrivée de la réponse du serveur. Une lecture mise en attente
    -- (un nom ou un lien pas encore chargé, puis la banque refermée) est parfois rangée bien plus
    -- tard, à la visite suivante, avant que le serveur ait redonné ce journal : datée de ce
    -- moment-là, toutes ses heures étaient décalées, elle ne se recollait plus sur rien et ses
    -- lignes entraient une seconde fois.
    local seen = nameWait.seen[bucket]
    if not seen or seen.fp ~= fp then
        seen = { fp = fp, at = scanTime }
        nameWait.seen[bucket] = seen
    elseif seen.at ~= scanTime then
        local d = seen.at - scanTime
        for i = 1, #W do
            W[i].t = W[i].t + d
            W[i].data.t = W[i].data.t + d
        end
        scanTime = seen.at
    end
    local wait = false
    if missing then
        local since = nameWait[bucket]
        if since and GetTime() - since > 60 then since = nil end      -- une attente ancienne, jamais finie
        if not since then since = GetTime(); nameWait[bucket] = since end
        if GetTime() - since < NAME_WAIT then wait = true end
    end
    local linkWait, cold = nameWait.link, nameWait.cold
    if noLink then
        local since = linkWait[bucket]
        if since and GetTime() - since > 60 then since = nil end
        if not since then since = GetTime(); linkWait[bucket] = since end
        if GetTime() - since < (cold[bucket] and LINK_WAIT or NAME_WAIT) then wait = true else cold[bucket] = true end
    else
        cold[bucket] = nil
    end
    if wait then QuerySoon(which, 1); return end
    nameWait[bucket], linkWait[bucket] = nil, nil
    -- (fresh : le serveur vient de répondre à notre demande pour cet onglet ; sinon ce journal
    -- est peut-être celui d'une réponse plus ancienne, gardée par le jeu)
    local r = { which = which, bucket = bucket, W = W, fp = fp, label = label, fresh = (scanPending == which), ev = GBW.logEvent }
    -- L'historique d'un témoin est en train d'arriver : ce journal, lu à l'instant où il est
    -- arrivé (ses heures sont justes), est gardé tel quel et rangé à la fin du tour, dans l'ordre.
    local holding, kept = false, nil
    if ns.H then holding, kept = ns.H.HoldRead(r) end
    if holding then
        -- (2.19.2) le jackpot note la place de ses dons dans ce journal : leur ligne quand il sera rangé
        -- (le même journal déjà gardé : sa place dans celui-là)
        if which == "money" then
            if not (kept and kept.held) then
                GBW.session = GBW.session or (GetServerTime() .. "." .. math.floor(GetTime() * 1000) % 1000000)
                GBW.heldCount = (GBW.heldCount or 0) + 1
                kept = kept or r
                kept.held = GBW.session .. ":" .. GBW.heldCount
            end
            GBW.moneyNew = { ev = GBW.logEvent, held = kept.held, from = kept.ev }
        end
        return
    end
    TakeRead(guild, r)
    if which == "money" then GBW.MoneyLines(fp) end
end

-- un journal gardé pendant l'historique d'un témoin, rangé maintenant
GBW.ReplayRead = function(r)
    local guild = GBW:GetGuild()
    if guild then r.late = true; TakeRead(guild, r) end            -- (3.5.0, en retard : l'alerte galeux)
end

-- Loin de la banque, le jeu peut ne pas connaître le nombre d'onglets : on prend aussi ceux
-- que l'archive a déjà vus, et à défaut tous les onglets possibles.
local function TabCount(guild)
    local n = GetNumGuildBankTabs() or 0
    if guild then
        for tab in pairs(guild.tabNames) do if type(tab) == "number" and tab > n then n = tab end end
    end
    if n == 0 and not bankOpen then n = MAX_GUILDBANK_TABS or 8 end
    return n
end

-- la lecture à distance : true dès que le serveur a répondu une fois loin de la banque
local remote = { ok = false, misses = 0, last = -1000, asking = false }

-- Les réponses qui peuvent arriver à la place de celle de notre demande (le jackpot, Lottery.lua) :
-- celle d'une de nos demandes restée sans réponse (elle peut venir plus tard : 20 s), celle d'une
-- demande laissée à l'ouverture ou à la fermeture de la banque (4 s), celle d'une demande de
-- l'interface Blizzard ou d'un autre addon (4 s ; 20 s tant que le serveur est lent : une de nos
-- demandes est restée sans réponse dans la dernière minute), et chacune de nos demandes (8 s) : une
-- réponse étrangère décale la file, et la réponse d'une de nos demandes arrive alors à la place de la
-- suivante. Chacune avec l'heure où elle est partie et si elle était
-- pour le journal de l'or (money) : la réponse d'un onglet d'objets laisse le journal de l'or tel quel.
-- (dans GBW : Core.lua est au bout des 200 variables locales de Lua 5.1)
GBW.strays = { asking = false }
-- (3.0) own : une de nos demandes (NextQuery) ; keep : jusqu'où l'ouverture du jackpot la garde ; away :
-- partie banque fermée et restée sans réponse ; cap : une du jeu (le crochet), 20 s seulement à cause
-- d'une des nôtres sans réponse banque fermée (StrayBlocks)
GBW.Stray = function(sent, wait, money, own, away, cap)
    local st, now = GBW.strays, GetTime()
    for i = #st, 1, -1 do if now > st[i].keep then table.remove(st, i) end end
    st[#st + 1] = { sent = sent, till = now + wait, money = money, own = own, away = away, cap = cap, keep = math.max(now + wait, sent + (own and 8 or 16)) }
end
-- l'heure de la plus ancienne de ces demandes dont la réponse peut encore arriver (rien : aucune)
GBW.StraySince = function()
    local st, now, first = GBW.strays, GetTime(), nil
    for i = #st, 1, -1 do
        if now > st[i].keep then table.remove(st, i)
        elseif now <= st[i].till and (not first or st[i].sent < first) then first = st[i].sent end
    end
    return first
end
-- vrai si une réponse peut encore arriver à la place de celle d'une demande de l'or partie depuis since :
-- celle d'une demande plus ancienne, ou celle d'un onglet d'objets, quelle que soit son heure.
-- (3.0) soon : l'ouverture du jackpot. Nos demandes partent une à une, chacune après la réponse de la
-- précédente (4 s au plus) : leurs 8 s ne couvraient, par hasard, que la réponse en retard d'une autre. Elles
-- comptent donc 2 s quand rien d'autre n'est en doute : le serveur répond vite (OwnWait, pas de slowOpen),
-- aucune réponse sans demande dans les deux dernières minutes (foreign : un autre addon qui passe à côté
-- du crochet), aucune autre demande partie dans les 16 dernières secondes ou qui peut encore répondre
-- (keep). Sinon, comme avant. Une des nôtres partie banque fermée et restée sans réponse (away) ne compte
-- pas tant que le serveur n'a jamais répondu loin de la banque (remote.ok) : il n'y répondra pas plus tard.
-- Celles du jeu à 20 s seulement à cause d'une telle demande (cap) : 8 s parties avant le clic, 4 s après.
GBW.StrayBlocks = function(since, soon)
    local st, now = GBW.strays, GetTime()
    local own = soon and (st.slowOpen or 0) <= now and (st.foreign or 0) <= now and GBW.OwnWait()
    if not own then soon = false end
    for i = #st, 1, -1 do
        local x = st[i]
        if now > x.keep then table.remove(st, i)
        elseif soon and not x.own and not (x.away and not remote.ok) and (x.sent < since or not x.money) then
            own = 8     -- (une autre peut encore répondre : les nôtres comme avant)
        end
    end
    for i = 1, #st do
        local x = st[i]
        if x.sent < since or not x.money then
            if not soon then
                if now <= x.till then return true end
            elseif x.own then
                if now <= x.till and now - x.sent < own then return true end
            elseif not (x.away and not remote.ok) then
                if now <= (x.cap and math.min(x.till, x.sent + ((x.sent < since) and 8 or 4)) or x.till) then return true end
            end
        end
    end
    return false
end
-- (3.0) les allers-retours de nos demandes, la banque ouverte (OnLogUpdate) : 2 s pour les nôtres à
-- l'ouverture du jackpot si tous ceux des deux dernières minutes ont pris moins d'une seconde (au moins un) ;
-- rien sinon (comme avant)
GBW.tripLog = {}
GBW.NoteTrip = function(rt)
    local x, now = GBW.tripLog, GetTime()
    while x[1] and (now - x[1].at > 120 or #x >= 512) do table.remove(x, 1) end
    x[#x + 1] = { at = now, rt = rt }
end
GBW.OwnWait = function()
    local x, now, n = GBW.tripLog, GetTime(), 0
    for i = #x, 1, -1 do
        if now - x[i].at > 120 then table.remove(x, i)
        elseif x[i].rt >= 1 then return nil
        else n = n + 1 end
    end
    return n > 0 and 2 or nil
end
if hooksecurefunc and QueryGuildBankLog then
    hooksecurefunc("QueryGuildBankLog", function(tab)
        if not GBW.strays.asking then
            local slow, t = (GBW.strays.slow or 0) > GetTime(), GetTime()
            GBW.Stray(t, slow and 20 or 4, tab == MoneyTabIndex(), nil, nil, slow and (GBW.strays.slowOpen or 0) <= t)
        end
    end)
end

local function NextQuery()
    GBW.strays.asking = false
    scanPending = table.remove(scanQueue, 1)
    if not scanPending then
        scanToken = nil
        return
    end
    local token = {}
    scanToken = token
    -- (chaque demande du journal de l'or a son numéro : le jackpot sait à quelle demande le serveur répond)
    if scanPending == "money" then GBW.moneyAsked = (GBW.moneyAsked or 0) + 1; GBW.moneyQuery = GBW.moneyAsked end
    local sent = GetTime()
    GBW.strays.pending, GBW.strays.money = sent, scanPending == "money"   -- (la demande en cours)
    GBW.Stray(sent, 8, scanPending == "money", true)
    GBW.strays.asking = true
    QueryGuildBankLog(scanPending == "money" and MoneyTabIndex() or scanPending)
    GBW.strays.asking = false
    C_Timer.After(QUERY_TIMEOUT, function()
        if scanToken == token then      -- pas de réponse : on passe à la suite sans lire
            GBW.Stray(sent, 20, GBW.strays.money, nil, not bankOpen)   -- (sa réponse peut encore venir, à la place d'une autre)
            GBW.strays.slow = GetTime() + 60
            -- (3.0) la banque ouverte : un serveur lent pour l'ouverture du jackpot (StrayBlocks) ; banque
            -- fermée, le serveur peut simplement ne pas répondre loin d'elle (RemoteScan)
            if bankOpen then GBW.strays.slowOpen = GetTime() + 60 end
            scanPending = nil
            NextQuery()
        end
    end)
end

-- (pendant une étape du jackpot qui attend des lectures sûres de l'or, Lottery.lua, pas d'onglet
-- d'objets : une réponse étrangère décale la file tant qu'elle reste occupée)
GBW.HoldTabs = function()
    if not (ns.L and ns.L.Busy and ns.L.Busy()) then return false end
    for i = #scanQueue, 1, -1 do if scanQueue[i] ~= "money" then table.remove(scanQueue, i) end end
    return true
end

function GBW:QueryAll()
    if scanPending or #scanQueue > 0 then return end
    if not GBW.HoldTabs() then
        for tab = 1, (GetNumGuildBankTabs() or 0) do scanQueue[#scanQueue + 1] = tab end
    end
    scanQueue[#scanQueue + 1] = "money"
    NextQuery()
end

-- Un objet ou de l'or vient de bouger dans la banque ouverte : ce journal est redemandé tout de
-- suite, en tête de file, sans attendre la relecture des 20 secondes. Une demi-seconde d'attente
-- regroupe les événements d'un même dépôt.
local soon = {}
QuerySoon = function(which, delay)
    if not (bankOpen or remote.ok) or not which or soon[which] then return end
    soon[which] = true
    C_Timer.After(delay or 0.5, function()
        soon[which] = nil
        if not (bankOpen or remote.ok) or scanPending == which then return end
        if which ~= "money" and GBW.HoldTabs() then return end
        for _, q in ipairs(scanQueue) do if q == which then return end end
        table.insert(scanQueue, 1, which)
        if not scanPending then NextQuery() end
    end)
end

-- L'or que la banque contient, noté quand on est devant elle (le jeu ne le dit qu'à ce moment-là).
-- Gardé avec son heure, pour l'onglet Or.
local function NoteBankGold(sure)
    if not bankOpen or not GetGuildBankMoney then return end
    local guild = GBW:GetGuild()
    local v = GetGuildBankMoney()
    if not guild or type(v) ~= "number" or v < 0 then return end
    -- zéro à l'ouverture : le serveur n'a peut-être pas encore répondu. L'évènement de l'or, lui, fait foi.
    if v == 0 and not sure then return end
    local old = guild.bankGold
    guild.bankGold = { v = v, t = GetServerTime() }
    if not old or old.v ~= v then ScheduleRefresh() end
end

-- À chaque arrivée de journal (la nôtre ou celle de l'interface Blizzard), on relit tous
-- les onglets dont le contenu a changé : une donnée arrivée est ainsi lue tout de suite,
-- jamais plus tard avec une heure faussée.
local function OnLogUpdate()
    GBW.logEvent = (GBW.logEvent or 0) + 1     -- (les lignes neuves de l'or de cette arrivée, voir ProcessWindow)
    -- (3.0) l'aller-retour de notre demande en cours, prise pour celle-ci (StrayBlocks)
    if scanPending and bankOpen and GBW.strays.pending then GBW.NoteTrip(GetTime() - GBW.strays.pending) end
    -- (3.0) une réponse qu'aucune demande n'explique, la banque ouverte : un autre addon qui passe à côté du
    -- crochet ; ses réponses peuvent fausser les allers-retours, l'ouverture du jackpot fait comme avant
    if bankOpen and not scanPending then
        local t, why = GetTime(), false
        for _, x in ipairs(GBW.strays) do if not x.own and t <= x.till then why = true end end
        if not why then GBW.strays.foreign = t + 120 end
    end
    local guild = GBW:GetGuild()
    if guild then
        local now = GetServerTime()
        guild.lastScan = now
        if scanPending then
            guild.readAt[scanPending == "money" and "money" or ("tab" .. scanPending)] = now
        end
    end
    NoteBankGold()
    -- le serveur vient de répondre alors que la banque est fermée : la lecture à distance marche
    if not bankOpen and remote.asking and scanPending then remote.ok, remote.misses = true, 0 end
    for tab = 1, TabCount(guild) do GBW:ReadOne(tab) end
    GBW:ReadOne("money")
    -- le jackpot lit lui-même le journal de l'or, à chaque réponse à nos demandes (Lottery.lua)
    if scanPending == "money" and guild and ns.L and ns.L.OnMoneyLog then ns.L.OnMoneyLog(guild, GBW.moneyQuery) end
    if scanPending then
        scanPending, scanToken = nil, nil
        NextQuery()
    end
end

-- Lecture à distance. Le WoW officiel ne donne le journal qu'à un joueur devant la banque ; on ne
-- sait pas ce que fait le serveur de WoW Forever. On le lui demande donc aussi banque fermée, sans
-- jamais rien afficher : s'il répond, chaque joueur connecté lit le journal en continu ; s'il ne
-- répond pas, il ne se passe rien. Toutes les 3 minutes tant qu'on ne sait pas ou que ça marche,
-- toutes les 30 minutes après trois essais sans réponse.
local REMOTE_EVERY, REMOTE_SLOW = 180, 1800
local function RemoteScan()
    if not GBW.Viewer() then return end     -- un membre ne lit la banque que devant elle
    if bankOpen or scanPending or #scanQueue > 0 or not IsInGuild() then return end
    local every = (remote.ok or remote.misses < 3) and REMOTE_EVERY or REMOTE_SLOW
    if GetTime() - remote.last < every then return end
    local guild = GBW:GetGuild()
    if not guild then return end
    remote.last, remote.asking = GetTime(), true
    remote.misses = remote.misses + 1                    -- remis à zéro à la première réponse
    for tab = 1, TabCount(guild) do scanQueue[#scanQueue + 1] = tab end
    scanQueue[#scanQueue + 1] = "money"
    NextQuery()
end
GBW.RemoteStatus = function()
    if remote.ok then return "marche" end
    if remote.last < 0 then return "pas encore essayée" end
    return "pas de réponse du serveur"
end

-- ---------------------------------------------------------------------------
-- Roster : rang (confiance de la synchro), classe, arrivées et départs
-- ---------------------------------------------------------------------------
local function ReadRoster()
    local total = GetNumGuildMembers() or 0
    if total == 0 then return end
    local guild = GBW:GetGuild()
    local now = GetServerTime()
    local present, count = {}, 0
    -- Notre propre ligne (voir Me) : celle qui porte l'identifiant de notre personnage si le jeu le
    -- donne, sinon le seul joueur connecté de notre rang et de notre classe dont le nom commence
    -- par notre prénom.
    local short = UnitName("player")
    local base = FullName(short)
    local guid = UnitGUID and UnitGUID("player")
    local _, _, myRank = GetGuildInfo("player")
    local myClass
    if UnitClass then _, myClass = UnitClass("player") end
    local mine, guess, guesses
    guesses = 0
    for k in pairs(rosterRank) do rosterRank[k] = nil end
    for k in pairs(rosterOnline) do rosterOnline[k] = nil end
    local changed = false
    for i = 1, total do
        local name, rankName, rankIndex, _, _, _, _, _, online, _, class, _, _, _, _, _, rguid = GetGuildRosterInfo(i)
        local full = FullName(name)
        if full and rankIndex then
            if full == base or (guid and rguid == guid) then
                mine = full
            elseif short and short ~= "" and online and rankIndex == myRank
                and (not myClass or not class or class == myClass)
                and full:sub(1, #short + 1) == short .. " " then
                guess, guesses = full, guesses + 1
            end
            count = count + 1
            present[full] = true
            rosterRank[full] = rankIndex
            rosterOnline[full] = online and true or nil
            if guild then
                local m = guild.members[full]
                if not m then
                    m = {}
                    guild.members[full] = m
                    if guild.rosterInit then m.j = now end   -- arrivé depuis l'installation
                    changed = true
                end
                if m.left or m.r ~= rankIndex or m.c ~= class then changed = true end
                m.c, m.r, m.rn, m.left = class, rankIndex, rankName, nil
            end
        end
    end
    rosterBuiltAt = GetTime()
    if not mine and guesses == 1 then mine = guess end
    -- (plusieurs joueurs connectés ont notre prénom, notre rang et notre classe : le nom sous
    -- lequel notre propre présence nous est revenue, s'il a bien notre rang)
    local echo = GBW.echoName
    if not mine and echo and present[echo] and rosterRank[echo] == myRank then mine = echo end
    if base then
        local names = GuildBankWatchDB.fullNames
        if mine then
            if mine ~= GBW.fullName then GBW.fullName = mine; changed = true end
            names[MeKey()] = mine
        elseif count == total and GBW.fullName and not present[GBW.fullName] then
            GBW.fullName, names[MeKey()] = nil, nil      -- ce nom n'est plus dans la guilde
        end
    end
    if guild and count == total then
        -- un roster complet : ceux qui n'y sont plus ont quitté la guilde
        -- (sauf si le roster a fondu d'un coup : lecture douteuse, on attend la suivante)
        local prev = guild.rosterSize
        if guild.rosterInit and prev and total >= prev * 0.8 then
            for key, m in pairs(guild.members) do
                if not present[key] and not m.left then m.left = now; changed = true end
            end
        end
        guild.rosterSize = total
        guild.rosterInit = guild.rosterInit or now
    end
    if changed then GBW:InfoChanged() end
    if GBW.PostWake then GBW.PostWake() end        -- un officier vient peut-être d'arriver
    if guild then GBW.NoteVersions(guild) end      -- une version entendue avant de connaître son rang
end
GBW.ReadRoster = ReadRoster

-- ---------------------------------------------------------------------------
-- Les rangs de confiance
-- ---------------------------------------------------------------------------
-- Réglés une seule fois pour toute la guilde (/gbw trust) par le chef ou un officier déjà de
-- confiance : son addon l'annonce (« T3 »), puis chaque addon de confiance le redit avec sa
-- présence (« P3 »), et chaque PC le garde (g.trust : r, l'heure t du réglage, by qui l'a fait).
-- Ce qu'un autre tape ne change que son propre PC (g.trustLocal), jusqu'au réglage suivant de la
-- guilde : le plus récent des deux compte.

-- qui peut changer le réglage de toute la guilde : les rangs qu'il met déjà en confiance
local function GuildTrust(guild)
    return guild and guild.trust and guild.trust.r or DEFAULT_TRUST
end

-- Seuls les rangs de confiance de la guilde voient l'addon : la fenêtre, /gbw, les messages dans
-- la discussion, les lectures des autres. Les autres joueurs le font tourner sans rien en voir :
-- ils lisent la banque quand ils l'ouvrent et l'envoient aux officiers connectés. Le réglage de
-- la guilde compte, pas celui qu'un joueur a tapé pour son PC ; tant que le jeu n'a pas donné
-- notre rang, rien ne se montre.
local function MyRank()
    if not IsInGuild() then return nil end      -- (sorti de la guilde : l'ancien rang de la liste ne compte plus)
    local _, _, r = GetGuildInfo("player")
    if type(r) ~= "number" then r = rosterRank[Me()] end
    return r
end

local function Viewer()
    local r = MyRank()
    return r ~= nil and r <= GuildTrust(GBW:GetGuild())
end
GBW.Viewer = Viewer


-- les rangs dont les lectures comptent sur ce PC
local function TrustRank(guild)
    guild = guild or GBW:GetGuild()
    if not guild then return DEFAULT_TRUST end
    local l, s = guild.trustLocal, guild.trust
    if l and (not s or l.t >= s.t) then return l.r end
    return GuildTrust(guild)
end
GBW.TrustRank = function() return TrustRank() end
GBW.GuildTrust = function(guild) return GuildTrust(guild) end

local function RankNow(name)
    if rosterRank[name] == nil and GetTime() - rosterBuiltAt > 10 then ReadRoster() end
    return rosterRank[name]
end

-- ce joueur voit-il l'addon ? (seuls ceux-là reçoivent nos lectures et notre historique)
local function CanSee(name)
    local r = RankNow(name)
    return r ~= nil and r <= GuildTrust(GBW:GetGuild())
end
GBW.CanSee = function(name) return CanSee(name) end

-- Une version entendue d'un rang qui a accès à l'addon (2.16.0) : gardée si elle est plus récente que
-- la nôtre et que celle déjà gardée (ou que celle-ci n'a plus été redite depuis 14 jours) ; redite,
-- son heure est remise à maintenant. La première fois, la fenêtre et le bouton le disent.
function GBW.NoteVersion(v)
    local db = GuildBankWatchDB
    if not db or not GBW.Newer(v, VERSION) then return end
    local now = GetServerTime()
    if db.newest == v then db.newestAt = now; return end
    if GBW.Newer(db.newest, v) and not GBW.UpdateStale() then return end
    local was = GBW.UpdateWaiting()
    db.newest, db.newestAt = v, now
    if not was then GBW.UpdateChanged() end
end
-- les présences entendues pendant cette session avant de connaître le rang de leur auteur, relues à
-- chaque lecture de la liste de guilde. Seulement elles : une version dite autrefois par quelqu'un dont
-- le rang n'avait pas accès (un membre) n'est jamais crue plus tard, même s'il est promu entre-temps ;
-- sa prochaine présence le sera.
GBW.unranked = {}
function GBW.NoteVersions(guild)
    local wait = GBW.unranked
    if not guild or next(wait) == nil then return end
    local limit = GuildTrust(guild)
    for name, v in pairs(wait) do
        local r = rosterRank[name]
        if r ~= nil then
            wait[name] = nil
            if r <= limit then GBW.NoteVersion(v) end
        end
    end
end

local function CanSetTrust(name)
    local r = (name == Me()) and MyRank() or RankNow(name)
    return r ~= nil and r <= GuildTrust(GBW:GetGuild())
end

-- ce que dit /gbw trust ou /gbw status
local function TrustText(guild)
    local r = TrustRank(guild)
    local l, s = guild and guild.trustLocal, guild and guild.trust
    if l and (not s or l.t >= s.t) then return ns.Tf("Rangs de confiance : 0 à %s, sur ton PC seulement.", r) end
    if s then
        return ns.Tf("Rangs de confiance : 0 à %s, réglés pour la guilde par %s le %s.", r, GBW.Short(s.by or "?"),
            ns.W.Date("%d/%m", s.t))
    end
    return ns.Tf("Rangs de confiance : 0 à %s (sans réglage : du chef aux officiers).", r)
end

-- ---------------------------------------------------------------------------
-- Synchro entre officiers
-- ---------------------------------------------------------------------------
-- Quand on lit du nouveau, on envoie aux autres un "morceau" de journal : les nouvelles
-- lignes + quelques lignes d'ancrage autour. Ils le recollent sur leur copie comme un scan.
local function IsTrusted(sender)
    local r = RankNow(sender)
    return r ~= nil and r <= TrustRank()
end
GBW.IsTrusted = IsTrusted
GBW.RankOf = function(name) return rosterRank[name] end
GBW.InRoster = function(name) return RankNow(name) ~= nil end      -- (la liste de guilde relue s'il le faut)

-- Une ligne non vérifiée compte comme vérifiée tant que celui qui l'a lue de ses yeux est dans les
-- rangs de confiance (/gbw trust). Rien n'est réécrit dans l'archive : le réglage remis, elle
-- redevient non vérifiée. Jamais une ligne seulement relayée d'un historique (« *nom »), jamais
-- celle d'un lecteur déjà pris à mentir, et jamais une ligne dont la même action compte déjà, à TOL
-- près : une ligne vérifiée identique, ou une ligne identique d'un autre lecteur, rangée avant elle,
-- qui compte de la même façon. (Deux lignes identiques du même lecteur sont deux actions : son
-- journal les montrait toutes les deux.)
-- trusted : une table facultative qui garde la réponse par lecteur le temps d'un calcul.
local function TrustCounts(guild, i, trusted)
    local E = guild.E
    local V, RD = E.v, E.rd
    if V[i] ~= 1 then return false end
    local rd = RD[i]
    if not rd or rd == "" or rd:sub(1, 1) == "*" then return false end
    local ok
    if trusted then ok = trusted[rd] end
    if ok == nil then
        ok = (guild.liars[rd] or 0) == 0 and IsTrusted(rd)
        if trusted then trusted[rd] = ok end
    end
    if not ok then return false end
    return not Match(E, E.t[i], E.kt[i], E.who[i], E.id[i], E.n[i], E.tab[i], E.ex[i], nil, TOL, function(j)
        if j == i then return false end
        if V[j] == 2 then return true end
        return V[j] == 1 and j < i and RD[j] ~= rd and TrustCounts(guild, j, trusted)
    end)
end
GBW.TrustCounts = TrustCounts

-- un envoi refusé parce que Blizzard limite le débit : on réessaiera, ce n'est pas un échec
local function Throttled(res)
    local R = Enum and Enum.SendAddonMessageResult
    return R ~= nil and (res == R.AddonMessageThrottle or res == R.ChannelThrottle)
end
GBW.SendOk = function(res) return res == nil or res == true or res == 0 end
GBW.Throttled = Throttled
GBW.SyncBusy = function() return #sendQueue > 0 or (#postQueue > 0 and sendTicker ~= nil) end

-- Qui peut recevoir nos lectures : un officier (rang de confiance de la guilde) qui a l'addon,
-- entendu depuis moins d'un quart d'heure (chaque addon le dit à la guilde tous les quarts d'heure)
-- ou en ligne d'après le roster, et qu'aucun message privé n'a manqué depuis (il est parti).
local HEARD_FOR = 1020
local heard, away = {}, {}       -- [nom complet] = GetTime() : entendu ; « aucun joueur nommé »
local viewersAt, viewersList = -1000, {}

local function Online(name)
    local h, a = heard[name], away[name]
    if a and (not h or a >= h) then return false end
    return (h ~= nil and GetTime() - h < HEARD_FOR) or rosterOnline[name] == true
end

local function OnlineViewers()
    if GetTime() - viewersAt < 5 then return viewersList end
    viewersAt = GetTime()
    local out, guild = {}, GBW:GetGuild()
    if guild then
        local me = Me()
        for name in pairs(guild.addon) do
            if name ~= me and Online(name) and GBW.HasAddon(guild, name) and CanSee(name) then out[#out + 1] = name end
        end
        table.sort(out)
    end
    viewersList = out
    return out
end
GBW.OnlineViewers = OnlineViewers
GBW.Online = Online               -- (les recettes, RecipeShare.lua)

-- Un morceau de journal part en messages privés d'addon (invisibles dans la discussion) aux
-- officiers connectés quand il commence (item.to), un message à la fois chez chacun. Sans officier
-- connecté, celui d'un membre attend (MEMBER_WAIT) : il n'a personne d'autre pour le garder ;
-- celui d'un officier attend que les autres se fassent connaître, puis est abandonné : ils
-- l'auront par l'historique. Un destinataire parti en route est retiré ; si tous partent, le
-- morceau repart de zéro au prochain officier. Renvoie "sent", "wait" ou "empty".
local function SendPost()
    -- (3.0) la file est celle du compte : ce qu'un autre personnage a gardé pour une autre guilde
    -- attend qu'on y revienne (jusqu'à son heure), il ne part pas aux officiers de celle-ci
    local cur, k = GuildKey(), 1
    -- (3.0) juste après la connexion, le jeu peut ne pas encore dire notre guilde : tout attend
    -- (chaque morceau aurait été pris pour celui d'une autre guilde, et ceux d'un officier jetés)
    if not cur and IsInGuild() then return (#postQueue > 0) and "sent" or "empty" end
    while postQueue[k] do
        local item = postQueue[k]
        local hold = item.wait and MEMBER_WAIT or VIEWER_WAIT
        local age = GetServerTime() - (item.at or 0)
        if item.guild and item.guild ~= cur then
            if age > (item.to and math.max(hold, MAX_QUEUE_AGE) or hold) then table.remove(postQueue, k) else k = k + 1 end
        elseif item.to then
            local i = 1
            while i <= #item.to do
                if Online(item.to[i]) then i = i + 1
                else
                    table.remove(item.to, i)
                    if i < item.ti then item.ti = item.ti - 1 end
                end
            end
            if item.ti > #item.to then item.ti, item.mi = 1, item.mi + 1 end
            if #item.to == 0 then item.to = nil; item.gone = item.only end
        end
        -- (item.only : pour ses destinataires seulement ; partis, il n'est pas envoyé aux autres)
        if item.guild and item.guild ~= cur then
            -- (d'une autre guilde, vu plus haut)
        elseif item.gone or age > (item.to and math.max(hold, MAX_QUEUE_AGE) or hold) then
            table.remove(postQueue, k)
        elseif not item.to then
            local to = OnlineViewers()
            if #to == 0 then return "wait" end
            item.to, item.ti, item.mi, item.tries = {}, 1, 1, 0
            for i, name in ipairs(to) do item.to[i] = name end
        elseif item.mi > #item.msgs then
            table.remove(postQueue, k)
        else
            local target = GBW.WhisperTo(item.to[item.ti])
            GBW.Whispered(target)
            local res = C_ChatInfo.SendAddonMessage(PREFIX, item.msgs[item.mi], "WHISPER", target)
            local ok = GBW.SendOk(res)
            if ok or not Throttled(res) then
                item.tries = ok and 0 or (item.tries or 0) + 1
                if ok then
                    item.ti = item.ti + 1
                    if item.ti > #item.to then item.ti, item.mi = 1, item.mi + 1 end
                elseif item.tries >= 30 then             -- ce destinataire ne reçoit pas : on le laisse
                    table.remove(item.to, item.ti)
                    item.tries = 0
                    if item.ti > #item.to then item.ti, item.mi = 1, item.mi + 1 end
                    if #item.to == 0 then item.to = nil; item.gone = item.only end
                end
            end
            return "sent"
        end
    end
    return "empty"
end

local function SendOne()
    local item = sendQueue[1]
    if item and item.at and GetServerTime() - item.at > MAX_QUEUE_AGE then table.remove(sendQueue, 1); return end
    if item and item.til and GetServerTime() > item.til then table.remove(sendQueue, 1); return end   -- (3.4.0, GBW.TellGuild)
    if not IsInGuild() then return end
    -- (3.4.0) un message gardé pour une guilde (GBW.TellGuild) ne part que dans elle ; tant que le jeu ne la donne pas
    -- encore (juste après une connexion), il attend
    if item and item.guild then
        local cur = GuildKey()
        if not cur then return end
        if item.guild ~= cur then table.remove(sendQueue, 1); return end
    end
    -- en instance, les messages d'addon peuvent être bloqués : on attend d'en sortir
    if IsInInstance and IsInInstance() then return end
    if item then                -- d'abord ce qui est dit à la guilde (présence, réglage)
        local res = C_ChatInfo.SendAddonMessage(PREFIX, item.msg, "GUILD")
        local ok = (res == nil or res == true or res == 0)
        if not ok and Throttled(res) then return end
        item.tries = (item.tries or 0) + 1
        if ok or item.tries >= 30 then table.remove(sendQueue, 1) end
        return
    end
    -- rien à envoyer maintenant : les recettes (RecipeShare.lua), qui passent après tout le reste ; sinon le
    -- ticker s'arrête, et repart avec le prochain morceau ou le prochain joueur entendu
    if SendPost() ~= "sent" and not (GBW.SendLow and GBW.SendLow()) and sendTicker then sendTicker:Cancel(); sendTicker = nil end
end

local function StartSender()
    if sendTicker or (#sendQueue == 0 and #postQueue == 0 and not (GBW.LowPending and GBW.LowPending())) then return end
    sendTicker = C_Timer.NewTicker(SEND_INTERVAL, SendOne)
end
GBW.PostWake = function() viewersAt = -1000; StartSender() end

-- (3.4.0) un message à toute la guilde, devant ceux qui attendent (les bandeaux du jackpot, Banner.lua) ; ttl : au-delà
-- de ce délai (en secondes), il n'est plus envoyé
function GBW.TellGuild(msg, ttl)
    if not GuildBankWatchDB.settings.sync then return end
    local now = GetServerTime()
    -- (la file est commune aux personnages du compte : le message ne part que dans sa guilde ; ces messages-là gardent
    -- leur ordre entre eux, devant la présence (P3, toujours ajoutée à la fin) : après le dernier d'entre eux, où qu'il
    -- soit (un réglage T3 peut s'être mis devant eux))
    local i = 1
    for k = #sendQueue, 1, -1 do if sendQueue[k].til then i = k + 1; break end end
    table.insert(sendQueue, i, { msg = msg, at = now, til = now + (ttl or 600), guild = GuildKey() })
    StartSender()
end

-- messages de synchro en attente (ceux de la guilde, et ce qui reste des morceaux)
local function Pending()
    local n = #sendQueue
    for _, item in ipairs(postQueue) do n = n + #item.msgs - (item.mi or 1) + 1 end
    return n
end

-- Ce qu'en ferait un autre, qui savait ce que nous savions avant la première ligne neuve
-- (first) : son recollage doit tomber à la vraie place. Dans une suite d'actions identiques,
-- trois lignes d'ancrage peuvent se recoller une ligne plus loin : une ligne neuve passerait
-- pour connue chez lui, et sa lecture suivante ne se recollerait plus (25 doublons).
local function ClearAnchors(W, a, first, b, seg)
    local known, chunk = {}, {}
    for i = 1, first - 1 do known[i] = W[i] end
    for i = a, b do chunk[#chunk + 1] = W[i] end
    local k, ov = Place(known, chunk, nil)
    if not (k == 1 - a and ov == first - a) then return false end
    -- (3.0) Ni ailleurs dans notre segment, qui tient aussi des actions d'avant ce journal : celui
    -- qui reçoit les tient souvent, et recollait le morceau sur une rafale identique d'une heure plus
    -- tôt (le même « 0 h » leur convient), où il recouvrait plus de lignes ; la ligne neuve y passait
    -- pour connue et n'entrait jamais. (Rien de plus de trois heures avant ces lignes ne leur ressemble.)
    if not seg then return true end
    local pa, pf
    for q = #seg, 1, -1 do
        if seg[q] == W[first].el then pf = q end
        if seg[q] == W[a].el then pa = q; break end
    end
    if not (pa and pf and pf - pa == first - a) then return true end
    local from = W[a].t - 3 * TOL
    local q0 = pa
    while q0 > 1 and seg[q0 - 1].t >= from do q0 = q0 - 1 end
    local before = {}
    for q = q0, pf - 1 do before[#before + 1] = seg[q] end
    local k2, ov2 = Place(before, chunk, nil)
    return k2 == 1 - (pa - q0 + 1) and ov2 == first - a
end

-- Une ligne d'un morceau en texte court (J3) : "t~o~type~qui~objet~quantité~onglet1~onglet2~montant".
-- Le nom de l'objet n'y est pas : celui qui reçoit le retrouve par son numéro.
local function PackLine(d)
    local f = { d.t, d.o or "", d.type, Clean(d.who, 48), d.id or "", d.n or "", d.tab1 or "", d.tab2 or "", d.amount or "" }
    for x = 1, #f do
        f[x] = tostring(f[x])
        if f[x]:find("[~%^]") then return nil end
    end
    return table.concat(f, "~")
end

-- apart : cette lecture a signalé un trou possible (elle ne prolonge pas le morceau précédent) ;
-- seg : le segment de nos séquences où cette lecture est recollée (voir ClearAnchors)
function GBW:BroadcastWindow(W, a, b, tab, label, apart, seg)
    if not GuildBankWatchDB.settings.sync or not IsInGuild() then return end
    local first = a
    a = math.max(1, first - ANCHORS)
    b = math.min(#W, b + ANCHORS)
    while a > 1 and not ClearAnchors(W, a, first, b, seg) do a = a - 1 end
    local lines = {}
    for i = a, b do
        local line = PackLine(W[i].data)
        if not line then return end            -- ne devrait jamais arriver : on n'envoie rien plutôt qu'un morceau incomplet
        lines[#lines + 1] = line
    end
    local kind = (tab == "money") and "money" or "item"
    local wait, guild = not Viewer() or nil, GuildKey()
    -- (3.0) Un membre sans officier connecté : sa lecture qui suit la précédente, encore en attente
    -- (même journal, sa première ligne neuve juste après la dernière de ce morceau-là), prolonge ce
    -- morceau au lieu d'en faire un de plus, jusqu'à 60 lignes (ce que chacun accepte d'un membre). La
    -- file (POST_MAX, 400) ne tenait qu'une douzaine d'heures d'un membre qui lit souvent : les plus
    -- vieux morceaux étaient jetés sans rien dire. La ligne où finit un morceau n'est gardée que le temps
    -- de la session (GBW.postTail, pas dans la sauvegarde).
    GBW.postTail = GBW.postTail or setmetatable({}, { __mode = "k" })
    local tails = GBW.postTail
    -- (une ligne sans son objet ou « Inconnu » entre x et y)
    local function Odd(x, y)
        for i = x, y do
            local dt = W[i].data
            if dt.who == UNKNOWN or (kind == "item" and not dt.id) then return true end
        end
        return false
    end
    -- ((3.0) jamais d'une lecture qui a signalé un trou possible : son recollage sur la précédente
    -- est une supposition, que le morceau prolongé donnerait pour sûre ; seule, avec ses lignes
    -- d'appui, chacun la recolle lui-même)
    if wait and not apart and first > 1 and W[first - 1].el then
        for k = #postQueue, 1, -1 do
            local it = postQueue[k]
            if it.guild == guild and it.kind == kind and it.tab == tab then
                local n = it.lines and (#it.lines + b - first + 1)
                -- ((3.0) dans la journée de sa première lecture : un morceau gardé plus longtemps
                -- pouvait tenir une ligne de plus de 60 jours, et tout le morceau était refusé ; jamais
                -- avec une ligne sans son objet ou « Inconnu » : la suivante la renvoie complète, et une
                -- 2.19.2 refuse tout un morceau qui en tient une)
                if not it.to and it.wait and tails[it] and tails[it] == W[first - 1].el and n <= 60
                    and not it.odd and not Odd(first, b) and GetServerTime() - (it.born or 0) < 86400 then
                    for x = first - a + 1, #lines do it.lines[#it.lines + 1] = lines[x] end
                    it.msgs, it.at = GBW.ChunkMsgs(it.cid, kind, tab, label, it.lines), GetServerTime()
                    tails[it] = W[b].el
                    StartSender()
                    return
                end
                break
            end
        end
    end
    local db = GuildBankWatchDB
    db.chunkCounter = db.chunkCounter + 1
    local cid = tostring(db.chunkCounter)
    local item = { msgs = GBW.ChunkMsgs(cid, kind, tab, label, lines), at = GetServerTime(), wait = wait, guild = guild }
    if wait then
        item.cid, item.kind, item.tab, item.lines = cid, kind, tab, lines
        item.born, item.odd = item.at, Odd(a, b) or nil
        tails[item] = W[b].el
    end
    if #postQueue >= POST_MAX then table.remove(postQueue, (#postQueue > 1 and postQueue[1].to) and 2 or 1) end
    postQueue[#postQueue + 1] = item
    StartSender()
end

-- les messages d'un morceau : "H3" (le morceau, sa sorte, son onglet, son nom, son nombre de lignes),
-- puis les lignes, autant que possible par message : "J3", le morceau, la place de la première, les lignes
function GBW.ChunkMsgs(cid, kind, tab, label, lines)
    local msgs = { table.concat({ "H3", cid, kind, (kind == "item") and tostring(tab) or "",
        Clean(label, 24), tostring(#lines) }, "\t") }
    local parts, size, at = {}, 0, 1
    local room = 240 - #cid
    for x, line in ipairs(lines) do
        if #parts > 0 and size + #line + 1 > room then
            msgs[#msgs + 1] = "J3\t" .. cid .. "\t" .. at .. "\t" .. table.concat(parts, "^")
            parts, size = {}, 0
        end
        if #parts == 0 then at = x end
        parts[#parts + 1] = line
        size = size + #line + 1
    end
    msgs[#msgs + 1] = "J3\t" .. cid .. "\t" .. at .. "\t" .. table.concat(parts, "^")
    return msgs
end

-- ---------------------------------------------------------------------------
-- Qui a l'addon
-- ---------------------------------------------------------------------------
-- Chaque addon le dit à la guilde à la connexion, puis tous les quarts d'heure ; une lecture
-- partagée ou une demande d'historique le dit aussi. Gardé 30 jours après la dernière fois.
local ADDON_SEEN     = 30 * 86400
local PRESENCE_EVERY = 900

local function SeenWithAddon(name)
    local guild = name and GBW:GetGuild()
    if not guild then return end
    local now, last = GetServerTime(), guild.addon[name]
    guild.addon[name] = now
    if not last or now - last > ADDON_SEEN then ScheduleRefresh() end
end

function GBW.HasAddon(guild, key)
    if key == Me() then return true end
    local t = guild and guild.addon and guild.addon[key]
    return t ~= nil and GetServerTime() - t <= ADDON_SEEN
end

-- le réglage de la guilde, à la suite d'un « P3 » ou d'un « T3 » : rang, heure, qui l'a fait
local function TrustFields(s)
    return "\t" .. s.r .. "\t" .. s.t .. "\t" .. (s.by or "")
end

local function SayPresent()
    if not IsInGuild() or not GuildBankWatchDB.settings.sync then return end
    local guild = GBW:GetGuild()
    local s = guild and guild.trust
    -- (à la suite, depuis la 2.5.2 : la version, pour que /gbw status dise qui est resté sur une
    -- version d'avant ; puis une marque propre à cette connexion, l'identifiant du personnage et
    -- l'heure, à quoi nous reconnaissons notre propre message quand le jeu nous le renvoie, voir Me)
    if not GBW.nonce then
        local id = (UnitGUID and UnitGUID("player")) or UnitName("player") or "?"
        -- (et un nombre propre à ce client, l'adresse d'une table neuve : sans lui, deux joueurs au
        -- même prénom dont la première présence tombe à la même seconde auraient la même marque)
        local own = ("000000" .. (tostring({}):match("(%x+)%s*$") or "")):sub(-6)
        GBW.nonce = tostring(id):gsub("[^%w%-]", "") .. "." .. (GetServerTime() % 100000) .. "." .. own
    end
    -- (2.18.0 : puis la date du dernier changement de nos recettes, RecipeShare.lua, vide sans recette ;
    -- 2.19.0 : puis les niveaux de nos métiers, RecipeShare.lua, absents si le jeu ne les donne pas)
    local okL, levels = pcall(function() return GBW.LevelStamp and GBW.LevelStamp() end)
    if not okL or type(levels) ~= "string" then levels = nil end
    sendQueue[#sendQueue + 1] = { msg = "P3" .. (s and TrustFields(s) or "\t\t\t") .. "\t" .. (GBW.SAID or VERSION) .. "\t" .. GBW.nonce
        .. "\t" .. (GBW.RecipeStamp and GBW.RecipeStamp() or "") .. (levels and ("\t" .. levels) or ""),
        at = GetServerTime() }
    StartSender()
end

-- Un réglage de la guilde reçu (« T3 », ou avec une présence « P3 ») : pris s'il vient de quelqu'un
-- de confiance pour le réglage de la guilde, s'il est plus récent que le nôtre et pas dans le futur.
-- Une présence sans le dernier réglage : si notre rang lui inspire confiance, on le lui redit bientôt
-- (au plus une fois toutes les deux minutes), pour qu'un nouveau l'ait sans attendre un quart d'heure.
local quickPresence = -1000
local function TakeTrust(sender, f, presence)
    local guild = GBW:GetGuild()
    if not guild then return end
    local r, t, by = tonumber(f[2]), tonumber(f[3]), f[4]
    local mine = guild.trust
    if r and t and r == math.floor(r) and r >= 0 and r <= MAX_RANK and t > 0 and t <= GetServerTime() + 300
        and (not mine or t > mine.t or (t == mine.t and (by or "") > (mine.by or "")))
        and CanSetTrust(sender) then
        guild.trust = { r = r, t = t, by = Clean(by ~= "" and by or sender, 60) }
        GBW:InfoChanged()
        return
    end
    mine = guild.trust
    if not presence or not mine or (t and t >= mine.t) then return end
    local me = RankNow(Me())
    if me and me <= (r or DEFAULT_TRUST) and GetTime() - quickPresence > 120 then
        quickPresence = GetTime()
        C_Timer.After(3 + math.random() * 15, SayPresent)
    end
end

-- Un joueur qui vient d'installer l'addon ne sait pas encore qui l'a : un officier se fait connaître
-- bientôt (au plus toutes les 30 s), pour que les lectures de ce joueur lui arrivent sans attendre.
local freshPresence = -1000
local function GreetFresh()
    if GetTime() - freshPresence < 30 or not Viewer() then return end
    freshPresence = GetTime()
    C_Timer.After(2 + math.random() * 8, SayPresent)
end

-- Le réglage de la guilde (/gbw trust, les Réglages) : annoncé tout de suite, devant la synchro en
-- attente ; un réglage pas encore parti est remplacé. Son heure toujours après celle du précédent :
-- deux clics dans la même seconde ne doivent pas faire deux réglages que les autres départagent mal.
function GBW.SetGuildTrust(r)   -- (pas une locale : le fichier en a presque 200)
    local guild = GBW:GetGuild()
    if not guild or not CanSetTrust(Me()) or type(r) ~= "number" or r ~= math.floor(r) or r < 0 or r > MAX_RANK then
        return false
    end
    local now = GetServerTime()
    local t = math.max(now, (guild.trust and guild.trust.t or 0) + 1)
    guild.trust, guild.trustLocal = { r = r, t = t, by = Me() }, nil
    for i = #sendQueue, 1, -1 do          -- (un réglage d'avant pas encore parti ne part plus, partage coupé compris)
        if sendQueue[i].msg:sub(1, 2) == "T3" then table.remove(sendQueue, i) end
    end
    if GuildBankWatchDB.settings.sync then
        table.insert(sendQueue, 1, { msg = "T3" .. TrustFields(guild.trust), at = now })
        StartSender()
    end
    GBW:InfoChanged()
    return true
end
GBW.CanSetTrust = function() return CanSetTrust(Me()) end
GBW.MyRank = function() return MyRank() end

-- Les rangs de la guilde, pour les Réglages : { r, nom, membres } du chef (0) au dernier. Les noms
-- donnés par le jeu, sinon ceux de la liste de guilde ; les membres comptés dans la liste.
function GBW.RankList()
    local guild = GBW:GetGuild()
    local names, counts, top = {}, {}, -1
    local n = GuildControlGetNumRanks and GuildControlGetNumRanks()
    if type(n) == "number" and n > 0 then
        top = math.min(n, MAX_RANK + 1) - 1
        for i = 1, top + 1 do
            local nm = GuildControlGetRankName and GuildControlGetRankName(i)
            if type(nm) == "string" and nm ~= "" then names[i - 1] = nm end
        end
    end
    for _, m in pairs(guild and guild.members or {}) do
        local r = m.r
        if not m.left and type(r) == "number" and r >= 0 and r <= MAX_RANK then
            counts[r] = (counts[r] or 0) + 1
            if not names[r] and type(m.rn) == "string" and m.rn ~= "" then names[r] = m.rn end
            if r > top then top = r end
        end
    end
    local out = {}
    for r = 0, top do out[#out + 1] = { r = r, name = names[r], count = counts[r] or 0 } end
    return out
end

local function StartPresence()
    C_Timer.After(20 + math.random() * 40, function()
        SayPresent()
        C_Timer.NewTicker(PRESENCE_EVERY, SayPresent)
    end)
end

-- ---------------------------------------------------------------------------
-- Les choix des officiers sur un joueur (valider, surveiller, liste blanche), partagés en privé
-- ---------------------------------------------------------------------------
-- Un message « V3 » : des choix "joueur~choix~heure~qui" séparés par ^. Jamais sur le canal de la
-- guilde : un membre ne doit pas pouvoir lire qui est surveillé. Le plus récent gagne (à égalité, le
-- nom de qui l'a fait départage, pour que tous gardent le même). Seuls ceux qui voient l'addon en
-- envoient et en prennent.
local VERDICT_KINDS = { ok = true, watch = true, white = true, none = true }

local function VerdictMessages(list)
    local out, cur = {}, ""
    for _, e in ipairs(list) do
        if cur ~= "" and #cur + 1 + #e > 230 then
            out[#out + 1] = "V3\t" .. cur
            cur = e
        else
            cur = (cur == "") and e or (cur .. "^" .. e)
        end
    end
    if cur ~= "" then out[#out + 1] = "V3\t" .. cur end
    return out
end

local function VerdictEntry(key, v)
    return key .. "~" .. v.s .. "~" .. (v.t or 0) .. "~" .. (v.by or "")
end

local function QueuePost(item)
    item.guild = item.guild or GuildKey()
    if #postQueue >= POST_MAX then table.remove(postQueue, (#postQueue > 1 and postQueue[1].to) and 2 or 1) end
    postQueue[#postQueue + 1] = item
    StartSender()
end
GBW.QueuePost = QueuePost            -- (les tirages de la loterie, Lottery.lua)

-- un choix qui vient d'être fait : à chaque officier connecté
function GBW.ShareVerdict(key, v)
    if not Viewer() or not GuildBankWatchDB.settings.sync then return end
    QueuePost({ msgs = VerdictMessages({ VerdictEntry(key, v) }), at = GetServerTime() })
end

-- tous nos choix, à un officier qu'on entend (une fois par session, puis au plus toutes les 6 h)
local verdictsSent = {}
function GBW.ShareVerdicts(name)
    if not Viewer() or not CanSee(name) then return end
    if verdictsSent[name] and GetTime() - verdictsSent[name] < 6 * 3600 then return end
    local guild = GBW:GetGuild()
    if not guild then return end
    verdictsSent[name] = GetTime()
    local list = {}
    for key, v in pairs(guild.verdicts) do list[#list + 1] = VerdictEntry(key, v) end
    if #list == 0 then return end
    table.sort(list)
    QueuePost({ msgs = VerdictMessages(list), at = GetServerTime(), to = { name }, ti = 1, mi = 1, tries = 0 })
end

-- des choix reçus d'un officier : pris s'ils sont plus récents que les nôtres
function GBW.TakeVerdicts(sender, text)
    if not Viewer() or not CanSee(sender) then return end
    local guild = GBW:GetGuild()
    if not guild then return end
    local now, changed = GetServerTime(), false
    for e in (text .. "^"):gmatch("([^%^]*)%^") do
        local p = Split(e, "~")
        local key, s, t = p[1], p[2], tonumber(p[3])
        if #p == 4 and VERDICT_KINDS[s] and t and t >= 0 and t <= now + 300 and #key <= 60 and key:find("-", 1, true) then
            local by = Clean(p[4] ~= "" and p[4] or sender, 60)
            local mine = guild.verdicts[key]
            if not mine or t > (mine.t or 0) or (t == (mine.t or 0) and by > (mine.by or "")) then
                guild.verdicts[key] = { s = s, t = t, by = by }
                if GBW.LiveTouch then GBW.LiveTouch(guild, key) end           -- (3.5.0)
                changed = true
            end
        end
    end
    -- ((3.5.0) la version change tout de suite : l'alerte galeux ne juge jamais sur un bilan d'avant ce choix)
    if changed then GBW.infoVersion = GBW.infoVersion + 1; GBW:InfoChanged() end
end

local function ProcessReceived(sender, c, replay)
    -- pendant qu'on nous envoie l'historique, la synchro peut devoir attendre son tour (History.lua)
    if not replay and ns.H and ns.H.Hold(sender, c) then return end
    local guild = GBW:GetGuild()
    if not guild then return end
    local bucket = (c.kind == "money") and "money" or ("tab" .. c.tab)
    local now = GetServerTime()
    local W = {}
    for i = 1, c.count do
        local f = c.items[i]
        local t, o = tonumber(f[4]), tonumber(f[5])
        -- un témoin ne peut pas dater une ligne dans le futur ni plus de 60 jours en arrière
        if not c.trusted and (t > now + 600 or t < now - 60 * 86400) then return end
        local d = { t = t, o = o, type = f[6], who = f[7], by = sender, via = "sync", tabName = c.label }
        local sig
        if c.kind == "money" then
            d.kind = "money"
            d.amount = tonumber(f[13]) or 0
            sig = MoneySig(d.type, d.who, d.amount)
        else
            d.kind = "item"
            d.id = tonumber(f[8])
            d.name = (f[9] ~= "" and f[9]) or nil
            if not d.name and d.id and C_Item and C_Item.GetItemNameByID then d.name = C_Item.GetItemNameByID(d.id) end
            d.n = tonumber(f[10]) or 0
            d.tab, d.tab1, d.tab2 = c.tab, tonumber(f[11]), tonumber(f[12])
            sig = ItemSig(d.type, d.who, d.id, (f[9] ~= "" and f[9]) or nil, d.n, d.tab1, d.tab2)
        end
        W[i] = { sig = sig, t = t, o = o, data = d, late = replay or nil }   -- (3.5.0, late : l'alerte galeux)
    end
    local seq = c.trusted and guild.seq[bucket] or guild.wseq[bucket]
    -- morceau plus vieux que tout ce qu'on garde : impossible à vérifier, on l'ignore
    if seq and SeqCount(seq) >= (c.trusted and SEQ_KEEP or WSEQ_KEEP) and seq[1] and seq[1][1] and W[#W].t < seq[1][1].t then return end
    if c.trusted then
        ProcessWindow(guild, bucket, W, false, c.tab or "money", c.label)
    else
        WitnessWindow(guild, bucket, W, sender)
    end
end

GBW.Replay = function(sender, c) ProcessReceived(sender, c, true) end

-- Le nom tel que le jeu nous l'a donné, pour lui répondre en privé : sur WoW Forever les noms
-- arrivent sans royaume, et "Nom-<notre royaume>" n'existe pas pour le serveur.
local rawSender = {}
local function BaseName(name) return (name:match("^([^%-]+)%-") or name) end
GBW.BaseName = BaseName
local failedFull = {}       -- noms avec royaume que le serveur a déjà refusés : la fois suivante, sans
function GBW.WhisperTo(key)
    if not key then return nil end
    local target = rawSender[key] or key
    local suffix = "-" .. Realm()
    if target:sub(-#suffix) == suffix then target = target:sub(1, -#suffix - 1) end
    if failedFull[target] then target = BaseName(target) end
    return target
end

-- Un message privé de l'addon à un joueur introuvable (il vient de se déconnecter) : le jeu
-- l'écrit dans le chat. Ce message est caché quand il répond à l'addon (30 s), et l'échange
-- d'historique avec ce joueur s'arrête.
local whispered = {}
function GBW.Whispered(target) whispered[BaseName(target)] = GetTime() end
local NOT_FOUND
if type(ERR_CHAT_PLAYER_NOT_FOUND_S) == "string" then
    NOT_FOUND = "^" .. ERR_CHAT_PLAYER_NOT_FOUND_S:gsub("[%(%)%.%%%+%-%*%?%[%]%^%$]", "%%%0"):gsub("%%%%s", "(.+)") .. "$"
end
local function HideNotFound(_, _, msg, ...)
    if not NOT_FOUND or type(msg) ~= "string" or Secret(msg) then return false end
    local name = msg:match(NOT_FOUND)
    local t = name and whispered[BaseName(name)]
    if not t or GetTime() - t > 30 then return false end
    if name:find("-", 1, true) then failedFull[name] = true end
    local k = FullName(name)
    if k then away[k] = GetTime(); viewersAt = -1000 end
    if ns.H and ns.H.Unreachable then ns.H.Unreachable(BaseName(name)) end
    return true
end
if ChatFrame_AddMessageEventFilter then ChatFrame_AddMessageEventFilter("CHAT_MSG_SYSTEM", HideNotFound) end

-- une ligne d'un morceau en cours ; false quand le morceau est fini ou abandonné
local function TakeLine(s, cid, c, idx, f)
    if not idx or idx < 1 or idx > c.count or c.items[idx] then return true end
    -- (3.0) une ligne « Inconnu » (un personnage supprimé) ne fait plus jeter tout le morceau : elle
    -- sert à recoller et n'entre pas (voir ProcessWindow et WitnessWindow)
    if not tonumber(f[4]) or not GBW.TYPE_LABEL[f[6]] or f[6] == "gap" or f[7] == "" then
        rx[s][cid] = nil
        return false
    end
    c.items[idx] = f
    c.got = c.got + 1
    if c.got < c.count then return true end
    rx[s][cid] = nil
    ProcessReceived(s, c)
    return false
end

local function OnAddonMessage(prefix, text, channel, sender)
    if Secret(prefix) or Secret(text) or Secret(sender) then return end
    local key = FullName(sender)
    if key then rawSender[key] = sender end
    if prefix ~= PREFIX and prefix ~= HPREFIX then return end
    if not GuildBankWatchDB.settings.sync then return end
    local s = key
    -- Notre propre présence nous revient avec notre nom tel que le jeu le donne aux autres (voir
    -- Me) : elle seule porte le nombre tiré à notre connexion. Plus sûr que la liste de guilde
    -- quand plusieurs joueurs connectés ont notre prénom, notre rang et notre classe.
    if s and s ~= GBW.fullName and GBW.nonce and prefix == PREFIX and channel == "GUILD" and type(text) == "string"
        and text:sub(1, 3) == "P3\t" and (text:sub(-#GBW.nonce - 1) == "\t" .. GBW.nonce
            or text:find("\t" .. GBW.nonce .. "\t", 1, true)) then        -- (2.18.0 : un champ après la marque)
        -- (seulement si cet expéditeur porte notre prénom et, dans la liste de guilde, notre rang :
        -- un membre au même prénom qui renverrait notre présence ne prend pas notre place ; tant
        -- que la liste n'est pas lue, le nom attend que ReadRoster tranche)
        local short = UnitName("player")
        local base = FullName(short)
        if short and (s == base or s:sub(1, #short + 1) == short .. " ") then
            local r = RankNow(s)                     -- (lit la liste de guilde si elle ne l'est pas encore)
            local _, _, mine = GetGuildInfo("player")
            -- (et notre classe, quand la liste de guilde la donne)
            local guild = GBW:GetGuild()
            local m = guild and guild.members and guild.members[s]
            local cls
            if UnitClass then _, cls = UnitClass("player") end
            if m and m.c and cls and m.c ~= cls then
                r = false
            end
            if r ~= nil and type(mine) == "number" then
                if r == mine then
                    GBW.fullName = s
                    GuildBankWatchDB.fullNames[MeKey()] = s
                end
            else
                GBW.echoName = s
            end
        end
    end
    if not s or s == Me() then return end
    -- il est là : s'il est officier, ce qui attendait un officier peut partir
    if not heard[s] or GetTime() - heard[s] >= HEARD_FOR then viewersAt = -1000 end
    heard[s] = GetTime()
    StartSender()
    -- un officier qu'on entend : il reçoit nos choix (seulement chez qui voit l'addon)
    GBW.ShareVerdicts(s)
    if GBW.ShareDraws then GBW.ShareDraws(s) end       -- et nos tirages de la loterie (Lottery.lua)
    local guild = GBW:GetGuild()
    local fresh = guild and not GBW.HasAddon(guild, s)
    if prefix == HPREFIX then
        if channel == "GUILD" then SeenWithAddon(s) end
        if ns.H and Viewer() then ns.H.OnMessage(text, channel, s) end     -- un membre ne reçoit aucun historique
        return
    end
    if channel ~= "GUILD" and channel ~= "WHISPER" then return end
    local f = Split(text or "", "\t")
    if f[1] == "P3" or f[1] == "H3" or f[1] == "T3" then SeenWithAddon(s) end
    if f[1] == "P3" or f[1] == "T3" then
        if f[1] == "P3" and guild then
            local v = f[5]
            guild.vers[s] = (v and v:match("^%d+%.%d+%.%d+$")) and v or "old"
            -- une version plus récente que la nôtre, crue seulement d'un rang qui a accès à l'addon ; son
            -- rang encore inconnu (la liste de guilde pas encore lue, un nouveau venu) : mise de côté pour
            -- cette session et relue à la lecture de la liste de guilde (GBW.NoteVersions)
            if CanSee(s) then GBW.NoteVersion(guild.vers[s])
            elseif channel == "GUILD" and rosterRank[s] == nil then GBW.unranked[s] = guild.vers[s] end
            -- nos tirages de la loterie (Lottery.lua), une fois sa version connue ; f[6] est la marque
            -- de sa connexion : à une nouvelle, ce qu'on lui a envoyé avant a pu se perdre
            if GBW.ShareDraws then GBW.ShareDraws(s, (channel == "GUILD") and f[6] or nil) end
            -- ses recettes, s'il en a changé depuis ce que nous avons (RecipeShare.lua)
            if GBW.HeardRecipes then GBW.HeardRecipes(s, f[7], channel, f[6]) end
            -- (2.19.0) les niveaux de ses métiers
            if GBW.HeardLevels then GBW.HeardLevels(s, f[8], channel) end
        end
        if channel == "GUILD" then
            TakeTrust(s, f, f[1] == "P3")
            if fresh and f[1] == "P3" then GreetFresh() end
        end
        return
    end
    -- (3.4.0) les bandeaux du jackpot, envoyés à toute la guilde : chez chacun, membres compris (Banner.lua)
    if f[1] == "B3" then
        if channel == "GUILD" and GBW.TakeBanner then GBW.TakeBanner(s, f) end
        return
    end
    -- les choix des officiers, en privé seulement
    if f[1] == "V3" then
        if channel == "WHISPER" and f[2] then GBW.TakeVerdicts(s, f[2]) end
        return
    end
    -- les recettes, en privé seulement (RecipeShare.lua) : leur demande va aussi à un membre
    if f[1] == "R3" or f[1] == "Q3" or f[1] == "M3" then
        if GBW.TakeRecipeMsg then GBW.TakeRecipeMsg(s, f, channel) end
        return
    end
    -- les tirages de la loterie, en privé seulement (Lottery.lua)
    if f[1] == "D3" then
        if channel == "WHISPER" and f[2] and GBW.TakeDraws then GBW.TakeDraws(s, f[2]) end
        return
    end
    -- les lectures des autres : seulement chez qui voit l'addon (un membre ne reçoit rien)
    if not Viewer() then return end
    -- le nom de l'expéditeur vient du serveur : un témoin ne peut pas se faire passer pour un officier
    local trusted = IsTrusted(s)
    -- (3.0) un trou possible qu'un officier vient de signaler
    if f[1] == "G3" then
        if trusted and #f >= 4 then GBW.TakeGap(s, f) end
        return
    end
    if f[1] == "H3" and #f >= 6 then
        local count, tab = tonumber(f[6]), tonumber(f[4])
        if not count or count < 1 or count > (trusted and 200 or 60) then return end
        if f[3] ~= "money" and (f[3] ~= "item" or not tab) then return end
        rx[s] = rx[s] or {}
        local open = 0
        for cid, c in pairs(rx[s]) do
            if GetTime() - c.at > 1800 then rx[s][cid] = nil else open = open + 1 end
        end
        if not trusted and open >= 4 then return end    -- un témoin n'inonde pas la guilde
        rx[s][f[2]] = { kind = f[3], tab = tab, label = f[5], count = count, items = {}, got = 0, at = GetTime(),
            trusted = trusted }
    elseif f[1] == "I3" and #f >= 13 then
        local c = rx[s] and rx[s][f[2]]
        if c then TakeLine(s, f[2], c, tonumber(f[3]), f) end
    elseif f[1] == "J3" and #f >= 4 then
        -- plusieurs lignes : "t~o~type~qui~objet~quantité~onglet1~onglet2~montant", séparées par ^
        local c, idx = rx[s] and rx[s][f[2]], tonumber(f[3])
        if not c or not idx then return end
        for line in (f[4] .. "^"):gmatch("([^%^]*)%^") do
            local p = Split(line, "~")
            if #p ~= 9 then rx[s][f[2]] = nil; return end
            local item = { "I3", f[2], tostring(idx), p[1], p[2], p[3], p[4], p[5], "", p[6], p[7], p[8], p[9] }
            if not TakeLine(s, f[2], c, idx, item) then return end
            idx = idx + 1
        end
    end
end

-- ---------------------------------------------------------------------------
-- Alertes
-- ---------------------------------------------------------------------------
function GBW:CheckAlert(e)
    if e.type ~= "withdraw" or GetServerTime() - (e.t or 0) > FRESH_ALERT then return end
    local s = GuildBankWatchDB.settings
    local msg
    if e.kind == "money" then
        if s.alertGold > 0 and (e.amount or 0) >= s.alertGold * 10000 then
            local amount = (ns.W and ns.W.Money) and ns.W.Money(e.amount) or GetCoinTextureString(e.amount)
            msg = ns.Tf("|cffff6666Gros retrait|r %s a retiré %s", GBW.WhoLabel(GBW.Short(GBW.Key(e.who))), amount)
        end
    elseif e.kind == "item" then
        if s.alertItemCount > 0 and (e.n or 0) >= s.alertItemCount then
            msg = ns.Tf("|cffff6666Gros retrait|r %s a retiré %s x%s", GBW.WhoLabel(GBW.Short(GBW.Key(e.who))),
                e.link or e.name or "?", GBW.Num(e.n or 0))
        end
    end
    if not msg or not Viewer() then return end       -- (un membre n'est prévenu de rien)
    local now = GetTime()
    if now > alertReset then alertBudget, alertReset = 5, now + 60 end
    if alertBudget <= 0 then return end
    alertBudget = alertBudget - 1
    Print(msg)
end

-- ---------------------------------------------------------------------------
-- Ouverture / fermeture de la banque
-- ---------------------------------------------------------------------------
local function OnBankOpened()
    local wasOpen = bankOpen
    bankOpen = true
    GBW.bankSince = GetServerTime()          -- (l'heure où la banque a été ouverte)
    -- une lecture à distance en cours laisse la place à la vraie ; ce qu'elle a trouvé ne s'annonce pas
    for i = #scanQueue, 1, -1 do scanQueue[i] = nil end
    -- (3.0) partie banque fermée : away (StrayBlocks)
    if scanPending then GBW.Stray(GBW.strays.pending or GetTime(), QUERY_TIMEOUT, scanPending == "money", nil, not wasOpen) end   -- (sa réponse peut encore venir)
    scanPending, scanToken, remote.asking = nil, nil, false
    visitAdded = 0
    if ticker then ticker:Cancel() end
    ticker = C_Timer.NewTicker(RESCAN_EVERY, function()
        if bankOpen then GBW:QueryAll() end
    end)
    C_Timer.After(0.5, function() if bankOpen then GBW:QueryAll() end end)
    if ns.L and ns.L.Bank then ns.L.Bank(true) end
end

local function OnBankClosed()
    if not bankOpen then return end
    bankOpen = false
    if ns.L and ns.L.Bank then ns.L.Bank(false) end       -- (le jackpot se met en pause)
    if ticker then ticker:Cancel(); ticker = nil end
    for i = #scanQueue, 1, -1 do scanQueue[i] = nil end
    if scanPending then GBW.Stray(GBW.strays.pending or GetTime(), QUERY_TIMEOUT, scanPending == "money") end   -- (sa réponse peut encore venir)
    scanPending, scanToken = nil, nil
    if visitAdded > 0 and Viewer() then
        Print(ns.Tf(ns.W.One(visitAdded) and "%s nouvelle ligne archivée. Tape |cffffff00/gbw|r pour les voir."
            or "%s nouvelles lignes archivées. Tape |cffffff00/gbw|r pour les voir.", GBW.Num(visitAdded)))
        if ns.A and ns.A.NotifyRisks then ns.A.NotifyRisks() end
    end
    visitAdded = 0
end
GBW.IsBankOpen = function() return bankOpen end
-- le journal de l'or redemandé tout de suite (le jackpot, Lottery.lua)
GBW.QueryMoneySoon = function(delay) QuerySoon("money", delay) end

local function IsGuildBanker(arg)
    return Enum and Enum.PlayerInteractionType and arg == Enum.PlayerInteractionType.GuildBanker
end

GBW:SetScript("OnEvent", function(self, event, ...)
    if event == "ADDON_LOADED" then
        if ... == ADDON then
            InitDB()
            -- le thème gardé dans la sauvegarde (Settings.lua), avant que la fenêtre se construise ; une
            -- erreur des Réglages n'empêche jamais la suite (la guilde, la synchro)
            if ns.Set then
                local ok, err = pcall(ns.Set.Load)
                if not ok then local handler = geterrorhandler and geterrorhandler(); if handler then handler(err) end end
            end
            -- la guilde de ce personnage est relue tout de suite, pendant l'écran de chargement
            local db = GuildBankWatchDB
            local key = db.charGuild and db.charGuild[Me()]
            local g = key and db.guilds[key]
            if g and not g.E then
                g.tabNames = g.tabNames or {}
                UnpackGuild(g)
                GBW.dataVersion = GBW.dataVersion + 1
            end
            if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
                C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
                C_ChatInfo.RegisterAddonMessagePrefix(HPREFIX)
            end
            StartSender()
        end
    elseif event == "PLAYER_LOGIN" then
        -- (3.5.0, l'alerte galeux : ce qui précède la connexion n'est pas en direct) l'heure de la connexion, gardée
        -- après un /reload (revenu moins de 2 minutes après la déconnexion)
        do
            local db, now = GuildBankWatchDB, GetServerTime()
            local l = db and db.login
            if type(l) == "table" and l.who == MeKey() and l.at and l.out and now - l.out < 120 then GBW.loginAt = l.at
            else GBW.loginAt = now end
        end
        -- (2.18.1) le gestionnaire d'erreurs du jeu suivi dès la connexion (UI.Watch), pas seulement
        -- une fois la fenêtre ouverte
        if ns.UI and ns.UI.Watch then pcall(ns.UI.Watch) end
        -- (l'identifiant du personnage peut manquer au chargement de l'addon : le nom gardé sous lui
        -- est relu ici)
        if not GBW.fullName and GuildBankWatchDB and GuildBankWatchDB.fullNames then
            GBW.fullName = GuildBankWatchDB.fullNames[MeKey()]
        end
        if C_GuildInfo and C_GuildInfo.GuildRoster then C_GuildInfo.GuildRoster() end
        if ns.H then ns.H.OnLogin() end
        -- la fenêtre qui revient après un rechargement demandé dans les Réglages
        if ns.Set then
            local ok, err = pcall(ns.Set.Login)
            if not ok then local handler = geterrorhandler and geterrorhandler(); if handler then handler(err) end end
        end
        StartPresence()
        C_Timer.After(45, function()
            RemoteScan()
            C_Timer.NewTicker(30, RemoteScan)
        end)
    elseif event == "PLAYER_LOGOUT" then
        -- (3.5.0, ce personnage seulement : un autre du compte qui se connecte ensuite a sa propre heure)
        if GuildBankWatchDB and GBW.loginAt then GuildBankWatchDB.login = { who = MeKey(), at = GBW.loginAt, out = GetServerTime() } end
        -- un historique reçu à moitié : le tour en cours s'arrête et range ce qu'il a apporté, avant
        -- la sauvegarde (History.lua, H.OnLogout ; sans faire échouer le reste si quelque chose casse)
        if ns.H and ns.H.OnLogout then pcall(ns.H.OnLogout) end
        -- l'historique part dans la sauvegarde en lignes compactes
        local db = GuildBankWatchDB
        db.charGuild = db.charGuild or {}
        db.charGuild[Me()] = GuildKey()
        -- ce personnage voit-il l'addon (rang de confiance) : le lanceur ne montre son onglet Thème qu'à
        -- ceux qui le voient ; rien n'est noté tant que le jeu n'a pas donné notre rang
        local rank = MyRank()
        if rank ~= nil then
            db.viewers = db.viewers or {}
            db.viewers[Me()] = rank <= GuildTrust(GBW:GetGuild())
        end
        -- (ce que la sauvegarde gardait sous notre prénom seul, avant la 2.5.2)
        local base = FullName(UnitName("player"))
        if base and base ~= Me() then
            db.charGuild[base] = nil
            if db.viewers then db.viewers[base] = nil end
        end
        for _, g in pairs(db.guilds) do pcall(PackGuild, g) end
    elseif event == "GUILD_ROSTER_UPDATE" then
        if GetTime() - rosterBuiltAt > ROSTER_EVERY then ReadRoster() end
    elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW" then
        if IsGuildBanker(...) then OnBankOpened() end
    elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" then
        if IsGuildBanker(...) then OnBankClosed() end
    elseif event == "GUILDBANKFRAME_OPENED" then
        if not bankOpen then OnBankOpened() end
    elseif event == "GUILDBANKFRAME_CLOSED" then
        OnBankClosed()
    elseif event == "GUILDBANKLOG_UPDATE" then
        OnLogUpdate()
    elseif event == "GUILDBANKBAGSLOTS_CHANGED" then
        if GetCurrentGuildBankTab then QuerySoon(GetCurrentGuildBankTab()) end
    elseif event == "GUILDBANK_UPDATE_MONEY" then
        NoteBankGold(true)
        QuerySoon("money")
    elseif event == "CHAT_MSG_ADDON" then
        OnAddonMessage(...)
    elseif event == "GET_ITEM_INFO_RECEIVED" then
        if ns.A and ns.A.ItemLoaded then ns.A.ItemLoaded(...) end
    end
end)

GBW:RegisterEvent("ADDON_LOADED")
for _, ev in ipairs({ "PLAYER_LOGIN", "PLAYER_LOGOUT", "GUILD_ROSTER_UPDATE", "CHAT_MSG_ADDON",
    "PLAYER_INTERACTION_MANAGER_FRAME_SHOW", "PLAYER_INTERACTION_MANAGER_FRAME_HIDE",
    "GUILDBANKFRAME_OPENED", "GUILDBANKFRAME_CLOSED", "GUILDBANKLOG_UPDATE", "GET_ITEM_INFO_RECEIVED",
    "GUILDBANKBAGSLOTS_CHANGED", "GUILDBANK_UPDATE_MONEY" }) do
    pcall(GBW.RegisterEvent, GBW, ev)   -- certains événements n'existent pas sur tous les clients
end

-- ---------------------------------------------------------------------------
-- Commandes
-- ---------------------------------------------------------------------------
SLASH_GUILDBANKWATCH1 = "/gbw"
SLASH_GUILDBANKWATCH2 = "/gbwatch"
local function Command(msg)
    msg = (msg or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local cmd, rest = msg:match("^(%S*)%s*(.-)$")
    cmd = (cmd or ""):lower()
    local s = GuildBankWatchDB.settings
    -- (chaque réponse dans la langue choisie ; les mots des commandes en français ou en anglais)
    local Tr, Tf, Num = ns.Tr, ns.Tf, GBW.Num
    -- un nombre tapé, groupé à la française ou à l'anglaise (« 1 000 », « 1,000 ») ou non
    local function Read(text)
        local n
        text = text:gsub("\194\160", " ")
        repeat text, n = text:gsub("(%d)[ ,](%d%d%d)", "%1%2") until n == 0
        return tonumber(text)
    end

    if cmd == "" or cmd == "show" then
        ns.UI:Toggle()
    elseif cmd == "who" or cmd == "joueur" then
        ns.UI:Show()
        ns.UI:Find(rest)
    elseif cmd == "stats" or cmd == "membres" or cmd == "members" then
        ns.UI:Show()
        ns.UI:Open("members")
    elseif cmd == "scan" then
        if bankOpen then GBW:QueryAll(); Print(Tr("Lecture lancée.")) else Print(Tr("Ouvre la banque de guilde d'abord.")) end
    elseif cmd == "alert" then
        local g = Read(rest)
        if g then s.alertGold = g; Print(Tf("Alerte sur les retraits d'or d'au moins %s po (0 = désactivée).", Num(g)))
        else Print(Tr("Exemple : /gbw alert 500")) end
    elseif cmd == "alertitems" then
        local n = Read(rest)
        if n then s.alertItemCount = n; Print(Tf("Alerte sur les retraits d'au moins %s objets d'un coup (0 = désactivée).", Num(n)))
        else Print(Tr("Exemple : /gbw alertitems 100")) end
    elseif cmd == "trust" then
        local guild = GBW:GetGuild()
        local r = tonumber(rest)
        if not guild then
            Print(Tr("Tu n'es pas dans une guilde."))
        elseif r and r == math.floor(r) and r >= 0 and r <= MAX_RANK then
            local now = GetServerTime()
            if CanSetTrust(Me()) then
                GBW.SetGuildTrust(r)
                Print(Tf("Rangs de confiance pour toute la guilde : 0 à %s (0 = le chef, 1 = le rang juste en dessous...). Eux seuls voient l'addon, et ce qu'ils ont lu et liront compte comme vérifié. Chaque joueur qui a l'addon le prend, une fois pour toutes.", r))
                local mine = MyRank()
                if mine and mine > r then Print(Tr("Ton rang n'en fait plus partie : l'addon ne te montre plus rien. Un rang de confiance peut le changer.")) end
                if not s.sync then Print(Tr("Le partage est coupé : il partira quand tu taperas /gbw sync on.")) end
            else
                guild.trustLocal = { r = r, t = now }
                Print(Tf("Rangs de confiance sur ton PC seulement : 0 à %s. Pour toute la guilde, c'est le chef ou un rang de confiance (0 à %s) qui le règle.", r, GuildTrust(guild)))
            end
            GBW:InfoChanged()
        else
            Print(Tf("%s À changer dans les Réglages, Accès à l'addon, ou par /gbw trust 2.", TrustText(guild)))
        end
    elseif cmd == "sync" then
        local was = s.sync
        if rest == "off" then s.sync = false elseif rest == "on" then s.sync = true end
        if s.sync and not was then SayPresent() end   -- (2.14.0 : un réglage fait partage coupé part tout de suite)
        Print(Tr(s.sync and "Partage avec la guilde : activé (/gbw sync on ou off)"
            or "Partage avec la guilde : coupé (/gbw sync on ou off)"))
    elseif cmd == "bandeau" or cmd == "banner" then
        if rest == "off" then s.banner = false elseif rest == "on" then s.banner = true end
        if ns.Banner and ns.Banner.Setting then ns.Banner.Setting() end      -- (ce qui attend ou se montre s'arrête)
        Print(Tr(s.banner ~= false and "Bandeaux du jackpot à l'écran : oui (/gbw bandeau on ou off)"
            or "Bandeaux du jackpot à l'écran : non (/gbw bandeau on ou off)"))
    elseif cmd == "son" or cmd == "sound" then
        if rest == "off" then s.bannerSound = false elseif rest == "on" then s.bannerSound = true end
        Print(Tr(s.bannerSound ~= false and "Son des bandeaux du jackpot : oui (/gbw son on ou off)"
            or "Son des bandeaux du jackpot : non (/gbw son on ou off)"))
    elseif cmd == "notify" then
        if rest == "off" then s.notify = false elseif rest == "on" then s.notify = true end
        Print(Tr(s.notify and "Prévenir des galeux : oui (/gbw notify on ou off)"
            or "Prévenir des galeux : non (/gbw notify on ou off)"))
    elseif cmd == "discord" then
        if rest == "off" then s.discord = false elseif rest == "on" then s.discord = true end
        Print(Tr(s.discord and "File pour Discord : activée" or "File pour Discord : désactivée"))
    elseif cmd == "status" then
        local guild, key = GBW:GetGuild()
        if key then
            Print(Tf("Version %s. Guilde : %s. Lignes archivées : %s. Messages de synchro en attente : %s.",
                GBW.VERSION, key, Num(GBW:Count(guild)), Num(Pending())))
        else
            Print(Tf("Version %s. Guilde : aucune. Lignes archivées : %s. Messages de synchro en attente : %s.",
                GBW.VERSION, Num(GBW:Count(guild)), Num(Pending())))
        end
        Print(Tf(s.sync and "Synchro activée. Alerte or : %s po." or "Synchro désactivée. Alerte or : %s po.", Num(s.alertGold)))
        Print(TrustText(guild))
        if ns.H then Print(Tf("Historique : %s.", ns.H.Status())) end
        -- (RemoteStatus garde ses mots français : la phrase entière est la clé)
        local remoteNow = GBW.RemoteStatus()
        Print(Tr((remoteNow == "marche" and "Lecture loin de la banque : marche.")
            or (remoteNow == "pas encore essayée" and "Lecture loin de la banque : pas encore essayée.")
            or "Lecture loin de la banque : pas de réponse du serveur."))
        if guild then
            local unsure, wrong, set = 0, 0, 0
            local NU, U = guild.neutralU or {}, guild.E.u
            for i, v in ipairs(guild.E.v) do
                if v == 1 then unsure = unsure + 1
                elseif v == -1 then if NU[U[i]] then set = set + 1 else wrong = wrong + 1 end end
            end
            Print(Tf("Lignes de témoins non vérifiées : %s. Lignes démenties : %s. Lignes en double retirées : %s.",
                Num(unsure), Num(wrong), Num(guild.dedup or 0)))
            -- (3.5.0) les lignes impossibles écartées (GBW.Neutralize)
            if set > 0 then Print(Tf("Lignes impossibles écartées : %s.", Num(set))) end
            -- qui a quelle version, parmi ceux entendus depuis une semaine
            local now, same, older, names = GetServerTime(), 0, 0, {}
            for name, t in pairs(guild.addon) do
                local v = guild.vers[name]
                if v and now - t <= 7 * 86400 and name ~= Me() then
                    if v == (GBW.SAID or GBW.VERSION) then same = same + 1       -- (la version dite : celle des autres comme nous)
                    else
                        older = older + 1
                        -- (seulement ceux qui sont derrière nous : pas ceux déjà passés à une plus récente)
                        if CanSee(name) and (v == "old" or GBW.Newer(GBW.SAID or GBW.VERSION, v)) then names[#names + 1] = GBW.Short(name) end
                    end
                end
            end
            table.sort(names)
            while #names > 12 do names[#names] = nil end
            if #names > 0 then
                Print(Tf("Addon en %s chez %s autres joueurs, autre version chez %s. Officiers à mettre à jour : %s.",
                    GBW.VERSION, Num(same), Num(older), table.concat(names, ", ")))
            else
                Print(Tf("Addon en %s chez %s autres joueurs, autre version chez %s.", GBW.VERSION, Num(same), Num(older)))
            end
        end
    elseif cmd == "bouton" or cmd == "button" then
        local hidden = ns.MB and ns.MB.Toggle()
        if hidden == nil then Print(Tr("Pas de minicarte : pas de bouton."))
        elseif hidden then Print(Tr("Bouton de la minicarte caché. |cffffff00/gbw bouton|r le remet."))
        else Print(Tr("Bouton de la minicarte remis. Il se glisse tout autour de la carte.")) end
    elseif cmd == "save" then
        ReloadUI()
    elseif cmd == "reset" then
        s.ui = nil
        if ns.UI and ns.UI.ResetPosition then ns.UI:ResetPosition() end
        Print(Tr("Fenêtre remise au centre."))
    elseif cmd == "purge" then
        if rest == "confirm" then
            local _, key = GBW:GetGuild()
            if key then
                GuildBankWatchDB.guilds[key] = nil
                GBW.dataVersion = GBW.dataVersion + 1
                Print(Tf("Historique effacé pour %s.", key))
                if ns.UI and ns.UI.Refresh then ns.UI:Refresh() end
            end
        else
            Print(Tr("Tape |cffffff00/gbw purge confirm|r pour TOUT effacer."))
        end
    else
        Print(Tr("|cffffff00/gbw|r ouvre la fenêtre."))
        Print(Tr("|cffffff00/gbw who Pseudo|r ouvre la fiche d'un joueur."))
        Print(Tr("|cffffff00/gbw alert 500|r prévient d'un retrait d'or d'au moins 500 po (0 pour couper)."))
        Print(Tr("|cffffff00/gbw alertitems 100|r prévient d'un retrait d'au moins 100 objets d'un coup."))
        Print(Tr("|cffffff00/gbw trust 2|r donne accès à l'addon aux rangs 0 (chef de guilde) à 2, comme les Réglages, Accès à l'addon."))
        Print(Tr("|cffffff00/gbw sync on|r ou |cffffff00off|r : partager avec la guilde ce qu'on lit."))
        Print(Tr("|cffffff00/gbw notify on|r ou |cffffff00off|r : prévenir des galeux."))
        Print(Tr("|cffffff00/gbw bandeau on|r ou |cffffff00off|r : les bandeaux du jackpot à l'écran ; |cffffff00/gbw son on|r ou |cffffff00off|r : leur son."))
        Print(Tr("|cffffff00/gbw status|r état de l'addon. |cffffff00/gbw reset|r recentre la fenêtre."))
        Print(Tr("|cffffff00/gbw bouton|r cache ou remet le bouton de la minicarte."))
        Print(Tr("|cffffff00/gbw purge confirm|r efface tout l'historique de la guilde."))
    end
end

-- Un membre : l'addon ne répond à rien, sauf aux deux commandes des bandeaux du jackpot (3.4.0), qu'il voit
-- lui aussi. Ce que tape quelqu'un qui voit l'addon lui répond jusqu'au bout, même si sa commande le sort des
-- rangs de confiance (/gbw trust plus bas que son rang).
local BANNER_CMD = { bandeau = true, banner = true, son = true, sound = true }
SlashCmdList.GUILDBANKWATCH = function(msg)
    if not Viewer() and not BANNER_CMD[((msg or ""):match("^%s*(%S*)") or ""):lower()] then return end
    talking = true
    local ok, err = pcall(Command, msg)
    talking = false
    if not ok then error(err, 0) end
end

-- ---------------------------------------------------------------------------
-- L'anglais des textes de ce fichier (voir Langues, en haut)
-- ---------------------------------------------------------------------------
ns.AddEN({
    -- (3.4.0) les bandeaux du jackpot
    ["Bandeaux du jackpot à l'écran : oui (/gbw bandeau on ou off)"] = "Jackpot banners on screen: on (/gbw banner on or off)",
    ["Bandeaux du jackpot à l'écran : non (/gbw bandeau on ou off)"] = "Jackpot banners on screen: off (/gbw banner on or off)",
    ["Son des bandeaux du jackpot : oui (/gbw son on ou off)"] = "Jackpot banner sound: on (/gbw sound on or off)",
    ["Son des bandeaux du jackpot : non (/gbw son on ou off)"] = "Jackpot banner sound: off (/gbw sound on or off)",
    ["|cffffff00/gbw bandeau on|r ou |cffffff00off|r : les bandeaux du jackpot à l'écran ; |cffffff00/gbw son on|r ou |cffffff00off|r : leur son."] =
        "|cffffff00/gbw banner on|r or |cffffff00off|r: the jackpot banners on screen; |cffffff00/gbw sound on|r or |cffffff00off|r: their sound.",
    -- les actions (GBW.TYPE_LABEL), et ce que la sauvegarde garde en français (GBW.WhoLabel, GBW.TabLabel)
    ["Dépôt"] = "Deposit",
    ["Retrait"] = "Withdrawal",
    ["Déplacement"] = "Move",
    ["Réparation"] = "Repair",
    ["Achat d'onglet"] = "Tab purchase",
    ["Dépôt auto"] = "Auto deposit",
    ["Trou possible"] = "Possible gap",
    ["Inconnu"] = "Unknown",
    ["Or"] = "Gold",
    ["Onglet %d"] = "Tab %d",
    -- les alertes et la banque refermée
    ["|cffff6666Gros retrait|r %s a retiré %s"] = "|cffff6666Big withdrawal|r %s withdrew %s",
    ["|cffff6666Gros retrait|r %s a retiré %s x%s"] = "|cffff6666Big withdrawal|r %s withdrew %s x%s",
    ["%s nouvelle ligne archivée. Tape |cffffff00/gbw|r pour les voir."] =
        "%s new entry archived. Type |cffffff00/gbw|r to see it.",
    ["%s nouvelles lignes archivées. Tape |cffffff00/gbw|r pour les voir."] =
        "%s new entries archived. Type |cffffff00/gbw|r to see them.",
    -- les rangs de confiance (/gbw trust, /gbw status)
    ["Rangs de confiance : 0 à %s, sur ton PC seulement."] = "Trusted ranks: 0 to %s, on this PC only.",
    ["Rangs de confiance : 0 à %s, réglés pour la guilde par %s le %s."] =
        "Trusted ranks: 0 to %s, set for the guild by %s on %s.",
    ["Rangs de confiance : 0 à %s (sans réglage : du chef aux officiers)."] =
        "Trusted ranks: 0 to %s (default: guild master to officers).",
    ["Rangs de confiance pour toute la guilde : 0 à %s (0 = le chef, 1 = le rang juste en dessous...). Eux seuls voient l'addon, et ce qu'ils ont lu et liront compte comme vérifié. Chaque joueur qui a l'addon le prend, une fois pour toutes."] =
        "Trusted ranks for the whole guild: 0 to %s (0 = guild master, 1 = the rank just below, and so on). Only they see the addon, and everything they have read or will read counts as verified. Every player with the addon applies this, once and for all.",
    ["Ton rang n'en fait plus partie : l'addon ne te montre plus rien. Un rang de confiance peut le changer."] =
        "Your rank is no longer trusted: the addon won't show you anything now. A trusted rank can change that.",
    ["Le partage est coupé : il partira quand tu taperas /gbw sync on."] =
        "Sharing is off: this setting goes out once you type /gbw sync on.",
    ["Rangs de confiance sur ton PC seulement : 0 à %s. Pour toute la guilde, c'est le chef ou un rang de confiance (0 à %s) qui le règle."] =
        "Trusted ranks on this PC only: 0 to %s. For the whole guild, the guild master or a trusted rank (0 to %s) sets it.",
    ["%s À changer dans les Réglages, Accès à l'addon, ou par /gbw trust 2."] = "%s Change it in the settings, Addon access, or with /gbw trust 2.",
    ["Tu n'es pas dans une guilde."] = "You're not in a guild.",
    -- les commandes
    ["Lecture lancée."] = "Reading the bank logs.",
    ["Ouvre la banque de guilde d'abord."] = "Open the guild bank first.",
    ["Alerte sur les retraits d'or d'au moins %s po (0 = désactivée)."] =
        "Alert on gold withdrawals of %sg or more (0 = off).",
    ["Exemple : /gbw alert 500"] = "Example: /gbw alert 500",
    ["Alerte sur les retraits d'au moins %s objets d'un coup (0 = désactivée)."] =
        "Alert when %s or more items are withdrawn at once (0 = off).",
    ["Exemple : /gbw alertitems 100"] = "Example: /gbw alertitems 100",
    ["Partage avec la guilde : activé (/gbw sync on ou off)"] = "Sharing with the guild: on (/gbw sync on or off)",
    ["Partage avec la guilde : coupé (/gbw sync on ou off)"] = "Sharing with the guild: off (/gbw sync on or off)",
    ["Prévenir des galeux : oui (/gbw notify on ou off)"] = "Leech warnings: on (/gbw notify on or off)",
    ["Prévenir des galeux : non (/gbw notify on ou off)"] = "Leech warnings: off (/gbw notify on or off)",
    ["File pour Discord : activée"] = "Discord queue: on",
    ["File pour Discord : désactivée"] = "Discord queue: off",
    ["Pas de minicarte : pas de bouton."] = "No minimap, so no button.",
    ["Bouton de la minicarte caché. |cffffff00/gbw bouton|r le remet."] =
        "Minimap button hidden. |cffffff00/gbw button|r brings it back.",
    ["Bouton de la minicarte remis. Il se glisse tout autour de la carte."] =
        "Minimap button is back. Drag it anywhere around the minimap.",
    ["Fenêtre remise au centre."] = "Window moved back to the center.",
    ["Historique effacé pour %s."] = "History erased for %s.",
    ["Tape |cffffff00/gbw purge confirm|r pour TOUT effacer."] = "Type |cffffff00/gbw purge confirm|r to erase EVERYTHING.",
    -- /gbw status
    ["Version %s. Guilde : %s. Lignes archivées : %s. Messages de synchro en attente : %s."] =
        "Version %s. Guild: %s. Archived entries: %s. Sync messages waiting: %s.",
    ["Version %s. Guilde : aucune. Lignes archivées : %s. Messages de synchro en attente : %s."] =
        "Version %s. Guild: none. Archived entries: %s. Sync messages waiting: %s.",
    ["Synchro activée. Alerte or : %s po."] = "Sync on. Gold alert: %sg.",
    ["Synchro désactivée. Alerte or : %s po."] = "Sync off. Gold alert: %sg.",
    ["Historique : %s."] = "History: %s.",
    ["Lecture loin de la banque : marche."] = "Remote bank reading: works.",
    ["Lecture loin de la banque : pas encore essayée."] = "Remote bank reading: not tried yet.",
    ["Lecture loin de la banque : pas de réponse du serveur."] = "Remote bank reading: no answer from the server.",
    ["Lignes impossibles écartées : %s."] = "Impossible lines set aside: %s.",
    ["Lignes de témoins non vérifiées : %s. Lignes démenties : %s. Lignes en double retirées : %s."] =
        "Unverified entries from other players: %s. Disproved entries: %s. Duplicates removed: %s.",
    ["Addon en %s chez %s autres joueurs, autre version chez %s."] =
        "Other players on %s: %s. On another version: %s.",
    ["Addon en %s chez %s autres joueurs, autre version chez %s. Officiers à mettre à jour : %s."] =
        "Other players on %s: %s. On another version: %s. Officers to update: %s.",
    -- l'aide (/gbw help), avec les mots anglais des commandes
    ["|cffffff00/gbw|r ouvre la fenêtre."] = "|cffffff00/gbw|r opens the window.",
    ["|cffffff00/gbw who Pseudo|r ouvre la fiche d'un joueur."] = "|cffffff00/gbw who Name|r opens a player's profile.",
    ["|cffffff00/gbw alert 500|r prévient d'un retrait d'or d'au moins 500 po (0 pour couper)."] =
        "|cffffff00/gbw alert 500|r warns you of any gold withdrawal of 500g or more (0 to turn off).",
    ["|cffffff00/gbw alertitems 100|r prévient d'un retrait d'au moins 100 objets d'un coup."] =
        "|cffffff00/gbw alertitems 100|r warns you when 100 or more items are withdrawn at once.",
    ["|cffffff00/gbw trust 2|r donne accès à l'addon aux rangs 0 (chef de guilde) à 2, comme les Réglages, Accès à l'addon."] =
        "|cffffff00/gbw trust 2|r gives ranks 0 (Guild Master) to 2 access to the addon, like the settings, Addon access.",
    ["|cffffff00/gbw sync on|r ou |cffffff00off|r : partager avec la guilde ce qu'on lit."] =
        "|cffffff00/gbw sync on|r or |cffffff00off|r: share what you read with the guild.",
    ["|cffffff00/gbw notify on|r ou |cffffff00off|r : prévenir des galeux."] =
        "|cffffff00/gbw notify on|r or |cffffff00off|r: warn about leeches.",
    ["|cffffff00/gbw status|r état de l'addon. |cffffff00/gbw reset|r recentre la fenêtre."] =
        "|cffffff00/gbw status|r shows the addon's state. |cffffff00/gbw reset|r centers the window.",
    ["|cffffff00/gbw bouton|r cache ou remet le bouton de la minicarte."] =
        "|cffffff00/gbw button|r hides or shows the minimap button.",
    ["|cffffff00/gbw purge confirm|r efface tout l'historique de la guilde."] =
        "|cffffff00/gbw purge confirm|r erases the guild's whole history.",
})
