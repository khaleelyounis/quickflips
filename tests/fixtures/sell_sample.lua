-- The Sell and Your auctions mockups' sample data (docs/V2_PHASE3_SPEC.md 6.4 and 16.1), shared by
-- tests/glue_sell_test.lua and tests/layout_preview.lua. Plain data plus a few builders; each harness turns it into its
-- own mock bags, db.items, snapshot, log and fair values.
local F = {}

-- link key parts of the suffixes (a link's one bonus ID): Core.keyFromLink reads "item:<id>" .. 12 colons .. "1:<bonus>"
F.SFX = { ["of the Defender"] = 901, ["of the Champion"] = 902, ["of the Knight"] = 903, ["of Magic"] = 904, ["of the Beast"] = 905,
  ["of the Bear"] = 906, ["of the Physician"] = 907, ["of Healing"] = 908, ["of the Prophet"] = 909, ["of Strength"] = 910 }

-- id = { base name, required level, item level, slot (InventoryType), vendor price, class, subclass, stack size }
F.items = {
  -- the Sell mockup's bag items (plate, Uncommon)
  [9301] = { "Lofty Legguards", 50, 55, 7, 12670 }, [9302] = { "Commander's Leggings", 57, 62, 7, 16500 },
  [9303] = { "Emerald Breastplate", 55, 60, 5, 9500 }, [9304] = { "Glorious Shoulder Pads", 52, 57, 3, 4500 },
  [9305] = { "Hyperion Gauntlets", 55, 60, 10, 7500 }, [9306] = { "Hyperion Vambraces", 55, 60, 9, 7500 },
  [9307] = { "Iron Ore", nil, nil, nil, 25, 7, 0, 20 }, [9308] = { "Revenant Boots", 45, 50, 8, 5000 },
  [9309] = { "Overlord's Legplates", 45, 50, 7, 3750 },
  -- their similar items
  [9311] = { "Templar Legplates", 52, 57, 7, 9000 }, [9312] = { "Revenant Leggings", 47, 52, 7, 8000 },
  [9313] = { "Heavy Lamellar Leggings", 49, 54, 7, 8000 }, [9314] = { "High Chief's Legguards", 49, 54, 7, 9000 },
  [9315] = { "Revenant Chestplate", 54, 59, 5, 9000 }, [9316] = { "Bloodforged Chestpiece", 52, 57, 5, 9000 },
  [9317] = { "Heavy Lamellar Pauldrons", 49, 54, 3, 4000 }, [9318] = { "Revenant Shoulders", 49, 54, 3, 4000 },
  [9319] = { "High Chief's Pauldrons", 50, 55, 3, 4000 }, [9320] = { "Commander's Vambraces", 54, 59, 9, 6000 },
  [9321] = { "Overlord's Greaves", 46, 51, 8, 5000 },
  -- the glue test's no-price items: fallback step 1 (3 similar listings) and step 3 (nothing similar: a recipe)
  [9322] = { "Templar Gauntlets", 45, 50, 10, 6000 }, [9323] = { "Ironforged Gauntlets", 44, 49, 10, 6000 },
  [9324] = { "Pattern: Mithril Spurs", nil, nil, nil, 6101, 9, 0 },
}

-- In your bags, in bag order (backpack slots 1-9): id, suffix, what was paid (nil: no lot), stack count
F.bag = {
  { 9301, "of the Defender", 26969 }, { 9302, "of the Champion", 56000 }, { 9303, "of the Defender", 32500 },
  { 9304, "of the Defender", 40000 }, { 9305, "of the Knight", 31000 }, { 9306, "of the Champion", 20000 },
  { 9307, nil, nil, 35 }, { 9308, "of the Champion", 12200 }, { 9309, "of the Champion", 12500 },
}

-- Every listing at the last scan, per item and suffix ("0": none); unit prices in copper
F.listed = {
  [9301] = { ["of Magic"] = { 62100 }, ["of the Champion"] = { 64500 }, ["of the Beast"] = { 70000 } },
  [9311] = { ["0"] = { 18700, 22000, 70000, 70000, 75000, 79000 } },
  [9312] = { ["0"] = { 25500, 79900, 79900, 95000 } },
  [9313] = { ["0"] = { 50000 } }, [9314] = { ["0"] = { 100000 } },
  [9302] = { ["of the Bear"] = { 125000 }, ["of the Physician"] = { 57500 }, ["of Healing"] = { 27500 }, ["of the Prophet"] = { 225600 } },
  [9303] = { ["of the Defender"] = { 60000 }, ["of the Physician"] = { 60000 }, ["of the Champion"] = { 129900 } },
  [9315] = { ["0"] = { 26600, 30000, 64200, 64200, 70000, 75000 } }, [9316] = { ["0"] = { 40000, 40000, 45000 } },
  [9304] = { ["of the Knight"] = { 68900 } },
  [9317] = { ["0"] = { 18000, 18000, 19900, 22000, 25000, 28000, 29900, 30200, 30200, 30200, 30200, 32000, 34000, 35000, 36000,
    39900, 45000, 49900 } },
  [9318] = { ["0"] = { 11500, 12000, 15000, 22000, 26000, 26000, 29000, 32000, 35000, 39900 } },
  [9319] = { ["0"] = { 13000, 14400 } },
  [9305] = { ["of the Bear"] = { 45000 }, ["of Strength"] = { 52500 } },
  [9306] = { ["of the Knight"] = { 49900 }, ["of the Defender"] = { 79900 } },
  [9320] = { ["0"] = { 21000, 21000, 22500, 24000, 25000, 26000, 27500, 28000, 29400, 29900, 31000, 32500, 34000, 35000, 38000,
    40000, 45000 } },
  [9308] = { ["of the Bear"] = { 32900 }, ["of Strength"] = { 45300 } },
  [9321] = { ["0"] = { 14500, 20000, 31000, 33000, 36000 } },
  [9309] = { ["of the Defender"] = { 29900 } },
  [9323] = { ["0"] = { 20000, 22000, 30000 } },
}

-- Fair values (whole silver, Some evidence) by itemID; the rest have none (layer counts for the words)
F.fair = { [9301] = 69900, [9302] = 117900, [9303] = 63400, [9304] = 28600, [9306] = 51400, [9308] = 33900, [9309] = 24800 }
-- each item's median listed price on two scan days (the ruler's band): lo, hi
F.band = { [9301] = { 62100, 64500 }, [9302] = { 70900, 125000 }, [9303] = { 31100, 56000 }, [9304] = { 23000, 29700 },
  [9305] = { 45000, 52500 }, [9306] = { 20000, 51500 }, [9308] = { 12200, 45300 }, [9309] = { 12400, 33000 } }

