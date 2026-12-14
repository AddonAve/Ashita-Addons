**Shortcuts** is an Ashita addon that turns abbreviated spells, abilities, and targets into commands.

The original Windower addon was written by Byrth.

# Features

**Simplified Action Commands**

- Use action names without typing the full command prefix or quotation marks.
- Supports spells, job abilities, weapon skills, monster skills, and mounts.
- Uses Windower resources to resolve action names and prioritizes actions available to your character when a name matches more than one action.

**Target Handling**

- Resolves explicit targets such as `<me>` and `<t>`.
- Chooses a target based on the action’s valid targets when you omit one.
- Accounts for **Pianissimo** and **Entrust** when determining whether a party member can be targeted.

**Built-In and Custom Aliases**

- Includes shortcuts for Cure, Raise, Regen, Protectra, Shellra, Utsusemi, teleports, and more.
- Stores aliases in `data\aliases.xml`. Edit that file to customize aliases, then reload the addon to apply the changes.
| Command | Action |
| - | - |
| //[sw] li [warp] [all/party] nw1/sw2/ne3/se4 | Warp to any specified tower/floor by letters&number. "sw" and "warp" are optional, and do nothing different. It's for those that require it because they've been trained to already. "all" and "party" will send an ipc message to all local instances (or specific local party members) with a delay (otherwise it will get stuck).
| //[sw] li [all/party] port | Warp to the next floor irrespective of data or if on last floor will warp the user to the entrance, from the entrance specify a letter&number to start a new tower or use the next or random command. "all" and "party" will send an ipc message to all local instances (or specific local party members) with a delay (otherwise it will get stuck).
| //[sw] li [all/party] back | Warp to the previous floor irrespective of data or if on first floor will warp the user to the entrance, from the entrance specify a letter&number to start a new tower or use the next or random command. "all" and "party" will send an ipc message to all local instances (or specific local party members) with a delay (otherwise it will get stuck).
| //[sw] li [all/party] next | Warps you to the lowest floor you have NOT collected data for. Sophisticated decision making. Enjoy. "all" and "party" will send an ipc message to all local instances (or specific local party members) with a delay (otherwise it will get stuck).
| //[sw] li [all/party] random | Warps you to a floor you have NOT collected data for in a shuffled order; Use this to seperate from crowd of people climbing. Enjoy. "all" and "party" will send an ipc message to all local instances (or specific local party members) with a delay (otherwise it will get stuck).
| //[sw] li [all/party] enter| Enter the Apollyon zone. "all" and "party" will send an ipc message to all local instances (or specific local party members) with a delay (otherwise it will get stuck).
| //[sw] li [all/party] exit | Exit the Apollyon zone. "all" and "party" will send an ipc message to all local instances (or specific local party members) with a delay (otherwise it will get stuck).
|
