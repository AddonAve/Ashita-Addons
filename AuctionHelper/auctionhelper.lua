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

addon.name = 'AuctionHelper'
addon.author = 'Created by Ivaar, modified and ported by Addon Ave'
addon.version = '1.0.0'

require('common')
local settings = require('settings')
local imgui = require('imgui')
local fonts = require('fonts')
local struct = struct or require('struct')
local chat = require('chat')
local bit = require('bit')

local memory = AshitaCore:GetMemoryManager()
local resources = AshitaCore:GetResourceManager()
local packets = AshitaCore:GetPacketManager()
local auction_defaults = { display = false, timer = true, date = true, price = false, empty = true, slot = true }
local defaults = T{
help_opacity = 50,
help_geometry = T{ x = 256, y = 140, width = 700, height = 320 },
display = T{ text = T{ size = 10, font = 'Arial' }, pos = T{ x = 388, y = 388 } },
}
local config = settings.load(defaults)

local config_dir = ('%s\\config\\addons\\%s\\'):format(AshitaCore:GetInstallPath(), addon.name)
local position_path = config_dir .. 'hud-position.txt'
local auction_display_path = config_dir .. 'auction-display.txt'
local auction_display_fields = { 'display', 'timer', 'date', 'price', 'empty', 'slot' }

local function load_auction_display()
local values = {}
for _, key in ipairs(auction_display_fields) do
values[key] = auction_defaults[key]
end
local file = io.open(auction_display_path, 'r')
if file then
for line in file:lines() do
local key, value = line:match('^(%a+)=(%d)$')
if key and values[key] ~= nil and (value == '0' or value == '1') then
values[key] = value == '1'
end
end
file:close()
end
return values
end

local auction_display = load_auction_display()
local x, y = config.display.pos.x, config.display.pos.y
local position_file = io.open(position_path, 'r')
if position_file then
local saved_x, saved_y = position_file:read('*n', '*n')
position_file:close()
if saved_x and saved_y then
x, y = saved_x, saved_y
end
end

local hud = fonts.new({
font_family = defaults.display.text.font,
font_height = defaults.display.text.size,
position_x = x,
position_y = y,
visible = false,
locked = false,
color = 0xFFFFFFFF,
background = { visible = true, color = 0x80000000 },
})

local zones = T{
'Aht Urhgan Whitegate', 'Al Zahbi', 'Bastok Markets', 'Bastok Mines',
'Eastern Adoulin', 'Kazham', 'Lower Jeuno', 'Nashmau', 'Norg', 'Port Jeuno',
'Port San d\'Oria', 'Rabao', 'Ru\'Lude Gardens', 'Southern San d\'Oria',
'Tavnazian Safehold', 'Upper Jeuno', 'Western Adoulin', 'Windurst Walls', 'Windurst Woods',
}
-- Retail item resource flags.
local NO_AUCTION = 0x0040
local LINK_SHELL = 0x0100
local NO_PC_TRADE = 0x4000
local sale_status = {
[0x00] = 'Empty', [0x03] = 'On auction',
[0x0A] = 'Sold', [0x0C] = 'Sold', [0x15] = 'Sold',
[0x0B] = 'Not Sold', [0x0D] = 'Not Sold', [0x16] = 'Not Sold',
}
local auctions, sell_request, confirmation, work
local bazaar_open, show_prompt, save_position = false, false, false
local auction_ready, delivery_ready = 0, 0

local function message(text)
print(chat.header(addon.name):append(chat.color1(1, text)))
end

