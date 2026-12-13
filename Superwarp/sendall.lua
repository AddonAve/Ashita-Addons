local chat = require('chat')
local imgui = require('imgui')
local bit = require('bit')
local game = require('game')
local ipc = require('ipc')
local clock = ipc.clock

local status_text
local status_flags = bit.bor(ImGuiWindowFlags_AlwaysAutoResize, ImGuiWindowFlags_NoFocusOnAppearing,
    ImGuiWindowFlags_NoNav, ImGuiWindowFlags_NoInputs, ImGuiWindowFlags_NoSavedSettings)

local function schedule(fn, delay, ...)
    local args, count = {...}, select('#', ...)
    ashita.tasks.once(tonumber(delay) or 0, function()
        fn(unpack(args, 1, count))
    end)
end

local chest_zones = {
    { name = 'temenos', towers = {'N4', 'W4', 'E4', 'C3'} },
    { name = 'apollyon', towers = {'NW5', 'SW4', 'NE5', 'SE4'} },
}

function encode_chest_order(order)
    local values = {}
    for _, zone in ipairs(chest_zones) do
        for _, tower in ipairs(zone.towers) do
            values[#values + 1] = order[zone.name][tower]
        end
    end
    return table.concat(values)
end

local function decode_chest_order(payload)
    if not payload or not payload:match('^[1-4][1-4][1-4][1-4][1-4][1-4][1-4][1-4]$') then return nil end
    local order, index = {}, 1
    for _, zone in ipairs(chest_zones) do
        local seen, towers = {}, {}
        for _, tower in ipairs(zone.towers) do
            local rank = tonumber(payload:sub(index, index))
            if seen[rank] then return nil end
            seen[rank], towers[tower] = true, rank
            index = index + 1
        end
        order[zone.name] = towers
    end
    return order
end

-- =========================
-- Vars
-- =========================
local scans = {}
local scan_counter = 0
local last_known_count = 1
local max_timeout = 0.35
local quiet_time = 0.10
local pending_confirms = {}
local active_warp_id = nil
current_warp_id = nil
warp_sender = nil
local spinner_frames = {'|', '/', '-', '\\'}
local spinner_index = 1
-- =========================
-- Helper functionators
-- =========================

local function get_spinner()
    local frame = spinner_frames[spinner_index]
    spinner_index = (spinner_index % #spinner_frames) + 1
    return frame
end
local function get_player_name()
    local me = game.player()
    return me and me.name
end

local function make_id()
    return ('%d_%d_%d'):format(ipc.identity(), ashita.time.get_tick64(), math.random(1000, 9999))
end

local function exec(participant, msg)
    ipc.send('execute '..make_id()..' '..participant..' '..msg)
end

local function get_missing_players(entry)
    local missing = {}
    if entry then
        for _, name in ipairs(entry.expected) do
            if not entry.received[name] then
                missing[#missing+1] = name
            end
        end
    end
    return missing
end

-- =========================
-- Scan System
-- =========================
local function start_scan()
    scan_counter = scan_counter + 1
    local id = ('%d_%d'):format(ipc.identity(), scan_counter)

    local player = get_player_name()
    if not player then return nil end

    scans[id] = {
        participants = {[player] = true}, -- dedup via keys
        start_time = clock(),
    }
    
    ipc.send('marco '..player..' '..id)
    return id
end

function get_participants()
    local id = start_scan()
    if not id then return T{} end

    if last_known_count >= 7 then quiet_time = 0.20 -- about 6 passes; Increase required time since polo for larger multibox systems.
    elseif last_known_count <= 6 then quiet_time = 0.10 end --atleast 3 passes.
    local start = clock()
    local last_increase = clock()

    local last_count = 0
    while clock() - start < max_timeout do
        local scan = scans[id]
        if not scan then break end

        -- count participants
        local count = 0
        for _ in pairs(scan.participants) do
            count = count + 1
        end

        -- we detect the increase
        if count > last_count then
            last_count = count
            last_increase = clock()
        end

        -- early return if no new participants for quiet_time
        if clock() - last_increase >= quiet_time then
            local result = T{}
            for name,_ in pairs(scan.participants) do
                result:append(name)
            end

            last_known_count = math.max(last_known_count, count)
            scans[id] = nil
            return result
        end

        coroutine.sleep(0.01)
    end

    -- If we experience an unlikely scenario where responses have came in with delay we build the list after max timeout here.
    local scan = scans[id]
    local result = T{}

    if scan then
        local count = 0
        for name,_ in pairs(scan.participants) do
            result:append(name)
            count = count + 1
        end

        last_known_count = math.max(last_known_count, count)
        scans[id] = nil
    end

    return result
end

function receive_send_all(msg)
    print(chat.header(addon.name):append(chat.color1(1, 'receive_send_all not overridden! msg: '..msg)))
end

-- =========================
-- Send All
-- =========================
function reset_all(delay, participants)
    if participants == nil then
        participants = get_participants()
    end

    local total_delay = 0
    local me = get_player_name()

    for _,c in ipairs(participants) do
        if c == me then
            schedule(reset, total_delay)
        else
            ipc.send('reset '..c..' '..total_delay)
        end
        total_delay = total_delay + delay
    end
end

function send_all(msg, delay, participants)
    if participants == nil then
        participants = get_participants()
    end

    local total_delay = 0
    local me = get_player_name()

    for _,c in ipairs(participants) do
        if c == me then
            schedule(receive_send_all, total_delay, msg)
        else
            schedule(exec, total_delay, c, msg)
        end
        total_delay = total_delay + delay
    end
end

function send_all_with_confirm(msg, delay, participants, on_complete, readout)
    if participants == nil then
        participants = get_participants()
    end
    local player = game.player()
    if not player then return end
    warp_sender = player.name
    local warp_id = make_id()
    active_warp_id, current_warp_id = warp_id, warp_id

    pending_confirms[warp_id] = {
        expected = participants,
        received = {},
        callback = on_complete
    }

    local total_delay = 0
    local me = get_player_name()

    for _,c in ipairs(participants) do
        if c == me then
            schedule(function()
                receive_send_all(msg)
            end, total_delay)
        else
            schedule(function()
                ipc.send('execute '..warp_id..' '..c..' '..msg)
            end, total_delay)
        end

        total_delay = total_delay + delay
    end

    -- start completion watcher
    schedule(function()
        local timeoutinator = clock() + 16
        local complete = true
        while pending_confirms[warp_id] and active_warp_id == warp_id and clock() < timeoutinator do
            local entry = pending_confirms[warp_id]
            if readout then
                local missing = entry and get_missing_players(entry)
                if #missing > 0 then
                    status_text = string.format(
                        ' |superwarp| %s  \n----------------\nWaiting on (%d/%d)\n  %s ',
                        get_spinner(),
                        #missing,
                        #entry.expected,
                        table.concat(missing, '\n  ')
                    )
                else
                    status_text = nil
                end
            end
            complete = true
            for _,name in ipairs(entry.expected) do
                if not entry.received[name] then
                    complete = false
                    break
                end
            end

            if complete then
                if entry.callback then
                    entry.callback(warp_id, entry)
                end
                status_text = nil
                pending_confirms[warp_id] = nil
                active_warp_id = nil
                return
            end
            coroutine.sleep(0.1)
        end
        if active_warp_id ~= warp_id then return end
        if not complete then
            local message = table.concat(get_missing_players(pending_confirms[warp_id]), ', ')
            if #message < 1 then
                log('Failed to warp.')
            else
                log('Failed to warp '..message)
            end
        end
        status_text = nil
        pending_confirms = {}
        active_warp_id = nil
    end, 0)
end

function warp_listener(confirm, player)
    if confirm and player == warp_sender and pending_confirms[current_warp_id] then
        local warp_id = current_warp_id
        local entry = pending_confirms[warp_id]
        entry.received[player] = true
    else
        active_warp_id = nil
        status_text = nil
        pending_confirms = {}
    end
end

local function receive_ipc(msg)
    local args = msg:split(' ')
    local cmd = args[1]
    args:remove(1)

    local player = get_player_name()

    if cmd == 'marco' then
        local id = args[2]

        if id then
            if player then
                ipc.send('polo '..player..' '..id)
            else
                schedule(function()
                    local retry_player = get_player_name()
                    if retry_player then
                        ipc.send('polo '..retry_player..' '..id)
                    end
                end, 0.1)
            end
        end

    elseif cmd == 'polo' then
        local name = args[1]
        local id = args[2]

        local scan = id and scans[id]
        if scan and name then
            scan.participants[name] = true -- dedup safe
        end
    elseif cmd == 'confirm' then
        local warp_id = args[1]
        local name = args[2]
        local entry = pending_confirms[warp_id]
        if entry and name then
            entry.received[name] = true
        end
    elseif cmd == 'sync_limbus_chests' then
        if player then
            local order = decode_chest_order(args[1])
            if order then sync_chest_data(order) end
        end
    elseif cmd == 'execute' then
        local warp_id = args[1]
        local target = args[2]
        if player and target == player then
            args:remove(1)
            args:remove(1)
            local command = args:concat(' ')
            schedule(function()
                warp_sender = nil
                current_warp_id = warp_id
                receive_send_all(command)
            end, 0)
        end
    elseif cmd == 'reset' then
        local target = args[1]
        local delayer = args[2]
        if player and target == player then
            schedule(reset, delayer)
        end
    end
end

ashita.events.register('load', 'superwarp_ipc_load', function(e)
    if not ipc.open() then
        print(chat.header(addon.name):append(chat.color1(1, 'Could not initialize local multibox messaging.')))
    end
end)

ashita.events.register('d3d_present', 'superwarp_ipc_present', function()
    for _, message in ipairs(ipc.poll()) do
        receive_ipc(message)
    end
    if status_text then
        if imgui.Begin('Superwarp###superwarp_status', nil, status_flags) then
            imgui.TextUnformatted(status_text)
        end
        imgui.End()
    end
end)

ashita.events.register('unload', 'superwarp_ipc_unload', function(e)
    ipc.close()
end)
