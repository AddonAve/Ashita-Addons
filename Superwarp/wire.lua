local struct = require('struct')
local bit = require('bit')
local ffi = require('ffi')

local wire = {}

function wire.bits(data, offset, width, first_bit)
    local value = 0
    for i = 0, width - 1 do
        local position = (first_bit or 1) - 1 + i
        local byte = data:byte(offset + math.floor(position / 8))
        if not byte then return 0 end
        local flag = bit.band(bit.rshift(byte, position % 8), 1)
        value = bit.bor(value, bit.lshift(flag, i))
    end
    return value
end

local function number(packet, field)
    return tonumber(packet[field]) or 0
end

local function header(id, size)
    return struct.pack('HH', bit.bor(id, bit.lshift(size / 4, 9)), 0)
end

local function inject(id, payload, incoming)
    local size = #payload + 4
    local bytes = { (header(id, size) .. payload):byte(1, size) }
    local manager = AshitaCore:GetPacketManager()
    if incoming then
        manager:AddIncomingPacket(id, bytes)
    else
        manager:AddOutgoingPacket(id, bytes)
    end
end

function wire.action(id, fields)
    fields.id = id
    return fields
end

function wire.send(p)
    local id = p.id
    local n = number
    local payload
    if id == 0x016 then
        payload = struct.pack('HH', n(p, 'Target Index'), 0)
    elseif id == 0x05B then
        payload = struct.pack('LHHHBBHH', n(p, 'Target'), n(p, 'Option Index'),
            n(p, '_unknown1'), n(p, 'Target Index'), p['Automated Message'] and 1 or 0,
            n(p, '_unknown2'), n(p, 'Zone'), n(p, 'Menu ID'))
    elseif id == 0x05C then
        payload = struct.pack('fffLLHHHBB', n(p, 'X'), n(p, 'Z'), n(p, 'Y'),
            n(p, 'Target ID'), n(p, '_unknown1'), n(p, 'Zone'), n(p, 'Menu ID'),
            n(p, 'Target Index'), 1, n(p, 'Rotation'))
    elseif id == 0x114 then
        payload = ''
    else
        error(('Unsupported outgoing packet %#x'):format(id))
    end
    inject(id, payload)
end

function wire.interact(id, index)
    local payload = struct.pack('LHHLLLL', id, index, 0, 0, 0, 0, 0)
    return AshitaCore:GetPacketManager():QueuePacket(0x01A, #payload + 4, 0, 0, 0, function(ptr)
        ffi.copy(ffi.cast('uint8_t*', ptr) + 4, payload, #payload)
    end)
end

function wire.target(player, target)
    inject(0x058, struct.pack('LLHH', player.id, target.id, player.index, 0), true)
end

function wire.release(kind, menu)
    inject(0x052, struct.pack('BHB', kind, menu or 0, 0), true)
end

function wire.set_lock(data, enabled)
    -- The lock flag is bit 5 in the byte at packet offset 0x2D.
    local flags = data:byte(0x2E)
    if not flags then return data end
    flags = enabled and bit.bor(flags, 0x20) or bit.band(flags, 0xDF)
    return data:sub(1, 0x2D) .. string.char(flags) .. data:sub(0x2F)
end

function wire.replay_status(data)
    inject(0x037, data:sub(5), true)
end

function wire.menu(id, data)
    local index_offset = id == 0x034 and 0x28 or 0x08
    if #data < index_offset + 6 then return nil end
    return {
        ['NPC'] = struct.unpack('L', data, 5),
        ['NPC Index'] = struct.unpack('H', data, index_offset + 1),
        ['Zone'] = struct.unpack('H', data, index_offset + 3),
        ['Menu ID'] = struct.unpack('H', data, index_offset + 5),
        ['Menu Parameters'] = id == 0x034 and data:sub(9, 40) or string.rep('\0', 32),
    }
end

function wire.dialogue(data)
    return { ['Menu Parameters'] = data:sub(5, 36) }
end

return wire
