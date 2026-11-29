local icons = {}
local actions = require('ui.action_icons')
local items = require('ui.item_icons')
local statuses = require('ui.icons')
-- Icon sets you add (ui/icon_packs.lua): a Recast icons choice that isn't built in names one, and its recasts folder's
-- pictures come first.
local packs = require('ui.icon_packs')
local BUILT_IN = { ['Original FFXI'] = true, ['XI View'] = true }
local data = require('data.effects')
local rolls = require('data.actions').rolls
local shared = setmetatable({}, { __mode = 'k' })
-- Job ability ID to the status the player's own use of it gave, false once it gave two different ones.
-- Kept across zones and texture resets: it is game data, not character state.
local learned = {}
-- Actions whose row in the effect data names an effect they give only sometimes, so it isn't the effect they give.
-- Every Cure's Stoneskin needs Afflatus Solace (scripts/actions/spells/white/cure.lua :70-72), which is WotG
-- (sql/abilities.sql :263). Chakra's Regen and Chi Blast's Inhibit TP need merits (globals/job_utils/monk.lua :66-72,
-- :80-83). Charm binds only a monster it can't charm (beastmaster.lua :165-172), Jump lowers Defense only under Spirit
-- Surge (dragoon.lua :237-242), and Double-Up gives Bust only when you bust (corsair.lua :498-502). The rows still give
-- the effect's length when it lands (core/catalog.lua).
local sometimes = { spells = { [1] = true, [2] = true, [3] = true, [4] = true, [5] = true },
    abilities = { [38] = true, [52] = true, [66] = true, [82] = true, [123] = true } }

