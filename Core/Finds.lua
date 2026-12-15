-- Your finds: what you saw in the game that TOF's data has no source for, kept for the account, to share.
--   items    Forever items (Coming soon, or no source known) you looted, saw linked in chat, or that were revealed:
--            how, and which NPC or object they came from
--   bosses   raid and dungeon bosses: kills, the instance, and the items each kill gave (ENCOUNTER_LOOT_RECEIVED)
-- Your drops (Core/Looted.lua) go in the line too: what NPCs you killed often enough dropped.
-- With the vendors you visited (Core/Notify.lua) and the recipes the profession window reads differently
-- (Core/Recipes.lua), they make one line to copy (F.Export) and paste in a GitHub issue: tools/ingest_finds.py adds
-- everyone's up, and the next data has them. No character or realm names in it.
local _, ns = ...

local U = ns.Util
local F = {}
ns.Finds = F

F.FIRST_ID = 250000        -- Forever's own items (tools/gen_soon.py FIRST_ID)
F.FORM = "https://github.com/loopiey/TomeOfForever/issues/new?template=finds.yml"
F.VERSION = 1

local function store()
  ns.db.finds = ns.db.finds or {}
  local s = ns.db.finds
  s.items, s.bosses = s.items or {}, s.bosses or {}
  return s
end

function F.Item(id)
  local s = ns.db and ns.db.finds
  return s and s.items and s.items[id] or nil
end

-- worth keeping: on the Coming soon list, or a Forever item nothing in TOF's data has a source for
local function wanted(id)
  if type(id) ~= "number" then return false end
  if ns.Soon and ns.Soon.Is(id) then return true end
  return id >= F.FIRST_ID and not (ns.Soon and ns.Soon.HasSource(id))
end

-- where: "n<npcID>" or "o<objectID>" or nil
function F.Note(id, how, where)
  if not ns.db or (how ~= "revealed" and not wanted(id)) then return end
  local items = store().items
  local e = items[id]
  local first = e == nil
  if first then
    e = { at = time(), how = how }
    items[id] = e
  end
  if how == "loot" and where then
    e.how = "loot"   -- the best kind of find wins
    e.from = e.from or {}
    e.from[where] = (e.from[where] or 0) + 1
  end
  if first then ns.Fire("SOON_CHANGED") end
end

---------------------------------------------------------------------------------------------------------------------
-- Events (only the ones this client has)
---------------------------------------------------------------------------------------------------------------------
local frame = CreateFrame("Frame")
local handlers = {}
local function on(event, fn)
  if C_EventUtils and C_EventUtils.IsEventValid and not C_EventUtils.IsEventValid(event) then return end
  if pcall(frame.RegisterEvent, frame, event) then handlers[event] = fn end
end
frame:SetScript("OnEvent", function(_, event, ...)
  local fn = handlers[event]
  if fn then fn(...) end
end)

local function idOf(link)
  return type(link) == "string" and U.Readable(link) and tonumber(link:match("|Hitem:(%d+)") or link:match("^item:(%d+)") or "")
end

-- "Creature-0-server-instance-zone-npcID-spawn" -> "n<npcID>"; GameObject -> "o<id>"
local function whereOf(guid)
  if type(guid) ~= "string" or not U.Readable(guid) then return nil end
  local kind, id = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)%-")
  if kind == "Creature" or kind == "Vehicle" then return "n" .. id end
  if kind == "GameObject" then return "o" .. id end
  return nil
end

