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
{ '/pc organize', 'Store unlisted gear and retrieve required gear' },
{ '/pc export', 'Export currently equipped gear' },
{ '/pc export all', 'Export all items and gear, including Mog House storage' },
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
local bags = {[0]='Inventory','Mog Safe','Storage','Temporary','Mog Locker',
'Mog Satchel','Mog Sack','Mog Case','Wardrobe 1','Mog Safe 2','Wardrobe 2',
'Wardrobe 3','Wardrobe 4','Wardrobe 5','Wardrobe 6','Wardrobe 7','Wardrobe 8'}
local function log(s) print(chat.header('PackCheck')..' '..s) end

local function decoder()
local dir = base .. '../luashitacast/'
local env = setmetatable({}, {__index=_G})
env.struct = struct or require('struct')
env.bit = bit or require('bit')
local cache = {}
env.require = function(name)
if name ~= 'constants' and name ~= 'encoding' and name ~= 'data' then return require(name) end
if not cache[name] then
local chunk = assert(loadfile(dir..name..'.lua'))
setfenv(chunk,env)
cache[name] = chunk()
end
return cache[name]
end
env.gData = env.require('data')
return assert(env.gData.GetAugment)
end

local function csv(...)
local t = {...}
for i,v in ipairs(t) do t[i] = '"'..tostring(v):gsub('"','""')..'"' end
return table.concat(t,',')
end
-- Ashita equipment indices and item slot bits use the same zero-based order.
local slots={'Main','Sub','Range','Ammo','Head','Body','Hands','Legs',
'Feet','Neck','Waist','Ear1','Ear2','Ring1','Ring2','Back'}
local function slotName(mask)
for i,name in ipairs(slots) do
if math.floor(mask / 2^(i-1)) % 2 == 1 then return name end
end
return 'UnknownSlot'
end

local function quote(s)
local escaped = tostring(s):gsub('\\','\\\\'):gsub("'","\\'"):gsub('%c',function(c)
return string.format('\\%03d',c:byte())
end)
return "'"..escaped.."'"
end

