-- The public API: _G.TomeOfForever.API (the global is ns.KEY). Documented in API.md.
-- Read-only apart from OpenItem and AddGoal. Every table it returns is a fresh copy, safe to keep or change.
-- Additive changes keep `version`; changed behavior bumps it.
local _, ns = ...

local D, R = ns.Data, ns.Recipes

local API = { version = 1 }

local function copy(t)
  if type(t) ~= "table" then return t end
  local o = {}
  for k, v in pairs(t) do o[k] = copy(v) end
  return o
end

local function isId(v) return type(v) == "number" and v > 0 and v % 1 == 0 end

--- true once the database addon is there with the right contract; every other call returns nil until then.
function API.IsReady() return D.ready == true and not ns.disabled end

--- recipeIDs (spell IDs) that create itemID, or nil.
function API.GetRecipesFor(itemID)
  if not isId(itemID) then return nil end
  return copy(R.For(itemID))
end

--- reagents of a recipe: { {itemID, count}, ... }, then a description of the recipe:
--- { itemID = made, count = made per craft, skillLineID, skillName, rank (to learn, may be nil), yellow, grey,
---   cooldown (seconds, may be nil), taughtBy = { itemIDs }, known = bool (this character), name }
function API.GetReagents(recipeID)
  if not isId(recipeID) then return nil end
  local rec = R.Get(recipeID)
  if not rec then return nil end
  return copy(rec.reagents), {
    itemID = rec.out[1], count = rec.out[2], skillLineID = rec.skill, skillName = R.SkillName(rec.skill),
    rank = rec.rank, yellow = rec.yellow, grey = rec.grey, cooldown = rec.cd, taughtBy = copy(rec.teach),
    known = R.Known(recipeID), name = rec.name,
  }
end

local function exportNode(node)
  local out = {
    itemID = node.item, need = node.need, have = node.have, lack = node.lack,
    recipeID = node.recipe, crafts = node.crafts, yield = node.yield, reagents = {},
  }
  for i, child in ipairs(node.children) do out.reagents[i] = exportNode(child) end
  return out
end

--- The reagent tree for count of itemID (bags and bank count as have, crafted reagents broken down for what you
--- lack). A crafted reagent breaks down when it is the same profession as its parent or a recipe you know, as on the
--- item page; expandAll = true breaks down every crafted reagent (transmutes included).
--- tree: { itemID, need, have, lack, recipeID?, crafts?, yield?, reagents = { tree... } }
--- totals: { [itemID] = { need, have, lack } } of what is left to gather or buy. nil when nothing crafts it.
function API.GetReagentTree(itemID, count, expandAll)
  if not isId(itemID) or not R.For(itemID) then return nil end
  if not isId(count) then count = 1 end
  local root, totals = R.Tree(itemID, count, expandAll and function() return true end or nil)
  return exportNode(root), copy(totals)
end

--- Where an item comes from (the database): { drops = {npcIDs}, objects = {objectIDs}, vendors = {npcIDs},
--- quests = {questIDs}, containers = {itemIDs}, startsQuest = questID?, recipes = {recipeIDs}? }
function API.GetSources(itemID)
  if not isId(itemID) or not D.ready then return nil end
  local info = D.Item(itemID)
  return {
    drops = copy(info.npcDrops) or {}, objects = copy(info.objectDrops) or {}, vendors = copy(info.vendors) or {},
    quests = copy(info.questRewards) or {}, containers = copy(info.itemDrops) or {},
    startsQuest = info.startQuest, recipes = copy(R.For(itemID)),
  }
end

--- AH price in copper from Auctionator's last scan, or nil (no Auctionator, or no scan of this item).
function API.GetPrice(itemID)
  if not isId(itemID) then return nil end
  return R.AuctionPrice(itemID)
end

--- Has this character learned the recipe? (Known after its profession window was opened once.)
function API.IsRecipeKnown(recipeID)
  if not isId(recipeID) then return false end
  return R.Known(recipeID)
end

--- Open the item's page in the Tome of Forever window.
function API.OpenItem(itemID)
  if not isId(itemID) then return false end
  ns.UI.Open("item", itemID)
  return true
end

--- Add an item to this character's goals (count defaults to 1): a new goal for count, or an existing one
--- raised by count. A goal is reached when bags and bank hold its count; then it leaves the list.
function API.AddGoal(itemID, count)
  if not isId(itemID) or not ns.char then return false end
  if not isId(count) then count = 1 end
  return ns.Goals.Add("item", itemID, count)
end

local global = _G[ns.KEY]
if type(global) ~= "table" then
  global = {}
  _G[ns.KEY] = global
end
global.API = API
