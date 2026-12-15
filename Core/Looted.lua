-- Your own drop rates: per NPC, how many you killed and how many of those corpses had each item. Kept for the account
-- in ns.db.looted[npcID] = { k = kills, i = { [itemID] = corpses that had it } }.
-- A kill counts when you loot the corpse, or when a mob you had tagged dies where you can see it (your target, the
-- mouse, nameplates): Forever closes the combat log to addons, so a kill you neither see nor loot isn't counted.
-- Opening a corpse again (skinning, a second look) and pickpocketing add nothing.
-- Boss corpses also give the Raid loot view its items (ns.Finds.BossLoot): which NPC is which encounter's boss is
-- learned from the boss frames during the fight (boss1..boss5) or the corpse you loot just after a kill having the
-- encounter's name, and kept in ns.db.bossNpc[npcID] = encounterID.
local _, ns = ...

local U = ns.Util
local LT = {}
ns.Looted = LT

LT.SHARE_KILLS = 3   -- an NPC is shared (Finds export) from this many kills
LT.RATE_KILLS = 5    -- a drop rate is shown as a percent from this many kills; fewer say only "1 of 1 kill"

-- best chance first; chances from fewer than RATE_KILLS kills after all the others (1 of 1 isn't 100%)
local function rank(n, kills) return (kills >= LT.RATE_KILLS and 2 or 1) + n / kills / 10 end
LT.Rank = rank

local counted = {}   -- this session: GUIDs counted as kills, "guid:item" counted as drops
local done = {}      -- corpses whose loot window closed: a later window on them is skinning or the like

local function npcOf(guid)
  if type(guid) ~= "string" or not U.Readable(guid) then return nil end
  local kind, id = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)%-")
  if kind == "Creature" or kind == "Vehicle" then return tonumber(id) end
  return nil
end

local function store()
  ns.db.looted = ns.db.looted or {}
  return ns.db.looted
end

local function recFor(npc)
  local s = store()
  local r = s[npc]
  if not r then r = { k = 0, i = {} }; s[npc] = r end
  return r
end

local function kill(guid)
  local npc = npcOf(guid)
  if not npc or counted[guid] then return npc end
  counted[guid] = true
  local r = recFor(npc)
  r.k = r.k + 1
  return npc
end

local function readable(fn, ...)
  if not fn then return nil end
  local ok, v = pcall(fn, ...)
  if ok and U.Readable(v) then return v end
  return nil
end

-- a mob you had tagged, dead in front of you
local function checkDead(unit)
  if not ns.db then return end
  if readable(UnitIsDead, unit) ~= true or readable(UnitIsPlayer, unit) == true then return end
  if readable(UnitCanAttack, "player", unit) ~= true then return end
  if readable(UnitIsTapDenied, unit) ~= false then return end
  kill(readable(UnitGUID, unit))
end

local frame = CreateFrame("Frame")
local function on(event)
  if C_EventUtils and C_EventUtils.IsEventValid and not C_EventUtils.IsEventValid(event) then return end
  pcall(frame.RegisterEvent, frame, event)
end
on("LOOT_READY")
on("LOOT_CLOSED")
on("UNIT_HEALTH")
on("PLAYER_TARGET_CHANGED")
on("UPDATE_MOUSEOVER_UNIT")
on("INSTANCE_ENCOUNTER_ENGAGE_UNIT")
on("ENCOUNTER_START")

local BOSS_AFTER = 900   -- seconds after a kill its corpse can still be told by its name
local bossCorpses = {}   -- this session: boss corpses already read

local function bossNpcs()
  ns.db.bossNpc = ns.db.bossNpc or {}
  return ns.db.bossNpc
end

-- the boss frames during a fight: those NPCs are this encounter's
local function readBossUnits()
  local fight = ns.Finds and ns.Finds.Fight()
  if not fight then return end
  for i = 1, 5 do
    local npc = npcOf(readable(UnitGUID, "boss" .. i))
    if npc then bossNpcs()[npc] = fight.id end
  end
end

-- the encounter of a corpse being looted, or nil
local function encounterOf(guid, npc)
  local known = bossNpcs()[npc]
  if known then return known end
  local last = ns.Finds and ns.Finds.LastKill()
  if not (last and last.name and time() - last.at <= BOSS_AFTER) then return nil end
  for _, unit in ipairs({ "target", "mouseover" }) do
    if readable(UnitGUID, unit) == guid and readable(UnitName, unit) == last.name then
      bossNpcs()[npc] = last.id
      return last.id
    end
  end
  return nil
end

