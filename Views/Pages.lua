-- What a page shows, as plain data: a header and a list of rows (sections, entries, notes).
-- Views/Detail.lua draws it. Rows that need the reverse index set page.pending; Detail rebuilds when it is ready.
local _, ns = ...

local D, U, I, R = ns.Data, ns.Util, ns.Index, ns.Recipes
local P = {}
ns.Pages = P

local function section(rows, text, count, hint)
  rows[#rows + 1] = { type = "section", text = text, count = count, hint = hint }
end
-- tone: nil (plain), "good" (green, with a check) or "warn" (gold)
local function note(rows, text, tone)
  rows[#rows + 1] = { type = "note", text = text, tone = tone }
end

-- The drop filter on item pages, kept for the account: "all", "normal", "elite" or "boss"
P.DROP_CLASSES = { { key = "normal", label = "Normal" }, { key = "elite", label = "Elite" }, { key = "boss", label = "Boss" } }
function P.DropFilter() return (ns.db and ns.db.dropFilter) or "all" end
function P.SetDropFilter(v) if ns.db then ns.db.dropFilter = v end end

local function pct(r)
  if not r then return nil end
  if r >= 10 then return ("%d%%"):format(math.floor(r + 0.5)) end
  if r >= 1 then return (("%.1f%%"):format(r):gsub("%.0%%", "%%")) end
  if r >= 0.1 then return ("%.2f%%"):format(r) end
  return "<0.1%"
end
P.Pct = pct

-- where a drop chance comes from, for the row's tooltip
local SOURCE_TIP = { Wowhead = "Source: Wowhead", CMaNGOS = "Source: CMaNGOS", DB = "Source: TOF's database",
  mine = "Source: your openings", guild = "Source: guild openings", both = "Source: your and guild openings" }
local function withRate(e, rate, source)
  if e and rate then e.num = pct(rate); e.tip = SOURCE_TIP[source] end
  return e
end

---------------------------------------------------------------------------------------------------------------------
-- Entry rows
---------------------------------------------------------------------------------------------------------------------
-- Professions' icons, by skill line and by the word a trainer's title uses ("First Aid Trainer", "Expert Tailor")
local function gameIcon(name) return "Interface\\Icons\\" .. name end
local SKILL_ICON = {
  [129] = gameIcon("Spell_Holy_SealOfSacrifice"), [171] = gameIcon("Trade_Alchemy"),
  [164] = gameIcon("Trade_BlackSmithing"), [185] = gameIcon("INV_Misc_Food_15"), [333] = gameIcon("Trade_Engraving"),
  [202] = gameIcon("Trade_Engineering"), [356] = gameIcon("Trade_Fishing"), [182] = gameIcon("Trade_Herbalism"),
  [165] = gameIcon("Trade_LeatherWorking"), [186] = gameIcon("Trade_Mining"), [393] = gameIcon("INV_Misc_Pelt_Wolf_01"),
  [197] = gameIcon("Trade_Tailoring"),
}
local TRAINER_WORDS = {
  { "First Aid", 129 }, { "Alchem", 171 }, { "Blacksmith", 164 }, { "Cook", 185 }, { "Chef", 185 }, { "Enchant", 333 },
  { "Engineer", 202 }, { "Fish", 356 }, { "Herbalis", 182 }, { "Leatherwork", 165 }, { "Min", 186 },
  { "Skinn", 393 }, { "Tailor", 197 },
}
function P.SkillIcon(skill) return skill and SKILL_ICON[skill] end
P.HERB_ICON, P.ORE_ICON = SKILL_ICON[182], SKILL_ICON[186]

-- a trainer's profession icon, from its title; nil for anyone else (vendors keep their bag)
local function trainerIcon(subName)
  if type(subName) ~= "string" or subName == "" then return nil end
  if not (subName:find("Trainer") or subName:find("^Journeyman") or subName:find("^Expert")
    or subName:find("^Artisan") or subName:find("^Master")) then return nil end
  for _, w in ipairs(TRAINER_WORDS) do
    if subName:find(w[1]) then return SKILL_ICON[w[2]] end
  end
end

-- what an NPC's icon shows (Kit.ShapeFor): vendor, a trainer's profession, friendly, boss or elite
-- (Data.NpcClass), rare
function P.NpcShape(id, npc)
  npc = npc or D.Npc(id)
  if not npc then return nil end
  return { vendor = D.IsVendor(npc.flags), friendly = npc.friendly ~= nil, class = D.NpcClass(id),
    rare = npc.rank == 2 or npc.rank == 4, icon = trainerIcon(npc.subName) }
end

-- Alliance and Horde tags in their colors, with their banner
local FACTION_TAG = {
  Alliance = { color = "blue", icon = gameIcon("INV_BannerPVP_02") },
  Horde = { color = "red", icon = gameIcon("INV_BannerPVP_01") },
}
-- a tag's color and icon: Alliance and Horde in theirs; nil for other tags
function P.TagStyle(tag)
  local f = tag and FACTION_TAG[tag]
  if f then return ns.Theme.C[f.color], f.icon end
end

local function npcEntry(id, tag, num)
  local npc = D.Npc(id)
  if not npc or not npc.name then return nil end
  local _, zone = D.MainZone("npc", id)
  local bits = {}
  if npc.subName and npc.subName ~= "" then bits[#bits + 1] = "<" .. npc.subName .. ">" end
  bits[#bits + 1] = D.LevelText(npc.minLevel, npc.maxLevel, npc.rank)
  bits[#bits + 1] = zone
  return {
    type = "entry", kind = "npc", id = id, name = npc.name, detail = table.concat(bits, " · "),
    tag = tag or D.FactionText(npc.friendly), num = num,
    shapeData = P.NpcShape(id, npc),
  }
end

-- In "Sold by": who and where, the faction that can shop there, and the price. No level or Vendor tag: the
-- section already says it.
local VENDOR_FACTION = { A = "Alliance", H = "Horde", AH = "Both" }
local function vendorEntry(id, price)
  local npc = D.Npc(id)
  if not npc or not npc.name then return nil end
  local _, zone = D.MainZone("npc", id)
  local bits = {}
  if npc.subName and npc.subName ~= "" then bits[#bits + 1] = npc.subName end
  bits[#bits + 1] = zone
  return {
    type = "entry", kind = "npc", id = id, name = npc.name, detail = table.concat(bits, " · "),
    tag = VENDOR_FACTION[npc.friendly] or "Hostile", num = price,
    shapeData = { vendor = true, friendly = npc.friendly ~= nil },
  }
end

-- In "Dropped by": level and zone (what matters for farming), Boss / Elite / Rare as the tag, the chance.
local CLASS_TAG = { boss = "Boss", elite = "Elite" }
local function dropEntry(id, num)
  local npc = D.Npc(id)
  if not npc or not npc.name then return nil end
  local _, zone = D.MainZone("npc", id)
  local bits = {}
  local lvl = D.LevelText(npc.minLevel, npc.maxLevel)
  if lvl then bits[#bits + 1] = lvl end
  bits[#bits + 1] = zone
  local tag = CLASS_TAG[D.NpcClass(id)] or (npc.rank == 4 and "Rare") or nil
  return {
    type = "entry", kind = "npc", id = id, name = npc.name, detail = table.concat(bits, " · "),
    tag = tag, tagGold = tag == "Boss", num = num,
    shapeData = P.NpcShape(id, npc),
  }
end

local function objectEntry(id, tag, num)
  local name = D.Name("object", id)
  if not name then return nil end
  local zones = D.SpawnZones(D.Get("object", id, "spawns"), id, "object")
  local detail
  if zones[1] then
    detail = zones[1].name or "?"
    if #zones > 1 then detail = detail .. (" +%d zones"):format(#zones - 1) end
  end
  local icon = (tag == "Herb" and P.HERB_ICON) or (tag == "Ore" and P.ORE_ICON) or nil
  return { type = "entry", kind = "object", id = id, name = name, detail = detail, tag = tag or "Object", num = num, icon = icon }
end

local function questEntry(id, tag, num)
  local q = D.Quest(id)
  if not q or not q.name then return nil end
  local bits = { D.QuestLevelText(q) }
  if type(q.zoneOrSort) == "number" and q.zoneOrSort > 0 then bits[#bits + 1] = D.ZoneName(q.zoneOrSort) end
  return { type = "entry", kind = "quest", id = id, name = q.name, detail = table.concat(bits, " · "), tag = tag or "Quest", num = num }
end

function P.ItemEntry(id, tag, num)
  local name = R.ItemName(id)
  if not name then return nil end
  local _, itemType, subType = U.GetItemInfoInstant(id)
  local detail = subType and subType ~= itemType and (itemType .. " · " .. subType) or itemType
  return { type = "entry", kind = "item", id = id, name = name, detail = detail, tag = tag, num = num }
end
local itemEntry = P.ItemEntry
-- a drop count from kills: "3 of 40 · 7.5%"; under ns.Looted.RATE_KILLS kills no percent ("1 of 1 kill"): too few
local function killRate(n, kills)
  local plural = kills == 1 and "" or "s"
  if n > kills then   -- more than one a kill (two of a token): no percent either
    local text = ("%d from %d kill%s"):format(n, kills, plural)
    return kills < ns.Looted.RATE_KILLS and U.Color(ns.Theme.C.dim.hex, text) or text
  end
  if kills < ns.Looted.RATE_KILLS then
    return U.Color(ns.Theme.C.dim.hex, ("%d of %d kill%s"):format(n, kills, plural))
  end
  return ("%d of %d · %s"):format(n, kills, pct(n / kills * 100))
end
-- the same for items TOF's data has no name for (Forever's new raid loot): the client's name once it has loaded
local function anyItemEntry(id, tag, num)
  return P.ItemEntry(id, tag, num)
    or { type = "entry", kind = "item", id = id, name = "Item #" .. id, liveName = true, tag = tag, num = num }
end

local function addAll(rows, ids, make, tag)
  local n = 0
  for _, id in ipairs(ids or {}) do
    local e = make(id, tag)
    if e then rows[#rows + 1] = e; n = n + 1 end
  end
  return n
end

local function addSection(rows, title, ids, make, tag, hint)
  if not ids or #ids == 0 then return 0 end
  local at = #rows + 1
  section(rows, title, nil, hint)
  local n = addAll(rows, ids, make, tag)
  if n == 0 then table.remove(rows, at) else rows[at].count = n end
  return n
end

local function zoneRows(rows, spawns, id, kind)
  local zones = D.SpawnZones(spawns, id, kind)
  if #zones == 0 then return end
  section(rows, "Where", #zones)
  for _, z in ipairs(zones) do
    local c = U.Coords(z.x, z.y)
    rows[#rows + 1] = {
      type = "entry", kind = "zone", id = z.area, name = z.name or ("Zone " .. z.area),
      icon = D.IsDungeon(z.area) and ns.ICONS.dungeon or ns.ICONS.map,
      detail = c and ("first spot " .. c) or nil,
      tag = nil, num = z.count > 0 and (z.count == 1 and "1 spot" or (z.count .. " spots")) or nil,
    }
  end
end

---------------------------------------------------------------------------------------------------------------------
-- Pages
---------------------------------------------------------------------------------------------------------------------
---------------------------------------------------------------------------------------------------------------------
-- Craft tree rows
---------------------------------------------------------------------------------------------------------------------
local function has(t) return type(t) == "table" and #t > 0 end

-- Every way to get an item, as tags: { {text, gold}, ... }. Professions are gold. The order puts the real
-- source first: the gathering skill, then crafting when that is how you make it (or when the tree breaks it
-- down here), else drops, vendors and the rest before the craft (an essence drops; its transmute comes second).
function P.SourceTags(itemID, node)
  local info = D.Item(itemID)
  local gather = R.Gather(itemID)
  local tags, seen = {}, {}
  local function add(text, gold)
    if text and not seen[text] then seen[text] = true; tags[#tags + 1] = { text = text, gold = gold } end
  end
  local function crafts()
    for _, rid in ipairs(R.For(itemID) or {}) do add(R.SkillName(R.Get(rid).skill) or "Crafted", true) end
  end
  local function natural()
    if has(info.npcDrops) then add("Drop") end
    if has(info.vendors) then add("Vendor") end
    if has(info.objectDrops) and gather ~= "herb" and gather ~= "ore" then add("Object") end
    if has(info.itemDrops) then add("Container") end
    if has(info.questRewards) then add("Quest") end
  end
  if gather then add(R.GATHER_SKILL[gather], true) end
  if (node and node.open and node.recipe) or not R.CraftIsSecondary(itemID) then
    crafts(); natural()
  else
    natural(); crafts()
  end
  if #tags == 0 then add(info.known and "Unknown" or "New in Forever") end
  return tags
end

-- The first tag only, where one fits (kept for callers that show one)
function P.SourceTag(itemID, node)
  local t = P.SourceTags(itemID, node)[1]
  return t.text, t.gold
end

-- "Recipe", "Pattern", "Plans", "Schematic", "Formula", "Manual" or "Design": the word the item's name starts with
local RECIPE_WORDS = { Recipe = true, Pattern = true, Plans = true, Schematic = true, Formula = true, Manual = true, Design = true }
function P.RecipeWord(itemID)
  local word = (R.ItemName(itemID) or ""):match("^(%a+):")
  return RECIPE_WORDS[word] and word or "Recipe"
end

local function treeRows(rows, node)
  for _, child in ipairs(node.children) do
    rows[#rows + 1] = {
      type = "tree", node = child, id = child.item, kind = "item", depth = child.depth,
      name = R.ItemName(child.item) or ("#" .. child.item), tags = P.SourceTags(child.item, child),
    }
    if child.open then treeRows(rows, child) end
  end
end

-- what buying costs: every top-level reagent, only what you lack, and what the item sells for
function P.Totals(root)
  local t = { all = 0, lack = 0, missing = 0, priced = 0 }
  for _, c in ipairs(root.children) do
    local price = R.BuyPrice(c.item)
    if price then
      t.all = t.all + price * c.need
      t.lack = t.lack + price * c.lack
      t.priced = t.priced + 1
    else
      t.missing = t.missing + 1
    end
  end
  t.sells = R.AuctionPrice(root.item)
  t.sellsWhere = t.sells and "AH"
  if not t.sells then
    t.sells = R.SellPrice(root.item)
    t.sellsWhere = t.sells and "vendor"
  end
  return t
end

local function cooldownText(sec)
  if sec >= 86400 then
    local d = sec / 86400
    return (d >= 3.5 and ("%d days"):format(math.floor(d + 0.5))) or ("%.1f days"):format(d)
  end
  if sec >= 3600 then return ("%d h"):format(math.floor(sec / 3600 + 0.5)) end
  return ("%d min"):format(math.floor(sec / 60 + 0.5))
end

local function clientName(id)
  local name = U.GetItemInfo(id)
  return type(name) == "string" and name or nil
end


---------------------------------------------------------------------------------------------------------------------
-- Crafters (Core/Crafting.lua): a crafter as a row, the item page's section, the Crafters tab
---------------------------------------------------------------------------------------------------------------------
local function dim(text) return U.Color(ns.Theme.C.dim.hex, text) end

local function leftText(sec)
  if sec >= 3600 then return ("%d h"):format(math.floor(sec / 3600 + 0.5)) end
  return ("%d min"):format(math.max(1, math.floor(sec / 60 + 0.5)))
end

-- a cooldown recipe's state: "Mooncloth ready", "Mooncloth in 3 h"
local function cooldownBits(c, only)
  local bits = {}
  for rid, at in pairs(c.cd or {}) do
    if not only or rid == only then
      local rec = R.Get(rid)
      local name = rec and ((rec.out and R.ItemName(rec.out[1])) or rec.name) or ("recipe " .. rid)
      local left = at - time()
      bits[#bits + 1] = left <= 0 and (name .. " ready") or (name .. " in " .. leftText(left))
    end
  end
  table.sort(bits)
  return bits
end

-- name, professions, fee, cooldowns, note; Online (green) or when last heard; click: whisper
function P.CrafterRow(c, rid)
  local C = ns.Theme.C
  local bits, profs = {}, {}
  for skill, rank in pairs(c.profs or {}) do profs[#profs + 1] = (R.SkillName(skill) or "?") .. " " .. rank end
  table.sort(profs)
  if #profs > 0 then bits[#bits + 1] = table.concat(profs, ", ") end
  bits[#bits + 1] = c.fee and ("fee " .. R.Money(c.fee)) or "no fee set"
  for _, b in ipairs(cooldownBits(c, rid)) do bits[#bits + 1] = b end
  if c.note then bits[#bits + 1] = "\"" .. c.note .. "\"" end
  local online = ns.Crafting.Online(c)
  return { type = "entry", kind = "info", id = 0, name = c.name, icon = ns.ICONS.crafters,
    detail = table.concat(bits, " · "),
    tag = online and "Online" or (ns.Inventory.Ago(c.seen) or ""):gsub(" ago", ""),
    tagColor = online and { C.green[1], C.green[2], C.green[3] } or nil,
    onClick = function() ns.Crafting.Whisper(c.whisper) end }
end

local function feeRow(e, withItem)
  local rec = e.who and ns.Inventory.Get(e.who)
  local bits = { "to " .. (e.crafter or "?") }
  if rec and rec.name then bits[#bits + 1] = "paid by " .. rec.name end
  local row = withItem and e.item and P.ItemEntry(e.item) or nil
  if row then
    row.detail, row.num, row.tag = table.concat(bits, " · "), R.Money(e.fee), date("%d %b", e.at)
    return row
  end
  return { type = "entry", kind = "info", id = 0, name = R.Money(e.fee) .. " " .. table.concat(bits, " · "),
    detail = date("%d %b %H:%M", e.at), icon = ns.ICONS.crafters }
end
P.FeeRow = feeRow

-- on a crafted item's page: who can make it, asking and requests, what you paid before
local function crafterRows(rows, id, rid)
  local CR = ns.Crafting
  if not CR then return end
  local list = CR.CraftersFor(rid)
  section(rows, "Crafters", #list, "TOF players who said they make it · click one to whisper")
  for _, c in ipairs(list) do rows[#rows + 1] = P.CrafterRow(c, rid) end
  local reach = CR.Reach()
  if #reach == 0 then
    note(rows, CR.Network() == "off" and "The crafter network is off (Crafters tab)."
      or "Not in a guild: the crafter network goes through your guild.")
  else
    local where = "your guild"
    local name = R.ItemName(id) or "it"
    rows[#rows + 1] = { type = "entry", kind = "info", id = 0, name = "Ask who can craft it", icon = ns.ICONS.search,
      detail = dim("asks " .. where .. " · listed crafters who know it answer"),
      onClick = function()
        if CR.Ask(rid) then ns.Print(("asked %s who can craft %s."):format(where, name)) end
      end }
    local my = CR.MyRequest(rid)
    if my then
      rows[#rows + 1] = { type = "entry", kind = "info", id = 0, name = "Your request is open", icon = ns.ICONS.bell,
        detail = dim("posted " .. (ns.Inventory.Ago(my.at) or "now") .. (my.fee and my.fee > 0 and (" · fee " .. R.Money(my.fee)) or "")
          .. " · click to take it back"),
        onClick = function() CR.CancelRequest(rid) end }
    else
      local g = ns.Goals.Find("item", id)
      local fee = g and g.fee
      rows[#rows + 1] = { type = "entry", kind = "info", id = 0, name = "Post a request", icon = ns.ICONS.bell,
        detail = dim("listed crafters who know it see it for 2 hours" .. (fee and (" · fee " .. R.Money(fee)) or "")),
        onClick = function()
          if CR.Request(rid, fee) then ns.Print(("request for %s posted to %s."):format(name, where)) end
        end }
    end
  end
  local paid = CR.Fees(id)
  if #paid > 0 then
    section(rows, "Fees you paid", #paid)
    for i = 1, math.min(#paid, 5) do rows[#rows + 1] = feeRow(paid[i], false) end
  end
end

-- state: { open = { [nodeKey] = bool }, recipe = recipeID? } kept by the view for this page
local function craftRows(page, rows, id, state)
  local rid = state.recipe or R.Pick(id)
  if not rid then return false end
  local rec = R.Get(rid)
  page.recipe = rid
  local skill = R.SkillName(rec.skill) or "?"
  page.craftLine = rec.rank and (skill .. " " .. rec.rank) or skill

  local function expand(node, parent)
    local o = state.open[node.key]
    if o ~= nil then return o end
    return R.ExpandByDefault(parent.skill, node.recipe)
  end
  local function showCovered(node) return state.open[node.key] == true end
  local root = R.Tree(id, 1, expand, rid, nil, showCovered)
  page.tree = root

  section(rows, "Crafted from", nil, "click a reagent to open it · the arrow opens its own recipe")
  rows[#rows + 1] = { type = "treehead" }
  treeRows(rows, root)
  page.totals = P.Totals(root)
  if rec.out[2] > 1 then note(rows, ("One craft makes %d."):format(rec.out[2])) end
  if rec.live then note(rows, "Source: your profession window") end

  -- a machine it needs (Forever's camp workstations), and a crafter's fee set in Add to Planner: in the totals
  local t = page.totals
  local machine = R.Machine(rid)
  if machine then
    local price = R.BuyPrice(machine)
    t.machine = machine
    if price then
      t.all = t.all + price
      if R.Have(machine) < 1 then t.lack = t.lack + price end
    else
      t.missing = t.missing + 1
    end
  end
  local goal = ns.Goals.Find("item", id)
  if goal and goal.fee then
    t.fee = goal.fee
    t.all, t.lack = t.all + goal.fee, t.lack + goal.fee
  end

  -- the recipe itself: who teaches it, whether you know it
  section(rows, "Recipe", nil, (rec.name or "") .. " · spell " .. rid)
  local bits = { skill }
  if rec.rank then bits[#bits + 1] = "learn at " .. rec.rank end
  if rec.yellow and rec.grey then bits[#bits + 1] = ("skill-ups until %d (yellow %d)"):format(rec.grey, rec.yellow) end
  if rec.cd then bits[#bits + 1] = "cooldown " .. cooldownText(rec.cd) end
  note(rows, table.concat(bits, " · "))
  if R.Known(rid) then
    note(rows, "You know this recipe.", "good")
    page.known = true
  elseif R.Scanned(rec.skill) then
    note(rows, "You don't know this recipe yet.", "warn")
  else
    note(rows, "Open your " .. skill .. " window once, and TOF remembers which recipes you know.")
  end
  for _, pat in ipairs(rec.teach or {}) do
    local e = P.ItemEntry(pat, P.RecipeWord(pat))
    if e then rows[#rows + 1] = e end
  end
  -- the machine it needs: asked from 125 up (the first machines, a Tanning Rack, are learned there), below only when
  -- you or the game said so. Picked: the machine under it, with its own reagents behind the arrow.
  local mids = R.MachineFor(rec.skill)
  local isMachine = R.IsMachine(id)
  if mids and not isMachine and ((rec.rank or 0) >= 125 or R.MachineState(rid) ~= "unknown") then
    local options = { { key = "none", label = "None" } }
    for _, m in ipairs(mids) do options[#options + 1] = { key = tostring(m), label = R.MACHINE_NAMES[m] } end
    options[#options + 1] = { key = "unknown", label = "Not known" }
    rows[#rows + 1] = { type = "filter", key = "setting", label = "Needs a machine", value = R.MachineState(rid),
      options = options, onPick = function(v) R.SetMachine(rid, v) end }
    if machine then
      local wrap = R.Tree(id, 1, expand, rid, nil, showCovered, { { machine, 1 } })
      local node = wrap.children[#wrap.children]
      if node and node.item == machine then
        rows[#rows + 1] = { type = "treehead" }
        treeRows(rows, { children = { node } })
      end
    end
  end

  if not R.Known(rid) then crafterRows(rows, id, rid) end

  local others = R.For(id)
  if others and #others > 1 then
    section(rows, "Other recipes", #others - 1)
    for _, other in ipairs(others) do
      if other ~= rid then
        local o = R.Get(other)
        rows[#rows + 1] = {
          type = "entry", kind = "recipe", id = other, item = id, name = o.name or ("Recipe " .. other),
          icon = P.SkillIcon(o.skill),
          detail = (R.SkillName(o.skill) or "") .. (o.rank and (" " .. o.rank) or ""), tag = "Use this",
        }
      end
    end
  end
  rows[#rows + 1] = { type = "spacer" }
  return true
end

-- What BiSFinder (the same author's gear addon) says about an item, through its API: where it ranks for your talent
-- tree (from BiSFinder's last ranking this session) and whether it is in your plan. nil when it says nothing.
function P.BiSLine(id)
  local api = _G.BiSFinderAPI
  if type(api) ~= "table" or (tonumber(api.version) or 0) < 1 then return nil end
  local okR, rank, slot, spec = pcall(api.Rank or error, id)
  local okP, planned = pcall(api.PlanSlot or error, id)
  if not okR then rank = nil end
  if not okP then planned = nil end
  local bits = {}
  if rank then bits[#bits + 1] = ("#%d %s for %s"):format(rank, slot or "", spec or "your tree") end
  if planned then bits[#bits + 1] = "in your plan" .. ((not rank and planned) and (" (" .. planned .. ")") or "") end
  if #bits == 0 then return nil end
  return "BiSFinder: " .. table.concat(bits, " · "), (rank == 1 or planned ~= nil)
end

-- "<Right Click to Open>" on the item's tooltip: a container, even when nothing knows what it holds
local function isOpenable(id)
  local TI = C_TooltipInfo
  local mark = ITEM_OPENABLE
  if not (TI and TI.GetItemByID and type(mark) == "string") then return false end
  local ok, data = pcall(TI.GetItemByID, id)
  if not ok or type(data) ~= "table" then return false end
  for _, line in ipairs(data.lines or {}) do
    local t = line.leftText
    if type(t) == "string" and U.Readable(t) and t == mark then return true end
  end
  return false
end

-- The AH line from TOF's own price history: "AH 12g now · 7-day average 10g (+20%) · 30 days 8g to 15g · 41 days"
function P.PriceLine(id)
  local sum = ns.Prices and ns.Prices.Summary(id)
  if not sum or not sum.now then return nil end
  local bits = { "AH " .. (R.Money(sum.now) or "?") .. " now" }
  if sum.avg7 and sum.avg7 > 0 then
    local change = math.floor((sum.now - sum.avg7) / sum.avg7 * 100 + 0.5)
    bits[#bits + 1] = "7-day average " .. R.Money(sum.avg7) .. (change ~= 0 and (" (%+d%%)"):format(change) or "")
  end
  if sum.low30 and sum.high30 and sum.high30 > sum.low30 then
    bits[#bits + 1] = "30 days " .. R.Money(sum.low30) .. " to " .. R.Money(sum.high30)
  end
  bits[#bits + 1] = sum.days == 1 and "1 day" or (sum.days .. " days")
  return table.concat(bits, " · ")
end

-- What a container item holds: the database's list, CMaNGOS's chances, and what you got opening it. Best first.
local function containsRows(rows, id, page)
  local list, seen = {}, {}
  local function add(it) if not seen[it] then seen[it] = true; list[#list + 1] = it end end
  if I.reverseReady then
    for _, it in ipairs(I.reverse.itemHolds[id] or {}) do add(it) end
  else
    page.pending = true
  end
  for it in pairs(ns.Drops.ContainerLoot(id, 0.5) or {}) do add(it) end
  local mine = ns.Opened.GetAll(id)     -- yours and your guild's openings together
  local own, guild = ns.Opened.Get(id), ns.Opened.GetGuild(id)
  for it in pairs(mine and mine.items or {}) do add(it) end
  if #list == 0 then
    if isOpenable(id) then
      section(rows, "Contains")
      note(rows, "Nothing knows what's inside yet. Open one and TOF keeps what you got.")
    end
    return 0
  end
  local function score(it)
    local r = D.ContainerDropRate(it, id)
    if r then return r end
    local e = mine and mine.items[it]
    if e then return e.times / mine.n * 100 end
    return -1
  end
  table.sort(list, function(a, b)
    local ra, rb = score(a), score(b)
    if ra ~= rb then return ra > rb end
    return a < b
  end)
  local at = #rows + 1
  local hint = "chance per opening"
  if mine then
    hint = mine.guild > 0 and ("you opened %d · guild %d"):format(mine.mine, mine.guild) or ("you opened " .. mine.mine)
  end
  section(rows, "Contains", nil, hint)
  local n = 0
  for _, it in ipairs(list) do
    local e = itemEntry(it, "Loot")
    if e then
      local r, src = D.ContainerDropRate(it, id)
      local got = mine and mine.items[it]
      if r then
        withRate(e, r, src)
      elseif got then
        e.num = ("%d of %d"):format(got.times, mine.n)
        local a, b = own and own.items[it], guild and guild.items[it]
        e.tip = (a and b and SOURCE_TIP.both) or (b and SOURCE_TIP.guild) or SOURCE_TIP.mine
      else
        e.tip = SOURCE_TIP.DB
      end
      rows[#rows + 1] = e
      n = n + 1
    end
  end
  if n == 0 then table.remove(rows, at) else rows[at].count = n end
  return n
end

local function itemPage(id, state)
  state = state or { open = {} }
  local info = D.Item(id)
  local page = { kind = "item", id = id, title = R.ItemName(id) or ("Item #" .. id), rows = {} }
  local q = U.ItemQuality(id)
  page.titleHex = U.QualityHex(q)
  page.qualityKnown = q ~= nil

  local rows = page.rows
  local bis, best = P.BiSLine(id)
  if bis then note(rows, bis, best and "good" or nil) end
  local deValue = ns.Disenchant.Value(id)
  if deValue then note(rows, "Disenchanted ≈ " .. R.Money(deValue) .. " (its materials at their AH average)") end
  local holds = containsRows(rows, id, page)   -- a crate: what's inside comes first
  -- AH prices: the chart above the list (Views/PricePanel.lua)
  local gather = R.Gather(id)
  page.gather = gather
  local objects = info.objectDrops or {}
  -- bars and other conversions show their recipe tree instead (ore -> bar)
  if gather and not (R.For(id) and #objects == 0) then
    -- the real source first: what you farm it with
    section(rows, "Gathered", nil, R.GATHER_SKILL[gather])
    if gather == "herb" or gather == "ore" then
      local n = addAll(rows, objects, objectEntry, gather == "herb" and "Herb" or "Ore")
      if n == 0 then note(rows, (gather == "herb" and "Picked from herbs with Herbalism." or "Mined from veins with Mining.")) end
    elseif gather == "skin" then
      note(rows, "Skinned from beasts with Skinning. Which beasts isn't known; look at beasts of the right level.")
    elseif gather == "de" then
      note(rows, "Disenchant uncommon or better items with Enchanting, or buy it.")
    end
    rows[#rows + 1] = { type = "spacer" }
  end
  -- the recipe tree: first when crafting is how you get it, after the sources when it mostly drops (an essence
  -- with only a transmute) or is gathered
  local craftList = {}
  local crafted = craftRows(page, craftList, id, state)
  local secondary = R.CraftIsSecondary(id)
  local function addCraft() for _, r in ipairs(craftList) do rows[#rows + 1] = r end end
  if not secondary then addCraft() end

  local _, itemType, subType, equipLoc = U.GetItemInfoInstant(id)
  local bits = {}
  if itemType then bits[#bits + 1] = itemType end
  if subType and subType ~= itemType then bits[#bits + 1] = subType end
  if equipLoc and equipLoc ~= "" and _G[equipLoc] then bits[#bits + 1] = _G[equipLoc] end
  if type(info.itemLevel) == "number" and info.itemLevel > 0 then bits[#bits + 1] = "ilvl " .. info.itemLevel end
  if type(info.requiredLevel) == "number" and info.requiredLevel > 1 then bits[#bits + 1] = "req " .. info.requiredLevel end
  if gather then bits[#bits + 1] = R.GATHER_SKILL[gather]
  elseif crafted and not secondary then bits[#bits + 1] = "Crafted by " .. page.craftLine
  elseif crafted then bits[#bits + 1] = "also " .. page.craftLine end
  bits[#bits + 1] = "#" .. id
  page.subtitle = table.concat(bits, " · ")

  local found = 0
  -- drops, best chance first, with a Normal / Elite / Boss filter when the droppers differ
  local drops = {}
  for _, npc in ipairs(info.npcDrops or {}) do drops[#drops + 1] = npc end
  if #drops > 0 then
    table.sort(drops, function(a, b)
      local ra, rb = D.DropRate(id, a) or -1, D.DropRate(id, b) or -1
      if ra ~= rb then return ra > rb end
      return a < b
    end)
    local entries, counts = {}, { all = 0, normal = 0, elite = 0, boss = 0 }
    for _, npc in ipairs(drops) do
      local e = withRate(dropEntry(npc), D.DropRate(id, npc))
      if e then
        e.class = D.NpcClass(npc)
        entries[#entries + 1] = e
        counts.all = counts.all + 1
        counts[e.class] = counts[e.class] + 1
      end
    end
    if #entries > 0 then
      section(rows, "Dropped by", #entries, "chance per kill")
      local options = { { key = "all", label = "All", count = counts.all } }
      for _, c in ipairs(P.DROP_CLASSES) do
        if counts[c.key] > 0 then options[#options + 1] = { key = c.key, label = c.label, count = counts[c.key] } end
      end
      local filter = "all"
      if #options > 2 then
        filter = P.DropFilter()
        rows[#rows + 1] = { type = "filter", key = "drops", value = filter, options = options }
      end
      local shown = 0
      for _, e in ipairs(entries) do
        if filter == "all" or e.class == filter then rows[#rows + 1] = e; shown = shown + 1 end
      end
      if shown == 0 then
        note(rows, ("No %s mob drops it. Pick another filter above."):format(filter == "boss" and "boss" or filter))
      end
      found = found + #entries
    end
  end
  -- drop rates from play: your own kills (Core/Looted.lua), then what TOF players shared, then bosses
  local LT = ns.Looted
  local function rateEntry(npc, n, kills, tag)
    local num = killRate(n, kills)
    local e = D.Npc(npc) and npcEntry(npc, tag, num)
    return e or { type = "entry", kind = "info", id = 0, name = "NPC #" .. npc, detail = dim("not in TOF's database yet"),
      tag = tag, num = num }
  end
  local mine = LT.ForItem(id)
  if #mine > 0 then
    section(rows, "Your drops", #mine, "of your kills")
    for _, r in ipairs(mine) do rows[#rows + 1] = rateEntry(r.npc, r.n, r.kills) end
    found = found + #mine
  end
  local theirs = LT.SharedForItem(id)
  if #theirs > 0 then
    section(rows, "TOF players' drops", #theirs, "of their kills")
    for _, r in ipairs(theirs) do rows[#rows + 1] = rateEntry(r.npc, r.n, r.kills) end
    found = found + #theirs
  end
  local bosses = LT.BossesForItem(id)
  if #bosses > 0 then
    section(rows, "Boss loot", #bosses, "times dropped of kills")
    for _, r in ipairs(bosses) do
      local b = r.boss
      rows[#rows + 1] = { type = "entry", kind = "info", id = 0, icon = ns.ICONS.dungeon,
        name = b.name or ("Encounter #" .. b.id), detail = b.zone and dim(b.zone) or nil, tag = "Boss",
        num = killRate(r.n, b.kills),
        onClick = function() ns.UI.ShowRaidLoot() end }
    end
    found = found + #bosses
  end

  if gather == "herb" or gather == "ore" then
    found = found + #(info.objectDrops or {})   -- already listed under Gathered
  else
    local objects = {}
    for _, o in ipairs(info.objectDrops or {}) do objects[#objects + 1] = o end
    table.sort(objects, function(a, b)
      local ra, rb = D.ObjectDropRate(id, a) or -1, D.ObjectDropRate(id, b) or -1
      if ra ~= rb then return ra > rb end
      return a < b
    end)
    found = found + addSection(rows, "Found in", objects, function(o)
      return withRate(objectEntry(o, "Object"), D.ObjectDropRate(id, o))
    end)
  end
  if has(info.vendors) then
    local price = R.Money(R.VendorPrice(id))
    local at = #rows + 1
    section(rows, "Sold by", nil, price and "price each" or nil)
    local n = 0
    for _, npc in ipairs(info.vendors) do
      local e = vendorEntry(npc, price)
      if e then rows[#rows + 1] = e; n = n + 1 end
    end
    if n == 0 then table.remove(rows, at) else rows[at].count = n end
    found = found + n
  end
  found = found + addSection(rows, "Quest reward", info.questRewards, questEntry, "Reward")
  found = found + holds + addSection(rows, "Inside", info.itemDrops, function(box)
    return withRate(itemEntry(box, "Container"), D.ContainerDropRate(id, box))
  end)
  if secondary then addCraft() end
  if type(info.startQuest) == "number" and info.startQuest > 0 then
    addSection(rows, "Starts a quest", { info.startQuest }, questEntry, "Starts")
  end
  addSection(rows, "Used in quests", info.relatedQuests, questEntry, "Quest")

  -- a pattern: what it teaches, as a link to the crafted item
  if type(info.teachesSpell) == "number" and info.teachesSpell > 0 then
    local rec = R.Get(info.teachesSpell)
    section(rows, "Teaches")
    if rec then
      local e = P.ItemEntry(rec.out[1], R.SkillName(rec.skill))
      if e then e.tagGold = true; rows[#rows + 1] = e end
    else
      local spell = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(info.teachesSpell)
      note(rows, spell or ("Spell #" .. info.teachesSpell))
    end
  end

  -- what it is a reagent for
  local used = R.UsedIn(id)
  if used and #used > 0 then
    local seen, list = {}, {}
    for _, rid in ipairs(used) do
      local rec = R.Get(rid)
      if not seen[rec.out[1]] then seen[rec.out[1]] = true; list[#list + 1] = rid end
    end
    section(rows, "Reagent for", #list)
    for _, rid in ipairs(list) do
      local rec = R.Get(rid)
      local e = P.ItemEntry(rec.out[1], R.SkillName(rec.skill))
      if e then
        e.tagGold = true
        for _, r in ipairs(rec.reagents) do if r[1] == id then e.num = "x" .. r[2] end end
        rows[#rows + 1] = e
      end
    end
  end

  -- what you paid for it at the auction house
  local bought = ns.Mailbox.Purchases(id)
  if #bought > 0 then
    local n, paid = 0, 0
    for _, e in ipairs(bought) do n, paid = n + e.n, paid + e.paid end
    section(rows, "You bought", #bought, n .. " in all · " .. R.Money(math.floor(paid / n + 0.5)) .. " each on average")
    for i = 1, math.min(#bought, 10) do
      local e = bought[i]
      rows[#rows + 1] = { type = "entry", kind = "info", id = 0, name = P.PurchaseWhen(e.at), icon = ns.ICONS.prices,
        detail = P.PurchaseDetail(e), num = R.MoneyFull(e.paid) }
    end
    if #bought > 10 then note(rows, ("%d more on the Prices tab, Bought."):format(#bought - 10)) end
  end

  -- what you found yourself (Core/Finds.lua): looted from which NPCs and objects
  local find = ns.Finds and ns.Finds.Item(id)
  if find and find.from then
    local list = {}
    for where, n in pairs(find.from) do
      local kind, wid = where:match("^(%a)(%d+)$")
      wid = tonumber(wid)
      local e = wid and (kind == "n" and D.Npc(wid) and npcEntry(wid, "You looted", n)
        or kind == "o" and D.Object(wid) and objectEntry(wid, "You looted", n))
      list[#list + 1] = e or { type = "entry", kind = "info", id = 0, name = (kind == "n" and "NPC #" or "Object #") .. tostring(wid),
        detail = dim("not in TOF's database yet"), tag = "You looted", num = n }
    end
    section(rows, "You looted it from", #list, "your loot windows")
    for _, e in ipairs(list) do rows[#rows + 1] = e end
    found = found + #list
  end

  if found == 0 and not crafted and not gather then
    local at = 1
    local soon = ns.Soon and ns.Soon.Info(id)
    local seen = soon and ns.Soon.Seen(id)
    table.insert(rows, at, { type = "section", text = "Sources" })
    table.insert(rows, at + 1, { type = "note", text = (soon and not seen)
      and "Coming soon: in the game files, not seen in the game yet. Seen it? Your finds are on the Coming soon page."
      or (soon and ("Seen in the game (" .. (ns.Soon.SEEN_TEXT[seen] or seen) .. "); no source known yet."))
      or (info.known and "No drop, vendor, quest or recipe source known. It may be a world drop.")
      or "TOF's database doesn't know this item. It may be new in Forever." })
    if #rows > 2 then table.insert(rows, at + 2, { type = "spacer" }) end
  end
  return page
end

local function npcPage(id)
  local npc = D.Npc(id)
  if not npc then return nil end
  local page = { kind = "npc", id = id, title = npc.name or ("NPC #" .. id), titleHex = "e6e8ec", rows = {} }
  page.shape = { kind = "npc", data = P.NpcShape(id, npc) }
  local _, zone = D.MainZone("npc", id)
  local bits = {}
  if npc.subName and npc.subName ~= "" then bits[#bits + 1] = "<" .. npc.subName .. ">" end
  bits[#bits + 1] = D.LevelText(npc.minLevel, npc.maxLevel, npc.rank)
  bits[#bits + 1] = D.FactionText(npc.friendly)
  bits[#bits + 1] = zone
  bits[#bits + 1] = "#" .. id
  page.subtitle = table.concat(bits, " · ")

  local rows = page.rows
  zoneRows(rows, D.Get("npc", id, "spawns"), id)
  addSection(rows, "Starts quests", D.Get("npc", id, "questStarts"), questEntry, "Starts")
  addSection(rows, "Ends quests", D.Get("npc", id, "questEnds"), questEntry, "Ends")

  if I.reverseReady then
    local r = I.reverse
    addSection(rows, "Sells", r.npcSells[id], function(item, tag)   -- with the vendor's price
      local price, count = R.VendorOffer(item)
      local text = price and (R.Money(price) .. (count > 1 and (" / " .. count) or "")) or nil
      return itemEntry(item, tag, text)
    end, "Vendor")
    -- the database's list, plus what the CMaNGOS loot table adds at 0.5% or more (boss loot the database leaves out);
    -- the rarer world drops every mob of a level shares would bury the list
    local list, seen = {}, {}
    for _, it in ipairs(r.npcDrops[id] or {}) do
      if not seen[it] then seen[it] = true; list[#list + 1] = it end
    end
    for it in pairs(ns.Drops.NpcLoot(id, 0.5) or {}) do
      if not seen[it] then seen[it] = true; list[#list + 1] = it end
    end
    if #list > 0 then
      table.sort(list, function(a, b)
        local ra, rb = D.DropRate(a, id) or -1, D.DropRate(b, id) or -1
        if ra ~= rb then return ra > rb end
        return a < b
      end)
      local at = #rows + 1
      section(rows, "Drops", nil, "chance per kill")
      local n = 0
      for _, it in ipairs(list) do
        local e = withRate(itemEntry(it, "Drop"), D.DropRate(it, id))
        if e then rows[#rows + 1] = e; n = n + 1 end
      end
      if n == 0 then table.remove(rows, at) else rows[at].count = n end
    end
  else
    page.pending = true
    section(rows, "Drops and sells")
    note(rows, "Looking through every item…")
  end
  -- what it dropped for you, and for TOF players
  local function killRows(title, kills, items, hint)
    local list = {}
    for it, n in pairs(items) do list[#list + 1] = { it = it, n = n } end
    if #list == 0 then return end
    table.sort(list, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.it < b.it end)
    section(rows, title, #list, hint)
    for _, x in ipairs(list) do
      rows[#rows + 1] = anyItemEntry(x.it, nil, killRate(x.n, kills))
    end
  end
  local mine = ns.Looted.Npc(id)
  if mine and (mine.k or 0) > 0 then
    killRows("Your drops", mine.k, mine.i or {}, mine.k == 1 and "1 kill" or (mine.k .. " kills"))
  end
  local theirs = ns.Looted.SharedNpc(id)
  if theirs then
    killRows("TOF players' drops", theirs[1], theirs[3] or {}, ("%d kills · %d player%s"):format(theirs[1], theirs[2],
      theirs[2] == 1 and "" or "s"))
  end
  if #rows == 0 then note(rows, "Nothing more is known about this NPC.") end
  return page
end

local function objectPage(id)
  local name = D.Name("object", id)
  if not name then return nil end
  local page = { kind = "object", id = id, title = name, titleHex = "e6e8ec", rows = {}, shape = { kind = "object" } }
  local _, zone = D.MainZone("object", id)
  page.subtitle = zone and ("Object · " .. zone .. " · #" .. id) or ("Object · #" .. id)
  local rows = page.rows
  zoneRows(rows, D.Get("object", id, "spawns"), id, "object")
  if I.reverseReady then
    local list, seen = {}, {}
    for _, it in ipairs(I.reverse.objectHolds[id] or {}) do
      if not seen[it] then seen[it] = true; list[#list + 1] = it end
    end
    for it in pairs(ns.Drops.ObjectLoot(id, 0.5) or {}) do
      if not seen[it] then seen[it] = true; list[#list + 1] = it end
    end
    table.sort(list, function(a, b)
      local ra, rb = D.ObjectDropRate(a, id) or -1, D.ObjectDropRate(b, id) or -1
      if ra ~= rb then return ra > rb end
      return a < b
    end)
    addSection(rows, "Contains", list, function(it)
      return withRate(itemEntry(it, "Loot"), D.ObjectDropRate(it, id))
    end, nil, "chance per opening")
  else
    page.pending = true
    section(rows, "Contains")
    note(rows, "Looking through every item…")
  end
  addSection(rows, "Starts quests", D.Get("object", id, "questStarts"), questEntry, "Starts")
  addSection(rows, "Ends quests", D.Get("object", id, "questEnds"), questEntry, "Ends")
  if #rows == 0 then note(rows, "Nothing more is known about this object.") end
  return page
end

-- the objectives of a quest you hold, as the quest log has them; empty when it isn't in your log
local function questLogObjectives(quest)
  local get = C_QuestLog and C_QuestLog.GetQuestObjectives
  if not get then return {} end
  local ok, list = pcall(get, quest)
  return (ok and type(list) == "table") and list or {}
end

-- "4 Large Brilliant Shards" / "a Libram of Focus" in the objective text -> 4 / 1
local function countInText(text, name)
  text, name = text:lower(), name:lower()
  local tries = { name }
  if #name > 5 then tries[2], tries[3] = name:sub(1, -2), name:sub(1, -3) end
  for _, n in ipairs(tries) do
    local s = text:find(n, 1, true)
    while s do
      local before = text:sub(1, s - 1)
      local num = before:match("(%d+)%s+$")
      if num then return tonumber(num) end
      if before:match("%f[%a]an?%s+$") or before:match("%f[%a]the%s+$") then return 1 end
      s = text:find(n, s + 1, true)
    end
  end
  return nil
end

-- how many an objective asks for, and how many you have when the quest log says: need, have (nil, nil: unknown)
local function objectiveCount(log, said, name)
  if type(name) ~= "string" then return nil end
  local lname = name:lower()
  for _, o in ipairs(log) do
    local t = type(o) == "table" and o.text
    if type(t) == "string" and U.Readable(t) and t:lower():find(lname, 1, true) then
      local have = U.Readable(o.numFulfilled) and o.numFulfilled or nil
      local need = U.Readable(o.numRequired) and o.numRequired or nil
      if type(need) ~= "number" or type(have) ~= "number" then
        local h, n = t:match("(%d+)%s*/%s*(%d+)")
        have, need = tonumber(h), tonumber(n)
      end
      if need then return need, have end
    end
  end
  return countInText(said, name), nil
end

local function questPage(id)
  local q = D.Quest(id)
  if not q then return nil end
  local page = { kind = "quest", id = id, title = q.name or ("Quest #" .. id), titleHex = "f2cf7a", rows = {}, shape = { kind = "quest" } }
  local bits = { "Quest", D.QuestLevelText(q) }
  if type(q.requiredLevel) == "number" and q.requiredLevel > 0 then bits[#bits + 1] = "req " .. q.requiredLevel end
  if type(q.zoneOrSort) == "number" and q.zoneOrSort > 0 then bits[#bits + 1] = D.ZoneName(q.zoneOrSort) end
  bits[#bits + 1] = "#" .. id
  page.subtitle = table.concat(bits, " · ")

  local rows = page.rows
  local sb, fb = q.startedBy or {}, q.finishedBy or {}
  local startCount = #(sb[1] or {}) + #(sb[2] or {}) + #(sb[3] or {})
  if startCount > 0 then
    section(rows, "Started by", startCount)
    addAll(rows, sb[1], npcEntry)
    addAll(rows, sb[2], objectEntry)
    addAll(rows, sb[3], itemEntry, "Item")
  end
  local endCount = #(fb[1] or {}) + #(fb[2] or {})
  if endCount > 0 then
    section(rows, "Ends at", endCount)
    addAll(rows, fb[1], npcEntry)
    addAll(rows, fb[2], objectEntry)
  end

  local text = q.objectivesText
  local obj = q.objectives or {}
  local hasObj = (type(text) == "table" and #text > 0) or obj[1] or obj[2] or obj[3]
  if hasObj then
    local said = type(text) == "table" and table.concat(text, " ") or ""
    local log = questLogObjectives(id)
    local found, all = {}, true
    local function add(e, kind, oid)
      if not e then return end
      local need, have = objectiveCount(log, said, e.name)
      if kind == "item" and need and not have then have = R.Have(oid) end
      if need and have then
        local C = ns.Theme.C
        e.num = U.Color((have >= need and C.green or C.accent).hex, ("%d/%d"):format(have, need))
      elseif need then e.num = "x" .. need
      else all = false end
      found[#found + 1] = e
    end
    for _, o in ipairs(obj[1] or {}) do add(npcEntry(o[1], "Kill"), "npc", o[1]) end
    for _, o in ipairs(obj[2] or {}) do add(objectEntry(o[1], "Use"), "object", o[1]) end
    for _, o in ipairs(obj[3] or {}) do add(itemEntry(o[1], "Collect"), "item", o[1]) end
    section(rows, "Objectives")
    if (#found == 0 or not all) and type(text) == "table" then for _, line in ipairs(text) do note(rows, line) end end
    for _, e in ipairs(found) do rows[#rows + 1] = e end
  end

  if I.reverseReady then
    addSection(rows, "Rewards", ns.Rewards.WithExtra(I.reverse.questRewards[id], id), itemEntry, "Reward")
  else
    page.pending = true
    section(rows, "Rewards")
    note(rows, "Looking through every item…")
  end

  local before = {}
  for _, p in ipairs(D.Get("quest", id, "preQuestSingle") or {}) do before[#before + 1] = p end
  for _, p in ipairs(D.Get("quest", id, "preQuestGroup") or {}) do before[#before + 1] = p end
  addSection(rows, "Comes after", before, questEntry, "Before")
  local nextQ = D.Get("quest", id, "nextQuestInChain")
  if type(nextQ) == "number" and nextQ > 0 then addSection(rows, "Leads to", { nextQ }, questEntry, "Next") end
  if #rows == 0 then note(rows, "Nothing more is known about this quest.") end
  return page
end

---------------------------------------------------------------------------------------------------------------------
-- Bags, bank and mail of a character, as last seen
---------------------------------------------------------------------------------------------------------------------

-- how the Bank tab sorts (saved): key "name" | "type" | "count"; desc flips it
function P.BankSort()
  ns.db.bankSort = ns.db.bankSort or { key = "name" }
  return ns.db.bankSort
end

-- click a column: the same one again flips the order; a new one starts A to Z (counts: most first)
function P.SetBankSort(key)
  local s = P.BankSort()
  if s.key == key then s.desc = not s.desc else s.key, s.desc = key, key == "count" end
end

local function bankOrder()
  local s = P.BankSort()
  local field = (s.key == "type" and "detail") or (s.key == "count" and "n") or "name"
  return function(a, b)
    local x, y = a[field] or "", b[field] or ""
    if x ~= y then
      if s.desc then return x > y end
      return x < y
    end
    if a.name ~= b.name then return a.name < b.name end
    return a.id < b.id
  end
end

local function bankPage(_, state)
  local INV = ns.Inventory
  local chars = INV.Characters()
  local sel = state.char
  if not sel or not INV.Get(sel) then sel = INV.me end
  local rec = INV.Get(sel) or {}
  local who = rec.name or "this character"
  local page = { kind = "bank", id = 0, title = "Inventory", titleHex = "e6e8ec", rows = {},
    iconTexture = ns.ICONS.bank, noShare = true }
  local rows = page.rows

  if #chars > 1 then
    local options = {}
    for _, c in ipairs(chars) do   -- each character in its class color
      local hex = U.ClassHex(c.class)
      options[#options + 1] = { key = c.key, label = hex and U.Color(hex, c.name) or c.name }
    end
    rows[#rows + 1] = { type = "filter", key = "char", value = sel, options = options,
      onPick = function(k) state.char = k end }
  end

  rows[#rows + 1] = { type = "sorthead", sort = P.BankSort(), onSort = P.SetBankSort,
    labels = { lead = "AMOUNT", name = "NAME", detail = "TYPE" }, keys = { lead = "count", name = "name", detail = "type" } }

  -- this character's bags are a keypress away: other characters' only
  local mine = sel == INV.me
  for _, place in ipairs(INV.PLACES) do
   if not (mine and place == "bags") then
    local items = rec[place]
    local list = {}
    for id, n in pairs(items or {}) do list[#list + 1] = { id = id, n = n } end
    for _, e in ipairs(list) do
      e.name = R.ItemName(e.id) or clientName(e.id) or ("Item #" .. e.id)
      local entry = itemEntry(e.id)
      e.detail = entry and entry.detail or ""
    end
    table.sort(list, bankOrder())
    local hint
    if place == "bags" then
      hint = rec.bagsTime and ("seen " .. INV.Ago(rec.bagsTime))
    elseif place == "bank" then
      hint = rec.bankTime and ("seen " .. INV.Ago(rec.bankTime))
    else
      hint = rec.mailTime and ("seen " .. INV.Ago(rec.mailTime))
      if rec.mailExpires and #list > 0 then
        local days = math.floor((rec.mailExpires - time()) / 86400)
        hint = (hint and (hint .. " · ") or "") .. (days <= 0 and "some mail expires today" or ("first mail expires in %d days"):format(days))
      end
    end
    section(rows, INV.LABEL[place], #list, hint)
    if not items then
      note(rows, place == "bank" and ("Open your bank on " .. who .. " once and it shows here.")
        or place == "mail" and ("Open your mailbox on " .. who .. " once and it shows here.")
        or ("Log in on " .. who .. " once."))
    elseif #list == 0 then
      note(rows, "Empty.")
    else
      for _, e in ipairs(list) do
        local entry = itemEntry(e.id) or { type = "entry", kind = "item", id = e.id }
        entry.name, entry.liveName, entry.lead = e.name, true, tostring(e.n)
        rows[#rows + 1] = entry
      end
    end
   end
  end
  local hex = U.ClassHex(rec.class)
  page.subtitle = (hex and U.Color(hex, who) or who) .. ((rec.realm and rec.realm ~= "") and (" · " .. rec.realm) or "")
    .. (rec.money and (" · " .. R.MoneyFull(rec.money)) or "")
  return page
end

---------------------------------------------------------------------------------------------------------------------
-- Characters: gold, professions, raid lockouts, profession cooldowns, attunements and reputations (Core/Characters.lua)
---------------------------------------------------------------------------------------------------------------------
local CLASS_ICON = { WARRIOR = "INV_Sword_27", PALADIN = "INV_Hammer_01", HUNTER = "INV_Weapon_Bow_07",
  ROGUE = "INV_ThrowingKnife_04", PRIEST = "INV_Staff_30", SHAMAN = "Spell_Nature_BloodLust", MAGE = "INV_Staff_13",
  WARLOCK = "Spell_Nature_FaerieFire", DRUID = "Ability_Druid_Maul" }
function P.ClassIcon(class) return (class and CLASS_ICON[class]) and gameIcon(CLASS_ICON[class]) or ns.ICONS.chars end

local STANDING_COLOR = { { 0.8, 0.26, 0.22 }, { 0.8, 0.26, 0.22 }, { 0.85, 0.45, 0.15 }, { 0.9, 0.75, 0.2 },
  { 0.3, 0.75, 0.3 }, { 0.2, 0.75, 0.55 }, { 0.25, 0.7, 0.85 }, { 0.65, 0.5, 0.95 } }
P.KEY_ICON = gameIcon("INV_Misc_Key_03")

local function who(rec, name)
  local hex = U.ClassHex(rec and rec.class)
  return hex and U.Color(hex, name) or name
end

-- 950, 4.2k, 12k
local function short(n)
  if n < 1000 then return tostring(n) end
  local k = n / 1000
  return (k >= 10 or k == math.floor(k)) and (math.floor(k + 0.5) .. "k") or ("%.1fk"):format(k)
end

local function skillList(rec, primaryOnly)
  local CH = ns.Characters
  local list = {}
  for id, v in pairs(rec.skills or {}) do
    local name = v[3] or CH.SKILL_NAME[id]
    if name and (not primaryOnly or CH.PRIMARY[id]) then list[#list + 1] = { id = id, rank = v[1], max = v[2], name = name } end
  end
  table.sort(list, function(a, b)
    if (CH.PRIMARY[a.id] and 1 or 0) ~= (CH.PRIMARY[b.id] and 1 or 0) then return CH.PRIMARY[a.id] ~= nil end
    if a.rank ~= b.rank then return a.rank > b.rank end
    return a.name < b.name
  end)
  return list
end

-- a character's cooldowns: { { name, at, skill } }, the transmutes as one
local function cooldownList(rec)
  local out, seen = {}, {}
  for rid, at in pairs(rec.cooldowns or {}) do
    local r = R.Get(rid)
    if r then
      local name = (r.name or ""):find("^Transmute") and "Transmute" or (r.name or ("Recipe " .. rid))
      local e = seen[name]
      if not e then e = { name = name, at = at, skill = r.skill }; seen[name] = e; out[#out + 1] = e end
      if at < e.at then e.at = at end
    end
  end
  table.sort(out, function(a, b) return a.name < b.name end)
  return out
end

local function readyText(at)
  local left = at - time()
  if left <= 0 then return U.Color(ns.Theme.C.green.hex, "Ready") end
  return ns.Characters.Left(left)
end

local function infoRow(rows, t)
  t.type, t.kind, t.id = "entry", "info", t.id or 0
  rows[#rows + 1] = t
  return t
end

local function allChars(rows, chars, state)
  local CH, INV = ns.Characters, ns.Inventory
  local missing = 0
  for _, c in ipairs(chars) do if not c.record.seen then missing = missing + 1 end end
  if missing > 0 then note(rows, "Log in on each character once to fill this in.") end

  section(rows, "Characters", #chars, "gold on all: " .. R.MoneyFull(CH.TotalMoney()))
  for _, c in ipairs(chars) do
    local rec = c.record
    local bits = {}
    if rec.level then bits[#bits + 1] = "Level " .. rec.level end
    for _, s in ipairs(skillList(rec, true)) do bits[#bits + 1] = s.name .. " " .. s.rank end
    if (rec.mailMoney or 0) > 0 then bits[#bits + 1] = R.MoneyFull(rec.mailMoney) .. " in the mail" end
    local coming = #ns.Mailbox.Incoming(rec)
    if coming > 0 then bits[#bits + 1] = coming == 1 and "1 mail on its way" or (coming .. " mails on their way") end
    infoRow(rows, { name = who(rec, c.name), icon = P.ClassIcon(rec.class), detail = table.concat(bits, " · "),
      num = rec.money and R.MoneyFull(rec.money) or "?", wideNum = true,
      tip = rec.seen and ("Seen " .. INV.Ago(rec.seen) .. ".") or "Not seen yet.",
      onClick = function() return { "chars", c.key } end })
  end

  -- raid lockouts: each raid once, with who is saved
  local byRaid, raids = {}, {}
  for _, c in ipairs(chars) do
    for _, l in ipairs(CH.Lockouts(c.record)) do
      local r = byRaid[l.name]
      if not r then r = { name = l.name, resetAt = l.resetAt, who = {} }; byRaid[l.name] = r; raids[#raids + 1] = r end
      if l.resetAt < r.resetAt then r.resetAt = l.resetAt end
      r.who[#r.who + 1] = who(c.record, c.name) .. ((l.done and l.total) and (" " .. l.done .. "/" .. l.total) or "")
    end
  end
  table.sort(raids, function(a, b) return a.resetAt < b.resetAt end)
  section(rows, "Raid lockouts", #raids)
  if #raids == 0 then note(rows, "None.") end
  for _, r in ipairs(raids) do
    infoRow(rows, { name = r.name, icon = ns.ICONS.dungeon, detail = table.concat(r.who, ", "),
      num = CH.Left(r.resetAt - time()), tip = "Resets in " .. CH.Left(r.resetAt - time()) .. "." })
  end

  -- profession cooldowns
  local cds = {}
  for _, c in ipairs(chars) do
    for _, e in ipairs(cooldownList(c.record)) do cds[#cds + 1] = { e = e, c = c } end
  end
  if #cds > 0 then
    section(rows, "Profession cooldowns", #cds)
    for _, x in ipairs(cds) do
      infoRow(rows, { name = x.e.name, icon = P.SkillIcon(x.e.skill) or ns.ICONS.planner,
        detail = who(x.c.record, x.c.name), num = readyText(x.e.at) })
    end
  end

  -- attunements: who has each
  section(rows, "Attunements", #CH.ATTUNEMENTS)
  local mine = INV.Get()
  for _, a in ipairs(CH.ATTUNEMENTS) do
    local names, known = {}, 0
    for _, c in ipairs(chars) do
      local done = CH.Attuned(c.record, a)
      if done ~= nil then known = known + 1 end
      if done then names[#names + 1] = who(c.record, c.name) end
    end
    local _, quest = CH.Attuned(mine, a)
    rows[#rows + 1] = { type = "entry", kind = "quest", id = quest, name = a.name, icon = P.KEY_ICON,
      detail = #names > 0 and table.concat(names, ", ") or "nobody yet", num = #names .. "/" .. known,
      tag = a.notOut and "Not out yet" or nil }
  end
end

local function oneChar(rows, rec, page)
  local CH, INV = ns.Characters, ns.Inventory
  local name = rec.name or "?"
  local bits = { who(rec, name) }
  if rec.level then bits[#bits + 1] = "Level " .. rec.level end
  if rec.money then bits[#bits + 1] = R.MoneyFull(rec.money) end
  if (rec.mailMoney or 0) > 0 then bits[#bits + 1] = R.MoneyFull(rec.mailMoney) .. " in the mail" end
  if rec.seen then bits[#bits + 1] = "seen " .. INV.Ago(rec.seen) end
  page.subtitle = table.concat(bits, " · ")

  -- sent here from your other characters, until this one opens its mailbox (counted in its mail already)
  local coming = ns.Mailbox.Incoming(rec)
  if #coming > 0 then
    section(rows, "Sent to " .. name, #coming, "counted until " .. name .. " opens the mailbox")
    for _, e in ipairs(coming) do
      local detail = "from " .. (e.from or "?") .. " · " .. INV.Ago(e.at)
      if e.id then
        local entry = P.ItemEntry(e.id)
        if entry then entry.detail, entry.lead = detail, tostring(e.n); rows[#rows + 1] = entry end
      else
        infoRow(rows, { name = "Money", icon = "Interface\\Icons\\INV_Misc_Coin_01", detail = detail,
          num = R.MoneyFull(e.money), wideNum = true })
      end
    end
  end

  if not rec.seen then
    note(rows, "Log in on " .. name .. " once to fill this in.")
    return
  end

  local skills = skillList(rec)
  section(rows, "Professions", #skills)
  if #skills == 0 then note(rows, "None.") end
  for _, s in ipairs(skills) do
    infoRow(rows, { name = s.name, icon = P.SkillIcon(s.id) or ns.ICONS.planner, num = s.rank .. "/" .. s.max })
  end

  local locks = CH.Lockouts(rec)
  section(rows, "Raid lockouts", #locks)
  if not rec.lockoutsTime then note(rows, "Not read yet.") elseif #locks == 0 then note(rows, "None.") end
  for _, l in ipairs(locks) do
    infoRow(rows, { name = l.name, icon = ns.ICONS.dungeon,
      detail = (l.done and l.total) and (l.done .. "/" .. l.total .. " bosses") or "",
      num = CH.Left(l.resetAt - time()), tip = "Resets in " .. CH.Left(l.resetAt - time()) .. "." })
  end

  local cds = cooldownList(rec)
  if #cds > 0 then
    section(rows, "Profession cooldowns", #cds)
    for _, e in ipairs(cds) do
      infoRow(rows, { name = e.name, icon = P.SkillIcon(e.skill) or ns.ICONS.planner, num = readyText(e.at) })
    end
  end

  section(rows, "Attunements", #CH.ATTUNEMENTS)
  local green, dim = ns.Theme.C.green.hex, ns.Theme.C.dim.hex
  for _, a in ipairs(CH.ATTUNEMENTS) do
    local done, quest = CH.Attuned(rec, a)
    local q = D.Quest and D.Quest(quest)
    rows[#rows + 1] = { type = "entry", kind = "quest", id = quest, name = a.name, icon = P.KEY_ICON,
      detail = q and q.name or "", num = done and U.Color(green, "Done") or U.Color(dim, "—"),
      tag = a.notOut and "Not out yet" or nil }
  end

  local reps = CH.Reps(rec)
  section(rows, "Reputations", #reps)
  if #reps == 0 then note(rows, "Not read yet.") end
  for _, r in ipairs(reps) do
    local c = STANDING_COLOR[r.standing] or STANDING_COLOR[4]
    infoRow(rows, { name = r.name, detail = r.group or "", shapeData = { shape = "circle", color = c },
      tag = CH.StandingName(r.standing), tagColor = c,
      num = r.standing == 8 and "" or (short(r.value) .. "/" .. short(r.max)) })
  end
end

-- id 0: every character; else a character's key. Picking one opens its page, so Back returns.
local function charsPage(id, state)
  local CH, INV = ns.Characters, ns.Inventory
  CH.Read()
  local chars = INV.Characters()
  local sel = (id ~= 0 and INV.Get(id)) and id or "all"
  local page = { kind = "chars", id = id, title = "Characters", titleHex = "e6e8ec", rows = {}, noShare = true,
    iconTexture = ns.ICONS.chars }
  local rows = page.rows
  local options = { { key = "all", label = "All" } }
  for _, c in ipairs(chars) do options[#options + 1] = { key = c.key, label = who(c.record, c.name) } end
  rows[#rows + 1] = { type = "filter", key = "char", value = sel, options = options,
    onPick = function(k) return { "chars", k == "all" and 0 or k } end }
  if sel == "all" then
    page.subtitle = #chars == 1 and "1 character" or (#chars .. " characters")
    allChars(rows, chars, state)
  else
    oneChar(rows, INV.Get(sel), page)
  end
  return page
end

---------------------------------------------------------------------------------------------------------------------
-- AH prices: every item TOF has prices for (Core/Prices.lua), against its 7-day average
---------------------------------------------------------------------------------------------------------------------
-- money in a column: every coin like everywhere else (the column widens to fit)
function P.ShortMoney(c)
  return R.Money(c)
end

-- now against the 7-day average, in percent (nil without an average)
function P.Change(sum)
  if not (sum and sum.now and sum.avg7 and sum.avg7 > 0) then return nil end
  return math.floor((sum.now - sum.avg7) / sum.avg7 * 100 + 0.5)
end

-- "-18%" green (cheaper than usual), "+12%" red (dearer), "0%" plain
function P.ChangeText(change)
  if not change then return U.Color(ns.Theme.C.dim.hex, "new") end
  local s = ("%+d%%"):format(change)
  if change <= -1 then return U.Color(ns.Theme.C.green.hex, s) end
  if change >= 1 then return U.Color(ns.Theme.C.red.hex, s) end
  return s
end

function P.PriceSort()
  ns.db.priceSort = ns.db.priceSort or { key = "change" }
  return ns.db.priceSort
end

-- click a column: the same one again flips the order; a new one starts low to high (names A to Z)
function P.SetPriceSort(key)
  local s = P.PriceSort()
  if s.key == key then s.desc = not s.desc else s.key, s.desc = key, false end
end

-- two rows of filters: the market's prices, then your own trading
local PRICE_FILTERS = {
  { { "all", "All" }, { "planner", "Planner" }, { "below", "Below average" }, { "above", "Above average" },
    { "missing", "Missing" }, { "alerts", "Alerts" }, { "hidden", "Hidden" } },
  { { "sell", "Sell now" }, { "crafts", "Your crafts" }, { "flips", "Vendor flips" }, { "bought", "Bought" },
    { "sold", "Sold" }, { "profit", "Profit" } },
}
-- Below and Above leave out what only makes noise: grey items, items with prices on fewer than MOVE_DAYS of the last
-- 7 days, and (Above) items with fewer than MOVE_QTY up for sale, where one odd listing is the whole price
local MOVE_DAYS, MOVE_QTY = 3, 3
local MISSING_DAYS = 30   -- Missing: seen on the AH in these days, not in the last full scan
local SAME_RUN = 120      -- seconds: a price this close before the full scan started is that scan's

-- a purchase as a row: what, how many at how much each, who bought it from whom, when
local function purchaseDetail(e)
  local rec = ns.Inventory.Get(e.who)
  local bits = { "x" .. e.n .. " at " .. R.Money(math.floor(e.paid / math.max(e.n, 1) + 0.5)) .. " each" }
  if rec and rec.name then bits[#bits + 1] = who(rec, rec.name) end
  if e.seller then bits[#bits + 1] = "from " .. e.seller end
  return table.concat(bits, " · ")
end

local function purchaseWhen(at) return date("%d %b %H:%M", at) end
P.PurchaseDetail, P.PurchaseWhen = purchaseDetail, purchaseWhen

-- What you can craft (this character's known recipes) and what it earns: the AH price of what it makes against the
-- cheaper of vendor and AH for its materials. { id, name, named, value (sells for), cost, profit } per made item,
-- the best of its recipes; cost and profit nil when a material has no price.
local function crafts(all)
  local best = {}
  for rid in pairs(ns.char and ns.char.known or {}) do
    local rec = R.Get(rid)
    local out = rec and rec.out and rec.out[1]
    local price = out and ((all[out] and all[out].now) or R.AuctionPrice(out))
    if price then
      local cost = 0
      for _, r in ipairs(rec.reagents or {}) do
        local each = R.BuyPrice(r[1])
        if not each then cost = nil break end
        cost = cost + each * r[2]
      end
      local value = math.floor(price * (rec.out[2] or 1))
      local profit = cost and (value - cost) or nil
      local cur = best[out]
      if not cur or (profit or -1e12) > (cur.profit or -1e12) then
        best[out] = { id = out, value = value, cost = cost, profit = profit, recipe = rid }
      end
    end
  end
  local list = {}
  for _, e in pairs(best) do list[#list + 1] = e end
  return list
end
local BELOW, ABOVE = -10, 10     -- percent from the 7-day average that counts as below or above it

-- items in the Planner: the goals and every reagent on its shopping list
local function plannerItems()
  local set = {}
  for _, g in ipairs(ns.Goals.List()) do if g.kind == "item" then set[g.id] = true end end
  local ok, plan = pcall(ns.Planner.Build)
  if ok and plan then for _, r in ipairs(plan.rows or {}) do set[r.item] = true end end
  return set
end

local priceNames = {}   -- item names, looked up once per session
local function priceName(id)
  local n = priceNames[id]
  if n == nil then
    n = R.ItemName(id) or clientName(id) or false
    priceNames[id] = n
  end
  return n or nil
end

-- the "Your crafts" list: sorted like the others (the middle column is the profit)
local function madeRows(page, rows, made, match)
  rows[#rows + 1] = { type = "sorthead", sort = P.PriceSort(), onSort = P.SetPriceSort,
    labels = { name = "MAKES", detail = "PROFIT: AH PRICE MINUS MATERIALS", num = "SELLS FOR" },
    keys = { name = "name", detail = "change", num = "now" } }
  if not next(ns.char and ns.char.known or {}) then
    note(rows, "Open your professions once so TOF knows your recipes.")
    return page
  end
  if #made == 0 then note(rows, "None of what you can make has an AH price yet.") return page end
  local shown = {}
  for _, e in ipairs(made) do
    local name = priceName(e.id)
    e.name, e.named = name or ("Item #" .. e.id), name ~= nil
    if match(e.name) then shown[#shown + 1] = e end
  end
  made = shown
  local s = P.PriceSort()
  local function value(e)
    if s.key == "now" then return e.value end
    if s.key == "change" then return e.profit or -1e12 end
    return e.name
  end
  table.sort(made, function(a, b)
    local x, y = value(a), value(b)
    if x ~= y then if s.desc then return x > y end return x < y end
    return a.id < b.id
  end)
  local C = ns.Theme.C
  for _, e in ipairs(made) do
    local detail
    if e.profit then
      detail = U.Color((e.profit >= 0 and C.green or C.red).hex, R.SignedMoney(e.profit)) .. " · materials " .. R.Money(e.cost)
      if ns.Crafting and ns.Crafting.MyFee() then detail = detail .. " · your fee " .. R.Money(ns.Crafting.MyFee()) end
    else
      detail = U.Color(C.dim.hex, "a material has no price")
    end
    local goal = ns.Goals.Find("item", e.id)
    rows[#rows + 1] = { type = "entry", kind = "item", id = e.id, name = e.name, liveName = not e.named,
      detail = detail, num = P.ShortMoney(e.value), tag = goal and ("Planner " .. (goal.count or 1)) or nil,
      onAdd = function() ns.Goals.Add("item", e.id, 1) end,
      addTip = "Make one more: adds it to the Planner, and its materials to the shopping list (Search AH there makes an Auctionator shopping list)" }
  end
  return page
end

-- the Bought list's order: date, newest first, until a column is clicked
function P.BoughtSort()
  ns.db.boughtSort = ns.db.boughtSort or { key = "at", desc = true }
  return ns.db.boughtSort
end

function P.SetBoughtSort(key)
  local s = P.BoughtSort()
  if s.key == key then s.desc = not s.desc else s.key, s.desc = key, key == "at" end
end

-- who bought it, and from whom
-- the auction house a purchase or sale was at, in its color (Bought and Sold list every house)
local function houseText(market)
  local PH = ns.Prices
  local c = market and PH.COLOR[market] and ns.Theme.C[PH.COLOR[market]]
  return c and U.Color(c.hex, market) or nil
end

local function purchaseWho(e)
  local rec = ns.Inventory.Get(e.who)
  local bits = {}
  if rec and rec.name then bits[#bits + 1] = who(rec, rec.name) end
  if e.seller then bits[#bits + 1] = "from " .. e.seller end
  bits[#bits + 1] = houseText(e.market)
  return table.concat(bits, " · ")
end

-- what you bought at every auction house: amount, item, each, total, who and from whom (and where), date
local function boughtRows(page, rows, match)
  local market = nil
  local MB = ns.Mailbox
  local list = MB.Purchases(nil, market)
  local day = MB.Spent(time() - 86400, market)
  local week = MB.Spent(time() - 7 * 86400, market)
  local ever = MB.Spent(nil, market)
  note(rows, ("Spent: last 24 h %s · last 7 days %s · in all %s"):format(R.MoneyFull(day), R.MoneyFull(week), R.MoneyFull(ever)))
  if #list == 0 then
    note(rows, "Nothing yet. What you buy from now on is kept here.")
    return page
  end
  rows[#rows + 1] = { type = "sorthead", sort = P.BoughtSort(), onSort = P.SetBoughtSort,
    labels = { lead = "AMOUNT", name = "ITEM", c1 = "EACH", c2 = "TOTAL", c5 = "BY · FROM", num = "DATE" },
    keys = { lead = "n", name = "name", c1 = "each", c2 = "paid", num = "at" } }
  local items = {}
  for _, e in ipairs(list) do
    local name = priceName(e.id)
    if match(name or ("Item #" .. e.id)) then
      items[#items + 1] = { e = e, name = name or ("Item #" .. e.id), named = name ~= nil,
        each = math.floor(e.paid / math.max(e.n, 1) + 0.5) }
    end
  end
  local s = P.BoughtSort()
  local function value(x)
    if s.key == "n" then return x.e.n end
    if s.key == "each" then return x.each end
    if s.key == "paid" then return x.e.paid end
    if s.key == "name" then return x.name end
    return x.e.at
  end
  table.sort(items, function(a, b)
    local x, y = value(a), value(b)
    if x ~= y then if s.desc then return x > y end return x < y end
    return a.e.at > b.e.at
  end)
  for _, x in ipairs(items) do
    local e = x.e
    rows[#rows + 1] = { type = "entry", kind = "item", id = e.id, name = x.name, liveName = not x.named,
      lead = tostring(e.n), c1 = R.Money(x.each), c2 = R.Money(e.paid), c5 = purchaseWho(e), num = purchaseWhen(e.at) }
  end
  return page
end

-- the Sold list's order: date, newest first, until a column is clicked
function P.SoldSort()
  ns.db.soldSort = ns.db.soldSort or { key = "at", desc = true }
  return ns.db.soldSort
end

function P.SetSoldSort(key)
  local s = P.SoldSort()
  if s.key == key then s.desc = not s.desc else s.key, s.desc = key, key == "at" end
end

-- what you sold at this auction house (from its "Auction successful" mails): amount, item, each, total, what you got
-- after the house's cut, who sold it to whom, date
local function soldRows(page, rows, match)
  local market = nil   -- every auction house
  local MB = ns.Mailbox
  local list = MB.Sales(market)
  local day = MB.Earned(time() - 86400, market)
  local week = MB.Earned(time() - 7 * 86400, market)
  local ever = MB.Earned(nil, market)
  note(rows, ("Earned after the cut: last 24 h %s · last 7 days %s · in all %s"):format(R.MoneyFull(day), R.MoneyFull(week), R.MoneyFull(ever)))
  if #list == 0 then
    note(rows, "Nothing yet. Read from \"Auction successful\" mails when you open the mailbox, from now on.")
    return page
  end
  rows[#rows + 1] = { type = "sorthead", sort = P.SoldSort(), onSort = P.SetSoldSort,
    labels = { lead = "AMOUNT", name = "ITEM", c1 = "EACH", c2 = "TOTAL", c3 = "YOU GOT", c5 = "BY · TO", num = "DATE" },
    keys = { lead = "n", name = "name", c1 = "each", c2 = "price", c3 = "got", num = "at" } }
  local items = {}
  for _, e in ipairs(list) do
    local name = e.id and priceName(e.id) or e.name
    if match(name or e.name) then
      items[#items + 1] = { e = e, name = name or e.name, each = math.floor(e.price / math.max(e.n or 1, 1) + 0.5),
        got = e.price - (e.cut or 0) }
    end
  end
  local s = P.SoldSort()
  local function value(x)
    if s.key == "n" then return x.e.n or 1 end
    if s.key == "each" then return x.each end
    if s.key == "price" then return x.e.price end
    if s.key == "got" then return x.got end
    if s.key == "name" then return x.name end
    return x.e.at
  end
  table.sort(items, function(a, b)
    local x, y = value(a), value(b)
    if x ~= y then if s.desc then return x > y end return x < y end
    return a.e.at > b.e.at
  end)
  for _, x in ipairs(items) do
    local e = x.e
    local rec = ns.Inventory.Get(e.who)
    local bits = {}
    if rec and rec.name then bits[#bits + 1] = who(rec, rec.name) end
    if e.buyer then bits[#bits + 1] = "to " .. e.buyer end
    bits[#bits + 1] = houseText(e.market)
    local row = { type = "entry", kind = e.id and "item" or "info", id = e.id or 0, name = x.name,
      lead = tostring(e.n or 1), c1 = R.Money(x.each), c2 = R.Money(e.price), c3 = R.Money(x.got),
      c5 = table.concat(bits, " · "), num = purchaseWhen(e.at) }
    if not e.id then row.icon = "Interface\\Icons\\INV_Misc_QuestionMark" end
    rows[#rows + 1] = row
  end
  return page
end

-- how many of each item every character has (bags, bank, mail)
local function ownedCounts()
  local out = {}
  for _, rec in pairs(ns.db and ns.db.inventory or {}) do
    for _, place in ipairs(ns.Inventory.PLACES) do
      for id, n in pairs(rec[place] or {}) do
        if type(id) == "number" and type(n) == "number" and n > 0 then out[id] = (out[id] or 0) + n end
      end
    end
  end
  return out
end

-- a sorted list's order, kept per list: { key, desc }; a new column starts high to low (names A to Z)
local function sorter(field, default)
  local function get()
    ns.db[field] = ns.db[field] or { key = default, desc = true }
    return ns.db[field]
  end
  local function set(key)
    local s = get()
    if s.key == key then s.desc = not s.desc else s.key, s.desc = key, key ~= "name" end
  end
  return get, set
end
P.SellSort, P.SetSellSort = sorter("sellSort", "worth")
P.FlipSort, P.SetFlipSort = sorter("flipSort", "profit")
P.ProfitSort, P.SetProfitSort = sorter("profitSort", "profit")

local function sortBy(list, s, value)
  table.sort(list, function(a, b)
    local x, y = value(a), value(b)
    if x ~= y then if s.desc then return x > y end return x < y end
    if a.name ~= b.name then return a.name < b.name end
    return a.id < b.id
  end)
end

local function money(c) return c and R.Money(c) or dim("—") end
local VERDICT_ORDER = { ah = 1, wait = 2, de = 3, vendor = 4, reagent = 5, keep = 6 }

-- Sell now: what your characters have, and the best way to turn each into gold (Core/Disenchant.lua DE.Uses)
local function sellList(all, view, planner)
  local out = {}
  local reagents = {}   -- this character's reagents and what it keeps stocked (Notifications)
  local ok, list = pcall(ns.Notify.Reagents)
  if ok then for _, r in ipairs(list or {}) do reagents[r.id] = true end end
  for id, n in pairs(ownedCounts()) do
    local sum = all[id]
    local uses = ns.Disenchant.Uses(id, sum, view)
    if uses then
      local kind = uses.best
      if planner[id] then
        kind = "keep"
      elseif reagents[id] then
        kind = "reagent"
      elseif kind == "ah" then
        local change = P.Change(sum)
        if change and change <= BELOW then kind = "wait" end
      end
      out[#out + 1] = { id = id, n = n, sum = sum, uses = uses, kind = kind, worth = uses.each * n }
    end
  end
  return out
end

local function sellRows(page, rows, list, match)
  local C = ns.Theme.C
  local cut = math.floor((ns.Disenchant.CUT[ns.Prices.View()] or 0.05) * 100 + 0.5)
  note(rows, ("What your characters have (bags, bank, mail) and the best way to sell it: the AH after its %d%% cut, a vendor, or disenchanting (its materials at their AH average). Wait: the AH pays %d%% or more under its 7-day average now.")
    :format(cut, -BELOW))
  if #list == 0 then note(rows, "Nothing you have has a price yet.") return page end
  rows[#rows + 1] = { type = "sorthead", sort = P.SellSort(), onSort = P.SetSellSort,
    labels = { lead = "AMOUNT", name = "ITEM", detail = "BEST", c1 = "AH NOW", c2 = "VENDOR", c3 = "DISENCHANT", num = "WORTH" },
    keys = { lead = "n", name = "name", detail = "kind", c1 = "ah", c2 = "vendor", c3 = "de", num = "worth" } }
  local shown = {}
  for _, e in ipairs(list) do
    local name = priceName(e.id)
    e.name, e.named = name or ("Item #" .. e.id), name ~= nil
    if match(e.name) then shown[#shown + 1] = e end
  end
  local s = P.SellSort()
  sortBy(shown, s, function(e)
    if s.key == "n" then return e.n end
    if s.key == "kind" then return -VERDICT_ORDER[e.kind] end
    if s.key == "ah" then return e.sum and e.sum.now or -1 end
    if s.key == "vendor" then return e.uses.vendor or -1 end
    if s.key == "de" then return e.uses.de or -1 end
    if s.key == "name" then return e.name end
    return e.worth
  end)
  local TEXT = {
    ah = U.Color(C.green.hex, "Post on the AH"), vendor = "Vendor", de = U.Color(C.purple.hex, "Disenchant"),
    keep = dim("Keep: the Planner needs it"), reagent = dim("Keep: a reagent you stock"),
  }
  for _, e in ipairs(shown) do
    local verdict = TEXT[e.kind]
    if e.kind == "wait" then
      verdict = U.Color(C.orange.hex, ("Wait: AH %d%% under its average"):format(-P.Change(e.sum)))
    end
    rows[#rows + 1] = { type = "entry", kind = "item", id = e.id, name = e.name, liveName = not e.named,
      lead = tostring(e.n), detail = verdict, c1 = money(e.sum and e.sum.now), c2 = money(e.uses.vendor),
      c3 = e.uses.de and ("≈ " .. R.Money(e.uses.de)) or dim("—"), num = R.Money(e.worth) }
  end
  return page
end

-- Vendor flips: what vendors sell for less than the AH pays after its cut
local FLIP_DAYS, FLIP_MARGIN = 2, 10   -- priced on this many of the last 7 days; profit this many percent of the cost
local function flipList(all, view)
  local cut = ns.Disenchant.CUT[view] or 0.05
  local ids = {}
  for id in pairs(R.Data().vendorBuy or {}) do ids[id] = true end
  for id in pairs(R.Data().sold or {}) do ids[id] = true end
  for id in pairs(ns.db and ns.db.vendorSeen or {}) do ids[id] = true end
  local out = {}
  for id in pairs(ids) do
    local sum = all[id]
    if sum and sum.now and (sum.days7 or 0) >= FLIP_DAYS and not ns.Prices.Hidden(id) then
      local cost = R.VendorPrice(id)
      local net = math.floor(sum.now * (1 - cut))
      if cost and cost > 0 and (net - cost) * 100 >= cost * FLIP_MARGIN then
        out[#out + 1] = { id = id, sum = sum, cost = cost, profit = net - cost,
          margin = math.floor((net - cost) / cost * 100 + 0.5) }
      end
    end
  end
  return out
end

local function flipRows(page, rows, list, match, view)
  local cut = math.floor((ns.Disenchant.CUT[view] or 0.05) * 100 + 0.5)
  note(rows, ("Vendors sell these for %d%% or more under what the AH pays after its %d%% cut (priced on %d or more of the last 7 days). Some vendors have little stock; the item's page says who sells it.")
    :format(FLIP_MARGIN, cut, FLIP_DAYS))
  if #list == 0 then note(rows, "None right now.") return page end
  rows[#rows + 1] = { type = "sorthead", sort = P.FlipSort(), onSort = P.SetFlipSort,
    labels = { name = "ITEM", detail = "MARGIN", c1 = "VENDOR", c2 = "AH NOW", c3 = "7-DAY AVG", num = "PROFIT EACH" },
    keys = { name = "name", detail = "margin", c1 = "cost", c2 = "now", c3 = "avg7", num = "profit" } }
  local shown = {}
  for _, e in ipairs(list) do
    local name = priceName(e.id)
    e.name, e.named = name or ("Item #" .. e.id), name ~= nil
    if match(e.name) then shown[#shown + 1] = e end
  end
  local s = P.FlipSort()
  sortBy(shown, s, function(e)
    if s.key == "margin" then return e.margin end
    if s.key == "cost" then return e.cost end
    if s.key == "now" then return e.sum.now end
    if s.key == "avg7" then return e.sum.avg7 or -1 end
    if s.key == "name" then return e.name end
    return e.profit
  end)
  local C = ns.Theme.C
  for _, e in ipairs(shown) do
    rows[#rows + 1] = { type = "entry", kind = "item", id = e.id, name = e.name, liveName = not e.named,
      detail = U.Color(C.green.hex, "+" .. e.margin .. "%"), c1 = R.Money(e.cost), c2 = R.Money(e.sum.now),
      c3 = money(e.sum.avg7), num = R.Money(e.profit) }
  end
  return page
end

-- Profit: what you sold against what you paid for it, per item; your gold day by day
local GOLD_ROWS = 14
local function profitList()
  local MB = ns.Mailbox
  local by = {}
  local function get(id)
    local e = by[id]
    if not e then e = { id = id, sold = 0, got = 0, bought = 0, paid = 0, at = 0 }; by[id] = e end
    return e
  end
  for _, s in ipairs(MB.Sales()) do
    if s.id then
      local e = get(s.id)
      e.sold, e.got = e.sold + (s.n or 1), e.got + s.price - (s.cut or 0)
      e.at = math.max(e.at, s.at or 0)
    end
  end
  for _, b in ipairs(MB.Purchases()) do
    local e = by[b.id]
    if e then e.bought, e.paid = e.bought + b.n, e.paid + b.paid end
  end
  local out = {}
  for _, e in pairs(by) do
    e.sellEach = math.floor(e.got / math.max(e.sold, 1) + 0.5)
    if e.bought > 0 then
      e.buyEach = math.floor(e.paid / e.bought + 0.5)
      e.profit = e.got - e.sold * e.paid / e.bought
    end
    out[#out + 1] = e
  end
  return out
end

local function profitRows(page, rows, list, match)
  local MB, C = ns.Mailbox, ns.Theme.C
  local function signed(c)
    c = math.floor(c + 0.5)
    return U.Color((c >= 0 and C.green or C.red).hex, R.SignedMoney(c))
  end
  for _, w in ipairs({ { "Last 7 days", 7 }, { "Last 30 days", 30 }, { "In all", nil } }) do
    local since = w[2] and (time() - w[2] * 86400) or nil
    local earned, spent = MB.Earned(since), MB.Spent(since)
    note(rows, ("%s: earned %s after the cut · spent %s · %s"):format(w[1], R.Money(earned), R.Money(spent),
      signed(earned - spent)))
  end

  local gold = ns.Characters.GoldHistory()
  if #gold > 0 then
    section(rows, "Gold on all your characters", nil, "the last amount of each day")
    for i = 1, math.min(#gold, GOLD_ROWS) do
      local d, v = gold[i][1], gold[i][2]
      local prev = gold[i + 1]
      rows[#rows + 1] = { type = "entry", kind = "info", id = 0, icon = ns.ICONS.prices,
        name = d == math.floor(time() / 86400) and "Today" or date("%a %d %b", ns.Characters.DayTime(d) + 43200),
        detail = prev and prev[1] == d - 1 and signed(v - prev[2]) or nil, num = R.Money(v) }
    end
  end

  section(rows, "Per item", nil, "sold, against what you paid for it")
  if #list == 0 then note(rows, "Nothing sold yet. Read from \"Auction successful\" mails when you open the mailbox.") return page end
  rows[#rows + 1] = { type = "sorthead", sort = P.ProfitSort(), onSort = P.SetProfitSort,
    labels = { lead = "SOLD", name = "ITEM", c1 = "BOUGHT AT", c2 = "SOLD AT", c3 = "PROFIT", num = "LAST SALE" },
    keys = { lead = "sold", name = "name", c1 = "buy", c2 = "sell", c3 = "profit", num = "at" } }
  local shown = {}
  for _, e in ipairs(list) do
    local name = priceName(e.id)
    e.name, e.named = name or ("Item #" .. e.id), name ~= nil
    if match(e.name) then shown[#shown + 1] = e end
  end
  local s = P.ProfitSort()
  sortBy(shown, s, function(e)
    if s.key == "sold" then return e.sold end
    if s.key == "buy" then return e.buyEach or -1 end
    if s.key == "sell" then return e.sellEach end
    if s.key == "at" then return e.at end
    if s.key == "name" then return e.name end
    return e.profit or -1e12
  end)
  for _, e in ipairs(shown) do
    rows[#rows + 1] = { type = "entry", kind = "item", id = e.id, name = e.name, liveName = not e.named,
      lead = tostring(e.sold), c1 = e.buyEach and R.Money(e.buyEach) or dim("not bought"), c2 = R.Money(e.sellEach),
      c3 = e.profit and signed(e.profit) or dim("—"), num = e.at > 0 and purchaseWhen(e.at) or "" }
  end
  return page
end

local function pricesPage(_, state)
  local PH = ns.Prices
  local page = { kind = "prices", id = 0, title = "AH prices", titleHex = "e6e8ec", rows = {}, noShare = true,
    iconTexture = ns.ICONS.prices }
  local rows = page.rows
  page.subtitle = PH.LABEL[PH.View()] .. " · every Auctionator scan · kept " .. PH.Keep() .. " days · click an item for its chart"
  if not Auctionator then
    note(rows, "Needs Auctionator: TOF keeps the prices its scans find.", "warn")
    return page
  end
  local view = PH.View()
  local markets = PH.Markets()
  if #markets > 1 then   -- which auction house
    local options = {}
    for _, key in ipairs(markets) do
      options[#options + 1] = { key = key, label = PH.LABEL[key], tint = ns.Theme.C[PH.COLOR[key]] }
    end
    rows[#rows + 1] = { type = "filter", key = "market", value = view, options = options,
      onPick = function(k) PH.SetView(k) end }
  end
  local all, fresh = PH.Summaries(view)
  if not fresh then PH.LoadSummaries(function() ns.Fire("PRICES_READY") end, view) end
  if not all then
    note(rows, "Reading the price history…")
    return page
  end

  local planner = plannerItems()
  local list, latest = {}, nil
  local made = crafts(all)
  local sells, flips, profits = sellList(all, view, planner), flipList(all, view), profitList()
  local counts = { all = 0, planner = 0, below = 0, above = 0, alerts = 0, crafts = #made,
    bought = #ns.Mailbox.Purchases(), sold = #ns.Mailbox.Sales(), sell = #sells, flips = #flips, profit = #profits }
  -- the name filter in the header: every list
  page.search = { text = state.priceSearch, onChange = function(t) state.priceSearch = t end }
  local want = (state.priceSearch or ""):lower()
  local function match(name) return want == "" or (name ~= nil and name:lower():find(want, 1, true) ~= nil) end
  local AL = ns.Alerts
  local filter = state.priceFilter or "all"
  counts.missing, counts.hidden = 0, 0
  local lastFull = PH.LastFull(view)
  local now = time()
  local function moves(id, sum, change, up)
    if change == nil or (sum.days7 or 0) < MOVE_DAYS then return false end
    if up then
      if change < ABOVE or (sum.qty or 0) < MOVE_QTY then return false end
    elseif change > BELOW then
      return false
    end
    return U.ItemQuality(id) ~= 0   -- grey: vendor trash
  end
  for id, sum in pairs(all) do
    if sum.now then
      local change = P.Change(sum)
      local tags
      if PH.Hidden(id) then
        tags = { hidden = true }
      else
        tags = { all = true, planner = planner[id],
          below = moves(id, sum, change, false), above = moves(id, sum, change, true), alerts = AL.Get(id) ~= nil,
          missing = lastFull ~= nil and sum.at ~= nil and sum.at < lastFull - SAME_RUN and sum.at >= now - MISSING_DAYS * 86400 }
      end
      for k, on in pairs(tags) do if on then counts[k] = counts[k] + 1 end end
      if tags[filter] then
        local name = priceName(id)
        if match(name or ("Item #" .. id)) then
          list[#list + 1] = { id = id, sum = sum, change = change, name = name or ("Item #" .. id), named = name ~= nil }
        end
      end
      if sum.at and (not latest or sum.at > latest) then latest = sum.at end
    end
  end

  note(rows, ("%d items · last scan %s · Change: now against the 7-day average. Below and Above: %d%% or more. Min and Max: lowest and highest ever seen.")
    :format(counts.all, latest and ns.Inventory.Ago(latest) or "never", ABOVE))
  for _, group in ipairs(PRICE_FILTERS) do
    local options = {}
    for _, f in ipairs(group) do
      if f[1] ~= "hidden" or counts.hidden > 0 or filter == "hidden" then
        options[#options + 1] = { key = f[1], label = f[2], count = counts[f[1]] }
      end
    end
    rows[#rows + 1] = { type = "filter", key = "prices", value = filter, options = options,
      onPick = function(k) state.priceFilter = k end }
  end
  if filter == "crafts" then return madeRows(page, rows, made, match) end
  if filter == "bought" then return boughtRows(page, rows, match) end
  if filter == "sold" then return soldRows(page, rows, match) end
  if filter == "sell" then return sellRows(page, rows, sells, match) end
  if filter == "flips" then return flipRows(page, rows, flips, match, view) end
  if filter == "profit" then return profitRows(page, rows, profits, match) end
  rows[#rows + 1] = { type = "sorthead", sort = P.PriceSort(), onSort = P.SetPriceSort,
    labels = { name = "ITEM", detail = "CHANGE", c1 = "7-DAY AVG", c2 = "30-DAY AVG", c3 = "MIN", c4 = "MAX", num = "NOW" },
    keys = { name = "name", detail = "change", c1 = "avg7", c2 = "avg30", c3 = "min", c4 = "max", num = "now" } }

  local s = P.PriceSort()
  local missing = s.desc and -1e12 or 1e12   -- items without one last
  local function value(e)
    if s.key == "now" then return e.sum.now end
    if s.key == "change" then return e.change or missing end
    if s.key == "avg7" then return e.sum.avg7 or missing end
    if s.key == "avg30" then return e.sum.avg30 or missing end
    if s.key == "min" then return e.sum.min or missing end
    if s.key == "max" then return e.sum.max or missing end
    return e.name
  end
  table.sort(list, function(a, b)
    local x, y = value(a), value(b)
    if x ~= y then if s.desc then return x > y end return x < y end
    if a.name ~= b.name then return a.name < b.name end
    return a.id < b.id
  end)

  if filter == "missing" then
    note(rows, lastFull and ("On the AH in the last %d days, not in the full scan of %s: nobody sells them now. Worth farming.")
      :format(MISSING_DAYS, date("%d %b %H:%M", lastFull)) or "Needs a full scan: do one in Auctionator, then look here.")
  elseif filter == "below" or filter == "above" then
    note(rows, ("Left out: grey items, items priced on fewer than %d of the last 7 days%s. Hide any other item from its AH price panel.")
      :format(MOVE_DAYS, filter == "above" and (", and items with fewer than " .. MOVE_QTY .. " up for sale") or ""))
  elseif filter == "hidden" then
    note(rows, "Left out of the other lists. Open an item and press Show in Prices on its AH price panel to bring it back.")
  end
  if #list == 0 then
    note(rows, (filter == "planner" and "Nothing in the Planner has an AH price yet.")
      or (filter == "alerts" and "No alerts. Set one on an item's AH price panel.") or "None.")
  end
  for _, e in ipairs(list) do
    local sum = e.sum
    if not sum.text then   -- formatted once per read of the summaries
      sum.text, sum.short = P.ChangeText(e.change), P.ShortMoney(sum.now)
      sum.avg7Text = sum.avg7 and P.ShortMoney(sum.avg7) or U.Color(ns.Theme.C.dim.hex, "—")
      sum.avg30Text = sum.avg30 and P.ShortMoney(sum.avg30) or U.Color(ns.Theme.C.dim.hex, "—")
      sum.minText = sum.min and P.ShortMoney(sum.min) or U.Color(ns.Theme.C.dim.hex, "—")
      sum.maxText = sum.max and P.ShortMoney(sum.max) or U.Color(ns.Theme.C.dim.hex, "—")
    end
    local old = sum.at and (now - sum.at) > 2 * 86400
    local target = AL.Get(e.id)
    local alert = target and sum.now <= target
    local detail = sum.text
    if filter == "alerts" and target then detail = sum.text .. " · alert " .. R.Money(target) end
    rows[#rows + 1] = { type = "entry", kind = "item", id = e.id, name = e.name, liveName = not e.named,
      detail = detail, c1 = sum.avg7Text, c2 = sum.avg30Text, c3 = sum.minText, c4 = sum.maxText, num = sum.short, tag = (alert and "Alert") or (old and ns.Inventory.Ago(sum.at):gsub(" ago", "")) or nil,
      tagGold = alert or nil }
  end
  return page
end

---------------------------------------------------------------------------------------------------------------------
-- Settings: one line of chips per setting. Everything here can also be done with a /db command.
---------------------------------------------------------------------------------------------------------------------
local function choice(rows, label, value, options, onPick)
  local opts = {}
  for _, o in ipairs(options) do opts[#opts + 1] = { key = o[1], label = o[2] } end
  rows[#rows + 1] = { type = "filter", key = "setting", label = label, value = value, options = opts, onPick = onPick }
end

local function settingsPage()
  local page = { kind = "settings", id = 0, title = "Settings", titleHex = "e6e8ec", rows = {}, noShare = true,
    iconTexture = ns.ICONS.settings }
  page.subtitle = ns.NAME .. " " .. (ns.VERSION or "") .. " · saved for every character on this account"
  local rows = page.rows
  local db = ns.db

  section(rows, "Opening it")
  local function keyText(action)
    local k = GetBindingKey and GetBindingKey(action)
    if not k then return "no key" end
    return GetBindingText and GetBindingText(k) or k
  end
  note(rows, "Open or close: " .. keyText("TOMEOFFOREVER_TOGGLE") .. " · Look up the item under the mouse: "
    .. keyText("TOMEOFFOREVER_LOOKUP") .. ". Change them in the game's Options, Keybindings, AddOns, Tome of Forever.")
  choice(rows, "Minimap button", (db.minimap and db.minimap.hide) and "off" or "on",
    { { "on", "Shown" }, { "off", "Hidden" } }, function(v) ns.MinimapButton.SetShown(v == "on") end)

  section(rows, "Chat")
  choice(rows, "Open chat links with", (db.openModifier or "SHIFT"):lower(),
    { { "shift", "Shift-click" }, { "alt", "Alt-click" }, { "ctrl", "Ctrl-click" }, { "none", "Off" } },
    function(v) db.openModifier = v:upper() end)
  choice(rows, "Answer with TOF", db.answerMenu and "on" or "off",
    { { "on", "In the name menu" }, { "off", "Off" } }, function(v) db.answerMenu = (v == "on") end)

  section(rows, "Planner")
  choice(rows, "Tracker on screen", ns.TrackerShown() and "on" or "off",
    { { "on", "Shown" }, { "off", "Hidden" } }, function(v) ns.SetTrackerShown(v == "on") end)
  choice(rows, "Tracker position", ns.TrackerLocked() and "locked" or "free",
    { { "free", "Drag to move" }, { "locked", "Locked" } }, function(v) ns.SetTrackerLocked(v == "locked") end)
  local gph = ns.Planner.GoldPerHour()
  choice(rows, "Your gold per hour", gph,
    { { 10 * 10000, "10g" }, { 25 * 10000, "25g" }, { 50 * 10000, "50g" }, { 100 * 10000, "100g" }, { 200 * 10000, "200g" } },
    function(v) ns.Planner.SetGoldPerHour(v) end)
  note(rows, "Buy or farm: the Planner buys when the AH costs less than the farming time is worth at this rate. "
    .. "Any other amount: type it in the Planner's title bar (now " .. (R.Money(gph) or "?") .. ").")

  choice(rows, "Count what you have on", db.countAlts and "all" or "this",
    { { "this", "This character" }, { "all", "All characters" } },
    function(v) db.countAlts = (v == "all") or nil; ns.Fire("INVENTORY_CHANGED") end)

  section(rows, "Map pins")
  choice(rows, "Style", db.pinStyle or "dots",
    { { "dots", "Dots" }, { "areas", "Areas" } }, function(v) db.pinStyle = v; ns.Map.Refresh() end)
  choice(rows, "Size", db.pinSize or "small",
    { { "small", "Small" }, { "medium", "Medium" }, { "large", "Large" } }, function(v) db.pinSize = v; ns.Map.Refresh() end)
  choice(rows, "Vendor icon", db.vendorIcon or "game",
    { { "game", "The game's" }, { "tof", "TOF's bag" } }, function(v) db.vendorIcon = v; ns.Map.Refresh() end)
  choice(rows, "Opacity", db.pinOpacity or 80,
    { { 60, "60%" }, { 80, "80%" }, { 100, "100%" } }, function(v) db.pinOpacity = v; ns.Map.Refresh() end)

  section(rows, "Tooltips and money")
  choice(rows, "TOF on item tooltips", ns.ItemTooltip.Enabled() and "on" or "off",
    { { "on", "Shown" }, { "off", "Off" } }, function(v) db.tooltipOff = (v == "off") or nil end)
  choice(rows, "Tooltip: disenchant and best sale", db.tooltipSellOff and "off" or "on",
    { { "on", "Shown" }, { "off", "Off" } }, function(v) db.tooltipSellOff = (v == "off") or nil end)
  choice(rows, "Money", db.moneyLetters and "letters" or "coins",
    { { "coins", "Coins" }, { "letters", "Letters (g s c)" } }, function(v) db.moneyLetters = (v == "letters") or nil end)

  section(rows, "Notifications")
  choice(rows, "Bell on screen", ns.Bell.Shown() and "on" or "off",
    { { "on", "Shown" }, { "off", "Hidden" } }, function(v) ns.Bell.SetShown(v == "on") end)
  choice(rows, "Bell position", ns.Bell.Locked() and "locked" or "free",
    { { "free", "Drag to move" }, { "locked", "Locked" } }, function(v) ns.Bell.SetLocked(v == "locked") end)
  note(rows, "What it tells you, the items you keep and buying them at vendors: on the Notifications tab.")

  section(rows, "Guild")
  choice(rows, "Share crate openings", ns.Opened.Sharing() and "on" or "off",
    { { "on", "Guild chat" }, { "off", "Off" } }, function(v) db.shareOff = (v == "off") or nil end)

  section(rows, "AH prices")
  choice(rows, "Record from Auctionator", ns.Prices.Recording() and "on" or "off",
    { { "on", "Every scan" }, { "off", "Off" } }, function(v) db.pricesOff = (v == "off") or nil end)
  choice(rows, "Keep", ns.Prices.Keep(),
    { { 30, "30 days" }, { 90, "90 days" }, { 180, "180 days" } }, function(v) db.priceKeep = v end)
  local st = ns.Prices.Status()
  note(rows, (Auctionator and ("%d items recorded, %d seen today, about %.1f MB saved."):format(st.items, st.today, st.bytes / 1048576))
    or "Needs Auctionator.")
  local alerts = ns.Alerts.Count()
  note(rows, (alerts == 0 and "No price alerts." or alerts == 1 and "1 price alert." or (alerts .. " price alerts."))
    .. " Set one on an item's AH price panel; the Prices tab lists them under Alerts.")

  section(rows, "Drop chances")
  note(rows, ns.Drops.Available() and "Wowhead's where TOF's database has them (quest items), else the CMaNGOS database."
    or "Only Wowhead's (quest items): install the TomeOfForever_Drops folder for the rest.",
    ns.Drops.Available() and nil or "warn")
  return page
end

---------------------------------------------------------------------------------------------------------------------
-- Notifications: what is worth a look now, and the reagents this character keeps with it
---------------------------------------------------------------------------------------------------------------------
local function notifsPage()
  local N = ns.Notify
  local page = { kind = "notifs", id = 0, title = "Notifications", titleHex = "e6e8ec", rows = {}, noShare = true,
    iconTexture = ns.ICONS.bell }
  local rows = page.rows
  local list = N.List()
  page.subtitle = (#list == 0 and "Nothing now" or (#list == 1 and "1 now" or (#list .. " now")))
    .. " · the bell on your screen counts them (Settings)"

  section(rows, "Now", #list)
  if #list == 0 then note(rows, "Nothing to look at.") end
  for _, n in ipairs(list) do
    rows[#rows + 1] = { type = "entry", kind = "info", id = 0, name = n.text, icon = n.icon,
      onClick = function()
        if n.open then ns.UI.Open(n.open[1], n.open[2]) elseif n.tab then ns.UI.ShowTab(n.tab) end
      end,
      onRemove = n.key and function() N.Dismiss(n.key) end or nil,
      removeTip = n.kind == "alerts" and "Dismiss · back if a scan finds it this cheap again" or "Dismiss" }
  end

  local C = ns.Theme.C
  local function keepRow(r)
    local e = P.ItemEntry(r.id, nil, tostring(r.have))
      or { type = "entry", kind = "item", id = r.id, name = "Item #" .. r.id, liveName = true, num = tostring(r.have) }
    if r.below then
      e.detail = ("in your bags %d · keep %s · tell me under %d"):format(r.have, r.keep and tostring(r.keep) or "—", r.below)
      if r.have < r.below then e.tag, e.tagColor = "Low", { C.red[1], C.red[2], C.red[3] } end
    else
      e.detail = U.Color(C.dim.hex, "off · in your bags " .. r.have)
    end
    e.onClick = function(row) ns.ReagentPopup.Toggle(row, r.id) end
    rows[#rows + 1] = e
  end

  -- reagents: this character's class; then the items you added
  local localized = UnitClass("player")
  local class = N.Class()
  local classOnes, added = {}, {}
  for _, r in ipairs(N.Reagents()) do
    if r.added then added[#added + 1] = r else classOnes[#classOnes + 1] = r end
  end
  section(rows, "Reagents" .. (U.Readable(localized) and localized and (" · " .. localized) or ""), #classOnes,
    "click one to set it · this character only")
  if #classOnes == 0 then
    note(rows, (class == "HUNTER" or class == "WARRIOR") and "Your class casts nothing that uses a reagent."
      or "No reagents known for your class.")
  end
  for _, r in ipairs(classOnes) do keepRow(r) end

  section(rows, "Other items to keep", #added, "this character only")
  for _, r in ipairs(added) do keepRow(r) end
  rows[#rows + 1] = { type = "entry", kind = "info", id = 0, name = "Add an item", icon = "Interface\\Buttons\\UI-PlusButton-Up",
    detail = U.Color(C.dim.hex, "food, water, arrows, poisons… anything you want to keep with you"),
    onClick = function(row) ns.AddItemPopup.Toggle(row) end }

  section(rows, "Buy at vendors")
  choice(rows, "Buy what you keep", N.BuyMode(),
    { { "low", "When low" }, { "always", "Always top up" }, { "off", "Off" } }, function(v) N.SetBuyMode(v) end)
  note(rows, "When a vendor that sells it opens: enough to have \"Keep with me\". When low: only under \"Tell me under\".")

  section(rows, "What TOF tells you")
  for _, k in ipairs(N.KINDS) do
    choice(rows, k.label, N.On(k.key) and "on" or "off", { { "on", "Shown" }, { "off", "Off" } },
      function(v) N.SetOn(k.key, v == "on") end)
  end
  choice(rows, "At login", N.LoginChat() and "on" or "off",
    { { "on", "In chat" }, { "off", "Off" } }, function(v) ns.db.loginRemindersOff = (v == "off") or nil end)
  return page
end

-- The Crafters tab: you as a crafter, the network, requests, the crafters heard from, the fees you paid
local function craftersPage()
  local CR = ns.Crafting
  local C = ns.Theme.C
  local page = { kind = "crafters", id = 0, title = "Crafters", titleHex = "e6e8ec", rows = {}, noShare = true,
    iconTexture = ns.ICONS.crafters }
  local rows = page.rows
  local reach = CR.Reach()
  page.subtitle = "TOF players who craft for others · "
    .. ((#reach == 0 and (CR.Network() == "off" and "network off" or "not in a guild")) or "your guild")

  section(rows, "You as a crafter", nil, "this character")
  choice(rows, "List me as a crafter", CR.Listed() and "on" or "off", { { "on", "On" }, { "off", "Off" } },
    function(v) CR.SetListed(v == "on") end)
  rows[#rows + 1] = { type = "entry", kind = "info", id = 0, name = "Your fee", icon = "Interface\\Icons\\INV_Misc_Coin_01",
    detail = CR.MyFee() and R.Money(CR.MyFee()) or dim("not set · click to set it"),
    onClick = function(row)
      ns.TextPopup.Toggle(row, { title = "YOUR FEE", label = "Per craft", money = true,
        text = CR.MyFee() and R.MoneyText(CR.MyFee()) or "", onCommit = function(v) CR.SetMyFee(v) end })
    end }
  rows[#rows + 1] = { type = "entry", kind = "info", id = 0, name = "Your note", icon = "Interface\\Icons\\INV_Misc_Note_01",
    detail = CR.MyNote() or dim("not set · \"mats + tip\", \"Mooncloth daily\""),
    onClick = function(row)
      ns.TextPopup.Toggle(row, { title = "YOUR NOTE", label = "Note", text = CR.MyNote() or "",
        onCommit = function(v) CR.SetMyNote(v) end })
    end }
  note(rows, "Listed: when a TOF player asks who can craft something you know, your TOF answers with your professions, "
    .. "fee, note and when its cooldown is ready. Requests for your recipes come to the bell.")

  section(rows, "Network")
  choice(rows, "Ask and answer through", CR.Network(), { { "guild", "Guild" }, { "off", "Off" } },
    function(v) CR.SetNetwork(v) end)
  choice(rows, "Trade helper", CR.TradeHelpOn() and "on" or "off", { { "on", "Shown" }, { "off", "Off" } },
    function(v) CR.SetTradeHelpOn(v == "on") end)
  note(rows, "Beside the trade window: what of your plan to hand a crafter, ticked off as it goes in.")

  local reqs = CR.RequestsForMe()
  section(rows, "Requests for your recipes", #reqs, "click one to whisper")
  if #reqs == 0 then note(rows, CR.Listed() and "None now." or "None now. While you are listed they come to the bell too.") end
  for _, q in ipairs(reqs) do
    local rec = R.Get(q.rid)
    local item = rec and rec.out and rec.out[1]
    local e = (item and P.ItemEntry(item)) or { type = "entry", kind = "info", id = 0, name = rec and rec.name or "?" }
    local bits = { "from " .. q.from }
    if q.fee and q.fee > 0 then bits[#bits + 1] = "fee " .. R.Money(q.fee) end
    if q.note then bits[#bits + 1] = "\"" .. q.note .. "\"" end
    bits[#bits + 1] = ns.Inventory.Ago(q.at)
    e.detail, e.tag = table.concat(bits, " · "), "Request"
    e.onClick = function() CR.Whisper(q.whisper) end
    rows[#rows + 1] = e
  end
  local my = CR.MyRequests()
  if #my > 0 then
    section(rows, "Your requests", #my, "open for 2 hours · click one to take it back")
    for _, q in ipairs(my) do
      local rec = R.Get(q.rid)
      local item = rec and rec.out and rec.out[1]
      local e = (item and P.ItemEntry(item)) or { type = "entry", kind = "info", id = 0, name = rec and rec.name or "?" }
      e.detail = "posted " .. (ns.Inventory.Ago(q.at) or "now") .. ((q.fee and q.fee > 0) and (" · fee " .. R.Money(q.fee)) or "")
      e.onClick = function() CR.CancelRequest(q.rid) end
      rows[#rows + 1] = e
    end
  end

  local list = CR.Crafters()
  section(rows, "Crafters", #list, "online first · click one to whisper")
  if #reach > 0 then
    rows[#rows + 1] = { type = "entry", kind = "info", id = 0, name = "Who's online?", icon = ns.ICONS.search,
      detail = dim("asks listed crafters to answer"),
      onClick = function() if CR.Who() then ns.Print("asked who's online to craft.") end end }
  end
  if #list == 0 then note(rows, "Nobody heard from yet. Ask on an item's page, or press Who's online.") end
  for _, c in ipairs(list) do rows[#rows + 1] = P.CrafterRow(c) end

  local paid = CR.Fees()
  section(rows, "Fees you paid", #paid, "from trades: materials given, the item back, gold paid")
  if #paid == 0 then note(rows, "None yet.") end
  for i = 1, math.min(#paid, 50) do rows[#rows + 1] = feeRow(paid[i], true) end
  return page
end

---------------------------------------------------------------------------------------------------------------------
-- Coming soon (Core/Soon.lua): in the game files, not seen in the game yet; and your finds to share (Core/Finds.lua)
---------------------------------------------------------------------------------------------------------------------
local SOON_GROUPS = {   -- item class -> filter; the rest is Other
  { key = "weapons", cls = 2, label = "Weapons" }, { key = "armor", cls = 4, label = "Armor" },
  { key = "recipes", cls = 9, label = "Recipes" }, { key = "quest", cls = 12, label = "Quest items" },
}
local function soonGroup(cls)
  for _, g in ipairs(SOON_GROUPS) do if g.cls == cls then return g.key end end
  return "other"
end
-- the filter chips: what isn't out yet by kind, then the placeholders, then what has been seen since the data
P.SOON_FILTERS = { { "all", "All" }, { "weapons", "Weapons" }, { "armor", "Armor" }, { "recipes", "Recipes" },
  { "quest", "Quest items" }, { "other", "Other" }, { "unfinished", "Unfinished" }, { "out", "Out now" } }

-- the table's order: item level, highest first, until a column is clicked
function P.SoonSort()
  ns.db.soonSort = ns.db.soonSort or { key = "ilvl", desc = true }
  return ns.db.soonSort
end
function P.SetSoonSort(key)
  local s = P.SoonSort()
  if s.key == key then s.desc = not s.desc else s.key, s.desc = key, false end
end

-- one item of the files (or revealed): what the table shows and sorts by
local function soonItem(id, info)
  local _, itemType, subType, equipLoc, _, classID = U.GetItemInfoInstant(id)
  local ilvl, req = info.ilvl, info.req
  if not ilvl then
    local _, _, _, l, r = U.GetItemInfo(id)
    ilvl, req = U.Plain(l), U.Plain(r)
  end
  local bits = {}
  if subType and subType ~= itemType then bits[#bits + 1] = subType elseif itemType then bits[#bits + 1] = itemType end
  if equipLoc and equipLoc ~= "" and _G[equipLoc] then bits[#bits + 1] = _G[equipLoc] end
  local cls = info.cls
  if (not cls or cls < 0) and type(classID) == "number" then cls = classID end
  return { id = id, info = info, name = R.ItemName(id) or info.name or ("Item #" .. id), type = table.concat(bits, " · "),
    ilvl = (type(ilvl) == "number" and ilvl > 1) and ilvl or 0, req = (type(req) == "number" and req > 1) and req or 0,
    group = soonGroup(cls), mine = ns.Soon.ForMe(info.classes),
    unfinished = info.kind == "files" and (info.ilvl or 0) <= 1 and (info.q or 0) == 0 }
end

-- This patch: the fields tools/gen_soon.py compares, as words
local PATCH_FIELD = { name = "name", quality = "quality", ilvl = "item level", req = "required level", bind = "binding",
  sell = "vendors pay", buy = "vendors ask", classes = "classes", unique = "how many you can have", speed = "speed",
  set = "item set", skill = "skill needed", stack = "stack size" }
local BIND_TEXT = { [0] = "none", "on pickup", "on equip", "on use", "quest item" }
local QUALITY_TEXT = { [0] = "Poor", "Common", "Uncommon", "Rare", "Epic", "Legendary", "Artifact", "Heirloom" }
local function patchValue(field, v)
  if field == "sell" or field == "buy" then return v == 0 and "nothing" or R.Money(v) end
  if field == "bind" then return BIND_TEXT[v] or tostring(v) end
  if field == "quality" then return QUALITY_TEXT[v] or tostring(v) end
  if field == "speed" then return ("%.2f"):format(v / 1000) end
  if field == "classes" then return v == -1 and "all" or "some" end
  return tostring(v)
end
local function patchText(list)
  local bits = {}
  for i = 1, #list, 3 do
    local f, a, b = list[i], list[i + 1], list[i + 2]
    if f == "stats" then bits[#bits + 1] = "stats changed"
    else bits[#bits + 1] = ("%s %s → %s"):format(PATCH_FIELD[f] or f, patchValue(f, a), patchValue(f, b)) end
  end
  return table.concat(bits, " · ")
end

local function patchRows(page, rows, d)
  local p = d.patch
  page.subtitle = "What build " .. tostring(d.build) .. " changed on items" .. (d.prev and (", against " .. d.prev) or "")
  if not p then note(rows, "Needs the build before; the next data update has it.") return page end
  local function byName(list)
    table.sort(list, function(a, b) if a.name ~= b.name then return a.name < b.name end return a.id < b.id end)
    return list
  end
  local added, changed, removed = {}, {}, {}
  for _, id in ipairs(p.added or {}) do added[#added + 1] = { id = id, name = R.ItemName(id) or ("Item #" .. id) } end
  for id, list in pairs(p.changed or {}) do
    changed[#changed + 1] = { id = id, name = R.ItemName(id) or ("Item #" .. id), text = patchText(list) }
  end
  for id, name in pairs(p.removed or {}) do removed[#removed + 1] = { id = id, name = name } end
  if #added + #changed + #removed == 0 then note(rows, "No item changed.") return page end
  if #changed > 0 then
    section(rows, "Changed", #changed)
    for _, e in ipairs(byName(changed)) do
      rows[#rows + 1] = { type = "entry", kind = "item", id = e.id, name = e.name, liveName = R.ItemName(e.id) == nil,
        detail = e.text }
    end
  end
  if #added > 0 then
    section(rows, "New", #added)
    for _, e in ipairs(byName(added)) do
      rows[#rows + 1] = { type = "entry", kind = "item", id = e.id, name = e.name, liveName = R.ItemName(e.id) == nil,
        tag = "New" }
    end
  end
  if #removed > 0 then
    section(rows, "Removed", #removed)
    for _, e in ipairs(byName(removed)) do
      rows[#rows + 1] = { type = "entry", kind = "info", id = 0, name = e.name, icon = "Interface\\Icons\\INV_Misc_QuestionMark",
        detail = dim("#" .. e.id) }
    end
  end
  return page
end

-- Raid loot: every boss TOF knows loot of, from your kills and TOF players' shared finds, by instance
local function raidRows(page, rows, all)
  page.subtitle = "What bosses dropped: your kills, and what TOF players shared"
  local bosses, empty = {}, 0
  for _, b in ipairs(all) do if next(b.items) then bosses[#bosses + 1] = b else empty = empty + 1 end end
  if empty > 0 then
    note(rows, ("%d boss%s killed with no loot read yet: loot the boss's corpse after the kill and TOF reads it.")
      :format(empty, empty == 1 and "" or "es"))
  end
  if #bosses == 0 then
    note(rows, "No boss loot yet. Kill a raid or dungeon boss and TOF keeps what it gave; Share your finds adds yours to everyone's.")
    return page
  end
  for _, b in ipairs(bosses) do
    local bits = {}
    if b.zone then bits[#bits + 1] = b.zone end
    bits[#bits + 1] = b.kills == 1 and "1 kill" or (b.kills .. " kills")
    if b.players > 0 then bits[#bits + 1] = b.players == 1 and "1 player" or (b.players .. " players") end
    if b.mine > 0 and b.players > 0 then bits[#bits + 1] = "you " .. b.mine end
    local list = {}
    for it, n in pairs(b.items) do list[#list + 1] = { it = it, n = n } end
    table.sort(list, function(x, y) if x.n ~= y.n then return x.n > y.n end return x.it < y.it end)
    section(rows, b.name or ("Encounter #" .. b.id), #list, table.concat(bits, " · "))
    for _, x in ipairs(list) do
      rows[#rows + 1] = anyItemEntry(x.it, nil, killRate(x.n, b.kills))
    end
  end
  return page
end

local function soonPage(_, state)
  state = state or {}
  local SN, F = ns.Soon, ns.Finds
  local d = SN.Data()
  local page = { kind = "soon", id = 0, title = "Coming soon", titleHex = "e6e8ec", rows = {}, noShare = true,
    iconTexture = ns.ICONS.soon }
  local rows = page.rows
  if not d then
    note(rows, "The Coming soon data isn't installed.", "warn")
    return page
  end
  page.subtitle = "In the game files, not seen in the game yet · game files of build " .. tostring(d.build)

  -- which view: Coming soon, This patch, Raid loot
  local view = ns.db.soonView or "soon"
  local p = d.patch
  local nPatch = 0
  if p then
    nPatch = #(p.added or {})
    for _ in pairs(p.changed or {}) do nPatch = nPatch + 1 end
    for _ in pairs(p.removed or {}) do nPatch = nPatch + 1 end
  end
  local bosses = ns.Looted.Bosses()
  local withLoot = 0
  for _, b in ipairs(bosses) do if next(b.items) then withLoot = withLoot + 1 end end
  rows[#rows + 1] = { type = "filter", key = "soonview", value = view,
    options = { { key = "soon", label = "Coming soon" }, { key = "patch", label = "This patch", count = nPatch },
      { key = "raid", label = "Raid loot", count = withLoot } },
    onPick = function(k) ns.db.soonView = (k ~= "soon") and k or nil end }
  if view == "patch" then return patchRows(page, rows, d) end
  if view == "raid" then return raidRows(page, rows, bosses) end
  local filter = state.soonFilter or "all"
  local classes = ns.db.soonClasses or "all"

  -- every item, sorted into the filters
  local list, counts = {}, {}
  for _, f in ipairs(P.SOON_FILTERS) do counts[f[1]] = 0 end
  local function add(e)
    if classes == "mine" and not e.mine then return end
    local key
    if e.how then key = "out" elseif e.unfinished then key = "unfinished" else key = e.group end
    counts[key] = counts[key] + 1
    if key ~= "out" and key ~= "unfinished" then counts.all = counts.all + 1 end
    if filter == key or (filter == "all" and key ~= "out" and key ~= "unfinished") then list[#list + 1] = e end
  end
  local revealed = SN.Revealed()
  local function consider(id, info)
    local e = soonItem(id, info)
    local how, find = SN.Seen(id)
    if how then
      e.how = SN.SEEN_TEXT[how]
      if how == "found" and find and SN.HOW_TEXT[find.how] then e.how = SN.HOW_TEXT[find.how] end
      if how == "shared" and find and SN.HOW_TEXT[find[1]] then
        e.how = ("%s · %d TOF player%s"):format(SN.HOW_TEXT[find[1]], find[2], find[2] == 1 and "" or "s")
      end
    end
    e.status = e.how or (revealed[id] and "Revealed") or (info.new and "New") or ""
    add(e)
  end
  for id in pairs(d.items) do consider(id, SN.Info(id)) end
  for id in pairs(d.server) do consider(id, SN.Info(id)) end
  local locked = 0
  for _, id in ipairs(d.locked) do
    if revealed[id] then consider(id, SN.Info(id)) else locked = locked + 1 end
  end

  -- your finds, and the locked items: above the table, so they are never at the end of a long list
  local n = F.Counts()
  local bits = {}
  local function count(v, one, many) if v > 0 then bits[#bits + 1] = v .. " " .. (v == 1 and one or many) end end
  count(n.items, "item", "items")
  count(n.bosses, "boss", "bosses")
  count(n.vendors, "vendor price", "vendor prices")
  count(n.recipes, "recipe", "recipes")
  count(n.revealed, "revealed", "revealed")
  count(n.drops, "NPC's drops", "NPCs' drops")
  count(n.writs, "writ", "writs")
  local copied = F.Copied()
  rows[#rows + 1] = { type = "entry", kind = "info", id = 0, name = "Share your finds", icon = ns.ICONS.links,
    detail = dim((#bits > 0 and table.concat(bits, ", ") or "nothing yet")
      .. (copied and (" · copied " .. (ns.Inventory.Ago(copied) or "now")) or "") .. " · click to copy the line and the form's link"),
    onClick = function()
      ns.Welcome.ShowLink({ { "Your finds", F.Export() }, { "Paste it at", F.FORM } }, "Share your finds")
    end }
  if locked > 0 then
    local asking, left = SN.Asking()
    rows[#rows + 1] = { type = "entry", kind = "info", id = 0, name = locked .. " locked",
      icon = ns.ICONS.search,
      detail = dim(asking and ("asking the server · " .. left .. " left")
        or "details encrypted or held back · TOF asks the server once a day · click to ask now"),
      onClick = function() SN.StartAsking(true) end }
  end
  rows[#rows + 1] = { type = "spacer" }

  local opts = {}
  for _, f in ipairs(P.SOON_FILTERS) do
    if counts[f[1]] > 0 or f[1] == "all" or f[1] == filter then
      opts[#opts + 1] = { key = f[1], label = f[2], count = counts[f[1]] }
    end
  end
  rows[#rows + 1] = { type = "filter", key = "soon", value = filter, options = opts,
    onPick = function(k) state.soonFilter = k end }
  rows[#rows + 1] = { type = "filter", key = "setting", label = "Classes", value = classes,
    options = { { key = "all", label = "All classes" }, { key = "mine", label = "Yours" } },
    onPick = function(k) ns.db.soonClasses = (k == "mine") and "mine" or nil end }

  if #list == 0 then
    note(rows, filter == "out" and "Nothing seen yet. What you loot, see linked or on the AH moves here."
      or "None.")
    return page
  end
  rows[#rows + 1] = { type = "sorthead", sort = P.SoonSort(), onSort = P.SetSoonSort,
    labels = { name = "ITEM", detail = "TYPE", c1 = "ILVL", c2 = "REQ", c5 = filter == "out" and "SEEN" or nil },
    keys = { name = "name", detail = "type", c1 = "ilvl", c2 = "req" } }
  local s = P.SoonSort()
  local function value(e)
    if s.key == "ilvl" then return e.ilvl end
    if s.key == "req" then return e.req end
    if s.key == "type" then return e.type end
    return e.name
  end
  table.sort(list, function(a, b)
    local x, y = value(a), value(b)
    if x ~= y then if s.desc then return x > y end return x < y end
    if a.name ~= b.name then return a.name < b.name end
    return a.id < b.id
  end)
  for _, e in ipairs(list) do
    rows[#rows + 1] = { type = "entry", kind = "item", id = e.id, name = e.name, liveName = R.ItemName(e.id) == nil,
      detail = e.type, c1 = e.ilvl > 0 and tostring(e.ilvl) or dim("—"), c2 = e.req > 0 and tostring(e.req) or dim("—"),
      c5 = (filter == "out" and e.how) or nil, tag = (e.status == "New" or e.status == "Revealed") and e.status or nil }
  end
  return page
end

---------------------------------------------------------------------------------------------------------------------
-- Writs tab: Craftsman's Writs (Core/Writs.lua) and Waylaid Crates
---------------------------------------------------------------------------------------------------------------------
function P.WritSort()
  ns.db.writSort = ns.db.writSort or { key = "cost", desc = false }
  return ns.db.writSort
end
function P.SetWritSort(key)
  local s = P.WritSort()
  if s.key == key then s.desc = not s.desc else s.key, s.desc = key, false end
end

local WRIT_FACTION = { Alliance = "Azeroth Commerce Authority", Horde = "Durotar Supply and Logistics" }
local WRIT_PREFIX = "^Craftsman's Writ: "

local function writRows(page, rows, state, match)
  local WR, C = ns.Writs, ns.Theme.C
  local me = ns.Inventory.Get()
  local faction = me and WRIT_FACTION[me.faction]
  page.subtitle = "Craftsman's Writs: once per character"
  note(rows, ("A writ asks for crafted items; turn it in for %s reputation (Journeyman 175, Expert 225, Artisan 300) and a coin pouch. Each writ counts once per character. Buying the items works too.")
    :format(faction or "Azeroth Commerce Authority or Durotar Supply and Logistics"))
  if not (me and me.writsRead) then note(rows, "Reading which writs this character has done…") end

  local status, skill, tier = state.writStatus or "todo", state.writSkill or "all", state.writTier or "all"
  local list, skills, tiers = {}, {}, {}
  local counts = { todo = 0, done = 0, all = 0 }
  local unknown = false
  for _, item in ipairs(WR.All()) do
    local e = WR.Info(item)
    if e and #e.needs > 0 then
      local done = WR.Done(e.quest) == true
      local name = (R.ItemName(item) or e.name or ("Item #" .. item)):gsub(WRIT_PREFIX, "")
      local x = { id = item, e = e, done = done, name = name, skill = e.skill or "Other", tier = e.tier or 0 }
      if match(name) then
        counts.all = counts.all + 1
        counts[done and "done" or "todo"] = counts[done and "done" or "todo"] + 1
        if status == "all" or (status == "done") == done then
          skills[x.skill] = (skills[x.skill] or 0) + 1
          tiers[x.tier] = (tiers[x.tier] or 0) + 1
          if (skill == "all" or skill == x.skill) and (tier == "all" or tier == x.tier) then list[#list + 1] = x end
        end
      end
    end
  end

  rows[#rows + 1] = { type = "filter", key = "writstatus", value = status,
    options = { { key = "todo", label = "Not done", count = counts.todo }, { key = "done", label = "Done", count = counts.done },
      { key = "all", label = "All", count = counts.all } },
    onPick = function(k) state.writStatus = k end }
  local opts = { { key = "all", label = "All professions" } }
  local names = {}
  for k in pairs(skills) do names[#names + 1] = k end
  table.sort(names)
  for _, k in ipairs(names) do opts[#opts + 1] = { key = k, label = k, count = skills[k] } end
  rows[#rows + 1] = { type = "filter", key = "writskill", value = skill, options = opts,
    onPick = function(k) state.writSkill = k end }
  local topts = { { key = "all", label = "All tiers" } }
  for t = 1, 5 do
    if tiers[t] then topts[#topts + 1] = { key = t, label = ns.Writs.TIER_NAME[t], count = tiers[t] } end
  end
  rows[#rows + 1] = { type = "filter", key = "writtier", value = tier, options = topts,
    onPick = function(k) state.writTier = k end }

  if #list == 0 then
    note(rows, (status == "done" and "None done yet.") or (status == "todo" and counts.done > 0 and counts.todo == 0
      and "All done on this character.") or "None.")
    return page
  end
  local s = P.WritSort()
  for _, x in ipairs(list) do
    local e = x.e
    x.cost = WR.Cost(e)
    x.writ = R.AuctionPrice(e.item)
    local npc = e.npcs[1]
    x.npc = npc and D.Name("npc", npc) or ""
    x.count = 0
    for _, n in ipairs(e.needs) do
      if n[2] then x.count = x.count + n[2] else unknown = true end
    end
  end
  rows[#rows + 1] = { type = "sorthead", sort = s, onSort = P.SetWritSort,
    labels = { name = "WRIT", detail = "PROFESSION", c1 = "ASKS FOR", c2 = "ITEMS COST", c3 = "WRIT ON AH", c4 = "REP", c5 = "TURN IN" },
    keys = { name = "name", detail = "skill", c1 = "count", c2 = "cost", c3 = "writ", c4 = "rep", c5 = "npc" } }
  sortBy(list, s, function(x)
    if s.key == "skill" then return x.skill end
    if s.key == "count" then return x.count end
    if s.key == "cost" then return x.cost or math.huge end
    if s.key == "writ" then return x.writ or math.huge end
    if s.key == "rep" then return x.e.rep or 0 end
    if s.key == "npc" then return x.npc end
    return x.name
  end)
  for _, x in ipairs(list) do
    local e = x.e
    local bits = {}
    for _, n in ipairs(e.needs) do bits[#bits + 1] = (n[2] and ("x" .. n[2]) or "x?") end
    local one = #e.needs == 1
    rows[#rows + 1] = { type = "entry", kind = "item", id = one and e.needs[1][1] or e.item, name = x.name,
      detail = x.skill .. (x.tier > 0 and (" · " .. ns.Writs.TIER_NAME[x.tier]) or ""),
      c1 = table.concat(bits, " "), c2 = money(x.cost), c3 = money(x.writ), c4 = e.rep and ("+" .. e.rep) or dim("—"),
      c5 = x.npc ~= "" and x.npc or dim("—"),
      tag = x.done and "Done" or nil, tagColor = x.done and { C.green[1], C.green[2], C.green[3] } or nil }
  end
  if unknown then
    note(rows, "x?: the game files don't say how many. TOF reads it from your quest log while you hold the writ; Share your finds passes it on.")
  end
  return page
end

local function crateRows(page, rows, state, match)
  local WR, C = ns.Writs, ns.Theme.C
  local d = WR.Data()
  page.subtitle = "Waylaid Crates: fill one, hand it in for Merchant's Favor"
  local takers = {}
  for _, npc in ipairs(WR.CrateTakers()) do
    local n = D.Npc(npc)
    if n and n.name then
      local _, zone = D.MainZone("npc", npc)
      takers[#takers + 1] = n.name .. (zone and (" (" .. zone .. ")") or "")
    end
  end
  note(rows, "Waylaid Crates drop from mobs. Use one to read its label: it becomes one of these kinds. Fill it with one bundle, then hand the sealed crate in"
    .. (#takers > 0 and (": " .. table.concat(takers, ", ")) or "") .. ".")
  local unread = R.Have(d.waylaid)
  local sealed = 0
  for item in pairs(d.sealed) do sealed = sealed + R.Have(item) end
  if unread > 0 or sealed > 0 then
    local bits = {}
    if unread > 0 then bits[#bits + 1] = unread .. " unread" end
    if sealed > 0 then bits[#bits + 1] = sealed .. " sealed, ready to hand in" end
    note(rows, "You have " .. table.concat(bits, ", ") .. ".", "good")
  end

  local tier, mine = state.crateTier or "all", state.crateMine == true
  local all, tiers, owned = WR.Crates(), {}, 0
  local list = {}
  for _, c in ipairs(all) do
    c.haveCrate = R.Have(c.item)
    if c.haveCrate > 0 then owned = owned + 1 end
    local hit = match(c.name)
    if not hit then
      for _, b in ipairs(c.bundles) do if match(R.ItemName(b.item)) then hit = true break end end
    end
    if hit and (not mine or c.haveCrate > 0) then
      tiers[c.tier] = (tiers[c.tier] or 0) + 1
      if tier == "all" or tier == c.tier then list[#list + 1] = c end
    end
  end
  local topts = { { key = "all", label = "All tiers" } }
  for t = 1, 5 do
    if tiers[t] then topts[#topts + 1] = { key = t, label = WR.TIER_NAME[t], count = tiers[t] } end
  end
  rows[#rows + 1] = { type = "filter", key = "cratetier", value = tier, options = topts,
    onPick = function(k) state.crateTier = k end }
  rows[#rows + 1] = { type = "filter", key = "setting", label = "Crates", value = mine and "mine" or "all",
    options = { { key = "all", label = "Every kind" }, { key = "mine", label = "Yours", count = owned } },
    onPick = function(k) state.crateMine = k == "mine" end }
  if #list == 0 then note(rows, mine and "You have no labeled crates." or "None.") return page end

  local green = { C.green[1], C.green[2], C.green[3] }
  for _, c in ipairs(list) do
    local hint = WR.TIER_NAME[c.tier] .. (c.quality == 2 and " · crafted" or "")
    if c.haveCrate > 0 then hint = hint .. " · you have " .. c.haveCrate end
    section(rows, c.name, nil, hint)
    for _, b in ipairs(c.bundles) do
      local e = anyItemEntry(b.item)
      e.lead = tostring(b.count)
      e.c1 = b.have > 0 and ("have " .. b.have) or dim("have 0")
      e.num = money(b.cost)
      if b.have >= b.count then e.tag, e.tagColor = "Ready", green
      elseif b == c.cheapest then e.tag, e.tagGold = "Cheapest", true end
      rows[#rows + 1] = e
    end
  end
  return page
end

local function writsPage(_, state)
  state = state or {}
  local WR = ns.Writs
  local page = { kind = "writs", id = 0, title = "Writs", titleHex = "e6e8ec", rows = {}, noShare = true,
    iconTexture = ns.ICONS.writs }
  local rows = page.rows
  local d = WR.Data()
  if not d then note(rows, "The writ data isn't installed.", "warn") return page end
  local view = ns.db.writsView or "writs"
  local nCrates = 0
  for _ in pairs(d.crates) do nCrates = nCrates + 1 end
  rows[#rows + 1] = { type = "filter", key = "writsview", value = view,
    options = { { key = "writs", label = "Craftsman's Writs", count = #WR.All() },
      { key = "crates", label = "Waylaid Crates", count = nCrates } },
    onPick = function(k) ns.db.writsView = (k ~= "writs") and k or nil end }
  page.search = { text = state.writSearch, onChange = function(t) state.writSearch = t end }
  local want = (state.writSearch or ""):lower()
  local function match(name) return want == "" or (name ~= nil and name:lower():find(want, 1, true) ~= nil) end
  if view == "crates" then return crateRows(page, rows, state, match) end
  return writRows(page, rows, state, match)
end

local BUILDERS = { item = itemPage, npc = npcPage, object = objectPage, quest = questPage, bank = bankPage, prices = pricesPage,
  settings = settingsPage, chars = charsPage, notifs = notifsPage, crafters = craftersPage, soon = soonPage,
  writs = writsPage }

-- state: per page view state (craft tree open/closed, chosen recipe); kept by the view
function P.Build(kind, id, state)
  local b = BUILDERS[kind]
  return b and b(id, state) or nil
end

-- Second line for a search result
function P.ResultDetail(kind, id)
  if kind == "item" then
    local _, itemType, subType = U.GetItemInfoInstant(id)
    local s = "Item"
    if itemType then s = s .. " · " .. itemType end
    if subType and subType ~= itemType then s = s .. ", " .. subType end
    return s
  elseif kind == "npc" then
    local npc = D.Npc(id)
    if not npc then return "NPC" end
    local bits = { "NPC" }
    if npc.subName and npc.subName ~= "" then bits[#bits + 1] = "<" .. npc.subName .. ">" end
    bits[#bits + 1] = D.LevelText(npc.minLevel, npc.maxLevel, npc.rank)
    local _, zone = D.MainZone("npc", id)
    bits[#bits + 1] = zone
    return table.concat(bits, " · "), P.NpcShape(id, npc)
  elseif kind == "object" then
    local _, zone = D.MainZone("object", id)
    return zone and ("Object · " .. zone) or "Object"
  elseif kind == "quest" then
    local q = D.Quest(id)
    if not q then return "Quest" end
    local bits = { "Quest", D.QuestLevelText(q) }
    if type(q.zoneOrSort) == "number" and q.zoneOrSort > 0 then bits[#bits + 1] = D.ZoneName(q.zoneOrSort) end
    return table.concat(bits, " · ")
  end
end
