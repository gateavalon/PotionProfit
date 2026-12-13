local _, PP = ...

PP.Auction = {
    open = false,
    scanning = false,
    queue = {},
    quantities = {},
    completed = 0,
    total = 0,
    status = "Open the Auction House to scan.",
}
local Auction = PP.Auction
local pending
local ourQuery = false
local pauseUntil = 0
local scanGeneration = 0
local browse
local browseSummary

Auction.categories = {
    { key = "potions", label = "Potions", enum = "Potion", id = 1 },
    { key = "elixirs", label = "Elixirs", enum = "Elixir", id = 2 },
    { key = "flasks", label = "Flasks", enum = "Flasksphials", id = 3 },
    { key = "foodDrink", label = "Food & Drink", enum = "Fooddrink", id = 5 },
}
local categories = Auction.categories

local function consumableClassID()
    local classes = Enum and Enum.ItemClass
    return classes and classes.Consumable or 0
end

local function categorySubclassID(category)
    local subclasses = Enum and Enum.ItemConsumableSubclass
    return subclasses and subclasses[category.enum] or category.id
end

function Auction.GetItemCategory(itemID)
    local observed = Auction.listedCategories and Auction.listedCategories[itemID]
    if observed then return observed end
    local getItemInfoInstant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not getItemInfoInstant then return nil end
    local _, _, _, _, _, classID, subclassID = getItemInfoInstant(itemID)
    if classID == consumableClassID() then
        for _, category in ipairs(categories) do
            if subclassID == categorySubclassID(category) then return category.key end
        end
    end
end

local function now()
    return time and time() or 0
end

local function keyMatches(first, second)
    return type(first) == "table" and type(second) == "table"
        and first.itemID == second.itemID
        and (first.itemLevel or 0) == (second.itemLevel or 0)
        and (first.itemSuffix or 0) == (second.itemSuffix or 0)
        and (first.battlePetSpeciesID or 0) == (second.battlePetSpeciesID or 0)
end

local function setStatus(value)
    Auction.status = value
    if PP.UI and PP.UI.UpdateScanStatus then
        PP.UI.UpdateScanStatus()
    end
end

function Auction.IsSupported()
    local api = C_AuctionHouse
    return api and type(api.MakeItemKey) == "function"
        and type(api.SendSearchQuery) == "function"
        and type(api.IsThrottledMessageSystemReady) == "function"
        and type(api.GetNumItemSearchResults) == "function"
        and type(api.GetItemSearchResultInfo) == "function"
        and type(api.GetNumCommoditySearchResults) == "function"
        and type(api.GetCommoditySearchResultInfo) == "function"
end

