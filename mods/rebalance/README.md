# Rebalance + QoL — in development, feedback wanted

A mod for the original PC *Recettear* that explains the rules the game hides, removes friction that isn't a
real decision, and offers balance options that are off unless you pick them. Every change is its own
switch on an in-game Options page. Saves stay loadable by the unmodded game.

**The information rows are in** (version 0.2.0; needs mod loader 0.2.0 — install it from the launcher's Browse tab): the settings
page with presets, the customer ledger with deal history, the deal result line, the trip time on the town map,
order reminders, the buying / selling banner and save protection. This page tracks what is being built and why. The full design, with every
row and its default, is in [the design draft](../../docs/mods/rebalance.md).

## Tell us what you think

Open an [issue](https://github.com/Francesco149/recettear-mods/issues) with "rebalance" in the title.
Most useful:

- which rows you would turn on, and which should never be a default;
- anything in the game that annoyed you and isn't listed;
- numbers: is 75 % debt the right "Relaxed"? Who among the adventurers actually needs help?

The open questions we most want answered are at the end of
[the design draft](../../docs/mods/rebalance.md#7-questions-for-you).

## What we heard, and what we are doing about it

Collected from r/Recettear, Steam reviews and discussions (English and Japanese), the GOG forum, the
English and Japanese wikis, Japanese blog reviews, the ニコニコ大百科 article, and the 5ch thread
"EasyGameStation総合スレ Part15" (all 1000 posts). Features the HD Edition has shown on its official
account are marked HD.

| What players said | What the mod does | Default |
|---|---|---|
| "Nothing tells me my reputation with a customer or what they can afford." Others: "guessing is the charm." | A customer ledger page with three levels: off, reputation hearts, or hearts and budgets. A notebook of the prices each customer has accepted from you. | Hearts |
| The tutorial teaches haggling; the game rewards the opposite. Just Bonus, Near Pin and the combo are never explained. | New tutorial lines in Tear's voice; a one-line result after each deal (reputation and XP, and why). | On |
| "I returned from town and lost a time slot." "I went to the dungeon in the morning and three slots passed." | The town map says what each trip will cost before you confirm. | On |
| Orders vanish if you don't serve them on the day. Orders clash with dungeon days. | Morning reminder; the customer comes back late instead of the order disappearing. | On |
| Refusing an order or an unwanted sell offer breaks the combo. Euria the "combo breaker". | Saying no keeps your combo. Haggling badly still breaks it. | On |
| Adventurers buy and wear worse gear; getting good gear onto them is luck. (The top complaint on TV Tropes and one of the top two on 5ch.) | They stop buying downgrades. Optional: hand gear over at the guild, at their price and within their budget. | On / optional |
| The item book from 95 % on is pure luck. (The most repeated topic on 5ch.) | Optional better odds for items you have never found. | Off |
| "The dungeon is a trap while you're in debt." Others disagree. | Optional: a dungeon trip costs 1 time slot instead of 2. | Off |
| The debt is too steep / the debt curve is the best part of the game. | Optional debt size (75 % / 100 % / 150 %) and a one-time extension from Tear. | Off |
| Loops repeat the same tutorials and scenes. All True Cards need 7+ clears. | Seen scenes skip themselves from loop 2. Optional: every adventurer who earned a card gives it. | On / off |
| Recette and Tear get in the way in dungeons. | They fade when they overlap the action, or hide. | Fade |
| New Game or Survival wrote over my main save. | The game asks first; a rolling autosave in its own slot (HD). | On |
| Bosses kill you before you understand them; defeat loses nearly everything. | Optional boss retry (HD) and dungeon insurance (HD teased the name; the rules are ours). Boss health bar (HD). | Off / on |
| I can't tell what a drop is. | Names over drops, with a mark on items not yet in your book (HD). | On |

## What stays as it is

Free pricing and reading each customer; the loop and the cardboard box; booms and crashes; each
adventurer's moveset and equipping them through the shop; fusion surprises; Survival; the script and
voices. Nothing in the mod shows you the accepted price before you make an offer.

## Progress

| Step | State |
|---|---|
| Design draft and feedback round | open |
| Settings page with presets, per-save mod data, pause-menu pages (loader) | done |
| Classic+ : customer ledger (pause menu → Customers), buying / selling banner | done (0.1.0) |
| Classic+ : deal result line, deal history, trip time on the town map, order reminders | done (0.2.0) |
| Classic+ : save protection | done (0.2.0) |
| Classic+ : over-budget hint, news away from the shop, stats in the item box | done (0.3.0) |
| Classic+ : honest tutorial lines, drop labels, boss health bar | done (0.3.0) |
| Rebalanced: combo, late orders, scene skipping, companions | done (0.3.0) |
| Rebalanced: adventurers' gear (2.3), discard (2.7), window table fix (2.8), autosave (4.8) | done (0.3.0) |
| Rebalanced: fusion choice (2.6) | done (0.3.0) |
| Options: debt size (3.1), shorter expeditions (4.11) | done (0.3.0) |
| Options: Tear's extension (3.2), completion odds (4.10, enemy drops), bosses drop more (4.6) | done (0.3.0) |
| Dungeon features: insurance (4.5), quick heal (4.9), bosses drop more (4.6) | done (0.3.0) |
| Dungeon features: boss retry (4.4) | done (0.4.0, loader 0.5.0+) |

Each step is published here as it lands, with the rows it adds.

## What 0.2.0 does

- **Options → Rebalance + QoL** (title and pause; Up from the top row, then Right): a Preset row (Rebalanced /
  Classic+ / Off) and one row per change.
- **Customer Ledger**: a new "Customers" entry in the pause menu. One row per customer you have dealt with:
  reputation level 0–10 and the points toward the next level (a deal gives +5, +2 or +1 by how close your price was to
  what they had in mind; a refusal or a third offer costs 1). Set the row to "Rep. + Budget" to also see what
  each customer can pay now and at level 10.
- **Deal History**: under the ledger's list, the selected customer's card notes what you have seen them accept, one
  fact per line: "Paid you: up to 132%, last 118% (4 deals)", "Sold to you: from 55% (2 deals)". Kept with the save.
- **Deal Result Line**: after each offer, a headline where the buying / selling banner was ("Just price!", "Near pin!", "Deal", "They
  haggle", "No deal", "More than they can pay") over a row of what it did, each in its own colour: "Reputation +2",
  "EXP +17", "Combo x1", "Combo x3 lost", "Out of patience". Everything on it is what the game computed; nothing is
  shown before you make the offer.
- **Trip Time on the Map**: at the top of the town map, what the place under the cursor really costs: "Free to enter. The
  walk home will then take 1 period", "A dungeon run from here takes 3 periods. 2 for the run, 1 for the stop you made".
- **Order Tracker**: while you have orders, a short list stays in the top right corner of the shop and the town map:
  the two soonest by name ("Today: Louie", "In 2 days: Woman"; orange on the day, pink the day before) and a pointer
  to the full list, the "Orders" page under the pause menu's "Notebook" entry (beside the customer ledger). Once you
  open the store on the day it reads "Coming in today" until that customer has been.
- **Order Reminders**: a line in the morning and when you load a save: "Order due today: Louie, 2 scarves" (also "due
  tomorrow"); several orders on one day share a line ("3 orders due today: Louie, Woman, Man").
- **Buy / Sell Banner**: "You are buying" or "You are selling" above the price dial, for shelf sales, requests,
  order pickups and customers selling to you.
- **Save Protection**: the save screen starts on this game's file, or on the first empty file if this game has not
  been saved yet (the game itself starts on the file you used last, which after New Game, New Game + or Survival is
  the game you came from) and after the ending (where the game starts on file 001, keeping your pre-ending save
  safe). Choosing a file that holds another game asks "File 006 holds another game (Day 2). Overwrite it?" with the
  cursor on No; your own game's file gets the game's usual question.

## Coming in the next version

- **Over-Budget Hint** (Off / After a Miss / Always; default After a Miss): on a request or an order pickup, the price
  dial says "More than they can pay" while your price is over what that customer can pay. "After a Miss" turns it on
  for a customer once they have walked away over a price ("I, uh, forgot my purse"). It never shows the price they
  would accept.
- **News on the Map**: the price news and fads in force, with the days they have left ("Longswords: price down (last
  day)"), in the bottom right of the town map and under the Market's menu. Tear reads them out once in the morning;
  the game shows them nowhere else.
- **Stats in the Item Box**: gear shows "ATK+12 DEF+3" under its description, the numbers the game keeps on the Item
  Details page (Button 3), the +N included.

- **Faces in the Notebook**: the customer ledger and the Orders page show the selected customer's face beside the
  list, so "Woman" and "Woman" are no longer a guess.
- **Honest Tutorial**: Tear's selling lesson (and her Selling Lecture) now says what the game rewards: a price the
  customer takes at once is worth the most, in EXP and in trust, and trust is what grows their wallet. The first
  Just price, Near pin, Just Combo and boom of a game each get a short tip on a card with Tear's face.
- **Saying No Keeps Combo** (Rebalanced): turning a seller away, answering a request with "Nothing" or not having an
  order's goods no longer ends the Just Combo. Haggling back, going over budget, an overpriced offer and the wrong
  item still do. (Refusing to take a new order never ended it.)
- **Late Order Pickups** (Rebalanced): a customer whose order you missed comes back at your next opening and picks it
  up late, with the game's own late line and no reputation for it. In the unmodded game that visit only scolds you
  and the order is gone; an on-time pickup without the goods also gets this one late chance.
- **Skip Seen Scenes** (Rebalanced): from the second loop, scenes you have already watched fast-forward by themselves,
  using the game's own fast-forward (every scene still plays out in full, just quickly). Hold Button 4 to watch one.
- **Recette and Tear** (dungeons; Rebalanced: Faded): they fade while their sprite is over the adventurer or an enemy,
  or stay hidden. Display only.
- **Drop Labels**: item names over the drops lying near the adventurer, the one Button 1 would take in yellow, and
  "New!" over items not in your book yet.
- **Boss Health Bar**: on boss floors the game's own HP plate (top right: the boss's picture, level and HP) stays on
  the boss for the whole fight. The game shows it only for the last enemy you hit, for three seconds. (Before 0.4.1:
  a separate bar of our own.)

- **No Downgrades** (Rebalanced): adventurers pass over shelf gear that is not better than what they wear in that
  slot, and keep their own piece if they pay for a worse one anyway (a request, an order). "Better" = a higher total of
  ATK, DEF, MAG and MDEF, the +N included. In the unmodded game one higher stat is enough: a sword with +1 ATK and
  7 less DEF replaces the old one.
- **Fusion Uses**: the fusion box says which copies it will take ("Uses Iron Sword+3, Slime Liver"). The game takes
  your best +N copies first; "Plain Copies" takes the lowest ones instead (a weaker result, your good copies kept). The
  result's name stays the game's surprise.
- **Discard at Home** (Rebalanced): the pause menu's Items page offers the game's own "Throw Away" in the shop too, not
  only in dungeons.
- **Window Table Fix**: after the second expansion the window table's fourth place can't be reached (the table along
  the right wall boxes it in), so it holds 3 items. The window table moves one step left; your items stay on it.
- **Debt Size** (option, for new games): every payment at 75 %, 100 % or 150 %. A game keeps the size it started with;
  games started before the mod are Standard.
- **Autosave** (Rebalanced): each morning the game is saved to File 100, if that file is empty or holds an earlier
  autosave. Continue still starts from your own file; load the autosave from Load.
- **Tear's Extension** (option): once a loop, a payment night in weeks 1 to 4 where you had at least 75 % of it ends
  as paid: the collection takes everything you have and Tear adds the rest + 25 % to next week. Not the last payment.
- **Completion Odds** (option, ×2 / ×3): an enemy's own drops that you have never found (not in the book, not in the
  bag) come two or three times as often. Items you already have keep their odds.
- **Bosses Drop More** (option): every boss also drops one more of its own items.
- **Dungeon Insurance** (option): a fee on the way into a dungeon (500 to 25,000 pix by dungeon). After a defeat you
  pick your items as usual, then your three most valuable other bag items come home too.
- **Quick Heal** (option): in a dungeon, Button 4 eats the food in your bag that best fits the HP you are missing.
- **Boss Retry** (option, 0.4.0, loader 0.5.0 or newer): defeated on a boss floor, the game asks "Retry this floor
  from the start?" before the result screen. Yes: the floor starts again (the boss and its intro too) with the bag, HP,
  SP, level and gear you came in with. No: the game's own defeat.
- **Short Expeditions** (option): a dungeon run costs 1 period of the day instead of 2. The map's own box still says
  2; the trip line at the top of the map says the real cost.

One thing we learned while measuring: the combo counts deals accepted on your **first offer**, whatever the price
(it is not only for "Just" prices). Any customer who haggles back or leaves without a deal ends it.

Nothing in 0.2.0 changes the simulation. In the next version, Saying No Keeps Combo, Late Order Pickups, No Downgrades, Discard at Home and Short Expeditions do: on in Rebalanced (Short Expeditions is off everywhere unless you pick it), off in Classic+. Debt Size changes the payments of games started with it.