-- Order for display only. Preserve the exact strings returned by LuAshitacast.
local function group(s)
if s:find('dmg. taken',1,true) then return 1 end
if s:sub(1,1)=='"' then return 2 end
if s:sub(1,9)=='Mag. Acc.' then return 3 end
if s:match('^%u%u%u[+-]') then return 4 end
return 5
end
local function gear(item,name,decode)
local a = assert(decode(item))
local stats, parts = {}, {'Name = '..quote(name)}
for _,entry in pairs(a.Augs or {}) do
assert(type(entry.String)=='string' and entry.String~='')
stats[#stats+1] = entry.String
end
table.sort(stats,function(a,b)
local x,y=group(a),group(b)
if x==y then return a<b end
return x<y
end)
local labels = {}
for i,s in ipairs(stats) do labels[i]='['..i..'] = '..quote(s) end
if #labels>0 then parts[#parts+1]='Augment = { '..table.concat(labels,', ')..' }' end
for _,key in ipairs({'Path','Rank','Trial'}) do
local v=a[key]
if v~=nil then
parts[#parts+1]='Aug'..key..' = '..(type(v)=='number' and tostring(v) or quote(v))
stats[#stats+1]=key..' '..tostring(v)
end
end
local status=assert(a.Type)
if #stats==0 and status~='Unaugmented' then return 'Unresolved','','' end
return status,table.concat(stats,' | '),'{ '..table.concat(parts,', ')..' }'
end

local function save(path,lines)
local f,why=io.open(path,'wb')
if not f then
pcall(function() ashita.fs.create_dir(base..'data') end)
f,why=io.open(path,'wb')
end
assert(f,why or ('Cannot write '..path))
local ok,msg=f:write(table.concat(lines,'\r\n'),'\r\n')
local closed,err=f:close()
assert(ok,msg)
assert(closed,err)
end

local function export(all)
local mem=AshitaCore:GetMemoryManager()
local player=mem:GetParty():GetMemberName(0)
assert(player and player:match('^[A-Za-z]+$'),'Log in and wait for your inventory to load.')
local inv,res=mem:GetInventory(),AshitaCore:GetResourceManager()
local ready,decode=pcall(decoder)
if not ready then log('LuAshitacast decoder unavailable. '..tostring(decode)) end
local rows={'Container,Slot,ID,Name,Quantity,DecodeStatus,Augments,LuAshitacast,ExtraHex'}
local lua={'-- Item references by container and slot. Copy the indented equipment line into a profile set.','return {'}
local unresolved,errors,unavailable=0,0,0
if not all then
lua[1]='-- Currently equipped gear.'
end
local function scan(b,i,equipped)
local item=inv:GetContainerItem(b,i)
if not item or item.Id==0 or item.Id==65535 or item.Count==0 then return end
local r=res:GetItemById(item.Id)
local name=r and r.Name[1] or ''
local status,stats,ref='Non-equipment','',''
local raw=''
if not r or name=='' then
status='Unknown item'
unresolved=unresolved+1
elseif (tonumber(r.Slots) or 0)>0 then
if all and type(item.Extra)=='string' then
raw='hex:'..item.Extra:gsub('.',function(c) return string.format('%02X',c:byte()) end)
end
local ok,s,t,u=pcall(gear,item,name,decode)
if ok and u~='' then
status,stats,ref=s,t,(equipped or slotName(tonumber(r.Slots)))..' = '..u..','
if equipped then
lua[#lua+1]='    '..ref
else
lua[#lua+1]=string.format('    ["B%02d_S%02d"] = {\r\n        %s\r\n    }, -- %s, slot %d',b,i,ref,bags[b],i)
end
else
if ready and unresolved==0 and not ok then log('Decode error: '..tostring(s)) end
status='Unresolved'
unresolved=unresolved+1
end
end
if all then
rows[#rows+1]=csv(bags[b],i,item.Id,name,item.Count,status,stats,ref,raw)
elseif ref=='' then
log('Skipped '..equipped..' (item '..item.Id..'): '..status)
end
return true
end
if not all then
for index,slot in ipairs(slots) do
local entry=inv:GetEquippedItem(index-1)
local packed=entry and tonumber(entry.Index) or 0
local b,i=math.floor(packed/256)%256,packed%256
if i>0 and i<=80 and bags[b] then
assert(scan(b,i,slot),'Cannot read '..slot..'. Wait for gear to load and retry.')
end
end
else
for b=0,16 do
local ok,n=pcall(function() return math.min(80,math.max(0,inv:GetContainerCountMax(b))) end)
if not ok then
if b==0 then log('Cannot read bag capacity. '..tostring(n)) end
n=0
end
if n==0 then unavailable=unavailable+1 end
for i=1,n do
local success,err=pcall(scan,b,i)
if not success then
if errors==0 then log(tostring(err)) end
errors=errors+1
end
end
end
end
local dir=base..'data/'
local prefix=dir..player
local failures=0
local function writeReport(suffix, lines)
local ok,err=pcall(save,prefix..suffix,lines)
if not ok then
failures=failures+1
log('Failed to write '..player..suffix..' - '..tostring(err))
end
end
if all and #rows==1 then
log('No items read. Wait for inventory to load and retry. Previous inventory and gear files were kept.')
return
end
lua[#lua+1]='}'
if not all then
writeReport('_equipped.lua',lua)
if failures==0 then
log(string.format('%d equipped items exported, %d unresolved. Saved in %s',#lua-3,unresolved,dir))
end
return
end
writeReport('_inventory.csv',rows)
if #lua==3 and unresolved>0 then
log('No gear decoded. Check LuAshitacast. Previous gear file was kept.')
return
end
writeReport('_gear.lua',lua)
if failures>0 then return end
log(string.format('%d occupied slots, %d gear references. Saved in %s',#rows-1,#lua-3,dir))
log(string.format('%d unresolved items, %d slot errors, %d containers with zero capacity.',unresolved,errors,unavailable))
end

local engine=dofile(base..'check.lua')
local profiles=dofile(base..'profiles.lua')
local owner
local function identity()
local _,job,folder=profiles.current()
return folder..job
end
local function run(op,all)
if op=='export' then
log('Exporting to '..base..'data/')
local ok,err=pcall(export,all)
if not ok then log('Export failed. '..tostring(err)) end
return
end
if op=='stop' or engine.busy() then return engine.command(nil,nil,op) end
owner=identity()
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
local commands={export=true,validate=true,augments=true,organize=true,stop=true}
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
local all=op=='export' and (args[3] or ''):lower()=='all'
if (args[3] and not all) or args[4] or not commands[op] then
print(chat.header('PackCheck')..' /packcheck validate | augments | organize | export [all] | stop | help')
return
end
local ok,err=pcall(run,op,all)
if not ok then print(chat.header('PackCheck')..' '..tostring(err)) end
end)