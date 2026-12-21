-- Gold Forge: Dashboard. The big picture on one page: your gold over time (all your characters), what
-- your bags and bank are worth, last week's sales, and the best things to do right now.
-- Read-only: it only looks at your gold, bags, bank and Gold Forge's own data.
local _, FF = ...
local Dash = {}
FF.Dashboard = Dash
local DAY = 86400

local function charKey() return (UnitName("player") or "?") .. "-" .. (GetRealmName() or "?") end
local function db()
  FF.db.dash = FF.db.dash or {}
  local d = FF.db.dash
  d.gold, d.inv = d.gold or {}, d.inv or {}
  return d
end
local function dayOf(t) return date("%Y-%m-%d", t or time()) end

-- ---------- gold tracker: each character's gold, last amount of each day, 120 days ----------
function Dash.RecordGold()
  if not FF.db then return end
  local g = db().gold
  local c = g[charKey()] or { days = {} }
  g[charKey()] = c
  c.now, c.at = GetMoney(), time()
  c.days[dayOf()] = c.now
  local oldest = dayOf(time() - 120 * DAY)
  for k in pairs(c.days) do if k < oldest then c.days[k] = nil end end
end

-- total gold of all your characters for each of the last n days (a character's last known amount carries over)
function Dash.GoldDays(n)
  local out = {}
  for i = n - 1, 0, -1 do
    local day = dayOf(time() - i * DAY)
    local total, any = 0, false
    for _, c in pairs(db().gold) do
      local best
      for k in pairs(c.days or {}) do if k <= day and (not best or k > best) then best = k end end
      if best then total, any = total + c.days[best], true end
    end
    table.insert(out, { day = day, total = any and total or nil })
  end
  return out
end

-- gold change since a day: each character only against its own amount on that day, so a character
-- you started tracking this week doesn't count as income. Returns nil when no character goes back that far.
function Dash.ChangeSince(day)
  local change, any = 0, false
  for _, c in pairs(db().gold) do
    local best
    for k in pairs(c.days or {}) do if k <= day and (not best or k > best) then best = k end end
    if best then change, any = change + (c.now or 0) - c.days[best], true end
  end
  return any and change or nil
end

function Dash.GoldNow()
  local total, n = 0, 0
  for _, c in pairs(db().gold) do total, n = total + (c.now or 0), n + 1 end
  return total, n
end

-- ---------- bags and bank value (items that can be sold: not soulbound) ----------
local function bagList()
  local last = NUM_TOTAL_EQUIPPED_BAG_SLOTS or ((NUM_BAG_SLOTS or 4) + (NUM_REAGENTBAG_SLOTS or 1))
  local t = {}
  for b = 0, last do table.insert(t, b) end
  return t
end
local function bankList()
  local t, B = {}, Enum.BagIndex
  if B and B.CharacterBankTab_1 then
    -- newer clients: the character bank is a set of tabs
    for i = 1, 12 do if B["CharacterBankTab_" .. i] then table.insert(t, B["CharacterBankTab_" .. i]) end end
  elseif B and B.Bank then
    table.insert(t, B.Bank)
    for i = 1, 7 do if B["BankBag_" .. i] then table.insert(t, B["BankBag_" .. i]) end end
    if B.Reagentbank then table.insert(t, B.Reagentbank) end
  else
    table.insert(t, BANK_CONTAINER or -1)
    local first = (NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4) + 1
    for b = first, first + (NUM_BANKBAGSLOTS or 7) - 1 do table.insert(t, b) end
  end
  return t
end
local function worth(bags)
  local total, items = 0, {}
  for _, bag in ipairs(bags) do
    local ok, n = pcall(C_Container.GetContainerNumSlots, bag)
    for slot = 1, (ok and n or 0) do
      local okInfo, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
      if okInfo and info and info.itemID and not info.isBound then
        local each = FF.Value(info.itemID) or FF.Raw("vendorSell", info.itemID) or 0
        local v = each * (info.stackCount or 1)
        total = total + v
        items[info.itemID] = (items[info.itemID] or 0) + v
      end
    end
  end
  return total, items
end
local function topItems(inv)
  local merged = {}
  for id, v in pairs(inv.bagItems or {}) do merged[id] = (merged[id] or 0) + v end
  for id, v in pairs(inv.bankItems or {}) do merged[id] = (merged[id] or 0) + v end
  local list = {}
  for id, v in pairs(merged) do table.insert(list, { id = id, v = v }) end
  table.sort(list, function(a, b) return a.v > b.v end)
  local top = {}
  for i = 1, math.min(5, #list) do top[i] = list[i] end
  return top
end
local function myInv() local i = db().inv[charKey()] or {}; db().inv[charKey()] = i; return i end

function Dash.ScanBags()
  if not FF.db then return end
  local inv = myInv()
  inv.bags, inv.bagItems = worth(bagList())
  inv.top, inv.at = topItems(inv), time()
end
function Dash.ScanBank()
  if not FF.db then return end
  local inv = myInv()
  inv.bank, inv.bankItems = worth(bankList())
  inv.bankAt, inv.top = time(), topItems(inv)
end

local pendingBags = false
local function changed() FF:Fire("FF_DASH_CHANGED") end
FF:On("PLAYER_MONEY", function() Dash.RecordGold(); changed() end)
FF:On("PLAYER_ENTERING_WORLD", function()
  Dash.RecordGold()
  C_Timer.After(3, function() Dash.ScanBags(); changed() end)
end)
-- bags are priced again only while the Dashboard is on screen (it also prices them when it opens):
-- pricing every item after each loot made farming lag
FF:On("BAG_UPDATE_DELAYED", function()
  if pendingBags or not (Dash.page and Dash.page:IsVisible()) then return end
  pendingBags = true
  C_Timer.After(2, function() pendingBags = false; Dash.ScanBags(); changed() end)
end)
FF:On("BANKFRAME_OPENED", function() C_Timer.After(0.5, function() Dash.ScanBank(); changed() end) end)
FF:On("PLAYERBANKSLOTS_CHANGED", function() Dash.ScanBank(); changed() end)

-- ---------- page ----------
FF.UI.RegisterPage("dashboard", function(parent)
  local K = FF.Kit
  local COL, text, box, button = K.COL, K.text, K.box, K.flatButton
  local page = CreateFrame("Frame", nil, parent)
  page:SetAllPoints()
  local title = text(page, 18, COL.text); title:SetPoint("TOPLEFT", 20, -16); title:SetText("Dashboard")
  local sub = text(page, 11, COL.muted); sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -5)
  sub:SetText("Your gold, what your items are worth, and the best things to do right now.")

  -- four cards
  local CARDS = {
    { "Gold", "All your characters together (each counts once you've logged in on it with Gold Forge)." },
    { "This week", "How much your total gold changed in the last 7 days." },
    { "Bags and bank", "What your sellable items are worth at TSM prices. The bank is counted when you open it." },
    { "Sales, last 7 days", "Gold from auction sales in the last 7 days, read from your auction mail." },
  }
  local cardRow = CreateFrame("Frame", nil, page)
  cardRow:SetPoint("TOPLEFT", 20, -62); cardRow:SetPoint("RIGHT", -20, 0); cardRow:SetHeight(70)
  local cards = {}
  for i, c in ipairs(CARDS) do
    local f = box(cardRow, COL.card, COL.line)
    f.label = text(f, 11, COL.muted); f.label:SetPoint("TOPLEFT", 14, -10); f.label:SetText(c[1])
    f.value = text(f, 18, COL.text, nil, true); f.value:SetPoint("TOPLEFT", 14, -28)
    f.note = text(f, 10, COL.dim); f.note:SetPoint("BOTTOMLEFT", 14, 9); f.note:SetPoint("RIGHT", -10, 0); f.note:SetJustifyH("LEFT")
    K.explain(f, c[1], c[2])
    cards[i] = f
  end
  cardRow:SetScript("OnSizeChanged", function(_, w)
    local cw = (w - 30) / 4
    for i, f in ipairs(cards) do f:ClearAllPoints(); f:SetPoint("TOPLEFT", (i - 1) * (cw + 10), 0); f:SetSize(cw, 70) end
  end)

  -- bottom row: right now + most valuable items
  local bottom = CreateFrame("Frame", nil, page)
  bottom:SetPoint("BOTTOMLEFT", 20, 34); bottom:SetPoint("BOTTOMRIGHT", -20, 34); bottom:SetHeight(132)
  local now = box(bottom, COL.card, COL.line)
  local nowT = text(now, 13, COL.text); nowT:SetPoint("TOPLEFT", 14, -10); nowT:SetText("Right now")
  local top = box(bottom, COL.card, COL.line)
  local topT = text(top, 13, COL.text); topT:SetPoint("TOPLEFT", 14, -10); topT:SetText("Most valuable in your bags and bank")
  bottom:SetScript("OnSizeChanged", function(_, w)
    local cw = (w - 10) / 2
    now:ClearAllPoints(); now:SetPoint("TOPLEFT", 0, 0); now:SetSize(cw, 132)
    top:ClearAllPoints(); top:SetPoint("TOPLEFT", cw + 10, 0); top:SetSize(cw, 132)
  end)
  local function lineButton(parent, i)
    local b = CreateFrame("Button", nil, parent)
    b:SetPoint("TOPLEFT", 14, -32 - (i - 1) * 24); b:SetPoint("RIGHT", -12, 0); b:SetHeight(22)
    b.hl = b:CreateTexture(nil, "BACKGROUND"); b.hl:SetAllPoints(); b.hl:SetColorTexture(1, 1, 1, 0.04); b.hl:Hide()
    b.icon = b:CreateTexture(nil, "ARTWORK"); b.icon:SetSize(18, 18); b.icon:SetPoint("LEFT", 0, 0)
    b.left = text(b, 12, COL.text); b.left:SetPoint("LEFT", b.icon, "RIGHT", 8, 0); b.left:SetJustifyH("LEFT")
    b.right = text(b, 12, COL.text); b.right:SetPoint("RIGHT", 0, 0); b.right:SetJustifyH("RIGHT")
    b.left:SetPoint("RIGHT", b.right, "LEFT", -8, 0)
    b:SetScript("OnEnter", function(s) if s.go or s.itemID then s.hl:Show() end
      if s.itemID then GameTooltip:SetOwner(s, "ANCHOR_RIGHT"); GameTooltip:SetItemByID(s.itemID); GameTooltip:Show() end end)
    b:SetScript("OnLeave", function(s) s.hl:Hide(); GameTooltip:Hide() end)
    b:SetScript("OnClick", function(s) if s.go then FF.UI.Go(s.go) end end)
    return b
  end
  local nowLines, topLines = {}, {}
  for i = 1, 4 do nowLines[i] = lineButton(now, i) end
  for i = 1, 4 do topLines[i] = lineButton(top, i) end

  -- the selling round: buy, cancel, collect, post. The next step is gold; done steps are green.
  local round = box(page, COL.card, COL.line)
  round:SetPoint("TOPLEFT", cardRow, "BOTTOMLEFT", 0, -10); round:SetPoint("RIGHT", -20, 0); round:SetHeight(40)
  local roundT = text(round, 12, COL.text, nil, true); roundT:SetPoint("LEFT", 14, 0); roundT:SetText("Selling round")
  K.explain(roundT, "Selling round", "A good order for a selling session: buy deals, cancel what's undercut, collect the mail once, "
    .. "then post everything. Each step turns green when you've done it. New round starts again.")
  local stepBtns = {}
  local prevBtn = roundT
  for i, st in ipairs(FF.Session.STEPS) do
    local b = button(round, i .. ". " .. st.name, 118, 24, "ghost", function()
      if st.page then FF.UI.Go(st.page) else K.status("Go to a mailbox and press Collect auction mail next to it.") end
    end)
    b:SetPoint("LEFT", prevBtn, "RIGHT", i == 1 and 14 or 6, 0)
    K.explain(b, st.name, st.tip)
    b.key = st.key
    stepBtns[i] = b
    prevBtn = b
  end
  local newRound = button(round, "New round", 84, 24, "ghost", function() FF.Session.NewRound() end)
  newRound:SetPoint("LEFT", prevBtn, "RIGHT", 10, 0)
  local age = text(round, 11, COL.muted); age:SetPoint("RIGHT", -14, 0); age:SetJustifyH("RIGHT")
  K.explain(age, "TSM prices", "Gold Forge uses the TSM prices the game loaded at your last login or /reload. TSM's app keeps "
    .. "downloading new ones, so /reload about once an hour for fresh prices (yellow after 1 hour, red after 2).")

  -- gold over time chart
  local chart = box(page, COL.card, COL.line)
  chart:SetPoint("TOPLEFT", round, "BOTTOMLEFT", 0, -10); chart:SetPoint("RIGHT", -20, 0)
  chart:SetPoint("BOTTOM", bottom, "TOP", 0, 10)
  local chT = text(chart, 13, COL.text); chT:SetPoint("TOPLEFT", 14, -10); chT:SetText("Gold over time, all characters")
  local chMax = text(chart, 10, COL.dim); chMax:SetPoint("TOPRIGHT", -14, -12)
  local chEmpty = text(chart, 12, COL.dim); chEmpty:SetPoint("CENTER")
  local area = CreateFrame("Frame", nil, chart)
  area:SetPoint("TOPLEFT", 14, -34); area:SetPoint("BOTTOMRIGHT", -14, 22)
  local first = text(chart, 10, COL.dim); first:SetPoint("BOTTOMLEFT", 14, 6)
  local last = text(chart, 10, COL.dim); last:SetPoint("BOTTOMRIGHT", -14, 6)
  local DAYS = 30
  local bars = {}
  for i = 1, DAYS do
    local h = CreateFrame("Frame", nil, area)
    h.bar = h:CreateTexture(nil, "ARTWORK"); h.bar:SetColorTexture(unpack(COL.gold))
    h:EnableMouse(true)
    h:SetScript("OnEnter", function(s)
      s.bar:SetColorTexture(0.97, 0.80, 0.38)
      if s.day then
        GameTooltip:SetOwner(s, "ANCHOR_TOP"); GameTooltip:SetText(s.day, 1, 1, 1)
        GameTooltip:AddLine(s.total and FF.Money(s.total) or "no data", 1, 1, 1); GameTooltip:Show()
      end
    end)
    h:SetScript("OnLeave", function(s) s.bar:SetColorTexture(unpack(COL.gold)); GameTooltip:Hide() end)
    bars[i] = h
  end

  function page:Refresh()
    if page:GetWidth() < 10 then return end
    -- selling round and price age
    local nextStep = FF.Session.NextStep()
    for _, b in ipairs(stepBtns) do
      b:SetStyle(FF.Session.IsDone(b.key) and "done" or (b.key == nextStep and "primary" or "ghost"))
    end
    local a, col = FF.Session.PricesAgeText()
    age:SetText(a and ("Prices: " .. col .. a .. " old|r") or "")
    -- cards
    local gold, chars = Dash.GoldNow()
    cards[1].value:SetText(FF.Money(gold))
    cards[1].note:SetText(chars .. (chars == 1 and " character" or " characters"))
    local days = Dash.GoldDays(DAYS)
    local weekChange = Dash.ChangeSince(days[DAYS - 7].day)
    if weekChange then
      local d = weekChange
      cards[2].value:SetText((d < 0 and "|cffef6b61-|r" or "|cff6bd17a+|r") .. FF.Money(math.abs(d)))
      cards[2].note:SetText("since " .. days[DAYS - 7].day)
    else
      cards[2].value:SetText("-"); cards[2].note:SetText("needs a week of history")
    end
    local inv = myInv()
    cards[3].value:SetText(FF.Money((inv.bags or 0) + (inv.bank or 0)))
    cards[3].note:SetText(inv.bankAt and ("bags " .. FF.Money(inv.bags or 0) .. ", bank " .. FF.Money(inv.bank or 0))
      or "bags only: open your bank to count it")
    local sum, n = 0, 0
    for _, s in ipairs((FF.db.ledger and FF.db.ledger.sales) or {}) do
      if s.t and time() - s.t < 7 * DAY then sum, n = sum + (s.money or 0), n + 1 end
    end
    cards[4].value:SetText(FF.Money(sum)); cards[4].note:SetText(n .. (n == 1 and " sale" or " sales"))

    -- chart
    local maxV = 0
    for _, d in ipairs(days) do if d.total and d.total > maxV then maxV = d.total end end
    local w, h = area:GetWidth(), area:GetHeight()
    local bw = math.max(2, w / DAYS - 3)
    chEmpty:SetShown(maxV == 0)
    chEmpty:SetText("Your gold is recorded from now on: the chart fills in day by day.")
    chMax:SetText(maxV > 0 and ("highest " .. FF.Money(maxV)) or "")
    first:SetText(days[1].day); last:SetText("today")
    for i, b in ipairs(bars) do
      local d = days[i]
      b.day, b.total = d.day, d.total
      b:ClearAllPoints(); b:SetPoint("BOTTOMLEFT", (i - 1) * (w / DAYS), 0); b:SetSize(bw, h)
      local bh = (d.total and maxV > 0) and math.max(2, h * d.total / maxV) or 0
      b.bar:ClearAllPoints(); b.bar:SetPoint("BOTTOMLEFT"); b.bar:SetSize(bw, math.max(1, bh))
      b.bar:SetShown(bh > 0)
    end

    -- right now
    local dealN, dealP = 0, 0
    for _, mode in ipairs({ "commodity", "items", "vendor", "disenchant" }) do
      for _, d in ipairs((FF.Sniper and FF.Sniper.deals[mode]) or {}) do
        if d.state ~= "bought" then dealN, dealP = dealN + 1, dealP + (d.profit or 0) end
      end
    end
    local buys, bestBuy = 0, nil
    for _, r in ipairs((FF.Invest and FF.Invest.rows) or {}) do
      if r.verdict == "buy" then
        buys = buys + 1
        if not bestBuy or (r.profit or 0) > (bestBuy.profit or 0) then bestBuy = r end
      end
    end
    local farm
    for _, r in ipairs((FF.Farm and FF.Farm.FarmRows()) or {}) do
      if r.farm.status ~= "dead" and (r.mine or r.live) and (not farm or r.sortGph > farm.sortGph) then farm = r end
    end
    local LINES = {
      { "Interface\\Icons\\INV_Misc_Herb_07", dealN > 0 and (dealN .. " sniper deals") or "No sniper deals yet: run a scan",
        dealN > 0 and FF.Money(dealP) or "", "commodity" },
      { "Interface\\Icons\\INV_Misc_Coin_17", buys > 0 and (buys .. " items to buy in Investments") or "Investments: run a scan to find buys",
        bestBuy and (C_Item.GetItemNameByID(bestBuy.itemID) or "") or "", "invest" },
      { "Interface\\Icons\\INV_Misc_Pelt_Wolf_01", farm and ("Best farm: " .. farm.farm.name) or "Gold Guide: farm somewhere to measure your g/h",
        farm and (FF.Money(farm.mine or farm.live) .. "/h") or "", "farm" },
      { "Interface\\Icons\\INV_Letter_15", "Post what's in your bags", "", "post" },
    }
    for i, b in ipairs(nowLines) do
      local l = LINES[i]
      b.icon:SetTexture(l[1]); b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
      b.left:SetText(l[2]); b.right:SetText(l[3]); b.go = l[4]
    end
    -- most valuable items
    local list = inv.top or {}
    for i, b in ipairs(topLines) do
      local e = list[i]
      b.itemID = e and e.id or nil
      b.icon:SetTexture(e and C_Item.GetItemIconByID(e.id) or nil)
      b.left:SetText(e and (C_Item.GetItemNameByID(e.id) or ("Item " .. e.id)) or (i == 1 and "|cff6e6e73Nothing counted yet|r" or ""))
      b.right:SetText(e and FF.Money(e.v) or "")
    end
  end
  FF:On("FF_DASH_CHANGED", function() FF.Kit.refreshSoon(page, "dashboard") end)
  FF:On("FF_DEALS_CHANGED", function() FF.Kit.refreshSoon(page, "dashboard") end)
  FF:On("FF_ROUND_CHANGED", function() FF.Kit.refreshSoon(page, "dashboard") end)
  page:SetScript("OnShow", function() Dash.ScanBags(); page:Refresh() end)
  Dash.page = page
  page:SetScript("OnSizeChanged", function() if page:IsShown() then page:Refresh() end end)
  return page
end)
