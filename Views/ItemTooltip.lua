-- TOF's lines on the game's item tooltips (bags, bank, the auction house, loot, chat links): what the Planner needs,
-- which of your other characters hold it, its AH 7-day average, what vendors sell it for, what it disenchants into and
-- the best way to sell it. Settings: Tooltips.
-- Added after the game fills the tooltip (TooltipDataProcessor, or OnTooltipSetItem on older clients): nothing of
-- Blizzard's is replaced.
local _, ns = ...

local U, R = ns.Util, ns.Recipes
local TT = {}
ns.ItemTooltip = TT

local LABEL = { 0.88, 0.71, 0.30 }
local VALUE = { 0.90, 0.91, 0.93 }
local MAX_ALTS = 3
local BEST = { ah = "on the AH", vendor = "to a vendor", de = "disenchanted" }

function TT.Enabled() return not (ns.db and ns.db.tooltipOff) end

-- what the Planner needs of each item (goals and their shopping list), built again after goals or bags change
local needs, stale = nil, true
local function plannerNeeds()
  if stale or not needs then
    needs, stale = {}, false
    local ok, plan = pcall(ns.Planner.Build)
    if ok and type(plan) == "table" then
      for _, g in ipairs(plan.goals or {}) do needs[g.item] = (needs[g.item] or 0) + (g.want or 0) end
      for _, r in ipairs(plan.rows or {}) do needs[r.item] = (needs[r.item] or 0) + (r.need or 0) end
    end
  end
  return needs
end
for _, name in ipairs({ "GOALS_CHANGED", "INVENTORY_CHANGED", "KNOWN_CHANGED" }) do
  ns.Listen(name, function() stale = true end)
end

-- a Craftsman's Writ: done by you, and which of your characters still can; a Waylaid Crate kind: its cheapest fill
local function writLines(out, id)
  local WR = ns.Writs
  local e = WR and WR.Info(id)
  if e then
    local done = WR.Done(e.quest)
    if done ~= nil then out[#out + 1] = { "Writ", done and "done on this character" or "not done on this character" } end
    local alts = WR.AltsNotDone(e.quest)
    if #alts > 0 then
      local bits = {}
      for i = 1, math.min(#alts, MAX_ALTS) do
        local hex = U.ClassHex(alts[i].class)
        bits[#bits + 1] = hex and U.Color(hex, alts[i].name) or alts[i].name
      end
      if #alts > MAX_ALTS then bits[#bits + 1] = "+" .. (#alts - MAX_ALTS) end
      out[#out + 1] = { "Not done on", table.concat(bits, ", ") }
    end
    return
  end
  local c = WR and WR.Crate(id)
  if c and c.cheapest then
    local b = c.cheapest
    out[#out + 1] = { "Cheapest fill", ("%d %s · %s"):format(b.count, R.ItemName(b.item) or ("#" .. b.item), R.Money(b.cost)) }
  end
end

-- the lines for an item: { { label, value }, ... }
function TT.Lines(id)
  local out = {}
  local need = plannerNeeds()[id]
  if need and need > 0 then out[#out + 1] = { "Planner", ("need %d · have %d"):format(need, R.Have(id)) } end
  local alts = ns.Inventory.Alts(id)
  if #alts > 0 then
    local bits = {}
    for i = 1, math.min(#alts, MAX_ALTS) do
      local a = alts[i]
      local hex = U.ClassHex(a.class)
      bits[#bits + 1] = (hex and U.Color(hex, a.name) or a.name) .. " " .. a.count
    end
    if #alts > MAX_ALTS then bits[#bits + 1] = "+" .. (#alts - MAX_ALTS) end
    out[#out + 1] = { "Other characters", table.concat(bits, ", ") }
  end
  local sum = Auctionator and ns.Prices and ns.Prices.Summary(id)
  if sum then
    if sum.avg7 then
      local change = ns.Pages.Change(sum)
      out[#out + 1] = { "AH 7-day average", R.Money(sum.avg7)
        .. ((change and change ~= 0) and ("  now " .. ns.Pages.ChangeText(change)) or "") }
    end
  end
  local uses = not (ns.db and ns.db.tooltipSellOff) and ns.Disenchant.Uses(id, sum or nil)
  if uses and uses.de then out[#out + 1] = { "Disenchant", "≈ " .. R.Money(uses.de) } end
  if uses and ((uses.ah and 1 or 0) + (uses.vendor and 1 or 0) + (uses.de and 1 or 0)) >= 2 then
    out[#out + 1] = { "Best sold", BEST[uses.best] .. " · " .. R.Money(uses.each) }
  end
  local price, count = R.VendorOffer(id)
  if price then out[#out + 1] = { "Vendors sell it for", R.Money(price) .. (count > 1 and (" / " .. count) or "") } end
  writLines(out, id)
  return out
end

local function add(tooltip, id)
  if not TT.Enabled() or ns.disabled or type(id) ~= "number" or not U.Readable(id) then return end
  local lines = TT.Lines(id)
  if #lines == 0 then return end
  for _, l in ipairs(lines) do
    tooltip:AddDoubleLine("TOF · " .. l[1], l[2], LABEL[1], LABEL[2], LABEL[3], VALUE[1], VALUE[2], VALUE[3])
  end
  tooltip:Show()   -- size it for the new lines
end
TT._Add = add   -- for the test harness

ns.Listen("LOADED", function()
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
      if tooltip == GameTooltip or tooltip == ItemRefTooltip then add(tooltip, data and data.id) end
    end)
  else
    for _, tip in ipairs({ GameTooltip, ItemRefTooltip }) do
      if tip and tip.HookScript then
        tip:HookScript("OnTooltipSetItem", function(self)
          local ok, _, link = pcall(self.GetItem, self)
          if ok and type(link) == "string" and U.Readable(link) then add(self, tonumber(link:match("item:(%d+)"))) end
        end)
      end
    end
  end
end)
