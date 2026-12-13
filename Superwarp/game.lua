local game = {}
local memory = AshitaCore:GetMemoryManager()

function game.zone()
    return memory:GetParty():GetMemberZone(0)
end

function game.zone_name(id)
    return AshitaCore:GetResourceManager():GetString('zones.names', id) or ''
end

function game.entity(index)
    local entities = memory:GetEntity()
    if not index or index < 0 or index >= entities:GetEntityMapSize() then return nil end
    local id = entities:GetServerId(index)
    if id == 0 then return nil end
    local name = entities:GetName(index)
    return {
        id = id, index = index, name = name,
        x = entities:GetLocalPositionX(index),
        y = entities:GetLocalPositionY(index),
        z = entities:GetLocalPositionZ(index),
        distance = entities:GetDistance(index),
        valid_target = name ~= nil and name ~= '' and entities:GetHPPercent(index) > 0,
    }
end

function game.player()
    if memory:GetPlayer():GetLoginStatus() ~= 2 then return nil end
    local party = memory:GetParty()
    if party:GetMemberServerId(0) == 0 then return nil end
    local player = game.entity(party:GetMemberTargetIndex(0))
    if player and player.id == party:GetMemberServerId(0) then return player end
end

function game.entities()
    local entities = memory:GetEntity()
    local names = {}
    for index = 0, entities:GetEntityMapSize() - 1 do
        if entities:GetServerId(index) ~= 0 then
            local name = entities:GetName(index)
            if name and name ~= '' then names[index] = name end
        end
    end
    return names
end

function game.party_names()
    local party = memory:GetParty()
    local names = {}
    for slot = 0, 17 do
        if party:GetMemberIsActive(slot) == 1 then
            names[#names + 1] = party:GetMemberName(slot)
        end
    end
    return names
end

function game.job()
    return memory:GetPlayer():GetMainJob()
end

function game.has_temp_item(id)
    local inventory = memory:GetInventory()
    for slot = 1, inventory:GetContainerCountMax(3) do
        local item = inventory:GetContainerItem(3, slot)
        if item and item.Id == id and item.Count > 0 then return true end
    end
    return false
end

function game.queue(command)
    command = command:gsub('^//', '/'):gsub('^/console%s+', '/')
    if command:sub(1, 1) ~= '/' then command = '/' .. command end
    AshitaCore:GetChatManager():QueueCommand(1, command)
end

function game.stop_autorun()
    memory:GetAutoFollow():SetIsAutoRunning(0)
end

function game.distance_squared(a, b)
    return (a.x - b.x)^2 + (a.y - b.y)^2 + (a.z - b.z)^2
end

return game
