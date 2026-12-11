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

addon.name = 'jobchange'
addon.author = 'Sammeh, modified and ported by Addon Ave'
addon.version = '1.0.6'

require('common')
local chat = require('chat')
local struct = struct or require('struct')

--------------------------------------------------------------------------------
-- Settings
--------------------------------------------------------------------------------

local moogles = {
Moogle = true, ['Nomad Moogle'] = true,
['Green Thumb Moogle'] = true, ['Pilgrim Moogle'] = true,
}

-- Retail job IDs in packet order. Also used if abbreviations are unavailable.
local job_codes = {
'WAR', 'MNK', 'WHM', 'BLM', 'RDM', 'THF', 'PLD', 'DRK', 'BST', 'BRD', 'RNG',
'SAM', 'NIN', 'DRG', 'SMN', 'BLU', 'COR', 'PUP', 'DNC', 'SCH', 'GEO', 'RUN',
}
local temp_jobs = { 13, 19, 1, 2, 3, 4, 5, 6 }

local active

local function log(message)
print(chat.header(addon.name):append(chat.color(chat.colors.White, message)))
end

local function job_name(id)
local name = AshitaCore:GetResourceManager():GetString('jobs.names_abbr', id)
if name and name:match('^%a%a%a$') then
return name:upper()
end
return job_codes[id] or 'UNKNOWN'
end

local function find_job(name, player)
name = name:upper()
for id = 1, #job_codes do
if (job_codes[id] == name or job_name(id) == name) and player:GetJobLevel(id) > 0 then
return id
end
end
end

local function find_temp_job(player, main, sub, desired_main, desired_sub)
for _, id in ipairs(temp_jobs) do
if id ~= main and id ~= sub and id ~= desired_main and id ~= desired_sub
and player:GetJobLevel(id) > 0 then
return id
end
end
end

local function find_moogle(entities, player_index)
local x = entities:GetLocalPositionX(player_index)
local z = entities:GetLocalPositionZ(player_index)
local closest
local min_distance = math.huge
for index = 0, 2302 do
local id = entities:GetServerId(index)
if id and id ~= 0 then
local name = entities:GetName(index)
name = name and name:match('^%s*(.-)%s*$')
if moogles[name] then
local dx = entities:GetLocalPositionX(index) - x
local dz = entities:GetLocalPositionZ(index) - z
local distance = dx * dx + dz * dz
if distance < min_distance then
closest = { id = id, index = entities:GetTargetIndex(index), name = name }
min_distance = distance
end
end
end
end
return closest, math.sqrt(min_distance)
end

local function send_packet(id, data)
AshitaCore:GetPacketManager():AddOutgoingPacket(id, data:totable())
end

local function still_current(request, player, party)
return active == request and player:GetIsZoning() == 0
and party:GetMemberServerId(0) == request.player_id
and party:GetMemberZone(0) == request.zone
end

local function change_job(request, player, party, step)
if not still_current(request, player, party) then return false end

local main = step.slot == 'main' and step.id or 0
local sub = step.slot == 'sub' and step.id or 0
log(('Changing %s job to: %s'):format(step.slot, job_name(step.id)))
-- Header words, main ID, sub ID, and the two reserved bytes.
send_packet(0x100, struct.pack('<HHBBBB', 0x0500, 0, main, sub, 0, 0))

coroutine.sleep(2)
for attempt = 0, 16 do
if not still_current(request, player, party) then return false end
local current = step.slot == 'main' and player:GetMainJob() or player:GetSubJob()
if current == step.id then return true end
if attempt < 16 then coroutine.sleep(0.5) end
end
log(('%s job change to %s was not confirmed. Stopping.'):format(step.slot, job_name(step.id)))
return false
end

