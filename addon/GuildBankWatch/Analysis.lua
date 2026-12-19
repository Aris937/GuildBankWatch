-- Guild Bank Watch - Analyse
--
-- Bilan de chaque membre sur une période (ce qu'il dépose, ce qu'il retire, son solde),
-- bilan de chaque onglet, et repérage des comportements à surveiller :
--   prendre sans rien rendre, retirer bien plus que les autres, retirer par rafales,
--   reprendre ce que d'autres viennent de déposer, partir de la guilde après avoir retiré,
--   retirer beaucoup juste après être arrivé.
-- Ce sont des indices, pas des preuves : chaque note vient avec ses raisons en clair.
-- Un objet que beaucoup retirent et que peu déposent (consommables fournis par les
-- officiers) est un stock partagé : en prendre sa part n'est pas suspect, ses retraits
-- comptent au quart et ne font pas de rafale.
--
-- Les objets sont estimés au prix de l'hôtel des ventes si Auctionator ou TSM est installé,
-- sinon au prix chez le marchand. Les gros calculs sont étalés sur plusieurs images
-- pour ne jamais figer le jeu.

local ADDON, ns = ...
local GBW = ns.GBW
local A = {}
ns.A = A

local SYNC_LIMIT  = 5000    -- au-delà, le calcul est étalé sur plusieurs images
local FRAME_BUDGET = 5      -- ms de calcul par image au plus
local SNIPE_WINDOW = 7200   -- reprendre un objet déposé par un autre moins de 2 h avant
local BURST_WINDOW = 3600
-- stock partagé : un objet que beaucoup retirent et que peu déposent (consommables de raid
-- fournis par les officiers). Jusqu'à deux fois la part habituelle (la médiane de ce que
-- prend chacun), ses retraits comptent pour un quart ; au-delà, en entier.
local SHARED_TAKERS = 5
local SHARED_WEIGHT = 0.25
local SHARED_CAP    = 2

-- (les noms des périodes sont des clés, traduits quand ils sont montrés : W.Chip, ns.Tr)
A.PERIODS = {
    { key = "1",   label = "24 h",     secs = 86400 },
    { key = "7",   label = "7 jours",  secs = 7 * 86400 },
    { key = "30",  label = "30 jours", secs = 30 * 86400 },
    { key = "all", label = "Tout",     secs = nil },
}
local PERIOD_SECS = {}
for _, p in ipairs(A.PERIODS) do PERIOD_SECS[p.key] = p.secs or false end

function A.Since(key)
    local secs = PERIOD_SECS[key]
    if not secs then return nil end
    return GetServerTime() - secs
end

-- ---------------------------------------------------------------------------
-- Calculs étalés sur plusieurs images
-- ---------------------------------------------------------------------------
local jobs = {}
local runner = CreateFrame("Frame")
runner:Hide()

local clock = debugprofilestop or function() return GetTime() * 1000 end

runner:SetScript("OnUpdate", function(self)
    local job = jobs[1]
    while job and job.cancelled do table.remove(jobs, 1); job = jobs[1] end
    if not job then self:Hide(); return end
    job.deadline = clock() + FRAME_BUDGET
    local ok, err = coroutine.resume(job.co)
    if not ok then
        table.remove(jobs, 1)
        local handler = geterrorhandler and geterrorhandler()
        if handler then handler(err) else print(err) end
    elseif coroutine.status(job.co) == "dead" then
        table.remove(jobs, 1)
        if not job.cancelled then job.done(job.result) end
    end
end)

