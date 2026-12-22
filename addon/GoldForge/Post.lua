-- Gold Forge: posting. Scans your bags, checks each item's competition and works out a price
-- (undercut the cheapest, within your min/max % of value). Posting itself is ONE CLICK PER AUCTION:
-- Blizzard only lets addons post from a real click, so "Post next" posts one item per press.
local _, FF = ...
local AH = C_AuctionHouse
local Post = { rows = {}, state = "Idle" }
FF.Post = Post
local DURATIONS = { { text = "Duration: 2 hours", value = 1 }, { text = "Duration: 8 hours", value = 2 }, { text = "Duration: 24 hours", value = 3 } }
local posting = nil  -- the row waiting for the server's answer

local function commodityStatus(loc)
  local ok, status = pcall(AH.GetItemCommodityStatus, loc)
  local enum = Enum.ItemCommodityStatus
  return ok and enum and status == enum.Commodity
end

-- last bag to look in: the backpack + 4 bags, plus the reagent bag (bag 5) when the client has one.
-- Reagents like Essence of Water go straight into the reagent bag, so it must be included.
local function lastBag()
  return NUM_TOTAL_EQUIPPED_BAG_SLOTS or ((NUM_BAG_SLOTS or 4) + (NUM_REAGENTBAG_SLOTS or 1))
end

-- everything in the bags that can go on the auction house; commodities merged per item.
-- Items that can't be listed go into `skipped` with the reason.
local function bagItems(skipped)
  local out, merged, seen = {}, {}, {}
  for bag = 0, lastBag() do
    for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
      local info = C_Container.GetContainerItemInfo(bag, slot)
      if info and info.itemID and info.isBound then
        if not seen[info.itemID] then seen[info.itemID] = true; table.insert(skipped, { itemID = info.itemID, link = info.hyperlink, reason = "Soulbound" }) end
      elseif info and info.itemID then
        local loc = ItemLocation:CreateFromBagAndSlot(bag, slot)
        local okValid, valid = pcall(AH.IsSellItemValid, loc, false)
        if not (okValid and valid) then
          if not seen[info.itemID] then
            seen[info.itemID] = true
            table.insert(skipped, { itemID = info.itemID, link = info.hyperlink, quality = info.quality, qty = info.stackCount or 1, bag = bag,
                                    reason = okValid and "The AH won't take it" or "AH check failed" })
          end
        else
          if commodityStatus(loc) then
            local r = merged[info.itemID]
            if r then
              r.qty = r.qty + (info.stackCount or 1)
            else
              r = { itemID = info.itemID, isCommodity = true, qty = info.stackCount or 1, loc = loc, link = info.hyperlink, quality = info.quality, bag = bag }
              merged[info.itemID] = r
              table.insert(out, r)
            end
          else
            local ok, key = pcall(AH.GetItemKeyFromItem, loc)
            table.insert(out, { itemID = info.itemID, isCommodity = false, qty = info.stackCount or 1, loc = loc,
                                link = info.hyperlink, quality = info.quality, bag = bag, itemKey = ok and key or AH.MakeItemKey(info.itemID) })
          end
        end
      end
    end
  end
  return out
end

