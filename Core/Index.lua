-- Search index: every item, NPC, object and quest name, lower-cased, built on first open in slices (Async).
-- Reverse index: what an NPC drops or sells, what an object holds, what a quest rewards; built the first time a
-- page needs it, also in slices. Both live in memory only.
local _, ns = ...

local D = ns.Data
local A = ns.Async
local I = {}
ns.Index = I

local strlower, strfind = string.lower, string.find

I.names = {}        -- kind -> { ids = {}, lower = {}, n = 0 }
I.progress = 0      -- 0..1
I.ready = false

local function skipName(name)
  -- internal or retired entries that only clutter results
  return name:find("^%[") or name:find("^zz") or name:find("DND") or name:find("UNUSED") or name:find("^Deprecated")
end

local function buildNames()
  local total, done = 0, 0
  local lists = {}
  for _, kind in ipairs(D.KINDS) do
    local ids = D.Entity(kind).GetAllIds()
    lists[kind] = ids
    total = total + #ids
  end
  for _, kind in ipairs(D.KINDS) do
    local entity = D.Entity(kind)
    local ids = lists[kind]
    local bucket = { ids = {}, lower = {}, n = 0 }
    I.names[kind] = bucket
    local renamed = kind == "item" and ns.db and ns.db.itemNames or {}   -- Forever's names the game gave (Core/Data.lua)
    for i = 1, #ids do
      local id = ids[i]
      local name = renamed[id] or entity.Get(id, "name")
      if type(name) == "string" and name ~= "" and not skipName(name) then
        local n = bucket.n + 1
        bucket.n = n
        bucket.ids[n] = id
        bucket.lower[n] = strlower(name)
      end
      done = done + 1
      if i % 64 == 0 then
        I.progress = done / total
        local step = math.floor(I.progress * 20)
        if step ~= I.lastStep then
          I.lastStep = step
          ns.Fire("INDEX_PROGRESS")
        end
        A.Check()
      end
    end
  end
  -- Coming soon (Core/Soon.lua): Forever's items the database doesn't have yet
  local bucket = I.names.item
  if bucket and ns.Soon then
    ns.Soon.EachNamed(function(id, name)
      if not D.Get("item", id, "name") and not skipName(name) then
        local n = bucket.n + 1
        bucket.n = n
        bucket.ids[n] = id
        bucket.lower[n] = strlower(name)
      end
    end)
  end
  I.progress = 1
end

-- a name learned after the index was built (an item the game renamed): found by it from now on
function I.AddName(kind, id, name)
  local bucket = I.names[kind]
  if not bucket or type(name) ~= "string" or name == "" then return end
  local n = bucket.n + 1
  bucket.n = n
  bucket.ids[n] = id
  bucket.lower[n] = strlower(name)
end

function I.Build()
  if I.ready or not D.ready then return end
  A.Start("names", buildNames, function()
    I.ready = true
    ns.Fire("INDEX_READY")
  end)
  ns.Fire("INDEX_PROGRESS")
end

---------------------------------------------------------------------------------------------------------------------
-- Search
---------------------------------------------------------------------------------------------------------------------
local MAX_RESULTS = 300
local MAX_WEAK = 400   -- per kind, plain "contains" matches kept before they stop counting toward the list

-- 0 exact, 1 starts with, 2 a word starts with, 3 contains
local function score(name, q, words)
  if name == q then return 0 end
  if strfind(name, q, 1, true) == 1 then return 1 end
  for w = 1, #words do
    local p = strfind(name, words[w], 1, true)
    if not p then return nil end
  end
  local p = strfind(name, q, 1, true)
  if p then
    local before = name:sub(p - 1, p - 1)
    if before == " " or before == "-" or before == "'" or before == "(" then return 2 end
    return 3
  end
  return 3   -- every word is there, not in one piece
end

