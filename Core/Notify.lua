-- Notifications: what is worth a look now (no AH scan today, profession cooldowns ready, price alerts hit, mail
-- running out, reagents running low). Shown on the Notifications tab, counted on the bell (Views/Bell.lua), and at
-- login in chat (Settings). Rebuilt when something they read changes (events), never on a timer, except one wake-up
-- at the moment the next profession cooldown is ready.
local _, ns = ...
local U = ns.Util

local N = {}
ns.Notify = N

-- Each class's spell reagents (checked against the classic item table)
N.REAGENTS = {
  PRIEST = { 17028, 17029, 17056 },                          -- Holy Candle, Sacred Candle, Light Feather
  MAGE = { 17020, 17031, 17032, 17056 },                     -- Arcane Powder, Runes of Teleportation and Portals, Light Feather
  DRUID = { 17021, 17026, 17034, 17035, 17036, 17037, 17038 }, -- Wild Berries, Wild Thornroot, Maple to Ironwood Seed
  PALADIN = { 17033, 21177 },                                -- Symbol of Divinity, Symbol of Kings
  SHAMAN = { 17030, 17057, 17058 },                          -- Ankh, Shiny Fish Scales, Fish Oil
  WARLOCK = { 6265, 5565, 16583 },                           -- Soul Shard, Infernal Stone, Demonic Figurine
  ROGUE = { 5140, 5530 },                                    -- Flash Powder, Blinding Powder
}

function N.Class()
  local _, class = UnitClass("player")
  return U.Readable(class) and class or nil
end

local function itemName(id)
  local name = ns.Recipes.ItemName(id) or (U.GetItemInfo and U.GetItemInfo(id))
  return type(name) == "string" and name or ("Item " .. id)
end
N.ItemName = itemName

