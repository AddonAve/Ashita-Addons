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
| //action all <command> | Send a command on all characters |
| //action [on|off] | Turn Action on or off |
| //action hud [on|off] | Turn the HUD on or off |
| //action hud column <#> | Set the maximum actions per HUD column |
| //action [job ability|spell] [me|target] claimed (optional) [engaged|idle|both] [on|off] | Add or update an action |
| //action remove [job ability|spell] | Remove an action |
| //action [clear|list] | Clear or list current actions |
| //action [save|load|delete] <profile> | Save, load, or delete profile |
| //action profiles | List saved profiles |