local function build_steps(player, command, main, sub, desired_main, desired_sub)
local steps = {}
local function add(slot, id)
steps[#steps + 1] = { slot = slot, id = id }
end

if command == 'pair' then
if desired_main == sub then
local replacement = desired_sub
if replacement == main then
replacement = find_temp_job(player, main, sub, desired_main, desired_sub)
end
if not replacement then return nil end
add('sub', replacement)
sub = replacement
end
if desired_main ~= main then add('main', desired_main) end
if desired_sub ~= sub then add('sub', desired_sub) end
else
local slot = command == 'main' and 'main' or 'sub'
local wanted = desired_main or desired_sub
local conflict
if wanted == main then conflict = 'main' end
if wanted == sub then conflict = 'sub' end
if conflict then
local replacement = find_temp_job(player, main, sub)
if not replacement then return nil end
add(conflict, replacement)
end
add(slot, wanted)
end
return steps
end

ashita.events.register('packet_in', 'jobchange_packet_in', function(e)
if e.id == 0x00A then
active = nil
elseif e.id == 0x02E and active and active.awaiting_menu and not e.injected then
active.awaiting_menu = false
e.blocked = true
end
end)

ashita.events.register('command', 'jobchange_command', function(e)
local args = e.command:args()
local prefix = (args[1] or ''):lower()
if prefix ~= '/jc' and prefix ~= '//jc' then return end
e.blocked = true

local command = (args[2] or ''):lower():gsub(string.char(92), '/')
local main_name, sub_name = command:match('^([^/]+)/([^/]+)$')
if main_name then
command = 'pair'
elseif command == 'main' then
main_name = args[3] or ''
elseif command == 'sub' then
sub_name = args[3] or ''
elseif command ~= 'reset' then
log('Syntax: /jc MAIN/SUB  Example: /jc pld/war')
log('Syntax: /jc main|sub JOB')
log('Syntax: /jc reset')
return
end

if active then
log('A job change is already in progress.')
return
end

local memory = AshitaCore:GetMemoryManager()
local player, party = memory:GetPlayer(), memory:GetParty()
local player_id, zone = party:GetMemberServerId(0), party:GetMemberZone(0)
local main, sub = player:GetMainJob(), player:GetSubJob()
if player_id == 0 or main == 0 or player:GetIsZoning() ~= 0 then
log('Job changes are unavailable while logged out or zoning.')
return
end

if command == 'reset' then
if sub == 0 then
log('Reset requires a current sub job.')
return
end
sub_name = job_name(sub)
end

local desired_main = main_name and find_job(main_name, player)
local desired_sub = sub_name and find_job(sub_name, player)
if main_name and not desired_main then
log('Could not change main to ' .. main_name:upper() .. ' (invalid or locked job).')
return
end
if sub_name and not desired_sub then
log('Could not change sub to ' .. sub_name:upper() .. ' (invalid or locked job).')
return
end
if command == 'pair' and desired_main == desired_sub then
log('Main job and sub job cannot be the same.')
return
end

local moogle, distance = find_moogle(memory:GetEntity(), party:GetMemberTargetIndex(0))
if not moogle then
log('No job-change Moogle found in the nearby entities.')
return
end
if distance >= 6 then
log(('%s is %.1f yalms away. Move within 6 yalms and try again.'):format(moogle.name, distance))
return
end

local steps = build_steps(player, command, main, sub, desired_main, desired_sub)
if not steps then
log('Could not find a temporary job to resolve the conflict.')
return
end
if #steps == 0 then
log('Those jobs are already equipped.')
return
end

local request = { player_id = player_id, zone = zone }
active = request
ashita.tasks.once(function()
local ok, failure = pcall(function()
if not still_current(request, player, party) then return end
if moogle.name == 'Nomad Moogle' or moogle.name == 'Pilgrim Moogle' then
request.awaiting_menu = true
-- 0x01A category 0 is an NPC interaction. Remaining fields are zero.
send_packet(0x01A, struct.pack('<HHIHHHHfff', 0x0E1A, 0,
moogle.id, moogle.index, 0, 0, 0, 0, 0, 0))
coroutine.sleep(4)
request.awaiting_menu = false
end
for _, step in ipairs(steps) do
if not change_job(request, player, party, step) then return end
end
end)
if active == request then active = nil end
if not ok then log('Job change stopped: ' .. tostring(failure)) end
end)
end)
