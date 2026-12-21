-- Gold Forge: cross-faction prices. Every scan remembers the lowest price (and how many are listed) per
-- item at the auction house you're at: Alliance, Horde or the neutral one (Booty Bay, Gadgetzan,
-- Everlook). Gold Forge's data is shared by all characters on your account, so a scan on your Horde
-- alt and one on your Alliance main can be compared. The Cross-faction page lists items that are
-- cheaper at one house than they sell for at another, after every AH cut on the way.
-- It only reads prices; buying and posting are your clicks, as everywhere else.
local _, FF = ...
local Fx = { rows = {} }
FF.Factions = Fx

Fx.HOUSES = { "Alliance", "Horde", "Neutral" }
local KEEP = 3 * 86400        -- forget prices older than this
local CUT = { Alliance = 0.05, Horde = 0.05, Neutral = 0.15 }
local TRANSFER_CUT = 0.15      -- moving Alliance <-> Horde goes through the neutral AH: its 15% cut

local function opts() return FF.db.factions end
local function houses() FF.db.houses = FF.db.houses or {}; return FF.db.houses end
local function info() FF.db.houseInfo = FF.db.houseInfo or {}; return FF.db.houseInfo end
local function favs() FF.db.favourites = FF.db.favourites or {}; return FF.db.favourites end

-- which auction house you're at right now
function Fx.House()
  if FF.Sniper and FF.Sniper.Cut() > 0.1 then return "Neutral" end
  local f = UnitFactionGroup and UnitFactionGroup("player")
  if f == "Alliance" or f == "Horde" then return f end
  return nil
end

-- ---------- recording ----------
local dirty = false
local function record(house, itemID, price, units)
  if not (house and itemID and price and price > 0) then return end
  local h = houses()
  h[house] = h[house] or {}
  h[house][itemID] = { time(), price, units }
  dirty = true
end
local function seen()
  if not dirty then return end
  dirty = false
  local house = Fx.House()
  if house then
    info()[house] = { t = time(), who = (UnitName and UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "?") }
  end
  Fx.rows = nil
  FF:Fire("FF_FACTIONS_CHANGED")
end
FF:On("FF_PRICE_SEEN", function(itemID, price)
  local s = FF.Scan and FF.Scan.seen[itemID]
  record(Fx.House(), itemID, price, s and (s.units or s.auctions))
  seen()
end)
FF:On("FF_BROWSE_SEEN", function(results)
  local house = Fx.House()
  for _, r in ipairs(results or {}) do
    if r.itemKey and r.minPrice then record(house, r.itemKey.itemID, r.minPrice, r.totalQuantity) end
  end
  seen()
end)
-- forget old prices so the saved data stays small
FF:On("FF_READY", function()
  local cutoff = time() - KEEP
  for _, list in pairs(houses()) do
    for id, e in pairs(list) do if (e[1] or 0) < cutoff then list[id] = nil end end
  end
end)

function Fx.Price(house, itemID)
  local e = houses()[house] and houses()[house][itemID]
  if e then return e[2], e[3], e[1] end
end
function Fx.IsFavourite(id) return favs()[id] == true end
function Fx.ToggleFavourite(id) favs()[id] = (not favs()[id]) or nil; Fx.rows = nil; FF:Fire("FF_FACTIONS_CHANGED") end

-- ---------- the maths ----------
-- Buy at one house, sell at another. Per unit: what the sale brings after the selling house's cut,
-- minus the price paid, minus the neutral AH's cut when the item has to cross from Alliance to Horde
-- (post it on the neutral AH at your cost, buy it back with your alt there).
function Fx.Profit(buyHouse, buyPrice, sellHouse, sellPrice)
  local move = (buyHouse ~= "Neutral" and sellHouse ~= "Neutral" and buyHouse ~= sellHouse) and buyPrice * TRANSFER_CUT or 0
  local cost = buyPrice + move
  local profit = sellPrice * (1 - CUT[sellHouse]) - cost
  return profit, cost > 0 and profit / cost or 0, move
end

