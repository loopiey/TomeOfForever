-- Read-only access to the database addon (items, NPCs, objects, quests). Never writes to it or its saved data.
-- Field names come from the database's public schema (contract 4); every read goes through Entity.Get / GetAll.
local addonName, ns = ...

if GetLibQuestieDB then
  ns.LibQuestieDB = GetLibQuestieDB(6, addonName)   -- nil if refused; the database addon tells the player why
else
  ns.LibQuestieDB = _G.LibQuestieDB                 -- a database addon from before 1.1.12
end

local D = {}
ns.Data = D

local CONTRACT = 4
local Q                       -- the database library
local DB = {}                 -- kind -> entity
D.KINDS = { "item", "npc", "object", "quest" }

function D.Init()
  Q = ns.LibQuestieDB
  if not Q or not Q.RequireContract then return false, "TOF's database addon is not loaded." end
  local ok, msg = Q.RequireContract(CONTRACT)
  if not ok then return false, msg end
  DB.item, DB.npc, DB.object, DB.quest = Q.Item, Q.Npc, Q.Object, Q.Quest
  if not (DB.item and DB.npc and DB.object and DB.quest) then return false, "TOF's database addon has no entity tables." end
  D.ready = true
  local meta = C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata
  D.dbVersion = meta(Q.addonName or "QuestieDB", "Version")
  return true
end

function D.Entity(kind) return DB[kind] end

function D.Exists(kind, id)
  local e = DB[kind]
  return e and type(id) == "number" and e.Exists(id) or false
end

function D.Get(kind, id, field)
  local e = DB[kind]
  if not e or type(id) ~= "number" then return nil end
  return e.Get(id, field)
end

-- the game's name for an item it has loaded (the server's, so current: Forever renames items), else nil
local function liveName(id)
  local name = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)
  if type(name) == "string" and name ~= "" and ns.Util.Readable(name) then return name end
end

-- Items: the game's name first, then one it gave before (ns.db.itemNames: where it differs from the database's, kept
-- across sessions), then the database's. Its names are Classic's; the game has Forever's.
function D.Name(kind, id)
  if kind == "item" and type(id) == "number" then
    local name = liveName(id) or (ns.db and ns.db.itemNames and ns.db.itemNames[id]) or D.Get(kind, id, "name")
    if type(name) ~= "string" or name == "" then name = ns.Util.GetItemInfo(id) end
    if type(name) ~= "string" or name == "" then return nil end
    return name
  end
  local name = D.Get(kind, id, "name")
  if type(name) ~= "string" or name == "" then return nil end
  return name
end

-- An item the game loaded: when its name isn't the database's, keep it (search finds it by it from then on)
ns.On("GET_ITEM_INFO_RECEIVED", function(_, id, ok)
  if ok == false or type(id) ~= "number" or not ns.db then return end
  local live = liveName(id)
  if not live then return end
  local old = D.Get("item", id, "name")
  ns.db.itemNames = ns.db.itemNames or {}
  local kept = ns.db.itemNames[id]
  if type(old) == "string" and old ~= "" and live ~= old then
    if kept ~= live then
      ns.db.itemNames[id] = live
      if ns.Index and ns.Index.AddName then ns.Index.AddName("item", id, live) end
    end
  elseif kept then
    ns.db.itemNames[id] = nil   -- the same again (the database caught up)
  end
end)

---------------------------------------------------------------------------------------------------------------------
-- Zones
---------------------------------------------------------------------------------------------------------------------
local zoneNames = {}
local dungeonByArea

-- The database's dungeon list: area (and its alternative areas) -> { name, zone, x, y } (the entrance, when known)
local function dungeonInfo(areaId)
  if not dungeonByArea then
    dungeonByArea = {}
    local zdb = Q and Q.Support and Q.Support.Get and Q.Support.Get("ZoneDB")
    local dungeons = zdb and zdb.private and zdb.private.dungeons
    if type(dungeons) == "table" then
      for id, entry in pairs(dungeons) do
        if type(entry) == "table" and type(entry[1]) == "string" then
          local info = { name = entry[1], zone = entry[3] }
          local loc = type(entry[4]) == "table" and entry[4][1]
          if type(loc) == "table" and type(loc[1]) == "number" then info.zone, info.x, info.y = loc[1], loc[2], loc[3] end
          dungeonByArea[id] = info
          if type(entry[2]) == "table" then
            for _, alt in ipairs(entry[2]) do dungeonByArea[alt] = info end
          end
        end
      end
    end
  end
  return dungeonByArea[areaId]
