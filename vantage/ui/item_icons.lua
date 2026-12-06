local icons = {}
local capacity, retry_seconds = 64, 30
local entries, count, sequence = {}, 0, 0
-- Pictures let go of while drawing, released at the next Present (icons.frame), as one may already be in this Present's
-- draw list.
local released = {}
-- Ashita's IItem bitmap owns 0x980 bytes.
local client, test_loader = require('ui.client_bitmap').loader(0x980), nil
local steady = require('core.steady')

function icons.prepare()
    return client.prepare()
end

function icons.ready()
    return client.ready()
end

local function load(item)
    if test_loader then return test_loader(item) end
    if not client.prepare() or not AshitaCore then return false end
    local resources = AshitaCore:GetResourceManager()
    return client.load(resources and resources:GetItemById(item))
end

local function retain(item)
    if count >= capacity then
        local oldest, touched
        for id, entry in pairs(entries) do
            if not touched or entry.touched < touched then oldest, touched = id, entry.touched end
        end
        local dropped = entries[oldest]
        entries[oldest], count = nil, count - 1
        if dropped.release then released[#released + 1] = dropped.release end
    end
    local entry = {}
    entries[item], count = entry, count + 1
    return entry
end

-- The client's picture for item, made the first time it is drawn within this Present's budget of new icon textures
-- (client_assets.spend_upload). While that is spent, nil and true: it is made in a later Present.
function icons.texture(item)
    if type(item) ~= 'number' or item ~= item or item < 1 or item > 65534 or item ~= math.floor(item) then return nil end
    local entry = entries[item] or retain(item)
    sequence = sequence + 1
    entry.touched = sequence
    if entry.texture then return entry.texture end
    local now = steady()
    if not entry.retry_at or now >= entry.retry_at then
        if not require('ui.client_assets').spend_upload() then return nil, true end
        local ok, value, release = pcall(load, item)
        local valid = ok and type(value) == 'number' and value > 0 and value ~= math.huge and value == math.floor(value)
        entry.texture, entry.retry_at = valid and value or nil, not valid and now + retry_seconds or nil
        if type(release) == 'function' then
            if valid then entry.release = release else pcall(release) end
        end
    end
    return entry.texture
end

-- Each Present, before anything draws: the pictures let go of in the last one are released.
function icons.frame()
    for index = #released, 1, -1 do
        local release = released[index]
        released[index] = nil
        pcall(release)
    end
end

function icons.clear()
    local previous = entries
    entries, count, sequence = {}, 0, 0
    client.reset()
    for _, entry in pairs(previous) do if entry.release then pcall(entry.release) end end
    icons.frame()
end

if VANTAGE_TEST_MODE then
    function icons._set_loader_for_tests(value) test_loader = value end
end

return icons
