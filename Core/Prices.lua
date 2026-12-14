-- AH price history, recorded from Auctionator. Every price Auctionator saves (full scan or a single search) passes
-- through its Database:SetPrice; TOF notes it there with the time, so several scans a day show the day's movement.
-- On first use it also takes the daily history Auctionator already has.
--
-- Each auction house is its own market: "Alliance", "Horde", and "Neutral" (Booty Bay, Gadgetzan, Everlook: the
-- zone you stand in when the auction house opens says which). Auctionator itself keeps one history per faction and
-- mixes the neutral houses into it; TOF keeps them apart.
--
-- Kept in ns.db.prices.markets[market]:
--   today = { day, items = { [itemID] = "t,price,qty;..." } }   this day's samples as they come in (t: minutes)
--   items = { [itemID] = packed }    older history, one compressed string per item, unpacked only when looked at:
--     s = { t, price, qty, ... }     samples of the last RAW_DAYS days
--     d = { day, low, high, qty, ... }  one entry per older day, up to KEEP days
--   ever = { [itemID] = "low,high" }  the lowest and highest price ever seen, kept after its days leave
--   folded = the day every item was last folded
--   lastFull = when the last full scan started: a run of FULL_MIN or more prices with no gap over SAME_SCAN (what it
--     didn't find was not on the AH then: the Prices tab's Missing)
-- ns.db.priceHidden = { [itemID] = true }: left out of the Prices tab's lists (Hide from Prices); prices still kept
-- A new day folds the previous days into the packed strings (spread over frames, see Core/Async.lua).
local _, ns = ...

local PH = {}
ns.Prices = PH

PH.RAW_DAYS = 14
PH.KEEP_DEFAULT = 90
PH.MARKETS = { "Alliance", "Horde", "Neutral" }
PH.LABEL = { Alliance = "Alliance AH", Horde = "Horde AH", Neutral = "Neutral AH" }
PH.COLOR = { Alliance = "blue", Horde = "red", Neutral = "purple" }   -- theme colors
local EPOCH = time({ year = 2020, month = 1, day = 1, hour = 0 })   -- Auctionator counts days from here too
local SAME_SCAN = 60          -- seconds: a second write of one item within this is the same scan
PH.FULL_MIN = 300             -- prices in one run that make it a full scan

-- the zones whose only auction house is a neutral one: Stranglethorn (Booty Bay), Tanaris (Gadgetzan),
-- Winterspring (Everlook)
local NEUTRAL_ZONES = { [1434] = true, [1446] = true, [1452] = true }

local E = C_EncodingUtil
local METHOD = Enum and Enum.CompressionMethod and Enum.CompressionMethod.Deflate

local function minutes(t) return math.floor(((t or time()) - EPOCH) / 60) end
local function dayOf(t) return math.floor(((t or time()) - EPOCH) / 86400) end
PH.Day = dayOf

function PH.Keep() return (ns.db and ns.db.priceKeep) or PH.KEEP_DEFAULT end
function PH.Recording() return not (ns.db and ns.db.pricesOff) end

-- this character's faction's market
local function faction()
  local f = UnitFactionGroup and UnitFactionGroup("player")
  return (f == "Alliance" or f == "Horde") and f or "Alliance"
end
PH.Faction = faction

-- The market of the auction house here: neutral in the neutral towns' zones, else your faction's.
local function marketHere()
  local m = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
  local hops = 0
  while m and hops < 4 do
    if NEUTRAL_ZONES[m] then return "Neutral" end
    local info = C_Map.GetMapInfo and C_Map.GetMapInfo(m)
    m, hops = info and info.parentMapID, hops + 1
  end
  return faction()
end
PH.MarketHere = marketHere

local atAH            -- the market of the auction house that is open, else nil

local function root()
  ns.db.prices = ns.db.prices or {}
  local p = ns.db.prices
  p.markets = p.markets or {}
  -- before markets (0.8.0): one history, recorded by this account's characters at their faction's house
  if p.items or p.today then
    local f = faction()
    local m = p.markets[f] or {}
    m.items, m.today, m.folded = p.items or m.items, p.today or m.today, p.folded or m.folded
    p.markets[f] = m
    p.items, p.today, p.folded = nil, nil, nil
    if p.imported == true then p.imported = { [f] = true } end
  end
  if type(p.imported) ~= "table" then p.imported = {} end
  return p
end

local function market(key)
  local p = root()
  local m = p.markets[key]
  if not m then m = {}; p.markets[key] = m end
  m.items = m.items or {}
  m.today = m.today or { day = dayOf(), items = {} }
  return m