-- What this character keeps with it: its class's reagents (always listed, set or not), then the items you added.
-- { { id, keep, below, have, added } }. Set per character in ns.char.reagents[id] = { keep, below, added }.
function N.Reagents()
  local out, listed = {}, {}
  local set = ns.char and ns.char.reagents or {}
  for _, id in ipairs(N.REAGENTS[N.Class() or ""] or {}) do
    local s = set[id]
    listed[id] = true
    out[#out + 1] = { id = id, keep = s and s.keep, below = s and s.below, have = ns.Recipes.BagCount(id) }
  end
  local added = {}
  for id, s in pairs(set) do
    if not listed[id] then
      added[#added + 1] = { id = id, keep = s.keep, below = s.below, have = ns.Recipes.BagCount(id), added = true,
        name = itemName(id) }
    end
  end
  table.sort(added, function(a, b) if a.name ~= b.name then return a.name < b.name end return a.id < b.id end)
  for _, e in ipairs(added) do out[#out + 1] = e end
  return out
end

-- below: tell me when fewer than this are in your bags (nil: stop); keep: how many you like to have (TOF buys up to it
-- at a vendor that sells it)
function N.SetReagent(id, keep, below)
  ns.char.reagents = ns.char.reagents or {}
  if below and below > 0 then
    ns.char.reagents[id] = { keep = (keep and keep > 0) and keep or nil, below = below }
  else
    ns.char.reagents[id] = nil
  end
  N.Changed()
end

-- What TOF tells you about, each on or off (the Notifications tab)
N.KINDS = {
  { key = "stock", label = "Reagents and items running low" },
  { key = "noscan", label = "No AH scan today" },
  { key = "cooldowns", label = "Profession cooldowns ready" },
  { key = "alerts", label = "Price alerts" },
  { key = "mail", label = "Mail about to run out" },
  { key = "requests", label = "Craft requests for your recipes" },
  { key = "revealed", label = "Items revealed in the game files" },
}

function N.On(key)
  if key == "cooldowns" then return ns.Cooldowns.Enabled() end
  return not (ns.db and ns.db.notifyOff and ns.db.notifyOff[key])
end

function N.SetOn(key, on)
  if key == "cooldowns" then
    ns.db.cooldownsOff = (not on) or nil
  else
    ns.db.notifyOff = ns.db.notifyOff or {}
    ns.db.notifyOff[key] = (not on) or nil
  end
  N.Changed()
end

-- At a vendor: buy what you keep "When low" (under "Tell me under"), "Always" (up to "Keep with me"), or "Off"
function N.BuyMode() return (ns.db and ns.db.autoBuy) or "low" end
function N.SetBuyMode(v) ns.db.autoBuy = v end

local function who(rec, name)
  local hex = U.ClassHex(rec and rec.class)
  return hex and U.Color(hex, name) or name
end

-- What is worth a look now, most pressing first: { icon, text, open = { kind, id } or tab = "tab" }
function N.List()
  local out = {}
  local R = ns.Recipes
  -- reagents and items running low on this character
  if N.On("stock") then
    for _, r in ipairs(N.Reagents()) do
      if r.below and r.have < r.below then
        local text = ("%s: %d left"):format(itemName(r.id), r.have)
        if r.keep and r.keep > r.have then text = text .. (", buy %d to have %d"):format(r.keep - r.have, r.keep) end
        out[#out + 1] = { icon = U.ItemIcon(r.id), text = text .. ".", open = { "item", r.id }, kind = "stock",
          key = ("stock:%s:%d:%d"):format(tostring(ns.Inventory.me), r.id, r.have) }
      end
    end
  end
  if N.On("noscan") and Auctionator and ns.Prices and not ns.Prices.ScannedToday() then
    out[#out + 1] = { icon = ns.ICONS.prices, text = "No AH scan today.", tab = "prices", kind = "noscan",
      key = "noscan:" .. ns.Prices.Day() }
  end
  for _, r in ipairs(ns.Cooldowns.Ready()) do
    local what = #r.recipes == 1 and r.recipes[1] or (table.concat(r.recipes, ", ", 1, #r.recipes - 1) .. " and " .. r.recipes[#r.recipes])
    out[#out + 1] = { icon = ns.Pages.SkillIcon(r.skill) or ns.ICONS.planner, text = what .. " ready on " .. who(r, r.name) .. ".",
      tab = "chars", kind = "cooldowns", key = ("cd:%s:%d"):format(tostring(r.key or r.name), r.at or 0) }
  end
  if N.On("alerts") then
    for _, h in ipairs(ns.Alerts.Today()) do
      out[#out + 1] = { icon = U.ItemIcon(h.id), open = { "item", h.id }, kind = "alerts",
        key = ("alert:%d:%d"):format(h.id, h.at or 0),
        text = ("%s at %s on the %s (alert %s)."):format(R.ItemName(h.id) or ("Item " .. h.id), R.Money(h.price),
          ns.Prices.LABEL[h.market] or "AH", R.Money(h.target)) }
    end
  end
  if N.On("mail") then
    for _, c in ipairs(ns.Inventory.Characters()) do
      local rec = c.record
      if rec.mailExpires and rec.mail and next(rec.mail) then
        local days = math.floor((rec.mailExpires - time()) / 86400)
        if days <= 3 then
          out[#out + 1] = { icon = ns.ICONS.bank, tab = "bank", kind = "mail",
            key = ("mail:%s:%d:%d"):format(tostring(c.key), rec.mailExpires, days),
            text = days <= 0 and ("Mail on " .. who(rec, c.name) .. " runs out today.")
              or (("Mail on %s runs out in %d day%s."):format(who(rec, c.name), days, days == 1 and "" or "s")) }
        end
      end
    end
  end
  -- craft requests from other TOF players for recipes you know, while you are listed as a crafter (Crafters tab)
  if N.On("requests") and ns.Crafting and ns.Crafting.Listed() then
    for _, q in ipairs(ns.Crafting.RequestsForMe()) do
      local rec = R.Get(q.rid)
      local item = rec and rec.out and rec.out[1]
      out[#out + 1] = { icon = item and U.ItemIcon(item) or ns.ICONS.crafters, kind = "requests", tab = "crafters",
        key = ("req:%s:%s:%d"):format(tostring(q.from), tostring(q.rid), q.at or 0),
        text = ("%s wanted by %s%s."):format((item and R.ItemName(item)) or (rec and rec.name) or "A craft", q.from,
          (q.fee and q.fee > 0) and (", fee " .. R.Money(q.fee)) or "") }
    end
  end
  -- locked items the server sent lately (Core/Soon.lua)
  if N.On("revealed") and ns.Soon then
    for _, r in ipairs(ns.Soon.News()) do
      out[#out + 1] = { icon = U.ItemIcon(r.id), open = { "item", r.id }, kind = "revealed", key = "revealed:" .. r.id,
        text = ("Revealed in the game files: %s."):format(R.ItemName(r.id) or r.name or ("Item " .. r.id)) }
    end
  end
  -- the ones you dismissed (x on the Notifications tab) stay away until what they say changes: a new key
  local gone = ns.db and ns.db.notifyDismissed
  if gone then
    local kept = {}
    for _, n in ipairs(out) do if not (n.key and gone[n.key]) then kept[#kept + 1] = n end end
    out = kept
  end
  return out
end

function N.Count() return #N.List() end

-- x on a notification: hidden until it changes (a price alert: until a scan finds the item that cheap again)
function N.Dismiss(key)
  if not key then return end
  ns.db.notifyDismissed = ns.db.notifyDismissed or {}
  ns.db.notifyDismissed[key] = time()
  N.Changed()
end

---------------------------------------------------------------------------------------------------------------------
-- At a vendor: what you keep, bought up to "Keep with me" when you open a vendor that sells it (once per visit)
---------------------------------------------------------------------------------------------------------------------
-- This client has C_MerchantFrame (GetItemInfo gives a table) and no GetMerchantItemInfo. On it a purchase asks for a
-- number of ITEMS, and one purchase at a time goes through: the next is sent once the bags show the last. The old API
-- (GetMerchantItemInfo) counts purchases, and takes them all at once.
local function cm() return type(C_MerchantFrame) == "table" and C_MerchantFrame or nil end
local BATCHES = 10        -- purchases of one item in one visit, at most
local WAIT = 5            -- seconds a purchase may take to show in the bags before TOF gives up on that item

local function num(v) return (type(v) == "number" and U.Readable(v)) and v or nil end

local function merchantCount()
  local n = GetMerchantNumItems and GetMerchantNumItems()
  local CM = cm()
  if n == nil and CM and CM.GetNumItems then n = CM.GetNumItems() end
  return num(n) or 0
end

local function merchantItemID(i)
  local id = num(GetMerchantItemID and GetMerchantItemID(i))
  if id then return id end
  local link = GetMerchantItemLink and GetMerchantItemLink(i)
  return (type(link) == "string" and U.Readable(link)) and tonumber(link:match("item:(%d+)")) or nil
end

-- price (of one purchase), items per purchase, left in stock (-1: any), purchasable, paid in something else than gold
local function merchantInfo(i)
  local CM = cm()
  if CM and CM.GetItemInfo then
    local ok, t = pcall(CM.GetItemInfo, i)
    if ok and type(t) == "table" then
      return num(t.price), num(t.stackCount), num(t.numAvailable), t.isPurchasable, t.hasExtendedCost
    end
  end
  if GetMerchantItemInfo then
    local _, _, price, per, available, purchasable, _, extended = GetMerchantItemInfo(i)
    return num(price), num(per), num(available), purchasable, extended
  end
end

-- What this vendor sells for gold, kept account-wide: ns.db.vendorSeen[itemID] = { p = price of one, npc, at }. TOF's
-- vendor prices need to know some vendor sells the item; one you opened says so. false while the list is empty.
local function recordVendor()
  local n = merchantCount()
  if n == 0 then return false end
  local seen = ns.db.vendorSeen or {}
  ns.db.vendorSeen = seen
  local guid = UnitGUID and UnitGUID("npc")
  local npc = type(guid) == "string" and U.Readable(guid) and tonumber(guid:match("^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)")) or nil
  for i = 1, n do
    local id = merchantItemID(i)
    local price, per, _, _, extended = merchantInfo(i)
    if id and price and price > 0 and not extended then
      seen[id] = { p = price / math.max(per or 1, 1), npc = npc, at = time() }
    end
  end
  return true
end

local function buyFn() local CM = cm() return BuyMerchantItem or (CM and CM.BuyItem) end
local function itemsAPI() local CM = cm() return CM and CM.GetItemInfo and true or false end

local function money() return num(GetMoney and GetMoney()) or 0 end

-- what to buy now: { [itemID] = how many }
function N.ToBuy()
  local mode, want = N.BuyMode(), {}
  if mode == "off" then return want end
  for _, r in ipairs(N.Reagents()) do
    if r.keep and r.below and r.have < r.keep and (mode == "always" or r.have < r.below) then want[r.id] = r.keep - r.have end
  end
  return want
end

-- A visit's shopping: { queue = { { i, id, keep, price, per, available } }, cur = that item's progress, wait = the
-- purchase on its way }. nil when nothing is being bought.
local run
local atVendor = false

local function report(e)
  if (e.got or 0) > 0 then
    ns.Print(("bought %d %s for %s."):format(e.got, itemName(e.id), ns.Recipes.MoneyText(e.spent)))
  end
  if e.short then ns.Print(("not enough gold for all the %s."):format(itemName(e.id))) end
end

local step

-- the purchase showed in the bags (or never did): count it, then the next one
local function landed(timedOut)
  local e, w = run and run.cur, run and run.wait
  if not (e and w) then return end
  local now = ns.Recipes.BagCount(e.id)
  local got = now - w.before
  if got <= 0 and not timedOut then return end     -- the bags changed for something else: still waiting
  run.wait = nil
  if got > 0 then
    e.got = (e.got or 0) + got
    e.spent = (e.spent or 0) + math.floor(got * e.price / e.per)
  end
  -- nothing came, or more than asked (the vendor counts purchases after all): no more of this one
  if got <= 0 or got > w.qty then e.done = true end
  step()
end

-- send the next purchase, or finish
step = function()
  if not run then return end
  if not atVendor then run = nil return end
  local e = run.cur
  if e and (e.done or e.batches >= BATCHES) then
    report(e)
    run.cur, e = nil, nil
  end
  if not e then
    e = table.remove(run.queue, 1)
    if not e then run = nil return end
    e.batches, e.got, e.spent = 0, 0, 0
    run.cur = e
  end
  local need = e.keep - ns.Recipes.BagCount(e.id)
  if need <= 0 then e.done = true return step() end
  local buy = buyFn()
  if not buy then run = nil return end
  if itemsAPI() then
    -- whole items: as many as the gold pays for, at most a stack per purchase
    local afford = e.price > 0 and math.floor(money() * e.per / e.price) or need
    local items = math.min(need, afford)
    if e.available and e.available >= 0 then items = math.min(items, e.available * e.per) end
    if items < need then e.short = afford < need or nil end
    if items <= 0 then e.done = true return step() end
    local max = num(GetMerchantItemMaxStack and GetMerchantItemMaxStack(e.i))
    local qty = (max and max > 0) and math.min(items, max) or items
    run.wait = { before = ns.Recipes.BagCount(e.id), qty = qty }
    e.batches = e.batches + 1
    buy(e.i, qty)
    local waiting = run.wait
    if C_Timer then C_Timer.After(WAIT, function() if run and run.wait == waiting then landed(true) end end) end
  else
    -- the old way: purchases, all at once
    local units = math.ceil(need / e.per)
    if e.available and e.available >= 0 then units = math.min(units, e.available) end
    local afford = e.price > 0 and math.floor(money() / e.price) or units
    if afford < units then e.short = true end
    units = math.min(units, afford)
    if units > 0 then
      if e.per == 1 then
        local max = num(GetMerchantItemMaxStack and GetMerchantItemMaxStack(e.i))
        max = (max and max > 0) and max or 20
        local done = 0
        while done < units do
          local q = math.min(units - done, max)
          buy(e.i, q)
          done = done + q
        end
      else
        for _ = 1, units do buy(e.i) end
      end
      e.got, e.spent = units * e.per, units * e.price
    end
    e.done = true
    return step()
  end
end

-- At a vendor: start buying what you keep. Returns true when it looked at the vendor's items (it had them).
function N.Restock()
  if run then return true end
  if not buyFn() then return true end
  if InCombatLockdown and InCombatLockdown() then return true end
  local want = N.ToBuy()
  if not next(want) then return true end
  local n = merchantCount()
  if n == 0 then return false end
  local queue, seen = {}, {}
  for i = 1, n do
    local id = merchantItemID(i)
    if id and want[id] and not seen[id] then
      local price, per, available, purchasable, extended = merchantInfo(i)
      if price and not extended and purchasable ~= false then
        seen[id] = true
        local keep
        for _, r in ipairs(N.Reagents()) do if r.id == id then keep = r.keep end end
        queue[#queue + 1] = { i = i, id = id, keep = keep or (ns.Recipes.BagCount(id) + want[id]), price = price,
          per = (per and per > 0) and per or 1, available = available }
      end
    end
  end
  if #queue == 0 then return true end
  run = { queue = queue }
  step()
  return true
end

---------------------------------------------------------------------------------------------------------------------
-- Telling the bell and the tab: once per frame at most, whatever fired
---------------------------------------------------------------------------------------------------------------------
local queued = false
function N.Changed()
  if queued then return end
  queued = true
  local function go()
    queued = false
    ns.Fire("NOTIFY_CHANGED")
  end
  if C_Timer then C_Timer.After(0, go) else go() end
end

-- one wake-up when the next profession cooldown is ready (a cooldown becoming ready fires no event)
local wakeAt
local function wakeForCooldowns()
  local now, soonest = time(), nil
  for _, c in ipairs(ns.Inventory.Characters()) do
    for _, at in pairs(c.record.cooldowns or {}) do
      if at > now and (not soonest or at < soonest) then soonest = at end
    end
  end
  if not soonest or soonest == wakeAt or not C_Timer then return end
  wakeAt = soonest
  C_Timer.After(soonest - now + 1, function()
    if wakeAt ~= soonest then return end
    wakeAt = nil
    N.Changed()
    wakeForCooldowns()
  end)
end

-- At login (not on a reload) they go to chat too. Settings: Notifications.
function N.LoginChat() return not (ns.db and ns.db.loginRemindersOff) end

local DISMISS_KEEP = 14 * 86400   -- a dismissed key is forgotten after this (by then what it said has changed)

ns.Listen("LOADED", function()
  for key, at in pairs(ns.db.notifyDismissed or {}) do
    if type(at) ~= "number" or time() - at > DISMISS_KEEP then ns.db.notifyDismissed[key] = nil end
  end
  for _, ev in ipairs({ "PLAYER_ENTERING_WORLD", "BAG_UPDATE_DELAYED", "AUCTION_HOUSE_CLOSED" }) do
    ns.On(ev, N.Changed)
  end
  -- a vendor opened: buy once per visit (its list may come a moment after it opens: then at its first update). Never
  -- again in the same visit: the bags haven't counted the first purchase yet, it would buy twice.
  local visited, recorded = false, false
  ns.On("MERCHANT_SHOW", function() atVendor = true recorded = recordVendor() visited = N.Restock() end)
  ns.On("MERCHANT_UPDATE", function()
    if atVendor and not recorded then recorded = recordVendor() end
    if atVendor and not visited then visited = N.Restock() end
  end)
  ns.On("MERCHANT_CLOSED", function()
    atVendor, visited, recorded = false, true, false
    if run and run.cur then report(run.cur) end
    run = nil
  end)
  ns.On("BAG_UPDATE_DELAYED", function() if run and run.wait then landed(false) end end)
  ns.On("PLAYER_ENTERING_WORLD", function(_, initial)
    wakeForCooldowns()
    if not (initial and N.LoginChat()) then return end
    for i, r in ipairs(N.List()) do
      if i <= 8 then ns.Print(r.text) end
    end
  end)
end)
for _, msg in ipairs({ "INVENTORY_CHANGED", "PRICE_RECORDED", "PRICES_READY", "COOLDOWNS_CHANGED", "KNOWN_CHANGED",
  "ALERTS_CHANGED" }) do
  ns.Listen(msg, function()
    N.Changed()
    if msg == "COOLDOWNS_CHANGED" then wakeForCooldowns() end
  end)
end
