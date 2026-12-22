-- Gold Forge: talks to the auction house. One query at a time, waiting for Blizzard's throttle.
-- Searching is allowed without clicks (like TSM and Auctionator do); buying is not done here.
local _, FF = ...
local Scan = {}
FF.Scan = Scan
-- what the last price check of an item saw (this session only): itemID -> { t, units, auctions, lowest }
Scan.seen = {}

local AH = C_AuctionHouse
local queue, job = {}, nil
local holdUntil = 0     -- searches wait until then while you buy a single auction (see Scan.Hold)
local TIMEOUT = 8       -- seconds to wait for an answer before retrying
local MAX_TRIES = 2     -- send a query at most twice before skipping it
local STALL_LIMIT = 4   -- this many skipped queries in a row: the AH stopped answering, give up
local unanswered = 0
local MAX_WAIT = 4      -- seconds to wait for Blizzard's "ready for the next query" flag before sending anyway
local waitSince = nil   -- when the current wait for that flag started

-- true when a query may go out now: the AH says it's ready, or we've waited MAX_WAIT seconds
-- (the flag can get stuck after a long scan; then the query goes anyway and the drop/timeout
-- handling below takes over, instead of the scan hanging until the AH is reopened)
local function mayAsk()
  if AH.IsThrottledMessageSystemReady() then waitSince = nil; return true end
  waitSince = waitSince or GetTime()
  if GetTime() - waitSince >= MAX_WAIT then
    FF.Log(string.format("AH busy flag stuck for %ds: sending anyway", MAX_WAIT))
    waitSince = nil
    return true
  end
  return false
end
local PRICE_SORT = { { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false } }

local function isOpen()
  return AuctionHouseFrame and AuctionHouseFrame:IsShown()
end

local function finish(result)
  local j = job
  job = nil
  if result ~= nil then unanswered = 0 end
  -- tell price history and alerts what was seen (lowest price per item)
  if j and result then
    if j.kind == "browse" then
      FF:Fire("FF_BROWSE_SEEN", result)
    elseif j.kind == "commodity" then
      FF:Fire("FF_PRICE_SEEN", j.itemID, result[1] and result[1].price)
    elseif j.kind == "items" and j.itemKey then
      FF:Fire("FF_PRICE_SEEN", j.itemKey.itemID, result[1] and result[1].price)
    end
  end
  if j and j.cb then
    local ok, err = pcall(j.cb, result)
    if not ok then FF.Log("scan callback: " .. tostring(err)); geterrorhandler()(err) end
  end
  Scan.Next()
end

function Scan.Next()
  if job or #queue == 0 then return end
  if not isOpen() then queue = {}; return end
  -- while the Fast scan waits for its answer the AH is busy with it: other queries would get no answer
  if FF.Fast and FF.Fast.state == "Asking" then C_Timer.After(0.5, Scan.Next); return end
  -- a single-auction buy is in progress: its search must stay the latest one
  if GetTime() < holdUntil and not (queue[1] and queue[1].now) then C_Timer.After(0.3, Scan.Next); return end
  if not mayAsk() then
    C_Timer.After(0.2, Scan.Next)  -- also woken by AUCTION_HOUSE_THROTTLED_SYSTEM_READY
    return
  end
  job = table.remove(queue, 1)
  Scan.Send(job)
end

-- The auction house stopped answering (often because Blizzard's own window is searching at the same
-- time): drop everything and tell the pages, instead of crawling on with timeouts.
function Scan.Stall()
  FF.Log("auction house stopped answering; scan stopped")
  job, queue, unanswered = nil, {}, 0
  FF:Fire("FF_SCAN_STALLED")
end

-- (re)send the current job's query when the throttle allows
function Scan.Resend()
  local j = job
  if not j then return end
  if not mayAsk() then
    C_Timer.After(0.2, function() if job == j then Scan.Resend() end end)
    return
  end
  Scan.Send(j)
end

