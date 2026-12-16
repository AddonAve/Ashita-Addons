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

addon.name = 'PackCheck'
addon.version = '1.0.0'
addon.author = 'Addon Ave'

require('common')
local chat=require('chat')
local imgui = require('imgui')
local settings_api = require('settings')
local defaults = T{
help_opacity = 50,
help_geometry = T{ x = 256, y = 140, width = 700, height = 320 },
}
local settings = settings_api.load(defaults)
local rows = {
{ '/pc validate', 'Check profile gear and list missing or stored items' },
{ '/pc augments', 'Show matching augments, bags and slots' },
{ '/pc gear', 'Retrieve required equipment into Inventory' },
{ '/pc organize', 'Move gear into wardrobes in the configured order' },
{ '/pc stop', 'Cancel queued moves' },
{ '/pc help opacity <0-100>', 'Set the background opacity' },
}
local open = { false }
local restore_help_geometry = true
local help_geometry_dirty = false
local expanded_help_height

local function save_help_geometry()
if not help_geometry_dirty then return end
help_geometry_dirty = false
settings_api.save()
end

settings_api.register('settings', 'packcheck_settings', function(updated)
if updated then
settings = updated
open[1] = false
help_geometry_dirty = false
restore_help_geometry = true
end
end)

ashita.events.register('unload', 'packcheck_unload', save_help_geometry)

ashita.events.register('d3d_present', 'packcheck_help', function(e)
if not open[1] then return end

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

local expanded = imgui.Begin('PackCheck Commands###packcheck_help', open, ImGuiWindowFlags_NoSavedSettings)
local x, y = imgui.GetWindowPos()
local width, height = imgui.GetWindowSize()
if expanded then
expanded_help_height = height
imgui.Columns(2, 'packcheck_help_commands', true)
for _, row in ipairs(rows) do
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
if not open[1] or not imgui.IsMouseDown(0) then save_help_geometry() end
end)

local base=addon.path:gsub('[/\\]+$','')..'/'
local engine=dofile(base..'check.lua')
local profiles=dofile(base..'profiles.lua')
local owner
local function identity()
local _,job,folder=profiles.current()
return folder..job
end
local function run(op)
if op=='stop' or engine.busy() then return engine.command(nil,nil,op) end
owner=identity()
if op=='organize' then return engine.command(nil,nil,op) end
local sets,decode,file=profiles.read()
assert(#engine.collect(sets,false)>0,'No equipment found in '..file)
print(chat.header('PackCheck')..' Reading '..file)
engine.command(sets,decode,op)
end
ashita.events.register('d3d_present','packcheck_moves',function()
if not engine.busy() then return end
local ok,id=pcall(identity)
if not ok or owner~=id then engine.command(nil,nil,'stop') return end
engine.tick()
end)
local commands={validate=true,augments=true,gear=true,organize=true,stop=true}
ashita.events.register('command','packcheck_command',function(e)
if e.blocked then return end
local args=e.command:args()
local command=(args[1] or ''):lower()
if command~='/packcheck' and command~='/pc' then return end
e.blocked=true
local op=(args[2] or 'validate'):lower()
if op=='help' then
if not args[3] then
save_help_geometry()
open[1]=not open[1]
restore_help_geometry=true
else
local n=tonumber((args[4] or ''):match('^%d+$') or '')
if args[3]:lower()~='opacity' or not n or n>100 or args[5] then
print(chat.header('PackCheck')..' /packcheck help opacity <0-100>')
return
end
settings.help_opacity=n
settings_api.save()
print(chat.header('PackCheck')..' Help background opacity '..n..'%')
end
return
end
if args[3] or not commands[op] then
print(chat.header('PackCheck')..' /packcheck validate | augments | gear | organize | stop | help')
return
end
local ok,err=pcall(run,op)
if not ok then print(chat.header('PackCheck')..' '..tostring(err)) end
end)