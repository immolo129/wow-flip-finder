# Forever Flip Finder

Finds gold flips on the WoW: Forever auction houses (EU PvP, Horde by default).
It fetches Blizzard's auction data every hour, keeps the price history, and
shows the flips in your browser.

It can run in two ways:

- **On GitHub (recommended):** free and always on, and you can open it from any device. See below.
- **On your PC:** `start.bat`. It only collects while the PC is on.

## Get API keys (both ways)

Log in at https://develop.battle.net/access/clients, click **Create Client**,
give it any name and redirect URL `http://localhost`, then copy the
**Client ID** and **Client Secret**.

## Host it on GitHub (free, one-time setup, about 10 min)

GitHub runs the fetch every hour and publishes the page with GitHub Pages.

1. **Install Git** from https://git-scm.com/download/win (keep the default
   options), then restart VS Code.
2. **Create a GitHub account** at https://github.com if you don't have one.
3. **Publish the folder.** In VS Code open the Source Control tab (Ctrl+Shift+G)
   and click **Publish to GitHub**. Choose **public repository**, because free
   GitHub Pages only works on public repos. `.gitignore` keeps your `.env` file
   (your keys) and the databases out of it.
4. **Add your keys and a password as secrets.** On the repo's GitHub page go to **Settings →
   Secrets and variables → Actions → New repository secret** and add:
   - `BLIZZARD_CLIENT_ID`
   - `BLIZZARD_CLIENT_SECRET`
   - `SITE_PASSWORD`: the password for your page. Make it long and don't use
     it anywhere else, for example four random words like `lantern-otter-cobalt-mirror`.

   Secrets are encrypted and never visible, not even in a public repo.
   *Optional:* on the **Variables** tab, add `REGION`, `RULESET` or `FACTION`
   to change the defaults (eu, 1, horde).
5. **Turn on Pages.** Go to **Settings → Pages → Source** and pick **GitHub Actions**.
6. **First run.** Go to the **Actions** tab, enable workflows if GitHub asks,
   click **Collect auction data → Run workflow**, and wait about 2 minutes.
   Your page is at `https://<your-username>.github.io/<repo-name>/`
   (also shown under Settings → Pages).

After that it runs by itself every hour. Good to know:

- The page is locked with your password. Anyone who opens the link only sees a
  password box: the price data and the stored history are encrypted with it.
  Tick "Remember on this device" so it doesn't ask every time; the **Lock**
  button at the top forgets it again. The code itself is public, but it holds
  nothing private.
- If you change `SITE_PASSWORD`, the stored history can't be read any more and
  the job fails. Delete the **data** release (repo page → Releases) to start over.
- GitHub sometimes starts the hourly run 5–30 minutes late.
- The price history is stored as a file on a release called **data** in your
  repo. Don't delete that release, or the history starts over.
- If a fetch fails, the run gets a red ✗ in the Actions tab, GitHub emails
  you, and the page shows "last fetch failed" (hover it for the reason).
- If the repo gets no commits for 60 days, GitHub turns scheduled jobs off. The
  workflow makes an empty commit every 45 days to prevent that.

## Run it on your PC instead

Try it first with made-up data: double-click `demo.bat` and it opens
http://127.0.0.1:5000.

For real data:

1. Install Python 3.11+ from https://www.python.org/downloads/ and tick
   **"Add python.exe to PATH"** in the installer.
2. Double-click `start.bat`. The first time it opens `.env` in Notepad:
   paste the two keys, save, close, and run `start.bat` again.
3. Leave the black window open. It fetches right away and then every hour.
   The local version also has a "Fetch now" button.

## The pages

| Tab | What it finds | Risk |
|---|---|---|
| Underpriced (reset) | Listings far below the item's 7-day market price in the same house | Price can keep falling; check the chart |
| Between auction houses | Cheaper in Horde, dearer in Blackwater (or the other way) | Blackwater takes 15 % instead of 5 % (already counted) |
| Below vendor price | Listings cheaper than what a vendor pays | None, if it's still there |
| Crafting profits | Recipes whose result sells for more than its reagents cost | You need the profession and the recipe; prices can move while you craft |