-- every item seen at two houses where buying at one and selling at the other pays, with the filters
-- applied. -> rows, and how many were hidden by each filter
function Fx.Deals()
  local o = opts()
  local h = houses()
  local now = time()
  local maxAge = (o.maxAgeH or 0) > 0 and o.maxAgeH * 3600 or math.huge
  local out, hidden = {}, { old = 0, small = 0, slow = 0, listed = 0, inflated = 0, fav = 0 }
  local best = {}
  for _, buyH in ipairs(Fx.HOUSES) do
    for id, b in pairs(h[buyH] or {}) do
      for _, sellH in ipairs(Fx.HOUSES) do
        local s = sellH ~= buyH and h[sellH] and h[sellH][id]
        if s then
          local profit, pct, move = Fx.Profit(buyH, b[2], sellH, s[2])
          if profit > 0 and (not best[id] or profit > best[id].profit) then
            best[id] = { itemID = id, buyH = buyH, buy = b[2], buyAt = b[1], sellH = sellH, sell = s[2], sellAt = s[1],
                         listed = s[3], profit = profit, pct = pct, move = move }
          end
        end
      end
    end
  end
  -- the cheap checks first; TSM is only asked about items that pass them
  for id, d in pairs(best) do
    local age = now - math.min(d.buyAt, d.sellAt)
    d.age = age
    d.fav = favs()[id] == true
    local skip
    if o.onlyFav and not d.fav then skip = "fav"
    elseif age > maxAge then skip = "old"
    elseif d.profit < (o.minProfit or 0) or d.pct * 100 < (o.minPct or 0) then skip = "small"
    elseif (o.maxListed or 0) > 0 and (d.listed or 0) > o.maxListed then skip = "listed"
    else
      d.soldPerDay = FF.Stats(id).soldPerDay
      d.value = FF.Value(id)
      d.rec = d.soldPerDay and math.max(1, math.floor(d.soldPerDay)) or nil   -- at most a day of region sales
      if (o.minSold or 0) > 0 and (d.soldPerDay or 0) < o.minSold then skip = "slow"
      elseif o.hideInflated and d.value and d.sell > 2 * d.value then skip = "inflated" end
    end
    if skip then
      hidden[skip] = hidden[skip] + 1
    else
      d.name = C_Item.GetItemNameByID(id) or ("Item " .. id)
      d.quality = select(3, C_Item.GetItemInfo(id))
      table.insert(out, d)
    end
  end
  table.sort(out, function(a, b)
    if a.fav ~= b.fav then return a.fav end
    return a.profit * (a.rec or 1) > b.profit * (b.rec or 1)
  end)
  return out, hidden
end

-- ---------- export / import ----------
-- TSM: a list of item strings its group import takes. Auctionator: a shopping list (name, then exact
-- searches). Gold Forge: "GF:" and item IDs, to import as a Gold Forge list on another character.
function Fx.Export(rows)
  local tsm, auc, gf = {}, { "Gold Forge" }, {}
  for _, d in ipairs(rows) do
    table.insert(tsm, "i:" .. d.itemID)
    table.insert(auc, '"' .. (d.name or C_Item.GetItemNameByID(d.itemID) or ("Item " .. d.itemID)) .. '"')
    table.insert(gf, tostring(d.itemID))
  end
  return table.concat(tsm, ","), table.concat(auc, "^"), "GF:" .. table.concat(gf, ",")
