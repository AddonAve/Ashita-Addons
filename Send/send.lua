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

addon.name = 'Send'
addon.version = '1.4.1'
addon.author = 'Byrth, Lili, ported by Addon Ave'

require('common')
local chat = require('chat')
local ffi = require('ffi')

ffi.cdef[[
uint32_t __stdcall GetCurrentProcessId(void);
void* __stdcall CreateMailslotA(const char*, uint32_t, uint32_t, void*);
int __stdcall GetMailslotInfo(void*, uint32_t*, uint32_t*, uint32_t*, uint32_t*);
void* __stdcall CreateFileA(const char*, uint32_t, uint32_t, void*, uint32_t, uint32_t, void*);
int __stdcall ReadFile(void*, void*, uint32_t, uint32_t*, void*);
int __stdcall WriteFile(void*, const void*, uint32_t, uint32_t*, void*);
int __stdcall CloseHandle(void*);
typedef struct {
uint32_t attributes;
uint32_t creation_time[2];
uint32_t access_time[2];
uint32_t write_time[2];
uint32_t size_high;
uint32_t size_low;
uint32_t reserved[2];
char name[260];
char alternate_name[14];
} send_find_data_t;
void* __stdcall FindFirstFileA(const char*, send_find_data_t*);
int __stdcall FindNextFileA(void*, send_find_data_t*);
int __stdcall FindClose(void*);
int32_t __stdcall CoCreateGuid(void*);
]]

local kernel = ffi.load('kernel32')
local ole = ffi.load('ole32')
local invalid_handle = ffi.cast('void*', -1)
local max_message = 4096
local buffer = ffi.new('char[?]', max_message)
local message_size = ffi.new('uint32_t[1]')
local transferred = ffi.new('uint32_t[1]')
local slot, directory, marker, endpoint
local debug_enabled = false

local function log(message)
print(chat.header(addon.name):append(chat.message(message)))
end

local imgui = require('imgui')
local settings_api = require('settings')
local defaults = T{
help_opacity = 50,
help_geometry = { x = 256, y = 140, width = 700, height = 320 },
}
local settings = settings_api.load(defaults)
settings_api.register('settings', 'send_help_settings', function(updated)
if updated then settings = updated end
end)

local help_commands = {
{ '/send (name) (command)', 'Send to one character by name' },
{ '/send @(job) (command)', 'Send to characters with the specified main job, such as @whm' },
{ '/send @all (command)', 'Send to all characters, including yourself' },
{ '/send @others (command)', 'Send to all characters except yourself' },
{ '/send @party (command)', 'Send to your party, including yourself' },
{ '/send @zone (command)', 'Send to everyone running Send in your zone, including yourself' },
{ '/send (recipient) atc (message)', 'Display a message in the selected chat logs' },
{ '/send @debug [on/off]', 'Turn debug mode on or off' },
}

local help_open = { false }

local restore_help_geometry = true
local help_geometry_dirty = false
local expanded_help_height

local function save_help_geometry()
if not help_geometry_dirty then return end
help_geometry_dirty = false
settings_api.save()
end

local function drawHelp()
if not help_open[1] then return end

local geometry = settings.help_geometry
if restore_help_geometry then
imgui.SetNextWindowPos({ geometry.x, geometry.y }, ImGuiCond_Always)
imgui.SetNextWindowSize({ geometry.width, geometry.height }, ImGuiCond_Always)
expanded_help_height = geometry.height
restore_help_geometry = false
end

imgui.PushStyleColor(ImGuiCol_WindowBg, { 24 / 255, 24 / 255, 24 / 255, (tonumber(settings.help_opacity) or defaults.help_opacity) / 100 })
local title_color = { 193 / 255, 77 / 255, 60 / 255, 1 }
imgui.PushStyleColor(ImGuiCol_TitleBg, title_color)
imgui.PushStyleColor(ImGuiCol_TitleBgActive, title_color)
imgui.PushStyleColor(ImGuiCol_TitleBgCollapsed, title_color)
imgui.PushStyleColor(ImGuiCol_ResizeGrip, title_color)
imgui.PushStyleColor(ImGuiCol_ScrollbarGrab, title_color)

