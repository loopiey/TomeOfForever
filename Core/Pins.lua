-- What the map shows for a page: pins per map for an item (who drops it, sells it, holds it, the quest that gives
-- it), an NPC, an object or a quest (where it starts, ends, and its objectives). Plain data; Views/Map.lua draws it.
-- Spawns inside a dungeon become one pin at the dungeon's entrance.
local _, ns = ...

local D, R = ns.Data, ns.Recipes
local PN = {}
ns.Pins = PN

-- legend order. Pins are dots in the kind's color (Media/Pins/circle), quest givers a ! or ?. size: pixels at
-- medium. With the "areas" style the dots become soft patches that run together where a mob is common.
PN.TYPES = {
  { key = "drop", label = "Drops it", shape = "circle", color = "red", size = 10 },
  { key = "enemy", label = "Enemy", shape = "circle", color = "red", size = 10 },
  { key = "npc", label = "NPC", shape = "circle", color = "green", size = 10 },
  { key = "vendor", label = "Vendor", shape = "bag", color = "blue", size = 13, fixed = true },
  { key = "object", label = "Object / chest", shape = "circle", color = "teal", size = 10 },
  { key = "herb", label = "Herb", shape = "circle", color = "green", size = 9 },
  { key = "ore", label = "Ore", shape = "circle", color = "orange", size = 9 },
  { key = "quest", label = "Quest giver", shape = "quest", color = "accent", size = 16 },
  { key = "turnin", label = "Turn in", shape = "questEnd", color = "accent", size = 16 },
}
PN.AREA_SIZE = 56

-- settings: style, size and opacity. Small (a 4 px dot) is the default.
PN.SIZES = { small = 0.42, medium = 0.55, large = 0.7 }
PN.OPACITY = { [60] = 0.6, [80] = 0.8, [100] = 1 }
function PN.Style() return (ns.db and ns.db.pinStyle) or "dots" end
function PN.Scale() return PN.SIZES[ns.db and ns.db.pinSize or "small"] or PN.SIZES.small end
function PN.Alpha() return PN.OPACITY[ns.db and ns.db.pinOpacity or 80] or 0.8 end
PN.TYPE = {}
for i, t in ipairs(PN.TYPES) do t.order = i; PN.TYPE[t.key] = t end

PN.MAX_PER_MAP = 600        -- above this, every NPC and object is thinned to its share (none left out)

---------------------------------------------------------------------------------------------------------------------
-- Building
---------------------------------------------------------------------------------------------------------------------
local function newSet(kind, id, title)
  return { kind = kind, id = id, title = title, byMap = {}, entities = {}, count = 0, continents = {} }
end

-- one entity (an NPC or object) of the set: its pins share this record (the tooltip lines). rank orders the drawing
-- (best on top); weight is what one spawn is worth when choosing which map to open: the chance (0-1) for a mob or
-- chest that drops it, 1 for a sure source (a vendor, a quest giver, the NPC itself)
local function entity(set, kind, id, ptype, rank, weight)
  local key = kind .. ":" .. id
  local e = set.entities[key]
  if not e then
    e = { kind = kind, id = id, type = ptype, name = D.Name(kind, id) or ("#" .. id), lines = {}, rank = rank or 0,
      weight = weight or 1 }
    set.entities[key] = e
  else
    if (rank or 0) > e.rank then e.rank = rank end
    if (weight or 1) > e.weight then e.weight = weight or 1 end
  end
  return e
end

-- a drop chance (percent) as a weight; unknown chances count as rare
local function chanceWeight(rate) return rate and math.max(rate / 100, 0.001) or 0.01 end

