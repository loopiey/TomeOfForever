-- Coming soon: Forever's items that are in the game files but that nobody has seen in the game yet (Data/Soon.lua,
-- made by tools/gen_soon.py). An item leaves the list once it is seen: by TOF players who shared their finds (the
-- data's seen list), or here: an AH price, a bag, a vendor, a loot window, a chat link (Core/Finds.lua).
-- Locked items (encrypted in the files, or held back by the server) are asked about once a day, a few a second: the
-- day the server answers for one, it is revealed and the bell says so.
local _, ns = ...

local U = ns.Util
local SN = {}
ns.Soon = SN

SN.ASK_EVERY = 86400      -- seconds between rounds of asking about the locked items
SN.PER_TICK = 4           -- items asked about per second
SN.NEW_DAYS = 7           -- a revealed item is news on the bell this long

local data, lockedSet
local function load()
  if data == nil then
    data = (type(ns.LoadSoonData) == "function" and ns.LoadSoonData()) or false
    if data then
      data.items, data.server, data.locked, data.seen = data.items or {}, data.server or {}, data.locked or {}, data.seen or {}
      lockedSet = {}
      for _, id in ipairs(data.locked) do lockedSet[id] = true end
    end
  end
  return data or nil
end
SN.Data = load

function SN.Build() local d = load() return d and d.build end

function SN.Revealed() return (ns.db and ns.db.revealed) or {} end

-- what the files say about an item: { kind = "files" | "server" | "locked", name, q, ilvl, req, cls, sub, inv,
-- classes, new } or nil when it isn't one of these
function SN.Info(id)
  local d = load()
  if not d or type(id) ~= "number" then return nil end
  local r = d.items[id]
  if r then
    return { kind = "files", name = r[1], q = r[2], ilvl = r[3], req = r[4], cls = r[5], sub = r[6], inv = r[7],
      classes = r[8], new = r[9] == 1 }
  end
  r = d.server[id]
  if r then return { kind = "server", name = r[1], cls = r[2], sub = r[3] } end
  if lockedSet[id] then
    local rv = SN.Revealed()[id]
    return { kind = "locked", name = rv and rv.name, revealed = rv }
  end
  return nil
end

function SN.Is(id) return SN.Info(id) ~= nil end

-- the files' name (or the server's, or the one it gave when revealed); the game's comes first elsewhere
function SN.Name(id)
  local i = SN.Info(id)
  return i and i.name or nil
end

-- every item with a name, for the search index: calls fn(id, name)
function SN.EachNamed(fn)
  local d = load()
  if not d then return end
  for id, r in pairs(d.items) do fn(id, r[1]) end
  for id, r in pairs(d.server) do fn(id, r[1]) end
  for id, r in pairs(SN.Revealed()) do if r.name then fn(id, r.name) end end
end

local function held(id)
  for _, rec in pairs(ns.db and ns.db.inventory or {}) do
    for _, place in ipairs(ns.Inventory.PLACES) do
      if rec[place] and (rec[place][id] or 0) > 0 then return true end
    end
  end
  return false
end

-- The database doesn't change while the game runs: asked once per item
local sourceKnown = {}
local function hasSource(id)
  local v = sourceKnown[id]
  if v ~= nil then return v end
  v = false
  local info = ns.Data.Item(id)
  if info.known then
    for _, k in ipairs({ "npcDrops", "objectDrops", "itemDrops", "questRewards", "vendors" }) do
      local t = info[k]
      if type(t) == "table" and next(t) then v = true break end
    end
  end
  if ns.Data.ready then sourceKnown[id] = v end
  return v
end
SN.HasSource = hasSource   -- the database knows a drop, vendor or quest for it

-- How it was seen in the game, or nil: "shared" (TOF players' finds, in the data), "found" (yours: loot, chat, a
-- vendor), "ah", "bags", "source" (the database knows a source now). Second value: the find, when there is one.
function SN.Seen(id)
  local d = load()
  if d and d.seen[id] then return "shared", d.seen[id] end
  local f = ns.Finds and ns.Finds.Item(id)
  if f then return "found", f end
  if ns.db and ns.db.vendorSeen and ns.db.vendorSeen[id] then return "found", { how = "vendor" } end
  if ns.Prices and #ns.Prices.MarketsFor(id) > 0 then return "ah" end
  if held(id) then return "bags" end
  if hasSource(id) then return "source" end
  return nil