end
local function dungeonName(areaId)
  local d = dungeonInfo(areaId)
  return d and d.name
end

-- a dungeon's name and entrance: name, zone area, x, y (percent); nil when the area isn't a dungeon
function D.Dungeon(areaId)
  local d = dungeonInfo(areaId)
  if not d then return nil end
  return d.name, d.zone, d.x, d.y
end

-- Zone (AreaTable) IDs to the client's map IDs, for map pins: the database's own tables, decoded once.
-- Spawn coordinates are percentages of that map (the database stores them for Forever already).
local uiMapByArea
local function decodeTable(v)
  if type(v) == "table" then return v end
  if type(v) ~= "string" then return nil end
  local fn = loadstring(v)
  local ok, t = pcall(fn or error)
  return ok and type(t) == "table" and t or nil
end
function D.UiMap(areaId)
  if not uiMapByArea then
    uiMapByArea = {}
    local zdb = Q and Q.Support and Q.Support.Get and Q.Support.Get("ZoneDB")
    local p = zdb and zdb.private
    for k, v in pairs(p and decodeTable(p.areaIdToUiMapId) or {}) do uiMapByArea[k] = v end
    for k, v in pairs(p and decodeTable(p.areaIdToUiMapIdOverride) or {}) do uiMapByArea[k] = v end
  end
  local m = uiMapByArea[areaId]
  return (type(m) == "number" and m > 0) and m or nil
end

function D.ZoneName(areaId)
  if type(areaId) ~= "number" or areaId <= 0 then return nil end
  local name = zoneNames[areaId]
  if name == nil then
    name = (C_Map and C_Map.GetAreaInfo and C_Map.GetAreaInfo(areaId)) or dungeonName(areaId) or false
    if name == "" then name = false end
    zoneNames[areaId] = name
  end
  return name or nil
end

