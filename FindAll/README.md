**FindAll** is an Ashita addon that lets you search for items, gear, and key items across all your characters. It uses the last saved
inventory for characters who are offline.

The original Windower addon was written by Zohno.

# Commands

List commands: /findall help

| Command | Action |
| - | - |
| `/findall` | Refresh inventories for all active characters |
| `/findall <item>` | Search all saved characters for an item |
| `/find <item>` | Search the current character |
| `/findall :<name>` | List all items on a character |
| `/findall :<name> <item>` | Search one character for an item |
| `/findall :<name1> :<name2> <item>` | Search multiple characters for an item |
| `/findall !<name> <item>` | Exclude a character from the search |
| `/findall <item> -e<filename>` | Save search results as a CSV file in the data folder |
| `/findall <item> --export=<filename>` | Save the same CSV file using the long form of the export option |
| `/findall help opacity <0-100>` | Set the help panel background opacity (default 50%) |
