local _, SB = ...

--[[
The Silk Boys panel inside the auction house:

  [settings bar: house | listing | relists                                 ]
  [Silk     ] [ purchases / history      ] [ profit for ticked purchases  ]
  [Mageweave] [ ...                      ] [ post bolts                   ]
  [Runecloth] [ [Mark sold] [Delete]     ] [ current bolt auctions        ]

Tab.lua attaches it to the auction house window.
]]

local UI = {}
SB.UI = UI

local ROW_H = 18
local TABS_W = 132 -- vertical cloth tabs
local LIST_W = 312 -- purchase list
local GAP = 8
local BODY_TOP = -32 -- below the settings bar

local selected = {} -- [purchase id] = true; not saved between sessions
local selectedSales = {} -- [sale id] = true, ticked in the History view
local postQty = {} -- [cloth key] = quantity typed in the post box (or Max) this session; overrides ticks
local W = {} -- widgets

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------

function UI.hasTemplate(name)
  if C_XMLUtil and C_XMLUtil.GetTemplateInfo then
    return C_XMLUtil.GetTemplateInfo(name) ~= nil
  end
  return true
end

local function text(parent, font, str, justify)
  local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
  if str then fs:SetText(str) end
  fs:SetJustifyH(justify or "LEFT")
  fs:SetWordWrap(false)
  return fs
end

local function button(parent, label, width)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(width, 22)
  b:SetText(label)
  return b
end

local function setLocked(b, on)
  if on then b:LockHighlight() else b:UnlockHighlight() end
end

local function background(frame, a)
  local bg = frame:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(0, 0, 0, a or 0.35)
  return bg
end

local function divider(parent)
  local line = parent:CreateTexture(nil, "ARTWORK")
  line:SetColorTexture(1, 0.82, 0, 0.3)
  line:SetHeight(1)
  return line
end

local function tip(widget, line)
  widget:HookScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine(line, 1, 1, 1, true)
    GameTooltip:Show()
  end)
  widget:HookScript("OnLeave", GameTooltip_Hide)
end

local function itemInfo(itemID)
  local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  local name, _, _, _, _, _, _, _, _, icon, sellPrice = get(itemID)
  if not name and C_Item and C_Item.RequestLoadItemDataByID then
    C_Item.RequestLoadItemDataByID(itemID)
  end
  return name, icon, sellPrice
end

local function itemIcon(itemID)
  local getIcon = (C_Item and C_Item.GetItemIconByID) or GetItemIcon
  return (getIcon and getIcon(itemID)) or select(2, itemInfo(itemID)) or 134400 -- question mark
end

local function boltName(cloth)
  return itemInfo(cloth.boltID) or ("Bolt of " .. cloth.name .. (cloth.key == "runecloth" and "" or " Cloth"))
end

local function shortDate(t) return date("%d %b", t) end
local function shortDateTime(t) return date("%d %b %H:%M", t) end
local function longDate(t) return date("%d %b %Y %H:%M", t) end

local function colored(copper)
  return SB.FormatMoney(copper, copper > 0 and "ff40d040" or copper < 0 and "ffff5050" or nil)
end

local function percent(margin)
  if not margin then return "-" end
  local color = margin > 0 and "ff40d040" or margin < 0 and "ffff5050" or "ffffffff"
  return ("|c%s%.1f%%|r"):format(color, margin * 100)
end

-- InputBoxTemplate's border caps sit inside the box, so right-aligned digits
-- need padding to stay clear of the right cap.
local function numberBox(parent, width, letters, justify)
  local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
  box:SetSize(width, 18)
  box:SetAutoFocus(false)
  box:SetNumeric(true)
  box:SetMaxLetters(letters)
  box:SetJustifyH(justify or "RIGHT")
  if justify == "CENTER" then box:SetTextInsets(0, 2, 0, 0) else box:SetTextInsets(0, 7, 0, 0) end
  box:SetScript("OnEnterPressed", box.ClearFocus)
  box:SetScript("OnEscapePressed", box.ClearFocus)
  return box
end

