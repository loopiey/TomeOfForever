-- AH prices on an item's page, above its lists: now, the 7-day average, the 30-day range, and a chart. Each day with
-- a price is a bar from its lowest to its highest price with a dot at the lowest; the gold line joins the lowest
-- prices day to day. Hover a day for its numbers. Ranges 7, 30 or 90 days; the panel folds to one line. Under the
-- numbers, the item's price alert (Core/Alerts.lua).
-- Data from Core/Prices.lua (every Auctionator scan). Shown only for items with recorded prices.
local _, ns = ...

local T, K, U, R = ns.Theme, ns.Kit, ns.Util, ns.Recipes
local C = T.C
local PP = {}
ns.PricePanel = PP

local OPEN_H, BAR_H = 200, 30
local STATS_W = 270
local RANGES = { 7, 30, 90 }
local DOT = ns.PATH .. "Media\\Icons\\dot"

local function money(c) return c and R.Money(c) or "?" end

function PP.Create(parent)
  local f = CreateFrame("Frame", nil, parent)
  f:SetHeight(OPEN_H)
  f:Hide()
  T.Edge(f, "BOTTOM", C.line)

  -----------------------------------------------------------------------------------------------------------------
  -- the bar: click to fold; the range chips on the right
  -----------------------------------------------------------------------------------------------------------------
  local bar = CreateFrame("Button", nil, f)
  bar:SetPoint("TOPLEFT")
  bar:SetPoint("TOPRIGHT")
  bar:SetHeight(BAR_H)
  local foldR = K.Glyph(bar, "right", 9, C.dim)
  foldR:SetPoint("LEFT", 6, 0)
  local foldD = K.Glyph(bar, "down", 9, C.dim)
  foldD:SetPoint("LEFT", 6, 0)
  local title = T.Text(bar, "medium", 11, C.dim)
  title:SetPoint("LEFT", 20, 0)
  title:SetText("AH PRICE")
  local hint = T.Text(bar, "regular", 11.5, C.dim)
  hint:SetPoint("LEFT", title, "RIGHT", 10, 0)

  -- which auction house, when there are prices from more than one (Alliance, Horde, Neutral)
  local mchips = {}
  for i, key in ipairs(ns.Prices.MARKETS) do
    local chip = K.Chip(bar, ns.Prices.LABEL[key])
    chip:SetHeight(22)
    chip:SetTint(C[ns.Prices.COLOR[key]])
    chip.market = key
    chip:Hide()
    mchips[i] = chip
  end

  local chips = {}
  local last
  for i = #RANGES, 1, -1 do
    local days = RANGES[i]
    local chip = K.Chip(bar, days .. " days")
    chip:SetHeight(22)
    chip.days = days
    if last then chip:SetPoint("RIGHT", last, "LEFT", -6, 0) else chip:SetPoint("RIGHT", -20, 0) end
    last = chip
    chips[i] = chip
  end

  local function folded() return ns.db.priceFolded == true end
  local function range() return ns.db.priceRange or 30 end

  -----------------------------------------------------------------------------------------------------------------
  -- the numbers
  -----------------------------------------------------------------------------------------------------------------
  local body = CreateFrame("Frame", nil, f)
  body:SetPoint("TOPLEFT", bar, "BOTTOMLEFT")
  body:SetPoint("BOTTOMRIGHT", 0, 6)

  local function line(y, style, size, color)
    local fs = T.Text(body, style, size, color)
    fs:SetPoint("TOPLEFT", 20, y)
    fs:SetWidth(STATS_W - 30)
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    return fs
  end
  local nowValue = line(-2, "semibold", 22, C.text)
  local nowAgo = line(-32, "regular", 11.5, C.dim)
  local avgLine = line(-60, "regular", 12.5, C.num)
  local rangeLine = line(-82, "regular", 12.5, C.num)
  local daysLine = line(-110, "regular", 11.5, C.dim)

  -- the price alert: type a price, Enter; empty (or "off") takes it away
  local item
  local alertLabel = T.Text(body, "regular", 11.5, C.dim)
  alertLabel:SetPoint("TOPLEFT", 20, -140)
  alertLabel:SetText("Alert below")
  local alertBox = CreateFrame("EditBox", nil, body)
  alertBox:SetSize(84, 22)
  alertBox:SetPoint("LEFT", alertLabel, "RIGHT", 8, 0)
  alertBox:SetAutoFocus(false)
  alertBox:SetMaxLetters(14)
  alertBox:SetJustifyH("CENTER")
  alertBox:SetFontObject(T.Font("mono", 12))
  alertBox:SetTextInsets(4, 4, 0, 0)
  T.Fill(alertBox, C.input)
  alertBox.edges = T.Border(alertBox, C.chip)
  -- a red x beside the box takes the alert away (shown while there is one)
  local alertClear = K.IconButton(body, "close", 18)
  alertClear:SetPoint("LEFT", alertBox, "RIGHT", 4, 0)
  T.SetBorder(alertClear.edges, { 0, 0, 0, 0 })
  alertClear.glyph:SetColor(C.red)
  alertClear:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText("Clear the alert", 1, 1, 1)
    GameTooltip:Show()
  end)
  alertClear:SetScript("OnLeave", function(self) if GameTooltip:IsOwned(self) then GameTooltip:Hide() end end)
  local function showAlert()
    local v = item and ns.Alerts.Get(item)
    alertBox:SetText(v and R.MoneyText(v) or "off")
    local c = v and C.accent or C.muted
    alertBox:SetTextColor(c[1], c[2], c[3])
    alertClear:SetShown(v ~= nil)
  end
  alertClear:SetScript("OnClick", function()
    if item then ns.Alerts.Set(item, nil) end
    alertBox:ClearFocus()
    showAlert()
  end)
  alertBox:SetScript("OnEditFocusGained", function(self)
    T.SetBorder(self.edges, C.accent)
    if not ns.Alerts.Get(item) then self:SetText("") end
    self:HighlightText()
  end)
  alertBox:SetScript("OnEditFocusLost", function(self) T.SetBorder(self.edges, C.chip); showAlert() end)
  alertBox:SetScript("OnEnterPressed", function(self)
    local t = strtrim(self:GetText() or ""):lower()
    if t == "" or t == "off" or t == "0" then
      ns.Alerts.Set(item, nil)
    else
      local v = ns.Planner.ParseMoney(t)
      if v and v > 0 then ns.Alerts.Set(item, v) end
    end
    self:ClearFocus()
    showAlert()
  end)
  alertBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  alertBox:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText("Price alert", 1, 1, 1)
    GameTooltip:AddLine("When a scan finds this item at this price or below, TOF says so in chat and on the Notifications "
      .. "tab. Type 3g, 2g 50s or 75s, then Enter. The red x clears it.", 0.6, 0.64, 0.7, true)
    GameTooltip:Show()
  end)
  alertBox:SetScript("OnLeave", function() GameTooltip:Hide() end)

  -- in the bar, left of the day ranges: leave this item out of the Prices tab's lists (its prices are still kept)
  local hideChip = K.Chip(bar, "Hide from Prices")
  hideChip:SetHeight(22)
  hideChip:SetPoint("RIGHT", last, "LEFT", -14, 0)
  hideChip.tooltip = "Leave this item out of the Prices tab's lists; its prices are still kept. The tab's Hidden filter lists what you hid."
  local function showHidden()
    local on = item ~= nil and ns.Prices.Hidden(item)
    hideChip:SetLabel(on and "Show in Prices" or "Hide from Prices")
    hideChip:SetActive(on)
  end
  hideChip:SetScript("OnClick", function()
    if not item then return end
    ns.Prices.SetHidden(item, not ns.Prices.Hidden(item))
    showHidden()
  end)

  -----------------------------------------------------------------------------------------------------------------
  -- the chart
  -----------------------------------------------------------------------------------------------------------------
  local chart = CreateFrame("Frame", nil, body)
  chart:SetPoint("TOPLEFT", STATS_W, -8)
  chart:SetPoint("BOTTOMRIGHT", -96, 20)
  T.Fill(chart, { 1, 1, 1, 0.025 })
  T.Edge(chart, "BOTTOM", C.iconEdge)
  T.Edge(chart, "TOP", C.rowLine)

  local hiText = T.Text(body, "mono", 11, C.dim)
  local loText = T.Text(body, "mono", 11, C.dim)
  local avgText = T.Text(body, "mono", 11, C.sub)
  local fromText = T.Text(body, "regular", 11, C.dim)
  fromText:SetPoint("TOPLEFT", chart, "BOTTOMLEFT", 0, -4)
  local toText = T.Text(body, "regular", 11, C.dim)
  toText:SetPoint("TOPRIGHT", chart, "BOTTOMRIGHT", 0, -4)
  toText:SetText("today")
  local emptyText = T.Text(chart, "regular", 12, C.dim)
  emptyText:SetPoint("CENTER")

  local avgLineTex = chart:CreateTexture(nil, "BORDER")
  avgLineTex:SetHeight(1)

  local bars, dots, joins, hits = {}, {}, {}, {}
  local canLine = chart.CreateLine ~= nil

  local function hideAll()
    -- pairs, not ipairs: joins starts at [2] (the first point has nothing to join), so ipairs hid no line
    for _, pool in ipairs({ bars, dots, joins, hits }) do for _, o in pairs(pool) do o:Hide() end end
    avgLineTex:Hide(); avgText:Hide(); hiText:Hide(); loText:Hide(); emptyText:Hide()
  end

  local function hitFrame(i)
    local h = hits[i]
    if h then return h end
    h = CreateFrame("Frame", nil, chart)
    h:EnableMouse(true)
    h.hl = T.Fill(h, { 1, 1, 1, 0.05 }, "BACKGROUND")
    h.hl:Hide()
    h:SetScript("OnEnter", function(self)
      local d = self.day
      if not d then return end
      self.hl:Show()
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(date("%A %d %B", ns.Prices.DayTime(d[1]) + 43200), 1, 1, 1)
      GameTooltip:AddDoubleLine("Lowest", money(d[2]), 0.6, 0.64, 0.7, 1, 1, 1)
      if d[3] and d[3] ~= d[2] then GameTooltip:AddDoubleLine("Highest", money(d[3]), 0.6, 0.64, 0.7, 1, 1, 1) end
      if d[4] and d[4] > 0 then GameTooltip:AddDoubleLine("Up for sale", tostring(d[4]), 0.6, 0.64, 0.7, 1, 1, 1) end
      if d[5] then GameTooltip:AddDoubleLine("Scans", tostring(d[5]), 0.6, 0.64, 0.7, 1, 1, 1) end
      GameTooltip:Show()
    end)
    h:SetScript("OnLeave", function(self)
      self.hl:Hide()
      if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end)
    hits[i] = h
    return h
  end

  local sum, daily, shownMarket   -- item: above, with the alert box

  local function draw()
    hideAll()
    if not daily or folded() then return end
    local w, h = chart:GetWidth(), chart:GetHeight()
    if not w or w <= 0 or not h or h <= 0 then return end
    local days = range()
    local today = ns.Prices.Day()
    local first = today - days + 1
    fromText:SetText(date("%d %b", ns.Prices.DayTime(first) + 43200))
    local shown = {}
    for _, d in ipairs(daily) do if d[1] >= first then shown[#shown + 1] = d end end
    if #shown == 0 then
      emptyText:SetText(("No prices in the last %d days."):format(days))
      emptyText:Show()
      return
    end
    local lo, hi
    for _, d in ipairs(shown) do
      lo = lo and math.min(lo, d[2]) or d[2]
      hi = hi and math.max(hi, d[3]) or d[3]
    end
    local top, bottom = hi, lo
    if top == bottom then top, bottom = top * 1.1 + 1, bottom * 0.9 end
    local pad = (top - bottom) * 0.08
    top, bottom = top + pad, math.max(0, bottom - pad)
    local col = w / days
    local function X(day) return (day - first + 0.5) * col end
    local function Y(p) return (p - bottom) / (top - bottom) * h end

    local bw = math.max(2, math.min(12, col * 0.55))
    local ds = math.max(5, math.min(9, col * 0.8))
    local px, py
    for i, d in ipairs(shown) do
      local x, y1, y2 = X(d[1]), Y(d[2]), Y(d[3])
      local b = bars[i]
      if not b then b = chart:CreateTexture(nil, "BORDER"); bars[i] = b end
      b:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 0.22)
      b:ClearAllPoints()
      b:SetPoint("BOTTOMLEFT", chart, "BOTTOMLEFT", x - bw / 2, y1)
      b:SetSize(bw, math.max(1, y2 - y1))
      b:Show()
      if px and canLine then
        local ln = joins[i]
        if not ln then ln = chart:CreateLine(nil, "ARTWORK"); joins[i] = ln end
        if ln then
          ln:SetThickness(1.5)
          ln:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 0.9)
          ln:SetStartPoint("BOTTOMLEFT", chart, px, py)
          ln:SetEndPoint("BOTTOMLEFT", chart, x, y1)
          ln:Show()
        end
      end
      local dt = dots[i]
      if not dt then dt = chart:CreateTexture(nil, "OVERLAY"); dots[i] = dt end
      dt:SetTexture(DOT)
      dt:SetVertexColor(C.accentHi[1], C.accentHi[2], C.accentHi[3])
      dt:ClearAllPoints()
      dt:SetPoint("CENTER", chart, "BOTTOMLEFT", x, y1)
      dt:SetSize(ds, ds)
      dt:Show()
      local hf = hitFrame(i)
      hf.day = d
      hf:ClearAllPoints()
      hf:SetPoint("BOTTOMLEFT", chart, "BOTTOMLEFT", x - col / 2, 0)
      hf:SetSize(math.max(col, 4), h)
      hf:Show()
      px, py = x, y1
    end

    hiText:ClearAllPoints()
    hiText:SetPoint("LEFT", chart, "BOTTOMRIGHT", 8, Y(hi))
    hiText:SetText(money(hi))
    hiText:Show()
    if lo ~= hi then
      loText:ClearAllPoints()
      loText:SetPoint("LEFT", chart, "BOTTOMRIGHT", 8, Y(lo))
      loText:SetText(money(lo))
      loText:Show()
    end
    if sum and sum.avg7 and sum.avg7 > bottom and sum.avg7 < top then
      local y = Y(sum.avg7)
      avgLineTex:ClearAllPoints()
      avgLineTex:SetPoint("LEFT", chart, "BOTTOMLEFT", 0, y)
      avgLineTex:SetPoint("RIGHT", chart, "BOTTOMRIGHT", 0, y)
      avgLineTex:SetColorTexture(C.sub[1], C.sub[2], C.sub[3], 0.45)
      avgLineTex:Show()
      -- the average's label only where it doesn't sit on the high or low one
      if math.abs(y - Y(hi)) > 12 and math.abs(y - Y(lo)) > 12 then
        avgText:ClearAllPoints()
        avgText:SetPoint("LEFT", chart, "BOTTOMRIGHT", 8, y)
        avgText:SetText("avg " .. money(sum.avg7))
        avgText:Show()
      end
    end
  end

  -- the market chips after the title; the hint after them
  local function placeMarkets(forItem)
    local all = ns.Prices.Markets()
    local last
    for _, chip in ipairs(mchips) do
      local has = false
      for _, k in ipairs(all) do if k == chip.market then has = true end end
      if has and #all > 1 then
        local here = false
        for _, k in ipairs(forItem) do if k == chip.market then here = true end end
        chip:ClearAllPoints()
        if last then chip:SetPoint("LEFT", last, "RIGHT", 6, 0) else chip:SetPoint("LEFT", title, "RIGHT", 12, 0) end
        chip:SetActive(chip.market == shownMarket)
        chip:SetEnabled(here)
        chip:Show()
        last = chip
      else
        chip:Hide()
      end
    end
    hint:ClearAllPoints()
    hint:SetPoint("LEFT", last or title, "RIGHT", 10, 0)
  end

  local function paint()
    local fold = folded()
    foldR:SetShown(fold)
    foldD:SetShown(not fold)
    body:SetShown(not fold)
    f:SetHeight(fold and BAR_H + 2 or OPEN_H)
    for _, chip in ipairs(chips) do
      chip:SetShown(not fold)
      chip:SetActive(chip.days == range())
      chip:SetEnabled(chip.days <= ns.Prices.Keep())
    end
    local change = ns.Pages.Change(sum)
    if fold then
      hint:SetText(("now %s · %s against the 7-day average"):format(money(sum.now), ns.Pages.ChangeText(change)))
    else
      hint:SetText("")
    end
    nowValue:SetText(money(sum.now))
    nowAgo:SetText(sum.at and ("last scan " .. ns.Inventory.Ago(sum.at)) or "")
    avgLine:SetText(sum.avg7 and ("7-day average  " .. money(sum.avg7) .. "  " .. ns.Pages.ChangeText(change))
      or "7-day average: needs another day")
    if sum.low30 and sum.high30 then
      rangeLine:SetText(sum.high30 > sum.low30 and ("30 days  " .. money(sum.low30) .. " to " .. money(sum.high30))
        or ("30 days  " .. money(sum.low30)))
    else
      rangeLine:SetText("")
    end
    daysLine:SetText((sum.days == 1 and "1 day" or (sum.days .. " days")) .. " · "
      .. (sum.scans == 1 and "1 scan" or (sum.scans .. " scans")) .. " in the last 14 days")
    if not alertBox:HasFocus() then showAlert() end
    hideChip:SetShown(not fold)
    showHidden()
    draw()
  end

  for _, chip in ipairs(chips) do
    chip:SetScript("OnClick", function(self)
      ns.db.priceRange = self.days
      paint()
    end)
  end
  for _, chip in ipairs(mchips) do
    chip:SetScript("OnClick", function(self)
      ns.Prices.SetView(self.market)
      f:Refresh()
      ns.Fire("PRICE_MARKET_CHANGED")
    end)
  end
  bar:SetScript("OnClick", function()
    ns.db.priceFolded = not folded() or nil
    paint()
  end)
  bar:SetScript("OnEnter", function()
    foldR:SetColor(C.text); foldD:SetColor(C.text); T.SetColor(title, C.text)
  end)
  bar:SetScript("OnLeave", function()
    foldR:SetColor(C.dim); foldD:SetColor(C.dim); T.SetColor(title, C.dim)
  end)
  chart:SetScript("OnSizeChanged", function() if f:IsShown() then draw() end end)

  -- Show the panel for an item (nil: hide it). Returns whether it is shown. The market shown is the one picked
  -- (Prices.View) when the item has prices there, else the first that has.
  function f:SetItem(id)
    item, sum, daily, shownMarket = id, nil, nil, nil
    local markets = (id and Auctionator) and ns.Prices.MarketsFor(id) or {}
    local view = ns.Prices.View()
    for _, k in ipairs(markets) do if k == view then shownMarket = k end end
    shownMarket = shownMarket or markets[1]
    if shownMarket then
      sum = ns.Prices.Summary(id, shownMarket)
      if sum and sum.now then daily = ns.Prices.Daily(id, shownMarket) end
    end
    if not daily then
      self:Hide()
      return false
    end
    self:Show()
    placeMarkets(markets)
    paint()
    return true
  end
  function f:Market() return shownMarket end

  function f:Item() return daily and item or nil end
  function f:Refresh() return self:SetItem(item) end
  return f
end