end

SN.SEEN_TEXT = {
  shared = "seen by TOF players", found = "you saw it", ah = "on the AH", bags = "in your bags", source = "a source is known",
}
SN.HOW_TEXT = { loot = "looted", chat = "linked in chat", vendor = "sold by a vendor", boss = "boss loot", revealed = "revealed" }

-- the class bits this character's class has (AllowableClass): -1 or 0 means everyone
function SN.ForMe(classes)
  if not classes or classes <= 0 then return true end
  local _, _, classID = UnitClass("player")
  if type(classID) ~= "number" then return true end
  return bit.band(classes, bit.lshift(1, classID - 1)) ~= 0
end

---------------------------------------------------------------------------------------------------------------------
-- Asking about the locked items. The client knows these IDs (the Item table) but not their details: encrypted rows
-- whose key the server hasn't sent, or rows it keeps back. Asking makes the client request the row; the server
-- answers with it once it is public. Once a day per game build, a few a second, out of combat.
---------------------------------------------------------------------------------------------------------------------
local RequestLoad = C_Item and C_Item.RequestLoadItemDataByID
local queue, pending, ticker = nil, {}, nil

local function reveal(id, name)
  if not ns.db then return end
  ns.db.revealed = ns.db.revealed or {}
  if ns.db.revealed[id] then return end
  ns.db.revealed[id] = { name = name, at = time(), build = U.GameBuild() }
  local link = U.ItemLink(id) or name
  ns.Print("revealed in the game files: " .. link .. ".")
  if ns.Finds then ns.Finds.Note(id, "revealed") end
  ns.Fire("SOON_CHANGED")
  if ns.Notify then ns.Notify.Changed() end
end

local function ask(id)
  local name = U.GetItemInfo(id)
  if type(name) == "string" and name ~= "" and U.Readable(name) then reveal(id, name) return end
  pending[id] = true
  if RequestLoad then RequestLoad(id) end
end

local function stop()
  if ticker then ticker:Cancel() end
  ticker, queue = nil, nil
  ns.Fire("SOON_CHANGED")
end

local function step()
  if InCombatLockdown() then return end
  for _ = 1, SN.PER_TICK do
    local id = queue and table.remove(queue)
    if not id then stop() return end
    ask(id)
  end
end

function SN.StartAsking(force)
  local d = load()
  if not d or not ns.db or ticker or #d.locked == 0 then return false end
  local build = U.GameBuild()
  local last = ns.db.soonAsked
  if not force and type(last) == "table" and last.b == build and time() - (last.at or 0) < SN.ASK_EVERY then return false end
  ns.db.soonAsked = { at = time(), b = build }
  queue = {}
  local revealed = SN.Revealed()
  for _, id in ipairs(d.locked) do if not revealed[id] then queue[#queue + 1] = id end end
  ticker = C_Timer.NewTicker(1, step)
  ns.Fire("SOON_CHANGED")
  return true
end

function SN.Asking() return ticker ~= nil, queue and #queue or 0 end

ns.On("GET_ITEM_INFO_RECEIVED", function(_, id, ok)
  if not pending[id] then return end
  pending[id] = nil
  if ok == false then return end
  local name = U.GetItemInfo(id)
  if type(name) == "string" and name ~= "" and U.Readable(name) then reveal(id, name) end
end)

ns.On("PLAYER_ENTERING_WORLD", function(_, login, reload)
  if login or reload then C_Timer.After(45, function() SN.StartAsking() end) end
end)

-- revealed lately: for the bell (Core/Notify.lua)
function SN.News()
  local out, since = {}, time() - SN.NEW_DAYS * 86400
  for id, r in pairs(SN.Revealed()) do
    if (r.at or 0) >= since then out[#out + 1] = { id = id, name = r.name, at = r.at } end
  end
  table.sort(out, function(a, b) return a.at > b.at end)
  return out
end
