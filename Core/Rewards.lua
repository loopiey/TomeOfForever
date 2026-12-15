-- Quest rewards TOF's database doesn't list (Forever's new quests): a few known here, what TOF players shared
-- (Data/Shared.lua rewards), and what the quest window showed you. The quest window lists a quest's rewards when you
-- pick it up or turn it in; each one the database lacks is kept for the account and goes in the finds line.
-- ns.db.questRewards[quest] = { [item] = true }
local _, ns = ...

local U = ns.Util
local RW = {}
ns.Rewards = RW

-- Forever quests whose rewards the database lacks
local KNOWN = {
  [96404] = { 274277, 274278, 274279, 274280 },   -- A Useful Concoction (Mount Hyjal): the Natural flask recipes
}

local byItem, byQuest   -- item -> { quests }, quest -> { items }; built on first use

local function build()
  if byItem then return end
  byItem, byQuest = {}, {}
  local function add(q, item)
    q, item = tonumber(q), tonumber(item)
    if not (q and item) then return end
    local items = byQuest[q]
    if not items then items = {}; byQuest[q] = items end
    for _, x in ipairs(items) do if x == item then return end end
    items[#items + 1] = item
    local qs = byItem[item]
    if not qs then qs = {}; byItem[item] = qs end
    qs[#qs + 1] = q
  end
  for q, items in pairs(KNOWN) do for _, it in ipairs(items) do add(q, it) end end
  local shared = ns.Looted and ns.Looted.Shared()
  for q, items in pairs(shared and shared.rewards or {}) do for _, it in ipairs(items) do add(q, it) end end
  for q, items in pairs(ns.db and ns.db.questRewards or {}) do for it in pairs(items) do add(q, it) end end
end

-- the quests that reward this item beyond the database's, or nil
function RW.QuestsFor(item) build() return byItem[item] end
-- the items this quest rewards beyond the database's, or nil
function RW.ItemsFor(quest) build() return byQuest[quest] end

-- a list with the extra items added (a new list when there are any)
function RW.WithExtra(list, quest)
  local extra = RW.ItemsFor(quest)
  if not extra then return list end
  local out, seen = {}, {}
  for _, x in ipairs(list or {}) do out[#out + 1] = x; seen[x] = true end
  for _, x in ipairs(extra) do if not seen[x] then out[#out + 1] = x end end
  return out
end

---------------------------------------------------------------------------------------------------------------------
-- The quest window
---------------------------------------------------------------------------------------------------------------------
local function itemAt(kind, i)
  local link = GetQuestItemLink and GetQuestItemLink(kind, i)
  local id = type(link) == "string" and U.Readable(link) and tonumber(link:match("|Hitem:(%d+)") or "")
  if id then return id end
  if GetQuestItemInfo then
    id = select(6, GetQuestItemInfo(kind, i))
    if type(id) == "number" and U.Readable(id) and id > 0 then return id end
  end
  return nil
end

local function listed(item, quest)
  for _, q in ipairs(ns.Data.Item(item).questRewards or {}) do if q == quest then return true end end
  return false
end

local function readWindow()
  if not ns.db or not GetQuestID then return end
  local quest = GetQuestID()
  if type(quest) ~= "number" or not U.Readable(quest) or quest <= 0 then return end
  local changed = false
  for _, kind in ipairs({ "choice", "reward" }) do
    local count = kind == "choice" and GetNumQuestChoices or GetNumQuestRewards
    local n = count and count()
    if type(n) == "number" and U.Readable(n) then
      for i = 1, n do
        local id = itemAt(kind, i)
        if id and not listed(id, quest) then
          ns.db.questRewards = ns.db.questRewards or {}
          local t = ns.db.questRewards[quest] or {}
          ns.db.questRewards[quest] = t
          t[id] = true
          byItem, byQuest = nil, nil
          changed = true
        end
      end
    end
  end
  if changed then ns.Fire("REWARDS_CHANGED") end
end

local frame = CreateFrame("Frame")
for _, ev in ipairs({ "QUEST_DETAIL", "QUEST_COMPLETE" }) do pcall(frame.RegisterEvent, frame, ev) end
-- item links can come a moment late: read now and once more
frame:SetScript("OnEvent", function()
  readWindow()
  C_Timer.After(0.5, readWindow)
end)

ns.Listen("LOADED", function() byItem, byQuest = nil, nil end)