-- ---------- posting profiles ----------
-- Each kind of item gets its own posting rules (the Post page's "Settings for" dropdown).
Post.PROFILES = {
  { key = "commodity", name = "Commodities", tip = "Stackable things that share one price list: mats, herbs, ore, cloth, potions, food." },
  { key = "gear", name = "Gear", tip = "Armour and weapons." },
  { key = "recipe", name = "Recipes", tip = "Recipes, patterns, plans, formulas and schematics." },
  { key = "other", name = "Everything else", tip = "Items that aren't commodities, gear or recipes." },
}
Post.BELOW = {
  { value = "keep", text = "Below min: keep in bags" },
  { value = "floor", text = "Below min: post at min" },
  { value = "normal", text = "Below min: post at normal" },
}
local CLASS_WEAPON = Enum.ItemClass and Enum.ItemClass.Weapon or 2
local CLASS_ARMOR = Enum.ItemClass and Enum.ItemClass.Armor or 4
local CLASS_RECIPE = Enum.ItemClass and Enum.ItemClass.Recipe or 9

-- 0.19.0 split the single set of Post settings into profiles. Your old settings carry over once:
-- all of them to gear, recipes and everything else; to commodities only the % settings, since
-- commodities now default to 2 h auctions and matching the cheapest price.
FF:On("FF_READY", function()
  local post = FF.db.post
  if post.profilesV1 then return end
  if post.floorPct then
    for key, p in pairs(post.profiles) do
      for _, f in ipairs({ "floorPct", "normalPct", "maxPct", "undercut", "duration" }) do
        if type(post[f]) == "number" and (key ~= "commodity" or f:find("Pct$")) then p[f] = post[f] end
      end
    end
  end
  post.floorPct, post.normalPct, post.maxPct, post.undercut, post.duration = nil, nil, nil, nil, nil
  post.profilesV1 = true
end)

-- which profile an item uses
function Post.ProfileKey(itemID, isCommodity)
  if isCommodity then return "commodity" end
  local classID = itemID and select(6, C_Item.GetItemInfoInstant(itemID))
  if classID == CLASS_WEAPON or classID == CLASS_ARMOR then return "gear" end
  if classID == CLASS_RECIPE then return "recipe" end
  return "other"
end
function Post.Profile(key) return FF.db.post.profiles[key] or FF.db.post.profiles.other end
function Post.ProfileFor(itemID, isCommodity) return Post.Profile(Post.ProfileKey(itemID, isCommodity)) end
function Post.ProfileName(key)
  for _, p in ipairs(Post.PROFILES) do if p.key == key then return p.name end end
  return key
end

-- The lowest price you'll post at: the higher of "min % of value" and "min % of what you paid"
-- (your average cost from the Earnings page), so a flip is never posted at a loss.
-- -> price per unit, and "value" or "cost" for which rule set it
function Post.Floor(p, value, avgCost)
  local floor, src = value and value * p.floorPct / 100 or 0, "value"
  if avgCost and avgCost > 0 and (p.costPct or 0) > 0 then
    local c = math.ceil(avgCost * p.costPct / 100)
    if c > floor then floor, src = c, "cost" end
  end
  return math.ceil(floor), src
end
-- words for the floor, e.g. "115% of your average cost (5s 20c)"
function Post.FloorText(p, src, avgCost)
  if src == "cost" then return string.format("%d%% of your average cost of %s", p.costPct, FF.Money(avgCost)) end
  return string.format("%d%% of value", p.floorPct)
end

-- Bait guard: a few units listed far under the value are often bait, put there so you undercut them
-- and sell cheap. Up to 3 such price levels at the front of the list are skipped when working out
-- your price. If there's nothing but small cheap listings, they're treated as the real price.
-- -> the list to price against, and what was skipped (or nil)
function Post.SkipBait(ladder, value, p)
  if not (ladder and ladder[1] and value and (p.baitQty or 0) > 0) then return ladder, nil end
  local limit = value * (p.baitPct or 50) / 100
  local i, units = 1, 0
  while i <= 3 and ladder[i] and ladder[i].qty <= p.baitQty and ladder[i].price < limit do
    units = units + ladder[i].qty
    i = i + 1
  end
  if i == 1 or not ladder[i] then return ladder, nil end
  local out = { own = ladder.own }
  for k = i, #ladder do out[#out + 1] = ladder[k] end
  return out, { levels = i - 1, units = units, price = ladder[1].price }
end
function Post.BaitText(b)
  return string.format("Ignored %d cheap unit%s at %s%s: probably bait.", b.units, b.units == 1 and "" or "s", FF.Money(b.price),
    b.levels > 1 and (" and up (" .. b.levels .. " prices)") or "")
end

-- ---------- moving items between factions ----------
-- Transfer mode (neutral AH only): list at what you paid, so your character of the other faction can buy
-- it back there; your purchases are shared by all your characters, so the cost goes with the item.
-- Items moved that way need more on the other side: the neutral AH kept 15%, so their minimum is
-- "Moved: min % of cost" (125) until they're posted again.
local MOVED_DAYS = 14
local function transfers() FF.db.transfers = FF.db.transfers or {}; return FF.db.transfers end
local function atNeutral() return FF.Factions and FF.Factions.House() == "Neutral" end
function Post.TransferOn() return FF.db.post.transferMode and atNeutral() or false end
function Post.IsMoved(itemID)
  local t = transfers()[itemID]
  return t and time() - t < MOVED_DAYS * 86400 or false
end
-- the profile with the moved-items minimum when it applies
function Post.WithMoved(p, itemID)
  if not Post.IsMoved(itemID) or atNeutral() then return p, false end
  local pct = math.max(p.costPct or 0, FF.db.post.movedPct or 125)
  return setmetatable({ costPct = pct }, { __index = p }), true
end

-- price for one row from the competition. -> price (per unit) and a note, or nil and the reason
function Post.Price(row, ladder)
  if Post.TransferOn() then
    row.lowest = ladder and ladder[1] and ladder[1].price
    row.floor, row.floorSrc = nil, nil
    if not row.avgCost then
      row.why = "Transfer mode lists items at what you paid, and Gold Forge has no purchases of this one. Turn Transfer mode off to price it normally."
      return nil, "No cost: not moved"
    end
    row.transfer = true
    row.why = "Transfer mode: listed at what you paid (" .. FF.Money(row.avgCost) .. "), so your character of the other faction can buy it "
      .. "back here and the cost goes with it. The neutral AH keeps 15% when it sells. Anyone can buy it, so buy it back soon."
    return math.ceil(row.avgCost), "Transfer at your cost"
  end
  local p, moved = Post.WithMoved(row.profile or Post.ProfileFor(row.itemID, row.isCommodity), row.itemID)
  row.moved = moved
  local v = row.value
  local floor, src = Post.Floor(p, v, row.avgCost)
  local normal, cap = math.max(v * p.normalPct / 100, floor), math.max(v * p.maxPct / 100, floor)
  local vendor = select(11, C_Item.GetItemInfo(row.itemID)) or 0
  row.lowest = ladder and ladder[1] and ladder[1].price
  local real, bait = Post.SkipBait(ladder, v, p)
  row.bait = bait
  local lowest = real and real[1] and real[1].price
  local price, note
  row.floor, row.floorSrc = floor, src
  if not lowest then
    price, note, row.why = normal, "No competition", "Nobody else is selling it, so it's listed at your normal % of value."
  else
    if (p.undercut or 0) > 0 then
      price, note, row.why = lowest - p.undercut, "Undercut", "Just below the cheapest other listing."
    else
      price, note, row.why = lowest, "Matches cheapest", "The same price as the cheapest other listing (undercut is 0)."
    end
    if price > cap then price, note, row.why = cap, "Capped at max %", "The cheapest other listing is above your max % of value." end
  end
  price = math.floor(price)
  if bait then row.why = row.why .. "\n" .. Post.BaitText(bait) end
  if price < floor then
    local words = Post.FloorText(p, src, row.avgCost)
    if p.below == "floor" then
      price, note = floor, "Below min: at your min"
      row.why = "The cheapest other listing is under your minimum (" .. words .. "), so it's listed at your minimum. It sells once the cheaper ones are gone."
    elseif p.below == "normal" then
      price, note = math.floor(normal), "Below min: at normal"
      row.why = "The cheapest other listing is under your minimum (" .. words .. "), so it's listed at your normal % of value."
    else
      row.why = "The cheapest other listing is under your minimum (" .. FF.Money(floor) .. " = " .. words .. "), so it stays in your bags."
      if bait then row.why = row.why .. "\n" .. Post.BaitText(bait) end
      return nil, src == "cost" and "Under your cost: kept" or "Below your min: kept"
    end
  end
  if vendor > 0 and price <= vendor then
    row.why = "A vendor pays " .. FF.Money(vendor) .. ", at least as much as you'd get here."
    return nil, "Vendor pays more: kept"
  end
  return price, note
end

local function deposit(row)
  local d = row.profile.duration
  local ok, v
  if row.isCommodity then ok, v = pcall(AH.CalculateCommodityDeposit, row.itemID, d, row.qty)
  else ok, v = pcall(AH.CalculateItemDeposit, row.loc, d, row.qty) end
  return ok and v or nil
end

local function changed() FF:Fire("FF_POST_CHANGED") end

function Post.Scan()
  if not (AuctionHouseFrame and AuctionHouseFrame:IsShown()) then FF.Kit.status("Open the auction house first."); return end
  local cfg = FF.db.post
  Post.rows = {}
  local skipped, kept, inBags = {}, {}, {}
  local function nameOf(r) return C_Item.GetItemNameByID(r.itemID) or (r.link and r.link:match("%[(.-)%]")) or ("Item " .. r.itemID) end
  for _, r in ipairs(bagItems(skipped)) do
    inBags[r.itemID] = true
    r.value = FF.Value(r.itemID)
    r.profileKey = Post.ProfileKey(r.itemID, r.isCommodity)
    r.profile = Post.Profile(r.profileKey)
    r.avgCost, r.costInfo = FF.Ledger.AvgCost(r.itemID)
    r.name = nameOf(r)
    -- worth listing if the whole stack is worth the minimum (one Heavy Leather is cheap, 35 aren't)
    if not r.value then
      r.state, r.note, r.why = "skip", "No TSM price", "TSM has no price for this item yet. Open the TSM app so it syncs, then /reload."
      table.insert(kept, r)
    elseif cfg.onlyFlipped and not FF.db.flipped[r.itemID] then
      r.state, r.note, r.why = "skip", "Not flipped", "\"Only items I flipped\" is on and you didn't buy this with Gold Forge."
      table.insert(kept, r)
    elseif r.value * r.qty < cfg.minValue then
      r.state, r.note = "skip", "Under min value"
      r.why = "The stack is worth " .. FF.Money(r.value * r.qty) .. ", under your minimum of " .. FF.Money(cfg.minValue) .. ". Lower \"Min stack value\" to list it."
      table.insert(kept, r)
    else
      r.state = "checking"
      table.insert(Post.rows, r)
    end
  end
  for _, s in ipairs(skipped) do
    s.name = nameOf(s)
    FF.Log("post: left out " .. s.name .. " (" .. s.itemID .. (s.bag and (", bag " .. s.bag) or "") .. "): " .. s.reason)
    -- soulbound items can never be sold, so they stay off the list; anything else the game turned
    -- down is shown, so an item in your bags never just goes missing
    if s.reason ~= "Soulbound" then
      s.state, s.note = "skip", s.reason
      s.why = "The auction house said no when Gold Forge asked if this can be listed. Try Scan bags again; if it still says this, drag it into the AH's own Sell box to see the game's reason."
      table.insert(kept, s)
    end
  end
  for _, r in ipairs(kept) do if r.reason == nil then FF.Log("post: kept " .. r.name .. " x" .. r.qty .. ": " .. r.note) end end
  for _, r in ipairs(Post.rows) do FF.Log("post: pricing " .. r.name .. " x" .. r.qty .. " (bag " .. tostring(r.bag) .. ")") end
  -- bought with the sniper in the last 2 days but not in the bags? It's waiting in the mailbox.
  local inMail = 0
  for id, t in pairs(FF.db.flipped) do
    if type(t) == "number" and time() - t < 2 * 86400 and not inBags[id] then inMail = inMail + 1 end
  end
  Post.hint = inMail > 0 and (inMail .. " item(s) you bought aren't in your bags: purchases arrive in the mailbox. Collect them, then scan again.") or nil
  Post.state = #Post.rows > 0 and "Checking prices" or "Nothing to post"
  Post.left = #Post.rows
  for _, r in ipairs(kept) do table.insert(Post.rows, r) end
  FF.Log(string.format("post scan: %d to price, %d kept, %d left out (bags 0-%d)", Post.left, #kept, #skipped, lastBag()))
  if Post.hint then FF.Kit.status(Post.hint) end
  changed()
  for _, r in ipairs(Post.rows) do if r.state == "checking" then
    local function priced(ladder)
      r.price, r.note = Post.Price(r, ladder)
      local rate, st = FF.Ledger.SellThrough(r.name)
      if rate and r.price then
        r.why = (r.why or "") .. "\nYour auctions of this: " .. FF.Ledger.SellThroughText(st) .. "."
        if rate < 0.5 then
          r.note = r.note .. " · usually expires"
          r.why = r.why .. " It often expires for you: a shorter duration or a lower price may sell better."
        end
      end
      r.deposit = r.price and deposit(r) or nil
      r.state = r.price and "ready" or "skip"
      FF.Log("post: " .. r.name .. " -> " .. (r.price and ("ready at " .. r.price) or ("kept: " .. tostring(r.note))))
      Post.left = Post.left - 1
      if Post.left == 0 then Post.state = "Ready" end
      changed()
    end
    if r.isCommodity then FF.Scan.Commodity(r.itemID, priced) else FF.Scan.Items(r.itemKey, priced) end
  end end
  if Post.left == 0 then Post.state = #kept > 0 and "Nothing to post" or Post.state; changed() end
end

-- MUST be called from a click (Blizzard requires one for posting): posts this one row.
function Post.Do(row)
  local d = row.profile and row.profile.duration or 2
  if row.state == "warn" then
    if row.isCommodity then AH.ConfirmPostCommodity(row.loc, d, row.qty, row.price)
    else AH.ConfirmPostItem(row.loc, d, row.qty, nil, row.price * row.qty) end
    row.state, posting = "posting", row
    return changed()
  end
  if row.state ~= "ready" or not row.price then return end
  if not C_Item.DoesItemExist(row.loc) or C_Item.GetItemID(row.loc) ~= row.itemID then
    row.state, row.note = "skip", "Moved in your bags: scan again"
    return changed()
  end
  row.state, posting = "posting", row
  if row.isCommodity then AH.PostCommodity(row.loc, d, row.qty, row.price)
  else AH.PostItem(row.loc, d, row.qty, nil, row.price * row.qty) end
  FF.Log(string.format("post %s x%d at %d", row.name, row.qty, row.price))
  changed()
end

-- the next row "Post next" would post, or nil
function Post.NextRow()
  for _, r in ipairs(Post.rows) do if r.state == "warn" then return r end end
  for _, r in ipairs(Post.rows) do if r.state == "ready" then return r end end
end

FF:On("AUCTION_HOUSE_AUCTION_CREATED", function()
  if posting then
    -- remember items moved through the neutral AH; once posted on a faction AH they're done moving
    if posting.transfer then
      transfers()[posting.itemID] = time()
      FF.Log(string.format("post: %s moved (transfer at %d)", posting.name or "?", posting.price or 0))
    elseif transfers()[posting.itemID] and not atNeutral() then
      transfers()[posting.itemID] = nil
    end
    posting.state = "posted"; posting = nil; changed()
  end
end)
FF:On("AUCTION_HOUSE_POST_WARNING", function()
  if posting then
    posting.state, posting.note = "warn", "The game asks to confirm this price: click Confirm"
    posting = nil
    changed()
  end
end)
FF:On("AUCTION_HOUSE_SHOW_ERROR", function()
  if posting then posting.state, posting.note = "skip", "The game refused this post"; posting = nil; changed() end
end)
FF:On("AUCTION_HOUSE_CLOSED", function() posting = nil; Post.rows = {}; Post.state = "Idle" end)
FF:On("FF_SCAN_STALLED", function()
  local any = false
  for _, r in ipairs(Post.rows) do
    if r.state == "checking" then r.state, r.note, r.why, any = "skip", "AH didn't answer", "Press Scan bags again.", true end
  end
  if any then Post.state = "Scan again"; changed() end
end)

-- ---------- page ----------
FF.UI.RegisterPage("post", function(parent)
  local K = FF.Kit
  local COL, text, box, button = K.COL, K.text, K.box, K.flatButton
  local cfg = function() return FF.db.post end
  local page = CreateFrame("Frame", nil, parent)
  page:SetAllPoints()
  local title = text(page, 18, COL.text); title:SetPoint("TOPLEFT", 20, -16); title:SetText("Post")
  local sub = text(page, 11, COL.muted); sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -5)
  sub:SetText("Prices your bags against the competition. One click posts one auction (Blizzard requires a click per post).")

  -- settings
  local set = box(page, COL.card, COL.line)
  set:SetPoint("TOPLEFT", 20, -62); set:SetPoint("RIGHT", -20, 0); set:SetHeight(178)
  -- rules per kind of item: the fields below show and change the profile picked here.
  -- Basic: kind, min % of value, min % of cost, undercut, duration, below-min. The rest with "Show all settings".
  local edit = "commodity"
  local prof = function() return Post.Profile(edit) end
  local profCap = text(set, 11, COL.muted); profCap:SetText("Settings for")
  local fields = {}
  local function field(caption, getCfg, key, scale, tip, w)
    local f = K.numberField(set, caption, getCfg, key, scale, tip)
    f:SetWidth(w or 132); f.eb:SetWidth((w or 132) - 12)
    table.insert(fields, f)
    return f
  end
  local profiles = {}
  for _, p in ipairs(Post.PROFILES) do table.insert(profiles, { text = p.name, value = p.key }) end
  local pick = K.dropdown(set, 180, function() return profiles end, function() return Post.ProfileName(edit) end, nil,
    function(v) edit = v; page:Refresh() end)
  local fFloor = field("Min % of value", prof, "floorPct", nil, "Never post below this % of the item's value.")
  local fCost = field("Min % of your cost", prof, "costPct", nil,
    "Never post below this % of what you paid (your average cost on the Earnings page, from purchases made with Gold Forge). 115 = at least 15% over cost. 0 = off.")
  local fUnder = field("Undercut (copper)", prof, "undercut", nil,
    "How far below the cheapest other listing to post. 0 = the same price as the cheapest (common for commodities: it avoids 1-copper undercut wars).", 110)
  local fNormal = field("Normal % of value", prof, "normalPct", nil, "Price when nobody else is selling it.", 110)
  local fMax = field("Max % of value", prof, "maxPct", nil, "Never post above this.", 110)
  local fBaitQ = field("Bait: max units", prof, "baitQty", nil,
    "A listing of this many units or fewer, far below the value, is treated as bait and ignored when pricing (up to 3 prices). 0 = off.", 110)
  local fBaitP = field("Bait: under % of value", prof, "baitPct", nil, "How cheap a small listing must be to count as bait.", 140)
  local durCap = text(set, 11, COL.muted); durCap:SetText("Duration")
  local dur = K.dropdown(set, 150, function() return DURATIONS end,
    function() return DURATIONS[prof().duration] and DURATIONS[prof().duration].text or "Duration" end, nil,
    function(v) prof().duration = v; page:Refresh() end)
  local belowCap = text(set, 11, COL.muted); belowCap:SetText("When the cheapest is under your min")
  local below = K.dropdown(set, 220, function() return Post.BELOW end,
    function() for _, b in ipairs(Post.BELOW) do if b.value == prof().below then return b.text end end; return Post.BELOW[1].text end, nil,
    function(v) prof().below = v; page:Refresh() end)
  local all = K.showAllBox(set)
  -- for every item
  local line = set:CreateTexture(nil, "ARTWORK"); line:SetColorTexture(unpack(COL.line)); line:SetHeight(1)
  local fMinV = field("Min stack value (gold)", cfg, "minValue", 10000, "Skip items whose whole stack in your bags is worth less than this. (All items.)", 150)
  local fDays = field("Cost: last days", cfg, "costDays", nil,
    "Your average cost uses purchases from this many days back. Older ones are forgotten. (All items.)", 120)
  local fMoved = field("Moved: min % of cost", cfg, "movedPct", nil,
    "Items you moved through the neutral AH with Transfer mode: never post them under this % of what you paid. The neutral AH kept 15%, so 125 still leaves about 5% profit after the 5% cut. (All items.)", 140)
  local transfer = K.checkbox(set, "Transfer mode (neutral AH)", function() return cfg().transferMode end,
    function(v) cfg().transferMode = v; page:Refresh() end)
  K.explain(transfer, "Transfer mode", "At the neutral auction house (Booty Bay, Gadgetzan, Everlook) only: lists items at what you paid, "
    .. "so your character of the other faction can buy them back there. Use it to move cheap items to the faction where they sell for more "
    .. "(see Cross-faction). Turn it off when you're done: anyone can buy what you list.")
  local only = K.checkbox(set, "Only items I flipped", function() return cfg().onlyFlipped end, function(v) cfg().onlyFlipped = v end)
  K.explain(profCap, "Settings for", "These are the rules for one kind of item: pick it here. With Show all settings, the bottom row is for all items.")

  local function at(f, x, y) f:ClearAllPoints(); f:SetPoint("TOPLEFT", x, y); f:Show() end
  function page:Relayout()
    local everything = K.showAll()
    at(profCap, 14, -12); at(pick, 14, -29)
    at(fFloor, 210, -12); at(fCost, 350, -12); at(fUnder, 490, -12)
    for _, f in ipairs({ fNormal, fMax, fBaitQ, fBaitP, line, fMinV, fDays, fMoved, transfer, only }) do f:SetShown(everything) end
    at(durCap, 14, -66); at(dur, 14, -83)
    at(belowCap, 174, -66); at(below, 174, -83)
    if everything then
      at(fNormal, 610, -12); at(fMax, 726, -12)
      at(fBaitQ, 404, -66); at(fBaitP, 520, -66)
      at(all, 670, -88)
      line:ClearAllPoints(); line:SetPoint("TOPLEFT", 14, -120); line:SetPoint("RIGHT", -14, 0)
      at(fMinV, 14, -126); at(fDays, 170, -126); at(fMoved, 296, -126)
      at(transfer, 450, -128); at(only, 450, -152)
      set:SetHeight(178)
    else
      at(all, 410, -88)
      set:SetHeight(122)
    end
  end
  page:Relayout()

  -- actions
  local scan = button(page, "Scan bags", 110, 28, "ghost", function() Post.Scan() end)
  scan:SetPoint("TOPLEFT", set, "BOTTOMLEFT", 0, -12)
  local nextBtn = button(page, "Post next", 160, 28, "primary", function()
    local r = Post.NextRow()
    if r then Post.Do(r) end
  end)
  nextBtn:SetPoint("LEFT", scan, "RIGHT", 10, 0)
  local state = K.pill(page, "Idle"); state:SetPoint("LEFT", nextBtn, "RIGHT", 12, 0)
  local transferNote = text(page, 11, COL.muted); transferNote:SetPoint("LEFT", state, "RIGHT", 14, 0)

  -- list
  local list = box(page, COL.card, COL.line)
  list:SetPoint("TOPLEFT", scan, "BOTTOMLEFT", 0, -10); list:SetPoint("BOTTOMRIGHT", -20, 34)
  -- two-line rows: the item and which settings it uses; a status tag and why
  local PRH = 40
  local COLS = { { "Item", 230, "LEFT" }, { "Status", 220, "LEFT" }, { "Qty", 40 }, { "Cheapest", 86 }, { "Post at", 92 }, { "Deposit", 70 } }
  local x = 14
  for _, c in ipairs(COLS) do
    local h = text(list, 11, COL.muted, nil, true); h:SetWidth(c[2] - 6); h:SetJustifyH(c[3] or "RIGHT")
    h:SetPoint("TOPLEFT", x + (c[1] == "Item" and 34 or 0) + (c[1] == "Status" and 10 or 0), -12); h:SetText(c[1])
    local POST_TIPS = {
      Item = "Items from your bags that can go on the auction house. Under the name: which Post settings it uses and your cost.",
      Status = "ready: one click posts it. kept: it stays in your bags (the reason is underneath; hover for more). posted: done.",
      Qty = "How many you'd post (stacks of the same item are combined).",
      Cheapest = "The cheapest listing by someone else right now.",
      ["Post at"] = "The price per item Gold Forge would post at: just under the cheapest real listing (bait ignored), never under your minimum (min % of value or min % of your cost) and never over your max %.",
      Deposit = "The posting fee. You get it back when the item sells; you lose it if the auction expires.",
    }
    if POST_TIPS[c[1]] then K.explain(h, c[1], POST_TIPS[c[1]]) end
    x = x + c[2]
  end
  local scroll = CreateFrame("ScrollFrame", nil, list)
  scroll:SetPoint("TOPLEFT", 1, -30); scroll:SetPoint("BOTTOMRIGHT", -1, 4)
  local content = CreateFrame("Frame", nil, scroll); content:SetSize(1, 1)
  scroll:SetScript("OnSizeChanged", function(s, w) content:SetWidth(w) end)
  scroll:SetScrollChild(content); scroll:EnableMouseWheel(true)
  scroll:SetScript("OnMouseWheel", function(s, delta)
    local max = math.max(0, content:GetHeight() - s:GetHeight())
    s:SetVerticalScroll(math.min(max, math.max(0, s:GetVerticalScroll() - delta * PRH * 2)))
  end)
  local empty = text(list, 12, COL.dim); empty:SetPoint("CENTER")
  local rows = {}
  local function row(i)
    if rows[i] then return rows[i] end
    local r = CreateFrame("Button", nil, content)
    r:SetHeight(PRH); r:SetPoint("TOPLEFT", 0, -(i - 1) * PRH); r:SetPoint("RIGHT", content, "RIGHT")
    r.hl = r:CreateTexture(nil, "BACKGROUND"); r.hl:SetAllPoints(); r.hl:SetColorTexture(1, 1, 1, 0.035); r.hl:Hide()
    r.sep = r:CreateTexture(nil, "BACKGROUND"); r.sep:SetColorTexture(unpack(COL.line)); r.sep:SetHeight(1)
    r.sep:SetPoint("BOTTOMLEFT", 12, 0); r.sep:SetPoint("BOTTOMRIGHT", -12, 0)
    r.icon = r:CreateTexture(nil, "ARTWORK"); r.icon:SetSize(26, 26); r.icon:SetPoint("LEFT", 13, 0)
    r.cells = {}
    local cx = 14
    for c, col in ipairs(COLS) do
      local fs = text(r, c == 5 and 13 or 12, COL.text, nil, c == 5)
      fs:SetWidth(col[2] - 6 - (c == 1 and 34 or 0) - (c == 2 and 10 or 0)); fs:SetJustifyH(col[3] or "RIGHT")
      if c <= 2 then fs:SetPoint("TOPLEFT", cx + (c == 1 and 34 or 10), -7) else fs:SetPoint("LEFT", cx, 0) end
      r.cells[c] = fs
      cx = cx + col[2]
    end
    -- second lines: the settings used under the item, the reason under the status
    r.sub = text(r, 10, COL.dim); r.sub:SetPoint("TOPLEFT", r.cells[1], "BOTTOMLEFT", 0, -3); r.sub:SetWidth(COLS[1][2] - 40)
    r.sub:SetJustifyH("LEFT")
    r.why = text(r, 10, COL.muted); r.why:SetPoint("TOPLEFT", r.cells[2], "BOTTOMLEFT", 0, -3); r.why:SetWidth(COLS[2][2] - 16)
    r.why:SetJustifyH("LEFT")
    -- the status tag: a tinted box behind the word
    r.tag = r:CreateTexture(nil, "BACKGROUND", nil, 2); r.tag:SetHeight(15)
    r.tag:SetPoint("LEFT", r.cells[2], "LEFT", -5, 0)
    r.btn = button(r, "Post", 86, 24, "primary", function() if r.data then Post.Do(r.data) end end)
    r.btn:SetPoint("RIGHT", -12, 0)
    r:SetScript("OnEnter", function(s)
      local d = s.data
      if not d then return end
      s.hl:Show()
      GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
      GameTooltip:SetHyperlink(d.link or ("item:" .. d.itemID))
      if d.why then GameTooltip:AddLine(" "); GameTooltip:AddLine(d.why, 0.95, 0.72, 0.11, true) end
      if d.profileKey then GameTooltip:AddDoubleLine("Settings used", Post.ProfileName(d.profileKey), 1, 1, 1, 0.8, 0.8, 0.8) end
      if d.avgCost then
        GameTooltip:AddDoubleLine(string.format("Your average cost (%d buys)", d.costInfo and d.costInfo.n or 0), FF.Money(d.avgCost), 1, 1, 1)
      end
      if d.floor then
        GameTooltip:AddDoubleLine("Your minimum (" .. (d.floorSrc == "cost" and "from your cost" or "from value") .. ")", FF.Money(d.floor), 1, 1, 1)
      end
      GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function(s) s.hl:Hide(); GameTooltip_Hide() end)
    rows[i] = r
    return r
  end

  -- the status word and its colour per state
  local TAG = { checking = { "checking", COL.muted }, ready = { "ready", COL.green }, posting = { "posting", COL.gold },
                posted = { "posted", COL.green }, skip = { "kept", COL.red }, warn = { "confirm", COL.gold } }
  local LABEL = { checking = { "Wait…", "ghost" }, ready = { "Post", "primary" }, posting = { "Posting…", "ghost" },
                  posted = { "Posted", "done" }, skip = { "Kept", "bad" }, warn = { "Confirm", "primary" } }
  function page:Refresh()
    for _, f in ipairs(fields) do f.Refresh() end
    pick:Refresh(); dur:Refresh(); below:Refresh(); only:Refresh(); all:Refresh()
    transfer:Refresh()
    transferNote:SetText(not cfg().transferMode and ""
      or (Post.TransferOn() and "|cffe8b13aTransfer mode: items are listed at what you paid.|r"
      or "|cffa1a1a6Transfer mode is on, but only works at the neutral auction house.|r"))
    state:Set(Post.state, Post.state == "Ready" and COL.green or COL.muted)
    local nr = Post.NextRow()
    nextBtn:SetLabel(nr and ("Post next: " .. (nr.name or "")):sub(1, 22) or "Post next")
    nextBtn:SetEnabled(nr ~= nil)
    for i, d in ipairs(Post.rows) do
      local r = row(i)
      r.data = d
      r.icon:SetTexture(C_Item.GetItemIconByID(d.itemID))
      r.cells[1]:SetText(FF.QualityColor(d.quality) .. (d.name or "?") .. "|r")
      local sub = { d.profileKey and Post.ProfileName(d.profileKey) or (d.reason and "can't be listed") or "" }
      if d.avgCost then table.insert(sub, "cost " .. FF.Money(d.avgCost)) end
      if d.moved then table.insert(sub, "moved") end
      if d.transfer then table.insert(sub, "transfer") end
      r.sub:SetText(table.concat(sub, " · "))
      local tag = TAG[d.state] or TAG.checking
      r.cells[2]:SetText(tag[1]); r.cells[2]:SetTextColor(unpack(tag[2]))
      r.tag:SetColorTexture(tag[2][1], tag[2][2], tag[2][3], 0.16); r.tag:SetWidth(r.cells[2]:GetStringWidth() + 10)
      r.why:SetText(d.note or "")
      r.cells[3]:SetText(tostring(d.qty))
      r.cells[4]:SetText(d.state == "checking" and "…" or (d.lowest and FF.Money(d.lowest) or "none"))
      r.cells[5]:SetText(d.price and FF.Money(d.price) or "-")
      r.cells[6]:SetText(d.deposit and FF.Money(d.deposit) or "-")
      local l = LABEL[d.state] or LABEL.checking
      r.btn:SetLabel(l[1]); r.btn:SetStyle(l[2])
      r.btn:SetEnabled(d.state == "ready" or d.state == "warn")
      r:Show()
    end
    for i = #Post.rows + 1, #rows do rows[i]:Hide(); rows[i].data = nil end
    content:SetHeight(math.max(1, #Post.rows * PRH))
    empty:SetShown(#Post.rows == 0)
    empty:SetText(Post.state == "Nothing to post" and "Nothing in your bags matches these settings." or "Press Scan bags to price what you can sell.")
  end
  FF:On("FF_POST_CHANGED", function() FF.Kit.refreshSoon(page, "post") end)
  FF:On("BAG_UPDATE_DELAYED", function() FF.Kit.refreshSoon(page, "post") end)
  return page
end)
