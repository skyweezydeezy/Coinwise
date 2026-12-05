# Coinwise

**Sell your loot without knowing the auction house.** Coinwise looks at everything in your bags and decides whether to **vendor** it, **auction** it or **keep** it. Then it does the selling, one click at a time.

Made for World of Warcraft: Forever (interface 16001). No other addons needed.

## Install

1. Exit WoW Forever.
2. Extract [`Coinwise-0.2.0.zip`](https://github.com/skyweezydeezy/Coinwise/raw/refs/heads/main/downloads/Coinwise-0.2.0.zip) and copy the inner `Coinwise` folder into `World of Warcraft\_forever_\Interface\AddOns`.
3. Check that `AddOns\Coinwise\Coinwise.toc` exists, start the game, and enable **Coinwise** in the character screen's **AddOns** menu if needed.

## How to use it

Coinwise opens by itself when you talk to a vendor, the auction house or a mailbox. Each place has **one big button**.

| Where | What you do |
| --- | --- |
| **Vendor** | Nothing. Gray junk sells automatically. Click **Sell** to also sell everything marked *Vendor*. |
| **Auction house** | Wait a few seconds while Coinwise checks prices, then click **Post** once per auction until it says *All done!* |
| **Mailbox** | Click **Collect all mail** to take gold from sales and items from expired auctions. |

Blizzard requires a real click for every auction, so Coinwise can't post them all at once. You just keep clicking the same button.

Click the gold coin by the minimap, or type `/cw`, to see what Coinwise plans for your bags.

### Tags in the bag list

Every item has a tag: **Auction**, **Vendor** or **Keep**. Hover an item to see why and what it sells for.

- **Left-click a tag** to choose for that item yourself. A `*` means you chose it.
- **Right-click a tag** to go back to your settings.
- At the auction house, **Never sell this** keeps an item forever, and **Skip for now** skips it this visit.

### Settings

Click **Settings** to choose what happens to each kind of item:

| Kind of item | Starts as |
| --- | --- |
| Junk (gray items) | Vendor |
| Crafting materials (cloth, herbs, ore, leather, gems, dust) | Best price |
| Tradable gear (green or better, not soulbound) | Best price |
| Plain white gear | Best price |
| Soulbound gear in bags | Keep |
| Recipes & patterns | Best price |
| Food, potions & scrolls | Keep |
| Bags | Keep |
| Everything else | Keep |

**Best price** means Coinwise compares the auction house with the vendor and picks whichever pays more. Quest items, keys and your Hearthstone are always kept.

You can also turn off automatic junk selling, stop the window opening by itself, change the auction length, and set how much more an auction must earn than the vendor before Coinwise bothers listing it.

## How it prices things

- Every auction house visit, Coinwise looks up the cheapest listing for each item that might be worth auctioning. It remembers the cheapest price seen each day for two weeks.
- It lists just under the cheapest listing. It won't follow someone who is dumping far below the usual price, and it won't list near overpriced leftovers.
- It never lists for less than the vendor would pay plus a margin. An item only goes to auction if it should earn noticeably more than vendoring it, after the 5% auction house cut and the deposit.
- Items it has never priced stay as **Keep** until you visit the auction house once.

## Commands

- `/cw`: open or close Coinwise
- `/cw resetbutton`: move the minimap button back
- `/cw resetwindow`: move the window back

## Works with Packwise

[Packwise](https://github.com/skyweezydeezy/Packwise) shows all your bags as one window. With Coinwise installed it sorts that window into **Auction**, **Vendor** and **Keep**, most valuable first, using the same decisions you see here. Alt-clicking an item in Packwise changes its tag in Coinwise too.

Other addons can read Coinwise's decisions through `CoinwiseAPI`; see the top of [`API.lua`](Coinwise/API.lua).

## Part of the Forever Addons family

Coinwise works on its own and also comes in the [Forever Addons](https://github.com/skyweezydeezy/ForeverAddons) bundle with:

- [Wayflare](https://github.com/skyweezydeezy/Wayflare): search NPCs on the World Map
- [RealmPulse](https://github.com/skyweezydeezy/RealmPulse): a movable latency light
- [Packwise](https://github.com/skyweezydeezy/Packwise): all your bags in one sorted window

The [Windows setup](https://github.com/skyweezydeezy/ForeverAddons/releases/latest/download/ForeverAddons-Setup.exe) installs them all with a few clicks. None of them needs another, and each keeps its own settings.

## License

Coinwise is free software under the [GNU General Public License v3](LICENSE.md). A copy of the license ships inside the addon folder.