**Server group** (top bar): EU PvP has 5 server groups, each with its own Alliance, Horde and Blackwater
auction house, and a character can only use its own group's houses. The site only uses your group's three
houses. *Auto* picks it from the prices your Gold Forge scans saw (after a `sync-addon.bat`), or the busiest
group until then; you can also pick one. (Before, all 15 houses were mixed, so most "between houses" flips
were routes between groups that you can't make.)

**My gold** shows your own data from the Gold Forge addon: the gold of all your characters over the last 90
days, profit for the last 7 and 30 days, earned and spent per day, profit per item you bought with Gold
Forge, recent purchases and sales, your characters and the most valuable things in your bags and bank.

- **On the GitHub site:** after playing (the game saves Gold Forge's data when you log out or `/reload`),
  double-click **`sync-addon.bat`**. The first time it asks for your website password (the one you unlock the
  site with); it checks it against your site and keeps it in the `.site-password` file on this PC only. It then
  encrypts your Gold Forge data with that password, like everything else on the site, and uploads it. The page
  shows it a few minutes later. Nothing is uploaded unencrypted.
- **On the local app** (`start.bat`): the page reads Gold Forge's data straight from the game, no sync needed.
- If you ever change the website password, delete `.site-password` and run `sync-addon.bat` again.

**Crafting profits** uses Blizzard's recipe list for WoW: Forever (fetched weekly). Each reagent is
priced at its cheapest source: the Horde or Blackwater market value, or a vendor for common vendor
reagents like vials, thread and flux. The crafted item is priced at its market value after the AH cut.
Click a recipe for the reagent breakdown.

Flips need price history. "Below vendor price" works after the first fetch,
the other two tabs after about 3 hours. Confidence goes from low to high as
history builds (24+ snapshots = high).

Units are capped at what the market normally holds, so it won't tell you to
buy 500 of something that usually has 20 listed. Once sales have been tracked
for 12 hours, units are also capped at what sells within "Days to sell"
(default 2). Click any row for its price history. The "copy" button copies
the item name for the AH search box.

**Sells/day** is an estimate: auctions that disappeared between two hourly
snapshots while they still had 2+ hours left. Cancelled auctions count as sales
too, so it reads a bit high for items that people repost a lot.

**Search** any item in the game with the box at the top: it suggests matches as you type, with the price if it's
on the auction house. Pick one (or press Enter) to open its item view. The full item list comes from
Blizzard once a week.

**More stats** (columns and the item view; click an item, then Details):

| Stat | Meaning |
|---|---|
| Sell rate | Of the units that left the auction house, the share that sold rather than expired or was cancelled. An estimate on the low side. Needs 12 h of tracking. |
| Days of supply | How long the units listed now last at the current sales pace |
| Trend 24h / 7 days | Change in market value |
| 7-day range / average | Lowest, highest and average market value over the last week |
| Region price | Median market value across every auction house of every Forever server type (PvP, Normal, RP, RP-PvP), like TSM's region values |

**How the numbers are kept honest:**

- *Bait listings* far below or above an item's typical price don't move its market value (cheap ones still show as flips).
- *Cancel-and-relist* isn't counted as a sale: if an auction vanished while a cheaper one of the same item stayed up,
  it was cancelled, not bought.
- *Crafting* prices reagents by buying from the actual listings, cheapest first. Set **Crafts** (under Filters) to how
  many you plan to make: buying for 40 crafts costs more per craft than buying for 1.
- *Exp. profit* subtracts the listing deposits you'd expect to lose relisting until it sells, using the sell rate.
  **Deposit % of vendor price** (under Filters, default 15) is an estimate; adjust it if Forever's deposits differ.
- Snapshots are dated by when Blizzard generated the data, not when it was fetched.

If Blizzard hasn't updated an auction house since the last fetch, that data is
skipped instead of being saved twice.

## Settings

In `.env` (PC) or as repository variables (GitHub):

| Setting | Default | Meaning |
|---|---|---|
| REGION | eu | eu or us |
| RULESET | 1 | 1 PvP, 2 Normal, 3 Roleplay, 15 Roleplay PvP |
| FACTION | horde | Hides houses you can't use; set alliance if you switch |
| INTERVAL_MINUTES | 60 | PC only. Blizzard only updates hourly, no point going lower |
| HOST | 127.0.0.1 | PC only. Set 0.0.0.0 to open it from your phone on the same Wi-Fi (http://<PC-IP>:5000) |

## Notes

- Blizzard hasn't documented the Forever API yet. The endpoints used are the ones
  the community confirmed after launch. If Blizzard changes them, the page
  shows "last fetch failed" with the reason when you hover it.
- About 40 % of Forever items aren't in Blizzard's item database yet. Those fall
  back to Classic data, or show as "Item 12345" until Blizzard adds them.
- On the PC, data lives in `flips.db` next to the app. Delete it to start over.

## Files

| File | What it does |
|---|---|
| `blizzard.py` | Battle.net API client |
| `collector.py` | Fetches snapshots, builds price history and sales estimates |
| `export.py` | Turns the database into the JSON files the page reads |
| `static/index.html`, `static/flips.js` | The page, and the flip maths (runs in the browser) |
| `cloud.py`, `.github/workflows/collect.yml` | The hourly GitHub job |
| `app.py` | Local web server with hourly fetch |
| `config.py`, `storage.py`, `demo.py` | Settings, database, demo data |

## In-game addon: Gold Forge

A private flipping addon for WoW: Forever, in `addon/GoldForge`. It uses **TradeSkillMaster's** price and
sales data (keep TSM and its desktop app running), so it needs no other setup.

- **Install / update:** double-click `install-addon.bat`, then `/reload` in game.
- **Settings: basic or all.** The Rules, Post and Simple mat flips pages show only the settings you change most
  (for example min profit, min ROI %, budget and max days on Simple mat flips; min % of value, min % of your cost,
  undercut, duration and "when the cheapest is under your min" on Post; max % of value, min ROI, min profit and max
  spend per sniper on Rules). Tick **Show all settings** on any of them to see every setting; the tick counts for all
  pages. Hidden settings keep their values.
- **Dashboard** (top of the menu): the gold of all your characters together (each counts once you've logged
  in on it), how much it changed this week, a 30-day gold chart, what the sellable items in your bags and bank
  are worth at TSM prices (the bank is counted when you open it), last week's auction sales, and shortcuts to
  your best sniper deals, investment buys and farm. It only reads; it never buys, posts or cancels.
  **Selling round:** a good order for a selling session: 1 buy deals, 2 cancel what's undercut, 3 collect the mail
  once, 4 post everything. Each step turns green when you've done it and the next one is gold; click a step to open
  its page. *New round* starts again.
- **Value (price source, Rules page):** what deals, posting, mat flips and the Dashboard measure against. The default
  **Realistic value** is the lowest of TSM's realm market value, the realm's 60-day price and 1.5 x the region's
  average sale price. TSM's realm market value comes from listings, so a few overpriced listings can make it many
  times what anyone pays (one item showed 8.72g but sells for 0.02g; about 1 item in 4 has a realm value over twice
  its region sale price). Realm, Safe, Region and Region sold value can still be picked.
- **Tooltips:** realistic value, realm value, lowest buyout, region value, region sold value, daily sold, sell chance,
  **trend** (realm value against its 60-day price: rising / steady / falling), how many were **listed** at your last
  scan of it (this session), **your average cost**, which **Post settings** it uses and its Post minimum, and how old
  the TSM prices are.
- **How fresh the prices are:** the game only loads TSM's prices at login or `/reload`, while TSM's app keeps
  downloading new ones. Tooltips and the Dashboard show how long ago they were loaded: yellow after 1 hour, red after
  2. `/reload` about once an hour.
- **Sniper** (opens next to the auction house, or `/gf`): pick a group (reagents & materials, consumables,
  recipes, gear, …) and press **Scan**. It finds listings below *Max % of value* that pass the sales filter
  (daily sold or sell chance), then checks each one's full price list for a **resell gap**: the cheap listings
  must be followed by a price jump of at least *Resell gap %*, or there's nothing to resell into.
  *Keep scanning* repeats the scan.
- **Fast scan** (button at the top of the window, at the auction house): reads every auction on the auction house in
  one request (the button shows the auctions arriving, then reading them), the "full scan" TSM, Auctionator and Zygor use. Blizzard allows it once every 15 minutes; the button
  counts down. For 20 minutes after it (at the same auction house), the snipers and Simple mat flips judge every item
  from it and only ask the AH live about the items that look like deals, so a scan takes a fraction of the time. It
  has no auction ids, so nothing is bought from it: buying still goes through the live check and your clicks. It also
  fills Cross-faction prices for every item.
- **Keep scanning is quicker too:** from the second round on, items whose cheapest price and amount listed are the
  same as last round, and weren't deals then, are skipped. Deals are always checked again, and *Start scan* checks
  everything.
- **Buying is always your click:** commodities are *Buy* then *Confirm* (the game shows the real total first);
  single auctions are one click to refresh, then one click per auction. Bought items go to your mailbox.
  A single auction only shows *Bought* (and goes into Earnings) once the game says "Bid accepted"; if the game
  says no ("Item not found", not enough money, ...) or doesn't answer, the row says it wasn't bought. While you buy,
  other scans wait up to 20 seconds, because the game only lets you buy from its latest search.
- **Settings:** max % of value, daily sold / sell chance, max quantity, resell gap, price tolerance, min ROI,
  min quantity (bait filter), min quality, min profit, max spend, fast sellers first.
- **Disenchant Sniper:** finds weapons and armour (green, blue, purple) listed under what they disenchant into. The
  disenchant value is the average materials (Classic disenchanting rates, the same numbers TSM uses for WoW: Forever:
  greens give mostly dust (armour) or essence (weapons) and sometimes a shard, blues a shard, purples shards or Nexus
  Crystals), each at your price source (Realistic value), minus the 5% AH cut for selling them. A deal is the
  auctions at least *Min margin %* (10%) under that value; buy them with one click per auction, disenchant them and
  sell the materials. *Only what I can disenchant* skips items that need more Enchanting than this character has
  (1 up to item level 20, then 25 more per 5 levels, 225 above 60). Expand a row to see what it disenchants into.
  Fishing poles, shirts and tabards are left out. Tooltips show an item's **disenchant value**.
  **Boosted Disenchanting** is a WoW: Forever buff (spell 1283701); Wowhead doesn't say yet what gives it or what it
  does, so values don't count it. The page shows whether it's on, and Gold Forge records every disenchant you do
  (normal and boosted apart): hover the line next to the scanner to see what yours were worth on average.
- **Simple mat flips:** press **Scan** at the auction house. It takes the materials with the most gold traded per
  day (or one of your lists) and finds each one's **floor** (cheapest listing) and **shelf** (the first price holding
  at least *Shelf % of AH* of all units listed, and at least *Shelf min units*; prices within 1% count as one).
  The plan buys the listings under the shelf and posts them again at or just under it (the Post page's
  *Undercut* for commodities: 0 means the shelf price itself). Each unit brings the post
  price x 0.95 after the 5% AH cut (x 0.85 at Blackwater); the deposit is subtracted too. Each row shows the floor, shelf, units
  on the shelf, how many to buy, the **total cost**, the post price, profit and ROI. *Flip* rows pass your
  *Min profit*, *Min ROI %*, *Budget* and *Max days* (of region sales). Buy is one click, then Confirm. Collect
  the mail and post on the **Post** page, which prices against the cheapest other listing: the shelf. A plan whose
  post price is under the Post page minimum (including *Min % of your cost*) shows as "postmin", not as a flip.
  **Safety rules** (second row of settings): *Min units* (fewer than 5 cheap units under the shelf
  are probably bait), *Min sell chance %* (20%: TSM's region sell rate; unknown isn't blocked), *Price tolerance %*
  (1%: prices this close count as one when finding the shelf) and *Budget: not more than my gold*. *Max days* takes
  fractions too: 0.25 = at most a quarter of a day's region sales.
  *Most traded materials* checks the top 100 (*Top materials*); **Most traded consumables** does the same for potions,
  elixirs, food and other consumables. Ready-made groups: **Leather & hides** (15),
  **Cloth & bolts** (12), **Herbs** (28, Peacebloom to Black Lotus), **Ore, bars & stone** (26), **Enchanting** (24 dusts,
  essences and shards) and **Elementals** (17), or **All groups** (122) in one scan. Item IDs checked against Wowhead's
  Forever database. A scan asks the AH about one item at a time, so 100+ items take a minute or two.
  **My mats** is your own list for this page. Add items with the box at the top: type a name or item ID and press
  Enter or **Add**, or click the box and shift-click an item, or drag an item onto the box or **Add**. The page then
  shows My mats with the new item (checked straight away when the AH is open). **+** on a row adds it without
  leaving the page; **x** removes an item from My mats. On *Most traded materials*, **x** hides an item you never
  want to flip; **Unhide** brings them back. Every add is written to the log (`/gf log`).
- **Post:** *Scan bags* prices everything worth selling against the competition. Then **Post next** posts one item
  per click (Blizzard requires a click per post). *Only items I flipped* limits it to things you bought with Gold Forge.
  Every item in your bags shows up: items the game won't let you list are shown as *Kept* with the reason.
  - **Settings per kind of item:** pick **Commodities**, **Gear**, **Recipes** or **Everything else** in *Settings for*;
    the fields next to it change that kind's rules. Commodities start at 2 h auctions and *Undercut 0* (the same price
    as the cheapest, which avoids 1-copper undercut wars); the others at 1 copper under. Your old settings carried over.
  - **The price:** just under (or at) the cheapest real listing, never above *Max % of value*, at *Normal %* when nobody
    else sells it, and never below your **minimum**: the higher of *Min % of value* and **Min % of your cost**
    (115% for commodities, 120% for gear and recipes; 0 turns it off). So a flip is never posted at a loss.
  - **When the cheapest is under your minimum:** *keep in bags* (no deposit wasted), *post at min*, or *post at normal*.
  - **Bait guard:** a few units listed far under the value are often bait. Listings of at most *Bait: max units*
    (5 for commodities, off for the rest) under *Bait: under % of value* (50%) are ignored when pricing, up to 3
    prices; hover a row to see what was ignored. If there is nothing but small cheap listings, they count as real.
  - **Your cost:** the average per unit of your purchases made with Gold Forge in the last *Cost: last days* (30).
    Hover a row to see it and which rule set the minimum. Manage it on **Earnings → Costs**.
- **Cancel scan:** *Scan my auctions* checks each of your auctions against the competition and lists the
  undercut ones (or says to keep it up if reposting would go under your minimum or your cost). It uses the same
  settings per kind of item as Post, bait guard included. **Cancel next** cancels one
  per click; the items go to your mailbox, ready to post again.
- **Earnings:** what you've spent on flips and earned from sales, per day (green and red bars) with a gold
  line for your running profit; 7 days / 30 days / all time, optionally only items you flipped. Purchases are
  recorded when you buy through Gold Forge; sales are read from Blizzard's "Auction successful" mails when
  you open your mailbox (read only: the addon never takes mail or money).
- **Vendor Sniper:** listings priced below what a vendor pays (by at least *Min margin %*). Buy them and sell to any
  vendor: guaranteed profit, no reselling. Uses the game's own vendor prices, so it works without TSM.
- **Earnings, By item:** for every item you flipped: units bought and sold, average cost, spent, earned and profit on
  the units that sold. Sales are matched to purchases by item name.
- **Cross-faction:** every scan (Sniper, Simple mat flips, Post, Cancel, alerts) remembers the lowest price and how many
  are listed at the auction house you're at: **Alliance**, **Horde** or **Neutral** (Booty Bay, Gadgetzan, Everlook).
  Gold Forge's data is shared by all characters on your account, so after a scan on each side the page lists items
  that are cheaper at one house than they sell for at another, with the **profit after every cut**: 5% at a faction
  AH, 15% at the neutral one, and for Alliance ↔ Horde also the neutral AH's 15% for moving it (so it needs about 21%
  more just to break even; aim for 25%). Columns: buy at / price, sell at / price, profit per unit, %, region sold per
  day, units listed where you'd sell, **Rec. qty** (at most one day of region sales) and how old the data is.
  Filters: min profit per unit, min profit %, min sold/day, max listed, max data age (2 h), hide over 2x value, only
  favourites (click **\*** on a row). Prices are kept for 3 days. Only scans on characters of this account count,
  and a price is only as fresh as your last scan there.
  - **Export shown** gives the shown items as a TSM group import string (`i:…`), an Auctionator shopping list and a
    Gold Forge string (`GF:…`). **Import as list** turns a `GF:` or TSM string into a Gold Forge list.
  - **Moving items:** on the Post page tick **Transfer mode (neutral AH)**. At the neutral auction house it lists items
    at what you paid, so your character of the other faction can buy them back there (anyone can buy them, so do it
    soon). Your purchases are shared by all your characters, so the cost goes with the item. Items moved that way
    then need **Moved: min % of cost** (125%) on the other side, because the neutral AH kept 15%. That lasts until
    you post them on a faction AH, or 14 days.