end
-- "GF:1,2,3" or "i:1,i:2" -> a new Gold Forge list. -> the list, or nil and why
function Fx.Import(s)
  s = strtrim(s or "")
  local ids, seenIds = {}, {}
  local body = s:match("^GF:(.*)$")
  if body then
    for n in body:gmatch("%d+") do
      local id = tonumber(n)
      if not seenIds[id] then seenIds[id] = true; table.insert(ids, id) end
    end
  else
    for n in s:gmatch("i:(%d+)") do
      local id = tonumber(n)
      if not seenIds[id] then seenIds[id] = true; table.insert(ids, id) end
    end
  end
  if #ids == 0 then return nil, "Paste a Gold Forge (GF:...) or TSM (i:...,i:...) string first." end
  local l = FF.Lists.Create("Imported (" .. #ids .. ")")
  for _, id in ipairs(ids) do FF.Lists.Add(l.id, id) end
  FF.Log(string.format("factions: imported %d items into list %s", #ids, l.name))
  return l
end

-- ---------- page ----------
FF.UI.RegisterPage("factions", function(parent)
  local K = FF.Kit
  local COL, text, box, button = K.COL, K.text, K.box, K.flatButton
  local page = CreateFrame("Frame", nil, parent)
  page:SetAllPoints()
  local title = text(page, 18, COL.text); title:SetPoint("TOPLEFT", 20, -16); title:SetText("Cross-faction")
  local sub = text(page, 11, COL.muted); sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -5)
  sub:SetText("Your scans on each auction house, compared after every AH cut.")
  local where = text(page, 11, COL.muted); where:SetPoint("TOPRIGHT", -20, -22); where:SetJustifyH("RIGHT")

  -- settings
  local set = box(page, COL.card, COL.line)
  set:SetPoint("TOPLEFT", 20, -62); set:SetPoint("RIGHT", -20, 0); set:SetHeight(66)
  local FIELDS = {
    { "Min profit/unit (s)", "minProfit", 100, "Profit per unit after every cut on the way." },
    { "Min profit %", "minPct", nil, "Profit as a % of what you pay (and the neutral AH's cut for moving it). Aim for 25%." },
    { "Min sold/day", "minSold", nil, "Units sold per day in the region (TSM). 0 = off." },
    { "Max listed", "maxListed", nil, "Hide items with more than this many listed where you'd sell (from your scan). 0 = off." },
    { "Max data age (h)", "maxAgeH", nil, "Hide prices older than this many hours. Scan both sides again to refresh. 0 = off." },
  }
  local fields = {}
  for i, f in ipairs(FIELDS) do
    local nf = K.numberField(set, f[1], opts, f[2], f[3], f[4])
    nf:SetWidth(116); nf.eb:SetWidth(104)
    nf:SetPoint("TOPLEFT", 14 + (i - 1) * 122, -8)
    fields[i] = nf
  end
  local infl = K.checkbox(set, "Hide over 2x value", function() return opts().hideInflated end, function(v) opts().hideInflated = v; Fx.rows = nil; page:Refresh() end)
  infl:SetPoint("TOPLEFT", 14 + 5 * 122 + 6, -12)
  K.explain(infl, "Hide over 2x value", "Hide items whose sell price is more than twice their value: usually one overpriced listing, not a real price.")
  local fav = K.checkbox(set, "Only favourites", function() return opts().onlyFav end, function(v) opts().onlyFav = v; Fx.rows = nil; page:Refresh() end)
  fav:SetPoint("TOPLEFT", 14 + 5 * 122 + 6, -38)

  -- actions: export what's shown, import a string as a list
  local exportBox = box(page, { 0.03, 0.03, 0.03, 0.97 }, COL.line2)
  local imp = K.input(page, 260, "Paste a GF:... or i:... string")
  local impBtn = button(page, "Import as list", 110, 26, "ghost", function()
    local l, why = Fx.Import(imp:GetText())
    if l then K.status("Made the list \"" .. l.name .. "\" (Lists page): any sniper can scan it."); imp:SetText("") else K.status(why) end
  end)
  local expBtn = button(page, "Export shown", 110, 26, "primary", function() exportBox:SetShown(not exportBox:IsShown()); page:Refresh() end)
  expBtn:SetPoint("TOPLEFT", 20, -140)
  imp:SetPoint("LEFT", expBtn, "RIGHT", 16, 0)
  impBtn:SetPoint("LEFT", imp, "RIGHT", 6, 0)
  local hiddenNote = text(page, 10, COL.dim); hiddenNote:SetPoint("LEFT", impBtn, "RIGHT", 14, 0); hiddenNote:SetPoint("RIGHT", -20, 0)
  hiddenNote:SetJustifyH("LEFT")

  exportBox:SetPoint("TOPLEFT", 20, -172); exportBox:SetPoint("RIGHT", -20, 0); exportBox:SetHeight(104)
  exportBox:SetFrameLevel(page:GetFrameLevel() + 20)
  exportBox:Hide()
  local outs = {}
  for i, lab in ipairs({ "TSM (group import)", "Auctionator (shopping list import)", "Gold Forge (Import as list on another character)" }) do
    local l = text(exportBox, 10, COL.muted); l:SetPoint("TOPLEFT", 14, -8 - (i - 1) * 32); l:SetText(lab)
    local eb = K.input(exportBox, 400, "")
    eb:SetPoint("TOPLEFT", 14, -20 - (i - 1) * 32); eb:SetPoint("RIGHT", -100, 0); eb:SetHeight(18)
    eb:SetMaxLetters(0)
    eb:HookScript("OnEditFocusGained", function(s) s:HighlightText() end)
    outs[i] = eb
  end
  local close = button(exportBox, "Close", 70, 24, "ghost", function() exportBox:Hide() end)
  close:SetPoint("TOPRIGHT", -14, -10)
  local hint = text(exportBox, 10, COL.dim); hint:SetPoint("BOTTOMRIGHT", -14, 8); hint:SetText("Click a box, Ctrl+A, Ctrl+C")

  -- table
  local list = box(page, COL.card, COL.line)
  list:SetPoint("TOPLEFT", 20, -176); list:SetPoint("BOTTOMRIGHT", -20, 34)
  local COLS = {
    { "", 26 }, { "Item", 0, "LEFT" },
    { "Buy at", 64, "LEFT", "Where it's cheapest: Alliance, Horde or Neutral (Booty Bay, Gadgetzan, Everlook)." },
    { "Price", 70, nil, "The lowest price there at your last scan." },
    { "Sell at", 64, "LEFT", "Where it sells for more." },
    { "Price", 70, nil, "The lowest price there at your last scan: you'd post just under it." },
    { "Profit", 70, nil, "Per unit, after the selling house's cut (5%, neutral 15%) and, for Alliance <-> Horde, the neutral AH's 15% for moving it." },
    { "%", 42, nil, "Profit as a % of what you pay (including moving it)." },
    { "Sold/day", 60, nil, "Units sold per day in the region (TSM)." },
    { "Listed", 54, nil, "Units listed where you'd sell, at your last scan." },
    { "Rec. qty", 56, nil, "How many to move: at most one day of region sales." },
    { "Age", 46, nil, "How old the older of the two prices is." },
  }
  local heads = {}
  for i, c in ipairs(COLS) do
    local h = text(list, 11, COL.muted, nil, true); h:SetJustifyH(c[3] or "RIGHT"); h:SetText(c[1])
    if c[4] then K.explain(h, c[1], c[4]) end
    heads[i] = h
  end
  local scroll = CreateFrame("ScrollFrame", nil, list)
  scroll:SetPoint("TOPLEFT", 1, -30); scroll:SetPoint("BOTTOMRIGHT", -1, 4)
  local content = CreateFrame("Frame", nil, scroll); content:SetSize(1, 1)
  scroll:SetScript("OnSizeChanged", function(s, w) content:SetWidth(w) end)
  K.scrollbar(scroll, content)
  scroll:SetScrollChild(content); scroll:EnableMouseWheel(true)
  scroll:SetScript("OnMouseWheel", function(s, delta)
    local max = math.max(0, content:GetHeight() - s:GetHeight())
    s:SetVerticalScroll(math.min(max, math.max(0, s:GetVerticalScroll() - delta * K.ROW_H * 2)))
  end)
  local empty = text(list, 12, COL.dim); empty:SetPoint("CENTER"); empty:SetWidth(600); empty:SetWordWrap(true)
  local rows = {}
  local function widths()
    local fixed = 0
    for i, c in ipairs(COLS) do if i ~= 2 then fixed = fixed + c[2] end end
    local w = {}
    for i, c in ipairs(COLS) do w[i] = i == 2 and math.max(120, list:GetWidth() - 28 - fixed) or c[2] end
    return w
  end
  local function row(i)
    if rows[i] then return rows[i] end
    local r = CreateFrame("Button", nil, content)
    r:SetHeight(K.ROW_H); r:SetPoint("TOPLEFT", 0, -(i - 1) * K.ROW_H); r:SetPoint("RIGHT", content, "RIGHT")
    r.star = button(r, "*", 22, 20, "ghost", function() if r.data then Fx.ToggleFavourite(r.data.itemID) end end)
    r.star:SetPoint("LEFT", 14, 0)
    K.explain(r.star, "Favourite", "Favourites stay at the top. 'Only favourites' shows just these.")
    r.cells = {}
    for c = 2, #COLS do
      r.cells[c] = text(r, 12, c == 7 and COL.green or COL.text, nil, c == 7)
      r.cells[c]:SetJustifyH(COLS[c][3] or "RIGHT")
    end
    r:SetScript("OnEnter", function(s)
      local d = s.data
      if not d then return end
      GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
      GameTooltip:SetItemByID(d.itemID)
      GameTooltip:AddLine(" ")
      GameTooltip:AddLine(string.format("Buy at the %s AH for %s, sell at the %s AH for %s.", d.buyH, FF.Money(d.buy), d.sellH, FF.Money(d.sell)), 0.95, 0.72, 0.11, true)
      if d.move > 0 then
        GameTooltip:AddLine(string.format("Moving it: post it on the neutral AH at what you paid and buy it back with your %s character there. "
          .. "The neutral AH keeps 15%% (%s a unit); Post's Transfer mode does the pricing.", d.sellH, FF.Money(d.move)), 0.8, 0.8, 0.8, true)
      end
      GameTooltip:Show()
    end)
    r:SetScript("OnLeave", GameTooltip_Hide)
    rows[i] = r
    return r
  end
  local function ageText(sec)
    local m = math.floor(sec / 60)
    if m < 60 then return m .. "m" end
    return math.floor(m / 60) .. "h"
  end

  function page:Refresh()
    for _, f in ipairs(fields) do f.Refresh() end
    infl:Refresh(); fav:Refresh()
    -- where your data comes from
    local parts = {}
    for _, hname in ipairs(Fx.HOUSES) do
      local i = info()[hname]
      table.insert(parts, hname .. ": " .. (i and (ageText(time() - i.t) .. " ago") or "|cff6e6e73not scanned|r"))
    end
    where:SetText(table.concat(parts, "   "))
    local data, hidden = Fx.Deals()
    Fx.rows = data
    local h = {}
    for k, label in pairs({ old = "too old", small = "under your profit", slow = "slow sellers", listed = "too many listed",
                           inflated = "over 2x value", fav = "not favourites" }) do
      if hidden[k] > 0 then table.insert(h, hidden[k] .. " " .. label) end
    end
    table.sort(h)
    hiddenNote:SetText(#h > 0 and ("Hidden: " .. table.concat(h, ", ")) or "")
    -- export strings for what's shown
    local tsm, auc, gf = Fx.Export(data)
    outs[1]:SetText(tsm); outs[2]:SetText(auc); outs[3]:SetText(gf)
    for _, eb in ipairs(outs) do eb:SetCursorPosition(0) end
    -- columns
    local w = widths()
    local x = 14
    for c, hd in ipairs(heads) do
      hd:ClearAllPoints(); hd:SetPoint("TOPLEFT", x, -12); hd:SetWidth(w[c] - 6)
      x = x + w[c]
    end
    for i, d in ipairs(data) do
      local r = row(i)
      r.data = d
      local cx = 14 + w[1]
      for c = 2, #COLS do r.cells[c]:ClearAllPoints(); r.cells[c]:SetPoint("LEFT", cx, 0); r.cells[c]:SetWidth(w[c] - 6); cx = cx + w[c] end
      r.star:SetStyle(d.fav and "primary" or "ghost")
      r.cells[2]:SetText(FF.QualityColor(d.quality) .. (d.name or "?") .. "|r")
      r.cells[3]:SetText(d.buyH); r.cells[4]:SetText(FF.Money(d.buy))
      r.cells[5]:SetText(d.sellH); r.cells[6]:SetText(FF.Money(d.sell))
      r.cells[7]:SetText(FF.Money(d.profit))
      r.cells[8]:SetText(string.format("%d%%", d.pct * 100 + 0.5))
      r.cells[9]:SetText(d.soldPerDay and string.format("%.0f", d.soldPerDay) or "-")
      r.cells[10]:SetText(d.listed and tostring(d.listed) or "-")
      r.cells[11]:SetText(d.rec and tostring(d.rec) or "-")
      r.cells[12]:SetText(ageText(d.age))
      r:Show()
    end
    for i = #data + 1, #rows do rows[i]:Hide(); rows[i].data = nil end
    content:SetHeight(math.max(1, #data * K.ROW_H))
    empty:SetShown(#data == 0)
    local n = 0
    for _, hname in ipairs(Fx.HOUSES) do if info()[hname] then n = n + 1 end end
    empty:SetText(n < 2 and "Scan on two auction houses first: for example a Sniper or Simple mat flips scan with your Alliance character and one with your Horde character (or at Booty Bay, Gadgetzan or Everlook). Gold Forge remembers the prices for 3 days."
      or "Nothing pays right now with these settings.")
  end
  FF:On("FF_FACTIONS_CHANGED", function() FF.Kit.refreshSoon(page, "factions") end)
  page:SetScript("OnSizeChanged", function() if page:IsShown() then page:Refresh() end end)
  return page
end)
