-- The goal tracker on screen: one line per goal (have / want). Crafted goals list their reagents under them,
-- the ones you still lack first, each with its own count. A goal you reach leaves the list. Drag the title to
-- move it; click a line to open it in the window; the x (or a right-click) removes a goal. Built only when
-- there is a goal.
local _, ns = ...

local T, K, U, R, G = ns.Theme, ns.Kit, ns.Util, ns.Recipes, ns.Goals
local C = T.C

local WIDTH, LINE_H, MAX_REAGENTS = 240, 18, 6
local tracker

-- the counter's color: red at none to gold almost there; green only when you have them all
local function lerp(a, b, t) return { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t } end
local function progressColor(have, want)
  if want <= 0 or have >= want then return C.green end
  return lerp(C.red, C.accent, math.max(0, have / want))
end

local function settings()
  ns.db.tracker = ns.db.tracker or {}
  return ns.db.tracker
end

local function makeLine(parent)
  local b = CreateFrame("Button", nil, parent)
  b:SetHeight(LINE_H)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetSize(14, 14)
  b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  b.name = T.Text(b, "medium", 12, C.text)
  b.count = T.Text(b, "mono", 11.5, C.num)
  b.count:SetJustifyH("RIGHT")
  b.count:SetWidth(52)
  b.hl = T.Fill(b, C.hover)
  b.hl:Hide()

  -- remove (goal lines only); the count sits left of it
  local x = K.IconButton(b, "close", 16)
  x:SetPoint("RIGHT", b, "RIGHT", -4, 0)
  T.SetBorder(x.edges, { 0, 0, 0, 0 })
  x.glyph:SetColor(C.dim)
  x:SetScript("OnEnter", function(self)
    self.glyph:SetColor(C.red)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetText("Remove from the Planner", 1, 1, 1)
    GameTooltip:Show()
  end)
  x:SetScript("OnLeave", function(self)
    self.glyph:SetColor(C.dim)
    if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
  end)
  x:SetScript("OnClick", function() if b.isGoal then G.Remove("item", b.itemID) end end)
  b.remove = x

  b:SetScript("OnEnter", function(self)
    self.hl:Show()
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetItemByID(self.itemID)
    GameTooltip:AddLine(self.isGoal and "Click: open  ·  Right-click or x: remove from the Planner" or "Click: open", 0.6, 0.64, 0.7)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function(self)
    self.hl:Hide()
    if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
  end)
  b:SetScript("OnClick", function(self, button)
    if button == "RightButton" then
      if self.isGoal then G.Remove("item", self.itemID) end
      return
    end
    if IsModifiedClick("CHATLINK") then
      local link = U.ItemLink(self.itemID)
      if link and U.InsertIntoChat(link) then return end
    end
    ns.UI.Open("item", self.itemID)
  end)
  return b
end

