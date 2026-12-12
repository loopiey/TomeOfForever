-- Recipes (Data/Recipes.lua, built on first use), the reagent tree, what you have, prices, and the recipes
-- this character knows (read while a profession window is open, kept per character).
local _, ns = ...

local D, U = ns.Data, ns.Util
local R = {}
ns.Recipes = R

local data              -- the generated table
local usedIn            -- reagent itemID -> { recipeIDs }
local applyLive         -- (below) what the profession window showed, over the generated table

local function load()
  if not data then
    data = ns.LoadRecipeData and ns.LoadRecipeData() or { recipes = {}, byItem = {}, skills = {}, lines = {}, vendorBuy = {}, names = {} }
    ns.LoadRecipeData = nil
    applyLive(data)
  end
  return data
end

function R.Data() return load() end
function R.Build() return load().build end
function R.Get(recipeID) return load().recipes[recipeID] end
function R.SkillName(skill) return load().skills[skill] end

-- recipeIDs that make itemID (shared list: don't change it)
function R.For(itemID) return load().byItem[itemID] end

-- recipeIDs that use itemID as a reagent
function R.UsedIn(itemID)
  if not usedIn then
    usedIn = {}
    for rid, rec in pairs(load().recipes) do
      for _, r in ipairs(rec.reagents) do
        local list = usedIn[r[1]]
        if list then list[#list + 1] = rid else usedIn[r[1]] = { rid } end
      end
    end
    for _, list in pairs(usedIn) do table.sort(list) end
  end
  return usedIn[itemID]
end

---------------------------------------------------------------------------------------------------------------------
-- Gathered materials: herbs, ore, leather, enchanting materials (by item class, from the client tables)
---------------------------------------------------------------------------------------------------------------------
R.GATHER_SKILL = { herb = "Herbalism", ore = "Mining", skin = "Skinning", de = "Disenchant" }

-- Does this recipe only turn one gathered thing into another (ore into a bar, scraps into leather, small shards
-- into a large one)? Then the item still counts as gathered. One reagent only: the client files salt under
-- leather too, and hide + salt is a real Leatherworking craft. (Bronze from copper and tin is a Mining recipe,
-- so it still shows Mining.)
local function isConversion(rid, kind)
  local rec = R.Get(rid)
  return #rec.reagents == 1 and load().gather[rec.reagents[1][1]] == kind
end

-- "herb", "ore", "skin" or "de" when the item's real source is gathering, else nil. A real craft from other
-- materials (a cured hide needs salt) is not gathering.
function R.Gather(itemID)
  local kind = load().gather[itemID]
  if not kind then return nil end
  local list = R.For(itemID)
  if list then
    for _, rid in ipairs(list) do
      if not isConversion(rid, kind) then return nil end
    end
  end
  return kind
end

-- A swap: one reagent in, the same count out, on a cooldown or named Transmute (Earth to Water). Not a real
-- source when the item also drops: you farm essences, the transmute only trades one for another.
local function isSwap(rid)
  local rec = R.Get(rid)
  if #rec.reagents ~= 1 or rec.reagents[1][2] ~= rec.out[2] then return false end
  return rec.cd ~= nil or (rec.name or ""):find("^Transmute") ~= nil
end

local function hasNaturalSource(itemID)
  local info = D.Item(itemID)
  for _, key in ipairs({ "npcDrops", "objectDrops", "itemDrops", "vendors", "questRewards" }) do
    local t = info[key]
    if type(t) == "table" and #t > 0 then return true end
  end
  return false
end

-- Is crafting only the second way to get it? Gathered materials, and items whose every recipe is a swap while
-- they also drop, sell or come from a quest. These open on their sources, and their recipe stays closed.
local secondary = {}
function R.CraftIsSecondary(itemID)
  local v = secondary[itemID]
  if v ~= nil then return v end
  v = false
  local list = R.For(itemID)
  if list then
    if R.Gather(itemID) then
      v = true
    else
      local allSwaps = true
      for _, rid in ipairs(list) do if not isSwap(rid) then allSwaps = false break end end
      v = allSwaps and hasNaturalSource(itemID)
    end
  end
  secondary[itemID] = v
  return v
end

-- An item name even when the database doesn't have it (Forever-only reagents)
function R.ItemName(itemID)
  return D.Name("item", itemID) or load().names[itemID] or (ns.Soon and ns.Soon.Name(itemID))
end

---------------------------------------------------------------------------------------------------------------------
-- Known recipes (per character)
---------------------------------------------------------------------------------------------------------------------
function R.Known(recipeID)
  local k = ns.char and ns.char.known
  return k and k[recipeID] == true or false
end

-- Has this character ever opened this profession here (so "not known" means something)?
function R.Scanned(skill)
  local s = ns.char and ns.char.scanned
  return s and s[skill] ~= nil or false
end

---------------------------------------------------------------------------------------------------------------------
-- Machines: Forever's camp workstations that some recipes need nearby (Hide of the Wild: a Sewing Machine). Each
-- profession's, from 125-140 and 300 (the camp objects that only help, like the Rock Garden, are not here). Which
-- recipe needs one: learned from the game (the profession window's requirements, the recipe's tooltip) or set on
-- the item page; ns.db.machines[recipeID] = the machine's itemID, or false for none. Each machine is crafted
-- (TOF's recipe data has them all).
---------------------------------------------------------------------------------------------------------------------
R.MACHINES = {
  [171] = { 279970, 279990 },   -- Alchemy: Fermenter, Alchemy Laboratory
  [164] = { 279988, 279955 },   -- Blacksmithing: Anvil, Master Forge
  [165] = { 279941, 279945 },   -- Leatherworking: Tanning Rack, Sewing Machine
  [197] = { 279943, 279959 },   -- Tailoring: Spinning Wheel, Loom
  [333] = { 279987 },           -- Enchanting: Arcane Forge
  [202] = { 279989 },           -- Engineering: Anarchist's Workbench
  [186] = { 279952 },           -- Mining: Molten Foundry
  [185] = { 279982 },           -- Cooking: Iron Oven
  [129] = { 279951 },           -- First Aid: Plague Doctor's Laboratory
}
R.MACHINE_NAMES = {
  [279970] = "Fermenter", [279990] = "Alchemy Laboratory", [279988] = "Anvil", [279955] = "Master Forge",
  [279941] = "Tanning Rack", [279945] = "Sewing Machine", [279943] = "Spinning Wheel", [279959] = "Loom",
  [279987] = "Arcane Forge", [279989] = "Anarchist's Workbench", [279952] = "Molten Foundry", [279982] = "Iron Oven",
  [279951] = "Plague Doctor's Laboratory",
}
local MACHINE_SKILL = {}
for skill, ids in pairs(R.MACHINES) do for _, id in ipairs(ids) do MACHINE_SKILL[id] = skill end end

-- the machines of a profession (a list), or nil
function R.MachineFor(skill) return R.MACHINES[skill] end
function R.IsMachine(itemID) return MACHINE_SKILL[itemID] ~= nil end

local function machines()
  ns.db.machines = ns.db.machines or {}
  return ns.db.machines
end

-- one of the recipe's profession's machines named in a line of text (not in the recipe that makes the machine)
local function machineIn(text, rid)
  if type(text) ~= "string" or not U.Readable(text) then return nil end
  local rec = R.Get(rid)
  for _, id in ipairs((rec and R.MACHINES[rec.skill]) or {}) do
    if text:find(R.MACHINE_NAMES[id], 1, true) and not (rec.out and rec.out[1] == id) then return id end
  end
end

-- learned: a machine the game names for this recipe (never overwrites what you set)
local function learn(rid, id)
  if id and ns.db and machines()[rid] == nil then
    machines()[rid] = id
    return true
  end
end

-- the recipe's tooltip, read once per session
local tipRead = {}
local function fromTooltip(rid)
  if tipRead[rid] then return end
  tipRead[rid] = true
  local TI = C_TooltipInfo
  if not (TI and TI.GetSpellByID) then return end
  local ok, data = pcall(TI.GetSpellByID, rid)
  if not ok or type(data) ~= "table" then return end
  for i, line in ipairs(data.lines or {}) do
    if i > 1 then   -- the first line is the recipe's name
      learn(rid, machineIn(line.leftText, rid) or machineIn(line.rightText, rid))
    end
  end
end

-- the machine this recipe needs (its itemID), or nil (none, or not known). What you set on the item page wins,
-- then the recipe data (the game's tables: rec.machine), then what the game showed.
function R.Machine(rid)
  if not (rid and ns.db) then return nil end
  local rec = R.Get(rid)
  if not (rec and R.MACHINES[rec.skill]) then return nil end
  local set = machines()[rid]
  if set == nil and rec.machine then return rec.machine end
  if set == nil then fromTooltip(rid) end
  return machines()[rid] or nil
end

-- the machine's itemID as a string, "none" (you said so) or "unknown"
function R.MachineState(rid)
  local m = R.Machine(rid)
  if ns.db and machines()[rid] == false then return "none" end
  return m and tostring(m) or "unknown"
end

-- v: a machine's itemID (number or string), "none" or "unknown"
function R.SetMachine(rid, v)
  local rec = R.Get(rid)
  if not rec then return end
  local id = tonumber(v)
  if id and MACHINE_SKILL[id] == rec.skill then machines()[rid] = id
  elseif v == "none" then machines()[rid] = false
  else machines()[rid] = nil; tipRead[rid] = true end
  ns.Fire("PLAN_CHANGED")
end

-- the profession window's requirements for a recipe ({ name, met }), on clients that have them
local function fromWindow(T, rid)
  if not T.GetRecipeRequirements then return end
  local ok, reqs = pcall(T.GetRecipeRequirements, rid)
  if not ok or type(reqs) ~= "table" then return end
  for _, q in ipairs(reqs) do
    if type(q) == "table" then learn(rid, machineIn(q.name, rid)) end
  end
end

---------------------------------------------------------------------------------------------------------------------
-- What the game shows: each recipe's reagents and yield, read from the profession window (GetRecipeSchematic).
-- The server can change a recipe that the client files (TOF's data) still have the old way, and a patch lands before
-- TOF's data does. What the window showed wins until the game patches (then it is read again the next time the window
-- opens). Kept account-wide, only where it differs from the data: ns.db.liveRecipes[recipeID] = { r = {{itemID, n}...},
-- o = {itemID, n}? (nil: the data's), b = game build, skill?, name? (a recipe the data doesn't have) }.
---------------------------------------------------------------------------------------------------------------------
local base = {}         -- recipeID -> the data's own { reagents, out } where the window's replaced them
local liveRead = {}     -- recipeID -> true once read this session

local function readable(v) return (type(v) == "number" and U.Readable(v)) and v or nil end
local function buildOf(s) return tonumber(type(s) == "string" and s:match("(%d+)$") or s) or 0 end
local function gameBuild() return buildOf(select(2, GetBuildInfo())) end

local function liveStore()
  ns.db.liveRecipes = ns.db.liveRecipes or {}
  return ns.db.liveRecipes
end

-- byItem lists are shared with callers: replace them, never change one
local function byItemAdd(d, item, rid)
  local old, list = d.byItem[item] or {}, {}
  for _, r in ipairs(old) do if r == rid then return end list[#list + 1] = r end
  list[#list + 1] = rid
  table.sort(list)
  d.byItem[item] = list
end
local function byItemRemove(d, item, rid)
  local old, list = d.byItem[item], {}
  if not old then return end
  for _, r in ipairs(old) do if r ~= rid then list[#list + 1] = r end end
  d.byItem[item] = #list > 0 and list or nil
end

-- put one recipe back to the data's own (nothing to undo when the window never changed it)
local function restore(d, rid)
  local b, rec = base[rid], d.recipes[rid]
  if not (b and rec) then return end
  if b.added then
    byItemRemove(d, rec.out[1], rid)
    d.recipes[rid] = nil
  else
    if rec.out[1] ~= b.out[1] then byItemRemove(d, rec.out[1], rid); byItemAdd(d, b.out[1], rid) end
    rec.reagents, rec.out, rec.live = b.reagents, b.out, nil
  end
  base[rid] = nil
end

local function applyOne(d, rid, lv)
  restore(d, rid)
  local rec = d.recipes[rid]
  if not rec then
    if not (lv.skill and lv.o) then return end   -- a recipe the data lacks: needs its profession and what it makes
    d.recipes[rid] = { skill = lv.skill, name = lv.name, reagents = lv.r, out = lv.o, live = true }
    base[rid] = { added = true }
    byItemAdd(d, lv.o[1], rid)
    return
  end
  base[rid] = { reagents = rec.reagents, out = rec.out }
  rec.reagents, rec.live = lv.r, true
  if lv.o and lv.o[1] ~= rec.out[1] then byItemRemove(d, rec.out[1], rid); byItemAdd(d, lv.o[1], rid) end
  if lv.o then rec.out = lv.o end
end

local function resetCaches() usedIn = nil; secondary = {} end

-- at load: what the window showed on this game build (once, when the saved data is there)
local liveApplied = false
applyLive = function(d)
  if liveApplied or not ns.db then return end
  liveApplied = true
  local store, now = liveStore(), gameBuild()
  for rid, lv in pairs(store) do
    if lv.b ~= now then store[rid] = nil else applyOne(d, rid, lv) end
  end
end

local function sameList(a, b)
  if #a ~= #b then return false end
  local seen = {}
  for _, r in ipairs(a) do seen[r[1]] = r[2] end
  for _, r in ipairs(b) do if seen[r[1]] ~= r[2] then return false end end
  return true
end

-- the window's recipe: reagents {{itemID, n}...}, out {itemID, n} or nil (enchants make no item), name
local function schematic(T, rid)
  local ok, s = pcall(T.GetRecipeSchematic, rid, false)
  if not ok or type(s) ~= "table" or type(s.reagentSlotSchematics) ~= "table" or s.isRecraft then return nil end
  local basic = Enum and Enum.CraftingReagentType and Enum.CraftingReagentType.Basic or 1
  local list = {}
  for _, slot in ipairs(s.reagentSlotSchematics) do
    if slot.reagentType == nil or slot.reagentType == basic then
      local first = type(slot.reagents) == "table" and slot.reagents[1]
      local id, n = first and readable(first.itemID), readable(slot.quantityRequired)
      if not (id and n) then return nil end      -- a slot TOF can't read: don't guess
      if n > 0 then list[#list + 1] = { id, n } end
    end
  end
  if #list == 0 then return nil end
  local out
  local item, lo, hi = readable(s.outputItemID), readable(s.quantityMin), readable(s.quantityMax)
  if item and item > 0 and lo and hi and lo > 0 then out = { item, lo, hi } end
  return list, out, type(s.name) == "string" and U.Readable(s.name) and s.name or nil
end

-- read one recipe: true when what TOF uses for it changed
local function readLive(T, rid, skill)
  liveRead[rid] = true
  local list, out, name = schematic(T, rid)
  if not list then return false end
  local d, store = load(), liveStore()
  local b = base[rid] or d.recipes[rid]
  local was = store[rid]
  local lv
  if b and not b.added then
    local outSame = not out or (out[1] == b.out[1] and b.out[2] >= out[2] and b.out[2] <= out[3])
    if not (sameList(list, b.reagents) and outSame) then
      lv = { r = list, b = gameBuild(), o = (not outSame) and { out[1], math.floor((out[2] + out[3]) / 2 + 0.5) } or nil }
    end
  elseif out and skill then
    lv = { r = list, b = gameBuild(), o = { out[1], math.floor((out[2] + out[3]) / 2 + 0.5) }, skill = skill, name = name }
  end
  if not lv then
    if was then store[rid] = nil; restore(d, rid); return true end
    return false
  end
  local changed = not (was and sameList(was.r, lv.r) and ((was.o and was.o[1]) == (lv.o and lv.o[1])))
  store[rid] = lv
  if changed then applyOne(d, rid, lv) end
  return changed
end

-- the profession the window shows (its parent line when Forever gives a child line)
local function windowSkill(T)
  local info = T.GetBaseProfessionInfo and T.GetBaseProfessionInfo()
  local id = type(info) == "table" and readable(info.professionID)
  return id and (load().lines[id] or id) or nil
end

local liveQueue, liveQueued, liveRunning, liveChanged = {}, {}, false, 0
local LIVE_STEP = 40      -- recipes read per frame

local function liveStep()
  local T = C_TradeSkillUI
  local skill = windowSkill(T)
  for _ = 1, LIVE_STEP do
    local rid = table.remove(liveQueue)
    if not rid then break end
    if not liveRead[rid] and readLive(T, rid, skill) then liveChanged = liveChanged + 1 end
  end
  if #liveQueue > 0 then C_Timer.After(0, liveStep) return end
  liveRunning = false
  if liveChanged > 0 then
    resetCaches()
    ns.Print(("%d recipes differ from TOF's data; using the profession window's."):format(liveChanged))
    liveChanged = 0
    ns.Fire("KNOWN_CHANGED")
    ns.Fire("PLAN_CHANGED")
  end
end

local function queueLive(T, ids)
  if not T.GetRecipeSchematic then return end
  for _, id in ipairs(ids) do
    if not (liveRead[id] or liveQueued[id]) then liveQueued[id] = true; liveQueue[#liveQueue + 1] = id end
  end
  if not liveRunning and #liveQueue > 0 then liveRunning = true; C_Timer.After(0, liveStep) end
end

-- did the reagents shown come from the profession window?
function R.IsLive(recipeID) local rec = R.Get(recipeID) return rec and rec.live or false end

local scanQueued = false
local function scan()
  scanQueued = false
  local T = C_TradeSkillUI
  if not T or not T.GetAllRecipeIDs or not T.GetRecipeInfo then return end
  if (T.IsTradeSkillLinked and T.IsTradeSkillLinked()) or (T.IsTradeSkillGuild and T.IsTradeSkillGuild()) then return end
  local ids = T.GetAllRecipeIDs()
  if type(ids) ~= "table" or #ids == 0 then return end
  local known = ns.char.known
  local recipes = load().recipes
  local skills = {}
  local added = 0
  for _, id in ipairs(ids) do
    local info = T.GetRecipeInfo(id)
    local rec = recipes[id]
    if rec and R.MACHINES[rec.skill] then fromWindow(T, id) end
    if info and info.learned then
      if not known[id] then added = added + 1 end
      known[id] = true
      if rec then skills[rec.skill] = true end
    end
  end
  for skill in pairs(skills) do ns.char.scanned[skill] = time() end
  if added > 0 then ns.Fire("KNOWN_CHANGED") end
  queueLive(T, ids)
end

local function queueScan()
  if scanQueued or not ns.char then return end
  scanQueued = true
  C_Timer.After(0, scan)   -- once, after the window has filled its list
end

ns.Listen("LOADED", function()
  if data then applyLive(data); resetCaches() end   -- the data was built before the saved variables were there
  ns.char.known = ns.char.known or {}
  ns.char.scanned = ns.char.scanned or {}
  for _, ev in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_DATA_SOURCE_CHANGED", "NEW_RECIPE_LEARNED" }) do
    ns.On(ev, queueScan)
  end
end)

---------------------------------------------------------------------------------------------------------------------
-- Have and prices
---------------------------------------------------------------------------------------------------------------------
local function itemCount(itemID, bank)
  local count = (C_Item and C_Item.GetItemCount) or GetItemCount
  local n = count and count(itemID, bank, false, bank) or 0
  return (type(n) == "number" and U.Readable(n)) and n or 0
end

-- in your bags now
function R.BagCount(itemID) return itemCount(itemID, false) end

-- in your bank: what the client knows, or what Tome of Forever saw on your last visit, whichever is more (the bank only
-- changes while it is open, and then the saved copy is fresh)
function R.BankCount(itemID)
  local client = itemCount(itemID, true) - itemCount(itemID, false)
  local saved = ns.Inventory and ns.Inventory.Bank(itemID) or 0
  return math.max(client, saved, 0)
end

-- What you have: this character's bags, bank and mailbox; with "Count what you have on: All characters" (Settings,
-- Planner) every other character's too.
function R.Have(itemID)
  local mail = ns.Inventory and ns.Inventory.Mail(itemID) or 0
  local n = R.BagCount(itemID) + R.BankCount(itemID) + mail
  if ns.db and ns.db.countAlts and ns.Inventory then
    for _, alt in ipairs(ns.Inventory.Alts(itemID)) do n = n + alt.count end
  end
  return n
end

local CALLER = ns.KEY

-- Auctionator's public API only. nil without Auctionator or without a scan of this item.
function R.AuctionPrice(itemID)
  local api = Auctionator and Auctionator.API and Auctionator.API.v1
  if not api or not api.GetAuctionPriceByItemID then return nil end
  local ok, price = pcall(api.GetAuctionPriceByItemID, CALLER, itemID)
  if ok and type(price) == "number" and price > 0 then return price end
  return nil
end

-- days since Auctionator last saw it on the AH (0 = today), nil when never or over 21 days
function R.AuctionAge(itemID)
  local api = Auctionator and Auctionator.API and Auctionator.API.v1
  if not api or not api.GetAuctionAgeByItemID then return nil end
  local ok, days = pcall(api.GetAuctionAgeByItemID, CALLER, itemID)
  if ok and type(days) == "number" then return days end
  return nil
end

function R.HasAuctionator()
  local api = Auctionator and Auctionator.API and Auctionator.API.v1
  return api ~= nil and api.GetAuctionPriceByItemID ~= nil
end

-- the vendor price per unit, when a vendor sells it: TOF's data says so (vendors players recorded), a vendor you
-- opened did (ns.db.vendorSeen), or the database lists one. The client tables' price, else what that vendor asked.
function R.VendorPrice(itemID)
  local d = load()
  local seen = ns.db and ns.db.vendorSeen and ns.db.vendorSeen[itemID]
  local sold = (d.sold and d.sold[itemID]) or seen
  if not sold then
    local vendors = D.Get("item", itemID, "vendors")
    sold = type(vendors) == "table" and #vendors > 0
  end
  if not sold then return nil end
  return d.vendorBuy[itemID] or (seen and math.floor(seen.p + 0.5))
end

-- what a vendor asks, as the vendor shows it: price, count (count > 1 for things sold several at a time, arrows)
function R.VendorOffer(itemID)
  local p = R.VendorPrice(itemID)
  if not (p and p > 0) then return nil end
  local st = load().vendorStack and load().vendorStack[itemID]
  if st then return st[1], st[2] end
  return p, 1
end

-- money as shown in TOF: every coin, never rounded (147g 11s 88c), in the game's gold, silver and copper coins
-- (Settings: or letters). nil for nil.
local COIN = { g = "|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:1:0|t", s = "|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:1:0|t", c = "|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:1:0|t" }
local LETTER = { g = "g", s = "s", c = "c" }
local function coins(copper, marks)
  copper = math.floor(copper + 0.5)
  local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
  local parts = {}
  if g > 0 then parts[#parts + 1] = g .. marks.g end
  if s > 0 or (g > 0 and c > 0) then parts[#parts + 1] = s .. marks.s end
  if c > 0 or #parts == 0 then parts[#parts + 1] = c .. marks.c end
  return table.concat(parts, " ")
end
function R.Money(copper)
  if not copper then return nil end
  return coins(copper, (ns.db and ns.db.moneyLetters) and LETTER or COIN)
end
R.MoneyFull = R.Money

-- a gain or a loss: "+1g 5s", "-30s"
function R.SignedMoney(copper)
  if not copper then return nil end
  return (copper < 0 and "-" or "+") .. R.Money(math.abs(copper))
end

-- the cheaper of vendor and AH, and where: price, "vendor"|"ah"
function R.BuyPrice(itemID)
  local v, a = R.VendorPrice(itemID), R.AuctionPrice(itemID)
  if v and (not a or v <= a) then return v, "vendor" end
  if a then return a, "ah" end
  return nil
end

-- what a vendor pays for it
function R.SellPrice(itemID)
  local sell = select(11, U.GetItemInfo(itemID))
  if type(sell) == "number" and sell > 0 then return sell end
  return nil
end

-- 1g 10s 5c, every coin in letters: for text typed in or sent to chat (chat shows no icons)
function R.MoneyText(copper)
  if not copper then return nil end
  return coins(copper, LETTER)
end

---------------------------------------------------------------------------------------------------------------------
-- Choosing a recipe and the tree
---------------------------------------------------------------------------------------------------------------------
-- The recipe for itemID to show: one you know first, then the lowest skill. avoid = items already on the path,
-- so transmute circles (Earth -> Water -> Earth) never loop.
function R.Pick(itemID, avoid)
  local list = R.For(itemID)
  if not list then return nil end
  local best, bestScore
  for _, rid in ipairs(list) do
    local rec = R.Get(rid)
    local loops = false
    if avoid then
      for _, r in ipairs(rec.reagents) do if avoid[r[1]] then loops = true break end end
    end
    if not loops then
      local score = (R.Known(rid) and 0 or 100000) + (rec.rank or rec.yellow or 0)
      if not bestScore or score < bestScore then best, bestScore = rid, score end
    end
  end
  return best
end

local MAX_DEPTH = 6

-- Should a crafted reagent open up by default? Same profession as its parent, or a recipe you know.
-- Gathered materials (bars, leather from scraps) and dropped ones with only a transmute stay closed: you farm
-- them, the arrow still opens them.
function R.ExpandByDefault(parentSkill, rid)
  local rec = R.Get(rid)
  if not rec or R.CraftIsSecondary(rec.out[1]) then return false end
  return rec.skill == parentSkill or R.Known(rid)
end

--[[ The reagent tree for count of itemID.
  node = { item, need, have, lack, depth, key, recipe?, yield?, crafts?, skill?, open?, children = {node...} }
  have comes out of one shared pool, so an item used in two branches isn't counted twice. Crafted reagents
  break down for what you lack only. expand(node, parent) -> bool decides whether a crafted reagent breaks down
  (default R.ExpandByDefault). totals = { [itemID] = { need, have, lack } } over the leaves (what to gather/buy).
  pool: what is left of each item's Have, shared between several trees (the Planner's goals); fresh when nil.
  showCovered(node) -> bool: an open reagent you already have enough of still shows its recipe (the item page, when
  you open it yourself). Those reagents are covered = true: greyed, nothing lacks, and they stay out of totals. ]]
function R.Tree(itemID, count, expand, recipeID, pool, showCovered, extras)
  pool = pool or {}
  local function take(item, n)
    if pool[item] == nil then pool[item] = R.Have(item) end
    local got = math.min(pool[item], n)
    pool[item] = pool[item] - got
    return got
  end
  local totals = {}
  local function addTotal(node)
    local t = totals[node.item]
    if not t then t = { need = 0, have = 0, lack = 0 }; totals[node.item] = t end
    t.need, t.have, t.lack = t.need + node.need, t.have + node.have, t.lack + node.lack
  end

  local root
  local function build(item, need, depth, path, parent, forced, covered)
    local node = { item = item, need = need, children = {}, depth = depth, covered = covered or nil }
    node.key = parent and (parent.key .. "/" .. item) or tostring(item)   -- stable path, for open/closed state
    if depth == 0 then
      node.have, node.lack = 0, need      -- the goal itself: make all of it
    elseif covered then
      node.have, node.lack = math.min(R.Have(item), need), 0   -- shown only: takes nothing from the pool
    else
      node.have = take(item, need)
      node.lack = need - node.have
    end
    local rid = forced or R.Pick(item, path)
    if rid and depth < MAX_DEPTH then
      local rec = R.Get(rid)
      node.recipe, node.skill, node.yield = rid, rec.skill, rec.out[2]
      local open = depth == 0
      if not open then
        if expand then open = expand(node, parent) else open = R.ExpandByDefault(parent.skill, rid) end
      end
      node.open = open
      if open and node.lack > 0 then
        node.crafts = math.ceil(node.lack / math.max(rec.out[2], 1))
        path[item] = true
        for _, r in ipairs(rec.reagents) do
          node.children[#node.children + 1] = build(r[1], r[2] * node.crafts, depth + 1, path, node)
        end
        if depth == 0 then
          for _, x in ipairs(extras or {}) do
            local c = build(x[1], x[2], 1, path, node)
            c.machine = R.IsMachine(x[1]) or nil
            node.children[#node.children + 1] = c
          end
        end
        path[item] = nil
      elseif open and node.lack == 0 and showCovered and showCovered(node) then
        -- you have enough: what it is made of, for one batch of what you need, greyed
        node.crafts = math.ceil(node.need / math.max(rec.out[2], 1))
        node.coveredBreakdown = true
        path[item] = true
        for _, r in ipairs(rec.reagents) do
          node.children[#node.children + 1] = build(r[1], r[2] * node.crafts, depth + 1, path, node, nil, true)
        end
        path[item] = nil
      end
    end
    if depth > 0 and not node.covered and (#node.children == 0 or node.coveredBreakdown) then addTotal(node) end
    return node
  end
  root = build(itemID, count or 1, 0, {}, nil, recipeID)
  return root, totals
end
