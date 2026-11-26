-- Plate fixture, hand-built from one evening of scans (server days 20782-20783): base item names, item levels and
-- the all-suffix cheapest / median / listings at the last scan. No player names.
-- h: the history codec d:min:med:n:s:early:late:new, zeros after n; day 20783 unless two days are shown.
-- est = true marks a required level estimated as item level - 5. Items without ilvl have unknown levels.
-- exact: the traded suffix variant listed at the last scan, { suffix name, price, listings }.
-- Class and subclass follow the item sets (all classic plate); a later real-scan fixture supersedes them.
local items = {
  { id = 14948, name = "Bloodforged Chestpiece", inv = 5, ilvl = 51, req = 46, est = true, h = "20783:40000:40000:3:0:0:0:0" },
  { id = 14952, name = "Bloodforged Helmet", inv = 1, ilvl = 50, req = 45, est = true, h = "20783:17000:17000:5:0:0:0:0", exact = { "of the Knight", 50000, 1 } },
  { id = 10379, name = "Commander's Helm", inv = 1, ilvl = 61, req = 56, est = true, h = "20783:29800:85100:8:0:0:0:0", exact = { "of the Champion", 67800, 1 } },
  { id = 10382, name = "Commander's Leggings", inv = 7, ilvl = 62, req = 57, est = true, h = "20782:27500:70999:9:0:0:0:0;20783:27500:125000:5:0:0:0:0", exact = { "of the Champion", 56000, 1 } },
  { id = 10383, name = "Commander's Pauldrons", inv = 3, ilvl = 61, req = 56, est = true, h = "20783:29900:47100:6:0:0:0:0", exact = { "of the Champion", 55200, 2 } },
  { id = 10377, name = "Commander's Vambraces", inv = 9, ilvl = 59, req = 54, est = true, h = "20783:21000:29400:17:0:0:0:0", exact = { "of the Champion", 29400, 4 } },
  { id = 9971, name = "Embossed Plate Pauldrons", inv = 3, h = "20783:6299:20000:49:0:0:0:0", exact = { "of the Champion", 15000, 4 } },
  { id = 10275, name = "Emerald Breastplate", inv = 5, ilvl = 60, req = 55, est = true, h = "20782:19900:31050:6:0:0:0:0;20783:21150:56000:13:0:0:0:0" },
  { id = 10277, name = "Emerald Gauntlets", inv = 10, ilvl = 57, req = 52, est = true, h = "20783:18800:68800:24:0:0:0:0", exact = { "of the Champion", 21500, 1 } },
  { id = 10278, name = "Emerald Girdle", inv = 6, ilvl = 55, req = 50, est = true, h = "20783:19000:50700:6:0:0:0:0", exact = { "of the Knight", 76200, 1 } },
  { id = 10280, name = "Emerald Legplates", inv = 7, ilvl = 59, req = 54, est = true, h = "20783:21900:112500:14:0:0:0:0" },
  { id = 10281, name = "Emerald Pauldrons", inv = 3, ilvl = 58, req = 53, est = true, h = "20783:19900:20000:7:0:0:0:0", exact = { "of the Champion", 78900, 1 } },
  { id = 14981, name = "Exalted Epaulets", inv = 3, ilvl = 62, req = 57, est = true },
  { id = 14977, name = "Exalted Girdle", inv = 6, ilvl = 60, req = 55, est = true, h = "20783:29800:89800:2:0:0:0:0", exact = { "of the Champion", 29800, 1 } },
  { id = 14971, name = "Glorious Shoulder Pads", inv = 3, ilvl = 57, req = 52, est = true, h = "20783:23000:29700:7:0:0:0:0" },
  { id = 10087, name = "Gothic Plate Gauntlets", inv = 10, h = "20783:8400:16500:34:0:0:0:0", exact = { "of the Champion", 15200, 1 } },
  { id = 10091, name = "Gothic Plate Leggings", inv = 7, ilvl = 47, req = 42, est = true, h = "20783:9999:36400:16:0:0:0:0" },
  { id = 10244, name = "Heavy Lamellar Leggings", inv = 7, ilvl = 54, req = 49, est = true, h = "20783:44000:50000:1:0:0:0:0" },
  { id = 10245, name = "Heavy Lamellar Pauldrons", inv = 3, ilvl = 53, req = 48, est = true, h = "20783:18000:30200:18:0:0:0:0", exact = { "of the Champion", 18000, 1 } },
  { id = 14931, name = "Heroic Armor", inv = 5, ilvl = 62, req = 57, est = true },
  { id = 14933, name = "Heroic Gauntlets", inv = 10, h = "20783:17700:80000:1:0:0:0:0" },
  { id = 14934, name = "Heroic Girdle", inv = 6, h = "20783:19900:22900:14:0:0:0:0" },
  { id = 14937, name = "Heroic Pauldrons", inv = 3, ilvl = 59, req = 54, est = true, h = "20783:30000:30000:1:0:0:0:0" },
  { id = 14935, name = "Heroic Skullcap", inv = 1, ilvl = 60, req = 55, est = true, h = "20783:30000:30000:1:0:0:0:0" },
  { id = 14961, name = "High Chief's Crown", inv = 1, ilvl = 55, req = 50, est = true, h = "20783:24700:40000:3:0:0:0:0" },
  { id = 14959, name = "High Chief's Gauntlets", inv = 10, h = "20783:15000:15000:5:0:0:0:0" },
  { id = 14962, name = "High Chief's Legguards", inv = 7, ilvl = 54, req = 49, est = true, h = "20783:35000:100000:1:0:0:0:0", exact = { "of the Champion", 35000, 1 } },
  { id = 14963, name = "High Chief's Pauldrons", inv = 3, ilvl = 53, req = 48, est = true, h = "20783:13000:13700:2:0:0:0:0" },
  { id = 10386, name = "Hyperion Gauntlets", inv = 10, ilvl = 62, req = 57, est = true, h = "20783:59900:59900:2:0:0:0:0" },
  { id = 10387, name = "Hyperion Girdle", inv = 6, ilvl = 61, req = 56, est = true, h = "20783:29900:49900:21:0:0:0:0", exact = { "of the Champion", 29900, 2 } },
  { id = 10391, name = "Hyperion Vambraces", inv = 9, ilvl = 60, req = 55, est = true, h = "20783:20000:51500:11:0:0:0:0", exact = { "of the Champion", 20000, 2 } },
  { id = 14915, name = "Jade Breastplate", inv = 5, ilvl = 53, req = 48, est = true, h = "20783:24000:36900:5:0:0:0:0", exact = { "of the Champion", 24000, 1 } },
  { id = 14919, name = "Jade Circlet", inv = 1, h = "20783:12200:12200:2:0:0:0:0" },
  { id = 14925, name = "Lofty Helm", inv = 1, ilvl = 57, req = 52, est = true, h = "20783:19000:37000:2:0:0:0:0" },
  { id = 14928, name = "Lofty Legguards", inv = 7, ilvl = 55, req = 50, vendor = 12670, h = "20782:24500:62100:3:0:0:0:0;20783:62100:64500:3:0:0:0:0",
    listed = { { "of Magic", 62100, 1 }, { "of the Champion", 64500, 1 }, { "of the Beast", 70000, 1 } } },
  { id = 14929, name = "Lofty Shoulder Pads", inv = 3, ilvl = 54, req = 49, est = true, h = "20783:18500:23500:2:0:0:0:0" },
  { id = 10208, name = "Overlord's Legplates", inv = 7, ilvl = 50, req = 45, est = true, h = "20783:12400:33000:15:0:0:0:0", exact = { "of the Champion", 12500, 1 } },
  { id = 10209, name = "Overlord's Spaulders", inv = 3, ilvl = 50, req = 45, est = true, h = "20783:9288:54800:10:0:0:0:0", exact = { "of the Defender", 9288, 1 } },
  { id = 10131, name = "Revenant Boots", inv = 8, ilvl = 50, req = 45, est = true, h = "20783:12200:45300:19:0:0:0:0", exact = { "of the Champion", 12200, 1 } },
  { id = 10128, name = "Revenant Chestplate", inv = 5, ilvl = 54, req = 49, est = true, h = "20783:26600:64200:6:0:0:0:0" },
  { id = 10129, name = "Revenant Gauntlets", inv = 10, ilvl = 50, req = 45, est = true, h = "20783:8899:50000:17:0:0:0:0" },
  { id = 10130, name = "Revenant Girdle", inv = 6, ilvl = 50, req = 45, est = true, h = "20783:8999:21700:10:0:0:0:0", exact = { "of the Champion", 9212, 2 } },
  { id = 10132, name = "Revenant Helmet", inv = 1, ilvl = 51, req = 46, est = true, h = "20783:12400:12500:11:0:0:0:0" },
  { id = 10133, name = "Revenant Leggings", inv = 7, ilvl = 52, req = 47, est = true, h = "20783:25500:79900:4:0:0:0:0", exact = { "of the Champion", 79900, 2 } },
  { id = 10134, name = "Revenant Shoulders", inv = 3, ilvl = 51, req = 46, est = true, h = "20783:11500:26000:10:0:0:0:0", exact = { "of the Knight", 67100, 3 } },
  { id = 10168, name = "Templar Crown", inv = 1, ilvl = 56, req = 51, est = true, h = "20783:34400:39900:7:0:0:0:0", exact = { "of the Champion", 39900, 2 } },
  { id = 10165, name = "Templar Gauntlets", inv = 10, h = "20783:11500:29900:5:0:0:0:0" },
  { id = 10169, name = "Templar Legplates", inv = 7, ilvl = 57, req = 52, est = true, h = "20783:18700:70000:6:0:0:0:0" },
  { id = 10170, name = "Templar Pauldrons", inv = 3, ilvl = 56, req = 51, est = true, h = "20783:25000:70000:5:0:0:0:0", exact = { "of the Champion", 28500, 2 } },
  { id = 14942, name = "Warbringer's Gauntlets", inv = 10, h = "20783:4500:14500:19:0:0:0:0", exact = { "of the Champion", 13000, 3 } },
}
for _, it in ipairs(items) do it.class, it.sub, it.q = 4, 4, 2 end -- every item: Armor, Plate, Uncommon

