-- Craftsman's Writs and Waylaid Crates (Data/Writs.lua), for the Writs tab and tooltips.
--   Writs: a writ item starts a quest asking for crafted items; turning it in gives reputation with the Azeroth
--   Commerce Authority (Alliance) or Durotar Supply and Logistics (Horde) and a coin pouch. Since Dec 8 each writ
--   counts once per character. What it asks for, who takes it and the reputation come from TOF's database; how many
--   it asks for is in neither, so it is read from the quest log while you hold the writ (ns.db.writCounts, shared
--   with Share your finds) or comes from what TOF players shared (Data/Shared.lua).
--   Which writs a character has done is read from the game (its completed quests) at login and when one is turned
--   in: inventory record .writs = { [quest] = true }, .writsRead = time.
--   Crates: a Waylaid Crate drops from mobs; reading its label makes it one kind ("Apprentice Herbs"), which one
--   bundle of materials fills; the Sealed crate goes to your faction's supply camp for Merchant's Favor.
local _, ns = ...

local U, R, D = ns.Util, ns.Recipes, ns.Data
local WR = {}
ns.Writs = WR

WR.TIER_NAME = { "Apprentice", "Journeyman", "Expert", "Artisan", "Elite" }
local REP_TIER = { [175] = 2, [225] = 3, [300] = 4 }   -- a writ's reputation says its tier

local data
function WR.Data()
  if data == nil then
    data = (ns.LoadWritData and ns.LoadWritData()) or false
    ns.LoadWritData = nil
  end
  return data or nil
end

local questOf = {}   -- quest -> writ item
local function index()
  if next(questOf) then return end
  local d = WR.Data()
  for item, q in pairs(d and d.writs or {}) do questOf[q] = item end
end

---------------------------------------------------------------------------------------------------------------------
-- Done, per character
---------------------------------------------------------------------------------------------------------------------
local function questDone(id)
  local fn = (C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted) or IsQuestFlaggedCompleted
  if not fn then return nil end
  local ok, v = pcall(fn, id)
  if ok and U.Readable(v) then return v == true end
  return nil
end

local function readDone()
  local rec = ns.Inventory and ns.Inventory.Get()
  local d = WR.Data()
  if not (rec and d) then return end
  rec.writs = rec.writs or {}
  local any = false
  for _, q in pairs(d.writs) do
    local done = questDone(q)
    if done ~= nil then
      any = true
      rec.writs[q] = done or nil
    end
  end
  if any then rec.writsRead = time() end
  ns.Fire("WRITS_CHANGED")
end

---------------------------------------------------------------------------------------------------------------------
-- How many a writ asks for: from the quest log
---------------------------------------------------------------------------------------------------------------------
local infoCache = {}

-- "Elixir of Ogre's Strength: 0/5" -> "Elixir of Ogre's Strength", 5
local function parseObjective(text)
  if type(text) ~= "string" or not U.Readable(text) then return nil end
  local name, need = text:match("^(.-):%s*%d+%s*/%s*(%d+)")
  return name, tonumber(need)
end

