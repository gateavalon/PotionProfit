# PotionProfit for World of Warcraft: Forever

PotionProfit adds a movable consumable price and crafting-profit dashboard beside the Auction House. It is built for the Forever client reporting interface `16001` and was developed against the locally installed `1.60.1.71346` build.

## Install

1. Exit World of Warcraft.
2. Copy the entire `PotionProfit` folder to `World of Warcraft/_forever_/Interface/AddOns/`.
3. The final path must be `_forever_/Interface/AddOns/PotionProfit/PotionProfit.toc` (not a doubly nested folder).
4. Start Forever and enable **PotionProfit** on the character-selection AddOns screen.

## Controls

- Opening the Auction House shows the dashboard if its saved visibility preference is on.
- The **PotionProfit** button on the Auction House toggles it. Closing the Auction House always hides it without changing the preference.
- Drag the title bar to move it. Position, visibility, selected filter, sort, vendor overrides, and observed prices use per-character SavedVariables.
- Search filters localized display names. Column headings sort; click the same heading again to reverse direction. Click a row for recipe quantities, price source, and observation time. Hover a row for its item tooltip.
- **AH Qty** shows units listed at the last scan, including bid-only stacks. Click the heading to sort. A dash means no count is available, zero means none were found, and a trailing `+` marks a partial count. Counts reset when you start a scan or reload the UI. Refresh to check for changes.
- **Required level** filters by the character level needed to use the item. Choose **All levels**, **1–30**, **31–45**, or **46+**. Items without a level requirement appear in **1–30**. Items still loading are visible under **All levels** and enter their range when the client supplies their required level. The **Req. Lv** column also sorts by required level. Your range selection is saved per character.
- Choose **All types**, **Potions**, **Elixirs**, **Flasks**, or **Food & Drink** to filter the dashboard by Auction House category. The category filter works alongside required level and search. Your selection is saved per character. Each price scan still covers all four categories.
- **Scan / Refresh Prices** browses **Potions**, **Elixirs**, **Flasks**, and **Food & Drink** separately and requests every page the server offers. It prioritizes the selected recipe's ingredients and listed buyout, then prices other listed recipes before items without recipes. **Last AH scan** shows the items discovered on this login.
- **Cost / unit** is the cost of one batch of ingredients divided by the number produced. It appears when there are enough priced ingredients for the batch, even if the finished item has no confirmed buyout yet. Click the row to see the batch cost and ingredient price sources.
- The scanner uses the Auction House's shared browse results. Starting a scan can replace the visible browse results. Starting another browse search stops the scan, while an individual item search pauses it briefly. PotionProfit leaves the search text alone and never purchases or posts.
- Coverage follows the server's four consumable categories. A failed category does not stop the other categories from scanning. PotionProfit reports partial coverage and names incomplete categories in chat. If the browse API is missing or all results are empty and one or more categories fail, PotionProfit falls back to scanning catalog items and labels that fallback.
- `/pp`, `/pp scan`, and `/pp reset` provide keyboard access.

## Pricing and calculations

The scanner uses Forever's modern `C_AuctionHouse` API, not the original 1.12 API. Commodity `unitPrice` is used directly. For non-commodities, unit price is `buyoutAmount / stack quantity`; auctions without a usable buyout are ignored. Price tiers are sorted cheapest first. Ingredient pricing consumes enough quantity from the cheapest tier, then the next tier, and so on. If observed supply cannot fill the batch, the result is **No price**, not zero.

PotionProfit stores price observations in per-character SavedVariables. Prices received in the current scan are labelled **Live scan**. Earlier observations are labelled **Cached observation** with their timestamps. The list of discovered consumables is rebuilt on the next scan after `/reload`. Partial result sets are explicitly labelled `(partial)`. “No price” indicates that a usable price or sufficient observed supply is unavailable.

A price with an asterisk is the Auction House browse minimum. It stays visible if the item lookup times out. Auction House browse results can omit the information needed to verify a per-unit buyout, so PotionProfit excludes that figure from crafting margin calculations.

Calculations use:

- ingredient cost per batch = sum of quantity × weighted unit cost;
- revenue per batch = potion unit price × output quantity;
- estimated profit per batch = revenue − ingredient cost − sale fee;
- profit per potion = batch profit ÷ output quantity;
- margin = batch profit ÷ revenue × 100.

The visible fee assumption is **5% of gross sale revenue**, rounded down to copper. The client does not expose the final sale cut before an auction sells, so this is an explicit assumption rather than an API quote. Refundable listing deposits are excluded from profit and are not estimated; they remain an upfront cash requirement.

Vendor-sold ingredients default to Auction House observations because Forever vendor prices and availability can vary. To use a known vendor price, set a per-unit copper override with `/pp vendor ITEM_ID COPPER` (for example, `/pp vendor 3371 4`). Remove it with `/pp vendor ITEM_ID off`. Overrides are shown as **Vendor override**, are saved per character, and apply only to ingredients—not potion sale prices. This avoids silently hard-coding unverified vendor values.

## Recipe coverage and known limitations

`Data.lua` is intentionally separate. Its 67 item-ID recipes correspond to the potion outputs in the `Recovery Potions` and `Potions` categories of Forever client-data build `1.60.1.71346`, verified on 10 December 2026. The non-potion **Oil of Immolation** entry is excluded. `Potion of Poison Cleansing`, `Potion of Predatory Senses`, and `Potion of Demon Slaying` were present in an older recipe table but absent from the current build's potion categories, so they are not silently included.

`ConsumableRecipes.lua` adds 62 elixir, 9 flask and 120 Cooking recipes, using output IDs, reagent IDs and quantities cross-checked against the locally installed OneForAll Forever data tables. It includes Flask of Supreme Power (item 13512). Cooking camp objects are excluded. Items without a supported recipe can still appear in scan results with an auction price.

Client data confirms that a recipe record exists. Availability can differ by realm. **I can craft** reads learned Alchemy and Cooking recipes via `C_TradeSkillUI` and matches item IDs. Open each profession once after login to populate the filter. Recipe output quantities are stored per recipe.

Other limitations:

- Auction House result APIs expose observations, not guaranteed executable future prices. Listings may sell between scan and purchase.
- A timeout with results retains the observed prices as partial. A timeout without results leaves any previous price cached.
- The scan never buys the exact set of auctions, so its weighted cost is an estimate.
- Forever can change APIs or recipe records without changing the `16001` interface number. A newer build should be checked before claiming catalog completeness.
- The addon uses only in-client APIs and has no external application or website dependency.