end

-- markets with prices, in a fixed order
function PH.Markets()
  local p = ns.db and ns.db.prices
  local out = {}
  if not p then return out end
  if p.items or p.today then root() end
  for _, key in ipairs(PH.MARKETS) do
    local m = p.markets and p.markets[key]
    if m and (next(m.items or {}) or (m.today and next(m.today.items or {}))) then out[#out + 1] = key end
  end
  return out
end

-- the market the Prices tab and item pages show: the one picked, else yours, else any with prices
function PH.View()
  local list = PH.Markets()
  local want = ns.db and ns.db.priceMarket
  local mine = atAH or faction()
  for _, key in ipairs(list) do if key == want then return key end end
  for _, key in ipairs(list) do if key == mine then return key end end
  return list[1] or mine
end

function PH.SetView(key) ns.db.priceMarket = key end

---------------------------------------------------------------------------------------------------------------------
-- Packing
---------------------------------------------------------------------------------------------------------------------
local function pack(t)
  if not (E and E.SerializeCBOR) then return t end            -- no encoder: keep the table as it is
  local bytes = E.SerializeCBOR(t)
  if E.CompressString then bytes = E.CompressString(bytes, METHOD) end
  return E.EncodeBase64 and E.EncodeBase64(bytes) or bytes
end

local function unpackItem(v)
  if type(v) == "table" then   -- stored without the encoder: a copy, so reading never changes what is kept
    local s = {}
    for i, x in ipairs(v.s or {}) do s[i] = x end
    return { s = s, d = v.d or {} }
  end
  if type(v) ~= "string" or not E then return { s = {}, d = {} } end
  local ok, t = pcall(function()
    local bytes = E.DecodeBase64 and E.DecodeBase64(v) or v
    if E.DecompressString then bytes = E.DecompressString(bytes, METHOD) end
    return E.DeserializeCBOR(bytes)
  end)
  if not ok or type(t) ~= "table" then return { s = {}, d = {} } end
  t.s, t.d = t.s or {}, t.d or {}
  return t
end

local function parseToday(str, out)
  for t, p, q in (str or ""):gmatch("(%d+),(%d+),(%d+);") do
    out[#out + 1], out[#out + 2], out[#out + 3] = tonumber(t), tonumber(p), tonumber(q)
  end
  return out
end

---------------------------------------------------------------------------------------------------------------------
-- Recording
---------------------------------------------------------------------------------------------------------------------
local fold        -- defined below

local stamp = 0          -- goes up with every price kept: the summaries cache knows it is stale

local function record(key, dbKey, price, available)
  local m = market(key)
  local today = dayOf()
  if m.today.day ~= today then fold(key) end
  local id, now = tonumber(dbKey), minutes()
  local q = (type(available) == "number" and available > 0) and math.floor(available) or 0
  local entry = ("%d,%d,%d;"):format(now, math.floor(price), q)
  local cur = m.today.items[id]
  if cur then
    -- the same scan writing the item again (another stack size): keep the lowest
    local lt, lp = cur:match("(%d+),(%d+),%d+;$")
    if lt and now - tonumber(lt) <= SAME_SCAN / 60 then
      if math.floor(price) < tonumber(lp) then
        m.today.items[id] = cur:gsub("%d+,%d+,%d+;$", entry)
        return id
      end
      return nil
    end
    m.today.items[id] = cur .. entry
  else
    m.today.items[id] = entry
  end
  return id
end

-- the run of prices coming in now: { key, start, last, n }; FULL_MIN of them is a full scan
local run
local function noteRun(key)
  local now = time()
  if not run or run.key ~= key or now - run.last > SAME_SCAN then run = { key = key, start = now, last = now, n = 0 } end
  run.last, run.n = now, run.n + 1
  if run.n == PH.FULL_MIN then market(key).lastFull = run.start end
end

-- when the last full scan of a market started (nil: none seen yet)
function PH.LastFull(key)
  local p = ns.db and ns.db.prices
  local m = p and p.markets and p.markets[key or PH.View()]
  return m and m.lastFull
end

function PH.Hidden(id) return ns.db and ns.db.priceHidden and ns.db.priceHidden[id] == true or false end
function PH.SetHidden(id, on)
  ns.db.priceHidden = ns.db.priceHidden or {}
  ns.db.priceHidden[id] = on and true or nil
  ns.Fire("PRICES_READY")
end

local function onSetPrice(_, dbKey, price, available)
  if not PH.Recording() or type(dbKey) ~= "string" or not dbKey:find("^%d+$") then return end
  if type(price) ~= "number" or price <= 0 then return end
  local key = atAH or faction()
  noteRun(key)
  local id = record(key, dbKey, price, available)
  if id then
    stamp = stamp + 1
    ns.Fire("PRICE_RECORDED", id, key, math.floor(price))   -- an open page of this item draws its chart again; alerts
  end
end

-- the lowest and highest price ever seen ("low,high" in m.ever): kept when old days leave the history
local function everOf(m, id)
  local v = m and m.ever and m.ever[id]
  if type(v) ~= "string" then return nil end
  local lo, hi = v:match("^(%d+),(%d+)$")
  return tonumber(lo), tonumber(hi)
end

local function keepEver(m, id, lo, hi)
  if not lo then return end
  local a, b = everOf(m, id)
  if a then lo, hi = math.min(lo, a), math.max(hi, b) end
  m.ever = m.ever or {}
  m.ever[id] = ("%d,%d"):format(lo, hi)
end

-- one item: add the finished days' samples, turn samples older than RAW_DAYS into daily entries, drop old days
local function foldItem(m, id, todayStr, today)
  local t = unpackItem(m.items[id])
  if todayStr then parseToday(todayStr, t.s) end
  local lo, hi
  for i = 2, #t.s, 3 do
    local p = t.s[i]
    lo, hi = math.min(lo or p, p), math.max(hi or p, p)
  end
  for i = 1, #t.d, 4 do
    lo, hi = math.min(lo or t.d[i + 1], t.d[i + 1]), math.max(hi or t.d[i + 2], t.d[i + 2])
  end
  keepEver(m, id, lo, hi)
  local rawFrom, keepFrom = today - PH.RAW_DAYS, today - PH.Keep()
  local s, byDay = {}, {}
  for i = 1, #t.s, 3 do
    local tm, pr, q = t.s[i], t.s[i + 1], t.s[i + 2]
    local d = math.floor(tm / 1440)
    if d >= rawFrom then
      s[#s + 1], s[#s + 2], s[#s + 3] = tm, pr, q
    elseif d >= keepFrom then
      local e = byDay[d]
      if not e then byDay[d] = { pr, pr, q } else
        e[1], e[2], e[3] = math.min(e[1], pr), math.max(e[2], pr), math.max(e[3], q)
      end
    end
  end
  local days = {}
  for i = 1, #t.d, 4 do
    local d = t.d[i]
    if d >= keepFrom and not byDay[d] then byDay[d] = { t.d[i + 1], t.d[i + 2], t.d[i + 3] } end
  end
  for d, e in pairs(byDay) do days[#days + 1] = { d, e[1], e[2], e[3] } end
  table.sort(days, function(a, b) return a[1] < b[1] end)
  local flat = {}
  for _, e in ipairs(days) do flat[#flat + 1], flat[#flat + 2], flat[#flat + 3], flat[#flat + 4] = e[1], e[2], e[3], e[4] end
  if #s == 0 and #flat == 0 then m.items[id] = nil return end
  m.items[id] = pack({ s = s, d = flat })
end

-- a new day: yesterday's samples go into the packed history; once a day per market, spread over frames
fold = function(key)
  local m = market(key)
  local today = dayOf()
  local old = m.today
  m.today = { day = today, items = {} }
  local lastFull = m.folded or 0
  if not next(old.items) and lastFull == today then return end
  ns.Async.Start("prices-fold-" .. key .. "-" .. old.day, function()   -- one job per market and day
    local n = 0
    for id, str in pairs(old.items) do
      foldItem(m, id, str, today)
      n = n + 1
      if n % 25 == 0 then ns.Async.Check() end
    end
    -- every item once a day, so old days leave even for items no longer on sale
    if lastFull < today then
      local ids = {}
      for id in pairs(m.items) do if not old.items[id] then ids[#ids + 1] = id end end
      for i, id in ipairs(ids) do
        foldItem(m, id, nil, today)
        if i % 25 == 0 then ns.Async.Check() end
      end
      m.folded = today
    end
  end)
end

-- Auctionator's own daily history (low, high, on sale) for this faction's house, taken once per item that TOF has
-- nothing for yet
local function importAuctionator()
  local db = Auctionator and Auctionator.Database and Auctionator.Database.db
  local p = root()
  local key = faction()
  if type(db) ~= "table" or p.imported[key] then return end
  local m = market(key)
  local today = dayOf()
  ns.Async.Start("prices-import-" .. key, function()
    local n = 0
    for dbKey, e in pairs(db) do
      if type(dbKey) == "string" and dbKey:find("^%d+$") and type(e) == "table" and type(e.l) == "table" then
        local id = tonumber(dbKey)
        if not m.items[id] then
          local flat = {}
          for d, low in pairs(e.l) do
            d = tonumber(d)
            if d and d < today and d >= today - PH.Keep() and type(low) == "number" then
              local high = type(e.h) == "table" and tonumber(e.h[tostring(d)]) or low
              local q = type(e.a) == "table" and tonumber(e.a[tostring(d)]) or 0
              flat[#flat + 1] = { d, low, high, q }
            end
          end
          if #flat > 0 then
            table.sort(flat, function(a, b) return a[1] < b[1] end)
            local d = {}
            for _, x in ipairs(flat) do d[#d + 1], d[#d + 2], d[#d + 3], d[#d + 4] = x[1], x[2], x[3], x[4] end
            m.items[id] = pack({ s = {}, d = d })
          end
        end
      end
      n = n + 1
      if n % 50 == 0 then ns.Async.Check() end
    end
    p.imported[key] = true
  end)
end

local hooked = false
local function hook()
  if hooked then return end
  local db = Auctionator and Auctionator.Database
  if type(db) ~= "table" or type(db.SetPrice) ~= "function" then return end
  hooked = true
  hooksecurefunc(db, "SetPrice", onSetPrice)
  local today = dayOf()
  for key, m in pairs(root().markets) do
    if m.today and m.today.day ~= today then fold(key) end
  end
  importAuctionator()
end

ns.Listen("LOADED", function()
  hook()
  ns.On("PLAYER_LOGIN", hook)   -- Auctionator makes its database while loading; it may come after us
  ns.On("AUCTION_HOUSE_SHOW", function() atAH = marketHere() end)
  ns.On("AUCTION_HOUSE_CLOSED", function() atAH = nil end)
end)

---------------------------------------------------------------------------------------------------------------------
-- Reading (market: nil for the one shown, PH.View())
---------------------------------------------------------------------------------------------------------------------
local function marketFor(key)
  local p = ns.db and ns.db.prices
  if not p then return nil end
  if p.items or p.today then root() end
  return p.markets and p.markets[key or PH.View()]
end

-- { samples = { {t (unix), price, qty}, ... } oldest first, days = { {day, low, high, qty}, ... } } or nil
function PH.History(id, key)
  local m = marketFor(key)
  if not m then return nil end
  local packed, todayStr = m.items and m.items[id], m.today and m.today.items and m.today.items[id]
  if not packed and not todayStr then return nil end
  local t = unpackItem(packed)
  if todayStr then parseToday(todayStr, t.s) end
  local out = { samples = {}, days = {} }
  for i = 1, #t.s, 3 do out.samples[#out.samples + 1] = { EPOCH + t.s[i] * 60, t.s[i + 1], t.s[i + 2] } end
  for i = 1, #t.d, 4 do out.days[#out.days + 1] = { t.d[i], t.d[i + 1], t.d[i + 2], t.d[i + 3] } end
  return out
end

-- markets that have a price for this item
function PH.MarketsFor(id)
  local out = {}
  for _, key in ipairs(PH.Markets()) do
    local m = marketFor(key)
    if m and ((m.items and m.items[id]) or (m.today and m.today.items and m.today.items[id])) then out[#out + 1] = key end
  end
  return out
end

-- now (latest price), its time, avg7 and avg30 (mean of each day's low over the last 7 or 30 days), low30, high30,
-- min and max (the lowest and highest price ever seen), first day seen
function PH.Summary(id, key)
  local h = PH.History(id, key)
  if not h then return nil end
  local perDay = {}
  for _, d in ipairs(h.days) do perDay[d[1]] = { d[2], d[3] } end
  for _, s in ipairs(h.samples) do
    local d = dayOf(s[1])
    local e = perDay[d]
    if not e then perDay[d] = { s[2], s[2] } else e[1], e[2] = math.min(e[1], s[2]), math.max(e[2], s[2]) end
  end
  local today = dayOf()
  local sum, n, sum30, n30, low, high, first = 0, 0, 0, 0, nil, nil, nil
  local min, max = everOf(marketFor(key), id)
  for d, e in pairs(perDay) do
    min, max = math.min(min or e[1], e[1]), math.max(max or e[2], e[2])
    if d > today - 7 then sum, n = sum + e[1], n + 1 end
    if d > today - 30 then
      sum30, n30 = sum30 + e[1], n30 + 1
      low = low and math.min(low, e[1]) or e[1]
      high = high and math.max(high, e[2]) or e[2]
    end
    first = first and math.min(first, d) or d
  end
  local last = h.samples[#h.samples]
  local now, at, qty = last and last[2], last and last[1], last and last[3]
  if not now then
    local d = h.days[#h.days]
    now, at = d and d[2], d and (EPOCH + d[1] * 86400)
  end
  local days = 0
  for _ in pairs(perDay) do days = days + 1 end
  return { now = now, at = at, avg7 = n > 0 and math.floor(sum / n) or nil, avg30 = n30 > 0 and math.floor(sum30 / n30) or nil,
    low30 = low, high30 = high, min = min, max = max,
    firstDay = first, days = days, scans = #h.samples, days7 = n, qty = qty }
end

-- One entry per day with a price, oldest first: { day, low, high, qty, scans }. Days from the last RAW_DAYS come
-- from every scan (scans = how many); older ones were kept as one entry (scans = nil).
function PH.Daily(id, key)
  local h = PH.History(id, key)
  if not h then return nil end
  local by, list = {}, {}
  for _, d in ipairs(h.days) do
    local e = { d[1], d[2], d[3], d[4] }
    by[d[1]] = e
    list[#list + 1] = e
  end
  for _, smp in ipairs(h.samples) do
    local d = dayOf(smp[1])
    local e = by[d]
    if not e then
      e = { d, smp[2], smp[2], smp[3], 0 }
      by[d] = e
      list[#list + 1] = e
    end
    e[2], e[3] = math.min(e[2], smp[2]), math.max(e[3], smp[2])
    e[4] = smp[3]                      -- how many were up at the day's last scan
    e[5] = (e[5] or 0) + 1
  end
  table.sort(list, function(a, b) return a[1] < b[1] end)
  return list
end

-- the time a day starts (for dates on the chart)
function PH.DayTime(day) return EPOCH + day * 86400 end

-- Every item's summary in a market, for the Prices tab. Reading thousands of histories at once would hitch, so it is
-- read in slices (ns.Async) the first time it is asked for, and again after new prices came in.
-- Returns the summaries (nil before the first read) and whether they are up to date.
local summaries, summaryStamp = {}, {}
function PH.Summaries(key)
  key = key or PH.View()
  return summaries[key], summaryStamp[key] == stamp
end

function PH.LoadSummaries(onDone, key)
  key = key or PH.View()
  ns.Async.Start("prices-summaries-" .. key, function()
    local m = marketFor(key)
    local want = stamp
    local ids, seen = {}, {}
    for id in pairs(m and m.items or {}) do ids[#ids + 1] = id; seen[id] = true end
    for id in pairs(m and m.today and m.today.items or {}) do
      if not seen[id] then ids[#ids + 1] = id end
    end
    local out = {}
    for i, id in ipairs(ids) do
      out[id] = PH.Summary(id, key)
      if i % 25 == 0 then ns.Async.Check() end
    end
    summaries[key], summaryStamp[key] = out, want
  end, onDone)
end

-- has any auction house been scanned today?
function PH.ScannedToday()
  local p = ns.db and ns.db.prices
  local today = dayOf()
  for _, m in pairs(p and p.markets or {}) do
    if m.today and m.today.day == today and next(m.today.items or {}) then return true end
  end
  return false
end

-- items (any market), samples today, characters of storage (about the bytes it adds to the saved file)
function PH.Status()
  local p = ns.db and ns.db.prices
  local out = { items = 0, today = 0, bytes = 0, hooked = hooked, markets = {} }
  if not p then return out end
  if p.items or p.today then root() end
  local seen = {}
  for key, m in pairs(p.markets or {}) do
    local n = 0
    for id, v in pairs(m.items or {}) do
      n = n + 1
      out.bytes = out.bytes + (type(v) == "string" and #v or 200)
      if not seen[id] then seen[id] = true; out.items = out.items + 1 end
    end
    for id, v in pairs(m.today and m.today.items or {}) do
      out.today = out.today + 1
      out.bytes = out.bytes + #v
      if not (m.items and m.items[id]) then n = n + 1 end
      if not seen[id] then seen[id] = true; out.items = out.items + 1 end
    end
    if n > 0 then out.markets[key] = n end
  end
  return out
end

-- the market of the auction house that is open, else nil
function PH.AtAH() return atAH end

PH._onSetPrice, PH._fold, PH._hook = onSetPrice, fold, hook   -- for the test harness
PH._SetAH = function(key) atAH = key end
