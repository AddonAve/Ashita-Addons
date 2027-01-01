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

local HelpXML=(function()

-- XML transactions are local to this runtime. Never replace global io functions.
local ffi = require('ffi')
local windows = ffi.os == 'Windows'
if windows then
ffi.cdef[[
void* __stdcall CreateMutexA(void*,int,const char*);
unsigned long __stdcall WaitForSingleObject(void*,unsigned long);
int __stdcall ReleaseMutex(void*);
int __stdcall CloseHandle(void*);
int __stdcall MoveFileExA(const char*,const char*,unsigned long);
unsigned long __stdcall GetCurrentProcessId(void);
void __stdcall Sleep(unsigned long);
]]
else
ffi.cdef[[int open(const char*,int,...); int flock(int,int); int close(int);
int usleep(unsigned int); int getpid(void);]]
end
local C = ffi.C
local pid = tonumber(windows and C.GetCurrentProcessId() or C.getpid())
local G = {}
local function wait(i)
local ms = 14 * 2^(i-1) + (pid * 17 + i * 7) % 29
if windows then C.Sleep(ms) else C.usleep(ms * 1000) end
end
local function locked(fn,path)
local release
if windows then
local h = C.CreateMutexA(nil,0,'Local\\CommandLogicAshitaXmlV1')
if h == nil then return nil,'Cannot create XML lock' end
local r = C.WaitForSingleObject(h,4000)
if r ~= 0 and r ~= 128 then C.CloseHandle(h) return nil,'XML lock busy' end
release = function() C.ReleaseMutex(h) C.CloseHandle(h) end
else
local key=0
for i=1,#path do key=(key*31+path:byte(i))%2147483647 end
local fd = C.open('/tmp/commandlogic-ashita-xml-'..key..'.lock',66,ffi.new('int',384))
if fd < 0 then return nil,'Cannot open XML lock' end
if C.flock(fd,2) ~= 0 then C.close(fd) return nil,'XML lock busy' end
release = function() C.close(fd) end
end
local ok,a,b,c = pcall(fn)
release()
if not ok then return nil,a end
return a,b,c
end
local function text_ok(s)
if s:find(']]>',1,true) then return false end
local rest = s:gsub('&(#?[%w]+);',function(k)
if k=='lt' or k=='gt' or k=='amp' or k=='apos' or k=='quot' then return '' end
local n = tonumber(k:match('^#(%d+)$') or '',10) or tonumber(k:match('^#x(%x+)$') or '',16)
if n and (n==9 or n==10 or n==13 or n>=32 and n<=0x10ffff and
(n<0xd800 or n>0xdfff) and n~=65534 and n~=65535) then return '' end
end)
return not rest:find('&',1,true)
end
-- Settings use one root. Do not interpret DTDs or resolve external entities.
function G.valid(s,check)
if type(s)~='string' or s:find('[%z\1-\8\11\12\14-\31]') then return false end
s=s:gsub('^\239\187\191','')
local stack,root,i,section={},false,1,false
while i<=#s do
local a=s:find('<',i,true) or #s+1
local t=s:sub(i,a-1)
if (#stack<=1 and t:find('%S')) or not text_ok(t) then return false end
if a>#s then break end
if s:sub(a,a+3)=='<!--' then
local b=s:find('--',a+4,true)
if not b or s:sub(b+2,b+2)~='>' then return false end
i=b+3
elseif s:sub(a,a+8)=='<![CDATA[' then
local b=s:find(']]>',a+9,true)
if not b or #stack==0 then return false end
i=b+3
elseif s:sub(a,a+1)=='<?' then
local b=s:find('?>',a+2,true)
if not b then return false end
local h=s:sub(a+2,b-1)
if not h:match('^[%a_]') then return false end
if h:lower():match('^xml%f[%W]') and (a~=1 or not h:match([[^xml%s+version%s*=%s*(['"])1%.[01]%1]])) then return false end
i=b+2
else
local _,b,closing,name=s:find('^<(/?)([%a_][%w_.:-]*)',a)
if not b then return false end
local j=b+1
local attrs={}
while true do
local _,e=s:find('^%s*',j)
if s:sub(e+1,e+1)=='>' or s:sub(e+1,e+2)=='/>' then j=e+1 break end
local _,f,k,q=s:find([[^%s+([%a_][%w_.:-]*)%s*=%s*(['"])]],j)
if closing=='/' or not f or attrs[k] then return false end
attrs[k]=true
local stop=s:find(q,f+1,true)
if not stop then return false end
local value=s:sub(f+1,stop-1)
if value:find('<',1,true) or not text_ok(value) then return false end
j=stop+1
end
local empty=s:sub(j,j)=='/'
if closing=='/' then
if empty or stack[#stack]~=name then return false end
stack[#stack]=nil
else
if #stack==0 then
if root or name~='settings' then return false end
root=true
end
if #stack==1 then section=true end
if not empty then stack[#stack+1]=name end
end
i=j+(empty and 2 or 1)
end
end
if not root or not section or #stack>0 then return false end
if check then local ok,r=pcall(check,s) return ok and not not r end
return true
end
local function raw(path)
local f,err,code=io.open(path,'rb')
if not f then return nil,err,code end
local length=f:seek('end')
if not length or not f:seek('set',0) then f:close() return nil,'Cannot size '..path end
local s,msg=f:read('*a')
local ok,why=f:close()
if not ok or not s then return nil,msg or why or 'Read failed' end
if #s~=length then return nil,'Short read: '..path end
return s
end
local function inspect(path,check)
for i=1,5 do
local s,err,code=raw(path)
if code==2 then
-- A disappearing file can be a replacement in progress.
if i==1 and not path:match('%.backup$') then
wait(1)
s,err,code=raw(path)
end
if code==2 then return nil,false end
end
if s and G.valid(s,check) then return s,true end
if i==5 then
if not s then error(err or 'Settings unavailable') end
return s,false
end
wait(i)
end
end
local seq=0
local function unique(path)
seq=seq+1
return path..'.'..os.time()..'.'..pid..'.'..seq..'.'..tostring({}):gsub('%W','')
end
local function install(path,s)
local tmp=unique(path)..'.tmp'
local f=assert(io.open(tmp,'wb'))
local wrote,why=f:write(s)
local closed,why2=f:close()
if not wrote or not closed or raw(tmp)~=s then
os.remove(tmp) error(why or why2 or 'Staged XML verification failed')
end
for i=1,5 do
if windows then
if C.MoveFileExA(tmp,path,9)~=0 then return true end
elseif os.rename(tmp,path) then return true end
if i<5 then wait(i) end
end
os.remove(tmp) error('Cannot replace '..path)
end
local function preserve(path,s)
if s and #s>0 then install(unique(path..'.corrupt'),s) end
end
function G.read(path,seed,check)
return locked(function()
local old,good=inspect(path,check)
local bak=path..'.backup'
local saved,usable=inspect(bak,check)
if good then
if not usable then preserve(bak,saved) install(bak,old) end
return old
end
local data
if usable then data=saved end
if not data and seed then data=type(seed)=='function' and seed() or seed end
if not data then return nil,'No valid XML',2 end
assert(G.valid(data,check),'Invalid XML defaults for '..path)
preserve(path,old)
if not usable then preserve(bak,saved) install(bak,data) end
install(path,data)
return data
end,path)
end
function G.write(path,s,expected,check)
if not G.valid(s,check) then return nil,'Rejected invalid XML for '..path end
return locked(function()
local primary=path:match('^(.-%.xml)%.backup$')
if primary then
local current,good=inspect(primary,check)
if not good or current~=s then return nil,'Backup source changed or invalid' end
local old,valid=inspect(path,check)
if not valid then preserve(path,old) end
if old~=s then install(path,s) end
return true
end
local old,good=inspect(path,check)
if expected and old~=expected and s~=old then return nil,'Settings changed on another client' end
local bak=path..'.backup'
local saved,usable=inspect(bak,check)
if not good then
preserve(path,old)
if usable and s~=saved then install(path,saved) return nil,'Backup restored. Reload before saving.' end
end
if not usable then preserve(bak,saved) end
local previous=good and old or s
if saved~=previous then install(bak,previous) end
if old~=s then install(path,s) end
return true
end,path)
end
function G.defaults(values)
local out={'<settings>','    <global>'}
local function emit(tbl,indent)
local keys={}
for k in pairs(tbl) do
if type(k)=='string' and k:match('^[%a_][%w_.-]*$') and type(tbl[k])~='function' then keys[#keys+1]=k end
end
table.sort(keys)
for _,k in ipairs(keys) do
local v=tbl[k]
local start=indent..'<'..k..'>'
local finish='</'..k..'>'
if type(v)=='table' and next(v) then
out[#out+1]=start
emit(v,indent..'    ')
out[#out+1]=indent..finish
else
local t=type(v)=='table' and '' or tostring(v)
out[#out+1]=start..t:gsub('&','&amp;'):gsub('<','&lt;'):gsub('>','&gt;')..finish
end
end
end
emit(values,'        ')
return table.concat(out,'\n')..'\n    </global>\n</settings>'
end
local dir=addon.path:gsub('[/\\]+$','')..'/data/'
if not ashita.fs.exists(dir) then (ashita.fs.create_dir or ashita.fs.create_directory)(dir) end
local path=dir..'help-panel.xml'
local base={font='Arial',size=9,x=256,y=140,width=700,height=320,help_opacity=50}
local function valid(xml) return xml:match('<global%s*>.-</global>') end
local function sync(changes)
for i=1,4 do
local original=assert(G.read(path,function() return G.defaults(base) end,valid))
local values={}
local updated=original:gsub('(<global%s*>)(.-)(</global>)',function(open,body,close)
for k,default in pairs(base) do
local pattern='<'..k..'>(.-)</'..k..'>'
local old=body:match(pattern)
local value=changes and changes[k]
if value==nil then value=k=='font' and old or tonumber(old) end
if value==nil or value=='' then value=default end
values[k]=value
if not old then body='\n        <'..k..'>'..value..'</'..k..'>'..body
elseif tostring(value)~=old then body=body:gsub(pattern,function() return '<'..k..'>'..value..'</'..k..'>' end,1) end
end
return open..body..close
end,1)
updated=updated:gsub('%s+$','')
if updated==original then return values end
local ok,why=G.write(path,updated,original,valid)
if ok then return values end
if why~='Settings changed on another client' then error(why) end
end
error('Help settings changed repeatedly')
end
local M={}
function M.load()
local p,o=M.read()
p.opacity=o
return p
end
function M.read()
local ok,v=pcall(sync)
if not ok then print(tostring(v)) v=base end
return {x=v.x,y=v.y,width=v.width,height=v.height},v.help_opacity
end
function M.opacity() local _,o=M.read() return o end
function M.save(pos,opacity)
local t={help_opacity=opacity}
if pos then t.x,t.y,t.width,t.height=pos.x,pos.y,pos.width,pos.height end
local ok,err=pcall(sync,t)
if not ok then print(tostring(err)) end
return ok
end
return M
end)()

local settings_api = require('settings')
local chat = require('chat')
local struct = require('struct')
local ffi = require('ffi')
local bit = require('bit')
local game = require('game')
local wire = require('wire')
local ipc = require('ipc')
local clock = ipc.clock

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
send_all_delay = 0.237,                 -- delay (seconds) between each character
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
send_all_display = false,
chat_log_use = 'log',                   -- log messages to 'log', 'console', or 'none'. If debug is on, it will always log to the chat log
understood = false,
favorites = {},
shortcuts = {},
hp_legacy_defaults = true,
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

local function apply_settings(current)
settings = current
local changed = false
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
apply_settings(settings)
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

settings_api.register('settings', 'superwarp_character_settings', function(updated)
apply_settings(updated)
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

--------------------------------------------------------------------------------
-- Help panel
--------------------------------------------------------------------------------

local showHelp = (function()
local imgui=require('imgui')
local help_commands={
{'/sw','Choose a warp based on the nearby NPC'},
{'/sw (destination)','Use the nearest warp system, for example /sw rab'},
{'/sw p | /sw a','Use the nearby warp for your party or all local characters'},
{'/hp party (zone) [number]','Put party or p before a destination for party members'},
{'/hp all (zone) [number]','Use all, a or @all for all local characters'},
{'/sw cancel [all/party]','Cancel a pending warp'},
{'/sw reset [all/party]','Clear a menu lock'},
{'/sw display','Toggle the group warp display'},
{'/sw missing','List missing destinations where supported'},
{'/sw hpdefaults','Switch between the original and new home point defaults'},
{'/sw chest [tower]','Show the next Limbus chest or record the specified tower'},
{'/sw sync','Share your Limbus chest order with other local characters'},
{'/sw debug','Toggle debug logging'},
{'/sw understood','Hide startup messages'},
{'/ab | /aa','Abyssea'},
{'/ab conflux number','warp to a designated conflux in your current abyssea zone'},
{'/ab enter','enter the abyssea zone corresponding to the entrance zone'},
{'/ab exit','exit the abyssea zone'},
{'/ca | /cn','Campaign'},
{'/ca zone name','warp to a designated [S] zone via a Campaign Arbiter in a [S] city'},
{'/ca return','return to your [S] home nation. via any [S] 2 initial field NPC i.e. Amaliya, C.A'},
{'/ca port','teleport to the other side of [S] Cavernous Maws'},
{'/ew | /ea','Escha'},
{'/ew portal number','warp to a designated portal in your current escha zone'},
{'/ew enter','enter the eschan zone corresponding to the entrance zone'},
{'/ew domain','get Elvorseal if needed and warp to the domain invasion arena'},
{'/ew domain return','return Elvorseal'},
{'/ew exit','leave escha'},
{'/mg','Mog Garden'},
{'/mg zone','Enter Mog Garden from Eastern/Western Adoulin or Mog Dinghy in a Port zone or exit Mog Garden from Mog Dinghy'},
{'/hp | /ho','Homepoints'},
{'/hp zone name [homepoint_number]','warp to a designated homepoint'},
{'/hp set','set the closest homepoint as your return homepoint'},
{'/in | /inc','Incursion'},
{'/in [boss name]','warp to a designated boss chamber, i.e. /in ymmr'},
{'/li | /te | /ap','Limbus'},
{'/li (tower and floor)','warp to a designated tower and floor in limbus. '},
{'/li next','warp to the first uncompleted floor in sequence, if this is in another tower, will warp to the entrance'},
{'/li random','Prioritize floors with missing data, then complete the current tower'},
{'/li port','Advance one floor or return to the entrance from the last floor'},
{'/li back','Return to the previous floor or the tower entrance'},
{'/li enter','enter apollyon. '},
{'/li exit','exit apollyon'},
{'/od | /ody','Odyssey'},
{'/od (1-3)','warp between translocators in odyssey'},
{'/od port','warp to the other side of Veridical Confluxes'},
{'/od exit','Exit Odyssey'},
{'/po | /ps','Portals'},
{'/po staging point','warp to a designated staging point'},
{'/po return','Return to Whitegate from the staging point'},
{'/po assault','Head to your current assault tag location'},
{'/pwp | /pw','Proto-Waypoints'},
{'/pwp zone name','warp to a designated geomagnetic fount'},
{'/so | /se','Sortie'},
{'/so (s/a/b/c/d or 0-4)','warp to a designated Device in Sortie. (Use only with devices)'},
{'/so port','warp to the other side of any bitzer or gadget. '},
{'/so normal','set Aminon difficulty to normal and warp into his chamber. '},
{'/so hard','set Aminon difficulty to hard and warp into his chamber. '},
{'/so repop','Rematerialize monsters at a device or downstairs bitzer. '},
{'/spd','Spacial Displacements'},
{'/spd enter','Enter Monarch Linn from #B01'},
{'/sg | /sur','Survival Guides'},
{'/sg zone name','warp to a designated survival guide'},
{'/un | /uy','Unity'},
{'/un zone name','warp to a designated unity zone'},
{'/vw | /vo','Voidwatch'},
{'/vw zone name','warp to a designated voidwatch zone'},
{'/we | /woe','Walk Of Echoes'},
{'/woe enter','Enter battlefields inside Walk Of Echoes'},
{'/woe exit','Leave battlefields inside Walk Of Echoes'},
{'/woe zone','Zone into or out of the Walk Of Echoes zone (Blank Veridical Conflux)'},
{'/wp | /wa','Waypoints'},
{'/wp zone name [waypoint number]','warp to a designated waypoint'},
{'/sw help opacity (0-100)','Set the panel background opacity'},
}
local panel=HelpXML.load()
local help_open={false}
local restore_help_geometry,help_geometry_dirty,expanded_help_height=true,false,panel.height
local function save_help_geometry()
if help_geometry_dirty and HelpXML.save(panel) then help_geometry_dirty=false end
end
local function drawHelp()
if not help_open[1] then return end

local geometry = panel
if restore_help_geometry then
imgui.SetNextWindowPos({ geometry.x, geometry.y }, ImGuiCond_Always)
imgui.SetNextWindowSize({ geometry.width, geometry.height }, ImGuiCond_Always)
expanded_help_height = geometry.height
restore_help_geometry = false
end

imgui.PushStyleColor(ImGuiCol_WindowBg, { 24 / 255, 24 / 255, 24 / 255, (tonumber(panel.opacity) or 50) / 100 })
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
local expanded = imgui.Begin('Superwarp Commands###superwarp_help', help_open, ImGuiWindowFlags_NoSavedSettings)
local x, y = imgui.GetWindowPos()
local width, height = imgui.GetWindowSize()
if expanded then
expanded_help_height = height
imgui.Columns(2, 'superwarp_help_commands', true)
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


ashita.events.register('d3d_present','superwarp_help_draw',function()
if zoning and help_open[1] then
save_help_geometry()
help_open[1]=false
end
drawHelp()
end)
ashita.events.register('unload','superwarp_help_save',save_help_geometry)
return function(args)
if #args==0 then
save_help_geometry()
help_open[1]=not help_open[1]
if help_open[1] then panel=HelpXML.load() end
restore_help_geometry=true
return
end
local n=tonumber(args[2])
if #args~=2 or args[1]:lower()~='opacity' or not n or n<0 or n>100 or n~=math.floor(n) then
return say('Usage /sw help opacity (0-100)')
end
if HelpXML.save(nil,n) then
panel.opacity=n
say(('Help background opacity: %d%%'):format(n))
end
end
end)()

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
return showHelp(args)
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
-- Warp Confirm
local player = game.player()
if player and player.name == warp_sender then
confirm_msg = 'All warps finished.'
warp_listener(true, player.name)
elseif player and current_warp_id then
ipc.send('confirm '..current_warp_id..' '..player.name)
end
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
apply_settings(settings)
end)

ashita.events.register('unload', 'superwarp_unload', function(e)
if game.player() then reset(true) end
end)