-- Help panel collapse
-- ImGui supplies the title-bar collapse control and reports the collapsed body.
-- Help panel close
-- Passing the open flag supplies the title-bar close control.
local expanded = imgui.Begin('Send Commands###send_help', help_open, ImGuiWindowFlags_NoSavedSettings)
local x, y = imgui.GetWindowPos()
local width, height = imgui.GetWindowSize()
if expanded then
expanded_help_height = height
imgui.Columns(2, 'send_help_commands', false)
for _, row in ipairs(help_commands) do
imgui.TextWrapped('| ' .. row[1])
imgui.NextColumn()
imgui.TextWrapped('| ' .. row[2] .. ' |')
imgui.NextColumn()
end
imgui.Columns(1)
end
imgui.End()
imgui.PopStyleColor(6)

if geometry.x ~= x or geometry.y ~= y or geometry.width ~= width
or geometry.height ~= expanded_help_height then
geometry.x, geometry.y = x, y
geometry.width, geometry.height = width, expanded_help_height
help_geometry_dirty = true
end
if not help_open[1] or not imgui.IsMouseDown(0) then save_help_geometry() end
end

local function slot_path(name)
return '\\\\.\\mailslot\\AshitaV4Send-' .. name
end

local function open_inbox()
local appdata = os.getenv('LOCALAPPDATA')
if not appdata then return false end
directory = appdata .. '\\AshitaV4Send\\'
ashita.fs.create_directory(directory)

local guid = ffi.new('uint32_t[4]')
if ole.CoCreateGuid(guid) ~= 0 then return false end
endpoint = ('%d-%08x%08x%08x%08x'):format(kernel.GetCurrentProcessId(),
guid[0], guid[1], guid[2], guid[3])
local handle = kernel.CreateMailslotA(slot_path(endpoint), max_message, 0, nil)
if handle == invalid_handle then return false end

marker = directory .. endpoint .. '.send'
local file = io.open(marker, 'wb')
if not file then
kernel.CloseHandle(handle)
return false
end
file:close()
slot = ffi.gc(handle, kernel.CloseHandle)
return true
end

local function broadcast(message)
local entry = ffi.new('send_find_data_t[1]')
local search = kernel.FindFirstFileA(directory .. '*.send', entry)
if search == invalid_handle then return end

