# Tome of Forever API

Other addons can use Tome of Forever's data through `TomeOfForever.API`, without reading its internals.

```lua
local C = TomeOfForever and TomeOfForever.API
if C and C.version >= 1 and C.IsReady() then
  local recipes = C.GetRecipesFor(14154)          -- { 18456 }
end
```

Add `TomeOfForever` to your toc's `## OptionalDeps` so it loads first.

## Rules

- **Version.** `API.version` is `1`. New functions or new fields keep the number. Changed behavior raises it. Check `version >= 1`, not `== 1`.
- **Read-only.** Only `OpenItem` and `AddGoal` change anything.
- **Copies.** Every table you get is a fresh copy. You can keep it or change it.
- **IDs.** Items, recipes, NPCs, objects and quests use the game's IDs. A recipe ID is the crafting spell's ID.
- **Bad input** (not a positive whole number) returns `nil`, or `false` for the yes/no calls. Calls never throw.
- **Ready.** `IsReady()` is false when TOF's database addon is missing or too old. The other calls then return `nil`.

## Functions

### `IsReady() -> boolean`
True when TOF's database addon is loaded and supports the contract Tome of Forever needs (4).

### `GetRecipesFor(itemID) -> recipeIDs | nil`
Every recipe that creates the item, for example `{ 18456 }` for Truefaith Vestments. Returns `nil` when nothing crafts it.

### `GetReagents(recipeID) -> reagents, recipe | nil`
- `reagents`: `{ {itemID, count}, ... }` for one craft.
- `recipe`:

| field | meaning |
|---|---|
| `itemID`, `count` | what one craft makes |
| `skillLineID`, `skillName` | the profession, e.g. `197`, `"Tailoring"` |
| `rank` | skill needed to learn it. `nil` for trainer recipes, whose requirement isn't in the client tables |
| `yellow`, `grey` | skill where it turns yellow, and where it stops giving skill-ups |
| `cooldown` | seconds, or `nil` |
| `taughtBy` | item IDs of the patterns that teach it, or `nil` |
| `known` | whether this character knows it (see `IsRecipeKnown`) |
| `name` | the recipe's name |

### `GetReagentTree(itemID, count, expandAll) -> tree, totals | nil`
The reagents for `count` of the item (default `1`), broken down recursively.

- Bags and bank count as **have**. They come from one shared pool, so an item used in two branches isn't counted twice.
- A crafted reagent is broken down only for what you **lack**.
- By default, a crafted reagent is broken down when it uses the same profession as its parent, or when you know its recipe. Items whose real source is gathering, or a drop with only a transmute (Essence of Water), stay closed. This matches the item page. `expandAll = true` breaks down every crafted reagent, transmutes included. Loops such as transmute circles are never followed.
- `tree`: `{ itemID, need, have, lack, recipeID?, crafts?, yield?, reagents = { tree, ... } }`. At the top, `have = 0`: it is the thing you want to make.
- `totals`: `{ [itemID] = { need, have, lack } }` over the leaves, meaning what is left to gather or buy.
- Returns `nil` when nothing crafts the item.

### `GetSources(itemID) -> sources | nil`
Where an item comes from, from TOF's database:

```lua
{ drops = {npcIDs}, objects = {objectIDs}, vendors = {npcIDs}, quests = {questIDs},
  containers = {itemIDs}, startsQuest = questID or nil, recipes = {recipeIDs} or nil }
```

### `GetPrice(itemID) -> copper | nil`
The AH price from Auctionator's last scan. Returns `nil` without Auctionator, or when it has no price for the item.

### `IsRecipeKnown(recipeID) -> boolean`
Whether this character knows the recipe. Tome of Forever learns this when the character opens that profession's window. Until then the answer is `false`.

### `OpenItem(itemID) -> boolean`
Opens the item's page in the Tome of Forever window.

### `AddGoal(itemID, count) -> boolean`
Adds the item (count defaults to 1) to this character's Planner: its reagents join the Planner's shopping list and the tracker on the screen. If the item is already planned, its count goes up. When bags and bank hold the count, the item leaves the Planner. (The name stays `AddGoal` so version 1 callers keep working.)

## Data

- Recipes: the WoW Forever client tables for build 1.60.1.71139, from wago.tools. `tools/gen_recipes.py` generates them.
- Prices: Auctionator's public API, when it is installed.
