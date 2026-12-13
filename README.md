# Bot Manager

**Bot Manager** is a World of Warcraft **3.3.5a (Wrath of the Lich King)** addon for managing
[mod-playerbots](https://github.com/mod-playerbots/mod-playerbots) bots on an AzerothCore server.
It puts everything you manage outside combat in one window: bags, equipment, talents, professions,
spells, enchanting, trainers and vendors.

It does **management only**. Combat, movement, strategies and bot control stay with
[MultiBot](https://github.com/Wishmaster117/MultiBot) or plain chat commands. The two addons run
side by side.

The interface is in **English** by default, with a **Portuguese (Brazil)** translation
(Options → Language).

> Version 0.3.2. Protocol taken from mod-multibot-bridge at commit `9f0e8ba`; every request used is
> also present in the bridge build it is played with.
> Every flow passes an offline simulation; in-game testing is ongoing. Please open an issue with the
> error text (Swatter/BugSack) if something breaks.

---

## Contents

- [Why another addon](#why-another-addon)
- [Requirements](#requirements)
- [Installation](#installation)
- [First steps](#first-steps)
- [The window](#the-window)
- [Tabs](#tabs)
  - [Bags](#bags)
  - [Talents](#talents)
  - [Enchanting](#enchanting)
  - [Professions](#professions)
  - [Spells](#spells)
  - [NPC (trainers and vendors)](#npc-trainers-and-vendors)
  - [Status](#status)
- [Options, language and commands](#options-language-and-commands)
- [FAQ](#faq)
- [How it works](#how-it-works)
- [Troubleshooting](#troubleshooting)
- [Translating](#translating)
- [License](#license)

---

## Why another addon

mod-playerbots bots are driven by chat commands, and their answers come back as free chat text.
An addon that types commands and reads the chat back has to guess when an answer ends, gets confused by
duplicated or missing lines, and breaks when the text changes.

Bot Manager uses **mod-multibot-bridge** instead: a server module that answers addon messages with
structured data (exact bag slots, item ids, recipes with materials, talent builds, success or the exact
failure reason). Every request gets its own answer, so the window always shows what the server says,
and every action reports whether it worked and why not.

Chat commands are used only where the bridge has no request (disenchanting and buying from vendors),
and those replies are hidden from your chat.

## Requirements

| What | Notes |
|---|---|
| WoW client 3.3.5a (build 12340) | Interface 30300 |
| AzerothCore WotLK + **mod-playerbots** | |
| **[mod-multibot-bridge](https://github.com/Wishmaster117/mod-multibot-bridge)** on the server | Required. Without it the addon cannot read or change anything. |
| The bot in your group (party or raid), on the same map | Talents and equipment also need the bot within ~28 yards (game inspection range). |

Bot Manager does not replace MultiBot and does not need it. If you use both, they share the bridge
without interfering: each addon only reads the answers to its own requests.

## Installation

1. Download this repository (**Code → Download ZIP**) or clone it.
2. Copy the **`BotManager`** folder (the one with `BotManager.toc` inside) to
   `World of Warcraft/Interface/AddOns/`.
   The folder must be named exactly `BotManager`, or the game will not load it.
3. Start the game, check that **Bot Manager** is enabled in the AddOns list on the character screen.

```
Interface/
  AddOns/
    BotManager/
      BotManager.toc
      Core.lua
      ...
```

## First steps

1. Invite one or more bots to your group.
2. Open Bot Manager with **`/bm`** or the **minimap button**.
3. The top-left corner shows **bridge connected** in green. If it says **bridge not answering**,
   the server does not have mod-multibot-bridge (or it is disabled).
4. Pick a bot in the list on the left. The open tab loads that bot's data.

## The window

- **Left:** the bots in your group, colored by class, with their level. Click one to select it.
- **Top:** the tabs, plus **Options** and the close button. The window can be dragged and closes with Esc.
- **Bottom:** the status line. Every action ends with a green message (done) or a red one with the
  reason it failed (for example "the bot is missing materials" or "no banker near the bot").

## Tabs

### Bags

Shows the bot's bags exactly as the server has them, slot by slot, and its equipment on the left.

| Button / action | What it does |
|---|---|
| **Refresh** | Reads the bot's bags through the bridge. |
| **Read equipment** | Inspects the bot through the game to show what it has equipped (needs the bot within ~28 yards). |
| **Sell greys** | Sells every grey item. Needs a vendor near the bot. |
| **Bank** | Switches to the bank view: the bot's bags on the left, its bank on the right (button **Bags** goes back). |
| Click an item, then a slot | Moves the item (or swaps with the item in that slot). Right-click cancels. |
| Click an item **while a trade with the bot is open** | Puts it in the trade (comes before selling, so nothing is sold by accident). Ctrl-click still moves. |
| Click an item **with a vendor near the bot** | **Sells** it (the whole stack). The hint at the top turns green: *Vendor near the bot*. Ctrl-click still moves. Epic items and better ask first. |
| Right-click an item | Menu: **Equip**, **Use**, **Sell**, **Put in the bank**, **Put in the guild bank**, **Put in trade with me**, **Disenchant**, **Enchant this item**, **Destroy** (asks first). |
| Shift-click an item | Puts its link in the chat box. |
| Padlock on an item | The item is **soulbound to the bot** (cannot be traded). The tooltip also says *Soulbound to the bot* or *Not soulbound*; the game's own "Binds when equipped" line describes the item type, not the bot's copy. Works in the bank too. |
| Right-click equipment | **Unequip** or **Enchant this item**. |

The bags are read automatically when you open the tab, after every action, and when a trade with the
bot closes (so items you traded away disappear by themselves).

**Putting items in a trade.** *Put in trade with me* (right-click menu) opens the trade if needed and
waits until the bot has accepted it before sending the item (sending too early was why items
sometimes did not appear). If the server still says the trade is not open, it tries once more a
second later. Errors are explained: item bound to the bot, item that cannot be traded, trade full
(6 items), and so on.

**Selling by click.** The addon asks the bridge, silently, whether the bot is next to a vendor:
when the tab opens, after every refresh, every 5 seconds while the tab is open, and when you open or
close a vendor window. While it is, a left click on a bag item sells it, the same way a click stores
items in the bank view. If the bot walks away, the next sale says "no vendor near the bot" and clicks
go back to moving items.

**Bank (inside the Bags tab).** The **bot** has to be near a banker (it does not matter where you are).
Click **Bank**:

| In the bank view | What it does |
|---|---|
| Click an item in the bags (left) | Puts that exact stack in the bank. |
| Click an item in the bank (right) | Takes **all** units of that item out of the bank. Right-click shows the same as a menu. |
| **Guild bank** / **Bank** | Switches the right side between the bot's bank and the guild bank. |
| **Refresh** | Reads the bags and the bank again. |

The bridge sends the bank grouped by item (for example *Linen Cloth x40*), not slot by slot, so
withdrawing works per item. Bags and bank are read again after every deposit or withdrawal. If the
bot is not near a banker, the bank side says so in red.

**Guild bank.** Same view, after clicking **Guild bank**. The rules come from the server:

- The bot must be in **your** guild.
- The list can be read from anywhere; to store or take out, the **bot** must be next to a guild bank chest.
- Only the tabs that both you and the bot can see are listed.
- Taking out uses **your** daily withdrawals (one per stack). The title shows how many are left
  today, or "unlimited withdrawals" (for example, for the guild master).
- Errors are shown in red: bot not in a guild, not in your guild, no guild bank near the bot,
  guild bank full, no rights / no withdrawals left.

### Talents

A talent planner that applies the whole build in one step.

1. **Read talents** inspects the bot (it must be close) and shows its three trees with the current points.
2. Plan: **click** a talent to add a point, **right-click** to remove one. Tier requirements,
   prerequisites and the point limit are checked as you click, the same way the server checks them.
3. **Apply** asks for confirmation, then resets the bot's talents and applies the full plan.
   The server verifies the result and the tab reads the talents again.

Other buttons:

- **Undo plan** returns the plan to the bot's current talents. **Clear plan** empties it.
- **Preset builds** lists the server's playerbots builds for that class. Apply one to the
  active spec or to the other spec (dual spec).
- Glyphs are shown at the bottom.

### Enchanting

Enchant items with the bot's Enchanting, and disenchant items in the bot's bags.

1. Pick the **target**:
   - **My items**: your equipment. The enchant goes through the trade window (the item sits in the
     "Will not be traded" slot, the bot casts on it, you click Trade to get it back).
   - **Bot items**: the bot's own equipment, enchanted directly.
   - Or right-click an item in the **Bags** tab and choose **Enchant this item**.
2. The list shows **only the enchants that fit that item**, with the bot's materials
   (green = has enough, red = missing).
3. Click an enchant and confirm.

**Disenchant:** check items in the **Disenchant (bot bags)** list (only green, blue and purple weapons and
armor appear) and click **Disenchant checked**. Blue and purple items ask for confirmation. Items are
disenchanted one at a time; after each one the bags are read again to confirm it is gone. **Stop**
ends the queue. The bot needs the Enchanting skill.

### Professions

| Area | What it shows / does |
|---|---|
| Left list | Every profession and secondary skill of the bot with its **level**, e.g. *Tailoring 300 / 375*, and a bar. |
| Recipes | Click a profession: its recipes, how many the bot can make now, and the materials (green = has). The recipe name has the game's **difficulty color** for the bot's skill: orange (always gives a point), yellow (usually), green (rarely), gray (never). |
| Search / "only what can be made" | Filters the list. |
| Click a recipe | Crafts the amount in **Qty** (Shift-click: as many as possible). One at a time; **Stop** interrupts. |
| **Unlearn** | Removes the selected profession and all its recipes (asks first, cannot be undone). See the FAQ: it needs a GM account. |

When crafting ends (finished, failed or stopped), the profession level, the recipe counts and the
bags are read again automatically.

To learn new recipes or ranks, use the **NPC** tab (trainer).

Enchanting recipes that go on an item are applied from the **Enchanting** tab.
Gathering professions (Herbalism, Skinning, Fishing) have no recipes; their level is shown. Mining lists its smelting recipes (bars); the bot must stand next to a forge to smelt.

### Spells

The bot's spellbook (profession spells are not listed).

- **Click** a spell: the bot casts it. The status line says on whom.
- **Right-click**: **ignore** the spell (the bot stops using it on its own in combat) or allow it again.
  Ignored spells are grey.
- The server forgets ignored spells when the bot logs out, after `maintenance` or a server restart.
  The addon keeps your choices (per realm and bot, in `BotManagerDB`) and puts them back on its own:
  when the bridge connects, when a bot joins the group, every 2 minutes, and whenever you open the
  Spells tab. If the bot learns a new rank, the new rank is ignored too. Right-click again to stop.
- Search, **highest rank only** (on by default) and **ignored only** filters.

### NPC (trainers and vendors)

Everything in this tab works with the NPC **you** target or talk to, with the bot standing next to it.

**Trainer** (class spells and professions alike)

1. Go to a trainer that can teach the bot: a trainer of the **bot's class** for spells, or a profession
   trainer for recipes and ranks.
2. Target the trainer yourself (click it). The bridge uses *your* target, not the bot's.
3. Click **Trainer**. The list shows what the bot can learn now and the cost (red = the bot cannot pay).
4. Click a spell to learn it, or **Learn all**. The bot pays with its own money.

Afterwards the trainer list, the bot's skills, the Spells tab and the money in Status are read again.

**Vendor** (buying items for the bot)

1. Walk to the vendor with the bot following you and **open the vendor window** (talk to it).
   The tab switches to **Vendor** and lists the vendor's items with their price.
2. Set **Times** (how many purchases, 1–20; one purchase is one vendor stack, e.g. 200 arrows) and click an item.
   Purchases of more than one, of 1 gold or more, or paid in tokens/honor ask for confirmation.
3. The bot buys with **its own money**, one purchase at a time; **Stop** interrupts. The bags are read
   again at the end.

**Buy useful** lets playerbots choose (`b vendor`): gear upgrades for the bot, ammo and consumables.

The bot buys from a vendor within its own interaction range (about 5 yards). If it answers that nobody
sells the item nearby, move closer to the vendor so the bot stands next to it.

### Status

- Summary: level, race and class, talent points per tree, average item level, money, bag slots
  (used / total / free), durability, XP into the level and mana.
- **Every skill with its level**: professions (blue), secondary skills, weapon skills and class skills.
- Emblems and currencies.

The server does **not** send character attributes (strength, agility, attack power, crit, etc.).
See the FAQ.

## Options, language and commands

Open the options with the **Options** button in the window, a **right-click on the minimap button**,
`/bm options`, or *Game Menu → Interface → AddOns → Bot Manager*.

| Option | |
|---|---|
| **Language** | English or Português (Brasil). The game interface has to be reloaded to apply it; the addon asks. |
| **Show minimap button** | Hide or show the minimap button. |
| **Debug messages** | Prints every message exchanged with the server in the chat. |

| Command | |
|---|---|
| `/bm` (or `/botmanager`, `/bg`) | Open / close the window |
| `/bm options` | Options |
| `/bm minimap` | Hide / show the minimap button |
| `/bm debug` | Debug messages on / off |

The **minimap button**: left-click opens the window, right-click opens the options, drag moves it
around the minimap.

## FAQ

**What is the difference between "Refresh" and "Read equipment" in the Bags tab?**
They read two different things in two different ways. **Refresh** asks the server, through the bridge,
for the bot's bags. **Read equipment** asks the *game client* to inspect the bot, because the bridge
does not send equipped items. That is also why equipment needs the bot nearby (inspection range,
about 28 yards) while bags work anywhere on the same map. Both run when you open the tab; after that
use each when you need it.

**Where do I see a profession's level?**
In the **Professions** tab (left list, for example *Tailoring 300 / 375*) and in the **Status** tab,
which lists every skill: professions, secondary skills and weapon skills.

**Where are the bot's spells?**
In the **Spells** tab: cast them or tell the bot not to use them.

**Can I see the bot's strength, attack power, crit…?**
Not in Bot Manager. Neither the bridge nor the playerbots `stats` command sends attributes; they only
report level, money, bag space, durability, XP and mana, which the Status tab shows. To see attributes,
inspect the bot in the game (target it, right-click, Inspect).

**I traded items to the bot / the bot crafted items, do I need to click Refresh?**
No. Bags are read again when a trade with the bot closes, and crafting re-reads the profession level,
the recipes and the bags when it ends.

**Disenchanting answered "Unknown spell disenchant [item]". Is the bot missing something?**
That was a bug in early builds and it is fixed. playerbots' `cast` command compares the spell name
with the whole text, item link included, so `cast disenchant [item]` never matches. Bot Manager now
sends the Disenchant *spell link* before the item link, which playerbots resolves correctly. If it still
fails, the bot probably lacks the Enchanting skill.

**How do I make a bot unlearn a profession?**
Professions tab → select the profession → **Unlearn**. Neither playerbots nor the bridge has a command
for this, so Bot Manager uses the server's GM command `.player unlearn <bot> <spell> all`, which removes
the profession, its recipes, and frees the profession slot. **Your account must be GM level 2 or higher.**
The command is sent as a whisper to yourself, so if your account is not GM nothing is said in public
chat and the addon tells you the profession is still there.

**How do I make the bot learn spells or profession ranks?**
**NPC** tab → target the trainer yourself (a trainer of the bot's class for spells, a profession trainer
for recipes), with the bot near it → **Trainer** → click a spell or **Learn all**. Errors are explained in
the status line: "this trainer does not teach this bot" means a wrong class or profession,
"the bot does not have enough money" is clear, and "your target changed" means you clicked another NPC
in between (click Trainer again).

**How do I buy items for the bot?**
**NPC** tab → talk to the vendor (open its window) with the bot next to you → click the item.
The bot pays. Buying goes through a whisper (`b <item link>`), because the bridge has no buy request;
playerbots buys from a vendor within ~5 yards of the bot.

**Does it replace MultiBot?**
No. Bot Manager covers management; MultiBot covers combat, strategies, formations and control.
Use both. They share the bridge and do not read each other's answers.

**Are the recipe colors right? They were all yellow.**
The bridge sends a difficulty, but it uses the recipe's *minimum skill* as the start of yellow, so
almost nothing shows orange and green comes too early. Bot Manager now calculates the color itself,
with the same rule the server uses to give skill points, from the thresholds in the server's
`SkillLineAbility.dbc` (file `Data_Recipes.lua`, about 3,500 recipes). The bridge's value is used
only for a recipe that is not in that table. Enchanting uses the same colors.

**How do I put items in the bot's bank or the guild bank?**
In the **Bags** tab, click **Bank**: the bot's bags on the left, the bank on the right. Click a bag
item to store it, click a bank item to take it out. **Guild bank** switches the right side to the
guild bank. The bot (not you) must be near a banker / guild bank chest. See [Bags](#bags).

**How do I sell an item quickly?**
Take the bot to a vendor. When the hint at the top of the Bags tab turns green (*Vendor near the
bot*), a left click on an item sells it. Ctrl-click still moves; epic items and better ask first.

**Why won't an item go into the trade?**
Most often it is **soulbound to the bot**: look for the padlock on the slot or the line in the
tooltip. A soulbound item cannot be traded (that is a game rule). Otherwise the status bar says why
(trade full, item cannot be traded, ...).

**Is there a minimap button?**
Yes. Hide it in the options or with `/bm minimap`.

**Why does the bridge matter so much?**
Almost everything goes through it. The exceptions are disenchanting and buying (whispers to the bot),
Unlearn (GM command) and talents/equipment (the game's inspection). When mod-multibot-bridge changes
its protocol, Bot Manager has to be checked again (MultiBot has the same dependency).

## How it works

- **Bridge requests:** `SendAddonMessage("MBOT", "GET~...")` / `"RUN~..."`. Every request carries its
  own token (prefix `BMt`), and only answers with that token are read, so MultiBot's traffic is ignored.
  Requests are queued (one every 0.25 s) and time out after a few seconds with a clear message.
- **Inspection:** talents and equipment come from the game's own inspect API.
- **Whispers:** only for disenchanting (`cast <Disenchant link> <item link>`) and buying
  (`b <item link>`, `b vendor`). Bot replies to these whispers are hidden from your chat for a few
  seconds; the addon reads them to know whether it worked.
- **Vendor list:** read from your own open vendor window (client merchant API).
- **Vendor near the bot:** `GET~BUYBACK` asked silently after each bag read, every 5 s while the Bags
  tab is open and when you open/close a vendor; `VENDOR_NOT_FOUND` means no vendor. Selling uses
  `RUN~ITEM_SELL`.
- **Bank and guild bank:** `GET~BANK` / `GET~GBANK` (grouped by item, plus your guild withdrawals left),
  store with `RUN~ITEM_DEPOSIT_EXACT` (that exact stack), take out with `RUN~ITEM_ACTION`
  `BANK_WITHDRAW` / `GBANK_WITHDRAW` (all of that item).
- **Trade:** `RUN~ITEM_TRADE` is sent only after the trade window with that bot has opened
  (`TRADE_SHOW`); one retry if the server still answers `NO_TRADE`.
- **Soulbound:** each bag item from `GET~INVENTORY_EXACT` carries the server's soulbound flag; bank
  items are marked "(soulbound)".
- **GM command:** only for **Unlearn** (`.player unlearn`).
- **Recipe colors:** `Data_Recipes.lua` holds, per recipe spell, where yellow and gray start
  (`TrivialSkillLineRankLow` / `High` from `SkillLineAbility.dbc`, Build 0.91). Green starts halfway.
  If your server changes that DBC, the file has to be regenerated.
- **Saved settings:** `BotManagerDB` (window position, language, minimap button, talent tree cache).

## Troubleshooting

| Symptom | What to check |
|---|---|
| "bridge not answering" | mod-multibot-bridge is installed and enabled on the server. |
| "bot not found" | The bot is online, in your group and on the same map. |
| An item does not go into the trade | Padlock on the slot = soulbound to the bot, cannot be traded. Otherwise read the status bar. |
| Clicks move items instead of selling | The hint is not green: the bot is not next to a vendor (move it closer, or Refresh). |
| "no banker near the bot" / "no guild bank near the bot" | The **bot** must stand next to the banker or guild bank chest; your position does not matter. |
| Equipment or talents do not load | Get within ~28 yards of the bot (inspection range). |
| "too many requests" | The bridge limits requests per player (shared with MultiBot). Wait a second and retry. |
| An action fails | The red status line gives the server's reason. Turn on **Debug messages** to see the raw exchange. |
| Lua error | Install BugSack/Swatter and open an issue with the full error text. |

## Translating

Code text is English. `BotManager/Locale_ptBR.lua` maps each English text to Portuguese; a missing
entry falls back to English. To add a language:

1. Copy `Locale_ptBR.lua` to, for example, `Locale_esES.lua` and rename the table to `BG.Locale.esES`.
2. Add `{ code = "esES", name = "Español" }` to `BG.LANGUAGES` in `Core.lua`.
3. Add the file to `BotManager.toc` right after `Locale_ptBR.lua`.

## License

[MIT](LICENSE)
