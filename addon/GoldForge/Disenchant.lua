-- Gold Forge: disenchanting. What a weapon or armour piece disenchants into on average, what that is
-- worth (the materials at your price source, after the 5% AH cut when you sell them), the Enchanting
-- skill it needs, and a record of your own disenchants (with and without the Boosted Disenchanting buff).
-- The Disenchant Sniper (Sniper.lua, mode "disenchant") buys listings under that value; every purchase is
-- your click, and disenchanting itself is the game's own spell, cast by you.
local _, FF = ...
local DE = {}
FF.Disenchant = DE

DE.SPELL = 13262            -- Disenchant
DE.BOOST_SPELL = 1283701    -- "Boosted Disenchanting" (a WoW: Forever buff; what gives it isn't on Wowhead yet)
local AH_CUT = 0.05

-- the materials
DE.MATS = {
  strange = 10940, soul = 11083, vision = 11137, dream = 11176, illusion = 16204,
  lMagic = 10938, gMagic = 10939, lAstral = 10998, gAstral = 11082, lMystic = 11134, gMystic = 11135,
  lNether = 11174, gNether = 11175, lEternal = 16202, gEternal = 16203,
  sGlimmer = 10978, lGlimmer = 11084, sGlow = 11138, lGlow = 11139, sRadiant = 11177, lRadiant = 11178,
  sBrilliant = 14343, lBrilliant = 14344, nexus = 20725,
}
local M = DE.MATS

-- Expected materials per disenchant: { kind, quality, min item level, max item level, { material, average amount }, ... }.
-- kind "armor", "weapon" or "both". The average amount = the chance of that material x the average stack.
-- Classic disenchanting results, the same numbers TSM uses for WoW: Forever.
local YIELDS = {
  -- uncommon (green) armour: mostly dust
  { "armor", 2, 5, 15, { M.strange, 1.2 }, { M.lMagic, 0.3 } },
  { "armor", 2, 16, 20, { M.strange, 1.85 }, { M.gMagic, 0.3 }, { M.sGlimmer, 0.05 } },
  { "armor", 2, 21, 25, { M.strange, 3.75 }, { M.lAstral, 0.22 }, { M.sGlimmer, 0.1 } },
  { "armor", 2, 26, 30, { M.soul, 1.1 }, { M.gAstral, 0.3 }, { M.lGlimmer, 0.05 } },
  { "armor", 2, 31, 35, { M.soul, 2.55 }, { M.lMystic, 0.3 }, { M.sGlow, 0.05 } },
  { "armor", 2, 36, 40, { M.vision, 1.1 }, { M.gMystic, 0.3 }, { M.lGlow, 0.05 } },
  { "armor", 2, 41, 45, { M.vision, 2.55 }, { M.lNether, 0.3 }, { M.sRadiant, 0.05 } },
  { "armor", 2, 46, 50, { M.dream, 1.1 }, { M.gNether, 0.3 }, { M.lRadiant, 0.05 } },
  { "armor", 2, 51, 55, { M.dream, 2.55 }, { M.lEternal, 0.3 }, { M.sBrilliant, 0.05 } },
  { "armor", 2, 56, 60, { M.illusion, 1.1 }, { M.gEternal, 0.3 }, { M.lBrilliant, 0.05 } },
  { "armor", 2, 61, 99, { M.illusion, 2.55 }, { M.gEternal, 0.5 }, { M.lBrilliant, 0.05 } },
  -- uncommon (green) weapons: mostly essence
  { "weapon", 2, 5, 15, { M.strange, 0.3 }, { M.lMagic, 1.2 } },
  { "weapon", 2, 16, 20, { M.strange, 0.5 }, { M.gMagic, 1.1 }, { M.sGlimmer, 0.05 } },
  { "weapon", 2, 21, 25, { M.strange, 0.75 }, { M.gMagic, 1.1 }, { M.sGlimmer, 0.1 } },
  { "weapon", 2, 26, 30, { M.soul, 0.3 }, { M.gMagic, 1.1 }, { M.lGlimmer, 0.05 } },
  { "weapon", 2, 31, 35, { M.soul, 0.7 }, { M.lMystic, 1.1 }, { M.sGlow, 0.05 } },
  { "weapon", 2, 36, 40, { M.vision, 0.3 }, { M.gMystic, 1.1 }, { M.lGlow, 0.05 } },
  { "weapon", 2, 41, 45, { M.vision, 0.7 }, { M.lNether, 1.1 }, { M.sRadiant, 0.05 } },
  { "weapon", 2, 46, 50, { M.dream, 0.3 }, { M.gNether, 1.1 }, { M.lRadiant, 0.05 } },
  { "weapon", 2, 51, 55, { M.dream, 0.7 }, { M.lEternal, 1.1 }, { M.sBrilliant, 0.05 } },
  { "weapon", 2, 56, 60, { M.illusion, 0.3 }, { M.gEternal, 1.1 }, { M.lBrilliant, 0.05 } },
  { "weapon", 2, 61, 99, { M.illusion, 0.7 }, { M.gEternal, 1.85 }, { M.lBrilliant, 0.05 } },
  -- rare (blue): a shard, or dust and essence at the lowest levels
  { "armor", 3, 5, 15, { M.strange, 2.0 }, { M.lMagic, 0.5 } },
  { "armor", 3, 16, 19, { M.strange, 2.625 }, { M.gMagic, 0.5 }, { M.sGlimmer, 0.05 } },
  { "weapon", 3, 16, 19, { M.strange, 0.7 }, { M.gMagic, 1.875 }, { M.sGlimmer, 0.05 } },
  { "both", 3, 20, 25, { M.sGlimmer, 1 } },
  { "both", 3, 26, 30, { M.lGlimmer, 1 } },
  { "both", 3, 31, 35, { M.sGlow, 1 } },
  { "both", 3, 36, 40, { M.lGlow, 1 } },
  { "both", 3, 41, 45, { M.sRadiant, 1 } },
  { "both", 3, 46, 50, { M.lRadiant, 1 } },
  { "both", 3, 51, 55, { M.sBrilliant, 1 } },
  { "both", 3, 56, 60, { M.lBrilliant, 0.995 }, { M.nexus, 0.005 } },
  { "both", 3, 61, 99, { M.lBrilliant, 0.99 }, { M.nexus, 0.01 } },
  -- epic (purple): several shards, or Nexus Crystals
  { "both", 4, 40, 45, { M.sRadiant, 3 } },
  { "both", 4, 46, 50, { M.lRadiant, 3 } },
  { "both", 4, 51, 55, { M.sBrilliant, 3 } },
  { "both", 4, 56, 60, { M.nexus, 1 } },
  { "both", 4, 61, 99, { M.nexus, 1.666 } },
}
DE.YIELDS = YIELDS

-- Enchanting skill needed, by item level (Classic rules)
local SKILL = { { 20, 1 }, { 25, 25 }, { 30, 50 }, { 35, 75 }, { 40, 100 }, { 45, 125 }, { 50, 150 }, { 55, 175 }, { 60, 200 } }
function DE.SkillNeeded(ilvl)
  for _, s in ipairs(SKILL) do if ilvl <= s[1] then return s[2] end end
  return 225
end

local CLASS_WEAPON = Enum.ItemClass and Enum.ItemClass.Weapon or 2
local CLASS_ARMOR = Enum.ItemClass and Enum.ItemClass.Armor or 4
local FISHING_POLE = 20           -- weapon subclass: can't be disenchanted
local NO_DE_SLOTS = { INVTYPE_BODY = true, INVTYPE_TABARD = true }   -- shirts and tabards

-- "armor" / "weapon", or nil when it can't be disenchanted
function DE.Kind(itemID)
  local _, _, _, equipLoc, _, classID, subClassID = C_Item.GetItemInfoInstant(itemID)
  if classID == CLASS_WEAPON then return subClassID ~= FISHING_POLE and "weapon" or nil end
  if classID == CLASS_ARMOR then return not NO_DE_SLOTS[equipLoc or ""] and "armor" or nil end
  return nil
end

-- the expected materials for one item -> list of { id, avg } or nil
function DE.Yield(kind, quality, ilvl)
  if not (kind and quality and ilvl) then return nil end
  for _, y in ipairs(YIELDS) do
    if (y[1] == kind or y[1] == "both") and y[2] == quality and ilvl >= y[3] and ilvl <= y[4] then
      local out = {}
      for i = 5, #y do out[#out + 1] = { id = y[i][1], avg = y[i][2] } end
      return out
    end
  end
  return nil
end

-- What disenchanting it is worth. quality and item level can be passed in (an auction's item key
-- knows them); otherwise they come from the item data.
-- -> { gross, net (after the AH cut on the materials), parts = { {id, avg, value} }, skill, kind } or nil and why
function DE.Value(itemID, ilvl, quality)
  local kind = DE.Kind(itemID)
  if not kind then return nil, "not a weapon or armour piece that can be disenchanted" end
  local _, _, q, level = C_Item.GetItemInfo(itemID)
  quality = quality or q
  ilvl = (ilvl and ilvl > 0) and ilvl or level
  if not (quality and ilvl) then
    if C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(itemID) end
    return nil, "item data not loaded yet"
  end
  if quality < 2 or quality > 4 then return nil, "only green, blue and purple items disenchant" end
  local yield = DE.Yield(kind, quality, ilvl)
  if not yield then return nil, "no disenchant results known for this item level" end
  local gross, parts = 0, {}
  for _, y in ipairs(yield) do
    local v = FF.Value(y.id)
    if not v then return nil, "no price for " .. (C_Item.GetItemNameByID(y.id) or ("item " .. y.id)) end
    gross = gross + y.avg * v
    parts[#parts + 1] = { id = y.id, avg = y.avg, value = v }
  end
  return { gross = gross, net = gross * (1 - AH_CUT), parts = parts, skill = DE.SkillNeeded(ilvl), kind = kind, ilvl = ilvl, quality = quality }
end

-- "1.1 x Vision Dust, 0.3 x Greater Mystic Essence, 0.05 x Large Glowing Shard"
function DE.PartsText(parts)
  local out = {}
  for _, p in ipairs(parts or {}) do
    local name = C_Item.GetItemNameByID(p.id) or ("item " .. p.id)
    out[#out + 1] = string.format("%s x %s", (p.avg == math.floor(p.avg)) and tostring(p.avg) or string.format("%.2f", p.avg):gsub("0$", ""), name)
  end
  return table.concat(out, ", ")
end

-- ---------- your Enchanting skill and the buff ----------
local ENCHANTING_LINE = 333
function DE.MySkill()
  if GetProfessions and GetProfessionInfo then
    local ok, a, b = pcall(GetProfessions)
    if ok then
      for _, idx in ipairs({ a, b }) do
        local ok2, name, _, level, _, _, _, line = pcall(GetProfessionInfo, idx)
        if ok2 and (line == ENCHANTING_LINE or name == (PROFESSIONS_ENCHANTING or "Enchanting")) then return level end
      end
      return 0
    end
  end
  if GetNumSkillLines and GetSkillLineInfo then
    for i = 1, GetNumSkillLines() do
      local name, _, _, level = GetSkillLineInfo(i)
      if name == "Enchanting" then return level end
    end
    return 0
  end
  return nil   -- unknown: don't filter on it
end

function DE.Boosted()
  if C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID then
    local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, DE.BOOST_SPELL)
    if ok then return aura ~= nil end
  end
  return false
end

-- ---------- your own disenchants ----------
-- When you cast Disenchant, the loot that opens right after is what it gave. Recorded per "normal"
-- and "boosted" (with the Boosted Disenchanting buff), so you can see what the buff is worth.
local pending
local function stats()
  FF.db.deStats = FF.db.deStats or {}
  return FF.db.deStats
end
FF:On("UNIT_SPELLCAST_SUCCEEDED", function(unit, _, spellID)
  if unit == "player" and spellID == DE.SPELL then pending = { t = GetTime(), boosted = DE.Boosted() } end
end)
local function lootOpened()
  if not pending or GetTime() - pending.t > 5 then pending = nil; return end
  local p = pending
  pending = nil
  local key = p.boosted and "boosted" or "normal"
  local s = stats()
  local e = s[key] or { n = 0, value = 0, mats = {} }
  s[key] = e
  local got = {}
  for i = 1, (GetNumLootItems and GetNumLootItems() or 0) do
    local link = GetLootSlotLink(i)
    local id = link and tonumber(link:match("item:(%d+)"))
    local _, _, qty = GetLootSlotInfo(i)
    if id and qty and qty > 0 then
      e.mats[id] = (e.mats[id] or 0) + qty
      e.value = e.value + qty * (FF.Value(id) or 0)
      got[#got + 1] = qty .. "x " .. (C_Item.GetItemNameByID(id) or id)
    end
  end
  e.n = e.n + 1
  FF.Log("disenchant" .. (p.boosted and " (boosted)" or "") .. ": " .. (#got > 0 and table.concat(got, ", ") or "nothing"))
  FF:Fire("FF_DE_CHANGED")
end
FF:On("LOOT_READY", lootOpened)
FF:On("LOOT_OPENED", lootOpened)

-- -> normal and boosted: { n, avg value per disenchant }
function DE.MyResults()
  local s, out = stats(), {}
  for _, key in ipairs({ "normal", "boosted" }) do
    local e = s[key]
    out[key] = e and e.n > 0 and { n = e.n, avg = e.value / e.n } or nil
  end
  return out
end
