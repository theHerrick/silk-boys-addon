local _, SB = ...

--[[
Current auctions for the bolts, and posting bolts.

Searching: C_AuctionHouse.SendSearchQuery(itemKey, sorts, separateOwnerItems)
  commodities -> COMMODITY_SEARCH_RESULTS_UPDATED / _ADDED (itemID)
                 C_AuctionHouse.GetCommoditySearchResultInfo(itemID, i)
  items       -> ITEM_SEARCH_RESULTS_UPDATED / _ADDED (itemKey)
                 C_AuctionHouse.GetItemSearchResultInfo(itemKey, i)
Bolts should be commodities on WoW Forever; item results are read too in case.

Posting: C_AuctionHouse.PostCommodity(itemLocation, duration, quantity, unitPrice),
where duration is 1, 2 or 3 for the short, medium and long listing.
]]

local M = { results = {}, searching = {} }
SB.Market = M

local DURATION_INDEX = { [2] = 1, [8] = 2, [24] = 3 }
local STALE_AFTER = 60 -- seconds before switching tabs searches again

local AH = C_AuctionHouse

local function changed(itemID)
  if SB.OnMarketChanged then SB:OnMarketChanged(itemID) end
end

local function priceSorts()
  local order = Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price or 0
  return { { sortOrder = order, reverseSort = false } }
end

function M:Available()
  return AH and AH.SendSearchQuery and AH.MakeItemKey and true or false
end

function M:Search(itemID)
  if not self:Available() then return end
  if AH.IsThrottledMessageSystemReady and not AH.IsThrottledMessageSystemReady() then
    self.queued = itemID
    SB.Debug("Search throttled; queued")
    return
  end
  self.queued = nil
  self.searching[itemID] = true
  SB.Debug("Searching auctions for item " .. itemID)
  AH.SendSearchQuery(AH.MakeItemKey(itemID), priceSorts(), true)
  changed(itemID)
end

-- Searches if there are no results yet or they are more than a minute old.
function M:SearchIfStale(itemID)
  local r = self.results[itemID]
  if not self.searching[itemID] and (not r or time() - r.updated > STALE_AFTER) then
    self:Search(itemID)
  end
end

local function store(itemID, list)
  table.sort(list, function(a, b)
    if a.unitPrice ~= b.unitPrice then return a.unitPrice < b.unitPrice end
    return (a.owned and 1 or 0) > (b.owned and 1 or 0)
  end)
  local total = 0
  for _, row in ipairs(list) do total = total + row.quantity end
  M.results[itemID] = { list = list, total = total, updated = time() }
  M.searching[itemID] = nil
  changed(itemID)
end

local function readCommodities(itemID)
  if not SB.BY_BOLT[itemID] then return end
  local list = {}
  for i = 1, AH.GetNumCommoditySearchResults(itemID) or 0 do
    local r = AH.GetCommoditySearchResultInfo(itemID, i)
    if r and r.unitPrice and r.quantity then
      table.insert(list, {
        unitPrice = r.unitPrice,
        quantity = r.quantity,
        owned = (r.numOwnerItems or 0) > 0 or r.containsOwnerItem == true,
        ownedQuantity = r.numOwnerItems,
      })
    end
  end
  store(itemID, list)
end

local function readItems(itemKey)
  local itemID = type(itemKey) == "table" and itemKey.itemID
  if not itemID or not SB.BY_BOLT[itemID] then return end
  local byPrice = {}
  for i = 1, AH.GetNumItemSearchResults(itemKey) or 0 do
    local r = AH.GetItemSearchResultInfo(itemKey, i)
    if r and r.buyoutAmount and (r.quantity or 0) > 0 then
      local unit = math.floor(r.buyoutAmount / r.quantity)
      local owned = r.containsOwnerItem == true
      local k = unit .. (owned and "o" or "")
      local row = byPrice[k] or { unitPrice = unit, quantity = 0, owned = owned }
      row.quantity = row.quantity + r.quantity
      byPrice[k] = row
    end
  end
  local list = {}
  for _, row in pairs(byPrice) do table.insert(list, row) end
  store(itemID, list)
end

SB:On("COMMODITY_SEARCH_RESULTS_UPDATED", readCommodities)
SB:On("COMMODITY_SEARCH_RESULTS_ADDED", readCommodities)
SB:On("ITEM_SEARCH_RESULTS_UPDATED", readItems)
SB:On("ITEM_SEARCH_RESULTS_ADDED", readItems)
SB:On("AUCTION_HOUSE_THROTTLED_SYSTEM_READY", function()
  if M.queued then M:Search(M.queued) end
end)
SB:On("AUCTION_HOUSE_CLOSED", function()
  -- Each house has its own listings, so forget them when leaving.
  M.results, M.searching, M.queued = {}, {}, nil
end)

---------------------------------------------------------------------------
-- Which house: faction (Alliance/Horde, 5% cut) or Blackwater (neutral, 15%)
---------------------------------------------------------------------------

-- Neutral auction houses, used when the auctioneer cannot be read.
local NEUTRAL_PLACES = { ["Booty Bay"] = true, ["Gadgetzan"] = true, ["Everlook"] = true }