local open = {}   -- the corpses in the loot window now
frame:SetScript("OnEvent", function(_, event, unit)
  if not ns.db then return end
  if event == "INSTANCE_ENCOUNTER_ENGAGE_UNIT" or event == "ENCOUNTER_START" then
    readBossUnits()
  elseif event == "UNIT_HEALTH" then
    if unit == "target" or (type(unit) == "string" and unit:find("^nameplate")) then checkDead(unit) end
  elseif event == "PLAYER_TARGET_CHANGED" then
    checkDead("target")
  elseif event == "UPDATE_MOUSEOVER_UNIT" then
    checkDead("mouseover")
  elseif event == "LOOT_CLOSED" then
    for guid in pairs(open) do done[guid] = true end
    open = {}
  elseif event == "LOOT_READY" then
    if not GetNumLootItems or (IsFishingLoot and readable(IsFishingLoot) == true) then return end
    local n = readable(GetNumLootItems)
    if type(n) ~= "number" then return end
    local target = readable(UnitGUID, "target")
    local alive = target and readable(UnitIsDead, "target") == false   -- pickpocketing
    local boss = {}   -- boss corpses in this window: guid -> { encounter, items }
    for slot = 1, n do
      local link = readable(GetLootSlotLink, slot)
      local id = type(link) == "string" and tonumber(link:match("|Hitem:(%d+)") or "")
      local src = { pcall(GetLootSourceInfo, slot) }
      for i = 2, #src, 2 do
        local guid = src[i]
        if npcOf(guid) and not done[guid] and not (alive and guid == target) then
          open[guid] = true
          local npc = kill(guid)
          if id and not bossCorpses[guid] then
            local enc = boss[guid] and boss[guid].enc or encounterOf(guid, npc)
            if enc then
              boss[guid] = boss[guid] or { enc = enc, items = {} }
              boss[guid].items[id] = (boss[guid].items[id] or 0) + 1
            end
          end
          if id then
            local key = guid .. ":" .. id
            if not counted[key] then
              counted[key] = true
              local r = recFor(npc)
              r.i[id] = (r.i[id] or 0) + 1
            end
          end
        end
      end
    end
    for guid, b in pairs(boss) do
      bossCorpses[guid] = true
      if ns.Finds then ns.Finds.BossLoot(b.enc, b.items) end
    end
  end
end)

---------------------------------------------------------------------------------------------------------------------
-- Reading
---------------------------------------------------------------------------------------------------------------------
-- an NPC: { k = kills, i = { [item] = n } } or nil
function LT.Npc(npc)
  local s = ns.db and ns.db.looted
  return s and s[npc] or nil
end

-- who dropped this item for you: { { npc, n, kills }, ... }, best chance first
function LT.ForItem(item)
  local out = {}
  for npc, r in pairs(ns.db and ns.db.looted or {}) do
    local n = r.i and r.i[item]
    if n and n > 0 and (r.k or 0) > 0 then out[#out + 1] = { npc = npc, n = n, kills = r.k } end
  end
  table.sort(out, function(a, b)
    local ra, rb = rank(a.n, a.kills), rank(b.n, b.kills)
    if ra ~= rb then return ra > rb end
    return a.npc < b.npc
  end)
  return out
end

---------------------------------------------------------------------------------------------------------------------
-- What TOF players shared (Data/Shared.lua, made from their finds): drops per NPC, and boss loot
---------------------------------------------------------------------------------------------------------------------
local shared, byItem
function LT.Shared()
  if shared == nil then
    shared = (ns.LoadSharedData and ns.LoadSharedData()) or false
    ns.LoadSharedData = nil   -- the table is kept here; the builder isn't needed again
  end
  return shared or nil
end

-- players' drops of this item: { { npc, n, kills, players }, ... }, best chance first
function LT.SharedForItem(item)
  local d = LT.Shared()
  if not d then return {} end
  if not byItem then
    byItem = {}
    for npc, r in pairs(d.drops or {}) do
      for it, n in pairs(r[3] or {}) do
        byItem[it] = byItem[it] or {}
        table.insert(byItem[it], { npc = npc, n = n, kills = r[1], players = r[2] })
      end
    end
    for _, list in pairs(byItem) do
      table.sort(list, function(a, b)
        local ra, rb = rank(a.n, a.kills), rank(b.n, b.kills)
        if ra ~= rb then return ra > rb end
        return a.npc < b.npc
      end)
    end
  end
  return byItem[item] or {}
end

-- players' drops from one NPC: { kills, players, { [item] = n } } or nil
function LT.SharedNpc(npc)
  local d = LT.Shared()
  return d and d.drops and d.drops[npc] or nil
end

-- every boss with loot known: yours (your finds) and the players' (shared), one entry each:
-- { id, name, zone, kills, players, items = { [item] = n }, mine = your kills }. The players' numbers win when there
-- are any (they include yours once you shared them).
function LT.Bosses()
  local out = {}
  local d = LT.Shared()
  for id, b in pairs(d and d.bosses or {}) do
    out[id] = { id = id, name = b[1] ~= "" and b[1] or nil, zone = b[2] ~= "" and b[2] or nil, kills = b[3],
      players = b[4], items = b[5] or {}, mine = 0 }
  end
  for id, b in pairs(ns.db and ns.db.finds and ns.db.finds.bosses or {}) do
    local e = out[id]
    if e then
      e.mine = b.kills or 0
      e.name, e.zone = e.name or b.name, e.zone or b.zone
    elseif (b.kills or 0) > 0 or next(b.items or {}) then
      out[id] = { id = id, name = b.name, zone = b.zone, kills = math.max(b.kills or 0, 1), players = 0,
        items = b.items or {}, mine = b.kills or 0 }
    end
  end
  local list = {}
  for _, e in pairs(out) do list[#list + 1] = e end
  table.sort(list, function(a, b)
    if (a.zone or "~") ~= (b.zone or "~") then return (a.zone or "~") < (b.zone or "~") end
    if (a.name or "") ~= (b.name or "") then return (a.name or "") < (b.name or "") end
    return a.id < b.id
  end)
  return list
end

-- bosses that dropped this item: { { boss entry, n }, ... }, most often first
function LT.BossesForItem(item)
  local out = {}
  for _, b in ipairs(LT.Bosses()) do
    local n = b.items[item]
    if n and n > 0 then out[#out + 1] = { boss = b, n = n } end
  end
  table.sort(out, function(a, b) return rank(a.n, a.boss.kills) > rank(b.n, b.boss.kills) end)
  return out
end

function LT._Kill(guid) return kill(guid) end   -- for the test harness