repeat
local peer = ffi.string(entry[0].name):match('^(%d+%-%x+)%.send$')
if peer and peer ~= endpoint then
local handle = kernel.CreateFileA(slot_path(peer), 0x40000000, 1, nil, 3, 0x80, nil)
if handle ~= invalid_handle then
kernel.WriteFile(handle, message, #message, transferred, nil)
kernel.CloseHandle(handle)
end
end
until kernel.FindNextFileA(search, entry) == 0
kernel.FindClose(search)
end

local function execute(command)
if command:sub(1, 4) == 'atc ' then
log(command:sub(5))
return
end
if command:sub(1, 2) == '//' then command = command:sub(2) end
if command:sub(1, 1) ~= '/' then command = '/' .. command end
AshitaCore:GetChatManager():QueueCommand(1, command)
end

local function identity(memory, party)
if party:GetMemberIsActive(0) == 0 or party:GetMemberServerId(0) == 0 then return end
local name = party:GetMemberName(0)
if not name or name == '' then return end
local abbreviation = AshitaCore:GetResourceManager():GetString(
'jobs.names_abbr', memory:GetPlayer():GetMainJob())
return name:lower(), abbreviation and abbreviation:lower(), party:GetMemberZone(0)
end

local function resolve_id(memory, party, tag)
if tag == 'me' then return party:GetMemberServerId(0) end

local target = memory:GetTarget()
local entities = memory:GetEntity()
local subtarget = target:GetIsSubTargetActive() ~= 0
local index
if tag == 't' then
index = target:GetTargetIndex(subtarget and 1 or 0)
elseif tag == 'st' and subtarget then
index = target:GetTargetIndex(0)
elseif tag == 'focust' then
index = target:GetFocusTargetIndex()
elseif tag == 'pet' then
index = entities:GetPetTargetIndex(party:GetMemberTargetIndex(0))
elseif tag == 'ft' then
index = entities:GetFellowTargetIndex(party:GetMemberTargetIndex(0))
end
if index and index > 0 then return entities:GetServerId(index) end

-- Ashita's target library provides selectors that have no direct manager getter.
if tag == 'bt' or tag == 'ht' or tag == 'lastst' or tag == 'r' or tag == 'scan' then
local ok, targets = pcall(require, 'ffxi.targets')
if ok and type(targets) == 'table' then
local entity = targets.get(targets.type[tag])
if entity then return entity.ServerId end
end
end
end

local function receive(message)
local selector, command = message:match('^(%S+) (.+)$')
if not selector then return end
if debug_enabled then log('Receive (debug): ' .. message) end
if selector == '@all' or selector == '@others' then
execute(command)
return
end

local memory = AshitaCore:GetMemoryManager()
local party = memory:GetParty()
local name, job, zone = identity(memory, party)
if not name then return end
if selector == name or (job and selector == '@' .. job) then
execute(command)
elseif selector:sub(1, 6) == '@zone:' then
if tonumber(selector:sub(7)) == zone then execute(command) end
elseif selector:sub(1, 7) == '@party:' then
local sender = selector:sub(8)
for index = 1, 5 do
local member = party:GetMemberName(index)
if party:GetMemberIsActive(index) ~= 0 and member and member:lower() == sender then
execute(command)
return
end
end
end
end

ashita.events.register('load', 'send_load', function()
if not open_inbox() then log('Could not open local IPC. Remote clients will be unavailable.') end
end)

ashita.events.register('unload', 'send_unload', function()
save_help_geometry()
if slot then
kernel.CloseHandle(ffi.gc(slot, nil))
slot = nil
end
if marker then os.remove(marker) end
end)

ashita.events.register('d3d_present', 'send_receive', function()
drawHelp()
if not slot then return end
for _ = 1, 64 do
if kernel.GetMailslotInfo(slot, nil, message_size, nil, nil) == 0
or message_size[0] > max_message then
return
end
if kernel.ReadFile(slot, buffer, max_message, transferred, nil) == 0 then return end
receive(ffi.string(buffer, transferred[0]))
end
end)

ashita.events.register('command', 'send_command', function(e)
local prefix, arguments = e.command:match('^%s*(%S+)%s*(.-)%s*$')
prefix = prefix and prefix:lower()
if prefix ~= '/send' and prefix ~= '//send' then return end
e.blocked = true

if arguments:lower() == 'help' then
save_help_geometry()
help_open[1] = not help_open[1]
restore_help_geometry = help_open[1]
return
end
if arguments:lower():match('^help%s+opacity%s') then
local opacity = tonumber(arguments:lower():match('^help%s+opacity%s+(%d+)$') or '')
if not opacity or opacity > 100 then return log('Usage: /send help opacity (0-100)') end
settings.help_opacity = opacity
settings_api.save()
log(('Help background opacity: %d%%'):format(opacity))
return
end

local selector, command = arguments:match('^(%S+)%s+(.+)$')
if not selector then
log(arguments == '' and 'No target provided.' or 'No command provided.')
return
end
selector = selector:lower()

if selector == '@debug' then
if command ~= 'on' and command ~= 'off' then
log('Usage: /send @debug <on|off>')
return
end
debug_enabled = command == 'on'
log('Debug ' .. tostring(debug_enabled))
return
end

local memory = AshitaCore:GetMemoryManager()
local party = memory:GetParty()
local name, job, zone = identity(memory, party)
local chat_manager = AshitaCore:GetChatManager()
command = chat_manager:ParseAutoTranslate(command, false)
command = command:gsub('[\30\31].', ''):gsub('<(%a+)id>', function(tag)
local id = resolve_id(memory, party, tag:lower())
return id and id ~= 0 and tostring(id) or '<' .. tag .. 'id>'
end)
if command == '' then
log('No command provided.')
return
end

if name and selector == name then
execute(command)
return
end

local execute_local = job and selector == '@' .. job
if selector == '@all' or selector == '@a' then
selector, execute_local = '@all', true
elseif selector == '@others' or selector == '@o' then
selector = '@others'
elseif selector == '@party' or selector == '@p' then
if not name then return log('Party routing requires a logged-in character.') end
selector, execute_local = '@party:' .. name, true
elseif selector == '@zone' or selector == '@z' then
if not name or not zone or zone == 0 then
return log('Zone routing requires a logged-in character in a zone.')
end
selector, execute_local = '@zone:' .. tostring(zone), true
end

local message = selector .. ' ' .. command
if #message > max_message then
log('Command is too long to send.')
return
end
if execute_local then execute(command) end
if not slot then return log('Local IPC is unavailable.') end
if debug_enabled then log('Send (debug): ' .. message) end
broadcast(message)
end)