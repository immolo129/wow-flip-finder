-- Gold Forge: the selling round, the next-action key, how old the prices are, and ready-made macros.
-- The next-action key does ONE action per key press (a key press is a hardware event, like a click):
-- on the Post page it posts the next item, on the Cancel page it cancels the next undercut auction.
local _, FF = ...
local Session = {}
FF.Session = Session

-- ---------- how old TSM's prices are ----------
-- TSM's desktop app writes new prices to disk; the game only reads them when it loads (login or /reload).
-- So the prices in use are at least as old as the last /reload.
local loadedAt
FF:On("FF_READY", function() loadedAt = time() end)
function Session.PricesAge()
  if not loadedAt then return nil end
  return time() - loadedAt
end
-- -> "12 min" and a colour: white under an hour, yellow over, red over two hours
function Session.PricesAgeText()
  local age = Session.PricesAge()
  if not age then return nil end
  local m = math.floor(age / 60)
  local txt = m < 60 and (m .. " min") or string.format("%d h %d min", m / 60, m % 60)
  local col = m >= 120 and "|cffef6b61" or (m >= 60 and "|cffe8b13a" or "|cffededed")
  return txt, col, m
end

-- ---------- the selling round ----------
-- 1 buy (Sniper / Simple mat flips), 2 cancel what's undercut, 3 collect the mail, 4 post everything.
-- Each step is marked done when you do it; "New round" starts again.
Session.STEPS = {
  { key = "buy", name = "Buy deals", page = "commodity", tip = "Scan the Sniper or Simple mat flips and buy what's worth it." },
  { key = "cancel", name = "Cancel undercut", page = "cancel", tip = "Cancel scan: cancel your auctions that were undercut (they go to your mailbox)." },
  { key = "mail", name = "Collect mail", page = nil, tip = "At a mailbox: Collect auction mail takes your purchases and cancelled items." },
  { key = "post", name = "Post", page = "post", tip = "Post page: Scan bags, then Post next once per item." },
}
local done = {}
function Session.Mark(step)
  if not done[step] then done[step] = true; FF:Fire("FF_ROUND_CHANGED") end
end
function Session.IsDone(step) return done[step] == true end
function Session.NewRound() done = {}; FF:Fire("FF_ROUND_CHANGED") end
function Session.NextStep()
  for _, s in ipairs(Session.STEPS) do if not done[s.key] then return s.key end end
end
FF:On("FF_SESSION_CHANGED", function() Session.Mark("buy") end)          -- something was bought
FF:On("FF_SNIPER_PROGRESS", function(_, p) if p and p.state == "Done" then Session.Mark("buy") end end)   -- a sniper scan finished
FF:On("FF_MATS_CHANGED", function() if FF.Mats and FF.Mats.state == "Done" then Session.Mark("buy") end end)
FF:On("FF_CANCEL_CHANGED", function() if FF.Cancel and FF.Cancel.state == "Done" then Session.Mark("cancel") end end)
FF:On("FF_MAIL_CHANGED", function() if FF.Mail and FF.Mail.collected then Session.Mark("mail") end end)
FF:On("AUCTION_HOUSE_AUCTION_CREATED", function() Session.Mark("post") end)

-- ---------- the next-action key ----------
BINDING_HEADER_GOLDFORGE = "Gold Forge"
_G["BINDING_NAME_CLICK GoldForgeNextButton:LeftButton"] = "Next action (Post next / Cancel next)"
local lastAt = 0
function Session.Next()
  -- a key press can arrive as key-down and key-up: one action per press
  local now = GetTime()
  if now - lastAt < 0.3 then return end
  lastAt = now
  local page = FF.UI.OpenPage and FF.UI.OpenPage()
  if page == "post" then
    local r = FF.Post.NextRow()
    if r then FF.Post.Do(r) else FF.Kit.status("Nothing to post: press Scan bags first.") end
  elseif page == "cancel" then
    local r = FF.Cancel.NextRow()
    if r then FF.Cancel.Do(r) else FF.Kit.status("Nothing to cancel: press Scan my auctions first.") end
  else
    FF.Print("the next-action key works on the Post and Cancel pages: open one of them first.")
  end
end
local nextBtn = CreateFrame("Button", "GoldForgeNextButton", UIParent)
nextBtn:RegisterForClicks("AnyUp", "AnyDown")
nextBtn:SetScript("OnClick", function() Session.Next() end)

-- ---------- ready-made macros ----------
Session.MACROS = {
  { name = "GF Next", body = "/click GoldForgeNextButton",
    how = "Posts the next item on the Post page, or cancels the next undercut auction on the Cancel page. One action per press. Or bind a key to it: Options > Keybindings > AddOns > Gold Forge." },
  { name = "GF Auctioneer", body = "/tar Auctioneer",
    how = "Targets the nearest auctioneer. Then press your 'Interact with Target' key (Options > Keybindings > Targeting) to open the auction house without walking to it, if you're close enough." },
}
function Session.PrintMacros()
  FF.Print("macros (Esc > Macros > New, paste the line):")
  for _, m in ipairs(Session.MACROS) do
    FF.Print("|cffe9c25a" .. m.name .. "|r:  " .. m.body)
    FF.Print("   " .. m.how)
  end
end