return {
  today = 20783,
  -- real browse itemSuffix ids
  suffixIds = { [14328] = "of the Physician", [14332] = "of the Champion", [14333] = "of the Defender", [14334] = "of the Knight" },
  -- every suffix seen on these items, A-Z
  seen = {
    "of Agility", "of Arcane Protection", "of Arcane Wrath", "of Concentration", "of Defense", "of Eluding",
    "of Fiery Wrath", "of Fire Protection", "of Frost Protection", "of Frozen Wrath", "of Healing", "of Holy Wrath",
    "of Intellect", "of Magic", "of Nature Protection", "of Nature's Wrath", "of Power", "of Regeneration",
    "of Shadow Protection", "of Shadow Wrath", "of Spirit", "of Stamina", "of Strength", "of the Bandit", "of the Bear",
    "of the Beast", "of the Boar", "of the Champion", "of the Channeler", "of the Defender", "of the Eagle",
    "of the Elder", "of the Falcon", "of the Gorilla", "of the Hierophant", "of the Knight", "of the Monkey",
    "of the Owl", "of the Physician", "of the Prophet", "of the Sorcerer", "of the Tiger", "of the Whale", "of the Wolf",
  },
  -- Lofty Legguards of the Defender, listed after the scan
  inject = { id = 14928, ilvl = 55, suffix = 14333, price = 26969 },
  items = items,
}