local function build()
  local f = CreateFrame("Frame", ns.KEY .. "Tracker", UIParent)
  f:SetSize(WIDTH, 30)
  f:SetFrameStrata("MEDIUM")
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  f:EnableMouse(false)
  local bg = T.Fill(f, { C.page[1], C.page[2], C.page[3], 0.82 })
  f.edges = T.Border(f, { C.border[1], C.border[2], C.border[3], 0.9 })
  f.bg = bg

  local head = CreateFrame("Button", nil, f)
  head:SetPoint("TOPLEFT")
  head:SetPoint("TOPRIGHT")
  head:SetHeight(24)
  head:RegisterForDrag("LeftButton")
  head:RegisterForClicks("LeftButtonUp")
  local title = T.Text(head, "semibold", 12, C.accent)
  title:SetPoint("LEFT", head, "LEFT", 8, 0)
  title:SetText("Planner")
  local count = T.Text(head, "mono", 11, C.dim)
  count:SetPoint("LEFT", title, "RIGHT", 6, 0)
  local fold = K.Glyph(head, "down", 10, C.muted)
  fold:SetPoint("RIGHT", -8, 0)
  local unfold = K.Glyph(head, "right", 10, C.muted)
  unfold:SetPoint("RIGHT", -8, 0)
  -- Held by its top-left corner, so folding and new lines only move the bottom edge. (Dragging lets the game pick
  -- the anchor, often the middle, and the title then moved when the height changed.)
  local function pinTop()
    local left, top = f:GetLeft(), f:GetTop()
    if not left or not top then return false end
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
    local s = settings()
    s.left, s.top = left, top
    s.point, s.rel, s.x, s.y = nil, nil, nil, nil
    return true
  end
  f.PinTop = pinTop
  head:SetScript("OnDragStart", function() if not settings().locked then f:StartMoving() end end)
  head:SetScript("OnDragStop", function()
    f:StopMovingOrSizing()
    pinTop()
  end)
  head:SetScript("OnClick", function()
    local s = settings()
    s.collapsed = not s.collapsed
    f:Refresh()
  end)
  head:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetText(ns.SHORT .. " Planner", 1, 1, 1)
    GameTooltip:AddLine(settings().locked and "Click: fold  ·  Locked (Settings)" or "Click: fold  ·  Drag: move", 0.6, 0.64, 0.7)
    GameTooltip:AddLine("Add items with Add to Planner on an item's page. /db plan opens the full list.", 0.6, 0.64, 0.7, true)
    GameTooltip:Show()
  end)
  head:SetScript("OnLeave", function(self) if GameTooltip:IsOwned(self) then GameTooltip:Hide() end end)

  local s = settings()
  if s.left and s.top then
    f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", s.left, s.top)
  elseif s.point then   -- saved before 0.7.0: moved to a top-left anchor once the game has placed it
    f:SetPoint(s.point, UIParent, s.rel or s.point, s.x or 0, s.y or 0)
  else
    f:SetPoint("TOPRIGHT", UIParent, "RIGHT", -60, 260)
  end

  local lines = {}
  local function line(i)
    local b = lines[i]
    if not b then
      b = makeLine(f)
      local y = -24 - (i - 1) * LINE_H
      b:SetPoint("TOPLEFT", f, "TOPLEFT", 0, y)
      b:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, y)
      lines[i] = b
    end
    return b
  end

  local function fill(b, itemID, have, want, depth, isGoal)
    b.itemID, b.isGoal = itemID, isGoal
    local indent = 8 + depth * 14
    b.icon:ClearAllPoints()
    b.icon:SetPoint("LEFT", indent, 0)
    b.icon:SetSize(depth == 0 and 14 or 12, depth == 0 and 14 or 12)
    b.icon:SetTexture(U.ItemIcon(itemID))
    -- goal lines end in the x, reagent lines in the count
    b.remove:SetShown(isGoal)
    b.count:ClearAllPoints()
    b.count:SetPoint("RIGHT", b, "RIGHT", isGoal and -22 or -8, 0)
    b.name:ClearAllPoints()
    b.name:SetPoint("LEFT", b.icon, "RIGHT", 6, 0)
    b.name:SetPoint("RIGHT", b.count, "LEFT", -6, 0)
    -- names in their quality color (green Living Essence, purple Hide of the Wild), reagents a bit smaller
    local name = R.ItemName(itemID) or ("#" .. itemID)
    local q = U.ItemQuality(itemID)
    b.name:SetFontObject(T.Font(depth == 0 and "medium" or "regular", depth == 0 and 12 or 11.5))
    b.name:SetText(q and U.Color(U.QualityHex(q), name) or name)
    if not q then U.WhenItemLoaded(itemID, function() f:Refresh() end) end
    b.name:SetAlpha((depth > 0 and have >= want) and 0.6 or 1)   -- reagents you have enough of step back
    b.count:SetText(("%d/%d"):format(have, want))
    T.SetColor(b.count, progressColor(have, want))
    b:Show()
  end

  function f:Refresh()
    local goals = G.List()
    if #goals == 0 then self:Hide() return end
    local st = settings()
    if st.hidden then self:Hide() return end
    count:SetText(#goals)
    fold:SetShown(not st.collapsed)
    unfold:SetShown(st.collapsed)
    local n = 0
    if not st.collapsed then
      for _, g in ipairs(goals) do
        if g.kind == "item" then
          n = n + 1
          fill(line(n), g.id, G.Have(g), g.count or 1, 0, true)
          -- crafted: its reagents for what is still to make, the ones you lack first (biggest gap first),
          -- then the ones your bags and bank already cover
          if R.For(g.id) and not R.CraftIsSecondary(g.id) then
            local root = R.Tree(g.id, math.max((g.count or 1) - G.Have(g), 1))
            local parts = {}
            for _, c in ipairs(root.children) do parts[#parts + 1] = c end
            table.sort(parts, function(a, b)
              if (a.lack > 0) ~= (b.lack > 0) then return a.lack > 0 end
              if a.lack ~= b.lack then return a.lack > b.lack end
              return a.item < b.item
            end)
            for k = 1, math.min(#parts, MAX_REAGENTS) do
              n = n + 1
              fill(line(n), parts[k].item, R.Have(parts[k].item), parts[k].need, 1, false)
            end
          end
        end
      end
    end
    for i = n + 1, #lines do lines[i]:Hide() end
    local st = settings()
    if not st.left then pinTop() end   -- an old or default anchor: hold the top from now on
    self:SetHeight(24 + n * LINE_H + (n > 0 and 4 or 0))
    self:Show()
  end

  return f
end

local function refresh()
  if not ns.char or ns.disabled then return end
  if #G.List() == 0 and not tracker then return end
  tracker = tracker or build()
  tracker:Refresh()
end

ns.Listen("LOADED", function()
  ns.On("PLAYER_ENTERING_WORLD", refresh)
  ns.On("BAG_UPDATE_DELAYED", refresh)
end)
ns.Listen("GOALS_CHANGED", refresh)
ns.Listen("INVENTORY_CHANGED", refresh)

function ns.TrackerShown() return not settings().hidden end
function ns.TrackerLocked() return settings().locked == true end
function ns.SetTrackerLocked(locked) settings().locked = locked or nil end

-- /db plan show|hide
function ns.SetTrackerShown(shown)
  settings().hidden = not shown
  refresh()
  if tracker and not shown then tracker:Hide() end
end

---------------------------------------------------------------------------------------------------------------------
-- "Add goal" popup: how many to have in total, and (crafted items) what a crafter asks per craft
---------------------------------------------------------------------------------------------------------------------
local GP = {}
ns.GoalPopup = GP
local pop

local function buildPopup(parent)
  local p = CreateFrame("Frame", nil, parent)
  p:SetFrameStrata("DIALOG")
  p:SetSize(280, 134)
  p.baseH = 134
  p:EnableMouse(true)
  T.Fill(p, C.header)
  T.Border(p, C.iconEdge, "OVERLAY")
  local title = T.Text(p, "medium", 11, C.dim)
  title:SetPoint("TOPLEFT", 14, -14)
  title:SetText("ADD TO PLANNER")
  local close = K.IconButton(p, "close", 22)
  close:SetPoint("TOPRIGHT", -8, -8)
  close:SetScript("OnClick", function() p:Hide() end)
  local label = T.Text(p, "regular", 12.5, C.text)
  label:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -12)
  label:SetText("Have in total")
  local box = CreateFrame("EditBox", nil, p)
  box:SetSize(64, 26)
  box:SetPoint("LEFT", label, "RIGHT", 10, 0)
  box:SetAutoFocus(false)
  box:SetNumeric(true)
  box:SetMaxLetters(5)
  box:SetJustifyH("CENTER")
  box:SetFontObject(T.Font("mono", 13))
  box:SetTextColor(C.text[1], C.text[2], C.text[3])
  T.Fill(box, C.input)
  box.edges = T.Border(box, C.chip)
  box:SetScript("OnEditFocusGained", function(self) T.SetBorder(self.edges, C.accent); self:HighlightText() end)
  box:SetScript("OnEditFocusLost", function(self) T.SetBorder(self.edges, C.chip) end)
  box:SetScript("OnEscapePressed", function() p:Hide() end)
  -- the crafter's fee: shown for crafted items
  local feeLabel = T.Text(p, "regular", 12.5, C.text)
  feeLabel:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -20)
  feeLabel:SetText("Crafter's fee")
  local fee = CreateFrame("EditBox", nil, p)
  fee:SetSize(110, 26)
  fee:SetPoint("LEFT", box, "LEFT", 0, 0)
  fee:SetPoint("TOP", feeLabel, "TOP", 0, 7)
  fee:SetAutoFocus(false)
  fee:SetMaxLetters(16)
  fee:SetJustifyH("CENTER")
  fee:SetFontObject(T.Font("mono", 13))
  fee:SetTextColor(C.text[1], C.text[2], C.text[3])
  T.Fill(fee, C.input)
  fee.edges = T.Border(fee, C.chip)
  fee:SetScript("OnEditFocusGained", function(self) T.SetBorder(self.edges, C.accent); self:HighlightText() end)
  fee:SetScript("OnEditFocusLost", function(self) T.SetBorder(self.edges, C.chip) end)
  fee:SetScript("OnEscapePressed", function() p:Hide() end)
  fee:SetScript("OnTabPressed", function() box:SetFocus() end)
  box:SetScript("OnTabPressed", function() if fee:IsShown() then fee:SetFocus() end end)
  local feeNote = T.Text(p, "regular", 11, C.dim)
  feeNote:SetPoint("LEFT", fee, "RIGHT", 8, 0)
  feeNote:SetText("each craft")
  p.fee, p.feeLabel, p.feeNote = fee, feeLabel, feeNote

  local hint = T.Text(p, "regular", 11.5, C.sub)
  hint:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -14)
  hint:SetPoint("RIGHT", -14, 0)
  hint:SetWordWrap(true)
  hint:SetJustifyV("TOP")
  hint:SetHeight(30)
  local add = K.Button(p, "Add", "primary")
  add:SetPoint("BOTTOMRIGHT", -14, 12)
  local remove = K.Button(p, "Remove", "ghost")
  remove:SetPoint("RIGHT", add, "LEFT", -8, 0)
  remove:SetScript("OnClick", function()
    G.Remove("item", p.itemID)
    p:Hide()
  end)
  p.box, p.hint, p.add, p.remove, p.label = box, hint, add, remove, label

  local function commit()
    local n = tonumber(box:GetText() or "")
    if not n then return end
    if n < 1 then   -- 0 removes it
      G.Remove("item", p.itemID)
      p:Hide()
      return
    end
    local have = R.Have(p.itemID)
    if have >= n then
      hint:SetText(U.Color(C.accent.hex, ("You already have %d."):format(have)))
      return
    end
    G.Set("item", p.itemID, n)
    if p.fee:IsShown() then G.SetFee("item", p.itemID, ns.Planner.ParseMoney(p.fee:GetText()) or 0) end
    p:Hide()
  end
  add:SetScript("OnClick", commit)
  box:SetScript("OnEnterPressed", commit)
  fee:SetScript("OnEnterPressed", commit)
  p:Hide()
  return p
