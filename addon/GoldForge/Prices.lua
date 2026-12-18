-- Gold Forge: prices and sales data from TradeSkillMaster's public API (TSM_API).
-- TSM's desktop app keeps this data fresh; we only read it.
local _, FF = ...

local SOURCES = {
  realm      = "DBMarket",           -- market value on this auction house
  minBuyout  = "DBMinBuyout",        -- lowest buyout at TSM's last scan
  historical = "DBHistorical",       -- 60-day historical price on this auction house
  region     = "DBRegionMarketAvg",  -- market value across all Forever auction houses in the region
  sale       = "DBRegionSaleAvg",    -- average price items actually sold for (region)
  saleRate   = "DBRegionSaleRate",   -- chance that a posted auction sells (region)
  soldPerDay = "DBRegionSoldPerDay", -- units sold per day (region)
  numAuctions = "DBNumAuctions",
  vendorSell = "VendorSell",         -- what a vendor pays (TSM knows it for every item)
  vendorBuy = "VendorBuy",           -- what a vendor charges, for items vendors sell (crafting reagents)
}
FF.SourceKeys = { "realm", "minBuyout", "historical", "region", "sale", "saleRate", "soldPerDay", "numAuctions" }
FF.SourceNames = { realistic = "Realistic value", realm = "Realm value", region = "Region value", sale = "Region sold value", safe = "Safe value" }

function FF.HasTSM()
  return type(TSM_API) == "table" and type(TSM_API.GetCustomPriceValue) == "function"
end

function FF.Raw(key, itemID)
  if not FF.HasTSM() or not SOURCES[key] or not itemID then return nil end
  local ok, v = pcall(TSM_API.GetCustomPriceValue, SOURCES[key], "i:" .. itemID)
  if ok and type(v) == "number" then return v end
  return nil
end

-- TSM may give the sale rate as a fraction (0.91) or per mille (910); normalise to a fraction.
local function asFraction(v)
  if not v then return nil end
  if v > 1 then v = v / 1000 end
  return v
end

FF.SALE_ROOM = 1.5   -- a realm may sell a bit dearer than the region average, but not 4x

-- Everything we know about an item, cached briefly (tooltips ask many times a second).
local cache, cacheTime = {}, 0
function FF.Stats(itemID)
  if not itemID then return {} end
  local now = GetTime()
  if now - cacheTime > 30 then cache = {}; cacheTime = now end
  local s = cache[itemID]
  if not s then
    s = {
      realm = FF.Raw("realm", itemID),
      minBuyout = FF.Raw("minBuyout", itemID),
      historical = FF.Raw("historical", itemID),
      region = FF.Raw("region", itemID),
      sale = FF.Raw("sale", itemID),
      saleRate = asFraction(FF.Raw("saleRate", itemID)),
      soldPerDay = FF.Raw("soldPerDay", itemID),
      numAuctions = FF.Raw("numAuctions", itemID),
    }
    -- safe value: the lower of the market value and the 60-day price, so a recent spike doesn't make deals look better
    s.safe = (s.realm and s.historical) and math.min(s.realm, s.historical) or s.realm
    -- realistic value: the lowest of the realm market value, the realm's 60-day price and SALE_ROOM x what
    -- it actually sells for in the region. TSM's realm market value comes from listings, so a few
    -- overpriced listings can put it at many times what anyone pays (seen: 8.72g for an item that sells
    -- for 0.02g; 1 item in 4 has a realm value over twice its region sale price).
    local low
    for _, v in ipairs({ s.realm or false, s.historical or false, s.sale and s.sale * FF.SALE_ROOM or false }) do
      if v and (not low or v < low) then low = v end
    end
    s.realistic = low
    cache[itemID] = s
  end
  return s
end

-- The value deals are measured against (the "Price source" setting), with fallbacks.
function FF.Value(itemID)
  local s = FF.Stats(itemID)
  local pick = FF.db.sniper.priceSource
  return s[pick] or s.realistic or s.realm or s.region or s.sale
end

-- The realistic value became the default price source (0.17.0). Players still on the old default
-- (realm value) move to it once; a source picked on purpose afterwards stays.
FF:On("FF_READY", function()
  if not FF.db.valueV2 then
    if FF.db.sniper.priceSource == "realm" then FF.db.sniper.priceSource = "realistic" end
    FF.db.valueV2 = true
  end
end)

-- Does the item pass the sales filter? (daily sold or sell chance, as chosen)
function FF.PassesSales(itemID, cfg)
  cfg = cfg or FF.db.sniper
  local s = FF.Stats(itemID)
  if cfg.salesFilter == "chance" then
    return (s.saleRate or 0) * 100 >= cfg.minChance
  end
  return (s.soldPerDay or 0) >= cfg.minSold
end
