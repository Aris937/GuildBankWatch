-- Guild Bank Watch - Les recettes de chacun, partagées entre ceux qui ont l'addon (2.18.0)
--
-- Le jeu (WoW Forever) n'ouvre pas les recettes d'un autre membre : chaque joueur qui a l'addon lit donc
-- les siennes quand il ouvre sa propre fenêtre de métier, et les envoie, en messages d'addon privés
-- (invisibles dans la discussion), à ceux qui voient l'addon (les rangs de confiance de la guilde).
--
-- guild.recipes[clé du joueur][métier] = { at, lvl, max, v } :
--   at   l'heure du serveur où elles ont changé chez lui (pas celle de leur lecture : relues sans
--        changement, elles ne repartent pas)
--   lvl, max   son niveau dans ce métier, lu chez lui
--   v    ses recettes en texte court : des catégories séparées par ^, chacune
--        « catégorie:nom:recette,recette... », chaque recette « sort » ou « sort.objet fait », en base 36
--   o    (2.19.0) vrai : dans chaque catégorie, les recettes sont dans l'ordre de la fenêtre du jeu (du plus
--        haut niveau au plus bas) ; sans lui (lues par une 2.18), dans l'ordre de leurs numéros
-- Notre propre entrée y est aussi (la page de chacun montre la sienne, et sa date fait notre marque).
--
-- Messages (préfixe de la synchro, en privé seulement) :
--   « R3 \t métier \t at \t lvl \t max \t i \t n \t morceau \t o »  le i-ème des n morceaux d'un métier
--        (o, depuis la 2.19.0 : les recettes sont dans l'ordre du jeu ; une 2.18 ignore ce champ)
--   « Q3 \t métier.at,... \t métier,... »  la demande d'un officier, avec ce qu'il a déjà de nous (en base
--        36) : nous ne lui envoyons que les métiers qu'il n'a pas, ou pas à la même date ; (2.19.1) le troisième
--        champ nomme ceux qu'il a sans l'ordre du jeu : renvoyés s'il les a à la même date que nous et que les
--        nôtres sont dans cet ordre (une 2.19.0 ou plus ancienne ignore ce champ)
--   « M3 \t marque »  notre marque, à un officier qui vient de se connecter
-- (un champ de plus à la fin, d'une version à venir, est ignoré)
-- Notre marque (la somme des dates de nos métiers : elle change avec chacun d'eux) part avec notre présence
-- (P3, 7e champ), et en privé à chaque officier dont nous entendons une nouvelle connexion : un officier
-- dont la somme diffère, à qui il en manque un, nous les demande. Ainsi un officier absent au moment d'un
-- partage les reçoit à son retour, sans que personne ne renvoie tout à chaque connexion.
-- Ces envois passent après tout le reste de la synchro (GBW.SendLow) : jamais devant une lecture de la
-- banque.
--
-- (2.19.0) Les niveaux des métiers : la liste des métiers de la guilde les donne tous à 1 dans WoW Forever
-- (vérifié en jeu le 13/12/2026 : aucune autre valeur de sa réponse ne les cache), mais chaque joueur lit
-- les siens à tout moment, sans ouvrir de fenêtre (GetProfessions). Ceux de nos deux métiers principaux
-- partent avec notre présence (P3, 8e champ, « métier.niveau.max,... » en base 36 ; une 2.18 ignore ce
-- champ), et chaque PC qui voit l'addon les garde : guild.plv[clé du joueur] = { at, s = { [métier] =
-- { l = niveau, m = max } } } (at : l'heure du serveur où nous les avons reçus). Statistiques les montre
-- (RS.Level), et rien pour ceux qui ne les ont pas envoyés.

local ADDON, ns = ...
local GBW = ns.GBW
local RS = { queue = {}, inbox = {}, asked = {}, tries = {}, answered = {}, logins = {}, shrink = {}, sent = {}, reorder = {} }
ns.RS = RS

RS.VERSION = "2.18.0"     -- la première version qui comprend ces messages
RS.ORDER_VERSION = "2.19.0"   -- la première qui envoie ses recettes dans l'ordre du jeu (le champ « o »)
RS.MSG_MAX = 240          -- octets au plus par message (le jeu refuse au-delà de 255)
RS.PARTS = 60             -- morceaux au plus pour un métier
RS.IDS = 1500             -- recettes au plus pour un métier
RS.CATS = 120             -- catégories au plus pour un métier
RS.PROFS = 12             -- métiers gardés au plus pour un joueur
RS.WAIT = 600             -- une demande, ou une réponse, au plus toutes les 10 min pour un même joueur
RS.ASK_MAX = 3            -- demandes au plus pour un joueur dans une session, sans rien recevoir
RS.PART_AGE = 300         -- un envoi en morceaux pas fini au bout de 5 min est oublié
RS.SEND_AGE = 1800        -- un envoi pas parti au bout d'une demi-heure est abandonné
RS.LEVEL_EVERY = 1800     -- un niveau qui monte sans nouvelle recette repart au plus toutes les 30 min
RS.LVL_TOP = 1000         -- (2.19.0) le plus haut niveau de métier cru
RS.LVL_PROFS = 4          -- métiers au plus dans les niveaux d'un joueur
RS.LVL_KEEP = 3000        -- joueurs gardés au plus dans guild.plv (les plus anciens partent d'abord)
RS.LVL_AGE = 30 * 86400   -- un niveau reçu avec la présence il y a plus de 30 jours n'est plus cru (comme
                          -- « a l'addon », Core.lua)
RS.SLICE = 60             -- lectures du jeu par image (une recette apprise en coûte trois : ce qu'elle
                          -- fait se lit aussi) ; la lecture ne doit pas figer le jeu

-- ---------------------------------------------------------------------------
-- Le texte court
-- ---------------------------------------------------------------------------
local DIG = "0123456789abcdefghijklmnopqrstuvwxyz"
local function B36(n)
    if n == 0 then return "0" end
    local t = {}
    while n > 0 do
        local d = n % 36
        t[#t + 1] = DIG:sub(d + 1, d + 1)
        n = (n - d) / 36
    end
    return string.reverse(table.concat(t))
end
RS.B36 = B36

-- un nombre entier positif lu en base 36 (rien s'il n'en est pas un, ou s'il dépasse lim)
local function N36(s, lim)
    if type(s) ~= "string" or s == "" or #s > 7 or s:find("[^0-9a-z]") then return nil end
    local n = tonumber(s, 36)
    if not n or n < 1 or n > (lim or 1e9) then return nil end
    return n
end

-- un nom de catégorie : ni séparateurs, ni codes du jeu, 60 octets au plus (coupé sans casser une lettre)
local function CleanName(s)
    if type(s) ~= "string" then return "" end
    s = s:gsub("[%c|%^:,~]", ""):gsub("^%s+", ""):gsub("%s+$", "")
    if #s > 60 then
        local cut = 60
        while cut > 0 and s:byte(cut + 1) and s:byte(cut + 1) >= 128 and s:byte(cut + 1) < 192 do cut = cut - 1 end
        s = s:sub(1, cut)
    end
    return s
end
RS.CleanName = CleanName

-- cats = { { cat, name, ids = { sort, ... }, made = { [sort] = objet } } } -> texte court
function RS.Pack(cats)
    local out = {}
    for _, c in ipairs(cats) do
        local list = {}
        for _, id in ipairs(c.ids) do
            local item = c.made and c.made[id]
            list[#list + 1] = item and (B36(id) .. "." .. B36(item)) or B36(id)
        end
        out[#out + 1] = B36(c.cat) .. ":" .. CleanName(c.name) .. ":" .. table.concat(list, ",")
    end
    return table.concat(out, "^")
end

-- texte court -> cats (chaque recette une seule fois, dans la première catégorie qui la donne) ; nil
-- s'il ne tient pas (une catégorie vide est permise : un métier lu sans recette n'a aucune catégorie)
function RS.Unpack(v)
    if type(v) ~= "string" then return nil end
    local cats, seen, count = {}, {}, 0
    if v == "" then return cats end
    for part in (v .. "^"):gmatch("([^%^]*)%^") do
        local c36, name, list = part:match("^([0-9a-z]+):([^:]*):(.*)$")
        local cat = N36(c36)
        if not cat or #cats >= RS.CATS then return nil end
        local c = { cat = cat, name = name, ids = {}, made = {} }
        if list ~= "" then
            for e in (list .. ","):gmatch("([^,]*),") do
                local a, b = e:match("^([0-9a-z]+)%.([0-9a-z]+)$")
                local id = N36(a or e, 1e8)
                local item = b and N36(b, 1e8)
                if not id or (a and not item) then return nil end
                if not seen[id] then
                    seen[id] = true
                    count = count + 1
                    if count > RS.IDS then return nil end
                    c.ids[#c.ids + 1] = id
                    c.made[id] = item
                end
            end
        end
        cats[#cats + 1] = c
    end
    return cats
end

-- un métier en messages R3 (chaque morceau coupé hors d'une lettre accentuée)
function RS.Messages(skill, e)
    local head = "R3\t" .. skill .. "\t" .. e.at .. "\t" .. (e.lvl or 0) .. "\t" .. (e.max or 0) .. "\t"
    local tail = e.o and "\to" or ""
    local room = RS.MSG_MAX - #head - 8 - #tail
    local v, chunks, i = e.v or "", {}, 1
    while i <= #v do
        local j = math.min(#v, i + room - 1)
        while j < #v and j > i and v:byte(j + 1) >= 128 and v:byte(j + 1) < 192 do j = j - 1 end
        chunks[#chunks + 1] = v:sub(i, j)
        i = j + 1
    end
    if #chunks == 0 then chunks[1] = "" end
    local out = {}
    for k, ch in ipairs(chunks) do out[k] = head .. k .. "\t" .. #chunks .. "\t" .. ch .. tail end
    return out
end

-- ---------------------------------------------------------------------------
-- Qui comprend ces messages, notre marque
-- ---------------------------------------------------------------------------
local function Guild() return GBW:GetGuild() end

-- ce joueur a-t-il une version qui comprend les recettes ?
function RS.Speaks(guild, name)
    local v = guild and guild.vers and guild.vers[name]
    return type(v) == "string" and v:match("^%d+%.%d+%.%d+$") ~= nil and not GBW.Newer(RS.VERSION, v)
end

-- la marque des recettes d'un joueur : la somme des dates de ses métiers (rien si aucun n'est connu). Deux
-- marques égales : les mêmes métiers aux mêmes dates (un métier qui manque, ou plus ancien, la change)
function RS.Stamp(guild, key)
    local mine = guild and guild.recipes and guild.recipes[key]
    local sum
    for _, e in pairs(mine or {}) do
        if type(e) == "table" and type(e.at) == "number" then sum = (sum or 0) + e.at end
    end
    return sum
end
GBW.RecipeStamp = function()
    local guild = Guild()
    local s = guild and RS.Stamp(guild, GBW.Me())
    return s and string.format("%.0f", s) or ""
end

-- ---------------------------------------------------------------------------
-- La file des envois : après tout le reste de la synchro (Core.lua l'appelle quand il n'a rien d'autre)
-- ---------------------------------------------------------------------------
-- { to, msgs, mi, tries, at, skill, ver } ; un même métier encore en attente pour le même joueur est
-- remplacé ; déjà en route à la même date (ver), il finit et rien n'est ajouté
function RS.Queue(to, msgs, skill, ver)
    local q = RS.queue
    for i = #q, 1, -1 do
        local it = q[i]
        if it.to == to and it.skill == skill then
            if it.mi == 1 then table.remove(q, i)
            elseif ver and it.ver == ver then return end
        end
    end
    q[#q + 1] = { to = to, msgs = msgs, mi = 1, tries = 0, at = GetServerTime(), skill = skill, ver = ver }
    if GBW.PostWake then GBW.PostWake() end
end

GBW.LowPending = function() return RS.queue[1] ~= nil end

-- un message de la file ; vrai si quelque chose est parti ou a été essayé
GBW.SendLow = function()
    local q = RS.queue
    while q[1] do
        local it = q[1]
        -- (arrêté si longtemps par la synchro de la banque que celui qui reçoit a oublié le début : il repart
        -- du premier morceau, avec une nouvelle demi-heure)
        if it.mi > 1 and it.last and GetTime() - it.last > RS.PART_AGE - 30 then
            it.mi, it.at = 1, GetServerTime()
        end
        if (it.mi == 1 and GetServerTime() - it.at > RS.SEND_AGE) or it.mi > #it.msgs or not GuildBankWatchDB.settings.sync
            or not (GBW.Online and GBW.Online(it.to)) then
            table.remove(q, 1)
        else
            local target = GBW.WhisperTo(it.to)
            GBW.Whispered(target)
            local res = C_ChatInfo.SendAddonMessage(GBW.PREFIX, it.msgs[it.mi], "WHISPER", target)
            if GBW.SendOk(res) then
                it.mi, it.tries, it.last = it.mi + 1, 0, GetTime()
                if it.mi > #it.msgs then
                    if it.ver then RS.sent[it.to .. "\t" .. it.skill] = { at = it.ver, t = GetTime() } end
                    table.remove(q, 1)
                end
            elseif not GBW.Throttled(res) then
                it.tries = it.tries + 1
                if it.tries >= 30 then table.remove(q, 1) end
            end
            return true
        end
    end
    return false
end

-- nos recettes d'un métier (ou de tous) à un officier ; have : ce qu'il a déjà de nous ([métier] = date)
-- (2.19.1) want : les métiers qu'il a sans l'ordre du jeu ; renvoyés seulement si le nôtre l'a et qu'il a
-- la même date que le sien (sans l'ordre, ou plus ancien que le sien, il le refuserait)
local function SendTo(name, skill, have, want)
    local guild = Guild()
    local mine = guild and guild.recipes and guild.recipes[GBW.Me()]
    if not mine then return end
    local now = GetTime()
    for id, e in pairs(mine) do
        local done = RS.sent[name .. "\t" .. tostring(id)]
        if (not skill or id == skill) and type(e) == "table" and e.v and type(e.at) == "number"
            and (not (have and have[id] and have[id] >= e.at) or (want and want[id] and e.o and have and have[id] == e.at))
            and not (done and done.at == e.at and now - done.t < RS.WAIT) then
            RS.Queue(name, RS.Messages(id, e), id, e.at)
        end
    end
end

-- (2.19.0) ce joueur envoie-t-il ses recettes dans l'ordre du jeu ?
function RS.Orders(guild, name)
    local v = guild and guild.vers and guild.vers[name]
    return type(v) == "string" and v:match("^%d+%.%d+%.%d+$") ~= nil and not GBW.Newer(RS.ORDER_VERSION, v)
end

-- (2.19.0) une entrée de ce joueur gardée sans l'ordre du jeu alors qu'il l'envoie : reçue quand nous
-- étions encore en 2.18 (qui ne garde pas « o »), ou lue chez lui par une 2.18. Elle est redemandée (une
-- fois par session, Compare ; 2.19.1 : nommée dans la demande, RS.OrderText) : la marque ne change pas
-- tant qu'il n'apprend rien
function RS.Unordered(guild, key, e)
    if not RS.Orders(guild, key) then return false end
    if e then return type(e) == "table" and not e.o end
    for _, x in pairs(guild.recipes and guild.recipes[key] or {}) do
        if type(x) == "table" and not x.o then return true end
    end
    return false
end

-- ce qu'un officier a d'un joueur, pour sa demande : « métier.date,... » en base 36
function RS.HaveText(guild, key)
    local out = {}
    for id, e in pairs(guild and guild.recipes and guild.recipes[key] or {}) do
        if type(id) == "number" and type(e) == "table" and type(e.at) == "number" and #out < RS.PROFS then
            out[#out + 1] = B36(id) .. "." .. B36(e.at)
        end
    end
    table.sort(out)
    return table.concat(out, ",")
end

-- (2.19.1) les métiers de ce joueur gardés sans l'ordre du jeu alors qu'il l'envoie : « métier,... » en
-- base 36, en troisième champ de la demande (une 2.19.0 ou plus ancienne l'ignore). En 2.19.0, la demande
-- les taisait : il les renvoyait tous, même sans l'ordre, et chaque renvoi était refusé
function RS.OrderText(guild, key)
    local out = {}
    for id, e in pairs(guild and guild.recipes and guild.recipes[key] or {}) do
        if type(id) == "number" and #out < RS.PROFS and RS.Unordered(guild, key, e) then out[#out + 1] = B36(id) end
    end
    table.sort(out)
    return table.concat(out, ",")
end

-- ce troisième champ lu : [métier] = true ; rien s'il manque ou ne tient pas
function RS.Want(s)
    if type(s) ~= "string" or s == "" or #s > 200 then return nil end
    local want, n = {}, 0
    for e in (s .. ","):gmatch("([^,]*),") do
        local id = N36(e, 1e6)
        n = n + 1
        if not id or n > RS.PROFS then return nil end
        want[id] = true
    end
    return want
end

-- la demande lue : [métier] = date ; rien si elle ne tient pas (vide : il n'a rien de nous)
function RS.Have(s)
    local have, n = {}, 0
    if s == nil or s == "" then return have end
    if type(s) ~= "string" or #s > 200 then return nil end
    for e in (s .. ","):gmatch("([^,]*),") do
        local a, b = e:match("^([0-9a-z]+)%.([0-9a-z]+)$")
        local id, at = N36(a, 1e6), N36(b, 4e9)
        n = n + 1
        if not id or not at or n > RS.PROFS then return nil end
        have[id] = at
    end
    return have
end

-- un métier qui vient de changer chez nous : à chaque officier connecté qui comprend ces messages (le
-- partage coupé, la file ne les envoie pas)
local function Spread(skill)
    local guild = Guild()
    for _, name in ipairs(GBW.OnlineViewers and GBW.OnlineViewers() or {}) do
        if RS.Speaks(guild, name) then SendTo(name, skill) end
    end
end

-- ---------------------------------------------------------------------------
-- Ce qui arrive (Core.lua : la présence, et les messages R3 et Q3 en privé ; rien quand le partage est coupé)
-- ---------------------------------------------------------------------------
-- une marque lue (un nombre entier), ou rien
local function Mark(s)
    local n = tonumber(s)
    if not n or n <= 0 or n > 1e12 or n ~= math.floor(n) then return nil end
    return n
end

-- La marque d'un joueur (sa présence, ou en privé) : si elle diffère de celle de ce que nous avons, nous
-- lui demandons ce qui nous manque (au plus toutes les 10 min, et trois fois dans la session sans rien
-- recevoir ; jamais pendant que ses recettes nous arrivent déjà). (2.19.0) La même marque, mais une entrée
-- gardée sans l'ordre du jeu alors qu'il l'envoie : demandée une fois dans la session.
local function Compare(sender, stamp)
    local guild = Guild()
    if not guild then return end
    local same = RS.Stamp(guild, sender) == stamp
    if same and (RS.reorder[sender] or not RS.Unordered(guild, sender)) then RS.tries[sender] = nil; return end
    local box = RS.inbox[sender]
    if box and GetTime() - box.t <= RS.PART_AGE then return end
    local now = GetTime()
    if RS.asked[sender] and now - RS.asked[sender] < RS.WAIT then return end
    if (RS.tries[sender] or 0) >= RS.ASK_MAX then return end
    if same then RS.reorder[sender] = true end
    RS.asked[sender] = now
    RS.tries[sender] = (RS.tries[sender] or 0) + 1
    local order = RS.OrderText(guild, sender)
    RS.Queue(sender, { "Q3\t" .. RS.HaveText(guild, sender) .. (order ~= "" and ("\t" .. order) or "") }, "ask")
end

-- Un officier dont nous entendons une nouvelle connexion (login, la marque de sa connexion dans sa
-- présence) : notre marque, en privé, pour qu'il n'attende pas notre prochaine présence (un quart d'heure)
-- pour avoir nos recettes. Rien si nous n'en avons aucune.
function RS.Greet(name, login)
    if type(login) ~= "string" or login == "" or RS.logins[name] == login then return end
    local guild = Guild()
    local mark = GBW.RecipeStamp()
    if mark == "" or not RS.Speaks(guild, name) or not GBW.CanSee(name) then return end
    RS.logins[name] = login
    RS.Queue(name, { "M3\t" .. mark }, "mark")
end

-- la présence d'un joueur (Core.lua) : sa marque, et la marque de sa connexion
GBW.HeardRecipes = function(sender, mark, channel, login)
    if channel ~= "GUILD" then return end
    RS.Greet(sender, login)
    if not GBW.Viewer() then return end
    local stamp = Mark(mark)
    if stamp then Compare(sender, stamp) end
end

-- ---------------------------------------------------------------------------
-- (2.19.0) Les niveaux des métiers, avec la présence
-- ---------------------------------------------------------------------------
-- un entier dans [lo, hi], ou rien
local function Int(v, lo, hi)
    return (type(v) == "number" and v >= lo and v <= hi and v == math.floor(v)) and v or nil
end

-- nos deux métiers principaux, lus chez nous : { { skill, lvl, max } } (vide sans métier) ; rien si le jeu
-- ne donne pas cette liste (le champ ne part pas : ceux qui le reçoivent gardent ce qu'ils avaient)
function RS.MyLevels()
    if type(GetProfessions) ~= "function" or type(GetProfessionInfo) ~= "function" then return nil end
    local ok, a, b = pcall(GetProfessions)
    if not ok then return nil end
    local out = {}
    for _, idx in ipairs({ a or false, b or false }) do
        if idx then
            local got, _, _, lvl, max, _, _, skill = pcall(GetProfessionInfo, idx)
            skill, lvl = got and Int(skill, 1, 1e6), got and Int(lvl, 1, RS.LVL_TOP)
            max = got and Int(max, 1, RS.LVL_TOP)
            if skill and lvl then out[#out + 1] = { skill = skill, lvl = lvl, max = (max and max >= lvl) and max or lvl } end
        end
    end
    return out
end

function RS.PackLevels(list)
    local out = {}
    for _, x in ipairs(list) do out[#out + 1] = B36(x.skill) .. "." .. B36(x.lvl) .. "." .. B36(x.max) end
    return table.concat(out, ",")
end

-- « métier.niveau.max,... » -> { [métier] = { l, m } } ; rien s'il ne se lit pas ("" : aucun métier)
function RS.UnpackLevels(v)
    if type(v) ~= "string" or #v > 120 then return nil end
    local map, n = {}, 0
    if v == "" then return map end
    for e in (v .. ","):gmatch("([^,]*),") do
        local a, b, c = e:match("^([0-9a-z]+)%.([0-9a-z]+)%.([0-9a-z]+)$")
        local skill, lvl, max = N36(a, 1e6), N36(b, RS.LVL_TOP), N36(c, RS.LVL_TOP)
        if not (skill and lvl and max and max >= lvl) or map[skill] then return nil end
        n = n + 1
        if n > RS.LVL_PROFS then return nil end
        map[skill] = { l = lvl, m = max }
    end
    return map
end

-- les niveaux d'un joueur gardés (les plus anciens retirés au-delà de RS.LVL_KEEP joueurs) ; vrai s'ils ont
-- changé
local function KeepLevels(guild, key, map)
    guild.plv = guild.plv or {}
    local old = guild.plv[key]
    local same = type(old) == "table" and type(old.s) == "table"
    if same then
        for skill, x in pairs(map) do
            local o = old.s[skill]
            if not (type(o) == "table" and o.l == x.l and o.m == x.m) then same = false end
        end
        for skill in pairs(old.s) do if not map[skill] then same = false end end
    end
    guild.plv[key] = { at = GetServerTime(), s = map }
    if not old then
        local n, oldest, at = 0, nil, nil
        for k, e in pairs(guild.plv) do
            n = n + 1
            local t = type(e) == "table" and e.at or 0
            if k ~= key and (not at or t < at) then oldest, at = k, t end
        end
        if n > RS.LVL_KEEP and oldest then guild.plv[oldest] = nil end
    end
    return not same
end

-- le 8e champ de notre présence (Core.lua) : nos niveaux, gardés aussi pour notre propre page ; rien si le
-- jeu ne les donne pas, ou n'en donne aucun (juste après la connexion, il peut ne pas encore avoir la liste :
-- vide, elle effacerait nos niveaux chez les autres ; un métier oublié quitte de toute façon la liste de
-- guilde, et son niveau n'est plus montré)
GBW.LevelStamp = function()
    local list = RS.MyLevels()
    if not list or #list == 0 then return nil end
    local guild = Guild()
    if guild then
        local map = {}
        for _, x in ipairs(list) do map[x.skill] = { l = x.lvl, m = x.max } end
        if KeepLevels(guild, GBW.Me(), map) and ns.St then ns.St.dirty = true end
    end
    return RS.PackLevels(list)
end

-- la présence d'un joueur (Core.lua) : ses niveaux (rien d'une 2.18 : ce qu'on avait reste), gardés
-- seulement chez qui voit l'addon
GBW.HeardLevels = function(sender, field, channel)
    if channel ~= "GUILD" or field == nil or not GBW.Viewer() then return end
    local guild = Guild()
    local map = guild and RS.UnpackLevels(field)
    if not map then return end
    if KeepLevels(guild, sender, map) and ns.St then ns.St.dirty = true end
end

-- le niveau d'un joueur dans un métier, et son plus haut possible (rien s'il ne le dit pas), s'il l'a
-- partagé : sa présence (de moins de 30 jours), ou ses recettes (une 2.18 n'envoie que celles-ci, avec le
-- niveau des métiers dont il a ouvert la fenêtre) ; le plus récent des deux
-- (2.19.1) le plus récent des deux ; celui de la présence, vieux de plus de 30 jours, n'est oublié que si
-- ses recettes ne disent aucun niveau (sinon un niveau plus ancien encore aurait pris sa place)
function RS.Level(guild, key, skill)
    local e = guild and guild.plv and guild.plv[key]
    local x = type(e) == "table" and type(e.s) == "table" and type(e.at) == "number" and e.s[skill]
    local lvl, max, at
    if type(x) == "table" and Int(x.l, 1, RS.LVL_TOP) then lvl, max, at = x.l, Int(x.m, 1, RS.LVL_TOP), e.at end
    local r = guild and guild.recipes and guild.recipes[key]
    r = type(r) == "table" and r[skill]
    local rl = type(r) == "table" and Int(r.lvl, 1, RS.LVL_TOP)
    if rl and (not lvl or (type(r.at) == "number" and r.at > at)) then
        lvl, max = rl, Int(r.max, 1, RS.LVL_TOP)
    elseif lvl and not rl and GetServerTime() - at > RS.LVL_AGE then
        lvl, max = nil, nil
    end
    return lvl, (max and lvl and max >= lvl) and max or nil
end

-- un métier reçu en entier : pris s'il tient et s'il est plus récent que celui que nous avons
local function Store(sender, b, v)
    local cats = RS.Unpack(v)
    if not cats then return false end
    local guild = Guild()
    if not guild then return false end
    guild.recipes = guild.recipes or {}
    local his = guild.recipes[sender] or {}
    local old = his[b.skill]
    -- (2.19.0 : à la même date, pris seulement s'il apporte l'ordre du jeu que l'ancien n'avait pas, RS.Unordered)
    if old and type(old.at) == "number" and (old.at > b.at or (old.at == b.at and (old.o or not b.o))) then return false end
    if not old then
        local n = 0
        for _ in pairs(his) do n = n + 1 end
        if n >= RS.PROFS then return false end
    end
    his[b.skill] = { at = b.at, lvl = b.lvl, max = b.max, v = RS.Pack(cats), o = b.o or nil }
    guild.recipes[sender] = his
    RS.tries[sender] = nil
    if ns.R and ns.R.Changed then ns.R.Changed(sender) end
    return true
end

local function Num(s, lo, hi)
    local n = tonumber(s)
    if not n or n ~= math.floor(n) or n < lo or n > hi then return nil end
    return n
end

GBW.TakeRecipeMsg = function(sender, f, channel)
    if channel ~= "WHISPER" then return end
    if f[1] == "Q3" then
        -- un officier qui veut ce qui lui manque de nos recettes (au plus une fois toutes les 10 min chacun)
        if not GBW.CanSee(sender) then return end
        local have = RS.Have(f[2])
        if not have then return end
        local now = GetTime()
        if RS.answered[sender] and now - RS.answered[sender] < RS.WAIT then return end
        RS.answered[sender] = now
        SendTo(sender, nil, have, RS.Want(f[3]))
        return
    end
    if not GBW.Viewer() or not GBW.InRoster(sender) then return end      -- (un joueur de la guilde seulement)
    if f[1] == "M3" then
        local stamp = Mark(f[2])
        if stamp then Compare(sender, stamp) end
        return
    end
    if f[1] ~= "R3" then return end
    local now = GetServerTime()
    local skill, at = Num(f[2], 1, 1e6), Num(f[3], 1, now + 300)
    local lvl, max = Num(f[4], 0, 5000), Num(f[5], 0, 5000)
    local i, n = Num(f[6], 1, RS.PARTS), Num(f[7], 1, RS.PARTS)
    local chunk = f[8]
    if not (skill and at and lvl and max and i and n and i <= n and type(chunk) == "string") then return end
    -- (les envois pas finis depuis 5 min sans nouveau morceau sont oubliés, de qui qu'ils viennent)
    local t = GetTime()
    for who, box in pairs(RS.inbox) do if t - box.t > RS.PART_AGE then RS.inbox[who] = nil end end
    local b = RS.inbox[sender]
    if b and (b.skill ~= skill or b.at ~= at or b.n ~= n) then b = nil end
    if not b then
        if i ~= 1 then RS.inbox[sender] = nil; return end
        b = { skill = skill, at = at, lvl = lvl, max = max, n = n, parts = {}, got = 0, o = f[9] == "o" }
        RS.inbox[sender] = b
    end
    b.t = t
    if b.parts[i] == nil then
        b.parts[i] = chunk
        b.got = b.got + 1
    end
    if b.got < n then return end
    RS.inbox[sender] = nil
    Store(sender, b, table.concat(b.parts))
end

-- ---------------------------------------------------------------------------
-- La lecture de nos propres recettes, quand notre fenêtre de métier est ouverte
-- ---------------------------------------------------------------------------
-- (jamais celle d'un autre joueur, ni la fenêtre d'un artisan non joueur)
local function OwnWindow(api)
    if not api or not api.GetAllRecipeIDs or not api.GetRecipeInfo then return false end
    if api.IsTradeSkillReady and not api.IsTradeSkillReady() then return false end
    if api.IsTradeSkillLinked and api.IsTradeSkillLinked() then return false end
    if api.IsTradeSkillGuild and api.IsTradeSkillGuild() then return false end
    if api.IsNPCCrafting and api.IsNPCCrafting() then return false end
    return true
end

-- le métier ouvert : son numéro (celui que la liste de guilde donne), son niveau
local function OpenProfession(api)
    local info = api.GetBaseProfessionInfo and api.GetBaseProfessionInfo()
    local id, lvl, max, name
    if type(info) == "table" then
        id = (type(info.parentProfessionID) == "number" and info.parentProfessionID > 0) and info.parentProfessionID
            or info.professionID
        lvl, max, name = info.skillLevel, info.maxSkillLevel, info.professionName
    end
    -- (le niveau, et le numéro s'il manque, par la liste de nos métiers)
    if GetProfessions and GetProfessionInfo then
        local list = { GetProfessions() }
        for k = 1, 6 do
            local idx = list[k]
            if idx then
                local pname, _, plvl, pmax, _, _, line = GetProfessionInfo(idx)
                if (id and line == id) or (not id and name and pname == name) then
                    id = id or line
                    if type(lvl) ~= "number" or lvl <= 0 then lvl, max = plvl, pmax end
                end
            end
        end
    end
    if type(id) ~= "number" or id < 1 or id > 1e6 or id ~= math.floor(id) then return nil end
    lvl = (type(lvl) == "number" and lvl >= 0) and math.floor(lvl) or 0
    max = (type(max) == "number" and max >= 0) and math.floor(max) or 0
    return id, lvl, max
end

-- l'ordre des catégories, celui de la fenêtre du jeu (chacune vue une seule fois)
local function CategoryOrder(api)
    local order, n = {}, 0
    local function walk(list, depth)
        if depth > 8 then return end
        for _, c in ipairs(list or {}) do
            if order[c] == nil then
                n = n + 1; order[c] = n
                if api.GetSubCategories then walk({ api.GetSubCategories(c) }, depth + 1) end
            end
        end
    end
    if api.GetCategories then walk({ api.GetCategories() }, 1) end
    return order
end

-- reading : la lecture en cours ; open : notre fenêtre est ouverte ; gen change à chaque ouverture,
-- changement de métier et fermeture (une lecture commencée avant s'arrête) ; shows compte les ouvertures
local reading, pending, readTry, open, gen, shows = nil, false, 0, false, 0, 0

local function Count(cats)
    local n = 0
    for _, c in ipairs(cats or {}) do n = n + #c.ids end
    return n
end

-- une erreur gardée pour les logs (jamais dans la discussion)
local function Quiet(key, err)
    if ns.UI and ns.UI.Try then ns.UI.Try(key, function() error(err, 0) end, true) end
end

-- nos recettes en texte court, dans les limites de ceux qui les reçoivent (60 morceaux, 1500 recettes,
-- 120 catégories) ; trop long, sans les noms des catégories (chacun les lit aussi dans son jeu) ; rien si
-- elles ne tiennent toujours pas
function RS.Fit(skill, cats)
    if #cats > RS.CATS or Count(cats) > RS.IDS then return nil end
    local probe = { at = 9999999999, lvl = 5000, max = 5000, o = true }
    probe.v = RS.Pack(cats)
    if #RS.Messages(skill, probe) <= RS.PARTS then return probe.v end
    local bare = {}
    for i, c in ipairs(cats) do bare[i] = { cat = c.cat, name = "", ids = c.ids, made = c.made } end
    probe.v = RS.Pack(bare)
    if #RS.Messages(skill, probe) <= RS.PARTS then return probe.v end
    return nil
end

-- (2.19.1) une liste de recettes sans son ordre : ses catégories et, dans chacune, ses recettes triées
function RS.SetOf(v)
    local out = {}
    for _, c in ipairs(RS.Unpack(v) or {}) do
        local ids = {}
        for _, id in ipairs(c.ids or {}) do ids[#ids + 1] = tostring(id) .. "=" .. tostring(c.made and c.made[id] or "") end
        table.sort(ids)
        out[#out + 1] = tostring(c.cat) .. ":" .. tostring(c.name) .. ":" .. table.concat(ids, ",")
    end
    table.sort(out)
    return table.concat(out, "^")
end

-- La lecture finie : nos recettes gardées ; changées, elles partent aux officiers connectés. Une lecture
-- sans aucune recette n'est pas crue (un métier appris en a toujours), ni une qui en a moins que ce que
-- nous avions, tant qu'une lecture d'une autre ouverture de la fenêtre ne dit pas la même chose.
local function Done(skill, lvl, max, cats, show)
    local guild = Guild()
    if not guild then return end
    local n = Count(cats)
    if n == 0 then return end
    local v = RS.Fit(skill, cats)
    if not v then Quiet("recipes:size", "recipes too long to share: " .. skill .. ", " .. n .. " recipes"); return end
    if not RS.Unpack(v) then Quiet("recipes:bad", "recipes others could not read: " .. skill); return end
    guild.recipes = guild.recipes or {}
    local me = GBW.Me()
    local mine = guild.recipes[me] or {}
    local old = mine[skill]
    local now = GetServerTime()
    -- (une entrée d'une 2.18, dans l'ordre des numéros, est refaite dans l'ordre du jeu ; 2.19.1 : la même
    -- liste dans un autre ordre ne change rien, l'ordre gardé reste, rien ne repart)
    local listChanged = not old or not old.o or (old.v ~= v and RS.SetOf(old.v) ~= RS.SetOf(v))
    local levelChanged = old and (old.lvl ~= lvl or old.max ~= max)
    if not listChanged and not levelChanged then RS.shrink[skill] = nil; return end
    if listChanged and old and n < Count(RS.Unpack(old.v)) then
        local s = RS.shrink[skill]
        if not (s and s.v == v and s.show ~= show) then RS.shrink[skill] = { v = v, show = show }; return end
    end
    RS.shrink[skill] = nil
    -- (un niveau qui monte seul ne repart qu'au plus toutes les 30 min : à chaque objet fait, il monte)
    if not listChanged and old.at and now - old.at < RS.LEVEL_EVERY then return end
    mine[skill] = { at = math.max(now, (old and old.at or 0) + 1), lvl = lvl, max = max, v = v, o = true }
    guild.recipes[me] = mine
    if ns.R and ns.R.Changed then ns.R.Changed(me) end
    Spread(skill)
end

-- Lire toutes les recettes apprises du métier ouvert, quelques-unes par image (et ce que chacune fait).
-- Une recette à plusieurs rangs ne compte que son plus haut rang appris ; sa catégorie est la sienne (la
-- plus fine). La fenêtre fermée, ou passée à un autre métier, la lecture s'arrête et rien n'est gardé.
local function Start()
    local api = C_TradeSkillUI
    if reading or not OwnWindow(api) then return false end
    local skill, lvl, max = OpenProfession(api)
    if not skill then return false end
    local ids = api.GetAllRecipeIDs() or {}
    local order = CategoryOrder(api)
    local job = { skill = skill, i = 1, learned = {}, info = {}, gen = gen, show = shows }
    reading = job
    local function step()
        if reading ~= job then return end
        if not open or job.gen ~= gen then reading = nil; return end
        local ok, err = pcall(function()
            local k, spent = job.i, 0
            while k <= #ids and spent < RS.SLICE do
                local id = ids[k]
                local r = type(id) == "number" and id >= 1 and id <= 1e8 and id == math.floor(id) and api.GetRecipeInfo(id)
                spent = spent + 1
                if type(r) == "table" and r.learned then
                    local sch = api.GetRecipeSchematic and api.GetRecipeSchematic(id, false)
                    local item = type(sch) == "table" and sch.outputItemID
                    spent = spent + 2
                    job.learned[id] = true
                    job.info[#job.info + 1] = { id = id, cat = r.categoryID, nxt = r.nextRecipeID,
                        item = (type(item) == "number" and item >= 1 and item <= 1e8 and item == math.floor(item)) and item or nil }
                end
                k = k + 1
            end
            job.i = k
        end)
        if not ok then reading = nil; Quiet("recipes:read", err); return end
        if job.i <= #ids then C_Timer.After(0, step); return end
        reading = nil
        -- les catégories, dans l'ordre du jeu ; dans chacune les recettes aussi (2.19.0), celui de sa
        -- fenêtre, que GetAllRecipeIDs donne : du plus haut niveau au plus bas (vérifié en jeu le 13/12/2026,
        -- le même que GetFilteredRecipeIDs, et le même d'une lecture à l'autre)
        local done, err2 = pcall(function()
            local byCat, cats = {}, {}
            for _, r in ipairs(job.info) do
                local cat = r.cat
                if not (r.nxt and job.learned[r.nxt]) and type(cat) == "number" and cat >= 1 and cat <= 1e9 and cat == math.floor(cat) then
                    local c = byCat[r.cat]
                    if not c then
                        local ci = api.GetCategoryInfo and api.GetCategoryInfo(r.cat)
                        c = { cat = r.cat, name = type(ci) == "table" and ci.name or "", ids = {}, made = {} }
                        byCat[r.cat] = c
                        cats[#cats + 1] = c
                    end
                    c.ids[#c.ids + 1] = r.id
                    c.made[r.id] = r.item
                end
            end
            table.sort(cats, function(a, b)
                local x, y = order[a.cat] or 1e9, order[b.cat] or 1e9
                if x ~= y then return x < y end
                return a.cat < b.cat
            end)
            Done(job.skill, lvl, max, cats, job.show)
        end)
        if not done then Quiet("recipes:read", err2) end
    end
    step()
    return true
end

-- (une erreur du jeu en route : gardée pour les logs, et l'addon cesse d'attendre cette fenêtre)
local function Read()
    local ok, res = true, false
    if ns.UI and ns.UI.Try then ok, res = ns.UI.Try("recipes:read", Start, true) else res = Start() end
    if not ok then reading = nil; return true end
    return res
end
RS.Read = Read

-- la fenêtre vient de s'ouvrir (ou de changer de métier) : lue dès que le jeu a ses données, 10 s au plus
local function Want()
    pending, readTry = true, 0
    local function try()
        if not pending or not open then return end
        readTry = readTry + 1
        if Read() then pending = false
        elseif readTry < 10 then C_Timer.After(1, try)
        else pending = false end
    end
    C_Timer.After(0.5, try)
end

local f = CreateFrame("Frame")
f:SetScript("OnEvent", function(_, ev, ...)
    if ev == "TRADE_SKILL_SHOW" then
        open, gen, shows = true, gen + 1, shows + 1
        Want()
    elseif ev == "TRADE_SKILL_DATA_SOURCE_CHANGED" then
        gen = gen + 1                     -- (un autre métier dans la même fenêtre : la lecture d'avant s'arrête)
        if open then Want() end
    elseif ev == "NEW_RECIPE_LEARNED" then
        if open then Want() end           -- (une recette apprise fenêtre fermée : lue à la prochaine ouverture)
    elseif ev == "TRADE_SKILL_LIST_UPDATE" then
        if pending and open and Read() then pending = false end
    elseif ev == "TRADE_SKILL_CLOSE" then
        pending, open, gen = false, false, gen + 1
    elseif ev == "GET_ITEM_INFO_RECEIVED" or ev == "ITEM_DATA_LOAD_RESULT" then
        if ns.R and ns.R.Loaded then ns.R.Loaded("item", ...) end
    elseif ev == "SPELL_DATA_LOAD_RESULT" then
        if ns.R and ns.R.Loaded then ns.R.Loaded("spell", ...) end
    end
end)
for _, ev in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_DATA_SOURCE_CHANGED", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_CLOSE",
    "NEW_RECIPE_LEARNED", "GET_ITEM_INFO_RECEIVED", "ITEM_DATA_LOAD_RESULT", "SPELL_DATA_LOAD_RESULT" }) do
    pcall(f.RegisterEvent, f, ev)      -- (certains n'existent pas sur tous les clients)
end
