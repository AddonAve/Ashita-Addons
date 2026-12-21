**Send** is an Ashita addon that lets you send commands to one or more characters running on the same computer.

The original Windower addon was written by Byrth and Lili.

# Features

**IPC Multi-Character Support**
- Load Send on each character you want to send commands to or from.
- Send a command to a character by name or to all characters with a specific main job.
- Character names and job abbreviations are case-insensitive.
- Use `@all` to include yourself or `@others` to exclude yourself.
	+ `/send @others /follow <meid>` makes your other characters follow you.

**Party and Zone Commands**
- Use `@party` to include yourself and members of your immediate party. Members of other alliance parties are excluded.
- Use `@zone` to include yourself and all characters in your current zone, even if they are outside your party.

**Target IDs**
- Send replaces `<meid>` with your character’s ID and `<tid>` with your current target’s ID before sending the command.
	+ `/send character /ma "Cure IV" <meid>` tells character to cast Cure IV on you.
	+ `/send character /ma "Cure IV" <me>` tells character to cast Cure IV on themselves.
	+ `/send character /ma "Cure IV" <tid>` tells character to cast Cure IV on your current target.
- Use `<petid>` for your pet, `<focustid>` for your focus target, or `<ftid>` for your adventuring fellow.
- Send leaves the tag unchanged if it cannot find the target’s ID.

**Chat Messages and Debug Mode**
- Use `atc` to display a message in each selected character’s chat log.
	+ `/send @all atc Ready to move` displays `[Send] Ready to move`.
- Turn on debug mode to see outgoing and incoming IPC messages on the character running the debug command.

# Commands

List commands: /send help

| Command | Action |
| - | - |
| /send (name) (command) | Send to one character by name |
| /send @(job) (command) | Send to characters with the specified main job, such as @whm |
| /send @all (command) | Send to all characters, including yourself |
| /send @others (command) | Send to all characters except yourself |
| /send @party (command) | Send to your party, including yourself |
| /send @zone (command) | Send to everyone running Send in your zone, including yourself |
| /send (recipient) atc (message) | Display a message in the selected chat logs |
| /send @debug [on/off] | Turn debug mode on or off |

Use `@a`, `@o`, `@p`, and `@z` as shortcuts for `@all`, `@others`, `@party`, and `@zone`, respectively.
