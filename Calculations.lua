local _, PP = ...

PP.Calculations = {}
local Calc = PP.Calculations

function Calc.SumIngredientCosts(ingredients, priceProvider)
    local total = 0
    local missing = false
    local details = {}
    for index, ingredient in ipairs(ingredients or {}) do
        local unitPrice, source, updatedAt = priceProvider(ingredient.itemID, ingredient.quantity)
        details[index] = {
            itemID = ingredient.itemID,
            quantity = ingredient.quantity,
            unitPrice = unitPrice,
            source = source,
            updatedAt = updatedAt,
            name = ingredient.name,
        }
        if unitPrice == nil then
            missing = true
        else
            total = total + (unitPrice * ingredient.quantity)
        end
    end
    if missing then return nil, details end
    return total, details
end

function Calc.Calculate(ingredientCost, saleUnitPrice, outputQuantity, feeRate)
    if ingredientCost == nil or saleUnitPrice == nil then
        return nil
    end
    outputQuantity = tonumber(outputQuantity)
    if not outputQuantity or outputQuantity <= 0 then
        return nil
    end
    feeRate = tonumber(feeRate) or 0
    local revenue = saleUnitPrice * outputQuantity
    local fee = math.floor(revenue * feeRate)
    local profitBatch = revenue - ingredientCost - fee
    return {
        ingredientCost = ingredientCost,
        outputQuantity = outputQuantity,
        costPerPotion = ingredientCost / outputQuantity,
        revenue = revenue,
        fee = fee,
        profitBatch = profitBatch,
        profitPerPotion = profitBatch / outputQuantity,
        margin = revenue > 0 and (profitBatch / revenue * 100) or nil,
    }
end

function Calc.EvaluateRecipe(recipe)
    local ingredientCost, ingredientDetails = Calc.SumIngredientCosts(recipe.ingredients, function(itemID, quantity)
        return PP.Auction.GetUnitCost(itemID, quantity)
    end)
    local salePrice, saleSource, saleUpdatedAt = PP.Auction.GetUnitCost(recipe.outputItemID, 1, true)
    if salePrice == nil then
        local browsePrice, browseSource, browseUpdatedAt = PP.Auction.GetBrowsePrice(recipe.outputItemID)
        if browsePrice ~= nil then
            return nil, ingredientDetails, browsePrice, browseSource, browseUpdatedAt, true, ingredientCost
        end
    end
    local result = Calc.Calculate(ingredientCost, salePrice, recipe.outputQuantity, PP.db.feeRate)
    return result, ingredientDetails, salePrice, saleSource, saleUpdatedAt, false, ingredientCost
end