-- Gold / silver / copper input boxes. onChange(copper) runs on user edits.
local function moneyInput(parent, onChange)
  local m = CreateFrame("Frame", nil, parent)
  m:SetSize(176, 20)
  local boxes = {}
  local specs = {
    { 52, 6, "Interface\\MoneyFrame\\UI-GoldIcon" },
    { 30, 2, "Interface\\MoneyFrame\\UI-SilverIcon" },
    { 30, 2, "Interface\\MoneyFrame\\UI-CopperIcon" },
  }
  local prev
  for i, spec in ipairs(specs) do
    local box = numberBox(m, spec[1], spec[2])
    if prev then box:SetPoint("LEFT", prev, "RIGHT", 8, 0) else box:SetPoint("LEFT", 6, 0) end
    local coin = m:CreateTexture(nil, "ARTWORK")
    coin:SetSize(12, 12)
    coin:SetTexture(spec[3])
    coin:SetPoint("LEFT", box, "RIGHT", 1, 0)
    box:SetScript("OnTextChanged", function(_, user)
      if user then onChange(m:GetValue()) end
    end)
    box:SetScript("OnTabPressed", function()
      local nextBox = boxes[i % #specs + 1]
      nextBox:SetFocus()
      nextBox:HighlightText()
    end)
    boxes[i] = box
    prev = coin
  end
  function m:GetValue()
    local g, s, c = tonumber(boxes[1]:GetText()) or 0, tonumber(boxes[2]:GetText()) or 0, tonumber(boxes[3]:GetText()) or 0
    return g * 10000 + s * 100 + c
  end
  function m:SetValue(copper)
    copper = copper or 0
    local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    boxes[1]:SetText(g > 0 and tostring(g) or "")
    boxes[2]:SetText((g > 0 or s > 0) and tostring(s) or "")
    boxes[3]:SetText(copper > 0 and tostring(c) or "")
  end
  function m:HasFocus()
    for _, b in ipairs(boxes) do if b:HasFocus() then return true end end
    return false
  end
  return m
end

-- A scrolling list of pooled rows. makeRow(content) builds one row.
local function scrollList(parent, name, makeRow)
  local template = UI.hasTemplate("UIPanelScrollFrameTemplate") and "UIPanelScrollFrameTemplate" or "ScrollFrameTemplate"
  local scroll = CreateFrame("ScrollFrame", name, parent, template)
  local content = CreateFrame("Frame", nil, scroll)
  content:SetSize(1, 1)
  scroll:SetScrollChild(content)
  scroll:SetScript("OnSizeChanged", function(_, w) content:SetWidth(w) end)
  local list = { scroll = scroll, content = content, rows = {} }
  function list:Row(i)
    local row = self.rows[i]
    if not row then
      row = makeRow(content)
      row:SetHeight(ROW_H)
      row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
      row:SetPoint("RIGHT", content, "RIGHT")
      self.rows[i] = row
    end
    row:Show()
    return row
  end
  function list:Finish(count)
    for i = count + 1, #self.rows do self.rows[i]:Hide() end
    content:SetHeight(math.max(1, count * ROW_H))
  end
  return list
end

---------------------------------------------------------------------------
-- Data for the selected cloth
---------------------------------------------------------------------------

local function current()
  return SB.BY_KEY[SB.db.settings.selected] or SB.CLOTHS[1]
end

local function boltPrice(cloth)
  return SB.db.settings.boltPrice[cloth.key] or 0
end

local function setBoltPrice(cloth, copper)
  SB.db.settings.boltPrice[cloth.key] = (copper and copper > 0) and copper or nil
end

function SB:PurchaseExists(id)
  for _, p in ipairs(self.db.purchases) do
    if p.id == id then return true end
  end
  return false
end

local function selectedPurchases(cloth)
  local list, qty, cost = {}, 0, 0
  for _, p in ipairs(SB:PurchasesFor(cloth.itemID)) do
    if selected[p.id] then
      table.insert(list, p)
      qty, cost = qty + p.qty, cost + p.total
    end
  end
  return list, qty, cost
end

local function calculate(cloth)
  local st = SB.db.settings
  local _, qty, cost = selectedPurchases(cloth)
  local _, _, vendorPrice = itemInfo(cloth.boltID)
  return SB.Calculate({
    quantity = qty,
    cost = cost,
    ratio = cloth.ratio,
    boltPrice = boltPrice(cloth),
    vendorPrice = vendorPrice or 0,
    neutral = st.neutral,
    duration = st.duration,
    relists = st.relists,
  })
end

local function markSold()
  local cloth = current()
  local list = selectedPurchases(cloth)
  local r = calculate(cloth)
  if r.bolts == 0 or r.boltPrice == 0 then return end
  local ids = {}
  for _, p in ipairs(list) do ids[p.id] = true end
  local taken = SB:TakePurchases(ids)
  table.insert(SB.db.sales, {
    id = SB:NextID(),
    time = time(),
    item = cloth.itemID,
    qty = r.quantity,
    cost = r.cost,
    bolts = r.bolts,
    boltPrice = r.boltPrice,
    revenue = r.revenue,
    cut = r.cut,
    depositLost = r.depositLost,
    profit = r.profit,
    neutral = SB.db.settings.neutral,
    purchases = taken,
  })
  for id in pairs(ids) do selected[id] = nil end
  SB.Print(("Sold %d bolts of %s for a profit of %s."):format(r.bolts, cloth.name, colored(r.profit)))
  SB:OnDataChanged()
end

local function selectedSalesFor(cloth)
  local list = {}
  for _, sale in ipairs(SB:SalesFor(cloth.itemID)) do
    if selectedSales[sale.id] then table.insert(list, sale) end
  end
  return list
end

-- data = { cloth, history }: which list the delete applies to.
local function deleteSelected(data)
  local ids = {}
  if data.history then
    for _, sale in ipairs(selectedSalesFor(data.cloth)) do ids[sale.id] = true end
    SB:TakeSales(ids)
    for id in pairs(ids) do selectedSales[id] = nil end
  else
    for _, p in ipairs(selectedPurchases(data.cloth)) do ids[p.id] = true end
    SB:TakePurchases(ids)
    for id in pairs(ids) do selected[id] = nil end
  end
  SB:OnDataChanged()
end

StaticPopupDialogs.SILKBOYS_DELETE = {
  text = "Delete %d selected %s? This cannot be undone.",
  button1 = YES,
  button2 = NO,
  OnAccept = function(_, data) deleteSelected(data) end,
  timeout = 0,
  whileDead = true,
  hideOnEscape = true,
  preferredIndex = 3,
}

local function confirmDelete()
  local cloth = current()
  local history = W.purchasesHistory
  local n = history and #selectedSalesFor(cloth) or #selectedPurchases(cloth)
  if n == 0 then return end
  local what = ("%s %s%s"):format(cloth.name, history and "sale" or "purchase", n == 1 and "" or "s")
  local dialog = StaticPopup_Show("SILKBOYS_DELETE", n, what)
  if dialog then dialog.data = { cloth = cloth, history = history } end
end

---------------------------------------------------------------------------
-- Settings bar
---------------------------------------------------------------------------

local function buildSettingsBar(f)
  local bar = CreateFrame("Frame", nil, f)
  bar:SetPoint("TOPLEFT")
  bar:SetPoint("TOPRIGHT")
  bar:SetHeight(26)

  local relist = numberBox(bar, 30, 2, "CENTER")
  relist:SetPoint("RIGHT", -4, 0)
  relist:SetScript("OnTextChanged", function(self, user)
    if user then
      SB.db.settings.relists = tonumber(self:GetText()) or 0
      UI.RefreshRight()
    end
  end)
  relist:SetScript("OnEditFocusLost", function() SB:RefreshAll() end)
  W.relistBox = relist
  local relistLabel = text(bar, "GameFontNormalSmall", "Relists")
  relistLabel:SetPoint("RIGHT", relist, "LEFT", -8, 0)

  W.durationButtons = {}
  local anchor = relistLabel
  for _, d in ipairs({ 24, 8, 2 }) do
    local b = button(bar, d .. "h", 38)
    b:SetPoint("RIGHT", anchor, "LEFT", anchor == relistLabel and -12 or -2, 0)
    b:SetScript("OnClick", function()
      SB.db.settings.duration = d
      SB:RefreshAll()
    end)
    tip(b, ("List bolts for %d hours. Used for posting and for the deposit, which you lose each time a listing expires."):format(d))
    W.durationButtons[d] = b
    anchor = b
  end
  local durLabel = text(bar, "GameFontNormalSmall", "Listing")
  durLabel:SetPoint("RIGHT", anchor, "LEFT", -6, 0)

  -- House: set from the auctioneer when the auction house opens (Market.lua).
  local house = CreateFrame("Frame", nil, bar)
  house:SetHeight(22)
  house:SetPoint("LEFT", 4, 0)
  house:SetPoint("RIGHT", durLabel, "LEFT", -14, 0)
  W.houseText = text(house, "GameFontHighlight")
  W.houseText:SetPoint("LEFT")
  house:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:AddLine("Auction house", 1, 0.82, 0)
    GameTooltip:AddLine("Picked up from the auctioneer you are talking to. Alliance and Horde houses take a 5% cut; "
      .. "the neutral Blackwater house takes 15% and five times the deposit.", 1, 1, 1, true)
    local h = SB.Market.house
    if h then GameTooltip:AddLine("Detected from " .. h.source .. ".", 0.6, 0.6, 0.6, true) end
    GameTooltip:Show()
  end)
  house:SetScript("OnLeave", GameTooltip_Hide)
  tip(relist, "How many times the bolts expire unsold before they sell. Each expiry loses the deposit.")
