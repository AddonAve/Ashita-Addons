**PackCheck** is an Ashita addon that checks your LuAshitacast job profile, provides automatic augment detection, retrieves stored gear, and organizes your inventory.
It serves as a replacement for **Packer** with more features.

# Features

**Augment Detection**
- Checks the augments, path, rank and trial specified in your profile.
- Distinguishes between copies of the same item when your profile specifies different augments.
	+ If you own two Lugh’s Capes, list the augments for each cape in your gear sets. A name alone allows either cape to match.
- Shows the bag and slot for matching augmented gear.

**Gear Retrieval**
- Retrieves matching gear from storage into Inventory.
- Leaves gear in place if it’s already in Inventory or an enabled wardrobe.
- Checks your gear again after retrieval by default.
	+ To change this behavior, edit `validateaftergear` in `data\default.xml`.
- Displays “No eligible moves” when there’s nothing PackCheck can move. Run /pc validate to check whether any gear is still missing.

**Gear Validation**
- Checks the gear listed in your current character’s job profile against the contents of your configured bags.
- Ignores the gear placeholders `remove`, `empty` and `displaced`.
- Groups gear requirements by availability.
	+ **Ready** means the gear is in Inventory or an enabled wardrobe.
	+ **Stored** means the gear is in a configured storage bag.
	+ **Unconfirmed** means PackCheck couldn’t find or verify a matching item.

**Inventory Export**
- Wait for bags to load. Neither command requires an active job profile.
- `/pc export` writes the current set to `<character>_equipped.lua` only. Skipped items are reported in chat.
- `/pc export all` scans Inventory, Temporary, Satchel, Sack, Case, Wardrobes 1–8, Mog Safe, Mog Safe 2, Storage and Mog Locker.
- The full export writes `<character>_inventory.csv` and `<character>_gear.lua` to the data folder.

**Inventory Organization**
- Keeps listed gear in Inventory and matches required gear by name and specified augments. 
- Retrieves needed copies from enabled Satchel, Case and Sack only when absent from Inventory and enabled wardrobes.
	+ Runs validation afterward when `validateaftergear` is enabled.
- Sends unlisted Inventory equipment to Satchel, Case, then Sack.
- Skips equipped, locked and stacked items.
- Lets you keep specific items in place or protect all equipment in Inventory during organization.
	+ Edit `keepitems` or `protectinventory` in `data\default.xml`.

# Commands

List commands: /pc help

| Command | Action |
| - | - |
| /pc validate | Check profile gear and list missing or stored items |
| /pc augments | Show matching augments, bags and slots |
| /pc organize | Store unlisted gear and retrieve required gear |
| /pc export | Export currently equipped gear |
| /pc export all | Export all items and gear including Mog House storage |
| /pc stop | Cancel queued moves |
| /pc help opacity (0-100) | Set the help panel background opacity |