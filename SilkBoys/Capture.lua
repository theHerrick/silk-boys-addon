local _, SB = ...

--[[
Records cloth buyouts made through the modern (commodity) auction house.

Buying a commodity goes:
  C_AuctionHouse.StartCommoditiesPurchase(itemID, qty)
    -> COMMODITY_PRICE_UPDATED(unitPrice, totalPrice)   quote shown to the player
  C_AuctionHouse.ConfirmCommoditiesPurchase(itemID, qty)
    -> COMMODITY_PURCHASE_SUCCEEDED or COMMODITY_PURCHASE_FAILED

The amount recorded is what actually left the player's purse (the money
difference across the purchase). The quote is the fallback if the money
change has not arrived yet.
]]

local pending -- { item, qty, unit, total, money }
local awaitingMoney -- { purchase, money, at }

local function isCloth(itemID)
  return itemID and SB.BY_ITEM[itemID] ~= nil
end

local function hook(name, fn)
  if C_AuctionHouse and type(C_AuctionHouse[name]) == "function" then
    hooksecurefunc(C_AuctionHouse, name, fn)
    return true
  end
end

local ok = hook("StartCommoditiesPurchase", function(itemID, qty)
  pending = isCloth(itemID) and { item = itemID, qty = qty } or nil
  if pending then SB.Debug(("Quote requested: %d x item %d"):format(qty or 0, itemID)) end
end)

hook("ConfirmCommoditiesPurchase", function(itemID, qty)
  if not isCloth(itemID) then
    pending = nil
    return
  end
  if not pending or pending.item ~= itemID then pending = { item = itemID } end
  pending.qty = qty or pending.qty
  pending.money = GetMoney()
  SB.Debug(("Purchase confirmed: %d x item %d"):format(pending.qty or 0, itemID))
end)

SB:On("COMMODITY_PRICE_UPDATED", function(unitPrice, totalPrice)
  if pending then
    pending.unit, pending.total = unitPrice, totalPrice
    SB.Debug(("Quote: %s each, %s total"):format(SB.FormatMoney(unitPrice), SB.FormatMoney(totalPrice)))
  end
end)

SB:On("COMMODITY_PURCHASE_FAILED", function()
  if pending then SB.Debug("Purchase failed, nothing recorded.") end
  pending = nil
end)

SB:On("COMMODITY_PURCHASE_SUCCEEDED", function()
  local p = pending
  pending = nil
  if not p or not p.money or not p.qty or p.qty < 1 then return end

  local spent = p.money - GetMoney()
  local total = spent > 0 and spent or p.total or (p.unit and p.unit * p.qty) or 0
  local purchase = SB:AddPurchase(p.item, p.qty, total)
  if spent <= 0 then
    -- Money has not updated yet: correct the amount when it does.
    awaitingMoney = { purchase = purchase, money = p.money, at = GetTime() }
  end

  local cloth = SB.BY_ITEM[p.item]
  SB.Print(("Recorded %d %s for %s (%s each)."):format(
    p.qty, cloth.name, SB.FormatMoney(total), SB.FormatMoney(math.floor(total / p.qty))))
end)

SB:On("PLAYER_MONEY", function()
  local a = awaitingMoney
  awaitingMoney = nil
  if not a or GetTime() - a.at > 5 then return end
  local spent = a.money - GetMoney()
  if spent > 0 and spent ~= a.purchase.total then
    SB.Debug(("Corrected total from %s to %s"):format(SB.FormatMoney(a.purchase.total), SB.FormatMoney(spent)))
    a.purchase.total = spent
    if SB.OnDataChanged then SB:OnDataChanged() end
  end
end)

SB:On("PLAYER_LOGIN", function()
  if not ok then
    SB.Print("This client has no commodity auction API, so buyouts will not be recorded. Use /silkboys add.")
  end
end)