-- query -> results { {kind, id, score, len}... } best first, counts { kind = n, all = n }
function I.Search(query, filter)
  local counts = { all = 0, item = 0, npc = 0, object = 0, quest = 0 }
  local out = {}
  query = strlower(strtrim(query or ""))
  if query == "" then return out, counts end

  -- "#12345" or a bare number: look the ID up in every kind
  local num = tonumber(query:match("^#?(%d+)$") or "")
  if num then
    for _, kind in ipairs(D.KINDS) do
      if D.Exists(kind, num) then
        counts[kind] = counts[kind] + 1
        counts.all = counts.all + 1
        if filter == "all" or filter == kind then out[#out + 1] = { kind = kind, id = num, score = 0, len = 0 } end
      end
    end
    return out, counts
  end

  if #query < 2 then return out, counts end
  local words = {}
  for w in query:gmatch("%S+") do words[#words + 1] = w end

  for _, kind in ipairs(D.KINDS) do
    local bucket = I.names[kind]
    if bucket then
      local want = (filter == "all" or filter == kind)
      local weak = 0
      local ids, lower = bucket.ids, bucket.lower
      local first = words[1]
      for i = 1, bucket.n do
        local name = lower[i]
        -- one plain find rejects almost every name; only candidates get scored
        local s = strfind(name, first, 1, true) and score(name, query, words)
        if s then
          counts[kind] = counts[kind] + 1
          if want and (s < 3 or weak < MAX_WEAK) then
            if s == 3 then weak = weak + 1 end
            out[#out + 1] = { kind = kind, id = ids[i], score = s, len = #name, name = name }
          end
        end
      end
      counts.all = counts.all + counts[kind]
    end
  end

  table.sort(out, function(a, b)
    if a.score ~= b.score then return a.score < b.score end
    if a.len ~= b.len then return a.len < b.len end
    if a.name ~= b.name then return a.name < b.name end
    return a.id < b.id
  end)
  -- a renamed item can match by both names (I.AddName): its best match only
  local seen, kept = {}, {}
  for _, r in ipairs(out) do
    local key = r.kind .. r.id
    if not seen[key] then seen[key] = true; kept[#kept + 1] = r end
  end
  out = kept
  for i = #out, MAX_RESULTS + 1, -1 do out[i] = nil end
  return out, counts
end

---------------------------------------------------------------------------------------------------------------------
-- Reverse index
---------------------------------------------------------------------------------------------------------------------
I.reverse = nil     -- { npcDrops = {npc = {items}}, npcSells, objectHolds, itemHolds (container = {items}), questRewards }
I.reverseReady = false

local function add(map, key, value)
  local list = map[key]
  if list then list[#list + 1] = value else map[key] = { value } end
end

local REV_FIELDS = { "npcDrops", "objectDrops", "vendors", "questRewards", "itemDrops" }
local function buildReverse()
  local r = { npcDrops = {}, npcSells = {}, objectHolds = {}, questRewards = {}, itemHolds = {} }
  local entity = D.Entity("item")
  local ids = entity.GetAllIds()
  for i = 1, #ids do
    local id = ids[i]
    local v = entity.GetAll(id, REV_FIELDS)
    if v then
      if v[1] then for _, npc in ipairs(v[1]) do add(r.npcDrops, npc, id) end end
      if v[2] then for _, obj in ipairs(v[2]) do add(r.objectHolds, obj, id) end end
      if v[5] then for _, box in ipairs(v[5]) do add(r.itemHolds, box, id) end end
      if v[3] then for _, npc in ipairs(v[3]) do add(r.npcSells, npc, id) end end
      if v[4] then for _, q in ipairs(v[4]) do add(r.questRewards, q, id) end end
    end
    if i % 32 == 0 then
      I.reverseProgress = i / #ids
      A.Check()
    end
  end
  I.reverse = r
end

-- fn runs once the reverse index exists (at once when it does)
function I.WithReverse(fn)
  if I.reverseReady then fn() return end
  I.reverseProgress = I.reverseProgress or 0
  A.Start("reverse", buildReverse, function()
    I.reverseReady = true
    fn()
  end)
end
