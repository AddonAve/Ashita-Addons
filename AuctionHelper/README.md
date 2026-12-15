**Auction Helper** is an Ashita addon that lets you buy and sell items on the Auction House, track your listings in a HUD, open delivery boxes, and set bazaar prices.

The original Windower addon was written by Ivaar.

# Features

**Auction House**
- Opens the Auction House menu in supported zones.
- Places bids and lists single items or full stacks at a specified gil price.
- Requires sales slots to be loaded before listing an item. Open the Auction House menu or visit an Auction House counter first.
- Clears both **Sold** and **Not Sold** entries from your sales slots.

**Auction List HUD**
- Displays up to seven slots with their status, item names, and quantities.
- Shows listing timers, dates, empty slots, and slot numbers by default.
- Can show or hide prices and save display settings across characters.

**Bazaar**
- Sets the same price on all eligible inventory entries matching the item name.
- Requires the bazaar pricing menu to be open.

**Delivery Boxes**
- Opens the incoming or outgoing delivery box in supported Auction House zones.
- Delivery box commands have a separate cooldown and are blocked while an Auction House action is in progress.

# Commands

List commands: /ah help

| Command | Action |
| - | - |
| /ah | Open the Auction House menu |
| /ah buy (item) [single/stack] (price) |  Place a bid |
| /ah sell (item) [single/stack] (price) |  List an item or stack for sale |
| /ah clear sold |  Clear sold and unsold entries from the sales list |
| /ah [show/hide] | Show or hide the auction list HUD |
| /ah [show/hide] [timer/date/price/empty/slot] |  Show or hide a HUD field |
| /ah save |  Save the HUD settings across characters |
| /inbox |  Open the incoming delivery box |
| /outbox |  Open the outgoing delivery box |
| /bazaar (item) (price) |  Set the bazaar price for matching inventory entries |
| /ah opacity (0-100) | Set the help panel background opacity
