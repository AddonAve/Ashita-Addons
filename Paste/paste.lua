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

addon.name = 'Paste'
addon.author = 'Addon Ave'
addon.version = '1.0.0'

require('common')
local ffi = require('ffi')
local imgui = require('imgui')
ffi.cdef[[
void* __stdcall GetForegroundWindow(void);
unsigned long __stdcall GetWindowThreadProcessId(void*, unsigned long*);
unsigned long __stdcall GetCurrentProcessId(void);
short __stdcall GetAsyncKeyState(int);
]]
local win = ffi.load('user32')
local pid = ffi.load('kernel32').GetCurrentProcessId()
local owner = ffi.new('unsigned long[1]')
local pending, held, recent
local function active()
local h = win.GetForegroundWindow()
if h ~= nil and win.GetWindowThreadProcessId(h, owner) ~= 0 and owner[0] == pid then
return h
end
end
local function down(k)
return win.GetAsyncKeyState(k) < 0
end
local function chord()
return down(0x11) and down(0x56) and not down(0x12)
end
local function chatOpen()
if imgui.GetIO and imgui.GetIO().WantTextInput then return false end
local state = AshitaCore:GetChatManager():IsInputOpen()
return state == true or state == 1 or state == 0x11
end
local function request(report)
if pending or recent then return end
local h = active()
if not h then return end
if not chatOpen() then
if report then print('[Paste] Open the FFXI chat input first.') end
return
end
pending = { hwnd = h, expires = os.time() + 4 }
end
local function insert(h)
local s = imgui.GetClipboardText()
if not s or s == '' then print('[Paste] No clipboard text.'); return end
s = s:gsub('[%c]+', ' ')
if s:find('[^ -~]') or #s > 150 then
print('[Paste] Copy up to 150 plain ASCII characters.')
return
end
if active() ~= h or not chatOpen() then return end
local chat = AshitaCore:GetChatManager()
local current = chat:GetInputTextRaw() or ''
local pos = math.max(0, math.min(#current, chat:GetInputTextRawCaretPosition()))
local limit = chat:GetInputTextParsedLengthMax()
if #current + #s > 150 or (limit > 0 and chat:GetInputTextParsedLength() + #s > limit) then
print('[Paste] Text exceeds the remaining chat space.')
return
end
chat:SetInputText(current:sub(1, pos) .. s .. current:sub(pos + 1))
end
local function protect(fn, ...)
local ok, err = pcall(fn, ...)
if not ok then print('[Paste] ' .. tostring(err)) end
end
ashita.events.register('command', 'paste_command', function(e)
if not e.command:lower():match('^/paste%s*$') then return end
e.blocked = true
protect(request, true)
end)
ashita.events.register('key', 'paste_key', function(e)
if e.key ~= 0x56 or not e.down or not down(0x11) or down(0x12) then return end
if not held then
held = true
protect(request, false)
end
if pending then e.blocked = true end
end)
ashita.events.register('d3d_present', 'paste_update', function()
local pressed = chord()
if pressed and not held then protect(request, false) end
held = pressed
recent = false
local p = pending
if not p then return end
pending = nil
if active() ~= p.hwnd or os.time() >= p.expires then return end
local ok, open = pcall(chatOpen)
if not ok or not open then return end
if down(0x11) or down(0x56) then pending = p; return end
recent = true
protect(insert, p.hwnd)
end)