- **Earnings, Costs:** every purchase, with what it cost per unit and the item's average cost now (what Post uses).
  **Counted / Left out** switches one purchase (leave out things you bought for your own use); **Reset item** leaves
  out every purchase of that item so far, for example after its price crashed. This only changes the cost Post uses,
  not your Earnings totals.
- **Lists:** your own groups of items ("My herbs", "Recipes that sell"). Add items by clicking the box and
  shift-clicking items, dragging them onto it, or typing an item ID. Every sniper's *Scan scope* offers your lists:
  only those items are checked, so the scan is fast and has no noise.
- **Crafting:** open each profession window once and Gold Forge reads your learned recipes (per character). The
  Crafting page shows reagent cost (TSM market value or lowest buyout, or a vendor's price when cheaper), what the
  result sells for after the AH cut, profit, ROI, daily sold and sell chance. *Reagents to list* puts a recipe's
  reagents on the "Crafting reagents" list so you can snipe them cheaply.
- **Collect auction mail:** a button next to the mailbox. One click takes the gold and items from auction mail
  (sales, purchases, expired and cancelled auctions) one at a time, like Blizzard's own "Open All". It never
  touches COD mail, stops when your bags are full, and records sales for Earnings before taking them. The box
  under the button picks what to collect: all auction mail, only sales, only things you bought, only cancelled or
  only expired.
- **Next-action key:** Options → Keybindings → AddOns → Gold Forge → *Next action*. On the Post page each press posts
  the next item; on the Cancel page it cancels the next undercut auction. One action per press, like a click (you can
  also bind it to the mouse wheel: one notch = one action). Or make a macro with `/click GoldForgeNextButton`.
- **Macros:** `/gf macros` prints ready-made macros: *GF Next* (above) and *GF Auctioneer* (`/tar Auctioneer`: then
  press your *Interact with Target* key to open the auction house from a bit further away, for example from the
  mailbox).
- **Price alerts:** "tell me when Black Lotus is below 30g". Every scan checks the prices it sees; *Check now*
  and *Keep checking* (every minute while the auction house is open, stops after 30 minutes) look up just your
  alert items. An alert shows on screen, plays a sound, prints in chat and flashes the taskbar icon (at most once
  every 10 minutes per item). Alerts only notify; nothing is bought by itself.
- **Price history:** right-click a deal or crafting row, click an item on a list or alert, or `/gf item` + item:
  a window with the item's numbers and a chart of the lowest price seen and TSM's market value (24 h / 3 / 7 days).
  TSM doesn't share its history with other addons, so Gold Forge records its own from your scans, for items on
  your lists, alerts, deals and recipes: it fills in as you scan, kept for 7 days.
- **Lag meter:** `/gf perf` lists what Gold Forge spent its time on since the last `/reload` (events, tooltips,
  page redraws), slowest first; `/gf perf reset` starts again. Pages only redraw while the window is open, at
  most a few times a second.
- **Minimap button:** left-click opens or closes Gold Forge, right-click opens Price alerts, drag to move it.
  `/gf minimap` hides or shows it.
- **Deals list:** click a column header to sort (again to reverse), type in *Filter items* to narrow it down, and
  click a row to see the exact listings you'd buy and what comes after them. Columns include sell chance, days to
  resell at the current pace, and the price gap (with a small bar). *Alerts* plays a sound and flashes new deals
  (and the taskbar icon when WoW is in the background).
- **Window:** drag the bottom-right corner to resize; the size is remembered. Two looks: **solid** dark charcoal
  or **glass**, see-through black (the default): `/gf style` switches, then `/reload`. The header shows your faction,
  the region, how old the TSM prices are (green, gold after 1 hour, red after 2) and your gold.
- **Deal rows** have two lines: the item, and under it a **risk** tag (*low*, *medium* or *high*: high when it takes more
  than 3 days of region sales to resell, under 30% of auctions sell, or the resell price is under your Post minimum),
  how many and the price each. **Skip** hides a deal until `/reload` or until its price changes.
- **Post rows** have two lines too: the item with the settings it uses and your cost, and a **status** tag (*ready*,
  *kept*, *posted*, *confirm*) with the reason under it.
- **Keep scanning** keeps deals on the list between rounds; a deal only disappears when it's gone or no longer cheap.
- `/gf macros` prints the macros, `/gf next` does the next action (for macros), `/gf tooltip` turns the tooltip lines on/off, `/gf debug` + shift-click an item shows TSM's raw values,
  `/gf log` shows recent activity.