local function normalizeTiers(tiers)
    table.sort(tiers, function(a, b) return a.unitPrice < b.unitPrice end)
    local merged = {}
    for _, tier in ipairs(tiers) do
        local last = merged[#merged]
        if last and last.unitPrice == tier.unitPrice then
            last.quantity = last.quantity + tier.quantity
        else
            merged[#merged + 1] = { unitPrice = tier.unitPrice, quantity = tier.quantity }
        end
    end
    return merged
end

local function savePending(isPartial)
    if not pending then return end
    local itemID = pending.itemID
    local tiers = normalizeTiers(pending.tiers or {})
    if pending.receivedResults then
        -- Search results cover one item key. Keep the browse total for multiple variants.
        local known = Auction.quantities[itemID]
        if not known or (not isPartial and not known.multiple) then
            Auction.quantities[itemID] = { total = pending.quantity, partial = isPartial }
        end
        PP.db.prices[itemID] = {
            tiers = tiers,
            checkedAt = now(),
            partial = isPartial == true,
            scan = Auction.observationID,
            noPrice = #tiers == 0,
        }
    end
    pending = nil
    Auction.completed = Auction.completed + 1
    if PP.UI then PP.UI.Refresh() end
end

local function finishPending(isPartial)
    savePending(isPartial)
    if Auction.completed >= Auction.total then
        Auction.scanning = false
        setStatus(string.format("%s. Checked %d items.", browseSummary, Auction.completed))
        return
    end
    C_Timer.After(0.20, function() Auction.ProcessQueue() end)
end

local function collect(isCommodity)
    if not pending then return end
    local api = C_AuctionHouse
    pending.isCommodity = isCommodity
    local count
    if isCommodity then
        count = api.GetNumCommoditySearchResults(pending.itemID)
    else
        count = api.GetNumItemSearchResults(pending.itemKey)
    end
    if type(count) ~= "number" then return end
    pending.receivedResults = true
    -- Each update contains the cumulative results, including earlier pages.
    pending.quantity = 0
    local tiers = {}
    for index = 1, count do
        local result
        if isCommodity then
            result = api.GetCommoditySearchResultInfo(pending.itemID, index)
        else
            result = api.GetItemSearchResultInfo(pending.itemKey, index)
        end
        if result and type(result.quantity) == "number" and result.quantity > 0 then
            pending.quantity = pending.quantity + result.quantity
            local unitPrice = result.unitPrice
            if not isCommodity and type(result.buyoutAmount) == "number" and result.buyoutAmount > 0 then
                unitPrice = result.buyoutAmount / result.quantity
            elseif not isCommodity then
                unitPrice = nil
            end
            if type(unitPrice) == "number" and unitPrice > 0 then
                tiers[#tiers + 1] = { unitPrice = unitPrice, quantity = result.quantity }
            end
        end
    end
    pending.tiers = tiers
    local full
    if isCommodity and type(api.HasFullCommoditySearchResults) == "function" then
        full = api.HasFullCommoditySearchResults(pending.itemID)
    elseif not isCommodity and type(api.HasFullItemSearchResults) == "function" then
        full = api.HasFullItemSearchResults(pending.itemKey)
    else
        full = true
    end
    if full or pending.pages >= 20 then
        finishPending(not full)
        return
    end
    pending.pages = pending.pages + 1
    local alreadyFull
    if isCommodity and type(api.RequestMoreCommoditySearchResults) == "function" then
        alreadyFull = api.RequestMoreCommoditySearchResults(pending.itemID)
    elseif not isCommodity and type(api.RequestMoreItemSearchResults) == "function" then
        alreadyFull = api.RequestMoreItemSearchResults(pending.itemKey)
    else
        finishPending(true)
        return
    end
    if alreadyFull then collect(isCommodity) end
end

function Auction.HandleResults(event, value)
    if not pending then return end
    if event == "AUCTION_HOUSE_NEW_RESULTS_RECEIVED" and keyMatches(value, pending.itemKey) then
        local request = pending
        -- Give the more specific result events first chance to process the response.
        C_Timer.After(0, function()
            if pending ~= request or request.receivedResults then return end
            local api = C_AuctionHouse
            if (api.GetNumCommoditySearchResults(request.itemID) or 0) > 0 then
                collect(true)
            elseif (api.GetNumItemSearchResults(request.itemKey) or 0) > 0 then
                collect(false)
            end
        end)
    elseif (event == "COMMODITY_SEARCH_RESULTS_UPDATED" or event == "COMMODITY_SEARCH_RESULTS_ADDED")
        and value == pending.itemID then
        collect(true)
    elseif (event == "ITEM_SEARCH_RESULTS_UPDATED" or event == "ITEM_SEARCH_RESULTS_ADDED")
        and keyMatches(value, pending.itemKey) then
        collect(false)
    end
end

local function buildQueue(listed)
    local seen = {}
    local function add(itemID, key)
        if not seen[itemID] then
            seen[itemID] = true
            Auction.queue[#Auction.queue + 1] = key or (listed and listed[itemID])
                or C_AuctionHouse.MakeItemKey(itemID, 0, 0, 0)
        end
    end
    local function addIngredients(recipe)
        for _, ingredient in ipairs(recipe.ingredients or {}) do
            if not (PP.db.useVendorOverrides and PP.db.vendorOverrides[ingredient.itemID]) then
                add(ingredient.itemID)
            end
        end
    end
    if PP.UI and PP.UI.selectedRecipe then
        local recipe = PP.UI.selectedRecipe
        addIngredients(recipe)
        if not listed or listed[recipe.outputItemID] then
            add(recipe.outputItemID)
        end
    end
    -- Browse prices are already available for finished items. Fetch the prices
    -- needed for crafting costs before spending queries on their exact buyouts.
    for _, recipe in ipairs(PP.Recipes) do
        if not listed or listed[recipe.outputItemID] then
            addIngredients(recipe)
        end
    end
    if listed then
        for _, recipe in ipairs(PP.Recipes) do
            if listed[recipe.outputItemID] then add(recipe.outputItemID) end
        end
        for itemID, key in pairs(listed) do add(itemID, key) end
        -- Complete costs for the All supported view after pricing listed items.
        for _, recipe in ipairs(PP.Recipes) do addIngredients(recipe) end
    else
        for _, recipe in ipairs(PP.Recipes) do add(recipe.outputItemID) end
    end
    Auction.total = #Auction.queue
    if PP.UI then PP.UI.Refresh() end
    C_Timer.After(0.20, Auction.ProcessQueue)
end

local function finishCategory(full)
    if not full then
        browse.incomplete[#browse.incomplete + 1] = categories[browse.category].label
    end
    if browse.category < #categories then
        browse.category = browse.category + 1
        browse.page = 0
        browse.waiting = nil
        C_Timer.After(0.20, Auction.ProcessQueue)
        return
    end
    local incomplete = browse.incomplete
    local allPages = #incomplete == 0
    local listed = browse.items
    Auction.browsePrices = browse.prices
    Auction.quantities = browse.quantities
    Auction.listedCategories = browse.itemCategories
    browse = nil
    local count = 0
    Auction.listed = {}
    for itemID in pairs(listed) do
        count = count + 1
        Auction.listed[itemID] = PP.CatalogByOutput[itemID] or { outputItemID = itemID }
    end
    Auction.listedAt = now()
    browseSummary = string.format("%d consumable types (%s)", count, allPages and "all 4 categories" or "partial browse")
    if allPages then
        for _, recipe in ipairs(PP.Recipes) do
            if not listed[recipe.outputItemID] then
                Auction.quantities[recipe.outputItemID] = { total = 0 }
                PP.db.prices[recipe.outputItemID] = { checkedAt = Auction.listedAt, scan = Auction.observationID, noPrice = true }
            end
        end
    end
    if not allPages and count == 0 then
        browseSummary = "Consumable discovery incomplete (catalog only)"
    end
    if not allPages then
        print("PotionProfit: incomplete Auction House categories: " .. table.concat(incomplete, ", "))
    end
    setStatus(browseSummary)
    buildQueue((allPages or count > 0) and listed or nil)
end

function Auction.HandleBrowse(event, added)
    if not browse or not browse.waiting then return end
    if event == "AUCTION_HOUSE_BROWSE_FAILURE" then
        finishCategory(false)
        return
    end
    if event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" and browse.page == 1 then return end
    for _, results in ipairs({ C_AuctionHouse.GetBrowseResults() or {}, added or {} }) do
        for _, result in ipairs(results) do
            local key = result.itemKey
            if key and key.itemID and key.itemID > 0 then
                local itemID = key.itemID
                browse.itemCategories[itemID] = categories[browse.category].key
                -- Browse pages and the added event can repeat the same item key.
                if type(result.totalQuantity) == "number" then
                    local stock = browse.quantities[itemID]
                    if not stock then
                        stock = { total = 0, variants = {} }
                        browse.quantities[itemID] = stock
                    end
                    local variant = table.concat({ key.itemLevel or 0, key.itemSuffix or 0, key.battlePetSpeciesID or 0 }, ":")
                    local old = stock.variants[variant]
                    if not old and next(stock.variants) then stock.multiple = true end
                    stock.total = stock.total - (old or 0) + result.totalQuantity
                    stock.variants[variant] = result.totalQuantity
                end
                local previous = browse.prices[itemID]
                if not browse.items[itemID] or (type(result.minPrice) == "number" and result.minPrice > 0
                    and (not previous or result.minPrice < previous.copper)) then
                    browse.items[itemID] = key
                end
                if type(result.minPrice) == "number" and result.minPrice > 0
                    and (not previous or result.minPrice < previous.copper) then
                    browse.prices[itemID] = { copper = result.minPrice, checkedAt = now() }
                end
            end
        end
    end
    browse.waiting = false
    if C_AuctionHouse.HasFullBrowseResults and C_AuctionHouse.HasFullBrowseResults() then
        finishCategory(true)
    elseif not C_AuctionHouse.RequestMoreBrowseResults or not C_AuctionHouse.HasFullBrowseResults then
        finishCategory(false)
    else
        C_Timer.After(0.20, Auction.ProcessQueue)
    end
end

function Auction.ProcessQueue()
    if not Auction.scanning or pending then return end
    if not Auction.open then
        Auction.Cancel("Scan stopped: Auction House closed.")
        return
    end
    if GetTime and GetTime() < pauseUntil then
        setStatus("Paused briefly for your Auction House search...")
        C_Timer.After(0.5, Auction.ProcessQueue)
        return
    end
    if browse and browse.waiting then return end
    if not C_AuctionHouse.IsThrottledMessageSystemReady() then
        if browse then
            setStatus("Waiting for throttle: " .. categories[browse.category].label)
        else
            setStatus(string.format("Waiting for throttle (%d/%d)...", Auction.completed, Auction.total))
        end
        return
    end
    if browse then
        local request = {}
        local category = categories[browse.category]
        browse.waiting = request
        browse.page = browse.page + 1
        setStatus(string.format("Browsing %s (%d of %d), page %d...",
            category.label, browse.category, #categories, browse.page))
        local api = C_AuctionHouse
        ourQuery = true
        local ok
        if browse.page == 1 then
            ok = pcall(api.SendBrowseQuery, {
                searchString = "", sorts = {}, filters = {},
                itemClassFilters = {{
                    classID = consumableClassID(),
                    subClassID = categorySubclassID(category),
                }},
            })
        else
            ok = pcall(api.RequestMoreBrowseResults)
        end
        ourQuery = false
        if not ok and browse and browse.waiting == request then
            finishCategory(false)
        else
            C_Timer.After(15, function()
                if browse and browse.waiting == request then finishCategory(false) end
            end)
        end
        return
    end
    local itemKey = table.remove(Auction.queue, 1)
    if not itemKey then
        Auction.scanning = false
        setStatus(browseSummary .. ".")
        return
    end
    local itemID = itemKey.itemID
    local thisPending = { itemID = itemID, itemKey = itemKey, tiers = {}, pages = 0 }
    pending = thisPending
    setStatus(string.format("Scanning %d/%d: item %d", Auction.completed + 1, Auction.total, itemID))
    ourQuery = true
    C_AuctionHouse.SendSearchQuery(itemKey, {}, false)
    ourQuery = false
    C_Timer.After(15, function()
        if pending == thisPending then finishPending(true) end
    end)
end

function Auction.StartScan()
    if Auction.scanning then return end
    if not Auction.open then
        setStatus("Open the Auction House before scanning.")
        return
    end
    if not Auction.IsSupported() then
        setStatus("This build does not expose the required Auction House API.")
        return
    end
    scanGeneration = scanGeneration + 1
    Auction.observationID = PP.sessionID .. ":" .. scanGeneration
    pending = nil
    wipe(Auction.queue)
    Auction.completed = 0
    Auction.total = 0
    Auction.scanning = true
    Auction.browsePrices = nil
    Auction.quantities = {}
    if PP.UI then PP.UI.Refresh() end
    local api = C_AuctionHouse
    if api.SendBrowseQuery and api.GetBrowseResults then
        browse = { category = 1, page = 0, items = {}, itemCategories = {}, quantities = {}, prices = {}, incomplete = {} }
        Auction.ProcessQueue()
    else
        browseSummary = "Consumable discovery unavailable (catalog only)"
        setStatus(browseSummary)
        buildQueue(nil)
    end
end

function Auction.Cancel(message)
    scanGeneration = scanGeneration + 1
    pending = nil
    browse = nil
    wipe(Auction.queue)
    Auction.scanning = false
    setStatus(message or "Scan cancelled.")
end

function Auction.GetBrowsePrice(itemID)
    local quote = Auction.browsePrices and Auction.browsePrices[itemID]
    local detail = PP.db.prices[itemID]
    if quote and (not detail or not detail.scan or detail.scan ~= Auction.observationID
        or not detail.noPrice or detail.partial) then
        return quote.copper, "AH browse minimum (buyout unconfirmed)", quote.checkedAt
    end
end

function Auction.GetUnitCost(itemID, requiredQuantity, isOutput)
    requiredQuantity = math.max(1, tonumber(requiredQuantity) or 1)
    local override = PP.db.useVendorOverrides and PP.db.vendorOverrides[itemID]
    if override and type(override) == "number" and override >= 0 and not isOutput then
        return override, "Vendor override", nil
    end
    local quote = PP.db.prices[itemID]
    if type(quote) ~= "table" then
        return nil, "No price", nil
    end
    if quote.noPrice or type(quote.tiers) ~= "table" then
        local observation = quote.scan and quote.scan == Auction.observationID and "live scan" or "cached observation"
        if quote.partial then observation = observation .. ", partial" end
        return nil, "No price (" .. observation .. ")", quote.checkedAt
    end
    local remaining = requiredQuantity
    local total = 0
    for _, tier in ipairs(quote.tiers) do
        local take = math.min(remaining, tier.quantity or 0)
        total = total + take * tier.unitPrice
        remaining = remaining - take
        if remaining <= 0 then break end
    end
    local live = quote.scan and quote.scan == Auction.observationID
    local source = live and "Live scan" or "Cached observation"
    if quote.partial then source = source .. " (partial)" end
    if remaining > 0 then
        return nil, source .. "; insufficient quantity", quote.checkedAt
    end
    return total / requiredQuantity, source, quote.checkedAt
end

function Auction.InstallSearchGuard()
    if C_AuctionHouse and type(C_AuctionHouse.SendSearchQuery) == "function" and hooksecurefunc then
        hooksecurefunc(C_AuctionHouse, "SendSearchQuery", function()
            if Auction.scanning and not ourQuery then
                pauseUntil = (GetTime and GetTime() or 0) + 3
                if pending then finishPending(true) end
            end
        end)
    end
    for _, method in ipairs({ "SendBrowseQuery", "SearchForFavorites", "SearchForItemKeys", "RequestMoreBrowseResults" }) do
        if C_AuctionHouse and type(C_AuctionHouse[method]) == "function" and hooksecurefunc then
            hooksecurefunc(C_AuctionHouse, method, function()
                if Auction.scanning and not ourQuery then
                    Auction.Cancel("Scan stopped for another Auction House search.")
                end
            end)
        end
    end
end