-- a loot window: each slot counted once per source (a corpse looted again doesn't count twice)
local counted = {}
on("LOOT_READY", function()
  if not ns.db or not GetNumLootItems then return end
  local n = GetNumLootItems()
  if type(n) ~= "number" or not U.Readable(n) then return end
  for slot = 1, n do
    local id = idOf(GetLootSlotLink(slot))
    if id and wanted(id) then
      local src = { GetLootSourceInfo(slot) }
      local any = false
      for i = 1, #src, 2 do
        local guid = src[i]
        local where = whereOf(guid)
        if where then
          any = true
          local key = guid .. ":" .. id
          if not counted[key] then
            counted[key] = true
            F.Note(id, "loot", where)
          end
        end
      end
      if not any then F.Note(id, "loot") end
    end
  end
end)

-- chat: an item someone links is in the game
local function chat(msg)
  if type(msg) ~= "string" or not U.Readable(msg) or not msg:find("|Hitem:", 1, true) then return end
  for id in msg:gmatch("|Hitem:(%d+)") do
    id = tonumber(id)
    if id and ns.Soon and ns.Soon.Is(id) and not F.Item(id) then F.Note(id, "chat") end
  end
end
for _, ev in ipairs({ "CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_GUILD", "CHAT_MSG_OFFICER", "CHAT_MSG_PARTY",
  "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER", "CHAT_MSG_WHISPER", "CHAT_MSG_CHANNEL",
  "CHAT_MSG_LOOT" }) do
  on(ev, chat)
end

-- bosses: a kill, then the loot it gave. Where the client has ENCOUNTER_LOOT_RECEIVED it says; Forever's doesn't
-- fire it, so the boss's corpse is read when looted (Core/Looted.lua F.BossLoot)
local fight   -- { id, name, zone } of the encounter on now
local function instanceName()
  local name = GetInstanceInfo and GetInstanceInfo()
  return (type(name) == "string" and U.Readable(name) and name ~= "") and name or nil
end
on("ENCOUNTER_START", function(id, name)
  if U.Readable(id) and U.Readable(name) then fight = { id = id, name = name, zone = instanceName() } end
end)
local lastKill   -- { id, name, at }: the boss killed last (its corpse is looted after: Core/Looted.lua)
function F.Fight() return fight end
function F.LastKill() return lastKill end
on("ENCOUNTER_END", function(id, name, _, _, success)
  if not ns.db or not U.Readable(id) or not U.Readable(success) then return end
  if success == 1 or success == true then
    lastKill = { id = id, name = U.Readable(name) and name or nil, at = time() }
    local b = store().bosses
    local e = b[id] or { items = {} }
    b[id] = e
    e.name = (U.Readable(name) and name) or e.name
    e.zone = (fight and fight.id == id and fight.zone) or instanceName() or e.zone
    e.kills = (e.kills or 0) + 1
    e.at = time()
  end
  fight = nil
end)
on("ENCOUNTER_LOOT_RECEIVED", function(id, itemID)
  if not ns.db or not U.Readable(id) or not U.Readable(itemID) then return end
  local b = store().bosses
  local e = b[id] or { items = {}, name = fight and fight.id == id and fight.name or nil }
  e.zone = e.zone or (fight and fight.id == id and fight.zone) or instanceName()
  e.event = true   -- this client says what bosses give: corpse reading (Core/Looted.lua) leaves this boss alone
  b[id] = e
  e.items[itemID] = (e.items[itemID] or 0) + 1
  F.Note(itemID, "loot")
end)

-- a boss corpse's loot window, read once per corpse: { [item] = count }
function F.BossLoot(encounter, items)
  if not ns.db then return end
  local b = store().bosses
  local e = b[encounter] or { items = {} }
  b[encounter] = e
  if e.event then return end
  for id, n in pairs(items) do e.items[id] = (e.items[id] or 0) + n end
  ns.Fire("SOON_CHANGED")
end

---------------------------------------------------------------------------------------------------------------------
-- The line to share: "TOF1;b=<build>;v=<version>;" then records, ";" between them, "," between fields:
--   i,<item>,<how>[,<where>:<n>/...]       an item found
--   e,<encounter>,<kills>,<name>,<item>:<n>/...[,<instance>]   a boss
--   d,<npc>,<kills>,<item>:<n>/...         your drops from an NPC (grey items left out)
--   s,<item>,<copper each>,<npc>           a vendor sells it
--   r,<item>,<name>                         revealed
--   c,<recipe>,<item>:<n>/...[,<made>:<n>]  the profession window's reagents
--   w,<quest>,<item>:<n>/...               what a Craftsman's Writ asks for
--   q,<quest>,<item>/...                    quest rewards the database doesn't list (Core/Rewards.lua)
---------------------------------------------------------------------------------------------------------------------
-- no spaces either: the line must stay one word, whatever the form or the browser does to it
local function esc(s) return (tostring(s or ""):gsub("[;,%%/:%s]", function(c) return ("%%%02X"):format(c:byte()) end)) end

local function sortedKeys(t)
  local keys = {}
  for k in pairs(t) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
  return keys
end

local function pairsText(t)
  local bits = {}
  for _, k in ipairs(sortedKeys(t)) do bits[#bits + 1] = k .. ":" .. t[k] end
  return table.concat(bits, "/")
end

-- what there is to share, by kind
function F.Counts()
  local s = ns.db and ns.db.finds or {}
  local n = { items = 0, bosses = 0, vendors = 0, revealed = 0, recipes = 0, drops = 0, writs = 0, rewards = 0 }
  for _ in pairs(s.items or {}) do n.items = n.items + 1 end
  for _ in pairs(s.bosses or {}) do n.bosses = n.bosses + 1 end
  for _ in pairs(ns.db and ns.db.vendorSeen or {}) do n.vendors = n.vendors + 1 end
  for _ in pairs(ns.db and ns.db.revealed or {}) do n.revealed = n.revealed + 1 end
  for _ in pairs(ns.db and ns.db.liveRecipes or {}) do n.recipes = n.recipes + 1 end
  for _, r in pairs(ns.db and ns.db.looted or {}) do
    if (r.k or 0) >= ns.Looted.SHARE_KILLS and next(r.i or {}) then n.drops = n.drops + 1 end
  end
  for _ in pairs(ns.db and ns.db.writCounts or {}) do n.writs = n.writs + 1 end
  for _ in pairs(ns.db and ns.db.questRewards or {}) do n.rewards = n.rewards + 1 end
  n.total = n.items + n.bosses + n.vendors + n.revealed + n.recipes + n.drops + n.writs + n.rewards
  return n
end

function F.Export()
  local s = store()
  local out = { "TOF" .. F.VERSION, "b=" .. tostring(U.GameBuild() or 0), "v=" .. esc(ns.VERSION) }
  for _, id in ipairs(sortedKeys(s.items)) do
    local e = s.items[id]
    local rec = "i," .. id .. "," .. esc(e.how)
    if e.from then rec = rec .. "," .. pairsText(e.from) end
    out[#out + 1] = rec
  end
  for _, id in ipairs(sortedKeys(s.bosses)) do
    local e = s.bosses[id]
    local rec = ("e,%d,%d,%s,%s"):format(id, e.kills or 0, esc(e.name), pairsText(e.items or {}))
    if e.zone then rec = rec .. "," .. esc(e.zone) end
    out[#out + 1] = rec
  end
  local looted = ns.db.looted or {}
  for _, npc in ipairs(sortedKeys(looted)) do
    local r = looted[npc]
    if (r.k or 0) >= ns.Looted.SHARE_KILLS then
      local items = {}
      for it, c in pairs(r.i or {}) do
        if U.ItemQuality(it) ~= 0 then items[it] = c end
      end
      if next(items) then out[#out + 1] = ("d,%d,%d,%s"):format(npc, r.k, pairsText(items)) end
    end
  end
  local seen = ns.db.vendorSeen or {}
  for _, id in ipairs(sortedKeys(seen)) do
    local v = seen[id]
    if type(v) == "table" and v.p then
      out[#out + 1] = ("s,%d,%d,%s"):format(id, math.floor(v.p + 0.5), v.npc and ("n" .. v.npc) or "")
    end
  end
  local wc = ns.db.writCounts or {}
  for _, q in ipairs(sortedKeys(wc)) do
    if next(wc[q]) then out[#out + 1] = ("w,%d,%s"):format(q, pairsText(wc[q])) end
  end
  local qr = ns.db.questRewards or {}
  for _, q in ipairs(sortedKeys(qr)) do
    local items = sortedKeys(qr[q])
    if #items > 0 then out[#out + 1] = ("q,%d,%s"):format(q, table.concat(items, "/")) end
  end
  local rv = ns.db.revealed or {}
  for _, id in ipairs(sortedKeys(rv)) do out[#out + 1] = "r," .. id .. "," .. esc(rv[id].name) end
  local live = ns.db.liveRecipes or {}
  for _, rid in ipairs(sortedKeys(live)) do
    local lv = live[rid]
    if type(lv) == "table" and type(lv.r) == "table" then
      local bits = {}
      for _, p in ipairs(lv.r) do bits[#bits + 1] = p[1] .. ":" .. p[2] end
      local rec = "c," .. rid .. "," .. table.concat(bits, "/")
      if lv.o then rec = rec .. "," .. lv.o[1] .. ":" .. lv.o[2] end
      out[#out + 1] = rec
    end
  end
  s.copied = time()
  return table.concat(out, ";")
end

function F.Copied() return ns.db and ns.db.finds and ns.db.finds.copied end
