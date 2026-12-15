--[[
* Addons - Copyright (c) 2026 Ashita Development Team
* Contact: https://www.ashitaxi.com/
* Contact: https://discord.gg/Ashita
*
* This file is part of Ashita.
*
* Ashita is free software: you can redistribute it and/or modify
* it under the terms of the GNU General Public License as published by
* the Free Software Foundation, either version 3 of the License, or
* (at your option) any later version.
*
* Ashita is distributed in the hope that it will be useful,
* but WITHOUT ANY WARRANTY; without even the implied warranty of
* MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
* GNU General Public License for more details.
*
* You should have received a copy of the GNU General Public License
* along with Ashita.  If not, see <https://www.gnu.org/licenses/>.
--]]

addon.name = 'Superwarp'
addon.author = 'Created by Akaden, ported by Addon Ave'
addon.version = '1.1.3'

require('common')
local settings_api = require('settings')
local chat = require('chat')
local struct = require('struct')
local ffi = require('ffi')
local bit = require('bit')
local game = require('game')
local wire = require('wire')
local ipc = require('ipc')
local clock = ipc.clock
local legacy_settings = require('legacy_settings')

local function say(message)
print(chat.header(addon.name):append(chat.color1(1, tostring(message))))
end

local function schedule(fn, delay, ...)
local args, count = {...}, select('#', ...)
ashita.tasks.once(tonumber(delay) or 0, function()
fn(unpack(args, 1, count))
end)
end

local function convert_auto_translate(text)
return AshitaCore:GetChatManager():ParseAutoTranslate(text, false) or text
end

require('sendall')
require('fuzzyfind')

maps = require('map/maps')

warp_list = T{}
for k, map in pairs(maps) do
if type(map.short_name) == 'table' then
for _, alias in ipairs(map.short_name) do
warp_list:append(alias)
end
else
warp_list:append(map.short_name)
end
end

sub_zone_aliases = {
['e'] = 'Entrance',
['ah'] = 'Auction House',
['auction'] = 'Auction House',
['mh'] = 'Mog House',
['mog'] = 'Mog House',
['house'] = 'Mog House',
['fs'] = 'Frontier Station',
['ed'] = 'Enigmatic Device',
}

local defaults = T{
debug = false,
send_all_delay = 0.3,                   -- delay (seconds) between each character
max_retries = 6,                        -- max retries for loading NPCs.
retry_delay = 2,                        -- delay (seconds) between retries
simulated_response_time = 0,            -- response time (seconds) for selecting a single menu item. Note this can happen multiple times per warp.
simulated_response_variation = 0,       -- random variation (seconds) from the base simulated_response_time in either direction (+ or -)
default_packet_wait_timeout = 3,        -- timeout (seconds) for waiting on a packet response before continuing on.
enable_same_zone_teleport = true,       -- enable teleporting between points in the same zone. This is the default behavior in-game. Turning it off will look different than teleporting manually.
enable_fast_retry_on_interrupt = false, -- after an event skip event, attempt a fast-retry that doesn't wait for packets or delay.
use_tabs_at_survival_guides = false,    -- use tabs instead of gil at survival guides.
stop_autorun_before_warp = true,        -- stop autorunning before using any warp system or subcommand
command_before_warp = '',               -- queue this Ashita command before using any warp system or subcommand
command_delay_on_arrival = 5,           -- delay before running command_on_arrival
command_on_arrival = '',                -- queue this Ashita command on arriving at the next location.
target_npc = true,                      -- locally target the warp/subcommand npc.
simulate_client_lock = false,           -- lock the local client during a warp/subcommand, simulating menu behavior.
send_all_order_mode = 'melast',         -- order modes: melast, mefirst, alphabetical
send_all_display = true,
chat_log_use = 'log',                   -- log messages to 'log', 'console', or 'none'. If debug is on, it will always log to the chat log
understood = false,
favorites = {},
shortcuts = {},
hp_legacy_defaults = true,
limbus_chests = {
temenos = {
["N7"] = 1,["W7"] = 2,["E7"] = 3,["C4"] = 4
},
apollyon = {
["NW5"] = 1,["SW4"] = 2,["NE5"] = 3,["SE4"] = 4
}
},
limbus_chest_order = {
temenos = {
["N4"] = 1,["W4"] = 2,["E4"] = 3,["C3"] = 4
},
apollyon = {
["NW5"] = 1,["SW4"] = 2,["NE5"] = 3,["SE4"] = 4
}
},
}
local settings = settings_api.load(defaults)

local function apply_settings(current, name)
settings = current
local changed = false
if not settings.imported_windower_settings and name and name ~= '' then
local preset = legacy_settings[name:lower()] or legacy_settings['']
for key, value in pairs(preset) do
if defaults[key] ~= nil or key == 'version' then
settings[key] = type(value) == 'table' and T(value):copy(true) or value
end
end
settings.imported_windower_settings = true
changed = true
end

local bounds = {
send_all_delay = {0, 5},
max_retries = {1, 20},
retry_delay = {1, 10},
simulated_response_time = {0, 5},
default_packet_wait_timeout = {2, 4},
}
for key, range in pairs(bounds) do
local value = math.max(range[1], math.min(range[2], settings[key]))
changed = changed or settings[key] ~= value
settings[key] = value
end
if changed then settings_api.save() end
end

local logged_in_player = game.player()
local zoning = not logged_in_player
apply_settings(settings, logged_in_player and logged_in_player.name)
local current_zone = game.zone()
local in_limbus_zone = (current_zone == 37 or current_zone == 38)
local timing = {}
timing.warp_cmd_time = nil
timing.warp_init_time = nil
local smartcmd = false
local smartcheck
if not (maps.abyssea.target_ids and maps.campaign.target_ids and maps.odyssey.all_warp_zones and maps.incursion and maps.walkofechoes.all_warp_zones) then --Version check
smartcheck = false
else
smartcheck = true
end
local warp_ident = nil
local state = {
current_sub_cmd = nil,
warp_interrupted = nil,
warp_confirmed = nil,
loop_count = nil,
fast_retry = false,
debug_stack = T{},
client_lock = false,
}

local prev_location = nil
local confirm_msg = ''
local function add_table_entry(zone, entry)
local t = settings.limbus_chest_order[zone]
if not t or not t[entry] then
return
end

if t[entry] == 1 then
return
end

local chests = {}