local function addPin(set, e, uiMap, x, y, dungeon)
  local list = set.byMap[uiMap]
  if not list then list = {}; set.byMap[uiMap] = list end
  list[#list + 1] = { e = e, x = x / 100, y = y / 100, dungeon = dungeon }
  e.here = e.here or {}
  e.here[uiMap] = (e.here[uiMap] or 0) + 1
end

-- every spawn of an entity, as pins; dungeon spawns once, at the entrance
local function addSpawns(set, e)
  if e.placed then return end   -- an NPC can be here for two reasons (sells it and gives its quest): pins once
  e.placed = true
  local spawns = D.Get(e.kind, e.id, "spawns")
  if type(spawns) ~= "table" then return end
  for area, coords in pairs(spawns) do
    local dname, dzone, dx, dy = D.Dungeon(area)
    if dname and (e.kind == "npc" or e.kind == "object") then dname = D.WingName(e.id, area, e.kind) or dname end   -- "Dire Maul East"
    if dname then
      local m = dx and D.UiMap(dzone)
      if m then addPin(set, e, m, dx, dy, dname) end
    elseif type(coords) == "table" then
      local m = D.UiMap(area)
      if m then
        for _, c in ipairs(coords) do
          if type(c) == "table" and type(c[1]) == "number" and type(c[2]) == "number" and c[1] >= 0 and c[2] >= 0 then
            addPin(set, e, m, c[1], c[2])
          end
        end
      end
    end
  end
end

local function npcType(id, hostileType)
  local npc = D.Npc(id)
  if npc and D.IsVendor(npc.flags) then return "vendor" end
  if npc and npc.friendly then return "npc" end
  return hostileType or "enemy"
end

local function pct(r)
  return ns.Pages and ns.Pages.Pct and ns.Pages.Pct(r) or (r and ("%.1f%%"):format(r))
end

-- Too many pins on one map: each entity keeps its share of the limit (at least one), spread over its spawns, so
-- every mob that drops the item still shows. (Cutting by drop chance hid whole mobs.)
local function thin(list)
  local total = #list
  if total <= PN.MAX_PER_MAP then return list end
  local by, order = {}, {}
  for _, p in ipairs(list) do
    local l = by[p.e]
    if not l then l = {}; by[p.e] = l; order[#order + 1] = p.e end
    l[#l + 1] = p
  end
  local out = {}
  for _, e in ipairs(order) do
    local l = by[e]
    local keep = math.max(1, math.floor(#l * PN.MAX_PER_MAP / total))
    local step = #l / keep
    for k = 0, keep - 1 do out[#out + 1] = l[math.floor(k * step) + 1] end
  end
  return out
end

PN.Thin = thin

-- The bigger maps a zone lies on (its continent, the world map) and the zone's rectangle on each, from the client
-- (C_Map.GetMapRectOnMap), so the pins show on Kalimdor, the Eastern Kingdoms and Azeroth too. Cached per zone.
local CONTINENT = Enum and Enum.UIMapType and Enum.UIMapType.Continent or 2
local WORLD = Enum and Enum.UIMapType and Enum.UIMapType.World or 1
local rects = {}
local function biggerMaps(m)
  local list = rects[m]
  if list then return list end
  list = {}
  local getInfo = C_Map and C_Map.GetMapInfo
  local info = getInfo and getInfo(m)
  if info and info.mapType ~= CONTINENT and info.mapType ~= WORLD and C_Map.GetMapRectOnMap then
    local parent, hops = info.parentMapID, 0
    while parent and parent > 0 and hops < 6 do
      local p = getInfo(parent)
      if not p then break end
      if p.mapType == CONTINENT or p.mapType == WORLD then
        local x0, x1, y0, y1 = C_Map.GetMapRectOnMap(m, parent)
        if x0 and x1 and y0 and y1 and x1 > x0 and y1 > y0 then
          list[#list + 1] = { map = parent, x0 = x0, x1 = x1, y0 = y0, y1 = y1 }
        end
      end
      parent, hops = p.parentMapID, hops + 1
    end
  end
  rects[m] = list
  return list
end
PN.BiggerMaps = biggerMaps

-- every zone's pins again on its continent and the world map
local function addContinents(set)
  local zoneMaps, isZone = {}, {}
  for m in pairs(set.byMap) do zoneMaps[#zoneMaps + 1] = m; isZone[m] = true end
  table.sort(zoneMaps)
  for _, m in ipairs(zoneMaps) do
    for _, r in ipairs(biggerMaps(m)) do
      if not isZone[r.map] then set.continents[r.map] = true end   -- a big map with pins of its own counts as a zone
      local list = set.byMap[r.map]
      if not list then list = {}; set.byMap[r.map] = list end
      local w, h = r.x1 - r.x0, r.y1 - r.y0
      for _, p in ipairs(set.byMap[m]) do
        if not p.zone then
          list[#list + 1] = { e = p.e, x = r.x0 + p.x * w, y = r.y0 + p.y * h, dungeon = p.dungeon, zone = m, zx = p.x, zy = p.y }
          p.e.here[r.map] = (p.e.here[r.map] or 0) + 1
        end
      end
    end
  end
end

-- best drop chance drawn last (on top); then count the pins and their kinds (zone maps only: a continent repeats them)
local function finish(set)
  addContinents(set)
  for m, list in pairs(set.byMap) do
    list = thin(list)
    set.byMap[m] = list
    table.sort(list, function(a, b)
      if a.e.rank ~= b.e.rank then return a.e.rank < b.e.rank end
      if a.e.id ~= b.e.id then return a.e.id < b.e.id end
      return a.x < b.x
    end)
    if not set.continents[m] then set.count = set.count + #list end
  end
  set.types = {}
  for m, list in pairs(set.byMap) do
    if not set.continents[m] then
      for _, p in ipairs(list) do set.types[p.e.type] = (set.types[p.e.type] or 0) + 1 end
    end
  end
  set.zones = PN.Zones(set)
  return set
end

-- Zone maps with pins of the kinds shown (shown(type) -> bool; nil: all), best first: { uiMap, count, score }.
-- score adds up what each spawn is worth (its drop chance, or 1 for a sure source), so the zone with the most
-- chances to get it wins, not the one you stand in.
function PN.Zones(set, shown)
  local zones = {}
  for m, list in pairs(set.byMap) do
    if not set.continents[m] then
      local count, score = 0, 0
      for _, p in ipairs(list) do
        if not shown or shown(p.e.type) then count, score = count + 1, score + (p.e.weight or 1) end
      end
      if count > 0 then zones[#zones + 1] = { uiMap = m, count = count, score = score } end
    end
  end
  table.sort(zones, function(a, b)
    if a.score ~= b.score then return a.score > b.score end
    if a.count ~= b.count then return a.count > b.count end
    return a.uiMap < b.uiMap
  end)
  return zones
end

-- how many pins of the kinds shown are on a map
function PN.CountOn(set, m, shown)
  local n = 0
  for _, p in ipairs(set.byMap[m] or {}) do
    if not shown or shown(p.e.type) then n = n + 1 end
  end
  return n
end

local function itemSet(id)
  local info = D.Item(id)
  local name = D.Name("item", id) or ("#" .. id)
  local set = newSet("item", id, name)
  for _, npc in ipairs(info.npcDrops or {}) do
    local rate = D.DropRate(id, npc)
    local e = entity(set, "npc", npc, "drop", rate or 0, chanceWeight(rate))
    e.lines[#e.lines + 1] = "Drops " .. name .. (rate and (" · " .. pct(rate)) or "")
    addSpawns(set, e)
  end
  local price = R.Money and R.Money(R.VendorPrice(id))
  for _, npc in ipairs(info.vendors or {}) do
    local e = entity(set, "npc", npc, "vendor", 100)
    e.lines[#e.lines + 1] = "Sells " .. name .. (price and (" · " .. price) or "")
    addSpawns(set, e)
  end
  local gather = R.Gather and R.Gather(id)
  local otype = (gather == "herb" and "herb") or (gather == "ore" and "ore") or "object"
  for _, obj in ipairs(info.objectDrops or {}) do
    local rate = D.ObjectDropRate(id, obj)
    local e = entity(set, "object", obj, otype, rate or 50, rate and chanceWeight(rate) or 1)
    e.lines[#e.lines + 1] = (otype == "object" and "Holds " or "Gives ") .. name .. (rate and (" · " .. pct(rate)) or "")
    addSpawns(set, e)
  end
  for _, q in ipairs(info.questRewards or {}) do
    local quest = D.Quest(q)
    local sb = quest and quest.startedBy or {}
    for i, kind in ipairs({ "npc", "object" }) do
      for _, sid in ipairs(sb[i] or {}) do
        local e = entity(set, kind, sid, "quest", 100)
        e.lines[#e.lines + 1] = "Starts " .. (quest.name or "a quest") .. ", which rewards " .. name
        addSpawns(set, e)
      end
    end
  end
  return finish(set)
end

local function npcSet(id)
  local set = newSet("npc", id, D.Name("npc", id) or ("#" .. id))
  local e = entity(set, "npc", id, npcType(id), 1)
  addSpawns(set, e)
  return finish(set)
end

local function objectSet(id)
  local set = newSet("object", id, D.Name("object", id) or ("#" .. id))
  local e = entity(set, "object", id, "object", 1)
  addSpawns(set, e)
  return finish(set)
end

local function questSet(id)
  local q = D.Quest(id)
  if not q then return nil end
  local set = newSet("quest", id, q.name or ("Quest #" .. id))
  local sb, fb = q.startedBy or {}, q.finishedBy or {}
  for i, kind in ipairs({ "npc", "object" }) do
    for _, sid in ipairs(sb[i] or {}) do
      local e = entity(set, kind, sid, "quest", 100)
      e.lines[#e.lines + 1] = "Starts the quest"
      addSpawns(set, e)
    end
    for _, fid in ipairs(fb[i] or {}) do
      local e = entity(set, kind, fid, "turnin", 100)
      e.lines[#e.lines + 1] = "Ends the quest"
      addSpawns(set, e)
    end
  end
  local obj = q.objectives or {}
  for _, o in ipairs(obj[1] or {}) do
    local e = entity(set, "npc", o[1], npcType(o[1]), 60)
    e.lines[#e.lines + 1] = "Objective" .. (o[3] and (": x" .. o[3]) or "")
    addSpawns(set, e)
  end
  for _, o in ipairs(obj[2] or {}) do
    local e = entity(set, "object", o[1], "object", 60)
    e.lines[#e.lines + 1] = "Objective" .. (o[3] and (": use x" .. o[3]) or "")
    addSpawns(set, e)
  end
  for _, o in ipairs(obj[3] or {}) do   -- items to collect: where they drop
    local item = D.Item(o[1])
    local iname = D.Name("item", o[1]) or "the item"
    for _, npc in ipairs(item.npcDrops or {}) do
      local rate = D.DropRate(o[1], npc)
      local e = entity(set, "npc", npc, "drop", rate or 0, chanceWeight(rate))
      e.lines[#e.lines + 1] = "Drops " .. iname .. (rate and (" · " .. pct(rate)) or "")
      addSpawns(set, e)
    end
    for _, ob in ipairs(item.objectDrops or {}) do
      local e = entity(set, "object", ob, "object", 50)
      e.lines[#e.lines + 1] = "Holds " .. iname
      addSpawns(set, e)
    end
  end
  return finish(set)
end

local BUILD = { item = itemSet, npc = npcSet, object = objectSet, quest = questSet }

-- pins for a page: { kind, id, title, byMap = { [uiMap] = { {e, x, y, dungeon} } }, zones = { {uiMap, count} },
-- types = { [type] = count }, count }, or nil when the page has nothing to place
function PN.Build(kind, id)
  local f = BUILD[kind]
  local set = f and f(id)
  if not set or set.count == 0 then return nil end
  return set
end
