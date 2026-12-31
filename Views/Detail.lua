-- Right panel: the page of one item, NPC, object or quest. Rows are clickable all the way down; Back returns.
-- Crafted items show their reagent tree: the arrow opens a crafted reagent's own recipe in place.
local _, ns = ...

local T, K, U, I, P, R = ns.Theme, ns.Kit, ns.Util, ns.Index, ns.Pages, ns.Recipes
local C = T.C
local V = {}
ns.DetailView = V

local ROW_H = 28

-- the sort arrow after a column header's name, in the accent color (an inline texture, so it needs no measuring)
local ARROWS = ns.PATH .. "Media\\Icons\\"
local SORT_UP = "  |T" .. ARROWS .. "sortUp:9:9:0:0:64:64:0:64:0:64:224:180:76|t"
local SORT_DOWN = "  |T" .. ARROWS .. "sortDown:9:9:0:0:64:64:0:64:0:64:224:180:76|t"
local INDENT = 20
local CHEV = 28          -- the arrow's square: as tall as a row

---------------------------------------------------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------------------------------------------------
-- c1 to c4: more number columns for pages that fill them (the Prices tab's averages, min and max), else 0 wide.
-- lead: a number before the icon (an amount: Inventory, Bought); c5: text after the numbers (Bought: who, from whom).
-- A column no row of the page fills takes no room (detail, tag and num too), so the others move up.
local ENTRY_COLUMNS = {
  { key = "lead", width = 0, style = "mono", size = 12, color = C.num, justify = "RIGHT" },
  { key = "icon", width = 22, frame = "iconBox" },
  { key = "name", flex = 1.3, style = "medium", size = 13 },
  { key = "detail", flex = 1.2, size = 12, color = C.sub },
  { key = "c1", width = 0, style = "mono", size = 12, color = C.num, justify = "RIGHT" },
  { key = "c2", width = 0, style = "mono", size = 12, color = C.num, justify = "RIGHT" },
  { key = "c3", width = 0, style = "mono", size = 12, color = C.num, justify = "RIGHT" },
  { key = "c4", width = 0, style = "mono", size = 12, color = C.num, justify = "RIGHT" },
  { key = "c5", width = 0, size = 12, color = C.sub },
  { key = "tag", width = 76, frame = "tagBox" },
  { key = "num", width = 64, style = "mono", size = 12, color = C.num, justify = "RIGHT" },
}
local NUM_W, NUM_MAX, TEXT_MAX, TAG_W, X_W = 64, 170, 260, 76, 24
local EXTRA = { "c1", "c2", "c3", "c4" }
local NUM_COLS = { "lead", "c1", "c2", "c3", "c4", "c5", "num" }   -- as wide as the page's longest text
local RIGHT = { lead = true, c1 = true, c2 = true, c3 = true, c4 = true, num = true }
local TEXT_COLS = { "lead", "name", "detail", "c1", "c2", "c3", "c4", "c5", "num" }

-- How wide a number column's text draws: JetBrains Mono at 12 is 7.2 px a letter, a coin about 14 px. On the
-- generous side, so money is never cut (147g 11s 88c).
local function textWidth(s)
  s = type(s) == "string" and s or (s ~= nil and tostring(s) or "")
  local icons = 0
  s = s:gsub("|T.-|t", function() icons = icons + 1 return "" end):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  return #s * 7.2 + icons * 14
end

-- Each number column as wide as its longest text on the page (and its header), so the names keep the rest.
-- drawn(text, style, size): the width it draws at, asked for the longest text of each column only (cheap on long pages).
local function columnWidths(rows, drawn)
  local w, longest = {}, {}
  local detail, tag, x = false, false, false
  for _, r in ipairs(rows) do
    if r.type == "entry" then
      if r.detail and r.detail ~= "" then detail = true end
      if r.tag then tag = true end
      if r.onRemove or r.onAdd then x = true end
      for _, key in ipairs(NUM_COLS) do
        local v = r[key]
        if v ~= nil and v ~= "" then
          local est = textWidth(v)
          if est > (w[key] or 0) then w[key], longest[key] = est, tostring(v) end
        end
      end
    elseif r.type == "sorthead" then
      for _, key in ipairs(NUM_COLS) do
        local label = r.labels[key]
        if label then w[key] = math.max(w[key] or 0, #label * 7 + 16) end   -- with room for the sort arrow
      end
      if r.labels.detail then detail = true end
    end
  end
  for key, v in pairs(w) do
    local text = key == "c5"
    local real = longest[key] and drawn and drawn(longest[key], text and "regular" or "mono", 12) or 0
    w[key] = math.min(text and TEXT_MAX or NUM_MAX, math.ceil(math.max(v, real) + 6))
  end
  if w.num then w.num = math.max(NUM_W, w.num) else w.num = 0 end
  if x then w.num = math.max(w.num, X_W) end   -- the x (dismiss) sits where the number would
  w.detail, w.tag = detail and -1 or 0, tag and TAG_W or 0   -- detail -1: it shares the room left (flex)
  return w
end

-- the page's column widths on this row (each row has its own copy of the columns)
local function applyWidths(row, view)
  local w = rawget(view, "colWidths") or {}
  local changed = false
  for _, col in ipairs(row.spec) do
    local key = col.key
    if RIGHT[key] or key == "c5" then
      local want = w[key] or (key == "num" and NUM_W or 0)
      if col.width ~= want then col.width, changed = want, true end
    elseif key == "tag" then
      local want = w.tag or TAG_W
      if col.width ~= want then col.width, changed = want, true end
    elseif key == "detail" then
      local want = (w.detail == 0) and 0 or nil
      if col.width ~= want then col.width, changed = want, true end
    end
  end
  if changed then row.LayoutColumns() end
end

-- tree columns, measured from the right edge. The source column grows with the window (it holds several tags).
local AH_W, HAVE_W, GAP, PAD = 130, 56, 10, 12
local MAX_TAGS = 4
local function tagWidth(row)
  local w = row:GetWidth()
  return math.floor(math.max(104, math.min(200, (w > 0 and w or 600) * 0.28)))
end
local function tagX(row) return PAD + AH_W + GAP + HAVE_W + GAP + tagWidth(row) end

local function makeTreeParts(row, view)
  row.sub = T.Fill(row, C.panel)
  row.sub:Hide()
  -- the arrow: a square as tall as the row to click (nothing drawn but the arrow, which lights up under the mouse)
  local chev = CreateFrame("Button", nil, row)
  chev:SetSize(CHEV, CHEV)
  chev:SetFrameLevel(row:GetFrameLevel() + 3)
  chev.right = K.Glyph(chev, "right", 12, C.muted)
  chev.right:SetPoint("CENTER")
  chev.down = K.Glyph(chev, "down", 12, C.accent)
  chev.down:SetPoint("CENTER")
  chev:SetScript("OnClick", function()
    local it = row.item
    if it and it.node and it.node.recipe then view:Toggle(it.node) end
  end)
  chev:SetScript("OnEnter", function(self) self.right:SetColor(C.text); self.down:SetColor(C.accentHi) end)
  chev:SetScript("OnLeave", function(self) self.right:SetColor(C.muted); self.down:SetColor(C.accent) end)
  row.chev = chev
  row.qty = T.Text(row, "mono", 12.5, C.num)
  row.qty:SetJustifyH("RIGHT")
  row.qty:SetWidth(40)
  row.tname = T.Text(row, "medium", 13, C.text)
  row.ttags = {}
  for i = 1, MAX_TAGS do row.ttags[i] = K.Tag(row); row.ttags[i]:Hide() end
  row.tmore = T.Text(row, "mono", 11, C.dim)
  row.srcHead = T.Text(row, "medium", 11, C.dim)
  row.have = T.Text(row, "mono", 12.5, C.num)
  row.have:SetJustifyH("RIGHT")
  row.have:SetWidth(HAVE_W)
  row.have:SetPoint("RIGHT", row, "RIGHT", -(PAD + AH_W + GAP), 0)
  row.ah = T.Text(row, "mono", 12.5, C.num)
  row.ah:SetJustifyH("RIGHT")
  row.ah:SetWidth(AH_W)
  row.ah:SetPoint("RIGHT", row, "RIGHT", -PAD, 0)
end

local function layoutTree(row, depth)
  local x = INDENT + (math.max(depth, 1) - 1) * 20
  row.chev:ClearAllPoints()
  row.chev:SetPoint("CENTER", row, "LEFT", x + 6, 0)   -- the arrow where it always was, the square around it
  row.qty:ClearAllPoints()
  row.qty:SetPoint("LEFT", row, "LEFT", x + 14, 0)
  local tx = tagX(row)
  row.tname:ClearAllPoints()
  row.tname:SetPoint("LEFT", row, "LEFT", x + 64, 0)
  row.tname:SetPoint("RIGHT", row, "RIGHT", -(tx + GAP), 0)
  row.srcHead:ClearAllPoints()
  row.srcHead:SetPoint("LEFT", row, "RIGHT", -tx, 0)
end

-- the source tags, left to right while they fit the column; "+n" for the rest
local function placeTags(row, tags)
  local tx, room = tagX(row), tagWidth(row)
  local n = tags and #tags or 0
  local x, shown = 0, 0
  for _, box in ipairs(row.ttags) do box:Hide() end
  for i = 1, math.min(n, MAX_TAGS) do
    local box = row.ttags[i]
    box:Set(tags[i].text, tags[i].gold)
    local w = box:GetWidth()
    local reserve = i < n and 22 or 0          -- room for "+n" when more follow
    if shown > 0 and x + w > room - reserve then box:Hide() break end
    box:ClearAllPoints()
    box:SetPoint("LEFT", row, "RIGHT", -tx + x, 0)
    x, shown = x + w + 4, shown + 1
  end
  local rest = n - shown
  if rest > 0 then
    row.tmore:ClearAllPoints()
    row.tmore:SetPoint("LEFT", row, "RIGHT", -tx + x, 0)
    row.tmore:SetText("+" .. rest)
    row.tmore:Show()
  else
    row.tmore:Hide()
  end
  -- every tag, for the tooltip
  local all = {}
  for _, t in ipairs(tags or {}) do all[#all + 1] = t.text end
  row.tagText = table.concat(all, ", ")
end

local function makeRow(list, view)
  local row = CreateFrame("Button", nil, list)
  row.line = T.Edge(row, "BOTTOM", C.rowLine)
  row.hl = T.Fill(row, C.hover, "BACKGROUND", 1)
  row.hl:Hide()

  -- entry parts
  row.iconBox = K.IconBox(row, 22)
  -- dismiss (rows with onRemove: a notification), at the right end where the number would be
  local x = K.IconButton(row, "close", 18)
  x:SetPoint("RIGHT", row, "RIGHT", -12, 0)
  x:SetFrameLevel(row:GetFrameLevel() + 3)
  T.SetBorder(x.edges, { 0, 0, 0, 0 })
  x.glyph:SetColor(C.dim)
  x:SetScript("OnEnter", function(self)
    self.glyph:SetColor(C.red)
    local it = row.item
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetText(it and it.removeTip or "Dismiss", 1, 1, 1)
    GameTooltip:Show()
  end)
  x:SetScript("OnLeave", function(self)
    self.glyph:SetColor(C.dim)
    if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
  end)
  x:SetScript("OnClick", function()
    local it = row.item
    if it and it.onRemove then it.onRemove(); view:Reload() end
  end)
  x:Hide()
  row.x = x
  -- add (rows with onAdd: put it in the Planner), in the same place
  local plus = K.IconButton(row, "plus", 18)
  plus:SetPoint("RIGHT", row, "RIGHT", -12, 0)
  plus:SetFrameLevel(row:GetFrameLevel() + 3)
  T.SetBorder(plus.edges, { 0, 0, 0, 0 })
  plus.glyph:SetColor(C.dim)
  plus:SetScript("OnEnter", function(self)
    self.glyph:SetColor(C.accent)
    local it = row.item
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetText(it and it.addTip or "Add", 1, 1, 1, 1, true)
    GameTooltip:Show()
  end)
  plus:SetScript("OnLeave", function(self)
    self.glyph:SetColor(C.dim)
    if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
  end)
  plus:SetScript("OnClick", function()
    local it = row.item
    if it and it.onAdd then it.onAdd(); view:Reload() end
  end)
  plus:Hide()
  row.plus = plus
  row.tagBox = K.Tag(row)
  row.spec = {}
  for i, col in ipairs(ENTRY_COLUMNS) do
    row.spec[i] = {}
    for k, v in pairs(col) do row.spec[i][k] = v end
  end
  K.Columns(row, row.spec, 10, 20, 12)

  -- section and note parts
  row.title = T.Text(row, "medium", 11, C.dim)
  row.title:SetPoint("BOTTOMLEFT", 20, 6)
  -- sections fold: the arrow shows which way
  row.foldR = K.Glyph(row, "right", 9, C.dim)
  row.foldR:SetPoint("BOTTOMLEFT", 6, 8)
  row.foldD = K.Glyph(row, "down", 9, C.dim)
  row.foldD:SetPoint("BOTTOMLEFT", 6, 8)
  row.count = T.Text(row, "mono", 11, C.dim)
  row.count:SetPoint("LEFT", row.title, "RIGHT", 6, 0)
  row.hint = T.Text(row, "regular", 11.5, C.dim)
  row.hint:SetPoint("LEFT", row.count, "RIGHT", 10, 0)
  row.hint:SetPoint("RIGHT", -12, 0)
  row.note = T.Text(row, "regular", 12.5, C.muted)
  row.note:SetPoint("LEFT", 20, 0)
  row.note:SetPoint("RIGHT", -12, 0)

  -- filter parts: a line of chips (the drop filter)
  row.filter = CreateFrame("Frame", nil, row)
  row.filter:SetPoint("TOPLEFT", 20, -2)
  row.filter:SetPoint("TOPRIGHT", -12, -2)
  row.filter:SetHeight(24)
  row.filter.chips = {}
  row.filter:Hide()
  -- a label before the chips (Settings)
  row.flabel = T.Text(row, "regular", 12.5, C.num)
  row.flabel:SetPoint("LEFT", 20, 0)
  row.flabel:SetWidth(190)
  row.flabel:Hide()

  makeTreeParts(row, view)

  row:RegisterForClicks("LeftButtonUp")
  row:SetScript("OnEnter", function(self)
    local it = self.item
    if it and it.type == "section" then
      self.foldR:SetColor(C.text); self.foldD:SetColor(C.text)
      T.SetColor(self.title, C.text)
      K.TooltipAtCursor(self)
      GameTooltip:SetText(it.folded and "Click to show this list" or "Click to fold this list", 1, 1, 1)
      GameTooltip:Show()
      return
    end
    if not it or (it.type ~= "entry" and it.type ~= "tree") then return end
    if it.kind ~= "zone" and (it.kind ~= "info" or it.onClick) then self.hl:Show() end
    if it.kind == "item" then
      K.TooltipAtCursor(self)
      GameTooltip:SetItemByID(it.id)
      if self.tagText and self.tagText ~= "" then
        GameTooltip:AddLine("Source: " .. self.tagText, 0.88, 0.71, 0.3, true)
      end
      if not ns.ItemTooltip.Enabled() then ns.Inventory.AddTooltipLines(it.id, function(text, r, g, b) GameTooltip:AddLine(text, r, g, b) end) end
      if it.tip then GameTooltip:AddLine(it.tip, 0.6, 0.64, 0.7, true) end
      GameTooltip:Show()
    elseif it.tip then
      K.TooltipAtCursor(self)
      GameTooltip:SetText(it.name or "", 1, 1, 1)
      GameTooltip:AddLine(it.tip, 0.6, 0.64, 0.7, true)
      GameTooltip:Show()
    elseif it.kind == "recipe" then
      K.TooltipAtCursor(self)
      GameTooltip:SetText("Show the tree for this recipe instead", 1, 1, 1)
      GameTooltip:Show()
    end
  end)
  row:SetScript("OnLeave", function(self)
    self.hl:Hide()
    if self.item and self.item.type == "section" then
      self.foldR:SetColor(C.dim); self.foldD:SetColor(C.dim)
      T.SetColor(self.title, C.dim)
    end
    if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
  end)
  row:SetScript("OnClick", function(self)
    local it = self.item
    if it and it.type == "section" then view:Fold(it.text) return end
    if it and it.type == "sorthead" then   -- the column under the cursor
      local x = GetCursorPosition() / self:GetEffectiveScale() - (self:GetLeft() or 0)
      for _, key in ipairs(TEXT_COLS) do
        local cx, cw = self.colX and self.colX[key], self.colW and self.colW[key]
        if it.keys[key] and cx and cw and cw > 0 and x >= cx - 4 and x <= cx + cw + 4 then
          if it.onSort then it.onSort(it.keys[key]); view:Reload() end
          return
        end
      end
      return
    end
    if it and it.type == "entry" and it.onClick then   -- a row of the page's own; { kind, id }: another page
      local go = it.onClick(self)   -- the row: a popup can sit beside it
      if type(go) == "table" then view:ShowPage(go[1], go[2], true) else view:Reload() end
      return
    end
    if not it or (it.type ~= "entry" and it.type ~= "tree") or it.kind == "zone" or it.kind == "info" then return end
    if it.kind == "recipe" then view:UseRecipe(it.id) return end
    if it.kind == "item" and IsModifiedClick("CHATLINK") then
      local link = U.ItemLink(it.id)
      if link and U.InsertIntoChat(link) then return end
    end
    ns.UI.Open(it.kind, it.id)
  end)
  return row
end

local function showParts(row, mode)
  local entry, section, note, tree, head = mode == "entry", mode == "section", mode == "note", mode == "tree", mode == "treehead"
  local sortHead = mode == "sorthead"   -- drawn in the entry columns themselves, so it lays out like every row
  for _, key in ipairs(TEXT_COLS) do row.cols[key]:SetShown(entry or sortHead) end
  row.iconBox:SetShown(entry)
  if not entry then row.tagBox:Hide(); row.x:Hide(); row.plus:Hide() end
  row.title:SetShown(section)
  row.foldR:SetShown(false)
  row.foldD:SetShown(false)
  row.count:SetShown(section)
  row.hint:SetShown(section)
  row.note:SetShown(note)
  row.chev:SetShown(tree)
  row.qty:SetShown(tree or head)
  row.tname:SetShown(tree or head)
  if not tree then
    for _, box in ipairs(row.ttags) do box:Hide() end
    row.tmore:Hide()
    row.tagText = nil
  end
  row.filter:SetShown(mode == "filter")
  if mode ~= "filter" then row.flabel:Hide() end
  row.srcHead:SetShown(head)
  row.have:SetShown(tree or head)
  row.ah:SetShown(tree or head)
  row.sub:Hide()
end

local function setStyle(fs, style, size, color)
  fs:SetFontObject(T.Font(style, size))
  T.SetColor(fs, color)
end

local function updateTreeRow(row, it, view)
  local node = it.node
  layoutTree(row, it.depth)
  row.sub:SetShown(it.depth > 1)
  setStyle(row.qty, "mono", 12.5, C.num)
  setStyle(row.tname, "medium", 13, C.text)
  setStyle(row.have, "mono", 12.5, C.num)
  setStyle(row.ah, "mono", 12.5, C.num)
  row.qty:SetText(node.need)

  local q = U.ItemQuality(node.item)
  local hex = q and U.QualityHex(q)
  if not q then U.WhenItemLoaded(node.item, function() view:QueueRefresh() end) end
  local text = hex and U.Color(hex, it.name) or it.name
  text = ("|T%s:16:16:0:0:64:64:5:59:5:59|t  "):format(U.ItemIcon(node.item)) .. text
  if node.recipe and node.open and node.crafts and not node.coveredBreakdown and not node.covered then
    text = text .. U.Color(C.dim.hex, ("  craft %d"):format(node.crafts))
  elseif node.recipe and node.lack == 0 and not node.covered then
    text = text .. U.Color(C.dim.hex, "  you have enough")
  end
  row.tname:SetText(text)

  -- the arrow shows what you see: down only when its reagents are listed under it
  local shown = node.open and #node.children > 0
  row.chev.right:SetShown(node.recipe ~= nil and not shown)
  row.chev.down:SetShown(node.recipe ~= nil and shown)
  row.chev:EnableMouse(node.recipe ~= nil)

  placeTags(row, it.tags)
  local have = math.max(R.Have(node.item), node.have)   -- all you have, past what this reagent needs too
  row.have:SetText(have)
  T.SetColor(row.have, (have >= node.need and C.green) or (have == 0 and C.dim) or C.num)
  local price, where = R.BuyPrice(node.item)
  if price then
    row.ah:SetText(R.Money(price) .. (where == "vendor" and U.Color(C.dim.hex, " v") or ""))
  else
    row.ah:SetText(U.Color(C.dim.hex, "?"))
  end
  -- reagents of something you already have enough of: shown for reference, greyed
  local a = node.covered and 0.5 or 1
  for _, fs in ipairs({ row.qty, row.tname, row.have, row.ah, row.tmore }) do fs:SetAlpha(a) end
  for _, box in ipairs(row.ttags) do box:SetAlpha(a) end
end

local function updateRow(row, it, view)
  row.hl:Hide()
  if it.type == "section" then
    showParts(row, "section")
    row.line:Show()
    row.title:SetText(it.text:upper())
    T.SetColor(row.title, C.dim)
    row.foldR:SetColor(C.dim); row.foldD:SetColor(C.dim)
    row.foldR:SetShown(it.folded == true)
    row.foldD:SetShown(not it.folded)
    row.count:SetText(it.count and tostring(it.count) or "")
    row.hint:SetText(it.hint or "")
    -- an empty font string has no size to anchor to: the hint follows the title when there is no count
    row.hint:ClearAllPoints()
    row.hint:SetPoint("LEFT", it.count and row.count or row.title, "RIGHT", it.count and 10 or 8, 0)
    row.hint:SetPoint("RIGHT", -12, 0)
  elseif it.type == "note" then
    showParts(row, "note")
    row.line:Hide()
    if it.tone == "good" then
      setStyle(row.note, "semibold", 12.5, C.green)
      row.note:SetText("|TInterface\\RaidFrame\\ReadyCheck-Ready:14:14:0:0|t " .. it.text)
    elseif it.tone == "warn" then
      setStyle(row.note, "medium", 12.5, C.accent)
      row.note:SetText(it.text)
    else
      setStyle(row.note, "regular", 12.5, C.muted)
      row.note:SetText(it.text)
    end
  elseif it.type == "spacer" then
    showParts(row, "spacer")
    row.line:Hide()
  elseif it.type == "filter" then
    showParts(row, "filter")
    row.line:Hide()
    row.flabel:SetShown(it.label ~= nil)
    row.flabel:SetText(it.label or "")
    row.filter:ClearAllPoints()
    row.filter:SetPoint("TOPLEFT", (it.label or it.indent) and 220 or 20, -2)
    row.filter:SetPoint("TOPRIGHT", -12, -2)
    local chips = row.filter.chips
    for i, opt in ipairs(it.options) do
      local chip = chips[i]
      if not chip then
        chip = K.Chip(row.filter, "")
        chip:SetScript("OnClick", function(self)
          if self.onPick then self.onPick() end
        end)
        chips[i] = chip
      end
      chip:SetLabel(opt.label)
      chip:SetCount(opt.count)
      chip.tint = opt.tint
      chip:SetActive(opt.key == it.value)
      chip.onPick = function()
        if it.key == "drops" then P.SetDropFilter(opt.key) end
        local go = it.onPick and it.onPick(opt.key)
        if type(go) == "table" then view:ShowPage(go[1], go[2], true) else view:Reload() end   -- { kind, id }: another page
      end
      chip:Show()
    end
    for i = #it.options + 1, #chips do chips[i]:Hide() end
    K.FlowLayout(chips, row.filter, nil, 6)
  elseif it.type == "sorthead" then
    showParts(row, "sorthead")
    row.line:Show()
    applyWidths(row, view)
    for _, key in ipairs(TEXT_COLS) do
      local fs = row.cols[key]
      local label = it.labels[key]
      local active = label and it.sort.key == it.keys[key]
      setStyle(fs, "medium", 11, active and C.accent or C.dim)
      local arrow = active and (it.sort.desc and SORT_DOWN or SORT_UP) or ""
      fs:SetText(label and (RIGHT[key] and (arrow .. label) or (label .. arrow)) or "")
    end
  elseif it.type == "treehead" then
    showParts(row, "treehead")
    row.line:Show()
    layoutTree(row, 1)
    for _, fs in ipairs({ row.qty, row.tname, row.have, row.ah }) do setStyle(fs, "medium", 11, C.dim) end
    row.qty:SetText("QTY")
    row.tname:SetText("REAGENT")
    row.srcHead:SetText("SOURCE")
    row.have:SetText("HAVE")
    row.ah:SetText("PRICE EACH")
  elseif it.type == "tree" then
    showParts(row, "tree")
    row.line:Show()
    updateTreeRow(row, it, view)
  else
    showParts(row, "entry")
    row.line:Show()
    setStyle(row.cols.name, "medium", 13, C.text)     -- this row may have been a column header before
    setStyle(row.cols.detail, "regular", 12, C.sub)
    setStyle(row.cols.num, "mono", 12, C.num)
    for _, key in ipairs(EXTRA) do
      setStyle(row.cols[key], "mono", 12, C.num)
      row.cols[key]:SetText(it[key] or "")
    end
    setStyle(row.cols.lead, "mono", 12, C.num)
    row.cols.lead:SetText(it.lead or "")
    setStyle(row.cols.c5, "regular", 12, C.sub)
    row.cols.c5:SetText(it.c5 or "")
    row.x:SetShown(it.onRemove ~= nil)
    row.plus:SetShown(it.onAdd ~= nil and it.onRemove == nil)
    applyWidths(row, view)
    local name = it.name
    if it.liveName then   -- items the data has no name for: the client's, once loaded
      local n = R.ItemName(it.id) or U.GetItemInfo(it.id)
      if type(n) == "string" then name = n end
    end
    if it.kind == "item" then
      local q = U.ItemQuality(it.id)
      local hex = q and U.QualityHex(q)
      row.iconBox:SetItem(it.id, hex)
      row.cols.name:SetText(hex and U.Color(hex, name) or name)
      T.SetColor(row.cols.name, C.text)
      if not q then U.WhenItemLoaded(it.id, function() view:QueueRefresh() end) end
    elseif it.kind == "zone" then
      if it.icon then row.iconBox:SetTexture(it.icon) else row.iconBox:SetShape("square", C.iconEdge) end
      row.cols.name:SetText(name)
      T.SetColor(row.cols.name, C.muted)
    elseif it.kind == "recipe" then
      if it.icon then row.iconBox:SetTexture(it.icon) else row.iconBox:SetShape("square", C.accentDim) end
      row.cols.name:SetText(name)
      T.SetColor(row.cols.name, C.text)
    elseif it.icon then
      row.iconBox:SetTexture(it.icon)
      row.cols.name:SetText(name)
      T.SetColor(row.cols.name, C.text)
    else
      row.iconBox:SetShape(K.ShapeFor(it.kind, it.shapeData))
      row.cols.name:SetText(name)
      T.SetColor(row.cols.name, it.kind == "quest" and C.accentHi or C.text)
    end
    row.cols.detail:SetText(it.detail or "")
    row.cols.num:SetText(it.num or "")
    local tagColor, tagIcon = P.TagStyle(it.tag)
    tagColor = it.tagColor or tagColor
    row.tagBox:Set(it.tag, it.tagGold or it.tag == "Vendor" or it.tag == "Drop", tagColor, tagIcon)
  end
end

---------------------------------------------------------------------------------------------------------------------
-- Long notes split into several rows so nothing is cut off
---------------------------------------------------------------------------------------------------------------------
local measure
local function wrap(text, width)
  if not measure then
    measure = UIParent:CreateFontString(nil, "BACKGROUND")
    measure:SetFontObject(T.Font("regular", 12.5))
    measure:Hide()
  end
  local lines, cur = {}, ""
  for word in text:gmatch("%S+") do
    local try = cur == "" and word or (cur .. " " .. word)
    measure:SetText(try)
    if cur ~= "" and measure:GetUnboundedStringWidth() > width then
      lines[#lines + 1] = cur
      cur = word
    else
      cur = try
    end
  end
  if cur ~= "" then lines[#lines + 1] = cur end
  return lines
end

-- A line of chips wider than the page goes on as many rows as it needs (a row is one height): measured as K.Chip
-- sizes itself, its label (medium 12) and count (mono 11) with its padding, 6 between chips.
local chipLabel, chipCount
local function chipWidth(opt)
  if not chipLabel then
    chipLabel = UIParent:CreateFontString(nil, "BACKGROUND")
    chipLabel:SetFontObject(T.Font("medium", 12))
    chipLabel:Hide()
    chipCount = UIParent:CreateFontString(nil, "BACKGROUND")
    chipCount:SetFontObject(T.Font("mono", 11))
    chipCount:Hide()
  end
  chipLabel:SetText(opt.label or "")
  local w = chipLabel:GetUnboundedStringWidth() + 20
  if opt.count then
    chipCount:SetText(tostring(opt.count))
    w = w + chipCount:GetUnboundedStringWidth() + 5
  end
  return math.ceil(w)
end

local function splitFilter(r, width)
  local room = width - ((r.label or r.indent) and 200 or 0)
  local lines, cur, x = {}, {}, 0
  for _, opt in ipairs(r.options) do
    local w = chipWidth(opt)
    if #cur > 0 and x + w > room then lines[#lines + 1] = cur; cur, x = {}, 0 end
    cur[#cur + 1] = opt
    x = x + w + 6
  end
  if #cur > 0 then lines[#lines + 1] = cur end
  if #lines <= 1 then return { r } end
  local out = {}
  for i, opts in ipairs(lines) do
    local copy = {}
    for k, v in pairs(r) do copy[k] = v end
    copy.options = opts
    if i > 1 then copy.indent, copy.label = r.label ~= nil or r.indent, nil end
    out[#out + 1] = copy
  end
  return out
end

local function expandNotes(rows, width)
  local out = {}
  for _, r in ipairs(rows) do
    if r.type == "note" and r.text then
      for _, line in ipairs(wrap(r.text, width)) do out[#out + 1] = { type = "note", text = line, tone = r.tone } end
    elseif r.type == "filter" and r.options then
      for _, part in ipairs(splitFilter(r, width)) do out[#out + 1] = part end
    else
      out[#out + 1] = r
    end
  end
  return out
end

---------------------------------------------------------------------------------------------------------------------
-- Totals: buy everything, buy what you lack, sells for
---------------------------------------------------------------------------------------------------------------------
local function makeTotals(parent)
  local bar = CreateFrame("Frame", nil, parent)
  bar:SetHeight(70)
  bar.cards = {}
  for i, label in ipairs({ "BUY EVERYTHING", "BUY WHAT YOU LACK", "SELLS FOR" }) do
    local card = CreateFrame("Frame", nil, bar)
    card.edges = T.Border(card, C.line)
    card.label = T.Text(card, "medium", 11, C.dim)
    card.label:SetPoint("TOPLEFT", 12, -10)
    card.label:SetText(label)
    card.value = T.Text(card, "mono", 16, i == 3 and C.accent or C.text)
    card.value:SetPoint("TOPLEFT", card.label, "BOTTOMLEFT", 0, -6)
    card.value:SetPoint("RIGHT", -10, 0)
    card:EnableMouse(true)
    card:SetScript("OnEnter", function(self)
      if not self.tip then return end
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:SetText(self.tip, 1, 1, 1, 1, true)
      GameTooltip:Show()
    end)
    card:SetScript("OnLeave", function(self) if GameTooltip:IsOwned(self) then GameTooltip:Hide() end end)
    bar.cards[i] = card
  end
  bar:SetScript("OnSizeChanged", function(self, w)
    local gap = 10
    local cw = (w - 40 - gap * 2) / 3
    for i, card in ipairs(self.cards) do
      card:ClearAllPoints()
      card:SetPoint("TOPLEFT", self, "TOPLEFT", 20 + (i - 1) * (cw + gap), -8)
      card:SetSize(cw, 54)
    end
  end)

  function bar:Set(t)
    local noAH = not R.HasAuctionator()
    local function value(copper)
      if not copper or copper == 0 then return U.Color(C.dim.hex, "?") end
      local s = R.Money(copper)
      if t.missing > 0 then s = s .. U.Color(C.dim.hex, " +?") end
      return s
    end
    local missingTip = t.missing > 0 and (("%d reagent%s without a price%s."):format(t.missing, t.missing == 1 and "" or "s",
      noAH and ": install Auctionator and scan the AH" or " yet: scan the AH with Auctionator")) or nil
    local extra = ""
    if t.machine then
      extra = extra .. "\nWith a " .. (R.MACHINE_NAMES[t.machine] or "machine") .. ": the recipe needs one."
    end
    if t.fee then extra = extra .. "\nWith the crafter's fee, " .. R.Money(t.fee) .. "." end
    self.cards[1].value:SetText(value(t.all))
    self.cards[1].tip = "Every reagent of one craft at its price (vendor or AH, whichever is cheaper)."
      .. extra .. (missingTip and ("\n" .. missingTip) or "")
    self.cards[2].value:SetText(value(t.lack))
    self.cards[2].tip = "Only what your bags and bank don't cover." .. extra .. (missingTip and ("\n" .. missingTip) or "")
    if t.sells then
      self.cards[3].value:SetText(R.Money(t.sells) .. U.Color(C.dim.hex, t.sellsWhere == "AH" and " (AH)" or " (vendor)"))
    else
      self.cards[3].value:SetText(U.Color(C.dim.hex, "?"))
    end
    self.cards[3].tip = noAH and "AH prices come from Auctionator. Without it this is the vendor price." or
      "Auctionator's last scan; the vendor price when the AH has none."
  end
  return bar
end

---------------------------------------------------------------------------------------------------------------------
-- The panel
---------------------------------------------------------------------------------------------------------------------
function V.Create(parent)
  local f = CreateFrame("Frame", nil, parent)

  local head = CreateFrame("Frame", nil, f)
  head:SetPoint("TOPLEFT")
  head:SetPoint("TOPRIGHT")
  head:SetHeight(82)
  T.Edge(head, "BOTTOM", C.line)

  local back = K.IconButton(head, "back", 28)
  back:SetPoint("LEFT", 16, 0)
  back.tooltip = "Back"

  local icon = K.IconBox(head, 46)
  icon:SetPoint("LEFT", back, "RIGHT", 12, 0)
  -- an item page's big icon shows the item's tooltip, as its rows do
  icon:EnableMouse(true)
  icon:SetScript("OnEnter", function(self)
    local id = self.itemID   -- set by paintHeader
    if not id then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetItemByID(id)
    if not ns.ItemTooltip.Enabled() then
      ns.Inventory.AddTooltipLines(id, function(text, r, g, b) GameTooltip:AddLine(text, r, g, b) end)
    end
    GameTooltip:Show()
  end)
  icon:SetScript("OnLeave", function(self) if GameTooltip:IsOwned(self) then GameTooltip:Hide() end end)

  local addGoal = K.Button(head, "Add to Planner", "primary")
  addGoal:SetPoint("RIGHT", -20, 0)
  addGoal.tooltip = "Plan this item: its reagents join the Planner's shopping list and the tracker on your screen, until your bags and bank hold the count you want."

  local share = K.Button(head, "Share in chat", "default")
  share.tooltip = "Put a ready answer in your chat box. You press Enter to send it."

  local mapBtn = K.Button(head, "Show on map", "default", ns.ICONS.map)
  mapBtn.tooltip = "Pins on the world map: who drops it, sells it or holds it, and where. They stay until you take them off (the x on the map's legend, or this button again)."

  local title = T.Text(head, "semibold", 19, C.text)
  title:SetPoint("BOTTOMLEFT", icon, "RIGHT", 14, 2)
  local subtitle = T.Text(head, "regular", 12.5, C.sub)
  subtitle:SetPoint("TOPLEFT", icon, "RIGHT", 14, -4)

  -- a page's own name filter (page.search = { text, onChange }): typed here, the page is built again
  local find = K.Input(head, "Filter by name")
  find:SetSize(230, 30)
  find:Hide()
  local findTimer
  find.onChange = function(text, user)
    if not user or not page or not page.search then return end
    page.search.onChange(text)
    if findTimer then findTimer:Cancel() end
    findTimer = C_Timer.NewTimer(0.25, function() findTimer = nil; f:Reload() end)
  end

  local MAP_KINDS = { item = true, npc = true, object = true, quest = true }

  -- right to left: Add to Planner (items), Share, Show on map; the title ends before the last one shown
  local function placeButtons(p)
    local itemID = p and p.kind == "item" and p.id or nil
    addGoal:SetShown(itemID ~= nil)
    share:SetShown(p ~= nil and not p.noShare)
    mapBtn:SetShown(p ~= nil and MAP_KINDS[p.kind] == true)
    if itemID then
      local g = ns.Goals.Find("item", itemID)
      addGoal:SetLabel(g and ("In Planner: " .. (g.count or 1)) or "Add to Planner")
    end
    if p and mapBtn:IsShown() then
      mapBtn:SetLabel(ns.Map.IsShowing(p.kind, p.id) and "Hide from map" or "Show on map")
    end
    find:SetShown(p ~= nil and p.search ~= nil)
    if find:IsShown() and not find.edit:HasFocus() then find:SetText(p.search.text or "") end
    local last
    for _, b in ipairs({ find, addGoal, share, mapBtn }) do
      if b:IsShown() then
        b:ClearAllPoints()
        if last then b:SetPoint("RIGHT", last, "LEFT", -8, 0) else b:SetPoint("RIGHT", -20, 0) end
        last = b
      end
    end
    for _, fs in ipairs({ title, subtitle }) do
      fs:SetPoint("RIGHT", head, "RIGHT", -20, 0)
      if last then fs:SetPoint("RIGHT", last, "LEFT", -16, 0) end
    end
  end

  local foot = CreateFrame("Frame", nil, f)
  foot:SetPoint("BOTTOMLEFT")
  foot:SetPoint("BOTTOMRIGHT")
  foot:SetHeight(40)
  T.Edge(foot, "TOP", C.line)
  local footText = T.Text(foot, "regular", 11.5, C.dim)
  footText:SetPoint("LEFT", 20, 0)
  footText:SetPoint("RIGHT", -20, 0)

  local totals = makeTotals(f)
  totals:SetPoint("BOTTOMLEFT", foot, "TOPLEFT")
  totals:SetPoint("BOTTOMRIGHT", foot, "TOPRIGHT")
  totals:Hide()

  -- an item with AH prices: the chart panel between the header and the list
  local pricePanel = ns.PricePanel.Create(f)
  pricePanel:SetPoint("TOPLEFT", head, "BOTTOMLEFT")
  pricePanel:SetPoint("TOPRIGHT", head, "BOTTOMRIGHT")
  f.pricePanel = pricePanel

  local list = K.List(f, ROW_H, function(l) return makeRow(l, f) end, function(row, it) updateRow(row, it, f) end)
  list:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -6)
  list:SetPoint("TOPRIGHT", head, "BOTTOMRIGHT", 0, -6)
  list:SetHeight(ROW_H * 2)
  f.list = list

  local empty = CreateFrame("Frame", nil, f)
  empty:SetAllPoints(list)
  local emptyTitle = T.Text(empty, "semibold", 16, C.text)
  emptyTitle:SetPoint("CENTER", 0, 30)
  emptyTitle:SetText("Find anything without leaving the game")
  local emptyText = T.Text(empty, "regular", 12.5, C.sub)
  emptyText:SetPoint("TOP", emptyTitle, "BOTTOM", 0, -10)
  emptyText:SetWidth(440)
  emptyText:SetWordWrap(true)
  emptyText:SetJustifyH("CENTER")
  emptyText:SetText("Search for an item, NPC, object or quest on the left. Pages show who drops it, which object "
    .. "holds it, who sells it, which quest gives it and what it is crafted from. Click any row to keep going.")

  local history = {}
  local states = {}     -- "kind:id" -> page state (open reagents, chosen recipe), for this session
  local page
  local priced = false  -- the AH panel is shown

  -- The list's height is worked out here, not from anchors to the totals and footer: at the smallest window the
  -- header, AH panel and totals need more than there is, the list got squeezed below nothing, and on this client its
  -- rows then stayed invisible even once the window was large again. Too little room: the totals give theirs up.
  local function fitList()
    local avail = (f:GetHeight() or 0) - head:GetHeight() - (priced and (pricePanel:GetHeight() + 2) or 6)
      - foot:GetHeight() - 2
    local withTotals = page ~= nil and page.totals ~= nil and avail - totals:GetHeight() >= ROW_H * 3
    totals:SetShown(withTotals)
    if withTotals then avail = avail - totals:GetHeight() end
    list:SetHeight(math.max(ROW_H * 2, math.floor(avail)))
  end

  local function stateFor(kind, id)
    local key = kind .. ":" .. id
    local s = states[key]
    if not s then s = { open = {} }; states[key] = s end
    return s
  end

  local function paintHeader()
    if not page then
      head:Hide()
      empty:Show()
      totals:Hide()
      return
    end
    head:Show()
    empty:Hide()
    title:SetText(U.Color(page.titleHex or "e6e8ec", page.title))
    subtitle:SetText(page.subtitle or "")
    icon.itemID = (page.kind == "item" and not page.iconTexture) and page.id or nil
    if page.iconTexture then
      icon:SetTexture(page.iconTexture)
    elseif page.kind == "item" then
      icon:SetItem(page.id, page.qualityKnown and page.titleHex or nil)
    else
      icon:SetShape(K.ShapeFor(page.shape.kind, page.shape.data))
    end
    back:SetEnabled(#history > 0)
    placeButtons(page)
    if page.totals then totals:Set(page.totals) end
    fitList()
  end

  -- folded sections, by name, for every page (saved): a folded section keeps its header and hides its rows
  local function folded(text)
    return ns.db.folded ~= nil and ns.db.folded[text] == true
  end
  local function visibleRows(rows)
    local out, hide = {}, false
    for _, r in ipairs(rows) do
      if r.type == "section" then
        hide = folded(r.text)
        r.folded = hide
        out[#out + 1] = r
      elseif not hide then
        out[#out + 1] = r
      end
    end
    return out
  end

  -- A view made a moment ago may not have its size yet (and the game may not say when it gets it): drawn again on the
  -- next frames until it has one.
  local retries = 0
  local render
  render = function(keepOffset)
    paintHeader()
    if not page then list:SetData({}) return end
    local lw, lh = list:GetWidth(), list:GetHeight()
    local width = math.max(200, (lw or 0) - 44)
    local data = expandNotes(visibleRows(page.rows), width)
    list.sticky = nil   -- the column names stay at the top while scrolling
    for i, r in ipairs(data) do
      if r.type == "sorthead" then list.sticky = i break end
    end
    list:SetData(data, keepOffset)
    -- rows whose columns were laid out at another width (or none yet): again at this one
    for _, row in ipairs(list.rows) do
      local rw = row:GetWidth()
      if row.LayoutColumns and rw and rw >= 2 and rawget(row, "colsW") ~= rw then row.LayoutColumns() end
    end
    if lw and lw >= 2 and lh and lh >= 2 then
      retries = 0
    elseif retries < 10 and C_Timer then
      retries = retries + 1
      C_Timer.After(0, function() if page then render(true) end end)
    end
  end

  function f:Fold(text)
    ns.db.folded = ns.db.folded or {}
    ns.db.folded[text] = not folded(text) or nil
    if page then render(true) end
  end

  -- a hidden font string to measure a column's longest text with
  local ruler = f:CreateFontString(nil, "ARTWORK")
  ruler:Hide()
  local function drawnWidth(text, style, size)
    ruler:SetFontObject(T.Font(style, size))
    ruler:SetText(text)
    local w = ruler.GetUnboundedStringWidth and ruler:GetUnboundedStringWidth() or ruler:GetStringWidth()
    return type(w) == "number" and w or 0
  end

  -- reloaded: this call is the follow-up once data arrived; it never waits again
  local function load(kind, id, keepOffset, reloaded)
    local built, made = pcall(P.Build, kind, id, stateFor(kind, id))
    if built then
      page = made
    else
      ns.Error(made, "page " .. kind)
      page = { kind = kind, id = id, title = "Couldn't show this page", titleHex = "e6e8ec", subtitle = kind .. " #" .. id,
        noShare = true, rows = { { type = "note", text = tostring(made), tone = "warn" } } }
    end
    f.colWidths = columnWidths(page and page.rows or {}, drawnWidth)
    if not page then
      page = { kind = kind, id = id, title = "Not found", titleHex = "e6e8ec", subtitle = kind .. " #" .. id,
        rows = { { type = "note", text = "Nothing under this ID." } }, shape = { kind = kind } }
      if kind == "item" then page.shape = nil end
    end
    priced = pricePanel:SetItem(page.kind == "item" and page.id or nil) and true or false
    local above = priced and pricePanel or head
    list:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, priced and -2 or -6)
    list:SetPoint("TOPRIGHT", above, "BOTTOMRIGHT", 0, priced and -2 or -6)
    render(keepOffset)
    ns.Fire("PAGE_CHANGED", kind, id)

    if reloaded then return end
    if page.kind == "item" and not page.qualityKnown then
      U.WhenItemLoaded(id, function()
        if page and page.kind == "item" and page.id == id then load(kind, id, true, true) end
      end)
    end
    if page.pending then
      I.WithReverse(function()
        if page and page.kind == kind and page.id == id then load(kind, id, true, true) end
      end)
    end
  end

  -- push: remember the current page so Back returns to it
  function f:ShowPage(kind, id, push)
    if page and page.kind == kind and page.id == id then return end
    if push and page then
      history[#history + 1] = { kind = page.kind, id = page.id, offset = list.offset }
      if #history > 50 then table.remove(history, 1) end
    end
    if ns.SharePopup then ns.SharePopup.Hide() end
    if ns.GoalPopup then ns.GoalPopup.Hide() end
    load(kind, id, false)
  end

  function f:IsCurrent(kind, id) return page ~= nil and page.kind == kind and (id == nil or page.id == id) end

  -- open or close a crafted reagent's recipe in the tree
  function f:Toggle(node)
    if not page then return end
    stateFor(page.kind, page.id).open[node.key] = not (node.open and #node.children > 0)
    load(page.kind, page.id, true, true)
  end

  -- show the tree of another recipe for the same item
  function f:UseRecipe(recipeID)
    if not page then return end
    stateFor(page.kind, page.id).recipe = recipeID
    load(page.kind, page.id, false, true)
  end

  -- something the page shows changed (bags, known recipes, prices): rebuild it in place
  -- while hidden (another tab, the window closed) only noted: built again when shown
  local stale = false
  function f:Reload()
    if not page then return end
    if f:IsVisible() then stale = false; load(page.kind, page.id, true, true) else stale = true end
  end

  back:SetScript("OnClick", function()
    local prev = table.remove(history)
    if not prev then return end
    load(prev.kind, prev.id, false)
    list:SetOffset(prev.offset or 0)
  end)

  share:SetScript("OnClick", function(self)
    if not page then return end
    ns.GoalPopup.Hide()
    ns.SharePopup.Toggle(self, page.kind, page.id)
  end)
  addGoal:SetScript("OnClick", function(self)
    if not page or page.kind ~= "item" then return end
    ns.SharePopup.Hide()
    ns.GoalPopup.Toggle(self, page.id)
  end)
  mapBtn:SetScript("OnClick", function()
    if page then ns.Map.Toggle(page.kind, page.id) end
  end)
  ns.Listen("GOALS_CHANGED", function() if page then placeButtons(page) end end)
  ns.Listen("MAP_CHANGED", function() if page then placeButtons(page) end end)

  local pending = false
  function f:QueueRefresh()
    if pending then return end
    pending = true
    C_Timer.After(0, function()
      pending = false
      list:Refresh()
    end)
  end

  -- a view shown by a tab: lay it out again once the game has sized it
  f:HookScript("OnShow", function()
    if page and stale then f:Reload() end
    C_Timer.After(0, function() if page and f:IsVisible() then render(true) end end)
    -- once more a moment later: text in a font the game was still loading shows empty until it is set again
    C_Timer.After(0.25, function() if page and f:IsVisible() then render(true) end end)
  end)
  f:SetScript("OnSizeChanged", function()
    if page then render(true) else fitList() end
  end)
  pricePanel:HookScript("OnSizeChanged", function() fitList() end)   -- folded or opened
  ns.Listen("RELAYOUT", function()
    if page then render(true) end
  end)

  -- bags change what you have; only pages with a craft tree show it
  ns.On("BAG_UPDATE_DELAYED", function() if page and (page.tree or page.kind == "bank") then f:Reload() end end)
  -- a quest page counts what your quest log and bags have of its objectives
  local questQueued = false
  local function questChanged()
    if questQueued or not (page and page.kind == "quest" and f:IsVisible()) then return end
    questQueued = true
    C_Timer.After(0.5, function()
      questQueued = false
      if page and page.kind == "quest" and f:IsVisible() then f:Reload() end
    end)
  end
  ns.On("QUEST_LOG_UPDATE", questChanged)
  ns.On("BAG_UPDATE_DELAYED", questChanged)
  ns.Listen("INVENTORY_CHANGED", function()
    if page and (page.tree or page.kind == "bank" or page.kind == "chars") then f:Reload() end
  end)
  ns.Listen("NOTIFY_CHANGED", function() if page and page.kind == "notifs" then f:Reload() end end)
  ns.Listen("SOON_CHANGED", function() if page and page.kind == "soon" and f:IsVisible() then f:Reload() end end)
  ns.Listen("WRITS_CHANGED", function() if page and page.kind == "writs" and f:IsVisible() then f:Reload() end end)
  ns.Listen("REWARDS_CHANGED", function()
    if page and (page.kind == "item" or page.kind == "quest") and f:IsVisible() then f:Reload() end
  end)
  local function craftersChanged()
    if page and f:IsVisible() and (page.kind == "crafters" or (page.kind == "item" and page.recipe)) then f:Reload() end
  end
  ns.Listen("CRAFTERS_CHANGED", craftersChanged)
  ns.Listen("FEES_CHANGED", craftersChanged)
  ns.Listen("PURCHASES_CHANGED", function()
    if page and (page.kind == "prices" or page.kind == "item") then f:Reload() end
  end)
  ns.Listen("OPENED_CHANGED", function(box) if page and page.kind == "item" and page.id == box then f:Reload() end end)
  ns.Listen("KNOWN_CHANGED", function() if page and page.recipe then f:Reload() end end)
  ns.Listen("PRICES_READY", function() if page and page.kind == "prices" then f:Reload() end end)
  ns.Listen("PRICE_MARKET_CHANGED", function() if page and page.kind == "prices" then f:Reload() end end)
  ns.Listen("PRICE_RECORDED", function(id)
    if page and page.kind == "item" and page.id == id and f:IsVisible() then pricePanel:Refresh() end
  end)
  local api = Auctionator and Auctionator.API and Auctionator.API.v1
  if api and api.RegisterForDBUpdate then
    pcall(api.RegisterForDBUpdate, ns.KEY, function() if page and page.tree then f:Reload() end end)
  end

  footText:SetText(R.HasAuctionator() and "" or "AH prices need Auctionator")
  paintHeader()
  return f
end