end

---------------------------------------------------------------------------
-- Vertical cloth tabs
---------------------------------------------------------------------------

local function selectCloth(cloth)
  SB.db.settings.selected = cloth.key
  W.purchasesHistory = false
  SB:RefreshAll()
  SB.Market:SearchIfStale(cloth.boltID)
end

local function buildClothTabs(f)
  W.clothTabs = {}
  for i, cloth in ipairs(SB.CLOTHS) do
    local b = CreateFrame("Button", nil, f)
    b:SetSize(TABS_W, 52)
    b:SetPoint("TOPLEFT", 0, BODY_TOP - (i - 1) * 56)
    background(b, 0.45)
    b.selectedBg = b:CreateTexture(nil, "BORDER")
    b.selectedBg:SetAllPoints()
    b.selectedBg:SetColorTexture(1, 0.82, 0, 0.18)
    b.edge = b:CreateTexture(nil, "ARTWORK")
    b.edge:SetPoint("TOPRIGHT")
    b.edge:SetPoint("BOTTOMRIGHT")
    b.edge:SetWidth(3)
    b.edge:SetColorTexture(1, 0.82, 0, 0.9)
    b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")

    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(32, 32)
    b.icon:SetPoint("LEFT", 8, 0)
    b.name = text(b, "GameFontNormal", cloth.name)
    b.name:SetPoint("TOPLEFT", b.icon, "TOPRIGHT", 8, -1)
    b.name:SetPoint("RIGHT", -6, 0)
    b.sub = text(b, "GameFontDisableSmall")
    b.sub:SetPoint("BOTTOMLEFT", b.icon, "BOTTOMRIGHT", 8, 1)
    b.sub:SetPoint("RIGHT", -6, 0)

    b:SetScript("OnClick", function()
      PlaySound(SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_TAB or 841)
      selectCloth(cloth)
    end)
    b.cloth = cloth
    W.clothTabs[i] = b
  end
end

