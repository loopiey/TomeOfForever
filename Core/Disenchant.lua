-- What an item is worth disenchanted: the classic disenchanting table (what each quality and item level gives, and
-- how often) priced at the AH. Uncommon, rare and epic weapons and armor only; shirts and tabards can't be.
-- Forever may give some items other results; the value is an estimate ("≈").
local _, ns = ...

local U, R = ns.Util, ns.Recipes
local DE = {}
ns.Disenchant = DE

-- materials
local STRANGE, SOUL, VISION, DREAM, ILLUSION = 10940, 11083, 11137, 11176, 16204
local LMAGIC, GMAGIC, LASTRAL, GASTRAL, LMYSTIC, GMYSTIC = 10938, 10939, 10998, 11082, 11134, 11135
local LNETHER, GNETHER, LETERNAL, GETERNAL = 11174, 11175, 16202, 16203
local SGLIM, LGLIM, SGLOW, LGLOW, SRAD, LRAD, SBRIL, LBRIL, NEXUS = 10978, 11084, 11138, 11139, 11177, 11178, 14343, 14344, 20725

-- uncommon, by highest item level: dust { id, min, max }, essence { id, min, max }, shard { id, chance } (armor:
-- mostly dust; weapons: mostly essence)
local GREEN = {
  { 15, { STRANGE, 1, 2 }, { LMAGIC, 1, 2 } },
  { 20, { STRANGE, 2, 3 }, { GMAGIC, 1, 2 }, { SGLIM, 0.05 } },
  { 25, { STRANGE, 4, 6 }, { LASTRAL, 1, 2 }, { SGLIM, 0.10 } },
  { 30, { SOUL, 1, 2 }, { GASTRAL, 1, 2 }, { LGLIM, 0.05 } },
  { 35, { SOUL, 2, 5 }, { LMYSTIC, 1, 2 }, { SGLOW, 0.05 } },
  { 40, { VISION, 1, 2 }, { GMYSTIC, 1, 2 }, { LGLOW, 0.05 } },
  { 45, { VISION, 2, 5 }, { LNETHER, 1, 2 }, { SRAD, 0.05 } },
  { 50, { DREAM, 1, 2 }, { GNETHER, 1, 2 }, { LRAD, 0.05 } },
  { 55, { DREAM, 2, 5 }, { LETERNAL, 1, 2 }, { SBRIL, 0.05 } },
  { 60, { ILLUSION, 1, 2 }, { GETERNAL, 1, 2 }, { LBRIL, 0.05 } },
  { 999, { ILLUSION, 2, 5 }, { GETERNAL, 2, 3 }, { LBRIL, 0.05 } },
}
-- rare and epic: { highest item level, { id, chance, min, max }, ... }
local BLUE = {
  { 25, { SGLIM, 1, 1, 1 } }, { 30, { LGLIM, 1, 1, 1 } }, { 35, { SGLOW, 1, 1, 1 } }, { 40, { LGLOW, 1, 1, 1 } },
  { 45, { SRAD, 1, 1, 1 } }, { 50, { LRAD, 1, 1, 1 } }, { 55, { SBRIL, 1, 1, 1 } },
  { 999, { LBRIL, 0.995, 1, 1 }, { NEXUS, 0.005, 1, 1 } },
}
local PURPLE = {
  { 45, { SRAD, 1, 2, 4 } }, { 50, { LRAD, 1, 2, 4 } }, { 55, { SBRIL, 1, 2, 4 } },
  { 60, { NEXUS, 1, 1, 1 } }, { 999, { NEXUS, 1, 1, 2 } },
}
local NO_DE = { INVTYPE_BODY = true, INVTYPE_TABARD = true, INVTYPE_AMMO = true }

local function bracket(t, ilvl)
  for _, b in ipairs(t) do if ilvl <= b[1] then return b end end
  return t[#t]
end

-- what disenchanting it gives: { { id, chance, average count }, ... }, or nil when it can't be disenchanted
function DE.Results(id)
  if type(id) ~= "number" then return nil end
  local _, _, quality, ilvl, _, _, _, _, equipLoc, _, _, classID = U.GetItemInfo(id)
  if type(quality) ~= "number" then return nil end
  if classID ~= 2 and classID ~= 4 then return nil end
  if quality < 2 or quality > 4 then return nil end
  if NO_DE[equipLoc] then return nil end
  if type(ilvl) ~= "number" or ilvl < 5 then return nil end
  if quality == 2 then
    local b = bracket(GREEN, ilvl)
    local dust, ess, shard = b[2], b[3], b[4]
    local s = shard and shard[2] or 0
    local main = 1 - s
    local pDust = classID == 2 and main * 0.2 or main * 0.8
    if ilvl > 15 then pDust = classID == 2 and (main - 0.75) or 0.75 end
    local pEss = main - pDust
    local out = { { dust[1], pDust, (dust[2] + dust[3]) / 2 }, { ess[1], pEss, (ess[2] + ess[3]) / 2 } }
    if shard then out[#out + 1] = { shard[1], s, 1 } end
    return out
  end
  if quality == 3 and ilvl < 11 then return nil end
  local b = bracket(quality == 3 and BLUE or PURPLE, ilvl)
  local out = {}
  for i = 2, #b do
    local m = b[i]
    out[#out + 1] = { m[1], m[2], (m[3] + m[4]) / 2 }
  end
  return out
end

function DE.Can(id) return DE.Results(id) ~= nil end

-- material prices, read once a minute at most (each reads its whole history)
local cache, cachedAt = {}, 0
local function matPrice(id)
  local now = time()
  if now - cachedAt > 60 then cache, cachedAt = {}, now end
  local v = cache[id]
  if v == nil then
    local sum = ns.Prices and ns.Prices.Summary(id)
    v = (sum and (sum.avg7 or sum.now)) or R.AuctionPrice(id) or false
    cache[id] = v
  end
  return v or nil
end

-- the expected value of disenchanting one (copper), from the materials' AH prices (7-day average, else now); nil
-- when it can't be disenchanted or the main material has no price
function DE.Value(id)
  local res = DE.Results(id)
  if not res then return nil end
  local value, covered = 0, 0
  for _, m in ipairs(res) do
    local p = matPrice(m[1])
    if p then
      value = value + p * m[2] * m[3]
      covered = covered + m[2]
    end
  end
  if covered < 0.7 then return nil end
  return math.floor(value / covered + 0.5)   -- what has no price counts at the average of the rest
end

ns.Listen("PRICES_READY", function() cachedAt = 0 end)

-- An item you have, three ways to turn it into gold, each per unit: on the AH (its latest price minus the house's
-- cut: 5%, the neutral houses 15%), at a vendor, disenchanted. { ah, vendor, de, best = "ah"|"vendor"|"de", each }
-- or nil when none is known. sum: its price summary (ns.Prices.Summary), market: whose cut.
DE.CUT = { Alliance = 0.05, Horde = 0.05, Neutral = 0.15 }
function DE.Uses(id, sum, market)
  local out = {}
  if sum and sum.now then
    out.ah = math.floor(sum.now * (1 - (DE.CUT[market or (ns.Prices and ns.Prices.View())] or 0.05)))
  end
  out.vendor = R.SellPrice(id)
  out.de = DE.Value(id)
  for _, k in ipairs({ "ah", "vendor", "de" }) do
    if out[k] and out[k] > 0 and (not out.best or out[k] > out.each) then out.best, out.each = k, out[k] end
  end
  if not out.best then return nil end
  return out
end
