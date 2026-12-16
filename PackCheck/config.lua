-- Strict, flat XML subset. Reject invalid settings before planning any moves.
return function(path)
local file=assert(io.open(path,'rb'))
local xml=file:read('*a')
file:close()
xml=xml:gsub('^\239\187\191',''):gsub('<!%-%-.-%-%->','')
local body=assert(xml:match('^%s*<packcheck>%s*<settings>(.-)</settings>%s*</packcheck>%s*$'),'Invalid PackCheck XML structure.')
local raw,c={},{}
for line in body:gmatch('[^\r\n]+') do
if line:find('%S') then
local k,v=line:match('^%s*<(%w+)>([^<>]*)</%1>%s*$')
assert(k and not raw[k],'Invalid or duplicate setting: '..line)
raw[k]=v:match('^%s*(.-)%s*$')
end
end
local function get(k)
local v=assert(raw[k],'Missing setting '..k)
raw[k]=nil
return v
end
for _,k in ipairs({'protectinventory','compactwardrobes','weaponpriority','validateaftergear','debug'}) do
local v=get(k):lower()
assert(v=='true' or v=='false','Expected true or false for '..k)
c[k]=v=='true'
end
local function number(k,min,max,int)
local v=tonumber(get(k))
assert(v and v>=min and v<=max and (not int or v%1==0),'Invalid '..k)
c[k]=v
end
number('interval',0.1,3)
number('timeout',4,60,true)
number('movelimit',0,2000,true)
number('reserveinventory',0,80,true)
local function list(k,allowed)
local v=get(k)
local a,seen={},{}
if v~='' then
for token in (v..','):gmatch('(.-),') do
local id=tonumber(token:match('^%s*(%d+)%s*$') or '')
assert(id and allowed(id) and not seen[id],'Invalid or duplicate ID in '..k)
seen[id]=true
a[#a+1]=id
end
end
return seen,a
end
local function wardrobe(b) return b==8 or (b>=10 and b<=16) end
local function storage(b) return b==1 or b==2 or (b>=4 and b<=7) or b==9 end
c.keep=list('keepitems',function(id) return id>0 and id<65535 end)
local disabled=list('forcedisablebags',function(b) return wardrobe(b) or storage(b) end)
c.bags={0}
local function append(k,allowed)
local _,ids=list(k,allowed)
for _,id in ipairs(ids) do
if not disabled[id] then table.insert(c.bags,id) end
end
end
append('equipbags',wardrobe)
c.ready=#c.bags
append('storagebags',storage)
assert(not next(raw),'Unknown setting '..tostring(next(raw)))
return c
end