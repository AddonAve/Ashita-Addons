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

addon.name = 'findall'
addon.version = '1.0.0'
addon.author = 'Zohno, ported by Addon Ave'

require('common')
local chat = require('chat')
local fonts = require('fonts')
local struct = _G.struct or require('struct')
local ffi = require('ffi')
local slips = require('slipbits')
local memory = AshitaCore:GetMemoryManager()
local resources = AshitaCore:GetResourceManager()
local path = addon.path:gsub('[/\\]+$', '') .. '/data/'
local function log(s)
print(chat.header(addon.name):append(chat.message(s)))
end
local function now() return tonumber(ashita.time.get_tick64()) end
local function identity()
local p = memory:GetParty()
local name = p:GetMemberName(0)
if p:GetMemberIsActive(0) == 1 and p:GetMemberServerId(0) > 0 and name and name:match('^%a+$') then
return name
end
end

local function read(file)
local f = io.open(path .. file, 'rb')
if not f then return end
local data = f:read('*a')
f:close()
return data
end

-- Replace complete files only. Windows rename cannot replace an existing target.
local windows = ffi.os == 'Windows'
if windows then
ffi.cdef[[
int __stdcall MoveFileExA(const char*, const char*, unsigned long);
unsigned long __stdcall GetCurrentProcessId(void);
]]
end
if not windows then ffi.cdef'int getpid(void);' end
local suffix = '.' .. tostring(windows and tonumber(ffi.C.GetCurrentProcessId()) or ffi.C.getpid()) .. '.tmp'
local function save(file, data)
local dest = path .. file
local tmp = dest .. suffix
local f = io.open(tmp, 'wb')
if not f then return false end
local ok = f:write(data)
if f:close() and ok then
if windows then
if ffi.C.MoveFileExA(tmp, dest, 1) ~= 0 then return true end
elseif os.rename(tmp, dest) then return true end
end
os.remove(tmp)
return false
end

