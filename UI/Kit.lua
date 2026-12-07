-- A small widget kit: window, tabs, button, chip, input, virtual list, table columns, icon box, tag.
-- Plain frames with our own look; no Blizzard templates, no OnUpdate. Meant to become the suite's UI library.
local _, ns = ...

local T = ns.Theme
local C = T.C
local K = {}
ns.Kit = K

-- Widgets whose size comes from their text. K.RemeasureAll() sizes them again (after the window shows, when
-- every font is surely loaded).
local measured = setmetatable({}, { __mode = "k" })
local function track(w) measured[w] = true end
function K.RemeasureAll()
  for w in pairs(measured) do w:Remeasure() end
end

local function tooltipOn(self)
  if not self.tooltip then return end
  GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
  GameTooltip:SetText(self.tooltip, 1, 1, 1, 1, true)
  GameTooltip:Show()
end
local function tooltipOff(self)
  if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
end

-- A tooltip for a wide row: next to the mouse (the game moves it with the cursor), not at the row's far edge.
function K.TooltipAtCursor(owner)
  GameTooltip:SetOwner(owner, "ANCHOR_CURSOR_RIGHT", 16, -12)
end

---------------------------------------------------------------------------------------------------------------------
-- Line glyphs drawn with textures (close X, chevrons, plus)
---------------------------------------------------------------------------------------------------------------------
local function glyphBar(parent, len, thick, angle, c, dx, dy)
  local t = parent:CreateTexture(nil, "ARTWORK")
  t:SetColorTexture(c[1], c[2], c[3])
  t:SetSize(len, thick)
  t:SetPoint("CENTER", dx or 0, dy or 0)
  t:SetRotation(math.rad(angle))
  return t
end

function K.Glyph(parent, kind, size, c)
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(size, size)
  c = c or C.muted
  f.bars = {}
  local s = size
  if kind == "close" then
    f.bars = { glyphBar(f, s, 1.5, 45, c), glyphBar(f, s, 1.5, -45, c) }
  elseif kind == "back" then   -- <
    f.bars = { glyphBar(f, s * 0.55, 1.6, 45, c, -s * 0.05, s * 0.18), glyphBar(f, s * 0.55, 1.6, -45, c, -s * 0.05, -s * 0.18) }
  elseif kind == "right" then  -- >
    f.bars = { glyphBar(f, s * 0.55, 1.6, -45, c, s * 0.05, s * 0.18), glyphBar(f, s * 0.55, 1.6, 45, c, s * 0.05, -s * 0.18) }
  elseif kind == "up" then     -- ^
    f.bars = { glyphBar(f, s * 0.55, 1.6, 45, c, -s * 0.18, -s * 0.05), glyphBar(f, s * 0.55, 1.6, -45, c, s * 0.18, -s * 0.05) }
  elseif kind == "down" then   -- v
    f.bars = { glyphBar(f, s * 0.55, 1.6, -45, c, -s * 0.18, s * 0.05), glyphBar(f, s * 0.55, 1.6, 45, c, s * 0.18, s * 0.05) }
  elseif kind == "plus" then
    f.bars = { glyphBar(f, s, 1.6, 0, c), glyphBar(f, s, 1.6, 90, c) }
  elseif kind == "check" then
    f.bars = { glyphBar(f, s * 0.36, 1.8, -45, c, -s * 0.22, -s * 0.12), glyphBar(f, s * 0.68, 1.8, 48, c, s * 0.12, 0) }
  end
  function f:SetColor(col) for _, b in ipairs(self.bars) do b:SetColorTexture(col[1], col[2], col[3]) end end
  return f
end

---------------------------------------------------------------------------------------------------------------------
-- Button. style: "default", "primary" (gold) or "ghost". icon: texture path/fileID (optional).
---------------------------------------------------------------------------------------------------------------------
local STYLES = {
  default = { bg = C.raised, edge = C.chip, edgeHi = C.iconEdge, text = C.text, font = "medium" },
  primary = { bg = C.accent, bgHi = C.accentHi, edge = C.accent, edgeHi = C.accentHi, text = C.onAccent, font = "semibold" },
  ghost = { edge = C.chip, edgeHi = C.iconEdge, text = C.muted, textHi = C.text, font = "medium" },
}