local function choices(entries)
    if type(entries) ~= 'table' then return nil end
    if shared[entries] then return shared[entries] end
    local result, seen = {}, {}
    for _, entry in ipairs(entries) do
        local hq, nq = entry.list_icon_id, entry.ability_element
        if type(hq) == 'number' or type(nq) == 'number' then
            local key = tostring(hq) .. ':' .. tostring((hq == nil or hq == 65535) and nq or '')
            if not seen[key] then
                seen[key] = true
                result[#result + 1] = { hq = hq, nq = nq }
            end
        end
    end
    shared[entries] = result
    return result
end

function icons.prepare()
    items.prepare()
    actions.prepare()
end

-- The item picture loader, then the stock action pack one file at a time, as warmup steps.
function icons.warmup_steps()
    local steps = { require('ui.client_assets').step('recasts.items', items.ready, items.prepare) }
    for _, step in ipairs(actions.warmup_steps('Original FFXI')) do steps[#steps + 1] = step end
    return steps
end

-- A job ability resource ID is its action ID plus 0x200.
local function ability_effect(id)
    local action = type(id) == 'number' and id - 512
    if not action or action < 0 or action > 1023 then return nil end
    if rolls[action] then return rolls[action] end
    local info = not sometimes.abilities[action] and data.abilities[action]
    if info then return info.effect end
    return learned[action] or nil
end

-- The status a recast's action gives, from the effect data or the player's own observed use. A shared timer
-- has one only when every action it can stand for gives the same one. Items and anything unknown have none.
function icons.effect(row)
    if row.kind == 'spell' then
        local info = not sometimes.spells[row.recast_id] and data.spells[row.recast_id]
        return info and info.effect or nil
    elseif row.kind ~= 'ability' then return nil end
    local candidates, found = row.action_icons
    -- A row with no action pictures stands for its own ability alone.
    if type(candidates) ~= 'table' or #candidates == 0 then return row.ability_id and ability_effect(row.ability_id) or nil end
    for _, candidate in ipairs(candidates) do
        local effect = ability_effect(candidate.ability_id)
        if not effect or found and effect ~= found then return nil end
        found = effect
    end
    return found
end

-- Observations from one packet. Only the player's own job abilities teach anything, and only an effect the game
-- reported: one taken from what the action did (guessed) may never have gone on.
function icons.learn(observations, snapshot)
    local self_id = type(snapshot) == 'table' and snapshot.id
    if not self_id or type(observations) ~= 'table' then return end
    for _, seen in ipairs(observations) do
        local action, effect = seen.spell, seen.effect
        if seen.kind == 'apply' and seen.action_category == 6 and seen.source == self_id and not seen.exact and not seen.guessed
            and type(action) == 'number' and action >= 0 and action <= 1023 and type(effect) == 'number' then
            if learned[action] == nil then learned[action] = effect
            elseif learned[action] ~= effect then learned[action] = false end
        end
    end
end

-- An image's corners and tint, refilled for each draw: the binding copies a vector when it is called and keeps none.
local corner, far, UV0, UV1, white = { 0, 0 }, { 0, 0 }, { 0, 0 }, { 1, 1 }, { 1, 1, 1, 1 }
local function image(list, texture, x, y, size, opacity)
    corner[1], corner[2], far[1], far[2], white[4] = x, y, x + size, y + size, opacity or 1
    list:AddImage(texture, corner, far, UV0, UV1, require('ui.theme').u32(white))
end

-- A set's key for a spell, or for an ability by its resource id: a job ability or pet command is 512 plus its own
-- number, and a weapon skill is its own. Made once for each.
local keys = { s = {}, a = {}, w = {} }
local function key_of(letter, id)
    if type(id) ~= 'number' or id < 0 or id > 1023 or id ~= math.floor(id) then return nil end
    local held = keys[letter][id]
    if not held then held = letter .. id; keys[letter][id] = held end
    return held
end
local function ability_key(id)
    if type(id) ~= 'number' then return nil end
    if id >= 512 then return key_of('a', id - 512) end
    return key_of('w', id)
end

-- Set's picture for key. A picture waiting for a later Present's upload counts as drawn, as an action icon does.
local function set_picture(list, set, key, x, y, size, opacity)
    if not key then return false end
    local texture, waiting = packs.texture(set, key)
    if texture then image(list, texture, x, y, size, opacity); return true end
    return waiting == true
end

-- A shared timer's actions, each once by ability, up to 4, while set has a picture for one of them.
local cells = {}
local function set_cells(set, candidates)
    if type(candidates) ~= 'table' then return nil end
    for index = #cells, 1, -1 do cells[index] = nil end
    local any = false
    for _, candidate in ipairs(candidates) do
        local key = ability_key(candidate.ability_id)
        local seen = false
        for _, cell in ipairs(cells) do if cell.ability_id == candidate.ability_id then seen = true end end
        if key and not seen and #cells < 4 then
            cells[#cells + 1] = candidate
            any = any or packs.has(set, key)
        end
    end
    return any and cells or nil
end

-- status_art is the buff icon artwork when recasts show the status their action gives. artwork may name a set of your
-- own: a spell or ability it has a picture for shows that, and the rest show as with Original FFXI.
function icons.draw(list, row, artwork, x, y, size, opacity, status_art)
    if status_art then
        local texture = statuses.status(icons.effect(row), status_art)
        if texture then
            image(list, texture, x, y, size, opacity)
            return true
        end
    end
    if row.kind == 'item' then
        -- A picture waiting for a later Present's upload counts as drawn, as an action icon does, so nothing is put in
        -- its place meanwhile.
        local texture, waiting = items.texture(row.item_id or row.recast_id)
        if not texture then return waiting == true end
        image(list, texture, x, y, size, opacity)
        return true
    end
    local set = not BUILT_IN[artwork] and artwork or nil
    if set then artwork = 'Original FFXI' end
    if row.kind == 'spell' then
        if set and set_picture(list, set, key_of('s', row.spell_id or row.recast_id), x, y, size, opacity) then return true end
        return actions.draw(list, artwork, row.list_icon_hq, row.list_icon_nq, x, y, size, opacity)
    elseif row.kind ~= 'ability' then return false end
    if set and row.ability_id and set_picture(list, set, ability_key(row.ability_id), x, y, size, opacity) then return true end
    local shared = set and not row.ability_id and set_cells(set, row.action_icons)
    if shared then
        local cell, shown = math.max(1, (size - 2) / 2), false
        for index, candidate in ipairs(shared) do
            local left = x + (index - 1) % 2 * (cell + 2)
            local top = y + math.floor((index - 1) / 2) * (cell + 2)
            shown = set_picture(list, set, ability_key(candidate.ability_id), left, top, cell, opacity)
                or actions.draw(list, artwork, candidate.list_icon_id, candidate.ability_element, left, top, cell, opacity) or shown
        end
        return shown
    end
    if row.list_icon_id ~= nil then
        return actions.draw(list, artwork, row.list_icon_id, row.ability_element, x, y, size, opacity)
    end
    local variants = choices(row.action_icons)
    if not variants or #variants == 0 then return false end
    if #variants == 1 then
        return actions.draw(list, artwork, variants[1].hq, variants[1].nq, x, y, size, opacity)
    end
    local cell, shown = math.max(1, (size - 2) / 2), false
    for index = 1, math.min(4, #variants) do
        local icon = variants[index]
        local left = x + (index - 1) % 2 * (cell + 2)
        local top = y + math.floor((index - 1) / 2) * (cell + 2)
        shown = actions.draw(list, artwork, icon.hq, icon.nq, left, top, cell, opacity) or shown
    end
    return shown
end

function icons.clear()
    items.clear()
    actions.clear()
    shared = setmetatable({}, { __mode = 'k' })
end

-- The buff icon artwork a recast draws its status with, or nil for action icons.
function icons.status_art(style)
    if style.recast_icon_source ~= 'action' then return style.icon_art or 'Original FFXI' end
end

if VANTAGE_TEST_MODE then
    function icons._forget_for_tests() learned = {} end
end

return icons
