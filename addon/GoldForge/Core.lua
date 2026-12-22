-- Gold Forge: core. Settings, events, money formatting, logging and slash commands.
local ADDON, FF = ...
_G.GoldForge = FF
FF.version = "0.26.0"

-- Settings. Money is in copper (1g = 10000), percentages are whole numbers.
local DEFAULTS = {
  tooltip = true,
  mailFilter = "all",
  showAll = false,          -- settings: only the basic ones (false) or every setting (true)
  theme = "glass",          -- window look: "glass" (see-through black, the player's choice) or "solid" (dark charcoal); /gf style       -- the mailbox helper collects: all / sale / bought / cancelled / expired
  showOnAH = true,
  replaceAH = true,
  alerts = { sound = true, flash = true },   -- new deal: sound, row flash, taskbar flash     -- Gold Forge takes the place of Blizzard's auction house window
  sniper = {
    group = "materials",
    priceSource = "realistic",  -- realistic = lowest of realm, 60-day and 1.5 x region sale; realm = DBMarket, region = DBRegionMarketAvg, sale = DBRegionSaleAvg, safe = lower of DBMarket and DBHistorical
    maxDays = 0,            -- skip deals that take longer than this many days to resell (0 = off)
    resell = "fast",        -- "fast" = just under the next seller (needs a price jump); "patient" = normal price over days
    maxPct = 90,            -- only listings below this % of the value
    salesFilter = "sold",   -- "sold" = daily sold, "chance" = sell chance
    minSold = 20,           -- units sold per day (region)
    minChance = 20,         -- % sell chance (region)
    maxQty = 300,           -- most units to buy of one item
    gapPct = 20,            -- price gap after the cheap group, in %
    minRoi = 25,
    minQty = 1,             -- set 2+ to skip single bait listings
    minQuality = 1,         -- 0 poor, 1 common, 2 uncommon, 3 rare, 4 epic
    minProfit = 500,        -- 5s
    maxSpend = 5000000,     -- 500g per deal
    tolerance = 5,          -- listings within this % of the cheapest count as one price group
    fastFirst = true,       -- scan the fastest sellers first
    autoRescan = false,
  },
  -- the item sniper (recipes, gear, other single auctions): below X % of the value, no gap rule
  items = {
    maxDays = 0,
    group = "recipes",
    maxPct = 50,
    salesFilter = "sold",
    minSold = 0,
    minChance = 0,
    maxQty = 3,             -- recipes: buy one or a few, not 20
    minRoi = 25,
    minQuality = 1,
    minProfit = 2000,       -- 20s
    maxSpend = 5000000,
    fastFirst = true,
    autoRescan = false,
  },
  -- the vendor sniper: listings below what a vendor pays
  vendor = {
    group = "everything",
    marginPct = 5,          -- at least this % below the vendor price
    minProfit = 100,        -- 1s
    maxSpend = 2000000,     -- 200g per deal
    maxPct = 95,            -- unused by the vendor rules; kept so shared code has a value
    minQuality = 0,
    fastFirst = true,
    autoRescan = false,
  },
  -- the disenchant sniper: gear listed under what it disenchants into
  disenchant = {
    group = "gear",
    marginPct = 10,         -- at least this % below the disenchant value (materials after the 5% AH cut)
    minProfit = 1000,       -- 10s
    maxSpend = 500000,      -- 50g per deal
    maxPct = 95,            -- unused by the disenchant rules; kept so shared code has a value
    minQuality = 2,
    onlySkill = true,       -- only items your Enchanting skill can disenchant
    fastFirst = true,
    autoRescan = false,
  },
  -- posting and the cancel scan. Rules per kind of item (profiles); the rest applies to every item.
  post = {
    minValue = 1000,        -- don't bother with items worth less than this (10s)
    onlyFlipped = false,    -- only post items bought with Gold Forge
    costDays = 30,          -- average cost uses purchases from this many days back
    transferMode = false,   -- at the neutral AH: list at your cost, to move items to your other faction
    movedPct = 125,         -- items moved that way: never post under this % of your cost
    profiles = {
      -- floorPct: never below this % of value; costPct: never below this % of your average cost (0 = off);
      -- normalPct: no competition; maxPct: never above; undercut in copper (0 = match the cheapest);
      -- duration 1 = 2 h, 2 = 8 h, 3 = 24 h; below: keep / floor / normal when the cheapest is under your min;
      -- baitQty/baitPct: listings this small and this far under the value are ignored as bait (0 = off)
      commodity = { floorPct = 80, costPct = 115, normalPct = 100, maxPct = 150, undercut = 0, duration = 1, below = "keep", baitQty = 5, baitPct = 50 },
      gear      = { floorPct = 80, costPct = 120, normalPct = 100, maxPct = 150, undercut = 1, duration = 2, below = "keep", baitQty = 0, baitPct = 50 },
      recipe    = { floorPct = 80, costPct = 120, normalPct = 100, maxPct = 150, undercut = 1, duration = 2, below = "keep", baitQty = 0, baitPct = 50 },
      other     = { floorPct = 80, costPct = 115, normalPct = 100, maxPct = 150, undercut = 1, duration = 2, below = "keep", baitQty = 0, baitPct = 50 },
    },
  },
  flipped = {},             -- itemID -> when we bought it with Gold Forge
  flippedNames = {},        -- item name -> true (sale mails only carry the name)
  ledger = { buys = {}, sales = {}, seen = {} },   -- purchases and sales for the Earnings page
  lists = {},               -- your own item lists, scannable by any sniper
  nextListID = 0,
  recipes = {},             -- per character: the recipes read from the profession windows
  craftOpts = { profession = "", source = "market", onlyProfitable = false },
  minimap = { angle = 215, hide = false },
  watch = {},               -- price alerts: itemID -> { price, seen, seenAt, alertedAt }
  history = {},             -- price history recorded from scans: itemID -> { {time, lowest, market}, ... }
  tracked = {},             -- items whose price history is recorded even if on no list
  historyRange = 7,
  invest = { scope = "theme:tier", minDiscount = 20, maxBuyPct = 85, minSold = 5, budget = 5000000, holdDays = 1,
             risenPct = 20, onlyBuys = false },
  -- Simple mat flips: buy under the shelf, post just under it
  mats = { scope = "top", topN = 100, shelfPct = 15, shelfMin = 20, minProfit = 10000, minRoi = 10,
           budget = 10000000, maxDays = 1, onlyFlips = false,
           buyMaxPct = 0,   -- never pay over this % of value (0 = off; not on the page any more)
           minGap = 0,      -- post price at least this % over the dearest unit bought (0 = off; not on the page)
           minUnits = 5,    -- fewer cheap units than this = probably bait
           minChance = 20,  -- region sell chance at least this % (0 = off)
           tolerance = 1,   -- prices within this % count as one when finding the shelf
           capGold = true,  -- never spend more than the gold you have
           items = {},      -- My mats: itemID -> true
           hidden = {} },   -- hidden from Most traded materials: itemID -> true
  earnings = { range = 7, onlyFlipped = false },
  -- Cross-faction: prices per auction house from your scans, shared by all your characters
  factions = { minProfit = 100, minPct = 25, minSold = 5, maxListed = 0, maxAgeH = 2, hideInflated = true, onlyFav = false },
  houses = {},              -- "Alliance" / "Horde" / "Neutral" -> itemID -> { time, lowest price, units listed }
  houseInfo = {},           -- house -> { t = last scan, who = character }
  favourites = {},          -- Cross-faction favourites: itemID -> true
  transfers = {},           -- items moved through the neutral AH: itemID -> when
  page = "commodity",
  log = {},
}

local function merge(dst, src)
  for k, v in pairs(src) do
    if type(v) == "table" then
      if type(dst[k]) ~= "table" then dst[k] = {} end
      if k ~= "log" then merge(dst[k], v) end
    elseif dst[k] == nil then
      dst[k] = v
    end
  end
end

-- ---------- events (game events and our own messages share one registry) ----------
local eventFrame = CreateFrame("Frame")
local handlers = {}
function FF:On(event, fn)
  if not handlers[event] then
    handlers[event] = {}
    if not event:find("^FF_") then eventFrame:RegisterEvent(event) end
  end
  table.insert(handlers[event], fn)
end
-- Lag meter: how long Gold Forge spends on each event, tooltip and page refresh since the last
-- /reload (see /gf perf). Measuring costs almost nothing: one clock read before and after.
local clock = debugprofilestop or function() return GetTime() * 1000 end
FF.clock = clock
local perf = {}
function FF.PerfAdd(name, ms)
  local p = perf[name]
  if not p then p = { n = 0, total = 0, max = 0 }; perf[name] = p end
  p.n, p.total = p.n + 1, p.total + ms
  if ms > p.max then p.max = ms end
end
function FF.PerfReport()
  local list = {}
  for name, p in pairs(perf) do table.insert(list, { name = name, p = p }) end
  table.sort(list, function(a, b) return a.p.total > b.p.total end)
  return list
end
function FF.PerfReset() perf = {} end

function FF:Fire(event, ...)
  local list = handlers[event]
  if not list then return end
  local t0 = clock()
  for _, fn in ipairs(list) do
    local ok, err = pcall(fn, ...)
    if not ok then FF.Log("error in " .. event .. ": " .. tostring(err)); geterrorhandler()(err) end
  end
  FF.PerfAdd(event, clock() - t0)
end
eventFrame:SetScript("OnEvent", function(_, event, ...) FF:Fire(event, ...) end)

-- ---------- helpers ----------
function FF.Print(...)
  print("|cffe9c25aGold Forge|r:", ...)
end

-- A short log kept in the saved variables, so problems can be looked at after a /reload.
function FF.Log(msg)
  if not FF.db then return end
  local log = FF.db.log
  table.insert(log, date("%H:%M:%S") .. " " .. tostring(msg))
  while #log > 300 do table.remove(log, 1) end
end

function FF.Money(copper)
  if not copper then return "|cff808080-|r" end
  copper = math.floor(copper + 0.5)
  local neg = copper < 0
  copper = math.abs(copper)
  local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
  local out
  if g > 0 then
    out = string.format("|cffffd70a%s|rg |cffc7c7cf%d|rs", BreakUpLargeNumbers and BreakUpLargeNumbers(g) or g, s)
  elseif s > 0 then
    out = string.format("|cffc7c7cf%d|rs |cffeda55f%d|rc", s, c)
  else
    out = string.format("|cffeda55f%d|rc", c)
  end
  return (neg and "-" or "") .. out
end

function FF.QualityColor(q)
  local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q or 1]
  return c and c.hex or "|cffffffff"
