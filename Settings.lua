local _, PP = ...

local defaults = {
    visible = true,
    point = "CENTER",
    relativePoint = "CENTER",
    x = 80,
    y = 0,
    filter = "all",
    levelFilter = "all",
    categoryFilter = "all",
    sortKey = "name",
    sortAscending = true,
    feeRate = 0.05,
    prices = {},
    vendorOverrides = {},
    useVendorOverrides = true,
}

local function copyDefaults(target, source)
    for key, value in pairs(source) do
        if target[key] == nil then
            if type(value) == "table" then
                target[key] = {}
                copyDefaults(target[key], value)
            else
                target[key] = value
            end
        end
    end
end

function PP.InitializeSettings()
    if type(PotionProfitDB) ~= "table" then
        PotionProfitDB = {}
    end
    copyDefaults(PotionProfitDB, defaults)
    if PotionProfitDB.sortKey == "ingredientCost" then
        PotionProfitDB.sortKey = "costPerPotion"
    end
    PP.db = PotionProfitDB
end

function PP.ResetWindowPosition()
    PP.db.point = defaults.point
    PP.db.relativePoint = defaults.relativePoint
    PP.db.x = defaults.x
    PP.db.y = defaults.y
    if PP.UI and PP.UI.ApplyPosition then
        PP.UI.ApplyPosition()
    end
end