local function save_auction_display(key, value)
-- Read the latest shared preferences before changing one option.
auction_display = load_auction_display()
auction_display[key] = value
local lines = {}
for _, field in ipairs(auction_display_fields) do
lines[#lines + 1] = field .. '=' .. (auction_display[field] and '1' or '0')
end
ashita.fs.create_dir(config_dir)
local file, open_error = io.open(auction_display_path, 'w')
if not file then
message('Could not save auction display settings: ' .. tostring(open_error))
return
end
local wrote, write_error = file:write(table.concat(lines, '\n') .. '\n')
local closed, close_error = file:close()
if not wrote or not closed then
message('Could not save auction display settings: ' .. tostring(write_error or close_error))
end
end

local function now()
return ashita.time.clock().ms / 1000
end

local function u16(data, offset)
return (struct.unpack('H', data, offset + 1))
end

local function u32(data, offset)
return (struct.unpack('L', data, offset + 1))
end

local function le16(value)
return string.char(value % 256, math.floor(value / 256) % 256)
end

local function le32(value)
return le16(value % 65536) .. le16(math.floor(value / 65536))
end

local function auction_packet(kind, slot, price, first, second, single)
return string.char(0x4E, 0x1E, 0, 0, kind, slot, 0, 0)
.. le32(price) .. le16(first) .. le16(second) .. string.char(single) .. string.rep('\0', 43)
end

local function send_auction(data)
packets:AddOutgoingPacket(0x4E, data:bytes())
end

local function logged_in()
return memory:GetPlayer():GetLoginStatus() == 2
end

local function auction_zone()
local zone = memory:GetParty():GetMemberZone(0)
return zones:contains(resources:GetString('zones.names', zone))
end

local function gil()
local item = memory:GetInventory():GetContainerItem(0, 0)
return item and item.Count or 0
end

local function empty_slot()
for slot = 0, 6 do
if auctions and auctions[slot] and auctions[slot].status == 'Empty' then
return slot
end
end
end

local function valid_price(text)
local value = tonumber((text:gsub(',', '')))
if value and value >= 1 and value == math.floor(value) then
return value
end
end

local function item_by_name(text)
local name = AshitaCore:GetChatManager():ParseAutoTranslate(text, false):lower()
local item = resources:GetItemByName(name, 1)
if item then
return item
end
-- The direct resource lookup can miss full English log names.
for id = 1, 0xFFFF do
local candidate = resources:GetItemById(id)
if candidate then
local short = candidate.Name[1]
local full = candidate.LogNameSingular[1]
if (short and short:lower() == name) or (full and full:lower() == name) then
return candidate
end
end
end
end

local function inventory_slots()
return math.min(memory:GetInventory():GetContainerCountMax(0), 80)
end

local function sell_slot(item, count)
local inventory = memory:GetInventory()
for slot = 1, inventory_slots() do
local entry = inventory:GetContainerItem(0, slot)
if entry and entry.Id == item.Id and entry.Count >= count and entry.Flags == 0 then
local charges = item.MaxCharges
if charges == 0 or charges == 255
or (entry.Extra and entry.Extra:byte(1) == 1 and entry.Extra:byte(2) == charges) then
return slot
end
end
end
end

local function format_time(seconds)
return ('%d days %02d:%02d:%02d'):format(math.floor(seconds / 86400),
math.floor(seconds / 3600) % 24, math.floor(seconds / 60) % 60, seconds % 60)
end

local function format_gil(value)
return tostring(value):reverse():gsub('(%d%d%d)', '%1,'):reverse():gsub('^,', '')
end

local function auction_text()
local lines = {}
local options = auction_display
for slot = 0, 6 do
local entry = auctions[slot]
if entry and (options.empty or entry.status ~= 'Empty') then
local parts = {}
if options.slot then
parts[#parts + 1] = ('Slot:%d'):format(slot + 1)
end
parts[#parts + 1] = entry.status
if entry.status ~= 'Empty' then
local timer = entry.timestamp
if entry.status == 'On auction' then
timer = timer + 829440
end
local elapsed = os.time() - timer
if options.timer then
parts[#parts + 1] = entry.status == 'On auction' and elapsed > 0 and 'Expired'
or format_time(math.abs(elapsed))
end
if options.date then
parts[#parts + 1] = '[' .. os.date('%c', timer) .. ']'
end
parts[#parts + 1] = entry.name
if entry.count ~= 1 then
parts[#parts + 1] = ('x%d'):format(entry.count)
end
if options.price then
parts[#parts + 1] = '[' .. format_gil(entry.price) .. ']'
end
end
lines[#lines + 1] = table.concat(parts, ' ')
end
end
return #lines > 0 and table.concat(lines, '\n') or 'No auction listings. Use /ah show empty to show empty slots.'
end

local function refresh_hud()
hud.visible = auction_display.display and (auctions ~= nil or show_prompt)
if hud.visible then
hud.text = auctions and auction_text() or 'Open the Auction House sales list to load your listings.'
end
end

local function sync_hud_settings()
local pos, text = config.display.pos, config.display.text
local style = defaults.display.text
if pos.x == x and pos.y == y and text.font == style.font and text.size == style.size then
return
end

local old_x, old_y, old_font, old_size = pos.x, pos.y, text.font, text.size
pos.x, pos.y = x, y
text.font, text.size = style.font, style.size
local ok, result = pcall(settings.save)
if not ok or result == false then
pos.x, pos.y = old_x, old_y
text.font, text.size = old_font, old_size
message('Could not save HUD settings: ' .. (ok and 'settings save failed' or tostring(result)))
end
end

local function write_position()
local new_x, new_y = hud.position_x, hud.position_y
if new_x == x and new_y == y then
sync_hud_settings()
return
end
ashita.fs.create_dir(config_dir)
local file, err = io.open(position_path, 'w')
if not file then
message('Could not save HUD position: ' .. tostring(err))
return
end
local wrote, write_err = file:write(('%g %g\n'):format(new_x, new_y))
local closed, close_err = file:close()
if not wrote or not closed then
message('Could not save HUD position: ' .. tostring(write_err or close_err))
return
end
x, y = new_x, new_y
sync_hud_settings()
end

local function request_sale(data, time)
sell_request = { data = data, expires = time + 10 }
confirmation = nil
end

local function propose(kind, args, time)
local item = item_by_name(table.concat(args, ' ', 1, #args - 2))
if not item then
return message('Item name not found.')
end
if bit.band(item.Flags, NO_AUCTION) ~= 0 then
return message('That item cannot be auctioned.')
end

local volume = args[#args - 1]:lower()
local single
if volume == 'single' or volume == '0' then
single = 1
elseif (volume == 'stack' or volume == '1') and item.StackSize > 1 then
single = 0
else
return message('Specify single or stack.')
end

local price = valid_price(args[#args])
if not price or price > (kind == 'buy' and math.min(gil(), 0xFFFFFFFF) or 999999999) then
return message('Invalid price or insufficient gil.')
end

local slot = empty_slot()
if kind == 'buy' then
send_auction(auction_packet(0x0E, slot or 7, price, item.Id, 0, single))
else
if not auctions then
return message('Open the Auction House sales list before selling.')
end
if not slot then
return message('No empty auction slots.')
end
local index = sell_slot(item, single == 1 and 1 or item.StackSize)
if not index then
return message('No eligible item or stack was found in inventory.')
end
local data = auction_packet(0x04, 0, price, index, item.Id, single)
request_sale(data, time)
send_auction(data)
end
auction_ready = time + 3
end

local function start_bazaar(args, time)
if not bazaar_open then
return message('Open your bazaar pricing menu first.')
end
local item = item_by_name(table.concat(args, ' ', 1, #args - 1))
local price = valid_price(args[#args])
if not item or not price or price > 99999999 then
return message('Invalid bazaar item or price.')
end
if bit.band(item.Flags, NO_PC_TRADE) ~= 0 or bit.band(item.Flags, LINK_SHELL) ~= 0 then
return message('That item cannot be sold in a bazaar.')
end

local slots = {}
local inventory = memory:GetInventory()
for slot = 1, inventory_slots() do
local entry = inventory:GetContainerItem(0, slot)
if entry and entry.Id == item.Id and (entry.Flags == 0 or entry.Flags == 25) then
slots[#slots + 1] = slot
end
end
if #slots > 0 then
work = { kind = 'bazaar', slots = slots, next = 1, due = time, id = item.Id, price = price }
end
end

local function clear_sold(time)
local slots = {}
for slot = 0, 6 do
local entry = auctions and auctions[slot]
if entry and (entry.status == 'Sold' or entry.status == 'Not Sold') then
slots[#slots + 1] = slot
end
end
if #slots > 0 then
work = { kind = 'clear', slots = slots, next = 1, due = time }
end
end

local function open_auction()
local data = string.char(0x4C, 0x1E, 0, 0, 0x02, 0xFF, 0x01, 0, 0, 0, 0x04)
.. string.rep('\0', 49)
packets:AddIncomingPacket(0x4C, data:bytes())
end

local function open_delivery(command, time)
if time < delivery_ready then
return message('Wait a moment before opening another delivery box.')
end
local kind = command == 'inbox' and 0x0E or 0x0D
local data = string.char(0x4B, 0x0A, 0, 0, kind) .. string.rep('\xFF', 7)
.. string.char(1) .. string.rep('\xFF', 7)
packets:AddIncomingPacket(0x4B, data:bytes())
delivery_ready = time + 1
end

-- Help panel
local help_commands = {
{ '/ah', 'Open the Auction House' },
{ '/ah show', 'Show the auction HUD' },
{ '/ah hide', 'Hide the auction HUD' },
{ '/ah [show/hide] (field)', 'Toggle timer, date, price, empty, slot or display' },
{ '/buy (item) [single/stack] (price)', 'Place a bid. Also accepts /ah buy' },
{ '/sell (item) [single/stack] (price)', 'List an item after opening the sales list. Also accepts /ah sell' },
{ '/ah clear sold', 'Clear sold and unsold listings' },
{ '/inbox', 'Open the delivery inbox' },
{ '/outbox', 'Open the delivery outbox' },
{ '/bazaar (item) (price)', 'Set the price for matching items with the bazaar pricing menu open' },
{ '/ah help', 'Show or hide this panel' },
{ '/ah help opacity (0-100)', 'Set the help panel background opacity' },
}

local help_open = { false }

local restore_help_geometry = true
local help_geometry_dirty = false
local expanded_help_height

local function save_help_geometry()
if not help_geometry_dirty then return end
help_geometry_dirty = false
settings.save()
end

local function drawHelp()
if not help_open[1] then return end

local geometry = config.help_geometry
if restore_help_geometry then
imgui.SetNextWindowPos({ geometry.x, geometry.y }, ImGuiCond_Always)
imgui.SetNextWindowSize({ geometry.width, geometry.height }, ImGuiCond_Always)
expanded_help_height = geometry.height
restore_help_geometry = false
end

imgui.PushStyleColor(ImGuiCol_WindowBg, { 24 / 255, 24 / 255, 24 / 255, (tonumber(config.help_opacity) or defaults.help_opacity) / 100 })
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
local expanded = imgui.Begin('Auction Helper Commands###auctionhelper_help', help_open, ImGuiWindowFlags_NoSavedSettings)
local x, y = imgui.GetWindowPos()
local width, height = imgui.GetWindowSize()
if expanded then
expanded_help_height = height
imgui.Columns(2, 'auctionhelper_help_commands', true)
for _, row in ipairs(help_commands) do
imgui.TextWrapped(row[1])
imgui.NextColumn()
imgui.TextWrapped(row[2])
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

ashita.events.register('command', 'auctionhelper_command', function(e)
if e.blocked then
return
end
local args = e.command:args()
local prefix = table.remove(args, 1) or ''
if prefix:sub(1, 1) ~= '/' then
return
end
local command = prefix:lower():gsub('^/+', '')
if command ~= 'ah' and command ~= 'buy' and command ~= 'sell'
and command ~= 'inbox' and command ~= 'outbox' and command ~= 'bazaar' then
return
end
e.blocked = true
local from_ah = command == 'ah'
if from_ah then
command = (table.remove(args, 1) or ''):lower()
if command == 'help' then
if #args == 0 then
save_help_geometry()
help_open[1] = not help_open[1]
restore_help_geometry = help_open[1]
return
end

local opacity = tonumber(args[2])
if
#args ~= 2
or args[1]:lower() ~= 'opacity'
or not opacity
or opacity < 0
or opacity > 100
or opacity ~= math.floor(opacity)
then
return
end

config.help_opacity = opacity
settings.save()
message(('Help background opacity: %d%%'):format(opacity))
return
end

if command == 'show' or command == 'hide' then
local field = (args[1] or 'display'):lower()
if auction_defaults[field] ~= nil then
local visible = command == 'show'
save_auction_display(field, visible)
if #args == 0 then
show_prompt = visible
end
refresh_hud()
end
return
end
if command ~= '' and command ~= 'buy' and command ~= 'sell'
and (command ~= 'clear' or (args[1] or ''):lower() ~= 'sold') then
return
end
end

if not logged_in() then
return message('This command is unavailable while loading or logged out.')
end
if command ~= 'bazaar' and not auction_zone() then
return message('Auction House and delivery commands are unavailable in this zone.')
end
if work or confirmation then
return message('Wait for the current action to finish.')
end
local time = now()
if command == 'inbox' or command == 'outbox' then
return open_delivery(command, time)
end
if command == 'bazaar' and #args >= 2 then
return start_bazaar(args, time)
end
if time < auction_ready then
return
end
if from_ah and command == '' then
open_auction()
auction_ready = time + 1
elseif command == 'clear' then
clear_sold(time)
elseif (command == 'buy' or command == 'sell') and #args >= 3 then
propose(command, args, time)
end
end)

ashita.events.register('packet_out', 'auctionhelper_packet_out', function(e)
if e.blocked then
return
end
if e.id == 0x10B then
bazaar_open = true
elseif e.id == 0x109 then
bazaar_open = false
if work and work.kind == 'bazaar' then
work = nil
end
elseif e.id == 0x4E then
local data = e.data_modified or e.data
if #data >= 17 and data:byte(5) == 0x04 then
request_sale(data, now())
elseif #data >= 17 and data:byte(5) == 0x0B then
-- A confirmation from the game menu takes precedence over our queued one.
sell_request, confirmation = nil, nil
end
end
end)

ashita.events.register('packet_in', 'auctionhelper_packet_in', function(e)
local data = e.data
if e.id == 0x0A or (e.id == 0x0B and data:byte(5) == 1) then
auctions, sell_request, confirmation, work = nil, nil, nil, nil
bazaar_open, show_prompt = false, false
auction_ready, delivery_ready = 0, 0
hud.visible = false
return
end
if e.id ~= 0x4C or #data < 8 then
return
end

local kind, slot, success = data:byte(5, 7)
if kind == 0x0E then
if success == 1 or success == 0xC5 then
message(success == 1 and 'Bid Success' or 'Bid Failed')
end
return
end
if success ~= 1 then
return
end
if kind == 0x04 then
if not sell_request or now() > sell_request.expires or #data < 17 then
return
end
local request = sell_request.data
if data:sub(13, 17) ~= request:sub(13, 17) then
return
end
local fee = u32(data, 0x08)
sell_request = nil
if empty_slot() and gil() >= fee then
confirmation = {
due = now() + math.random(), fee = fee, price = u32(request, 0x08),
index = u16(request, 0x0C), single = request:byte(17),
}
end
return
end
if slot > 6 then
return
end
if kind == 0x0C or kind == 0x10 then
if auctions then
auctions[slot] = { status = 'Empty' }
end
elseif (kind == 0x0A or kind == 0x0B or kind == 0x0D) and #data >= 0x3C then
local status = sale_status[data:byte(0x14 + 1)]
if not status then
return
end
auctions = auctions or {}
if status == 'Empty' then
auctions[slot] = { status = status }
else
local id = u16(data, 0x28)
local item = resources:GetItemById(id)
auctions[slot] = {
status = status, name = item and item.Name[1] or ('Item #%d'):format(id),
count = data:byte(0x2A + 1), price = u32(data, 0x2C), timestamp = u32(data, 0x38),
}
end
end
end)

ashita.events.register('mouse', 'auctionhelper_mouse', function(e)
if e.message == 0x202 and hud.visible then
save_position = true
end
end)

ashita.events.register('d3d_present', 'auctionhelper_present', function()
drawHelp()
if save_position then
save_position = false
write_position()
end
refresh_hud()

local time = now()
if confirmation and time >= confirmation.due then
local pending, slot = confirmation, empty_slot()
confirmation = nil
if logged_in() and slot and gil() >= pending.fee then
send_auction(auction_packet(0x0B, slot, pending.price, pending.index, 0, pending.single))
end
end

if not work or time < work.due then
return
end
if not logged_in() or (work.kind == 'bazaar' and not bazaar_open) then
work = nil
return
end
local slot = work.slots[work.next]
if work.kind == 'clear' then
local entry = auctions and auctions[slot]
if entry and (entry.status == 'Sold' or entry.status == 'Not Sold') then
send_auction(auction_packet(0x10, slot, 0, 0, 0, 0))
end
else
local entry = memory:GetInventory():GetContainerItem(0, slot)
if entry and entry.Id == work.id and (entry.Flags == 0 or entry.Flags == 25) then
local data = string.char(0x0A, 0x07, 0, 0, slot, 0, 0, 0) .. le32(work.price)
packets:AddOutgoingPacket(0x10A, data:bytes())
end
end
work.next = work.next + 1
if work.next > #work.slots then
work = nil
else
work.due = time + 1 + math.random()
end
end)

settings.register('settings', 'auctionhelper_settings_changed', function(new_settings)
config = new_settings
restore_help_geometry = true
help_geometry_dirty = false
sync_hud_settings()
refresh_hud()
end)
sync_hud_settings()

ashita.events.register('unload', 'auctionhelper_unload', function()
save_help_geometry()
if save_position then
write_position()
end
hud:destroy()
end)
