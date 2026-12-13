local ffi = require('ffi')
local kernel = ffi.load('kernel32')

ffi.cdef[[
void* __stdcall CreateFileMappingA(void*, void*, unsigned long, unsigned long, unsigned long, const char*);
void* __stdcall MapViewOfFile(void*, unsigned long, unsigned long, unsigned long, size_t);
int __stdcall UnmapViewOfFile(const void*);
void* __stdcall CreateMutexA(void*, int, const char*);
unsigned long __stdcall WaitForSingleObject(void*, unsigned long);
int __stdcall ReleaseMutex(void*);
int __stdcall CloseHandle(void*);
unsigned long __stdcall GetCurrentProcessId(void);

typedef struct {
    unsigned int sender;
    unsigned int length;
    char data[1024];
} superwarp_ipc_entry_t;

typedef struct {
    unsigned int sequence;
    superwarp_ipc_entry_t entries[128];
} superwarp_ipc_buffer_t;
]]

local ipc = {}
local prefix = 'Local\\Ashita.Superwarp.v1'
local process = tonumber(kernel.GetCurrentProcessId())
local mapping, mutex, buffer
local cursor
local writes = {}

function ipc.clock()
    return ashita.time.get_tick64() / 1000
end

function ipc.identity()
    return process
end

function ipc.close()
    if buffer ~= nil then kernel.UnmapViewOfFile(buffer) end
    if mapping ~= nil then kernel.CloseHandle(mapping) end
    if mutex ~= nil then kernel.CloseHandle(mutex) end
    mapping, mutex, buffer, cursor = nil, nil, nil, nil
    writes = {}
end

function ipc.open()
    local size = ffi.sizeof('superwarp_ipc_buffer_t')
    mutex = kernel.CreateMutexA(nil, 0, prefix .. '.Mutex')
    mapping = kernel.CreateFileMappingA(ffi.cast('void*', -1), nil, 4, 0, size, prefix .. '.Buffer')
    if mutex ~= nil and mapping ~= nil then
        buffer = ffi.cast('superwarp_ipc_buffer_t*', kernel.MapViewOfFile(mapping, 0xF001F, 0, 0, size))
    end
    if buffer == nil then ipc.close() end
    return buffer ~= nil
end

function ipc.send(message)
    if buffer ~= nil and #message > 0 and #message <= 1024 and #writes < 128 then
        writes[#writes + 1] = message
    end
end

function ipc.poll()
    local messages = {}
    if buffer == nil then return messages end
    local wait = tonumber(kernel.WaitForSingleObject(mutex, 0))
    if wait ~= 0 and wait ~= 0x80 then return messages end

    local tail = tonumber(buffer.sequence)
    cursor = cursor or tail
    if tail < cursor then cursor = 0 end
    for sequence = math.max(cursor + 1, tail - 127), tail do
        local entry = buffer.entries[(sequence - 1) % 128]
        local size = tonumber(entry.length)
        if entry.sender ~= process and size > 0 and size <= 1024 then
            messages[#messages + 1] = ffi.string(entry.data, size)
        end
    end
    for _, message in ipairs(writes) do
        tail = tail + 1
        local entry = buffer.entries[(tail - 1) % 128]
        entry.sender = process
        entry.length = #message
        ffi.copy(entry.data, message, #message)
        buffer.sequence = tail
    end
    writes = {}
    cursor = tail
    kernel.ReleaseMutex(mutex)
    return messages
end

return ipc
