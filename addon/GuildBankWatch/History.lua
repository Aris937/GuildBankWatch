-- Guild Bank Watch - L'historique pour qui installe l'addon ou revient d'une absence
--
-- À la connexion, l'addon demande à la guilde ce qui lui manque :
--   tout, s'il vient d'être installé ;
--   sinon, ce qui est entré dans l'archive des autres depuis sa dernière demande réussie,
--   et ce qui est plus ancien que sa plus vieille ligne (quelqu'un qui a commencé avant lui).
-- Seulement pour qui voit l'addon (un membre ne reçoit rien des autres ; promu, il demande).
-- D'abord aux officiers ; si aucun n'est en ligne, aux témoins (les autres joueurs qui ont
-- l'addon, en versions d'avant la 2.3). Un seul répond : celui qui a l'archive la plus grande (pour les témoins, le rang
-- le plus haut d'abord), en message privé d'addon, si bien que le reste de la guilde ne reçoit
-- rien. Un officier envoie aussi la fin de sa séquence de journal pour chaque onglet : celui
-- qui reçoit recolle ensuite ses lectures et la synchro dessus sans rien compter deux fois.
-- Les lignes les plus récentes d'abord, par tours de 2000 au plus, un message à la fois après
-- la synchro en direct ; un envoi coupé reprend tout seul là où il en était.
--
-- Chaque ligne voyage avec sa confiance. Venue d'un officier, elle la garde. Venue d'un
-- témoin, elle entre "non vérifiée" au nom de ce témoin, et elle confirme la même ligne si un
-- autre témoin nous l'avait déjà donnée. Chaque ligne reçue est comparée à l'archive avant
-- d'y entrer : aucun doublon.
--
-- Messages (préfixe GBWatchH, champs séparés par des tabulations) :
--   Q  id since older below skip w c plancher r   à la guilde : "voici ce qui me manque" (skip :
--                             lignes de l'heure "below" déjà reçues, à sauter ; depuis la 2.19.2, 0,
--                             sauf pour finir une reprise laissée par une version d'avant : celui
--                             qui demande reconnaît lui-même celles qu'il a déjà, voir Resume ;
--                             w = 1 : les témoins peuvent répondre ; c et plancher : une
--                             vérification, vides sinon ; r, depuis la 2.19.2 : celui qui demande
--                             garde le même officier d'un tour à l'autre, on peut lui envoyer
--                             l'historique en plusieurs tours, voir H.Choose ; sans r, en un seul)
--   O  id taille              en privé : "je peux te l'envoyer"
--   A  id r                   en privé : "vas-y" (r, depuis la 2.19.2 : je te compte comme officier,
--                             je t'attendrai si tu es occupé, envoie en tours si je les ai demandés)
--   N  id onglet nom          en privé : le nom d'un onglet
--   S  id onglet fin éléments n  en privé : la fin de séquence d'un onglet "t~o~signature"
--   L  id lignes n            en privé : des lignes "t~kt~who~id~n~tab~ex~v~rd~cf" séparées par ^
--                             (n : le numéro du message dans cet envoi, depuis la 2.9.1 ; un message
--                             arrivé deux fois n'est lu qu'une fois)
--   E  id all|more dernière n en privé : fin du tour (tout est envoyé, ou la suite au prochain ;
--                             n lignes de l'heure "dernière" déjà envoyées ; depuis la 2.19.2, un
--                             tour "more" s'arrête entre deux secondes : "dernière" est la seconde
--                             juste sous la dernière envoyée, et n vaut 0 ; seulement à qui a dit r)
--   X  id                     en privé : "je ne peux pas"
--   B  id r                   en privé : "je sers déjà quelqu'un, redemande dans un instant" (2.5.1 ;
--                             r, depuis la 2.19.2 : attends-moi pour le tour suivant de ta série,
--                             je te servirai à nouveau, voir H.Choose)

local ADDON, ns = ...
local GBW = ns.GBW
local H = {}
ns.H = H

local START_DELAY  = 40      -- secondes après la connexion
local OFFER_WAIT   = 5
local ROUND_LINES  = 2000
local NEXT_ROUND   = 20
local RETRY_NONE   = 600     -- personne n'a répondu : on redemande dans 10 minutes
local RETRY_CUT    = 90      -- envoi coupé en route
local RETRY_BUSY   = 45      -- les officiers qui pourraient répondre servent déjà quelqu'un
local BUSY_TRIES   = 20      -- au plus : après, on fait sans eux
-- l'officier du tour d'avant, occupé : redemandé ainsi, plus tôt que l'autre qu'il sert ne
-- redemandera son tour suivant (NEXT_ROUND) pour qu'ils alternent ; attendu une heure au plus
local SAME_RETRY   = 15
local SAME_WAIT    = 3600
local SEND_EVERY   = 1.2
local IDLE_LIMIT   = 45      -- secondes sans nouvelles de l'envoyeur : l'envoi est coupé
local SCAN_BUDGET  = 8000    -- lignes parcourues au plus par message préparé
local MAX_PAYLOAD  = 238
local FAR          = 4000000000
local SEED_LINES   = 25      -- la fin de séquence envoyée : un journal plein
local WITNESS_MIN  = 50      -- un témoin ne propose son archive qu'à partir de 50 lignes
local WITNESS_GAP  = 30      -- et une fois toutes les 30 secondes au plus

local req          -- notre demande en cours
local serving      -- l'envoi que nous faisons pour un autre
local asked = {}   -- demandes reçues : [joueur] = { id, since, older, below, at }
local counter = 0
local wakeToken
local lastWitnessOffer = -1000
-- Notre propre rattrapage de cette session est fini (tout reçu, ou personne pour nous répondre) :
-- avant, il nous manque ce qui s'est passé pendant notre absence, et un autre qui nous prendrait
-- pour source garderait le même trou.
local settled = false
local busyTries = 0
local waitSince                  -- depuis quand on attend l'officier du tour d'avant (cette session)
-- ce que la réception a ignoré depuis la connexion : back, des lignes renvoyées ; twice, des messages
-- arrivés deux fois ; again, des lignes en plus à une seconde déjà connue (voir OnLines, Resolve)
H.count = { back = 0, twice = 0, again = 0 }

-- ---------------------------------------------------------------------------
-- Petites aides
-- ---------------------------------------------------------------------------
local DIG = "0123456789abcdefghijklmnopqrstuvwxyz"
local function B36(n)
    n = math.floor(n or 0)
    if n <= 0 then return "0" end
    local s = ""
    while n > 0 do
        local d = n % 36
        s = DIG:sub(d + 1, d + 1) .. s
        n = math.floor(n / 36)
    end
    return s
end

local function N36(s)
    if not s or s == "" then return nil end
    return tonumber(s, 36)
end

local function Split(s, sep)
    local out, start = {}, 1
    while true do
        local i = s:find(sep, start, true)
        if not i then out[#out + 1] = s:sub(start); return out end
        out[#out + 1] = s:sub(start, i - 1)
        start = i + 1
    end
end

local function Send(msg, channel, target)
    if not C_ChatInfo or not C_ChatInfo.SendAddonMessage then return false end
    if channel == "WHISPER" then
        target = GBW.WhisperTo(target)
        GBW.Whispered(target)
    end
    local res = C_ChatInfo.SendAddonMessage(GBW.HPREFIX, msg, channel, target)
    return GBW.SendOk(res), res
end

local function Wake(delay)
    local token = {}
    wakeToken = token
    C_Timer.After(delay, function() if wakeToken == token then H.Ask() end end)
end

-- une ligne de l'archive, en texte court
local function Encode(E, i)
    local id, tab, ex = E.id[i], E.tab[i], E.ex[i]
    return B36(E.t[i]) .. "~" .. E.kt[i] .. "~" .. E.who[i] .. "~" .. (id and B36(id) or "") .. "~"
        .. B36(E.n[i] or 0) .. "~" .. (tab and tostring(tab) or "") .. "~" .. (ex or "") .. "~"
        .. (E.v[i] or 2) .. "~" .. (E.rd[i] or "") .. "~" .. (E.cf[i] or "")
end

-- une ligne reçue : { t, kt, who, id, n, tab, ex, v, rd, cf }
local function Decode(line)
    local f = Split(line, "~")
    local t, kt = N36(f[1]), f[2]
    if not t or not kt or kt == "" or #f < 7 then return nil end
    local v = tonumber(f[8] or "") or 2
    if v ~= 1 then v = 2 end
    return { t, kt, f[3] or "", N36(f[4]) or false, N36(f[5]) or 0, tonumber(f[6]) or false,
        (f[7] ~= "" and f[7]) or false, v, (f[9] and f[9] ~= "") and f[9] or false,
        (f[10] and f[10] ~= "") and f[10] or false }
end

-- Les lignes de l'archive déjà prises dans cette série par les lignes de cet officier : deux lignes
-- identiques d'un même officier sont deux actions, mais la même action envoyée par deux officiers
-- (une série coupée puis reprise auprès d'un autre) n'en est qu'une.
local function ClaimsOf(s, from)
    if s.claims then                       -- une série commencée avant la 2.5.1
        s.by = s.by or { [from] = s.claims }
        s.claims = nil
    end
    s.by = s.by or {}
    local c = s.by[from]
    if not c then c = {}; s.by[from] = c end
    return c
end

-- La ligne de l'archive qui correspond à p, à "window" secondes près. Chaque ligne de l'archive
-- ne sert qu'une fois par série et par officier (claims), si bien que deux actions identiques
-- restent deux lignes.
-- Les lignes arrivent de la plus récente à la plus ancienne : à une heure près, chacune prend
-- la copie la plus récente encore libre, pour que deux actions identiques ne se croisent pas.
local function Find(E, p, claims, window)
    local V = E.v
    return GBW.Match(E, p[1], p[2], p[3], p[4], p[5], p[6], p[7], claims, window, function(i)
        return V[i] ~= -1
    end, true)
end

-- une ligne d'objet arrivée sans son objet : celui qui l'a lue n'avait pas son lien (Core.lua, Same)
local function BlankLine(p)
    local info = GBW.KT[p[2]]
    return info.kind == "item" and info.type ~= "move" and not p[4]
end

-- une autre ligne de l'archive, encore libre, de la même action à la même seconde que la ligne i ?
local function Twin(E, i, claims)
    local T, U = E.t, E.u
    local mv = GBW.MovesOf(E.ex[i])
    for d = -1, 1, 2 do
        local j = i + d
        while T[j] == T[i] do
            if E.kt[j] == E.kt[i] and E.who[j] == E.who[i] and E.id[j] == E.id[i] and E.n[j] == E.n[i] and E.tab[j] == E.tab[i]
                and GBW.MovesOf(E.ex[j]) == mv and E.v[j] ~= -1 and not claims[U[j]] then
                return true
            end
            j = j + d
        end
    end
    return false
end

-- La ligne déjà là est confirmée par ce que dit un officier. Un témoin qui envoie son
-- historique ne confirme rien : il relaie peut-être ce qu'un autre lui a dit.
local function Confirm(guild, j, p)
    if not p.trusted then return end
    local E = guild.E
    local rd = E.rd[j]
    if p[8] == 2 and p[10] and E.v[j] == 1 and rd and rd:sub(1, 1) == "*" then
        -- notre ligne n'est que relayée, l'officier la tient vérifiée par deux témoins : elle prend
        -- chez nous l'état qu'elle a chez lui (comme si elle venait d'entrer par son historique)
        E.v[j], E.rd[j], E.cf[j] = 2, p[9] or false, p[10]
        GBW.dataVersion = GBW.dataVersion + 1
        GBW.ScheduleRefresh()
        return
    end
    if p[8] == 2 then GBW.Verify(guild, j, p[10] or nil)           -- p[10] : vérifiée par deux témoins seulement
    elseif p[9] and p[9]:sub(1, 1) ~= "*" then GBW.Verify(guild, j, p[9]) end  -- un officier la tient d'un témoin
end

-- Venue d'un officier, une ligne garde sa confiance. Venue d'un témoin, elle entre non
-- vérifiée et "relayée" par lui (*nom) : seul un lecteur de confiance pourra la vérifier.
local function Insert(guild, p)
    local t, kt, who, id, n, tab, ex = p[1], p[2], p[3], p[4], p[5], p[6], p[7]
    local v, rd, cf
    if p.trusted then v, rd, cf = p[8], p[9], p[10] else v, rd, cf = 1, "*" .. p.from, false end
    if v == 1 and not rd then rd = "*" .. p.from end
    local name = false
    if id and C_Item and C_Item.GetItemNameByID then name = C_Item.GetItemNameByID(id) or false end
    local u = GBW.StoreRaw(guild, t, kt, who, id, n, tab, name, ex, GetServerTime(), v, rd, cf)
    local info = GBW.KT[kt]
    if v == 2 and info.type ~= "move" then      -- pour le futur script Discord, s'il est activé
        local money = info.kind == "money"
        GBW.PushOutbox({ t = t, kind = info.kind, type = info.type, who = who, name = name or nil,
            n = (not money) and n or nil, amount = money and n or nil,
            tabName = money and "Or" or (tab and guild.tabNames[tab]) or nil, by = p.from })
    end
    return u
end

-- ---------------------------------------------------------------------------
-- Demander ce qui nous manque
-- ---------------------------------------------------------------------------
function H.OnLogin()
    Wake(START_DELAY)
end

-- La vérification (2.5.2). Une ligne reçue « relayée » (l'historique d'un témoin ; jusqu'à la
-- 2.5.1, sur WoW Forever, celui de tout officier, qui ne se reconnaissait pas comme tel) reste
-- non vérifiée tant qu'un lecteur de confiance ne l'a pas relue, donc pour toujours si elle est
-- ancienne. Une fois notre rattrapage fini, ces lignes sont redemandées à un officier : celles
-- qu'il tient pour vérifiées le deviennent chez nous (Confirm). Rien n'entre pendant cette
-- vérification : les lignes en double d'une autre archive ne passent pas par là.
-- Elle a sa propre suite de rappels (CheckLater), qui ne relance jamais le rattrapage normal.
local CHECK_RETRY  = 600         -- personne pour la servir : dans 10 minutes, puis de plus en plus tard
local CHECK_MAX    = 3600
local CHECK_TRIES  = 6            -- essais sans personne pour la servir, par session
local TRIED_FOR    = 7 * 86400   -- un officier qui n'a rien pu confirmer : pas avant une semaine
local STALLS       = 3           -- essais sans progrès avant la pause
local checkStarted, checkFails = false, 0
local bootAt = GetServerTime()   -- cette session (une vérification laissée en plan par une autre est refaite à neuf)

-- les lignes relayées non vérifiées : leur nombre, l'heure de la plus ancienne et de la plus récente,
-- et s'il en est entré depuis « after » (la dernière vérification menée au bout)
local function Unsure(guild, after)
    local E = guild.E
    local T, V, RD, AT = E.t, E.v, E.rd, E.at
    local n, lo, hi, fresh = 0, nil, nil, false
    for i = 1, #T do
        local rd = RD[i]
        if V[i] == 1 and rd and rd:sub(1, 1) == "*" then
            n = n + 1
            lo = lo or T[i]
            hi = T[i]
            if (AT[i] or 0) > after then fresh = true end
        end
    end
    return n, lo, hi, fresh
end

local SendAsk
-- lance (ou reprend) la vérification ; renvoie vrai si une demande est partie, "later" si un
-- empêchement passager la retarde, faux s'il n'y a rien à vérifier
local function Recheck()
    if req then return "later" end
    if not GuildBankWatchDB.settings.sync or not GBW.Viewer() then return false end
    if not IsInGuild() or (IsInInstance and IsInInstance()) then return "later" end
    local guild = GBW:GetGuild()
    if not guild then return "later" end
    local hs = guild.hist
    local s = hs.recheck
    if s and s.boot ~= bootAt then s, hs.recheck = nil, nil end
    if not s then
        -- (seulement si des lignes relayées sont entrées depuis la dernière vérification menée au
        -- bout : celles que personne n'a pu confirmer ne la relancent pas)
        local n, lo, hi, fresh = Unsure(guild, hs.checkedAt or 0)
        if n == 0 or not fresh then return false end
        s = { start = GetServerTime(), since = 0, older = FAR, below = hi + GBW.TOL, floor = lo - GBW.TOL,
            skip = 0, got = 0, by = {}, pending = {}, recheck = true, n0 = n, boot = bootAt, srv = {} }
        hs.recheck = s
    end
    counter = counter + 1
    local my = { id = B36(GetServerTime()) .. B36(counter), series = s, offers = {}, guild = guild, phase = 0 }
    req = my
    SendAsk(my, false)
    return true
end

local CheckTick
local function CheckLater(delay)
    C_Timer.After(delay, function() CheckTick() end)
end
CheckTick = function()
    GBW.noOutbox = nil
    -- (un rattrapage en cours, une instance : un peu plus tard ; rien à vérifier : la suite s'arrête là)
    if Recheck() == "later" then CheckLater(RETRY_CUT) end
end
-- la vérification n'a trouvé personne, ou a été coupée : plus tard, de plus en plus tard
local function CheckFailed()
    checkFails = checkFails + 1
    if checkFails > CHECK_TRIES then return end     -- (assez pour cette session)
    CheckLater(math.min(CHECK_RETRY * 2 ^ (checkFails - 1), CHECK_MAX))
end
-- une fois par session, quand notre rattrapage est fini ; après une attente propre à chaque joueur
-- (tous les officiers ne demandent pas la leur à la même minute le jour de la mise à jour)
local function CheckStart()
    if checkStarted then return end
    checkStarted = true
    local me, wait = GBW.Me(), 0
    for i = 1, #me do wait = (wait * 31 + me:byte(i)) % 600 end
    CheckLater(NEXT_ROUND + wait)
end

SendAsk = function(my, witnesses)
    local s = my.series
    -- (« c » : une vérification ; seuls les officiers y répondent, avec le nombre de leurs lignes vérifiées)
    Send(table.concat({ "Q", my.id, B36(s.since), B36(s.older), B36(s.below), B36(s.skip or 0),
        witnesses and "1" or "0", s.recheck and "c" or "", s.recheck and B36(math.max(0, s.floor)) or "", "r" }, "\t"), "GUILD")
    C_Timer.After(OFFER_WAIT, function() if req == my then H.Choose() end end)
end

function H.Ask()
    if req then
        -- (une vérification est en cours : le rattrapage normal repassera après elle)
        if req.series and req.series.recheck then Wake(RETRY_CUT) end
        return
    end
    if not IsInGuild() or not GuildBankWatchDB.settings.sync then return end
    if IsInInstance and IsInInstance() then Wake(RETRY_CUT); return end
    if not GBW.Viewer() then Wake(RETRY_NONE); return end      -- un membre : rien à recevoir
    local guild = GBW:GetGuild()
    if not guild then Wake(30); return end
    local hs = guild.hist
    local s = hs.series
    if s then H.Upgrade(guild, s) end
    if not s then
        local T = guild.E.t
        s = { start = GetServerTime(), since = hs.synced or 0, older = (#T > 0) and T[1] or FAR,
            below = FAR, skip = 0, got = 0, by = {}, pending = {} }
        hs.series = s
    end
    counter = counter + 1
    local my = { id = B36(GetServerTime()) .. B36(counter), series = s, offers = {}, guild = guild, phase = 0 }
    req = my
    SendAsk(my, false)
end

-- D'abord le plus grand officier. Sans officier, on redemande aux témoins, et on prend le rang
-- le plus haut, puis la plus grande archive. D'un tour à l'autre, le même (voir plus bas).
function H.Choose()
    local best, bo
    for who, o in pairs(req.offers) do
        local better
        if not bo then better = true
        elseif o.trusted ~= bo.trusted then better = o.trusted
        elseif not o.trusted and o.rank ~= bo.rank then better = o.rank < bo.rank
        elseif o.n ~= bo.n then better = o.n > bo.n
        else better = who < best end
        if better then best, bo = who, o end
    end
    if not best and req.series.recheck then
        req = nil                         -- aucun officier pour la vérification (ou tous occupés) : plus tard
        CheckFailed()
        return
    end
    -- Le même officier d'un tour à l'autre d'une série. Deux officiers ne datent pas une même action
    -- à la même heure (chacun l'a lue à son heure) : un autre qui reprenait sous la seconde où le
    -- tour d'avant s'est arrêté envoyait des lignes qui se rapprochaient des copies d'actions
    -- identiques déjà reçues au-dessus (dont les siennes, plus haut, ne venaient pas), et elles
    -- n'entraient pas, perdues pour de bon. Celui qui nous a envoyé des lignes de cette série
    -- (series.server, voir OnLines) est pris s'il répond, sauf un témoin quand un officier répond ;
    -- occupé, à servir quelqu'un entre deux de nos tours, on l'attend, que d'autres répondent ou non,
    -- s'il le dit d'une version qui coupe ses envois en tours (r, 2.19.2 et après : un autre tour,
    -- pas des heures, et il laisse l'envoi d'avant si c'est nous qu'il servait encore), sans compter
    -- dans les essais d'après lesquels on fait sans les officiers ; parti, un autre reprend.
    local s = req.series
    local prev = s.server
    local po = prev and req.offers[prev]
    if po and best ~= prev and (po.trusted or not bo.trusted) then best, bo = prev, po end
    -- (l'heure d'attente compte depuis le premier « occupé » d'affilée : il répond, ou ne dit plus
    -- rien, et elle repart de zéro ; une vérification n'y touche pas)
    if not s.recheck and not (prev and not po and req.busyFrom and req.busyFrom[prev]) then waitSince = nil end
    if prev and best ~= prev and not po and req.busyFrom and req.busyFrom[prev] and not s.recheck
        and GetTime() - (waitSince or GetTime()) < SAME_WAIT then
        waitSince = waitSince or GetTime()
        req = nil
        Wake(SAME_RETRY)
        return
    end
    if not best then
        -- des officiers sont là, mais servent déjà quelqu'un : on réessaie bientôt
        if req.busy and busyTries < BUSY_TRIES then
            busyTries = busyTries + 1
            req = nil
            Wake(RETRY_BUSY)
            return
        end
        if req.phase == 0 then
            req.phase = 1
            SendAsk(req, true)
            return
        end
        -- personne pour nous répondre : on fait avec ce qu'on a. Pas tant que des officiers disent
        -- « occupé » : ils servent quelqu'un et nous serviront ensuite ; à jour à nos yeux avec des
        -- lignes manquantes, nous les offririons à qui demande, et lui, à jour à son tour, ne
        -- redemanderait jamais ce trou (déjà dans la 2.19.1, vu à la septième relecture)
        -- (ses essais épuisés, toutes les 10 minutes : un officier pris des heures par le long tour
        -- d'une ancienne version, ou par un envoi qui ne sert plus personne, n'est pas harcelé)
        local busy = req.busy
        req = nil
        if busy then
            Wake(busyTries < BUSY_TRIES and RETRY_BUSY or RETRY_NONE)
            return
        end
        settled = true
        CheckStart()
        Wake(RETRY_NONE)
        return
    end
    -- (quelqu'un nous sert : les attentes repartent de zéro ; une vérification ne touche pas à
    -- l'attente d'un rattrapage)
    busyTries = 0
    if not s.recheck then waitSince = nil end
    req.from, req.trusted, req.last = best, bo.trusted, GetTime()
    req.claims = ClaimsOf(req.series, best)
    -- (les lignes de la seconde « below » que cet officier nous a déjà envoyées : il va les renvoyer,
    -- elles seront reconnues à ce qu'elles sont ; voir Resume et OnLines)
    local e = req.series.edges and req.series.edges[best]
    if e and e.at == req.series.below then
        req.drop = {}
        for line, k in pairs(e.n) do req.drop[line] = k end
    end
    -- Un témoin n'envoie pas de séquences : pendant le premier tour qu'il nous envoie (les lignes
    -- récentes), nos lectures et la synchro attendent que ce tour soit rangé, puis le confirment.
    req.holdAll = (not req.trusted) and (req.series.rounds or 0) == 0
    -- (r : nous le comptons comme officier, et attendrons son « occupé » entre deux tours ; pour un
    -- témoin à nos yeux, qui se croit officier chez lui, pas de tours : son « occupé » n'est pas lu)
    Send("A\t" .. req.id .. (req.trusted and "\tr" or ""), "WHISPER", best)
    H.Watch(req)
end

function H.Watch(my)
    C_Timer.After(10, function()
        if req ~= my then return end
        if GetTime() - my.last > IDLE_LIMIT then H.Cut() else H.Watch(my) end
    end)
end

-- Entre "vas-y" et la première ligne d'historique, un officier envoie ses fins de séquence :
-- les morceaux de synchro de confiance reçus pendant ce temps sont mis de côté, puis rejoués
-- dans l'ordre une fois les séquences en place (sinon leurs lignes d'ancrage passeraient pour
-- neuves). Pendant le premier tour d'un témoin, tous les morceaux attendent la fin du tour.
function H.Hold(sender, c)
    if not req or not req.from then return false end
    if req.holdAll or (c.trusted and not req.seeded) then
        req.held = req.held or {}
        req.held[#req.held + 1] = { sender, c }
        return true
    end
    return false
end

-- Nos propres lectures de la banque attendent aussi, gardées telles qu'elles ont été lues
-- (leurs heures sont celles de leur arrivée ; relu plus tard, le journal en cache serait périmé).
-- Une relecture identique du même onglet n'est gardée qu'une fois : la lecture gardée est rendue
-- (le jackpot y note la place de ses dons, Core.lua).
function H.HoldRead(r)
    if not (req and req.from and req.holdAll) then return false end
    req.held = req.held or {}
    req.heldFp = req.heldFp or {}
    req.heldLast = req.heldLast or {}
    if req.heldFp[r.bucket] ~= r.fp then
        req.heldFp[r.bucket] = r.fp
        req.heldLast[r.bucket] = r
        req.held[#req.held + 1] = { read = r }
        return true, r
    end
    return true, req.heldLast[r.bucket]
end

-- final : le tour est fini et rangé, tout ce qui attendait est rejoué, dans l'ordre d'arrivée
local function Release(final)
    if not req then return end
    req.seeded = true
    if req.holdAll and not final then return end
    req.holdAll = false
    local held = req.held
    req.held, req.heldFp, req.heldLast = nil, nil, nil
    if held then
        for _, h in ipairs(held) do
            if h.read then GBW.ReplayRead(h.read) else GBW.Replay(h[1], h[2]) end
        end
    end
end

-- Où reprendre au tour suivant : sous la seconde « at », dont l'officier « from » nous a déjà
-- envoyé ces lignes (n : combien de chacune, rangées par ce qu'elles sont). Le tour suivant
-- redemande toute cette seconde (skip 0) : ce que cet officier renvoie de déjà reçu y est reconnu
-- à ce que c'est (OnLines), pas à son nombre, car son archive a pu changer à cette seconde entre
-- deux tours. Un autre officier (le premier est parti, voir H.Choose) n'a pas les mêmes lignes ni
-- les mêmes heures : les siennes se rapprochent de l'archive comme toujours, sans rien d'écarté.
-- Jusqu'à la 2.19.1, le tour suivant
-- sautait chez l'officier, quel qu'il soit, le nombre de lignes déjà reçues à cette seconde.
-- (« below » ne fait que descendre : les lignes gardées pour une seconde plus haute ne servent plus)
-- Une série laissée en route par la 2.19.1 garde son nombre (skip) tant qu'elle reprend à la même
-- seconde : ces lignes-là, nous ne savons pas lesquelles ce sont, l'officier les saute encore.
local function Resume(s, at, from, n)
    local edges = s.edges or {}
    for who, e in pairs(edges) do
        if e.at ~= at then edges[who] = nil end
    end
    local old = edges[from]
    if old then
        -- (même seconde, même officier : n ne compte que les lignes que ce tour a gardées, celles
        -- qu'il a écartées sont déjà dans old.n ; une ligne déjà reçue le reste, même si ses renvois
        -- ne sont pas arrivés)
        for line, k in pairs(old.n) do n[line] = (n[line] or 0) + k end
    end
    edges[from] = { at = at, n = n }
    if at ~= s.below then s.skip = 0 end
    s.edges, s.below = edges, at
end

-- Ce qui dit quelle ligne c'est, d'un envoi à l'autre (voir H.OnLines) : sa confiance, à la fin,
-- peut changer chez celui qui envoie entre ses deux envois, quand la lecture qui le fait renvoyer
-- vérifie aussi des lignes.
local function LineKey(p)
    return table.concat({ p[1], p[2], p[3], tostring(p[4]), p[5], tostring(p[6]), GBW.MovesOf(p[7]) }, "~")
end

-- Une série gardée au milieu d'un tour par la 2.19.1 ou avant, qui ne l'arrêtaient pas en quittant
-- le jeu (voir H.OnLogout) : sa reprise est restée au début de ce tour. Renvoyée, chacune de ses
-- lignes entrerait deux fois (l'installation de la mise à jour fait quitter le jeu) : celles qui
-- attendent, et celles qui ont pris tout de suite leur copie exacte dans l'archive, que la série
-- garde prise pour cet officier (s.by). On fait ce que Stop aurait fait : la reprise à la seconde
-- la plus ancienne reçue, ce que chacun y a envoyé (ses renvois écartés, voir H.OnLines), puis le
-- rangement. Ce tour se reconnaît sous la reprise, que chaque fin de tour et chaque coupure, dans
-- toutes les versions, posent à la plus ancienne ligne reçue : une ligne en attente n'est jamais
-- en dessous, une copie prise jamais à plus d'une heure en dessous (le rapprochement d'ensemble
-- prend à une heure près). (Une vérification ne passe pas d'une session à l'autre, voir Recheck.)
-- Regardée une fois par session : elle ne change plus ensuite (l'archive peut être longue à parcourir).
local upgraded = setmetatable({}, { __mode = "k" })
function H.Upgrade(guild, s)
    if upgraded[s] then return end
    upgraded[s] = true
    if s.recheck then return end
    -- (une série de la 2.19.2 a toujours ses edges à sa reprise, que seul Resume déplace ; d'autres
    -- edges sont restés d'une 2.19.2 avant un retour à une ancienne version)
    for _, e in pairs(s.edges or {}) do
        if e.at == s.below then return end
    end
    local below = s.below or FAR
    local pending = s.pending or {}
    local lowest
    for _, p in ipairs(pending) do
        if p[1] < below and (not lowest or p[1] < lowest) then lowest = p[1] end
    end
    -- (la plus ancienne copie prise par ce tour. En rangeant, un officier ne prend jamais de copie
    -- sous la reprise : seul le premier tour d'un témoin range tout, à une heure près. Les copies
    -- prises sous la reprise par un officier dont des lignes y attendent sont donc de ce tour ;
    -- celles d'un autre ne le sont sûrement qu'à plus d'une heure dessous)
    local E = guild.E
    local T, U = E.t, E.u
    local sure = {}
    for _, p in ipairs(pending) do
        if p[1] < below and p.from and p.trusted == true then sure[p.from] = true end
    end
    if s.by then
        local found = false
        for i = 1, #T do
            if T[i] >= below or (lowest and T[i] >= lowest) then break end
            local deep = T[i] < below - GBW.TOL
            for who, c in pairs(s.by) do
                if c[U[i]] and (deep or sure[who]) then found = true; break end
            end
            if found then lowest = T[i]; break end
        end
    end
    if not lowest then return end
    local by, last, trusted = {}, nil, nil
    local function Add(who, line)
        local n = by[who]
        if not n then n = {}; by[who] = n end
        n[line] = (n[line] or 0) + 1
        last = who
    end
    for _, p in ipairs(pending) do
        if p[1] < below and p.from then
            trusted = p.trusted == true
            if p[1] == lowest then Add(p.from, LineKey(p)) end
        end
    end
    -- (les copies prises à cette seconde, la clé de la ligne qui les a prises : à l'identique, voir
    -- GBW.Match)
    if s.by then
        for i = 1, #T do
            if T[i] > lowest then break end
            if T[i] == lowest then
                for who, c in pairs(s.by) do
                    if c[U[i]] then
                        Add(who, table.concat({ T[i], E.kt[i], E.who[i], tostring(E.id[i]), E.n[i], tostring(E.tab[i]),
                            GBW.MovesOf(E.ex[i]) }, "~"))
                    end
                end
            end
        end
    end
    for who, n in pairs(by) do Resume(s, lowest, who, n) end
    if not last then s.below, s.skip = lowest, 0 end
    s.roundLowest = lowest
    -- (celui qui envoyait ce tour : les tours suivants l'attendent, voir H.Choose)
    s.server = s.server or last
    -- (rangé avant que nos lectures ne reprennent ; le premier tour d'un témoin, en entier, voir Stop)
    if trusted == nil then trusted = last ~= nil and GBW.IsTrusted(last) end
    s.got = (s.got or 0) + H.Resolve(guild, s, {}, not trusted and (s.rounds or 0) == 0)
    GBW.LinkAll(guild)
end

-- Le tour en cours s'arrête là : ce qu'il a apporté est rangé, et le prochain reprendra où il en
-- était. Renvoie la série.
local function Stop()
    local s = req.series
    if req.lowest then
        Resume(s, req.lowest, req.from, req.edge or {})
        s.roundLowest = req.lowest
    end
    -- nos lectures vont reprendre : tout ce qui attend est rangé avant (voir OnEnd)
    s.got = (s.got or 0) + H.Resolve(req.guild, s, req.claims or {}, req.holdAll == true)
    Release(true)
    GBW.LinkAll(req.guild)
    req = nil
    return s
end

-- l'envoi s'est arrêté en route : on reprendra plus tard, là où on en était
function H.Cut()
    if not req then return end
    local s = Stop()
    if s.recheck then CheckFailed() else Wake(RETRY_CUT) end
end

-- On quitte le jeu (ou /reload) au milieu d'un tour : il s'arrête là, comme coupé, avant que la
-- sauvegarde ne soit écrite. Les lignes reçues dans ce tour ont déjà pris leur copie dans
-- l'archive ; jusqu'à la 2.19.1, le point de reprise restait celui d'avant le tour, le même
-- officier renvoyait ces lignes à la connexion suivante, et elles entraient une seconde fois. (Un
-- jeu qui plante n'écrit pas la sauvegarde : la série y reste telle qu'avant cette session. Une
-- vérification est refaite à neuf à chaque session, voir Recheck.)
function H.OnLogout()
    if req and req.from and not req.series.recheck then Stop() end
end

-- Une ligne reçue dont la copie exacte (même heure, venue du même lecteur par la synchro)
-- est déjà là est reconnue tout de suite. Les autres attendent : on les compare à une heure
-- près seulement quand toutes les copies exactes qui pourraient leur correspondre sont passées
-- (les lignes arrivent de la plus récente à la plus ancienne). Sinon une action neuve,
-- identique à une plus ancienne à moins d'une heure, lui prendrait sa place.
function H.OnLines(payload)
    -- (celui dont les lignes arrivent sert cette série : les tours suivants l'attendent, voir
    -- H.Choose ; pas avant, un officier choisi qui ne nous a rien envoyé ne nous retient pas)
    if req.series.server ~= req.from then req.series.server = req.from end
    local guild, claims, s = req.guild, req.claims, req.series
    GBW.noOutbox = s.recheck or nil
    local E = guild.E
    s.pending = s.pending or {}
    -- Les lignes d'un tour arrivent de la plus récente à la plus ancienne, jamais en arrière. Jusqu'à
    -- la 2.9.0, celui qui envoie gardait sa place par une position dans son archive : des lignes
    -- retirées chez lui pendant l'envoi (son nettoyage, quand il lit la banque) lui faisaient
    -- renvoyer les dernières, qui entraient ici une seconde fois. Une ligne plus récente que la plus
    -- ancienne déjà reçue dans ce tour ouvre donc un renvoi : les lignes renvoyées sont les
    -- dernières du tour, dans le même ordre (req.got, telles que reçues ; req.replay, les endroits
    -- du tour où ce renvoi peut en être). Elles sont ignorées jusqu'à la dernière, celles de la
    -- seconde la plus ancienne comprises, que leur heure seule ne distingue pas.
    local got = req.got
    if not got then got = {}; req.got = got end
    for raw in (payload .. "^"):gmatch("([^%^]*)%^") do
        local p = Decode(raw)
        local line = p and LineKey(p) or raw
        local again = false
        if req.replay then
            local at, over = {}, false
            for _, q in ipairs(req.replay) do
                if got[q + 1] == line then
                    if q + 1 == #got then over = true else at[#at + 1] = q + 1 end
                end
            end
            if over then req.replay, again = nil, true
            elseif #at > 0 then req.replay, again = at, true
            else req.replay = nil end           -- (ce n'était pas, ou plus, la suite du tour)
        end
        if not again and p and req.lowest and p[1] > req.lowest then
            local at = {}
            for q = 1, #got - 1 do
                if got[q] == line then at[#at + 1] = q end
            end
            req.replay, again = (#at > 0) and at or nil, true
        end
        -- Une ligne de la seconde où le tour d'avant de cet officier s'est arrêté, déjà reçue : il
        -- renvoie toute cette seconde (Resume), chacune de ces lignes n'est écartée qu'autant de fois
        -- qu'elle a déjà été reçue. (Elles viennent en tête du tour : l'officier envoie de la plus
        -- récente à la plus ancienne, rien au-dessus de cette seconde.)
        local known = false
        if not again and p and req.drop and p[1] == s.below then
            local k = req.drop[line]
            if k then
                req.drop[line] = (k > 1) and k - 1 or nil
                known = true
            end
        end
        if again then
            H.count.back = H.count.back + 1
            p = nil
        else
            got[#got + 1] = line
        end
        -- (l'heure la plus ancienne du tour et ce qui y a été reçu, par ce que c'est : une reprise
        -- repart de cette seconde, voir Resume ; les lignes écartées ci-dessus y sont déjà comptées)
        if p then
            local t = p[1]
            if not req.lowest or t < req.lowest then req.lowest, req.edge = t, {} end
            if not known and t == req.lowest then req.edge[line] = (req.edge[line] or 0) + 1 end
        end
        if known then
            H.count.back = H.count.back + 1
            p = nil
        end
        -- les trous d'un témoin ne disent rien de notre archive : seuls ceux d'un officier passent
        -- (une ligne "Inconnu" d'une ancienne version est le doublon d'une ligne nommée : ignorée)
        if p and p[3] ~= "Inconnu" and (req.trusted or GBW.KT[p[2]].kind ~= "gap") then
            -- (old : envoyée par une version d'avant la 2.9.1, dont les messages n'ont pas de numéro)
            p.trusted, p.from, p.old = req.trusted, req.from, (not req.no) or nil
            -- (deux copies à la même seconde, deux actions identiques lues ensemble : laquelle
            -- est-ce ? elle attend le rapprochement d'ensemble)
            -- (une ligne d'objet sans son objet, venue d'une archive d'avant la 2.5.2, n'entre
            -- pas : l'archive n'en garde aucune, voir Same dans Core.lua)
            if not BlankLine(p) then
                local j = Find(E, p, claims, 0)
                if j and Twin(E, j, claims) then claims[E.u[j]] = nil; j = nil end
                if j then Confirm(guild, j, p) else s.pending[#s.pending + 1] = p end
            end
        end
    end
    GBW.noOutbox = nil
end

-- range les lignes en attente ; all : toutes, sinon celles dont toutes les copies possibles sont passées
function H.Resolve(guild, s, claims, all)
    local pending = s.pending
    if not pending or #pending == 0 then return 0 end
    local E, keep, added = guild.E, {}, 0
    local floor = s.roundLowest or -FAR
    GBW.noOutbox = s.recheck or nil
    -- Les lignes à ranger, par sorte d'action. Chaque sorte est rapprochée d'un coup des copies
    -- que l'archive a déjà, dans l'ordre du temps des deux côtés (GBW.Assign) : rapprocher ligne
    -- par ligne confondait deux actions identiques à moins d'une heure avec une seule copie.
    -- (par officier qui envoie, dans l'ordre où ils ont envoyé : ce que le premier apporte entre
    -- dans l'archive avant que les lignes du suivant ne lui soient comparées)
    local groups, order = {}, {}
    for _, p in ipairs(pending) do
        if all or p[1] - GBW.TOL >= floor then
            local key = table.concat({ tostring(p.from), p[2], p[3], tostring(p[4]), tostring(p[5]), tostring(p[6]), GBW.MovesOf(p[7]) }, "|")
            local g = groups[key]
            if not g then g = {}; groups[key] = g; order[#order + 1] = g end
            g[#g + 1] = p
        else
            keep[#keep + 1] = p
        end
    end
    s.pending = keep
    -- L'ordre où les sortes d'action sont rangées. Les lignes arrivent de la plus récente à la plus
    -- ancienne, et une ligne rangée se place après celles de même heure : pour garder l'ordre de
    -- l'officier entre deux actions de la même seconde, ses sortes sont prises de la dernière
    -- arrivée à la première (jusqu'à la 2.5.1, chaque passage par l'historique retournait cet
    -- ordre).
    do
        local sorted, run = {}, {}
        local function flush()
            for k = #run, 1, -1 do sorted[#sorted + 1] = run[k] end
            run = {}
        end
        for _, g in ipairs(order) do
            if run[1] and run[1][1].from ~= g[1].from then flush() end
            run[#run + 1] = g
        end
        flush()
        order = sorted
    end
    local T, U, V, TOL = E.t, E.u, E.v, GBW.TOL
    local takenIn, spanIn = {}, {}
    for _, g in ipairs(order) do
        table.sort(g, function(x, y) return x[1] < y[1] end)
        local p1 = g[1]
        local claims, toInsert = ClaimsOf(s, p1.from or "?"), {}
        local mv = GBW.MovesOf(p1[7])
        local lo, hi = p1[1], g[#g][1]
        local info = GBW.KT[p1[2]]
        local bucket = (info.kind == "money") and "money" or ("tab" .. tostring(p1[6]))
        local plain = info.type ~= "move" and info.kind ~= "gap"
        local taken, span = takenIn[bucket], spanIn[bucket]
        if not taken then
            taken, span = GBW.Taken(guild, bucket), GBW.Spans(guild, bucket)
            takenIn[bucket], spanIn[bucket] = taken, span
        end
        -- les copies de cette sorte d'action autour de ces lignes : celles qu'aucune ligne de nos
        -- séquences de confiance ne tient par son numéro (open), et celles encore libres (C)
        local open, C, TC = {}, {}, {}
        local i, last, far = GBW.LowerBound(T, lo - 3 * TOL), #T, hi + 3 * TOL
        while i <= last and T[i] <= far do
            if E.kt[i] == p1[2] and E.who[i] == p1[3] and E.id[i] == p1[4] and E.n[i] == p1[5] and E.tab[i] == p1[6]
                and GBW.MovesOf(E.ex[i]) == mv and V[i] ~= -1 then
                if not taken[U[i]] then open[#open + 1] = T[i] end
                if not claims[U[i]] and T[i] >= lo - TOL and T[i] <= hi + TOL then
                    C[#C + 1] = i
                    TC[#TC + 1] = T[i]
                end
            end
            i = i + 1
        end
        -- Ce qu'une ligne d'historique peut être : une copie encore libre (la même action, entrée
        -- par un autre chemin, même pendant l'envoi : la lecture d'un membre, la nôtre), ou la
        -- ligne d'archive qui manque encore à une ligne de nos séquences de confiance (la fin de
        -- séquence que l'officier vient d'envoyer : ses lignes arrivent par cet historique ; elle
        -- entre alors sans prendre la copie d'une action identique lue depuis). Toutes les lignes
        -- de la sorte sont rapprochées d'un coup de ces deux listes, le plus de paires possible
        -- puis les plus proches en heure : décider en deux temps prenait parfois la mauvaise de
        -- deux actions identiques à une heure d'écart.
        local targets = {}
        for y = 1, #C do targets[y] = { t = TC[y], c = C[y] } end
        if plain then
            local els = GBW.SeqTimes(guild, bucket, GBW.SigOf(p1[2], p1[3], p1[4], false, p1[5]), lo - 2 * TOL, hi + 2 * TOL, nil, true)
            if #els > 0 then
                local has = GBW.Assign(els, open)
                for x = 1, #els do
                    if not has[x] then targets[#targets + 1] = { t = els[x] } end
                end
            end
        end
        -- (à la même seconde : la ligne de séquence d'abord, puis les copies dans l'ordre des
        -- heures que nos lectures leur connaissent)
        table.sort(targets, function(x, y)
            if x.t ~= y.t then return x.t < y.t end
            if not x.c or not y.c then return (x.c or 0) < (y.c or 0) end
            local rx, ry = GBW.Rank(span, U[x.c], T[x.c]), GBW.Rank(span, U[y.c], T[y.c])
            if rx ~= ry then return rx < ry end
            return x.c < y.c
        end)
        local TP, TT = {}, {}
        for x = 1, #g do TP[x] = g[x][1] end
        for y = 1, #targets do TT[y] = targets[y].t end
        -- (une copie n'est la même action que si la ligne tient à moins d'une heure de toutes
        -- les heures que nos lectures lui connaissent, GBW.Fits)
        local pair = GBW.Assign(TP, TT, function(x, y)
            local c = targets[y].c
            return not c or GBW.Fits(span, U[c], T[c], TP[x])
        end)
        -- Devant une version d'avant la 2.9.1, une seconde exacte déjà connue ne grossit pas. Son
        -- archive a pu garder des doubles exacts de ses propres échanges (chez un officier, le
        -- 30/11/2026, 60 lignes déjà connues entrées une seconde fois en un seul tour, à la même
        -- seconde) : si la nôtre tenait déjà, avant cette série, une ligne de cette action à cette
        -- seconde, une ligne de plus n'entre pas. Une 2.9.1 a nettoyé son archive (FixTwins) et ne
        -- renvoie rien : ses lignes entrent toutes, car deux actions identiques de la même seconde
        -- arrivent parfois chez nous l'une sans l'autre (deux lectures d'un même joueur dans la
        -- seconde, envoyées à part ; un membre arrivé à sa limite de lignes en attente). Jamais non
        -- plus pour une ligne que nos séquences de confiance attendent (pair[x] : la fin de séquence
        -- reçue compte cette action). Les lignes que cette série a fait entrer ne comptent pas : un
        -- tour coupé au milieu d'une seconde reprend ensuite le reste.
        local born = s.born
        if not born then born = {}; s.born = born end
        local known = {}
        for x = 1, #g do
            local c = pair[x] and targets[pair[x]].c
            if c then
                claims[U[c]] = true
                Confirm(guild, c, g[x])                   -- (ne décale aucun numéro de l'archive)
            else
                local t = g[x][1]
                local had = false
                if g[x].old and not pair[x] then
                    had = known[t]
                    if had == nil then
                        had = false
                        local q = GBW.LowerBound(T, t)
                        while T[q] == t do
                            if E.kt[q] == p1[2] and E.who[q] == p1[3] and E.id[q] == p1[4] and E.n[q] == p1[5]
                                and E.tab[q] == p1[6] and GBW.MovesOf(E.ex[q]) == mv and V[q] ~= -1 and not born[U[q]] then
                                had = true
                                break
                            end
                            q = q + 1
                        end
                        known[t] = had
                    end
                end
                if had then
                    H.count.again = H.count.again + 1
                else
                    toInsert[#toInsert + 1] = g[x]
                end
            end
        end
        if not s.recheck then           -- (pendant la vérification, rien n'entre : voir Recheck)
            for _, p in ipairs(toInsert) do
                local u = Insert(guild, p)
                claims[u] = true                  -- pas reprise par une ligne suivante du même officier
                born[u] = true
                added = added + 1
            end
        end
    end
    GBW.noOutbox = nil
    if added > 0 then
        GBW.dataVersion = GBW.dataVersion + 1
        GBW.ScheduleRefresh()
    end
    return added
end

function H.OnSeed(bucket, last, payload)
    if not req.trusted then return end
    if req.series.recheck then return end      -- (nos séquences sont en place, et rien n'entrera)
    if not bucket:match("^tab%d+$") and bucket ~= "money" then return end
    req.seeds = req.seeds or {}
    local list = req.seeds[bucket] or {}
    req.seeds[bucket] = list
    for item in (payload .. "^"):gmatch("([^%^]*)%^") do
        local f = Split(item, "~")
        local t, o = N36(f[1]), N36(f[2])
        if t and o and #f >= 5 then
            local sig = table.concat(f, "|", 3)
            list[#list + 1] = { sig = sig, t = t, o = o }
        end
    end
    if last then
        req.seeds[bucket] = nil
        GBW.MergeSeed(req.guild, bucket, list)
    end
end

function H.OnEnd(status, lastT)
    local s, guild, from = req.series, req.guild, req.from
    -- (où le tour suivant repart, voir Resume : depuis la 2.19.2, celui qui envoie finit sa seconde et
    -- dit celle d'en dessous, rien n'y a été reçu ; une version d'avant dit la seconde où elle s'est
    -- arrêtée, et ce que nous y avons reçu y est compté ; si ses dernières lignes ne nous sont pas
    -- arrivées, rien n'y est compté, elles reviendront)
    local below = N36(lastT)
    local edge = (below and req.lowest == below and req.edge) or {}
    -- (la vérification s'arrête sous la plus ancienne ligne à vérifier)
    if s.recheck and status ~= "all" then
        local reached = N36(lastT)
        if reached and reached < s.floor then status = "all" end
    end
    s.roundLowest = req.lowest or s.roundLowest
    -- Après le tour d'un témoin, nos lectures reprennent et relisent des actions anciennes :
    -- elles ne reconnaissent que les lignes déjà rangées. Rien ne doit donc rester en attente.
    local got = (s.got or 0) + H.Resolve(guild, s, req.claims, status == "all" or req.holdAll == true)
    s.rounds = (s.rounds or 0) + 1
    Release(true)
    -- les lignes des fins de séquence reçues viennent d'arriver : chacune retrouve la sienne
    GBW.LinkAll(guild)
    req = nil
    if status == "all" and s.recheck then
        -- Ce que cet officier a pu confirmer. S'il reste des lignes relayées, un autre officier est
        -- demandé ; celui-ci est mis de côté une semaine s'il n'a rien confirmé (son archive est
        -- peut-être relayée elle aussi) ; après STALLS essais sans progrès, une semaine de pause.
        local hs = guild.hist
        hs.recheck = nil
        checkFails = 0
        s.srv = s.srv or {}
        s.srv[from] = true
        local left = Unsure(guild, 0)
        if left == 0 then
            hs.stalls, hs.tried, hs.checkedAt = nil, nil, GetServerTime()
        elseif left < (s.n0 or left) then
            hs.stalls = 0                    -- du progrès : on continue, avec lui ou un autre
            CheckLater(NEXT_ROUND)
        else
            -- rien de confirmé : ceux qui ont servi cette vérification sont mis de côté
            hs.tried = hs.tried or {}
            for who in pairs(s.srv) do hs.tried[who] = GetServerTime() end
            hs.stalls = (hs.stalls or 0) + 1
            if hs.stalls >= STALLS then
                -- (ce qui reste, personne ne l'a : on n'y revient que si d'autres lignes relayées entrent)
                hs.stalls, hs.checkedAt = 0, GetServerTime()
            else
                CheckLater(NEXT_ROUND)
            end
        end
    elseif status == "all" then
        settled, busyTries = true, 0
        guild.hist.synced = s.start - 120
        guild.hist.series = nil              -- la série est finie : ses mémoires aussi
        if got >= 20 then
            GBW.Print(ns.Tf("%s lignes d'historique reçues de %s. Tape |cffffff00/gbw|r pour les voir.", GBW.Num(got), GBW.Short(from)))
        end
        CheckStart()                         -- puis la vérification, s'il y a de quoi
    elseif s.recheck then
        s.srv = s.srv or {}
        s.srv[from] = true
        if below then Resume(s, below, from, edge) end
        CheckLater(NEXT_ROUND)
    else
        if below then Resume(s, below, from, edge) end
        s.got = got
        Wake(NEXT_ROUND)
    end
end

-- ---------------------------------------------------------------------------
-- Envoyer à un autre ce qui lui manque
-- ---------------------------------------------------------------------------
function H.OnAsk(sender, f)
    -- l'historique ne va qu'à qui voit l'addon (un membre resté sur une version d'avant demande encore)
    if not GBW.CanSee(sender) then return end
    -- (celui que nous servons redemande : il a laissé notre envoi, un /reload, une coupure ; ce qui
    -- part encore vers lui est perdu, et il nous attendrait pour garder le même officier)
    if serving and serving.to == sender and serving.id ~= f[2] then H.StopServing() end
    local trusted = GBW.IsTrusted(GBW.Me())
    if not trusted and f[7] ~= "1" then return end              -- les officiers d'abord
    if trusted and not settled then return end                  -- notre propre rattrapage n'est pas fini
    -- (en instance, on n'envoie rien, voir H.Serve : ni offre ni « occupé », comme parti ; sinon,
    -- libéré à chaque redemande de celui qu'on servait, on était repris en boucle sans rien envoyer)
    if IsInInstance and IsInInstance() then return end
    local guild = GBW:GetGuild()
    if not guild or not guild.E or #guild.E.t == 0 then return end
    if not trusted and (#guild.E.t < WITNESS_MIN or GetTime() - lastWitnessOffer < WITNESS_GAP) then return end
    local since, older, below, skip = N36(f[3]), N36(f[4]), N36(f[5]), N36(f[6]) or 0
    if not since or not older or not below or not f[2] then return end
    local E = guild.E
    if (E.maxAt or 0) <= since and E.t[1] >= older then return end    -- rien à lui donner
    for who, q in pairs(asked) do
        if GetTime() - q.at > 120 then asked[who] = nil end
    end
    asked[sender] = { id = f[2], since = since, older = older, below = below, skip = skip, at = GetTime(),
        rounds = f[10] == "r" }
    if serving then
        -- occupé à servir un autre : on le dit, pour que celui-ci réessaie bientôt au lieu de
        -- prendre pour source un officier qui n'a pas tout. r : il peut nous attendre, même quand
        -- celui qu'on sert reçoit tout en un seul tour (une version d'avant, le temps que tous
        -- passent à la 2.19.2) : une attente d'une heure au plus, plutôt qu'un autre officier au
        -- milieu de sa série, qui peut perdre des lignes pour de bon (voir H.Choose)
        if trusted then Send("B\t" .. f[2] .. "\tr", "WHISPER", sender) end
        return
    end
    if not trusted then lastWitnessOffer = GetTime() end
    -- une courte attente au hasard, pour que tous ne répondent pas à la même seconde
    -- (une vérification : on dit combien de nos lignes sont vérifiées, le demandeur prend le meilleur)
    local size = #E.t
    if f[8] == "c" then
        local floor = N36(f[9]) or 0
        size = 0
        for i = 1, #E.t do
            if E.v[i] == 2 and E.t[i] >= floor and E.t[i] <= below then size = size + 1 end
        end
        if size == 0 or not trusted then asked[sender] = nil; return end
        asked[sender].check, asked[sender].floor = true, floor
    end
    C_Timer.After(trusted and math.random() * 2 or 1 + math.random() * 3, function()
        if not asked[sender] or asked[sender].id ~= f[2] then return end
        if serving then
            -- (un autre nous a pris entre-temps : on le dit, comme plus haut, sinon celui-ci nous
            -- croirait partis et prendrait un autre officier au milieu de sa série, voir H.Choose)
            if trusted then Send("B\t" .. f[2] .. "\tr", "WHISPER", sender) end
            return
        end
        Send("O\t" .. f[2] .. "\t" .. B36(size), "WHISPER", sender)
    end)
end

function H.OnAccept(sender, f)
    local q = asked[sender]
    local guild = GBW:GetGuild()
    -- (entré en instance depuis notre offre : on n'enverrait rien, voir H.Serve, il en prend un autre)
    if not q or q.id ~= f[2] or serving or not guild or (IsInInstance and IsInInstance()) then
        Send("X\t" .. tostring(f[2] or ""), "WHISPER", sender)
        return
    end
    asked[sender] = nil
    local s = { to = sender, id = q.id, since = q.since, older = q.older, below = q.below, guild = guild,
        -- (des tours seulement d'un officier, et pour qui le compte comme tel (r dans A) : lui dit
        -- « occupé », celui qui reçoit peut l'attendre ; un témoin, qui ne le dit pas, ou un officier
        -- que l'autre prend pour un témoin (rangs de confiance différents), envoie tout en un seul tour)
        check = q.check, floor = q.floor, rounds = q.rounds and f[3] == "r" and GBW.IsTrusted(GBW.Me()),
        skip = q.skip, skipped = 0, tie = 0, cursor = #guild.E.t, sent = 0, fails = 0, names = {}, no = 0,
        -- (la place de l'envoi, dès maintenant : les noms d'onglets et les fins de séquence partent
        -- d'abord, pendant des dizaines de secondes où l'archive bouge déjà ; voir H.Next)
        at = guild.E.t[#guild.E.t], done = {} }
    -- (chaque message de l'envoi porte son numéro, à la fin : arrivé deux fois, il n'est lu qu'une fois)
    local function numbered(msg)
        s.no = s.no + 1
        return msg .. "\t" .. B36(s.no)
    end
    for tab, name in pairs(guild.tabNames) do s.names[#s.names + 1] = "N\t" .. q.id .. "\t" .. tab .. "\t" .. name end
    if GBW.IsTrusted(GBW.Me()) then      -- les séquences ne servent qu'à ceux qui nous font confiance
        local buckets = {}
        for bucket in pairs(guild.seq) do buckets[#buckets + 1] = bucket end
        table.sort(buckets)                 -- (toujours dans le même ordre)
        for _, bucket in ipairs(buckets) do
            local tail = GBW.SeqTail(guild, bucket, SEED_LINES)
            local parts, size = {}, 0
            local function flush(last)
                s.names[#s.names + 1] = numbered("S\t" .. q.id .. "\t" .. bucket .. "\t" .. (last and "1" or "0") .. "\t" .. table.concat(parts, "^"))
                parts, size = {}, 0
            end
            for k, el in ipairs(tail) do
                -- (l'heure de la ligne d'archive que l'élément tient : celui qui reçoit la reconnaît
                -- à la seconde près quand elle lui arrive par l'historique)
                -- (seulement si cette heure est bien celle de l'action : à plus d'une heure de la
                -- lecture, la ligne tient par erreur celle d'une action identique, et une seule
                -- heure fausse empêcherait toute la fin de séquence de se recoller chez l'autre)
                local at = el.et
                if not at or math.abs(at - el.t) > GBW.TOL then at = el.t end
                local item = B36(at) .. "~" .. B36(el.o or 0) .. "~" .. el.sig:gsub("|", "~")
                if size + #item + 1 > MAX_PAYLOAD - #bucket - 4 then flush(false) end
                parts[#parts + 1] = item
                size = size + #item + 1
                if k == #tail then flush(true) end
            end
        end
    end
    serving = s
    s.ticker = C_Timer.NewTicker(SEND_EVERY, H.Serve)
end

-- le jeu dit que ce joueur est introuvable : ce qu'on échangeait avec lui s'arrête
function H.Unreachable(name)
    if serving and GBW.BaseName(serving.to) == name then H.StopServing() end
    if req and req.from and GBW.BaseName(req.from) == name then H.Cut() end
end

function H.StopServing()
    if serving and serving.ticker then serving.ticker:Cancel() end
    serving = nil
end

-- la ligne d'heure t et de numéro u vient d'être vue par cet envoi (envoyée, ou pas à envoyer)
function H.Seen(s, t, u)
    if s.at ~= t then s.at, s.done = t, {} end
    s.done[u] = true
end

-- prépare le prochain message ; le second résultat dit si c'est le dernier
function H.Next(s)
    if #s.names > 0 then return table.remove(s.names, 1), false end
    local E = s.guild.E
    local T, AT, V, U = E.t, E.at, E.v, E.u
    -- Notre place dans l'archive : l'heure de la dernière ligne vue (s.at) et les numéros des lignes
    -- de cette seconde déjà vues (s.done), jamais une position. L'archive bouge pendant l'envoi,
    -- qui dure des minutes : une ligne qui entre plus bas décalait la position (une ligne sautée),
    -- des lignes retirées par le nettoyage (Reconcile) la décalaient dans l'autre sens (les
    -- dernières lignes renvoyées, que l'autre prenait pour de nouvelles actions).
    if s.at then s.cursor = GBW.UpperBound(T, s.at) - 1 end
    if s.cursor > #T then s.cursor = #T end
    local parts, size, scanned = {}, 0, 0
    while s.cursor >= 1 and scanned < SCAN_BUDGET do
        local i = s.cursor
        local t = T[i]
        -- (une vérification : seulement nos lignes vérifiées, jusqu'à la plus ancienne demandée)
        if s.check and t < s.floor then s.cursor = 0; break end
        if t == s.at and s.done[U[i]] then
            s.cursor = i - 1                                       -- déjà vue : on passe
        elseif t <= s.below and V[i] ~= -1 and (AT[i] > s.since or t < s.older) and (not s.check or V[i] == 2) then
            if t == s.below and s.skipped < s.skip then
                -- déjà reçue au tour d'avant (une ligne trop longue pour partir n'y était pas : pas comptée)
                if #Encode(E, i) + 1 <= MAX_PAYLOAD - 8 then s.skipped = s.skipped + 1 end
                s.cursor = i - 1
                H.Seen(s, t, U[i])
            else
                -- (le tour s'arrête passé ROUND_LINES lignes, entre deux secondes : la seconde en cours
                -- part en entier, le message suivant dit « more », et le tour suivant repart sous elle,
                -- sans rien à sauter ni à reconnaître. Seulement pour qui garde le même officier d'un
                -- tour à l'autre (r, voir H.Choose) : une version d'avant, qui en changerait, reçoit
                -- tout en un seul tour. Jusqu'à la 2.19.1, la limite n'était regardée qu'après une
                -- ligne prise : passée, chaque message n'emportait plus qu'une ligne, toutes les 1,2 s,
                -- des heures pour une grosse archive, en un seul tour en pratique)
                if s.rounds and s.sent >= ROUND_LINES and t ~= s.lastT then
                    s.full = true
                    break
                end
                local line = Encode(E, i)
                if size > 0 and size + #line + 1 > MAX_PAYLOAD - 8 then break end      -- (8 : le numéro du message)
                if #line + 1 <= MAX_PAYLOAD - 8 then
                    parts[#parts + 1] = line
                    size = size + #line + 1
                    if t == s.lastT then s.tie = s.tie + 1 else s.tie = 1 end
                    s.sent, s.lastT = s.sent + 1, t
                end                          -- (une ligne plus longue qu'un message ne part pas : elle bloquait tout l'envoi)
                s.cursor = i - 1
                H.Seen(s, t, U[i])
            end
        else
            s.cursor = i - 1
            H.Seen(s, t, U[i])
        end
        scanned = scanned + 1
    end
    if #parts > 0 then
        s.no = (s.no or 0) + 1
        return "L\t" .. s.id .. "\t" .. table.concat(parts, "^") .. "\t" .. B36(s.no), false
    end
    if s.cursor < 1 then
        return "E\t" .. s.id .. "\tall\t" .. B36(s.lastT or s.below) .. "\t" .. B36(s.lastT and s.tie or 0), true
    end
    if s.full then
        -- (tout est parti jusqu'à la seconde s.lastT comprise : le tour suivant demande ce qui est
        -- en dessous, une version d'avant comme la nôtre)
        return "E\t" .. s.id .. "\tmore\t" .. B36(s.lastT - 1) .. "\t0", true
    end
    return nil, false                     -- la recherche continue au prochain tour
end

function H.Serve()
    local s = serving
    if not s then return end
    if GBW.SyncBusy() then return end                      -- la synchro en direct passe d'abord
    if IsInInstance and IsInInstance() then return end
    if not s.msg then s.msg, s.final = H.Next(s) end
    if not s.msg then return end
    local ok, res = Send(s.msg, "WHISPER", s.to)
    if ok then
        s.msg, s.fails = nil, 0
        if s.final then H.StopServing() end
    elseif not GBW.Throttled(res) then
        s.fails = s.fails + 1
        if s.fails >= 20 then H.StopServing() end
    end
end

-- ---------------------------------------------------------------------------
-- Messages reçus
-- ---------------------------------------------------------------------------
function H.OnMessage(text, channel, sender)
    GBW.noOutbox = nil
    if not sender or sender == GBW.Me() or type(text) ~= "string" then return end
    local f = Split(text, "\t")
    local kind = f[1]
    if kind == "Q" then
        if channel == "GUILD" then H.OnAsk(sender, f) end
        return
    end
    if channel ~= "WHISPER" then return end
    if kind == "A" then
        H.OnAccept(sender, f)
    elseif kind == "B" then
        if req and not req.from and f[2] == req.id and GBW.IsTrusted(sender) then
            req.busy = true
            req.busyFrom = req.busyFrom or {}
            req.busyFrom[sender] = f[3] == "r"
        end
    elseif kind == "O" then
        if req and not req.from and f[2] == req.id then
            local trusted = GBW.IsTrusted(sender)
            local check = req.series.recheck
            local tried = check and req.guild.hist.tried
            local vers = req.guild.vers and req.guild.vers[sender]
            if tried and tried[sender] and GetServerTime() - tried[sender] < TRIED_FOR then
                -- (il n'a rien pu confirmer il y a moins d'une semaine)
            elseif check and (not vers or vers == "old") then
                -- (une vérification ne se demande qu'à un addon qui a dit sa version : 2.5.2 ou plus)
            elseif trusted or req.phase == 1 then
                req.offers[sender] = { n = N36(f[3]) or 0, trusted = trusted, rank = GBW.RankOf(sender) or 99 }
            end
        end
    elseif req and req.from == sender and f[2] == req.id then
        req.last = GetTime()
        -- (depuis la 2.9.1 les lignes et les fins de séquence portent le numéro de leur message :
        -- un message arrivé deux fois, ou revenu en arrière, n'est lu qu'une fois)
        local no = (kind == "L" and N36(f[4] or "")) or (kind == "S" and N36(f[6] or "")) or nil
        if no then
            if req.no and no <= req.no then
                H.count.twice = H.count.twice + 1
                return
            end
            req.no = no
        end
        if kind == "L" and f[3] then
            Release()
            H.OnLines(f[3])
        elseif kind == "S" and f[3] and f[5] then
            H.OnSeed(f[3], f[4] == "1", f[5])
        elseif kind == "N" then
            local tab = tonumber(f[3])
            if tab and f[4] and f[4] ~= "" and not req.guild.tabNames[tab] then req.guild.tabNames[tab] = f[4] end
        elseif kind == "E" then
            Release()
            H.OnEnd(f[3], f[4])
        elseif kind == "X" then
            H.Cut()
        end
    end
end

-- l'état de l'historique, dans la langue choisie (/gbw status : « Historique : ... »)
function H.Status()
    if req and req.from then return ns.Tf("historique en cours de réception de %s", GBW.Short(req.from)) end
    if serving then return ns.Tf("envoi de l'historique à %s", GBW.Short(serving.to)) end
    local guild = GBW:GetGuild()
    if guild and guild.hist.synced then return ns.Tf("historique à jour depuis le %s", ns.W.Date("%d/%m %H:%M", guild.hist.synced)) end
    return ns.Tr("historique pas encore reçu")
end

-- ---------------------------------------------------------------------------
-- L'anglais des textes de ce fichier
-- ---------------------------------------------------------------------------
ns.AddEN({
    ["%s lignes d'historique reçues de %s. Tape |cffffff00/gbw|r pour les voir."] =
        "%s history entries received from %s. Type |cffffff00/gbw|r to see them.",
    -- H.Status, après « Historique : »
    ["historique en cours de réception de %s"] = "receiving from %s",
    ["envoi de l'historique à %s"] = "sending to %s",
    ["historique à jour depuis le %s"] = "up to date since %s",
    ["historique pas encore reçu"] = "not received yet",
})
