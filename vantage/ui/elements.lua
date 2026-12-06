-- Every Vantage display, by one id each, for edit mode, anchors, When to show and exports: where its settings
-- are, the keys of its place, lock, anchor and When to show, and where it was drawn. Each display gives its
-- place here as it draws (record), with the draw list of the window it opens (opened), and an anchored one asks
-- place for where its anchor puts it. The party list strips
-- move in edit mode as three strips but share one When to show; the overhead icons sit over heads in the world,
-- so they have When to show only. The records are kept and refilled, so a frame makes nothing here.
local elements = {};
local anchors = require('core.anchors');

local function panel(id, label) return { id = id, label = label, panel = true, x = 'x', y = 'y',
    lock = 'locked', anchor = 'anchor', conditions = 'conditions' }; end
local function box(id, label) return { id = id, label = label, x = 'x', y = 'y',
    lock = 'locked', anchor = 'anchor', conditions = 'conditions' }; end

elements.list = {
    panel('self_buffs', 'Self buffs'), panel('self_debuffs', 'Self debuffs'), panel('target', 'Target timers'),
    panel('party', 'Party members\' timers'), panel('watch', 'Watched enemy timers'),
    panel('spell_recasts', 'Spell recasts'), panel('ability_recasts', 'Ability recasts'),
    panel('item_recasts', 'Item recasts'), panel('recasts', 'Recasts (one panel)'),
    { id = 'notices', label = 'Alerts', x = 'notice_x', y = 'notice_y',
        lock = 'notice_locked', anchor = 'notice_anchor', conditions = 'notice_conditions' },
    box('cooldown_list', 'Party cooldowns list'),
    { id = 'pulse', label = 'Ready pulse', x = 'x', y = 'y', lock = 'locked', anchor = 'anchor', conditions = 'conditions' },
    box('rolls', 'Phantom Roll'), box('pet', 'Pet'), box('ranged', 'Ranged'),
    box('skillchain', 'Skillchain'), box('burst', 'Magic burst'), box('chain_list', 'Chain list'), box('chain_log', 'Chain log'),
    { id = 'party_ui', label = 'Party list', lock = 'locked', conditions = 'conditions', strips = true },
    { id = 'overhead', label = 'Overhead icons', conditions = 'conditions', world = true },
};
-- What edit mode moves: every display drawn on the screen, the strips one by one.
elements.movable = {};
for _, element in ipairs(elements.list) do
    if not element.strips and not element.world then elements.movable[#elements.movable + 1] = element; end
end
for group, label in ipairs({ 'Your party', 'Alliance 1', 'Alliance 2' }) do
    elements.movable[#elements.movable + 1] = { id = 'strip_' .. group, label = label, strip = group, lock = 'locked' };
end
elements.by_id = {};
for _, element in ipairs(elements.list) do elements.by_id[element.id] = element; end
for _, element in ipairs(elements.movable) do elements.by_id[element.id] = element; end
-- The displays an anchor can follow: the ones with a place of their own.
elements.anchorable = {};
for _, element in ipairs(elements.list) do if element.anchor then elements.anchorable[element.id] = true; end end

function elements.label(id)
    local element = elements.by_id[id];
    return element and element.label or tostring(id);
end

-- The settings table that holds an element's place, lock, anchor and When to show.
function elements.config(settings, id)
    if type(settings) ~= 'table' then return nil; end
    local element = elements.by_id[id];
    if not element then return nil; end
    if element.panel then return type(settings.panels) == 'table' and settings.panels[id] or nil; end
    if id == 'notices' then return settings.alerts; end
    if id == 'cooldown_list' then return type(settings.party_cooldowns) == 'table' and settings.party_cooldowns.list or nil; end
    if id == 'pulse' then return settings.ready_pulse; end
    if element.strip then
        local party = settings.party_ui;
        return type(party) == 'table' and type(party.groups) == 'table' and party.groups[element.strip] or nil;
    end
    return settings[id];
end

-- The table that holds an element's lock: a strip's is Party list's own.
function elements.lock_holder(settings, id)
    local element = elements.by_id[id];
    if element and element.strip then return settings.party_ui; end
    return elements.config(settings, id);
end

function elements.locked(settings, id)
    local element, holder = elements.by_id[id], elements.lock_holder(settings, id);
    return holder ~= nil and element.lock ~= nil and holder[element.lock] ~= false;
end

function elements.anchor(settings, id)
    local element, config = elements.by_id[id], elements.config(settings, id);
    return element and element.anchor and config and config[element.anchor] or nil;
end

function elements.conditions(settings, id)
    local element, config = elements.by_id[id], elements.config(settings, id);
    return element and element.conditions and config and config[element.conditions] or nil;
end

-- Whether an element is switched on, so edit mode shows it. A strip shows when the game's party list has it.
function elements.on(settings, id)
    local element, config = elements.by_id[id], elements.config(settings, id);
    if not element or not config then return false; end
    if element.panel then return settings.enabled ~= false and require('ui.defaults').panel_enabled(settings, id); end
    if id == 'notices' then return config.enabled == true and not config.muted; end
    if id == 'cooldown_list' then return settings.party_cooldowns.enabled == true and config.enabled == true; end
    if id == 'pulse' then return config.enabled == true and config.spot == 'screen'; end
    if element.strip then return elements.drawn(id) ~= nil; end
    return config.enabled == true;
end

-- Where each element was drawn, with the Present it was drawn in, and the Present its anchor last placed it. The host
-- starts each Present with frame.
local frame, drawn, placed = 0, {}, {};
function elements.frame() frame = frame + 1; end

function elements.record(id, rect)
    local entry = drawn[id];
    if not entry then entry = {}; drawn[id] = entry; end
    entry.x, entry.y, entry.width, entry.height, entry.frame = rect.x, rect.y, rect.width, rect.height, frame;
end

-- The element's place from this Present or the one before, which holds the ones drawn after the one asking.
function elements.drawn(id)
    local entry = drawn[id];
    return entry and entry.frame >= frame - 1 and entry or nil;
end

-- The draw list of the window each display opened, with the Present it opened in. Edit mode draws each outline and
-- name on it, so they sit over the display. A list lasts one Present.
local lists, opened = {}, {};
function elements.opened(id, list) lists[id], opened[id] = list, frame; end

-- The draw list of id's window from this Present, or nil.
function elements.window_list(id)
    return opened[id] == frame and lists[id] or nil;
end

-- The game's party list (your party's window) and the chat log, where Vantage knows them. The host gives the party
-- list at each refresh and hud.draw the chat log each frame; either is nil when it isn't known.
elements.party_list, elements.chat = nil, nil;

-- The display an element's anchor follows.
local function follows(settings, id)
    local anchor = elements.anchor(settings, id);
    return anchors.active(anchor) and anchor.to == 'element' and anchor.element or nil;
end
elements.follows = follows;

-- What a display can move with, in the words its Size and place tab uses. Another display goes by its own name.
elements.follow_names = { none = 'Nothing', screen = 'A spot on the screen', party = 'The game\'s party list', chat = 'The chat log' };

-- What id moves with in plain words. A party group beside the game's list moves with that list.
function elements.moves_with(settings, id)
    local names, anchor = elements.follow_names, elements.anchor(settings, id);
    if anchors.active(anchor) then return anchor.to == 'element' and elements.label(anchor.element) or names[anchor.to]; end
    local element, config = elements.by_id[id], elements.config(settings, id);
    return names[element.strip and not config.native_detached and 'party' or 'none'];
end

-- Whether following from id comes back to it. One that only follows into a loop of others isn't in it: past as many
-- steps as there are displays, the chain never comes back.
function elements.circular(settings, id)
    local at = follows(settings, id);
    for _ = 1, #elements.list do
        if at == nil then return false; end
        if at == id then return true; end
        at = follows(settings, at);
    end
    return false;
end

-- The name of a display whose Moves with comes back round to it, or nil when none does.
function elements.loop(settings)
    for _, element in ipairs(elements.list) do
        if element.anchor and elements.circular(settings, element.id) then return element.label; end
    end
end

-- Where each display's anchor last found the display it follows, and which one, for Stay put while it's gone. Kept
-- only while the game runs and forgotten when the layout changes as a whole, so after a reload, a character switch, a
-- profile load, an import, Quick setup or a reset of everything or of the displays, a display waits at its fallback spot
-- until what it follows is back. A place drawn before the
-- Present after forget came from the old settings, so it isn't kept.
local last, since = {}, 0;
function elements.forget()
    for id in pairs(last) do last[id] = nil; end
    since = frame + 1;
end

-- Where id's anchor puts a width x height display, beside a target drawn this Present or the one before, which can be
-- past the screen's edge. One that follows another display with Stay put while it's gone on goes beside where that
-- one last was while it is away, so a move in Arrange on screen shows at once. Returns x, y, or nothing when it has no
-- anchor or the target isn't there.
function elements.spot(settings, id, width, height, screen_width, screen_height, target)
    local anchor = elements.anchor(settings, id);
    if not anchors.active(anchor) then return; end
    if anchor.to == 'element' then
        if elements.circular(settings, id) then return; end
        target = target or elements.drawn(anchor.element);
        local kept = last[id];
        if target then
            if (target.frame or frame) >= since then
                if not kept then kept = {}; last[id] = kept; end
                kept.x, kept.y, kept.width, kept.height, kept.element = target.x, target.y, target.width, target.height, anchor.element;
            end
        elseif anchor.stay and kept and kept.element == anchor.element then
            target = kept;
        end
    elseif anchor.to == 'party' then target = elements.party_list;
    elseif anchor.to == 'chat' then target = elements.chat; end
    return anchors.position(anchor, width, height, target, screen_width, screen_height);
end

-- Puts rect where id's anchor puts it, beside a target drawn this Present or the one before, or where Stay put while
-- it's gone keeps it. Returns true when the anchor placed it; otherwise rect keeps its fallback spot. The caller keeps
-- it on the screen, then off the chat log with layout.off_chat.
function elements.place(settings, id, rect, screen_width, screen_height, target)
    local x, y = elements.spot(settings, id, rect.width, rect.height, screen_width, screen_height, target);
    if not x then return false; end
    rect.x, rect.y = x, y;
    placed[id] = frame;
    return true;
end

-- Whether id's anchor placed it in this Present; otherwise it is at its fallback spot.
function elements.anchored(id)
    return placed[id] == frame;
end

-- For a place the anchor gave that can't be used after all.
function elements.unplace(id) placed[id] = nil; end

-- Every element's anchor and When to show at their defaults, in fresh settings.
function elements.fill(settings)
    local conditions = require('core.conditions');
    for _, element in ipairs(elements.list) do
        local config = elements.config(settings, element.id);
        if config then
            if element.anchor then config[element.anchor] = anchors.make(); end
            if element.conditions then config[element.conditions] = conditions.make(); end
        end
    end
end

-- Each anchor and condition set tidied, as defaults.tidy does every other setting.
function elements.tidy(settings)
    local conditions = require('core.conditions');
    for _, element in ipairs(elements.list) do
        local config = elements.config(settings, element.id);
        if type(config) == 'table' then
            if element.anchor then config[element.anchor] = anchors.tidy(config[element.anchor], element.id, elements.anchorable); end
            if element.conditions then config[element.conditions] = conditions.tidy(config[element.conditions]); end
        end
    end
    -- An anchor that would follow itself round has none.
    for _, element in ipairs(elements.list) do
        if element.anchor and elements.circular(settings, element.id) then
            local anchor = elements.anchor(settings, element.id);
            if anchors.active(anchor) and anchor.to == 'element' then anchor.to, anchor.element = 'none', ''; end
        end
    end
end

return elements;
