-- Gold Forge: Fast scan. One request (Blizzard's C_AuctionHouse.ReplicateItems, the "full scan" TSM,
-- Auctionator and Zygor use) returns every auction on the auction house at once. Blizzard allows it
-- once every 15 minutes. It has no auction ids, so nothing is bought from it: the snipers and Simple mat
-- flips use it to judge every item without asking the AH about each one, and only send a live price
-- check for the items that look like deals. Buying still goes through that live check and your clicks.
local _, FF = ...
local Fast = { state = "Idle" }
FF.Fast = Fast

Fast.COOLDOWN = 15 * 60   -- Blizzard: one full scan per 15 minutes
Fast.FRESH = 20 * 60      -- the data is used for this long after the scan
local BATCH = 1000        -- auctions read per frame, so the game doesn't freeze

local data = nil          -- { t, house, items = { [itemID] = ladder }, auctions, n }
local read                -- reads the answer (below)
local pending = false

local function changed() FF:Fire("FF_FAST_CHANGED") end
local function house() return FF.Factions and FF.Factions.House() or "?" end

-- seconds until the next Fast scan is allowed (0 = now)
function Fast.Wait()
  local last = FF.db.fastScanAt or 0
  return math.max(0, Fast.COOLDOWN - (time() - last))
end

-- the cheapest-first price list of an item from the last Fast scan: other players' listings only.
-- -> the ladder; false when the scan saw none of it; nil when there's no fresh Fast scan here
function Fast.Ladder(itemID)
  if not data or time() - data.t > Fast.FRESH or data.house ~= house() then return nil end
  return data.items[itemID] or false
end
function Fast.Info()
  if not data then return nil end
  return { t = data.t, auctions = data.auctions, items = data.n, house = data.house, fresh = time() - data.t <= Fast.FRESH and data.house == house() }
end

-- MUST be started by a click: ask for every auction
function Fast.Start()
  if not (AuctionHouseFrame and AuctionHouseFrame:IsShown()) then FF.Kit.status("Open the auction house first."); return end
  if pending then FF.Kit.status("Fast scan is already running."); return end
  local wait = Fast.Wait()
  if wait > 0 then
    FF.Kit.status(string.format("Blizzard allows one Fast scan per 15 minutes: the next one in %d:%02d.", wait / 60, wait % 60))
    return
  end
  FF.db.fastScanAt = time()
  pending = true
  Fast.state, Fast.done, Fast.total = "Asking", 0, 0
  FF.Log("fast scan: asking for every auction")
  C_AuctionHouse.ReplicateItems()
  -- Don't rely on REPLICATE_ITEM_LIST_UPDATE alone (it may not fire on Forever): like Zygor, watch the
  -- number of auctions that have arrived, and read them once it has stopped growing for a moment.
  local started, lastN, lastGrow = GetTime(), 0, GetTime()
  local function watch()
    if not pending or Fast.state == "Reading" or Fast.state == "Done" then return end
    local n = C_AuctionHouse.GetNumReplicateItems() or 0
    if n > lastN then
      lastN, lastGrow = n, GetTime()
      Fast.state, Fast.total = "Receiving", n
      changed()
    end
    if n > 0 and GetTime() - lastGrow >= 2 then
      Fast.state, Fast.total = "Reading", n
      FF.Log(string.format("fast scan: %d auctions arrived", n))
      read(n)
      return
    end
    if n == 0 and GetTime() - started > 60 then
      pending = false
      Fast.state = "No answer"
      FF.Log("fast scan: no answer from the auction house")
      FF.Kit.status("The auction house didn't answer the Fast scan (it may still be on Blizzard's 15-minute wait). Normal scans still work.")
      changed()
      return
    end
    C_Timer.After(0.5, watch)
  end
  C_Timer.After(0.5, watch)
  changed()
end

-- busy talking to the AH (other queries would be ignored meanwhile)
function Fast.Busy() return Fast.state == "Asking" or Fast.state == "Receiving" end

-- read the answer in batches; one ladder per item, own auctions left out, same prices merged
function read(total)
  local me = UnitName and UnitName("player")
  local byItem, rows = {}, 0
  local i = 0
  local function step()
    if not pending then return end
    local stop = math.min(total, i + BATCH)
    while i < stop do
      local _, _, count, _, _, _, _, _, _, buyout, _, _, _, owner, ownerFull, _, itemID = C_AuctionHouse.GetReplicateItemInfo(i)
      i = i + 1
      if itemID and count and count > 0 and buyout and buyout > 0 and not (me and (owner == me or (ownerFull and ownerFull:match("^([^-]+)") == me))) then
        local list = byItem[itemID]
        if not list then list = {}; byItem[itemID] = list end
        list[#list + 1] = { price = math.ceil(buyout / count), qty = count }
        rows = rows + 1
      end
    end
    Fast.done = i
    changed()
    if i < total then C_Timer.After(0, step); return end
    -- sort and merge each item's listings into a price ladder
    local n, seen = 0, {}
    for id, list in pairs(byItem) do
      table.sort(list, function(a, b) return a.price < b.price end)
      local ladder = {}
      for _, l in ipairs(list) do
        local last = ladder[#ladder]
        if last and last.price == l.price then last.qty = last.qty + l.qty else ladder[#ladder + 1] = { price = l.price, qty = l.qty } end
      end
      byItem[id] = ladder
      n = n + 1
      local units = 0
      for _, l in ipairs(ladder) do units = units + l.qty end
      seen[#seen + 1] = { itemKey = { itemID = id }, minPrice = ladder[1].price, totalQuantity = units }
    end
    data = { t = time(), house = house(), items = byItem, auctions = rows, n = n }
    pending = false
    Fast.state = "Done"
    FF.Log(string.format("fast scan: %d auctions, %d items at the %s auction house", rows, n, data.house))
    FF.Kit.status(string.format("Fast scan done: %d auctions of %d items. Snipers and mat flips use it for 20 minutes.", rows, n))
    -- price history, alerts and cross-faction prices learn from it like from a browse
    FF:Fire("FF_BROWSE_SEEN", seen)
    changed()
  end
  step()
end

FF:On("REPLICATE_ITEM_LIST_UPDATE", function()
  if not pending or (Fast.state ~= "Asking" and Fast.state ~= "Receiving") then return end
  local total = C_AuctionHouse.GetNumReplicateItems() or 0
  Fast.state, Fast.total = "Reading", total
  read(total)
end)
FF:On("AUCTION_HOUSE_CLOSED", function()
  if pending then
    pending = false
    Fast.state = "Stopped"
    FF.Log("fast scan: the auction house closed before it finished")
    changed()
  end
end)