-- the item objectives of a quest you hold: { { name, count } }; empty when it isn't in your quest log
local function objectives(quest)
  local out = {}
  local get = C_QuestLog and C_QuestLog.GetQuestObjectives
  if not get then return out end
  local ok, list = pcall(get, quest)
  if not (ok and type(list) == "table") then return out end
  for _, o in ipairs(list) do
    if type(o) == "table" and o.type == "item" then
      local name, need = parseObjective(o.text)
      local req = U.Readable(o.numRequired) and o.numRequired or need
      if name and type(req) == "number" then out[#out + 1] = { name, req } end
    end
  end
  return out
end

local function sameName(a, b) return a and b and a:lower() == b:lower() end

local function learnCounts()
  local changed = false
  index()
  for quest, item in pairs(questOf) do
    local objs = objectives(quest)
    local e = #objs > 0 and WR.Info(item) or nil
    local got = {}
    for _, o in ipairs(objs) do
      for _, n in ipairs(e and e.needs or {}) do
        if sameName(o[1], R.ItemName(n[1]) or D.Name("item", n[1])) then got[n[1]] = o[2] end
      end
    end
    -- one item asked for and one objective that isn't the writ: the same one, whatever its name says
    if e and #e.needs == 1 and not got[e.needs[1][1]] then
      local writName = R.ItemName(e.item) or D.Name("item", e.item)
      local other = {}
      for _, o in ipairs(objs) do if not sameName(o[1], writName) then other[#other + 1] = o end end
      if #other == 1 then got[e.needs[1][1]] = other[1][2] end
    end
    if next(got) then
      ns.db.writCounts = ns.db.writCounts or {}
      local old, differs = ns.db.writCounts[quest] or {}, false
      for it, c in pairs(got) do
        if old[it] ~= c then differs = true end
      end
      if differs then
        ns.db.writCounts[quest] = got
        infoCache[item] = nil
        changed = true
      end
    end
  end
  if changed then ns.Fire("WRITS_CHANGED") end
end

ns.Listen("LOADED", function()
  ns.On("PLAYER_ENTERING_WORLD", function(_, login, reload)
    if login or reload then C_Timer.After(5, function() readDone(); learnCounts() end) end
  end)
  ns.On("QUEST_TURNED_IN", function(_, questID)
    index()
    if not (U.Readable(questID) and questOf[questID]) then return end
    local rec = ns.Inventory.Get()
    if rec then rec.writs = rec.writs or {}; rec.writs[questID] = true end
    ns.Fire("WRITS_CHANGED")
  end)
  ns.On("QUEST_ACCEPTED", function() C_Timer.After(1, learnCounts) end)
end)

-- has this character (rec: an inventory record; nil: you) done the writ's quest: true, false, nil (not read yet)
function WR.Done(quest, rec)
  rec = rec or (ns.Inventory and ns.Inventory.Get())
  if not (rec and rec.writsRead) then return nil end
  return rec.writs ~= nil and rec.writs[quest] == true
end

-- your other characters of your faction whose writs were read and who haven't done it: { name, class }
function WR.AltsNotDone(quest)
  local out = {}
  local me = ns.Inventory.Get()
  for _, c in ipairs(ns.Inventory.Characters()) do
    local rec = c.record
    if rec ~= me and rec.writsRead and (not me or rec.faction == me.faction) and not (rec.writs and rec.writs[quest]) then
      out[#out + 1] = { name = rec.name or c.key, class = rec.class }
    end
  end
  return out
end

---------------------------------------------------------------------------------------------------------------------
-- Writs
---------------------------------------------------------------------------------------------------------------------
-- how many of an item the writ's quest asks for: yours (read from the quest log), else TOF players', else nil
local function countOf(quest, item)
  local mine = ns.db and ns.db.writCounts and ns.db.writCounts[quest]
  if mine and mine[item] then return mine[item], "mine" end
  local shared = ns.Looted and ns.Looted.Shared()
  local s = shared and shared.writs and shared.writs[quest]
  if s and s[item] then return s[item], "shared" end
  return nil
end

-- a writ item: { item, quest, needs = { { item, count or nil } }, npcs = { npc... }, rep, tier, skill, name } or nil
function WR.Info(item)
  local d = WR.Data()
  local quest = d and d.writs[item]
  if not quest then return nil end
  local e = infoCache[item]
  if e then return e end
  local q = D.Quest(quest) or {}
  local needs = {}
  for _, o in ipairs(q.objectives and q.objectives[3] or {}) do
    if type(o[1]) == "number" and o[1] ~= item then needs[#needs + 1] = { o[1], (countOf(quest, o[1])) } end
  end
  local rep
  for _, r in ipairs(D.Get("quest", quest, "reputationReward") or {}) do rep = rep or r[2] end
  local skill, rank
  local first = needs[1] and needs[1][1]
  for _, rid in ipairs(first and R.For(first) or {}) do
    local rec = R.Get(rid)
    if rec and rec.skill then skill, rank = R.SkillName(rec.skill), rec.rank break end
  end
  e = { item = item, quest = quest, needs = needs, npcs = q.finishedBy and q.finishedBy[1] or {}, rep = rep,
    tier = rep and REP_TIER[rep] or nil, skill = skill, rank = rank, name = q.name }
  infoCache[item] = e
  return e
end

-- every writ item
function WR.All()
  local out = {}
  for item in pairs(WR.Data() and WR.Data().writs or {}) do out[#out + 1] = item end
  return out
end

-- the writ a quest is (for the quest page and turn-ins)
function WR.ForQuest(quest) index(); return questOf[quest] end

-- what the items a writ asks for cost: the cheaper of vendor and AH each, or nil when one has no price or no count
function WR.Cost(e)
  local sum = 0
  for _, n in ipairs(e.needs) do
    local p = R.BuyPrice(n[1])
    if not (p and n[2]) then return nil end
    sum = sum + p * n[2]
  end
  return sum
end

---------------------------------------------------------------------------------------------------------------------
-- Crates
---------------------------------------------------------------------------------------------------------------------
-- a crate kind: { item, name, tier, quality, bundles = { { item, count, cost, have } }, cheapest = bundle } or nil
function WR.Crate(item)
  local d = WR.Data()
  local c = d and d.crates[item]
  if not c then return nil end
  local out = { item = item, name = c[1], tier = c[2], quality = c[3], bundles = {} }
  for _, b in ipairs(c[4]) do
    local each = R.BuyPrice(b[1])
    local x = { item = b[1], count = b[2], cost = each and each * b[2] or nil, have = R.Have(b[1]) }
    out.bundles[#out.bundles + 1] = x
    if x.cost and (not out.cheapest or x.cost < out.cheapest.cost) then out.cheapest = x end
  end
  return out
end

-- every crate kind, Apprentice to Artisan, then by name
function WR.Crates()
  local out = {}
  for item in pairs(WR.Data() and WR.Data().crates or {}) do out[#out + 1] = WR.Crate(item) end
  table.sort(out, function(a, b)
    if a.tier ~= b.tier then return a.tier < b.tier end
    if a.quality ~= b.quality then return a.quality < b.quality end
    return a.name < b.name
  end)
  return out
end

function WR.IsSealed(item) local d = WR.Data() return d ~= nil and d.sealed[item] ~= nil end
function WR.IsCrate(item) local d = WR.Data() return d ~= nil and (d.crates[item] ~= nil or d.waylaid == item) end

-- who takes the Sealed crates: { npc... } from the turn-in quests the database lists for them
function WR.CrateTakers()
  local d = WR.Data()
  local seen, out = {}, {}
  for item in pairs(d and d.sealed or {}) do
    for _, quest in ipairs(D.Get("item", item, "relatedQuests") or {}) do
      local q = D.Quest(quest)
      for _, npc in ipairs(q and q.finishedBy and q.finishedBy[1] or {}) do
        if not seen[npc] then seen[npc] = true; out[#out + 1] = npc end
      end
    end
  end
  table.sort(out)
  return out
end
