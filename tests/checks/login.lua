-- Login: the old Stockpile addon imported, the overlap notice, the Settings pages.
-- run.lua already fired ADDON_LOADED and PLAYER_LOGIN.

check(StockpileDB == nil, "old StockpileDB imported and cleared")
check(sp.db.lists["Player-6942-009F6795"].items[3030] == 1000, "Ivayi's arrows imported")

check(GB.modules.ExtrasSpy == nil and GB.modules.CooldownManager == nil,
  "removed modules aren't registered")
