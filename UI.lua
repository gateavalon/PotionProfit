local _, PP = ...

PP.UI = { rows = {}, view = {}, offset = 0 }
local UI = PP.UI
local ROW_COUNT = 16
local ROW_HEIGHT = 23

local levelFilters = {
    { key = "all", label = "All levels" },
    { key = "low", label = "1-30", min = 0, max = 30 },
    { key = "mid", label = "31-45", min = 31, max = 45 },
    { key = "high", label = "46+", min = 46, max = math.huge },
}

local columns = {
    { key = "name", title = "Consumable", width = 265 },
    { key = "requiredLevel", title = "Req. Lv", width = 50 },
    { key = "salePrice", title = "AH / unit", width = 105 },
    { key = "listedQuantity", title = "AH Qty", width = 75 },
    { key = "outputQuantity", title = "Makes", width = 55 },
    { key = "costPerPotion", title = "Cost / unit", width = 125 },
    { key = "profitPerPotion", title = "Profit / unit", width = 130 },
    { key = "margin", title = "Margin", width = 75 },
}

local function money(value)
    if type(value) ~= "number" then return "No price" end
    local copper = math.floor(math.abs(value) + 0.5)
    local sign = value < 0 and copper > 0 and "-" or ""
    local formatted = copper > 0 and GetMoneyString and GetMoneyString(copper, true)
    if type(formatted) == "string" and formatted:find("%S") then
        return sign .. formatted
    end
    return sign .. string.format("%dg %ds %dc", math.floor(copper / 10000),
        math.floor(copper / 100) % 100, copper % 100)
end

local function timestamp(value)
    if not value then return "not applicable" end
    return date("%Y-%m-%d %H:%M", value)
end

local function itemNameAndLevel(recipe)
    local getItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local name, level
    if getItemInfo then
        local itemName, _, _, _, minLevel = getItemInfo(recipe.outputItemID)
        name, level = itemName, minLevel
    end
    return name or recipe.name or ("Item " .. recipe.outputItemID), level
end

local function displayName(recipe)
    local name = itemNameAndLevel(recipe)
    return name
end

local function createText(parent, width, justify)
    local text = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    text:SetWidth(width - 6)
    text:SetJustifyH(justify or "LEFT")
    text:SetWordWrap(false)
    return text
end

local function showItemTooltip(row)
    if not row.recipe then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    if GameTooltip.SetItemByID then
        GameTooltip:SetItemByID(row.recipe.outputItemID)
    else
        GameTooltip:SetHyperlink("item:" .. row.recipe.outputItemID)
    end
    local _, _, _, source, updated = PP.Calculations.EvaluateRecipe(row.recipe)
    GameTooltip:AddLine("PotionProfit", 0.4, 0.9, 1)
    GameTooltip:AddDoubleLine("Price source", source or "No price", 1, 1, 1, 1, 0.82, 0)
    GameTooltip:AddDoubleLine("Updated", timestamp(updated), 1, 1, 1, 0.8, 0.8, 0.8)
    GameTooltip:Show()
end

local function createRow(parent, index)
    local row = CreateFrame("Button", nil, parent)
    row:SetHeight(ROW_HEIGHT)
    row:SetPoint("TOPLEFT", 8, -((index - 1) * ROW_HEIGHT))
    row:SetPoint("RIGHT", -24, 0)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(19, 19)
    row.icon:SetPoint("LEFT", 1, 0)
    row.fields = {}
    local x = 25
    for columnIndex, column in ipairs(columns) do
        local width = column.width
        if columnIndex == 1 then width = width - 25 end
        local field = createText(row, width, columnIndex == 1 and "LEFT" or "RIGHT")
        field:SetPoint("LEFT", x, 0)
        row.fields[column.key] = field
        x = x + width
    end
    row:SetScript("OnEnter", showItemTooltip)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row:SetScript("OnClick", function(self) UI.ShowDetails(self.recipe) end)
    return row
end