local bags = {[0]='inventory','safe','storage','temporary','locker','satchel','sack','case',
'wardrobe','safe2','wardrobe2','wardrobe3','wardrobe4','wardrobe5','wardrobe6','wardrobe7','wardrobe8','recycle'}
local order = {'temporary','inventory','wardrobe','wardrobe2','wardrobe3','wardrobe4','wardrobe5',
'wardrobe6','wardrobe7','wardrobe8','safe','safe2','storage','locker','satchel','sack','case','recycle'}
local known = {}
for _,b in pairs(bags) do known[b] = true end
for _,s in pairs(slips) do s.label = ('slip %02d'):format(s.number) end
for i=1,33 do order[#order+1] = ('slip %02d'):format(i) end
order[#order+1] = 'key items'

local names, keys = {}, {}
local function lookup(id, key)
local cache = key and keys or names
if cache[id] == nil then
local short, long
if key then
short = resources:GetString('keyitems.names', id)
else
local r = resources:GetItemById(id)
if r then short, long = r.Name[1], r.LogNameSingular[1] end
end
cache[id] = short and short ~= '' and {short, long or short} or false
end
return cache[id]
end

-- Retain the original XML hierarchy and only patch coordinates after dragging.
local function tag(xml, k)
return (xml or ''):match('<'..k..'>(.-)</'..k..'>')
end
local tracker, template, showkeys, profile, x, y, moved, lastCheck
local warnings = {}
local pending,checked,cursor
local function wildcard(q)
return '^'..q:gsub('([^%w*?])','%%%1'):gsub('%*','.*'):gsub('%?','.')..'$'
end
local function warn(s)
if not warnings[s] then log(s) warnings[s]=true end
end
-- Validate unowned items in small batches instead of stalling the render thread.
local function validate()
if not pending or not next(pending) then return end
for id=cursor,math.min(cursor+511,65535) do
local r=resources:GetItemById(id)
if r and r.Name[1] then
local a,b=r.Name[1]:lower(),(r.LogNameSingular[1] or ''):lower()
for q,pattern in pairs(pending) do
if a:find(pattern) or b:find(pattern) then pending[q]=nil end
end
end
end
cursor=cursor+512
if cursor>=65536 then
for q in pairs(pending) do warn('No items matching "'..q..'" found.') end
pending={}
end
end
local function configure(name)
pending,checked,cursor={},{},0
if tracker then tracker:destroy() tracker=nil end
profile, moved, warnings, lastCheck = name, nil, {}, -250
local xml = read('settings.xml') or ''
local global = tag(xml,'global') or ''
local personal = name and (tag(xml,name) or tag(xml,name:lower())) or ''
local function get(default,...)
local a,b = personal,global
for _,k in ipairs({...}) do
a,b = tag(a,k),tag(b,k)
end
local v = a or b
if not v then return default end
if type(default)=='number' then return tonumber(v) or default end
if type(default)=='boolean' then return v:lower():match('^%s*true%s*$') ~= nil end
return v
end
showkeys = get(true,'KeyItemDisplay')
template = personal:find('<Track%s*/>') and '' or get('','Track')
template = template:match('<!%[CDATA%[(.-)%]%]>') or template:gsub('%s+',' '):gsub('&lt;','<'):gsub('&gt;','>'):gsub('&quot;','"'):gsub('&apos;',"'"):gsub('&amp;','&')
if template=='' or not name then return end
local function opt(d,...) return get(d,'Tracker',...) end
local function color(d,...)
local p = {...}
local function channel(k,v)
p[#p+1]=k
local n = opt(v,unpack(p))
p[#p]=nil
return math.max(0,math.min(255,n))
end
return channel('alpha',255)*16777216+channel('red',d)*65536+channel('green',d)*256+channel('blue',d)
end
x,y=opt(0,'pos','x'),opt(0,'pos','y')
local anchor=(opt(false,'flags','right') and 1 or 0)+(opt(false,'flags','bottom') and 2 or 0)
tracker=fonts.new({
visible=false, position_x=x, position_y=y, anchor=anchor, anchor_parent=anchor,
locked=not opt(true,'flags','draggable'), bold=opt(false,'flags','bold'), italic=opt(false,'flags','italic'),
font_family=opt('Arial','text','font'), font_height=opt(12,'text','size'), padding=opt(0,'padding'),
color=color(255,'text'), color_outline=opt(0,'text','stroke','width')>0 and color(0,'text','stroke') or 0,
background={visible=opt(true,'bg','visible'), color=color(0,'bg')}
})
end
local function position(t,force)
if not tracker then return end
if tracker.position_x~=x or tracker.position_y~=y then
x,y,moved=tracker.position_x,tracker.position_y,t
end
if not moved or (not force and t-moved<500) then return end
local xml=read('settings.xml')
if not xml then return end
local scope=tag(xml,profile) and profile or profile:lower()
if not tag(tag(xml,scope),'Tracker') then scope='global' end
local function patch(body)
local pos='<pos><x>'..x..'</x><y>'..y..'</y></pos>'
if tag(body,'pos') then
return (body:gsub('<pos>.-</pos>',function(old)
for k,v in pairs({x=x,y=y}) do
local field='<'..k..'>'..v..'</'..k..'>'
if tag(old,k) then old=old:gsub('<'..k..'>.-</'..k..'>',field,1)
else old=old:gsub('</pos>',field..'</pos>',1) end
end
return old
end,1))
end
return (body:gsub('</Tracker>',pos..'</Tracker>',1))
end
local changed=xml:gsub('<'..scope..'>.-</'..scope..'>',function(body)
return (body:gsub('<Tracker>.-</Tracker>',patch,1))
end,1)
if changed==xml or save('settings.xml',changed) then moved=nil else warn('Unable to save tracker position.') end
end

local function scan(full)
local inv=memory:GetInventory()
local data,space={},{}
if full then
for _,s in pairs(slips) do data[s.label]={} end
local gil=inv:GetContainerItem(0,0)
data.gil=gil and gil.Count or 0
end
for b=0,#bags do
local items,used={},0
local max=math.min(80,math.max(0,inv:GetContainerCountMax(b)))
if b==0 and max==0 then return end
for slot=1,80 do
local item=inv:GetContainerItem(b,slot)
if item and item.Id>0 and item.Id<65535 and item.Count>0 then
used=used+1
local id=item.Id
items[id]=(items[id] or 0)+item.Count
local s=full and slips[id]
if s and b~=3 and b~=17 then
local extra=item.Extra or ''
for i,v in ipairs(s.items) do
local byte=extra:byte(math.floor((i-1)/8)+1) or 0
if math.floor(byte/2^((i-1)%8))%2==1 and v>0 then data[s.label][v]=1 end
end
end
end
end
data[bags[b]]=items
space[bags[b]]={['$usedspace']=used,['$maxspace']=max,['$freespace']=max-used}
end
if full then
local player=memory:GetPlayer()
local ki={}
for id=0,4095 do if player:HasKeyItem(id) then ki[id]=1 end end
data['key items']=ki
end
return data,space
end

local function render(t)
if not tracker or t-lastCheck<250 then return end
lastCheck=t
local data,space=scan(false)
if not data then tracker.visible=false return end
tracker.text=template:gsub('%${(.-)}',function(token)
local spec,fmt=token:match('^(.-)||(.+)$')
local bag,q=(spec or token):lower():match('^(.-):(.+)$')
if not bag then return '?' end
bag=bag:gsub(' ','')
if bag~='all' and not known[bag] then warn('Unknown bag: '..bag) return '?' end
local pattern=wildcard(q)
local count=0
for b,items in pairs(data) do
if bag=='all' or bag==b then
if space[b][q] then count=count+space[b][q]
else
for id,n in pairs(items) do
local r=lookup(id,false)
if r and (r[1]:lower():find(pattern) or r[2]:lower():find(pattern)) then count=count+n end
end
end
end
end
if q:sub(1,1)~='$' and not checked[q] then
checked[q]=true
if count==0 then pending[q]=pattern end
end
if fmt and fmt:match('^%%[-+ 0]*%d?%d?[diu]$') then return fmt:format(count) end
return tostring(count)
end)
tracker.visible=true
position(t,false)
end

-- Character files are data. Never execute a Lua file from a shared directory.
local function decode(raw)
if not raw or not raw:match('^%s*return%s*{') or not raw:match('}%s*$') then return end
local result,current,closed={}
for line in raw:gmatch('[^\r\n]+') do
local key,val=line:match('^%s*%["([^"]+)"%]%s*=%s*(%d+),%s*$')
local bag=line:match('^%s*%["([%a%d ]+)"%]%s*=%s*{%s*$')
if closed then return
elseif bag and not current then
current={}
result[bag]=current
elseif key=='gil' and not current then result.gil=tonumber(val)
elseif current and key and tonumber(key) then current[tonumber(key)]=tonumber(val)
elseif current and line:match('^%s*},%s*$') then current=nil
elseif not current and line:match('^%s*}%s*$') then closed=true
elseif not line:match('^%s*return%s*{%s*$') and not line:match('^%s*$') then return end
end
if closed and result.inventory then return result end
end
local function encode(data)
local out={'return {','["gil"] = '..data.gil..','}
for _,b in ipairs(order) do
out[#out+1]='["'..b..'"] = {'
for id,n in pairs(data[b]) do out[#out+1]=('  ["%d"] = %d,'):format(id,n) end
out[#out+1]='  },'
end
return table.concat(out,'\n')..'\n}\n'
end

local ready,deadline,localData
local requests,jobs={},{}
local function update()
if not ready or not profile or identity()~=profile then return end
local data=scan(true)
if not data then return end
localData=data
if not save(profile..'.lua',encode(data)) then warn('Unable to save inventory for '..profile..'.') end
return true
end

local function highlight(s,q)
if q=='' then return s end
local lower,out,pos=s:lower(),{},1
while true do
local a,b=lower:find(q,pos,true)
if not a then break end
out[#out+1]=s:sub(pos,a-1)..chat.color2(2,s:sub(a,b))
pos=b+1
end
return table.concat(out)..s:sub(pos)
end
local function search(args,me,snapshot)
local include,exclude,query={},{},{}
while args[1] and args[1]:match('^[:!]%a+$') do
local token=table.remove(args,1)
local set=token:sub(1,1)==':' and include or exclude
set[token:sub(2):lower()]=true
query[#query+1]=token
end
local last=args[#args] or ''
local export=last:match('^%-%-export=(.+)$') or last:match('^%-e(.+)$')
if export then
table.remove(args)
export=export:gsub('%.csv$','')..'.csv'
if export:find('[\\/:*?"<>|%c]') then
log('The filename cannot contain any of the following characters: \\ / : * ? " < > |')
export=nil
end
end
local term=table.concat(args,' ')
if term=='' and not next(include) then return end
if term~='' then query[#query+1]=term end
local q=term:lower()
local files={}
for _,entry in pairs(ashita.fs.get_directory(path,'.*[.]lua',false) or {}) do
local n=entry:match('(%a+)%.lua$')
if n and n~=me then files[#files+1]=n end
end
table.sort(files)
table.insert(files,1,me)
local csv={'"char";"storage";"item";"quantity"'}
local total,found=0,false
log('Searching: '..table.concat(query,' '))
for _,n in ipairs(files) do
if (not next(include) or include[n:lower()]) and not exclude[n:lower()] then
local data=n==me and snapshot or decode(read(n..'.lua'))
if not data then log('Unable to retrieve updated item storage for '..n..'.') end
for _,b in ipairs(order) do
local key=b=='key items'
if data and data[b] and (not key or showkeys) then
local lines={}
for id,count in pairs(data[b]) do
local r=lookup(id,key)
if r then
local short=r[1]:lower():find(q,1,true)
if short or r[2]:lower():find(q,1,true) then
	found=true
	total=total+count
	local item=highlight(r[1],q)
	if not short then item=item..' ['..highlight(r[2],q)..']' end
	lines[#lines+1]=chat.color2(3,n..'/'..b..':')..' '..item..
		(count>1 and ' '..chat.color2(3,'('..count..')') or '')
	if export then
		csv[#csv+1]=('"%s";"%s";"%s";"%d"'):format(n,b,r[1]:gsub('"','""'),count)
	end
end
end
end
table.sort(lines)
for i,line in ipairs(lines) do
log(line)
if i%10==0 then coroutine.yield() end
end
end
end
coroutine.yield()
end
end
if total>0 and q~='' then log('Total: '..total) end
if export then
if save(export,table.concat(csv,'\n')..'\n') then log('The results have been saved to "'..export..'"')
else log('The file "'..export..'" cannot be created.') end
end
if not found then
local filter=next(include) or next(exclude)
log('You have no items'..(q~='' and " that match '"..term.."'" or '')..
(filter and ' on the specified characters' or '')..'.')
end
end

-- A shared refresh generation coalesces simultaneous requests. It never contains commands to execute.
local marker='findall.refresh'
local seen,serial,nextPoll=nil,0,0
local imgui = require('imgui')
local open = {false}
local geometry = {x=256,y=140,width=700,height=320}
local helpOpacity = 50
local restore_help_geometry, help_geometry_dirty, expanded_help_height
local rows = {
{'/findall', 'Refresh inventories for all characters'},
{'/findall <item>', 'Search all saved characters for an item'},
{'/find <item>', 'Search the current character'},
{'/findall :<name>', 'List all items on a character'},
{'/findall :<name> <item>', 'Search one character for an item'},
{'/findall :<name1> :<name2> <item> ', 'Search multiple characters for an item'},
{'/findall !<name> <item>', 'Exclude a character from the search'},
{'/findall <item> -e<filename>', 'Save search results as a CSV file in the data folder'},
{'/findall <item> --export=<filename>', 'Save the same CSV file using the long form of the export option'},
{'/findall help opacity <0-100>', 'Set the help panel background opacity'},
}

local function loadHelp()
local data=read('help.ini') or ''
for k,v in data:gmatch('(%a+)=([%-%.%d]+)') do
local n=tonumber(v)
if n and k=='opacity' and n>=0 and n<=100 then helpOpacity=n
elseif n and geometry[k] and ((k=='x' or k=='y') or n>0) then geometry[k]=n end
end
end
local function save_help_geometry()
if not help_geometry_dirty then return end
help_geometry_dirty=false
local lines={'opacity='..helpOpacity}
for _,k in ipairs({'x','y','width','height'}) do lines[#lines+1]=k..'='..geometry[k] end
if not save('help.ini',table.concat(lines,'\n')..'\n') then log('Unable to save help settings.') end
end
local function closeHelp()
save_help_geometry()
open[1]=false
end
local function toggleHelp(value)
if not open[1] then loadHelp() end
if value then
local n=tonumber(value)
if not n or n<0 or n>100 or n~=math.floor(n) then return end
helpOpacity=n
help_geometry_dirty=true
save_help_geometry()
log(('Help background opacity: %d%%'):format(n))
return
end
save_help_geometry()
open[1]=not open[1]
restore_help_geometry=open[1]
end

local function renderHelp()
if not open[1] then return end

if restore_help_geometry then
imgui.SetNextWindowPos({ geometry.x, geometry.y }, ImGuiCond_Always)
imgui.SetNextWindowSize({ geometry.width, geometry.height }, ImGuiCond_Always)
expanded_help_height = geometry.height
restore_help_geometry = false
end

imgui.PushStyleColor(ImGuiCol_WindowBg, { 24 / 255, 24 / 255, 24 / 255, helpOpacity / 100 })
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
local expanded = imgui.Begin('FindAll Commands###findall_help', open, ImGuiWindowFlags_NoSavedSettings)
local x, y = imgui.GetWindowPos()
local width, height = imgui.GetWindowSize()
if expanded then
expanded_help_height = height
imgui.Columns(2, 'findall_help_commands', true)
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
end

local function reset()
closeHelp()
position(now(),true)
requests,jobs,deadline,localData,ready={},{},nil,nil,false
seen=read(marker)
configure(nil)
end
local function start(name)
configure(name)
seen=read(marker)
ready=true
end
ashita.events.register('load','findall_load',function(e)
local name=identity()
if name then start(name) update() end
end)
ashita.events.register('unload','findall_unload',function(e)
if ready and deadline then update() end
reset()
end)
ashita.events.register('packet_in','findall_packet',function(e)
if e.id==0x00A or e.id==0x00B then
reset()
return
end
if not e.data or #e.data<4 then return end
if not ready and deadline and identity() then start(identity()) end
local seq=struct.unpack('<H',e.data,3)
if e.id==0x01D and not ready then
local name=identity()
if name then start(name) end
deadline=(seq+22)%65536
elseif ready and e.id>=0x01E and e.id<=0x020 then
deadline=(seq+22)%65536
elseif ready and deadline and (seq-deadline)%65536<32768 then
if update() then deadline=nil end
end
end)
ashita.events.register('command','findall_command',function(e)
if e.blocked then return end
-- Route panel commands before tokenizing the inventory search.
local raw=e.command:lower():match('^%s*//?findall%s+(.+)$')
if raw then
local text=raw:match('^(.-)%s*$')
local opacity=text:match('^help%s+opacity%s+(%S+)$')
if text=='help' or opacity then
e.blocked=true
if identity() then toggleHelp(opacity) else log('You have to be logged in to use this addon.') end
return
end
end
local args=e.command:args()
local cmd=(args[1] or ''):lower()
if cmd~='/findall' and cmd~='/find' then return end
e.blocked=true
if cmd=='/findall' and args[2] and args[2]:lower()=='help' and
(#args==2 or (#args==4 and args[3]:lower()=='opacity')) then
if identity() then toggleHelp(args[4]) else log('You have to be logged in to use this addon.') end
return
end
if not identity() then log('You have to be logged in to use this addon.') return end
if not ready or identity()~=profile then log('findall has not detected a fully loaded inventory yet.') return end
table.remove(args,1)
if cmd=='/find' then table.insert(args,1,':'..profile) end
local t=now()
-- Publish before signalling so concurrent senders can see one another
-- even if another sender supersedes the marker in the same frame.
if not update() then log('findall has not detected a fully loaded inventory yet.') return end
serial=serial+1
seen=('findall update %d %s %d'):format(t,profile,serial)
if not save(marker,seen) then warn('Unable to request a shared inventory update.') end
requests[#requests+1]={due=t+50,args=args}
end)
ashita.events.register('d3d_present','findall_present',function(e)
local t=now()
if not ready and deadline and identity() then start(identity()) end
if not ready then
if open[1] and not identity() then closeHelp() else renderHelp() end
return
end
if identity()~=profile then reset() return end
renderHelp()
local refresh=false
if t>=nextPoll then
nextPoll=t+15
local msg=read(marker)
if msg and msg~=seen then
seen=msg
local stamp,sender=msg:match('^findall update (%d+) (%a+) %d+$')
if stamp and sender~=profile and t-tonumber(stamp)>=0 and t-tonumber(stamp)<=1000 then refresh=true end
end
end
if refresh then update() end
if requests[1] and requests[1].due<=t then
local ok=localData~=nil
while requests[1] and requests[1].due<=t do
local req=table.remove(requests,1)
if ok then
local me,snapshot=profile,localData
jobs[#jobs+1]=coroutine.create(function() search(req.args,me,snapshot) end)
else log('findall has not detected a fully loaded inventory yet.') end
end
end
if jobs[1] then
local ok,err=coroutine.resume(jobs[1])
if not ok then log(tostring(err)) end
if coroutine.status(jobs[1])=='dead' then table.remove(jobs,1) end
end
render(t)
validate()
end)