-- fn(check) fait le travail et appelle check() de temps en temps ; done(résultat) à la fin
function A.Spawn(size, fn, done)
    if size <= SYNC_LIMIT then
        done(fn(nil))
        return nil
    end
    local job = { done = done }
    job.co = coroutine.create(function()
        job.result = fn(function()
            if clock() > job.deadline then coroutine.yield() end
        end)
    end)
    jobs[#jobs + 1] = job
    runner:Show()
    return job
end

function A.Cancel(job)
    if job then job.cancelled = true end
end

-- ---------------------------------------------------------------------------
-- Valeur des objets
-- ---------------------------------------------------------------------------
local price = {}      -- prix retenu par objet pour cette session
local asked = {}

local function ItemInfo(id)
    if C_Item and C_Item.GetItemInfo then return C_Item.GetItemInfo(id) end
    if GetItemInfo then return GetItemInfo(id) end
end
A.ItemInfo = ItemInfo

local function AuctionPrice(id)
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    if api and api.GetAuctionPriceByItemID then
        local ok, v = pcall(api.GetAuctionPriceByItemID, ADDON, id)
        if ok and type(v) == "number" and v > 0 then return v end
    end
    if TSM_API and TSM_API.GetCustomPriceValue then
        local ok, v = pcall(TSM_API.GetCustomPriceValue, "dbmarket", "i:" .. id)
        if ok and type(v) == "number" and v > 0 then return v end
    end
end

function A.PriceSource()
    if Auctionator and Auctionator.API then return "Auctionator" end
    if TSM_API then return "TSM" end
    return nil
end

-- valeur d'un exemplaire, en pièces de cuivre (0 tant que l'objet n'est pas connu du jeu)
function A.Value(id)
    if not id then return 0 end
    local v = price[id]
    if v then return v end
    v = AuctionPrice(id)
    if not v then
        local vendor = GuildBankWatchDB.vendor
        v = vendor[id]
        if v == nil then
            local sell = select(11, ItemInfo(id))
            if sell then
                vendor[id] = sell
                v = sell
            else
                if not asked[id] then
                    asked[id] = true
                    if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
                end
                return 0
            end
        end
    end
    price[id] = v
    return v
end

function A.ItemLoaded(id)
    if not id or not asked[id] then
        if ns.UI and ns.UI.ItemLoaded then ns.UI:ItemLoaded() end
        return
    end
    asked[id] = nil
    local sell = select(11, ItemInfo(id))
    if sell then
        GuildBankWatchDB.vendor[id] = sell
        price[id] = nil
        GBW:InfoChanged()
    end
    if ns.UI and ns.UI.ItemLoaded then ns.UI:ItemLoaded() end
end

-- ---------------------------------------------------------------------------
-- Bilan d'une période
-- ---------------------------------------------------------------------------
local function Median(list)
    local n = #list
    if n == 0 then return 0 end
    table.sort(list)
    if n % 2 == 1 then return list[(n + 1) / 2] end
    return (list[n / 2] + list[n / 2 + 1]) / 2
end

local function NewMember(key)
    return { key = key, name = GBW.Short(key), inV = 0, outV = 0, inGold = 0, outGold = 0, repair = 0,
        inItems = 0, outItems = 0, inN = 0, outN = 0, last = 0, lastOut = 0, burst = 0, snipes = 0,
        sV = 0, sN = 0, sharedN = 0, top = {}, sq = {}, wq = {}, wh = 1,
        goldInN = 0, goldOutN = 0, repairN = 0, tabBuy = 0, goldLast = 0, goldMax = 0, goldMaxT = 0,
        repairMax = 0, repairLast = 0 }
end

local function TabStat(tabs, key)
    local s = tabs[key]
    if not s then
        s = { key = key, inN = 0, outN = 0, inV = 0, outV = 0, repair = 0, gaps = 0,
            takersV = {}, takersN = {} }
        tabs[key] = s
    end
    return s
end

local function Withdrew(m, t, rush)
    if t > m.lastOut then m.lastOut = t end
    if not rush then return end
    local q = m.wq
    q[#q + 1] = t
    while q[m.wh] < t - BURST_WINDOW do m.wh = m.wh + 1 end
    local n = #q - m.wh + 1
    if n > m.burst then m.burst = n end
end

-- Une raison est gardée sans être écrite : { clé, valeurs... } (day : une date, dite comme « 08/12 »),
-- écrite dans la langue choisie au moment de la montrer (A.ReasonText) ; changer de langue ne demande
-- aucun nouveau calcul.
local function Share(ratio, p)
    local pct = math.floor(ratio * 100 + 0.5)
    if pct < 1 then return { "Ses dépôts valent moins de 1 % de ses retraits", p = p } end
    return { "Ses dépôts valent %d %% de ses retraits", pct, p = p }
end

function A.ReasonText(r)
    if type(r) ~= "table" then return ns.Tr(r) end
    if r.day then return ns.Tf(r[1], ns.W.Date("%d/%m", r.day)) end
    if r[2] ~= nil then return ns.Tf(r[1], r[2]) end
    return ns.Tr(r[1])
end

local function Score(m, refV, refN, guild, now)
    local info = guild.members[m.key]
    m.rank = info and info.rn
    m.class = info and info.c
    m.left = info and info.left
    m.joined = info and info.j
    m.balance = m.inV - m.outV
    -- la valeur des objets à part de l'or (inV et outV comptent les deux)
    m.inObj, m.outObj = m.inV - m.inGold, m.outV - m.outGold
    -- ce que le joueur a apporté ou coûté en or : dépôts, moins retraits, réparations et achats d'onglet
    m.goldNet = m.inGold - m.outGold - m.repair - m.tabBuy
    local v = GBW.Verdict(guild, m.key)
    m.verdict = v
    m.ignored = (v and v.s == "white") or false
    m.watched = (v and v.s == "watch") or false
    m.score, m.reasons, m.level = 0, {}, "low"
    local R, s = m.reasons, 0
    -- Un témoin dont deux lignes ont été démenties par la banque : dit sur sa fiche, sans le classer.
    -- (Jusqu'à la 2.5.1, deux démentis valaient 40 points et suffisaient pour « Galeux potentiel » :
    -- des membres honnêtes, dont le jeu lisait des lignes sans leur objet, y étaient classés alors
    -- qu'ils déposaient plus qu'ils ne retiraient.)
    local lies = guild.liars[m.key] or 0
    if lies >= 2 then
        R[#R + 1] = { "A envoyé %d lignes démenties par le journal de la banque", lies }
    end
    m.lies = lies
    if m.outN == 0 then
        m.score = math.min(100, s)
        m.level = (s >= 60 and "high") or (s >= 35 and "mid") or "low"
        return
    end

    local ratio = (m.outV > 0) and (m.inV / m.outV) or (m.inN / m.outN)
    -- comparé à la plupart des membres, en valeur et en nombre de retraits (stock partagé au quart)
    local rel = math.max(m.sV / refV, m.sN / refN)
    m.ratio, m.rel = ratio, rel
    -- qui rend autant qu'il prend n'est pas noté sur le volume ni les rafales
    local damp = (ratio >= 1 and 0) or (ratio >= 0.8 and 0.5) or 1

    -- prendre sans rendre ne compte que pour qui retire au moins deux fois plus que la plupart
    -- des membres : un raider qui prend sa part de consommables n'est pas signalé
    if rel >= 2 and m.outN >= 2 then
        if m.inN == 0 then
            s = s + 30; R[#R + 1] = { "N'a rien déposé sur la période", p = 30 }      -- (p : ses points, 3.5.0)
        elseif ratio < 0.2 then
            s = s + 22; R[#R + 1] = Share(ratio, 22)
        elseif ratio < 0.5 then
            s = s + 10; R[#R + 1] = Share(ratio, 10)
        end
    end
    if m.outN >= 3 and damp > 0 then
        local p = (rel >= 10 and 30) or (rel >= 5 and 20) or (rel >= 2.5 and 10) or 0
        if p > 0 then
            s = s + p * damp
            if rel >= 20 then
                R[#R + 1] = { "Retire plus de 20 fois plus que la plupart des membres", p = p * damp }
            else
                R[#R + 1] = { "Retire %d fois plus que la plupart des membres", math.floor(rel), p = p * damp }
            end
        end
    end
    if damp > 0 then
        local p = (m.burst >= 12 and 20) or (m.burst >= 6 and 10) or 0
        if p > 0 then
            s = s + p * damp
            R[#R + 1] = { "%d retraits en moins d'une heure", m.burst, p = p * damp }
        end
    end
    if m.snipes >= 2 and damp > 0 then
        local p = ((m.snipes >= 5) and 12 or 6) * damp
        s = s + p
        R[#R + 1] = { "A repris %d fois ce que d'autres venaient de déposer", m.snipes, p = p }
    end
    if m.left and m.left >= m.lastOut - 3600 and m.balance < 0 then
        local p = (rel >= 1) and 40 or 15
        s = s + p
        R[#R + 1] = { "N'est plus dans la guilde depuis le %s", day = m.left, p = p }
    end
    if m.joined and now - m.joined < 14 * 86400 and m.balance < 0 then
        s = s + 10
        local days = math.floor((now - m.joined) / 86400)
        R[#R + 1] = (days < 1) and { "Dans la guilde depuis moins d'un jour", p = 10 }
            or { (days > 1) and "Dans la guilde depuis %d jours seulement" or "Dans la guilde depuis %d jour seulement", days, p = 10 }
    end
    s = math.min(100, math.floor(s + 0.5))
    m.score = s
    m.level = (s >= 60 and "high") or (s >= 35 and "mid") or "low"
end

function A.Compute(guild, since, check)
    local E = guild.E
    local T, KT, WHO, ID, N, TAB, V = E.t, E.kt, E.who, E.id, E.n, E.tab, E.v
    local KTI, Key, Value = GBW.KT, GBW.Key, A.Value
    local first = since and GBW.LowerBound(T, since) or 1
    local last = #T
    local members, tabs, dep = {}, {}, {}
    local gaps, count, unverified = 0, 0, 0
    local totalIn, totalOut = 0, 0

    -- Les bilans et les notes ne comptent que les lignes vérifiées : une ligne qu'un seul
    -- témoin a vue (peut-être inventée) ne fait accuser personne.
    -- 0. les lignes d'un lecteur devenu de confiance comptent aussi (GBW.TrustCounts), notées par
    -- leur numéro de ligne unique (u), qui ne bouge pas si une ligne arrive pendant le calcul
    local U, ok, trusted = E.u, {}, {}
    for i = first, last do
        if check and i % 512 == 0 then check() end
        if V[i] == 1 and GBW.TrustCounts(guild, i, trusted) then ok[U[i]] = true end
    end
    -- 1. pour chaque objet, qui le retire (et combien) et combien de membres le déposent
    local takers, givers = {}, {}
    for i = first, last do
        if check and i % 512 == 0 then check() end
        local id = ID[i]
        if id and (V[i] == 2 or ok[U[i]]) then
            local ttype = KTI[KT[i]].type
            if ttype == "withdraw" then
                local q = takers[id]
                if not q then q = {}; takers[id] = q end
                local key = Key(WHO[i])
                q[key] = (q[key] or 0) + N[i]
            elseif ttype == "deposit" then
                local g = givers[id]
                if not g then g = { n = 0 }; givers[id] = g end
                local key = Key(WHO[i])
                if not g[key] then g[key] = true; g.n = g.n + 1 end
            end
        end
    end
    local shared = {}       -- objet -> quantité au-delà de laquelle on ne prend plus sa part
    for id, q in pairs(takers) do
        local qty = {}
        for _, n in pairs(q) do qty[#qty + 1] = n end
        local g = givers[id]
        if #qty >= SHARED_TAKERS and (g and g.n or 0) * 3 <= #qty then
            shared[id] = SHARED_CAP * Median(qty)
        end
    end
    takers, givers = nil, nil

    -- l'or de la période, pour l'onglet Or
    local gold = { inV = 0, outV = 0, inN = 0, outN = 0, repair = 0, repairN = 0, tabBuy = 0 }
    -- pour l'onglet Coûts : chaque réparation (1), retrait d'or (2) et retrait d'objets (3) de la
    -- période, dans l'ordre des heures (t, sorte, montant en cuivre, nombre d'objets), le plus gros de
    -- chaque sorte, et les trous possibles (gapItem : dans un onglet d'objets, sinon dans le journal de l'or)
    local costs = { t = {}, k = {}, v = {}, n = {} }
    local biggest = {}
    local gapT, gapItem = {}, {}
    local function Cost(t, k, v, n, key)
        local j = #costs.t + 1
        costs.t[j], costs.k[j], costs.v[j], costs.n[j] = t, k, v, n
        local b = biggest[k]
        if not b or v > b.v then biggest[k] = { v = v, t = t, key = key } end
    end

    -- 2. les bilans
    for i = first, last do
        if check and i % 256 == 0 then check() end
        local info = KTI[KT[i]]
        local kind, ttype, t = info.kind, info.type, T[i]
        if V[i] ~= 2 and not ok[U[i]] then
            if V[i] == 1 then unverified = unverified + 1 end
        elseif kind == "gap" then
            gaps = gaps + 1
            local ts = TabStat(tabs, TAB[i] or "money")
            ts.gaps = ts.gaps + 1
            gapT[#gapT + 1], gapItem[#gapItem + 1] = t, (TAB[i] and true) or false    -- (l'or : false)
        elseif ttype ~= "move" then
            count = count + 1
            local key = Key(WHO[i])
            local m = members[key]
            if not m then m = NewMember(key); members[key] = m end
            if t > m.last then m.last = t end
            if kind == "item" then
                local id, n = ID[i], N[i]
                local v = Value(id) * n
                local ts = TabStat(tabs, TAB[i] or 0)
                if ttype == "deposit" then
                    m.inN = m.inN + 1; m.inItems = m.inItems + n; m.inV = m.inV + v
                    ts.inN = ts.inN + 1; ts.inV = ts.inV + v; totalIn = totalIn + v
                    if id then
                        local d = dep[id]
                        if not d then d = {}; dep[id] = d end
                        d[#d + 1] = key; d[#d + 1] = t
                        if #d > 8 then table.remove(d, 1); table.remove(d, 1) end
                    end
                elseif ttype == "withdraw" then
                    m.outN = m.outN + 1; m.outItems = m.outItems + n; m.outV = m.outV + v
                    Cost(t, 3, v, n, key)
                    local cap = id and shared[id]
                    local w = 1
                    if cap then
                        -- la part de ce retrait qui reste dans la part habituelle compte au quart
                        local before = m.sq[id] or 0
                        local after = before + n
                        m.sq[id] = after
                        local within = math.max(0, math.min(after, cap) - math.min(before, cap))
                        if n > 0 then
                            local over = n - within
                            m.sV = m.sV + v * (within * SHARED_WEIGHT + over) / n
                            if over > 0 then m.sN = m.sN + 1 else w = SHARED_WEIGHT; m.sN = m.sN + w end
                        end
                        if within > 0 then m.sharedN = m.sharedN + 1 end
                    else
                        m.sV = m.sV + v; m.sN = m.sN + 1
                    end
                    ts.outN = ts.outN + 1; ts.outV = ts.outV + v; totalOut = totalOut + v
                    ts.takersV[key] = (ts.takersV[key] or 0) + v
                    ts.takersN[key] = (ts.takersN[key] or 0) + n
                    if id then m.top[id] = (m.top[id] or 0) + n end
                    Withdrew(m, t, w == 1)
                    local d = id and dep[id]
                    if d then
                        for j = #d - 1, 1, -2 do
                            local who, dt = d[j], d[j + 1]
                            if who and who ~= key and t - dt <= SNIPE_WINDOW and t - dt >= -600 then
                                m.snipes = m.snipes + 1
                                d[j] = false
                                break
                            end
                        end
                    end
                end
            else
                local amount = N[i]
                local ts = TabStat(tabs, "money")
                if t > m.goldLast then m.goldLast = t end
                if ttype == "deposit" or ttype == "depositSummary" then
                    m.goldInN = m.goldInN + 1
                    gold.inV = gold.inV + amount; gold.inN = gold.inN + 1
                    m.inGold = m.inGold + amount; m.inV = m.inV + amount; m.inN = m.inN + 1
                    ts.inN = ts.inN + 1; ts.inV = ts.inV + amount; totalIn = totalIn + amount
                elseif ttype == "withdraw" then
                    m.goldOutN = m.goldOutN + 1
                    if amount > m.goldMax then m.goldMax, m.goldMaxT = amount, t end
                    Cost(t, 2, amount, 1, key)
                    gold.outV = gold.outV + amount; gold.outN = gold.outN + 1
                    m.outGold = m.outGold + amount; m.outV = m.outV + amount; m.outN = m.outN + 1
                    m.sV = m.sV + amount; m.sN = m.sN + 1
                    ts.outN = ts.outN + 1; ts.outV = ts.outV + amount; totalOut = totalOut + amount
                    ts.takersV[key] = (ts.takersV[key] or 0) + amount
                    ts.takersN[key] = (ts.takersN[key] or 0) + 1
                    Withdrew(m, t, true)
                elseif ttype == "repair" then
                    m.repair = m.repair + amount
                    m.repairN = m.repairN + 1
                    if amount > m.repairMax then m.repairMax = amount end
                    if t > m.repairLast then m.repairLast = t end
                    gold.repair = gold.repair + amount; gold.repairN = gold.repairN + 1
                    ts.repair = ts.repair + amount
                    Cost(t, 1, amount, 1, key)
                elseif ttype == "withdrawForTab" then
                    -- (« buyTab », l'onglet payé de la poche du joueur, ne sort pas d'or de la banque)
                    m.tabBuy = m.tabBuy + amount
                    gold.tabBuy = gold.tabBuy + amount
                end
            end
        end
    end

    -- un témoin qui invente des lignes est noté même sans action vérifiée à lui
    for key, lies in pairs(guild.liars) do
        if lies >= 2 and not members[key] then members[key] = NewMember(key) end
    end

    -- 3. un joueur validé n'est jugé que sur ce qu'il a fait depuis la validation (s'il recommence,
    -- il revient) : ses actions depuis, comptées à part. Le journal de la banque ne date qu'à l'heure
    -- près (une ligne lue « il y a 0 h » prend l'heure de la lecture) : une ligne ne compte que si son
    -- heure la place sûrement après la validation, à plus de GBW.TOL. Jusqu'à la 2.19.1, des retraits
    -- faits juste avant la validation et lus après le faisaient revenir sans rien de neuf, jusqu'à ce
    -- qu'on retire et remette la validation.
    local since0, after = since or 0, {}
    local from
    for key in pairs(members) do
        local v = GBW.Verdict(guild, key)
        local t0 = v and v.s == "ok" and v.t + GBW.TOL
        if t0 and t0 > since0 then
            after[key] = t0
            if not from or t0 < from then from = t0 end
        end
    end
    local shadows = {}
    if from then
        -- (les dépôts des autres sont lus depuis SNIPE_WINDOW avant : un retrait compté peut
        -- reprendre un objet déposé avant la validation ou dans l'heure qui la suit)
        local dep2 = {}
        for i = GBW.LowerBound(T, math.max(from - SNIPE_WINDOW, since0)), last do
            if check and i % 256 == 0 then check() end
            local info = KTI[KT[i]]
            local kind, ttype, t = info.kind, info.type, T[i]
            if (V[i] == 2 or ok[U[i]]) and kind ~= "gap" and ttype ~= "move" then
                local key = Key(WHO[i])
                local id = ID[i]
                if kind == "item" and ttype == "deposit" and id then
                    local d = dep2[id]
                    if not d then d = {}; dep2[id] = d end
                    d[#d + 1] = key; d[#d + 1] = t
                    if #d > 8 then table.remove(d, 1); table.remove(d, 1) end
                end
                local t0 = after[key]
                -- (tout retrait reprend le dépôt d'un autre qu'il peut reprendre, compté ou non, comme
                -- dans la partie 2 : sinon un retrait plus tardif d'un joueur validé le reprendrait une
                -- seconde fois, une reprise qui n'a pas eu lieu)
                local sniped = false
                local d = kind == "item" and ttype == "withdraw" and id and dep2[id]
                if d then
                    for j = #d - 1, 1, -2 do
                        local who, dt = d[j], d[j + 1]
                        if who and who ~= key and t - dt <= SNIPE_WINDOW and t - dt >= -600 then
                            d[j] = false
                            sniped = true
                            break
                        end
                    end
                end
                if t0 and t >= t0 then
                    local m = shadows[key]
                    if not m then m = NewMember(key); shadows[key] = m end
                    if t > m.last then m.last = t end
                    local v = (kind == "item") and Value(id) * N[i] or N[i]
                    if ttype == "deposit" or ttype == "depositSummary" then
                        m.inN = m.inN + 1; m.inV = m.inV + v
                        if kind ~= "item" then m.inGold = m.inGold + v end
                    elseif ttype == "withdraw" then
                        m.outN = m.outN + 1; m.outV = m.outV + v
                        if kind ~= "item" then m.outGold = m.outGold + v end
                        local cap = id and shared[id]
                        local w = 1
                        if cap then
                            local n = N[i]
                            local before = m.sq[id] or 0
                            local within = math.max(0, math.min(before + n, cap) - math.min(before, cap))
                            m.sq[id] = before + n
                            if n > 0 then
                                local over = n - within
                                m.sV = m.sV + v * (within * SHARED_WEIGHT + over) / n
                                if over > 0 then m.sN = m.sN + 1 else w = SHARED_WEIGHT; m.sN = m.sN + w end
                            end
                        else
                            m.sV = m.sV + v; m.sN = m.sN + 1
                        end
                        Withdrew(m, t, w == 1)
                        if sniped then m.snipes = m.snipes + 1 end
                    elseif ttype == "repair" then
                        m.repair = m.repair + v
                    elseif ttype == "withdrawForTab" then
                        m.tabBuy = m.tabBuy + v
                    end
                end
            end
        end
    end

    local list, outV, outN = {}, {}, {}
    for _, m in pairs(members) do
        list[#list + 1] = m
        m.wq, m.wh, m.sq = nil, nil, nil
        if m.outN > 0 then outV[#outV + 1] = m.sV; outN[#outN + 1] = m.sN end
    end
    -- "la plupart des membres" : la médiane de ceux qui ont retiré, avec un plancher
    local refV = math.max(Median(outV), 10000)
    local refN = math.max(Median(outN), 2)
    local now = GetServerTime()
    local watch = {}
    for _, m in ipairs(list) do
        Score(m, refV, refN, guild, now)
        local v = m.verdict
        if v and v.s == "ok" then
            -- validé : seul ce qu'il a fait depuis compte ; validé avant la période, toute la période
            local sh = shadows[m.key]
            if after[m.key] then
                if sh then Score(sh, refV, refN, guild, now) end
                m.relapse = (sh and sh.level ~= "low") and sh or nil
            else
                m.relapse = (m.level ~= "low") and m or nil
            end
            m.validated = not m.relapse
        end
        -- la note qu'on montre : celle d'après la validation pour un validé qui a recommencé
        local shown = m.relapse or m
        m.shownScore, m.shownLevel, m.shownReasons = shown.score, shown.level, shown.reasons
        if m.watched or (not m.ignored and not m.validated and m.shownLevel ~= "low") then watch[#watch + 1] = m end
    end
    -- les surveillés en tête, puis les plus forts soupçons
    table.sort(watch, function(a, b)
        if a.watched ~= b.watched then return a.watched end
        if a.shownScore ~= b.shownScore then return a.shownScore > b.shownScore end
        return a.balance < b.balance
    end)

    -- les trois qui retirent le plus dans chaque onglet (sans trier tout le monde)
    for _, ts in pairs(tabs) do
        local top = {}
        for key, v in pairs(ts.takersV) do
            local n = ts.takersN[key] or 0
            local pos = #top + 1
            while pos > 1 do
                local o = top[pos - 1]
                if o.v > v or (o.v == v and (o.n > n or (o.n == n and o.key < key))) then break end
                pos = pos - 1
            end
            if pos <= 3 then
                table.insert(top, pos, { key = key, v = v, n = n })
                top[4] = nil
            end
        end
        ts.top = top
        ts.takersV, ts.takersN = nil, nil
    end

    return { members = members, list = list, watch = watch, tabs = tabs, gaps = gaps, count = count,
        totalIn = totalIn, totalOut = totalOut, refV = refV, refN = refN, since = since, shared = shared,
        unverified = unverified, gold = gold, costs = costs, biggest = biggest, gapT = gapT, gapItem = gapItem }
end

-- ---------------------------------------------------------------------------
-- Résultats gardés tant que rien ne change
-- ---------------------------------------------------------------------------
local cache, pending = {}, {}

local function Version()
    -- (le réglage de confiance change ce qui compte : un nouveau bilan tout de suite)
    return GBW.dataVersion .. ":" .. GBW.infoVersion .. ":" .. GBW.TrustRank()
end

-- Renvoie le bilan de la période (ou le précédent, encore valable un instant, pendant
-- qu'un nouveau se calcule). onReady est appelé quand un calcul étalé se termine.
function A.Get(periodKey, onReady)
    local guild = GBW:GetGuild()
    if not guild then return nil end
    local ver = Version()
    local c = cache[periodKey]
    if c and c.ver == ver and c.guild == guild then return c.result, false end
    local p = pending[periodKey]
    if p and p.ver == ver and p.guild == guild then return c and c.guild == guild and c.result or nil, true end
    if p then A.Cancel(p.job) end
    local since = A.Since(periodKey)
    local T = guild.E.t
    local size = #T - (since and GBW.LowerBound(T, since) or 1) + 1
    local result
    p = { ver = ver, guild = guild }
    pending[periodKey] = p
    p.job = A.Spawn(size, function(check) return A.Compute(guild, since, check) end, function(r)
        if pending[periodKey] == p then pending[periodKey] = nil end
        cache[periodKey] = { ver = ver, guild = guild, result = r }
        result = r
        if A.LiveResult then A.LiveResult(periodKey, r, guild, ver) end      -- (3.5.0) l'alerte galeux en direct
        if p.job and onReady then onReady() end
    end)
    if result then return result, false end
    return c and c.guild == guild and c.result or nil, true
end

function A.Reset()
    for k in pairs(cache) do cache[k] = nil end
    for k, p in pairs(pending) do A.Cancel(p.job); pending[k] = nil end
end

-- Après une visite à la banque : prévenir des membres qui passent en risque élevé.
-- Une seule fois par membre et par semaine.
function A.NotifyRisks()
    if not GuildBankWatchDB.settings.notify then return end
    local guild = GBW:GetGuild()
    if not guild then return end
    local function report(r)
        if not r then return end
        local now, names = GetServerTime(), {}
        for _, m in ipairs(r.watch) do
            if m.shownLevel == "high" and now - (guild.notified[m.key] or 0) > 7 * 86400
                and not (A.LiveMarked and A.LiveMarked(m.key)) then        -- (3.5.0, son alerte va venir)
                guild.notified[m.key] = now
                names[#names + 1] = m.name
            end
        end
        if #names == 0 then return end
        local shown = {}
        for i = 1, math.min(3, #names) do shown[i] = GBW.WhoLabel(names[i]) end
        shown = table.concat(shown, ", ")
        local more = #names - 3
        if more <= 0 then
            GBW.Print(ns.Tf("|cffff6666Galeux détectés|r : %s. Tape |cffffff00/gbw|r pour voir pourquoi.", shown))
        else
            GBW.Print(ns.Tf(ns.W.One(more) and "|cffff6666Galeux détectés|r : %s et %s autre. Tape |cffffff00/gbw|r pour voir pourquoi."
                or "|cffff6666Galeux détectés|r : %s et %s autres. Tape |cffffff00/gbw|r pour voir pourquoi.", shown, GBW.Num(more)))
        end
    end
    local r, busy = A.Get("30", function() report((A.Get("30"))) end)
    if not busy then report(r) end
end

function A.Busy()
    return #jobs > 0
end

-- ---------------------------------------------------------------------------
-- (3.5.0) L'alerte galeux en direct, chez un officier
-- ---------------------------------------------------------------------------
-- Un joueur qui passe « Galeux confirmé » (sur 30 jours, comme le bouton rouge et A.NotifyRisks) à cause de retraits
-- que la banque date de moins d'une heure, dans une lecture faite il y a moins de 10 minutes : la nôtre, celle qu'un
-- officier vient de faire et nous envoie, une ligne de témoin confirmée sur le moment (Core.lua, GBW.LiveLine).
-- Rien n'est en direct avant la fin de notre premier rattrapage d'historique de la session (H.CaughtUp), ni dans une
-- lecture rejouée après un historique, ni dans la première lecture de chaque journal dans l'heure qui suit la connexion
-- (w.late : un rattrapage de ce qui s'est passé avant), ni une ligne qu'un autre nous envoie et qui a pu précéder notre
-- connexion : lue moins d'une heure après elle (la banque ne date qu'à l'heure près), sauf si nous avons déjà lu ce journal
-- nous-mêmes depuis (une ligne encore dans le journal y était alors : neuve pour nous, elle est venue après).
-- Le repère (live.base) dit qui était confirmé ; il est refait par chaque jugement et chaque bilan à jour, et au plus
-- toutes les 10 minutes quand l'archive a changé. Entre deux repères, un joueur dont arrive ce qui n'est pas en direct
-- (un retrait plus ancien, lu plus tôt ou en retard, une ligne que l'historique apporte ou vérifie, un choix d'officier)
-- est mis de côté (live.touched, GBW.LiveTouch) : ce qui le ferait passer ne serait pas seulement en direct. Un retrait
-- en direct marque son joueur s'il n'était ni confirmé ni mis de côté ; LIVE_WAIT s après le dernier, sur un bilan qui
-- contient ces retraits, chaque joueur marqué qui est confirmé a son alerte : une ligne dans le chat, et un bandeau rouge
-- chez soi (Banner.lua, BN.Alert). Une fois par joueur (guild.alerted), de nouveau s'il a été validé depuis ; jamais
-- soi-même, jamais « Inconnu » (la liste blanche et les validés ne sont jamais confirmés). Seulement un rang qui voit la
-- fenêtre, /gbw notify à oui. Le gros calcul ne tourne que pour un joueur marqué, ou pour refaire le repère.
local LIVE_FRESH = 3600         -- la banque date la ligne de 0 h : faite il y a moins d'une heure
local LIVE_READ = 600           -- et la lecture qui l'apporte a été faite il y a moins de 10 minutes
local LIVE_WAIT = 2             -- le jugement, 2 s après le dernier retrait en direct
local LIVE_LOOK = 15            -- le battement qui pose le repère quand il manque
local LIVE_REFRESH = 600        -- le repère refait au plus toutes les 10 minutes quand l'archive a changé
local LIVE_TOUCH_WAIT = 30      -- ... et 30 s après le dernier joueur mis de côté (pour qu'il ne le reste pas), au plus
local LIVE_TOUCH_GAP = 60       -- une fois par minute
local LIVE_STUCK = 120          -- un calcul attendu depuis 2 minutes sans finir : relancé
local LIVE_POLLS = 180          -- un bilan qui ne finit pas : chaque seconde, puis toutes les 5 s, environ 11 minutes
local live = { marks = {}, touched = {}, base = nil, ver = nil, guild = nil, timer = false, at = 0, refreshed = 0,
    polls = 0, markVer = 0 }

local function LiveOn()
    return GBW.Viewer and GBW.Viewer() and GuildBankWatchDB and GuildBankWatchDB.settings.notify and true or false
end

local function CaughtUp() return ns.H and ns.H.CaughtUp and ns.H.CaughtUp() end

-- qui est « Galeux confirmé » dans ce bilan (la liste des galeux : ni la liste blanche, ni un validé qui n'a pas
-- recommencé)
local function Confirmed(r)
    local set = {}
    for _, m in ipairs(r.watch) do if m.shownLevel == "high" then set[m.key] = true end end
    return set
end

-- le repère ; les joueurs mis de côté ne le sont plus que si ce bilan est à jour (il contient ce qui les a touchés)
local function SetBase(r, guild, ver)
    live.base, live.ver, live.guild, live.refreshed = Confirmed(r), ver, guild, GetTime()
    if ver == Version() then for k in pairs(live.touched) do live.touched[k] = nil end end
end

-- un bilan de 30 jours vient d'être fait (A.Get) : le repère le suit s'il est à jour, sauf si des retraits en direct
-- attendent leur jugement (le repère doit dire qui était confirmé avant eux)
function A.LiveResult(periodKey, r, guild, ver)
    -- (un calcul relancé par le jugement : la fenêtre qui l'attendait se refait)
    if periodKey == "30" and live.kicked then live.kicked = nil; GBW.ScheduleRefresh() end
    if periodKey ~= "30" or not r or ver ~= Version() or next(live.marks) then return end
    SetBase(r, guild, ver)
end

local function Touch(key)
    live.touched[key] = true
    live.marks[key] = nil
    live.touchedAt = GetTime()
end

-- ce qui arrive d'un joueur sans être en direct (History.lua, Core.lua) : mis de côté jusqu'au prochain repère
function GBW.LiveTouch(guild, who)
    if live.base and who and who ~= "" then Touch(GBW.Key(who)) end
end

-- (le message de la fermeture de la banque ne dit pas un joueur qui attend son jugement, A.NotifyRisks)
function A.LiveMarked(key) return live.marks[key] == true end

-- les deux raisons qui pèsent le plus (leurs points, p), pour la ligne du bas du bandeau : en minuscule au début ;
-- « sur la période » y est « en 30 jours »
function A.BannerReasons(R)
    local list = {}
    for i, r in ipairs(R or {}) do list[#list + 1] = { r = r, i = i } end
    table.sort(list, function(a, b)
        local pa, pb = a.r.p or 0, b.r.p or 0
        if pa ~= pb then return pa > pb end
        return a.i < b.i
    end)
    local out = {}
    for k = 1, math.min(2, #list) do
        local r = list[k].r
        local text = (type(r) == "table" and r[1] == "N'a rien déposé sur la période") and ns.Tr("n'a rien déposé en 30 jours")
            or A.ReasonText(r)
        out[k] = text:gsub("^%u", string.lower)
    end
    return out
end

-- une alerte de plus pour ce joueur ? une seule, sauf s'il a été validé depuis ; jamais soi-même
local function Allowed(guild, key)
    if key == GBW.Key(GBW.Me()) then return false end
    local at = guild.alerted and guild.alerted[key]
    if at then
        local v = GBW.Verdict(guild, key)
        if not (v and v.s == "ok" and (v.t or 0) > at) then return false end
    end
    return true
end

local function Alert(guild, m)
    local now = GetServerTime()
    guild.alerted = guild.alerted or {}
    guild.alerted[m.key] = now
    guild.notified[m.key] = now          -- (le message de la fermeture de la banque ne le redit pas, A.NotifyRisks)
    local c = ns.UI and ns.UI.ClassColor and ns.UI.ClassColor(m.class)
    local name = GBW.WhoLabel(m.name)
    if c then name = string.format("|cff%02x%02x%02x", math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5),
        math.floor(c[3] * 255 + 0.5)) .. name .. "|r" end
    GBW.Print(ns.Tf("|cffff6666Galeux détecté|r : %s. Tape |cffffff00/gbw|r pour voir pourquoi.", name))
    if ns.Banner and ns.Banner.Alert then ns.Banner.Alert(m.key, m.class, A.BannerReasons(m.shownReasons)) end
end
A.LiveAlert = Alert

-- le jugement, sur un bilan qui contient chaque retrait marqué ; puis le repère, refait sur lui
local function Decide(guild, r, ver)
    local conf = Confirmed(r)
    if live.base and live.guild == guild and LiveOn() then
        local keys = {}
        for key in pairs(live.marks) do
            if conf[key] and not live.base[key] and not live.touched[key] and r.members[key] and Allowed(guild, key) then
                keys[#keys + 1] = key
            end
        end
        table.sort(keys)
        for _, key in ipairs(keys) do Alert(guild, r.members[key]) end
    end
    for k in pairs(live.marks) do live.marks[k] = nil end
    SetBase(r, guild, ver)
end

local function DataOf(ver) return tonumber(tostring(ver):match("^(%d+)")) or -1 end

local function Judge()
    live.timer = false
    local guild = GBW:GetGuild()
    if not guild or not next(live.marks) then live.polls = 0; return end
    -- le dernier bilan fini, s'il contient déjà les retraits marqués
    local c = cache["30"]
    if c and c.guild == guild and DataOf(c.ver) >= live.markVer then live.polls = 0; Decide(guild, c.result, c.ver); return end
    -- un calcul en cours qui les contiendra : on l'attend sans le relancer (relancé à chaque changement de l'archive, il
    -- ne finirait jamais pendant qu'on est à la banque) ; sinon un calcul neuf
    local p = pending["30"]
    if p and p.guild == guild and DataOf(p.ver) >= live.markVer then
        -- (un calcul qui ne finit pas en 2 minutes, arrêté par une erreur : relancé)
        if live.waitJob ~= p then live.waitJob, live.waitSince = p, GetTime() end
        if GetTime() - live.waitSince > LIVE_STUCK then
            live.waitJob, live.kicked = nil, true
            A.Cancel(p.job)
            pending["30"] = nil
            p = nil
        end
    end
    if not (p and p.guild == guild and DataOf(p.ver) >= live.markVer) then
        local r, busy = A.Get("30")
        if r and not busy then live.polls = 0; Decide(guild, r, Version()); return end
    end
    live.polls = live.polls + 1
    if live.polls > LIVE_POLLS then
        live.polls = 0
        for k in pairs(live.marks) do live.marks[k] = nil end
        return
    end
    live.timer = true
    C_Timer.After(live.polls > 60 and 5 or 1, Judge)
end

local function JudgeSoon()
    live.at = GetTime() + LIVE_WAIT
    if live.timer then return end
    live.timer, live.polls = true, 0
    local function Wait()
        local left = live.at - GetTime()
        if left > 0.05 then C_Timer.After(left, Wait) else Judge() end
    end
    C_Timer.After(LIVE_WAIT, Wait)
end

-- un retrait qui vient de devenir vérifié pendant une lecture (Core.lua) ; w : la ligne de cette lecture, avec ce que
-- la banque y disait de son âge (o, en secondes, à l'heure près : t + o est l'heure de la lecture), late (en retard) et
-- own (notre propre lecture)
function GBW.LiveLine(guild, w)
    local d = w and w.data
    if not d or d.type ~= "withdraw" or not d.who or d.who == "" or d.who == GBW.UNKNOWN then return end
    local key = GBW.Key(d.who)
    local R = type(d.t) == "number" and type(w.o) == "number" and d.t + w.o
    local once = GBW.readOnce
    local read = once and once[(d.kind == "money") and "money" or ("tab" .. tostring(d.tab))]
    local fresh = not w.late and R and w.o < LIVE_FRESH and GetServerTime() - R <= LIVE_READ
        and (w.own or R - LIVE_FRESH >= (GBW.loginAt or 0) or (read and R >= read)) and CaughtUp() and LiveOn()
    if not fresh then
        if live.base then Touch(key) end
        return
    end
    if not live.base or live.guild ~= guild or live.base[key] or live.touched[key] or not Allowed(guild, key) then return end
    live.marks[key] = true
    if GBW.dataVersion > live.markVer then live.markVer = GBW.dataVersion end
    JudgeSoon()
end

-- le repère : posé quand il manque (notre premier rattrapage fini, l'accès donné), refait au plus toutes les
-- 10 minutes quand l'archive a changé, 30 s après qu'un joueur a été mis de côté (rien n'est calculé tant que rien ne
-- change)
if C_Timer and C_Timer.NewTicker then
    C_Timer.NewTicker(LIVE_LOOK, function()
        if live.timer or next(live.marks) or not LiveOn() or not CaughtUp() then return end
        local guild = GBW:GetGuild()
        if not guild then return end
        if live.base and live.guild == guild then
            if live.ver == Version() then
                -- (rien n'a changé depuis ce repère : ce qui a été mis de côté depuis n'a rien changé)
                for k in pairs(live.touched) do live.touched[k] = nil end
                return
            end
            if next(live.touched) then
                if GetTime() - (live.touchedAt or 0) < LIVE_TOUCH_WAIT or GetTime() - live.refreshed < LIVE_TOUCH_GAP then return end
            elseif GetTime() - live.refreshed < LIVE_REFRESH then return end
        end
        local r, busy = A.Get("30")
        if r and not busy then SetBase(r, guild, Version()) end      -- (en cours : A.LiveResult le pose à la fin)
    end)
end

-- (pour le simulateur)
function A.LiveState() return live end

-- ---------------------------------------------------------------------------
-- L'anglais des textes de ce fichier
-- ---------------------------------------------------------------------------
ns.AddEN({
    -- les périodes (A.PERIODS ; le filtre « Tout » de l'historique a son propre contexte)
    ["24 h"] = "24h",
    ["7 jours"] = "7 days",
    ["30 jours"] = "30 days",
    ["Tout"] = "All time",
    -- les raisons du classement (A.ReasonText)
    ["Ses dépôts valent moins de 1 % de ses retraits"] = "Deposits worth less than 1% of withdrawals",
    ["Ses dépôts valent %d %% de ses retraits"] = "Deposits worth %d%% of withdrawals",
    ["A envoyé %d lignes démenties par le journal de la banque"] = "Sent %d entries that the bank log disproved",
    ["N'a rien déposé sur la période"] = "Deposited nothing in this period",
    ["n'a rien déposé en 30 jours"] = "deposited nothing in 30 days",          -- (3.5.0, le bandeau de l'alerte)
    ["|cffff6666Galeux détecté|r : %s. Tape |cffffff00/gbw|r pour voir pourquoi."] =
        "|cffff6666Leech detected|r: %s. Type |cffffff00/gbw|r to see why.",
    ["Retire plus de 20 fois plus que la plupart des membres"] = "Withdraws over 20 times more than most members",
    ["Retire %d fois plus que la plupart des membres"] = "Withdraws %d times more than most members",
    ["%d retraits en moins d'une heure"] = "%d withdrawals in under an hour",
    ["A repris %d fois ce que d'autres venaient de déposer"] = "Grabbed items others had just deposited, %d times",
    ["N'est plus dans la guilde depuis le %s"] = "Left the guild on %s",
    ["Dans la guilde depuis moins d'un jour"] = "Joined the guild less than a day ago",
    ["Dans la guilde depuis %d jours seulement"] = "Joined the guild only %d days ago",
    ["Dans la guilde depuis %d jour seulement"] = "Joined the guild only %d day ago",
    -- après une visite à la banque (A.NotifyRisks)
    ["|cffff6666Galeux détectés|r : %s. Tape |cffffff00/gbw|r pour voir pourquoi."] =
        "|cffff6666Leeches detected|r: %s. Type |cffffff00/gbw|r to see why.",
    ["|cffff6666Galeux détectés|r : %s et %s autre. Tape |cffffff00/gbw|r pour voir pourquoi."] =
        "|cffff6666Leeches detected|r: %s and %s more. Type |cffffff00/gbw|r to see why.",
    ["|cffff6666Galeux détectés|r : %s et %s autres. Tape |cffffff00/gbw|r pour voir pourquoi."] =
        "|cffff6666Leeches detected|r: %s and %s more. Type |cffffff00/gbw|r to see why.",
})