-- Called when the auction house opens. Faction auctioneers belong to the
-- Alliance or the Horde; the neutral (goblin) auctioneers belong to neither.
function M:DetectHouse()
  local neutral, faction, source
  if UnitExists and UnitExists("npc") then
    local group = UnitFactionGroup("npc")
    neutral = group ~= "Alliance" and group ~= "Horde"
    faction = not neutral and group or nil
    source = "auctioneer " .. (UnitName("npc") or "?") .. " (" .. tostring(group) .. ")"
  else
    local sub, zone = GetSubZoneText and GetSubZoneText() or "", GetZoneText and GetZoneText() or ""
    neutral = NEUTRAL_PLACES[sub] or NEUTRAL_PLACES[zone] or false
    faction = not neutral and UnitFactionGroup("player") or nil
    source = "zone " .. (sub ~= "" and sub or zone)
  end
  SB.db.settings.neutral = neutral
  self.house = { neutral = neutral, faction = faction, source = source }
  SB.Debug(("House: %s, from %s"):format(neutral and "Blackwater" or (faction or "faction"), source))
end

-- Short name of the current house for display.
function M:HouseName()
  local neutral = SB.db.settings.neutral
  if neutral then return "Blackwater" end
  return (self.house and self.house.faction) or UnitFactionGroup("player") or "Faction"
end

SB:On("AUCTION_HOUSE_SHOW", function() M:DetectHouse() end)

-- Price steps: if every listing is a whole number of silver, the house
-- probably only takes silver prices, so undercut by 1s instead of 1c.
function M:PriceStep(itemID)
  local r = self.results[itemID]
  if not r or #r.list == 0 then return 1 end
  for _, row in ipairs(r.list) do
    if row.unitPrice % 100 ~= 0 then return 1 end
  end
  return 100
end

function M:Undercut(itemID, unitPrice)
  local step = self:PriceStep(itemID)
  local price = unitPrice - step
  if step > 1 then price = math.floor(price / step) * step end
  return math.max(step, price)
end

-- Cheapest listing that is not the player's own.
function M:Cheapest(itemID)
  local r = self.results[itemID]
  for _, row in ipairs(r and r.list or {}) do
    if not row.owned then return row end
  end
end

---------------------------------------------------------------------------
-- Bags and posting
---------------------------------------------------------------------------

function M:BagCount(itemID)
  local count = (C_Item and C_Item.GetItemCount and C_Item.GetItemCount(itemID)) or (GetItemCount and GetItemCount(itemID))
  return count or 0
end

local function findInBags(itemID)
  local numSlots = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
  local getID = (C_Container and C_Container.GetContainerItemID) or GetContainerItemID
  for bag = 0, NUM_BAG_SLOTS or 4 do
    for slot = 1, numSlots(bag) or 0 do
      if getID(bag, slot) == itemID then
        return ItemLocation:CreateFromBagAndSlot(bag, slot)
      end
    end
  end
end

function M:Deposit(itemID, quantity, hours, neutral, vendorPrice)
  if quantity < 1 then return 0 end
  if AH and AH.CalculateCommodityDeposit then
    local ok, deposit = pcall(AH.CalculateCommodityDeposit, itemID, DURATION_INDEX[hours] or 2, quantity)
    if ok and type(deposit) == "number" then return deposit end
  end
  return SB.DepositFor(quantity, vendorPrice or 0, hours, neutral)
end

function M:CanPost()
  return AH and AH.PostCommodity and ItemLocation and true or false
end

-- Must be called from a click: posting needs a hardware event.
function M:Post(itemID, quantity, unitPrice, hours)
  if not self:CanPost() then return false, "This client cannot post commodities." end
  if quantity < 1 or unitPrice < 1 then return false, "Enter a quantity and a price." end
  if quantity > self:BagCount(itemID) then return false, "You don't have that many in your bags." end
  local location = findInBags(itemID)
  if not location then return false, "No bolts found in your bags." end
  if AH.GetItemCommodityStatus and Enum and Enum.ItemCommodityStatus then
    local ok, status = pcall(AH.GetItemCommodityStatus, location)
    if ok and status == Enum.ItemCommodityStatus.Item then
      return false, "Bolts are not commodities here, so Silk Boys cannot post them. Use the Sell tab."
    end
  end
  self.lastPost = { itemID = itemID, quantity = quantity, unitPrice = unitPrice }
  AH.PostCommodity(location, DURATION_INDEX[hours] or 2, quantity, unitPrice)
  return true
end

SB:On("AUCTION_HOUSE_AUCTION_CREATED", function()
  local p = M.lastPost
  M.lastPost = nil
  if not p then return end
  local cloth = SB.BY_BOLT[p.itemID]
  SB.Print(("Posted %d bolts of %s at %s each."):format(p.quantity, cloth and cloth.name or "cloth", SB.FormatMoney(p.unitPrice)))
  -- Show the new listing.
  if C_Timer then C_Timer.After(1, function() M:Search(p.itemID) end) end
end)