function K.Button(parent, text, style, iconTexture)
  local st = STYLES[style or "default"]
  local b = CreateFrame("Button", nil, parent)
  b:SetHeight(28)
  b.style = st
  b.bg = b:CreateTexture(nil, "BACKGROUND")
  b.bg:SetAllPoints()
  b.edges = T.Border(b, st.edge)
  b.label = T.Text(b, st.font, 12.5, st.text)
  b.label:SetPoint("CENTER")
  if iconTexture then
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(14, 14)
    b.icon:SetTexture(iconTexture)
    b.icon:SetPoint("RIGHT", b.label, "LEFT", -6, 0)
  end

  local function paint(hover)
    local bg = (hover and st.bgHi) or st.bg
    if bg then b.bg:SetColorTexture(bg[1], bg[2], bg[3]) else b.bg:SetColorTexture(0, 0, 0, 0) end
    T.SetBorder(b.edges, hover and st.edgeHi or st.edge)
    T.SetColor(b.label, (hover and st.textHi) or st.text)
  end
  paint(false)

  function b:SetLabel(s)
    self.label:SetText(s)
    local w = self.label:GetUnboundedStringWidth() + 24 + (self.icon and 20 or 0)
    self:SetWidth(math.ceil(w))
    if self.icon then self.label:SetPoint("CENTER", 10, 0) end
  end
  b:SetLabel(text or "")
  function b:Remeasure() self:SetLabel(self.label:GetText() or "") end
  track(b)

  b:SetScript("OnEnter", function(self) if self:IsEnabled() then paint(true) end tooltipOn(self) end)
  b:SetScript("OnLeave", function(self) paint(false) tooltipOff(self) end)
  b:SetScript("OnDisable", function(self) self:SetAlpha(0.4) paint(false) end)
  b:SetScript("OnEnable", function(self) self:SetAlpha(1) end)
  b:SetMotionScriptsWhileDisabled(true)
  return b
end

-- A square icon-only button (close, back).
function K.IconButton(parent, glyph, size)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(size or 28, size or 28)
  b.edges = T.Border(b, C.border)
  b.glyph = K.Glyph(b, glyph, (size or 28) * 0.42, C.muted)
  b.glyph:SetPoint("CENTER")
  b:SetScript("OnEnter", function(self)
    if self:IsEnabled() then T.SetBorder(self.edges, C.iconEdge); self.glyph:SetColor(C.text) end
    tooltipOn(self)
  end)
  b:SetScript("OnLeave", function(self) T.SetBorder(self.edges, C.border); self.glyph:SetColor(C.muted); tooltipOff(self) end)
  b:SetScript("OnDisable", function(self) self:SetAlpha(0.35) end)
  b:SetScript("OnEnable", function(self) self:SetAlpha(1) end)
  b:SetMotionScriptsWhileDisabled(true)
  return b
end

---------------------------------------------------------------------------------------------------------------------
-- Chip: a small toggle with an optional count.
---------------------------------------------------------------------------------------------------------------------
function K.Chip(parent, text)
  local b = CreateFrame("Button", nil, parent)
  b:SetHeight(24)
  b.bg = b:CreateTexture(nil, "BACKGROUND")
  b.bg:SetAllPoints()
  b.edges = T.Border(b, C.chip)
  b.label = T.Text(b, "medium", 12, C.muted)
  b.label:SetPoint("LEFT", 10, 0)
  b.count = T.Text(b, "mono", 11, C.dim)
  b.count:SetPoint("LEFT", b.label, "RIGHT", 5, 0)
  b.text = text

  local function width()
    local w = b.label:GetUnboundedStringWidth() + 20
    if b.count:IsShown() and b.count:GetText() then w = w + b.count:GetUnboundedStringWidth() + 5 end
    b:SetWidth(math.ceil(w))
  end

  function b:SetActive(on)
    self.active = on
    local t = rawget(self, "tint")
    if on and t then
      self.bg:SetColorTexture(t[1] * 0.22, t[2] * 0.22, t[3] * 0.22)
      T.SetBorder(self.edges, t)
      T.SetColor(self.label, t)
    elseif on then
      self.bg:SetColorTexture(C.accentBg[1], C.accentBg[2], C.accentBg[3])
      T.SetBorder(self.edges, C.accent)
      T.SetColor(self.label, C.accentHi)
    elseif t then
      self.bg:SetColorTexture(0, 0, 0, 0)
      T.SetBorder(self.edges, { t[1] * 0.45, t[2] * 0.45, t[3] * 0.45 })
      T.SetColor(self.label, { t[1] * 0.8, t[2] * 0.8, t[3] * 0.8 })
    else
      self.bg:SetColorTexture(0, 0, 0, 0)
      T.SetBorder(self.edges, C.chip)
      T.SetColor(self.label, C.muted)
    end
  end
  -- a color of its own (the auction houses: Alliance blue, Horde red, Neutral purple); nil: the theme's
  function b:SetTint(c)
    self.tint = c
    self:SetActive(self.active)
  end
  function b:SetCount(n)
    if n then self.count:SetText(n) self.count:Show() else self.count:SetText(nil) self.count:Hide() end
    width()
  end
  function b:SetLabel(s) self.label:SetText(s) width() end

  b.label:SetText(text)
  b:SetCount(nil)
  b.Remeasure = width
  track(b)
  b:SetActive(false)
  b:SetScript("OnEnter", function(self)
    if not self.active and self:IsEnabled() then T.SetBorder(self.edges, C.iconEdge); T.SetColor(self.label, C.text) end
    tooltipOn(self)
  end)
  b:SetScript("OnLeave", function(self) self:SetActive(self.active) tooltipOff(self) end)
  b:SetScript("OnDisable", function(self) self:SetAlpha(0.4) end)
  b:SetScript("OnEnable", function(self) self:SetAlpha(1) end)
  b:SetMotionScriptsWhileDisabled(true)
  return b
