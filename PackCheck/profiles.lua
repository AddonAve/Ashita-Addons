local base=addon.path:gsub('[/\\]+$','')..'/'
local jobs={}
for name in ('WAR MNK WHM BLM RDM THF PLD DRK BST BRD RNG SAM NIN DRG SMN BLU COR PUP DNC SCH GEO RUN'):gmatch('%S+') do jobs[#jobs+1]=name end
local function current()
    local mem=AshitaCore:GetMemoryManager()
    local party=mem:GetParty()
    local name,id=party:GetMemberName(0),party:GetMemberServerId(0)
    local job=jobs[tonumber(mem:GetPlayer():GetMainJob())]
    assert(job and name and name:match('^%a+$') and id and id>0,'Wait for character and job data.')
    return name,job,name..'_'..tostring(id)
end
local function source(name,job,folder)
    local root=base..'../../config/addons/luashitacast/'
    local paths={root..folder..'/',root..name..'/',root,base..'../luashitacast/config/'..folder..'/',base..'../luashitacast/config/'}
    for _,dir in ipairs(paths) do
        for _,file in ipairs({name..'_'..job..'.lua',job..'.lua'}) do
            local f=io.open(dir..file,'rb')
            if f then
                local s=f:read('*a')
                f:close()
                return s,dir..file
            end
        end
    end
    error('No '..name..'_'..job..'.lua or '..job..'.lua found under config/addons/luashitacast/'..folder..'/ or shared folders.')
end
-- Load only the installed data modules, in a private LuaJIT environment.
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

-- Tokenize data without running the profile or invoking its job callbacks.
local function tokens(s)
    local a,i={},1
    while i<=#s do
        local c=s:sub(i,i)
        local comment=s:sub(i,i+1)=='--'
        local start=comment and i+2 or i
        local eq=s:match('^%[(=*)%[',start)
        if eq then
            local left=start+2+#eq
            local right=assert(s:find(']'..eq..']',left,true),'Unclosed long string')
            if not comment then a[#a+1]={s:sub(left,right-1)} end
            i=right+2+#eq
        elseif comment then i=s:find('[\r\n]',i) or #s+1
        elseif c:match('%s') then i=i+1
        elseif c=="'" or c=='"' then
            local j=i+1
            while j<=#s and s:sub(j,j)~=c do
                j=j+(s:sub(j,j)=='\\' and 2 or 1)
            end
            assert(j<=#s,'Unclosed quote')
            a[#a+1]={(s:sub(i+1,j-1):gsub('\\(.)','%1'))}
            i=j+1
        else
            local word=s:match('^[%w_]+',i) or c
            a[#a+1]=word
            i=i+#word
        end
    end
    return a
end
local function parse(s)
    local t=tokens(s)
    local env={profile={}}
    local function path(i)
        local keys={t[i]}
        i=i+1
        while true do
            if t[i]=='.' and type(t[i+1])=='string' then
                keys[#keys+1]=t[i+1]
                i=i+2
            elseif t[i]=='[' and t[i+2]==']' and type(t[i+1])=='table' then
                keys[#keys+1]=t[i+1][1]
                i=i+3
            else return keys,i end
        end
    end
    -- Match LuAshitacast's Combine without running any profile code.
    local slots={}
    for slot in ('Main Sub Range Ammo Head Body Hands Legs Feet Neck Waist Ear1 Ear2 Ring1 Ring2 Back'):gmatch('%w+') do
        slots[slot:lower()]=slot
    end
    local function nativeCombine(i)
        return t[i]=='gFunc' and t[i+1]=='.' and t[i+2]=='Combine' and t[i+3]=='('
    end
    local function value(i,depth)
        assert(depth<80,'Nested sets too deep')
        local v=t[i]
        if type(v)=='table' then return v[1],i+1 end
        if v=='{' then
            local out,n={},1
            i=i+1
            while t[i]~='}' do
                local k
                if t[i]=='[' and t[i+2]==']' and t[i+3]=='=' then
                    local x=t[i+1]
                    k=type(x)=='table' and x[1] or tonumber(x)
                    assert(k,'Dynamic table key')
                    i=i+4
                elseif t[i+1]=='=' then k=t[i] i=i+2
                else k=n n=n+1 end
                out[k],i=value(i,depth+1)
                if t[i]==',' or t[i]==';' then i=i+1
                else assert(t[i]=='}','Unsupported set expression') end
            end
            return out,i+1
        end
        if v=='true' or v=='false' then return v=='true',i+1 end
        if tonumber(v) then return tonumber(v),i+1 end
        if nativeCombine(i) then
            local result={}
            i=i+4
            for arg=1,2 do
                local part
                part,i=value(i,depth+1)
                assert(type(part)=='table','Expected gear table in gFunc.Combine')
                for key,item in pairs(part) do
                    local slot=type(key)=='string' and slots[key:lower()]
                    if slot then result[slot]=item end
                end
                assert(t[i]==(arg==1 and ',' or ')'),'Expected two arguments in gFunc.Combine')
                i=i+1
            end
            return result,i
        end
        if (v=='combine' or v=='set_combine') and t[i+1]=='(' then
            local out={}
            i=i+2
            repeat
                local part
                part,i=value(i,depth+1)
                for k,x in pairs(part) do out[k]=x end
                if t[i]==')' then return out,i+1 end
                assert(t[i]==',','Invalid combine')
                i=i+1
            until false
        end
        local keys,j=path(i)
        local x=env
        for _,k in ipairs(keys) do x=assert(x[k],'Unresolved set reference '..tostring(k)) end
        assert(x and t[j]~='(','Dynamic set expression')
        return x,j
    end
    local i=1
    while i<=#t do
        local root=t[i]
        if type(root)=='string' and root:match('^[%a_]') and t[i-1]~='.' then
            local keys,j=path(i)
            local target=root=='sets' or (root=='profile' and keys[2]=='Sets')
            local lhs={keys}
            -- Resolve parallel set aliases against the same pre-assignment values.
            while target and t[j]==',' and (t[j+1]=='sets' or
                (t[j+1]=='profile' and t[j+2]=='.' and t[j+3]=='Sets')) do
                lhs[#lhs+1],j=path(j+1)
            end
            local helper=t[i-1]=='local' and (t[j+1]=='{' or nativeCombine(j+1)
                or t[j+1]=='sets' or t[j+1]=='combine' or t[j+1]=='set_combine')
            if t[j]=='=' and t[j+1]~='=' and (target or helper) then
                local values={}
                local ok,err=pcall(function()
                    j=j+1
                    for n=1,#lhs do
                        if n>1 then
                            assert(t[j]==',','Missing parallel set value')
                            j=j+1
                        end
                        values[n],j=value(j,0)
                    end
                end)
                if not ok and target then error('Cannot read this set safely. '..tostring(err)) end
                if ok then
                    for index,dest in ipairs(lhs) do
                        local obj=env
                        for n=1,#dest-1 do obj=assert(obj[dest[n]],'Missing parent set') end
                        obj[dest[#dest]]=values[index]
                    end
                    i=j-1
                end
            end
        end
        i=i+1
    end
    return assert(env.profile.Sets or env.sets,'No readable sets table.')
end
local decode
return {current=current,parse=parse,read=function()
    local s,file=source(current())
    local sets=parse(s)
    decode=decode or decoder()
    return sets,decode,file
end}
