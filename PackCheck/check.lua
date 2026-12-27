local slots={}
for key in ('main sub range ranged ammo head neck ear1 ear2 lear rear body hands ring1 ring2 lring rring back waist legs feet'):gmatch('%S+') do slots[key]=true end
local function key(s) return (s:lower():gsub('%s+','')) end
local function log(s) print(require('chat').header('PackCheck')..' '..s) end
local base=addon.path:gsub('[/\\]+$','')..'/'
local readconfig=dofile(base..'config.lua')
local cfg,bags
local function reload()
cfg=readconfig(base..'data/default.xml')
bags=cfg.bags
if cfg.debug then log('Active bags - '..table.concat(bags,', ')) end
end
local labels={[0]='Inventory','Safe','Storage','Temporary','Locker','Satchel','Sack','Case','Wardrobe 1','Safe 2'}
for i=10,16 do labels[i]='Wardrobe '..(i-8) end
local function collect(sets,only)
local list,seen,visited={},{},{}
local function walk(t)
if visited[t] then return end
visited[t]=true
for k,v in pairs(t) do
if (slots[tostring(k):lower()] or t==sets.Gear) and (type(v)=='string' or (type(v)=='table' and v.Name)) then
local item=type(v)=='string' and {Name=v} or v
local name=key(item.Name)
local stats={}
for _,a in pairs(item.Augment or {}) do stats[#stats+1]=key(a) end
table.sort(stats)
local display=item.Name
local detail={}
for _,a in ipairs(item.Augment or {}) do detail[#detail+1]=a end
for _,f in ipairs({'Path','Rank','Trial'}) do
if item['Aug'..f]~=nil then
local value=f..'='..tostring(item['Aug'..f])
detail[#detail+1]=value
stats[#stats+1]=key(value)
end
end
if #detail>0 then display=display..' ('..table.concat(detail,', ')..')' end
local id=name..'|'..table.concat(stats,'|')
if not seen[id] and name~='' and name~='empty' and name~='remove' and name~='displaced' and (not only or #stats>0) then
seen[id]=true
list[#list+1]={name=name,stats=stats,display=display}
end
elseif type(v)=='table' and not v.Name then walk(v) end
end
end
walk(sets)
table.sort(list,function(a,b) return a.display<b.display end)
return list
end
local function matches(entry,stats,decode)
if #stats==0 then return true end
if not entry.stats then
local a=assert(decode(entry.item))
local map={}
for _,x in pairs(a.Augs or {}) do
local s=key(assert(x.String))
map[s]=(map[s] or 0)+1
end
for _,f in ipairs({'Path','Rank','Trial'}) do
if a[f]~=nil then map[key(f..'='..tostring(a[f]))]=1 end
end
if not next(map) and a.Type~='Unaugmented' then error('Undecoded item') end
entry.stats=map
end
local used={}
for _,s in ipairs(stats) do
used[s]=(used[s] or 0)+1
if used[s]>(entry.stats[s] or 0) then return false end
end
return true
end
local function validate(sets,decode,only)
assert(type(decode)=='function','LuAshitacast GetAugment unavailable')
local list=collect(sets,only)
local inv=AshitaCore:GetMemoryManager():GetInventory()
local res=AshitaCore:GetResourceManager()
local index,skipped={},{}
local errors=0
for pos,b in ipairs(bags) do
local ok,n=pcall(function() return tonumber(inv:GetContainerCountMax(b)) end)
if not ok or not n or n<1 or n>80 then
skipped[#skipped+1]=labels[b]
else
for i=1,n do
local read=pcall(function()
local item=inv:GetContainerItem(b,i)
if not item or item.Id==0 or item.Id==65535 or item.Count==0 then return end
local r=assert(res:GetItemById(item.Id))
local name=key(r.Name[1])
index[name]=index[name] or {}
table.insert(index[name],{item=item,ready=pos<=cfg.ready,where=labels[b]..' slot '..i})
end)
if not read then errors=errors+1 end
end
end
end
if #skipped>0 then log('Not scanned - '..table.concat(skipped,', ')) end
if errors>0 then log('Unreadable slots - '..errors) end
if not next(index) then log('No inventory data. Wait for bags to load and retry.') return end
local ready,stored,unknown=0,0,0
for _,want in ipairs(list) do
local candidates=index[want.name]
local found,failed
for _,entry in ipairs(candidates or {}) do
local ok,yes=pcall(matches,entry,want.stats,decode)
if not ok then failed=true elseif yes then found=entry break end
end
if found then
if found.ready then ready=ready+1 else stored=stored+1 end
if only or not found.ready then log((found.ready and 'Ready - ' or 'Stored - ')..found.where..' - '..want.display) end
else
unknown=unknown+1
log((failed and 'Decode failed - ' or candidates and 'Different augments - ' or 'Not seen - ')..want.display)
end
end
log(('Checked %d unique requirements | Ready %d | Stored %d | Unconfirmed %d'):format(#list,ready,stored,unknown))
end

-- Plan from a snapshot. Recheck each source immediately before sending.
local active
local function inventory()
return AshitaCore:GetMemoryManager():GetInventory()
end
local function identity()
local p=AshitaCore:GetMemoryManager():GetParty()
local id,z=p:GetMemberServerId(0),p:GetMemberZone(0)
assert(id and id>0 and z and z>0,'Wait for zone data.')
return id..'/'..z
end
local function occupied(x)
return x and x.Id>0 and x.Id~=65535 and x.Count>0
end
local function fingerprint(x)
if not occupied(x) then return nil end
local extra=x.Extra
if type(extra)~='string' then
assert(type(extra)=='cdata','Item extra data unavailable.')
extra=require('ffi').string(extra,24)
end
return x.Id..'/'..x.Count..'/'..extra
end
local function movable(x)
return occupied(x) and x.Count==1 and tonumber(x.Flags)==0
end
local function capacity(inv,b)
local n=tonumber(inv:GetContainerCountMax(b)) or 0
return (n>0 and n<=80) and n or 0
end
-- Keep Mog Safe, Storage, Mog Locker and Mog Safe 2 visible to validation only.
local noFetch = {[1]=true, [2]=true, [4]=true, [9]=true}
local function plan(sets,decode,op)
local inv,res=inventory(),AshitaCore:GetResourceManager()
local job={zone=identity(),queue={},at=1,done=0,op=op}
local rows,free,byname={},{},{}
for pos,b in ipairs(bags) do
if not noFetch[b] and (op=='gear' or b==0 or b==5 or b==6 or b==7) then
free[b]=capacity(inv,b)
for i=1,free[b] do
local x=inv:GetContainerItem(b,i)
if occupied(x) then
free[b]=free[b]-1
local r=assert(res:GetItemById(x.Id),'Inventory loading. Retry.')
if tonumber(r.Slots)>0 then
local name=key(r.Name[1])
local row={item=x,b=b,i=i,pos=pos,name=r.Name[1],weapon=tonumber(r.Slots)%2==1}
rows[#rows+1]=row
byname[name]=byname[name] or {}
table.insert(byname[name],row)
end
end
end
end
end
assert(capacity(inv,0)>0,'Inventory unavailable.')
local function enqueue(row,dest)
row.dest=dest
row.fp=fingerprint(row.item)
job.queue[#job.queue+1]=row
end
if op=='gear' then
local remaining=free[0]-cfg.reserveinventory
for _,want in ipairs(collect(sets,false)) do
local chosen,failed
for _,row in ipairs(byname[want.name] or {}) do
local ok,match=pcall(matches,row,want.stats,decode)
if not ok then failed=true
elseif match and (row.pos<=cfg.ready or movable(row.item)) then chosen=row break end
end
if not chosen then
log((failed and 'Cannot decode - ' or 'Unavailable - ')..want.display)
elseif chosen.pos>cfg.ready and not chosen.dest then
if remaining>0 then
enqueue(chosen,0)
remaining=remaining-1
else log('Inventory full or reserved - '..want.display) end
end
end
else
local wanted={}
for _,entry in ipairs(collect(sets,false)) do wanted[entry.name]=true end
assert(next(wanted),'No profile gear found.')
local destinations={5,7,6}
if cfg.weaponpriority then
local ordered={}
for _,priority in ipairs({true,false}) do
for _,r in ipairs(rows) do
if r.weapon==priority then ordered[#ordered+1]=r end
end
end
rows=ordered
end
local outgoing,incoming={},{}
for _,row in ipairs(rows) do
    if movable(row.item) and not cfg.keep[row.item.Id] then
        if row.b==0 and not cfg.protectinventory and not wanted[key(row.name)] then
            outgoing[#outgoing+1]=row
        elseif row.b~=0 and wanted[key(row.name)] then
            incoming[#incoming+1]=row
        end
    end
end
-- Alternate transfers when a full bag needs a slot freed first.
local outIdx,inIdx=1,1
while true do
    local row=outgoing[outIdx]
    local dest
    if row then
        for _,b in ipairs(destinations) do
            if (free[b] or 0)>0 then dest=b break end
        end
    end
    if dest then
        outIdx=outIdx+1
    elseif incoming[inIdx] and free[0]>cfg.reserveinventory then
        row,dest=incoming[inIdx],0
        inIdx=inIdx+1
    else
        break
    end
    enqueue(row,dest)
    free[dest]=free[dest]-1
    free[row.b]=free[row.b]+1
end
local full,blocked=#outgoing-outIdx+1,#incoming-inIdx+1
if full>0 then log(full..' item(s) left in place. No available Satchel, Case or Sack space.') end
if blocked>0 then log(blocked..' item(s) need a free Inventory slot above reserve.') end
end
if cfg.movelimit>0 and #job.queue>cfg.movelimit then
log('Move limit reached. Run again for remaining items.')
while #job.queue>cfg.movelimit do table.remove(job.queue) end
end
if op=='gear' and cfg.validateaftergear then
job.after=function() validate(sets,decode,false) end
end
return job
end
local function issue(j,row,b,i,dest)
assert(not noFetch[b], 'Fetching from this bag is disabled.')
local inv=inventory()
local src=inv:GetContainerItem(b,i)
assert(movable(src) and fingerprint(src)==row.fp,'Source changed or locked. Run again.')
assert(b~=dest and (b==0 or dest==0),'Invalid move route.')
local empty={}
for slot=1,capacity(inv,dest) do
if not occupied(inv:GetContainerItem(dest,slot)) then empty[#empty+1]=slot end
end
assert(#empty>0,labels[dest]..' full or unavailable.')
j.wait={b=b,i=i,dest=dest,empty=empty,start=os.time()}
-- FFXI item move, count 1, destination auto-index.
if cfg.debug then log(row.name..' - '..labels[b]..' slot '..i..' to '..labels[dest]) end
local bytes={0x29,0x06,0,0,1,0,0,0,b,dest,i,0x52}
AshitaCore:GetPacketManager():AddOutgoingPacket(0x029,bytes)
end
local function step(j)
assert(identity()==j.zone,'Character or zone changed.')
local row=j.queue[j.at]
if not row then
active=nil
log(('Complete. %d item(s) moved.'):format(j.done))
if j.after then j.after() end
return
end
local w=j.wait
if not w then
issue(j,row,row.b,row.i,row.b==0 and row.dest or 0)
return
end
local inv=inventory()
if not occupied(inv:GetContainerItem(w.b,w.i)) then
local found
for _,slot in ipairs(w.empty) do
if fingerprint(inv:GetContainerItem(w.dest,slot))==row.fp then
assert(not found,'Multiple matching arrivals.')
found=slot
end
end
if found then
j.wait=nil
if w.dest~=row.dest then
row.b,row.i=0,found
else
j.at,j.done=j.at+1,j.done+1
end
return
end
end
assert(os.time()-w.start<cfg.timeout,'No confirmation for '..row.name..' from '..labels[w.b]..' to '..labels[w.dest]..'. Check bag access and inventory.')
end
local function tick()
if not active then return end
local now=os.clock()
if now<active.next then return end
active.next=now+cfg.interval
local ok,err=pcall(step,active)
if not ok then active=nil log('Stopped. '..tostring(err)) end
end
local function command(sets,decode,op)
if op=='stop' then
log(active and 'Stopped. An issued move may still finish.' or 'No moves pending.')
active=nil
elseif active then log('Busy. Use /packcheck stop first.')
elseif op=='validate' or op=='augments' then reload() validate(sets,decode,op=='augments')
elseif op=='gear' or op=='organize' then
reload()
local j=plan(sets,decode,op)
if #j.queue==0 then log('No eligible moves.') if j.after then j.after() end return end
j.next=0
active=j
log(('Queued %d item(s). Use /packcheck stop to cancel.'):format(#j.queue))
end
end
return {command=command,tick=tick,busy=function() return active~=nil end,collect=collect}