function UI.ApplyPosition()
    if not UI.frame then return end
    UI.frame:ClearAllPoints()
    UI.frame:SetPoint(PP.db.point, UIParent, PP.db.relativePoint, PP.db.x, PP.db.y)
end

local function savePosition(frame)
    local point, _, relativePoint, x, y = frame:GetPoint(1)
    PP.db.point, PP.db.relativePoint, PP.db.x, PP.db.y = point, relativePoint, x, y
end

local function setFilter(value)
    PP.db.filter = value
    UI.offset = 0
    PP.Professions.RefreshKnownRecipes()
    UI.Refresh()
end

local function createHeader(parent)
    local x = 8
    for index, column in ipairs(columns) do
        local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
        button:SetSize(column.width - 2, 22)
        button:SetPoint("TOPLEFT", x, 0)
        button:SetText(column.title)
        button:SetScript("OnClick", function()
            if PP.db.sortKey == column.key then
                PP.db.sortAscending = not PP.db.sortAscending
            else
                PP.db.sortKey = column.key
                PP.db.sortAscending = true
            end
            UI.Refresh()
        end)
        UI.headers = UI.headers or {}
        UI.headers[index] = button
        x = x + column.width
    end
end

function UI.Create()
    if UI.frame then return end
    local frame = CreateFrame("Frame", "PotionProfitDashboard", UIParent, "BasicFrameTemplateWithInset")
    frame:SetSize(920, 642)
    frame:SetFrameStrata("HIGH")
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); savePosition(self) end)
    frame.TitleText:SetText("PotionProfit")
    frame.CloseButton:SetScript("OnClick", function() PP.SetDashboardVisible(false, true) end)
    table.insert(UISpecialFrames, frame:GetName())
    UI.frame = frame
    UI.ApplyPosition()

    local search = CreateFrame("EditBox", nil, frame, "SearchBoxTemplate")
    search:SetSize(210, 24)
    search:SetPoint("TOPLEFT", 18, -35)
    search:HookScript("OnTextChanged", function(self)
        UI.search = self:GetText():lower()
        UI.offset = 0
        UI.Refresh()
    end)
    UI.searchBox = search

    local all = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    all:SetSize(118, 24)
    all:SetPoint("LEFT", search, "RIGHT", 8, 0)
    all:SetText("All supported")
    all:SetScript("OnClick", function() setFilter("all") end)
    UI.allButton = all

    local known = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    known:SetSize(118, 24)
    known:SetPoint("LEFT", all, "RIGHT", 4, 0)
    known:SetText("I can craft")
    known:SetScript("OnClick", function() setFilter("known") end)
    UI.knownButton = known

    local listed = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    listed:SetSize(118, 24)
    listed:SetPoint("LEFT", known, "RIGHT", 4, 0)
    listed:SetText("Last AH scan")
    listed:SetScript("OnClick", function() setFilter("listed") end)
    UI.listedButton = listed

    local scan = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    scan:SetSize(145, 24)
    scan:SetPoint("TOPRIGHT", -18, -35)
    scan:SetText("Scan / Refresh Prices")
    scan:SetScript("OnClick", function()
        if PP.Auction.scanning then PP.Auction.Cancel() else PP.Auction.StartScan() end
    end)
    UI.scanButton = scan

    local levelLabel = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    levelLabel:SetPoint("TOPLEFT", 18, -70)
    levelLabel:SetText("Required level")
    UI.levelButtons = {}
    for index, filter in ipairs(levelFilters) do
        local key = filter.key
        local button = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
        button:SetSize(82, 22)
        button:SetPoint("TOPLEFT", 111 + (index - 1) * 86, -64)
        button:SetText(filter.label)
        button:SetScript("OnClick", function()
            PP.db.levelFilter = key
            UI.offset = 0
            UI.Refresh()
        end)
        UI.levelButtons[key] = button
    end

    UI.categoryButtons = {}
    local categoryX = 475
    local function addCategoryButton(key, label, width)
        local button = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
        button:SetSize(width, 22)
        button:SetPoint("TOPLEFT", categoryX, -64)
        button:SetText(label)
        button:SetScript("OnClick", function()
            PP.db.categoryFilter = key
            UI.offset = 0
            UI.Refresh()
        end)
        UI.categoryButtons[key] = button
        categoryX = categoryX + width + 4
    end
    addCategoryButton("all", "All types", 66)
    for _, category in ipairs(PP.Auction.categories) do
        addCategoryButton(category.key, category.label, category.key == "foodDrink" and 94 or 58)
    end

    local fees = frame:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    fees:SetPoint("TOPLEFT", 18, -92)
    fees:SetText("Profit includes a 5% AH sale fee. Deposits are excluded (refundable upfront cash).")
    UI.feeText = fees

    local status = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    status:SetPoint("TOPRIGHT", -18, -92)
    status:SetWidth(320)
    status:SetJustifyH("RIGHT")
    UI.status = status

    local header = CreateFrame("Frame", nil, frame)
    header:SetPoint("TOPLEFT", 10, -111)
    header:SetPoint("TOPRIGHT", -10, -111)
    header:SetHeight(22)
    createHeader(header)

    local list = CreateFrame("Frame", nil, frame)
    list:SetPoint("TOPLEFT", 10, -137)
    list:SetPoint("TOPRIGHT", -10, -137)
    list:SetHeight(ROW_COUNT * ROW_HEIGHT)
    list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel", function(_, delta)
        UI.offset = math.max(0, math.min(math.max(0, #UI.view - ROW_COUNT), UI.offset - delta * 3))
        if UI.scrollBar then UI.scrollBar:SetValue(UI.offset) end
        UI.RenderRows()
    end)
    UI.list = list
    local scrollBar = CreateFrame("Slider", nil, list, "UIPanelScrollBarTemplate")
    scrollBar:SetPoint("TOPRIGHT", -3, -16)
    scrollBar:SetPoint("BOTTOMRIGHT", -3, 16)
    scrollBar:SetMinMaxValues(0, 0)
    scrollBar:SetValueStep(1)
    scrollBar:SetValue(0)
    scrollBar:SetScript("OnValueChanged", function(_, value)
        UI.offset = math.floor(value + 0.5)
        UI.RenderRows()
    end)
    UI.scrollBar = scrollBar
    for index = 1, ROW_COUNT do UI.rows[index] = createRow(list, index) end

    local detail = CreateFrame("Frame", nil, frame)
    detail:SetPoint("TOPLEFT", 14, -513)
    detail:SetPoint("BOTTOMRIGHT", -14, 15)
    local detailBackground = detail:CreateTexture(nil, "BACKGROUND")
    detailBackground:SetAllPoints()
    detailBackground:SetColorTexture(0.03, 0.03, 0.03, 0.72)
    local detailText = detail:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    detailText:SetPoint("TOPLEFT", 10, -9)
    detailText:SetPoint("BOTTOMRIGHT", -10, 8)
    detailText:SetJustifyH("LEFT")
    detailText:SetJustifyV("TOP")
    detailText:SetWordWrap(true)
    detailText:SetText("Click a consumable to see its price source and any supported recipe.")
    UI.detailText = detailText

    frame:Hide()
    UI.UpdateScanStatus()
end

function UI.AttachAuctionToggle()
    if UI.toggle or not AuctionHouseFrame then return end
    local button = CreateFrame("Button", "PotionProfitAuctionToggle", AuctionHouseFrame, "UIPanelButtonTemplate")
    button:SetSize(105, 22)
    button:SetPoint("TOPRIGHT", AuctionHouseFrame, "TOPRIGHT", -42, -31)
    button:SetText("PotionProfit")
    button:SetScript("OnClick", function() PP.SetDashboardVisible(not UI.frame:IsShown(), true) end)
    UI.toggle = button
end

local function buildEntry(recipe, name, requiredLevel)
    local calculation, ingredients, salePrice, saleSource, saleUpdated, browseMinimum, ingredientCost =
        PP.Calculations.EvaluateRecipe(recipe)
    local stock = PP.Auction.quantities[recipe.outputItemID]
    local costPerUnit
    if calculation then
        costPerUnit = calculation.costPerPotion
    elseif recipe.outputQuantity and ingredientCost then
        costPerUnit = ingredientCost / recipe.outputQuantity
    end
    return {
        recipe = recipe,
        name = name,
        requiredLevel = requiredLevel,
        salePrice = salePrice,
        listedQuantity = stock and stock.total,
        partialQuantity = stock and stock.partial,
        saleSource = saleSource,
        saleUpdated = saleUpdated,
        ingredientDetails = ingredients,
        browseMinimum = browseMinimum,
        outputQuantity = recipe.outputQuantity,
        costPerPotion = costPerUnit,
        profitPerPotion = calculation and calculation.profitPerPotion,
        margin = calculation and calculation.margin,
        calculation = calculation,
    }
end

local function compare(a, b)
    local key = PP.db.sortKey
    local first, second = a[key], b[key]
    if first == nil and second ~= nil then return false end
    if first ~= nil and second == nil then return true end
    if first == nil and second == nil then
        first, second = a.name:lower(), b.name:lower()
    elseif type(first) == "string" then
        first, second = first:lower(), second:lower()
    end
    if first == second then return a.name:lower() < b.name:lower() end
    if PP.db.sortAscending then return first < second else return first > second end
end

function UI.Refresh()
    if not UI.frame or not PP.db then return end
    wipe(UI.view)
    local query = UI.search or ""
    local categoryFilter = PP.db.categoryFilter or "all"
    if not UI.categoryButtons[categoryFilter] then categoryFilter = "all" end
    local levelFilter = levelFilters[1]
    for _, filter in ipairs(levelFilters) do
        if filter.key == PP.db.levelFilter then levelFilter = filter; break end
    end
    local function add(recipe)
        if categoryFilter ~= "all" and PP.Auction.GetItemCategory(recipe.outputItemID) ~= categoryFilter then
            return
        end
        local name, requiredLevel = itemNameAndLevel(recipe)
        local matchesSearch = query == "" or name:lower():find(query, 1, true) ~= nil
        local matchesKnown = PP.db.filter ~= "known" or PP.Professions.IsKnown(recipe.outputItemID)
        local matchesLevel = not levelFilter.min or (type(requiredLevel) == "number"
            and requiredLevel >= levelFilter.min and requiredLevel <= levelFilter.max)
        if matchesSearch and matchesKnown and matchesLevel then
            UI.view[#UI.view + 1] = buildEntry(recipe, name, requiredLevel)
        end
    end
    if PP.db.filter ~= "listed" then
        for _, recipe in ipairs(PP.Recipes) do add(recipe) end
    end
    if PP.db.filter ~= "known" then
        for itemID, recipe in pairs(PP.Auction.listed or {}) do
            if PP.db.filter == "listed" or not PP.CatalogByOutput[itemID] then add(recipe) end
        end
    end
    table.sort(UI.view, compare)
    UI.offset = math.min(UI.offset, math.max(0, #UI.view - ROW_COUNT))
    UI.scrollBar:SetMinMaxValues(0, math.max(0, #UI.view - ROW_COUNT))
    UI.scrollBar:SetValue(UI.offset)
    UI.RenderRows()
    if UI.selectedRecipe then
        UI.ShowDetails(UI.selectedRecipe)
    end
    UI.allButton:SetEnabled(PP.db.filter ~= "all")
    UI.knownButton:SetEnabled(PP.db.filter ~= "known")
    UI.listedButton:SetEnabled(PP.db.filter ~= "listed")
    for key, button in pairs(UI.levelButtons) do
        button:SetEnabled(key ~= levelFilter.key)
    end
    for key, button in pairs(UI.categoryButtons) do
        button:SetEnabled(key ~= categoryFilter)
    end
    if PP.db.filter == "known" and PP.Professions.status ~= "ready" then
        UI.status:SetText("Open Alchemy or Cooking to read learned recipes.")
    else
        UI.UpdateScanStatus()
    end
end

function UI.RenderRows()
    for index, row in ipairs(UI.rows) do
        local entry = UI.view[UI.offset + index]
        if entry then
            row.recipe = entry.recipe
            local texture = C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(entry.recipe.outputItemID)
            row.icon:SetTexture(texture or 134400)
            row.fields.name:SetText(entry.name)
            row.fields.requiredLevel:SetText(entry.requiredLevel == 0 and "None" or entry.requiredLevel or "?")
            row.fields.salePrice:SetText(money(entry.salePrice) .. (entry.browseMinimum and "*" or ""))
            row.fields.listedQuantity:SetText(entry.listedQuantity and
                (entry.listedQuantity .. (entry.partialQuantity and "+" or "")) or "-")
            row.fields.outputQuantity:SetText(entry.outputQuantity or "-")
            row.fields.costPerPotion:SetText(entry.outputQuantity and money(entry.costPerPotion) or "No recipe")
            row.fields.profitPerPotion:SetText(money(entry.profitPerPotion))
            row.fields.margin:SetText(entry.margin and string.format("%.1f%%", entry.margin) or "Unknown")
            local r, g, b = 0.75, 0.75, 0.75
            if entry.profitPerPotion then
                if entry.profitPerPotion >= 0 then r, g, b = 0.25, 1, 0.35 else r, g, b = 1, 0.3, 0.3 end
            end
            for _, field in pairs(row.fields) do field:SetTextColor(r, g, b) end
            row:Show()
        else
            row.recipe = nil
            row:Hide()
        end
    end
end

function UI.ShowDetails(recipe)
    if not recipe then return end
    UI.selectedRecipe = recipe
    local result, ingredients, salePrice, saleSource, saleUpdated, browseMinimum, ingredientCost =
        PP.Calculations.EvaluateRecipe(recipe)
    if not recipe.outputQuantity then
        UI.detailText:SetText(string.format("%s (item %d)\nSale: %s | %s | updated %s\nNo supported recipe. Crafting cost and profit are unknown.",
            displayName(recipe), recipe.outputItemID, money(salePrice), saleSource or "No price", timestamp(saleUpdated)))
        return
    end
    local lines = {
        string.format("|cffffffff%s|r  (item %d, makes %d)", displayName(recipe), recipe.outputItemID, recipe.outputQuantity),
        string.format("Sale: %s — %s — updated %s", money(salePrice), saleSource or "No price", timestamp(saleUpdated)),
        "Recipe ingredients:",
    }
    for _, ingredient in ipairs(ingredients or {}) do
        local name = C_Item and C_Item.GetItemInfo and C_Item.GetItemInfo(ingredient.itemID) or ingredient.name or ("Item " .. ingredient.itemID)
        lines[#lines + 1] = string.format("  %d × %s: %s each — %s — updated %s", ingredient.quantity, name,
            money(ingredient.unitPrice), ingredient.source or "No price", timestamp(ingredient.updatedAt))
    end
    if result then
        lines[#lines + 1] = string.format("Batch: cost %s; revenue %s; fee %s; profit %s (%.1f%% margin)",
            money(result.ingredientCost), money(result.revenue), money(result.fee), money(result.profitBatch), result.margin or 0)
    else
        if ingredientCost ~= nil then
            lines[#lines + 1] = "Batch cost: " .. money(ingredientCost)
        end
        if browseMinimum then
            lines[#lines + 1] = "Margin pending: the browse minimum (*) needs a confirmed unit buyout."
        else
            lines[#lines + 1] = "Result unknown: a required price or quantity is unavailable."
        end
    end
    UI.detailText:SetText(table.concat(lines, "\n"))
end

function UI.UpdateScanStatus()
    if not UI.status then return end
    UI.status:SetText(PP.Auction.status or "")
    UI.scanButton:SetText(PP.Auction.scanning and "Cancel Scan" or "Scan / Refresh Prices")
end
