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

addon.name = 'Shortcuts'
addon.author = 'Created by Byrth, ported by Addon Ave'
addon.version = '3.00'

-- Only the bundled alias keys and the command filter are needed at startup.
local bundled = require('data/aliases')
local function make_handler()
require('common')
local settings = require('settings')
local chat = require('chat')

local bit = require('bit')
local statics = require('statics')

local memory = AshitaCore:GetMemoryManager()
local resources = AshitaCore:GetResourceManager()
local chat_manager = AshitaCore:GetChatManager()
local default_aliases = T({})
for key, value in pairs(bundled) do default_aliases[key] = value end
local function load_aliases()
local ok, configured = pcall(settings.load, default_aliases, 'aliases')
if ok and type(configured) == 'table' then return configured end
print(chat.header(addon.name):append(chat.message('Could not load alias settings. Using the bundled aliases.')))
return default_aliases
end
local aliases = load_aliases()
settings.register('aliases', 'shortcuts_aliases_changed', function(updated)
if type(updated) == "table" then aliases = updated end
end)

local action_rank = {spell = 1, ability = 2, weaponskill = 3, monster = 4, mount = 5}
local spawn = { npc = 0x02, party = 0x04, alliance = 0x08, monster = 0x10, trust = 0x1000 }
local prefixes = {
ma = 'spell', magic = 'spell', so = 'spell', song = 'spell', nin = 'spell', ninjutsu = 'spell',
ja = 'ability', jobability = 'ability', pet = 'ability',
ws = 'weaponskill', weaponskill = 'weaponskill',
ms = 'monster', monsterskill = 'monster', mo = 'mount', mount = 'mount',
}
local outgoing = {spell = '/ma', ability = '/ja', weaponskill = '/ws', monster = '/ms', mount = '/mo'}
local roman = {{1000,'m'}, {900,'cm'}, {500,'d'}, {400,'cd'}, {100,'c'}, {90,'xc'},
{50,'l'}, {40,'xl'}, {10,'x'}, {9,'ix'}, {5,'v'}, {4,'iv'}, {1,'i'}}
local greek = {
{'\131\191', 'α', 'greekalpha'}, {'\131\192', 'β', 'greekbeta'},
{'\131\193', 'γ', 'greekgamma'}, {'\131\194', 'δ', 'greekdelta'},
}

