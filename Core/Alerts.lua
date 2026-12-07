-- Price alerts: an item and a price, set on the item's AH price panel. When a scan finds the item at or below it,
-- TOF says so in chat (once per item a day) and on the Notifications tab until a later scan no longer finds it that
-- cheap. Checked as each price is recorded (Core/Prices.lua) and when a full scan ends, nothing else runs.
local _, ns = ...

local U, R = ns.Util, ns.Recipes
local AL = {}
ns.Alerts = AL

local function alerts()
  ns.db.priceAlerts = ns.db.priceAlerts or {}
  return ns.db.priceAlerts
end
-- today's finds: { [item] = { price, market, day, at } }, the lowest of the day
local function hits()
  ns.db.priceHits = ns.db.priceHits or {}
  return ns.db.priceHits
end

function AL.Get(id) return ns.db and ns.db.priceAlerts and ns.db.priceAlerts[id] end

-- copper nil or 0: no alert
function AL.Set(id, copper)
  if copper and copper > 0 then alerts()[id] = math.floor(copper) else alerts()[id] = nil end
  hits()[id] = nil
  ns.Fire("ALERTS_CHANGED", id)
end

function AL.Count()
  local n = 0
  for _ in pairs(ns.db and ns.db.priceAlerts or {}) do n = n + 1 end
  return n
end

-- today's finds, cheapest against its alert first: { { id, price, target, market } }
function AL.Today()
  local out, today = {}, ns.Prices.Day()
  for id, h in pairs(ns.db and ns.db.priceHits or {}) do
    local target = AL.Get(id)
    if h.day == today and target then
      out[#out + 1] = { id = id, price = h.price, target = target, market = h.market, at = h.at }
    end
  end
  table.sort(out, function(a, b)
    local x, y = a.price / a.target, b.price / b.target
    if x ~= y then return x < y end
    return a.id < b.id
  end)
  return out
end

local function itemText(id)
  return U.ItemLink(id) or R.ItemName(id) or ("item " .. id)
end

-- A find is what the latest scan saw: a scan of the same auction house with the item above the alert takes it away,
-- a full scan that didn't see the item at all too. Its time (at) is new with every scan that finds it again, so a
-- find you dismissed (the Notifications tab's x, keyed on that time) comes back then.
ns.Listen("PRICE_RECORDED", function(id, market, price)
  local target = AL.Get(id)
  if not target or type(price) ~= "number" then return end
  local h, today = hits(), ns.Prices.Day()
  local cur = h[id]
  if price > target then
    if cur and cur.market == market then
      h[id] = nil
      ns.Fire("ALERTS_CHANGED", id)
    end
    return
  end
  local told = cur and cur.told == today
  h[id] = { price = price, market = market, day = today, at = time(), told = today }
  if not told then   -- in chat once per item a day
    ns.Print(("%s %s on the %s (alert: %s)."):format(itemText(id), R.MoneyText(price),
      ns.Prices.LABEL[market] or "AH", R.MoneyText(target)))
  end
  ns.Fire("ALERTS_CHANGED", id)
end)

-- A full scan of this auction house is done: a find it didn't write again isn't listed anymore. Its prices were all
-- written in the moments before this (Auctionator writes them when the scan ends), so an older find is gone.
local SCAN_WRITES = 120   -- seconds
local function scanDone()
  local market = ns.Prices.AtAH()
  if not market then return end
  local h, gone = hits(), false
  for id, hit in pairs(h) do
    if hit.market == market and time() - (hit.at or 0) > SCAN_WRITES then h[id] = nil; gone = true end
  end
  if gone then ns.Fire("ALERTS_CHANGED") end
end

local listening = false
local function listen()
  local A = Auctionator
  if listening or not (A and A.EventBus and A.EventBus.Register and A.FullScan) then return end
  local ev = A.FullScan.Events and A.FullScan.Events.ScanComplete
  if not ev then return end
  listening = true
  A.EventBus:Register({ ReceiveEvent = function(_, name) if name == ev then scanDone() end end }, { ev })
end

-- yesterday's finds are gone the next day
ns.Listen("LOADED", function()
  local today = ns.Prices.Day()
  for id, h in pairs(ns.db.priceHits or {}) do
    if h.day ~= today then ns.db.priceHits[id] = nil end
  end
  listen()
  ns.On("PLAYER_LOGIN", listen)   -- Auctionator may load after us
  ns.On("AUCTION_HOUSE_SHOW", listen)
end)