end

function GP.Toggle(anchor, itemID)
  pop = pop or buildPopup(ns.UI.Window())
  if pop:IsShown() and pop.itemID == itemID then pop:Hide() return end
  pop.itemID = itemID
  local have = R.Have(itemID)
  local g = G.Find("item", itemID)
  pop.box:SetText(tostring(g and g.count or (have + 1)))
  pop.hint:SetText(("You have %d now. It leaves the Planner when you reach it."):format(have))
  -- crafted: the fee row, and the hint below it
  local crafted = R.For(itemID) and not R.CraftIsSecondary(itemID)
  pop.fee:SetShown(crafted and true or false)
  pop.feeLabel:SetShown(crafted and true or false)
  pop.feeNote:SetShown(crafted and true or false)
  -- no fee set yet: what you paid for it last time, to start from
  local last = ns.Crafting and ns.Crafting.LastFee(itemID)
  pop.fee:SetText((g and g.fee) and R.MoneyText(g.fee) or (crafted and last and R.MoneyText(last.fee)) or "")
  if crafted and last then
    pop.hint:SetText(pop.hint:GetText() .. (" Last time you paid %s (%s)."):format(R.Money(last.fee), last.crafter or "?"))
  end
  pop.hint:ClearAllPoints()
  pop.hint:SetPoint("TOPLEFT", crafted and pop.feeLabel or pop.label, "BOTTOMLEFT", 0, -14)
  pop.hint:SetPoint("RIGHT", pop, "RIGHT", -14, 0)
  pop:SetHeight(pop.baseH + (crafted and 34 or 0))
  pop.add:SetLabel(g and "Update" or "Add")
  pop.remove:SetShown(g ~= nil)
  pop:ClearAllPoints()
  pop:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", 0, -6)
  pop:SetFrameStrata(ns.UI.PopupStrata())   -- above the window, whichever layer it is on (it shares the map's)
  pop:Show()
  pop.box:SetFocus()
end

function GP.Hide() if pop then pop:Hide() end end
