local _, PP = ...

PP.Professions = { known = {}, status = "not-read" }
local Prof = PP.Professions

local function itemIDFromLink(link)
    local value = link and link:match("item:(%d+)")
    return value and tonumber(value)
end

function Prof.RefreshKnownRecipes()
    local api = C_TradeSkillUI
    if not api or type(api.GetAllRecipeIDs) ~= "function" then
        Prof.status = "unavailable"
        return
    end
    local function safeCall(fn, ...)
        if type(fn) ~= "function" then return nil end
        local ok, value = pcall(fn, ...)
        if ok then return value end
    end
    if safeCall(api.IsTradeSkillLinked) or safeCall(api.IsTradeSkillGuild)
        or safeCall(api.IsTradeSkillGuildMember) or safeCall(api.IsNPCCrafting) then
        return
    end
    local recipeIDs = safeCall(api.GetAllRecipeIDs)
    if type(recipeIDs) ~= "table" or #recipeIDs == 0 then
        if Prof.status ~= "ready" then Prof.status = "open-profession" end
        return
    end
    local baseInfo = safeCall(api.GetBaseProfessionInfo)
    local professionID = type(baseInfo) == "table" and baseInfo.professionID or nil
    if professionID ~= 171 and professionID ~= 185 then
        -- Some Forever builds do not return the parent skill line here.
        professionID = nil
        for _, recipeID in ipairs(recipeIDs) do
            local recipe = PP.CatalogByOutput[PP.RecipeSpellToOutput[recipeID]]
            if recipe then
                professionID = recipe.professionID or 171
                break
            end
        end
    end
    if not professionID then return end
    local catalogIDs = PP.CatalogByOutput or {}
    local learnedOutputs = {}
    local readLearnedFlag = false
    for _, recipeID in ipairs(recipeIDs) do
        local mappedOutput = PP.RecipeSpellToOutput and PP.RecipeSpellToOutput[recipeID]
        local learned = false
        if type(api.GetRecipeInfo) == "function" then
            local info = safeCall(api.GetRecipeInfo, recipeID)
            if type(info) == "table" and type(info.learned) == "boolean" then readLearnedFlag = true end
            learned = type(info) == "table" and info.learned == true
        end
        if learned then
            local outputID = mappedOutput
            if type(api.GetRecipeOutputItemData) == "function" then
                local data = safeCall(api.GetRecipeOutputItemData, recipeID)
                if type(data) == "table" then
                    outputID = outputID or data.itemID
                end
            end
            if not outputID and type(api.GetRecipeItemLink) == "function" then
                outputID = itemIDFromLink(safeCall(api.GetRecipeItemLink, recipeID))
            end
            local recipe = outputID and catalogIDs[outputID]
            if recipe and (recipe.professionID or 171) == professionID then
                learnedOutputs[outputID] = true
            end
        end
    end
    if not readLearnedFlag then return end
    Prof.known[professionID] = learnedOutputs
    Prof.status = "ready"
end

function Prof.IsKnown(outputItemID)
    local recipe = PP.CatalogByOutput[outputItemID]
    local learned = recipe and Prof.known[recipe.professionID or 171]
    return learned and learned[outputItemID] == true
end