end

-- ---------- start-up ----------
FF:On("ADDON_LOADED", function(name)
  if name ~= ADDON then return end
  GoldForgeDB = GoldForgeDB or {}
  merge(GoldForgeDB, DEFAULTS)
  FF.db = GoldForgeDB
  FF.Log("loaded " .. FF.version .. ", TSM " .. (FF.HasTSM() and "found" or "MISSING"))
  FF:Fire("FF_READY")
end)

FF:On("PLAYER_LOGIN", function()
  if not FF.HasTSM() then
    FF.Print("TradeSkillMaster isn't loaded, so there are no prices. Install TSM and its desktop app.")
  end
end)

-- ---------- slash commands ----------
SLASH_GOLDFORGE1 = "/gf"
SLASH_GOLDFORGE2 = "/goldforge"
SLASH_GOLDFORGE3 = "/ff"   -- the old Flip Finder command keeps working
SlashCmdList.GOLDFORGE = function(msg)
  msg = strtrim(msg or "")
  local cmd, rest = msg:match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  if cmd == "" then
    FF.UI.Toggle()
  elseif cmd == "tooltip" then
    FF.db.tooltip = not FF.db.tooltip
    FF.Print("tooltip lines " .. (FF.db.tooltip and "on" or "off"))
  elseif cmd == "debug" then
    -- /gf debug [item link]: prints and logs the raw TSM values, to check what TSM returns
    local id = rest and tonumber(rest:match("item:(%d+)") or rest)
    if not id then FF.Print("usage: /gf debug [shift-click an item]"); return end
    for _, key in ipairs(FF.SourceKeys) do
      local v = FF.Raw(key, id)
      FF.Print(key, tostring(v))
      FF.Log("debug " .. id .. " " .. key .. "=" .. tostring(v))
    end
  elseif cmd == "item" then
    -- /gf item [item link]: the item window with its price history
    local id = rest and tonumber(rest:match("item:(%d+)") or rest)
    if id then FF.History.Open(id) else FF.Print("usage: /gf item [shift-click an item]") end
  elseif cmd == "perf" then
    -- /gf perf: where Gold Forge spent its time since the last /reload; /gf perf reset starts again
    if (rest or ""):lower() == "reset" then FF.PerfReset(); FF.Print("lag meter reset."); return end
    local list = FF.PerfReport()
    if #list == 0 then FF.Print("lag meter: nothing measured yet."); return end
    FF.Print("lag meter since /reload (total ms, count, slowest ms):")
    for i = 1, math.min(10, #list) do
      local e = list[i]
      local line = string.format("%s: %.0f ms total, %d times, slowest %.1f ms", e.name, e.p.total, e.p.n, e.p.max)
      FF.Print("  " .. line)
      FF.Log("perf " .. line)
    end
  elseif cmd == "style" then
    local want = (rest or ""):lower()
    if want ~= "solid" and want ~= "glass" then want = FF.db.theme == "glass" and "solid" or "glass" end
    FF.db.theme = want
    FF.Print("window style: " .. want .. ". Type /reload to see it.")
  elseif cmd == "macros" then
    FF.Session.PrintMacros()
  elseif cmd == "next" then
    FF.Session.Next()   -- from a macro or key: one post or cancel per press
  elseif cmd == "minimap" then
    FF.MinimapButton.Toggle()
  elseif cmd == "log" then
    for i = math.max(1, #FF.db.log - 15), #FF.db.log do FF.Print(FF.db.log[i]) end
  else
    FF.Print("/gf  open or close · /gf item [item]  price history · /gf minimap  show/hide the minimap button · /gf tooltip  tooltip lines on/off · /gf debug [item]  raw TSM values · /gf log  recent log · /gf macros  ready-made macros · /gf style  solid or see-through window · /gf perf  lag meter")
  end
end
