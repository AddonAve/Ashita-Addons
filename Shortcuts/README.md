**Shortcuts** is an Ashita addon that turns abbreviated spells, abilities, and targets into full Final Fantasy XI commands.

The original Windower addon was written by Byrth.

## Features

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
- Stores aliases in `\data\aliases.xml`. Edit that file to customize aliases, then reload the addon to apply the changes.