-- Your auctions as the AH lists them (the Your auctions mockup): name, slot, unit buyout, paid, posts, seconds left,
-- cancel cost, sold; a new 8 h deposit there equals the cancel cost (vendor = cost / 0.2)
F.owned = {
  { "Revenant Girdle of the Champion", 6, 34900, 9212, 1, 64800, 500 },
  { "Overlord's Spaulders of the Defender", 3, 39900, 9288, 1, 68400, 1000 },
  { "Commander's Vambraces of the Defender", 9, 44800, 29599, 2, nil, 1000, true },
  { "Revenant Shoulders of the Defender", 3, 49900, 11500, 7, 18000, 500 },
  { "High Chief's Pauldrons of the Defender", 3, 49900, 20000, 5, 75600, 500 },
  { "Templar Crown of the Defender", 1, 49900, 34500, 1, 54000, 1200 },
  { "Emerald Pauldrons of the Champion", 3, 49900, 20000, 1, 21600, 1000 },
  { "Revenant Gauntlets of the Champion", 10, 69900, 9000, 1, 64800, 1800 },
  { "Commander's Pauldrons of the Champion", 3, 69900, 55200, 1, 36000, 2000 },
  { "Templar Legplates of the Champion", 7, 74900, 20000, 1, 61200, 2200 },
  { "Glorious Shoulder Pads of the Defender", 3, 79900, 40000, 1, 82800, 900 },
  { "Hyperion Vambraces of the Defender", 9, 79900, 18000, 1, 25200, 1500 },
  { "Templar Legplates of the Defender", 7, 79900, 19900, 1, 43200, 2000 },
  { "High Chief's Legguards of the Defender", 7, 79900, 33300, 1, 46800, 2500 },
  { "Hyperion Gauntlets of the Defender", 10, 89900, 30000, 2, 6600, 1500 },
  { "Bloodforged Chestpiece of the Defender", 5, 89900, 15500, 1, 79200, 2000 },
  { "Revenant Chestplate of the Champion", 5, 99999, 30000, 1, 79200, 3000 },
  { "Exalted Epaulets of the Defender", 3, 109900, 20700, 1, 32400, 2800 },
  { "Emerald Legplates of the Champion", 7, 119900, 40000, 2, 57600, 3000 },
  { "Commander's Leggings of the Champion", 7, 129900, 56000, 4, 28800, 3300 },
  { "Commander's Helm of the Champion", 1, 129900, 67800, 1, 50400, 3000 },
  { "Emerald Breastplate of the Champion", 5, 129900, 19900, 2, 39600, 3200 },
  { "Heroic Armor of the Defender", 5, 159900, 50000, 1, 72000, 4000 },
}
-- the 6 item searches already made: owned row -> { lowest other listing (false: none), minutes ago }
F.checked = { [1] = { 39900, 5 }, [2] = { 39800, 4 }, [4] = { 44900, 6 }, [11] = { false, 2 }, [20] = { false, 1 }, [21] = { 95000, 8 } }

