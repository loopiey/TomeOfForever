# Tome of Forever (TOF)

[CurseForge](https://www.curseforge.com/wow/addons/tome-of-forever) · [GitHub](https://github.com/loopiey/TomeOfForever)

*Formerly Compendium. Updating from it: delete the old `Compendium` and `Compendium_Drops` folders, and before you log in with Tome of Forever the first time, run `python tools/migrate_from_compendium.py` with the game closed to keep your Planner, bank and settings.*

An in-game database for **WoW Forever**. Look up any item, NPC, object or quest without alt-tabbing to a website: where it drops, who sells it, what it is crafted from, and how much of it you already have. When someone asks in chat, answer them with real item links in two clicks.

Type **`/db`** (or **`/tof`**) to open it.

## What it does

Open it with `/db` or the minimap button.

**Search everything.** Items, NPCs, objects and quests, by name or by ID (`#12345`). The chips filter by type.

**See where things come from.** Every item page lists its sources (hover the big icon at the top for the item's tooltip):
- gathered: Herbalism, Mining, Skinning or Disenchant, with the herb or ore nodes
- dropped by, with the chance per kill. Filter the list by Normal, Elite or Boss mobs. Hover a chance to see where it comes from: Wowhead's number (for quest items) when there is one, else the CMaNGOS server database.
- sold by, with the price (every vendor item, from the game's own item table) and the faction that can shop there; a vendor's page prices everything it sells
- quest reward
- found in a chest or container, with the chance per opening
- for a container (a crate, clam or lockbox): what's inside. From TOF's database, from the CMaNGOS database for the classic ones, and from openings: TOF remembers what you got each time you open one (for the account) and shares it with your guild, whose TOF adds it up (kept apart from yours, shown as "x of n" openings). That fills in Forever's own crates that no database knows.

Mobs in the split dungeons name their wing: Dire Maul East, West or North, Lower or Upper Blackrock Spire, Stratholme Live or Undead, Maraudon Orange, Purple or Inner (from the CMaNGOS database's spawn positions, see `tools/gen_wings.py`).

In the lists, a mob is a dot (red if hostile, green if friendly) with a gold ring when it is elite and a silver one when it is rare; the game's raid-marker skull, in red, marks a boss, a blue bag a vendor, a profession's icon its trainer. Alliance and Horde tags show their banner and color.

NPC pages show where the NPC stands, what it drops (with chances) or sells, and its quests. Quest pages show where the quest starts and ends, its objectives, its rewards and the quest chain. Click any row to keep going; Back takes you back. Click a list's heading (*Sold by*, *Reagent for*...) to fold it; it stays folded on every page until you click it again.

**Follow crafting chains.** A crafted item shows *Crafted from* as a tree with:
- how many of each reagent you need
- every way to get each one (Herbalism, Drop, Vendor, Alchemy...), the real source first
- how many you have in your bags and bank
- what it costs (vendor, or the auction house with Auctionator)

Click a reagent to open its page, or its arrow to open its own recipe in place, all the way down. Below the tree: the cost to buy everything, the cost to buy only what you lack, and what the item sells for. The page also shows the pattern that teaches the recipe, whether you know it, and what else the item is a reagent for.

Open each profession window once per character, and TOF remembers which recipes you know. It also reads each recipe's reagents from the window: where the game says something else than TOF's data (the server changed a recipe, or a patch came out before a TOF update), TOF uses the game's, and the item page says "Source: your profession window". Vendors you open are remembered too, so their prices show for what they sell.

**Plan items.** Press **Add to Planner** on an item's page and choose how many you want. A small tracker on your screen shows each planned item with how many you have (the count goes from red to green as you get there). Crafted items also list their reagents. An item leaves the Planner when you reach its count. The x removes it. Drag the tracker's title to move it; click its title to fold it.

**Plan it all in one list.** The **Planner** tab puts the reagents of everything you plan in one shopping list, sub-crafts broken down, in four groups:
- **Craft yourself**: recipes you know (unless buying the item costs less than its reagents)
- **Buy on the AH**: crafts you can't do, and things that cost less than farming them
- **Farm**: things that are worth more to farm than to buy
- **Vendor**: things a vendor sells at least as cheap as the AH

Each line shows need, have, what buying costs, the verdict, and one line why. Set **your gold per hour** in the title bar: the Planner buys when the AH price is lower than what the farming time is worth to you, and farms when it isn't. Farm times are rough estimates from the best drop chance (or how common a herb or vein is) and are always called "about". Check a line once it's handled: it leaves the totals, the share and the AH search. **Machines and fees:** some recipes on Forever need a camp machine nearby (Hide of the Wild: a Sewing Machine). Each profession has its own: Fermenter and Alchemy Laboratory, Anvil and Master Forge, Tanning Rack and Sewing Machine, Spinning Wheel and Loom, Arcane Forge, Anarchist's Workbench, Molten Foundry, Iron Oven, Plague Doctor's Laboratory. TOF learns which from the game (the recipe's tooltip, your profession window), and you can pick it on the item page ("Needs a machine"); the machine then shows under it with its own reagents behind the arrow, goes into the item's totals, and goes on the Planner list once unless you have one (with its reagents when you know its recipe). When someone crafts it for you, put their **crafter's fee** (per craft) in Add to Planner: it shows as Crafting fees under the list and in the item's totals. *Share list in chat* sends what you still need. *Search AH for "Buy"* searches the open auction house with Auctionator; away from the AH it makes an Auctionator shopping list named Tome of Forever for your next visit.

**Inventory.** The **Inventory** tab shows the bank and mailbox of every character on your account (and your other characters' bags), as you last saw them; pick a character by its name, in its class color. On WoW Forever characters are told apart by their full name (first name and surname). The amount comes first, beside the item. Click Amount, Name or Type to sort; again to flip. Keys on your keyring stay out of it. Saved: bags whenever they change, the bank each time you open it, the mailbox each time you open it. Mail shows when the first letter expires. *Have* counts this character's bags, bank and mail, even away from the bank (Settings: or every character's), and item tooltips in Tome of Forever list which of your other characters hold the item.

**Characters.** The **Characters** tab shows every character on your account: level, gold (and the total), professions with their skill, raid lockouts with the bosses down and when they reset, profession cooldowns, attunements (Molten Core and Onyxia, marked until they are out on Forever), and reputations. Each character's are read when you log in on it; click one for its own page. `/tof chars` opens it. Mail you send to your own characters counts as theirs at once (in the Planner, Inventory and here, gold included) until they open their mailbox, so you don't have to log in on them to update it.

**See it on the map.** *Show on map* on an item, NPC, object or quest page puts pins on the world map: small dots with a dark ring on a light disk, colored by what they are (red for mobs that drop it, teal for chests and objects, green for herbs, orange for ore), a gold ! where a quest starts and ? where it ends, and a blue bag, bigger than the dots, where a vendor stands. *Show on map* ticks every kind in the legend again. They show on the zone map, the continent map (Kalimdor, the Eastern Kingdoms) and the world map. In Settings the dots can become areas instead, soft patches that run together where a mob is common. On a crowded map every mob keeps its share of the pins, so none goes missing. The map opens on the zone where your chances add up best (each spawn counts its drop chance; a vendor or quest giver counts as a sure source), or on your own zone when it is at least half as good. It follows the legend: untick Vendor and it opens where the item drops. Hover a pin for who it is, how many spawn there and the drop chance; click it for a waypoint; shift-click it to put where it is in chat. Mobs inside a dungeon get one pin at the entrance. The legend in the map's corner turns each kind on or off, lists the zones with pins of the ticked kinds when the open map has none, and its x takes the pins off. The pins stay until you take them off, also after a reload.

**Welcome.** Click the window's name in its title bar for the Welcome page: what Tome of Forever does, as cards that lead to the tabs, and a link to the project's page. It opens by itself the first time. After that the window opens where you left it, with the page you had open, also after a restart. Its *Report a bug* card has the link for a bug report and your versions to paste in.

**Notifications.** The Notifications tab (with how many) lists what is worth a look now: reagents and items running low, no AH scan today, profession cooldowns (Mooncloth, transmutes) ready on any of your characters, price alerts, mail about to run out. Click one to go there, or its x to dismiss it until it changes (a price alert comes back if a later scan finds the item that cheap again); turn each kind on or off on the tab. Reagents: each class's spell reagents (a priest's Holy Candle, Sacred Candle and Light Feather, a mage's runes, a druid's seeds...); click one to set how many to keep with you and below how many to be told ("8 left, buy 32 to have 40"), per character. **Add an item** keeps anything else stocked the same way (food, water, arrows): type its name or shift-click it in your bags. **Buying at vendors:** when you open a vendor that sells one of them, TOF buys enough to have your "Keep with me" and says so in chat: when it's low (the default), always topped up, or off. A bell beside the minimap counts them with a red number and opens the tab; hover it for the list. Drag it anywhere, or lock it (Settings; the Planner tracker locks there too). `/tof notifs` opens the tab, `/tof bell reset` puts the bell back. They also show in chat when you log in (on the tab).

**Crafters.** The **Crafters** tab connects TOF players who craft for others. **List me as a crafter** (per character, off by default) with your fee and a note: when someone asks who can craft something you know, your TOF answers with your professions, fee, note and when its cooldown (Mooncloth, transmutes) is ready. On a crafted item's page, **Ask who can craft it** asks your guild; the crafters who answer are listed there, online first; click one to whisper them. **Post a request** puts it in front of every listed crafter who knows it for 2 hours, on their bell. Crafters heard from are kept for a month. The **trade helper** sits beside the trade window: what of your plan to hand a crafter (reagents, the machine, the fee), ticked off as it goes in. **Fees you paid** come from your trades (materials given, the crafted item back, gold paid) and show on the tab, on the item's page, and in Add to Planner ("Last time you paid 5g"). `/tof crafters` opens it.

**No raids yet.** No raid is out on Forever, so what drops in Molten Core, Onyxia's Lair, Blackwing Lair, Zul'Gurub, Ahn'Qiraj and Naxxramas is left out: item pages, the Planner, map pins, tooltips and chat shares.

**On every item tooltip.** Bags, bank, the auction house, loot, chat links: TOF adds what the Planner needs of it, which of your other characters hold it, its AH 7-day average, what it disenchants into (≈, its materials at their AH average), the best way to sell it (on the AH after the house's cut, to a vendor, or disenchanted) and what vendors sell it for (Settings: Tooltips and money). Money shows as gold, silver and copper coins, or as letters.

**Settings and keys.** The **Settings** tab holds every option: the minimap button, which click opens chat links, the *Answer with TOF* menu entry, the Planner tracker, your gold per hour, whether *Have* counts this character or all of them, the style, size, vendor icon and opacity of map pins, guild sharing and AH prices. Set keys in the game's Options > Keybindings > AddOns > Tome of Forever: open or close the window, open the Planner, and **look up the item under the mouse** (hover an item in your bags, the auction house or loot, press the key, and its page opens). A new install puts that last one on **Ctrl-D** if nothing else uses Ctrl-D; change it there anytime.

**With BiSFinder.** Item pages show where BiSFinder ranks the item for your talent tree and whether it is in your plan. In BiSFinder, right-click an item to open it here, shift-right-click to add it to the Planner.

**AH price history.** With Auctionator, TOF records every price each time you scan (a full scan or a search): several scans a day show the day's ups and downs, and older days are kept as a daily low and high for 90 days (30 or 180 in Settings). On first use it takes the days Auctionator already has. Each auction house keeps its own prices: your faction's, and the neutral one (Booty Bay, Gadgetzan, Everlook: TOF knows it by the zone you are in when the auction house opens). Auctionator itself mixes the neutral house into your faction's prices; TOF keeps them apart, and the Prices tab and the item panel let you pick which one you look at. Item pages show an **AH price** panel: the price now, the 7-day average and how far today is from it, the 30-day range, and a chart of each day's lowest price inside its low-to-high range (7, 30 or 90 days; hover a day for its numbers; click the panel's title to fold it). The **Prices** tab lists every item with a price: its change (now against the 7-day average), the 7-day and 30-day averages, the lowest and highest price ever seen (Min, Max) and the price now, each column sortable, with a name filter in its header, and filters for the Planner, items 10% or more below or above their average (only items priced on 3 or more days; for Above also 3 or more up for sale, and never grey items, so a lone overpriced auction isn't news), **Missing** (on the AH in the last 30 days but not in your last full scan: nobody sells them now, worth farming), and your alerts. An item that is only noise: **Hide from Prices** on its AH price panel takes it out of the lists (its prices are still kept); the *Hidden* filter lists them to bring back. The second row of filters is your own trading. **Sell now** lists what your characters have (bags, bank, mail) and the best way to turn each into gold: the AH after its cut (5%, neutral houses 15%), a vendor, or disenchanting; *Wait* when the AH pays 10% or more under its average now, *Keep* for what the Planner needs and the reagents you stock. **Vendor flips** lists what vendors sell for 10% or more under what the AH pays after its cut. **Bought** lists what you bought at every auction house in columns (Amount, Item, Each, Total, who bought it from whom, Date; sortable), with what you spent in the last day, week and in all. Several identical stacks bought together count as several purchases. **Sold** lists what you sold the same way, plus what you got after the house's cut and who bought it, read from the "Auction successful" mails when you open the mailbox; an item's page shows what you paid for it. **Profit** puts what you sold against what you paid for it, per item, with what you earned and spent in the last 7 and 30 days and in all, and the gold on all your characters day by day. What you buy waits in your mailbox, so it counts as yours at once. The auction houses show in their colors: Alliance blue, Horde red, Neutral purple. `/db prices` opens it.

**Your crafts.** The Prices tab's *Your crafts* filter lists what you can make (the recipes this character knows) with the profit: the AH price of what it makes against what its materials cost, the cheaper of vendor and AH for each. The + on a row adds one to the Planner; the Planner's *Search AH* then makes an Auctionator shopping list of the materials to buy.

**Price alerts.** Type a price in *Alert below* under an item's AH price panel; the red x beside it clears it. When a scan finds the item at or below it, TOF says so in chat and on the Notifications tab, until a later scan of that auction house finds it above your price or not at all; the Prices tab lists your alerts under *Alerts*.

**Answer in chat.** *Share in chat* writes a ready answer with real item links into your chat box: Whisper, Party, Raid, Guild, Say, or the chat box you have open. You press Enter. A recipe fits in one line when it can; a long one takes a few, and the next line opens after you send one. Addons can't send chat lines on Forever, so the last step is always yours.

**Coming soon.** The **Coming soon** tab (`/db soon`) lists Forever's items that are in the game files but that nobody has seen in the game yet, as a table you can sort by name, type, item level and required level: weapons, armor, recipes, quest items and the rest, all classes or only yours. Search finds them too. Blizzard ships what isn't out yet in the client, its details encrypted until the server sends the key; TOF asks the server about the locked ones once a day, a few a second, and one that becomes readable joins the table, tagged *Revealed*. An item moves to *Out now* once it is seen: an AH price, a bag, a vendor, your loot, a chat link, or other TOF players' finds. **This patch** lists what the newest client build changed on items against the one before: new, removed, and changed (item level, binding, vendor prices, stats...). **Raid loot** lists every boss TOF knows loot of, by instance, with how often each item dropped: your kills and what TOF players shared. Forever's client doesn't say what a boss gave, so TOF reads the boss's corpse when you loot it (it learns which NPC is the boss from the boss frames, or from the corpse you loot right after the kill).

**Your drop rates.** TOF counts your kills and what each corpse had, per NPC: item pages show *Your drops* ("17 of 120 · 14%") and *TOF players' drops*, NPC pages what they dropped for you. A percent shows from 5 kills; fewer say only "1 of 1 kill", listed after the others. A kill counts when you loot the corpse or see a mob you tagged die (target, mouse, nameplates); Forever closes the combat log to addons, so kills you neither see nor loot aren't counted. Skinning a corpse or pickpocketing adds nothing.

**Writs.** The **Writs** tab (`/db writs`) lists the Craftsman's Writs: what each asks for, what those items cost (the cheaper of vendor and AH), the writ's own AH price, the reputation it gives (Journeyman 175, Expert 225, Artisan 300 with the Azeroth Commerce Authority or Durotar Supply and Logistics) and who takes it. Each writ counts once per character, so the list starts on the ones this character hasn't done, read from the game at login; filter by profession and tier, or search by name. An item's tooltip says whether you did a writ and which of your characters haven't. How many items a writ asks for isn't in the game files: TOF reads it from your quest log while you hold the writ, and Share your finds passes it on. **Waylaid Crates** (`/db crates`) shows each crate kind's bundles (any one fills it) with what each costs and what you have: *Cheapest*, or *Ready* when you have enough. The tooltip of a labeled crate says its cheapest fill.

**Share your finds.** TOF keeps what you see that its data has no source for: Forever items you loot (and from which NPC or chest), boss kills and the loot each gave (and in which instance), your drops from NPCs you killed 3 or more times (grey items left out), vendor prices, recipes the profession window reads differently, items revealed to you, how many items writs ask for, quest rewards TOF's database doesn't list (read from the quest window when you pick up or turn in a quest). *Share your finds* on the Coming soon tab makes one line; paste it in the [Share your finds form](https://github.com/loopiey/TomeOfForever/issues/new?template=finds.yml) on GitHub. A workflow adds everyone's up (`tools/ingest_finds.py`, into `tools/finds.json`) and opens a pull request with the new data. No character or realm names are in the line.

**From chat to TOF.**
- Shift-click an item or quest link in chat (with the chat box closed) to open it here.
- Right-click a player's name in chat and pick **Answer with TOF**: *Share* then whispers them.

## Commands

| Command | What it does |
|---|---|
| `/db` | open or close the window |
| `/db <name>` | search for it |
| `/db [item link]` | open that item: type `/db `, then shift-click the item (quest links work too) |
| `/db plan` | open the Planner |
| `/db inventory` (or `/db bank`) | the Inventory tab: bags, bank and mail on every character |
| `/db map clear` | take TOF's pins off the world map |
| `/db prices` | the Prices tab, and how much AH price history is recorded |
| `/db soon` | Coming soon: items in the game files nobody has seen yet, and your finds to share |
| `/db writs` / `crates` | the Writs tab: Craftsman's Writs, or Waylaid Crates |
| `/db settings` | the Settings tab |
| `/db plan show` / `hide` | show or hide the Planner tracker on your screen |
| `/db plan clear` | remove everything from the Planner |
| `/db mod shift` / `alt` / `ctrl` / `none` | which key + click on a chat link opens it here |
| `/db minimap on` / `off` | the minimap button (left-click: open, right-click: Planner, drag to move) |
| `/db answer on` / `off` | the *Answer with TOF* entry on chat names |

## Install

1. Install TOF's required database addon (listed on TOF's CurseForge page; the CurseForge app installs it with TOF). It holds the NPC, object, item, quest and spawn data.
2. Optional, recommended: **Auctionator**, for auction house prices.
3. Put the `TomeOfForever` and `TomeOfForever_Drops` folders in `World of Warcraft\_forever_\Interface\AddOns`. TomeOfForever_Drops holds the drop chances; Tome of Forever loads it the first time it needs one, not at login.

## For addon authors

`TomeOfForever.API` (version 1) gives recipes, reagent trees, sources and prices to other addons. See [API.md](API.md).

## Data and credits

- NPCs, objects, items, quests and spawns: TOF's database addon, read only. Its drop chances (Wowhead's, for quest items) come first.
- Other drop chances: the [CMaNGOS classic world database](https://github.com/cmangos/classic-db) (GPL-3.0), in `TomeOfForever_Drops`. Regenerate with `python tools/gen_drops.py`. World event and holiday drops are left out.
- Recipes, item classes and vendor prices: the WoW Forever client tables (build 1.60.1.71346) via [wago.tools](https://wago.tools). Game data © Blizzard Entertainment. Regenerate them with `python tools/gen_recipes.py` (set `BUILD` for a new client). A GitHub workflow (`.github/workflows/data-watch.yml`, `tools/data_watch.py`) checks wago.tools every day and opens a pull request with the new data and what changed when a new client build is out.
- Which items vendors sell: data from [Efficient Games](https://efficient.games) ([EG Link output](https://github.com/JIVESCORP/eg-link-output-wowf)), licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/), reduced to item IDs and prices; and the database addon's vendor lists, at build time.
- Players' drops, boss loot, writ counts and quest rewards (`Data/Shared.lua`, `python tools/gen_shared.py`): what TOF players shared, from `tools/finds.json`; an NPC's drops from 5 or more kills.
- Writs and crates (`Data/Writs.lua`, `python tools/gen_writs.py`): the client tables via wago.tools (which quest each writ starts; each crate kind's bundles, from its Stock Crate spell). What a writ asks for, its reputation and who takes it: the database addon. The daily data watch makes it again with each new client build.
- Coming soon (`Data/Soon.lua`, `python tools/gen_soon.py`): the client tables via wago.tools; which items the server sends and which items players looted or saw sold, from EG Link (CC BY 4.0, as above), reduced to item IDs and names; items with a source in the database addon, in [Polestar's forever-db](https://github.com/Polestar-Guides/polestar) (GPL-3.0) or in what TOF players shared are left out (build time only). The daily data watch makes it again with each new client build, the Finds workflow with each shared find.
- Auction prices: Auctionator's public API, when installed.
- Libraries, included unchanged under their own licenses: LibStub (public domain), CallbackHandler-1.0, LibDataBroker-1.1 and LibDBIcon-1.0 (the minimap button).
- Fonts: [Inter](https://github.com/rsms/inter) and [JetBrains Mono](https://github.com/JetBrains/JetBrainsMono), SIL Open Font License 1.1 (see `Fonts/`).

License: GPL-3.0-or-later.