-- (re)start the wait for an answer. Big browse results arrive in many pages, so every page restarts it.
local function arm(j)
  local token = {}
  j.token = token
  C_Timer.After(TIMEOUT, function()
    if job ~= j or j.token ~= token then return end
    -- the Fast scan has the AH busy: wait for it instead of counting this as no answer
    if FF.Fast and FF.Fast.state == "Asking" then return arm(j) end
    if j.kind == "browse" and j.gotPage then
      -- the pages stopped coming: use what arrived rather than nothing
      local res = AH.GetBrowseResults() or {}
      FF.Log("browse: no more pages after " .. #res .. " items, using those")
      unanswered = 0
      return finish(res)
    end
    if j.tries < MAX_TRIES then
      FF.Log("no answer, asking again: " .. j.kind)
      Scan.Resend()
    else
      FF.Log("timeout: " .. j.kind)
      unanswered = unanswered + 1
      if unanswered >= STALL_LIMIT then Scan.Stall() else finish(nil) end
    end
  end)
end

function Scan.Send(j)
  j.tries = (j.tries or 0) + 1
  Scan.lastSent = GetTime()
  if j.kind == "browse" or j.kind == "owned" or j.tries > 1 then   -- not every price check: the log would fill up
    FF.Log(string.format("scan: ask %s%s%s", j.kind, j.itemID and (" " .. j.itemID) or "", j.tries > 1 and (" (try " .. j.tries .. ")") or ""))
  end
  arm(j)
  if job.kind == "browse" then
    job.results = {}
    AH.SendBrowseQuery({ searchString = "", filters = {}, itemClassFilters = job.classFilters or {}, sorts = PRICE_SORT })
  elseif job.kind == "commodity" then
    AH.SendSearchQuery(AH.MakeItemKey(job.itemID), PRICE_SORT, true)
  elseif job.kind == "items" then
    AH.SendSearchQuery(job.itemKey, PRICE_SORT, true)
  elseif job.kind == "owned" then
    AH.QueryOwnedAuctions({ { sortOrder = Enum.AuctionHouseSortOrder.Name, reverseSort = false } })
  end
end

local function add(j)
  table.insert(queue, j)
  Scan.Next()
end

-- Buying a single auction only works from the last search the AH answered. While you buy, other
-- searches wait: Hold(seconds) pauses the queue, Hold(0) lets it go again. (holdUntil is at the top.)
function Scan.Hold(sec)
  holdUntil = (sec and sec > 0) and GetTime() + sec or 0
  if holdUntil == 0 then Scan.Next() end
end
Scan.lastSent = 0   -- when the last query went out (GetTime), so a buy can tell if its search is still the latest

function Scan.Clear()
  queue = {}
  job = nil
  waitSince = nil
end

function Scan.Busy()
  return job ~= nil or #queue > 0
end

-- Browse: every item for sale in these categories, with its lowest price. Fast: one row per item.
-- cb(list of { itemKey, minPrice, totalQuantity })
function Scan.Browse(classFilters, cb)
  add({ kind = "browse", classFilters = classFilters, cb = cb })
end

-- Commodity: the price ladder of a stackable item. cb({ {price=, qty=}, ... } cheapest first) or nil
function Scan.Commodity(itemID, cb)
  add({ kind = "commodity", itemID = itemID, cb = cb })
end

-- Items: the individual auctions of a non-stackable item. cb({ {price=, qty=, auctionID=, buyout=}, ... }) or nil
function Scan.Items(itemKey, cb)
  add({ kind = "items", itemKey = itemKey, cb = cb })
end

-- Your own auctions. cb(list of OwnedAuctionInfo) or nil
function Scan.Owned(cb)
  add({ kind = "owned", cb = cb })
end

-- Same as Items, but ahead of everything else in the queue (used right before buying).
function Scan.ItemsNow(itemKey, cb)
  table.insert(queue, 1, { kind = "items", itemKey = itemKey, cb = cb, now = true })
  Scan.Next()
end

-- ---------- answers ----------
local function browseDone()
  local res = AH.GetBrowseResults() or {}
  FF.Log("scan: browse answered, " .. #res .. " items")
  finish(res)
end

local function browseUpdate()
  if not job or job.kind ~= "browse" then return end
  job.gotPage = true
  job.pages = (job.pages or 0) + 1
  FF:Fire("FF_BROWSE_PAGE", job.pages)   -- so the page can show a big category is still coming in
  arm(job)   -- a page arrived: wait afresh for the next one
  if AH.HasFullBrowseResults() then
    browseDone()
  else
    -- more pages: ask for them when the throttle allows
    local function more()
      if not job or job.kind ~= "browse" then return end
      if AH.IsThrottledMessageSystemReady() then AH.RequestMoreBrowseResults() else C_Timer.After(0.2, more) end
    end
    more()
  end
end
FF:On("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", browseUpdate)
FF:On("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", browseUpdate)
FF:On("AUCTION_HOUSE_BROWSE_FAILURE", function()
  if job and job.kind == "browse" then FF.Log("browse failed"); finish(nil) end
end)

FF:On("COMMODITY_SEARCH_RESULTS_UPDATED", function(itemID)
  if not job or job.kind ~= "commodity" or itemID ~= job.itemID then return end
  -- the ladder holds other players' listings (we can't buy our own); ladder.own maps our own
  -- auction ids to their unit price (used by the cancel scan)
  local ladder = { own = {} }
  local units = 0
  for i = 1, AH.GetNumCommoditySearchResults(itemID) do
    local r = AH.GetCommoditySearchResultInfo(itemID, i)
    if r and r.unitPrice then
      units = units + (r.quantity or 0)
      local mine = r.numOwnerItems or 0
      if mine > 0 and r.auctionID then ladder.own[r.auctionID] = r.unitPrice end
      if mine < (r.quantity or 0) then
        table.insert(ladder, { price = r.unitPrice, qty = r.quantity - mine })
      end
    end
  end
  Scan.seen[itemID] = { t = time(), units = units, lowest = ladder[1] and ladder[1].price }
  finish(ladder)
end)

FF:On("ITEM_SEARCH_RESULTS_UPDATED", function(itemKey)
  if not job or job.kind ~= "items" or not itemKey or itemKey.itemID ~= job.itemKey.itemID then return end
  local ladder = {}
  for i = 1, AH.GetNumItemSearchResults(job.itemKey) do
    local r = AH.GetItemSearchResultInfo(job.itemKey, i)
    if r and r.buyoutAmount and r.buyoutAmount > 0 and not r.containsOwnerItem then
      local q = math.max(1, r.quantity or 1)
      table.insert(ladder, { price = math.ceil(r.buyoutAmount / q), qty = q, auctionID = r.auctionID, buyout = r.buyoutAmount })
    end
  end
  table.sort(ladder, function(a, b) return a.price < b.price end)
  Scan.seen[job.itemKey.itemID] = { t = time(), auctions = #ladder, lowest = ladder[1] and ladder[1].price }
  finish(ladder)
end)

FF:On("OWNED_AUCTIONS_UPDATED", function()
  if not job or job.kind ~= "owned" then return end
  local list = {}
  for i = 1, AH.GetNumOwnedAuctions() do
    local a = AH.GetOwnedAuctionInfo(i)
    if a then table.insert(list, a) end
  end
  finish(list)
end)

FF:On("AUCTION_HOUSE_THROTTLED_SYSTEM_READY", function() Scan.Next() end)
-- Blizzard dropped our query (too busy): send it again right away instead of waiting for the timeout
FF:On("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED", function()
  if job then FF.Log("query dropped, sending again: " .. job.kind); Scan.Resend() end
end)
FF:On("AUCTION_HOUSE_CLOSED", function() Scan.Clear(); FF:Fire("FF_SCAN_STOPPED") end)
