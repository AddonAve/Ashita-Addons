**Superwarp** is an Ashita addon that lets you travel from a nearby warp NPC or device using chat commands. Each character needs access to the destination and enough currency
for the trip.

The original Windower addon was written by Akaden.

# General and group commands

| Command | What it does |
| --- | --- |
| `/sw` | Use the nearby warp system’s default action. |
| `/sw (destination)` | Choose a destination through the nearest warp system. Try `/sw rab` for Rabao. |
| `/sw p` or `/sw a` | Use `/sw p` for your party or `/sw a` for all local characters. |
| `/hp party (zone) [number]` | Send party members to a home point. Example — `/hp party Port Jeuno 2`. |
| `/hp all (zone) [number]` | Send all local characters to a home point. Example — `/hp all Port Jeuno 2`. |
| `/sw cancel [all/party]` | Cancel a pending warp for yourself or the specified group. |
| `/sw reset [all/party]` | Try to clear a stuck menu for yourself or the specified group. |
| `/sw display` | Show or hide the group warp progress display. |
| `/sw missing` | List locked destinations for the nearby warp system, where supported. |
| `/sw hpdefaults` | Switch between the original and newer default home points. |
| `/sw chest [tower]` | Show the next Limbus chest or record a tower with a command such as `/sw chest nw`. |
| `/sw sync` | Share your Limbus chest order with other local characters. |
| `/sw debug` | Turn debug logging on or off. |
| `/sw understood` | Hide startup messages. |

# Abyssea

`/ab` or `/aa`

| Command | What it does |
| --- | --- |
| `/ab conflux number` | Travel to a numbered conflux in your current Abyssea zone. Example — `/ab 3`. |
| `/ab enter` | Enter the Abyssea zone linked to the nearby entrance. |
| `/ab exit` | Leave Abyssea. |

# Campaign

`/ca` or `/cn`

| Command | What it does |
| --- | --- |
| `/ca zone name` | Travel to a Shadowreign zone from a Campaign Arbiter in a past city. |
| `/ca return` | Return to your past home nation through a Campaign field NPC. |
| `/ca port` | Cross a Cavernous Maw. |

# Escha

`/ew` or `/ea`

| Command | What it does |
| --- | --- |
| `/ew portal number` | Travel to a numbered portal in the current zone. Example — `/ew 4`. |
| `/ew enter` | Enter the Escha zone linked to the nearby entrance. |
| `/ew domain` | Obtain Elvorseal if needed and travel to the Domain Invasion arena. |
| `/ew domain return` | Return Elvorseal. |
| `/ew exit` | Leave Escha. |

# Mog Garden

`/mg`

| Command | What it does |
| --- | --- |
| `/mg zone` | Enter from Eastern or Western Adoulin or a port’s Mog Dinghy. Use the dinghy inside to leave. |

# Home Points

`/hp` or `/ho`

| Command | What it does |
| --- | --- |
| `/hp zone name [homepoint_number]` | Travel to a home point. Include the number to choose a specific one. |
| `/hp set` | Set the nearest home point as your return point. |

# Incursion

`/in` or `/inc`

| Command | What it does |
| --- | --- |
| `/in [boss name]` | Travel to a boss chamber. Example — `/in ymmr`. |

# Limbus

`/li` or `/te` or `/ap`

| Command | What it does |
| --- | --- |
| `/li (tower and floor)` | Specify a tower and floor. Example — `/li nw1`. |
| `/li next` | Go to the first unfinished floor in sequence. If it is in another tower, return to the entrance. |
| `/li random` | Prioritize floors with missing data, then finish the current tower. |
| `/li port` | Advance one floor or return to the entrance from the last floor. |
| `/li back` | Go back one floor or return to the entrance from the first floor. |
| `/li enter` | Enter Apollyon. |
| `/li exit` | Leave Apollyon. |

# Odyssey

`/od` or `/ody`

| Command | What it does |
| --- | --- |
| `/od (1-3)` | Travel to translocator 1, 2, or 3. Example — `/od 2`. |
| `/od port` | Cross a Veridical Conflux. |
| `/od exit` | Leave Odyssey. |

# Runic Portals

`/po` or `/ps`

| Command | What it does |
| --- | --- |
| `/po staging point` | Travel to a Runic Portal staging point. |
| `/po return` | Return to Whitegate from a staging point. |
| `/po assault` | Travel to the staging point for your current Assault tag. |

# Proto-Waypoints

`/pwp` or `/pw`

| Command | What it does |
| --- | --- |
| `/pwp zone name` | Travel to a geomagnetic fount in the specified zone. |

# Sortie

`/so` or `/se`

| Command | What it does |
| --- | --- |
| `/so (s/a/b/c/d or 0-4)` | Use a Device to travel to the starting point or area A–D. Example — `/so b`. |
| `/so port` | Cross a Bitzer or Gadget. |
| `/so normal` | Set Aminon to normal difficulty and enter the chamber. |
| `/so hard` | Set Aminon to hard difficulty and enter the chamber. |
| `/so repop` | Rematerialize monsters at a Device or lower-floor Bitzer. |

# Spacial Displacements

`/spd`

| Command | What it does |
| --- | --- |
| `/spd enter` | Enter Monarch Linn from Riverne – Site #B01. |

# Survival Guides

`/sg` or `/sur`

| Command | What it does |
| --- | --- |
| `/sg zone name` | Travel to the Survival Guide in the specified zone. |

# Unity

`/un` or `/uy`

| Command | What it does |
| --- | --- |
| `/un zone name` | Travel to the specified zone through a Unity NPC. |

# Voidwatch

`/vw` or `/vo`

| Command | What it does |
| --- | --- |
| `/vw zone name` | Travel to the specified zone through a Voidwatch NPC. |

# Walk of Echoes

`/we` or `/woe`

| Command | What it does |
| --- | --- |
| `/woe enter` | Enter a battlefield inside Walk of Echoes. |
| `/woe exit` | Leave a battlefield. |
| `/woe zone` | Use the blank Veridical Conflux to enter or leave Walk of Echoes. |

# Waypoints

`/wp` or `/wa`

| Command | What it does |
| --- | --- |
| `/wp zone name [waypoint number]` | Travel to a waypoint. Add a number to select a specific waypoint in the zone. |

# Help panel

| Command | What it does |
| --- | --- |
| `/sw help opacity (0-100)` | Set the help panel background opacity. Use `/sw help opacity 50` for a half-transparent background. |

# Travel tips

1. **Destination names** — Matching ignores spaces and punctuation. For example, `southernsand` can match Southern San d’Oria.
	Include the destination number when the choice matters.
2. **Group travel** — Put `party` or `p` before the destination or action for local party members. Use `all`, `a`, or `@all` for all local characters running Superwarp.
	For example, `/li p next` advances your party in Limbus.
3. **Same-zone travel** — Some trips within a zone skip the normal fade. The `enable_same_zone_teleport` option controls this where the warp system allows it.
4. **If a warp stalls** — Check your distance from the NPC, destination unlocks, and currency. Use `/sw cancel` to stop retries. If the menu stays locked, try `/sw reset`.

# Credits

Thanks to Ivaar and Thorny for waypoint currency research, Kenshi for same-zone coordinates, Lili for destination matching, and Staticvoid for work on Sortie, Odyssey,
Temenos, Apollyon, and Campaign. Ivaar also contributed research on Elvorseal, destination unlocks, and menu resets.