-- spawns {[areaId] = {{x, y}, ...}} -> { {area, name, count, x, y}, ... } most spawns first
-- The wing of a split dungeon an NPC stands in ("Dire Maul East", "Upper Blackrock Spire"; Data/Wings.lua), when
-- area is that dungeon; nil otherwise
-- kind: "object" for objects (chests, the Gordok's caches), else an NPC
function D.WingName(id, area, kind)
  local t = kind == "object" and ns.WING_OBJECTS or ns.WINGS
  local w = id and t and t[id]
  if w and (area == nil or w[1] == area) then return w[2] end
end

-- id, kind: whose spawns (an NPC or object in a split dungeon gets its wing's name)
function D.SpawnZones(spawns, id, kind)
  local out = {}
  if type(spawns) ~= "table" then return out end
  for area, list in pairs(spawns) do
    if type(list) == "table" then
      local count, x, y = 0, nil, nil
      for _, c in ipairs(list) do
        if type(c) == "table" and type(c[1]) == "number" and c[1] >= 0 then
          count = count + 1
          if not x then x, y = c[1], c[2] end
        end
      end
      out[#out + 1] = { area = area, name = D.WingName(id, area, kind) or D.ZoneName(area), count = count, x = x, y = y }
    end
  end
  table.sort(out, function(a, b)
    if a.count ~= b.count then return a.count > b.count end
    return (a.name or "") < (b.name or "")
  end)
  return out
end

---------------------------------------------------------------------------------------------------------------------
-- NPCs
---------------------------------------------------------------------------------------------------------------------
local RANKS = { [1] = "Elite", [2] = "Rare Elite", [3] = "Boss", [4] = "Rare" }

local NPC_FIELDS = { "name", "minLevel", "maxLevel", "rank", "zoneID", "friendlyToFaction", "subName", "npcFlags" }
function D.Npc(id)
  local v = DB.npc and DB.npc.GetAll(id, NPC_FIELDS)
  if not v then return nil end
  return {
    id = id, name = v[1], minLevel = v[2], maxLevel = v[3], rank = v[4], zoneID = v[5],
    friendly = v[6], subName = v[7], flags = v[8],
  }
end

function D.LevelText(minL, maxL, rank)
  local s
  if type(minL) == "number" and minL > 0 then
    s = (type(maxL) == "number" and maxL > minL) and ("Lvl %d-%d"):format(minL, maxL) or ("Lvl %d"):format(minL)
  end
  local r = rank and RANKS[rank]
  if r then s = s and (s .. " " .. r) or r end
  return s
end

function D.IsDungeon(areaId) return type(areaId) == "number" and dungeonName(areaId) ~= nil end

-- "boss", "elite" or "normal", for the drop filter. Rank 3 is a boss. Dungeon bosses are mostly
-- filed as elite, so an elite in a dungeon with a single spawn counts as a boss too (trash comes in packs).
-- Rares that aren't elite are soloable: normal.
local npcClass = {}
function D.NpcClass(id)
  local c = npcClass[id]
  if c then return c end
  local npc = D.Npc(id)
  local rank, zone = npc and npc.rank, npc and npc.zoneID
  if rank == 3 then
    c = "boss"
  elseif rank == 1 or rank == 2 then
    c = "elite"
    local spawns = D.Get("npc", id, "spawns")
    local points, inDungeon = 0, D.IsDungeon(zone)
    if type(spawns) == "table" then
      for area, list in pairs(spawns) do
        if D.IsDungeon(area) then inDungeon = true end
        if type(list) == "table" then points = points + #list end
      end
    end
    if inDungeon and points <= 1 then c = "boss" end
  else
    c = "normal"
  end
  npcClass[id] = c
  return c
end

function D.FactionText(friendly)
  if friendly == "AH" then return "Friendly" end
  if friendly == "A" then return "Alliance" end
  if friendly == "H" then return "Horde" end
  return "Hostile"
end

function D.IsVendor(flags)
  local f = Q and Q.Enum and Q.Enum.npcFlags
  local bit = f and f.VENDOR
  if type(flags) ~= "number" or not bit then return false end
  return math.floor(flags / bit) % 2 == 1
end

-- The main zone of an NPC or object: its zoneID, else the zone with most spawns.
function D.MainZone(kind, id)
  local wid = (kind == "npc" or kind == "object") and id or nil
  local z = D.Get(kind, id, "zoneID")
  if type(z) == "number" and z > 0 and D.ZoneName(z) then return z, D.WingName(wid, z, kind) or D.ZoneName(z) end
  local zones = D.SpawnZones(D.Get(kind, id, "spawns"), wid, kind)
  if zones[1] then return zones[1].area, zones[1].name end
  return nil
end

---------------------------------------------------------------------------------------------------------------------
-- Items
---------------------------------------------------------------------------------------------------------------------
local ITEM_FIELDS = { "npcDrops", "objectDrops", "itemDrops", "startQuest", "questRewards", "vendors", "relatedQuests",
  "teachesSpell", "itemLevel", "requiredLevel", "class", "subClass" }

-- Raids: none is out on Forever yet, so what drops in them is left out everywhere (item pages, the Planner, map
-- pins, tooltips, chat shares). Molten Core, Onyxia's Lair, Blackwing Lair, Zul'Gurub, both Ahn'Qiraj, Naxxramas.
D.RAIDS = { [2717] = true, [2159] = true, [2677] = true, [1977] = true, [3429] = true, [3428] = true, [3456] = true,
  [10040] = true, [10041] = true, [10062] = true, [10063] = true, [10064] = true, [10065] = true, [10066] = true }  -- (and the areas the database gives AQ40's and Naxxramas's wings)

local inRaid = { npc = {}, object = {} }
function D.InRaid(kind, id)
  local seen = inRaid[kind]
  local r = seen and seen[id]
  if r == nil then
    -- its zone, else where it stands: every spawn in a raid
    local z = D.Get(kind, id, "zoneID")
    if type(z) == "number" and z > 0 then
      r = D.RAIDS[z] == true
    else
      local spawns, any = D.Get(kind, id, "spawns"), false
      r = type(spawns) == "table"
      for area in pairs(type(spawns) == "table" and spawns or {}) do
        any = true
        if not D.RAIDS[area] then r = false break end
      end
      r = r and any
    end
    if seen then seen[id] = r end
  end
  return r
end

-- a list without what is in a raid (the same list when nothing is)
local function outsideRaids(list, kind)
  if type(list) ~= "table" then return list end
  local out
  for i, id in ipairs(list) do
    if D.InRaid(kind, id) then
      if not out then out = {}; for k = 1, i - 1 do out[k] = list[k] end end
    elseif out then
      out[#out + 1] = id
    end
  end
  return out or list
end

function D.Item(id)
  local v = DB.item and DB.item.GetAll(id, ITEM_FIELDS)
  local info = { id = id, name = D.Name("item", id) }
  if v then
    info.npcDrops, info.objectDrops, info.itemDrops = outsideRaids(v[1], "npc"), outsideRaids(v[2], "object"), v[3]
    info.startQuest, info.questRewards, info.vendors, info.relatedQuests = v[4], v[5], v[6], v[7]
    info.teachesSpell, info.itemLevel, info.requiredLevel, info.class, info.subClass = v[8], v[9], v[10], v[11], v[12]
    info.known = true
  end
  -- quest rewards the database lacks (Core/Rewards.lua)
  local extra = ns.Rewards and ns.Rewards.QuestsFor(id)
  if extra then
    local list, seen = {}, {}
    for _, q in ipairs(info.questRewards or {}) do list[#list + 1] = q; seen[q] = true end
    for _, q in ipairs(extra) do if not seen[q] then list[#list + 1] = q end end
    info.questRewards = list
  end
  return info
end

-- Drop chance in percent and where it comes from: Wowhead's (carried by the database, quest items only) first, else
-- the CMaNGOS database (Core/Drops.lua). nil when neither knows.
local wowheadRate
function D.DropRate(itemId, npcId)
  local r = wowheadRate(itemId, npcId)
  if r then return r, "Wowhead" end
  r = ns.Drops and ns.Drops.Npc(itemId, npcId)
  if r then return r, ns.Drops.SOURCE end
  return nil
end

-- chance in percent that an object (chest, herb, vein) gives the item, from the CMaNGOS database
function D.ObjectDropRate(itemId, objectId)
  local r = ns.Drops and ns.Drops.Object(itemId, objectId)
  if r then return r, ns.Drops.SOURCE end
  return nil
end

-- chance in percent that opening a container item (clam, lockbox) gives the item, from the CMaNGOS database
function D.ContainerDropRate(itemId, boxId)
  local r = ns.Drops and ns.Drops.Container(itemId, boxId)
  if r then return r, ns.Drops.SOURCE end
  return nil
end

-- The database's drop chances (Wowhead data for quest items), decoded once on first use.
local dropRates
function wowheadRate(itemId, npcId)
  if dropRates == nil then
    dropRates = false
    local mod = Q and Q.Support and Q.Support.Get and Q.Support.Get("QuestieClassicItemDrops")
    local src = mod and mod.wowheadData
    if type(src) == "string" then
      local fn = loadstring(src)
      local ok, t = pcall(fn or error)
      if ok and type(t) == "table" then dropRates = t end
    elseif type(src) == "table" then
      dropRates = src
    end
  end
  local t = dropRates and dropRates[itemId]
  local r = t and t[npcId]
  if type(r) == "number" and r > 0 then return r end
  return nil
end

---------------------------------------------------------------------------------------------------------------------
-- Objects and quests
---------------------------------------------------------------------------------------------------------------------
function D.Object(id)
  if not D.Exists("object", id) then return nil end
  return { id = id, name = D.Name("object", id), zoneID = D.Get("object", id, "zoneID") }
end

local QUEST_FIELDS = { "name", "startedBy", "finishedBy", "requiredLevel", "questLevel", "objectivesText", "objectives",
  "zoneOrSort", "sourceItemId", "requiredSkill" }
function D.Quest(id)
  local v = DB.quest and DB.quest.GetAll(id, QUEST_FIELDS)
  if not v then return nil end
  return {
    id = id, name = v[1], startedBy = v[2], finishedBy = v[3], requiredLevel = v[4], questLevel = v[5],
    objectivesText = v[6], objectives = v[7], zoneOrSort = v[8], sourceItemId = v[9], requiredSkill = v[10],
  }
end

function D.QuestLevelText(q)
  if type(q.questLevel) == "number" and q.questLevel > 0 then return ("Lvl %d"):format(q.questLevel) end
  return nil
end