for name, rank in pairs(t) do
chests[#chests + 1] = {name = name, rank = rank}
end

table.sort(chests, function(a, b)
if a.name == entry then
return true
elseif b.name == entry then
return false
elseif a.rank ~= b.rank then
return a.rank < b.rank
else
return a.name < b.name
end
end)

for i, chest in ipairs(chests) do
t[chest.name] = i
end

settings_api.save()
end

local function migrate_limbus_chest_order()
-- Already migrated
if settings.version == 2 then
return
end

local old = settings.limbus_chests or {}

settings.limbus_chest_order = {
apollyon = {},
temenos = {},
}
-- Preserve Apollyon order
if old.apollyon then
settings.limbus_chest_order.apollyon = {
["NW5"] = old.apollyon.NW5 or 4,
["SW4"] = old.apollyon.SW4 or 3,
["NE5"] = old.apollyon.NE5 or 2,
["SE4"] = old.apollyon.SE4 or 1,
}
end
-- Preserve Temenos order (old -> new floor names)
if old.temenos then
settings.limbus_chest_order.temenos = {
["N4"] = old.temenos.N7 or old.temenos.N4 or 4,
["W4"] = old.temenos.W7 or old.temenos.W4 or 3,
["E4"] = old.temenos.E7 or old.temenos.E4 or 2,
["C3"] = old.temenos.C4 or old.temenos.C3 or 1,
}
end
settings.version = 2
settings_api.save()
end
-- Handle one time table conversion for new temenos floor format.
if logged_in_player then migrate_limbus_chest_order() end
settings_api.register('settings', 'superwarp_character_settings', function(updated)
local player = game.player()
apply_settings(updated, player and player.name)
if player then migrate_limbus_chest_order() end
end)

local function set_chest_order(data)
data = data:lower()
local zone, tower
if data:find("nw", 1, true) then
zone, tower = "apollyon" , "NW5"
elseif data:find("sw", 1, true) then
zone, tower = "apollyon" , "SW4"
elseif data:find("ne", 1, true) then
zone, tower = "apollyon" , "NE5"
elseif data:find("se", 1, true) then
zone, tower = "apollyon" , "SE4"
elseif data:find("n", 1, true) then
zone, tower = "temenos" , "N4"
elseif data:find("w", 1, true) then
zone, tower = "temenos" , "W4"
elseif data:find("e", 1, true) then
zone, tower = "temenos" , "E4"
elseif data:find("c", 1, true) then
zone, tower = "temenos" , "C3"
else
log("Invalid argument, chest order tracking not updated.")
return
end
log("Chest tracking updated. "..tower.." stored as most recently opened chest in "..zone..".")
add_table_entry(zone, tower)
end

function sync_chest_data(chestdata)
settings.limbus_chest_order = chestdata
settings_api.save()
log('Limbus chest data synced.')
end

function log(msg)
if settings.chat_log_use == 'log' or settings.debug then
say(msg)
elseif settings.chat_log_use == 'console' then
say(msg)
end
end

function warp_debug(msg)
if settings.debug then
log('debug: '..msg)
else
state.debug_stack:append('debug: '..msg)
end
end

function has_bit(data, x)
return wire.bits(data, math.floor(x / 8) + 1, 1, x % 8 + 1) ~= 0
end

local function get_keys(t)
local keys = T{}
for k, v in pairs(t) do
keys:append(k)
end
return keys
end

function order_participants(participants)
local player = game.player().name
if settings.send_all_order_mode ~= 'alphabetical' then
participants:delete(player)
end
table.sort(participants)
if settings.send_all_order_mode == 'melast' then
participants:append(player)
elseif settings.send_all_order_mode == 'mefirst' then
participants = T{player}:extend(participants)
end
return participants
end

local function get_party_members(local_members)
local members = T{}
for _, name in ipairs(game.party_names()) do
if local_members:contains(name) then
members:append(name)
end
end
return members
end

function wiggle_value(value, variation)
return math.max(0, value + (math.random() * 2 * variation - variation))
end

--- resolve sub-zone target aliases (ah -> auction house, etc.)
local function resolve_sub_zone_aliases(raw)
if raw == nil then return nil end
if type(raw) == 'number' then return raw end
local raw_lower = raw:lower()

if sub_zone_aliases[raw_lower] then return sub_zone_aliases[raw_lower] end

return raw
end

local function resolve_shortcuts(t, selection)
if selection.shortcut == nil then return selection end

return resolve_shortcuts(t, t[selection.shortcut])
end

local function resolve_waypoint_subzone(map_name, search_term)
local best_zone, best_sub_zone, best_score, best_map

for zone_name, zone_map in pairs(maps[map_name].warpdata) do
if type(zone_map) == 'table' and not (zone_map.index or zone_map.shortcut) then
local sub_keys = get_keys(zone_map)
local sub_name, sub_score = fmatch(search_term, sub_keys)

if sub_name and sub_score then
local sub_zone_map = zone_map[sub_name]
if sub_zone_map then
sub_zone_map = resolve_shortcuts(zone_map, sub_zone_map)
if sub_zone_map and sub_zone_map.index then
if not best_score or sub_score > best_score then
best_zone = zone_name
best_sub_zone = sub_name
best_score = sub_score
best_map = sub_zone_map
end
end
end
end
end
end

return best_zone, best_sub_zone, best_map, best_score
end

local function resolve_warp(map_name, zone, sub_zone)
if settings.shortcuts and settings.shortcuts[map_name] then
local shortcut_map = settings.shortcuts[map_name][zone]
if shortcut_map ~= nil then
if shortcut_map.sub_zone ~= nil then
warp_debug("found custom shortcut: "..zone.." -> "..shortcut_map.zone.." "..shortcut_map.sub_zone)
sub_zone = tostring(shortcut_map.sub_zone)
else
warp_debug("found custom shortcut: "..zone.." -> "..shortcut_map.zone)
end
zone = shortcut_map.zone
end
end

local closest_zone_name, closest_zone_value = fmatch(zone, get_keys(maps[map_name].warpdata))
if closest_zone_name and closest_zone_value >= 3 and closest_zone_value >= #zone then
warp_debug('Search success. Term="'..zone..'", nearest match="'..(closest_zone_name or nil)..'", value='..(closest_zone_value or '-1'))
local zone_map = maps[map_name].warpdata[closest_zone_name]
if type(zone_map) == 'table' and not (zone_map.index or zone_map.shortcut) then
if sub_zone ~= nil then
local closest_sub_zone_name = fmatch(sub_zone, get_keys(zone_map))
local sub_zone_map = zone_map[closest_sub_zone_name]
if sub_zone_map then
sub_zone_map = resolve_shortcuts(zone_map, sub_zone_map)
if sub_zone_map.index then
warp_debug('found warp index: '..closest_zone_name..'/'..closest_sub_zone_name..' ('..sub_zone_map.index..')')
return sub_zone_map, closest_zone_name..' - '..closest_sub_zone_name
else
log("Found closest sub-zone, but index is not specified.")
return nil
end
else
log('Found zone ('..closest_zone_name..'), but not sub zone: "'..sub_zone..'"')
return nil
end
else
if settings.favorites and settings.favorites[map_name] then
local favorite_result = settings.favorites[map_name][get_fuzzy_name(closest_zone_name)]
if favorite_result then
local fr = tostring(resolve_sub_zone_aliases(favorite_result))
local sub_zone_map = zone_map[fr]
if sub_zone_map then
sub_zone_map = resolve_shortcuts(zone_map, sub_zone_map)

warp_debug('Found zone ('..closest_zone_name..'), but no sub-zone listed, using favorite ('..fr..')')
return sub_zone_map, closest_zone_name..' - '..fr.." (F)"
end
end
--for fz, fsz in pairs(settings.favorites[map_name]) do
--    if get_fuzzy_name(fz) == get_fuzzy_name(closest_zone_name) then
--        for sz, sub_zone_map in pairs(zone_map) do
--            if sz == tostring(resolve_sub_zone_aliases(fsz)) then
--                if sub_zone_map.shortcut then
--                    if zone_map[sub_zone_map.shortcut] and type(zone_map[sub_zone_map.shortcut]) == 'table' then
--                        debug ('found shortcut: '..sub_zone_map.shortcut)
--                        sub_zone_map = zone_map[sub_zone_map.shortcut]
--                    end
--                end
--                warp_debug('Found zone ('..closest_zone_name..'), but no sub-zone listed, using favorite ('..sz..')')
--                return sub_zone_map, closest_zone_name..' - '..sz.." (F)"
--            end
--        end
--    end
--end
end
for sz, sub_zone_map in pairs(zone_map) do
if sub_zone_map.shortcut then
if zone_map[sub_zone_map.shortcut] and type(zone_map[sub_zone_map.shortcut]) == 'table' then
debug ('found shortcut: '..sub_zone_map.shortcut)
sub_zone_map = zone_map[sub_zone_map.shortcut]
end
end
warp_debug('Found zone ('..closest_zone_name..'), but no sub-zone listed, using first ('..sz..')')
return sub_zone_map, closest_zone_name..' - '..sz
end
end
else
warp_debug("Found zone settings. No sub-zones defined.")
return zone_map, closest_zone_name    
end
elseif map_name == 'waypoints' then
local subzone_term = zone and zone:match('([^%s]+)$') or zone
local global_zone, global_sub_zone, global_map, global_score = resolve_waypoint_subzone(map_name, subzone_term)
if global_map and global_score and global_score >= 3 and global_score >= #subzone_term then
warp_debug('Global sub-zone search success. Term="'..subzone_term..'", zone="'..global_zone..'", sub-zone="'..global_sub_zone..'", value='..global_score)
return global_map, global_zone..' - '..global_sub_zone
elseif zone and closest_zone_name then
log('Search returned no matches: '..zone)
warp_debug('Failed search. Term="'..zone..'", nearest match="'..(closest_zone_name or nil)..'", value='..(closest_zone_value or '-1'))
else
log('Search returned no matches.')
warp_debug('Failed search.')
end
elseif zone and closest_zone_name then
log('Search returned no matches: '..zone)
warp_debug('Failed search. Term="'..zone..'", nearest match="'..(closest_zone_name or nil)..'", value='..(closest_zone_value or '-1'))
else
log('Search returned no matches.')
warp_debug('Failed search.')
end
return nil
end

function poke_npc(id, index)
local activity = current_activity
if not activity or not id or not index then return end

activity.poked_npc_id = id
activity.poked_npc_index = index

while current_activity == activity and not activity.caught_poke do
local npc = game.entity(index)
local player = game.player()
if not player or not npc or npc.id ~= id or game.distance_squared(player, npc) > 36 then
log('The warp NPC is no longer within 6 yalms. Move closer and retry.')
current_activity = nil
break
end

activity.poke_observation = nil
activity.poke_time = clock()
warp_debug(('Queued NPC interaction for %s (ID %d, index %d).'):format(npc.name, id, index))
if wire.interact(id, index) == false then
activity.poke_observation = 'the client packet queue rejected the interaction'
end

coroutine.sleep(settings.default_packet_wait_timeout)
if current_activity ~= activity or activity.caught_poke then return end

local observation = activity.poke_observation or 'Ashita did not report the outgoing interaction'
if state.loop_count <= 0 then
log(('No menu opened for %s (%s). Use /sw debug for the packet trace.'):format(npc.name, observation))
current_activity = nil
break
end
state.loop_count = state.loop_count - 1
log(('Timed out waiting for %s (%s). Retrying...'):format(npc.name, observation))
end
end

local last_status

function set_target(index)
local player = game.player()
local target = game.entity(index)
if player and target then
wire.target(player, target)
end
end

function client_lock(target_index)
local was_locked = state.client_lock
state.client_lock = target_index ~= nil
if target_index then set_target(target_index) end
if last_status and (was_locked or state.client_lock) then
wire.replay_status(wire.set_lock(last_status, state.client_lock))
end
end

local function distance_sqd(a, b)
local dx, dy = b.x-a.x, b.y-a.y
return dy*dy + dx*dx
end

function get_fuzzy_name(name)
return tostring(name):lower():gsub("%s", ""):gsub("%p", "")
end

local function find_npc(needles)
local player = game.player()
local target_npc, distance, npc_key = nil, nil, nil
if not player then
return nil, nil, nil
end
for index, npc_data in pairs(needles) do
local npc = game.entity(index)
if npc and npc.valid_target then
local true_distance = math.sqrt(game.distance_squared(npc, player))
if true_distance < 25 then
if not target_npc or npc.distance < distance then
target_npc = npc
distance = npc.distance
npc_key = npc_data.key
end
end
end
end
return target_npc, distance, npc_key
end

-- Thanks to Ivaar for these two:
function general_release()
wire.release(0)
wire.release(1)
end

function release(menu_id)
wire.release(2, menu_id)
wire.release(1)
end

function reset(quiet)
client_lock()
if last_npc ~= nil and last_menu ~= nil then
general_release()
release(last_menu)
local packet = wire.action(0x05B, {})
packet["Target"]=last_npc
packet["Option Index"]="0"
packet["_unknown1"]="16384"
packet["Target Index"]=last_npc_index
packet["Automated Message"]=false
packet["_unknown2"]=0
packet["Zone"]=game.zone()
packet["Menu ID"]=last_menu
wire.send(packet)
last_activity = current_activity
if current_activity then
current_activity.canceled = true
end
current_activity = nil
last_npc = nil
last_npc_index = nil
last_menu = nil

if not quiet then
state.loop_count = 0 -- If we did a cancel / reset command we want to cancel the warp queue.
log('No warp scheduled.')
end
else
general_release()
last_npc = nil
last_npc_index = nil
last_menu = nil
current_activity = nil
if not quiet then
state.loop_count = 0 -- If we did a cancel / reset command we want to cancel the warp queue.
log('No warp scheduled.')
end
end
end

local function handle_before_warp()
if settings.stop_autorun_before_warp then
warp_debug('stopping autorun before warp')
game.stop_autorun() -- stop autorun
end
if settings.command_before_warp and type(settings.command_before_warp) == 'string' and settings.command_before_warp ~= '' then
warp_debug('running command before warp: '..settings.command_before_warp)
game.queue(settings.command_before_warp)
end
end

local function handle_on_arrival()
if settings.command_on_arrival and type(settings.command_on_arrival) == 'string' and settings.command_on_arrival ~= '' then
warp_debug('running command on arrival: '..settings.command_on_arrival)
game.queue(settings.command_on_arrival)
end
end

local function do_warp(map_name, zone, sub_zone)
local map = maps[map_name]

local warp_settings, display_name = resolve_warp(map_name, zone, sub_zone)
if warp_settings and warp_settings.index then
local npc, dist, npc_key
if map.zone_npc_list then
npc, dist, npc_key = find_npc(map.zone_npc_list('warp'))
end
warp_settings.npc = npc and npc.index or warp_settings.npc

if not npc then
if state.loop_count > 0 then
log('No ' .. map.npc_plural .. ' found! Retrying...')
state.loop_count = state.loop_count - 1
schedule(do_warp, settings.retry_delay, map_name, zone, sub_zone)
else
log('No ' .. map.npc_plural .. ' found!')
timing.warp_cmd_time = nil
end
elseif dist > 6^2 then
if state.loop_count > 0 then
log(npc.name .. ' found, but too far! Retrying...')
state.loop_count = state.loop_count - 1
schedule(do_warp, settings.retry_delay, map_name, zone, sub_zone)
else
log(npc.name .. ' found, but too far!')
timing.warp_cmd_time = nil
end
elseif npc_key and (warp_settings.key == npc_key or npc_key == '1' and not warp_settings.key and warp_settings.npc == npc.index) and warp_settings.zone == game.zone() then
log("You are already at "..display_name.."! Teleport canceled.")
local player = game.player()
if player and player.name == warp_sender then
confirm_msg = 'All warps finished.'
warp_listener(true, player.name)
elseif player and current_warp_id then
ipc.send('confirm '..current_warp_id..' '..player.name)
end
state.loop_count = 0
elseif npc.id and npc.index then
current_activity = {type=map_name, npc=npc, activity_settings=warp_settings, zone=zone, sub_zone=sub_zone, warp_ident = warp_ident}
handle_before_warp()
log('Warping via ' .. npc.name .. ' to '..display_name..'.')
timing.warp_init_time = clock()
if timing.warp_cmd_time then
warp_debug("Warp initialization time: "..string.format("%.3f", timing.warp_init_time - timing.warp_cmd_time).." seconds")
timing.warp_cmd_time = nil
timing.warp_init_time = nil
end
poke_npc(npc.id, npc.index)
end
else
timing.warp_cmd_time = nil
state.loop_count = 0
end
end

local function do_sub_cmd(map_name, sub_cmd, args)
local map = maps[map_name]

local npc, dist = find_npc(map.zone_npc_list(sub_cmd))

if not npc then
if state.loop_count > 0 then
log('No '..map.npc_plural..' found! Retrying...')
state.loop_count = state.loop_count - 1
schedule(do_sub_cmd, settings.retry_delay, map_name, sub_cmd, args)
else
log('No '..map.npc_plural..' found!')
timing.warp_cmd_time = nil
end

elseif dist > 6^2 then
if state.loop_count > 0 then
log(npc.name..' found, but too far! Retrying...')
state.loop_count = state.loop_count - 1
schedule(do_sub_cmd, settings.retry_delay, map_name, sub_cmd, args)
else
log(npc.name..' found, but too far!')
timing.warp_cmd_time = nil
end
elseif npc and npc.id and npc.index and dist <= 6^2 then
current_activity = {type=map_name, sub_cmd=sub_cmd, args=args, npc=npc, warp_ident = warp_ident}
if current_activity.sub_cmd then
state.current_sub_cmd = current_activity.sub_cmd
end
handle_before_warp()
timing.warp_init_time = clock()
if timing.warp_cmd_time then
warp_debug("Warp initialization time: "..string.format("%.3f", timing.warp_init_time - timing.warp_cmd_time).." seconds")
timing.warp_cmd_time = nil
timing.warp_init_time = nil
end
poke_npc(npc.id, npc.index)
end
end

local function do_find_missing_destinations(map_name, args)
local map = maps[map_name]
local npc, dist = find_npc(map.zone_npc_list('warp'))

if not npc then
if state.loop_count > 0 then
log('No '..map.npc_plural..' found! Retrying...')
state.loop_count = state.loop_count - 1
schedule(do_find_missing_destinations, settings.retry_delay, map_name, args)
else
log('No '..map.npc_plural..' found!')
timing.warp_cmd_time = nil
end
elseif dist > 6^2 then
if state.loop_count > 0 then
log(npc.name..' found, but too far! Retrying...')
state.loop_count = state.loop_count - 1
schedule(do_find_missing_destinations, settings.retry_delay, map_name, args)
else
log(npc.name..' found, but too far!')
timing.warp_cmd_time = nil
end
elseif npc and npc.id and npc.index and dist <= 6^2 then
local max_results = 999999
if #args > 0 then
max_results = tonumber(args[1]) or 999999 
end
current_activity = {type=map_name, find_missing=true, missing_max=max_results, args=args, npc=npc, warp_ident = warp_ident}
timing.warp_init_time = clock()
if timing.warp_cmd_time then
warp_debug("Warp initialization time: "..string.format("%.3f", timing.warp_init_time - timing.warp_cmd_time).." seconds")
timing.warp_cmd_time = nil
timing.warp_init_time = nil
end
poke_npc(npc.id, npc.index)
end    
end

local function handle_map_short_name(map, name)
if not map or not map.short_name or not name then return false end
if type(map.short_name) == 'string' then
return map.short_name:lower() == name:lower()
elseif type(map.short_name) == 'table' then
for _, alias in ipairs(map.short_name) do
if type(alias) == 'string' and alias:lower() == name:lower() then
return true
end
end
end
return false
end

local function handle_warp(warp, args, fast_retry, retries_remaining, current_sub_cmd)
warp = warp:lower()
if retries_remaining == nil then
state.loop_count = settings.max_retries
else
state.loop_count = retries_remaining
end
state.fast_retry = fast_retry
state.warp_interrupted = false
-- make args safe to index
if args:length() == 0 then
-- no args provided; make an empty string so :lower() calls won't error
args:append('') 
end
-- because I can't stop typing "hp warp X" because I've been trained. 
if args[1] and args[1]:lower() == 'warp' or (args[1] and args[1]:lower() == 'w') then 
args:remove(1) 
if args:length() == 0 then args:append('') end
end
local all = T{'all','a','@all'}:contains(args[1]:lower()) and (args[2] or smartcmd)
local party = T{'party','p','@party'}:contains(args[1]:lower()) and (args[2] or smartcmd)
if all or party then 
args:remove(1) 

local participants = nil
if all then
participants = get_participants()
elseif party then
participants = get_party_members(get_participants())
end
participants = order_participants(participants)
warp_debug('sending warp to all: '..participants:concat(', '))
confirm_msg = 'All warps confirmed.'
send_all_with_confirm(
warp..' '..args:concat(' '),
settings.send_all_delay,
participants,
function(warp_id, entry)
log(confirm_msg)
end,
settings.send_all_display
)
--send_all(warp..' '..args:concat(' '), settings.send_all_delay, participants)

return
end
warp_ident = ((warp_ident and warp_ident) or 0) + 1
smartcmd = false
if args[1] and args[1]:lower() == 'missing' then
args:remove(1)         
for key,map in pairs(maps) do
if handle_map_short_name(map, warp) then
do_find_missing_destinations(key, args)
return
end
end
return
end
state.current_warp = warp
state.current_args = args:copy()

for key,map in pairs(maps) do
if handle_map_short_name(map, warp) then
local sub_cmd = nil
if map.sub_commands then
for sc, fn in pairs(map.sub_commands) do
if sc:lower() == (args[1] and args[1]:lower() or '') then
sub_cmd = sc
end
end
end
if current_sub_cmd then
do_sub_cmd(key, current_sub_cmd, args)
return
elseif sub_cmd then
args:remove(1)
do_sub_cmd(key, sub_cmd, args)
return
else
local sub_zone_target = nil
if map.sub_zone_targets then
local last_arg = args:last() or ''
local target_candidate = resolve_sub_zone_aliases(last_arg)
if map.sub_zone_targets:contains(target_candidate:lower()) then
sub_zone_target = target_candidate
args:remove(args:length())
end
end
local zone = game.zone()
local zone_target = args:concat(' ')
-- Default named destinations to point 1 before map-specific defaults run.
if zone_target ~= '' and not sub_zone_target and not map.auto_select_zone and map.warpdata then
    local shortcuts = settings.shortcuts and settings.shortcuts[key]
    local shortcut = shortcuts and shortcuts[zone_target]
    if not shortcut or shortcut.sub_zone == nil then
        local name = shortcut and shortcut.zone or zone_target
        local match = fmatch(name, get_keys(map.warpdata))
        local points = map.warpdata[match]
        if type(points) == 'table' and points['1'] then
            sub_zone_target = '1'
        end
    end
end
if zone_target == '' then
zone_target = game.zone_name(zone)
end
if map.auto_select_zone and map.auto_select_zone(zone) then
zone_target = map.auto_select_zone(zone)
end
local specified = {zone = zone_target, subzone = sub_zone_target, legacy = settings.hp_legacy_defaults}
if map.auto_select_sub_zone and map.auto_select_sub_zone(zone, specified) then
sub_zone_target = map.auto_select_sub_zone(zone, specified)
end
do_warp(key, zone_target, sub_zone_target)
return
end
end
end

-- if we get here nothing matched
warp_debug('No map found matching short name: '..tostring(warp))
end

local function received_warp_command(cmd, args)
local player = game.player()
if not player or zoning then return end
prev_location = {x = player.x, y = player.y, z = player.z}
if not timing.warp_cmd_time then
timing.warp_cmd_time = clock()
end
if current_activity ~= nil then
log('Superwarp is currently busy. To cancel the last request try "/sw cancel"')
else
state.warp_confirmed = false
state.current_sub_cmd = nil
if not smartcmd then
state.debug_stack = T{}
end
handle_warp(cmd, args)
end
end
---------------------------------------------
--             [Smart Command]             --
--  (Automatically pass the appropriate    -- 
--     sub command with '/sw' only.)      --
---------------------------------------------
local function smart_command(best, short_name)
local zone_check = game.zone()
if best.interaction == 'enter' then
if (maps.abyssea.abyssea_zones and maps.abyssea.abyssea_zones:contains(zone_check)) or (maps.escha.escha_zones and maps.escha.escha_zones:contains(zone_check)) then
best.interaction = 'exit'
elseif best.map_name == 'limbus' and zone_check ~= 33 then
best.interaction = 'next'
end
elseif best.interaction == 'exit' then
if best.npc.name:find('Maw', 1, true) then
if maps.abyssea.entry_zones and maps.abyssea.entry_zones:contains(zone_check) then
best.interaction = 'enter'
end
end
elseif best.map_name == 'limbus' and best.interaction ~= 'exit' then
if zone_check == 33 then
best.interaction = 'enter'
else
best.interaction = 'next'
end
elseif best.map_name == 'sortie' then
if best.npc.name:find('Device', 1, true) then
best.interaction = 'warp'
elseif best.npc.name:find('Bitzer', 1, true) then
best.interaction = 'port'
elseif best.npc.name:find('Gadget', 1, true) then
if not best.npc.name:find("?", 1, true) then
best.interaction = 'port'
else
best.interaction = 'normal'
end
end
elseif best.map_name == 'portals' then
if zone_check == 50 then
best.interaction = 'assault'
else
best.interaction = 'return'
end
elseif best.map_name == 'odyssey' and best.interaction == 'port' and (zone_check == 247 or zone_check == 248) then
best.interaction = 'warp'
elseif best.map_name == 'walkofechoes' and best.interaction == 'zone' and best.npc.name:find("#", 1, true) then
best.interaction = 'enter'
elseif best.map_name == 'campaign' and best.interaction == 'port' then
if maps.abyssea.target_ids:contains(best.npc.id) then
short_name = 'ab'
best.interaction = 'enter'
end
end
return best.interaction, short_name
end

local last_cache = {
zone = nil,
map_name = nil,
interaction = nil,
}
local function magic_map()
local best = {
map_name = nil,
interaction = nil,
distance = nil,
npc = nil,
}

local player = game.player()
if not player then
return best
end


local zone_check = game.zone()
local max_dist = 36

-- eliminate overhead if possible
if last_cache.zone == zone_check
and last_cache.map_name
and maps[last_cache.map_name]
then
local map = maps[last_cache.map_name]

if map.zone_npc_list and map.npc_names then
local warp_zones = not map.all_warp_zones
or (map.all_warp_zones and map.all_warp_zones:contains(zone_check))

if warp_zones then
-- just create an order to run through with ipairs with the one last_cache is holding checked first
local interaction_order = {}

if last_cache.interaction then
table.insert(interaction_order, last_cache.interaction)
end

for interaction_type, _ in pairs(map.npc_names) do
if interaction_type ~= last_cache.interaction then
table.insert(interaction_order, interaction_type)
end
end

for _, interaction_type in ipairs(interaction_order) do
local npc_list = map.zone_npc_list(interaction_type)

for index, npc_data in pairs(npc_list) do
local npc = game.entity(index)

if npc and npc.valid_target then
local true_distance = math.sqrt(game.distance_squared(npc, player))

if true_distance < 25 then  --2D distance checks are squared, these are not.
if not best.distance or npc.distance < best.distance then
best.map_name = last_cache.map_name
best.interaction = interaction_type
best.distance = npc.distance
best.npc = npc
end
end
end
end

-- if within range our work is done
if best.npc and best.distance and best.distance < max_dist then
last_cache.zone = zone_check
last_cache.map_name = best.map_name
last_cache.interaction = best.interaction
return best
end
end
end
end
end

-- full scan if cache doesn't do the trick
for map_name, map in pairs(maps) do
if map.zone_npc_list and map.npc_names then
local warp_zones = not map.all_warp_zones
or (map.all_warp_zones and map.all_warp_zones:contains(zone_check))

if warp_zones then
for interaction_type, _ in pairs(map.npc_names) do
local npc_list = map.zone_npc_list(interaction_type)

for index, npc_data in pairs(npc_list) do
local npc = game.entity(index)

if npc and npc.valid_target then
local true_distance = math.sqrt(game.distance_squared(npc, player))

if true_distance < 25 then --2D distance checks are squared, these are not.
if not best.distance or npc.distance < best.distance then
best.map_name = map_name
best.interaction = interaction_type
best.distance = npc.distance
best.npc = npc
end

-- if within range our work is done
if best.distance and best.distance < max_dist then
last_cache.zone = zone_check
last_cache.map_name = best.map_name
last_cache.interaction = best.interaction
return best
end
end
end
end
end
end
end
end

if best.map_name then
last_cache.zone = zone_check
last_cache.map_name = best.map_name
last_cache.interaction = best.interaction
end

return best
end
---------------------------------------------
--            [The Superwarp™]             --
---------------------------------------------
local function the_Superwarp(genArgs, dispatcher, retries)

if retries == nil then
state.loop_count = settings.max_retries
end

local result = magic_map()
if not result.map_name then
if state.loop_count > 0 then
log('Searching for warp NPCs...')
state.loop_count = state.loop_count - 1
schedule(the_Superwarp, 3, genArgs, dispatcher, state.loop_count)
else
log('No warp NPCs nearby.')
timing.warp_cmd_time = nil
end
return
end
state.debug_stack = T{}
state.loop_count = nil
if result.map_name == 'campaign' and result.interaction == 'port' then
if maps.abyssea.target_ids:contains(result.npc.id) then
result.map_name = 'abyssea'
result.interaction = 'enter'
end
end
local map = maps[result.map_name]

local short_name
if type(map.short_name) == 'table' then
short_name = map.short_name[1]
else
short_name = map.short_name
end
if genArgs:length() == 0 then
local smart_cmd
smart_cmd, short_name = smart_command(result, short_name)
if smart_cmd ~= 'warp' and short_name ~= 'hp' then
warp_debug('No sub-command provided, using '..short_name..' '..smart_cmd..'.')
genArgs:append(smart_cmd)
end
else
warp_debug('Using '..result.npc.name..' for '..result.map_name..'.')
end
if dispatcher then genArgs:insert(1, dispatcher) end
smartcmd = true
warp_listener()
received_warp_command(short_name, genArgs)
end

local function handle_command(args)
local genArgs = args:copy()
local cmd = args[1] and args[1]:lower()
args:remove(1)
local item = table.concat(args," "):lower()

if cmd and warp_list:contains(cmd:lower()) and args[1] then
warp_listener()
received_warp_command(cmd, args)
elseif cmd == 'cancel' or cmd == 'reset' then
if args[1] then
local all = T{'all','a','@all'}:contains(args[1]:lower())
local party = T{'party','p','@party'}:contains(args[1]:lower())
if all or party then 
local participants = nil
participants = get_participants()
if party then
participants = get_party_members(participants)
end
participants = order_participants(participants)
reset_all(settings.send_all_delay, participants)
warp_listener()
else
reset()
end
else
reset()
end
elseif cmd == 'debug' then
settings.debug = not settings.debug
log('Debug is now '..tostring(settings.debug))
settings_api.save()
if settings.debug then 
for _, m in ipairs(state.debug_stack) do
log(m)
end
end
elseif cmd == 'understood' then
if not settings.understood then
say('Load messages will no longer be displayed')
settings.understood = true
settings_api.save()
end
elseif cmd == 'chest' then
if args[1] then
set_chest_order(args[1])
else
local zone_name = game.zone_name(game.zone()):lower()
if zone_name == 'apollyon' or zone_name == 'temenos' then
for k, v in pairs (settings.limbus_chest_order[zone_name]) do
if v == 4 then
log("Open chest at "..k)
break
end
end
else
log('You are not in limbus.')
end
end
elseif cmd and cmd:contains('sync') then
local chestdata = encode_chest_order(settings.limbus_chest_order)
ipc.send(
'sync_limbus_chests '..chestdata
)
log('Sent limbus chest sync.')
elseif cmd and cmd:contains('default') then
if settings.hp_legacy_defaults then
settings.hp_legacy_defaults = false
log('Homepoint defaults set to: New')
else
settings.hp_legacy_defaults = true
log('Homepoint defaults set to: Legacy')
end
settings_api.save()
elseif cmd and cmd:contains('display') then
if settings.send_all_display then
settings.send_all_display = false
log('Sendall readout is now OFF.')
else
settings.send_all_display = true
log('Sendall readout is now ON.')
end
settings_api.save()
elseif cmd == 'help' then
say('\n| READ ME |\n[New!] You may now use "/sw" for all maps with no extra command prefix. i.e. /sw port, or /sw rab to go to Rabao #1')
say('[New!] Superwarp (smartcommand) - You may now use just /sw with no command for all warps that do not require a destination to be specified. i.e. enter and exit commands for abyssea, escha zones and apollyon, domain invasion enter, next command in limbus, port in odyssey and sortie, runic portal assault and return, campaign npcs return and Cavernous Maw port, all 4 Walk Of Echoes commands. It can also be used to go to the default destination in cases that call for specification. "/sw p" to use the smart command with all party members, or "a" for all. Use with confidence. Layers of failsafes are in place.')
say('\nUse [all/a/@all/party/p] after the command prefix and before the destination to warp all characters or all party/alliance members. (/li p next)\nYou may still use [warp] if you learned to include it or still have macros written this way. (sw hp warp eastern adoulin 1) (Legacy support)\n-----------------------------')
local keys = {}
for key in pairs(maps) do
table.insert(keys, key)
end

table.sort(keys)  -- alphabetical sort

for _, key in ipairs(keys) do
local map = maps[key]
say(map.help_text)
end
say('| Superwarp |\nsw cancel -- Cancels pending warp command.\nsw reset -- Attempts to clear menu lock.\nsw sync -- Instantly synchronizes all characters Limbus chest tracking order with the character the command is executed from.\nsw chest (tower) / chest -- Manually updates chest tracking with the tower you input after the chest command. i.e. /sw chest se; If no argument is provided will display the next chest open location within limbus. i.e. /sw chest\nsw hpdefaults -- Toggles homepoint default destinations between Legacy and New.\nsw display -- Toggles all / party warp display.\nsw missing -- Display destinations you are missing from the nearest warp system if applicable.\n-----------------------------')
say('Use [all/a/@all/party/p] after the command prefix and before the destination to warp all characters or all party/alliance members. (/li p next)\nYou may still use [warp] if you learned to include it or still have macros written this way. (sw hp warp eastern adoulin 1) (Legacy support)\n\n[New!] You may now use "/sw" for all maps with no extra command prefix. i.e. /sw port , or /sw rab to go to Rabao #1')
say('[New!] Superwarp (smartcommand) - You may now use just /sw with no command for all warps that do not require a destination to be specified. i.e. enter and exit commands for abyssea, escha zones and apollyon, domain invasion enter, next command in limbus, port in odyssey and sortie, runic portal assault and return, campaign npcs return and Cavernous Maw port, all 4 Walk Of Echoes commands. It can also be used to go to the default destination in cases that call for specification. "/sw p" to use the smart command with all party members, or "a" for all. Use with confidence. Layers of failsafes are in place.')
elseif current_activity ~= nil then
log('Superwarp is currently busy. To cancel the last request try "/sw cancel"')
return
else
timing.warp_cmd_time = clock()
if smartcheck then
local all, party
if genArgs[1] and genArgs[1]:lower() == 'warp' or (genArgs[1] and genArgs[1]:lower() == 'w') then 
genArgs:remove(1) 
end
if genArgs:length() ~= 0 then
all = T{'all','a','@all'}:contains(genArgs[1]:lower())
party = T{'party','p','@party'}:contains(genArgs[1]:lower())
if all then
local _zs = T{275, 133, 189}
local zone_exclusion = game.zone()
if _zs:contains(zone_exclusion) and not genArgs[2] then
all = nil
genArgs[1] = '#a'
else
genArgs:remove(1)
end
elseif party then 
genArgs:remove(1)
end
end
local dispatcher
if party then dispatcher = 'p' elseif all then dispatcher = 'a' end
the_Superwarp(genArgs,dispatcher)
else
log('Please update all of Superwarp\'s files for version 1.1.')
return
end
end
end

ashita.events.register('command', 'superwarp_command', function(e)
if e.blocked then return end
local input = e.command:args()
local command = input[1] and input[1]:lower():gsub('^/+', '')
if not command then return end
input:remove(1)
if command ~= 'sw' and command ~= 'superwarp' and not warp_list:contains(command) then
return
end
e.blocked = true

if not game.player() or zoning then
say('Log in on a character before using Superwarp.')
return
end

schedule(function()
for index, arg in ipairs(input) do input[index] = convert_auto_translate(arg) end
if command == 'sw' or command == 'superwarp' then
handle_command(input)
else
warp_listener()
received_warp_command(command, input)
end
end, 0)
end)

function receive_send_all(msg)
local args = msg:split(' ')
local cmd = args[1]
args:remove(1)
if cmd == 'reset' then
reset()
elseif warp_list:contains(cmd) then
received_warp_command(cmd, args)
end
end

local function auto_shutdown(id) -- Ensure that if the same process ID is still open after a reasonable amount of time after the indicator has been triggered, it gets shut down and systems reset.
if current_activity and current_activity.warp_ident == id then
warp_debug("The warp has not finished or progressed since the NPC interaction anomoly and Superwarp detects no new warp IDs. Resetting..")
state.loop_count = 0
last_activity = current_activity
current_activity = nil
reset(true)
end
end

local function read_warp_state(i,id)
if current_activity and id ~= current_activity.warp_ident then
warp_debug("A different warp has commenced now, leaving it to its own devices.")
return
elseif current_activity and current_activity.action_index ~= i then
warp_debug("Warp state has progressed, leaving it to its own devices.")
return
elseif not current_activity then
log('If you become menu locked use /sw reset to clear.')
warp_debug("No current activity, doing nothing.")
return
end
schedule(auto_shutdown, 5, id)
end

local function movement_confirm(basic_check, menu_confirm)
local player = game.player()
if not player or not prev_location then return false end
local has_moved = game.distance_squared(prev_location, player) >= 2500
if basic_check then
if has_moved then
return true
else
return false
end
end
if state.warp_interrupted then
if has_moved then
if not state.warp_confirmed then
warp_debug("Detected an interrupted warp, confirming the warp with complete menu.")
wire.send(menu_confirm.packet)
last_activity = current_activity
current_activity = nil
state.warp_interrupted = false
state.warp_confirmed = true
state.loop_count = 0
if player and player.name == warp_sender then
warp_listener(true, player.name)
elseif player and current_warp_id then
ipc.send('confirm '..current_warp_id..' '..player.name)
end
return true
end
return true
else
return false
end
end
end

local function limbus_state_reader(executor)
if executor then
local limbus_warp_retainer = current_activity.action_queue[4]
schedule(movement_confirm, 8, false, limbus_warp_retainer)
else
local phase = current_activity.action_index
if phase ~= 4 then -- Early exit for 1 2 and 3
return false
elseif phase == 4 then
if not movement_confirm(true) then
state.warp_confirmed = false
state.warp_interrupted = true
reset(true)
warp_debug('Post-warp menu confirm stage reached and no movement detected, evading invalid state; Aborted warp, retrying if necessary...')
if not movement_confirm(true) then  -- Sometimes when the warp has reached this phase the release can trigger the server to move you. 
if not current_activity and state.loop_count > 0 then
schedule(handle_warp, 0.5, state.current_warp, state.current_args, false, state.loop_count - 1, state.current_sub_cmd)
end
else
local player = game.player()
if player and player.name == warp_sender then
warp_listener(true, player.name)
elseif player and current_warp_id then
ipc.send('confirm '..current_warp_id..' '..player.name)
end
end
return true
else
state.warp_confirmed = true
return false
end
end
end
end

local function perform_next_action()
if current_activity and current_activity.running and current_activity.action_queue and current_activity.action_index > 0 then
local current_action = current_activity.action_queue[current_activity.action_index]
if current_action == nil then
warp_debug("all actions complete")
if current_warp_id then
local player = game.player()
if player and player.name == warp_sender then
warp_listener(true, player.name)
elseif player then
ipc.send('confirm '..current_warp_id..' '..player.name)
end
end
if last_action and last_action.expecting_zone then
warp_debug("expecting zone")
-- we're going to zone. 
expecting_zone = true
else
client_lock()
-- not zoning. Just run the command now + delay
schedule(handle_on_arrival, math.max(0, settings.command_delay_on_arrival))
end

last_activity = current_activity
state.loop_count = 0
current_activity = nil
last_action = nil
elseif not state.fast_retry and current_action.wait_packet then
warp_debug("waiting for packet 0x"..string.format('%X', current_action.wait_packet).." for action "..tostring(current_activity.action_index)..' '..(current_action.description or ''))
current_action.wait_start = os.time()
if not current_action.timeout then
current_action.timeout = settings.default_packet_wait_timeout
end
local fn = function(s, ca, i, p, d, wi)
local action = ca.action_queue[i]
if current_activity == ca and action and ca.action_index == i and wi == warp_ident and action.wait_packet == p and not ca.canceled then --We no longer get false timeouts which would thwart otherwise would be successful warps.
warp_debug("timed out waiting for packet 0x"..string.format('%X', p).." for action "..tostring(i)..' '..(d or ''))
if s.loop_count > 0 then
reset(true)
log("Timed out waiting for response from the menu. Retrying...")
schedule(handle_warp, settings.retry_delay, s.current_warp, s.current_args, false, s.loop_count - 0.2, s.current_sub_cmd)
else
reset(true)
log("Timed out waiting for response from the menu.")
end
end
end
schedule(fn, current_action.timeout, state, current_activity, current_activity.action_index, current_action.wait_packet, current_action.description, warp_ident)
if in_limbus_zone and current_activity.action_index == 4 then  -- Often when limbus warps have gotten to this point and then get interrupted from being attacked the warp can still go through leading to missing data bar for that floor. Handle these cases by scheduling a check.
limbus_state_reader(true)
end
elseif not state.fast_retry and current_action.delay and current_action.delay > 0 then
warp_debug("delaying action "..tostring(current_activity.action_index)..' '..(current_action.description or '')..' for '.. current_action.delay..'s...')
local delay_seconds = current_action.delay
current_action.delay = nil
last_action = current_action
local delayed_activity = current_activity
schedule(function()
if current_activity == delayed_activity then perform_next_action() end
end, delay_seconds)
elseif current_action.packet then
if in_limbus_zone then  --Outside limbus skip.
if limbus_state_reader() then --If it is true that we have not yet moved stop this function from injecting packet.
if current_activity then
state.loop_count = 0
reset(true)
-- Asynchronous / race-conditions could theoretically allow for this point to be reached. Need more data.
end
return
end
end
-- just a packet, inject it.
warp_debug("injecting packet "..tostring(current_activity.action_index)..' '..(current_action.description or ''))
wire.send(current_action.packet)
current_activity.action_index = current_activity.action_index + 1
if current_action.message then
log(current_action.message)
end
last_action = current_action
perform_next_action()
elseif current_action.fn ~= nil then
-- has a function, pass along params.
warp_debug("performing action "..tostring(current_activity.action_index)..' '..(current_action.description or ''))
continue = current_action.fn(current_action.incoming_packet)
current_activity.action_index = current_activity.action_index + 1
if current_action.message then
log(current_action.message)
end
last_action = current_action
if continue then
perform_next_action()
else
reset(true)
if state.loop_count > 0 then
log("Teleport aborted. Retrying...")
schedule(handle_warp, settings.retry_delay, state.current_warp, state.current_args, false, state.loop_count - 1)
end
end
end
end
end

-- Handle menu interraction. 
local function handle_packet_in(id, data)
if not current_activity then return end
if current_activity and current_activity.action_queue and current_activity.running then
local current_action = current_activity.action_queue[current_activity.action_index]
if current_action and current_action.wait_packet and current_action.wait_packet == id and not state.warp_interrupted then
local message_type = wire.bits(data, 5, 4)
if (id ~= 0x052 or message_type ~= 2) and (id ~= 0x05C or #data >= 36) then -- Block event skips from triggering wait packet confirmation.     
warp_debug("received packet 0x"..string.format('%X', id).." for action "..tostring(current_activity.action_index)..' '..(current_action.description or ''))
current_action.wait_packet = nil
current_action.incoming_packet = id == 0x05C and wire.dialogue(data) or { ['Type'] = message_type }
perform_next_action()
else
warp_debug("Detected event skip while waiting to receive packet 0x"..string.format('%X', id).." for action "..tostring(current_activity.action_index)..' '..(current_action.description or ''))
end
end
end
----
if id == 0x05C and #data >= 36 and current_activity and current_activity.type == 'campaign' and not current_activity.sub_cmd then
local envelope = wire.dialogue(data)
local campparam1 = struct.unpack('L', data, 9)
local campnpc = struct.unpack('L', data, 5)
if current_activity.find_missing then
local map = maps.campaign
if map.missing then
if current_activity.type == 'campaign' then
local zone = game.zone()
local check_flag = true
local missing, err = map.missing(map.warpdata, zone, envelope, check_flag)
if err then
log("Error: "..err)
elseif missing ~= nil then
if #missing > 0 then
log("You are missing these "..map.long_name.." destinations: ")
for i=1, math.min(#missing, current_activity.missing_max) do
log(missing[i] or 'nil')
end
if #missing > current_activity.missing_max then
log("..and "..(#missing-current_activity.missing_max)..' more...')
end
else
log("You are not missing any destinations.")
end
else
log("An unknown error occurred when finding missing destinations.")                        
end
end
return
end
else
if campnpc and campnpc ~= 0 then
local permission = struct.unpack('L', envelope['Menu Parameters'], 1)
if bit.band(permission, current_activity.activity_settings.permission) ~= 0 then
warp_debug("Destination is unlocked...")
else
log("Destination not unlocked yet...")
reset(true)
end
else
if allied_notes < campparam1 then
log("Insufficient Allied Notes")
reset(true)
end
end
end
end
---

if id == 0x052 and current_activity and current_activity.running then
local message_type = wire.bits(data, 5, 4)
if message_type == 2 then
if state.loop_count > 0 then
if settings.enable_fast_retry_on_interrupt then
log("Detected event-skip. Retrying (fast)...")
state.warp_interrupted = true
schedule(handle_warp, 0.1, state.current_warp, state.current_args, true, state.loop_count - 0.2, state.current_sub_cmd)
else
log("Detected event-skip. Retrying...")
state.warp_interrupted = true
schedule(handle_warp, 0.1, state.current_warp, state.current_args, false, state.loop_count - 0.2, state.current_sub_cmd)
end
end
end
end

if id == 0x034 or id == 0x032 then
local p = wire.menu(id, data)
if not p then return end

if current_activity and not current_activity.running then
current_activity.caught_poke = true
if current_activity.poke_time then
warp_debug(('NPC menu response after %.2f seconds.'):format(clock() - current_activity.poke_time))
end
local zone = game.zone()
local map = maps[current_activity.type]

last_menu = p["Menu ID"]
last_npc = p["NPC"]
last_npc_index = p["NPC Index"]

--warp_debug("recorded reset params: "..last_menu.." "..last_npc)

if current_activity.poked_npc_id ~= p["NPC"] or current_activity.poked_npc_index ~= p["NPC Index"] then
log("This is not the NPC the warp was meant for. Shutting it down.")
last_activity = current_activity
state.loop_count = 0
current_activity = nil
schedule(reset, 0.5, true)
return true
end

if current_activity.find_missing then
warp_debug("Finding missing destinations")
if map.missing then
local missing, err = map.missing(map.warpdata, zone, p)
if err then
log("Error: "..err)
elseif missing ~= nil then
if #missing > 0 then
log("You are missing these "..map.long_name.." destinations: ")
for i=1, math.min(#missing, current_activity.missing_max) do
log(missing[i] or 'nil')
end
if #missing > current_activity.missing_max then
log("..and "..(#missing-current_activity.missing_max)..' more...')
end
else
log("You are not missing any destinations.")
end
elseif current_activity.type ~= 'campaign' then
log("An unknown error occurred when finding missing destinations.")                        
end
end
if current_activity.type ~= 'campaign' then
-- reset
schedule(reset, 0.1, true)
else
schedule(reset, 1, true)
end
return true
end

local validation_message = nil
if map.validate then validation_message = map.validate(p["Menu ID"], zone, current_activity, p, settings) end
if validation_message ~= nil then
log("WARNING: "..validation_message.." Canceling action.")
------------------Warp Confirm----------------------
local player = game.player()
if player and player.name == warp_sender then
confirm_msg = 'All warps finished.'
warp_listener(true, player.name)
elseif player and current_warp_id then
ipc.send('confirm '..current_warp_id..' '..player.name)
end
---------------------------------------------
last_activity = current_activity
state.loop_count = 0
current_activity = nil
reset(true)
return true
end

current_activity.action_queue = nil
current_activity.action_index = 1

if current_activity.sub_cmd then
warp_debug("building "..current_activity.type.." sub_command actions: "..current_activity.sub_cmd)
current_activity.action_queue = map.sub_commands[current_activity.sub_cmd](current_activity, zone, p, settings)
else
warp_debug("building "..current_activity.type.." warp actions...")
current_activity.action_queue = map.build_warp_packets(current_activity, zone, p, settings)
end

if current_activity.action_queue and type(current_activity.action_queue) == 'table' then
-- startup actions.
current_activity.running = true
if settings.simulate_client_lock then
client_lock(p['NPC Index'])
elseif settings.target_npc and not state.warp_interrupted then
set_target(p['NPC Index'])
end
schedule(perform_next_action, 0)
return true
else
log("No action required.")
last_activity = current_activity
state.loop_count = 0
current_activity = nil
return false
end
elseif current_activity and state.warp_interrupted then
warp_debug("Prevented menu from blocking packet exchanges, reading state machine...")
local i = current_activity and current_activity.action_index
local ident = current_activity.warp_ident -- Capture Warp ID now and check in 5 seconds to determine whether a reset is needed.
schedule(read_warp_state, 5, i, ident)
return true
end
end
end

ashita.events.register('packet_in', 'superwarp_packet_in', function(e)
local id = e.id
local data = e.size and e.data:sub(1, e.size) or e.data
local activity = current_activity
if activity and activity.poked_npc_id and not activity.caught_poke then
if id == 0x032 or id == 0x033 or id == 0x034 or id == 0x052 then
local disposition = e.blocked and 'blocked' or e.injected and 'injected' or 'received'
activity.poke_observation = ('Ashita %s reply 0x%03X'):format(disposition, id)
if id == 0x052 and #data >= 8 then
local mode = struct.unpack('L', data, 5)
activity.poke_observation = activity.poke_observation .. (' (mode %d, value 0x%08X)'):format(
bit.band(mode, 0xFF), mode)
end
warp_debug(activity.poke_observation)
end
end
if e.blocked or e.injected then return end

if id == 0x00A and #data >= 0x32 then
current_zone = struct.unpack('H', data, 0x31)
in_limbus_zone = current_zone == 37 or current_zone == 38
state.client_lock = false
last_status = nil
zoning = true
if expecting_zone then
schedule(handle_on_arrival, math.max(0, settings.command_delay_on_arrival))
end
expecting_zone = false
return
end

if id == 0x00B then
zoning = true
if data:byte(5) == 1 then
current_activity = nil
last_activity = nil
last_action = nil
last_npc, last_npc_index, last_menu = nil, nil, nil
state.loop_count = 0
expecting_zone = false
current_warp_id, warp_sender = nil, nil
warp_listener()
end
last_status = nil
state.client_lock = false
return
end

if id == 0x037 then
last_status = e.data_modified or data
if state.client_lock and #last_status >= 0x2E then
local flags = ffi.cast('uint8_t*', e.data_modified_raw)
flags[0x2D] = bit.bor(flags[0x2D], 0x20)
end
return
end

if handle_packet_in(id, data) then
e.blocked = true
end
end)

local limbus_targets = {
[37] = { name = 'temenos', first = 16929362, towers = {'N4', 'W4', 'E4', 'C3'} },
[38] = { name = 'apollyon', first = 16933563, towers = {'NW5', 'SW4', 'NE5', 'SE4'} },
}

ashita.events.register('packet_out', 'superwarp_packet_out', function(e)
local activity = current_activity
local size = e.size or #e.data
if e.id == 0x01A and activity and activity.poked_npc_id
and not activity.caught_poke and size >= 12 then
local target = struct.unpack('L', e.data, 5)
local index = struct.unpack('H', e.data, 9)
local category = struct.unpack('H', e.data, 11)
if target == activity.poked_npc_id and index == activity.poked_npc_index and category == 0 then
activity.poke_observation = e.blocked and 'Ashita reported the outgoing interaction as blocked'
or 'Ashita reported the outgoing interaction, but no menu reply arrived'
warp_debug(('Outgoing 0x01A for ID %d, index %d, %d bytes%s.'):format(
target, index, size, e.blocked and ', blocked' or ''))
return
end
end

if e.blocked then return end
if e.id == 0x01A and not e.injected and current_activity and not current_activity.canceled then
log('Wait until the current action has finished. Use /sw reset to clear a stuck menu.')
elseif e.id == 0x05B and in_limbus_zone and size >= 0x0F then
local target = struct.unpack('L', e.data, 5)
local zone = limbus_targets[current_zone]
local tower = zone and zone.towers[target - zone.first + 1]
if tower and e.data:byte(0x0F) ~= 0 then
add_table_entry(zone.name, tower)
end
end
end)

ashita.events.register('d3d_present', 'superwarp_character_ready', function()
if not zoning then return end
local player = game.player()
if not player then return end
zoning = false
if not settings.imported_windower_settings then
apply_settings(settings, player.name)
migrate_limbus_chest_order()
end
end)

ashita.events.register('unload', 'superwarp_unload', function(e)
if game.player() then reset(true) end
end)
