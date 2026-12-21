-- Gold Forge: price lines on item tooltips.
local _, FF = ...

-- where to farm it (Gold Guide): your farms, the general hints, and your own best rate
local function farmLines(tooltip, itemID, header)
  if not FF.Farm then return false end
  local list, best = FF.Farm.WhereToFarm(itemID)
  if not list and not best then return false end
  if header then tooltip:AddLine(" "); tooltip:AddLine("|cffe9c25aGold Forge|r") end
  tooltip:AddLine("Where to farm:", 0.95, 0.72, 0.11)
  for i, e in ipairs(list or {}) do
    if i > 5 then tooltip:AddLine(string.format("  ... %d more in Gold Guide", #list - 5), 0.56, 0.56, 0.6); break end
    if e.farm then
      local f = e.farm
      local dead = f.status == "dead"
      tooltip:AddDoubleLine("  " .. f.name .. (dead and " (dead)" or ""),
        (f.zone or "") .. (e.chance and string.format("  %.1f%%", e.chance) or ""),
        dead and 1 or 0.9, dead and 0.38 or 0.9, dead and 0.35 or 0.9, 0.7, 0.7, 0.75)
    else
      tooltip:AddDoubleLine("  " .. e.source, e.where, 0.9, 0.9, 0.9, 0.7, 0.7, 0.75)
    end
  end
  if best then
    tooltip:AddDoubleLine("  You: " .. best.zone, string.format("%.1f an hour", best.rate), 0.35, 0.76, 0.49, 0.35, 0.76, 0.49)
  end
  return true
end

-- crafting cost for items your characters can craft (recipes read from your profession windows)
local function craftLines(tooltip, itemID, header)
  if not (FF.Crafting and FF.Crafting.CostFor) then return false end
  local cost, prof, missing = FF.Crafting.CostFor(itemID)
  if not prof then return false end
  if header then tooltip:AddLine(" "); tooltip:AddLine("|cffe9c25aGold Forge|r") end
  if cost then
    tooltip:AddDoubleLine("Crafting cost (" .. prof .. ")", FF.Money(cost), 1, 1, 1)
    local value = FF.Value(itemID)
    if value then
      local profit = value * (1 - 0.05) - cost
      tooltip:AddDoubleLine("Crafting profit after 5% AH cut", (profit < 0 and "-" or "") .. FF.Money(math.abs(profit)),
        1, 1, 1, profit < 0 and 0.94 or 0.42, profit < 0 and 0.42 or 0.82, profit < 0 and 0.38 or 0.48)
    end
  elseif missing then
    tooltip:AddDoubleLine("Crafting cost (" .. prof .. ")", "a reagent has no price", 1, 1, 1, 0.64, 0.6, 0.55)
  end
  return true
end

local function addLines(tooltip, itemID)
  if not FF.db or not FF.db.tooltip or not itemID then return end
  local s = FF.Stats(itemID)
  if not (s.realm or s.region or s.sale) then
    local shown = farmLines(tooltip, itemID, true)
    if craftLines(tooltip, itemID, not shown) or shown then tooltip:Show() end
    return
  end
  local gold = "|cffe9c25a"
  tooltip:AddLine(" ")
  tooltip:AddLine(gold .. "Gold Forge|r")
  if s.realistic then tooltip:AddDoubleLine("Realistic value", FF.Money(s.realistic), 1, 1, 1, 0.91, 0.69, 0.23) end
  if s.realm then tooltip:AddDoubleLine("Realm value", FF.Money(s.realm), 1, 1, 1) end
  if s.minBuyout then tooltip:AddDoubleLine("Lowest buyout", FF.Money(s.minBuyout), 1, 1, 1) end
  if s.region then tooltip:AddDoubleLine("Region value", FF.Money(s.region), 1, 1, 1) end
  if s.sale then tooltip:AddDoubleLine("Region sold value", FF.Money(s.sale), 1, 1, 1) end
  if s.soldPerDay then
    tooltip:AddDoubleLine("Daily sold", string.format("%.1f", s.soldPerDay), 1, 1, 1, 1, 1, 1)
  end
  if s.saleRate then
    local p = s.saleRate * 100
    local r, g = p < 30 and 1 or (p < 60 and 1 or 0.4), p < 30 and 0.3 or (p < 60 and 0.8 or 1)
    tooltip:AddDoubleLine("Sell chance", string.format("%d%%", p + 0.5), 1, 1, 1, r, g, 0.3)
  end
  -- trend: the realm's market value against its 60-day price (rising = above, falling = below)
  if s.realm and s.historical and s.historical > 0 then
    local t = (s.realm / s.historical - 1) * 100
    local word = t >= 15 and "rising" or (t <= -15 and "falling" or "steady")
    tooltip:AddDoubleLine("Trend vs 60 days", string.format("%+d%% (%s)", t + (t < 0 and -0.5 or 0.5), word), 1, 1, 1,
      t <= -15 and 0.94 or (t >= 15 and 0.42 or 0.8), t <= -15 and 0.42 or (t >= 15 and 0.82 or 0.8), t <= -15 and 0.38 or (t >= 15 and 0.48 or 0.8))
  end
  -- what your last price check of it saw (this session)
  local seen = FF.Scan and FF.Scan.seen[itemID]
  if seen then
    local ago = math.floor((time() - seen.t) / 60)
    local what = seen.units and (BreakUpLargeNumbers and BreakUpLargeNumbers(seen.units) or tostring(seen.units)) .. " units"
      or (seen.auctions .. " auctions")
    tooltip:AddDoubleLine("Listed (your scan, " .. (ago < 1 and "just now" or (ago .. " min ago")) .. ")", what, 1, 1, 1, 1, 1, 1)
  end
  -- your cost and the Post settings this item uses
  local avg, info
  if FF.Ledger then avg, info = FF.Ledger.AvgCost(itemID) end
  if avg then tooltip:AddDoubleLine(string.format("Your average cost (%d buys)", info.n), FF.Money(avg), 1, 1, 1) end
  if FF.Post and FF.Post.ProfileKey then
    local stack = select(8, C_Item.GetItemInfo(itemID))
    local key = FF.Post.ProfileKey(itemID, (stack or 1) > 1)
    local p = FF.Post.Profile(key)
    local floor, src = FF.Post.Floor(p, FF.Value(itemID), avg)
    tooltip:AddDoubleLine("Post: " .. FF.Post.ProfileName(key), "min " .. FF.Money(floor) .. (src == "cost" and " (your cost)" or ""), 1, 1, 1, 0.8, 0.8, 0.8)
  end
  -- what disenchanting it gives (weapons and armour, green to purple)
  if FF.Disenchant then
    local de = FF.Disenchant.Value(itemID)
    if de then
      tooltip:AddDoubleLine("Disenchant value (Enchanting " .. de.skill .. ")", FF.Money(de.net), 1, 1, 1, 0.75, 0.6, 1)
    end
  end
  -- prices are only as fresh as the last /reload
  if FF.Session then
    local age, col, m = FF.Session.PricesAgeText()
    if age then
      tooltip:AddDoubleLine("TSM prices loaded", col .. age .. " ago|r" .. (m >= 60 and " · /reload" or ""), 1, 1, 1)
    end
  end
  craftLines(tooltip, itemID, false)
  farmLines(tooltip, itemID, false)
  tooltip:Show()
end

if TooltipDataProcessor and Enum and Enum.TooltipDataType then
  TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
    if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then return end
    local t0 = FF.clock()
    addLines(tooltip, data and data.id)
    FF.PerfAdd("tooltip", FF.clock() - t0)
  end)
end