end

-- Lay chips out left to right with a gap; wraps to a new line past maxWidth. Returns the height used.
function K.FlowLayout(items, anchor, maxWidth, gap)
  gap = gap or 6
  local x, y, lineH = 0, 0, 0
  for _, it in ipairs(items) do
    if it:IsShown() then
      local w, h = it:GetWidth(), it:GetHeight()
      if x > 0 and maxWidth and x + w > maxWidth then x = 0; y = y + lineH + gap; lineH = 0 end
      it:ClearAllPoints()
      it:SetPoint("TOPLEFT", anchor, "TOPLEFT", x, -y)
      x = x + w + gap
      lineH = math.max(lineH, h)
    end
  end
  return y + lineH
end

---------------------------------------------------------------------------------------------------------------------
-- Tabs
---------------------------------------------------------------------------------------------------------------------
function K.Tabs(parent)
  local bar = CreateFrame("Frame", nil, parent)
  bar:SetHeight(28)
  bar.tabs, bar.order = {}, {}
  -- compact: the window is too narrow for every name; the tabs show their icon (and short label), the selected one
  -- its whole name, and a tab's name shows on hover
  bar.compact = false

  -- the width a tab needs for this text: its label, and its icon when it has one. A font the game hasn't loaded yet
  -- measures 0: then an estimate from the letters, so the tabs never pile up (they are measured again once loaded)
  local function tabWidth(b, text)
    local w = 0
    if text ~= "" then
      b.label:SetText(text)
      w = b.label:GetUnboundedStringWidth()
      local plain = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
      if not w or w < 4 then w = #plain * 8 end
    end
    if text == "" and b.icon then return 40 end
    return math.ceil(w + 24 + (b.icon and 22 or 0))
  end

  -- what a tab shows now
  local function shownText(self, key, b)
    if self.compact and key ~= self.selected and b.icon then return rawget(b, "short") or "" end
    return b.text
  end

  -- every tab's text and width, and the bar's
  local function apply(self)
    local total = 1
    for _, key in ipairs(self.order) do
      local b = self.tabs[key]
      local text = shownText(self, key, b)
      b:SetWidth(tabWidth(b, text))
      b.label:SetText(text)
      total = total + b:GetWidth() + 4
    end
    self:SetWidth(total)
    return total
  end

  function bar:Add(key, label, icon)
    local b = CreateFrame("Button", nil, self)
    b:SetHeight(28)
    b.bg = T.Fill(b, C.tabOn)
    b.label = T.Text(b, "medium", 13, C.muted)
    if icon then
      b.icon = b:CreateTexture(nil, "ARTWORK")
      b.icon:SetSize(16, 16)
      b.icon:SetPoint("LEFT", 12, 0)
      b.icon:SetTexture(icon)
      b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
      b.label:SetPoint("LEFT", b.icon, "RIGHT", 6, 0)
    else
      b.label:SetPoint("CENTER")
    end
    b.text, b.name = label, label
    local prev = self.order[#self.order]
    if prev then b:SetPoint("LEFT", self.tabs[prev], "RIGHT", 4, 0) else b:SetPoint("LEFT") end
    b:SetScript("OnClick", function() self:Select(key) end)
    b:SetScript("OnEnter", function()
      if self.selected ~= key then T.SetColor(b.label, C.text) end
      if self.compact and self.selected ~= key then   -- only its icon shows: its name
        GameTooltip:SetOwner(b, "ANCHOR_BOTTOM")
        GameTooltip:SetText(b.name or "", 1, 1, 1)
        GameTooltip:Show()
      end
    end)
    b:SetScript("OnLeave", function()
      if self.selected ~= key then T.SetColor(b.label, C.muted) end
      if GameTooltip:IsOwned(b) then GameTooltip:Hide() end
    end)
    self.tabs[key] = b
    self.order[#self.order + 1] = key
    apply(self)
    self:Paint()
    return b
  end

  -- something outside the bar that works as a tab (the window's title opens the Welcome page): paint(on)
  function bar:AddExternal(key, paint)
    self.tabs[key] = { external = true, paint = paint }
    self:Paint()
  end

  function bar:Paint()
    for key, b in pairs(self.tabs) do
      local on = (key == self.selected)
      if rawget(b, "external") then
        b.paint(on)
      else
        b.bg:SetShown(on)
        T.SetColor(b.label, on and C.text or C.muted)
      end
    end
  end

  function bar:Select(key)
    if not self.tabs[key] then return end
    self.selected = key
    if self.compact then apply(self) end   -- the selected tab shows its name
    self:Paint()
    if self.onSelect then self.onSelect(key) end
  end

  -- a tab's label changed (the bell's count); short: what it shows when the bar is compact
  function bar:SetLabel(key, label, short)
    local b = self.tabs[key]
    if not b or rawget(b, "external") or (b.text == label and rawget(b, "short") == short) then return end
    b.text, b.short = label, short
    self:Fit()
  end

  -- room: the width the bar may take (the window tells it); compact when every name doesn't fit
  function bar:Fit(room)
    if room then self.room = room end
    self.compact = false
    local full = apply(self)
    local room = rawget(self, "room")
    if room and full > room then
      self.compact = true
      apply(self)
    end
    self:Paint()
  end

  function bar:Remeasure() self:Fit() end
  track(bar)

  bar:SetWidth(1)
  return bar
end

---------------------------------------------------------------------------------------------------------------------
-- Input: a search box with icon, placeholder and clear button. onChange(text) on every edit.
---------------------------------------------------------------------------------------------------------------------
function K.Input(parent, placeholder)
  local f = CreateFrame("Frame", nil, parent)
  f:SetHeight(34)
  T.Fill(f, C.input)
  f.edges = T.Border(f, C.chip)

  local icon = f:CreateTexture(nil, "ARTWORK")
  icon:SetSize(14, 14)
  icon:SetPoint("LEFT", 10, 0)
  icon:SetTexture("Interface\\Common\\UI-Searchbox-Icon")
  icon:SetVertexColor(C.muted[1], C.muted[2], C.muted[3])

  local clear = K.IconButton(f, "close", 20)
  clear:SetPoint("RIGHT", -7, 0)
  T.SetBorder(clear.edges, { 0, 0, 0, 0 })
  clear:SetScript("OnLeave", function(self) self.glyph:SetColor(C.muted) end)
  clear:SetScript("OnEnter", function(self) self.glyph:SetColor(C.text) end)
  clear:Hide()

  local eb = CreateFrame("EditBox", nil, f)
  eb:SetPoint("LEFT", icon, "RIGHT", 8, 0)
  eb:SetPoint("RIGHT", clear, "LEFT", -4, 0)
  eb:SetHeight(24)
  eb:SetAutoFocus(false)
  eb:SetFontObject(T.Font("regular", 14))
  eb:SetTextColor(C.text[1], C.text[2], C.text[3])
  eb:SetMaxLetters(80)
  f.edit = eb

  local ph = T.Text(f, "regular", 14, C.dim)
  ph:SetPoint("LEFT", eb, "LEFT", 0, 0)
  ph:SetText(placeholder or "")

  local function sync()
    local has = eb:GetText() ~= ""
    ph:SetShown(not has)
    clear:SetShown(has)
  end
  eb:SetScript("OnTextChanged", function(self, user)
    sync()
    if f.onChange then f.onChange(self:GetText(), user) end
  end)
  eb:SetScript("OnEditFocusGained", function() T.SetBorder(f.edges, C.accent) end)
  eb:SetScript("OnEditFocusLost", function() T.SetBorder(f.edges, C.chip) end)
  eb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  eb:SetScript("OnEnterPressed", function(self)
    self:ClearFocus()
    if f.onEnter then f.onEnter(self:GetText()) end
  end)
  clear:SetScript("OnClick", function() eb:SetText(""); eb:SetFocus() end)
  f:EnableMouse(true)
  f:SetScript("OnMouseDown", function() eb:SetFocus() end)

  function f:SetText(s) eb:SetText(s or ""); sync() end
  function f:GetText() return eb:GetText() end
  function f:Focus() eb:SetFocus(); eb:HighlightText() end
  return f
end

---------------------------------------------------------------------------------------------------------------------
-- Virtual list: fixed-height rows, only the visible ones exist. factory(list) -> row; update(row, item, index).
---------------------------------------------------------------------------------------------------------------------
function K.List(parent, rowHeight, factory, update)
  local list = CreateFrame("Frame", nil, parent)
  list.rowHeight = rowHeight
  list.rows = {}
  list.data = {}
  list.offset = 0
  -- No SetClipsChildren: on this client a clipping frame sized only by its anchors can go dark (blank until the window
  -- is resized). The list shows only the rows that fit instead.

  local bar = CreateFrame("Slider", nil, list)
  bar:SetOrientation("VERTICAL")
  bar:SetWidth(5)
  bar:SetPoint("TOPRIGHT", -2, -2)
  bar:SetPoint("BOTTOMRIGHT", -2, 2)
  bar:SetValueStep(1)
  bar:SetObeyStepOnDrag(true)
  local thumb = bar:CreateTexture(nil, "OVERLAY")
  thumb:SetColorTexture(C.iconEdge[1], C.iconEdge[2], C.iconEdge[3])
  thumb:SetSize(5, 30)
  bar:SetThumbTexture(thumb)
  bar:SetScript("OnEnter", function() thumb:SetColorTexture(C.muted[1], C.muted[2], C.muted[3]) end)
  bar:SetScript("OnLeave", function() thumb:SetColorTexture(C.iconEdge[1], C.iconEdge[2], C.iconEdge[3]) end)
  list.bar = bar

  local function visibleCount() return math.max(1, math.floor(list:GetHeight() / rowHeight)) end
  local function maxOffset() return math.max(0, #list.data - visibleCount()) end

  local function place(row, i)
    row:ClearAllPoints()
    row:SetHeight(rowHeight)
    row:SetPoint("TOPLEFT", list, "TOPLEFT", 0, -(i - 1) * rowHeight)
    row:SetPoint("TOPRIGHT", list, "TOPRIGHT", -10, -(i - 1) * rowHeight)
  end

  -- A row made or placed before the list had its size stays invisible on this client until the window is resized
  -- (only rows made later showed). So: no rows until the list has a size, the list looks again a few times until it
  -- has one, and every row is placed again whenever the size changes (what a resize does).
  local waits = 0
  function list:Refresh()
    local w, h = self:GetWidth(), self:GetHeight()
    local sized = w and h and w >= 2 and h >= rowHeight
    if not sized then
      for _, row in ipairs(self.rows) do row:Hide() end
      if waits < 20 and C_Timer then
        waits = waits + 1
        C_Timer.After(0.05, function() self:Refresh() end)
      end
      return
    end
    waits = 0
    local n = math.floor(h / rowHeight)
    for i = #self.rows + 1, n do
      local row = factory(self)
      place(row, i)
      self.rows[i] = row
    end
    local size = math.floor(w + 0.5) .. "x" .. math.floor(h + 0.5)
    if self.placedFor ~= size then
      self.placedFor = size
      for i, row in ipairs(self.rows) do
        place(row, i)
        if row.LayoutColumns then row.LayoutColumns() end
      end
    end
    local maxOff = maxOffset()
    if self.offset > maxOff then self.offset = maxOff end
    -- list.sticky: the index of a row (column names) that stays at the top once scrolled past
    local pin = self.sticky
    local pinned = pin ~= nil and self.data[pin] ~= nil and self.offset >= pin
    for i, row in ipairs(self.rows) do
      local idx = self.offset + i
      if pinned and i == 1 then idx = pin end
      local item = self.data[idx]
      if item and i <= n then
        row.index, row.item = idx, item
        update(row, item, idx)
        row:Show()
      else
        row.index, row.item = nil, nil
        row:Hide()
      end
    end
    self.updating = true
    bar:SetMinMaxValues(0, maxOff)
    bar:SetValue(self.offset)
    self.updating = false
    bar:SetShown(maxOff > 0)
    if maxOff > 0 then
      local frac = visibleCount() / #self.data
      thumb:SetHeight(math.max(24, (self:GetHeight() - 4) * frac))
    end
  end

  function list:SetData(data, keepOffset)
    self.data = data or {}
    if not keepOffset then self.offset = 0 end
    self:Refresh()
  end

  function list:SetOffset(off)
    off = math.max(0, math.min(maxOffset(), math.floor(off + 0.5)))
    if off ~= self.offset then self.offset = off; self:Refresh() end
  end

  bar:SetScript("OnValueChanged", function(_, v)
    if not list.updating then list:SetOffset(v) end
  end)
  list:EnableMouseWheel(true)
  list:SetScript("OnMouseWheel", function(self, delta) self:SetOffset(self.offset - delta * 3) end)
  list:SetScript("OnSizeChanged", function(self) self:Refresh() end)
  list:SetScript("OnShow", function(self)
    waits = 0
    self.placedFor = nil
    self:Refresh()
    if C_Timer then   -- and once more a moment later, should the first come too early
      C_Timer.After(0.1, function() if self:IsVisible() then self.placedFor = nil; self:Refresh() end end)
    end
  end)
  return list
end

---------------------------------------------------------------------------------------------------------------------
-- Table columns on a row. spec: { {key, width=px | flex=weight, justify, style, size, color}, ... }, gap px.
-- A column with frame = "fieldName" places row[fieldName] (an icon, a tag) instead of making a font string.
---------------------------------------------------------------------------------------------------------------------
function K.Columns(row, spec, gap, padLeft, padRight)
  gap, padLeft, padRight = gap or 10, padLeft or 12, padRight or 12
  row.cols = {}
  for _, col in ipairs(spec) do
    if not col.frame then
      local fs = T.Text(row, col.style or "regular", col.size or 13, col.color)
      fs:SetJustifyH(col.justify or "LEFT")
      row.cols[col.key] = fs
    end
  end
  local layout
  local tries = 0
  layout = function()
    -- A row made on the frame its list got its size measures 0 wide, and the game may not tell it when it gets its
    -- width: look again on the next frames (a few times) while it is shown.
    local rw = row:GetWidth()
    if not rw or rw < 2 then
      if row:IsVisible() and tries < 5 and C_Timer then
        tries = tries + 1
        C_Timer.After(0, layout)
      end
    else
      tries = 0
      row.colsW = rw
    end
    local w = (rw or 0) - padLeft - padRight
    local fixed, flex, used = 0, 0, 0   -- a column 0 wide is left out (no gap either)
    for _, col in ipairs(spec) do
      if col.width then fixed = fixed + col.width else flex = flex + (col.flex or 1) end
      if col.width ~= 0 then used = used + 1 end
    end
    fixed = fixed + gap * (used - 1)
    local per = math.max(0, w - fixed) / math.max(flex, 1)
    local x = padLeft
    if type(row.colX) ~= "table" then row.colX, row.colW = {}, {} end
    for _, col in ipairs(spec) do
      local cw = col.width or per * (col.flex or 1)
      local region = row.cols[col.key] or (col.frame and row[col.frame])
      if region then
        region:ClearAllPoints()
        region:SetPoint("LEFT", row, "LEFT", x, 0)
        if not col.frame then region:SetWidth(math.max(cw, 1)) end   -- frames (icon, tag) keep their own size
      end
      row.colX[col.key], row.colW[col.key] = x, cw
      if col.width ~= 0 then x = x + cw + gap end
    end
    if row.OnColumns then row:OnColumns() end   -- things placed over the columns (sort buttons) follow them
  end
  row:HookScript("OnSizeChanged", layout)
  row.LayoutColumns = layout
  return row.cols
end

---------------------------------------------------------------------------------------------------------------------
-- Icon box: item icon with quality edge, or a shape for NPCs, objects and quests (the same shapes as map pins).
---------------------------------------------------------------------------------------------------------------------
local MASK_ROUND = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
local ICONS = ns.PATH .. "Media\\Icons\\"
local ICON_SHAPES = { dot = 0.46, skull = 0.8, bag = 0.74 }   -- size, part of the box
-- an elite or rare mob: disc.tga (no outline) under the ring, reaching into its colored band (ring.tga's hole is
-- 0.37 of its size, the band ends at 0.455), so the color meets the ring with no dark line between
local DOT_IN_RING = 0.74
-- a boss: the game's own raid-marker skull, tinted with the boss color (false: the marker's own white)
local GAME_SKULL = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_8"
local SKULL_TINT = true
local SILVER = { 0.8, 0.82, 0.87 }
-- what goes over a shape, in its own color: rings around a mob's dot, the rope on a vendor's bag
local OVERLAYS = {
  elite = { tex = "ring", size = 0.88, color = C.accent },
  rare = { tex = "ring", size = 0.88, color = SILVER },
  tie = { tex = "bagTie", size = 0.74, color = C.rope },
}

function K.IconBox(parent, size)
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(size, size)
  T.Fill(f, { 0.114, 0.133, 0.169 })
  f.edges = T.Border(f, C.iconEdge, "OVERLAY")
  f.icon = f:CreateTexture(nil, "ARTWORK")
  f.icon:SetPoint("TOPLEFT", 1, -1)
  f.icon:SetPoint("BOTTOMRIGHT", -1, 1)
  f.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  f.shape = f:CreateTexture(nil, "ARTWORK")
  f.shape:SetPoint("CENTER")
  f.ring = f:CreateTexture(nil, "OVERLAY")     -- around a mob's dot: gold for elite, silver for rare
  f.ring:SetPoint("CENTER")
  f.ring:Hide()
  f.mask = f:CreateMaskTexture()
  f.mask:SetTexture(MASK_ROUND, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
  f.mask:SetAllPoints(f.shape)
  f.glyph = T.Text(f, "semibold", math.floor(size * 0.6), C.accent)
  f.glyph:SetPoint("CENTER", 0, 0)
  f.glyph:SetJustifyH("CENTER")

  local function reset()
    f.icon:Hide(); f.shape:Hide(); f.glyph:Hide(); f.ring:Hide()
    f.shape:SetRotation(0)
    f.shape:SetVertexColor(1, 1, 1, 1)
    if f.masked then f.shape:RemoveMaskTexture(f.mask); f.masked = false end
    T.SetBorder(f.edges, C.iconEdge)
  end

  function f:SetItem(id, qualityHex)
    reset()
    self.icon:SetTexture(ns.Util.ItemIcon(id))
    self.icon:Show()
    if qualityHex then
      local r, g, b = tonumber(qualityHex:sub(1, 2), 16) / 255, tonumber(qualityHex:sub(3, 4), 16) / 255, tonumber(qualityHex:sub(5, 6), 16) / 255
      T.SetBorder(self.edges, { r, g, b })
    end
  end

  -- any texture, full size (the Settings page shows the addon's icon)
  function f:SetTexture(tex)
    reset()
    self.icon:SetTexture(tex)
    self.icon:Show()
  end

  -- shape: "dot" (a mob; ring "elite" or "rare" around it), "skull" (a boss), "bag" (a vendor; ring "tie"), "circle",
  -- "square", "diamond", "quest"
  function f:SetShape(shape, c, ring)
    reset()
    local s = self:GetWidth()
    if shape == "quest" then
      self.glyph:SetText("!")
      self.glyph:Show()
      return
    end
    if shape == "texture" then   -- an icon of its own (a trainer's profession): c is the texture
      self:SetTexture(c)
      return
    end
    if ICON_SHAPES[shape] then
      local k = ICON_SHAPES[shape]
      local o = ring and OVERLAYS[ring]
      local tex = shape
      if shape == "dot" and o and o.tex == "ring" then k, tex = DOT_IN_RING, "disc" end
      if shape == "skull" then
        self.shape:SetTexture(GAME_SKULL)
        if SKULL_TINT then self.shape:SetVertexColor(c[1], c[2], c[3]) end
      else
        self.shape:SetTexture(ICONS .. tex)
        self.shape:SetVertexColor(c[1], c[2], c[3])
      end
      self.shape:SetSize(s * k, s * k)
      self.shape:Show()
      if o then
        self.ring:SetTexture(ICONS .. o.tex)
        self.ring:SetVertexColor(o.color[1], o.color[2], o.color[3])
        self.ring:SetSize(s * o.size, s * o.size)
        self.ring:Show()
      end
      return
    end
    self.shape:SetColorTexture(c[1], c[2], c[3])
    if shape == "diamond" then
      self.shape:SetSize(s * 0.4, s * 0.4)
      self.shape:SetRotation(math.rad(45))
    elseif shape == "circle" then
      self.shape:SetSize(s * 0.5, s * 0.5)
      self.shape:AddMaskTexture(self.mask)
      self.masked = true
    else
      self.shape:SetSize(s * 0.42, s * 0.42)
    end
    self.shape:Show()
  end
  return f
end

-- The shape and color an entry uses everywhere (results, pages, later the map).
-- An NPC (data from Pages.NpcShape): a bag for a vendor, a skull for a boss, else a dot, with a gold ring when elite
-- or a silver one when rare. Red when hostile, green when friendly.
function K.ShapeFor(kind, data)
  if kind == "npc" then
    if data and data.vendor then
      if (ns.db and ns.db.vendorIcon or "game") == "game" then return "texture", ns.ICONS.vendor end
      return "bag", C.blue, "tie"
    end
    if data and data.icon then return "texture", data.icon end
    local c = (data and data.friendly) and C.green or C.red
    if data and data.class == "boss" then return "skull", c end
    local ring = data and ((data.rare and "rare") or (data.class == "elite" and "elite")) or nil
    return "dot", c, ring
  elseif kind == "object" then
    return "square", C.teal
  elseif kind == "quest" then
    return "quest", C.accent
  elseif kind == "info" then   -- a line of facts (Characters tab): data = { shape, color }
    return (data and data.shape) or "circle", (data and data.color) or C.accent
  end
end

---------------------------------------------------------------------------------------------------------------------
-- Tag: small bordered label ("Drop", "Vendor").
---------------------------------------------------------------------------------------------------------------------
function K.Tag(parent)
  local f = CreateFrame("Frame", nil, parent)
  f:SetHeight(18)
  f.edges = T.Border(f, C.chip)
  f.label = T.Text(f, "medium", 11, C.muted)
  f.label:SetPoint("LEFT", 7, 0)
  f.icon = f:CreateTexture(nil, "ARTWORK")
  f.icon:SetSize(12, 12)
  f.icon:SetPoint("LEFT", 5, 0)
  f.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  f.icon:Hide()
  -- color: a theme color for label and border instead (the Planner's verdicts, a vendor's faction); icon: a small
  -- texture before the label (the faction's banner)
  function f:Set(text, gold, color, icon)
    if not text then self:Hide() return end
    self.label:SetText(text)
    self.icon:SetShown(icon ~= nil)
    if icon then self.icon:SetTexture(icon) end
    self.label:ClearAllPoints()
    self.label:SetPoint("LEFT", icon and 21 or 7, 0)
    if color then
      T.SetBorder(self.edges, { color[1] * 0.5, color[2] * 0.5, color[3] * 0.5 })
      T.SetColor(self.label, color)
    else
      T.SetBorder(self.edges, gold and C.accentDim or C.chip)
      T.SetColor(self.label, gold and C.accent or C.muted)
    end
    self:SetWidth(math.ceil(self.label:GetUnboundedStringWidth() + 14 + (icon and 14 or 0)))
    self:Show()
  end
  return f
end

---------------------------------------------------------------------------------------------------------------------
-- Window: dark panel with a title bar (title, tabs, hint, close), drag to move, grip to resize, Escape closes.
-- opts: { title, icon (texture beside the title), width, height, minWidth, minHeight, save = table to keep position/size in }
---------------------------------------------------------------------------------------------------------------------
function K.Window(globalName, opts)
  local f = CreateFrame("Frame", globalName, UIParent)
  f:SetSize(opts.width or 1000, opts.height or 640)
  f:SetPoint("CENTER")
  f:SetFrameStrata("HIGH")
  f:SetToplevel(true)
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  f:SetMovable(true)
  f:SetResizable(true)
  if f.SetResizeBounds then
    f:SetResizeBounds(opts.minWidth or 760, opts.minHeight or 480)
  elseif f.SetMinResize then
    f:SetMinResize(opts.minWidth or 760, opts.minHeight or 480)
  end
  T.Fill(f, C.page)
  T.Border(f, C.border, "OVERLAY")

  local head = CreateFrame("Frame", nil, f)
  head:SetPoint("TOPLEFT", 1, -1)
  head:SetPoint("TOPRIGHT", -1, -1)
  head:SetHeight(44)
  T.Fill(head, C.header)
  T.Edge(head, "BOTTOM", C.line)
  head:EnableMouse(true)
  head:RegisterForDrag("LeftButton")
  f.head = head

  f.title = T.Text(head, "semibold", 15, C.text)
  if opts.icon then
    f.icon = head:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(22, 22)
    f.icon:SetPoint("LEFT", 12, 0)
    f.icon:SetTexture(opts.icon)
    f.title:SetPoint("LEFT", 42, 0)
  else
    f.title:SetPoint("LEFT", 14, 0)
  end
  f.title:SetText(opts.title or "")

  f.tabs = K.Tabs(head)
  f.tabs:SetPoint("LEFT", f.title, "RIGHT", 18, 0)

  f.close = K.IconButton(head, "close", 28)
  f.close:SetPoint("RIGHT", -10, 0)
  f.close:SetScript("OnClick", function() f:Hide() end)

  f.hint = T.Text(head, "regular", 11.5, C.dim)
  f.hint:SetPoint("RIGHT", f.close, "LEFT", -14, 0)

  f.body = CreateFrame("Frame", nil, f)
  f.body:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -1)
  f.body:SetPoint("BOTTOMRIGHT", -1, 1)

  local grip = CreateFrame("Button", nil, f)
  grip:SetSize(14, 14)
  grip:SetPoint("BOTTOMRIGHT", -2, 2)
  grip:SetFrameLevel(f:GetFrameLevel() + 20)
  grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
  grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
  grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")

  local save = opts.save
  local function store()
    if not save then return end
    local point, _, rel, x, y = f:GetPoint(1)
    save.point, save.rel, save.x, save.y = point, rel, x, y
    save.w, save.h = f:GetWidth(), f:GetHeight()
  end
  if save and save.point then
    f:ClearAllPoints()
    f:SetPoint(save.point, UIParent, save.rel or save.point, save.x or 0, save.y or 0)
    if save.w and save.h then f:SetSize(save.w, save.h) end
  end

  head:SetScript("OnDragStart", function() f:StartMoving() end)
  head:SetScript("OnDragStop", function() f:StopMovingOrSizing(); store() end)
  grip:SetScript("OnMouseDown", function() f:StartSizing("BOTTOMRIGHT") end)
  grip:SetScript("OnMouseUp", function() f:StopMovingOrSizing(); store() end)

  if globalName then table.insert(UISpecialFrames, globalName) end
  f:Hide()
  return f
end