local function key_for(name)
name = name:lower()
for _, variant in ipairs(greek) do
name = name:gsub(variant[1], variant[3]):gsub(variant[2], variant[3])
end
return (name:gsub('[^%w]', ''):gsub('%d+', function(digits)
local number = tonumber(digits)
if number == 0 then return 'zilch' end
if number == 1 then return '' end
if number > 4599 then return digits end
local parts = {}
for _, unit in ipairs(roman) do
local count = math.floor(number / unit[1])
parts[#parts + 1] = unit[2]:rep(count)
number = number % unit[1]
end
return table.concat(parts)
end))
end

local function trim(text)
return (text:gsub('^%s+', ''):gsub('%s+$', ''))
end

local actions
local function index_actions()
local index = {}
local function add(kind, id, name, raw)
if type(name) ~= 'string' then return end
name = trim(name)
local key = key_for(name)
if key == '' or name:sub(1, 1) == '#' then return end
index[key] = index[key] or {}
index[key][#index[key] + 1] = {
kind = kind, id = id, name = name, targets = raw and raw.Targets or 0,
skill = raw and kind == 'spell' and raw.Skill,
cast_time = raw and kind == 'spell' and raw.CastTime,

ability_type = raw and kind == 'ability' and raw.Type,
}
end
for id = 0, 1023 do
local spell = resources:GetSpellById(id)
if spell and spell.Name then add('spell', id, spell.Name[1], spell) end
end
for id = 0, 2047 do
local ability = resources:GetAbilityById(id)
if ability and ability.Name then
if id < 256 then
add('weaponskill', id, ability.Name[1], ability)
elseif (ability.Type == 20 or id < 512) and ability.MonsterLevel and ability.MonsterLevel > 0 and ability.MonsterLevel < 255 then
add('monster', id, ability.Name[1], ability)
elseif id >= 512 and ability.Type ~= 4 and ability.Type ~= 20 then
add('ability', id - 512, ability.Name[1], ability)
end
end
end
for id = 0, 55 do add('mount', id, resources:GetString('mounts.names', id)) end
return index
end

local function availability_context(player)
local context = {player = player, monster = {}}
if player:GetMainJob() ~= 23 then return context end
local species = memory:GetParty():GetMemberMonstrosityItemId(0)
if not species or species == 0 then return context end
local item = resources:GetItemById(species < 0x7000 and species + 0x7000 or species)
if item and item.MonstrosityAbilities then
for _, skill in pairs(item.MonstrosityAbilities) do
if skill.AbilityId and skill.Level <= player:GetMainJobLevel() then
context.monster[skill.AbilityId] = true
end
end
end
return context
end

local function is_available(action, context)
local player = context.player
if action.kind == 'spell' then
if not player:HasSpell(action.id) then return false end
local spell = resources:GetSpellById(action.id)
local levels = spell and spell.LevelRequired
if not levels then return true end
local function meets_level(job, level)
if not job or job < 1 or job > 22 or not level then return false end
local required = levels[levels[0] ~= nil and job or job + 1]
return required and required > 0 and required <= level
end
return meets_level(player:GetMainJob(), player:GetMainJobLevel()) or
meets_level(player:GetSubJob(), player:GetSubJobLevel())
end
if action.kind == 'ability' then
return player:HasAbility(action.id) or player:HasPetCommand(action.id)
end
if action.kind == 'weaponskill' then return player:HasWeaponSkill(action.id) end
if action.kind == 'mount' then
-- Explicit /mo still selects a mount. Leave ownership checks to FFXI.
return false
end
return context.monster[action.id]
end

local function select_action(options, preferred, player)
-- A single candidate always wins. Avoid unnecessary native availability reads.
if #options == 1 then return options[1] end
local context = availability_context(player)
local best, best_score
for _, action in ipairs(options) do
local known = is_available(action, context)
local score = (preferred and preferred ~= action.kind and 40 or 0)
+ (known and 0 or 20) + action_rank[action.kind]
if not best_score or score < best_score then
best, best_score = action, score
end
end
return best
end

local function read_target()
local target = memory:GetTarget()
if not target then return 0 end
local sub = target:GetIsSubTargetActive()
local index = target:GetTargetIndex((sub == true or sub == 1) and 1 or 0)
if not index or index < 1 or index >= 0x900 then return 0 end
return index
end

-- FFXI action commands expect target tokens, not decimal server IDs.
local function action_target_from_id(id, kind)
local party = memory:GetParty()
if id > 0 and id == party:GetMemberServerId(0) then return '<me>' end

local current = read_target()
if current > 0 and id > 0 and memory:GetEntity():GetServerId(current) == id then
return '<t>'
end
if kind == 'weaponskill' then return end

for slot = 1, 17 do
if party:GetMemberIsActive(slot) ~= 0 and id > 0 and party:GetMemberServerId(slot) == id then
if slot < 6 then return ('<p%d>'):format(slot) end
return ('<a%d%d>'):format(math.floor(slot / 6), slot % 6)
end
end
end

local function resolve_target(value)
if not value or value == '' then return end
local lower = value:lower()
if statics.targets[lower] then return statics.targets[lower] end
local key = lower:gsub('[^%w]', '')
if key == '' then return end

local party, entity = memory:GetParty(), memory:GetEntity()
local current, self = read_target(), party:GetMemberTargetIndex(0)
local numeric = tonumber(value)
local best, best_score
for index = 1, 0x8FF do
local id = entity:GetServerId(index)
if id and id ~= 0 and (index == self or bit.band(entity:GetRenderFlags0(index), 0x200) ~= 0) then
if numeric and id == numeric then return value end
local flags = entity:GetSpawnFlags(index)
local friendly_trust = bit.band(flags, spawn.trust) ~= 0 and bit.band(flags, spawn.party) ~= 0
local npc = bit.band(flags, bit.bor(spawn.npc, spawn.monster)) ~= 0
if not numeric and (not npc or index == current or friendly_trust) then
local name = entity:GetName(index)
local normalized = name and name:lower():gsub('[^%w]', '')
local position = normalized and normalized:find(key, 1, true)
if position then
local distance = math.sqrt(math.max(0, entity:GetDistance(index)))
local score = normalized == key and 0 or position == 1 and distance / 50 or distance
if score < 50 and (not best_score or score < best_score) then
best, best_score = npc and index == current and '<t>' or name, score
end
end
end
end
end
return best
end

local function default_target(allowed)
local index = read_target()
local entity, party = memory:GetEntity(), memory:GetParty()
local serverId = index > 0 and entity:GetServerId(index)
if serverId and serverId ~= 0 then
local flags = entity:GetSpawnFlags(index)
local slot
for i = 0, 17 do
if party:GetMemberIsActive(i) ~= 0 and party:GetMemberServerId(i) == serverId then
slot = i
break
end
end
local kind
if entity:GetHPPercent(index) == 0 then kind = 'Corpse'
elseif slot == 0 then kind = 'Self'
elseif (slot and slot < 6) or bit.band(flags, spawn.party) ~= 0 then kind = 'Party'
elseif slot or bit.band(flags, spawn.alliance) ~= 0 then kind = 'Ally'
elseif bit.band(flags, spawn.monster) ~= 0 then kind = 'Enemy'
elseif bit.band(flags, spawn.npc) ~= 0 then kind = 'NPC'
else kind = 'Player' end
if kind ~= 'Self' and (allowed[kind] or kind == 'Player' and allowed.Ally) then return '<t>' end
end
if allowed.Self then return '<me>' end
for _, kind in ipairs({'Player', 'Party', 'Ally', 'NPC', 'Enemy', 'Corpse'}) do
if allowed[kind] then return '<t>' end
end
return ''
end

local function action_target(action, player)
local mask = action.targets
if mask == 0x9D then return default_target({Corpse = true}) end
local allowed = {}
for i, kind in ipairs({'Self', 'Player', 'Party', 'Ally', 'NPC', 'Enemy'}) do
allowed[kind] = bit.band(mask, 2 ^ (i - 1)) ~= 0
end
local buff
if action.skill == 40 and action.cast_time == 32 then buff = 409
elseif action.skill == 44 and action.name:sub(1, 5) == 'Indi-' then buff = 584 end
if buff then
for _, id in pairs(player:GetBuffs() or {}) do
if id == buff then allowed.Party = true break end
end
end
return default_target(allowed)
end

local function tokenize(line)
local tokens, position = {}, 1
while position <= #line do
position = line:find('%S', position)
if not position then break end
if line:sub(position, position) == '"' then
local close = line:find('"', position + 1, true)
if not close then return end
tokens[#tokens + 1] = line:sub(position + 1, close - 1)
position = close + 1
else
local stop = line:find('%s', position) or (#line + 1)
tokens[#tokens + 1] = line:sub(position, stop - 1)
position = stop
end
end
return tokens
end

local function other_command(command, args, spec)
local prefix = '/' .. command
local first = args[2]
if spec.args and first then
local subcommand = spec.args[first:lower()]
if subcommand then
if subcommand == true then return prefix .. ' ' .. table.concat(args, ' ', 2) end
prefix = prefix .. ' ' .. first
first = args[3]
spec = subcommand
if args[4] then return end
elseif spec.args.motion and args[3] and args[3]:lower() == 'motion' and not args[4] then
local target = resolve_target(first)
if target then return prefix .. ' ' .. target .. ' motion' end
return
elseif next(spec.args) ~= nil and (command == 'pcmd' or command == 'partycmd' or
command == 'acmd' or command == 'alliancecmd' or command == 'bstpet') then
return
end
end
if first and #args > 2 and prefix == '/' .. command then return end
local target = first and (resolve_target(first) or first) or default_target(spec)
if target == '' or (not first and target == '<me>' and command ~= 'checkparam' and prefix == '/' .. command) then
return prefix
end
return prefix .. ' ' .. target
end

local function expand(line, player)
local args = tokenize(line)
if not args or #args == 0 then return end
local command = args[1]:lower()
if statics.passthrough[command] or statics.ignored[command] then return end
local spec = statics.target_commands[command]
if spec then return other_command(command, args, spec) end
if command == 'throw' or command == 'shoot' then
return other_command('ra', args, statics.target_commands.ra)
end

local preferred = prefixes[command]
local start = preferred and 2 or 1
if not args[start] then return end
local name = table.concat(args, ' ', start)
local target
actions = actions or index_actions()
local function lookup(value)
local alias = aliases[value:lower()]
return actions[key_for(type(alias) == 'string' and alias or value)]
end
local matches = lookup(name)
if not matches and #args > start then
name = table.concat(args, ' ', start, #args - 1)
matches = lookup(name)
if matches then target = args[#args] end
end
if not matches then return end
-- Trust summons are self-only. Never inspect a Trust's job levels,
-- current target or entity list. Keep explicit native casts intact.
if not preferred or preferred == 'spell' then
for _, spell in ipairs(matches) do
if spell.kind == 'spell' and spell.id >= 896 and spell.id <= 1023
and (preferred or #matches == 1 or spell.name:lower() == name:lower()) then
if target and target:lower() ~= 'me' and target:lower() ~= '<me>' then
if tonumber(target) ~= memory:GetParty():GetMemberServerId(0) then return end
end
if preferred and target and target:lower() == '<me>'
and name:lower() == spell.name:lower() and line:find('"', 1, true) then
return
end
return '/ma "' .. spell.name .. '" <me>'
end
end
end
local chosen = select_action(matches, preferred, player)
local prefix = outgoing[chosen.kind]
if chosen.kind == 'ability' and (command == 'pet' or chosen.ability_type == 2
or chosen.ability_type == 6 or chosen.ability_type == 10 or chosen.ability_type == 18) then
prefix = '/pet'
end
local result = prefix .. ' "' .. chosen.name .. '"'
if chosen.kind == 'mount' then
target = ''
elseif chosen.kind == 'ability' and prefix == '/ja' and bit.band(chosen.targets, 0x7F) == 0x01 then
-- Self-only actions always need the native self target, even when a caller supplies an entity ID.
target = '<me>'
elseif target then
local id = tonumber(target)
if id then
target = action_target_from_id(id, chosen.kind)
if not target then return nil, 'Select the intended target first.' end
else
target = resolve_target(target)
if not target then return end
end
else
target = action_target(chosen, player)
end
return target == '' and result or (result .. ' ' .. target)
end

return function(e, raw, mode)
local player = memory:GetPlayer()
if not player or player:GetLoginStatus() ~= 2 then return end
local zoning = player:GetIsZoning()
if zoning ~= false and zoning ~= 0 then return end
local party = memory:GetParty()
if not party or (party:GetMemberServerId(0) or 0) <= 0 then return end
local selfIndex = party:GetMemberTargetIndex(0)
if not selfIndex or selfIndex < 1 or selfIndex >= 0x900 then return end
local input = trim(raw:gsub('^/+', ''))
local line, wait = input:match('^(.-)(%s+<wait%s+%d+>%s*)$')
local payload = line or input
local decoded
if payload:find(string.char(0xFD), 1, true) then
decoded = chat_manager:ParseAutoTranslate(payload, false)
end
local result, problem = expand(type(decoded) == 'string' and decoded or payload, player)
if problem then
e.blocked = true
print(chat.header(addon.name):append(chat.message(problem)))
return
end
if not result then
local command = payload:match('^(%S+)')
command = command and command:lower()
if command and (statics.ignored[command] or statics.passthrough[command]) then result = '/' .. payload end
end
if not result then return end
result = result .. (wait or '')
if #result > 255 or result:find('[%z\r\n]') then return end

e.blocked = true
chat_manager:QueueCommand(mode == 2 and 2 or 1, result)
end
end

local handler, busy, paused
local function run(e, raw, mode)
handler = handler or make_handler()
handler(e, raw, mode)
end

ashita.events.register('command', 'shortcuts_command', function(e)
if busy or e.blocked then return end
local raw = e.command
if type(raw) ~= 'string' or raw:sub(1,1) ~= '/' then return end
local verb, rest = raw:match('^/([^/%s]+)%s*(.*)$')
verb = verb and verb:lower()
if not verb then return end
local explicit = verb == 'shortcuts'
if not explicit and type(bundled[verb]) ~= 'string' then return end
local mode = tonumber(e.mode)
if mode and mode >= 3 and mode <= 7 then return end
if verb == 'shortcuts' then
local switch = rest:lower():match('^(%a+)%s*$')
if switch == 'pause' or switch == 'resume' then
paused = switch == 'pause'
e.blocked = true
print('[Shortcuts] ' .. (paused and 'Paused' or 'Resumed'))
return
end
if rest == '' or rest:sub(1,1) == '/' then return end
raw = '/' .. rest
end
if paused then return end
busy = true
local ok, err = pcall(run, e, raw, mode)
busy = false
if not ok then print('[Shortcuts] ' .. tostring(err):sub(1,160)) end
end)
