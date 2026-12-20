-- Guild Bank Watch - Loterie : le jackpot (2.8.0, demandé par le chef de guilde)
--
-- Celui qui lance (le chef ou un officier, devant la banque) choisit la durée, ce que vaut un ticket,
-- ce que reçoit le gagnant (tout le pot ou une partie), les annonces dans la guilde, et s'il compte
-- aussi les retraits des 24 h d'avant. Pendant le jackpot, chaque don d'or lu à la banque donne des
-- tickets : ce que chacun laisse, ses dons moins ses retraits. À la fin du temps, ou quand il arrête,
-- un gagnant est tiré au sort selon les tickets, une seule fois, et le tirage part aux autres officiers.
-- Il s'ouvre une fois le journal de l'or relu après le clic : rien de ce qui s'est passé avant ne compte.
-- Le jackpot tourne en fond, fenêtre de l'addon fermée ou non. La banque fermée, il se met en pause ;
-- les dons faits entre-temps comptent à la réouverture, sauf après 10 minutes.
-- Ce que l'addon dit des retraits n'est que ce que le journal de la banque montre : jamais une
-- accusation. L'or, celui qui tire le remet lui-même au gagnant.
-- Les tirages de la loterie d'avant (2.6.0 à 2.7.0) restent dans les tirages passés.
-- 2.11.0 : la durée en minutes, de 1 à 9 999 ; une validation au lancement, qui rappelle de garder la
-- banque ouverte ; - et + de chaque côté du chrono, pour celui qui l'a lancé, pendant que le temps court
-- (une minute, Maj : cinq ; jamais sous une minute ; annoncé 3 s après le dernier clic) ; l'attente
-- du tirage dite comme telle. Un officier resté en 2.10 ne garde pas un tirage d'une autre durée que
-- 1, 2, 5 ou 10 minutes : tous doivent passer en 2.11.

-- 2.13.0 : en français ou en anglais, changé en jeu. Chaque texte est une clé française (ns.Tr) ;
-- les annonces partent dans la langue de qui les envoie ; les messages entre officiers n'ont aucun
-- texte (des codes et des nombres), chacun écrit les phrases dans sa langue.

local ADDON, ns = ...
local GBW, W, T, UI = ns.GBW, ns.W, ns.T, ns.UI
local C, F = W.C, W.F
local Tr, Tf = ns.Tr, ns.Tf
local L = { mode = "now" }
ns.L = L
UI.V.lottery = L

L.KEEP = 60               -- tirages gardés au plus
L.SHARE_ALL = 12          -- tirages envoyés à un officier qu'on entend (sans leurs participants)
L.EXACT_MAX = 60          -- (tirages d'avant) au-delà, la chance de chacun avec 3 gagnants est approchée
L.MSG_MAX = 240           -- octets au plus par message (le jeu refuse au-delà de 255)
L.PAUSE_MAX = 600         -- une pause plus longue : les dons faits pendant elle ne comptent pas
L.LOOK = 23 * 3600        -- « les 24 h d'avant » : une heure de marge, le journal arrondit à l'heure
L.FINAL_WAIT = 30         -- les dernières lectures de l'or attendues au plus, en secondes
L.SKIP_WAIT = 40          -- la reprise après une longue pause : ses lectures attendues au plus
L.POLL = 3                -- le journal de l'or relu pendant le jackpot, en secondes
L.DUR_MAX = 9999 * 60    -- la durée la plus longue, en secondes (9 999 minutes)
L.STEP, L.STEP_BIG = 60, 300   -- ce qu'ajoute ou retire un clic sur - ou +, et un Maj+clic
L.MIN_LEFT = 60          -- le temps ne descend pas sous une minute par -
L.MOVED_WAIT = 3         -- le temps ajouté ou retiré est annoncé 3 s après le dernier clic
L.MOVED_STALE = 60       -- au-delà (une reconnexion bien plus tard), il n'est plus annoncé
L.ver = 0                 -- change à chaque tirage reçu ou changé
L.JDEFAULT = { dur = 120, price = 1, all = true, part = 50, announce = true, look24 = false }

-- ---------------------------------------------------------------------------
-- Les données
-- ---------------------------------------------------------------------------
function L.Data(guild)
    local d = guild.lottery
    if not d then d = {}; guild.lottery = d end
    d.draws = d.draws or {}
    d.book = d.book or {}               -- (3.1.0) le registre du total des loteries, L.Book
    d.rules, d.out = nil, nil            -- (les règles de la loterie d'avant, qui n'existe plus)
    d.jrules = d.jrules or {}
    for k, v in pairs(L.JDEFAULT) do if d.jrules[k] == nil then d.jrules[k] = v end end
    return d
end

local function Copy(t)
    local o = {}
    for k, v in pairs(t) do o[k] = v end
    return o
end
L.Copy = Copy

-- une somme lisible sans icônes (le chat, les phrases) : « 467 po », « 233 po 50 pa », « 75 pa »
-- (en anglais « 467g », « 233g 50s », « 75s »)
function L.Po(c)
    c = math.floor((c or 0) + 0.5)
    local g, s = math.floor(c / 10000), math.floor((c % 10000) / 100)
    if g > 0 then
        if s > 0 then return Tf("%s po %s pa", W.Group(g), s) end
        return Tf("%s po", W.Group(g))
    end
    if s > 0 then return Tf("%s pa", s) end
    return Tf("%s pc", c % 100)
end

-- une somme du jackpot en po entières (en anglais « 467g ») : seules les po de chacun comptent, pour ses
-- tickets comme pour le pot ; ses pa restent dans la banque et ne sont pas montrées
function L.Gold(c) return Tf("%s po", W.Group(math.floor((c or 0) / 10000))) end

-- (3.3.1) le nombre d'un pourcentage (v : 12 pour 12 %), avec un point : une décimale ; sous 0,95, autant qu'il
-- faut pour en voir le premier chiffre (« 0.02 » pour 1 ticket sur 5 000, « 0.0003 » sur un énorme jackpot), 6 au
-- plus, sans zéro inutile au bout : une chance n'est jamais montrée à 0 (« 0,0 % » se lisait comme aucune chance) ;
-- ni à 100 quand d'autres en ont une (99,997 donne « 99.9 »)
function L.PctDigits(v)
    v = v or 0
    if v >= 99.95 and v < 100 then return "99.9" end
    if v <= 0 or v >= 0.95 then return string.format("%.1f", math.floor(v * 10 + 0.5) / 10) end
    local d = 1
    while d < 6 and math.floor(v * 10 ^ d) < 1 do d = d + 1 end
    -- (arrondi avant l'écriture, comme au-dessus : le même chiffre sur chaque PC, quelle que soit sa façon d'arrondir)
    local s = string.format("%." .. d .. "f", math.floor(v * 10 ^ d + 0.5) / 10 ^ d)
    if d > 1 then s = s:gsub("0+$", "") end
    return s
end
-- « 12,0 % », « 0,02 % » (en anglais « 12.0% », « 0.02% »)
local function Pct(c)
    local s = L.PctDigits((c or 0) * 100)
    if ns.Lang() == "en" then return s .. "%" end
    return (s:gsub("%.", ",")) .. " %"
end
L.Pct = Pct

local function Base(key) return (GBW.BaseName(key or "?")) end
local function DrawId(t, by) return tostring(t) .. "." .. Base(by):gsub("[^%w]", ""):sub(1, 16) end
local function Say(text) if SendChatMessage then SendChatMessage(text, "GUILD") end end

-- le jackpot en cours sur ce PC (le compte est commun : il peut être celui d'un autre personnage)
function L.Live(guild) return guild and guild.lottery and guild.lottery.live or nil end
local function Mine(live) return live ~= nil and live.by == GBW.Me() end
L.Mine = Mine

-- ---------------------------------------------------------------------------
-- Les mots du jackpot
-- ---------------------------------------------------------------------------
-- Tout est écrit au moment de le montrer ou de le dire, dans la langue choisie : une phrase, une clé.
-- (à la minute la plus proche : une durée changée en cours de route peut tomber entre deux) ; short : en
-- court, « 1 min », « 30 min », « 1 h 30 »
local function Minutes(dur, short)
    local m = math.max(1, math.floor((dur or 60) / 60 + 0.5))
    if m < 60 then
        if short then return Tf("%s min", m) end
        return W.Plural(m, "minute", "minutes")
    end
    local h, r = math.floor(m / 60), m % 60
    if r > 0 then return Tf("%s h %02d", h, r) end
    return Tf("%s h", h)
end
L.Minutes = Minutes
function L.ShortDur(dur) return Minutes(dur, true) end

-- un temps ajouté, retiré ou qui reste : en secondes sous la minute, sinon en minutes arrondies
function L.Span(s)
    s = math.floor((s or 0) + 0.5)
    if s < 60 then return W.Plural(s, "seconde", "secondes") end
    return Minutes(math.floor(s / 60 + 0.5) * 60)
end

-- le temps ajouté ou retiré pendant le jackpot, dit à la guilde
function L.MovedText(moved, left, paused)
    local key
    if moved > 0 then key = paused and "Jackpot : %s de plus ! Il reste %s." or "Jackpot : %s de plus ! Fin dans %s."
    else key = paused and "Jackpot : %s de moins. Il reste %s." or "Jackpot : %s de moins. Fin dans %s." end
    return Tf(key, L.Span(math.abs(moved)), L.Span(left))
end

function L.PriceText(price)
    price = price or 1
    if price == 1 then return Tr("1 ticket par po donné") end
    return Tf("1 ticket tous les %s po donnés", W.Group(price))
end

-- les règles en une phrase : les tirages passés (Jackpot de 5 minutes, ...) ; panel : le résumé du
-- panneau de départ (Le jackpot : 5 min, ...). Tout le pot ou une partie, annoncé ou non.
local SENTENCE = {
    { "Jackpot de %s, %s, tout le pot au gagnant, annoncé dans la guilde.",
      "Jackpot de %s, %s, tout le pot au gagnant, sans annonce.",
      "Jackpot de %s, %s, %s %% du pot au gagnant, annoncé dans la guilde.",
      "Jackpot de %s, %s, %s %% du pot au gagnant, sans annonce." },
    { "Le jackpot : %s, %s, tout le pot au gagnant, annoncé dans la guilde.",
      "Le jackpot : %s, %s, tout le pot au gagnant, sans annonce.",
      "Le jackpot : %s, %s, %s %% du pot au gagnant, annoncé dans la guilde.",
      "Le jackpot : %s, %s, %s %% du pot au gagnant, sans annonce." },
}
function L.JSentence(r, panel)
    local key = SENTENCE[panel and 2 or 1][(r.all and 1 or 3) + (r.announce and 0 or 1)]
    return Tf(key, Minutes(r.dur, panel), L.PriceText(r.price), r.part or 100)
end

-- ce que lit la guilde, si les annonces sont cochées
function L.Opening(r)
    if r.all then
        return Tf("Jackpot ouvert pour %s ! Donnez de l'or à la banque de guilde : %s po = 1 ticket. Le gagnant remporte tout le pot. Les retraits sont déduits.",
            Minutes(r.dur), W.Group(r.price or 1))
    end
    return Tf("Jackpot ouvert pour %s ! Donnez de l'or à la banque de guilde : %s po = 1 ticket. Le gagnant remporte %s %% du pot. Les retraits sont déduits.",
        Minutes(r.dur), W.Group(r.price or 1), r.part or 100)
end
function L.LastMinute(pot) return Tf("Jackpot : plus qu'une minute ! Le pot est à %s.", L.Gold(pot)) end
-- (des clés : chacune est traduite au moment d'être dite ou montrée, Tr(L.TEN))
L.TEN = "Jackpot : 10 secondes !"
L.NOBODY = "Jackpot terminé : personne n'a donné."
L.NO_TICKET = "Jackpot terminé : personne n'a donné assez pour un ticket."
L.NO_LOT = "Jackpot terminé : le pot est trop petit pour faire un lot."
L.CANCELLED = "Jackpot annulé."
-- le gagnant, dit à la guilde : son nom, son lot, ses tickets (tk, rien s'il n'est pas connu) sur tous
local function EndText(name, prize, tk, total)
    if not tk or tk <= 0 then return Tf("Jackpot terminé ! %s gagne %s.", name, L.Po(prize)) end
    return Tf(W.One(tk) and "Jackpot terminé ! %s gagne %s avec %s ticket sur %s."
        or "Jackpot terminé ! %s gagne %s avec %s tickets sur %s.", name, L.Po(prize), W.Group(tk), W.Group(total))
end
function L.Ending(dr)
    local w = dr.winners[1]
    local tk
    for _, p in ipairs(dr.players or {}) do if p.key == w.key then tk = p.tickets end end
    return EndText(GBW.Short(w.key), w.prize, tk, dr.tickets)
end

-- ce que le journal a montré des retraits, en phrases ; des faits, jamais un jugement
local FLAG_TEXT = {
    g = "Le journal de l'or a pu perdre des lignes pendant le jackpot : un don ou un retrait a pu ne pas compter.",
    n = "Les retraits des 24 h d'avant n'ont pas été comptés : à l'ouverture, le journal de l'or (ses 25 dernières lignes) ne remontait pas à 24 h.",
    l = "La banque est restée fermée plus de 10 minutes : des dons faits juste avant, pendant ou juste après n'ont pas compté.",
    u = "Un don ou un retrait dont le jeu n'a pas donné le nom ne compte pas.",
    f = "La fin n'a pas pu être lue sûrement : un don ou un retrait des dernières secondes a pu ne pas compter.",
}
function L.FlagText(f)
    local name = f.key and GBW.Short(f.key) or ""
    if f.k == "w" then
        local left = math.max(0, f.a - f.b)
        if left >= 10000 then
            return Tf("%s : %s donnés, %s retirés depuis le lancement. Seuls les %s laissés comptent.",
                name, L.Po(f.a), L.Po(f.b), L.Gold(left))
        end
        return Tf("%s : %s donnés, %s retirés depuis le lancement : aucun ticket.", name, L.Po(f.a), L.Po(f.b))
    elseif f.k == "p" then
        local left = math.max(0, f.b - f.b % 10000 - f.a)
        if left >= 10000 then
            return Tf("%s : %s retirés de plus que donnés dans les 24 h d'avant. Seuls %s comptent sur ses %s.",
                name, L.Po(f.a), L.Gold(left), L.Po(f.b))
        end
        return Tf("%s : %s retirés de plus que donnés dans les 24 h d'avant : aucun ticket pour ses %s.",
            name, L.Po(f.a), L.Po(f.b))
    elseif f.k == "a" then
        if (f.b or 0) > 0 then return Tf("Depuis le tirage, %s a retiré %s (le lot était de %s).", name, L.Po(f.a), L.Po(f.b)) end
        return Tf("Depuis le tirage, %s a retiré %s.", name, L.Po(f.a))
    end
    return FLAG_TEXT[f.k] and Tr(FLAG_TEXT[f.k]) or ""
end

-- ---------------------------------------------------------------------------
-- Le compte : qui a donné quoi pendant le jackpot
-- ---------------------------------------------------------------------------
-- Ce que chacun a retiré de plus qu'il n'a donné dans les 24 h avant l'ouverture, lu dans la lecture
-- d'ouverture elle-même (base), telle que le serveur l'a donnée : seulement si elle montre ces 24 h en
-- entier (le journal n'est pas plein, ou sa plus vieille ligne a 24 h ou plus) ; sinon rien n'est
-- compté (second résultat : false, et c'est dit). Pas l'archive : elle peut avoir perdu un don sans le
-- savoir (un trou que personne n'a vu, une suite de lignes identiques). Un don sans nom est déduit de
-- chacun ; le lot d'un tirage de ces 24 h, de qui l'a tiré et de qui l'a gagné (il a été repris pour être
-- remis). Jamais plus que la vérité.
function L.Pre(guild, now, base)
    if not base or (#base >= math.max(GuildBankWatchDB.maxLog or 25, 25) and base[1].o < 24) then return {}, false end
    local net, anyone, unknown = {}, 0, GBW.UNKNOWN
    for _, x in ipairs(base) do
        if x.o <= 23 and (x.t == "withdraw" or x.t == "deposit") then
            if x.w == "" or x.w == unknown then
                if x.t == "deposit" then anyone = anyone + x.a end
            else
                local k = GBW.Key(x.w)
                net[k] = (net[k] or 0) + ((x.t == "withdraw") and x.a or -x.a)
            end
        end
    end
    for _, dr in ipairs(guild.lottery and guild.lottery.draws or {}) do
        if dr.state ~= "x" and dr.t and dr.t >= now - 86400 - 3600 and dr.t <= now and dr.winners[1] then
            local lot = dr.winners[1].prize or dr.each or 0
            if dr.by then net[dr.by] = (net[dr.by] or 0) - lot end
            local w = dr.winners[1].key
            if w and w ~= dr.by then net[w] = (net[w] or 0) - lot end
        end
    end
    local pre = {}
    for k, v in pairs(net) do if v - anyone > 0 then pre[k] = v - anyone end end
    return pre, true
end

-- Ce que donnent les dons du jackpot : chacun ses dons, ses retraits, ce qu'il laisse (le pot), ses
-- tickets (ce qu'il laisse, moins ses retraits des 24 h d'avant si la case est cochée). Seuls ceux qui
-- ont donné jouent : un retrait seul n'est pas une participation.
function L.Tally(live)
    local by, order = {}, {}
    for _, e in ipairs(live.ev or {}) do
        local p = by[e.k]
        if not p then p = { key = e.k, give = 0, take = 0, seq = #order + 1 }; by[e.k] = p; order[#order + 1] = p end
        if e.w then p.take = p.take + e.a else p.give = p.give + e.a end
    end
    local price = math.max(1, live.price or 1) * 10000
    local list, pot, tickets, n = {}, 0, 0, 0
    for _, p in ipairs(order) do
        if p.give > 0 then
            p.net = math.max(0, p.give - p.take)
            p.pre = (live.look24 and live.pre and live.pre[p.key]) or 0
            p.counted = math.max(0, p.net - p.net % 10000 - p.pre)
            p.tickets = math.floor(p.counted / price)
            pot = pot + p.net - p.net % 10000                -- (ses po entières)
            tickets = tickets + p.tickets
            if p.tickets > 0 then n = n + 1 end
            list[#list + 1] = p
        end
    end
    table.sort(list, function(a, b)
        if a.tickets ~= b.tickets then return a.tickets > b.tickets end
        if a.net ~= b.net then return a.net > b.net end
        return a.seq < b.seq
    end)
    local each = live.all and pot or math.floor(pot * (live.part or 100) / 100)
    each = each - each % 10000                             -- en po entières (une part du pot peut en avoir)
    return { list = list, pot = pot, tickets = tickets, n = n, each = each }
end

-- les faits à dire : chaque participant qui a retiré pendant le jackpot ou dans les 24 h d'avant, et
-- ce que le journal n'a pas pu montrer
function L.Flags(res, live)
    local out = {}
    for _, p in ipairs(res.list) do
        if p.take > 0 then out[#out + 1] = { k = "w", key = p.key, a = p.give, b = p.take } end
        if p.pre > 0 and p.net > 0 then out[#out + 1] = { k = "p", key = p.key, a = p.pre, b = p.net } end
    end
    if live.look24 and live.nopre then out[#out + 1] = { k = "n" } end
    if live.gap then out[#out + 1] = { k = "g" } end
    if live.late then out[#out + 1] = { k = "l" } end
    if live.unknown then out[#out + 1] = { k = "u" } end
    if live.final then out[#out + 1] = { k = "f" } end
    return out
end

-- le gagnant, au hasard selon les tickets
function L.Pick(list, total)
    if total <= 0 then return nil end
    local r = math.random(1, total)
    for _, p in ipairs(list) do
        if p.tickets > 0 then
            r = r - p.tickets
            if r <= 0 then return p end
        end
    end
    return nil
end

-- ---------------------------------------------------------------------------
-- Le jackpot qui tourne : sa propre lecture du journal de l'or, lancer, la pause, la fin
-- ---------------------------------------------------------------------------
-- Le jackpot lit lui-même le journal de l'or à chaque réponse du serveur à nos demandes (Core,
-- OnLogUpdate) et la compare à la lecture d'avant : les lignes en plus sont les dons et les retraits
-- arrivés entre-temps. Il ne dépend ni de l'archive (qu'un autre officier a pu remplir avant nous) ni
-- des lectures qu'elle met en attente. Une réponse du serveur peut être prise pour la nôtre alors
-- qu'elle répond à une autre demande : on lit alors la copie que le jeu gardait. Chaque étape
-- (l'ouverture, la reprise après une longue pause, la fin) attend donc deux réponses à des demandes
-- faites après elle : la seconde montre sûrement le journal d'après.
local mark            -- GetTime() du dernier temps compté, banque ouverte (rien : à compter à la prochaine)
local ticker

-- le journal de l'or tel que le jeu le donne, du plus ancien au plus récent ; unsure : son sens n'est
-- pas encore connu (Core l'apprend) et toutes ses lignes sont dans la même heure
function L.ReadLog()
    local n = GetNumGuildBankMoneyTransactions and GetNumGuildBankMoneyTransactions() or 0
    local out = {}
    for i = 1, n do
        local ttype, who, amount, y, mo, d, h = GetGuildBankMoneyTransaction(i)
        if ttype then
            -- (il y a tant d'heures ; les mois de 30 jours et les années de 365, comme Core)
            out[#out + 1] = { t = ttype, w = who or "", a = amount or 0, api = i,
                o = (y or 0) * 8760 + (mo or 0) * 720 + (d or 0) * 24 + (h or 0) }
        end
    end
    -- le sens du journal, appris par Core ; sinon d'après les heures
    local order = GuildBankWatchDB.apiOrder
    if order == nil and #out > 1 and out[1].o ~= out[#out].o then order = (out[1].o > out[#out].o) and "asc" or "desc" end
    if order == "desc" then
        local r = {}
        for i = #out, 1, -1 do r[#r + 1] = out[i] end
        out = r
    end
    return out, order == nil and #out > 1
end

-- de combien l'âge d'une ligne déjà lue peut sembler bouger d'une lecture à l'autre : le jeu peut ne
-- donner qu'au jour près une ligne de plus d'un jour, et compter les mois autrement que nous ; une
-- ligne de moins d'un jour, à l'heure près
local function Slack(o)
    if o >= 600 then return 168 elseif o >= 24 then return 24 end
    return 0
end

-- la même ligne, lue deux fois : un nom pas encore chargé vaut n'importe quel nom ; elle a pu vieillir
-- d'autant d'heures que le temps passé entre les deux lectures (age), à la tolérance près
local function Same(p, q, age)
    local s = Slack(p.o)
    return p.t == q.t and p.a == q.a and (p.w == q.w or p.w == "" or q.w == "")
        and q.o >= p.o - ((p.o >= 600) and s or 0) and q.o <= p.o + age + s
end

-- de combien d'heures les lignes d'une lecture faite à cet instant ont pu vieillir depuis
local function Age(at) return math.max(1, math.ceil((GetServerTime() - (at or 0)) / 3600) + 1) end

-- Les lignes de N arrivées depuis P : N commence par la fin de P (le journal garde ses 25 dernières
-- lignes), le plus long recouvrement l'emporte, et une ligne arrivée depuis a au plus age heures. gap :
-- rien en commun dans un journal plein de lignes neuves, d'autres ont pu se perdre. P vide : les
-- lignes de N sont neuves si toutes sont récentes. nil : pas une vraie suite (la copie du jeu d'avant
-- sa réponse, vide après un /reload ; un journal qu'on ne sait pas suivre). age : voir Same.
function L.NewLines(P, N, age)
    if not P then return nil end
    age = age or 1
    local function recent(from)
        for i = from, #N do if N[i].o > age then return false end end
        return true
    end
    local function from(i)
        local new = {}
        for k = i, #N do new[#new + 1] = N[k] end
        return new
    end
    for m = math.min(#P, #N), 1, -1 do
        local ok = true
        for i = 1, m do
            if not Same(P[#P - m + i], N[i], age) then ok = false; break end
        end
        if ok and recent(m + 1) then return from(m + 1), false end
    end
    if #N == 0 then
        if #P == 0 then return {}, false end
        return nil
    end
    if not recent(1) then return nil end
    if #P == 0 then return from(1), false end
    if #N < math.max(GuildBankWatchDB.maxLog or 25, 25) then return nil end
    return from(1), true
end

-- Une réponse sûrement d'après le début de l'étape (stepAt) : aucune demande plus ancienne, d'un autre
-- (l'interface Blizzard) ou des nôtres restée sans réponse, ni aucune demande d'un onglet d'objets ne
-- peut encore arriver à sa place (Core).
-- (3.0) l'ouverture : nos propres demandes déjà parties gênent 2 s au lieu de 8 tant que le serveur
-- répond vite (Core, StrayBlocks)
local function Sure(live)
    return not (GBW.StrayBlocks and GBW.StrayBlocks(live.stepAt or 0, live.opening == true))
end

-- une étape attend des lectures sûres de l'or (l'ouverture, la fin, le suivi d'après le tirage) : Core
-- ne lit alors pas les onglets d'objets
function L.Busy()
    local live, t = L.Live(GBW:GetGuild()), GetTime()
    -- (une ouverture ou une attente du suivi qui dure : les onglets d'objets rendus à Core au bout d'une minute)
    if Mine(live) and ((live.opening and t - (live.stepAt or 0) < 60) or live.stop) then return true end
    -- (3.0) « Lancer le jackpot ? » à l'écran : les onglets d'objets attendent déjà (30 s au plus), pour
    -- qu'aucune relecture des onglets ne soit en cours au clic
    if not live and L.askAt and t - L.askAt < 30 and L.ask and L.ask:IsShown() then return true end
    return L.watch ~= nil and L.watch.after ~= nil and t - (L.watch.stepAt or 0) < 60
end

-- (une copie à garder : la sauvegarde ne doit pas tenir la table du moment)
local function Keep(N)
    local out = {}
    for i, x in ipairs(N) do out[i] = { t = x.t, w = x.w, a = x.a, o = x.o } end
    return out
end

-- peut-on lancer ? Non : la raison, à dire sur le bouton
function L.CanStart(guild)
    if L.Live(guild) then return false, nil end
    local other = L.Elsewhere()
    if other then return false, Tf("Un jackpot est en cours chez %s.", GBW.Short(other.by)) end
    if not GBW.IsBankOpen() then return false, Tr("Ouvre la banque de guilde pour lancer le jackpot.") end
    return true, nil
end

-- Lancer : le jackpot s'ouvre à la seconde réponse du serveur à des demandes faites après le clic
-- (voir plus haut) ; rien de ce qui s'est passé avant ne compte. L'annonce et le temps partent à
-- l'ouverture (3.0 : environ une seconde après le clic, voir Sure).
function L.Start(guild)
    if not L.CanStart(guild) then return end
    local d = L.Data(guild)
    local r, now, me = d.jrules, GetServerTime(), GBW.Me()
    for _, x in ipairs(d.draws) do if x.sayAt and x.by == me then L.SayEnd(x, true) end end   -- (le précédent d'abord)
    local live = { id = DrawId(now, me), by = me, start = now, dur = r.dur, price = r.price, all = r.all, part = r.part,
        announce = r.announce, look24 = r.look24, run = 0, ev = {}, seen = now,
        opening = true, after = GBW.moneyAsked or 0, reads = 0, stepAt = GetTime(), clicked = now }
    d.live = live
    L.session, mark, L.empty, L.askAt = live.id, nil, nil, nil
    L.Notice(live)
    L.Arm()
    if GBW.HoldTabs then GBW.HoldTabs() end
    L.polled = GetTime()
    if GBW.QueryMoneySoon then GBW.QueryMoneySoon(0) end
    L.mode, L.shown, L.from, L.key = "now", nil, nil, nil
    GBW.ScheduleRefresh()
end

-- L'ouverture : le journal de cette lecture est la base, le temps part, l'annonce aussi. La lecture a
-- été demandée après le clic : toute ligne qui s'y ajoutera est sûrement d'après le lancement.
function L.Open(guild, live)
    live.opening, live.after, live.reads = nil, nil, nil
    local now = GetServerTime()
    live.start, live.seen = now, now
    if live.look24 then
        local pre, ok = L.Pre(guild, now, L.snap)
        live.pre, live.nopre = pre, (not ok) or nil
    end
    mark = GetTime()
    if live.announce then
        Say(L.Opening(live))
        if ns.Banner then ns.Banner.SendOpen(live) end      -- (3.4.0) et le bandeau, à l'écran de toute la guilde
    end
    L.Notice(live)
    L.ver = L.ver + 1
    GBW.ScheduleRefresh()
end

-- La première fois que ce jackpot est vu dans cette session (après un /reload, une déconnexion) : il
-- était en pause depuis le dernier instant où il tournait sûrement ; sa dernière lecture de l'or est
-- la base de la suivante.
local function Wake(live)
    if L.session == live.id then return end
    L.session = live.id
    mark = nil
    if live.stop then live.stop, live.after, live.reads, live.halt = nil, nil, nil, true end
    if not L.snap and live.snap then L.snap, L.snapAt, L.snapEv = Keep(live.snap), live.snapAt, 0 end
    if not live.pauseAt then live.pauseAt = live.seen or GetServerTime() end
end

-- Une réponse du serveur à notre demande du journal de l'or (Core) ; qid : le numéro de cette demande
function L.OnMoneyLog(guild, qid)
    local N, unsure = L.ReadLog()
    if unsure then return end
    local live = L.Live(guild)
    if not Mine(live) then live = nil end
    if live then Wake(live) end
    -- (une lecture à distance pendant une pause : rien ; la réouverture apportera ses lignes)
    if live and live.pauseAt and not GBW.IsBankOpen() then return end
    local new, gap
    if L.snap then new, gap = L.NewLines(L.snap, N, Age(L.snapAt)) end
    -- un nom pas encore chargé sur une ligne neuve : la lecture suivante, dans une seconde (10 s au
    -- plus, puis telle quelle) ; une vieille ligne sans nom (un personnage effacé) n'arrête rien
    local missing = false
    for _, x in ipairs(new or N) do if x.w == "" and x.t ~= "depositSummary" then missing = true; break end end
    if missing then
        local t = GetTime()
        if not L.waitNames or t - L.waitNames > 30 then L.waitNames = t end
        if t - L.waitNames < 10 then
            if GBW.QueryMoneySoon then GBW.QueryMoneySoon(1) end
            return
        end
    end
    L.waitNames = nil
    if L.snap then
        if not new and #L.snap > 0 then
            -- pas une vraie suite : la copie du jeu d'avant sa réponse (vide après un /reload), ou un
            -- journal qu'on ne sait plus suivre ; après trois réponses ainsi, on repart de la dernière,
            -- et des lignes ont pu manquer
            if #N == 0 then return end
            L.refused = (L.refused or 0) + 1
            if L.refused < 3 then return end
            new, gap = {}, true
        end
    end
    L.refused = 0
    -- (l'instant de la lecture d'avant : un don apporté par celle-ci a été fait après lui, L.Take ; et son
    -- événement, L.GiftLine)
    L.prevAt, L.prevEv = L.snapAt, L.snapEv
    L.snap, L.snapAt, L.snapEv = N, GetServerTime(), GBW.logEvent
    -- (le suivi d'après un tirage d'abord : un tirage fait par cette lecture ne la suit pas)
    if L.watch then L.Watch(guild, new, gap, qid) end
    if live then
        live.snap, live.snapAt = Keep(N), L.snapAt
        L.Take(guild, live, new, gap, qid)
    end
end

-- ce qu'une lecture apporte au jackpot en cours
function L.Take(guild, live, new, gap, qid)
    if live.pauseAt then L.Resume(live) end
    local step = qid ~= nil and live.after ~= nil and qid > live.after and Sure(live)
    -- l'ouverture : rien ne compte avant elle
    if live.opening then
        if step then
            live.reads = live.reads + 1
            if live.reads >= 2 then L.Open(guild, live) end
        end
        return
    end
    -- Après une pause de plus de 10 minutes : ce qui s'est passé pendant ne compte pas. La reprise finit
    -- à la première réponse à une demande d'après la réouverture qui apporte des lignes (des lignes
    -- neuves : pas la vieille copie du jeu), ou à la seconde sans rien. Ici une réponse qui n'est pas
    -- sûre ne peut faire dire de faux sur personne : au pire, un don de la pause compte.
    if live.skip then
        local has = new and #new > 0
        if has then
            for _, x in ipairs(new) do if x.t == "deposit" then live.late = true end end
        end
        local asked = qid ~= nil and live.after ~= nil and qid > live.after
        if asked then live.reads = (live.reads or 0) + 1 end
        if (has and asked) or (live.reads or 0) >= 2 then live.skip, live.after, live.reads = nil, nil, nil end
        return
    end
    if gap or not new then live.gap = true end
    local unknown = GBW.UNKNOWN
    for _, x in ipairs(new or {}) do
        local w = (x.t == "withdraw") or nil
        if (x.t == "deposit" or w) and x.a > 0 then
            if x.w == "" or x.w == unknown then
                live.unknown = true
            else
                local key = GBW.Key(x.w)
                -- (depuis la 2.19.2, at : l'instant où il l'a lue, after : celui de la lecture d'avant, où il
                -- n'était pas ; et la ligne d'archive de chaque don, pour la dire dans l'historique)
                local e = { k = key, a = x.a, w = w, at = GetServerTime(), after = L.prevAt }
                live.ev[#live.ev + 1] = e
                if not w then
                    L.flash = { key = key, a = x.a, at = GetTime() }
                    L.GiftLine(e, x)
                end
            end
        end
    end
    if new and #new > 0 then
        L.ver = L.ver + 1
        GBW.ScheduleRefresh()
    end
    -- la fin : le tirage à la seconde réponse à des demandes faites après l'arrêt, sur cette lecture
    if live.stop and step then
        live.reads = live.reads + 1
        if live.reads >= 2 then return L.Finish(guild) end
    end
end

-- La ligne d'archive d'un don que cette lecture vient d'apporter (2.19.2) : celle que l'archive a donnée
-- à la même place de la même réponse du jeu, lue dans le même événement (GBW.moneyNew, Core.lua), si
-- elle est de ce joueur et de cette somme (u), et son heure dans l'archive (t). Seulement une ligne que
-- cette lecture vient de créer avec cette ligne du journal même (fresh) : une ligne déjà là, la séquence
-- l'a peut-être prise à tort pour elle, la copie d'une autre action venue par l'historique d'un autre
-- officier (après une absence), ou, dans un journal qui se répète (deux joueurs qui donnent la même
-- somme à tour de rôle), toute la lecture calée quelques lignes trop loin, sur la ligne d'un dépôt
-- d'avant (pendant une pause ou l'ouverture) ; et rien ne les distingue ensuite. Sans elle, le don
-- n'est pas dit : sa ligne déjà créée par une autre lecture (celle d'un autre officier devant la
-- banque, ou une réponse du jeu à l'interface Blizzard) n'est pas dite. Core garde parfois une lecture
-- le temps d'un historique : sa place est notée, et sa ligne prise quand elle est rangée (L.Late).
-- Un journal identique au dernier rangé, ou au dernier gardé, n'est pas relu : Core donne la liste de
-- celui-là (from, l'événement où il a été lu). Elle ne sert que lue depuis la lecture d'avant du jackpot
-- (L.prevEv) : alors, le même journal à la ligne près, la place d'un don y tient une ligne arrivée après
-- elle. Plus vieille, dans un journal qui se répète (deux joueurs qui donnent la même somme à tour de
-- rôle), le journal a pu glisser d'un tour entier, et la place d'un don tenir un dépôt d'avant.
local function Fill(g, key, l)
    if l and l.fresh and l.u and l.t and l.type == "deposit" and l.a == g.a and l.who and GBW.Key(l.who) == key then
        g.u, g.t = l.u, l.t
    end
end

function L.GiftLine(e, x)
    local got = GBW.moneyNew
    if not got or got.ev ~= GBW.logEvent or not x.api then return end
    if not (got.from and L.prevEv and got.from >= L.prevEv) then return end
    if got.held then e.held, e.api = got.held, x.api; return end
    Fill(e, e.k, got.list[x.api])
end

-- chacun des dons d'ici (ceux du jackpot en cours, puis ceux des tirages), avec la clé de son joueur
local function EachGift(guild, f)
    local live = L.Live(guild)
    if Mine(live) then
        for _, e in ipairs(live.ev) do if not e.w then f(e, e.k) end end
    end
    for _, dr in ipairs(guild and guild.lottery and guild.lottery.draws or {}) do
        if dr.here and dr.gifts then
            for _, g in ipairs(dr.gifts) do f(g, g.key) end
        end
    end
end

-- une lecture gardée par Core pendant un historique, rangée maintenant (list : la ligne d'archive de
-- chacune de ses places)
function L.Late(held, list)
    local guild = GBW:GetGuild()
    if not guild or not held then return end
    EachGift(guild, function(g, key)
        if g.held == held then
            local api = g.api
            g.held, g.api = nil, nil
            Fill(g, key, list[api])
        end
    end)
    L.ver = L.ver + 1
end

-- des copies d'une même ligne retirées de l'archive (Core) : un don sur l'une passe à celle gardée
function L.Moved(guild, moved)
    EachGift(guild, function(g)
        local to = g.u and moved[g.u]
        if to then g.u, g.t = to, nil end
    end)
    L.ver = L.ver + 1
end

-- la pause : le temps s'arrête ; une fin en cours attend la banque rouverte
local function Pause(live)
    if mark then live.run = math.min(live.dur, live.run + math.min(2, GetTime() - mark)) end
    mark = nil
    if live.stop then live.stop, live.after, live.reads, live.halt = nil, nil, nil, true end
    if not live.pauseAt then
        live.pauseAt = GetServerTime()
        L.Notice(live)
    end
end

-- la banque rouverte : une ouverture ou une reprise en cours recommence ses deux lectures ; après une
-- longue pause, ce qui arrive d'abord a pu se passer n'importe quand pendant elle
function L.Resume(live)
    local long = GetServerTime() - live.pauseAt > L.PAUSE_MAX
    live.pauseAt = nil
    if long and not live.opening then live.skip = true end
    if live.opening or live.skip then live.after, live.reads, live.stepAt = GBW.moneyAsked or 0, 0, GetTime() end
    if live.opening and GBW.HoldTabs then GBW.HoldTabs() end
    L.Notice(live)
end

-- la banque ouverte ou fermée (Core) : le temps reprend ou s'arrête
function L.Bank(open)
    L.waitNames = nil
    GBW.ScheduleRefresh()          -- (même sans jackpot : la validation se retire, la banque est dite)
    local guild = GBW:GetGuild()
    local live = L.Live(guild)
    if not Mine(live) then return end
    Wake(live)
    L.Arm()
    if open then
        if live.pauseAt then L.Resume(live) end
        mark = (not live.opening and not live.skip) and GetTime() or nil
    else
        Pause(live)
    end
    GBW.ScheduleRefresh()
end

-- le temps qui reste, en secondes
function L.Left(live) return math.max(0, live.dur - live.run) end

function L.Arm()
    if ticker or not C_Timer then return end
    ticker = C_Timer.NewTicker(0.5, function() L.Tick() end)
end

-- le journal de l'or redemandé (every : secondes entre deux demandes)
local function Poll(t, every)
    if not L.polled or t - L.polled >= every then
        L.polled = t
        if GBW.QueryMoneySoon then GBW.QueryMoneySoon(0) end
    end
end

function L.Tick()
    local guild = GBW:GetGuild()
    local live = L.Live(guild)
    if not Mine(live) then
        -- (plus de jackpot, ou celui d'un autre personnage du compte : il ne tourne que sur le sien)
        if ticker then ticker:Cancel(); ticker = nil end
        return
    end
    Wake(live)
    local now, t = GetServerTime(), GetTime()
    -- les autres officiers sont redits chaque minute qu'un jackpot tourne ici
    if not L.noticed or t - L.noticed >= 60 then L.Notice(live) end
    -- le temps ajouté ou retiré, dit à la guilde 3 s après le dernier clic, même si la banque vient de
    -- se fermer (une horloge repartie de zéro depuis le clic : tout de suite)
    if live.moved and (t - (live.movedAt or 0) >= L.MOVED_WAIT or t < (live.movedAt or 0)) then
        local fresh = live.movedSrv ~= nil and now - live.movedSrv <= L.MOVED_STALE
        if live.announce and not live.stop and fresh and math.abs(live.moved) >= 1 then
            Say(L.MovedText(live.moved, L.Left(live), live.pauseAt ~= nil or not GBW.IsBankOpen()))
        end
        live.moved, live.movedAt, live.movedSrv = nil, nil, nil
    end
    if not GBW.IsBankOpen() then
        if not live.pauseAt or live.stop then Pause(live); GBW.ScheduleRefresh() end
        if L.root and L.root:IsVisible() then L:LiveTick(guild, live) end
        return
    end
    if live.pauseAt then L.Resume(live) end
    live.seen = now
    -- la reprise après une longue pause finit au plus tard au bout de 40 s (ses lectures n'arrivent pas)
    if live.skip and t - (live.stepAt or 0) > L.SKIP_WAIT then live.skip, live.after, live.reads = nil, nil, nil end
    if live.opening or live.skip then
        -- l'ouverture, la reprise après une longue pause : le temps arrêté, le journal relu chaque seconde
        mark = nil
        Poll(t, 1)
        if L.root and L.root:IsVisible() then L:LiveTick(guild, live) end
        return
    end
    if live.stop then
        -- la fin attend deux réponses (L.Take) ; sans elles, le tirage au bout de 30 s, et c'est dit
        if now - live.stop >= L.FINAL_WAIT then return L.Finish(guild, true) end
        Poll(t, 1)
        if L.root and L.root:IsVisible() then L:LiveTick(guild, live) end
        return
    end
    -- un arrêt demandé avant une pause ou un /reload : il reprend à la banque rouverte
    if live.halt then
        live.halt = nil
        return L.Stop(guild)
    end
    if mark then live.run = live.run + math.min(2, t - mark) end
    mark = t
    -- le journal de l'or relu toutes les 3 secondes (le jeu ne dit peut-être pas les dons des autres)
    Poll(t, L.POLL)
    local left = L.Left(live)
    -- (du temps changé pas encore dit : il passe d'abord)
    if live.announce and not live.moved then
        if not live.said1 and live.dur > 60 and left <= 60 and left > 10 then
            live.said1, live.told1 = true, true
            Say(L.LastMinute(L.Tally(live).pot))
        end
        if not live.said10 and left <= 10 and left > 0 then
            live.said10, live.told10 = true, true
            Say(Tr(L.TEN))
        end
    end
    if left <= 0 then return L.Stop(guild) end
    if L.flash and t - L.flash.at > 2 then L.flash = nil; L.key = nil; GBW.ScheduleRefresh() end
    if L.root and L.root:IsVisible() then L:LiveTick(guild, live) end
end

-- Le temps peut-il changer maintenant ? Seulement sur le personnage qui l'a lancé, pendant que le
-- temps court : banque ouverte, ni ouverture, ni reprise après une longue pause, ni fin en cours.
-- Non : nil, ou la raison à dire sur le bouton.
function L.CanShift(live)
    if not Mine(live) or live.stop or live.opening then return false, nil end
    if live.pauseAt or not GBW.IsBankOpen() then
        return false, Tr("Banque fermée : le temps est arrêté. Rouvre-la pour en ajouter ou en retirer.")
    end
    if live.skip or live.halt then return false, Tr("Lecture de la banque après la pause : un instant.") end
    return true, nil
end

-- Ajouter ou retirer du temps (delta en secondes) : ce qui reste change d'autant, sans jamais descendre
-- sous une minute (ni sous ce qui reste, s'il reste moins), ni dépasser la durée la plus longue. La
-- durée peut devenir un nombre de secondes non entier (le temps couru l'est) : le tirage l'arrondit.
-- Les annonces de la dernière minute et des 10 dernières secondes repartent si le temps remonte au-dessus.
function L.Shift(guild, delta)
    local live = L.Live(guild)
    if not L.CanShift(live) then return end
    local t = GetTime()
    if mark then
        live.run = math.min(live.dur, live.run + math.min(2, t - mark))
        mark = t
    end
    local left = L.Left(live)
    local new = math.min(math.max(math.min(left, L.MIN_LEFT), left + delta), L.DUR_MAX - live.run)
    if math.abs(new - left) < 0.001 then return end
    live.dur = live.run + new
    if new > 60 then live.said1 = nil end
    if new > 10 then live.said10 = nil end
    live.moved, live.movedAt, live.movedSrv = (live.moved or 0) + (new - left), t, GetServerTime()
    L.shifted = { a = live.moved, at = t, id = live.id }
    GBW.ScheduleRefresh()
end

-- la fin (le temps écoulé, ou « Arrêter et tirer au sort ») : les dernières lectures de l'or, puis le tirage
function L.Stop(guild)
    local live = L.Live(guild)
    if not Mine(live) or live.stop or live.pauseAt or live.opening or live.skip or not GBW.IsBankOpen() then return end
    -- (du temps changé juste avant : la guilde entendra le tirage, pas ce temps)
    live.halt, live.moved, live.movedAt, live.movedSrv = nil, nil, nil, nil
    if mark then live.run = math.min(live.dur, live.run + math.min(2, GetTime() - mark)) end
    mark = nil
    live.stop, live.after, live.reads, live.stepAt = GetServerTime(), GBW.moneyAsked or 0, 0, GetTime()
    if GBW.HoldTabs then GBW.HoldTabs() end
    L.polled = GetTime()
    if GBW.QueryMoneySoon then GBW.QueryMoneySoon(0) end
    GBW.ScheduleRefresh()
end

-- Le tirage : une seule fois, gardé, envoyé aux officiers, annoncé si c'était choisi. late : les
-- dernières lectures ne sont pas arrivées (le fait est dit, et rien n'est suivi après le tirage).
function L.Finish(guild, late)
    local d = L.Data(guild)
    local live = d.live
    if not live then return end
    d.live, mark = nil, nil
    if late then live.final = true end
    L.Notice(live, true)
    local res, now = L.Tally(live), GetServerTime()
    local winner = L.Pick(res.list, res.tickets)
    L.mode, L.shown, L.from, L.key = "now", nil, nil, nil
    L.watch = nil
    if not winner or res.each <= 0 then
        -- rien à tirer : personne n'a donné, personne n'a assez donné pour un ticket, ou le lot est nul
        local text = (#res.list == 0) and L.NOBODY or ((res.tickets == 0) and L.NO_TICKET or L.NO_LOT)
        if live.announce then
            Say(Tr(text))
            if ns.Banner then ns.Banner.SendEnd(live) end     -- (3.4.0) et son bandeau d'ouverture n'est plus montré
        end
        L.empty = { t = now, text = text }     -- (la clé : montrée dans la langue du moment)
        GBW.ScheduleRefresh()
        return
    end
    local players = {}
    for _, p in ipairs(res.list) do players[#players + 1] = { key = p.key, given = p.net - p.net % 10000, tickets = p.tickets } end
    local dr = { kind = "j", id = live.id, t = now, by = live.by, start = live.start,
        rules = { dur = math.floor(live.dur + 0.5), price = live.price, all = live.all, part = live.part, announce = live.announce, look24 = live.look24 },
        n = res.n, tickets = res.tickets, pot = res.pot, each = res.each, winners = { { key = winner.key, prize = res.each } },
        players = players, flags = L.Flags(res, live), state = "ok", srev = now, done = 0, drev = now, here = true }
    -- chacun de ses dons, avec l'instant où il l'a lu et sa ligne d'archive (pas pour un jackpot lancé
    -- avant la 2.19.2, ses premiers dons sans cet instant) : l'historique dit les lignes données
    -- pendant lui (L.GiftOf)
    local gifts = {}
    for _, e in ipairs(live.ev) do
        if not e.w then
            if not e.at then gifts = nil; break end
            gifts[#gifts + 1] = { key = e.k, a = e.a, at = e.at, after = e.after, u = e.u, t = e.t, held = e.held, api = e.api }
        end
    end
    if gifts then dr.gifts, dr.ng = gifts, #gifts end
    table.insert(d.draws, 1, dr)
    L.Book(d)
    while #d.draws > L.KEEP do table.remove(d.draws) end
    -- les participants défilent jusqu'au gagnant (s'ils sont au moins deux) ; il n'est dit qu'à la fin
    if L.Spins(dr) then
        L.rolls[dr.id] = GetTime()
        dr.sayAt = now + L.ROLL
        C_Timer.After(L.ROLL, function() L.SayEnd(dr, true) end)
    else
        dr.sayAt = now
        L.SayEnd(dr)
    end
    -- Ce que les participants retirent ensuite (30 min au plus), à partir de deux lectures sûres demandées
    -- après le tirage (celles-ci comprises, leurs lignes ont pu le précéder d'un instant). Celui qui a tiré et le
    -- gagnant peuvent reprendre le lot (pour l'envoyer, ou le gagnant lui-même) : seul ce qui le dépasse
    -- est dit.
    if not late then
        local keys = {}
        for _, p in ipairs(players) do keys[p.key] = true end
        L.watch = { id = dr.id, keys = keys, till = now + 1800, took = {},
            allow = { [dr.by] = res.each, [winner.key] = res.each }, after = GBW.moneyAsked or 0, stepAt = GetTime(),
            reads = 0 }
        if GBW.HoldTabs then GBW.HoldTabs() end
        if GBW.QueryMoneySoon then GBW.QueryMoneySoon(0) end
    end
    L.ver = L.ver + 1
    -- (ses dons avec ses participants, s'ils arrivent eux aussi avant la fin du défilement ; sinon
    -- chacun les demande quand il en a besoin, L.AskGifts)
    local spin = L.Spins(dr) and L.InTime(guild, dr)
    L.Changed(dr, spin, spin and L.InTime(guild, dr, true))
    -- (3.3.0) sa liste, pour les trophées des autres officiers : notre résumé des listes après le défilement
    C_Timer.After(L.ROLL + 5, function() L.SayListsAll() end)
    L.mode, L.shown = "result", dr.id
    if L.root and L.root:IsVisible() then C_Timer.After(0, function() UI:Refresh() end) end
    GBW.ScheduleRefresh()
end

-- (3.5.0) Le bandeau du gagnant, L.BANNER_AFTER secondes après le message de guilde (L.SayEnd) : jamais avant la fin
-- du tirage, même chez qui voit le défilement un peu en retard. Une seule fois ; son heure (bnAt) reste dans le tirage
-- jusque-là, pour un /reload pendant ces secondes (L.Pending). Au-delà de 10 minutes, plus rien (BN.LATE).
L.BANNER_AFTER = 2
function L.WinBanner(dr)
    local at = dr.bnAt
    if not at then return end
    dr.bnAt = nil
    if GetServerTime() - at > 600 then return end
    if ns.Banner then ns.Banner.SendWin(dr) end
end

-- Le gagnant dit dans la guilde (ou, sans annonce, seulement dans notre fenêtre de discussion) quand le
-- défilement s'arrête sur lui : pas avant, le canal de guilde le dévoilerait. sayAt reste dans le tirage
-- jusque-là, pour un /reload pendant le défilement (L.Pending). late : après le tirage, il faut le redire
-- aux officiers.
function L.SayEnd(dr, late)
    local at = dr.sayAt
    if not at then return end
    dr.sayAt = nil
    if dr.state == "x" or not dr.winners[1] or dr.said then return end
    if dr.rules.announce and GetServerTime() - at <= 300 then               -- (5 min après : trop tard)
        Say(L.Ending(dr))
        dr.said = GetServerTime()
        -- (3.4.0) et le bandeau, à l'écran de toute la guilde : (3.5.0) 2 s après ce message (L.WinBanner)
        dr.bnAt = GetServerTime() + L.BANNER_AFTER
        C_Timer.After(L.BANNER_AFTER, function() L.WinBanner(dr) end)
        if late then L.Changed(dr) end
    else
        GBW.Print(Tf("Jackpot terminé : %s gagne %s. Rien n'a été écrit dans la guilde : l'onglet Loterie peut l'annoncer.",
            GBW.Short(dr.winners[1].key), L.Po(dr.each)))
    end
    if late then GBW.ScheduleRefresh() end
end

-- après un /reload pendant le défilement : l'annonce attendue part à son heure (5 min après, c'est trop
-- tard : une ligne pour soi, et le bouton « Annoncer à la guilde » reste ; L.SayEnd)
-- Seulement chez celui qui a tiré : la sauvegarde est commune aux personnages du compte.
function L.Pending(guild)
    local now, me = GetServerTime(), GBW.Me()
    for _, dr in ipairs(L.Data(guild).draws) do
        if dr.sayAt and dr.by == me then
            C_Timer.After(math.max(0, dr.sayAt - now), function() L.SayEnd(dr, true) end)
        end
        -- (3.5.0) le bandeau du gagnant pas encore parti (L.WinBanner)
        if dr.bnAt and dr.by == me then
            C_Timer.After(math.max(0, dr.bnAt - now), function() L.WinBanner(dr) end)
        end
    end
end

-- L'annonce que fera celui qui a tiré : en l'attendant, pas de bouton « Annoncer à la guilde » (il la
-- dirait deux fois, ou dévoilerait le gagnant pendant le défilement). Rend l'heure où le bouton revient
-- (5 min après la fin du défilement, s'il ne l'a pas dite), ou nil.
function L.Awaited(dr)
    if dr.kind ~= "j" or dr.said or dr.state == "x" or not dr.t then return nil end
    local til
    if dr.sayAt then
        til = dr.sayAt + (dr.rules.announce and 300 or 0)                   -- (la nôtre, après un /reload)
    elseif dr.by ~= GBW.Me() then
        til = dr.t + L.ROLL + (dr.rules.announce and 310 or 2)
    end
    if til and GetServerTime() < til then return til end
end

-- après le tirage : un participant qui retire de l'or
function L.Watch(guild, new, gap, qid)
    local watch = L.watch
    if GetServerTime() > watch.till or gap or not new then L.watch = nil; return end   -- (des lignes ont pu se perdre)
    if watch.after then
        if qid and qid > watch.after and Sure(watch) then
            watch.reads = watch.reads + 1
            if watch.reads >= 2 then watch.after = nil end
        end
        if watch.after and GBW.QueryMoneySoon then GBW.QueryMoneySoon(1) end
        return
    end
    local dr
    for _, x in ipairs(L.Data(guild).draws) do if x.id == watch.id then dr = x end end
    if not dr then L.watch = nil; return end
    local changed = false
    for _, x in ipairs(new) do
        local key = x.w ~= "" and x.w ~= GBW.UNKNOWN and GBW.Key(x.w)
        if x.t == "withdraw" and key and watch.keys[key] and x.a > 0 then
            local took = (watch.took[key] or 0) + x.a
            watch.took[key] = took
            local allow = watch.allow[key] or 0
            if took > allow then
                dr.flags = dr.flags or {}
                local f
                for _, y in ipairs(dr.flags) do if y.k == "a" and y.key == key then f = y end end
                if f then f.a = took else dr.flags[#dr.flags + 1] = { k = "a", key = key, a = took, b = allow } end
                changed = true
            end
        end
    end
    if changed then
        L.ver = L.ver + 1
        L.key = nil
        L.Changed(dr)
        GBW.ScheduleRefresh()
    end
end

function L.Cancel(guild)
    local d = L.Data(guild)
    local live = d.live
    if not live then return end
    d.live, mark = nil, nil
    if live.announce and Mine(live) and not live.opening then
        Say(Tr(L.CANCELLED))
        if ns.Banner then ns.Banner.SendEnd(live) end         -- (3.4.0) et son bandeau d'ouverture n'est plus montré
    end
    L.Notice(live, true)
    L.mode, L.key = "now", nil
    GBW.ScheduleRefresh()
end

-- ---------------------------------------------------------------------------
-- Les tirages passés (jackpots et loterie d'avant)
-- ---------------------------------------------------------------------------
-- les tirages à montrer : ceux dont on connaît le gagnant
function L.Draws(guild)
    local out = {}
    for _, dr in ipairs(L.Data(guild).draws) do if #dr.winners > 0 then out[#out + 1] = dr end end
    return out
end

-- ---------------------------------------------------------------------------
-- Le total des loteries depuis le début (3.1.0)
-- ---------------------------------------------------------------------------
-- Chaque tirage qui a un gagnant laisse une ligne dans d.book, que rien n'efface (le tirage, lui, sort
-- des 60 gardés) : [id] = { a = ses lots en pc, r = la révision de son état, x = annulé }. Le total : les
-- lignes qui ne sont pas annulées. Un tirage gardé ici fait foi pour sa ligne (ses lots, son état).
-- Les officiers s'échangent les autres : à chaque présence entendue, après nos tirages, le résumé de
-- notre registre période par période (30 jours de tirages, « Y~période~lignes~empreinte ») ; une période
-- qui n'est pas la même chez l'autre : il demande ses lignes (« Z~période », une fois pour ce résumé) et
-- redit le sien ; la réponse : ses lignes (« T~id~lots~révision~état »). Une ligne reçue n'entre que pour
-- un tirage qu'on n'a pas (L.Book, BookIn plus bas). Une version d'avant ignore ces messages.
L.BOOK_MAX = 5000         -- lignes reçues au plus (celles des tirages gardés ici entrent toujours)
L.MONTH = 30 * 86400      -- une période du résumé

local function BookSize(d)
    local n = 0
    for _ in pairs(d.book) do n = n + 1 end
    return n
end

-- les gagnants qu'un tirage doit avoir : le jackpot un seul ; la loterie d'avant jusqu'à trois
local function Want(dr)
    if dr.kind == "j" then return 1 end
    return math.max(1, math.min(3, dr.rules and dr.rules.winners or 3, dr.n or 3))
end

-- (3.3.0) La liste des joueurs d'un tirage, telle que le registre la garde et que les officiers se l'échangent :
-- « nom:donné:tickets » par joueur (le nom sans royaume, donné en pc), rangés, séparés par des virgules. nil si
-- elle n'est pas complète : celle d'un tirage fait ici l'est ; une reçue, quand ses tickets font le total du
-- tirage et que ceux qui en ont font son nombre de participants.
local function ListOf(dr)
    local ps = dr.players
    if dr.kind ~= "j" or not ps or #ps == 0 then return nil end
    local items, seen, sum, n, gold = {}, {}, 0, 0, 0
    for _, p in ipairs(ps) do
        local name = Base(p.key)
        if seen[name] then return nil end
        seen[name] = true
        local tk, gv = math.floor(p.tickets or 0), math.floor(math.max(0, p.given or 0))
        sum, gold = sum + tk, gold + gv
        if tk >= 1 then n = n + 1 end
        items[#items + 1] = name .. ":" .. string.format("%.0f", gv) .. ":" .. string.format("%.0f", tk)
    end
    if n == 0 or (not dr.here and (sum ~= dr.tickets or n ~= dr.n or (dr.pot and gold ~= dr.pot))) then return nil end
    table.sort(items)
    return table.concat(items, ",")
end
L.ListOf = ListOf
local listTried = setmetatable({}, { __mode = "k" })   -- [tirage] = ses joueurs quand sa liste n'était pas complète

-- Les tirages gardés, au registre. Un tirage qui a tous ses gagnants fait foi pour ses lots ; à un
-- tirage de la loterie d'avant à qui il en manque (un message perdu, un tirage reçu de nouveau en
-- morceaux juste avant de sortir des 60 gardés), ses lots ne font jamais baisser la ligne, et la ligne
-- garde ce qu'ils peuvent valoir au plus (c) : une ligne plus grande, reçue d'un autre officier, y entre.
-- Son état : le plus récent (à révision égale, l'annulation), comme pour les tirages.
function L.Book(d)
    local book = d.book
    for _, dr in ipairs(d.draws) do
        if #dr.winners > 0 and dr.each then
            local whole = #dr.winners >= Want(dr)
            local a, r, x = math.floor(dr.each * #dr.winners + 0.5), dr.srev or 0, (dr.state == "x") or nil
            local cap = (not whole) and math.floor(dr.each * Want(dr) + 0.5) or nil
            local e = book[dr.id]
            if not e then e = { a = a, r = r, x = x, c = cap }; book[dr.id] = e
            else
                if whole then e.a, e.c = a, nil
                else
                    if a > e.a then e.a = a end
                    if not e.c or cap > e.c then e.c = cap end
                end
                if r > e.r or (r == e.r and x and not e.x) then e.r, e.x = r, x end
            end
            -- (3.2.0) ses gagnants et les lots qu'ils se partagent (h : d'un tirage complet). Complet ici, ce
            -- tirage fait foi, toujours ; incomplet (un tirage d'avant à qui il en manque ici), il cède à des
            -- gagnants reçus d'un tirage complet ailleurs ou plus complets. Rien n'est refait s'ils sont déjà là.
            -- (les noms gardés rangés : deux officiers qui ont les mêmes gagnants ont la même liste)
            local w = e.w
            local same = w and w.a == a and #w.k == #dr.winners and (w.h == true) == whole
            if same then
                for _, x in ipairs(dr.winners) do
                    local hit = false
                    for _, k in ipairs(w.k) do if k == x.key then hit = true break end end
                    if not hit then same = false break end
                end
            end
            if not same and (whole or not w or (not w.h and (a > w.a or (a == w.a and #dr.winners >= #w.k)))) then
                local keys = {}
                for _, x in ipairs(dr.winners) do keys[#keys + 1] = x.key end
                table.sort(keys)
                e.w = { a = a, k = keys, h = whole or nil }
            end
            -- (3.3.0) la liste de ses joueurs, pour les trophées : seulement complète. Celle d'un tirage fait ici fait
            -- foi (ph) ; une autre ne remplace pas celle qui est là. Rien n'est refait quand elle y est déjà.
            if dr.players and not e.ph and (dr.here or not e.p) and listTried[dr] ~= #dr.players then
                local list = ListOf(dr)
                if list and (e.p ~= list or dr.here) then e.p, e.ph = list, dr.here or nil
                elseif not list then listTried[dr] = #dr.players end
            end
        end
    end
end

-- Une ligne reçue d'un officier (held : le tirage, si on l'a ; c : ce qu'il peut valoir au plus, s'il était
-- incomplet chez lui) ; vrai si le registre a changé. Pour un tirage qu'on a : des lots plus grands s'il
-- lui manque des gagnants (jusqu'à ce qu'il peut valoir), et son état plus récent, posé sur le tirage même
-- comme par un tirage reçu (L.Book le reprend). Pour un autre : nouvelle (s'il reste de la place, avec son
-- c), ou son état plus récent ; ses lots ne changent plus une fois connus, sauf pour monter jusqu'à ce que
-- ce tirage incomplet peut valoir (c).
local function BookIn(d, id, a, r, x, held, c)
    local e = d.book[id]
    if held then
        local changed = false
        local cap = held.each and math.floor(held.each * Want(held) + 0.5) or 0
        if e and #held.winners < Want(held) and a > e.a and a <= cap then e.a, changed = a, true end
        local hr = held.srev or 0
        if r > hr or (r == hr and x and held.state ~= "x") then
            held.state, held.srev, held.sby, changed = x and "x" or "ok", r, nil, true
        end
        return changed
    end
    if not e then
        if BookSize(d) >= L.BOOK_MAX then return false end
        d.book[id] = { a = a, r = r, x = x or nil, c = (c and c > a) and c or nil }
        return true
    end
    local changed = false
    if e.c and a > e.a and a <= e.c then e.a, changed = a, true end
    if r > e.r or (r == e.r and x and not e.x) then
        if e.r ~= r or (e.x or false) ~= (x or false) then changed = true end
        e.r, e.x = r, x or nil
    end
    return changed
end

-- ce que la guilde a fait gagner grâce aux loteries depuis le début (pc)
function L.Total(guild)
    local d = L.Data(guild)
    L.Book(d)
    local sum = 0
    for _, e in pairs(d.book) do if not e.x then sum = sum + e.a end end
    return sum
end

-- le résumé du registre par période : [période] = { lignes, empreinte } (la somme d'une empreinte de
-- chaque ligne, sans ordre)
local function Hash(s)
    local h = 5381
    for i = 1, #s do h = (h * 33 + s:byte(i)) % 4294967296 end
    return h
end
local function MonthOf(id) return math.floor((tonumber(id:match("^(%d+)")) or 0) / L.MONTH) end
local function Months(d)
    L.Book(d)
    local out = {}
    for id, e in pairs(d.book) do
        local k = MonthOf(id)
        local m = out[k]
        if not m then m = { 0, 0 }; out[k] = m end
        m[1] = m[1] + 1
        m[2] = (m[2] + Hash(id .. ":" .. string.format("%.0f", e.a) .. ":" .. (e.x and "x" or "ok"))) % 4294967296
    end
    return out
end
local function Sig(m) return string.format("%.0f~%.0f", m[1], m[2]) end

-- tout le registre en un mot (pour ne redire le nôtre que s'il a changé)
function L.DigestKey(d)
    local n, h = 0, 0
    for k, m in pairs(Months(d)) do n = n + m[1]; h = (h + m[2] * 31 + k) % 4294967296 end
    return string.format("%.0f~%.0f", n, h)
end

-- nos résumés de période, en entrées « Y »
function L.MonthEntries(d)
    local out = {}
    for k, m in pairs(Months(d)) do out[#out + 1] = string.format("Y~%.0f~", k) .. Sig(m) end
    table.sort(out)
    return out
end

-- les lignes de ces périodes (toutes, sans months), en entrées « T »
function L.BookEntries(d, months)
    L.Book(d)
    local ids = {}
    for id in pairs(d.book) do if not months or months[MonthOf(id)] then ids[#ids + 1] = id end end
    table.sort(ids)
    local out = {}
    for _, id in ipairs(ids) do
        local e = d.book[id]
        local f = { "T", id, string.format("%.0f", e.a), string.format("%.0f", e.r), e.x and "x" or "ok" }
        -- (ce que la ligne peut encore valoir, si elle vient d'un tirage incomplet : l'autre la laissera monter)
        if e.c and e.c > e.a then f[6] = string.format("%.0f", e.c) end
        out[#out + 1] = table.concat(f, "~")
    end
    return out
end
L.BookIn, L.BookSize, L.Months, L.Sig = BookIn, BookSize, Months, Sig

-- (3.2.0) Les gagnants de chaque ligne, pour le classement : e.w = { a = les lots qu'ils se partagent (en pc),
-- k = leurs noms, h = vrai s'ils viennent d'un tirage complet }. Un tirage gardé ici les donne (L.Book). Les
-- autres s'échangent entre officiers comme les lignes : le résumé des gagnants d'une période
-- (« V~période~lignes~empreinte », dit avec celui des lignes), sa demande (« U~période »), les gagnants d'une
-- ligne (« H~id~lots~nom,nom », suivi de « ~1 » s'ils viennent d'un tirage complet). Une version d'avant
-- ignore ces messages. Une ligne sans gagnants connus compte au total, pas au classement.
local function WMonths(d)
    L.Book(d)
    local out = {}
    for id, e in pairs(d.book) do
        if e.w and #e.w.k > 0 then
            local k = MonthOf(id)
            local m = out[k]
            if not m then m = { 0, 0 }; out[k] = m end
            local names = {}
            for i, key in ipairs(e.w.k) do names[i] = Base(key) end
            m[1] = m[1] + 1
            m[2] = (m[2] + Hash(id .. ":" .. string.format("%.0f", e.w.a) .. ":" .. table.concat(names, ",") .. (e.w.h and ":1" or ""))) % 4294967296
        end
    end
    return out
end

-- tous les gagnants du registre en un mot (pour ne redire notre résumé que s'il a changé)
function L.WDigestKey(d)
    local n, h = 0, 0
    for k, m in pairs(WMonths(d)) do n = n + m[1]; h = (h + m[2] * 31 + k) % 4294967296 end
    return string.format("%.0f~%.0f", n, h)
end

-- nos résumés de gagnants, en entrées « V »
function L.WinnerSums(d)
    local out = {}
    for k, m in pairs(WMonths(d)) do out[#out + 1] = string.format("V~%.0f~", k) .. Sig(m) end
    table.sort(out)
    return out
end

-- les gagnants des lignes de ces périodes (toutes, sans months), en entrées « H »
function L.WinnerLines(d, months)
    L.Book(d)
    local ids = {}
    for id, e in pairs(d.book) do
        if e.w and #e.w.k > 0 and (not months or months[MonthOf(id)]) then ids[#ids + 1] = id end
    end
    table.sort(ids)
    local out = {}
    for _, id in ipairs(ids) do
        local e = d.book[id]
        local names = {}
        for i, key in ipairs(e.w.k) do names[i] = Base(key) end
        out[#out + 1] = table.concat({ "H", id, string.format("%.0f", e.w.a), table.concat(names, ","), e.w.h and "1" or nil }, "~")
    end
    return out
end

-- Les gagnants d'une ligne reçus d'un officier (held : le tirage, si on l'a ; h : vrai s'ils viennent d'un
-- tirage complet chez lui) ; vrai s'ils entrent. Jamais plus de lots que la ligne. Un tirage complet gardé ici
-- fait foi ; incomplet, il ne prend que des gagnants qui comprennent les siens. Des gagnants d'un tirage complet
-- passent devant les autres et ne cèdent qu'à d'autres plus complets ; entre gagnants de même sorte, les plus
-- complets restent, et à égalité la liste qui vient la première par ordre alphabétique : tous les officiers
-- finissent avec la même.
local function WinnersIn(d, id, a, keys, held, h)
    local e = d.book[id]
    if not e or a > e.a then return false end
    table.sort(keys)
    if held then
        if #held.winners >= Want(held) then return false end
        local mine, n = {}, 0
        for _, w in ipairs(held.winners) do mine[w.key] = true end
        for _, key in ipairs(keys) do if mine[key] then n = n + 1 end end
        if n < #held.winners then return false end
    end
    local w = e.w
    if w and not (h and not w.h) then
        if w.h and not h then return false end
        if w.a > a then return false end
        if w.a == a then
            if #w.k > #keys then return false end
            if #w.k == #keys and table.concat(keys, ",") >= table.concat(w.k, ",") then return false end
        end
    end
    e.w = { a = a, k = keys, h = h or nil }
    return true
end
L.WinnersIn, L.WMonths = WinnersIn, WMonths

-- Le classement des gagnants depuis le début : pour chacun, ses lots (en pc), ses victoires, son plus gros
-- lot, sa dernière victoire (l'heure est dans l'id du tirage). Les lignes annulées n'y sont pas ; les lots
-- dont le gagnant n'est pas connu sont comptés à part (unknown). Ordre : les lots, puis les victoires, puis
-- la victoire la plus récente, puis le nom.
-- Gardé tant que le registre ne change pas (L.ver).
local ranked = {}
function L.Ranking(guild)
    local d = L.Data(guild)
    if ranked.d == d and ranked.ver == L.ver then return ranked.r end
    L.Book(d)
    local by, list = {}, {}
    local lines, gone, unknown = 0, 0, 0
    for id, e in pairs(d.book) do
        if e.x then gone = gone + 1
        else
            lines = lines + 1
            local known = 0
            if e.w and #e.w.k > 0 then
                known = math.min(e.w.a, e.a)
                local share = known / #e.w.k
                local t = tonumber(id:match("^(%d+)")) or 0
                for _, key in ipairs(e.w.k) do
                    local p = by[key]
                    if not p then
                        p = { key = key, total = 0, wins = 0, best = 0, last = 0 }
                        by[key] = p
                        list[#list + 1] = p
                    end
                    p.total, p.wins = p.total + share, p.wins + 1
                    if share > p.best then p.best = share end
                    if t > p.last then p.last = t end
                end
            end
            unknown = unknown + (e.a - known)
        end
    end
    table.sort(list, function(x, y)
        if x.total ~= y.total then return x.total > y.total end
        if x.wins ~= y.wins then return x.wins > y.wins end
        if x.last ~= y.last then return x.last > y.last end
        return x.key < y.key
    end)
    ranked.d, ranked.ver, ranked.r = d, L.ver, { list = list, lines = lines, cancelled = gone, unknown = unknown }
    return ranked.r
end

-- (loterie d'avant) les chances de chacun d'être parmi les k gagnants (k au plus 3), tirés sans
-- remise selon leurs tickets ; exact jusqu'à EXACT_MAX participants pour 3 gagnants, approché au-delà
function L.Chances(tickets, k)
    local n, total = #tickets, 0
    for i = 1, n do total = total + tickets[i] end
    local out = {}
    if n == 0 or total == 0 then return out end
    if k >= n then for i = 1, n do out[i] = (tickets[i] > 0) and 1 or 0 end return out end
    local p = {}
    for i = 1, n do p[i] = tickets[i] / total end
    local rough = k >= 3 and n > L.EXACT_MAX
    for i = 1, n do
        local pi, c = p[i], p[i]
        if rough then c = 1 - (1 - pi) ^ 3
        elseif k >= 2 then
            for j = 1, n do
                if j ~= i and p[j] < 1 then
                    local pj = p[j]
                    local second = pi / (1 - pj)
                    c = c + pj * second
                    if k >= 3 then
                        for l = 1, n do
                            if l ~= i and l ~= j and pj + p[l] < 1 then
                                c = c + pj * (p[l] / (1 - pj)) * pi / (1 - pj - p[l])
                            end
                        end
                    end
                end
            end
        end
        out[i] = c
    end
    if rough then
        local sum = 0
        for i = 1, n do sum = sum + out[i] end
        for i = 1, n do out[i] = out[i] * 3 / sum end
    end
    for i = 1, n do out[i] = math.min(1, out[i]) end
    return out
end

-- (loterie d'avant) ses règles en quelques mots, et en une phrase
function L.Short(dr)
    local r = dr.rules
    if dr.kind == "j" then return Tf("%s, %s po le ticket", L.ShortDur(r.dur), W.Group(r.price or 1)) end    -- (3.5.1)
    local p = Tr((r.period == "7" and "7 jours") or (r.period == "30" and "30 jours") or "depuis le dernier")
    if r.mode == "equal" then return Tf("%s, un ticket chacun", p) end
    return Tf("%s, 1 ticket par %s po", p, W.Group(r.step or 1))
end

-- (loterie d'avant) la période des dons, sans minimum puis avec
local OLD_PERIOD = {
    ["7"] = { "Dons des 7 derniers jours.", "Dons des 7 derniers jours, à partir de %s po." },
    ["30"] = { "Dons des 30 derniers jours.", "Dons des 30 derniers jours, à partir de %s po." },
    last = { "Dons depuis le tirage d'avant.", "Dons depuis le tirage d'avant, à partir de %s po." },
}

function L.OldSentence(r, winners)
    local s = {}
    local per = OLD_PERIOD[r.period] or OLD_PERIOD.last
    s[1] = ((r.min or 0) > 0) and Tf(per[2], W.Group(r.min)) or Tr(per[1])
    if r.mode == "equal" then s[2] = Tr("Un ticket par donateur.")
    else s[2] = Tf("1 ticket tous les %s po donnés.", W.Group(r.step or 1)) end
    local what = (r.prize == "fixed") and Tf("%s po", W.Group(r.fixed or 0))
        or Tf(r.base == "all" and "%s %% des dons de la période" or "%s %% des dons des participants", r.pct or 0)
    if winners <= 1 then s[3] = Tf("1 gagnant, qui reçoit %s.", what)
    elseif r.split == "share" then s[3] = Tf("%s gagnants, qui se partagent %s.", winners, what)
    else s[3] = Tf("%s gagnants, qui reçoivent chacun %s.", winners, what) end
    return table.concat(s, " ")
end

-- deux tirages non annulés qui comptent une partie des mêmes dons : deux jackpots en même temps, ou
-- (loterie d'avant) un tirage fait pendant la période des dons d'un autre sans que l'autre l'ait su
local function Inside(x, y)
    return x.since ~= nil and y.t > x.since and y.t <= x.t and not (x.ack and y.t <= x.ack)
end
function L.Clash(x, y)
    if x == y or x.state == "x" or y.state == "x" or x.id == y.id then return false end
    if x.kind == "j" and y.kind == "j" then return x.start < y.t and y.start < x.t end
    if x.kind == "j" or y.kind == "j" then return false end
    return Inside(x, y) or Inside(y, x)
end

function L.Conflict(guild, dr)
    for _, o in ipairs(L.Data(guild).draws) do
        if #o.winners > 0 and L.Clash(dr, o) then return o end
    end
    return nil
end

function L.ClashText(dr, o)
    if dr.kind == "j" then
        return Tf("Un autre jackpot, le %s (%s), a compté une partie des mêmes dons.", W.Date("%d/%m", o.t), GBW.Short(o.by))
    end
    return Tf("Un autre tirage, le %s (%s), compte aussi une partie de ces dons.", W.Date("%d/%m", o.t), GBW.Short(o.by))
end

-- le lot remis (ou pas) : sa révision, chez tous les officiers
function L.SetDone(guild, dr, done, now)
    if done ~= dr.done then dr.done, dr.drev, dr.dby = done, math.max(now, (dr.drev or 0) + 1), GBW.Me() end
    L.ver = L.ver + 1
    L.Changed(dr)
end

-- ---------------------------------------------------------------------------
-- Les dons d'or faits pendant un jackpot, dits dans l'historique (2.19.2, UI.lua)
-- ---------------------------------------------------------------------------
-- Une ligne d'or de l'archive n'a pas l'heure de son don : elle a celle de la lecture qui l'a vue la
-- première, moins les heures pleines que dit le jeu (le don est dans l'heure d'avant). L'heure seule ne
-- dit donc pas si un dépôt a été fait pendant un jackpot, et une ligne qui manque à l'archive (un
-- message perdu, un historique pas fini) laisserait croire qu'une autre est la sienne.
-- Chez celui qui tire, chaque don a sa ligne d'archive (u), celle que la même réponse du jeu lui a
-- donnée (L.GiftLine), et son heure dans l'archive (t), à la seconde. Les autres officiers reçoivent de
-- chaque don son joueur, sa somme et cette heure : une ligne qui a les trois est cette ligne, venue
-- jusqu'à eux telle que sa lecture l'a vue. Une autre ligne de ce joueur et de cette somme n'a cette
-- heure à la seconde qu'en ayant été lue à la même seconde, à des heures pleines près, et cette lecture
-- a vu aussi la ligne du don : elles sont alors deux. Une ligne n'est dite que s'il y a autant de lignes
-- que de dons avec ce joueur, cette somme et cette heure, et celui qui tire ne donne pas l'heure d'un
-- don qu'une autre de ses lignes a aussi. Une ligne que l'officier a lue lui-même, avant de recevoir
-- celle d'un autre, a une autre heure : rien n'est dit.
-- D'un tirage d'avant la 2.19.2, on ne sait que ce que chaque participant a donné ; seul celui qui l'a
-- tiré a sûrement toutes ses lignes (il lisait le journal pendant) : chez lui, ses lignes sont celles
-- qui sont dans tous les choix faisant cette somme parmi ses dépôts du lancement à une heure après le
-- tirage, sauf près d'un trou signalé du journal de l'or ou avant le début de l'archive ; rien pour qui
-- a retiré sans que le tirage le dise.
-- Une ligne que deux jackpots disent : rien. Ni un don sans nom, ni un jackpot fini sans tirage, ni un
-- tirage plus vieux que les 60 gardés.
L.AFTER = 30             -- l'heure d'une ligne de don : au plus si tôt avant la lecture d'avant (la latence)
L.LATE = 3840            -- (GBW.TOL) une ligne : au plus une heure après son don, et la latence

local function EndOf(s, now) return s.t or now end            -- (le jackpot en cours n'a pas de fin)

-- ses dons un à un (key, a ; chez celui qui l'a tiré u, t ; ailleurs t), s'ils sont tous là ; sinon nil
local function GiftsOf(s)
    local out = {}
    if s.ev then
        for _, e in ipairs(s.ev) do
            if not e.w then
                if not e.at then return nil end
                out[#out + 1] = { key = e.k, a = e.a, at = e.at, after = e.after, u = e.u, t = e.t, ref = e }
            end
        end
        return out
    end
    local g, n = s.gifts, s.ng
    if not g or not n then return nil end
    for k = 1, n do
        if not g[k] then return nil end
        out[k] = g[k]
    end
    return out
end

-- la ligne i est-elle un dépôt d'or de ce joueur et de cette somme, pas démenti
local function Deposit(E, i, key, a)
    local info = GBW.KT[E.kt[i]]
    return info.kind == "money" and info.type == "deposit" and E.n[i] == a and E.v[i] ~= -1
        and GBW.Key(E.who[i]) == key
end

-- La ligne d'archive d'un don, chez celui qui l'a tiré : celle de u, cherchée à son heure t, sinon du
-- lancement à une heure après sa lecture ; nil si elle n'est plus là ou n'est pas ce don. Son heure
-- est gardée (une copie retirée de l'archive l'a changée, L.Moved). Jamais une ligne datée d'avant le
-- lancement, ni d'avant la lecture qui ne l'avait pas encore (after, à la latence près) : le don a été
-- fait après elles, et l'heure d'une ligne n'est jamais avant celle de l'action (la lecture moins ses
-- heures pleines). Core prend parfois, pour une ligne neuve du journal, une copie venue d'un autre
-- officier par l'historique, celle d'une autre action (il croit la ligne déjà connue ; après une
-- absence, un dépôt fait avant le lancement et lu par un autre officier juste après lui) : c'est elle
-- que ce don aurait sinon (et à 30 s près, Fill la refuse aussi). Un don sans after (une version
-- d'essai de la 2.19.2) : aucune.
local function LineOf(E, g, key, s, now)
    if not g.u then return nil end
    local T, U = E.t, E.u
    local function scan(lo, hi)
        for i = GBW.LowerBound(T, lo), #T do
            if T[i] > hi then return nil end
            if U[i] == g.u then return i end
        end
        return nil
    end
    local i = g.t and scan(g.t, g.t)
    if not i then i = scan(s.start, (g.at or EndOf(s, now)) + L.LATE) end
    if not i or T[i] < s.start or not g.after or T[i] < g.after - L.AFTER or not Deposit(E, i, key, g.a) then return nil end
    if (g.ref or g).t ~= T[i] then (g.ref or g).t = T[i] end
    return i
end

-- les lignes d'archive de cette heure t, des dépôts de ce joueur et de cette somme
local function LinesAt(E, key, a, t)
    local T, out = E.t, {}
    for i = GBW.LowerBound(T, t), #T do
        if T[i] ~= t then break end
        if Deposit(E, i, key, a) then out[#out + 1] = i end
    end
    return out
end

-- [u] = le jackpot pendant lequel ce don a été fait (false : deux le disent) ; et les tirages reçus dont
-- les dons ne sont pas tous là, à demander à celui qui les a tirés
local function FindGifts(guild)
    local E, now = guild.E, GetServerTime()
    local U = E.u
    local mark, want = {}, {}
    local function put(i, s)
        local u, o = U[i], mark[U[i]]
        if o == nil then mark[u] = s elseif o ~= s then mark[u] = false end
    end
    local spans = {}
    for _, dr in ipairs(guild.lottery and guild.lottery.draws or {}) do
        if dr.kind == "j" and dr.start and dr.t then spans[#spans + 1] = dr end
    end
    local live = L.Live(guild)
    if Mine(live) and live.start and not live.opening then spans[#spans + 1] = live end
    for _, s in ipairs(spans) do
        local gifts, mine = GiftsOf(s), s.here or s.ev ~= nil
        if gifts and mine then
            -- chez celui qui l'a tiré : la ligne de chaque don
            for _, g in ipairs(gifts) do
                local i = LineOf(E, g, g.key, s, now)
                if i then put(i, s) end
            end
        elseif gifts then
            -- reçu : les lignes de l'heure de chaque don, autant qu'il y a de dons de ce joueur et de
            -- cette somme à cette heure
            local groups = {}
            for _, g in ipairs(gifts) do
                if g.t then
                    local id = g.key .. "|" .. g.a .. "|" .. g.t
                    local q = groups[id]
                    if not q then q = { g = g, n = 0 }; groups[id] = q end
                    q.n = q.n + 1
                end
            end
            for _, q in pairs(groups) do
                local lines = LinesAt(E, q.g.key, q.g.a, q.g.t)
                if #lines == q.n then
                    for _, i in ipairs(lines) do put(i, s) end
                end
            end
        elseif mine then
            -- un tirage d'avant la 2.19.2 (ses dons n'ont pas l'instant de leur lecture), chez celui qui
            -- l'a tiré : rien. Dans son archive, la ligne d'un don se perd parfois sur la copie d'un
            -- autre dépôt de la même somme (Core, après une absence) ; sans cet instant, rien ne les
            -- distingue, et une autre ligne serait dite.
        elseif s.ng then
            want[#want + 1] = s
        end
    end
    return mark, want
end

-- Ce don (la ligne i de l'archive) a-t-il été fait pendant un jackpot : le jackpot, ou rien ; et, sinon,
-- un tirage reçu de son heure dont les dons, demandés à celui qui l'a tiré, pourraient le dire. Calculé
-- pour toute l'archive une fois par changement.
local giftKey, giftMark, giftWant = nil, {}, {}
function L.GiftOf(guild, i)
    local E = guild and guild.E
    local u = E and E.u and E.u[i]
    if not u then return nil end
    local live = L.Live(guild)
    local key = table.concat({ tostring(guild), L.ver, GBW.dataVersion, live and live.id or "",
        live and live.ev and #live.ev or 0, live and live.opening and 1 or 0 }, "|")
    if key ~= giftKey then
        giftKey = key
        giftMark, giftWant = FindGifts(guild)
    end
    local s = giftMark[u]
    if s then return s end
    local t = E.t[i]
    for _, dr in ipairs(giftWant) do
        if t >= dr.start and t <= dr.t + L.LATE then return nil, dr end
    end
    return nil
end

-- ce que l'infobulle de la ligne en dit
function L.GiftText(s)
    if s.ev then return Tf("Donné pendant le jackpot en cours, lancé par %s.", GBW.Short(s.by)) end
    local when = W.Date("%d/%m à %H h %M", s.start)
    if s.state == "x" then return Tf("Donné pendant le jackpot lancé par %s le %s, annulé depuis.", GBW.Short(s.by), when) end
    return Tf("Donné pendant le jackpot lancé par %s le %s.", GBW.Short(s.by), when)
end

-- ---------------------------------------------------------------------------
-- Le partage entre officiers : « D3 » en privé, des entrées séparées par ^, leurs champs par ~ ;
-- les noms sans royaume (chaque client de WoW Forever a le sien), refaits à l'arrivée.
-- Le jackpot (2.8.0 ou plus) :
--   J~id~t~qui~état~rév~remis~rév~règles~participants~tickets~lot~début~pot~annoncé
--        (règles : durée,prix,tout,part,annonce,24h ; état ok ou x ; annoncé : l'heure, ou 0)
--   F~id~sorte~nom~a~b        (un fait du journal : w retiré pendant, p retiré avant, a retiré après le
--                              tirage, g lignes perdues, l longue pause, u nom inconnu, f dernière
--                              lecture pas arrivée)
--   N~id~qui~début~état~reste  (un jackpot en cours : run, pause, ou end quand il est fini)
-- Communs aux deux (2.6.0 ou plus) :
--   W~id~nom~lot                                                    (un gagnant)
--   B~id~rév~état~qui~rév~remis~qui         (qui a annulé ou rétabli, qui a remis le lot, à ces révisions)
--   P~id~nom:donné:tickets,...                                      (des participants)
--   R~id                                                            (« envoie-moi ses participants »)
-- La loterie d'avant (2.6.0 et 2.7.0) : D~id~t~qui~état~rév~remis~rév~règles~participants~tickets~lot~début~averti
-- et O~id~nom:donné,... (les écartés à la main) ; reçus et gardés pour les tirages passés.
-- ---------------------------------------------------------------------------
local RULE_FIELDS = { "period", "min", "mode", "step", "cap", "prize", "fixed", "pct", "base", "winners", "split", "officers", "chief" }
local function EncodeRules(r)
    local f = {}
    for x, k in ipairs(RULE_FIELDS) do
        local v = r[k]
        if type(v) == "boolean" then v = v and 1 or 0 end
        f[x] = tostring(v)
    end
    return table.concat(f, ",")
end

local function Split(s, sep)
    local out = {}
    for v in (s .. sep):gmatch("([^" .. sep .. "]*)" .. sep) do out[#out + 1] = v end
    return out
end

local function DecodeRules(s)
    local f, r = Split(s, ","), {}
    if #f ~= #RULE_FIELDS then return nil end
    for x, k in ipairs(RULE_FIELDS) do
        local v = f[x]
        if k == "period" then if v ~= "7" and v ~= "30" and v ~= "last" then return nil end; r[k] = v
        elseif k == "mode" then if v ~= "tickets" and v ~= "equal" then return nil end; r[k] = v
        elseif k == "prize" then if v ~= "fixed" and v ~= "share" then return nil end; r[k] = v
        elseif k == "base" then if v ~= "players" and v ~= "all" then return nil end; r[k] = v
        elseif k == "split" then if v ~= "share" and v ~= "each" then return nil end; r[k] = v
        elseif k == "officers" or k == "chief" then r[k] = (v == "1")
        else
            local n = tonumber(v)
            if not n or n < 0 or n > 10000000 then return nil end
            r[k] = math.floor(n)
        end
    end
    if r.winners < 1 or r.winners > 3 then return nil end
    return r
end

local function EncodeJ(r)
    return table.concat({ r.dur, r.price, r.all and 1 or 0, r.part or 100, r.announce and 1 or 0, r.look24 and 1 or 0 }, ",")
end

local function DecodeJ(s)
    local f = Split(s or "", ",")
    if #f ~= 6 then return nil end
    local dur, price, part = tonumber(f[1]), tonumber(f[2]), tonumber(f[4])
    local okDur = dur and dur % 1 == 0 and dur >= 60 and dur <= L.DUR_MAX
    if not okDur or not price or price < 1 or price > 100000 or price % 1 ~= 0 or not part or part < 1 or part > 100 then return nil end
    for _, x in ipairs({ f[3], f[5], f[6] }) do if x ~= "0" and x ~= "1" then return nil end end
    return { dur = dur, price = price, all = f[3] == "1", part = math.floor(part), announce = f[5] == "1", look24 = f[6] == "1" }
end
L.DecodeJ = DecodeJ

-- des éléments en entrées « tag~id~a,b,c » de 150 octets au plus
local function Pack(out, tag, id, items)
    local cur, size = {}, 0
    for _, e in ipairs(items) do
        if size + #e + 1 > 150 and #cur > 0 then
            out[#out + 1] = tag .. "~" .. id .. "~" .. table.concat(cur, ",")
            cur, size = {}, 0
        end
        cur[#cur + 1] = e
        size = size + #e + 1
    end
    if #cur > 0 then out[#out + 1] = tag .. "~" .. id .. "~" .. table.concat(cur, ",") end
end

-- Ses dons (2.19.2), en dernier : « G~id~premier~nombre~nom:somme:heure,... », l'heure de la ligne
-- d'archive de chacun, ou 0 (sa ligne n'est plus là, ou une autre de ses lignes a la même heure, le même
-- joueur et la même somme sans être un don à cette heure) ; le rang du premier don de l'entrée (reçue
-- deux fois, elle ne compte qu'une fois). Seulement de celui qui l'a tiré.
local function GiftEntries(out, dr)
    local gifts = dr.kind == "j" and dr.here and dr.ng and dr.gifts
    local guild = GBW:GetGuild()
    if not gifts or not dr.start or not guild then return end
    local E, now = guild.E, GetServerTime()
    local at, count, alone = {}, {}, {}
    for k, g in ipairs(gifts) do
        local i = LineOf(E, g, g.key, dr, now)
        if i then
            at[k] = E.t[i]
            local id = g.key .. "|" .. g.a .. "|" .. at[k]
            count[id] = (count[id] or 0) + 1
        end
    end
    for k, g in ipairs(gifts) do
        if at[k] then
            local id = g.key .. "|" .. g.a .. "|" .. at[k]
            if alone[id] == nil then alone[id] = #LinesAt(E, g.key, g.a, at[k]) == count[id] end
            if not alone[id] then at[k] = nil end
        end
    end
    local cur, size, first = {}, 0, 1
    for k, g in ipairs(gifts) do
        local e = Base(g.key) .. ":" .. g.a .. ":" .. (at[k] or 0)
        if size + #e + 1 > 140 and #cur > 0 then
            out[#out + 1] = table.concat({ "G", dr.id, first, #gifts, table.concat(cur, ",") }, "~")
            cur, size, first = {}, 0, k
        end
        cur[#cur + 1] = e
        size = size + #e + 1
    end
    if #cur > 0 then out[#out + 1] = table.concat({ "G", dr.id, first, #gifts, table.concat(cur, ",") }, "~") end
end

local function Entries(dr, withPlayers, withGifts)
    local out
    if dr.kind == "j" then
        out = { table.concat({ "J", dr.id, dr.t, Base(dr.by), dr.state, dr.srev or 0, dr.done or 0, dr.drev or 0,
            EncodeJ(dr.rules), dr.n, dr.tickets, dr.each, dr.start, dr.pot,
            dr.said or 0 }, "~") }
    else
        out = { table.concat({ "D", dr.id, dr.t, Base(dr.by), dr.state, dr.srev or 0, dr.done or 0, dr.drev or 0,
            EncodeRules(dr.rules), dr.n, dr.tickets, dr.each, dr.since or "", dr.ack or 0 }, "~") }
    end
    for _, w in ipairs(dr.winners) do out[#out + 1] = "W~" .. dr.id .. "~" .. Base(w.key) .. "~" .. w.prize end
    -- (les participants tout de suite : un autre officier qui regarde fait défiler le tirage avec eux)
    if withPlayers and dr.players and #dr.players > 0 then
        local items = {}
        for _, p in ipairs(dr.players) do items[#items + 1] = Base(p.key) .. ":" .. p.given .. ":" .. p.tickets end
        Pack(out, "P", dr.id, items)
    end
    if dr.sby or dr.dby then
        out[#out + 1] = table.concat({ "B", dr.id, dr.srev or 0, dr.state, dr.sby and Base(dr.sby) or "",
            dr.drev or 0, dr.done or 0, dr.dby and Base(dr.dby) or "" }, "~")
    end
    for _, f in ipairs(dr.flags or {}) do
        out[#out + 1] = table.concat({ "F", dr.id, f.k, f.key and Base(f.key) or "", f.a or 0, f.b or 0 }, "~")
    end
    local items = {}
    for _, o in ipairs(dr.out or {}) do if type(o) == "table" then items[#items + 1] = Base(o.key) .. ":" .. o.given end end
    Pack(out, "O", dr.id, items)
    -- combien il garde de dons (2.19.2) : « K~id~nombre », toujours (qui ne les a pas sait les demander)
    if dr.kind == "j" and dr.ng then out[#out + 1] = "K~" .. dr.id .. "~" .. dr.ng end
    if withGifts then GiftEntries(out, dr) end
    return out
end

-- des entrées en messages d'au plus MSG_MAX octets ; une entrée trop longue n'est pas envoyée
function L.Messages(entries)
    local out, cur, room = {}, "", L.MSG_MAX - 4
    for _, e in ipairs(entries) do
        if #e <= room then
            if cur ~= "" and #cur + 1 + #e > room then
                out[#out + 1] = "D3\t" .. cur
                cur = e
            else
                cur = (cur == "") and e or (cur .. "^" .. e)
            end
        end
    end
    if cur ~= "" then out[#out + 1] = "D3\t" .. cur end
    return out
end

-- (3.3.0) Les listes des joueurs, pour les trophées (e.p, L.Book). Les officiers se les échangent comme les
-- gagnants : le résumé des listes d'une période (« S~période~listes~empreinte », dit avec les autres résumés), sa
-- demande (« M~période »), la réponse : les tirages de la période dont on a la liste (« I~période~id,id… ») ; la
-- liste d'un tirage qu'on n'a pas, demandée à qui l'a (« X~id ») et reçue en morceaux d'au plus 150 octets
-- (« L~id~tickets~participants~morceau~morceaux~nom:donné:tickets,… »). Une version d'avant ignore ces messages.
local pHash = {}               -- [id] = { p = la liste, h = son empreinte } (une liste ne change presque jamais)
local function PHash(id, e)
    local c = pHash[id]
    if c and c.p == e.p then return c.h end
    local h = Hash(id .. ":" .. e.p)
    pHash[id] = { p = e.p, h = h }
    return h
end
local function PMonths(d)
    L.Book(d)
    local out = {}
    for id, e in pairs(d.book) do
        if e.p and not e.x then
            local k = MonthOf(id)
            local m = out[k]
            if not m then m = { 0, 0 }; out[k] = m end
            m[1] = m[1] + 1
            m[2] = (m[2] + PHash(id, e)) % 4294967296
        end
    end
    return out
end
L.PMonths = PMonths

-- toutes nos listes en un mot (pour ne redire notre résumé que s'il a changé)
function L.PDigestKey(d)
    local n, h = 0, 0
    for k, m in pairs(PMonths(d)) do n = n + m[1]; h = (h + m[2] * 31 + k) % 4294967296 end
    return string.format("%.0f~%.0f", n, h)
end

-- nos résumés de listes, en entrées « S »
function L.ListSums(d)
    local out = {}
    for k, m in pairs(PMonths(d)) do out[#out + 1] = string.format("S~%.0f~", k) .. Sig(m) end
    table.sort(out)
    return out
end

-- les tirages d'une période dont on a la liste, en entrées « I »
function L.ListIds(d, k)
    L.Book(d)
    local ids = {}
    for id, e in pairs(d.book) do if e.p and not e.x and MonthOf(id) == k then ids[#ids + 1] = id end end
    table.sort(ids)
    local out = {}
    Pack(out, "I", string.format("%.0f", k), ids)
    return out
end

-- la liste d'un tirage, en entrées « L » (ses tickets et ses participants d'abord, pour la vérifier à l'arrivée)
function L.ListEntries(d, id)
    local e = d.book[id]
    if not e or not e.p then return {} end
    local items, sum, n = Split(e.p, ","), 0, 0
    for _, x in ipairs(items) do
        local tk = tonumber(x:match(":(%d+)$")) or 0
        sum = sum + tk
        if tk >= 1 then n = n + 1 end
    end
    local parts, cur, size = {}, {}, 0
    for _, x in ipairs(items) do
        if size + #x + 1 > 150 and #cur > 0 then parts[#parts + 1] = table.concat(cur, ","); cur, size = {}, 0 end
        cur[#cur + 1] = x
        size = size + #x + 1
    end
    if #cur > 0 then parts[#parts + 1] = table.concat(cur, ",") end
    local out = {}
    for k, s in ipairs(parts) do
        out[#out + 1] = table.concat({ "L", id, string.format("%.0f", sum), string.format("%.0f", n), k, #parts, s }, "~")
    end
    return out
end

-- Les trophées de la loterie, depuis le registre (3.3.0). Les exploits restent au premier qui les réussit ; ceux
-- qui les refont après sont listés dans l'ordre. Les records sont au meilleur ; à égalité, au premier qui y est
-- arrivé. Et pour chaque joueur, ce que dit sa carte. Les lignes annulées n'y sont pas ; ce qui vient des mises
-- ne compte que les tirages dont la liste est connue (lists sur lines). « D'affilée » : deux lignes qui se
-- suivent dans le registre, par heure ; une ligne sans gagnant connu coupe la suite. Gardé tant que le registre
-- ne change pas (L.ver).
L.CENT = 100                     -- tirages joués pour « Le centenaire »
L.TROPHIES = { "triple", "double", "holdup", "first", "hundred", "lot", "luck", "patron", "profit", "loyal", "stake", "unlucky" }
local function ParseList(s)
    local list, total, n = {}, 0, 0
    for name, gv, tk in s:gmatch("([^,:]+):(%d+):(%d+)") do
        local key = GBW.FullName(name)
        gv, tk = tonumber(gv), tonumber(tk)
        list[#list + 1] = { key = key, given = gv, tickets = tk }
        total = total + tk
        if tk >= 1 then n = n + 1 end
    end
    list.total, list.n = total, n
    return list
end
local parsed, parsedN = {}, 0  -- [la liste] = elle, lue (500 au plus, puis tout est relu)
local function Parsed(s)
    local list = parsed[s]
    if list then return list end
    if parsedN >= 500 then parsed, parsedN = {}, 0 end
    list = ParseList(s)
    parsed[s], parsedN = list, parsedN + 1
    return list
end
local trophied = {}
function L.Trophies(guild)
    local d = L.Data(guild)
    if trophied.d == d and trophied.ver == L.ver then return trophied.r end
    L.Book(d)
    local lines = {}
    for id, e in pairs(d.book) do
        if not e.x then lines[#lines + 1] = { id = id, t = tonumber(id:match("^(%d+)")) or 0, e = e } end
    end
    table.sort(lines, function(x, y) if x.t ~= y.t then return x.t < y.t end return x.id < y.id end)
    local P, all = {}, {}
    local function Of(key)
        local p = P[key]
        if not p then
            p = { key = key, played = 0, playedAt = 0, staked = 0, stakedAt = 0, tickets = 0, ticketsAt = 0, wins = 0,
                won = 0, wonL = 0, wonLAt = 0, wonAt = 0, best = 0, bestAt = 0, last = 0, stake = 0, stakeAt = 0, chance = 0, streak = 0,
                from = 0, run = 0 }
            P[key] = p
            all[#all + 1] = p
        end
        return p
    end
    local ex = { triple = {}, double = {}, holdup = {}, first = {}, hundred = {} }
    local done = { triple = {}, double = {}, holdup = {}, hundred = {} }
    local function Did(id, key, item)
        if done[id][key] then return end
        done[id][key] = true
        item.key = key
        ex[id][#ex[id] + 1] = item
    end
    local lists, prev = 0, nil
    local price = {}                -- [tirage gardé] = le prix de son ticket, en po
    for _, dr in ipairs(d.draws) do if dr.rules and dr.rules.price then price[dr.id] = dr.rules.price end end
    for _, ln in ipairs(lines) do
        local e, t = ln.e, ln.t
        local winners = {}
        if e.w and #e.w.k > 0 then
            local share = math.min(e.w.a, e.a) / #e.w.k
            for _, key in ipairs(e.w.k) do
                local p = Of(key)
                winners[key] = share
                p.wins, p.won, p.wonAt, p.last = p.wins + 1, p.won + share, t, math.max(p.last, t)
                if share > p.best then p.best, p.bestAt, p.bestId = share, t, ln.id end
                if prev and prev[key] then p.streak = p.streak + 1 else p.streak, p.from = 1, t end
                if p.streak > p.run then p.run = p.streak end
                if p.streak == 2 then Did("double", key, { t1 = p.from, t2 = t }) end
                if p.streak == 3 then Did("triple", key, { t1 = p.from, t2 = t }) end
            end
            if ln == lines[1] then ex.first[1] = { key = e.w.k[1], t1 = t, a = share } end
        end
        if e.p then
            local list = Parsed(e.p)
            if list.total > 0 then
                lists = lists + 1
                ln.n = list.n
                for _, q in ipairs(list) do
                    local p = Of(q.key)
                    if q.tickets >= 1 then
                        if p.played == 0 then p.firstAt = t end
                        p.played, p.playedAt = p.played + 1, t
                        p.chance = p.chance + q.tickets / list.total
                        if p.played == L.CENT then Did("hundred", q.key, { t1 = t }) end
                        p.tickets, p.ticketsAt = p.tickets + q.tickets, t
                    end
                    if q.given > 0 then
                        p.staked, p.stakedAt = p.staked + q.given, t
                        if q.given > p.stake then p.stake, p.stakeAt = q.given, t end
                    end
                    if winners[q.key] then p.wonL, p.wonLAt = p.wonL + winners[q.key], t end
                    if winners[q.key] and q.tickets >= 1 then
                        local c = q.tickets / list.total
                        if not p.luck or c < p.luck then p.luck, p.luckAt, p.luckT, p.luckOf = c, t, q.tickets, list.total end
                        if q.tickets == 1 and list.total > list.n then Did("holdup", q.key, { t1 = t, of = list.total, a = q.given, price = price[ln.id] }) end
                    end
                end
            end
        end
        prev = (e.w and #e.w.k > 0) and winners or nil
    end
    -- (le nombre de participants du tirage du plus gros lot de chacun, quand sa liste est connue)
    local nOf = {}
    for _, ln in ipairs(lines) do if ln.n then nOf[ln.id] = ln.n end end
    for _, p in ipairs(all) do
        p.profit = p.wonL - p.staked     -- (seulement les tirages dont la liste est connue : gains et mises des mêmes)
        p.profitAt = math.max(p.wonLAt, p.stakedAt)
        p.bestN = p.bestId and nOf[p.bestId] or nil
    end
    local me = GBW.Me and GBW.Me() or nil
    -- un record : les joueurs qui y entrent, rangés (le meilleur, puis le premier arrivé, puis le nom) ; les cinq
    -- premiers et la place de celui qui regarde
    local function Record(id, keep, value, at, low)
        local list = {}
        for _, p in ipairs(all) do if keep(p) then list[#list + 1] = p end end
        table.sort(list, function(x, y)
            local a, b = value(x), value(y)
            if a ~= b then if low then return a < b end return a > b end
            if at(x) ~= at(y) then return at(x) < at(y) end
            return x.key < y.key
        end)
        local r = { id = id, kind = "record", board = {}, count = #list }
        for i, p in ipairs(list) do
            if i <= 5 then r.board[i] = p end
            if p.key == me then r.mine = { rank = i, p = p } end
        end
        r.holder = list[1]
        return r
    end
    local out = {}
    for _, id in ipairs({ "triple", "double", "holdup", "first", "hundred" }) do
        local list = ex[id]
        local r = { id = id, kind = "exploit", count = #list }
        if #list > 0 then
            r.holder, r.others = list[1], {}
            for i = 2, #list do r.others[#r.others + 1] = list[i] end
            if id == "first" then r.once = true end
        end
        out[id] = r
    end
    out.lot = Record("lot", function(p) return p.best > 0 end, function(p) return p.best end, function(p) return p.bestAt end)
    out.luck = Record("luck", function(p) return p.luck ~= nil end, function(p) return p.luck end, function(p) return p.luckAt end, true)
    out.patron = Record("patron", function(p) return p.staked > 0 end, function(p) return p.staked end, function(p) return p.stakedAt end)
    out.profit = Record("profit", function(p) return p.played > 0 end, function(p) return p.profit end, function(p) return p.profitAt end)
    out.loyal = Record("loyal", function(p) return p.played > 0 end, function(p) return p.played end, function(p) return p.playedAt end)
    out.stake = Record("stake", function(p) return p.stake > 0 end, function(p) return p.stake end, function(p) return p.stakeAt end)
    out.unlucky = Record("unlucky", function(p) return p.wins == 0 and p.tickets > 0 end, function(p) return p.tickets end, function(p) return p.ticketsAt end)
    local r = { by = out, players = P, lines = #lines, lists = lists }
    trophied.d, trophied.ver, trophied.r = d, L.ver, r
    return r
end

-- ce que dit la carte d'un joueur : ses chiffres, sa place au classement, ses trophées (détenus) et les exploits
-- qu'il a refaits après leur détenteur (avec son rang : 2 pour le deuxième à l'avoir réussi)
function L.Card(guild, key)
    local tr = L.Trophies(guild)
    local p = tr.players[key]
    local card = { key = key, p = p, lists = tr.lists, lines = tr.lines, held = {}, redone = {} }
    local ranking = L.Ranking(guild).list
    for i, x in ipairs(ranking) do if x.key == key then card.rank, card.of = i, #ranking end end
    for _, id in ipairs(L.TROPHIES) do
        local t = tr.by[id]
        if t.holder and t.holder.key == key then card.held[#card.held + 1] = id
        elseif t.others then
            for i, o in ipairs(t.others) do if o.key == key then card.redone[#card.redone + 1] = { id = id, rank = i + 1 } end end
        end
    end
    return card
end

-- ce joueur a-t-il un addon qui comprend la loterie (2.6.0 ou plus) ; jackpot : le jackpot (2.8.0 ou plus)
function L.Speaks(guild, name, jackpot)
    local v = guild.vers and guild.vers[name]
    local a, b = (v or ""):match("^(%d+)%.(%d+)%.%d+$")
    a, b = tonumber(a), tonumber(b)
    if not a then return false end
    local need = jackpot and 8 or 6
    return a > 2 or (a == 2 and b >= need)
end

-- Des entrées à un officier (to), ou à chaque officier connecté qui les comprend ; un envoi n'est
-- jamais repris par d'autres que ses destinataires (item.only). Renvoie les destinataires.
local function Post(entries, to, jackpot)
    if not GBW.Viewer() or not GuildBankWatchDB.settings.sync or not GBW.QueuePost or #entries == 0 then return nil end
    local guild = GBW:GetGuild()
    if not guild then return nil end
    local targets = {}
    if to then targets[1] = to
    else
        for _, name in ipairs(GBW.OnlineViewers()) do if L.Speaks(guild, name, jackpot) then targets[#targets + 1] = name end end
    end
    if #targets == 0 then return nil end
    GBW.QueuePost({ msgs = L.Messages(entries), at = GetServerTime(), to = targets, ti = 1, mi = 1, tries = 0, only = true })
    return targets
end

-- Les participants d'un tirage tout juste fait, envoyés avec lui seulement s'ils arrivent avant la fin du
-- défilement chez chaque officier : un message d'addon par seconde, à chacun tour à tour (au-delà, ils
-- tiendraient la file plus d'une minute, et ce qui suit, un nouveau jackpot compris, attendrait).
function L.InTime(guild, dr, withGifts)
    local n = 0
    for _, name in ipairs(GBW.OnlineViewers and GBW.OnlineViewers() or {}) do
        if L.Speaks(guild, name, true) then n = n + 1 end
    end
    return n > 0 and (#L.Messages(Entries(dr, true, withGifts)) + 1) * n * 1.1 <= L.ROLL - 3
end

function L.Share(list, to, withPlayers, withGifts)
    local old, jack = {}, {}
    for _, dr in ipairs(list) do
        local into = (dr.kind == "j") and jack or old
        for _, e in ipairs(Entries(dr, withPlayers, withGifts)) do into[#into + 1] = e end
    end
    local a = (#old > 0) and Post(old, to) or nil
    local b = (#jack > 0) and Post(jack, to, true) or nil
    return a or b
end

-- le jackpot en cours, dit aux officiers (pour qu'aucun n'en lance un autre en même temps)
-- (le temps qui reste, borné à une heure : une 2.10 refuse au-delà, et il ne sert qu'à vérifier l'entrée)
local function NoticeEntry(live, ended)
    local state = ended and "end" or (live.pauseAt and "pause" or "run")
    return table.concat({ "N", live.id, Base(live.by), live.start, state, math.min(3600, math.floor(L.Left(live))) }, "~")
end
function L.Notice(live, ended, to)
    if not live or (not ended and not Mine(live)) then return end
    if not ended and not to then L.noticed = GetTime() end
    Post({ NoticeEntry(live, ended) }, to, true)
end

-- les jackpots en cours chez d'autres officiers : [id] = { by, till (GetTime) }
L.others = {}
function L.Elsewhere()
    local me, now = GBW.Me(), GetTime()
    for id, o in pairs(L.others) do
        if now > o.till then L.others[id] = nil
        elseif o.by ~= me then return o end
    end
    return nil
end

-- Ce qu'a chaque officier de nos changements : stamp compte nos tirages et nos changements (pas ceux
-- reçus) ; given[nom] le dernier qu'il a reçu, quand il avait déjà tous ceux d'avant. logins[nom] : la
-- marque de sa connexion, dans sa présence.
local stamp, given, sent, heard, logins = 0, {}, {}, {}, {}
-- (3.1.0) le résumé de notre registre dit à chaque officier, et ses périodes déjà demandées
local told, pulled = {}, {}
-- (3.2.0) le résumé de nos gagnants dit à chaque officier, ses périodes déjà demandées ; les gagnants
-- reçus d'une ligne qu'on n'a pas encore (elle arrive d'ordinaire juste avant), gardés le temps de la session
local toldW, pulledW, waitingW, waitingN = {}, {}, {}, 0
-- (3.3.0) le résumé de nos listes dit à chaque officier, ses périodes déjà demandées ; les listes que nous lui
-- avons demandées (chacune une fois toutes les 4 minutes)
local toldP, pulledP, wantedP = {}, {}, {}      -- (wantedP : [tirage] = GetTime(), sa liste demandée)
local retried = {}                               -- [tirage] = combien de fois sa liste a été redemandée
local askedOf = {}                               -- [tirage] = l'officier à qui sa liste a été demandée
-- un officier qui comprend les listes (3.3.0 ou plus)
function L.Lists(guild, name)
    local v = guild and guild.vers and guild.vers[name]
    local a, b = (v or ""):match("^(%d+)%.(%d+)%.%d+$")
    a, b = tonumber(a), tonumber(b)
    return a ~= nil and (a > 3 or (a == 3 and b >= 3))
end
-- le tirage a-t-il été fait par cet officier (son nom est la fin de l'identifiant du tirage, DrawId)
local function Drawer(id, sender)
    local tail = id:match("%.(%w*)$")
    local name = (Base(sender):gsub("[^%w]", ""))
    return tail ~= nil and tail ~= "" and tail == name:sub(1, 16)
end
-- notre résumé, à un officier (et ceux de nos gagnants et de nos listes, qu'une version d'avant ignore)
local function SayBook(d, name)
    told[name] = L.DigestKey(d)
    toldW[name] = L.WDigestKey(d)
    local out = L.MonthEntries(d)
    for _, e in ipairs(L.WinnerSums(d)) do out[#out + 1] = e end
    if L.Lists(GBW:GetGuild(), name) then
        toldP[name] = L.PDigestKey(d)
        for _, e in ipairs(L.ListSums(d)) do out[#out + 1] = e end
    end
    Post(out, name, true)
end
-- le résumé de nos listes seul, à un officier
local function SayLists(d, name)
    toldP[name] = L.PDigestKey(d)
    Post(L.ListSums(d), name, true)
end
-- (3.3.0) des listes demandées à un officier, toujours pas là : leurs périodes lui sont redemandées (il redit
-- lesquelles il a, et elles sont redemandées), trois fois au plus par tirage
L.LIST_RETRY = 300
function L.ListRetry(who, ids)
    local guild = GBW:GetGuild()
    if not guild or not GBW.Viewer() or not (GBW.Online and GBW.Online(who)) then return end
    local d, months, out = L.Data(guild), {}, {}
    for _, xid in ipairs(ids) do
        local e = d.book[xid]
        if e and not e.p and (retried[xid] or 0) < 3 then
            retried[xid] = (retried[xid] or 0) + 1
            local k = MonthOf(xid)
            if k and not months[k] then months[k] = true; out[#out + 1] = string.format("M~%.0f", k) end
        end
    end
    table.sort(out)
    if #out > 0 then Post(out, who, true) end
end
-- (3.3.0) après un tirage fait ici : le résumé de nos listes à chaque officier connecté qui ne l'a pas ; qui n'a
-- pas la liste du tirage la demande
function L.SayListsAll()
    local guild = GBW:GetGuild()
    if not guild or not GBW.Viewer() then return end
    local d = L.Data(guild)
    local key = L.PDigestKey(d)
    for _, name in ipairs(GBW.OnlineViewers and GBW.OnlineViewers() or {}) do
        if L.Lists(guild, name) and toldP[name] ~= key then SayLists(d, name) end
    end
end
-- le résumé de nos gagnants seul, à un officier
local function SayWinners(d, name)
    toldW[name] = L.WDigestKey(d)
    Post(L.WinnerSums(d), name, true)
end

-- un changement de chez nous (un tirage, un lot remis, un fait après le tirage), aux officiers connectés
function L.Changed(dr, withPlayers, withGifts)
    stamp = stamp + 1
    for _, name in ipairs(L.Share({ dr }, nil, withPlayers, withGifts) or {}) do
        if given[name] == stamp - 1 then given[name] = stamp end
    end
end

-- Nos derniers tirages, à un officier dont on entend la présence : la première fois, à chacune de ses
-- nouvelles connexions (ce qu'on lui a envoyé pendant qu'il partait a pu se perdre), quand il n'a pas
-- tous nos changements, quand il revient après un silence de 20 minutes (sa présence se redit tous
-- les quarts d'heure), et au plus tard toutes les 6 h. Et notre jackpot en cours, s'il y en a un.
function GBW.ShareDraws(name, login)
    if not GBW.Viewer() or not GBW.CanSee(name) then return end
    local guild = GBW:GetGuild()
    if not guild or not L.Speaks(guild, name) then return end
    local now = GetTime()
    local back = not heard[name] or now - heard[name] > 1200
    heard[name] = now
    if login and login ~= "" then
        if logins[name] and logins[name] ~= login then back = true end
        logins[name] = login
    end
    local live = L.Live(guild)
    if back and Mine(live) and L.Speaks(guild, name, true) then L.Notice(live, false, name) end
    if not back and given[name] == stamp and sent[name] and now - sent[name] < 6 * 3600 then return end
    local list, jack = {}, L.Speaks(guild, name, true)
    for _, dr in ipairs(L.Draws(guild)) do
        if #list < L.SHARE_ALL and (jack or dr.kind ~= "j") then list[#list + 1] = dr end
    end
    if #list > 0 and L.Share(list, name) then sent[name], given[name] = now, stamp end
    -- (3.1.0) après nos tirages (qu'ils arrivent d'abord), le résumé de notre registre du total
    if back then SayBook(L.Data(guild), name) end
end

-- les participants d'un tirage qu'on n'a pas : demandés à celui qui l'a tiré, s'il est là
local asked = {}
function L.Ask(guild, dr)
    local by = dr.by
    if by == GBW.Me() or not L.Speaks(guild, by, dr.kind == "j") then return end
    if asked[dr.id] and GetTime() - asked[dr.id] < 300 then return end
    asked[dr.id] = GetTime()
    Post({ "R~" .. dr.id }, by)
end

-- Les dons d'un tirage reçu, demandés à celui qui l'a tiré quand l'historique en a besoin (« Q~id ») :
-- s'il en garde (il le dit, K) et qu'il est en ligne ; une fois par session et par tirage, une demande
-- toutes les 20 s au plus (la suivante, la vue redessinée à la fin de l'attente).
local giftAsked, giftAskAt, giftLater = {}, nil, false
function L.AskGifts(guild, dr)
    if not guild or not dr or dr.here or dr.kind ~= "j" or not dr.ng or giftAsked[dr.id] or GiftsOf(dr) then return end
    local by = dr.by
    if by == GBW.Me() or not L.Speaks(guild, by, true) or not (GBW.Online and GBW.Online(by)) then return end
    local wait = giftAskAt and 20 - (GetTime() - giftAskAt) or 0
    if wait > 0 then
        if not giftLater then
            giftLater = true
            C_Timer.After(wait + 0.1, function() giftLater = false; GBW.ScheduleRefresh() end)
        end
        return
    end
    if not Post({ "Q~" .. dr.id }, by) then return end
    giftAsked[dr.id], giftAskAt = true, GetTime()
end

-- un nom reçu (sans royaume) : la clé de chez nous (jamais de codes du jeu, « | »)
local function KeyOf(name)
    if type(name) ~= "string" or #name < 2 or #name > 48 or name:find("[~%^:,%-|%c]") then return nil end
    return GBW.FullName(name)
end
local answered = {}             -- [qui|tirage] = GetTime() : ses participants lui ont été envoyés
local warned = {}               -- [tirage] = true : déjà dit dans la discussion

-- (3.3.0) Un morceau de la liste d'un tirage, reçu d'un officier (f : L~id~tickets~participants~morceau~morceaux~
-- noms) ; vrai quand la liste entière entre au registre. Les morceaux attendent dix minutes au plus (50 listes au
-- plus à la fois). La liste n'entre qu'entière et juste : chaque nom valide et une seule fois, ses tickets font le
-- total annoncé, ceux qui en ont font le nombre de participants, les gagnants connus d'un tirage complet y sont
-- avec au moins un ticket, et elle va avec le tirage si on l'a. Celle d'un tirage fait ici n'est jamais
-- remplacée. Celle de l'officier qui a fait le tirage fait foi : elle remplace toute autre ; celle d'un autre
-- officier n'entre que si on l'a demandée et qu'on n'en a aucune (e.pd : la liste vient de qui a fait le tirage).
local partsP, partsN = {}, 0
local laterX, laterN = {}, 0      -- [qui|tirage] = GetTime() : sa liste, à demander quand sa ligne arrive (dix minutes)
function L.ListIn(d, sender, id, f, held)
    local e = d.book[id]
    local tickets, n, k, of = tonumber(f[3]), tonumber(f[4]), tonumber(f[5]), tonumber(f[6])
    if not (e and not e.ph and tickets and n and k and of and tickets % 1 == 0 and n % 1 == 0 and k % 1 == 0 and of % 1 == 0
        and n >= 1 and n <= 5000 and tickets >= n and tickets <= 10000000 and of >= 1 and of <= 200 and k >= 1 and k <= of) then
        return false
    end
    local now, key = GetTime(), sender .. "|" .. id
    local buf = partsP[key]
    if buf and (buf.tickets ~= tickets or buf.n ~= n or buf.of ~= of or now - buf.at > 600) then
        partsP[key], partsN, buf = nil, partsN - 1, nil
    end
    if not buf then
        if partsN >= 50 then
            for k2, b in pairs(partsP) do if now - b.at > 600 then partsP[k2], partsN = nil, partsN - 1 end end
            if partsN >= 50 then return false end
        end
        buf = { tickets = tickets, n = n, of = of, got = 0, s = {}, at = now }
        partsP[key], partsN = buf, partsN + 1
    end
    if not buf.s[k] then buf.s[k], buf.got = f[7], buf.got + 1 end
    if buf.got < of then return false end
    partsP[key], partsN = nil, partsN - 1
    local items, seen, sum, count, has, gold = {}, {}, 0, 0, {}, 0
    for i = 1, of do
        for _, x in ipairs(Split(buf.s[i], ",")) do
            local name, gv, tk = x:match("^(.+):(%d+):(%d+)$")
            local pk = KeyOf(name)
            gv, tk = tonumber(gv), tonumber(tk)
            if not pk or seen[pk] or not gv or gv > 1e11 or tk > 10000000 or #items >= 5000 then return false end
            seen[pk] = true
            sum, gold = sum + tk, gold + gv
            if tk >= 1 then count, has[pk] = count + 1, true end
            items[#items + 1] = Base(pk) .. ":" .. string.format("%.0f", gv) .. ":" .. string.format("%.0f", tk)
        end
    end
    if sum ~= tickets or count ~= n then return false end
    if e.w and e.w.h then for _, wk in ipairs(e.w.k) do if not has[wk] then return false end end end
    if held and (held.tickets ~= tickets or held.n ~= n) then return false end
    table.sort(items)
    local s = table.concat(items, ",")
    if held and held.kind == "j" and held.pot and gold ~= held.pot then return false end
    local drawer = Drawer(id, sender)
    local mine = held and ListOf(held)
    if mine and mine ~= s and not drawer then return false end
    if e.p == s then
        if drawer and not e.pd then e.pd = true end
        return false
    end
    if e.p and not drawer then return false end
    if not e.p and not drawer and not (wantedP[id] and GetTime() - wantedP[id] < 900 and askedOf[id] == sender) then return false end
    e.p, e.pd = s, drawer or nil
    return true
end

-- un tirage reçu (jackpot ou loterie d'avant), contrôlé ; nil s'il ne tient pas
local function Received(f, now, j)
    local id = f[2]
    local when = function(v, lo) v = tonumber(v); return v and v >= lo and v <= now + 300 and v or nil end
    local t = when(f[3], now - 400 * 86400)
    local by = KeyOf(f[4])
    local rules = j and DecodeJ(f[9]) or DecodeRules(f[9])
    local srev, drev = t and when(f[6], t - 300), t and when(f[8], t - 300)
    local done = tonumber(f[7])
    if done and done ~= 0 then done = t and when(done, t - 300) end
    local n, tickets, each = tonumber(f[10]), tonumber(f[11]), tonumber(f[12])
    if not (t and by and rules and srev and drev and done and n and tickets and each and (f[5] == "ok" or f[5] == "x")
        and n >= 1 and n <= 5000 and tickets >= n and tickets <= 10000000 and each > 0 and each <= 1e11) then return nil end
    local dr = { id = id, t = t, by = by, rules = rules, n = n, tickets = tickets, each = each, winners = {},
        players = {}, state = f[5], srev = srev, done = done, drev = drev }
    if j then
        local start, pot = tonumber(f[13]), tonumber(f[14])
        local said = tonumber(f[15])
        if not (start and pot and start <= t and t - start <= 30 * 86400 + L.DUR_MAX and pot >= each and pot <= 1e11 and said
            and (said == 0 or (said >= start and said <= now + 300))) then return nil end
        dr.kind, dr.start, dr.pot, dr.flags = "j", start, pot, {}
        if said > 0 then dr.said = said end
    else
        local since, ack = tonumber(f[13]), tonumber(f[14])
        if f[13] ~= "" and not (since and since >= 0 and since <= t) then return nil end
        if ack == 0 then ack = nil elseif ack and not (ack > 0 and ack <= t) then return nil end
        dr.since, dr.ack = since, ack
    end
    return dr
end

-- Des tirages reçus d'un officier : les nouveaux entrent ; l'état et le lot remis les plus récents de
-- chacun gagnent, chacun de son côté (à révision égale, l'annulation et le lot remis : les deux
-- officiers finissent avec le même). Et les jackpots en cours chez lui.
function GBW.TakeDraws(sender, text)
    if not GBW.Viewer() or not GBW.CanSee(sender) then return end
    local guild = GBW:GetGuild()
    if not guild then return end
    local d = L.Data(guild)
    local byId = {}
    for _, dr in ipairs(d.draws) do byId[dr.id] = dr end
    local now, changed, replied, me, fresh, grown = GetServerTime(), false, false, GBW.Me(), {}, {}
    local repliedQ = false
    local theirs, asked = nil, nil                  -- (3.1.0) ses résumés de période ; les périodes qu'il demande
    local theirsW, askedW = nil, nil                -- (3.2.0) ses résumés de gagnants ; les périodes qu'il demande
    local theirsP, askedP, wantX, askedX = nil, nil, nil, nil   -- (3.3.0) ses résumés de listes, ses demandes
    local from = Base(sender)                     -- (qui envoie)
    for e in (text .. "^"):gmatch("([^%^]*)%^") do
        local f = Split(e, "~")
        local id = f[2]
        if id and (#id > 40 or not id:find("^%d+%.%w*$")) then id = nil end
        local tag = f[1]
        if ((tag == "D" and #f == 14) or (tag == "J" and #f == 15)) and id then
            local got = Received(f, now, tag == "J")
            local mine = byId[id]
            if got and not mine then
                d.draws[#d.draws + 1] = got
                byId[id] = got
                fresh[#fresh + 1] = got
                got.via = from                   -- (qui nous l'a apporté : ses faits sont acceptés de lui aussi)
                changed = true
            elseif got and (mine.kind == "j") == (tag == "J") then
                if mine.since == nil and got.since then mine.since, mine.ack = got.since, got.ack; changed = true end
                if got.said and not mine.said then mine.said = got.said; changed = true end
                if got.srev > (mine.srev or 0) or (got.srev == mine.srev and got.state > mine.state) then
                    mine.state, mine.srev, mine.sby = got.state, got.srev, nil
                    changed = true
                end
                if got.drev > (mine.drev or 0) or (got.drev == mine.drev and got.done > (mine.done or 0)) then
                    mine.done, mine.drev, mine.dby = got.done, got.drev, nil
                    changed = true
                end
            end
        elseif tag == "W" and #f == 4 and id then
            local dr, key, prize = byId[id], KeyOf(f[3]), tonumber(f[4])
            -- (jamais pour un tirage fait sur ce PC, jamais plus de gagnants que de participants)
            local most = dr and ((dr.kind == "j") and 1 or math.min(3, dr.rules.winners or 3, dr.n or 3))
            if dr and not dr.here and key and prize and prize > 0 and prize <= 1e11 and #dr.winners < most then
                local have = false
                for _, w in ipairs(dr.winners) do if w.key == key then have = true end end
                if not have then dr.winners[#dr.winners + 1] = { key = key, prize = prize }; changed = true end
            end
        elseif tag == "B" and #f == 8 and id then
            -- qui : seulement pour l'état et le lot remis que nous avons, aux mêmes révisions
            local dr = byId[id]
            if dr then
                local sby, dby = KeyOf(f[5]), KeyOf(f[8])
                -- (à révision égale, deux noms : le plus petit, chez tous)
                if sby and tonumber(f[3]) == dr.srev and f[4] == dr.state and (dr.sby == nil or sby < dr.sby) then
                    dr.sby = sby
                    changed = true
                end
                if dby and tonumber(f[6]) == dr.drev and tonumber(f[7]) == dr.done and (dr.dby == nil or dby < dr.dby) then
                    dr.dby = dby
                    changed = true
                end
            end
        elseif tag == "F" and #f == 6 and id then
            -- un fait : de celui qui a tiré, ou de l'officier qui nous a apporté le tirage
            local dr, k, a, b = byId[id], f[3], tonumber(f[5]), tonumber(f[6])
            local named = (k == "w" or k == "p" or k == "a")
            local key = named and KeyOf(f[4]) or nil
            local source = dr and (Base(dr.by) == from or dr.via == from)
            if dr and source and dr.kind == "j" and not dr.here and a and b and a >= 0 and b >= 0 and a <= 1e11 and b <= 1e11
                and (k == "g" or k == "l" or k == "u" or k == "f" or k == "n" or key) and (named or f[4] == "") and #(dr.flags or {}) < 200 then
                dr.flags = dr.flags or {}
                local have
                for _, x in ipairs(dr.flags) do if x.k == k and x.key == key then have = x end end
                if have then
                    -- (ce qui a été retiré depuis le tirage ne fait que grandir ; le reste ne change pas)
                    if k == "a" and a > have.a then have.a, have.b = a, b; changed = true end
                else
                    dr.flags[#dr.flags + 1] = { k = k, key = key, a = a, b = b }
                    changed = true
                end
            end
        elseif tag == "N" and #f == 6 and id then
            -- (seulement de celui qui le fait tourner)
            local by, start, left = KeyOf(f[3]), tonumber(f[4]), tonumber(f[6])
            if by and by ~= me and Base(by) == from and start and left and left >= 0 and left <= L.DUR_MAX then
                if f[5] == "end" then L.others[id] = nil
                elseif f[5] == "run" or f[5] == "pause" then L.others[id] = { by = by, till = GetTime() + 180 } end
                changed = true
            end
        elseif tag == "O" and #f == 3 and id then
            local dr = byId[id]
            if dr and not dr.here and dr.kind ~= "j" then
                dr.out = dr.out or {}
                local have = {}
                for _, o in ipairs(dr.out) do if type(o) == "table" then have[o.key] = true end end
                for _, x in ipairs(Split(f[3], ",")) do
                    local name, g = x:match("^(.+):(%d+)$")
                    local key = KeyOf(name)
                    g = tonumber(g)
                    if key and g and g <= 1e11 and not have[key] and #dr.out < 500 then
                        dr.out[#dr.out + 1] = { key = key, given = g }
                        have[key] = true
                        changed = true
                    end
                end
            end
        elseif tag == "P" and #f == 3 and id then
            local dr = byId[id]
            if dr and not dr.here then
                dr.players = dr.players or {}
                local have, least = {}, (dr.kind == "j") and 0 or 1
                for _, p in ipairs(dr.players) do have[p.key] = true end
                for _, x in ipairs(Split(f[3], ",")) do
                    local name, gv, tk = x:match("^(.+):(%d+):(%d+)$")
                    local key = KeyOf(name)
                    gv, tk = tonumber(gv), tonumber(tk)
                    if key and not have[key] and #dr.players < 5000 and gv <= 1e11 and tk >= least and tk <= 10000000 then
                        dr.players[#dr.players + 1] = { key = key, given = gv, tickets = tk }
                        have[key] = true
                        changed = true
                        grown[dr] = true
                    end
                end
            end
        elseif tag == "K" and #f == 3 and id then
            -- combien un tirage garde de dons (2.19.2) : de celui qui l'a tiré seulement
            local dr, total = byId[id], tonumber(f[3])
            local source = dr and Base(dr.by) == from
            if dr and source and dr.kind == "j" and not dr.here and total and total % 1 == 0 and total >= 1
                and total <= 5000 and dr.ng == nil then
                dr.ng = total
                changed = true
            end
        elseif tag == "G" and #f == 5 and id then
            -- des dons (2.19.2) : de celui qui a tiré seulement ; à leur rang, chacun une seule fois, tous du
            -- même nombre ; l'heure de la ligne de chacun, du lancement à une heure après le tirage (0 : rien)
            local dr, first, total = byId[id], tonumber(f[3]), tonumber(f[4])
            local source = dr and Base(dr.by) == from
            if dr and source and dr.kind == "j" and not dr.here and dr.start and dr.t and first and total
                and first % 1 == 0 and total % 1 == 0 and first >= 1 and first <= total and total <= 5000
                and (dr.ng == nil or dr.ng == total) then
                dr.ng, dr.gifts = total, dr.gifts or {}
                for j, x in ipairs(Split(f[5], ",")) do
                    local name, a, t = x:match("^(.+):(%d+):(%d+)$")
                    local key, k = KeyOf(name), first + j - 1
                    a, t = tonumber(a), tonumber(t)
                    if key and a and t and k <= total and a >= 1 and a <= 1e11 and not dr.gifts[k] then
                        if t < dr.start or t > dr.t + L.LATE then t = nil end
                        dr.gifts[k] = { key = key, a = a, t = t }
                        changed = true
                    end
                end
            end
        elseif tag == "Q" and #f == 2 and id and not repliedQ then
            -- ses dons (2.19.2), demandés pour l'historique : une demande par message, une réponse par
            -- officier et par tirage toutes les 4 minutes
            repliedQ = true
            local dr, k = byId[id], sender .. "|Q|" .. id
            if dr and dr.kind == "j" and dr.here and dr.ng and dr.gifts and not (answered[k] and GetTime() - answered[k] < 240) then
                answered[k] = GetTime()
                local out = { "K~" .. dr.id .. "~" .. dr.ng }
                GiftEntries(out, dr)
                Post(out, sender, true)
            end
        elseif tag == "R" and #f == 2 and id and not replied then
            -- une demande par message, une réponse par officier et par tirage toutes les 4 minutes
            replied = true
            local dr, k = byId[id], sender .. "|" .. id
            if dr and dr.players and #dr.players > 0 and not (answered[k] and GetTime() - answered[k] < 240) then
                answered[k] = GetTime()
                Post(Entries(dr, true), sender, dr.kind == "j")
            end
        elseif tag == "Y" and #f == 4 then
            -- (3.1.0) le résumé d'une période du registre du total d'un officier
            local k, n, h = tonumber(f[2]), tonumber(f[3]), tonumber(f[4])
            if k and n and h and k % 1 == 0 and n % 1 == 0 and h % 1 == 0 and k >= 0 and k < 1e6 and n >= 1
                and n <= L.BOOK_MAX and h >= 0 and h < 4294967296 then
                theirs = theirs or {}
                theirs[k] = L.Sig({ n, h })
            end
        elseif tag == "Z" and #f == 2 then
            -- (3.1.0) les lignes d'une période, demandées
            local k = tonumber(f[2])
            if k and k % 1 == 0 and k >= 0 and k < 1e6 then asked = asked or {}; asked[k] = true end
        elseif tag == "V" and #f == 4 then
            -- (3.2.0) le résumé des gagnants d'une période du registre d'un officier
            local k, n, h = tonumber(f[2]), tonumber(f[3]), tonumber(f[4])
            if k and n and h and k % 1 == 0 and n % 1 == 0 and h % 1 == 0 and k >= 0 and k < 1e6 and n >= 1
                and n <= L.BOOK_MAX and h >= 0 and h < 4294967296 then
                theirsW = theirsW or {}
                theirsW[k] = L.Sig({ n, h })
            end
        elseif tag == "U" and #f == 2 then
            -- (3.2.0) les gagnants d'une période, demandés
            local k = tonumber(f[2])
            if k and k % 1 == 0 and k >= 0 and k < 1e6 then askedW = askedW or {}; askedW[k] = true end
        elseif tag == "H" and (#f == 4 or (#f == 5 and f[5] == "1")) and id then
            -- (3.2.0) les gagnants d'une ligne du registre : les lots qu'ils se partagent, leurs noms (trois au
            -- plus, chacun une fois), « 1 » s'ils viennent d'un tirage complet chez celui qui les envoie
            local a, names, keys, seen, h = tonumber(f[3]), Split(f[4], ","), {}, {}, f[5] == "1"
            local good = a and a % 1 == 0 and a >= 1 and a <= 1e11 and #names >= 1 and #names <= 3
            for _, name in ipairs(good and names or {}) do
                local key = KeyOf(name)
                if not key or seen[key] then good = false break end
                seen[key] = true
                keys[#keys + 1] = key
            end
            if good then
                local e = d.book[id]
                if e and a <= e.a then
                    if L.WinnersIn(d, id, a, keys, byId[id], h) then changed = true end
                else
                    -- (sa ligne pas encore là, ou ses lots pas encore montés : en attente dix minutes, quatre au
                    -- plus par ligne, essayés dans l'ordre quand elle les porte ; on ne sait pas avant lesquels
                    -- sont bons. Plus de place : la période de cette ligne sera redemandée au prochain résumé)
                    local list = waitingW[id]
                    if waitingN < 500 and (not list or #list < 4) then
                        if not list then list = {}; waitingW[id] = list end
                        list[#list + 1], waitingN = { a = a, k = keys, h = h, at = GetTime() }, waitingN + 1
                    else
                        pulledW[sender .. "|W|" .. MonthOf(id)] = nil
                    end
                end
            end
        elseif tag == "S" and #f == 4 then
            -- (3.3.0) le résumé des listes d'une période du registre d'un officier
            local k, n, h = tonumber(f[2]), tonumber(f[3]), tonumber(f[4])
            if k and n and h and k % 1 == 0 and n % 1 == 0 and h % 1 == 0 and k >= 0 and k < 1e6 and n >= 1
                and n <= L.BOOK_MAX and h >= 0 and h < 4294967296 then
                theirsP = theirsP or {}
                theirsP[k] = L.Sig({ n, h })
            end
        elseif tag == "M" and #f == 2 then
            -- (3.3.0) les tirages d'une période dont on a la liste, demandés
            local k = tonumber(f[2])
            if k and k % 1 == 0 and k >= 0 and k < 1e6 then askedP = askedP or {}; askedP[k] = true end
        elseif tag == "I" and #f == 3 then
            -- (3.3.0) les tirages d'une période dont il a la liste : ceux dont la ligne est là sans liste, demandés ;
            -- ceux dont la ligne n'est pas encore là (elle arrive d'ordinaire juste après), demandés à son arrivée
            local k = tonumber(f[2])
            if k and k % 1 == 0 and k >= 0 and k < 1e6 then
                for _, x in ipairs(Split(f[3], ",")) do
                    if #x <= 40 and x:find("^%d+%.%w*$") and MonthOf(x) == k then
                        local e = d.book[x]
                        if e and not e.x and (not e.p or (not e.ph and not e.pd and Drawer(x, sender))) then wantX = wantX or {}; wantX[x] = true
                        elseif not e and laterN < 500 and not laterX[sender .. "|" .. x] then
                            laterX[sender .. "|" .. x], laterN = GetTime(), laterN + 1
                        end
                    end
                end
            end
        elseif tag == "X" and #f == 2 and id then
            -- (3.3.0) la liste d'un tirage, demandée
            askedX = askedX or {}
            askedX[id] = true
        elseif tag == "L" and #f == 7 and id then
            -- (3.3.0) un morceau de la liste d'un tirage
            if L.ListIn(d, sender, id, f, byId[id]) then changed = true end
        elseif tag == "T" and (#f == 5 or #f == 6) and id then
            -- (3.1.0) une ligne du registre : ses lots, la révision de son état, son état ; l'heure du tirage
            -- est dans son id
            local a, r, t = tonumber(f[3]), tonumber(f[4]), tonumber(id:match("^(%d+)%."))
            local c = f[6] and tonumber(f[6])
            if a and r and t and a % 1 == 0 and r % 1 == 0 and a >= 1 and a <= 1e11 and (f[5] == "ok" or f[5] == "x")
                and t >= 1500000000 and t <= now + 300 and r >= t - 300 and r <= now + 300
                and (f[6] == nil or (c and c % 1 == 0 and c > a and c <= 1e11))
                and BookIn(d, id, a, r, f[5] == "x", byId[id], c) then
                changed = true
            end
        end
    end
    -- (3.1.0) le registre du total : les lignes des périodes demandées (chacune une fois par minute au plus,
    -- à chacun) ; les périodes d'un résumé qui ne sont pas les nôtres : demandées (une fois pour ce résumé ;
    -- pas quand le registre est plein), et notre résumé redit (une fois tant qu'il ne change pas). Rien ne
    -- se renvoie sans fin.
    if asked then
        local months, any = {}, false
        for k in pairs(asked) do
            local key = sender .. "|Z|" .. k
            if not (answered[key] and GetTime() - answered[key] < 60) then answered[key], months[k], any = GetTime(), true, true end
        end
        if any then Post(L.BookEntries(d, months), sender, true) end
    end
    if theirs then
        local mine, want, differ = L.Months(d), {}, false
        for k, sig in pairs(theirs) do
            if not mine[k] or L.Sig(mine[k]) ~= sig then
                differ = true
                local key = sender .. "|" .. k
                if pulled[key] ~= sig then pulled[key] = sig; want[#want + 1] = string.format("Z~%.0f", k) end
            end
        end
        table.sort(want)
        if #want > 0 and L.BookSize(d) < L.BOOK_MAX then Post(want, sender, true) end
        if differ and told[sender] ~= L.DigestKey(d) then SayBook(d, sender) end
    end
    -- (3.2.0) les gagnants : reçus avant leur ligne ou avant que ses lots montent, ils entrent dès qu'elle les
    -- porte ; ceux des périodes demandées (une fois par minute au plus, à chacun) ; les périodes d'un résumé qui
    -- ne sont pas les nôtres demandées (une fois pour ce résumé), et notre résumé redit (une fois tant qu'il ne
    -- change pas)
    if waitingN > 0 then
        -- (les lignes des tirages reçus dans ce message, d'abord : leurs gagnants peuvent y être aussi)
        if changed then L.Book(d) end
        local clock = GetTime()
        for wid, list in pairs(waitingW) do
            local e = d.book[wid]
            local move = false
            for _, w in ipairs(list) do
                if (e and w.a <= e.a) or clock - w.at > 600 then move = true break end
            end
            if move then
                local keep = {}
                for _, w in ipairs(list) do
                    if e and w.a <= e.a then
                        if L.WinnersIn(d, wid, w.a, w.k, byId[wid], w.h) then changed = true end
                        waitingN = waitingN - 1
                    elseif clock - w.at > 600 then waitingN = waitingN - 1
                    else keep[#keep + 1] = w end
                end
                waitingW[wid] = (#keep > 0) and keep or nil
            end
        end
    end
    if askedW then
        local months, any = {}, false
        for k in pairs(askedW) do
            local key = sender .. "|U|" .. k
            if not (answered[key] and GetTime() - answered[key] < 60) then answered[key], months[k], any = GetTime(), true, true end
        end
        if any then Post(L.WinnerLines(d, months), sender, true) end
    end
    if theirsW then
        local mine, want, differ = L.WMonths(d), {}, false
        for k, sig in pairs(theirsW) do
            if not mine[k] or L.Sig(mine[k]) ~= sig then
                differ = true
                local key = sender .. "|W|" .. k
                if pulledW[key] ~= sig then pulledW[key] = sig; want[#want + 1] = string.format("U~%.0f", k) end
            end
        end
        table.sort(want)
        if #want > 0 then Post(want, sender, true) end
        if differ and toldW[sender] ~= L.WDigestKey(d) then SayWinners(d, sender) end
    end
    -- (3.3.0) les listes : celles qu'il demande (chacune une fois toutes les 4 minutes, 20 par message au plus) ;
    -- les tirages d'une période dont on a la liste (une fois par minute) ; ceux dont il a la liste et pas nous,
    -- demandés (chacun une fois toutes les 4 minutes) ; les périodes d'un résumé qui ne sont pas les nôtres,
    -- demandées (une fois pour ce résumé), et notre résumé redit (une fois tant qu'il ne change pas)
    if changed then L.Book(d) end
    if askedX then
        local out, n, low = {}, 0, ns.RS and ns.RS.Queue
        for xid in pairs(askedX) do
            local key, e = sender .. "|X|" .. xid, d.book[xid]
            if n < 20 and e and e.p and not (answered[key] and GetTime() - answered[key] < 240) then
                answered[key], n = GetTime(), n + 1
                if low then ns.RS.Queue(sender, L.Messages(L.ListEntries(d, xid)), "L|" .. xid)
                else for _, x in ipairs(L.ListEntries(d, xid)) do out[#out + 1] = x end end
            end
        end
        if #out > 0 then Post(out, sender, true) end
    end
    if askedP then
        local out = {}
        for k in pairs(askedP) do
            local key = sender .. "|M|" .. k
            if not (answered[key] and GetTime() - answered[key] < 60) then
                answered[key] = GetTime()
                for _, x in ipairs(L.ListIds(d, k)) do out[#out + 1] = x end
            end
        end
        if #out > 0 then Post(out, sender, true) end
    end
    if laterN > 0 then
        local clock = GetTime()
        for lk, at in pairs(laterX) do
            local who, xid = lk:match("^(.-)|(.+)$")
            if clock - at > 600 then laterX[lk], laterN = nil, laterN - 1
            elseif who == sender and d.book[xid] then
                laterX[lk], laterN = nil, laterN - 1
                if not d.book[xid].p then wantX = wantX or {}; wantX[xid] = true end
            end
        end
    end
    if wantX then
        local out, ids = {}, {}
        for xid in pairs(wantX) do
            if #out < 20 and not (wantedP[xid] and GetTime() - wantedP[xid] < 240) then
                wantedP[xid], askedOf[xid] = GetTime(), sender
                out[#out + 1], ids[#ids + 1] = "X~" .. xid, xid
            end
        end
        table.sort(out)
        if #out > 0 then
            Post(out, sender, true)
            local who = sender
            C_Timer.After(L.LIST_RETRY, function() L.ListRetry(who, ids) end)
        end
    end
    if theirsP then
        -- (une liste restée en morceaux plus de dix minutes, un message perdu : oubliée, et sa période se
        -- redemande à ce résumé)
        local clock = GetTime()
        for pk, buf in pairs(partsP) do
            local who, pid = pk:match("^(.-)|(.+)$")
            if clock - buf.at > 600 then
                partsP[pk], partsN = nil, partsN - 1
                if who == sender then pulledP[sender .. "|P|" .. MonthOf(pid)] = nil end
            end
        end
        local mine, want, differ = L.PMonths(d), {}, false
        for k, sig in pairs(theirsP) do
            if not mine[k] or L.Sig(mine[k]) ~= sig then
                differ = true
                local key = sender .. "|P|" .. k
                if pulledP[key] ~= sig then pulledP[key] = sig; want[#want + 1] = string.format("M~%.0f", k) end
            end
        end
        table.sort(want)
        if #want > 0 then Post(want, sender, true) end
        if differ and toldP[sender] ~= L.PDigestKey(d) then SayLists(d, sender) end
    end
    -- un tirage reçu qui compte une partie des dons d'un des nôtres (tirés sans se connaître) : on le dit
    for _, y in ipairs(fresh) do
        for _, x in ipairs(d.draws) do
            if x.by == me and y.by ~= me and L.Clash(x, y) and not warned[y.id] then
                warned[y.id] = true
                GBW.Print(Tf("Loterie : %s a fait un tirage le %s qui compte une partie des dons de ton tirage du %s. Regarde l'onglet Loterie avant de payer.",
                    GBW.Short(y.by), W.Date("%d/%m à %H h %M", y.t), W.Date("%d/%m", x.t)))
            end
        end
    end
    if changed then
        table.sort(d.draws, function(a, b) if a.t ~= b.t then return a.t > b.t end return a.id > b.id end)
        L.Book(d)
        while #d.draws > L.KEEP do table.remove(d.draws) end
        L.ver = L.ver + 1
        -- un jackpot qui vient d'être tiré chez un autre officier, quand on regarde le jackpot : le même
        -- défilement ici, calé sur l'heure du tirage, dès que tous ses participants sont là ; arrivés trop
        -- tard (les messages d'addon partent un par seconde), le résultat seul, comme avant
        for _, y in ipairs(fresh) do grown[y] = true end
        for y in pairs(grown) do
            local ago = now - (y.t or 0)
            if y.kind == "j" and ago >= 0 and ago < L.ROLL - 1.5 and not L.rolls[y.id] and L.Spins(y) and L.root
                and L.root:IsVisible() and L.mode == "now" and not L.Live(guild) then
                L.rolls[y.id] = GetTime() - ago - 1
                L.mode, L.shown, L.from, L.key = "result", y.id, nil, nil
                C_Timer.After(0, function() UI:Refresh() end)
            end
        end
        GBW.ScheduleRefresh()
    end
end

-- un jackpot resté en cours (un /reload, une déconnexion) : son temps reprend avec la banque
do
    local f = CreateFrame("Frame")
    f:RegisterEvent("PLAYER_ENTERING_WORLD")
    f:SetScript("OnEvent", function()
        local tries = 0
        local function look()
            tries = tries + 1
            local guild = GBW:GetGuild()
            if guild then L.Pending(guild) end
            if guild and L.Live(guild) then L.Arm()
            elseif not guild and tries < 15 then C_Timer.After(2, look) end
        end
        C_Timer.After(2, look)
    end)
end

-- ---------------------------------------------------------------------------
-- Petits éléments de la vue
-- ---------------------------------------------------------------------------
-- Ce dont la largeur se prend sur un texte (une pastille, un bouton rond, une case, une ligne) a sa
-- fonction Fit, relancée au changement de langue (après W.Relabel, qui a remis les textes fixes)
local fits = {}
ns.OnLang(function() for _, f in ipairs(fits) do f:Fit() end end)

-- un choix entre quelques boutons ; thème Doré : la bande segmentée ; Simple : des pastilles.
-- items : { clé, texte français (une clé de ns.Tr), ctx = son contexte }
function L.Seg(parent, items, onPick)
    local g
    if T.dore then
        g = T.Segment(parent, items, onPick)
    else
        g = CreateFrame("Frame", nil, parent)
        g:SetHeight(22)
        g.buttons, g.order = {}, {}
        for _, it in ipairs(items) do
            local key = it[1]
            local b = W.Chip(g, it[2], function() onPick(key) end, it.ctx)
            b.segText, b.segCtx = it[2], it.ctx
            g.buttons[key] = b
            g.order[#g.order + 1] = b
        end
        -- chaque pastille à la largeur de son texte, les unes après les autres (un texte changé par la vue,
        -- un compte, est remis par son rafraîchissement)
        function g:Fit()
            local gap = W.ChipGap()
            local x = W.Poli() and 2 or 0
            for _, b in ipairs(self.order) do
                b:SetLabel(Tr(b.segText, b.segCtx))
                b:ClearAllPoints()
                b:SetPoint("LEFT", self, "LEFT", x, 0)
                x = x + (b:GetWidth() or 40) + gap
            end
            -- (thème Simple poli : les deux unités de marge du fond groupé, des deux côtés)
            self:SetWidth(math.max(1, x - gap + (W.Poli() and 2 or 0)))
        end
        g:Fit()
        W.ChipGroup(g, g.order)
        fits[#fits + 1] = g
    end
    function g:Set(key) for k, b in pairs(self.buttons) do b:SetActive(k == key) end end
    return g
end

-- un bouton rond (un seul choisi parmi plusieurs)
function L.Radio(parent, label, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(18)
    if W.Poli() then
        -- (thème Simple poli : le creux, l'anneau de deux pixels par-dessus, le point au milieu ; le point
        -- de la même parité que l'anneau, pour tomber pile au centre)
        b.hole = W.Sh.Tex(b, "disc", 14, C.input, "ARTWORK", 0)
        b.hole:SetPoint("LEFT", 0, 0)
        b.ring = W.Sh.Tex(b, "ring2", 14, C.edge, "ARTWORK", 1)
        b.ring:SetPoint("CENTER", b.hole, "CENTER", 0, 0)
        b.dot = W.Sh.Tex(b, "disc", 6, C.accent, "ARTWORK", 2)
        b.dot:Match(b.ring)
        b.dot:SetPoint("CENTER", b.hole, "CENTER", 0, 0)
        b.off = { 1, 1, 1, 0.22 }
    else
        b.ring = T.Disc(b, 14, C.edge, "ARTWORK", 0)
        b.ring:SetPoint("LEFT", 0, 0)
        b.hole = T.Disc(b, 12, C.input, "ARTWORK", 1)
        b.hole:SetPoint("CENTER", b.ring, "CENTER", 0, 0)
        b.dot = T.Disc(b, 6, C.accent, "ARTWORK", 2)
        b.dot:SetPoint("CENTER", b.ring, "CENTER", 0, 0)
    end
    b.label = W.Text(b, F.small, C.text)
    b.label:SetPoint("LEFT", b.ring, "RIGHT", 7, 0)
    W.Label(b.label, label)
    function b:Fit() self:SetWidth(math.floor(21 + (self.label:GetStringWidth() or 60) + 4)) end
    b:Fit()
    fits[#fits + 1] = b
    b:SetScript("OnClick", function() onClick() end)
    function b:SetOn(on)
        if on then self.dot:Show() else self.dot:Hide() end
        W.Color(self.label, on and C.text or C.muted)
        local c = on and C.accent or self.off or C.edge
        self.ring:SetVertexColor(c[1], c[2], c[3], c[4] or 1)
    end
    return b
end

-- une case à cocher ; tip : son infobulle (des clés, ou une fonction qui traduit ses lignes)
function L.Check(parent, label, onClick, tip)
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(18)
    b.box = CreateFrame("Frame", nil, b)
    b.box:SetSize(13, 13)
    b.box:SetPoint("LEFT", 0, 0)
    if W.Poli() then
        b.box:SetSize(14, 14)
        b.box.bg, b.box.edge = W.Panel(b.box, C.input, { 1, 1, 1, 0.22 }, 4)
        b.fill = W.Sh.Tex(b.box, "check", 10, { 0.10, 0.08, 0.03, 1 }, "OVERLAY")
        b.fill:Match(14)
        b.fill:SetPoint("CENTER", 0, 0)
        b.poli = true
    else
        b.box.bg = W.Rect(b.box, C.input)
        b.box.bg:SetAllPoints()
        b.box.edge = W.Border(b.box, C.edge)
        b.fill = W.Rect(b.box, C.accent, "ARTWORK")
        b.fill:SetPoint("TOPLEFT", 3, -3)
        b.fill:SetPoint("BOTTOMRIGHT", -3, 3)
    end
    b.label = W.Text(b, F.small, C.text)
    b.label:SetPoint("LEFT", b.box, "RIGHT", 7, 0)
    W.Label(b.label, label)
    function b:Fit() self:SetWidth(math.floor(20 + (self.label:GetStringWidth() or 60) + 4)) end
    b:Fit()
    fits[#fits + 1] = b
    b:SetScript("OnClick", function() onClick() end)
    if tip then
        b:SetScript("OnEnter", function(self) W.Tip(self, tip, "ANCHOR_BOTTOM") end)
        b:SetScript("OnLeave", function(self) W.Untip(self) end)
    end
    function b:SetOn(on)
        if on then self.fill:Show() else self.fill:Hide() end
        if self.poli then
            self.box.bg:SetColor(on and C.accent or C.input)
            self.box.edge:SetColor(on and C.accent or { 1, 1, 1, 0.22 })
        else
            self.box.edge:SetColor(on and C.accent or C.edge)
        end
        W.Color(self.label, on and C.text or C.muted)
    end
    return b
end

-- un nombre lu (tapé, collé) : « 1 234 » et « 1,234 » valent 1234
local function Number(text) return tonumber(((text or ""):gsub("[%s,]", ""):gsub("\194\160", ""))) end
L.Number = Number

-- un nombre à taper ; onChange(n) à chaque chiffre tapé
function L.Num(parent, w, onChange)
    local box = CreateFrame("Frame", nil, parent)
    box:SetSize(w, 22)
    box.bg, box.edge = W.Panel(box, C.input, C.edge, 5)
    local e = CreateFrame("EditBox", nil, box)
    e:SetPoint("TOPLEFT", 4, 0)
    e:SetPoint("BOTTOMRIGHT", -6, 0)
    e:SetAutoFocus(false)
    e:SetNumeric(true)
    e:SetMaxLetters(6)
    e:SetFontObject(F.body)
    e:SetJustifyH("RIGHT")
    e:SetTextColor(C.text[1], C.text[2], C.text[3], 1)
    e:SetScript("OnTextChanged", function(self, user) if user then onChange(Number(self:GetText()) or 0) end end)
    e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    e:SetScript("OnEditFocusGained", function() box.edge:SetColor(C.focus) end)
    e:SetScript("OnEditFocusLost", function(self)
        box.edge:SetColor(C.edge)
        if box.fix then self:SetText(tostring(box.fix())) end        -- (ce qui compte vraiment, une fois tapé)
    end)
    box.edit = e
    function box:Set(v) e:SetText(tostring(v or 0)) end
    return box
end

-- un texte avant et après un nombre : « 1 ticket tous les [10] po donnés » (des clés ; un signe seul,
-- « % », tel quel)
local function IsWord(s) return s ~= "" and s:find("[%a\128-\255]") ~= nil end
local function Word(s) return IsWord(s) and Tr(s) or s end
function L.Line(parent, before, w, after, onChange)
    local f = CreateFrame("Frame", nil, parent)
    f:SetHeight(24)
    f.w, f.afterKey = w, after or ""
    if before and before ~= "" then
        f.before = W.Text(f, F.small, C.text)
        f.before:SetPoint("LEFT", 0, 0)
        W.Label(f.before, before)
    end
    f.num = L.Num(f, w, onChange)
    f.after = W.Text(f, F.small, C.text)
    f.after:SetPoint("LEFT", f.num, "RIGHT", 6, 0)
    if IsWord(f.afterKey) then W.Label(f.after, f.afterKey) else f.after:SetText(f.afterKey) end
    -- (la largeur prise sur le texte d'après tel que posé : la vue peut le changer, « minute »)
    function f:Fit()
        local x = 0
        if self.before then x = math.floor((self.before:GetStringWidth() or 40) + 6) end
        self.num:ClearAllPoints()
        self.num:SetPoint("LEFT", self, "LEFT", x, 0)
        local shown = self.after:GetText()
        self.after:SetText(Word(self.afterKey))
        self:SetWidth(math.floor(x + self.w + 6 + (self.after:GetStringWidth() or 40)))
        self.after:SetText(shown)
    end
    f:Fit()
    fits[#fits + 1] = f
    function f:SetEnabled(on)
        W.Color(self.after, on and C.text or C.muted)
        if self.before then W.Color(self.before, on and C.text or C.muted) end
        self.num:SetAlpha(on and 1 or 0.55)
    end
    return f
end

-- une boîte : fond, bord (thème Doré : la carte)
function L.Box(parent)
    local b = CreateFrame("Frame", nil, parent)
    if T.dore then T.CardBox(b) else
        b.bg, b.edge = W.Panel(b, C.panel, C.cardEdge, 8)
        if b.bg.Shade and W.Poli() then b.bg:Shade({ 0.098, 0.110, 0.130, 1 }, { 0.086, 0.094, 0.114, 1 }) end
    end
    return b
end

-- une pastille d'état : un point de couleur et un mot (la banque ouverte ou fermée)
local function Pill(parent)
    local p = CreateFrame("Frame", nil, parent)
    p:SetHeight(22)
    p.bg, p.edge = W.Panel(p, C.btn, W.Poli() and C.btnEdge or nil, 99)
    p.dot = T.Disc(p, 8, C.green, "ARTWORK")
    p.dot:SetPoint("LEFT", 10, 0)
    p.text = W.Text(p, F.small, C.text)
    p.text:SetPoint("LEFT", p.dot, "RIGHT", 7, 0)
    function p:Set(text, c)
        self.text:SetText(text)
        W.Color(self.text, c)
        self.dot:SetVertexColor(c[1], c[2], c[3], 1)
        self.bg:SetColorTexture(c[1], c[2], c[3], 0.12)
        if self.edge then self.edge:SetColor({ c[1], c[2], c[3], 0.24 }) end
        self:SetWidth(math.floor(10 + 8 + 7 + (self.text:GetStringWidth() or 60) + 12))
    end
    return p
end

local function Show(f, on) if on then f:Show() else f:Hide() end end

-- ---------------------------------------------------------------------------
-- La liste des joueurs (le jackpot en cours, un tirage) et celle des tirages passés
-- ---------------------------------------------------------------------------
L.COLS = {
    { field = "name", label = "Joueur", flex = 1, min = 120 },
    { field = "rank", label = "Rang", w = 104 },
    { field = "given", label = "Donné", w = 100, justify = "RIGHT",
        tip = { "Donné", "Ce que le joueur a laissé à la banque pendant le jackpot : ses dons moins ses retraits." } },
    { field = "tickets", label = "Tickets", w = 70, justify = "RIGHT",
        tip = { "Tickets", "Le nombre de tickets de ce joueur : plus il en a, plus il a de chances." } },
    { field = "chance", label = "Chances de gagner", w = 160, justify = "RIGHT",
        tip = { "Chances de gagner", "La chance de ce joueur d'être tiré : ses tickets sur tous les tickets." } },
}
L.PAST = {
    { field = "date", label = "Date", w = 102 },
    { field = "by", label = "Tiré par", w = 96 },
    { field = "rules", label = "Règles", flex = 1, min = 150 },
    { field = "count", label = "Participants", w = 90, justify = "RIGHT" },
    { field = "winner", label = "Gagnant", w = 118 },
    -- (3.5.1) les chances du gagnant ; la place prise à Règles, qui ne redit plus « Jackpot de » (L.Short), et à Lot
    -- remis ; Participants et Gagnant plus larges qu'avant (en jeu, en Doré, « Participants » et les noms « Prénom
    -- Nom » d'une vingtaine de lettres étaient coupés)
    { field = "odds", label = "Chances", w = 58, justify = "RIGHT",
        tip = { "Chances", "Les chances qu'avait le gagnant d'être tiré : ses tickets sur tous les tickets du tirage. « ? » : la liste des joueurs de ce tirage n'est pas arrivée sur ce PC." } },
    { field = "lot", label = "Lot", w = 70, justify = "RIGHT" },
    { field = "done", label = "Lot remis", w = 78 },
}
-- (3.2.0) le classement des gagnants depuis le début
L.RANK = {
    { field = "place", label = "Rang", w = 26, justify = "CENTER" },     -- (Doré : 40, sa police est plus large)
    { field = "name", label = "Joueur", flex = 1, min = 90 },
    { field = "wins", label = "Victoires", w = 62, justify = "RIGHT" },
    { field = "total", label = "Total gagné", w = 82, justify = "RIGHT" },
    { field = "best", label = "Plus gros lot", w = 86, justify = "RIGHT" },
}
-- les métaux des médailles des trois premiers : l'anneau (Simple), le bord et la face (Doré)
L.METAL = { { 0.87, 0.71, 0.38 }, { 0.78, 0.80, 0.84 }, { 0.82, 0.55, 0.36 } }
L.METAL_DORE = { { { 1, 0.86, 0.36 }, { 0.72, 0.53, 0.10 } }, { { 0.88, 0.90, 0.94 }, { 0.52, 0.56, 0.62 } },
    { { 0.93, 0.60, 0.34 }, { 0.58, 0.32, 0.15 } } }

function L.Make(row)
    row.name = W.Text(row, F.body, C.text)
    row.plus = W.Text(row, F.small, C.green)
    row.rank = W.Text(row, F.small, C.muted)
    row.given = W.Text(row, F.body, C.text, "RIGHT")
    row.tickets = W.Text(row, F.body, C.text, "RIGHT")
    row.chance = W.Text(row, F.body, C.text, "RIGHT")
    row.why = W.Text(row, F.small, C.faint, "RIGHT")
    if W.Poli() then
        row.bar = CreateFrame("Frame", nil, row)
        row.bar:SetHeight(6)
        W.Sh.Box(row.bar, { r = 99, layer = "ARTWORK", fill = C.accent })
        row.glow = W.Sh.Box(row, { r = 4, inset = { 4, 0, 0, 0 }, sub = 1, fill = { C.green[1], C.green[2], C.green[3], 0.10 } }).fill
    else
        row.bar = W.Rect(row, C.accent, "ARTWORK")
        row.bar:SetHeight(6)
        row.glow = W.Rect(row, { C.green[1], C.green[2], C.green[3], 0.10 }, "BACKGROUND", 1)
        row.glow:SetAllPoints()
    end
    row.glow:Hide()
    -- (3.2.0) le gagnant d'un tirage, une fois dévoilé : sa ligne en surbrillance dorée, pour le trouver d'un
    -- coup d'oeil dans la liste (L.Fill la montre avec « (gagnant) », jamais pendant le défilement)
    local gold = T.dore and T.GOLD or C.accent
    if W.Poli() then
        local box = W.Sh.Box(row, { r = 4, inset = { 4, 0, 0, 0 }, sub = 1,
            fill = { gold[1], gold[2], gold[3], 0.10 }, edge = { gold[1], gold[2], gold[3], 0.30 } })
        row.winParts = { box.fill, box.edge }
    else
        local fill = W.Rect(row, { gold[1], gold[2], gold[3], 0.11 }, "BACKGROUND", 1)
        row.winParts = { fill }
        -- (thème Doré : les lignes passent sous la barre de défilement, posée par-dessus elles ; la ligne du
        -- gagnant s'arrête avant elle quand elle est là)
        row.winFill = fill
        local list = row:GetParent()
        if list and list.track and not list.winHooked then
            list.winHooked = true
            local function refit() for _, r in ipairs(list.rows or {}) do if r.FitWinner then r:FitWinner() end end end
            list.track:HookScript("OnShow", refit)
            list.track:HookScript("OnHide", refit)
        end
    end
    function row:FitWinner()
        local fill = self.winFill
        if not fill then return end
        local list = self:GetParent()
        local track = list and list.track
        -- (deux points seulement, sans ambiguïté : en Doré la ligne va jusqu'au bord de la liste et la barre,
        -- large de 8, est à 3 du bord ; la surbrillance s'arrête 2 pixels avant elle, relecture du 2026-12-17)
        fill:ClearAllPoints()
        fill:SetPoint("TOPLEFT", self, "TOPLEFT", 0, 0)
        fill:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", (track and track:IsShown()) and -13 or 0, 0)
    end
    function row:SetWinner(on)
        if on then self:FitWinner() end
        if self.winner == on then return end
        self.winner = on
        for _, part in ipairs(self.winParts) do if on then part:Show() else part:Hide() end end
    end
    row.winner = true
    row:SetWinner(false)
    row:SetScript("OnEnter", function(self) self.hl:Show() end)
    row:SetScript("OnLeave", function(self) self.hl:Hide() end)
    if L.pos then L.PlaceRow(row) end
end

function L.PlaceRow(row)
    UI.PlaceCells(row, L.COLS, L.pos, T.LEFT)
    local nm, tk, ch = L.pos[1], L.pos[4], L.pos[5]
    row.nameX, row.nameW = T.LEFT + nm.x, nm.w
    row.why:ClearAllPoints()
    row.why:SetPoint("LEFT", row, "LEFT", T.LEFT + tk.x, 0)
    row.why:SetWidth(ch.x + ch.w - tk.x)
    row.barX, row.barW = T.LEFT + ch.x, ch.w - 56
end

function L.Fill(row, p)
    if row.SetWinner then row:SetWinner(p.won == true and p.why == nil) end
    row.name:SetText(p.name)
    local out = p.why ~= nil
    W.Color(row.name, out and C.faint or (p.won and (T.dore and T.GOLD or C.accent)) or UI.ClassColor(p.class))
    -- un don qui vient d'arriver : « +50 po » après le nom, la ligne un instant éclairée
    local fl = L.flash
    if p.live and fl and fl.key == p.key and GetTime() - fl.at <= 2 then
        row.plus:SetText((fl.a >= 10000) and ("+" .. L.Gold(fl.a)) or "")
        row.plus:ClearAllPoints()
        row.plus:SetPoint("LEFT", row, "LEFT", (row.nameX or 0) + math.min(row.name:GetStringWidth() or 0, (row.nameW or 120) - 50) + 8, 0)
        row.plus:Show()
        row.glow:Show()
    else
        row.plus:Hide()
        row.glow:Hide()
    end
    row.rank:SetText(p.rank or "")
    W.Color(row.rank, out and C.faint or C.muted)
    row.given:SetText(UI.V.gold.Coin(p.given))
    W.Color(row.given, out and C.faint or C.text)
    if out then
        row.tickets:SetText("")
        row.chance:SetText("")
        row.why:SetText(p.why)
        row.bar:Hide()
    else
        row.tickets:SetText(W.Group(p.tickets))
        row.chance:SetText(Pct(p.chance or 0))
        row.why:SetText("")
        local w = math.floor((row.barW or 100) * (p.chance or 0) / math.max(L.peak or 1, 0.0001) + 0.5)
        if w < 1 then row.bar:Hide() else
            row.bar:ClearAllPoints()
            row.bar:SetPoint("LEFT", row, "LEFT", row.barX or 0, 0)
            row.bar:SetWidth(math.min(w, row.barW or 100))
            row.bar:Show()
        end
    end
end

-- le lot remis : quand, et par qui (undo : le second clic demandé pour le décocher)
function L.PaidText(dr, undo)
    local day = W.Date("%d/%m", dr.done)
    if undo then
        if dr.dby then return Tf("Lot remis le %s par %s : clique encore sur « Lot remis » pour le décocher.", day, GBW.Short(dr.dby)) end
        return Tf("Lot remis le %s : clique encore sur « Lot remis » pour le décocher.", day)
    end
    if dr.dby then return Tf("Lot remis le %s par %s.", day, GBW.Short(dr.dby)) end
    return Tf("Lot remis le %s.", day)
end

-- (3.5.1) les chances qu'avait le gagnant d'un tirage à un seul gagnant (le jackpot ; la loterie d'avant, si elle n'en
-- voulait qu'un) : ses tickets sur tous les tickets, d'après
-- la liste du tirage (comme la carte du gagnant), sinon celle que le registre garde (complète, échangée entre officiers
-- depuis la 3.3.0) ; nil si aucune ne le connaît ici
function L.WinOdds(dr)
    if not dr or #dr.winners ~= 1 or Want(dr) ~= 1 then return nil end
    local key = dr.winners[1].key
    if (dr.tickets or 0) > 0 then
        for _, p in ipairs(dr.players or {}) do
            if p.key == key and (p.tickets or 0) > 0 then return p.tickets / dr.tickets end
        end
    end
    local e = UI.guild and L.Data(UI.guild).book[dr.id]
    if e and e.p then
        local list = Parsed(e.p)
        if list.total > 0 then
            for _, q in ipairs(list) do if q.key == key and q.tickets > 0 then return q.tickets / list.total end end
        end
    end
    return nil
end

-- un tirage passé
function L.PastFill(row, dr)
    row.date:SetText(W.Date("%d/%m à %H h %M", dr.t))
    row.by:SetText(GBW.Short(dr.by))
    row.rules:SetText(L.Short(dr))
    row.count:SetText(W.Group(dr.n))
    local names = {}
    for _, w in ipairs(dr.winners) do names[#names + 1] = GBW.Short(w.key) end
    row.winner:SetText(table.concat(names, ", "))
    row.lot:SetText(UI.V.gold.Coin(dr.each * #dr.winners))
    local gone = dr.state == "x"
    if gone then row.done:SetText(Tr("tirage annulé")); W.Color(row.done, C.faint)
    elseif (dr.done or 0) > 0 then row.done:SetText(Tr("le %s", "paid"):format(W.Date("%d/%m", dr.done))); W.Color(row.done, C.green)
    else row.done:SetText(Tr("pas encore")); W.Color(row.done, C.orange) end
    for _, k in ipairs({ "date", "by", "rules", "count", "winner", "lot" }) do W.Color(row[k], gone and C.faint or C.text) end
    if not gone and UI.guild and L.Conflict(UI.guild, dr) then W.Color(row.date, C.orange) end
    -- (3.5.1) les chances du gagnant, en or ; grisées pour un tirage annulé, « ? » si la liste n'est pas connue ici
    if #dr.winners ~= 1 or Want(dr) ~= 1 then row.odds:SetText("")             -- (plusieurs gagnants, ou qu'on attend)
    else
        local odds = L.WinOdds(dr)
        row.odds:SetText(odds and Pct(odds) or "?")
        W.Color(row.odds, (gone or not odds) and C.faint or (T.dore and T.GOLD or C.accent))
    end
    if not gone and #dr.winners == 1 then
        local m = UI.guild and UI.guild.members[dr.winners[1].key]
        W.Color(row.winner, UI.ClassColor(m and m.c))
    end
end

function L.PastMake(row)
    for _, c in ipairs(L.PAST) do row[c.field] = W.Text(row, (c.field == "odds") and F.body or F.small, C.text, c.justify) end
    row:SetScript("OnEnter", function(self)
        self.hl:Show()
        local dr = self.datum
        if not dr then return end
        W.Tip(self, function(tt)
            tt:SetText(Tf((dr.kind == "j") and "Jackpot du %s" or "Tirage du %s", W.Date("%d/%m/%Y à %H h %M", dr.t)), 1, 1, 1)
            tt:AddLine((dr.kind == "j") and L.JSentence(dr.rules) or L.OldSentence(dr.rules, #dr.winners), 0.8, 0.82, 0.86, true)
            local o = UI.guild and L.Conflict(UI.guild, dr)
            if o then tt:AddLine(L.ClashText(dr, o), 1, 0.63, 0.25, true) end
            if dr.state == "x" then
                tt:AddLine(dr.sby and Tf("Annulé par %s.", GBW.Short(dr.sby)) or Tr("Annulé."), 0.8, 0.82, 0.86)
            elseif (dr.done or 0) > 0 then
                tt:AddLine(L.PaidText(dr), 0.8, 0.82, 0.86)
            end
            tt:AddLine(" ")
            tt:AddLine(Tr("Clic : revoir le gagnant et les participants."), 0.55, 0.58, 0.64)
        end, "ANCHOR_CURSOR")
    end)
    row:SetScript("OnLeave", function(self) self.hl:Hide(); W.Untip(self) end)
    row:SetScript("OnClick", function(self)
        if not self.datum then return end
        L.mode, L.shown, L.from, L.key = "result", self.datum.id, "past", nil
        UI:Refresh()
    end)
    if L.ppos then UI.PlaceCells(row, L.PAST, L.ppos, T.LEFT) end
end

-- (3.2.0) « 1er », « 12e » (en anglais « 1st », « 12th »)
function L.Nth(n)
    if ns.Lang() == "en" then
        local d, h = n % 10, n % 100
        local s = (h >= 11 and h <= 13) and "th" or (d == 1 and "st") or (d == 2 and "nd") or (d == 3 and "rd") or "th"
        return W.Group(n) .. s
    end
    return W.Group(n) .. ((n == 1) and "er" or "e")
end

-- la couleur de classe d'un gagnant ; gris s'il n'est plus dans la guilde
function L.WinnerColor(p)
    local m = UI.guild and UI.guild.members[p.key]
    return (m and not m.left) and UI.ClassColor(m.c) or C.faint
end

-- L'infobulle d'un joueur du classement : ses victoires, son total, son plus gros lot, sa dernière victoire.
-- Pour une stèle (beside), elle s'ouvre à droite du podium, à la hauteur de la stèle.
function L.RankTip(owner, p, beside)
    local m = UI.guild and UI.guild.members[p.key]
    local c = L.WinnerColor(p)
    W.Tip(owner, function(tt)
        tt:SetText(GBW.Short(p.key), c[1], c[2], c[3])
        if m and not m.left and type(m.rn) == "string" and m.rn ~= "" then tt:AddLine(m.rn, 0.6, 0.62, 0.68) end
        tt:AddLine(" ")
        tt:AddDoubleLine(Tr("Victoires"), W.Group(p.wins), 1, 1, 1, 1, 1, 1)
        tt:AddDoubleLine(Tr("Total gagné"), UI.V.gold.Coin(p.total), 1, 1, 1, 1, 1, 1)
        tt:AddDoubleLine(Tr("Plus gros lot"), UI.V.gold.Coin(p.best), 1, 1, 1, 1, 1, 1)
        local old = W.Date("%Y", p.last) ~= W.Date("%Y", GetServerTime())
        tt:AddDoubleLine(Tr("Dernière victoire"), W.Date(old and "%d/%m/%Y" or "%d/%m", p.last), 1, 1, 1, 1, 1, 1)
    end, beside and "ANCHOR_NONE" or "ANCHOR_RIGHT")
    -- (le décalage d'une ancre est dans les unités de l'infobulle, qu'un autre addon peut agrandir)
    local pod = L.podium
    if beside and pod and GameTooltip and GameTooltip.ClearAllPoints then
        local function scale(f) return f.GetEffectiveScale and f:GetEffectiveScale() or 1 end
        local top, ptop = owner:GetTop(), pod:GetTop()
        local dy = (top and ptop) and (top * scale(owner) - ptop * scale(pod)) / scale(GameTooltip) or 0
        GameTooltip:ClearAllPoints()
        GameTooltip:SetPoint("TOPLEFT", pod, "TOPRIGHT", 8 * scale(pod) / scale(GameTooltip), math.floor(dy + 0.5))
    end
end

-- La médaille d'une ligne et son chiffre, au pixel près. Le rond au milieu de la colonne du rang, sur des pixels
-- entiers ; le chiffre centré sur son dessin et pas sur la largeur que le jeu lui donne, qui compte en plus
-- l'espace qui suit le dernier chiffre (deux dixièmes de la taille de la police : mesuré en jeu pour la pastille
-- des Galeux, W.Center). Le chiffre est posé au milieu de la hauteur du rond, ce qui le centre en hauteur.
-- La taille du rond suit la parité des chiffres mesurés en jeu le 2026-12-17 : en Simple (taille 10), des
-- chiffres de 2 et 4 pixels, un rond de 16 (18 avec son bord) ; en Doré (taille 12), de 3, 5 et 4 pixels, une
-- pièce de 15 (17 avec son bord noir).
function L.Medal() return T.dore and 17 or 18 end
function L.MedalDigit(row)
    local md, fs = row.medal, row.medal.num
    local u = (W.Sh and W.Sh.Unit and W.Sh.Unit(md)) or 1
    local px = function(v) return math.floor(v / u + 0.5) end
    local cell, box = px(row.place:GetWidth() or 26), px(L.Medal())
    md:ClearAllPoints()
    md:SetPoint("LEFT", row.place, "LEFT", math.floor((cell - box) / 2) * u, 0)
    local _, size = fs:GetFont()
    local ink = math.max(1, px(fs:GetStringWidth() or 0) - px(0.2 * (size or 10)))
    -- (en Doré, taille 12, le « 1 » de la police étroite du jeu est dessiné un pixel à droite de sa place :
    -- mesuré en jeu le 2026-12-17 ; un pixel de moins pour lui. En Simple, taille 10, il tombe juste)
    local nudge = (T.dore and fs:GetText() == "1") and 1 or 0
    fs:ClearAllPoints()
    fs:SetPoint("LEFT", md, "LEFT", (math.floor((box - ink) / 2) - nudge) * u, 0)
end

-- une ligne du classement : la médaille des trois premiers (Simple : un anneau de métal autour d'un disque
-- sombre ; Doré : une pièce pleine), le numéro des suivants ; la tienne éclairée
function L.RankMake(row)
    for _, c in ipairs(L.RANK) do row[c.field] = W.Text(row, F.small, C.text, c.justify) end
    -- (des ronds posés sur des pixels entiers, de la parité des chiffres du thème : centrés au pixel près ;
    -- L.MedalDigit place le chiffre)
    local size = L.Medal()
    local md = CreateFrame("Frame", nil, row)
    md:SetSize(size, size)
    if T.dore then md.out = T.Disc(md, size, { 0, 0, 0, 1 }, "ARTWORK", 1) end
    md.rim = T.Disc(md, size - 2, { 1, 1, 1, 1 }, "ARTWORK", 2)
    md.face = T.Disc(md, size - 4, { 1, 1, 1, 1 }, "ARTWORK", 3)
    for _, k in ipairs({ "out", "rim", "face" }) do if md[k] then md[k]:SetPoint("CENTER", md, "CENTER", 0, 0) end end
    md.num = W.Text(md, F.tiny, C.text, "LEFT", "OVERLAY")
    if md.num.SetShadowOffset then md.num:SetShadowOffset(0, 0); md.num:SetShadowColor(0, 0, 0, 0) end
    row.medal = md
    row.mine = W.Rect(row, { C.accent[1], C.accent[2], C.accent[3], 0.07 }, "BACKGROUND", 3)
    row.mine:SetAllPoints()
    row.mine:Hide()
    row:SetScript("OnEnter", function(self)
        if self.hl then self.hl:Show() end
        if self.datum then L.RankTip(self, self.datum) end
    end)
    row:SetScript("OnLeave", function(self) if self.hl then self.hl:Hide() end; W.Untip(self) end)
    if L.rpos then UI.PlaceCells(row, L.RANK, L.rpos, T.LEFT) end
end

function L.RankFill(row, p)
    row.name:SetText(GBW.Short(p.key))
    W.Color(row.name, L.WinnerColor(p))
    row.wins:SetText(W.Group(p.wins))
    row.total:SetText(UI.V.gold.Coin(p.total))
    row.best:SetText(UI.V.gold.Coin(p.best))
    W.Color(row.best, C.muted)
    local md = row.medal
    if p.place <= 3 then
        row.place:SetText("")
        local metal = L.METAL[p.place]
        if T.dore then
            local rim, face = L.METAL_DORE[p.place][1], L.METAL_DORE[p.place][2]
            md.rim:SetVertexColor(rim[1], rim[2], rim[3], 1)
            md.face:SetVertexColor(face[1], face[2], face[3], 1)
            W.Color(md.num, { 0.1, 0.07, 0.02, 1 })
        else
            md.rim:SetVertexColor(metal[1], metal[2], metal[3], 0.9)
            md.face:SetVertexColor(0.075 + 0.2 * metal[1], 0.08 + 0.2 * metal[2], 0.09 + 0.2 * metal[3], 1)
            W.Color(md.num, { metal[1], metal[2], metal[3], 1 })
        end
        md.num:SetText(p.place)
        L.MedalDigit(row)
        md:Show()
    else
        md:Hide()
        row.place:SetText(W.Group(p.place))
        W.Color(row.place, C.muted)
    end
    if p.key == GBW.Me() then row.mine:Show() else row.mine:Hide() end
end

-- un tableau : son en-tête et sa liste (thème Doré : dans un puits)
local function Table(parent, cols, rowH, make, fill)
    local t = {}
    if T.dore then
        t.well = T.Well(parent)
        t.host = t.well
    else
        t.host = CreateFrame("Frame", nil, parent)
    end
    t.header = UI.Header(t.host, cols)
    t.list = W.List(t.host, rowH, make, fill)
    if T.dore then T.InWell(t.well, t.header, t.list)
    else
        t.header:SetPoint("TOPLEFT", 0, 0)
        t.header:SetPoint("TOPRIGHT", 0, 0)
        t.list:SetPoint("TOPLEFT", t.header, "BOTTOMLEFT", 0, -2)
        t.list:SetPoint("BOTTOMRIGHT", 0, 0)
        W.Backdrop(t.host, t.header, t.list)
    end
    t.empty = W.Text(t.host, F.body, T.EMPTY, "CENTER")
    t.empty:SetPoint("CENTER", t.list, "CENTER", 0, 0)
    t.empty:SetPoint("LEFT", t.list, "LEFT", 20, 0)
    t.empty:SetPoint("RIGHT", t.list, "RIGHT", -20, 0)
    function t:Place(x, top, bottom)
        local box = self.well or self.host
        box:ClearAllPoints()
        box:SetPoint("TOPLEFT", x, top)
        box:SetPoint("BOTTOMRIGHT", -x, bottom)
    end
    return t
end

-- (3.2.0) le tableau du classement : comme les autres, et dessous une ligne pour ta place
local function RankTable(parent)
    local t = {}
    if T.dore then
        t.well = T.Well(parent)
        t.host = t.well
    else
        t.host = CreateFrame("Frame", nil, parent)
    end
    t.header = UI.Header(t.host, L.RANK)
    t.list = W.List(t.host, 26, L.RankMake, L.RankFill)
    t.foot = CreateFrame("Frame", nil, t.host)
    t.foot:SetHeight(T.dore and 26 or 30)       -- (Doré : dix lignes au-dessus d'elle dans la fenêtre la plus petite)
    if T.dore then
        T.InWell(t.well, t.header, t.list)
        t.foot:SetPoint("BOTTOMLEFT", t.well, "BOTTOMLEFT", 1, 1)
        t.foot:SetPoint("BOTTOMRIGHT", t.well, "BOTTOMRIGHT", -1, 1)
    else
        t.header:SetPoint("TOPLEFT", 0, 0)
        t.header:SetPoint("TOPRIGHT", 0, 0)
        t.list:SetPoint("TOPLEFT", t.header, "BOTTOMLEFT", 0, -2)
        t.foot:SetPoint("BOTTOMLEFT", 0, 0)
        t.foot:SetPoint("BOTTOMRIGHT", 0, 0)
        W.Backdrop(t.host, t.header, t.foot)
    end
    t.list:SetPoint("BOTTOMRIGHT", t.foot, "TOPRIGHT", 0, 0)
    -- (thème Simple : le total gagné, l'ordre du classement, en couleur ; le Doré a tous ses titres dorés)
    local cell = t.header.cells[4]
    if cell and not T.dore then W.Color(cell.label, T.HEAD_ON or C.accent) end
    t.line = W.Rect(t.foot, T.dore and T.HEAD_LINE or { 1, 1, 1, 0.06 }, "ARTWORK")
    t.line:SetPoint("TOPLEFT", 8, 0)
    t.line:SetPoint("TOPRIGHT", -8, 0)
    t.line:SetHeight(1)
    t.me = W.Text(t.foot, F.small, C.muted)
    t.me:SetPoint("LEFT", t.foot, "LEFT", 10, -1)
    t.me:SetPoint("RIGHT", t.foot, "RIGHT", -10, -1)
    if t.me.SetWordWrap then t.me:SetWordWrap(false) end
    t.empty = W.Text(t.host, F.body, T.EMPTY, "CENTER")
    t.empty:SetPoint("CENTER", t.list, "CENTER", 0, 0)
    return t
end

-- ---------------------------------------------------------------------------
-- La vue
-- ---------------------------------------------------------------------------
-- ---------------------------------------------------------------------------
-- (3.2.0) La vue en roue (Wheel.lua : ses parts, ses noms, sa loupe)
-- ---------------------------------------------------------------------------
L.view = "list"         -- la vue choisie : "list" ou "wheel" (le temps de la session)
L.lens = false          -- la loupe ouverte
L.replay = nil          -- un replay de la roue : { id du tirage, son départ (GetTime) } ; rien n'est tiré ni envoyé
L.wheels = {}           -- les roues des tirages : { sig, m (Wheel.Model), c (Wheel.Course) }
L.WHEEL_W = 388         -- la largeur du cadre de la roue (paire : son centre sur un pixel)

-- un choix entre quelques boutons (L.Seg), une icône de l'atlas de la roue devant chaque texte, de la couleur
-- du texte. items : { clé, texte, icon = "list" | "pie" | "glass" | "replay" }
function L.IconSeg(parent, items, onPick)
    local g = L.Seg(parent, items, onPick)
    for i, b in ipairs(g.order) do
        local ic = ns.Wheel and ns.Wheel.Icon(b, items[i].icon)
        b.icon = ic
        if ic then
            ic:SetPoint("RIGHT", b.label, "LEFT", -6, 0)
            b.label:ClearAllPoints()
            b.label:SetPoint("CENTER", 9, 0)
            if b.pad then b.pad = b.pad + 18 end
            local function tint()
                local r, gg, bb = b.label:GetTextColor()
                if r then ic:SetVertexColor(r, gg, bb, 1) end
            end
            local set = b.SetActive
            function b:SetActive(on) set(self, on); tint() end
            b:HookScript("OnEnter", tint)
            b:HookScript("OnLeave", tint)
            tint()
        end
    end
    if T.dore then
        -- (la bande segmentée : chaque bouton à la largeur de son texte et de son icône)
        function g:Relabel()
            local x = 0
            for _, b in ipairs(self.order) do
                b.label:SetText(Tr(b.key, b.ctx))
                local w = math.floor((b.label:GetStringWidth() or 30) + 22 + (b.icon and 18 or 0))
                b:SetWidth(w)
                b:ClearAllPoints()
                b:SetPoint("LEFT", self, "LEFT", x, 0)
                x = x + w
            end
            self:SetWidth(math.max(1, x))
        end
        g:Relabel()
    elseif g.Fit then
        g:Fit()
    end
    g:Set(nil)
    return g
end

-- le contenu d'une carte de chiffres dans un cadre à lui, de la hauteur d'une carte : dans la vue en roue, la
-- carte est plus haute et son contenu centré en hauteur
L.CardH = function() return T.dore and T.CARD_H or UI.V.gold.CARD_H end
function L.Body(c)
    local body = CreateFrame("Frame", nil, c)
    body:SetPoint("TOPLEFT", c, "TOPLEFT", 0, 0)
    body:SetPoint("TOPRIGHT", c, "TOPRIGHT", 0, 0)
    body:SetHeight(L.CardH())
    for _, k in ipairs({ "label", "value", "sub", "word", "dot", "track", "fill", "less", "more", "delta" }) do
        local r = c[k]
        if r and r.GetParent and r:GetParent() == c then
            local pts = {}
            for i = 1, (r:GetNumPoints() or 0) do
                local p, rel, rp, x, y = r:GetPoint(i)
                pts[i] = { p, (rel == nil or rel == c) and body or rel, rp or p, x or 0, y or 0 }
            end
            r:SetParent(body)
            r:ClearAllPoints()
            for _, q in ipairs(pts) do r:SetPoint(q[1], q[2], q[3], q[4], q[5]) end
            if k == "value" then c.vpts = pts end
        end
    end
    c.body = body
end
-- une carte remise à sa hauteur, son contenu en haut (la vue en liste)
function L.CardRest(c)
    c:SetHeight(L.CardH())
    if c.body then
        c.body:ClearAllPoints()
        c.body:SetPoint("TOPLEFT", c, "TOPLEFT", 0, 0)
        c.body:SetPoint("TOPRIGHT", c, "TOPRIGHT", 0, 0)
    end
    if c.vpts and c.vpts[1] and c.narrow then
        c.narrow = nil
        c.value:ClearAllPoints()
        for _, q in ipairs(c.vpts) do c.value:SetPoint(q[1], q[2], q[3], q[4], q[5]) end
    end
end

-- la roue du jeu en cours : ses joueurs avec un ticket (refaite seulement quand leurs tickets changent)
function L.LiveWheel(res)
    if not ns.Wheel then return nil end
    local sig, list = {}, {}
    for _, p in ipairs(res.list) do
        if (p.tickets or 0) > 0 then
            sig[#sig + 1] = p.key .. ":" .. p.tickets .. ":" .. p.net
            list[#list + 1] = { key = p.key, tickets = p.tickets, given = p.net - p.net % 10000, name = GBW.Short(p.key) }
        end
    end
    sig = table.concat(sig, ",")
    local lw = L.liveWheel
    if lw and lw.sig == sig then return lw.m end
    local m = ns.Wheel.Model(list)
    L.liveWheel = { sig = sig, m = m }
    return m
end

-- la roue d'un tirage (seulement là où la liste défile, L.Spins : un jackpot, deux joueurs ou plus avec un
-- ticket, tous reçus, le gagnant parmi eux) et sa course, la même chez tous
function L.WheelOf(dr)
    if not ns.Wheel or not L.Spins(dr) then return nil end
    local sig = #dr.players .. ":" .. dr.winners[1].key
    local w = L.wheels[dr.id]
    if w and w.sig == sig then return w end
    local list = {}
    for _, p in ipairs(dr.players) do
        if (p.tickets or 0) > 0 then
            list[#list + 1] = { key = p.key, tickets = p.tickets, given = p.given, name = GBW.Short(p.key) }
        end
    end
    local m = ns.Wheel.Model(list)
    local c = m and ns.Wheel.Course(m, dr.winners[1].key, dr.id)
    if not c then return nil end
    local n = 0
    for _ in pairs(L.wheels) do n = n + 1 end
    if n >= 40 then L.wheels = {} end
    w = { sig = sig, m = m, c = c }
    L.wheels[dr.id] = w
    return w
end

-- la liste qui défile, calée sur la roue : chaque nom passe quand la flèche passe sa part, le gagnant au
-- milieu du cadre à l'arrêt (le format de L.Reel, et pos(t) : sa place à t secondes)
-- (3.2.1) Un nom par part, c'est plus de 500 noms en 8,5 s pour 100 joueurs, 200 par seconde au départ : trop
-- vite pour être lus, la bande restait vide jusqu'à 5 s (le tirage de 105 joueurs vu en direct). Elle avance
-- donc d'abord régulièrement, L.PACE noms par seconde, puis, à l'instant où la roue a ralenti à ce rythme (en
-- moyenne), elle prend exactement sa place : le nom sous la flèche, puis le gagnant à 8,5 s. Calculé du tirage
-- seul, le même sur chaque machine ; un petit tirage, déjà lisible, suit la roue tout du long.
L.PACE = 15
function L.WheelReel(wd, meter)
    local Wh, m, c = ns.Wheel, wd.m, wd.c
    local c0 = math.ceil(Wh.Track(m, c, Wh.Rot(c, 0)))
    local SP, PACE = Wh.SPIN, L.PACE
    local function exact(t) return c0 - Wh.Track(m, c, Wh.Rot(c, t)) + 0.5 end
    -- (la roue fait en moyenne c.d * 3 * u² / SP * n / 360 noms par seconde, u = 1 - t / SP : à ts, PACE)
    local us = math.sqrt(PACE * SP * 360 / (3 * math.max(1, c.d) * math.max(1, m.n)))
    local ts = (us < 1) and SP * (1 - us) or 0
    local ps = exact(ts)
    local names = {}
    for k = 1, m.n do names[k] = m.order[(c0 - (k - 1)) % m.n + 1].name end
    local cw = math.floor(Wh.Track(m, c, Wh.Rot(c, Wh.SPIN)))
    local wide = 0
    if meter then
        for _, name in ipairs(names) do
            meter:SetText(name)
            local w = meter.GetUnboundedStringWidth and meter:GetUnboundedStringWidth() or meter:GetStringWidth()
            wide = math.max(wide, w or 0)
        end
        meter:SetText("")
    end
    return { names = names, n = m.n, last = c0 + 1 - cw, slot = math.max(L.SLOT, math.ceil(wide) + 40), wd = wd,
        pace = ts, pos = function(t) if t >= ts then return exact(t) end return ps - PACE * (ts - t) end }
end

-- l'infobulle d'une part : à droite du cadre de la roue, à la hauteur de la souris (y, depuis son haut)
function L.WheelTip(p, y)
    local v, well = L.wheel, L.wheelWell
    if not v or not well then return end
    local m = UI.guild and UI.guild.members[p.key]
    local total = (v.m and v.m.total) or p.tickets
    W.Tip(v, function(tt)
        local c = UI.ClassColor(m and m.c)
        tt:SetText(p.name or GBW.Short(p.key), c[1], c[2], c[3])
        if m and not m.left and type(m.rn) == "string" and m.rn ~= "" then tt:AddLine(m.rn, 0.6, 0.62, 0.68) end
        tt:AddLine(" ")
        tt:AddDoubleLine(Tr("Donné"), UI.V.gold.Coin(p.given or 0), 1, 1, 1, 1, 1, 1)
        tt:AddDoubleLine(Tr("Tickets"), W.Group(p.tickets), 1, 1, 1, 1, 1, 1)
        tt:AddDoubleLine(Tr("Chances de gagner"), Pct(p.tickets / math.max(1, total)), 1, 1, 1, 1, 1, 1)
    end, "ANCHOR_NONE")
    -- (le décalage d'une ancre est dans les unités de l'infobulle, qu'un autre addon peut agrandir)
    if GameTooltip and GameTooltip.ClearAllPoints then
        local function scale(f) return f.GetEffectiveScale and f:GetEffectiveScale() or 1 end
        local k = scale(well) / scale(GameTooltip)
        local th = ((GameTooltip.GetHeight and GameTooltip:GetHeight()) or 80) / k
        local ty = math.max(6, math.min(y - 24, (well:GetHeight() or 300) - th - 6))
        GameTooltip:ClearAllPoints()
        GameTooltip:SetPoint("TOPLEFT", well, "TOPRIGHT", 8 * k, -math.floor(ty * k + 0.5))
    end
end

-- la vue en roue : la roue à gauche dans son cadre ; à droite le jeu en cours (le temps sur toute la largeur,
-- puis deux lignes de deux cartes) ou la carte du tirage et deux lignes de deux cartes
function L:WheelPlace()
    local PAD, root = UI.PAD, self.root
    local top, bottom = self.top, self.wheelBottom or 60
    local H = math.floor((root:GetHeight() or 400) - top - bottom)
    H = H - H % 2
    local well = self.wheelWell
    well:ClearAllPoints()
    well:SetPoint("TOPLEFT", root, "TOPLEFT", PAD, -top)
    well:SetSize(L.WHEEL_W, H)
    local x = PAD + L.WHEEL_W + 10
    local w = math.floor((root:GetWidth() or 800) - x - PAD)
    local half = math.floor((w - 8) / 2)
    local function put(c, cx, cy, cw, ch)
        c:ClearAllPoints()
        c:SetPoint("TOPLEFT", root, "TOPLEFT", cx, -cy)
        c:SetSize(cw, ch)
        if c.body then
            local dy = math.max(0, math.floor((ch - L.CardH()) / 2))
            c.body:ClearAllPoints()
            c.body:SetPoint("TOPLEFT", c, "TOPLEFT", 0, -dy)
            c.body:SetPoint("TOPRIGHT", c, "TOPRIGHT", 0, -dy)
        end
    end
    local cards = self.cards
    if self.wheelMode == "live" then
        -- (une fenêtre trop basse pour trois lignes de cartes : le temps, puis le pot et les tickets ; plus basse
        -- encore, le temps seul)
        local rows = ((H - 16) / 3 >= L.CardH() and 3) or (((H - 8) / 2 >= L.CardH()) and 2) or 1
        for i = 2, 5 do Show(cards[i], i <= 1 + 2 * (rows - 1) and (rows == 3 or i <= 3)) end
        if rows == 1 then
            put(cards[1], x, top, w, math.min(H, L.CardH() + 24))
        elseif rows == 2 then
            local y2 = math.floor(top + (H - 8) / 2 + 8 + 0.5)
            put(cards[1], x, top, w, y2 - 8 - top)
            put(cards[2], x, y2, half, top + H - y2)
            put(cards[3], x + half + 8, y2, w - half - 8, top + H - y2)
        end
    end
    if self.wheelMode == "live" then
        -- (le temps : le chrono entre - et +, serrés à gauche, comme sur la maquette, au lieu d'aux deux bords)
        local c1 = cards[1]
        if c1.vpts and c1.vpts[1] then
            local q = c1.vpts[1]
            c1.narrow = true
            c1.value:ClearAllPoints()
            c1.value:SetPoint(q[1], q[2], q[3], q[4], q[5])
            c1.value:SetWidth(128)
        end
    end
    if self.wheelMode == "live" and ((H - 16) / 3 >= L.CardH()) then
        local row = (H - 16) / 3
        local y2 = math.floor(top + row + 8 + 0.5)
        local y3 = math.floor(top + 2 * (row + 8) + 0.5)
        put(cards[1], x, top, w, y2 - 8 - top)
        put(cards[2], x, y2, half, y3 - 8 - y2)
        put(cards[3], x + half + 8, y2, w - half - 8, y3 - 8 - y2)
        put(cards[4], x, y3, half, top + H - y3)
        put(cards[5], x + half + 8, y3, w - half - 8, top + H - y3)
    elseif self.wheelMode ~= "live" then
        local card = self.card
        card:ClearAllPoints()
        card:SetPoint("TOPLEFT", root, "TOPLEFT", x, -top)
        card:SetPoint("TOPRIGHT", root, "TOPRIGHT", -PAD, -top)
        -- (la ligne du détail, plus étroite ici que sur toute la largeur : sur deux lignes si elle ne tient pas
        -- sur une, la carte plus haute d'une ligne ; un nom long la coupait en jeu, le 2026-12-17)
        local info = self.cInfo
        -- (pendant le défilement, la ligne n'a pas encore « X en avait N, soit P % de chances » : mesurée avec,
        -- pour que la carte ne grandisse pas à 10 s)
        local meter = self.infoMeter
        if not meter then
            meter = W.Text(card, F.small, C.muted, "CENTER")
            meter:Hide()
            self.infoMeter = meter
        end
        meter:SetText((info:GetText() or "") .. (self.infoExtra and (" " .. self.infoExtra) or ""))
        local need = (meter.GetUnboundedStringWidth and meter:GetUnboundedStringWidth()) or meter:GetStringWidth() or 0
        local two = need > w - 32
        info:SetWordWrap(two)
        if info.SetMaxLines then info:SetMaxLines(two and 2 or 1) end
        local ch = two and 150 or 134
        card:SetHeight(ch)
        local y1 = top + ch + 8
        local rh = math.floor((H - ch - 16) / 2)
        local y2 = y1 + rh + 8
        -- (une fenêtre trop basse pour deux lignes de cartes sous celle du tirage : la carte du tirage seule)
        local fit = rh >= L.CardH()
        for i = 2, 5 do Show(cards[i], fit) end
        put(cards[2], x, y1, half, rh)
        put(cards[3], x + half + 8, y1, w - half - 8, rh)
        put(cards[4], x, y2, half, top + H - y2)
        put(cards[5], x + half + 8, y2, w - half - 8, top + H - y2)
    end
    -- la roue au milieu de son cadre, 14 pixels à gauche (la flèche dépasse à droite), plus petite s'il le faut
    local v = self.wheel
    local s = math.min(1, (H - 16) / 284)
    v:SetScale(s)
    v:ClearAllPoints()
    v:SetPoint("CENTER", well, "CENTER", -14 / s, 0)
    v:Order()
    self.wheelTools:SetFrameLevel((v:GetFrameLevel() or 0) + 10)
end

-- la vue en roue montrée : mode « live » (le jeu en cours) ou « draw » (un tirage) ; bottom : la place prise
-- en bas (la bande du lot, les faits, la pause)
function L:WheelShow(mode, bottom)
    self.wheelMode, self.wheelBottom, self.wheelShown = mode, bottom, true
    if self.wheel.lensOpen ~= L.lens then self.wheel:SetLens(L.lens) end
    self.lensBtn:Set(L.lens and "on" or nil)
    self:WheelPlace()
end

-- le jeu en cours en roue : au repos, la flèche sur le plus gros joueur
function L:WheelLive(m)
    local v = self.wheel
    if v.m ~= m then v:Halt(); v:SetModel(m) end
    Show(self.replayBtn, false)
    if not v.running then v:Still(ns.Wheel.Rest(m), nil, nil) end
end

-- un tirage en roue : sa course pendant le tirage ou un replay, sinon arrêtée sur le gagnant, éclairé
function L:WheelDraw(dr, wd, rolling)
    local Wh, v = ns.Wheel, self.wheel
    if v.m ~= wd.m then v:Halt(); v:SetModel(wd.m) end
    local t0 = (rolling and L.rolls[dr.id]) or (L.replay and L.replay.id == dr.id and L.replay.at) or nil
    if t0 and GetTime() - t0 < Wh.DONE then              -- (la course, puis l'arrêt en fondu)
        local key = dr.id .. ":" .. t0
        if not v.running or v.runKey ~= key then
            v.runKey = key
            v:Run(wd.c, t0, function()
                if L.replay and L.replay.at == t0 then L.replay = nil end
                L:ReplayLit()
            end)
        end
    else
        if L.replay and L.replay.id == dr.id then L.replay = nil end
        -- (une course finie dont la dernière image n'est pas encore venue : arrêtée ici)
        v:Halt()
        v:Still(Wh.Rot(wd.c, Wh.SPIN), wd.c.win, Wh.Final(wd.m, wd.c.win))
    end
    Show(self.replayBtn, not rolling)
    self:ReplayLit()
end

-- Rejouer : la même course, jusqu'au même arrêt, sur cette machine seulement. Ce n'est pas un tirage : rien
-- n'est tiré ni envoyé, et rien n'est annoncé (le replay ne passe pas par L:Roll, qui annonce la fin du vrai
-- tirage chez celui qui l'a fait). Un clic pendant le replay le recommence.
function L:Replay()
    local dr = L.shownDraw
    local wd = dr and self.wheel and L.WheelOf(dr)
    if not wd or L.Rolling(dr) then return end
    L.replay = { id = dr.id, at = GetTime() }
    self:WheelDraw(dr, wd, false)
end
function L:ReplayLit() if self.replayBtn then self.replayBtn:Set(L.replay and "on" or nil) end end

-- les chiffres d'un tirage, sous sa carte : le pot, les tickets, les participants ; la banque (le tirage qui
-- vient d'être fait) ou le lot (un tirage passé)
function L:DrawCards(dr)
    local c = self.cards
    c[1]:Hide()
    for i = 2, 5 do c[i]:Show() end
    local rules = dr.rules or {}
    c[2].value:SetText(L.Gold(dr.pot or (dr.each or 0) * #dr.winners))
    c[2].sub:SetText((rules.all ~= false) and Tr("tout pour le gagnant") or Tf("%s %% pour le gagnant", rules.part or 100))
    c[3].value:SetText(W.Group(dr.tickets or 0))
    c[3].sub:SetText(L.PriceText(rules.price))
    c[4].value:SetText(W.Group(dr.n or 0))
    local big
    for _, p in ipairs(dr.players or {}) do
        if not big or (p.given or 0) > (big.given or 0) or ((p.given or 0) == (big.given or 0) and p.key < big.key) then big = p end
    end
    c[4].sub:SetText(big and (big.given or 0) >= 10000 and Tf("plus gros don : %s, %s", GBW.Short(big.key), L.Gold(big.given)) or "")
    local five = c[5]
    local head, word, col, sub
    if L.from == "past" then
        head = "Lot"
        if dr.state == "x" then
            word, col, sub = "Annulé", C.red, dr.sby and Tf("par %s", GBW.Short(dr.sby)) or ""
        elseif (dr.done or 0) > 0 then
            word, col, sub = "Remis", C.green, Tf("le %s", W.Date("%d/%m", dr.done))
        else
            word, col, sub = "À remettre", C.orange, Tr("pas encore coché")
        end
    else
        local open = GBW.IsBankOpen()
        head, word, col, sub = "Banque", open and "Ouverte" or "Fermée", open and C.green or C.red, Tr("dernière lecture")
    end
    five.label:SetText(T.dore and Tr(head) or W.Upper(Tr(head)))
    five.dot:SetVertexColor(col[1], col[2], col[3], 1)
    five.word:SetText(Tr(word))
    W.Color(five.word, col)
    five.sub:SetText(sub)
    if T.dore and five.edge then five.edge:SetColor(T.CARD_EDGE) end
end

function L:Build(parent)
    local root = CreateFrame("Frame", nil, parent)
    root:SetAllPoints()
    root:Hide()
    self.root = root
    local PAD = UI.PAD
    self.top = T.dore and T.TOOLS_H or 40
    local line = T.dore and -T.TOOLS_H / 2 or -21
    -- en haut : le jackpot ou les tirages passés ; et qui voit cet onglet
    -- (3.3.0) les trophées, seulement si le jeu a leurs fichiers (il ne lit un fichier ajouté par une mise à jour
    -- qu'après un redémarrage, pas au /reload : sans eux, pas de bouton, rien d'autre ne change)
    local trophyOK = ns.Trophies and ns.TrophyAtlas and ns.Trophies.Ready(root) or false
    local segs = { { "now", "Jackpot" }, { "past", "Tirages passés" }, { "rank", "Classement" } }
    if trophyOK then segs[#segs + 1] = { "trophy", "Trophées" } end
    self.seg = L.Seg(root, segs, function(key)
        L.mode = (key == "past" or key == "rank" or key == "trophy") and key or "now"
        L.from, L.key = nil, nil
        UI:Refresh()
    end)
    self.seg:SetPoint("LEFT", root, "TOPLEFT", T.dore and (T.TOOL_X + 6) or PAD, line)
    self.who = W.Text(root, F.small, C.faint, "RIGHT")
    self.who:SetPoint("RIGHT", root, "TOPRIGHT", -PAD, line)
    W.Label(self.who, "Visible par les rangs qui ont accès à l'addon")
    -- (3.2.0) la vue en liste ou en roue, à droite de la ligne (seulement si le jeu a les fichiers de la roue :
    -- il ne lit un fichier ajouté par une mise à jour qu'après un redémarrage)
    if ns.Wheel and ns.WheelAtlas then
        local well
        if T.dore then well = T.Well(root) else
            well = CreateFrame("Frame", nil, root)
            if W.Poli and W.Poli() then W.Sh.Box(well, { at = well, r = 8, fill = { 0, 0, 0, 0.22 }, edge = { 1, 1, 1, 0.045 } }) end
        end
        well:Hide()
        self.wheel = ns.Wheel.New(well, { tip = L.WheelTip, untip = function() W.Untip(L.wheel) end })
        if self.wheel then
            self.wheelWell = well
            self.viewSeg = L.IconSeg(root, { { "list", "Liste", icon = "list" }, { "wheel", "Roue", icon = "pie" } }, function(key)
                L.view = (key == "wheel") and "wheel" or "list"
                UI:Refresh()
            end)
            self.viewSeg:SetPoint("RIGHT", root, "TOPRIGHT", -PAD, line)
            self.viewSeg:Hide()
            local tools = CreateFrame("Frame", nil, well)
            tools:SetAllPoints()
            tools:SetFrameLevel((well:GetFrameLevel() or 0) + 20)
            self.wheelTools = tools
            self.lensBtn = L.IconSeg(tools, { { "on", "Loupe", icon = "glass" } }, function()
                L.lens = not L.lens
                self.wheel:SetLens(L.lens)
                self.lensBtn:Set(L.lens and "on" or nil)
            end)
            self.lensBtn:SetPoint("BOTTOMRIGHT", tools, "BOTTOMRIGHT", -10, T.dore and 10 or 12)
            self.replayBtn = L.IconSeg(tools, { { "on", "Rejouer", icon = "replay" } }, function() L:Replay() end)
            self.replayBtn:SetPoint("BOTTOMLEFT", tools, "BOTTOMLEFT", 10, T.dore and 10 or 12)
            -- (quitter la vue, ou la fenêtre, arrête un replay : la roue revient à l'arrêt)
            well:SetScript("OnHide", function() L.replay = nil end)
        else
            well:Hide()
        end
    end

    self:BuildSetup(root)
    self:BuildLive(root)

    -- la liste des joueurs (le jackpot en cours, un tirage)
    self.tbl = Table(root, L.COLS, 28, L.Make, L.Fill)

    -- les faits du journal (retraits pendant le jackpot ou avant, pertes) : trois lignes au plus, toutes au survol
    local flags = CreateFrame("Frame", nil, root)
    flags.bg, flags.edge = W.Panel(flags, { C.orange[1], C.orange[2], C.orange[3], 0.08 }, { C.orange[1], C.orange[2], C.orange[3], 0.35 }, 8)
    flags.lines = {}
    for i = 1, 3 do
        local mark_ = T.Disc(flags, 12, C.orange, "ARTWORK")
        mark_:SetPoint("TOPLEFT", 10, -7 - (i - 1) * 17)
        local bang = W.Text(flags, F.tiny, { 0.10, 0.07, 0.02, 1 }, "CENTER", "OVERLAY")
        bang:SetPoint("CENTER", mark_, "CENTER", 0, 0)
        bang:SetText("!")
        local t = W.Text(flags, F.small, C.orange)
        t:SetPoint("LEFT", mark_, "RIGHT", 8, 0)
        t:SetPoint("RIGHT", flags, "TOPRIGHT", -10, -13 - (i - 1) * 17)      -- (à la hauteur de sa marque)
        if t.SetWordWrap then t:SetWordWrap(false) end
        flags.lines[i] = { mark = mark_, bang = bang, text = t }
    end
    flags:EnableMouse(true)
    flags:SetScript("OnEnter", function(self)
        if not self.all or #self.all <= #self.lines then return end
        W.Tip(self, function(tt)
            tt:SetText(Tr("Ce que le journal de la banque a montré"), 1, 1, 1)
            for _, s in ipairs(self.all) do tt:AddLine(s, 1, 0.63, 0.25, true) end
        end, "ANCHOR_TOP")
    end)
    flags:SetScript("OnLeave", function(self) W.Untip(self) end)
    self.flags = flags

    -- en bas : le lot, les annonces, et les boutons (le jackpot en cours) ; ce qui reste à faire (un tirage)
    local act = L.Box(root)
    act:SetHeight(44)
    act:SetPoint("BOTTOMLEFT", PAD, 8)
    act:SetPoint("BOTTOMRIGHT", -PAD, 8)
    self.act = act
    self.stop = W.Button(act, "Arrêter et tirer au sort", function() L.Stop(UI.guild) end,
        { h = T.dore and 30 or 26, red = true, font = T.dore and F.card or F.body, pad = 36 })
    self.stop:SetPoint("RIGHT", -8, 0)
    self.cancel = W.Button(act, "Annuler", function() L:CancelNow() end, { h = 26, font = T.dore and F.small or F.body })
    self.cancel:SetPoint("RIGHT", self.stop, "LEFT", -8, 0)
    self.lot = W.Text(act, F.body, C.text)
    self.lot:SetPoint("TOPLEFT", 12, -7)
    self.lot:SetPoint("RIGHT", self.cancel, "LEFT", -14, 0)
    self.lotSub = W.Text(act, F.tiny, C.muted)
    self.lotSub:SetPoint("TOPLEFT", self.lot, "BOTTOMLEFT", 0, -3)
    self.lotSub:SetPoint("RIGHT", self.cancel, "LEFT", -14, 0)
    for _, t in ipairs({ self.lot, self.lotSub }) do if t.SetWordWrap then t:SetWordWrap(false) end end

    self:BuildResult(root)

    -- les tirages passés
    self.past = Table(root, L.PAST, 26, L.PastMake, L.PastFill)
    self.pastSum = W.Text(root, F.small, C.muted)
    self:BuildTotal(root)

    -- (3.2.0) le classement des gagnants : le podium à gauche, le tableau à droite, la ligne du bas
    self.rank = RankTable(root)
    self.rankSum = W.Text(root, F.small, C.muted)
    -- (le jeu ne lit un fichier ajouté par une mise à jour, Podium.lua et ses images, qu'après un redémarrage,
    -- pas au /reload : sans eux, le tableau seul, sur toute la largeur)
    self.podium = ns.Podium and ns.PodiumAtlas and ns.Podium.New(root, function(owner, p) L.RankTip(owner, p, true) end) or nil
    L.podium = self.podium
    if self.podium then
        self.podium:Hide()
        -- (sur la scène : dans le thème Doré, le puits du podium couvrirait un texte du podium lui-même)
        self.podEmpty = W.Text(self.podium.stage, F.body, T.EMPTY, "CENTER", "OVERLAY")
        self.podEmpty:SetPoint("CENTER", self.podium.stage, "CENTER", 0, 0)
    end
    -- (3.3.0) les trophées : le mur (Trophies.lua), la ligne du bas, « Ma carte » à sa droite
    self.trophy = trophyOK and ns.Trophies.New(root) or nil
    L.trophy = self.trophy
    self.trophySum = W.Text(root, F.small, C.muted)
    if self.trophy then
        self.trophy.sum = self.trophySum            -- (un trophée découvert : la ligne du bas compte un de moins)
        self.myCard = W.Button(root, "Ma carte", function() if self.trophy then self.trophy:OpenCard(GBW.Me()) end end,
            { h = T.dore and 18 or 16, font = F.small, pad = 22 })
        self.myCard:Hide()
    end
end

-- (3.1.0) Le bandeau du total, en haut des tirages passés : « Depuis le début, la guilde a fait gagner
-- 12 117 [pièce d'or] grâce aux loteries », la somme en grand, sa pièce, le tout centré, chaque texte sur la
-- même ligne de base. Thème Simple : un cadre teinté d'or (arrondi, poli) ; Doré : le cadre doré fin des
-- cartes, un reflet en haut, un trait qui s'efface et un losange de chaque côté.
L.COIN = "Interface\\MoneyFrame\\UI-GoldIcon"
-- un trait d'un pixel qui s'efface vers l'extérieur (thème Doré)
local function Fade(parent, from, to)
    local t = parent:CreateTexture(nil, "ARTWORK")
    T.ShadeH(t, from, to)
    t:SetSize(46, 1)
    return t
end

function L:BuildTotal(root)
    local b = CreateFrame("Frame", nil, root)
    local dore = T.dore
    b:SetHeight(dore and 50 or 46)
    if dore then
        b.bg = W.Rect(b, { 0.071, 0.071, 0.078, 1 })
        b.bg:SetAllPoints()
        T.Shade(b.bg, { 0.106, 0.102, 0.110, 1 }, { 0.071, 0.071, 0.078, 1 })
        b.edge = W.Border(b, T.FRAME_DARK)
        local shine = W.Rect(b, { 1, 0.82, 0, 0.06 }, "BORDER", 1)
        shine:SetPoint("TOPLEFT", 1, -1)
        shine:SetPoint("TOPRIGHT", -1, -1)
        shine:SetHeight(1)
    else
        local a = C.accent
        local top, bottom = { a[1], a[2], a[3], 0.10 }, { a[1], a[2], a[3], 0.045 }
        b.bg, b.edge = W.Panel(b, top, { a[1], a[2], a[3], 0.24 }, 8)
        if b.bg.Shade then b.bg:Shade(top, bottom) else T.Shade(b.bg, top, bottom) end
    end
    b.inner = CreateFrame("Frame", nil, b)
    local soft = dore and { 0.902, 0.882, 0.839, 1 } or { 0.788, 0.808, 0.843, 1 }
    b.pre = W.Text(b.inner, F.body, soft)
    -- (la somme dans la police des chiffres des cartes, aux chiffres alignés, dans les deux thèmes)
    b.num = W.Text(b.inner, F.num, dore and T.GOLD or C.accent)
    b.coin = b.inner:CreateTexture(nil, "ARTWORK")
    b.coin:SetTexture(L.COIN)
    b.coin:SetSize(16, 16)
    b.coin:SetPoint("LEFT", b.num, "RIGHT", 5, 0)
    b.post = W.Text(b.inner, F.body, soft)
    if dore then
        local dim, clear = T.GOLD_DIM, { T.GOLD_DIM[1], T.GOLD_DIM[2], T.GOLD_DIM[3], 0 }
        local strong = { dim[1], dim[2], dim[3], 0.65 }
        -- (les losanges et les traits au milieu de la phrase, pas de la somme, plus grande)
        b.dl = T.Icon(b, "Diamond", 7, dim)
        b.dl:SetPoint("RIGHT", b.pre, "LEFT", -10, 0)
        b.dr = T.Icon(b, "Diamond", 7, dim)
        b.dr:SetPoint("LEFT", b.post, "RIGHT", 10, 0)
        b.ll = Fade(b, clear, strong)
        b.ll:SetPoint("RIGHT", b.dl, "LEFT", -10, 0)
        b.lr = Fade(b, strong, clear)
        b.lr:SetPoint("LEFT", b.dr, "RIGHT", 10, 0)
    end
    -- la phrase centrée au pixel : sa place refaite quand le bandeau change de largeur
    function b:Center()
        local w = self:GetWidth() or 0
        self.inner:ClearAllPoints()
        self.inner:SetPoint("LEFT", self, "LEFT", math.floor(math.max(0, w - (self.wide or 0)) / 2), 0)
    end
    b:HookScript("OnSizeChanged", function(self) self:Center() end)   -- (HookScript : SetScript ôterait celui des coins)
    b:Hide()
    self.total = b
end

-- le bandeau rempli pour ce total (pc) ; la place qu'il prend au-dessus de la liste (0 : caché, tant que la
-- guilde n'a rien fait gagner)
function L:FillTotal(total)
    local b = self.total
    local g = math.floor((total or 0) / 10000)
    if g < 1 then b:Hide(); return 0 end
    b.pre:SetText(Tr("Depuis le début, la guilde a fait gagner"))
    b.num:SetText(W.Group(g))
    b.post:SetText(Tr("grâce aux loteries"))
    local gap = T.dore and 8 or 7
    local wp = math.ceil(b.pre:GetStringWidth() or 0)
    local wn = math.ceil(b.num:GetStringWidth() or 0)
    local wq = math.ceil(b.post:GetStringWidth() or 0)
    local h = math.ceil(b.num:GetStringHeight() or 20)
    -- (les petits textes sur la ligne de base du grand : leur bas plus haut de la différence des jambages)
    local _, big = b.num:GetFont()
    local _, small = b.pre:GetFont()
    local lift = math.floor(((big or 20) - (small or 13)) * 0.2 + 0.5)
    b.wide = wp + gap + wn + 5 + 16 + gap + wq
    b.inner:SetSize(b.wide, h)
    b.pre:SetPoint("BOTTOMLEFT", b.inner, "BOTTOMLEFT", 0, lift)
    b.num:SetPoint("BOTTOMLEFT", b.inner, "BOTTOMLEFT", wp + gap, 0)
    b.post:SetPoint("BOTTOMLEFT", b.inner, "BOTTOMLEFT", wp + gap + wn + 5 + 16 + gap, lift)
    b:Center()
    b:Show()
    return b:GetHeight() + (T.dore and 8 or 10)
end

-- avant le jackpot : ses règles, chacune un choix de celui qui lance
function L:BuildSetup(root)
    local sh = L.Box(root)
    sh:SetPoint("TOPLEFT", UI.PAD, -self.top)
    sh:SetPoint("BOTTOMRIGHT", -UI.PAD, 8)
    self.setup = sh
    local title = W.Text(sh, T.dore and F.card or F.head, C.accent)
    title:SetPoint("TOPLEFT", 14, -10)
    W.Label(title, "Préparer le jackpot")
    self.lastNote = W.Text(sh, F.small, C.muted, "RIGHT")
    self.lastNote:SetPoint("TOPRIGHT", -14, -11)
    self.lastNote:SetPoint("LEFT", title, "RIGHT", 20, 0)
    if self.lastNote.SetWordWrap then self.lastNote:SetWordWrap(false) end
    if W.Poli() then
        local band = CreateFrame("Frame", nil, sh)
        band:SetPoint("TOPLEFT")
        band:SetPoint("TOPRIGHT")
        band:SetHeight(32)
        W.Sh.Box(sh, { at = band, r = 8, corners = "top", sub = 1, fill = { 1, 1, 1, 0.025 } })
    else
        local rule = W.Rect(sh, T.dore and T.HEAD_LINE or C.line, "BORDER")
        rule:SetPoint("TOPLEFT", 1, -32)
        rule:SetPoint("TOPRIGHT", -1, -32)
        rule:SetHeight(1)
    end
    local cols, Q = {}, {}
    for x = 1, 2 do
        cols[x] = CreateFrame("Frame", nil, sh)
        cols[x]:SetPoint("TOP", sh, "TOP", 0, -44)
        cols[x]:SetPoint("BOTTOM", sh, "BOTTOM", 0, 80)
    end
    cols[1]:SetPoint("LEFT", sh, "LEFT", 14, 0)
    cols[1]:SetPoint("RIGHT", sh, "CENTER", -14, 0)
    cols[2]:SetPoint("LEFT", sh, "CENTER", 14, 0)
    cols[2]:SetPoint("RIGHT", sh, "RIGHT", -14, 0)
    local function set(k, v)
        if not UI.guild then return end
        L.Data(UI.guild).jrules[k] = v
        L:SyncSetup()
    end
    local function ask(col, text, y)
        local t = W.Text(cols[col], T.dore and F.label or F.small, C.accent)
        t:SetPoint("TOPLEFT", 0, y)
        W.Label(t, text)
        return t
    end
    local function place(f, col, x, y) f:SetPoint("TOPLEFT", cols[col], "TOPLEFT", x, y) end
    local function sub(col, text, x, y)
        local t = W.Text(cols[col], F.tiny, C.muted)
        t:SetPoint("TOPLEFT", x, y)
        t:SetPoint("RIGHT", cols[col], "RIGHT", 0, 0)
        W.Label(t, text)
        return t
    end
    -- à gauche : la durée, le ticket, le lot
    ask(1, "Combien de temps ?", 0)
    Q.dur = L.Line(cols[1], "", 56, "minutes", function(n) set("dur", math.max(1, math.min(math.floor(L.DUR_MAX / 60), n)) * 60) end)
    place(Q.dur, 1, 0, -17)
    Q.dur.num.edit:SetMaxLetters(4)
    Q.dur.num.fix = function() return UI.guild and math.floor(L.Data(UI.guild).jrules.dur / 60) or 2 end
    ask(1, "Combien vaut un ticket ?", -54)
    Q.price = L.Line(cols[1], "1 ticket tous les", 50, "po donnés", function(n) set("price", math.max(1, math.min(100000, n))) end)
    place(Q.price, 1, 0, -70)
    Q.price.num.fix = function() return UI.guild and L.Data(UI.guild).jrules.price or 1 end
    ask(1, "Que reçoit le gagnant ?", -106)
    Q.all = L.Radio(cols[1], "Tout le pot", function() set("all", true) end)
    place(Q.all, 1, 0, -123)
    Q.part = L.Radio(cols[1], "Une partie du pot :", function() set("all", false) end)
    place(Q.part, 1, 0, -146)
    Q.pct = L.Line(cols[1], "", 40, "%", function(n)
        if not UI.guild then return end
        local r = L.Data(UI.guild).jrules
        r.part, r.all = math.max(1, math.min(100, n)), false
        L:SyncSetup()
    end)
    Q.pct:SetPoint("LEFT", Q.part, "RIGHT", 8, 0)
    Q.pct.num.fix = function() return UI.guild and L.Data(UI.guild).jrules.part or 50 end
    Q.keep = W.Text(cols[1], F.tiny, C.muted)
    Q.keep:SetPoint("LEFT", Q.pct, "RIGHT", 10, 0)
    W.Label(Q.keep, "la guilde garde le reste")
    -- à droite : les annonces, et contre la triche
    ask(2, "Les annonces dans la guilde", 0)
    Q.announce = L.Check(cols[2], "Les écrire dans le canal de guilde", function()
        if UI.guild then set("announce", not L.Data(UI.guild).jrules.announce) end
    end, function(tt)
        local r = UI.guild and L.Data(UI.guild).jrules or L.JDEFAULT
        tt:SetText(Tr("Ce que la guilde lira"), 1, 1, 1)
        tt:AddLine(Tr("Écrit dans le canal de guilde, en ton nom :"), 0.8, 0.82, 0.86, true)
        local said = { L.Opening(r) }
        if r.dur > 60 then said[#said + 1] = L.LastMinute(11250000) end
        said[#said + 1] = Tr(L.TEN)
        said[#said + 1] = L.MovedText(300, 1200)
        said[#said + 1] = EndText("Dain", 11250000, 250, 1125)
        for _, s in ipairs(said) do tt:AddLine(s, 0.25, 1, 0.25, true) end
    end)
    place(Q.announce, 2, 0, -17)
    sub(2, "L'ouverture, la dernière minute, les 10 dernières secondes, le temps changé et le gagnant.", 20, -37)
    ask(2, "Contre la triche", -62)
    local why = W.Text(cols[2], F.small, C.text)
    why:SetPoint("TOPLEFT", 0, -79)
    why:SetPoint("RIGHT", cols[2], "RIGHT", 0, 0)
    why:SetJustifyV("TOP")
    if why.SetWordWrap then why:SetWordWrap(true) end
    W.Label(why, "Les tickets se comptent sur l'or laissé : les dons moins les retraits pendant le jackpot.")
    Q.look = L.Check(cols[2], "Compter aussi ses retraits des 24 h d'avant", function()
        if UI.guild then set("look24", not L.Data(UI.guild).jrules.look24) end
    end, { "Les retraits des 24 h d'avant",
        "Les retraits d'un joueur dans les 24 heures avant le jackpot, moins ses dons, lui retirent autant de tickets : l'or de la guilde retiré puis redonné ne rapporte rien." })
    place(Q.look, 2, 0, -114)
    sub(2, "L'or retiré juste avant puis redonné ne rapporte rien.", 20, -134)
    self.Q = Q
    -- en bas : ce que donnent ces règles, puis la banque et le bouton
    self.summary = W.Text(sh, F.small, C.muted)
    self.summary:SetPoint("BOTTOMLEFT", 14, 62)
    self.summary:SetPoint("RIGHT", sh, "RIGHT", -14, 0)
    if W.Poli() then
        local band = CreateFrame("Frame", nil, sh)
        band:SetPoint("BOTTOMLEFT")
        band:SetPoint("BOTTOMRIGHT")
        band:SetHeight(52)
        W.Sh.Box(sh, { at = band, r = 8, corners = "bottom", sub = 1, fill = { 1, 1, 1, 0.025 } })
    else
        local fline = W.Rect(sh, T.dore and T.HEAD_LINE or C.line, "BORDER")
        fline:SetPoint("BOTTOMLEFT", 1, 52)
        fline:SetPoint("BOTTOMRIGHT", -1, 52)
        fline:SetHeight(1)
    end
    self.launch = W.Button(sh, "Lancer le jackpot", function() L:AskStart() end,
        { h = T.dore and 32 or 28, red = true, font = T.dore and F.card or F.body, pad = 40 })
    self.launch:SetPoint("BOTTOMRIGHT", -12, 10)
    self.bank = Pill(sh)
    self.bank:SetPoint("RIGHT", self.launch, "LEFT", -12, 0)
    self.stay = W.Text(sh, F.body, C.text)
    self.stay:SetPoint("BOTTOMLEFT", 14, 29)
    W.Label(self.stay, "Reste à la banque du début à la fin.")
    self.stay2 = W.Text(sh, F.tiny, C.muted)
    self.stay2:SetPoint("BOTTOMLEFT", 14, 13)
    self.stay2:SetPoint("RIGHT", self.bank, "LEFT", -12, 0)
    if self.stay2.SetWordWrap then self.stay2:SetWordWrap(false) end
    W.Label(self.stay2, "Banque fermée ou /reload : pause. La fenêtre de l'addon, elle, peut se fermer.")
    -- la validation : par-dessus le panneau, avant que le jackpot parte
    local ask = CreateFrame("Frame", nil, sh)
    ask:SetAllPoints()
    ask:SetFrameLevel(sh:GetFrameLevel() + 20)
    ask:EnableMouse(true)
    if W.Poli() then
        ask.veil = W.Sh.Box(ask, { r = 8, fill = { 0, 0, 0, 0.72 } }).fill
    else
        ask.veil = W.Rect(ask, { 0, 0, 0, 0.72 })
        ask.veil:SetAllPoints()
    end
    local box = L.Box(ask)
    box:SetSize(470, 128)
    box:SetPoint("CENTER", 0, 10)
    if W.Poli() then box.shadow = W.Sh.Shadow(box, 8) end
    ask.title = W.Text(box, T.dore and F.card or F.head, C.accent)
    ask.title:SetPoint("TOPLEFT", 18, -16)
    ask.title:SetPoint("RIGHT", box, "RIGHT", -18, 0)
    ask.text = W.Text(box, F.small, C.text)
    ask.text:SetPoint("TOPLEFT", 18, -44)
    ask.text:SetPoint("RIGHT", box, "RIGHT", -18, 0)
    ask.text:SetJustifyV("TOP")
    if ask.text.SetWordWrap then ask.text:SetWordWrap(true) end
    ask.go = W.Button(box, "Lancer", function()
        if UI.guild and L.Data(UI.guild).jrules.dur ~= ask.dur then return L:AskStart() end
        ask:Hide(); L.Start(UI.guild)
    end,
        { h = T.dore and 30 or 26, red = true, font = T.dore and F.card or F.body, pad = 44 })
    ask.go:SetPoint("BOTTOMRIGHT", -14, 14)
    ask.back = W.Button(box, "Retour", function() ask:Hide() end, { h = T.dore and 26 or 26, font = T.dore and F.small or F.body })
    ask.back:SetPoint("RIGHT", ask.go, "LEFT", -8, 0)
    ask:Hide()
    self.ask = ask
    -- (l'onglet quitté, la fenêtre fermée : la question ne revient pas toute seule ; pas le panneau,
    -- que chaque rafraîchissement cache et remontre)
    root:SetScript("OnHide", function() ask:Hide() end)
end

-- « Lancer le jackpot » : la validation, qui rappelle de garder la banque ouverte
function L:AskStart()
    local guild = UI.guild
    if not guild or not L.CanStart(guild) then self.ask:Hide() return end
    for _, k in ipairs({ "dur", "price", "pct" }) do self.Q[k].num.edit:ClearFocus() end
    self.ask.dur = L.Data(guild).jrules.dur
    self:AskText()
    self.ask:Show()
    L.askAt = GetTime()
    if GBW.HoldTabs then GBW.HoldTabs() end
end
function L:AskText()
    local m = Minutes(self.ask.dur)
    self.ask.title:SetText(Tf("Lancer le jackpot pour %s ?", m))
    self.ask.text:SetText(Tf("Garde la banque de guilde ouverte pendant %s. Si elle se ferme, ou après un /reload, le jackpot se met en pause et le temps s'arrête jusqu'à ce que tu la rouvres.", m))
end

-- les choix du panneau, d'après les règles
function L:SyncSetup()
    local guild = UI.guild
    if not guild then return end
    local r, Q = L.Data(guild).jrules, self.Q
    if not Q.dur.num.edit:HasFocus() then Q.dur.num:Set(math.floor(r.dur / 60)) end
    Q.dur.after:SetText(Tr((r.dur <= 60) and "minute" or "minutes"))
    Q.all:SetOn(r.all)
    Q.part:SetOn(not r.all)
    Q.pct:SetEnabled(not r.all)
    W.Color(Q.keep, r.all and C.faint or C.muted)
    Q.announce:SetOn(r.announce)
    Q.look:SetOn(r.look24)
    if not Q.price.num.edit:HasFocus() then Q.price.num:Set(r.price) end
    if not Q.pct.num.edit:HasFocus() then Q.pct.num:Set(r.part) end
    self.summary:SetText(L.JSentence(r, true))
end

-- le jackpot en cours : cinq cartes, la pause, et (en commun avec un tirage) la liste, les faits, la bande
L.CARDS = { "Fin dans", "Pot", "Tickets", "Participants", "Banque" }
function L:BuildLive(root)
    self.cards = {}
    for i = 1, 5 do
        local c
        if T.dore then c = T.StatCard(root)
        else
            c = CreateFrame("Frame", nil, root)
            c:SetHeight(UI.V.gold.CARD_H)
            c.bg, c.edge = W.Panel(c, C.panel, C.cardEdge, 8)
            if c.bg.Shade and W.Poli() then c.bg:Shade({ 0.102, 0.114, 0.137, 1 }, { 0.086, 0.098, 0.118, 1 }) end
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
        W.Label(c.label, L.CARDS[i], not T.dore and W.Upper or nil)
        if c.sub.SetWordWrap then c.sub:SetWordWrap(false) end
        self.cards[i] = c
    end
    -- le temps : une barre à la place de la petite ligne
    local c1 = self.cards[1]
    if W.Poli() then
        -- (thème Simple poli : la barre et son remplissage en pilules)
        c1.track = CreateFrame("Frame", nil, c1)
        c1.track:SetHeight(4)
        c1.track:SetPoint("BOTTOMLEFT", 12, 12)
        c1.track:SetPoint("BOTTOMRIGHT", -10, 12)
        W.Sh.Box(c1.track, { r = 99, layer = "ARTWORK", fill = { 1, 1, 1, 0.07 } })
        c1.fill = CreateFrame("Frame", nil, c1.track)
        c1.fill:SetHeight(4)
        c1.fill:SetPoint("LEFT", c1.track, "LEFT", 0, 0)
        W.Sh.Box(c1.fill, { r = 99, layer = "OVERLAY", fill = C.accent })
    else
        c1.track = W.Rect(c1, T.dore and { 1, 0.82, 0, 0.10 } or C.track, "ARTWORK")
        c1.track:SetHeight(4)
        c1.track:SetPoint("BOTTOMLEFT", T.dore and 14 or 12, T.dore and 13 or 12)
        c1.track:SetPoint("BOTTOMRIGHT", T.dore and -14 or -10, T.dore and 13 or 12)
        c1.fill = W.Rect(c1, T.dore and T.GOLD_DIM or C.accent, "OVERLAY")
        c1.fill:SetHeight(4)
        c1.fill:SetPoint("LEFT", c1.track, "LEFT", 0, 0)
    end
    c1.sub:Hide()
    -- de chaque côté du chrono, pour celui qui l'a lancé : - et + (Maj : 5 minutes)
    local function step(sign)
        return function(b)
            L.Shift(UI.guild, sign * ((IsShiftKeyDown and IsShiftKeyDown()) and L.STEP_BIG or L.STEP))
            local live = L.Live(UI.guild)
            if live then L:LiveTick(UI.guild, live) end
            -- (la bulle sous la souris suit : le bouton a pu s'éteindre)
            if GameTooltip and GameTooltip.IsOwned and GameTooltip:IsOwned(b) then W.Tip(b, b.tip, "ANCHOR_BOTTOM") end
        end
    end
    c1.less = L.StepButton(c1, false, step(-1))
    c1.less:SetPoint("LEFT", c1.value, "LEFT", 0, 0)
    c1.more = L.StepButton(c1, true, step(1))
    c1.more:SetPoint("RIGHT", c1.value, "RIGHT", 0, 0)
    c1.less.tip = function(tt) L.StepTip(tt, false) end
    c1.more.tip = function(tt) L.StepTip(tt, true) end
    -- le temps qui vient d'être ajouté ou retiré, un instant, sur la ligne du titre
    c1.delta = W.Text(c1, F.small, C.green, "RIGHT")
    c1.delta:SetPoint("TOPRIGHT", c1.label, "TOPRIGHT", 0, 0)
    -- la banque : un point devant le mot
    local c5 = self.cards[5]
    c5.word = W.Text(c5, F.num, C.green)
    if T.dore then c5.word:SetPoint("LEFT", c5, "TOPLEFT", 14 + 17, -38)
    else c5.word:SetPoint("TOPLEFT", c5, "TOPLEFT", 12 + 17, -24) end
    c5.dot = T.Disc(c5, 9, C.green, "OVERLAY")
    c5.dot:SetPoint("RIGHT", c5.word, "LEFT", -8, 0)
    c5.value:SetText("")
    -- la banque fermée : le bandeau de la pause
    local pause = CreateFrame("Frame", nil, root)
    pause:SetHeight(28)
    pause.bg, pause.edge = W.Panel(pause, { C.red[1], C.red[2], C.red[3], 0.10 }, { C.red[1], C.red[2], C.red[3], W.Poli() and 0.35 or 0.45 }, 8)
    pause.dot = T.Disc(pause, 9, C.red, "ARTWORK")
    pause.dot:SetPoint("LEFT", 12, 0)
    pause.text = W.Text(pause, F.small, C.text)
    pause.text:SetPoint("LEFT", pause.dot, "RIGHT", 9, 0)
    pause.text:SetPoint("RIGHT", pause, "RIGHT", -12, 0)
    if pause.text.SetWordWrap then pause.text:SetWordWrap(false) end
    self.pause = pause
    for _, c in ipairs(self.cards) do L.Body(c) end
end

-- Peut-on ajouter (plus) ou retirer du temps ? Non : la raison, en orange dans la bulle.
function L.StepState(live, plus)
    local ok, why = L.CanShift(live)
    if not ok then return false, why end
    if plus and live.run + L.Left(live) >= L.DUR_MAX - 0.5 then
        return false, Tf("Le jackpot dure déjà le plus longtemps possible : %s minutes.", W.Group(math.floor(L.DUR_MAX / 60)))
    end
    if not plus and L.Left(live) <= L.MIN_LEFT then
        return false, Tr("Il reste 1 minute ou moins : le temps ne descend pas plus bas.")
    end
    return true, nil
end

-- la bulle de - et de +
function L.StepTip(tt, plus)
    local live = L.Live(UI.guild)
    tt:SetText(Tr(plus and "Ajouter 1 minute" or "Retirer 1 minute"), 1, 1, 1)
    local ok, why = L.StepState(live, plus)
    if not ok then
        if why then tt:AddLine(why, 1, 0.63, 0.25, true) end
        return
    end
    tt:AddLine(Tr(plus and "Maj+clic : 5 minutes." or "Maj+clic : 5 minutes. Le temps ne descend pas sous 1 minute."), 0.8, 0.82, 0.86, true)
    if live.announce then tt:AddLine(Tr("Annoncé dans la guilde."), 0.55, 0.58, 0.64) end
end

-- un petit bouton carré, - ou + dessiné (pas un caractère : toutes les polices ne l'ont pas)
function L.StepButton(parent, plus, onClick)
    local b = W.Button(parent, "", onClick, { w = 24, h = 24, font = F.small })
    local c = T.dore and T.GOLD or C.text
    b.bar = W.Rect(b, c, "OVERLAY")
    b.bar:SetSize(10, 2)
    b.bar:SetPoint("CENTER", 0, 0)
    if plus then
        b.stem = W.Rect(b, c, "OVERLAY")
        b.stem:SetSize(2, 10)
        b.stem:SetPoint("CENTER", 0, 0)
    end
    if W.Poli() then
        -- (le trait et la barre en pixels entiers, de même parité que le bouton : au centre exact ; refait
        -- quand l'échelle change)
        b.Refit = function(self)
            local B, u = W.Sh.PixelSize(self, 24)
            local len, th = W.Sh.PixelSize(self, 10), math.max(2, W.Sh.PixelSize(self, 2))
            if (len - th) % 2 == 1 then len = len + 1 end
            if (B - len) % 2 == 1 then len, th = len + 1, th + 1 end
            self.bar:SetSize(len * u, th * u)
            if self.stem then self.stem:SetSize(th * u, len * u) end
        end
        b:Refit()
        W.Sh.Track(b)
    end
    -- utilisable ou non : le signe grisé (le bouton reste survolable, pour dire pourquoi)
    function b:SetUsable(on)
        self.usable = on and true or false
        local k = on and c or C.faint
        self.bar:SetColorTexture(k[1], k[2], k[3], k[4] or 1)
        if self.stem then self.stem:SetColorTexture(k[1], k[2], k[3], k[4] or 1) end
    end
    return b
end

-- après le tirage : le gagnant
function L:BuildResult(root)
    local card = L.Box(root)
    card:SetHeight(134)
    card:SetPoint("TOPLEFT", UI.PAD, -self.top)
    card:SetPoint("TOPRIGHT", -UI.PAD, -self.top)
    self.card = card
    self.cTitle = W.Text(card, T.dore and F.label or F.head, C.accent, "CENTER")
    self.cTitle:SetPoint("TOP", 0, -12)
    self.cName = W.Text(card, F.name, C.text, "CENTER")
    self.cName:SetPoint("TOP", self.cTitle, "BOTTOM", 0, -8)
    self.cName:SetPoint("LEFT", 16, 0)
    self.cName:SetPoint("RIGHT", -16, 0)
    self.cGain = W.Text(card, F.mid, C.text, "CENTER")
    self.cGain:SetPoint("TOP", self.cName, "BOTTOM", 0, -4)
    self.cGain:SetPoint("LEFT", 16, 0)
    self.cGain:SetPoint("RIGHT", -16, 0)
    self.cInfo = W.Text(card, F.small, C.muted, "CENTER")
    self.cInfo:SetPoint("TOP", self.cGain, "BOTTOM", 0, -6)
    self.cInfo:SetPoint("LEFT", 16, 0)
    self.cInfo:SetPoint("RIGHT", -16, 0)
    local bh = T.dore and 26 or 22
    self.given = W.Choice(card, "Lot remis", function() L:ToggleDone() end, { h = bh, font = F.small })
    self.given.tip = { "Lot remis", "À cocher une fois l'or envoyé au gagnant. Les autres officiers le voient." }
    self.announce = W.Button(card, "Annoncer à la guilde", function() L:AnnounceNow() end, { h = bh, font = F.small })
    self.announce.tip = function(tt)
        tt:SetText(Tr("Annoncer à la guilde"), 1, 1, 1)
        tt:AddLine(Tr("Écrit dans le canal de guilde, en ton nom :"), 0.8, 0.82, 0.86, true)
        tt:AddLine(L.shownDraw and L.Announce(L.shownDraw) or "", 0.25, 1, 0.25, true)
    end
    self.said = CreateFrame("Frame", nil, card)
    self.said:SetSize(150, bh)
    self.said.dot = T.Disc(self.said, 7, C.green, "ARTWORK")
    self.said.dot:SetPoint("LEFT", 4, 0)
    self.said.text = W.Text(self.said, F.small, C.green)
    self.said.text:SetPoint("LEFT", self.said.dot, "RIGHT", 7, 0)
    W.Label(self.said.text, "Annoncé dans la guilde")
    function self.said:Fit() self:SetWidth(math.floor(4 + 7 + 7 + (self.text:GetStringWidth() or 120) + 6)) end
    self.said:Fit()
    fits[#fits + 1] = self.said
    self.again = W.Button(card, "Nouveau jackpot", function()
        L.mode = (L.from == "past") and "past" or "now"
        L.shown, L.from, L.key = nil, nil, nil
        UI:Refresh()
    end, { h = bh, font = F.small })
    -- (les noms qui défilent avant le gagnant : une bande sur la ligne du nom, un cadre au milieu)
    local reel = CreateFrame("Frame", nil, card)
    reel:SetPoint("TOP", self.cTitle, "BOTTOM", 0, -8)
    reel:SetPoint("LEFT", 16, 0)
    reel:SetPoint("RIGHT", -16, 0)
    reel:SetHeight(18)
    reel.box = CreateFrame("Frame", nil, reel)
    reel.box:SetSize(L.SLOT - 8, 26)
    reel.box:SetPoint("CENTER")
    reel.box.fill, reel.box.edge = W.Panel(reel.box, C.clear or { 0, 0, 0, 0 }, C.line, 6)
    reel.meter = W.Text(reel, F.name, C.text)                -- (mesure les pseudos : sans largeur, vide hors mesure)
    reel.meter:SetPoint("CENTER")
    reel.over = CreateFrame("Frame", nil, reel)
    reel.over:SetAllPoints()
    reel.over:SetFrameLevel(reel.box:GetFrameLevel() + 1)
    reel.names = {}
    for i = 1, 7 do
        local fs = W.Text(reel.over, F.name, C.muted, "CENTER")
        fs:SetWidth(L.SLOT - 12)
        fs:SetWordWrap(false)
        reel.names[i] = fs
    end
    reel:Hide()
    self.reel = reel
    card:SetScript("OnUpdate", function() local dr = L.shownDraw; if dr and L.rolls[dr.id] then L:Roll() end end)
end

-- les boutons du gagnant, centrés sous lui
function L:PlaceResultButtons(list)
    local w = -8
    for _, b in ipairs(list) do w = w + (b:GetWidth() or 100) + 8 end
    local x = -math.floor(w / 2)
    for _, b in ipairs({ self.given, self.announce, self.said, self.again }) do b:Hide() end
    for _, b in ipairs(list) do
        b:ClearAllPoints()
        b:SetPoint("BOTTOMLEFT", self.card, "BOTTOM", x, 12)
        b:Show()
        x = x + (b:GetWidth() or 100) + 8
    end
end

-- Le défilement : tous les participants qui ont un ticket passent sous le cadre du milieu, de plus en plus
-- lentement, jusqu'au gagnant, déjà tiré au sort selon les tickets (L.Pick). 8,5 s qui ralentissent, le
-- gagnant seul jusqu'à 10 s, puis le résultat. L.rolls : l'heure (GetTime) où chaque défilement a commencé.
L.ROLL, L.SPIN, L.SLOT = 10, 8.5, 150
L.rolls = {}
function L.Rolling(dr) local t0 = L.rolls[dr.id]; return t0 ~= nil and GetTime() - t0 < L.ROLL end

-- au moins deux participants avec un ticket (seul, il n'y a rien à faire défiler), tous là (chez un autre
-- officier, ils arrivent après le tirage, en plusieurs messages), le gagnant parmi eux
function L.Spins(dr)
    local n, win = 0, dr.winners[1] and dr.winners[1].key
    local found = false
    for _, p in ipairs(dr.players or {}) do
        if (p.tickets or 0) > 0 then
            n = n + 1
            if p.key == win then found = true end
        end
    end
    return dr.kind == "j" and n >= 2 and n >= (dr.n or 0) and found
end

-- la bande d'un tirage : ses participants mélangés (le même ordre chez tous, tiré de son id), le rang du
-- gagnant au bout, après au moins 45 noms (et chaque participant passé au moins une fois), et la place de
-- chaque nom, réglée sur le plus long (meter : un texte à sa police) pour qu'aucun ne soit jamais coupé
function L.Reel(dr, meter)
    local wd = L.WheelOf(dr)
    if wd then return L.WheelReel(wd, meter) end
    local keys = {}
    for _, p in ipairs(dr.players or {}) do if (p.tickets or 0) > 0 then keys[#keys + 1] = p.key end end
    table.sort(keys)
    local seed = 7
    for i = 1, #dr.id do seed = (seed * 31 + dr.id:byte(i)) % 2147483647 end
    for i = #keys, 2, -1 do
        seed = (seed * 16807) % 2147483647
        local j = seed % i + 1
        keys[i], keys[j] = keys[j], keys[i]
    end
    local n, at, names = #keys, 1, {}
    for i, k in ipairs(keys) do
        names[i] = GBW.Short(k)
        if k == dr.winners[1].key then at = i end
    end
    local least = math.min(150, math.max(45, n + 6))
    local wide = 0
    if meter then
        for _, name in ipairs(names) do
            meter:SetText(name)
            local w = meter.GetUnboundedStringWidth and meter:GetUnboundedStringWidth() or meter:GetStringWidth()
            wide = math.max(wide, w or 0)
        end
        meter:SetText("")
    end
    return { names = names, n = n, last = least + (at - least) % n, slot = math.max(L.SLOT, math.ceil(wide) + 40) }
end

function L:Roll()
    local dr, reel = L.shownDraw, self.reel
    local t = GetTime() - L.rolls[dr.id]
    if t >= L.ROLL then
        L.rolls[dr.id] = nil
        if dr.sayAt and dr.by == GBW.Me() then L.SayEnd(dr, true) end    -- (avant le résultat et son bouton)
        L.key = nil
        UI:Refresh()
        return
    end
    if reel.id ~= dr.id then
        reel.id, reel.list, reel.landed, reel.edgeA = dr.id, L.Reel(dr, reel.meter), nil, nil
        reel.box:SetWidth(reel.list.slot - 8)
        for _, fs in ipairs(reel.names) do fs:SetWidth(reel.list.slot - 12) end
    end
    local list, slot = reel.list, reel.list.slot
    -- la position, en noms : vite au départ, de plus en plus lentement, le gagnant sous le cadre à 8,5 s
    local u = math.min(1, t / L.SPIN)
    local pos = list.pos and list.pos(math.min(t, L.SPIN)) or (list.last - 1) * (1 - (1 - u) ^ 3)
    -- (3.2.0, en vue Roue ; en Liste, voir 3.3.1 plus bas) la bande qui suit la roue avance d'un nom par part :
    -- une part fine passée vite à la fin la faisait
    -- sauter d'un nom d'un coup. Sa place est une moyenne de celles de la roue de 0,15 s avant à 0,15 s après
    -- (pondérée en triangle : elle démarre et s'arrête en douceur), rendue à la place exacte dans les 0,15 s avant
    -- l'arrêt : sans retard, la même sur chaque machine, exactement sur le gagnant à 8,5 s. (3.2.1) Ses noms
    -- sont là dès le départ (elle avance d'abord à un rythme lisible, L.WheelReel) et s'effacent seulement
    -- pendant le passage éclair d'un groupe de parts fines, en fondu (0,12 s au plus du tout au rien ; après
    -- l'arrêt, ils reviennent en fondu, celui du gagnant compris). Simulé sur des milliers de tirages de 2 à 150
    -- joueurs, gros donneurs compris : toujours sur le gagnant, l'opacité jamais plus de 0,14 d'une image à
    -- l'autre à 60 images par seconde.
    local legible = 1
    if list.pos then
        local SP = L.SPIN
        local function raw(x) return list.pos(math.max(0, math.min(SP, x))) end
        local function at(x)
            x = math.max(0, math.min(SP, x))
            local sum, wsum = 0, 0
            for k = -6, 6 do
                local w = 7 - math.abs(k)
                sum, wsum = sum + w * raw(x + 0.025 * k), wsum + w
            end
            local r = raw(x)
            return r + (sum / wsum - r) * math.max(0, math.min(1, (SP - x) / 0.15))
        end
        local tt = math.min(t, SP)
        pos = (tt >= SP) and raw(SP) or at(tt)
        -- (3.3.1) en vue Liste, la roue n'est pas montrée : la bande ne la suit plus (ses grosses et ses fines parts
        -- la faisaient s'arrêter puis repartir d'un coup, et son recalage final reculer un peu, vu en direct). Elle
        -- ralentit régulièrement, de L.PACE noms par seconde jusqu'à zéro à 8,5 s, sur la même place finale : le
        -- même gagnant au même instant que la roue, chez chacun. Passer d'une vue à l'autre pendant le tirage change
        -- les noms montrés, jamais le gagnant
        local listView = not (L.view == "wheel" and self.wheel)
        if listView then
            local stop = raw(SP)
            local dist = math.min(L.PACE * SP / 2, math.max(0, stop - raw(0)))
            local k = 1 - tt / SP
            pos = stop - dist * k * k
        end
        local wd = list.wd
        local u = 1 - tt / SP
        -- (sa vitesse moyenne : en Liste, la sienne ; en Roue, régulière jusqu'à list.pace, puis celle de la roue)
        local speed
        if listView then speed = L.PACE * u           -- (la sienne, jamais plus que L.PACE : toujours lisible)
        else
            speed = wd and ((tt < (list.pace or 0)) and L.PACE or (wd.c.d * 3 * u * u / SP * wd.m.n / 360)) or 0
            local a, b = math.max(0, tt - 0.25), math.min(SP, tt + 0.25)
            if b - a > 0.05 then speed = math.max(speed, math.abs(raw(b) - raw(a)) / (b - a)) end
        end
        local goal = (t >= SP) and 1 or math.max(0, math.min(1, (40 - speed) / 25))
        -- (3.2.1, relecture) en roue, la bande montrerait jusqu'à list.pace d'autres noms que la part sous la
        -- flèche, qu'on lit sur la roue : elle n'y apparaît, en fondu, qu'une fois calée sur elle (comme en 3.2.0)
        if L.view == "wheel" and self.wheel and tt < (list.pace or 0) then goal = 0 end
        local now = GetTime()
        -- (une nouvelle course, ou son temps qui saute : le fondu repart de là où il doit être)
        local jump = math.abs((t - (reel.att or t)) - (now - (reel.aat or now))) > 0.25
        if reel.aid ~= dr.id or not reel.alpha or now - (reel.aat or 0) > 0.5 or jump then
            reel.alpha = goal
        else
            local most = (now - reel.aat) / 0.12
            reel.alpha = reel.alpha + math.max(-most, math.min(most, goal - reel.alpha))
        end
        reel.aid, reel.aat, reel.att = dr.id, now, t
        legible = reel.alpha
    end
    reel.place = pos
    local landed = t >= L.SPIN
    local fade = landed and math.max(0, 1 - (t - L.SPIN) / 0.6) or 1      -- puis les autres s'effacent
    if reel.landed ~= landed then                                            -- (arrêté : ce qu'il gagne)
        reel.landed = landed
        self.cGain:SetText(landed and self.rollGain or Tr("Tirage au sort en cours"))
        W.Color(self.cGain, landed and C.text or C.muted)
    end
    local half = math.min((L.view == "wheel" and self.wheel and list.pos) and slot or 400, math.floor((reel:GetWidth() or 800) / 2))
    local gold = T.dore and T.GOLD or C.accent
    local mt, tx = C.muted, C.text
    local base = math.floor(pos)
    for j, fs in ipairs(reel.names) do
        local k = base + j - 3
        local x = (k - 1 - pos) * slot
        local d = math.abs(x) / half
        if d >= 1 then fs:Hide()
        else
            if fs.k ~= k or fs.id ~= dr.id then fs.k, fs.id = k, dr.id; fs:SetText(list.names[(k - 1) % list.n + 1]) end
            fs:ClearAllPoints()
            fs:SetPoint("CENTER", reel, "CENTER", list.pos and x or math.floor(x + 0.5), 0)
            if landed and k == list.last then
                local m = UI.guild and UI.guild.members[dr.winners[1].key]
                local c = UI.ClassColor(m and m.c)
                fs:SetTextColor(c[1], c[2], c[3], legible)
            else
                local w = math.max(0, 1 - math.abs(x) / slot)                -- 1 sous le cadre
                local a = (1 - d) ^ 1.5 * fade * legible
                fs:SetTextColor(mt[1] + (tx[1] - mt[1]) * w, mt[2] + (tx[2] - mt[2]) * w, mt[3] + (tx[3] - mt[3]) * w, a)
            end
            fs:Show()
        end
    end
    -- le cadre : discret pendant le défilement, plein quand il s'arrête, puis il s'efface avec les autres
    local edge = landed and 0.9 * fade or 0.45
    if reel.edgeA ~= edge then
        reel.edgeA = edge
        local c = reel.edgeC or {}
        reel.edgeC = c
        c[1], c[2], c[3], c[4] = gold[1], gold[2], gold[3], edge
        reel.box.edge:SetColor(c)
        reel.box.fill:SetColorTexture(gold[1], gold[2], gold[3], (landed and 0.12 or 0.06) * fade)
    end
end

-- ---------------------------------------------------------------------------
-- Les actions
-- ---------------------------------------------------------------------------
-- annuler le jackpot en cours demande un second clic dans les 5 secondes
function L:CancelNow()
    local guild = UI.guild
    if not guild or not L.Live(guild) then return end
    if L.confirm and GetTime() - L.confirm < 5 then
        L.confirm = nil
        L.Cancel(guild)
    else
        local at = GetTime()
        L.confirm = at
        C_Timer.After(5, function() if L.confirm == at then L.confirm = nil; UI:Refresh() end end)
    end
    UI:Refresh()
end

-- ce que dit l'annonce d'un tirage (le jackpot ; la loterie d'avant)
function L.Announce(dr)
    if dr.kind == "j" then return L.Ending(dr) end
    local names = {}
    for _, w in ipairs(dr.winners) do names[#names + 1] = GBW.Short(w.key) end
    local one = W.One(dr.n)
    if #names == 1 then
        return Tf(one and "Loterie de la guilde : %s gagne %s. %s participant." or "Loterie de la guilde : %s gagne %s. %s participants.",
            names[1], L.Po(dr.each), W.Group(dr.n))
    end
    return Tf(one and "Loterie de la guilde : %s gagnent %s chacun. %s participant."
        or "Loterie de la guilde : %s gagnent %s chacun. %s participants.", table.concat(names, ", "), L.Po(dr.each), W.Group(dr.n))
end

function L:AnnounceNow()
    local dr = L.shownDraw
    if not dr or dr.state == "x" or dr.said or L.Awaited(dr) then return end   -- (deux clics : une seule fois)
    Say(L.Announce(dr))
    dr.said = GetServerTime()
    if dr.kind == "j" then L.Changed(dr) end
    UI:Refresh()
end

-- décocher un lot qu'un autre officier a remis demande un second clic dans les 5 secondes
function L:ToggleDone()
    local dr = L.shownDraw
    if not dr or dr.state == "x" or not UI.guild then return end
    local paid = (dr.done or 0) > 0
    -- (aussi quand on ne sait pas qui l'a remis)
    if paid and dr.dby ~= GBW.Me() and not (L.undo == dr.id and GetTime() - (L.undoAt or 0) < 5) then
        local at = GetTime()
        L.undo, L.undoAt = dr.id, at
        C_Timer.After(5, function() if L.undo == dr.id and L.undoAt == at then L.undo = nil; UI:Refresh() end end)
        UI:Refresh()
        return
    end
    L.undo = nil
    L.SetDone(UI.guild, dr, paid and 0 or GetServerTime(), GetServerTime())
    UI:Refresh()
end

-- ---------------------------------------------------------------------------
-- Mise en page et contenu
-- ---------------------------------------------------------------------------
function L:Layout()
    local w = (self.tbl.list:GetWidth() or 800) - T.EDGE
    L.pos = UI.ColumnPos(L.COLS, w)
    self.tbl.header:Place(L.pos, T.LEFT)
    for _, row in ipairs(self.tbl.list.rows) do L.PlaceRow(row) end
    L.ppos = UI.ColumnPos(L.PAST, (self.past.list:GetWidth() or 800) - T.EDGE)
    self.past.header:Place(L.ppos, T.LEFT)
    for _, row in ipairs(self.past.list.rows) do UI.PlaceCells(row, L.PAST, L.ppos, T.LEFT) end
    -- (les listes de cette vue ne sont pas dans « list » : leurs lignes se font ici)
    self.tbl.list:Layout()
    self.past.list:Layout()
    L.RANK[1].w = T.dore and 40 or 26                -- (« Rang » en Doré : 34 le coupait dans le jeu)
    L.rpos = UI.ColumnPos(L.RANK, (self.rank.list:GetWidth() or 400) - T.EDGE)
    self.rank.header:Place(L.rpos, T.LEFT)
    for _, row in ipairs(self.rank.list.rows) do UI.PlaceCells(row, L.RANK, L.rpos, T.LEFT) end
    self.rank.list:Layout()
    -- les cinq cartes, à parts égales
    local cw = ((self.root:GetWidth() or 800) - 2 * UI.PAD - 4 * 10) / 5
    for i, c in ipairs(self.cards) do
        c:ClearAllPoints()
        c:SetPoint("TOPLEFT", self.root, "TOPLEFT", UI.PAD + (i - 1) * (cw + 10), -self.top)
        c:SetWidth(cw)
        L.CardRest(c)
    end
    if self.wheelShown then self:WheelPlace() end
end

-- les faits à montrer, trois lignes au plus (n), tous au survol
function L:SetFlags(list, n)
    local f = self.flags
    f.all = list
    local shown = math.min(#list, n)
    for i, line in ipairs(f.lines) do
        local on = i <= shown
        Show(line.mark, on)
        Show(line.bang, on)
        Show(line.text, on)
        if on then
            local s = list[i]
            if i == shown and #list > shown then
                s = Tf("Et %s autres faits du journal : survole pour les voir.", #list - shown + 1)
            end
            line.text:SetText(s)
        end
    end
    f:SetHeight(shown > 0 and (14 + shown * 17 - 3) or 1)
    Show(f, shown > 0)
    return shown > 0 and (14 + shown * 17 - 3) or 0
end

-- la liste des joueurs : la recherche, puis les participants (live : le jackpot en cours)
function L:SetPlayers(list, key, live)
    local q = UI.S.search or ""
    key = key .. "|" .. q .. "|" .. tostring(L.flash and L.flash.at or 0) .. "|" .. ns.Lang()
    if L.key == key then self.tbl.list:Update(); return end
    L.peak = 0
    for _, p in ipairs(list) do
        p.live = live
        if (p.chance or 0) > L.peak then L.peak = p.chance end
    end
    local shown = {}
    for _, p in ipairs(list) do
        if q == "" or W.Fold(p.name):find(q, 1, true) or W.Fold(p.key):find(q, 1, true) then shown[#shown + 1] = p end
    end
    self.tbl.list:SetData(shown, L.key ~= nil and L.lastQ == q)
    L.key, L.lastQ = key, q
end

local function Row(guild, key, given, tickets, total)
    local m = guild.members and guild.members[key]
    return { key = key, name = GBW.Short(key), class = m and m.c, rank = m and m.rn, given = given, tickets = tickets,
        chance = (total > 0) and (tickets / total) or 0 }
end

local function Clock(s)
    s = math.max(0, math.ceil(s))
    if s >= 3600 then
        return math.floor(s / 3600) .. ":" .. string.format("%02d", math.floor(s / 60) % 60) .. ":" .. string.format("%02d", s % 60)
    end
    return math.floor(s / 60) .. ":" .. string.format("%02d", s % 60)
end
L.Clock = Clock

function L:Refresh(guild)
    self.wheelShown, self.wheelOK = false, false
    self:Refresh0(guild)
    if not self.wheel then return end
    Show(self.wheelWell, self.wheelShown)
    if not self.wheelShown then
        self.wheel:Halt()
        L.replay = nil
    elseif L.replay and not (L.mode == "result" and L.shown == L.replay.id) then
        L.replay = nil
        self:ReplayLit()
    end
    local seg = self.viewSeg
    Show(seg, self.wheelOK and true or false)
    seg:Set(L.view == "wheel" and "wheel" or "list")
    -- la mention des rangs à gauche du bouton ; dans une fenêtre étroite, elle se retire
    local who = self.who
    who:ClearAllPoints()
    if self.wheelOK then
        local line = T.dore and -T.TOOLS_H / 2 or -21
        who:SetPoint("RIGHT", seg, "LEFT", -12, 0)
        local left = (T.dore and (T.TOOL_X + 6) or UI.PAD) + (self.seg:GetWidth() or 0) + 12
        local room = (self.root:GetWidth() or 800) - UI.PAD - (seg:GetWidth() or 0) - 12 - left
        Show(who, (who:GetStringWidth() or 0) <= room)
    else
        who:SetPoint("RIGHT", self.root, "TOPRIGHT", -UI.PAD, T.dore and -T.TOOLS_H / 2 or -21)
        who:Show()
    end
end

function L:Refresh0(guild)
    local PAD = UI.PAD
    local parts = { self.setup, self.act, self.card, self.flags, self.pause, self.tbl.well or self.tbl.host,
        self.past.well or self.past.host, self.pastSum, self.total, self.rank.well or self.rank.host, self.rankSum, self.trophySum }
    if self.myCard then parts[#parts + 1] = self.myCard end
    for _, c in ipairs(self.cards) do parts[#parts + 1] = c end
    for _, f in ipairs(parts) do f:Hide() end
    -- (le podium n'est caché que s'il doit l'être : caché puis remontré, ses animations repartiraient)
    if not guild then if self.podium then self.podium:Hide() end; if self.trophy then self.trophy:Hide() end; return end
    local d = L.Data(guild)
    local live = d.live
    if live and not ticker and Mine(live) then L.Arm() end
    if L.mode == "result" then
        L.shownDraw = nil
        for _, dr in ipairs(d.draws) do if dr.id == L.shown and #dr.winners > 0 then L.shownDraw = dr end end
        if not L.shownDraw then L.mode, L.from = "now", nil end
    end
    local mode = L.mode
    -- (la question de la validation ne vaut que pour le panneau de départ)
    if mode ~= "now" or live then self.ask:Hide() end
    if mode == "trophy" and not self.trophy then L.mode, mode = "now", "now" end
    self.seg:Set((mode == "past" or L.from == "past") and "past" or ((mode == "rank" or mode == "trophy") and mode or "now"))
    if self.podium then Show(self.podium, mode == "rank") end
    -- (le mur n'est caché que s'il doit l'être : caché puis remontré, son apparition repartirait)
    if self.trophy then Show(self.trophy, mode == "trophy") end
    local draws = L.Draws(guild)
    local pastB, label = self.seg.buttons.past, Tf("Tirages passés (%s)", #draws)
    if not T.dore then
        pastB:SetLabel(label)
        -- (3.2.0) le bouton qui suit se décale avec lui
        local gap, x = W.ChipGap(), W.Poli() and 2 or 0
        for _, b in ipairs(self.seg.order) do
            b:ClearAllPoints()
            b:SetPoint("LEFT", self.seg, "LEFT", x, 0)
            x = x + (b:GetWidth() or 40) + gap
        end
        self.seg:SetWidth(math.max(1, x - gap + (W.Poli() and 2 or 0)))
    else
        -- thème Doré : chaque bouton de la bande à la largeur de son texte, collés les uns aux autres
        pastB.label:SetText(label)
        local x = 0
        for _, b in ipairs(self.seg.order) do
            local w = math.floor((b.label:GetStringWidth() or 60) + 22)
            b:SetWidth(w)
            b:ClearAllPoints()
            b:SetPoint("LEFT", self.seg, "LEFT", x, 0)
            x = x + w
        end
        self.seg:SetWidth(math.max(1, x))
    end
    if mode == "trophy" then
        -- (3.3.0) le mur des trophées sur toute la place (sans le bandeau du total) ; la ligne du bas et « Ma carte »
        local tw = self.trophy
        tw:ClearAllPoints()
        tw:SetPoint("TOPLEFT", self.root, "TOPLEFT", PAD, -self.top)
        tw:SetPoint("BOTTOMRIGHT", self.root, "BOTTOMRIGHT", -PAD, 30)
        self.trophySum:Show()
        self.trophySum:ClearAllPoints()
        self.trophySum:SetPoint("BOTTOMLEFT", PAD + 2, 10)
        self.myCard:ClearAllPoints()
        self.myCard:SetPoint("BOTTOMRIGHT", self.root, "BOTTOMRIGHT", -PAD, 8)
        self.myCard:Show()
        -- (bornée à gauche de « Ma carte » : trop longue, elle se coupe au lieu de passer dessous)
        self.trophySum:SetPoint("BOTTOMRIGHT", self.myCard, "BOTTOMLEFT", -24, 2)    -- (suit la fenêtre redimensionnée)
        if self.trophySum.SetWordWrap then self.trophySum:SetWordWrap(false) end
        self.trophySum:SetJustifyH("LEFT")
        self.trophySum:SetText(tw:Fill(guild))
        return
    end
    if mode == "rank" then
        -- (3.2.0) le total en haut ; le podium à gauche, le tableau à droite, la ligne du bas
        local shift = self:FillTotal(L.Total(guild))
        self.total:ClearAllPoints()
        self.total:SetPoint("TOPLEFT", PAD, -self.top)
        self.total:SetPoint("TOPRIGHT", -PAD, -self.top)
        self.total:Center()
        local box = self.rank.well or self.rank.host
        box:ClearAllPoints()
        box:SetPoint("TOPRIGHT", self.root, "TOPRIGHT", -PAD, -self.top - shift)
        box:SetPoint("BOTTOMRIGHT", self.root, "BOTTOMRIGHT", -PAD, 30)
        if self.podium then
            box:SetWidth(T.dore and 430 or 420)          -- (Doré : sa colonne « Rang » de 40, 14 de plus qu'avant)
            self.podium:ClearAllPoints()
            self.podium:SetPoint("TOPLEFT", self.root, "TOPLEFT", PAD, -self.top - shift)
            self.podium:SetPoint("BOTTOMRIGHT", box, "BOTTOMLEFT", -8, 0)
        else
            box:SetPoint("TOPLEFT", self.root, "TOPLEFT", PAD, -self.top - shift)
        end
        self:Layout()
        Show(box, true)
        self.rankSum:Show()
        self.rankSum:ClearAllPoints()
        self.rankSum:SetPoint("BOTTOMLEFT", PAD + 2, 10)
        return self:RefreshRank(guild)
    end
    if mode == "past" then
        -- (3.1.0) le total des loteries en haut, la liste dessous
        local shift = self:FillTotal(L.Total(guild))
        self.total:ClearAllPoints()
        self.total:SetPoint("TOPLEFT", PAD, -self.top)
        self.total:SetPoint("TOPRIGHT", -PAD, -self.top)
        self.total:Center()                     -- (sa largeur peut ne pas changer : OnSizeChanged ne viendrait pas)
        self.past:Place(PAD, -self.top - shift, 30)
        self:Layout()
        Show(self.past.well or self.past.host, true)
        self.pastSum:Show()
        self.pastSum:ClearAllPoints()
        self.pastSum:SetPoint("BOTTOMLEFT", PAD + 2, 10)
        return self:RefreshPast(draws)
    end
    if mode == "result" then return self:RefreshResult(guild, L.shownDraw) end
    if live then return self:RefreshLive(guild, live) end
    -- avant le jackpot
    self.setup:Show()
    self:SyncSetup()
    local ok = L.CanStart(guild)
    local other = L.Elsewhere()
    if other then self.bank:Set(Tf("Jackpot en cours chez %s", GBW.Short(other.by)), C.orange)
    elseif not GBW.IsBankOpen() then self.bank:Set(Tr("Banque fermée"), C.red)
    else self.bank:Set(Tr("Banque ouverte"), C.green) end
    self.launch:SetAlpha(ok and 1 or 0.45)
    self.launch:EnableMouse(ok)
    if not ok then self.ask:Hide() elseif self.ask:IsShown() then self:AskText() end
    local empty = L.empty and (UI.now or GetServerTime()) - L.empty.t < 600 and L.empty.text
    self.lastNote:SetText(empty and Tr(empty) or "")
end

-- le jackpot en cours
function L:RefreshLive(guild, live)
    local PAD = UI.PAD
    local res = L.Tally(live)
    for _, c in ipairs(self.cards) do c:Show() end
    self:Layout()
    local mine = Mine(live)
    local paused = live.pauseAt ~= nil or not mine
    local y = self.top + (T.dore and T.CARD_H or UI.V.gold.CARD_H) + 8
    local lm = self.wheel and L.LiveWheel(res)
    self.wheelOK = lm ~= nil
    if L.view ~= "wheel" then lm = nil end
    if paused and not lm then
        self.pause:ClearAllPoints()
        self.pause:SetPoint("TOPLEFT", PAD, -y)
        self.pause:SetPoint("TOPRIGHT", -PAD, -y)
        self.pause:Show()
        y = y + 28 + 8
    end
    -- les faits : autant de lignes que la place le permet (trois au plus)
    local flags = {}
    for _, f in ipairs(L.Flags(res, live)) do flags[#flags + 1] = L.FlagText(f) end
    local room = lm and ((self.root:GetHeight() or 400) - self.top - 300 - 8 - 44 - 8 - (paused and 36 or 0))
        or ((self.root:GetHeight() or 400) - y - 8 - 44 - 8 - 24 - 3 * 28)
    local fh = self:SetFlags(flags, math.max(1, math.min(3, math.floor((room - 8) / 17))))
    local bottom = 8 + 44 + 8
    if fh > 0 then
        self.flags:ClearAllPoints()
        self.flags:SetPoint("BOTTOMLEFT", PAD, bottom)
        self.flags:SetPoint("BOTTOMRIGHT", -PAD, bottom)
        bottom = bottom + fh + 8
    end
    self.cards[5].label:SetText(T.dore and Tr("Banque") or W.Upper(Tr("Banque")))
    if lm then
        if paused then
            self.pause:ClearAllPoints()
            self.pause:SetPoint("BOTTOMLEFT", PAD, bottom)
            self.pause:SetPoint("BOTTOMRIGHT", -PAD, bottom)
            self.pause:Show()
            bottom = bottom + 28 + 8
        end
        self:WheelShow("live", bottom)
        self:WheelLive(lm)
    else
        self.tbl:Place(PAD, -y, bottom)
        Show(self.tbl.well or self.tbl.host, true)
    end
    self:Layout()
    local list = {}
    for _, p in ipairs(res.list) do
        list[#list + 1] = Row(guild, p.key, p.net - p.net % 10000, p.tickets, res.tickets)
    end
    self:SetPlayers(list, "live|" .. L.ver .. "|" .. #live.ev, true)
    self.tbl.empty:SetText(Tr(#res.list == 0 and (live.opening and "Le jackpot s'ouvre dans un instant : les dons compteront à partir de là."
        or "Personne n'a encore donné. Chaque don à la banque apparaîtra ici.")
        or ((#self.tbl.list.data == 0) and "Aucun joueur ne correspond à la recherche." or "")))
    Show(self.tbl.empty, #self.tbl.list.data == 0)
    self.act:Show()
    self.cancel:Show()
    self.stop:Show()
    self:LiveTick(guild, live, res)
end

-- ce qui bouge chaque demi-seconde : le temps, la banque, la pause, les boutons (sans refaire la liste)
function L:LiveTick(guild, live, res)
    if L.mode ~= "now" or not self.cards[1]:IsShown() then return end
    res = res or L.Tally(live)
    local mine = Mine(live)
    local paused = live.pauseAt ~= nil or not mine
    local left = L.Left(live)
    local c = self.cards
    local stopping = live.stop and mine
    local head = Tr(stopping and "Tirage au sort" or (paused and "En pause" or (live.opening and "Ouverture" or "Fin dans")))
    c[1].label:SetText(T.dore and head or W.Upper(head))
    c[1].value:SetText(stopping and Tr("Imminent") or ((live.opening and not paused) and Tr("Imminente") or Clock(left)))
    W.Color(c[1].value, stopping and (T.dore and T.GOLD or C.accent) or ((paused or live.opening) and C.muted or (T.dore and T.WHITE or C.text)))
    local steps = mine and not live.stop and not live.opening
    Show(c[1].less, steps)
    Show(c[1].more, steps)
    c[1].value:SetJustifyH(steps and "CENTER" or "LEFT")
    if steps then
        -- (éteints, ils restent survolables : leur bulle dit pourquoi)
        c[1].less:SetUsable((L.StepState(live, false)))
        c[1].more:SetUsable((L.StepState(live, true)))
    end
    local sh = L.shifted
    if steps and sh and sh.id == live.id and GetTime() - sh.at < L.MOVED_WAIT and math.abs(sh.a) >= 1 then
        local a = math.abs(sh.a)
        c[1].delta:SetText(((sh.a > 0) and "+" or "-") .. ((a < 59.5) and Tf("%s s", math.floor(a + 0.5)) or L.ShortDur(a)))
        W.Color(c[1].delta, (sh.a > 0) and C.green or C.orange)
        c[1].delta:Show()
    else
        c[1].delta:Hide()
    end
    local tw = c[1].track:GetWidth() or 100
    c[1].fill:SetWidth(math.max(1, math.floor(tw * math.min(1, live.run / math.max(1, live.dur)) + 0.5)))
    c[2].value:SetText(L.Gold(res.pot))
    c[2].sub:SetText(live.all and Tr("tout pour le gagnant") or Tf("%s %% pour le gagnant", live.part))
    c[3].value:SetText(W.Group(res.tickets))
    c[3].sub:SetText(L.PriceText(live.price))
    c[4].value:SetText(W.Group(res.n))
    local last
    for i = #live.ev, 1, -1 do if not live.ev[i].w then last = live.ev[i]; break end end
    c[4].sub:SetText(not last and Tr("aucun don pour le moment") or (last.a >= 10000)
        and Tf("dernier : %s, %s", GBW.Short(last.k), L.Gold(last.a)) or Tf("dernier : %s", GBW.Short(last.k)))
    local open = mine and GBW.IsBankOpen()
    local col = open and C.green or C.red
    c[5].dot:SetVertexColor(col[1], col[2], col[3], 1)
    c[5].word:SetText(Tr(open and "Ouverte" or "Fermée"))
    W.Color(c[5].word, col)
    c[5].sub:SetText(Tr(stopping and "dernière lecture" or (not open and "jackpot en pause")
        or ((live.opening or live.skip) and "lecture de la banque" or "chaque don est compté")))
    if T.dore then c[5].edge:SetColor(open and T.CARD_EDGE or { C.red[1], C.red[2], C.red[3], 0.55 }) end
    -- la pause : ce qui comptera
    if not mine then
        self.pause.text:SetText(Tf("Ce jackpot a été lancé par %s : il ne reprend que sur son personnage.", GBW.Short(live.by)))
    elseif paused and live.opening then
        self.pause.text:SetText(Tr("Banque fermée : le jackpot ne s'est pas encore ouvert. Rouvre la banque pour l'ouvrir."))
    elseif paused then
        local long = GetServerTime() - live.pauseAt > L.PAUSE_MAX
        self.pause.text:SetText(Tr(long and "Banque fermée depuis plus de 10 minutes : les dons faits pendant ce temps ne compteront pas."
            or "Banque fermée : le jackpot est en pause. Rouvre-la dans les 10 minutes : les dons faits entre-temps compteront."))
    end
    -- la bande du bas
    if not mine then
        self.lot:SetText(W.Hex(C.muted) .. Tf("Seul %s peut le reprendre ; tu peux l'annuler.", GBW.Short(live.by)) .. "|r")
        self.lotSub:SetText("")
    elseif live.stop then
        self.lot:SetText(Tr("Lecture des derniers dons, puis le tirage au sort."))
        self.lotSub:SetText(Tr("Quelques secondes : un don fait à la dernière seconde compte aussi."))
    elseif live.opening and not paused then
        self.lot:SetText(Tr((GetTime() - (live.stepAt or 0) > 8) and "La banque répond lentement : le jackpot s'ouvre dès une lecture sûre."
            or "Lecture de la banque : le jackpot s'ouvre dans un instant."))
        self.lotSub:SetText(Tr(live.announce and "L'ouverture sera annoncée dans la guilde." or "Aucune annonce dans la guilde."))
    elseif paused then
        self.lot:SetText(W.Hex(C.red) .. Tr(live.opening and "Rouvre la banque pour ouvrir le jackpot."
            or "Rouvre la banque pour reprendre ou pour tirer au sort.") .. "|r")
        self.lotSub:SetText(L.SaidText(live))
    else
        local each = W.Hex(C.text) .. L.Gold(res.each) .. "|r"
        self.lot:SetText(live.all and Tf("Lot : %s pour le gagnant", each) or Tf("Lot : %s pour le gagnant (%s %% du pot)", each, live.part))
        self.lotSub:SetText(L.SaidText(live))
    end
    self.cancel:SetLabel(Tr((L.confirm and GetTime() - L.confirm < 5) and "Annuler vraiment ?" or "Annuler"))
    W.Color(self.cancel.label, (L.confirm and GetTime() - L.confirm < 5) and C.red or C.text)
    local can = mine and not paused and not live.stop and not live.opening and not live.skip and GBW.IsBankOpen()
    self.stop:SetAlpha(can and 1 or 0.45)
    self.stop:EnableMouse(can)
    Show(self.stop, mine and not live.stop)
end

-- ce qui a été écrit dans la guilde
function L.SaidText(live)
    if not live.announce then return Tr("Aucune annonce dans la guilde.") end
    if live.said10 or live.told10 then
        return Tr((live.said1 or live.told1) and "Annoncés dans la guilde : l'ouverture, la dernière minute, les 10 dernières secondes."
            or "Annoncés dans la guilde : l'ouverture et les 10 dernières secondes.")
    end
    if live.said1 or live.told1 then return Tr("Annoncées dans la guilde : l'ouverture et la dernière minute.") end
    return Tr("Annoncée dans la guilde : l'ouverture.")
end

-- un tirage : le gagnant, les participants, les faits
function L:RefreshResult(guild, dr)
    local PAD = UI.PAD
    self.card:Show()
    local wd = self.wheel and L.WheelOf(dr)
    self.wheelOK = wd ~= nil
    if L.view ~= "wheel" then wd = nil end
    if not wd then
        self.card:ClearAllPoints()
        self.card:SetPoint("TOPLEFT", PAD, -self.top)
        self.card:SetPoint("TOPRIGHT", -PAD, -self.top)
        self.card:SetHeight(134)
        self.cInfo:SetWordWrap(false)
        if self.cInfo.SetMaxLines then self.cInfo:SetMaxLines(1) end
    end
    local jack = dr.kind == "j"
    local names = {}
    for _, w in ipairs(dr.winners) do names[#names + 1] = GBW.Short(w.key) end
    local when, other = W.Date("%d/%m à %H h %M", dr.t), (dr.by ~= GBW.Me()) and GBW.Short(dr.by)
    if jack then
        self.cTitle:SetText(other and Tf("Jackpot de %s, du %s, par %s", L.ShortDur(dr.rules.dur), when, other)
            or Tf("Jackpot de %s, du %s", L.ShortDur(dr.rules.dur), when))
    else
        self.cTitle:SetText(other and Tf("Tirage du %s, par %s", when, other) or Tf("Tirage du %s", when))
    end
    local rolling = L.Rolling(dr)
    local m = guild.members[dr.winners[1].key]
    self.cName:SetText(#names == 1 and names[1] or Tf("%s et %s", table.concat(names, ", ", 1, #names - 1), names[#names]))
    W.Color(self.cName, (#names == 1) and UI.ClassColor(m and m.c) or C.text)
    -- (pendant le défilement, le nom attend à sa place sans se montrer : la bande passe dessus)
    if rolling then self.cName:SetTextColor(1, 1, 1, 0) end
    Show(self.reel, rolling)
    self.rollGain = Tf((#names == 1) and "gagne %s" or "gagnent %s chacun", L.Po(dr.each))
    self.cGain:SetText(rolling and Tr("Tirage au sort en cours") or self.rollGain)
    W.Color(self.cGain, rolling and C.muted or C.text)
    local people = W.Plural(dr.n, "participant", "participants")
    local info = people .. ", " .. W.Plural(dr.tickets, "ticket", "tickets") .. "."
    self.infoExtra = nil
    if #names == 1 and dr.players then
        for _, p in ipairs(dr.players) do
            if p.key == dr.winners[1].key and dr.tickets > 0 then
                local extra = Tf("%s en avait %s, soit %s de chances.", names[1], W.Group(p.tickets), Pct(p.tickets / dr.tickets))
                -- (3.2.0 : gardée pendant le défilement, pour la hauteur de la carte dans la vue en roue)
                if rolling then self.infoExtra = extra else info = info .. " " .. extra end
            end
        end
    end
    local clash = dr.state ~= "x" and L.Conflict(guild, dr)
    if clash then info = W.Hex(C.orange) .. L.ClashText(dr, clash) .. "|r " .. people .. "."; self.infoExtra = nil end
    if dr.state == "x" then
        info = W.Hex(C.red) .. (dr.sby and Tf("Tirage annulé par %s.", GBW.Short(dr.sby)) or Tr("Tirage annulé.")) .. "|r " .. info
    elseif (dr.done or 0) > 0 and L.undo == dr.id then
        info = W.Hex(C.orange) .. L.PaidText(dr, true) .. "|r"
        self.infoExtra = nil
    elseif (dr.done or 0) > 0 then info = W.Hex(C.green) .. L.PaidText(dr) .. "|r " .. info end
    self.cInfo:SetText(info)
    for _, t in ipairs({ self.cGain, self.cInfo }) do Show(t, true) end
    if rolling then self.reel.landed = nil; L:Roll() end
    -- les boutons : lot remis, l'annonce (ou ce qui a été annoncé), et la suite
    self.given:SetOn((dr.done or 0) > 0)
    self.again:SetLabel(Tr((L.from == "past") and "Retour aux tirages passés" or (jack and "Nouveau jackpot" or "Retour")))
    local buttons = {}
    if not rolling then
        if dr.state ~= "x" then
            buttons[#buttons + 1] = self.given
            local til = L.Awaited(dr)
            if dr.said then buttons[#buttons + 1] = self.said
            elseif not til then buttons[#buttons + 1] = self.announce
            elseif L.wake ~= til then                               -- (le bouton revient seul à son heure)
                L.wake = til
                C_Timer.After(til - GetServerTime() + 1, function()
                    if L.wake == til then L.wake = nil; GBW.ScheduleRefresh() end
                end)
            end
        end
        buttons[#buttons + 1] = self.again
    end
    self:PlaceResultButtons(buttons)
    -- les faits du journal (le jackpot)
    local flags = {}
    if jack then for _, f in ipairs(dr.flags or {}) do flags[#flags + 1] = L.FlagText(f) end end
    local y = self.top + 134 + 8
    local room = wd and ((self.root:GetHeight() or 400) - self.top - 300 - 8 - 44 - 8)
        or ((self.root:GetHeight() or 400) - y - 8 - 44 - 8 - 24 - 2 * 28)
    local fh = self:SetFlags(flags, math.max(1, math.min(3, math.floor((room - 8) / 17))))
    local bottom = 8 + 44 + 8
    if fh > 0 then
        self.flags:ClearAllPoints()
        self.flags:SetPoint("BOTTOMLEFT", PAD, bottom)
        self.flags:SetPoint("BOTTOMRIGHT", -PAD, bottom)
        bottom = bottom + fh + 8
    end
    if wd then
        self:WheelShow("draw", bottom)
        self:DrawCards(dr)
        self:WheelDraw(dr, wd, rolling)
    else
        self.tbl:Place(PAD, -y, bottom)
        Show(self.tbl.well or self.tbl.host, true)
    end
    self:Layout()
    -- ses participants, tels qu'au tirage
    local players, outs = dr.players or {}, dr.out or {}
    local list, won, tk = {}, {}, {}
    for _, w in ipairs(dr.winners) do won[w.key] = true end
    for x, p in ipairs(players) do tk[x] = p.tickets end
    local ch = jack and nil or L.Chances(tk, #dr.winners)
    for x, p in ipairs(players) do
        local row = Row(guild, p.key, p.given, p.tickets, dr.tickets)
        if ch then row.chance = ch[x] or 0 end
        if won[p.key] and not rolling then row.name, row.won = row.name .. "  " .. Tr("(gagnant)"), true end
        list[#list + 1] = row
    end
    -- (loterie d'avant : ceux écartés à la main de ce tirage, après les participants)
    for _, o in ipairs(outs) do
        if type(o) == "table" then
            local row = Row(guild, o.key, o.given, 0, 0)
            row.why = Tr("écarté à la main")
            list[#list + 1] = row
        end
    end
    table.sort(list, function(a, b)
        if (a.why == nil) ~= (b.why == nil) then return a.why == nil end
        if a.tickets ~= b.tickets then return a.tickets > b.tickets end
        if a.given ~= b.given then return a.given > b.given end
        return a.key < b.key
    end)
    self:SetPlayers(list, "r|" .. dr.id .. "|" .. #players .. "|" .. #outs .. "|" .. tostring(rolling))
    if #players < dr.n then L.Ask(guild, dr) end
    self.tbl.empty:SetText((#players == 0) and Tf("Les participants de ce tirage sont chez %s : ils arrivent quand il est connecté.",
        GBW.Short(dr.by)) or "")
    Show(self.tbl.empty, #players == 0)
    self.act:Show()
    self.cancel:Hide()
    self.stop:Hide()
    self.lot:SetText(W.Hex(C.muted) .. Tr("L'or, celui qui tire le remet lui-même, puis coche « Lot remis ».") .. "|r")
    self.lotSub:SetText(Tr(jack and "Ce tirage est envoyé aux officiers ; il ne se refait pas." or "Un tirage de la loterie d'avant."))
end

function L:RefreshPast(draws)
    local key = "p|" .. L.ver .. "|" .. #draws
    if L.key ~= key then self.past.list:SetData(draws); L.key = key else self.past.list:Update() end
    local ok, gone, left = 0, 0, 0
    for _, dr in ipairs(draws) do
        if dr.state == "x" then gone = gone + 1 else
            ok = ok + 1
            if (dr.done or 0) == 0 then left = left + dr.each * #dr.winners end
        end
    end
    self.past.empty:SetText(Tr("Aucun tirage pour l'instant."))
    Show(self.past.empty, #draws == 0)
    if #draws == 0 then self.pastSum:SetText(""); return end
    local s = Tf(W.One(ok) and "%s tirage" or "%s tirages", W.Hex(C.text) .. W.Group(ok) .. "|r")
    if gone > 0 then s = Tf(W.One(gone) and "%s et %s annulé" or "%s et %s annulés", s, W.Group(gone)) end
    if left > 0 then s = Tf("%s, %s pas encore remis", s, W.Hex(C.orange) .. L.Po(left) .. "|r") end
    self.pastSum:SetText(s .. "      " .. W.Hex(C.faint) .. Tr("clic sur un tirage pour le revoir") .. "|r")
end

-- (3.2.0) le classement : le podium des trois premiers (son apparition quand il vient de se montrer), le top
-- 10, ta place, la ligne du bas
function L:RefreshRank(guild)
    local r = L.Ranking(guild)
    local list = r.list
    for i, p in ipairs(list) do p.place = i end
    local top = {}
    for i = 1, math.min(10, #list) do top[i] = list[i] end
    local key = "r|" .. L.ver .. "|" .. #list .. "|" .. r.lines .. "|" .. r.cancelled .. "|" .. ns.Lang()
    -- (le tableau garde où on l'a fait défiler : dans une petite fenêtre, six lignes se voient)
    if L.key ~= key then self.rank.list:SetData(top, true); L.key = key else self.rank.list:Update() end
    -- (rien à montrer : aucun tirage gagné, ou seulement des tirages anciens dont on ne connaît pas le gagnant ;
    -- le message sur le podium, ou dans le tableau sans lui)
    local none = (#list > 0 and "") or Tr((r.lines > 0) and "Aucun gagnant connu pour l'instant." or "Aucun tirage gagné pour l'instant.")
    local pod = self.podium
    if pod then
        pod:Fit()                               -- (aussi à chaque fois : la fenêtre a pu changer de taille caché)
        pod:Fill(list, L.WinnerColor, UI.V.gold.Coin)
        self.podEmpty:SetText(none)
        Show(self.podEmpty, #list == 0)
        self.rank.empty:SetText("")
    else
        self.rank.empty:SetText(none)
    end
    -- ta place : dans le top 10, ta ligne est éclairée ; plus loin, elle est dite dessous
    local me, mine = GBW.Me(), nil
    for _, p in ipairs(list) do if p.key == me then mine = p end end
    -- (vide, la ligne de ta place ne prend pas de place : le tableau descend jusqu'en bas)
    local t, say = self.rank, ""
    if #list > 0 and not mine then say = Tr("Tu n'as encore rien gagné aux loteries.")
    elseif mine and mine.place > 10 then
        local n = W.Hex(C.text)
        say = Tf(W.One(mine.wins) and "Ta place : %s sur %s, %s victoire, %s" or "Ta place : %s sur %s, %s victoires, %s",
            n .. L.Nth(mine.place) .. "|r", W.Group(#list), n .. W.Group(mine.wins) .. "|r", n .. UI.V.gold.Coin(mine.total) .. "|r")
    end
    t.me:SetText(say)
    t.line:SetShown(say ~= "")
    local footH = (say ~= "") and (T.dore and 26 or 30) or 1
    if t.foot:GetHeight() ~= footH then t.foot:SetHeight(footH); t.list:Layout() end
    -- la ligne du bas : les tirages, les annulés, les gagnants ; ce qui n'a pas de gagnant connu ; le survol,
    -- s'il y a quelqu'un à survoler
    if #list == 0 and r.lines == 0 then self.rankSum:SetText(""); return end
    local n = W.Hex(C.text)
    local s = Tf(W.One(r.lines) and "%s tirage" or "%s tirages", n .. W.Group(r.lines) .. "|r")
    if r.cancelled > 0 then s = Tf(W.One(r.cancelled) and "%s et %s annulé" or "%s et %s annulés", s, W.Group(r.cancelled)) end
    if #list > 0 then s = Tf(W.One(#list) and "%s, %s gagnant" or "%s, %s gagnants différents", s, n .. W.Group(#list) .. "|r") end
    if r.unknown >= 10000 then s = s .. "      " .. Tf("%s de tirages sans gagnant connu", L.Po(r.unknown)) end
    if #list > 0 then s = s .. "      " .. W.Hex(C.faint) .. Tr("survol d'un joueur pour voir son détail") .. "|r" end
    self.rankSum:SetText(s)
end

-- ---------------------------------------------------------------------------
-- L'anglais de chaque texte de la loterie (la clé : le texte français)
-- ---------------------------------------------------------------------------
ns.AddEN({
    -- (3.2.0) la roue du jackpot
    ["Liste"] = "List",
    ["Roue"] = "Wheel",
    ["Loupe"] = "Magnifier",
    ["Rejouer"] = "Replay",
    ["Remis"] = "Paid",
    ["À remettre"] = "To pay",
    ["Annulé"] = "Cancelled",
    ["par %s"] = "by %s",
    ["le %s"] = "on %s",
    ["pas encore coché"] = "not ticked yet",
    ["plus gros don : %s, %s"] = "biggest gift: %s, %s",
    -- (3.2.0) le classement des gagnants
    ["Classement"] = "Ranking",
    ["Victoires"] = "Wins",
    ["Total gagné"] = "Total won",
    ["Plus gros lot"] = "Biggest prize",
    ["Dernière victoire"] = "Last win",
    ["Ta place : %s sur %s, %s victoire, %s"] = "Your place: %s of %s, %s win, %s",
    ["Ta place : %s sur %s, %s victoires, %s"] = "Your place: %s of %s, %s wins, %s",
    ["Tu n'as encore rien gagné aux loteries."] = "You have not won a lottery yet.",
    ["Aucun tirage gagné pour l'instant."] = "No draw won yet.",
    ["%s, %s gagnant"] = "%s, %s winner",
    ["%s, %s gagnants différents"] = "%s, %s different winners",
    ["%s de tirages sans gagnant connu"] = "%s from draws with no known winner",
    ["Aucun gagnant connu pour l'instant."] = "No known winner yet.",
    ["survol d'un joueur pour voir son détail"] = "hover a player to see the details",
    -- un don fait pendant un jackpot, dans l'infobulle de l'historique (2.19.2, L.GiftText)
    ["Donné pendant le jackpot en cours, lancé par %s."] = "Given during the current jackpot, started by %s.",
    ["Donné pendant le jackpot lancé par %s le %s."] = "Given during the jackpot %s started on %s.",
    ["Donné pendant le jackpot lancé par %s le %s, annulé depuis."] = "Given during the jackpot %s started on %s, since cancelled.",
    -- les sommes, les durées
    ["%s po %s pa"] = "%sg %ss",
    ["%s po"] = "%sg",
    ["%s pa"] = "%ss",
    ["%s pc"] = "%sc",
    ["%s min"] = "%s min",
    ["minute"] = "minute",
    ["minutes"] = "minutes",
    ["%s h %02d"] = "%sh %02dm",
    ["%s h"] = "%sh",
    ["seconde"] = "second",
    ["secondes"] = "seconds",
    ["%s s"] = "%ss",
    ["1 ticket par po donné"] = "1 ticket per gold given",
    ["1 ticket tous les %s po donnés"] = "1 ticket per %sg given",
    -- les règles en une phrase
    ["Jackpot de %s, %s, tout le pot au gagnant, annoncé dans la guilde."] = "Jackpot for %s, %s, the whole pot to the winner, announced in guild chat.",
    ["Jackpot de %s, %s, tout le pot au gagnant, sans annonce."] = "Jackpot for %s, %s, the whole pot to the winner, not announced.",
    ["Jackpot de %s, %s, %s %% du pot au gagnant, annoncé dans la guilde."] = "Jackpot for %s, %s, %s%% of the pot to the winner, announced in guild chat.",
    ["Jackpot de %s, %s, %s %% du pot au gagnant, sans annonce."] = "Jackpot for %s, %s, %s%% of the pot to the winner, not announced.",
    ["Le jackpot : %s, %s, tout le pot au gagnant, annoncé dans la guilde."] = "The jackpot: %s, %s, the whole pot to the winner, announced in guild chat.",
    ["Le jackpot : %s, %s, tout le pot au gagnant, sans annonce."] = "The jackpot: %s, %s, the whole pot to the winner, not announced.",
    ["Le jackpot : %s, %s, %s %% du pot au gagnant, annoncé dans la guilde."] = "The jackpot: %s, %s, %s%% of the pot to the winner, announced in guild chat.",
    ["Le jackpot : %s, %s, %s %% du pot au gagnant, sans annonce."] = "The jackpot: %s, %s, %s%% of the pot to the winner, not announced.",
    -- les annonces dans la guilde
    ["Jackpot ouvert pour %s ! Donnez de l'or à la banque de guilde : %s po = 1 ticket. Le gagnant remporte tout le pot. Les retraits sont déduits."] =
        "Jackpot open for %s! Deposit gold in the guild bank: %sg = 1 ticket. The winner takes the whole pot. Withdrawals are deducted.",
    ["Jackpot ouvert pour %s ! Donnez de l'or à la banque de guilde : %s po = 1 ticket. Le gagnant remporte %s %% du pot. Les retraits sont déduits."] =
        "Jackpot open for %s! Deposit gold in the guild bank: %sg = 1 ticket. The winner takes %s%% of the pot. Withdrawals are deducted.",
    ["Jackpot : plus qu'une minute ! Le pot est à %s."] = "Jackpot: one minute left! The pot is at %s.",
    ["Jackpot : 10 secondes !"] = "Jackpot: 10 seconds left!",
    ["Jackpot : %s de plus ! Il reste %s."] = "Jackpot: %s added! %s left.",
    ["Jackpot : %s de plus ! Fin dans %s."] = "Jackpot: %s added! Ends in %s.",
    ["Jackpot : %s de moins. Il reste %s."] = "Jackpot: %s taken off. %s left.",
    ["Jackpot : %s de moins. Fin dans %s."] = "Jackpot: %s taken off. Ends in %s.",
    ["Jackpot terminé : personne n'a donné."] = "Jackpot over: nobody deposited any gold.",
    ["Jackpot terminé : personne n'a donné assez pour un ticket."] = "Jackpot over: nobody deposited enough for a ticket.",
    ["Jackpot terminé : le pot est trop petit pour faire un lot."] = "Jackpot over: the pot is too small for a prize.",
    ["Jackpot annulé."] = "Jackpot cancelled.",
    ["Jackpot terminé ! %s gagne %s."] = "Jackpot over! %s wins %s.",
    ["Jackpot terminé ! %s gagne %s avec %s ticket sur %s."] = "Jackpot over! %s wins %s with %s ticket out of %s.",
    ["Jackpot terminé ! %s gagne %s avec %s tickets sur %s."] = "Jackpot over! %s wins %s with %s tickets out of %s.",
    ["Loterie de la guilde : %s gagne %s. %s participant."] = "Guild lottery: %s wins %s. %s player took part.",
    ["Loterie de la guilde : %s gagne %s. %s participants."] = "Guild lottery: %s wins %s. %s players took part.",
    ["Loterie de la guilde : %s gagnent %s chacun. %s participant."] = "Guild lottery: %s win %s each. %s player took part.",
    ["Loterie de la guilde : %s gagnent %s chacun. %s participants."] = "Guild lottery: %s win %s each. %s players took part.",
    -- ce que le journal a montré
    ["%s : %s donnés, %s retirés depuis le lancement. Seuls les %s laissés comptent."] = "%s: deposited %s, withdrew %s since the start. Only the %s left in the bank counts.",
    ["%s : %s donnés, %s retirés depuis le lancement : aucun ticket."] = "%s: deposited %s, withdrew %s since the start: no tickets.",
    ["%s : %s retirés de plus que donnés dans les 24 h d'avant. Seuls %s comptent sur ses %s."] = "%s: withdrew %s more than they deposited in the 24h before. Only %s of their %s counts.",
    ["%s : %s retirés de plus que donnés dans les 24 h d'avant : aucun ticket pour ses %s."] = "%s: withdrew %s more than they deposited in the 24h before: no tickets for their %s.",
    ["Depuis le tirage, %s a retiré %s (le lot était de %s)."] = "Since the draw, %s has withdrawn %s (the prize was %s).",
    ["Depuis le tirage, %s a retiré %s."] = "Since the draw, %s has withdrawn %s.",
    ["Le journal de l'or a pu perdre des lignes pendant le jackpot : un don ou un retrait a pu ne pas compter."] =
        "The gold log may have lost entries during the jackpot: a deposit or withdrawal may not have counted.",
    ["Les retraits des 24 h d'avant n'ont pas été comptés : à l'ouverture, le journal de l'or (ses 25 dernières lignes) ne remontait pas à 24 h."] =
        "Withdrawals from the 24h before were not counted: when it opened, the gold log (its last 25 entries) did not go back 24h.",
    ["La banque est restée fermée plus de 10 minutes : des dons faits juste avant, pendant ou juste après n'ont pas compté."] =
        "The bank stayed closed for over 10 minutes: deposits made just before, during or just after did not count.",
    ["Un don ou un retrait dont le jeu n'a pas donné le nom ne compte pas."] = "A deposit or withdrawal the game gave no name for does not count.",
    ["La fin n'a pas pu être lue sûrement : un don ou un retrait des dernières secondes a pu ne pas compter."] =
        "The end could not be read reliably: a deposit or withdrawal in the last seconds may not have counted.",
    ["Et %s autres faits du journal : survole pour les voir."] = "And %s more from the log: hover to see them all.",
    ["Ce que le journal de la banque a montré"] = "What the bank log showed",
    -- lancer, le temps
    ["Un jackpot est en cours chez %s."] = "A jackpot is already running on %s.",
    ["Ouvre la banque de guilde pour lancer le jackpot."] = "Open the guild bank to start the jackpot.",
    ["Banque fermée : le temps est arrêté. Rouvre-la pour en ajouter ou en retirer."] = "Bank closed: the timer is stopped. Reopen it to add or remove time.",
    ["Lecture de la banque après la pause : un instant."] = "Reading the bank after the pause: one moment.",
    ["Le jackpot dure déjà le plus longtemps possible : %s minutes."] = "The jackpot is already as long as it can be: %s minutes.",
    ["Il reste 1 minute ou moins : le temps ne descend pas plus bas."] = "1 minute or less left: the timer can't go lower.",
    ["Ajouter 1 minute"] = "Add 1 minute",
    ["Retirer 1 minute"] = "Remove 1 minute",
    ["Maj+clic : 5 minutes."] = "Shift-click: 5 minutes.",
    ["Maj+clic : 5 minutes. Le temps ne descend pas sous 1 minute."] = "Shift-click: 5 minutes. The timer never goes below 1 minute.",
    ["Annoncé dans la guilde."] = "Announced in guild chat.",
    -- dans la discussion
    ["Jackpot terminé : %s gagne %s. Rien n'a été écrit dans la guilde : l'onglet Loterie peut l'annoncer."] =
        "Jackpot over: %s wins %s. Nothing was posted in guild chat: you can announce it from the Lottery tab.",
    ["Loterie : %s a fait un tirage le %s qui compte une partie des dons de ton tirage du %s. Regarde l'onglet Loterie avant de payer."] =
        "Lottery: %s ran a draw on %s that counts some of the deposits from your draw on %s. Check the Lottery tab before paying out.",
    -- la loterie d'avant
    ["%s, %s po le ticket"] = "%s, %sg per ticket",
    ["7 jours"] = "7 days",
    ["30 jours"] = "30 days",
    ["depuis le dernier"] = "since the last draw",
    ["%s, un ticket chacun"] = "%s, one ticket each",
    ["%s, 1 ticket par %s po"] = "%s, 1 ticket per %sg",
    ["Dons des 7 derniers jours."] = "Deposits from the last 7 days.",
    ["Dons des 7 derniers jours, à partir de %s po."] = "Deposits from the last 7 days, %sg or more.",
    ["Dons des 30 derniers jours."] = "Deposits from the last 30 days.",
    ["Dons des 30 derniers jours, à partir de %s po."] = "Deposits from the last 30 days, %sg or more.",
    ["Dons depuis le tirage d'avant."] = "Deposits since the previous draw.",
    ["Dons depuis le tirage d'avant, à partir de %s po."] = "Deposits since the previous draw, %sg or more.",
    ["Un ticket par donateur."] = "One ticket per donor.",
    ["1 ticket tous les %s po donnés."] = "1 ticket per %sg given.",
    ["%s %% des dons de la période"] = "%s%% of the period's deposits",
    ["%s %% des dons des participants"] = "%s%% of the players' deposits",
    ["1 gagnant, qui reçoit %s."] = "1 winner, who gets %s.",
    ["%s gagnants, qui se partagent %s."] = "%s winners, who split %s.",
    ["%s gagnants, qui reçoivent chacun %s."] = "%s winners, who each get %s.",
    ["Un autre jackpot, le %s (%s), a compté une partie des mêmes dons."] = "Another jackpot on %s (%s) counted some of the same deposits.",
    ["Un autre tirage, le %s (%s), compte aussi une partie de ces dons."] = "Another draw on %s (%s) also counts some of these deposits.",
    -- les listes
    ["Joueur"] = "Player",
    ["Rang"] = "Rank",
    ["Donné"] = "Given",
    ["Ce que le joueur a laissé à la banque pendant le jackpot : ses dons moins ses retraits."] = "What the player left in the bank during the jackpot: deposits minus withdrawals.",
    ["Tickets"] = "Tickets",
    ["Le nombre de tickets de ce joueur : plus il en a, plus il a de chances."] = "This player's tickets: the more they have, the better their chance.",
    ["Chances de gagner"] = "Chance to win",
    ["La chance de ce joueur d'être tiré : ses tickets sur tous les tickets."] = "This player's chance to be drawn: their tickets out of all tickets.",
    ["Date"] = "Date",
    ["Tiré par"] = "Drawn by",
    ["Règles"] = "Rules",
    ["Participants"] = "Players",
    ["Gagnant"] = "Winner",
    ["Lot"] = "Prize",
    ["Lot remis"] = "Prize paid",
    ["tirage annulé"] = "draw cancelled",
    ["paid\1le %s"] = "%s",
    ["pas encore"] = "not yet",
    ["Jackpot du %s"] = "Jackpot on %s",
    ["Tirage du %s"] = "Draw on %s",
    ["Annulé."] = "Cancelled.",
    ["Annulé par %s."] = "Cancelled by %s.",
    ["Lot remis le %s."] = "Prize paid on %s.",
    ["Lot remis le %s par %s."] = "Prize paid on %s by %s.",
    ["Lot remis le %s : clique encore sur « Lot remis » pour le décocher."] = "Prize paid on %s: click \"Prize paid\" again to untick it.",
    ["Lot remis le %s par %s : clique encore sur « Lot remis » pour le décocher."] = "Prize paid on %s by %s: click \"Prize paid\" again to untick it.",
    ["Clic : revoir le gagnant et les participants."] = "Click to see the winner and players again.",
    ["Aucun joueur ne correspond à la recherche."] = "No players match your search.",
    ["(gagnant)"] = "(winner)",
    ["écarté à la main"] = "removed by hand",
    -- la vue
    ["Jackpot"] = "Jackpot",
    ["Tirages passés"] = "Past draws",
    ["Tirages passés (%s)"] = "Past draws (%s)",
    ["Visible par les rangs qui ont accès à l'addon"] = "Visible to the ranks with addon access",
    ["Arrêter et tirer au sort"] = "Stop and draw",
    ["Annuler"] = "Cancel",
    ["Annuler vraiment ?"] = "Really cancel?",
    ["Préparer le jackpot"] = "Set up the jackpot",
    ["Combien de temps ?"] = "How long?",
    ["Combien vaut un ticket ?"] = "How much is a ticket?",
    ["1 ticket tous les"] = "1 ticket per",
    ["po donnés"] = "gold given",
    ["Que reçoit le gagnant ?"] = "What does the winner get?",
    ["Tout le pot"] = "The whole pot",
    ["Une partie du pot :"] = "Part of the pot:",
    ["la guilde garde le reste"] = "the guild keeps the rest",
    ["Les annonces dans la guilde"] = "Guild chat announcements",
    ["Les écrire dans le canal de guilde"] = "Post them in guild chat",
    ["Ce que la guilde lira"] = "What the guild will read",
    ["Écrit dans le canal de guilde, en ton nom :"] = "Posted in guild chat under your name:",
    ["L'ouverture, la dernière minute, les 10 dernières secondes, le temps changé et le gagnant."] =
        "The start, the last minute, the last 10 seconds, time changes and the winner.",
    ["Contre la triche"] = "Against cheating",
    ["Les tickets se comptent sur l'or laissé : les dons moins les retraits pendant le jackpot."] =
        "Tickets count the gold left in: deposits minus withdrawals during the jackpot.",
    ["Compter aussi ses retraits des 24 h d'avant"] = "Also count withdrawals from the 24h before",
    ["Les retraits des 24 h d'avant"] = "Withdrawals from the 24h before",
    ["Les retraits d'un joueur dans les 24 heures avant le jackpot, moins ses dons, lui retirent autant de tickets : l'or de la guilde retiré puis redonné ne rapporte rien."] =
        "A player's withdrawals in the 24 hours before the jackpot, minus their deposits, cost them as many tickets: guild gold taken out and put back earns nothing.",
    ["L'or retiré juste avant puis redonné ne rapporte rien."] = "Gold taken out just before and put back earns nothing.",
    ["Lancer le jackpot"] = "Start the jackpot",
    ["Reste à la banque du début à la fin."] = "Stay at the bank from start to finish.",
    ["Banque fermée ou /reload : pause. La fenêtre de l'addon, elle, peut se fermer."] = "Bank closed or /reload: paused. You can close the addon window.",
    ["Lancer"] = "Start",
    ["Retour"] = "Back",
    ["Lancer le jackpot pour %s ?"] = "Start the jackpot for %s?",
    ["Garde la banque de guilde ouverte pendant %s. Si elle se ferme, ou après un /reload, le jackpot se met en pause et le temps s'arrête jusqu'à ce que tu la rouvres."] =
        "Keep the guild bank open for %s. If it closes, or after a /reload, the jackpot pauses and the timer stops until you reopen it.",
    ["Jackpot en cours chez %s"] = "Jackpot running on %s",
    ["Banque fermée"] = "Bank closed",
    ["Banque ouverte"] = "Bank open",
    -- le jackpot en cours
    ["Fin dans"] = "Ends in",
    ["Pot"] = "Pot",
    ["Banque"] = "Bank",
    ["Tirage au sort"] = "Drawing",
    ["En pause"] = "Paused",
    ["Ouverture"] = "Opening",
    ["Imminent"] = "Any second",
    ["Imminente"] = "Any second",
    ["Tirage au sort en cours"] = "Drawing the winner",
    ["tout pour le gagnant"] = "all to the winner",
    ["%s %% pour le gagnant"] = "%s%% to the winner",
    ["dernier : %s, %s"] = "last: %s, %s",
    ["dernier : %s"] = "last: %s",
    ["aucun don pour le moment"] = "no deposits yet",
    ["Ouverte"] = "Open",
    ["Fermée"] = "Closed",
    ["dernière lecture"] = "final read",
    ["jackpot en pause"] = "jackpot paused",
    ["lecture de la banque"] = "reading the bank",
    ["chaque don est compté"] = "every deposit counts",
    ["Le jackpot s'ouvre dans un instant : les dons compteront à partir de là."] = "The jackpot opens in a moment: deposits count from then on.",
    ["Personne n'a encore donné. Chaque don à la banque apparaîtra ici."] = "Nobody has deposited yet. Each deposit will show up here.",
    ["Ce jackpot a été lancé par %s : il ne reprend que sur son personnage."] = "%s started this jackpot: it only resumes on that character.",
    ["Banque fermée : le jackpot ne s'est pas encore ouvert. Rouvre la banque pour l'ouvrir."] = "Bank closed: the jackpot hasn't opened yet. Reopen the bank to open it.",
    ["Banque fermée depuis plus de 10 minutes : les dons faits pendant ce temps ne compteront pas."] = "Bank closed for over 10 minutes: deposits made in the meantime won't count.",
    ["Banque fermée : le jackpot est en pause. Rouvre-la dans les 10 minutes : les dons faits entre-temps compteront."] =
        "Bank closed: the jackpot is paused. Reopen it within 10 minutes: deposits made in the meantime will count.",
    ["Seul %s peut le reprendre ; tu peux l'annuler."] = "Only %s can resume it; you can cancel it.",
    ["Lecture des derniers dons, puis le tirage au sort."] = "Reading the last deposits, then the draw.",
    ["Quelques secondes : un don fait à la dernière seconde compte aussi."] = "A few seconds: a deposit made in the last second still counts.",
    ["La banque répond lentement : le jackpot s'ouvre dès une lecture sûre."] = "The bank is slow to answer: the jackpot opens as soon as a read is reliable.",
    ["Lecture de la banque : le jackpot s'ouvre dans un instant."] = "Reading the bank: the jackpot opens in a moment.",
    ["L'ouverture sera annoncée dans la guilde."] = "The start will be announced in guild chat.",
    ["Aucune annonce dans la guilde."] = "Not announced in guild chat.",
    ["Rouvre la banque pour ouvrir le jackpot."] = "Reopen the bank to open the jackpot.",
    ["Rouvre la banque pour reprendre ou pour tirer au sort."] = "Reopen the bank to resume or to draw.",
    ["Lot : %s pour le gagnant"] = "Prize: %s to the winner",
    ["Lot : %s pour le gagnant (%s %% du pot)"] = "Prize: %s to the winner (%s%% of the pot)",
    ["Annoncés dans la guilde : l'ouverture, la dernière minute, les 10 dernières secondes."] = "Announced in guild chat: the start, the last minute, the last 10 seconds.",
    ["Annoncés dans la guilde : l'ouverture et les 10 dernières secondes."] = "Announced in guild chat: the start and the last 10 seconds.",
    ["Annoncées dans la guilde : l'ouverture et la dernière minute."] = "Announced in guild chat: the start and the last minute.",
    ["Annoncée dans la guilde : l'ouverture."] = "Announced in guild chat: the start.",
    -- un tirage
    ["Jackpot de %s, du %s"] = "%s jackpot on %s",
    ["Jackpot de %s, du %s, par %s"] = "%s jackpot on %s, by %s",
    ["Tirage du %s, par %s"] = "Draw on %s, by %s",
    ["%s et %s"] = "%s and %s",
    ["gagne %s"] = "wins %s",
    ["gagnent %s chacun"] = "win %s each",
    ["participant"] = "player",
    ["participants"] = "players",
    ["ticket"] = "ticket",
    ["tickets"] = "tickets",
    ["%s en avait %s, soit %s de chances."] = "%s had %s, a %s chance.",
    ["Tirage annulé."] = "Draw cancelled.",
    ["Tirage annulé par %s."] = "Draw cancelled by %s.",
    ["À cocher une fois l'or envoyé au gagnant. Les autres officiers le voient."] = "Tick it once the gold is sent to the winner. Other officers see it.",
    ["Annoncer à la guilde"] = "Announce to guild",
    ["Annoncé dans la guilde"] = "Announced in guild chat",
    ["Nouveau jackpot"] = "New jackpot",
    ["Retour aux tirages passés"] = "Back to past draws",
    ["Les participants de ce tirage sont chez %s : ils arrivent quand il est connecté."] = "%s has this draw's player list: it shows up once they're online.",
    ["L'or, celui qui tire le remet lui-même, puis coche « Lot remis »."] = "Whoever runs the draw sends the gold, then ticks \"Prize paid\".",
    ["Ce tirage est envoyé aux officiers ; il ne se refait pas."] = "This draw is sent to the officers; it can't be redone.",
    ["Un tirage de la loterie d'avant."] = "A draw from the old lottery.",
    -- les tirages passés
    ["Aucun tirage pour l'instant."] = "No draws yet.",
    ["%s tirage"] = "%s draw",
    ["%s tirages"] = "%s draws",
    ["%s et %s annulé"] = "%s and %s cancelled",
    ["%s et %s annulés"] = "%s and %s cancelled",
    ["%s, %s pas encore remis"] = "%s, %s not paid yet",
    -- le total des loteries, en haut des tirages passés (3.1.0)
    ["Depuis le début, la guilde a fait gagner"] = "Since the start, the guild has given away",
    ["grâce aux loteries"] = "through lotteries",
    ["clic sur un tirage pour le revoir"] = "click a draw to see it again",
    -- (3.5.1) les chances du gagnant, dans les tirages passés
    ["Chances"] = "Odds",
    ["Les chances qu'avait le gagnant d'être tiré : ses tickets sur tous les tickets du tirage. « ? » : la liste des joueurs de ce tirage n'est pas arrivée sur ce PC."] =
        "The winner's chance of being drawn: their tickets out of all the draw's tickets. \"?\": this draw's player list has not reached this PC.",
})
