-- Gold Forge: Simple mat flips.
-- For the most-traded materials: find the floor (the cheapest listing) and the shelf (the first price
-- where a big pile of units sits), then check if buying what's listed under the shelf and posting it
-- again just under the shelf pays after the AH cut (5 %, or 15 % at Blackwater) and the deposit.
-- Example: 2000 leather sit at 5s 20c (the shelf). You get 5s 20c x 0.95 = 4s 94c per unit after the
-- cut, so every listing under that (minus the deposit) is profit when you post it just under the shelf.
-- It only reads the auction house; every purchase is one click to start and one click to confirm,
-- through the same buy code as the other pages. Posting is done on the Post page, one click per post.
local _, FF = ...
local Mats = { rows = {}, state = "Idle", done = 0, total = 0 }
FF.Mats = Mats

local TOLERANCE = 0.01   -- default: listings within 1 % of each other count as one price (setting "Price tolerance %")
local LADDER_SHOWN = 8   -- listings shown in a row's details

local function cfg() return FF.db.mats end
-- the "most traded" scopes: one browse of a sniper group, then the items with the most gold traded a day
local TOP = { top = "materials", topcons = "consumables" }
function Mats.IsTop(scope) return TOP[scope or cfg().scope] ~= nil end
local function num(n) return BreakUpLargeNumbers and BreakUpLargeNumbers(n) or tostring(n) end

-- your own materials ("My mats") and the ones you hid from "Most traded materials"
local function mine() FF.db.mats.items = FF.db.mats.items or {}; return FF.db.mats.items end
local function hidden() FF.db.mats.hidden = FF.db.mats.hidden or {}; return FF.db.mats.hidden end
local function count(t) local n = 0; for _ in pairs(t) do n = n + 1 end; return n end
function Mats.MyItems()
  local out = {}
  for id in pairs(mine()) do table.insert(out, id) end
  table.sort(out)
  return out
end
function Mats.IsMine(id) return mine()[id] == true end
function Mats.HiddenCount() return count(hidden()) end