function F.name(id, sfx) return F.items[id][1] .. (sfx and (" " .. sfx) or "") end
function F.link(id, sfx)
  return "|cnIQ2:|Hitem:" .. id .. string.rep(":", 12) .. (sfx and ("1:" .. F.SFX[sfx]) or "") .. "|h[" .. F.name(id, sfx) .. "]|h|r"
end
function F.key(id, sfx) return id .. (sfx and (":b" .. F.SFX[sfx]) or "") end
-- db.items' facts string (Core.itemEncode's order: class, sub, inv, q, req, ilvl, lvl, vendor)
function F.facts(id)
  local it = F.items[id]
  local function f(v) return v and ("%.0f"):format(v) or "" end
  return table.concat({ f(it[6] or 4), f(it[7] or 4), f(it[4]), "2", f(it[2]), f(it[3]), f(it[2]), f(it[5]) }, ":")
end
-- the snapshot's items: Core.snapEncode of every listing (unit x 4 + a time-left band)
function F.snap(Core)
  local i = {}
  for id, groups in pairs(F.listed) do
    local g = {}
    for sfx, list in pairs(groups) do
      local toks = {}
      for k, p in ipairs(list) do toks[k] = p * 4 + 2 end
      g[sfx == "0" and "0" or ("b" .. F.SFX[sfx])] = toks
    end
    i[tostring(id)] = Core.snapEncode(g)
  end
  return i
end
-- db.sfxBonus: each suffix's link key part, so QF.sfxName knows them
function F.bonus(today)
  local t = {}
  for name, b in pairs(F.SFX) do t[name] = { ["b" .. b] = today } end
  return t
end
-- a history string giving each bag item its band: two scan days with those medians
function F.history(today)
  local h = {}
  for id, b in pairs(F.band) do
    h[tostring(id)] = ("%d:%d:%d:3:0:0:0:0;%d:%d:%d:3:0:0:0:0"):format(today - 2, b[1], b[1], today - 1, b[2], b[2])
  end
  return h
end
-- the fair value table QF.market returns (a stand-in for Data.lua's layers: Some evidence, 4 similar items, 3 listings)
function F.market(id)
  local v = F.fair[id]
  if v then return { v = v, ev = "Some", wm = 4, nm = 4, wo = 3, no = 3, ws = 0, ns = 0, has = true, gear = true } end
  return { wm = 0, nm = 0, wo = 0, no = 2, ws = 0, ns = 0, has = true, gear = F.items[id] and F.items[id][4] ~= nil }
end
return F
