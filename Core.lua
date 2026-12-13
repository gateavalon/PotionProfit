local addonName, PP = ...

PP.sessionID = tostring(time()) .. ":" .. tostring(math.random(100000, 999999))

function PP.SetDashboardVisible(visible, remember)
    visible = visible == true
    if remember then PP.db.visible = visible end
    if not PP.UI or not PP.UI.frame then return end
    if visible and PP.Auction.open then
        PP.UI.frame:Show()
        PP.UI.Refresh()
    else
        PP.UI.frame:Hide()
    end
end

local function printHelp()
    print("|cff67d5ffPotionProfit|r commands:")
    print("  /pp — toggle the dashboard while the Auction House is open")
    print("  /pp scan — scan or refresh Auction House observations")
    print("  /pp reset — reset dashboard position")
    print("  /pp vendor ITEM_ID COPPER — set a per-unit vendor-price override")
    print("  /pp vendor ITEM_ID off — remove an override")
end

SLASH_POTIONPROFIT1 = "/potionprofit"
SLASH_POTIONPROFIT2 = "/pp"
SlashCmdList.POTIONPROFIT = function(message)
    local command, rest = (message or ""):match("^%s*(%S*)%s*(.-)%s*$")
    command = (command or ""):lower()
    if command == "" then
        PP.SetDashboardVisible(not PP.UI.frame:IsShown(), true)
    elseif command == "scan" then
        PP.Auction.StartScan()
    elseif command == "reset" then
        PP.ResetWindowPosition()
        print("PotionProfit: window position reset.")
    elseif command == "vendor" then
        local itemID, value = rest:match("^(%d+)%s+(%S+)$")
        itemID = tonumber(itemID)
        if itemID and value and value:lower() == "off" then
            PP.db.vendorOverrides[itemID] = nil
            print("PotionProfit: removed vendor override for item " .. itemID .. ".")
            PP.UI.Refresh()
        elseif itemID and tonumber(value) and tonumber(value) >= 0 then
            PP.db.vendorOverrides[itemID] = tonumber(value)
            print(string.format("PotionProfit: item %d vendor override set to %d copper each.", itemID, tonumber(value)))
            PP.UI.Refresh()
        else
            print("PotionProfit: use /pp vendor ITEM_ID COPPER, or /pp vendor ITEM_ID off")
        end
    else
        printHelp()
    end
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("AUCTION_HOUSE_SHOW")
frame:RegisterEvent("AUCTION_HOUSE_CLOSED")
frame:RegisterEvent("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
frame:RegisterEvent("ITEM_SEARCH_RESULTS_UPDATED")
frame:RegisterEvent("ITEM_SEARCH_RESULTS_ADDED")
frame:RegisterEvent("COMMODITY_SEARCH_RESULTS_UPDATED")
frame:RegisterEvent("COMMODITY_SEARCH_RESULTS_ADDED")
pcall(frame.RegisterEvent, frame, "AUCTION_HOUSE_NEW_RESULTS_RECEIVED")
for _, event in ipairs({ "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AUCTION_HOUSE_BROWSE_RESULTS_ADDED",
    "AUCTION_HOUSE_BROWSE_FAILURE" }) do
    pcall(frame.RegisterEvent, frame, event)
end
pcall(frame.RegisterEvent, frame, "TRADE_SKILL_SHOW")
pcall(frame.RegisterEvent, frame, "TRADE_SKILL_LIST_UPDATE")
pcall(frame.RegisterEvent, frame, "GET_ITEM_INFO_RECEIVED")
pcall(frame.RegisterEvent, frame, "ITEM_DATA_LOAD_RESULT")
frame:SetScript("OnEvent", function(_, event, ...)
    if event == "ADDON_LOADED" then
        if ... ~= addonName then return end
        PP.InitializeSettings()
        PP.UI.Create()
        PP.Auction.InstallSearchGuard()
    elseif event == "PLAYER_LOGIN" then
        local version, build, _, interfaceVersion = GetBuildInfo()
        PP.clientBuild = version or build
        PP.clientInterface = interfaceVersion
        if interfaceVersion ~= 16001 then
            print(string.format("|cffffa000PotionProfit: this catalog targets interface 16001; this client reports %s.|r", tostring(interfaceVersion)))
        end
        PP.Professions.RefreshKnownRecipes()
    elseif event == "AUCTION_HOUSE_SHOW" then
        PP.Auction.open = true
        PP.Auction.status = "Ready. Cached values are labelled cached until refreshed."
        PP.UI.AttachAuctionToggle()
        PP.SetDashboardVisible(PP.db.visible, false)
        PP.UI.UpdateScanStatus()
    elseif event == "AUCTION_HOUSE_CLOSED" then
        PP.Auction.open = false
        PP.Auction.observationID = nil
        if PP.Auction.scanning then PP.Auction.Cancel("Scan stopped: Auction House closed.") end
        PP.SetDashboardVisible(false, false)
    elseif event == "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" then
        PP.Auction.ProcessQueue()
    elseif event:find("^AUCTION_HOUSE_BROWSE_") then
        PP.Auction.HandleBrowse(event, ...)
    elseif event == "AUCTION_HOUSE_NEW_RESULTS_RECEIVED"
        or event == "ITEM_SEARCH_RESULTS_UPDATED" or event == "ITEM_SEARCH_RESULTS_ADDED"
        or event == "COMMODITY_SEARCH_RESULTS_UPDATED" or event == "COMMODITY_SEARCH_RESULTS_ADDED" then
        PP.Auction.HandleResults(event, ...)
    elseif event == "TRADE_SKILL_SHOW" or event == "TRADE_SKILL_LIST_UPDATE" then
        PP.Professions.RefreshKnownRecipes()
        PP.UI.Refresh()
    elseif event == "GET_ITEM_INFO_RECEIVED" or event == "ITEM_DATA_LOAD_RESULT" then
        PP.UI.Refresh()
    end
end)