-- ready-made groups. Item IDs checked against Wowhead's Forever database on 18 Dec 2026.
Mats.Presets = {
  { key = "leather", name = "Leather & hides", items = {
    2934, 2318, 2319, 4234, 4304, 8170,     -- Ruined Leather Scraps, Light, Medium, Heavy, Thick, Rugged Leather
    783, 4232, 4235, 8169, 8171,            -- Light, Medium, Heavy, Thick, Rugged Hide
    15407, 15417, 12810, 17012,             -- Cured Rugged Hide, Devilsaur Leather, Enchanted Leather, Core Leather
  } },
  { key = "cloth", name = "Cloth & bolts", items = {
    2589, 2592, 4306, 4338, 14047, 14256, 14342,   -- Linen, Wool, Silk, Mageweave Cloth, Runecloth, Felcloth, Mooncloth
    2996, 2997, 4305, 4339, 14048,                 -- Bolt of Linen, Woolen, Silk, Mageweave, Runecloth
  } },
  { key = "herbs", name = "Herbs", items = {
    2447, 765, 2449, 785, 2450, 3820, 2453, 3355, 3369, 3356, 3357, 3818, 3821, 3358, 3819, 4625, 8831, 8836,
    8838, 8839, 8845, 8846, 13464, 13463, 13465, 13466, 13467, 13468,
  } },
  { key = "ore", name = "Ore, bars & stone", items = {
    2770, 2771, 2772, 3858, 10620, 2775, 2776, 7911, 11370, 2840, 3576, 2841, 3575, 3859, 3860, 12359, 2842,
    3577, 6037, 12360, 11371, 2835, 2836, 2838, 7912, 12365,
  } },
  { key = "ench", name = "Enchanting", items = {
    10940, 11083, 11137, 11176, 16204, 10938, 10939, 10998, 11082, 11134, 11135, 11174, 11175, 16202, 16203,
    10978, 11084, 11138, 11139, 11177, 11178, 14343, 14344, 20725,
  } },
  { key = "elem", name = "Elementals", items = {
    7067, 7068, 7069, 7070, 7076, 7078, 7082, 7080, 12808, 12803, 7077, 7079, 7081, 7075, 7972, 12363, 12811,
  } },
}
-- "All groups": every item of the groups above once
-- the names of the preset items (as on Wowhead's Forever database), so typing a name works even
-- before the game has loaded the item
Mats.KnownNames = {
  [2934] = "Ruined Leather Scraps", [2318] = "Light Leather", [2319] = "Medium Leather", [4234] = "Heavy Leather",
  [4304] = "Thick Leather", [8170] = "Rugged Leather", [783] = "Light Hide", [4232] = "Medium Hide",
  [4235] = "Heavy Hide", [8169] = "Thick Hide", [8171] = "Rugged Hide", [15407] = "Cured Rugged Hide",
  [15417] = "Devilsaur Leather", [12810] = "Enchanted Leather", [17012] = "Core Leather",
  [2589] = "Linen Cloth", [2592] = "Wool Cloth", [4306] = "Silk Cloth", [4338] = "Mageweave Cloth",
  [14047] = "Runecloth", [14256] = "Felcloth", [14342] = "Mooncloth", [2996] = "Bolt of Linen Cloth",
  [2997] = "Bolt of Woolen Cloth", [4305] = "Bolt of Silk Cloth", [4339] = "Bolt of Mageweave", [14048] = "Bolt of Runecloth",
  [2447] = "Peacebloom", [765] = "Silverleaf", [2449] = "Earthroot", [785] = "Mageroyal", [2450] = "Briarthorn",
  [3820] = "Stranglekelp", [2453] = "Bruiseweed", [3355] = "Wild Steelbloom", [3369] = "Grave Moss",
  [3356] = "Kingsblood", [3357] = "Liferoot", [3818] = "Fadeleaf", [3821] = "Goldthorn",
  [3358] = "Khadgar's Whisker", [3819] = "Wintersbite", [4625] = "Firebloom", [8831] = "Purple Lotus",
  [8836] = "Arthas' Tears", [8838] = "Sungrass", [8839] = "Blindweed", [8845] = "Ghost Mushroom",
  [8846] = "Gromsblood", [13464] = "Golden Sansam", [13463] = "Dreamfoil", [13465] = "Mountain Silversage",
  [13466] = "Plaguebloom", [13467] = "Icecap", [13468] = "Black Lotus",
  [2770] = "Copper Ore", [2771] = "Tin Ore", [2772] = "Iron Ore", [3858] = "Mithril Ore", [10620] = "Thorium Ore",
  [2775] = "Silver Ore", [2776] = "Gold Ore", [7911] = "Truesilver Ore", [11370] = "Dark Iron Ore",
  [2840] = "Copper Bar", [3576] = "Tin Bar", [2841] = "Bronze Bar", [3575] = "Iron Bar", [3859] = "Steel Bar",
  [3860] = "Mithril Bar", [12359] = "Thorium Bar", [2842] = "Silver Bar", [3577] = "Gold Bar",
  [6037] = "Truesilver Bar", [12360] = "Arcanite Bar", [11371] = "Dark Iron Bar", [2835] = "Rough Stone",
  [2836] = "Coarse Stone", [2838] = "Heavy Stone", [7912] = "Solid Stone", [12365] = "Dense Stone",
  [10940] = "Strange Dust", [11083] = "Soul Dust", [11137] = "Vision Dust", [11176] = "Dream Dust",
  [16204] = "Illusion Dust", [10938] = "Lesser Magic Essence", [10939] = "Greater Magic Essence",
  [10998] = "Lesser Astral Essence", [11082] = "Greater Astral Essence", [11134] = "Lesser Mystic Essence",
  [11135] = "Greater Mystic Essence", [11174] = "Lesser Nether Essence", [11175] = "Greater Nether Essence",
  [16202] = "Lesser Eternal Essence", [16203] = "Greater Eternal Essence", [10978] = "Small Glimmering Shard",
  [11084] = "Large Glimmering Shard", [11138] = "Small Glowing Shard", [11139] = "Large Glowing Shard",
  [11177] = "Small Radiant Shard", [11178] = "Large Radiant Shard", [14343] = "Small Brilliant Shard",
  [14344] = "Large Brilliant Shard", [20725] = "Nexus Crystal",
  [7067] = "Elemental Earth", [7068] = "Elemental Fire", [7069] = "Elemental Air", [7070] = "Elemental Water",
  [7076] = "Essence of Earth", [7078] = "Essence of Fire", [7082] = "Essence of Air", [7080] = "Essence of Water",
  [12808] = "Essence of Undeath", [12803] = "Living Essence", [7077] = "Heart of Fire", [7079] = "Globe of Water",
  [7081] = "Breath of Wind", [7075] = "Core of Earth", [7972] = "Ichor of Undeath", [12363] = "Arcane Crystal",
  [12811] = "Righteous Orb",
}

local allGroups
function Mats.Preset(key)
  if key == "all" then
    if not allGroups then
      local items, seen = {}, {}
      for _, p in ipairs(Mats.Presets) do
        for _, id in ipairs(p.items) do if not seen[id] then seen[id] = true; table.insert(items, id) end end
      end
      allGroups = { key = "all", name = "All groups", items = items }
    end
    return allGroups
  end
  for _, p in ipairs(Mats.Presets) do if p.key == key then return p end end
end

function Mats.Scopes()
  local out = { { text = "Most traded materials", value = "top" },
                { text = "Most traded consumables", value = "topcons" },
                { text = "My mats (" .. count(mine()) .. ")", value = "mine" } }
  for _, p in ipairs(Mats.Presets) do
    table.insert(out, { text = p.name .. " (" .. #p.items .. ")", value = "preset:" .. p.key })
  end
  table.insert(out, { text = "All groups (" .. #Mats.Preset("all").items .. ")", value = "preset:all" })
  for _, l in ipairs(FF.db.lists or {}) do
    table.insert(out, { text = "List: " .. l.name .. " (" .. FF.Lists.Count(l) .. ")", value = "list:" .. l.id })
  end
  return out
end

function Mats.ScopeName(v)
  for _, o in ipairs(Mats.Scopes()) do if o.value == v then return o.text end end
  return Mats.Scopes()[1].text
end

-- Find the shelf: walk the price list cheapest first, grouping listings within TOLERANCE of the first
-- price of the group. The shelf is the first group holding at least `need` units.
-- -> index of the shelf's first listing, its units, its first and last price (or nil)
function Mats.FindShelf(ladder, need, tol)
  local i = 1
  while ladder[i] do
    local start, qty, j = ladder[i].price, 0, i
    local top = start * (1 + (tol or TOLERANCE))
    while ladder[j] and ladder[j].price <= top do
      qty = qty + ladder[j].qty
      j = j + 1
    end
    if qty >= need then return i, qty, start, ladder[j - 1].price end
    i = j
  end
  return nil
end

-- Judge one material from its price list (cheapest first, other players' listings only).
function Mats.Evaluate(row, ladder)
  local c = cfg()
  local id = row.itemID
  local s = FF.Stats(id)
  row.value, row.soldPerDay, row.saleRate = FF.Value(id), s.soldPerDay, s.saleRate
  row.floor = ladder[1] and ladder[1].price
  row.onAH, row.mine = 0, 0
  for _, l in ipairs(ladder) do row.onAH = row.onAH + l.qty end
  for _ in pairs(ladder.own or {}) do row.mine = row.mine + 1 end
  row.ladder = {}
  for i = 1, math.min(#ladder, 40) do row.ladder[i] = { price = ladder[i].price, qty = ladder[i].qty } end
  row.buy, row.profit, row.shelf = nil, nil, nil

  if not row.floor then
    row.verdict, row.why = "nolist", "Nobody else is selling it right now."
    return row
  end
  if not row.value or row.value <= 0 then
    row.verdict, row.why = "nodata", "TSM has no price for this item yet. Open the TSM app so it syncs, then /reload."
    return row
  end

  -- the shelf
  local need = math.max(c.shelfMin, math.ceil(row.onAH * c.shelfPct / 100))
  row.need = need
  local at, qty, low, high = Mats.FindShelf(ladder, need, (c.tolerance or 1) / 100)
  if not at then
    row.verdict = "noshelf"
    row.why = string.format("No price has %s or more units together (%d%% of the %s listed, at least %d): there's no shelf to post under.",
      num(need), c.shelfPct, num(row.onAH), c.shelfMin)
    return row
  end
  row.shelfAt, row.shelf, row.shelfQty, row.shelfHigh = at, low, qty, high
  local under = 0
  for k = 1, at - 1 do under = under + ladder[k].qty end
  row.underQty = under
  if at == 1 then
    row.verdict, row.why = "noflor", "The cheapest listings are the shelf: there's nothing cheaper to buy."
    return row
  end
  if not row.soldPerDay or row.soldPerDay <= 0 then
    row.verdict, row.why = "slow", "TSM has no region sales for it: it may not sell again."
    return row
  end
  -- sell chance: of the auctions posted in the region, how many sell (TSM). Unknown = not checked.
  if row.saleRate and (c.minChance or 0) > 0 and row.saleRate * 100 < c.minChance then
    row.verdict = "lowchance"
    row.why = string.format("Only %d%% of auctions of it sell (region, TSM), under your Min sell chance of %d%%.", row.saleRate * 100 + 0.5, c.minChance)
    return row
  end

  -- what you'd post at: your Post page undercut (Commodities settings; 0 = the same price) under the
  -- next listing you don't buy, never above what the Post page allows (max % of value) or what a vendor charges
  local post = FF.Post.Profile("commodity")
  local cut = FF.Sniper.Cut()
  local step = math.max(0, post.undercut or 0)
  local cap = math.floor(row.value * post.maxPct / 100)
  local vendorBuy = FF.Raw("vendorBuy", id)
  if vendorBuy and vendorBuy > 0 and vendorBuy - 1 < cap then cap = vendorBuy - 1; row.vendorCap = vendorBuy end
  local maxUnits = math.floor(row.soldPerDay * c.maxDays)
  -- never pay more than the buy ceiling (% of value) for a unit, and never spend more than you have
  local ceiling = (c.buyMaxPct or 0) > 0 and row.value * c.buyMaxPct / 100 or math.huge   -- 0 = off
  local budget = c.budget
  row.budgetIsGold = false
  if c.capGold ~= false and GetMoney then
    local gold = GetMoney()
    if gold < budget then budget, row.budgetIsGold = gold, true end
  end
  local minGap = (c.minGap or 0) / 100
  -- deposit per unit, to compare the choices; the exact deposit is worked out for the chosen one
  local depEach = FF.Sniper.Deposit(id, 100, true) / 100

  -- try buying the cheapest 1, 2, ... listings under the shelf and keep the most profitable plan.
  -- Usually that's everything under the shelf; stopping earlier only pays when the last listings
  -- before the shelf cost more than they earn.
  -- A plan only counts when its post price is at least Min gap % over the dearest unit it buys,
  -- so there's room left if the shelf slips a little.
  local units, cost, best, limit, gapFail = 0, 0, nil, nil, nil
  for k = 1, at - 1 do
    local l = ladder[k]
    if l.price > ceiling then limit = "ceiling"; break end
    if cost + l.qty * l.price > budget then limit = "budget"; break end
    if units + l.qty > maxUnits then limit = "days"; break end
    units, cost = units + l.qty, cost + l.qty * l.price
    local sell = math.min(ladder[k + 1].price - step, cap)
    local profit = units * sell * (1 - cut) - cost - units * depEach
    if sell < l.price * (1 + minGap) then
      gapFail = gapFail or { top = l.price, sell = sell }
    elseif not best or profit > best.profit then
      best = { k = k, units = units, cost = cost, top = l.price, sell = sell, profit = profit, next = ladder[k + 1].price }
    end
  end
  row.limit = limit

  if not best and gapFail then
    row.verdict = "nogap"
    row.why = string.format("Posting at %s is only %d%% over the %s you'd pay, under your Min gap of %d%%.",
      FF.Money(gapFail.sell), (gapFail.sell / gapFail.top - 1) * 100, FF.Money(gapFail.top), c.minGap)
    return row
  end
  if not best then
    row.verdict = "toobig"
    if limit == "ceiling" then
      row.verdict = "pricey"
      row.why = string.format("The cheapest listing (%s) is over your buy ceiling (%d%% of value = %s).",
        FF.Money(ladder[1].price), c.buyMaxPct, FF.Money(ceiling))
    elseif limit == "budget" then
      row.why = string.format("The cheapest listing (%s units) costs more than your %s of %s.", num(ladder[1].qty),
        row.budgetIsGold and "gold" or "budget", FF.Money(budget))
    else
      row.why = string.format("The cheapest listing (%s units) is more than %s day(s) of region sales (%.0f a day).",
        num(ladder[1].qty), c.maxDays, row.soldPerDay)
    end
    return row
  end

  row.buy, row.cost, row.top, row.sell = best.units, best.cost, best.top, best.sell
  row.full = best.k == at - 1
  row.capped = best.sell < best.next - step
  row.deposit = FF.Sniper.Deposit(id, best.units, true)
  row.profit = best.units * best.sell * (1 - cut) - best.cost - row.deposit
  row.roi = best.cost > 0 and row.profit / best.cost or 0
  row.keep = best.sell * (1 - cut)   -- what one unit brings after the cut: the "shelf x 0.95"
  row.cut = cut
  row.days = best.units / row.soldPerDay

  -- Post's minimum: the higher of min % of value and min % of what you paid (here: this plan's cost per unit)
  local postMin, minSrc = FF.Post.Floor(post, row.value, best.cost / best.units)
  if best.units < (c.minUnits or 0) then
    row.verdict = "few"
    row.why = string.format("Only %s unit%s under the shelf: few cheap units are often bait. Your Min units is %d.",
      num(best.units), best.units == 1 and "" or "s", c.minUnits)
  elseif best.sell < postMin then
    row.verdict = "postmin"
    row.why = string.format("You'd post at %s, under your Post page minimum for commodities (%s = %s): %s",
      FF.Money(best.sell), FF.Post.FloorText(post, minSrc, best.cost / best.units), FF.Money(postMin),
      post.below == "keep" and "Post would keep it in your bags." or "Post would list it above the shelf, where it sells slowly.")
  elseif row.profit <= 0 then
    row.verdict = "small"
    row.why = "No profit: what's under the shelf costs more than it earns at the shelf after the AH cut and the deposit."
  elseif row.profit < c.minProfit or row.roi * 100 < c.minRoi then
    row.verdict = "small"
    row.why = string.format("Profit %s (%d%%) is under your minimum (%s, %d%%).", FF.Money(row.profit), row.roi * 100, FF.Money(c.minProfit), c.minRoi)
  else
    row.verdict = "flip"
    row.why = string.format("Buy %s under the shelf, post at %s: %s profit (%d%%).",
      num(best.units), FF.Money(best.sell), FF.Money(row.profit), row.roi * 100 + 0.5)
  end
  return row
end

-- ---------- scanning ----------
local runID = 0
local function changed() FF:Fire("FF_MATS_CHANGED") end
local function busy() return Mats.state == "Browsing" or Mats.state == "Checking prices" end

local function newRow(itemID)
  return { itemID = itemID, name = C_Item.GetItemNameByID(itemID) or ("Item " .. itemID),
           quality = select(3, C_Item.GetItemInfo(itemID)), verdict = "checking" }
end

local function stepDone(my)
  if my ~= runID then return end
  Mats.done = Mats.done + 1
  if Mats.done >= Mats.total then
    Mats.state = "Done"
    local n = 0
    for _, r in ipairs(Mats.rows) do if r.verdict == "flip" then n = n + 1 end end
    -- what each verdict counted, e.g. "small 12, noshelf 9, flip 2", and the items when there are few
    local counts, names = {}, {}
    for _, r in ipairs(Mats.rows) do
      counts[r.verdict or "?"] = (counts[r.verdict or "?"] or 0) + 1
      if #names < 15 then table.insert(names, (C_Item.GetItemNameByID(r.itemID) or r.itemID) .. "=" .. tostring(r.verdict)) end
    end
    local parts = {}
    for v, c in pairs(counts) do table.insert(parts, v .. " " .. c) end
    table.sort(parts)
    FF.Log(string.format("mat flips scan %s: %d items, %d flips (%s)%s", cfg().scope, #Mats.rows, n, table.concat(parts, ", "),
      #Mats.rows <= 15 and (": " .. table.concat(names, ", ")) or ""))
  end
  changed()
end

-- the full price list of each row, one at a time (the scan queue keeps it slow and polite)
local function priceRows(my)
  Mats.total, Mats.done = #Mats.rows, 0
  if Mats.total == 0 then Mats.state = "Done"; changed(); return end
  Mats.state = "Checking prices"
  -- with a fresh Fast scan, items it shows aren't flips are judged from it; only flips get a live check
  local fastUsed = 0
  for _, row in ipairs(Mats.rows) do
    local fast = FF.Fast and FF.Fast.Ladder(row.itemID)
    if fast ~= nil then Mats.Evaluate(row, fast or {}) end
    if fast ~= nil and row.verdict ~= "flip" then
      row.fromFast = true
      fastUsed = fastUsed + 1
      stepDone(my)
    else
      row.fromFast = nil
      FF.Scan.Commodity(row.itemID, function(ladder)
        if my ~= runID then return end
        if ladder then
          Mats.Evaluate(row, ladder)
        else
          row.verdict, row.why = "noanswer", "The auction house didn't answer for this item. Scan again."
        end
        stepDone(my)
      end)
    end
  end
  if fastUsed > 0 then FF.Log(string.format("mat flips: %d of %d judged from the Fast scan", fastUsed, #Mats.rows)) end
  changed()
end

function Mats.Scan()
  if not (AuctionHouseFrame and AuctionHouseFrame:IsShown()) then FF.Kit.status("Open the auction house first."); return end
  if not FF.HasTSM() then FF.Kit.status("TSM isn't loaded: mat flips need its prices and sales data."); return end
  runID = runID + 1
  local my, scope = runID, cfg().scope
  Mats.rows, Mats.done, Mats.total = {}, 0, 0
  local preset = Mats.Preset(scope:match("^preset:(%a+)$") or "")
  if preset then
    for _, id in ipairs(preset.items) do table.insert(Mats.rows, newRow(id)) end
    priceRows(my)
    return
  end
  if scope == "mine" then
    for _, id in ipairs(Mats.MyItems()) do table.insert(Mats.rows, newRow(id)) end
    if #Mats.rows == 0 then FF.Kit.status("My mats is empty: add items with the box at the top.") end
    priceRows(my)
    return
  end
  local listID = tonumber(scope:match("^list:(%d+)$") or "")
  if listID and FF.Lists.Get(listID) then
    for _, id in ipairs(FF.Lists.ItemIDs(listID)) do
      local stack = select(8, C_Item.GetItemInfo(id))
      if not stack or stack > 1 then table.insert(Mats.rows, newRow(id)) end   -- stackables only
    end
    priceRows(my)
    return
  end
  -- most traded: one browse of reagents & materials (or consumables), then the items with the most gold traded a day
  Mats.state = "Browsing"
  changed()
  FF.Scan.Browse(FF.Sniper.Group(TOP[scope] or "materials").filters, function(results)
    if my ~= runID then return end
    local cands, seen = {}, {}
    for _, r in ipairs(results or {}) do
      local key = r.itemKey
      local info = key and C_AuctionHouse.GetItemKeyInfo(key)
      if key and not seen[key.itemID] and not hidden()[key.itemID] and (not info or info.isCommodity) then
        seen[key.itemID] = true
        local sold, value = FF.Stats(key.itemID).soldPerDay, FF.Value(key.itemID)
        if sold and sold > 0 and value and value > 0 then
          table.insert(cands, { id = key.itemID, traded = sold * value })
        end
      end
    end
    table.sort(cands, function(a, b) return a.traded > b.traded end)
    for i = 1, math.min(#cands, math.max(1, cfg().topN)) do table.insert(Mats.rows, newRow(cands[i].id)) end
    FF.Log(string.format("mat flips browse %s: %d items, %d with sales, checking %d", scope, #(results or {}), #cands, #Mats.rows))
    priceRows(my)
  end)
end

FF:On("FF_READY", function()
  -- 0.25.3: the buy ceiling (% of value) and min gap blocked almost every flip (the realistic value is
  -- often under what mats sell for); Min ROI, Min profit and Post's cost minimum already guard the profit
  if not FF.db.mats.rulesV2 then
    FF.db.mats.buyMaxPct, FF.db.mats.minGap, FF.db.mats.rulesV2 = 0, 0, true
  end
  if not FF.db.mats.top100 then
    if FF.db.mats.topN == 40 then FF.db.mats.topN = 100 end
    FF.db.mats.top100 = true
  end
end)

function Mats.Stop(why) runID = runID + 1; Mats.state = why or "Stopped"; changed() end

local function dropRow(id)
  for i, r in ipairs(Mats.rows) do
    if r.itemID == id and not r.state then table.remove(Mats.rows, i); return end
  end
end

-- Find an item by its name (any capitals). Looks in what Gold Forge knows first: the preset names,
-- My mats, the rows on screen, your bags and your price history. Then the game's own lookups, which
-- only work for items the game has already loaded. If the text is part of exactly one known item's
-- name ("heavy leath"), that item is used.
local function bagItemIDs()
  local out = {}
  local last = NUM_TOTAL_EQUIPPED_BAG_SLOTS or ((NUM_BAG_SLOTS or 4) + (NUM_REAGENTBAG_SLOTS or 1))
  for bag = 0, last do
    local okN, n = pcall(C_Container.GetContainerNumSlots, bag)
    for slot = 1, (okN and n or 0) do
      local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
      if ok and info and info.itemID then out[info.itemID] = true end
    end
  end
  return out
end
function Mats.FindByName(text)
  local want = strtrim(text):lower()
  if want == "" then return nil end
  local known = {}   -- itemID -> name
  for id, name in pairs(Mats.KnownNames) do known[id] = name end
  local function learn(id)
    if id and not known[id] then known[id] = C_Item.GetItemNameByID(id) end
  end
  for id in pairs(mine()) do learn(id) end
  for _, r in ipairs(Mats.rows) do learn(r.itemID) end
  if C_Container and C_Container.GetContainerItemInfo then for id in pairs(bagItemIDs()) do learn(id) end end
  for id in pairs(FF.db.history or {}) do learn(id) end
  local partial, partials = nil, 0
  for id, name in pairs(known) do
    local n = name:lower()
    if n == want then return id end
    if n:find(want, 1, true) then partial, partials = id, partials + 1 end
  end
  -- the game's lookups by name
  for _, f in ipairs({ C_Item.GetItemInfoInstant or false, GetItemInfoInstant or false }) do
    if f then
      local ok, id = pcall(f, strtrim(text))
      if ok and type(id) == "number" then return id end
    end
  end
  for _, f in ipairs({ C_Item.GetItemInfo or false, GetItemInfo or false }) do
    if f then
      local ok, _, link = pcall(f, strtrim(text))
      local id = ok and type(link) == "string" and tonumber(link:match("item:(%d+)"))
      if id then return id end
    end
  end
  if partials == 1 then return partial end
  return nil, partials
end

-- An item from what was typed, dropped or shift-clicked: an item link, "item:123", an item ID, or a name.
function Mats.ParseItem(s)
  if type(s) == "number" then return s end
  if type(s) ~= "string" or strtrim(s) == "" then return nil end
  local id = FF.Lists.ParseItem(s)
  if id then return id end
  return Mats.FindByName(s)
end

-- switch the page to a scope; a running scan of the old one stops
function Mats.SetScope(v)
  if v == cfg().scope then return end
  runID = runID + 1
  cfg().scope = v
  Mats.rows, Mats.state, Mats.done, Mats.total = {}, "Idle", 0, 0
  if v == "mine" then Mats.ShowMine() end
  changed()
end

-- show My mats: every item of the list gets a row right away (checked when you press Scan)
function Mats.ShowMine()
  if cfg().scope ~= "mine" then return Mats.SetScope("mine") end
  local have = {}
  for _, r in ipairs(Mats.rows) do have[r.itemID] = true end
  for _, id in ipairs(Mats.MyItems()) do
    if not have[id] then
      local r = newRow(id)
      r.verdict, r.why = "new", "Press Scan at the auction house to check it."
      table.insert(Mats.rows, r)
    end
  end
end

-- check one row now (one price query through the polite scan queue), if the auction house is open
local function checkRow(row)
  if not (AuctionHouseFrame and AuctionHouseFrame:IsShown() and FF.HasTSM()) then return end
  row.verdict, row.why = "checking", nil
  local my = runID
  FF.Scan.Commodity(row.itemID, function(ladder)
    if my ~= runID then return end
    if ladder then Mats.Evaluate(row, ladder)
    else row.verdict, row.why = "noanswer", "The auction house didn't answer for this item. Scan again." end
    changed()
  end)
end

-- Add to My mats and show My mats, so you see the item appear (stay = true: keep the page as it is,
-- for the + on a row of Most traded). -> true, or false and the reason.
function Mats.Add(id, stay)
  if not id then return false, "Gold Forge doesn't know an item by that name yet. Shift-click or drag the item, or type its item ID (on Wowhead)." end
  local stack = select(8, C_Item.GetItemInfo(id))
  if stack and stack <= 1 then return false, "Only stackable materials can be flipped here (single items aren't commodities)." end
  local name = C_Item.GetItemNameByID(id) or ("Item " .. id)
  if mine()[id] then
    if not stay then Mats.ShowMine(); changed() end
    return false, name .. " is already in My mats."
  end
  mine()[id] = true
  hidden()[id] = nil
  if C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
  if not stay or cfg().scope == "mine" then
    Mats.ShowMine()
    for _, r in ipairs(Mats.rows) do
      if r.itemID == id and r.verdict == "new" then checkRow(r) end
    end
  end
  changed()
  return true
end

function Mats.Remove(id)
  mine()[id] = nil
  if cfg().scope == "mine" then dropRow(id) end
  changed()
end

-- hide from "Most traded materials" (you never want to flip it)
function Mats.Hide(id)
  hidden()[id] = true
  if Mats.IsTop() then dropRow(id) end
  changed()
end

function Mats.UnhideAll()
  FF.db.mats.hidden = {}
  changed()
end
FF:On("AUCTION_HOUSE_CLOSED", function() if busy() then Mats.Stop() end end)
FF:On("FF_SCAN_STALLED", function() if busy() then Mats.Stop("Stopped: the AH stopped answering") end end)

-- ---------- page ----------
local VERDICT = {
  flip = { "Flip", "green" }, small = { "Too small", "muted" }, noshelf = { "No shelf", "dim" },
  noflor = { "At the shelf", "dim" }, toobig = { "Over limits", "muted" }, postmin = { "Under Post min", "red" },
  slow = { "No sales", "dim" }, nodata = { "No data", "dim" }, nolist = { "None on AH", "dim" },
  noanswer = { "No answer", "dim" }, new = { "Not checked", "dim" }, checking = { "…", "dim" },
  pricey = { "Over ceiling", "muted" }, nogap = { "Gap too small", "muted" }, few = { "Few units", "muted" },
  lowchance = { "Low sell chance", "dim" },
}
local ORDER = { flip = 1, small = 2, nogap = 3, toobig = 4, pricey = 5, few = 6, postmin = 7, checking = 8, noflor = 9, noshelf = 10,
                lowchance = 11, slow = 12, noanswer = 13, new = 14, nolist = 15, nodata = 16 }

FF.UI.RegisterPage("mats", function(parent)
  local K = FF.Kit
  local COL, text, box, button = K.COL, K.text, K.box, K.flatButton
  local page = CreateFrame("Frame", nil, parent)
  page:SetAllPoints()
  local title = text(page, 18, COL.text); title:SetPoint("TOPLEFT", 20, -16); title:SetText("Simple mat flips")
  local sub = text(page, 11, COL.muted); sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -5)
  sub:SetText("Buy the materials listed under the shelf and post them again just under it.")

  -- controls
  local card = box(page, COL.card, COL.line)
  card:SetPoint("TOPLEFT", 20, -62); card:SetPoint("RIGHT", -20, 0); card:SetHeight(54)
  local scope = K.dropdown(card, 230, Mats.Scopes, function() return Mats.ScopeName(cfg().scope) end, nil,
    function(v) Mats.SetScope(v); page:Refresh() end)
  scope:SetPoint("LEFT", 14, 0)
  local go = button(card, "Scan", 96, 28, "primary", function()
    if busy() then Mats.Stop() else Mats.Scan() end
  end)
  go:SetPoint("LEFT", scope, "RIGHT", 12, 0)
  local only = K.checkbox(card, "Only flips", function() return cfg().onlyFlips end, function(v) cfg().onlyFlips = v; page:Refresh() end)
  only:SetPoint("LEFT", go, "RIGHT", 16, 0)
  local prog = text(page, 11, COL.muted); prog:SetPoint("TOPRIGHT", -20, -22); prog:SetJustifyH("RIGHT")

  -- add to My mats: type a name or ID (Enter or Add), shift-click an item while the box is active,
  -- or drag an item onto the box or the Add button. Every attempt is written to the log (/gf log).
  local addBtn
  local add = K.input(card, 190, "Item name, ID or shift-click")
  local function addFrom(s, source)
    if type(s) == "string" and strtrim(s) == "" then
      K.status("Type an item name or ID first, or shift-click or drag an item.")
      return
    end
    local id = Mats.ParseItem(s)
    local ok, why = Mats.Add(id)
    FF.Log(string.format("mats add (%s): %s -> %s: %s", source, tostring(s), tostring(id), ok and "added" or tostring(why)))
    if ok then K.status("Added " .. (C_Item.GetItemNameByID(id) or ("item " .. id)) .. " to My mats.") else K.status(why) end
    add:SetText("")
    page:Refresh()
  end
  local function cursorItem()
    local kind, itemID = GetCursorInfo()
    if kind == "item" and itemID then ClearCursor(); return itemID end
  end
  addBtn = button(card, "Add", 56, 26, "primary", function()
    local id = cursorItem()
    if id then addFrom(id, "drop") else addFrom(add:GetText(), "typed") end
  end)
  addBtn:SetPoint("RIGHT", -14, 0)
  addBtn:SetScript("OnReceiveDrag", function() local id = cursorItem(); if id then addFrom(id, "drop") end end)
  K.explain(addBtn, "Add to My mats", "Adds what you typed in the box. You can also drop an item from your bags on this button.")
  add:SetPoint("RIGHT", addBtn, "LEFT", -6, 0)
  add:SetScript("OnEnterPressed", function(s) addFrom(s:GetText(), "typed"); s:ClearFocus() end)
  add:SetScript("OnReceiveDrag", function() local id = cursorItem(); if id then addFrom(id, "drop") end end)
  add:SetScript("OnMouseDown", function() local id = cursorItem(); if id then addFrom(id, "drop") end end)
  -- shift-click: the game passes the link to one of these, depending on the client; the same click can
  -- reach two of them, so the same item within half a second counts once
  local last, lastAt = nil, 0
  local function shiftClicked(link)
    if type(link) ~= "string" or not link:find("item:") then return end
    if not (page:IsVisible() and add:HasFocus()) then return end
    local id = Mats.ParseItem(link)
    if id == last and GetTime() - lastAt < 0.5 then return end
    last, lastAt = id, GetTime()
    addFrom(link, "shift-click")
  end
  if ChatEdit_InsertLink then hooksecurefunc("ChatEdit_InsertLink", shiftClicked) end
  if ChatFrameUtil and ChatFrameUtil.InsertLink then hooksecurefunc(ChatFrameUtil, "InsertLink", shiftClicked) end
  if HandleModifiedItemClick then
    hooksecurefunc("HandleModifiedItemClick", function(link) if IsShiftKeyDown() then shiftClicked(link) end end)
  end
  K.explain(add, "Add to My mats", "Type an item name or ID and press Enter (or Add). Or click this box, then "
    .. "shift-click an item in your bags or on the auction house. You can also drag an item onto it. "
    .. "The page then shows My mats with the new item.")

  -- how it works
  local banner = box(page, COL.card, COL.line)
  banner:SetPoint("TOPLEFT", card, "BOTTOMLEFT", 0, -10); banner:SetPoint("RIGHT", -20, 0); banner:SetHeight(46)
  local bLine = text(banner, 12, COL.text); bLine:SetPoint("TOPLEFT", 14, -9); bLine:SetPoint("RIGHT", -120, 0); bLine:SetJustifyH("LEFT")
  local bWhy = text(banner, 10, COL.muted); bWhy:SetPoint("TOPLEFT", bLine, "BOTTOMLEFT", 0, -4); bWhy:SetPoint("RIGHT", -120, 0)
  -- bring back the items you hid from Most traded materials
  local unhide = button(banner, "Unhide", 96, 24, "ghost", function()
    Mats.UnhideAll(); K.status("Hidden items are back in Most traded materials. Scan again to check them.")
  end)
  unhide:SetPoint("RIGHT", -12, 0)
  K.explain(unhide, "Unhide", "Bring back every item you hid from Most traded materials with x.")
  bWhy:SetJustifyH("LEFT"); bWhy:SetWordWrap(false)
  K.explain(banner, "How Simple mat flips work",
    "Floor = the cheapest listing. Shelf = the first price where a big pile sits: at least 'Shelf % of AH' of all "
    .. "units listed (and at least 'Shelf min units'). Listings within 'Price tolerance %' (1%) of each other count as one price.\n\n"
    .. "The plan buys the listings under the shelf and posts them again at your Post page undercut for commodities (0 = the same price) under the "
    .. "shelf. Each unit brings the post price minus the AH cut: x 0.95 at the faction auction houses, x 0.85 at "
    .. "Blackwater. Profit also subtracts the deposit.\n\n"
    .. "Buy is one click, then Confirm (the game shows the real total first). Collect the mail, then post on the "
    .. "Post page: it undercuts the cheapest other listing, which is the shelf once the floor is bought.")

  -- settings
  local set = box(page, COL.card, COL.line)
  set:SetPoint("TOPLEFT", banner, "BOTTOMLEFT", 0, -10); set:SetPoint("RIGHT", -20, 0); set:SetHeight(66)
  -- the basic settings first; the rest only with "Show all settings"
  local FIELDS = {
    { "Min profit (g)", "minProfit", 10000, "Only call it a flip when the plan makes at least this much, after the AH cut and the deposit.", basic = true },
    { "Min ROI %", "minRoi", nil, "Profit as a % of what you spend. Higher = safer if the shelf drops a little before you sell.", basic = true },
    { "Budget (g)", "budget", 10000, "The most the plan spends on one material.", basic = true },
    { "Max days", "maxDays", nil, "Buy at most this many days of region sales (TSM sold per day across all EU Forever auction houses), so it sells again. 0.25 = a quarter of a day.", basic = true },
    { "Top materials", "topN", nil, "How many materials to check: the ones with the most gold traded per day in the region (TSM). Not used when you scan a list." },
    { "Shelf % of AH", "shelfPct", nil, "The shelf is the first price holding at least this % of all units listed for the item." },
    { "Shelf min units", "shelfMin", nil, "...and at least this many units, so a few stacks aren't called a shelf." },
    { "Min units", "minUnits", nil, "Fewer cheap units than this under the shelf are often bait: not called a flip." },
    { "Min sell chance %", "minChance", nil, "Skip items where fewer than this % of posted auctions sell (region, TSM). 0 = off." },
    { "Price tolerance %", "tolerance", nil, "Listings within this % of each other count as one price when finding the shelf." },
  }
  local fields, basicOf = {}, {}
  for i, f in ipairs(FIELDS) do
    local nf = K.numberField(set, f[1], cfg, f[2], f[3], f[4])
    nf:SetWidth(100); nf.eb:SetWidth(90)
    basicOf[nf] = f.basic
    fields[i] = nf
  end
  local capGold = K.checkbox(set, "Budget: not more than my gold", function() return cfg().capGold ~= false end,
    function(v) cfg().capGold = v end)
  K.explain(capGold, "Budget: not more than my gold", "When on, a plan never spends more than the gold this character has right now.")
  local all = K.showAllBox(set)
  all:SetPoint("TOPRIGHT", -150, -30)
  -- place the shown fields 6 to a row; the card grows to fit
  function page:Relayout()
    local n, everything = 0, K.showAll()
    for _, nf in ipairs(fields) do
      local show = everything or basicOf[nf]
      nf:SetShown(show)
      if show then
        nf:ClearAllPoints(); nf:SetPoint("TOPLEFT", 14 + (n % 6) * 106, -8 - math.floor(n / 6) * 54)
        n = n + 1
      end
    end
    capGold:SetShown(everything)
    capGold:ClearAllPoints(); capGold:SetPoint("TOPLEFT", 14 + (n % 6) * 106 + 6, -32 - math.floor(n / 6) * 54)
    local rows = math.ceil((n + (everything and 2 or 0)) / 6)
    set:SetHeight(12 + rows * 54)
  end
  page:Relayout()

  -- table
  local list = box(page, COL.card, COL.line)
  list:SetPoint("TOPLEFT", set, "BOTTOMLEFT", 0, -10); list:SetPoint("BOTTOMRIGHT", -20, 34)
  local COLS = {
    { "Item", 0, "LEFT", "The material. Click a row for the plan and the price list; right-click for its price history." },
    { "Floor", 68, nil, "The cheapest listing right now (other players only)." },
    { "Shelf", 68, nil, "The price of the shelf: the first price with a big pile of units." },
    { "On shelf", 54, nil, "How many units sit on the shelf. A big shelf takes long to sell through, so your posts under it sell first." },
    { "Buy", 46, nil, "How many units the plan buys: the cheapest listings under the shelf, within your budget and max days." },
    { "Total cost", 74, nil, "What buying the plan costs in total: every unit you'd buy at its listed price. The deposit for posting again comes on top (it's in Profit)." },
    { "Sell at", 68, nil, "What you'd post at: your Post page undercut for commodities under the shelf (0 = the shelf price), or under the next listing you don't buy." },
    { "Profit", 74, nil, "Profit if everything sells at 'Sell at': after the AH cut (5%, Blackwater 15%) and the deposit." },
    { "ROI", 42, nil, "Profit as a % of what you spend." },
    { "Verdict", 80, nil, "Flip = worth doing. Too small = under your min profit or ROI. Over limits = even the cheapest listing is over your budget or max days. Under Post min = the Post page wouldn't post that low. At the shelf = nothing cheaper to buy. No shelf = no big pile to post under." },
  }
  local BTN = 152   -- Buy button + the small + and x buttons
  local heads = {}
  for i, c in ipairs(COLS) do
    local h = CreateFrame("Frame", nil, list)
    h:SetHeight(16); h:SetFrameLevel(list:GetFrameLevel() + 3)
    h.fs = text(h, 11, COL.muted, nil, true); h.fs:SetAllPoints(); h.fs:SetText(c[1]); h.fs:SetJustifyH(c[3] or "RIGHT")
    if c[4] then K.explain(h, c[1], c[4]) end
    heads[i] = h
  end
  local scroll = CreateFrame("ScrollFrame", nil, list)
  scroll:SetPoint("TOPLEFT", 1, -30); scroll:SetPoint("BOTTOMRIGHT", -1, 4)
  local content = CreateFrame("Frame", nil, scroll); content:SetSize(1, 1)
  scroll:SetScrollChild(content)
  scroll:SetScript("OnSizeChanged", function(s, w) content:SetWidth(w) end)
  K.scrollbar(scroll, content)
  scroll:EnableMouseWheel(true)
  scroll:SetScript("OnMouseWheel", function(s, delta)
    local max = math.max(0, content:GetHeight() - s:GetHeight())
    s:SetVerticalScroll(math.min(max, math.max(0, s:GetVerticalScroll() - delta * K.ROW_H * 2)))
  end)
  local empty = text(list, 12, COL.dim); empty:SetPoint("CENTER", scroll, "CENTER")
  local function colX(width)
    local fixed, out = 0, {}
    for i = 2, #COLS do fixed = fixed + COLS[i][2] end
    local x = 14
    for i, c in ipairs(COLS) do
      local w = i == 1 and math.max(100, width - 28 - fixed - BTN) or c[2]
      out[i] = { x = x, w = w }
      x = x + w
    end
    return out
  end

  local function buyLabel(d)
    if d.state == "starting" or d.state == "buying" then return "…", "ghost" end
    if d.state == "confirm" then return "Confirm", "primary" end
    if d.state == "bought" then return "Bought", "ghost" end
    if d.state == "failed" then return "Failed", "ghost" end
    return "Buy " .. num(d.buy or 0), "primary"
  end

  -- the first listings, with the shelf marked
  local function ladderText(d)
    local parts = {}
    for i = 1, math.min(#d.ladder, LADDER_SHOWN) do
      local l = d.ladder[i]
      local s = FF.Money(l.price) .. " x" .. num(l.qty)
      if d.shelfAt and i == d.shelfAt then s = "|cffe8b13a[shelf starts]|r " .. s end
      table.insert(parts, s)
    end
    if #d.ladder > LADDER_SHOWN then table.insert(parts, "…") end
    return table.concat(parts, "  ·  ")
  end

  local rows, expanded = {}, {}
  local function row(i)
    if rows[i] then return rows[i] end
    local r = CreateFrame("Button", nil, content)
    r.hl = r:CreateTexture(nil, "BACKGROUND"); r.hl:SetColorTexture(1, 1, 1, 0.035); r.hl:Hide()
    r.hl:SetPoint("TOPLEFT"); r.hl:SetPoint("TOPRIGHT"); r.hl:SetHeight(K.ROW_H)
    r.icon = r:CreateTexture(nil, "ARTWORK"); r.icon:SetSize(22, 22); r.icon:SetPoint("TOPLEFT", 13, -4)
    r.cells = {}
    for c = 1, #COLS do
      r.cells[c] = text(r, 12, COL.text, nil, c == 8)   -- Profit in bold
      r.cells[c]:SetJustifyH(COLS[c][3] or "RIGHT")
    end
    r.detail = text(r, 11, COL.muted, nil, false); r.detail:SetJustifyH("LEFT"); r.detail:SetWordWrap(true)
    -- ONE purchase per click: Buy asks the server for the total, then Confirm buys (Blizzard's rule)
    r.buy = button(r, "Buy", 86, 22, "primary", function()
      local d = r.data
      if not d or d.verdict ~= "flip" or not d.buy or d.buy <= 0 then return end
      if d.state == "bought" or d.state == "buying" or d.state == "starting" then return end
      FF.UI.BuyCommodity(d)
      page:Refresh()
    end)
    r.buy:SetPoint("TOPRIGHT", -64, -4)
    -- x: remove from My mats, or hide from Most traded. +: add to My mats.
    r.drop = button(r, "x", 24, 22, "ghost", function()
      local d = r.data
      if not d then return end
      if cfg().scope == "mine" then
        Mats.Remove(d.itemID); K.status("Removed " .. (FF.UI.ItemName(d) or "it") .. " from My mats.")
      else
        Mats.Hide(d.itemID); K.status("Hid " .. (FF.UI.ItemName(d) or "it") .. " from the most traded lists.")
      end
      page:Refresh()
    end)
    r.drop:SetPoint("TOPRIGHT", -12, -4)
    K.explain(r.drop, "Remove", function()
      return cfg().scope == "mine" and "Remove this item from My mats."
        or "Hide this item from the most traded lists. Bring hidden items back with Unhide on this page."
    end)
    r.plus = button(r, "+", 24, 22, "ghost", function()
      local d = r.data
      if not d then return end
      local ok, why = Mats.Add(d.itemID, true)
      K.status(ok and ("Added " .. (FF.UI.ItemName(d) or "it") .. " to My mats.") or why)
      page:Refresh()
    end)
    r.plus:SetPoint("RIGHT", r.drop, "LEFT", -4, 0)
    K.explain(r.plus, "Add to My mats", "Add this item to My mats, your own list of materials to flip.")
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r:SetScript("OnClick", function(s, mouse)
      if mouse == "RightButton" then FF.History.Open(s.data.itemID); return end
      expanded[s.data.itemID] = not expanded[s.data.itemID]; page:Refresh()
    end)
    r:SetScript("OnEnter", function(s)
      s.hl:Show()
      local d = s.data
      GameTooltip:SetOwner(s, "ANCHOR_RIGHT"); GameTooltip:SetItemByID(d.itemID)
      if d.why then GameTooltip:AddLine(" "); GameTooltip:AddLine(d.why, 0.95, 0.72, 0.11, true) end
      GameTooltip:AddLine("Click: details · Right-click: price history", 0.56, 0.56, 0.6); GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function(s) s.hl:Hide(); GameTooltip:Hide() end)
    rows[i] = r
    return r
  end

  function page:Refresh()
    if page:GetWidth() < 10 then return end
    scope:Refresh(); only:Refresh(); capGold:Refresh()
    for _, f in ipairs(fields) do f.Refresh() end
    all:Refresh()
    go:SetLabel(busy() and "Stop" or "Scan")
    local nHidden = Mats.HiddenCount()
    unhide:SetLabel("Unhide (" .. nHidden .. ")")
    unhide:SetShown(Mats.IsTop() and nHidden > 0)
    prog:SetText(busy() and (Mats.state == "Browsing" and "Finding the most traded items…"
      or string.format("%s  %d / %d", Mats.state, Mats.done, Mats.total))
      or (Mats.state == "Done" and string.format("%d materials checked", #Mats.rows)
      or (Mats.state ~= "Idle" and Mats.state or "")))

    local cut = FF.Sniper.Cut()
    bLine:SetText(string.format("Shelf = first price with %d%% of the units listed (min %d).  You get the post price x %.2f after the %d%% AH cut.",
      cfg().shelfPct, cfg().shelfMin, 1 - cut, cut * 100 + 0.5))
    bWhy:SetText("Buy what's under the shelf, collect the mail, then post on the Post page: it posts at or just under the shelf.  (hover for more)")

    local width = scroll:GetWidth()
    local cx = colX(width)
    for i, h in ipairs(heads) do
      h:ClearAllPoints(); h:SetPoint("TOPLEFT", cx[i].x + (i == 1 and 30 or 0), -12); h:SetWidth(cx[i].w - 6 - (i == 1 and 30 or 0))
    end
    local shown = {}
    for _, d in ipairs(Mats.rows) do
      if not cfg().onlyFlips or d.verdict == "flip" or d.state then table.insert(shown, d) end
    end
    table.sort(shown, function(a, b)
      local oa, ob = ORDER[a.verdict] or 99, ORDER[b.verdict] or 99
      if oa ~= ob then return oa < ob end
      if (a.profit or 0) ~= (b.profit or 0) then return (a.profit or 0) > (b.profit or 0) end
      return a.itemID < b.itemID
    end)
    local y = 0
    for i, d in ipairs(shown) do
      local r = row(i)
      r.data = d
      r:ClearAllPoints(); r:SetPoint("TOPLEFT", 0, -y); r:SetPoint("RIGHT", content, "RIGHT")
      r.icon:SetTexture(C_Item.GetItemIconByID(d.itemID))
      local name = FF.UI.ItemName(d) or "?"
      local v = VERDICT[d.verdict] or VERDICT.checking
      local vals = {
        FF.QualityColor(d.quality) .. name .. "|r",
        d.floor and FF.Money(d.floor) or "-",
        d.shelf and FF.Money(d.shelf) or "-",
        d.shelfQty and num(d.shelfQty) or "-",
        (d.buy and d.buy > 0) and num(d.buy) or "-",
        (d.buy and d.buy > 0 and d.cost) and FF.Money(d.cost) or "-",
        d.sell and FF.Money(d.sell) or "-",
        d.profit and FF.Money(d.profit) or "-",
        d.roi and string.format("%d%%", d.roi * 100 + (d.roi >= 0 and 0.5 or -0.5)) or "-",
        v[1],
      }
      for c, fs in ipairs(r.cells) do
        fs:ClearAllPoints(); fs:SetPoint("TOPLEFT", cx[c].x + (c == 1 and 30 or 0), 0)
        fs:SetSize(cx[c].w - 6 - (c == 1 and 30 or 0), K.ROW_H); fs:SetText(vals[c])
      end
      r.cells[8]:SetTextColor(unpack(d.profit and (d.profit < 0 and COL.red or COL.green) or COL.dim))
      r.cells[9]:SetTextColor(unpack(d.roi and (d.roi < 0 and COL.red or COL.text) or COL.dim))
      r.cells[10]:SetTextColor(unpack(COL[v[2]] or COL.muted))
      local label, style = buyLabel(d)
      r.buy:SetLabel(label); r.buy:SetStyle(style)
      r.buy:SetShown(d.verdict == "flip" or d.state ~= nil)
      r.plus:SetShown(cfg().scope ~= "mine" and not Mats.IsMine(d.itemID))
      r.drop:SetShown(Mats.IsTop() or cfg().scope == "mine")
      local open = expanded[d.itemID]
      r.detail:SetShown(open)
      local h = K.ROW_H
      if open then
        local parts = {}
        if d.buy then
          table.insert(parts, string.format("|cffe8b13aPlan:|r buy %s (%s) up to %s each for %s. Post at %s each: x %.2f after the AH cut = %s each.  "
            .. "Profit %s after %s deposit.",
            num(d.buy), d.full and ("everything under the shelf") or (num(d.buy) .. " of the " .. num(d.underQty) .. " under the shelf"),
            FF.Money(d.top), FF.Money(d.cost), FF.Money(d.sell), 1 - d.cut, FF.Money(d.keep), FF.Money(d.profit), FF.Money(d.deposit)))
          if not d.full then
            table.insert(parts, "The listings left between your posts and the shelf sell before yours do.")
          end
          if d.capped then
            table.insert(parts, d.vendorCap and ("|cffe0605aA vendor sells it for " .. FF.Money(d.vendorCap) .. ", so the post price stays under that.|r")
              or string.format("|cffe0605aThe post price is capped at your Post page max for commodities (%d%% of value = %s).|r", FF.Post.Profile("commodity").maxPct, FF.Money(d.value * FF.Post.Profile("commodity").maxPct / 100)))
          end
          if d.limit then
            local stop = { budget = d.budgetIsGold and "the gold you have" or "your budget", days = "your max days of sales",
                           ceiling = "your buy ceiling (% of value)" }
            table.insert(parts, "Stopped at " .. (stop[d.limit] or d.limit) .. ": more is listed under the shelf.")
          end
        end
        if d.shelf then
          table.insert(parts, string.format("|cffe8b13aShelf:|r %s units at %s%s (%.1f days of region sales).  Under the shelf: %s units.",
            num(d.shelfQty), FF.Money(d.shelf), d.shelfHigh ~= d.shelf and (" to " .. FF.Money(d.shelfHigh)) or "",
            (d.soldPerDay and d.soldPerDay > 0) and d.shelfQty / d.soldPerDay or 0, num(d.underQty or 0)))
        end
        if d.ladder and #d.ladder > 0 then table.insert(parts, "|cffe8b13aPrice list:|r " .. ladderText(d)) end
        table.insert(parts, string.format("Value %s  ·  Sold/day (region) %s  ·  On the AH %s units%s",
          FF.Money(d.value), d.soldPerDay and string.format("%.0f", d.soldPerDay) or "-", d.onAH and num(d.onAH) or "-",
          (d.mine and d.mine > 0) and string.format("  ·  %d of your own auctions (not counted)", d.mine) or ""))
        if d.why then table.insert(parts, "|cffa1a1a6" .. d.why .. "|r") end
        r.detail:ClearAllPoints(); r.detail:SetPoint("TOPLEFT", 44, -K.ROW_H); r.detail:SetWidth(width - 60)
        r.detail:SetText(table.concat(parts, "\n"))
        h = K.ROW_H + r.detail:GetStringHeight() + 10
      end
      r:SetHeight(h)
      r:Show()
      y = y + h
    end
    for i = #shown + 1, #rows do rows[i]:Hide() end
    content:SetHeight(math.max(1, y))
    empty:SetShown(#shown == 0)
    empty:SetText(#Mats.rows == 0 and (cfg().scope == "mine" and #Mats.MyItems() == 0
      and "My mats is empty. Add items with the box at the top, or with + on a row of Most traded materials."
      or "Press Scan with the auction house open.")
      or (busy() and "Checking…" or "No flips right now. Untick \"Only flips\" to see everything."))
  end
  FF:On("FF_MATS_CHANGED", function() FF.Kit.refreshSoon(page, "matflips") end)
  page:SetScript("OnSizeChanged", function() if page:IsShown() then page:Refresh() end end)
  return page
end)