local function refreshClothTabs()
  local cur = current()
  for _, b in ipairs(W.clothTabs) do
    local cloth = b.cloth
    local isCur = cloth == cur
    b.icon:SetTexture(itemIcon(cloth.itemID))
    b.selectedBg:SetShown(isCur)
    b.edge:SetShown(isCur)
    b.name:SetFontObject(isCur and "GameFontHighlight" or "GameFontNormal")
    local qty = 0
    for _, p in ipairs(SB:PurchasesFor(cloth.itemID)) do qty = qty + p.qty end
    b.sub:SetText(qty > 0 and ("%d cloth on hand"):format(qty) or ("%d cloth = 1 bolt"):format(cloth.ratio))
  end
end

---------------------------------------------------------------------------
-- Purchases (middle)
---------------------------------------------------------------------------

local function purchaseRow(content)
  local row = CreateFrame("Button", nil, content)
  row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
  row.check = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
  row.check:SetSize(20, 20)
  row.check:SetPoint("LEFT", -1, 0)

  row.date = text(row, nil, nil, "LEFT")
  row.date:SetPoint("LEFT", 22, 0)
  row.date:SetWidth(76)
  row.qty = text(row, nil, nil, "RIGHT")
  row.qty:SetPoint("LEFT", 98, 0)
  row.qty:SetWidth(30)
  row.each = text(row, nil, nil, "RIGHT")
  row.each:SetPoint("LEFT", 130, 0)
  row.each:SetWidth(66)
  row.total = text(row, nil, nil, "RIGHT")
  row.total:SetPoint("LEFT", 198, 0)
  row.total:SetPoint("RIGHT", -2, 0)

  local function toggle()
    if row.sale then
      local id = row.sale.id
      selectedSales[id] = not selectedSales[id] or nil
      UI.RefreshPurchases()
      return
    end
    if not row.purchase then return end
    local id = row.purchase.id
    selected[id] = not selected[id] or nil
    postQty[current().key] = nil
    UI.RefreshPurchases()
    UI.RefreshRight()
  end
  row:SetScript("OnClick", toggle)
  row.check:SetScript("OnClick", toggle)

  row:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    local cloth = current()
    if self.purchase then
      local p = self.purchase
      GameTooltip:AddLine(("%d %s"):format(p.qty, cloth.name))
      GameTooltip:AddDoubleLine("Bought", longDate(p.time), 1, 1, 1, 1, 1, 1)
      GameTooltip:AddDoubleLine("Each", SB.FormatMoney(math.floor(p.total / p.qty)), 1, 1, 1, 1, 1, 1)
      GameTooltip:AddDoubleLine("Total", SB.FormatMoney(p.total), 1, 1, 1, 1, 1, 1)
    elseif self.sale then
      local sale = self.sale
      GameTooltip:AddLine(("Sold %d bolts"):format(sale.bolts))
      GameTooltip:AddDoubleLine("Marked sold", longDate(sale.time), 1, 1, 1, 1, 1, 1)
      GameTooltip:AddDoubleLine("Cloth", ("%d from %d purchases"):format(sale.qty, #(sale.purchases or {})), 1, 1, 1, 1, 1, 1)
      GameTooltip:AddDoubleLine("Price per bolt", SB.FormatMoney(sale.boltPrice), 1, 1, 1, 1, 1, 1)
      GameTooltip:AddDoubleLine("Cost", SB.FormatMoney(sale.cost), 1, 1, 1, 1, 1, 1)
      GameTooltip:AddDoubleLine("Revenue", SB.FormatMoney(sale.revenue), 1, 1, 1, 1, 1, 1)
      GameTooltip:AddDoubleLine(sale.neutral and "Blackwater cut" or "Auction cut", SB.FormatMoney(sale.cut), 1, 1, 1, 1, 1, 1)
      GameTooltip:AddDoubleLine("House", sale.neutral and "Blackwater" or "Faction", 1, 1, 1, 1, 1, 1)
      if (sale.depositLost or 0) > 0 then
        GameTooltip:AddDoubleLine("Deposits lost", SB.FormatMoney(sale.depositLost), 1, 1, 1, 1, 1, 1)
      end
      GameTooltip:AddDoubleLine("Profit", colored(sale.profit), 1, 1, 1, 1, 1, 1)
    end
    GameTooltip:Show()
  end)
  row:SetScript("OnLeave", GameTooltip_Hide)
  return row
end

local function buildPurchases(f)
  local p = CreateFrame("Frame", nil, f)
  p:SetPoint("TOPLEFT", TABS_W + GAP, BODY_TOP)
  p:SetPoint("BOTTOMLEFT", TABS_W + GAP, 0)
  p:SetWidth(LIST_W)
  background(p)
  W.purchases = p

  W.listTitle = text(p, "GameFontNormal")
  W.listTitle:SetPoint("TOPLEFT", 8, -9)
  W.viewButton = button(p, "History", 84)
  W.viewButton:SetPoint("TOPRIGHT", -6, -5)
  W.viewButton:SetScript("OnClick", function()
    W.purchasesHistory = not W.purchasesHistory
    UI.RefreshPurchases()
  end)

  W.allCheck = CreateFrame("CheckButton", nil, p, "UICheckButtonTemplate")
  W.allCheck:SetSize(20, 20)
  W.allCheck:SetPoint("TOPLEFT", 5, -32)
  W.allCheck:SetScript("OnClick", function(self)
    if W.purchasesHistory then
      for _, sale in ipairs(SB:SalesFor(current().itemID)) do
        selectedSales[sale.id] = self:GetChecked() or nil
      end
      UI.RefreshPurchases()
      return
    end
    for _, pur in ipairs(SB:PurchasesFor(current().itemID)) do
      selected[pur.id] = self:GetChecked() or nil
    end
    postQty[current().key] = nil
    UI.RefreshPurchases()
    UI.RefreshRight()
  end)

  local hy = -36
  W.head = {
    date = text(p, "GameFontNormalSmall", nil, "LEFT"),
    qty = text(p, "GameFontNormalSmall", nil, "RIGHT"),
    each = text(p, "GameFontNormalSmall", nil, "RIGHT"),
    total = text(p, "GameFontNormalSmall", nil, "RIGHT"),
  }
  W.head.date:SetPoint("TOPLEFT", 28, hy)
  W.head.date:SetWidth(76)
  W.head.qty:SetPoint("TOPLEFT", 104, hy)
  W.head.qty:SetWidth(30)
  W.head.each:SetPoint("TOPLEFT", 136, hy)
  W.head.each:SetWidth(66)
  W.head.total:SetPoint("TOPLEFT", 204, hy)
  W.head.total:SetPoint("RIGHT", p, "RIGHT", -30, 0)

  W.purchaseList = scrollList(p, "SilkBoysPurchaseScroll", purchaseRow)
  W.purchaseList.scroll:SetPoint("TOPLEFT", 6, -52)
  W.purchaseList.scroll:SetPoint("BOTTOMRIGHT", -28, 40)

  W.listEmpty = text(p, "GameFontDisableSmall", nil, "CENTER")
  W.listEmpty:SetPoint("TOPLEFT", W.purchaseList.scroll, "TOPLEFT", 8, -12)
  W.listEmpty:SetPoint("RIGHT", W.purchaseList.scroll, "RIGHT", -8, 0)
  W.listEmpty:SetWordWrap(true)

  local line = divider(p)
  line:SetPoint("BOTTOMLEFT", 6, 36)
  line:SetPoint("BOTTOMRIGHT", -6, 36)

  W.soldButton = button(p, "Mark sold", 100)
  W.soldButton:SetPoint("BOTTOMLEFT", 6, 8)
  W.soldButton:SetScript("OnClick", markSold)
  tip(W.soldButton, "Move the ticked purchases into History, with the profit at the price per bolt on the right.")
  W.deleteButton = button(p, "Delete", 80)
  W.deleteButton:SetPoint("BOTTOMRIGHT", -6, 8)
  W.deleteButton:SetScript("OnClick", confirmDelete)

  W.historySummary = text(p, "GameFontHighlightSmall")
  W.historySummary:SetPoint("BOTTOMLEFT", 8, 6)
  W.historySummary:SetPoint("RIGHT", W.deleteButton, "LEFT", -6, 0)
  W.historySummary:SetHeight(26)
  W.historySummary:SetWordWrap(true)
end

function UI.RefreshPurchases()
  local cloth = current()
  local history = W.purchasesHistory
  local items = history and SB:SalesFor(cloth.itemID) or SB:PurchasesFor(cloth.itemID)

  W.listTitle:SetText(history and (cloth.name .. " sold") or (cloth.name .. " purchases"))
  W.viewButton:SetText(history and "Purchases" or "History")
  W.head.date:SetText(history and "Sold" or "Bought")
  W.head.qty:SetText(history and "Bolts" or "Qty")
  W.head.each:SetText(history and "Per bolt" or "Each")
  W.head.total:SetText(history and "Profit" or "Total")

  local set = history and selectedSales or selected
  local allSelected = #items > 0
  for _, item in ipairs(items) do
    if not set[item.id] then allSelected = false end
  end
  if not history then
    for id in pairs(selected) do
      if not SB:PurchaseExists(id) then selected[id] = nil end
    end
  end
  W.allCheck:SetChecked(allSelected)

  local list = W.purchaseList
  for i, item in ipairs(items) do
    local row = list:Row(i)
    row.check:SetChecked(set[item.id] == true)
    if history then
      row.purchase, row.sale = nil, item
      row.date:SetText(shortDate(item.time))
      row.qty:SetText(item.bolts)
      row.each:SetText(SB.FormatMoney(item.boltPrice))
      row.total:SetText(colored(item.profit))
    else
      row.purchase, row.sale = item, nil
      row.date:SetText(shortDateTime(item.time))
      row.qty:SetText(item.qty)
      row.each:SetText(SB.FormatMoney(math.floor(item.total / item.qty)))
      row.total:SetText(SB.FormatMoney(item.total))
    end
  end
  list:Finish(#items)

  W.listEmpty:SetShown(#items == 0)
  W.listEmpty:SetText(history and "Nothing marked sold yet."
    or ("No purchases yet. %s you buy out on the auction house shows up here."):format(cloth.name))

  W.soldButton:SetShown(not history)
  W.historySummary:SetShown(history)
  if history then
    local bolts, profit = 0, 0
    for _, sale in ipairs(items) do bolts, profit = bolts + sale.bolts, profit + sale.profit end
    W.historySummary:SetText(("%d sale%s, %d bolts\nTotal profit %s"):format(
      #items, #items == 1 and "" or "s", bolts, colored(profit)))
    W.deleteButton:SetEnabled(#selectedSalesFor(cloth) > 0)
  else
    local r = calculate(cloth)
    W.soldButton:SetEnabled(r.bolts > 0 and r.boltPrice > 0)
    W.deleteButton:SetEnabled(r.quantity > 0)
  end
end

---------------------------------------------------------------------------
-- Right side: profit, posting, current auctions
---------------------------------------------------------------------------

local PROFIT_H = 160
local POST_H = 62

local function stat(parent, label)
  return {
    label = text(parent, "GameFontNormalSmall", label),
    value = text(parent, "GameFontHighlightSmall", nil, "RIGHT"),
  }
end

local function auctionRow(content)
  local row = CreateFrame("Button", nil, content)
  row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
  row.price = text(row, nil, nil, "RIGHT")
  row.price:SetPoint("LEFT", 4, 0)
  row.price:SetWidth(110)
  row.qty = text(row, nil, nil, "RIGHT")
  row.qty:SetPoint("LEFT", 120, 0)
  row.qty:SetWidth(80)
  row.mine = text(row, "GameFontGreenSmall", nil, "LEFT")
  row.mine:SetPoint("LEFT", 216, 0)
  row.mine:SetPoint("RIGHT", -4, 0)
  row:SetScript("OnClick", function(self)
    local cloth = current()
    local price = self.data.owned and self.data.unitPrice or SB.Market:Undercut(cloth.boltID, self.data.unitPrice)
    setBoltPrice(cloth, price)
    W.price:SetValue(price)
    UI.RefreshRight()
    UI.RefreshPurchases()
  end)
  row:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    local d = self.data
    GameTooltip:AddLine(("%d at %s each"):format(d.quantity, SB.FormatMoney(d.unitPrice)))
    if d.owned then
      GameTooltip:AddLine(("Yours%s. Click to match it."):format(d.ownedQuantity and (": " .. d.ownedQuantity) or ""), 0.25, 0.85, 0.25)
    else
      GameTooltip:AddLine("Click to undercut it.", 1, 1, 1)
    end
    GameTooltip:Show()
  end)
  row:SetScript("OnLeave", GameTooltip_Hide)
  return row
end

local function buildRight(f)
  local r = CreateFrame("Frame", nil, f)
  r:SetPoint("TOPLEFT", TABS_W + GAP + LIST_W + GAP, BODY_TOP)
  r:SetPoint("BOTTOMRIGHT")
  background(r)
  W.right = r

  -- Profit
  W.boltIcon = r:CreateTexture(nil, "ARTWORK")
  W.boltIcon:SetSize(24, 24)
  W.boltIcon:SetPoint("TOPLEFT", 8, -6)
  W.boltTitle = text(r, "GameFontNormal")
  W.boltTitle:SetPoint("LEFT", W.boltIcon, "RIGHT", 6, 0)
  W.price = moneyInput(r, function(copper)
    setBoltPrice(current(), copper)
    UI.RefreshRight()
    UI.RefreshPurchases()
  end)
  local priceLabel = text(r, "GameFontNormalSmall", "Price per bolt")
  priceLabel:SetPoint("TOPLEFT", 8, -40)
  W.price:SetPoint("LEFT", priceLabel, "RIGHT", 4, 0)

  W.summary = text(r, "GameFontHighlightSmall")
  W.summary:SetPoint("TOPLEFT", 8, -64)
  W.summary:SetPoint("RIGHT", -8, 0)

  -- Two columns of figures; positions are set in layoutRight.
  W.stats = {
    cost = stat(r, "Cloth cost"),
    revenue = stat(r, "Bolt revenue"),
    cut = stat(r, "Auction cut"),
    deposit = stat(r, "Deposits lost"),
    profit = stat(r, "Profit"),
    margin = stat(r, "Margin"),
    breakEven = stat(r, "Break-even"),
    upfront = stat(r, "Up front"),
  }
  W.stats.profit.label:SetFontObject("GameFontNormal")
  W.stats.profit.value:SetFontObject("GameFontHighlight")
  W.statOrder = { { "cost", "revenue" }, { "cut", "deposit" }, { "profit", "margin" }, { "breakEven", "upfront" } }

  local line1 = divider(r)
  line1:SetPoint("TOPLEFT", 6, -PROFIT_H)
  line1:SetPoint("TOPRIGHT", -6, -PROFIT_H)

  -- Post
  local py = -PROFIT_H - 12
  local postLabel = text(r, "GameFontNormal", "Post")
  postLabel:SetPoint("TOPLEFT", 8, py)
  W.qtyBox = numberBox(r, 48, 4)
  W.qtyBox:SetPoint("LEFT", postLabel, "RIGHT", 14, 0)
  W.qtyBox:SetScript("OnTextChanged", function(self, user)
    if user then
      postQty[current().key] = tonumber(self:GetText())
      UI.RefreshPost()
    end
  end)
  W.bagText = text(r, "GameFontHighlightSmall")
  W.bagText:SetPoint("LEFT", W.qtyBox, "RIGHT", 6, 0)
  W.maxButton = button(r, "Max", 48)
  W.maxButton:SetPoint("LEFT", W.bagText, "RIGHT", 6, 0)
  W.maxButton:SetScript("OnClick", function()
    local cloth = current()
    postQty[cloth.key] = SB.Market:BagCount(cloth.boltID)
    UI.RefreshPost()
  end)
  W.postButton = button(r, "Post", 80)
  W.postButton:SetPoint("TOPRIGHT", -6, py + 4)
  W.postButton:SetScript("OnClick", function()
    local cloth = current()
    local ok, err = SB.Market:Post(cloth.boltID, tonumber(W.qtyBox:GetText()) or 0, boltPrice(cloth), SB.db.settings.duration)
    if not ok then SB.Print(err) end
  end)
  W.postSummary = text(r, "GameFontDisableSmall")
  W.postSummary:SetPoint("TOPLEFT", 8, py - 26)
  W.postSummary:SetPoint("RIGHT", -8, 0)

  local line2 = divider(r)
  line2:SetPoint("TOPLEFT", 6, -PROFIT_H - POST_H)
  line2:SetPoint("TOPRIGHT", -6, -PROFIT_H - POST_H)

  -- Current auctions
  local ay = -PROFIT_H - POST_H - 10
  W.auctionTitle = text(r, "GameFontNormal", "Auctions")
  W.auctionTitle:SetPoint("TOPLEFT", 8, ay)
  W.refreshButton = button(r, "Refresh", 76)
  W.refreshButton:SetPoint("TOPRIGHT", -6, ay + 4)
  W.refreshButton:SetScript("OnClick", function() SB.Market:Search(current().boltID) end)
  W.auctionStatus = text(r, "GameFontDisableSmall", nil, "RIGHT")
  W.auctionStatus:SetPoint("RIGHT", W.refreshButton, "LEFT", -8, 0)

  local hy = ay - 22
  local h1 = text(r, "GameFontNormalSmall", "Price each", "RIGHT")
  h1:SetPoint("TOPLEFT", 10, hy)
  h1:SetWidth(110)
  local h2 = text(r, "GameFontNormalSmall", "Available", "RIGHT")
  h2:SetPoint("TOPLEFT", 126, hy)
  h2:SetWidth(80)

  W.auctionList = scrollList(r, "SilkBoysAuctionScroll", auctionRow)
  W.auctionList.scroll:SetPoint("TOPLEFT", 6, hy - 16)
  W.auctionList.scroll:SetPoint("BOTTOMRIGHT", -28, 6)
  W.auctionEmpty = text(r, "GameFontDisableSmall", nil, "CENTER")
  W.auctionEmpty:SetPoint("TOPLEFT", W.auctionList.scroll, "TOPLEFT", 8, -12)
  W.auctionEmpty:SetPoint("RIGHT", W.auctionList.scroll, "RIGHT", -8, 0)
  W.auctionEmpty:SetWordWrap(true)
end

local function layoutRight()
  local colW = (W.right:GetWidth() - 24) / 2
  for rowIndex, pair in ipairs(W.statOrder) do
    for col, key in ipairs(pair) do
      local s = W.stats[key]
      local x = 8 + (col - 1) * (colW + 8)
      local y = -82 - (rowIndex - 1) * 19
      s.label:ClearAllPoints()
      s.label:SetPoint("TOPLEFT", W.right, "TOPLEFT", x, y)
      s.value:ClearAllPoints()
      s.value:SetPoint("TOPRIGHT", W.right, "TOPLEFT", x + colW, y)
    end
  end
end

function UI.RefreshProfit()
  local cloth = current()
  local st = SB.db.settings
  local r = calculate(cloth)

  W.boltIcon:SetTexture(itemIcon(cloth.boltID))
  W.boltTitle:SetText(boltName(cloth))
  if not W.price:HasFocus() then W.price:SetValue(boltPrice(cloth)) end

  if r.quantity == 0 then
    W.summary:SetText("|cff999999Tick purchases on the left to work out their profit.|r")
  else
    local left = r.leftover > 0 and (", %d cloth left over"):format(r.leftover) or ""
    W.summary:SetText(("%d cloth makes %d bolt%s%s"):format(r.quantity, r.bolts, r.bolts == 1 and "" or "s", left))
  end

  local hasPrice = r.boltPrice > 0
  local any = r.quantity > 0
  local x = W.stats
  x.cost.value:SetText(SB.FormatMoney(r.cost))
  x.revenue.value:SetText(hasPrice and SB.FormatMoney(r.revenue) or "-")
  x.cut.label:SetText(("%s cut (%d%%)"):format(st.neutral and "Blackwater" or "Auction", math.floor(SB.CutRate(st.neutral) * 100 + 0.5)))
  x.cut.value:SetText(hasPrice and SB.FormatMoney(r.cut) or "-")
  x.deposit.label:SetText(("Deposits lost (%d)"):format(st.relists))
  x.deposit.value:SetText(SB.FormatMoney(r.depositLost))
  x.profit.value:SetText((any and hasPrice) and colored(r.profit) or "-")
  x.margin.value:SetText((any and hasPrice) and percent(r.margin) or "-")
  x.breakEven.value:SetText(r.breakEven and SB.FormatMoney(r.breakEven) or "-")
  x.upfront.value:SetText(any and SB.FormatMoney(r.upfront) or "-")
end

function UI.RefreshPost()
  local cloth = current()
  local st = SB.db.settings
  local inBags = SB.Market:BagCount(cloth.boltID)
  -- Quantity: what was typed, else the bolts the ticked purchases make (up to
  -- what is in the bags), else everything in the bags.
  local ticked = calculate(cloth).bolts
  local fromTicks = not postQty[cloth.key] and ticked > 0
  local qty = postQty[cloth.key] or (fromTicks and math.min(ticked, inBags)) or inBags
  if not W.qtyBox:HasFocus() then W.qtyBox:SetText(qty > 0 and tostring(qty) or "") end
  W.bagText:SetText(("of %d in bags"):format(inBags))

  local price = boltPrice(cloth)
  local _, _, vendorPrice = itemInfo(cloth.boltID)
  local canPost = SB.Market:CanPost()
  if not canPost then
    W.postSummary:SetText("This client cannot post from here. Use the Sell tab.")
  elseif inBags == 0 then
    W.postSummary:SetText(("No %s in your bags."):format(boltName(cloth)))
  elseif qty < 1 or price < 1 then
    W.postSummary:SetText("Set a quantity and a price per bolt.")
  else
    local deposit = SB.Market:Deposit(cloth.boltID, qty, st.duration, st.neutral, vendorPrice)
    local note = ""
    if fromTicks then
      note = ticked > inBags and (" |cffffa040(ticked make %d, only %d in bags)|r"):format(ticked, inBags)
        or " |cff999999(from ticked)|r"
    end
    W.postSummary:SetText(("%d bolts at %s each for %dh. Deposit %s%s"):format(
      qty, SB.FormatMoney(price), st.duration, SB.FormatMoney(deposit), note))
  end
  W.postButton:SetEnabled(canPost and qty >= 1 and qty <= inBags and price >= 1)
  W.maxButton:SetEnabled(inBags > 0)
end

function UI.RefreshAuctions()
  local cloth = current()
  local M = SB.Market
  local r = M.results[cloth.boltID]
  local list = r and r.list or {}

  if M.searching[cloth.boltID] then
    W.auctionStatus:SetText("Searching...")
  elseif r then
    W.auctionStatus:SetText(("%d listed, updated %s"):format(r.total, date("%H:%M", r.updated)))
  else
    W.auctionStatus:SetText("")
  end
  W.refreshButton:SetEnabled(M:Available())

  for i, data in ipairs(list) do
    local row = W.auctionList:Row(i)
    row.data = data
    row.price:SetText(SB.FormatMoney(data.unitPrice))
    row.qty:SetText(data.quantity)
    row.mine:SetText(data.owned and "Yours" or "")
  end
  W.auctionList:Finish(#list)

  W.auctionEmpty:SetShown(#list == 0)
  if not M:Available() then
    W.auctionEmpty:SetText("This client has no auction search API.")
  elseif M.searching[cloth.boltID] and not r then
    W.auctionEmpty:SetText("Searching...")
  elseif r then
    W.auctionEmpty:SetText(("No %s listed."):format(boltName(cloth)))
  else
    W.auctionEmpty:SetText("Press Refresh to load current auctions.")
  end
end

function UI.RefreshRight()
  if not W.right then return end
  UI.RefreshProfit()
  UI.RefreshPost()
  UI.RefreshAuctions()
end

---------------------------------------------------------------------------
-- Panel
---------------------------------------------------------------------------

function SB:RefreshAll()
  if not self.frame then return end
  local st = self.db.settings
  W.houseText:SetText(("%s auction house  |cff999999(%d%% cut)|r"):format(
    SB.Market:HouseName(), math.floor(SB.CutRate(st.neutral) * 100 + 0.5)))
  for d, b in pairs(W.durationButtons) do setLocked(b, st.duration == d) end
  if not W.relistBox:HasFocus() then W.relistBox:SetText(st.relists) end
  refreshClothTabs()
  UI.RefreshPurchases()
  UI.RefreshRight()
end

function SB:OnDataChanged()
  if self.frame and self.frame:IsShown() then self:RefreshAll() end
end

function SB:OnMarketChanged(itemID)
  if not (self.frame and self.frame:IsShown()) then return end
  local cloth = current()
  if itemID ~= cloth.boltID then return end
  -- First results with no price set yet: suggest undercutting the cheapest.
  local cheapest = SB.Market:Cheapest(itemID)
  if cheapest and boltPrice(cloth) == 0 then
    setBoltPrice(cloth, SB.Market:Undercut(itemID, cheapest.unitPrice))
  end
  UI.RefreshRight()
  UI.RefreshPurchases()
end

function UI.CreatePanel(ah)
  local f = CreateFrame("Frame", "SilkBoysFrame", ah)
  f:SetPoint("TOPLEFT", ah, "TOPLEFT", 8, -62)
  f:SetPoint("BOTTOMRIGHT", ah, "BOTTOMRIGHT", -8, 28)
  f:Hide()
  ah.SilkBoysFrame = f
  SB.frame = f

  buildSettingsBar(f)
  buildClothTabs(f)
  buildPurchases(f)
  buildRight(f)

  W.right:SetScript("OnSizeChanged", layoutRight)
  f:SetScript("OnShow", function()
    local ok, err = pcall(function()
      layoutRight()
      SB:RefreshAll()
      SB.Market:SearchIfStale(current().boltID)
    end)
    if not ok then SB.Print("|cffff5050Error:|r " .. tostring(err)) end
  end)
end

SB:On("GET_ITEM_INFO_RECEIVED", function()
  if SB.frame and SB.frame:IsShown() then SB:RefreshAll() end
end)
SB:On("BAG_UPDATE_DELAYED", function()
  if SB.frame and SB.frame:IsShown() then UI.RefreshPost() end
end)
