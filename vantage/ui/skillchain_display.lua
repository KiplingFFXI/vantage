-- The skillchain displays (settings.skillchain, settings.burst, settings.chain_list, settings.chain_log), each in a box
-- of its own that moves and resizes like the Phantom Roll display (ui/element_box.lua), and the badge over the mob,
-- drawn above its overhead icons. core/skillchains.lua works out what they show; they take no clicks.
--
-- Skillchain: the chain on the mob you follow, the wait before the next step counts and the time left to make it, the
-- skills it came from, why the last one started it over, and what your weapon skills, the party's and the skill a unit
-- readies would make of it. Magic burst: the elements a burst takes, its bonus, the time left and the spells you have
-- that burst, with a big badge of the elements and the time left as a tick. Chain list: every mob with a chain. Chain
-- log: chains, bursts and resets, newest first, and the counts.
--
-- The art: the game's own icon for each weapon skill, blood pact and spell (ui/recast_icons.lua, from the client, as the
-- recast panels draw them), a small shape for each element that Vantage draws itself, dots for the chain's step, a
-- border in the chain's color that grows with its level, a tag for the level, a mark on your best ready closer, a flash
-- as the window opens, the chain's damage floating up as it forms and a ring on the big burst badge that runs down.
--
-- With Show magic burst here on, Skillchain takes the burst too: the big badge at its top, the time left on the dots'
-- row and one line for the bonus, the count and your spells, by Magic burst's own ticks, and Magic burst stays hidden.
-- The chain and the burst share a window, so they share the bar. With Show other mobs here on, it takes Chain list's
-- other mobs too, one line each at its foot, by Chain list's own ticks, and Chain list stays hidden. With Show the
-- chain log here on, Chain log's lines go under those, by its own ticks, and Chain log stays hidden.
local display = {};
local theme = require('ui.theme');
local fonts = require('ui.fonts');
local metrics = require('ui.text_metrics');
local countdown = require('ui.countdown_text');
local box = require('ui.element_box');
local conditions = require('core.conditions');
local chains = require('core.skillchains');
local TYPES = require('data.skillchains').types;
local recast_icons = require('ui.recast_icons');
local floor, max, min = math.floor, math.max, math.min;
local LABELS = { skillchain = 'Skillchain', burst = 'Magic burst', chain_list = 'Chains', chain_log = 'Chain log' };
local SAMPLE_LABELS = {};
for id, label in pairs(LABELS) do SAMPLE_LABELS[id] = label .. '  /  Sample'; end
local frames = {
    skillchain = box.new('Skillchain', '##vantage_skillchain', 'Skillchain layout', 'skillchain'),
    burst = box.new('Magic burst', '##vantage_burst', 'Magic burst layout', 'burst'),
    chain_list = box.new('Chain list', '##vantage_chain_list', 'Chain list layout', 'chain_list'),
    chain_log = box.new('Chain log', '##vantage_chain_log', 'Chain log layout', 'chain_log'),
};
local look = { font = 'Agave' };
local corner, far = { 0, 0 }, { 0, 0 };
local EMPTY = {};

function display.cancel_gesture()
    for _, frame in pairs(frames) do frame:cancel(); end
end

-- Times under a minute in tenths, made once each, as the window is counted in tenths.
local TENTHS = {};
for tenth = 0, 600 do TENTHS[tenth] = ('%.1f'):format(tenth / 10); end
local function tenths(seconds)
    if seconds >= 60 then return countdown.time(seconds); end
    return TENTHS[max(0, floor(seconds * 10 + 0.999))];
end

-- Each display's lines, kept and refilled: { text, ink, right, right_ink, elements } with elements a list of element
-- numbers to draw in their colors in place of text.
local pools = { skillchain = {}, burst = {}, chain_list = {}, chain_log = {} };
local counts = {};
local function add(id, text, ink, right, right_ink, elements, dim)
    local count = (counts[id] or 0) + 1;
    counts[id] = count;
    local pool = pools[id];
    local line = pool[count];
    if not line then line = {}; pool[count] = line; end
    line.text, line.ink, line.right, line.right_ink, line.elements, line.dim = text or '', ink, right, right_ink, elements, dim;
    line.icon, line.symbol, line.pill, line.dot, line.best, line.title, line.faded = nil, nil, nil, nil, nil, nil, nil;
    line.spells, line.config = nil, nil;
    return line;
end

-- A chain's elements for its shapes: a formed chain's own, or for an opened one each element its properties take, in
-- order, each once. An opened chain's are worked out once for each list of properties.
local opened_elements = setmetatable({}, { __mode = 'k' });
local function chain_elements(chain)
    if chain.tier > 0 then return TYPES[chain.chain] and TYPES[chain.chain].elements or nil; end
    local properties = chain.properties;
    if not properties or #properties == 0 then return nil; end
    local held = opened_elements[properties];
    if held then return held; end
    held = {};
    local seen = {};
    for _, property in ipairs(properties) do
        for _, element in ipairs(TYPES[property] and TYPES[property].elements or EMPTY) do
            if not seen[element] then seen[element], held[#held + 1] = true, element; end
        end
    end
    opened_elements[properties] = held;
    return held;
end

-- Magic burst shows in the Skillchain display while both are on and Show magic burst here is ticked there, Chain list
-- does while both are on and Show other mobs here is ticked, and Chain log while both are on and Show the chain log
-- here is.
local FOLDS = { burst = 'show_burst', chain_list = 'show_others', chain_log = 'show_log' };
local function combined(settings, id)
    id = id or 'burst';
    local chain_config, config = settings and settings.skillchain, settings and settings[id];
    return type(chain_config) == 'table' and type(config) == 'table' and chain_config.enabled == true
        and chain_config[FOLDS[id]] == true and config.enabled == true;
end

-- A skill's icon as recast_icons draws a recast's: a weapon skill's resource is its own id, a blood pact's 512 plus its
-- Phoenix id and a spell's its own id. Monster skills, an automaton's weapon skills among them, have none. Made once for
-- each skill.
local icon_rows = {};
local function skill_icon(source, id)
    if type(id) ~= 'number' or source == 'mob' or source == 'automaton' or not source then return nil; end
    local spell = source == 'spell' or source == 'blue';
    local kind, resource = spell and 'spell' or 'ability', source == 'pet' and 512 + id or id;
    local key = kind .. resource;
    local metadata = require('core.recasts').preview_icon(kind, resource);
    local held = icon_rows[key];
    if not held or held.source ~= metadata then
        held = { kind = kind, source = metadata, recast_id = spell and resource or 0 };
        for name, value in pairs(metadata or EMPTY) do if name ~= 'name' then held[name] = value; end end
        icon_rows[key] = held;
    end
    return held;
end

-- Texts that join words, made once by what they join.
local joined, joined_count = {}, 0;
local function join(a, b, c, d)
    local key = a .. '\0' .. (b or '') .. '\0' .. (c or '') .. '\0' .. (d or '');
    local text = joined[key];
    if text then return text; end
    text = a .. (b or '') .. (c or '') .. (d or '');
    if joined_count > 4096 then joined, joined_count = {}, 0; end
    joined[key], joined_count = text, joined_count + 1;
    return text;
end
local ARROW = ' > ';

-- named leaves Opened out, as the line starts with the skill that landed.
local function chain_title(chain, letters, tagged, named)
    if chain.tier > 0 then
        local name = chains.name(chain.chain);
        if tagged then return join(name, letters and join(' (', chains.letters(chain.chain), ')') or nil); end
        return join(name, ', level ', tostring(chain.tier), letters and join(' (', chains.letters(chain.chain), ')') or nil);
    end
    -- Joined a name at a time, so a line drawn before makes nothing.
    local names;
    for _, property in ipairs(chain.properties or EMPTY) do
        names = names and join(names, ', ', TYPES[property].name) or TYPES[property].name;
    end
    return join(named and '' or 'Opened: ', names);
end

-- The wait or the time left, and its color.
local function clock(chain, config, now)
    if chain.over then return 'Closed', theme.u32(config.dim_color); end
    if chain.wait then return join('Wait ', tenths(chain.wait)), theme.u32(config.wait_color); end
    if chain.go then
        return join('Go ', tenths(chain.go)), theme.u32(chain.go <= 2 and config.ending_color or config.go_color);
    end
    return 'Closed', theme.u32(config.dim_color);
end

-- A skill and the chain it would make. With Shapes in place of chain names, the chain is left to its shapes.
local function result_text(row, config)
    if config.show_symbols and config.shapes_only then return join(row.name, ' >'); end
    return join(row.name, ARROW, chains.name(row.result));
end

-- The shapes of the chain a skill would make, while element shapes show.
local function result_shapes(row, config)
    return config.show_symbols and TYPES[row.result] and TYPES[row.result].elements or nil;
end

-- A thin line between the parts of the Skillchain display, never first and never two in a row.
local function rule(config)
    local count = counts.skillchain or 0;
    if not config.show_dividers or count == 0 then return; end
    local last = pools.skillchain[count].dim;
    if last == 'rule' or last == 'badge' then return; end
    add('skillchain', nil, nil, nil, nil, nil, 'rule');
end

-- The burst's line in the Skillchain display: the bonus and the count as words, then your spells, as icons or names.
-- The spells' marks are kept and refilled, as there is one burst line.
local spell_marks = { count = 0 };
local function burst_line(view, chain, burst, s, timed)
    local text = 'Burst';
    if burst.show_bonus then text = join('Burst +', tostring(chains.bonus(chain.step)), '%, step ', tostring(chain.step)); end
    if burst.show_count and chain.bursts > 0 then text = join(text, ', ', tostring(chain.bursts), ' so far'); end
    local ink = theme.u32(burst.bar_color);
    local line = add('skillchain', text, ink, timed and tenths(chain.burst) or nil, ink);
    if not burst.show_spells then return; end
    local count = 0;
    local dim_ink = theme.u32(burst.dim_color);
    for index = 1, min(#(view.spells or EMPTY), burst.max_spells) do
        local spell = view.spells[index];
        count = count + 1;
        local mark = spell_marks[count];
        if not mark then mark = {}; spell_marks[count] = mark; end
        mark.icon = burst.show_icons and skill_icon('spell', spell.id) or nil;
        mark.name = burst.show_letters and join(chains.ELEMENT_LETTERS[spell.element], ' ', spell.name) or spell.name;
        mark.dim = burst.show_fit and not spell.fits;
        mark.ink = mark.dim and dim_ink or theme.u32(chains.ELEMENT_COLORS[spell.element] or s.text_color);
    end
    spell_marks.count = count;
    if count > 0 then line.spells = spell_marks; end
end

-- The other mobs' chains in the Skillchain display, newest first, as Chain list shows them: a dot in the chain's
-- color, the mob and its chain, the shapes, and its time. The mob Skillchain follows is left out.
local function other_lines(view, config, settings, s, now)
    if config.only_mine or not combined(settings, 'chain_list') then return; end
    local list_config, followed = settings.chain_list, view.chain and view.chain.target;
    local text_ink = theme.u32(s.label_color or s.text_color);
    local shown = 0;
    for _, other in ipairs(view.list or EMPTY) do
        if shown >= list_config.max_rows then break; end
        if other.target ~= followed then
            if shown == 0 then rule(config); end
            shown = shown + 1;
            local at, ink = clock(other, config, now);
            local symbols = list_config.show_symbols and chain_elements(other) or nil;
            local line = add('skillchain', join(other.name or 'Mob', ': ', chain_title(other, list_config.show_letters)), text_ink, at, ink, symbols);
            if list_config.show_symbols then line.dot = other; end
        end
    end
end

local function fill_skillchain(view, config, s, now, sample, settings)
    local chain = view.chain;
    if not chain then
        -- Following no chain, the other mobs' chains still show.
        other_lines(view, config, settings, s, now);
        return (counts.skillchain or 0) > 0;
    end
    -- Only show mine leaves out the party's closers, the skills others ready and the chains on players.
    local others = not config.only_mine;
    local burst = chain.burst and combined(settings) and settings.burst or nil;
    if burst and burst.show_big then
        local badge = add('skillchain', nil, nil, nil, nil, TYPES[chain.chain] and TYPES[chain.chain].elements or EMPTY, 'badge');
        badge.config = burst;
    end
    local text_ink, detail_ink = theme.u32(s.label_color or s.text_color), theme.u32(s.detail_color or s.text_color);
    local warn_ink, dim_ink = theme.u32(config.warn_color), theme.u32(config.dim_color);
    local right, right_ink;
    if config.show_timer then right, right_ink = clock(chain, config, now); end
    local tagged = config.show_pill and chain.tier > 0;
    -- Name the skill in place of the mob starts the line with the last skill that landed.
    local last = config.name_skill and chain.route and chain.route[#chain.route];
    local skill = last and last.skill or nil;
    local title = chain_title(chain, config.show_letters, tagged, skill ~= nil);
    local symbols = config.show_symbols and chain_elements(chain) or nil;
    local head = add('skillchain', join(skill or chain.name or 'Mob', ': ', title), text_ink, right, right_ink, symbols);
    head.title = true;
    if tagged then head.pill = chain; end
    -- The burst's time left goes on the dots' row, or on the burst line when the dots are off.
    local burst_timed = burst and config.show_burst_time;
    if config.show_steps and chain.tier > 0 then
        local dots = add('skillchain', nil, nil, nil, nil, nil, 'steps');
        if burst_timed then
            dots.right, dots.right_ink = join('Burst ends ', tenths(chain.burst)), theme.u32(burst.bar_color);
            burst_timed = false;
        end
    end
    if config.show_timer and not chain.over then add('skillchain', nil, nil, nil, nil, nil, 'bar'); end
    if config.show_route and chain.route and #chain.route > 1 then
        -- Joined a skill at a time, so a route drawn before makes nothing.
        local route = chain.route[1].skill;
        for index = 2, #chain.route do route = join(route, ARROW, chain.route[index].skill); end
        add('skillchain', route, detail_ink);
    end
    if config.show_reason and chain.reason then add('skillchain', join('Started over: ', chain.reason), warn_ink); end
    if config.show_damage and chain.tier > 0 and chain.damage then
        add('skillchain', join(chain.absorbed and 'Absorbed ' or 'Chain damage ', tostring(chain.damage)), detail_ink);
    end
    if config.show_multiplier and chain.tier > 0 then
        local multiplier = chains.multiplier(chain.tier, chain.step);
        if multiplier then add('skillchain', join('Step ', tostring(chain.step), ', chain damage ', tostring(floor(multiplier * 100 + 0.5)) .. '% of the closing hit'), detail_ink); end
    end
    if config.show_hold and view.hold then
        add('skillchain', join('Hold your closer: ', view.hold.who, ' is casting ', view.hold.spell), warn_ink);
    end
    if not chain.over then
        if (config.show_yours and #view.yours > 0) or (others and config.show_party and #view.party > 0) or (others and config.show_incoming and #view.incoming > 0) then
            rule(config);
        end
        if config.show_yours then
            local marked = not config.show_best;
            for index = 1, min(#view.yours, config.max_yours) do
                local row = view.yours[index];
                local line = add('skillchain', result_text(row, config), row.ready and text_ink or dim_ink, index == 1 and 'Yours' or nil, detail_ink,
                    result_shapes(row, config));
                line.faded = not row.ready;
                if config.show_icons then line.icon = skill_icon(row.source, row.id); end
                -- The list is highest level first, so the first ready one is the best to use. Your automaton picks its
                -- own weapon skills, so none of them is marked.
                if not marked and row.ready and row.source ~= 'automaton' then line.best, marked = true, true; end
            end
        end
        if others and config.show_party then
            for index = 1, min(#view.party, config.max_party) do
                local row = view.party[index];
                local line = add('skillchain', join(row.who, ': ', result_text(row, config)), row.ready and text_ink or dim_ink, nil, nil,
                    result_shapes(row, config));
                line.faded = not row.ready;
                if config.show_icons then line.icon = skill_icon(row.source, row.id); end
            end
        end
        if others and config.show_incoming then
            for _, row in ipairs(view.incoming) do
                if row.breaks then add('skillchain', join(row.who, ' readies ', row.name, join(': starts it over, ', row.why or 'doesn\'t combine')), warn_ink);
                else
                    local made = config.show_symbols and config.shapes_only and ' >' or join(ARROW, chains.name(row.result));
                    add('skillchain', join(row.who, ' readies ', row.name, made), text_ink, nil, nil, result_shapes(row, config));
                end
            end
        end
    end
    if burst then
        rule(config);
        burst_line(view, chain, burst, s, burst_timed);
    end
    other_lines(view, config, settings, s, now);
    if others and config.show_on_players then
        if #(view.on_players or EMPTY) > 0 then rule(config); end
        for _, other in ipairs(view.on_players or EMPTY) do
            local at, ink = clock(other, config, now);
            add('skillchain', join('On ', other.name or 'you', ': ', chain_title(other)), warn_ink, at, ink);
        end
    end
    return true;
end

local function fill_burst(view, config, s, now, sample)
    local chain = view.chain;
    if not chain or not chain.burst then return false; end
    local detail_ink, dim_ink = theme.u32(s.detail_color or s.text_color), theme.u32(config.dim_color);
    local elements = TYPES[chain.chain] and TYPES[chain.chain].elements or EMPTY;
    if config.show_big then add('burst', nil, nil, nil, nil, elements, 'badge'); end
    add('burst', chains.name(chain.chain), theme.u32(s.label_color or s.text_color), tenths(chain.burst), theme.u32(config.bar_color),
        config.show_elements and elements or nil);
    if config.show_bonus then
        add('burst', join(tostring(chains.bonus(chain.step)), '% more damage, step ', tostring(chain.step)), detail_ink);
    end
    if config.show_count and chain.bursts > 0 then add('burst', join('Bursts so far: ', tostring(chain.bursts)), detail_ink); end
    if config.show_spells then
        for index = 1, min(#view.spells, config.max_spells) do
            local spell = view.spells[index];
            local ink = theme.u32(chains.ELEMENT_COLORS[spell.element] or s.text_color);
            if config.show_fit and not spell.fits then ink = dim_ink; end
            local line = add('burst', config.show_letters and join(chains.ELEMENT_LETTERS[spell.element], ' ', spell.name) or spell.name, ink,
                config.show_fit and join(tenths(spell.cast), 's cast') or nil, detail_ink);
            if config.show_icons then line.icon = skill_icon('spell', spell.id); end
            if config.show_symbols then line.symbol = spell.element; end
        end
    end
    return true;
end

-- The chain list's clocks take the skillchain display's usual colors.
local LIST_COLORS = chains.make('skillchain');
local function fill_list(view, config, s, now)
    local list = view.list or EMPTY;
    if #list == 0 then return false; end
    local text_ink = theme.u32(s.label_color or s.text_color);
    local colors = LIST_COLORS;
    for index = 1, min(#list, config.max_rows) do
        local chain = list[index];
        local at, ink = clock(chain, colors, now);
        local symbols = config.show_symbols and chain_elements(chain) or nil;
        local line = add('chain_list', join(chain.name or 'Mob', ': ', chain_title(chain, config.show_letters)), text_ink, at, ink, symbols);
        if config.show_symbols then line.dot = chain; end
    end
    return true;
end

-- into is the display the lines go in: Chain log's own, or Skillchain's when the log shows there.
local function fill_log(view, config, s, now, sample, settings, into)
    into = into or 'chain_log';
    local log, stats = view.log or EMPTY, view.stats;
    local text_ink, detail_ink = theme.u32(s.label_color or s.text_color), theme.u32(s.detail_color or s.text_color);
    local reset_ink, burst_ink = theme.u32(config.reset_color), theme.u32(config.burst_color);
    if config.show_stats and stats and (stats.windows > 0 or stats.resets > 0) then
        add(into, join('Chains ', tostring(stats.windows), join('  Bursts ', tostring(stats.bursts), '  Resets ', tostring(stats.resets)),
            stats.best > 0 and join('  Best ', tostring(stats.best)) or nil), detail_ink);
    end
    local shown = 0;
    for _, entry in ipairs(log) do
        if shown >= config.max_rows then break; end
        local ago = countdown.time(max(0, now - entry.at));
        if entry.kind == 'chain' then
            local damage = entry.damage and join(entry.absorbed and ' absorbed ' or ' ', tostring(entry.damage)) or '';
            local symbols = config.show_symbols and TYPES[entry.chain] and TYPES[entry.chain].elements or nil;
            local line = add(into, join(entry.actor or 'Someone', ': ', join(entry.skill, ARROW, chains.name(entry.chain)), damage), text_ink, ago, detail_ink, symbols);
            if config.show_icons then line.icon = skill_icon(entry.source, entry.id); end
            shown = shown + 1;
        elseif entry.kind == 'burst' and config.show_bursts then
            local name = entry.category == 4 and chains.skill_name('spell', entry.spell) or 'a burst';
            local line = add(into, join(entry.actor or 'Someone', ' bursts ', name, entry.amount and join(' ', tostring(entry.amount)) or nil), burst_ink, ago, detail_ink);
            if config.show_icons and entry.category == 4 then line.icon = skill_icon('spell', entry.spell); end
            shown = shown + 1;
        elseif entry.kind == 'reset' and config.show_resets then
            local line = add(into, join(entry.actor or 'Someone', ': ', entry.skill, join(' started it over, ', entry.reason or 'doesn\'t combine')), reset_ink, ago, detail_ink);
            if config.show_icons then line.icon = skill_icon(entry.source, entry.id); end
            shown = shown + 1;
        end
    end
    return counts[into] and counts[into] > 0;
end

local FILLS = { skillchain = fill_skillchain, burst = fill_burst, chain_list = fill_list, chain_log = fill_log };

-- The bar under the chain: the wait in the wait color, then the window, the time gone marked.
local function bar(list, chain, config, s, x, y, width, height, now)
    local span = max(0.1, chain.ends_at - (chain.open_at - chains.WAIT - chains.EARLY_MARGIN));
    local start = chain.open_at - chains.WAIT - chains.EARLY_MARGIN;
    corner[1], corner[2], far[1], far[2] = x, y, x + width, y + height;
    list:AddRectFilled(corner, far, theme.u32(s.track_color or { 0.2, 0.2, 0.2, 1 }, s.opacity), 2);
    local wait_end = x + width * min(1, (chain.open_at - start) / span);
    local go_end = x + width * min(1, max(0, (chain.close_at - start) / span));
    far[1] = wait_end;
    list:AddRectFilled(corner, far, theme.u32(config.wait_color, 0.55), 2);
    corner[1], far[1] = wait_end, go_end;
    if go_end > wait_end then list:AddRectFilled(corner, far, theme.u32(config.go_color, 0.55), 0); end
    local at = x + width * min(1, max(0, (now - start) / span));
    corner[1], far[1] = at - 1, at + 1;
    list:AddRectFilled(corner, far, theme.u32(s.title_color), 0);
end

-- The elements' shapes, drawn here so nothing is bundled: fire a flame, ice a snowflake, wind three gusts, earth a block,
-- thunder a bolt, water a drop, light a sun and dark a ring round a dot. Each is drawn round cx, cy at radius r.
local point_a, point_b, point_c = { 0, 0 }, { 0, 0 }, { 0, 0 };
local function line_to(list, x1, y1, x2, y2, ink, thickness)
    point_a[1], point_a[2], point_b[1], point_b[2] = x1, y1, x2, y2;
    list:AddLine(point_a, point_b, ink, thickness);
end
local function dot(list, cx, cy, radius, ink, hollow, thickness)
    corner[1], corner[2], far[1], far[2] = cx - radius, cy - radius, cx + radius, cy + radius;
    if hollow then list:AddRect(corner, far, ink, radius, 0, thickness or 1);
    else list:AddRectFilled(corner, far, ink, radius); end
end
local function triangle(list, x1, y1, x2, y2, x3, y3, ink)
    point_a[1], point_a[2], point_b[1], point_b[2], point_c[1], point_c[2] = x1, y1, x2, y2, x3, y3;
    list:AddTriangleFilled(point_a, point_b, point_c, ink);
end
local SQRT3 = math.sqrt(3) / 2;
local SHAPES = {
    function(list, cx, cy, r, ink, thick) -- fire
        triangle(list, cx, cy - r, cx + r * 0.8, cy + r * 0.8, cx - r * 0.8, cy + r * 0.8, ink);
    end,
    function(list, cx, cy, r, ink, thick) -- ice
        line_to(list, cx, cy - r, cx, cy + r, ink, thick);
        line_to(list, cx - r * SQRT3, cy - r / 2, cx + r * SQRT3, cy + r / 2, ink, thick);
        line_to(list, cx - r * SQRT3, cy + r / 2, cx + r * SQRT3, cy - r / 2, ink, thick);
    end,
    function(list, cx, cy, r, ink, thick) -- wind
        line_to(list, cx - r, cy - r * 0.6, cx + r * 0.5, cy - r * 0.6, ink, thick);
        line_to(list, cx - r * 0.5, cy, cx + r, cy, ink, thick);
        line_to(list, cx - r, cy + r * 0.6, cx + r * 0.5, cy + r * 0.6, ink, thick);
    end,
    function(list, cx, cy, r, ink, thick) -- earth
        corner[1], corner[2], far[1], far[2] = cx - r * 0.8, cy - r * 0.8, cx + r * 0.8, cy + r * 0.8;
        list:AddRectFilled(corner, far, ink, 0);
    end,
    function(list, cx, cy, r, ink, thick) -- thunder
        line_to(list, cx + r * 0.4, cy - r, cx - r * 0.4, cy, ink, thick);
        line_to(list, cx - r * 0.4, cy, cx + r * 0.4, cy, ink, thick);
        line_to(list, cx + r * 0.4, cy, cx - r * 0.4, cy + r, ink, thick);
    end,
    function(list, cx, cy, r, ink, thick) -- water
        dot(list, cx, cy + r * 0.3, r * 0.65, ink);
        triangle(list, cx, cy - r, cx + r * 0.6, cy + r * 0.1, cx - r * 0.6, cy + r * 0.1, ink);
    end,
    function(list, cx, cy, r, ink, thick) -- light
        dot(list, cx, cy, r * 0.5, ink);
        line_to(list, cx, cy - r, cx, cy - r * 0.7, ink, thick);
        line_to(list, cx, cy + r * 0.7, cx, cy + r, ink, thick);
        line_to(list, cx - r, cy, cx - r * 0.7, cy, ink, thick);
        line_to(list, cx + r * 0.7, cy, cx + r, cy, ink, thick);
    end,
    function(list, cx, cy, r, ink, thick) -- dark
        dot(list, cx, cy, r * 0.85, ink, true, thick);
        dot(list, cx, cy, r * 0.3, ink);
    end,
};
local function symbol(list, element, x, y, size, alpha)
    local shape = SHAPES[element];
    if not shape then return; end
    shape(list, x + size / 2, y + size / 2, size * 0.45, theme.u32(chains.ELEMENT_COLORS[element], alpha), max(1, size / 8));
end

-- The chain's color: gold for Light, purple for Darkness, else its first element's.
local LIGHT, DARK = { 1, 0.84, 0.3, 1 }, { 0.68, 0.45, 1, 1 };
local function chain_color(chain)
    local info = TYPES[chain.chain];
    if not info then return nil; end
    if info.level >= 3 then return (chain.chain == 13 or chain.chain == 15) and LIGHT or DARK; end
    return chains.ELEMENT_COLORS[info.elements[1]];
end

-- Five dots, as many filled as the chain's steps, in its color.
local function steps(list, chain, s, x, y, height)
    local color = chain_color(chain) or s.text_color;
    local radius = height / 2;
    for index = 1, 5 do
        local filled = index <= (chain.step or 0);
        dot(list, x + radius + (index - 1) * height * 1.6, y + radius, radius, theme.u32(color, filled and 1 or 0.45), not filled, 1);
    end
end

-- The border: none for a level 1 chain, a thin one in its color for level 2 and a bright one for Light and Darkness,
-- with a flash out from the box for the first moments after a step forms.
local FLASH = 0.6;
local function glow(list, chain, x, y, width, height, scale, now)
    if not chain or chain.over or (chain.tier or 0) < 2 then return; end
    local color = chain_color(chain);
    if not color then return; end
    local strong = chain.tier >= 3;
    corner[1], corner[2], far[1], far[2] = x + 1, y + 1, x + width - 1, y + height - 1;
    list:AddRect(corner, far, theme.u32(color, strong and 0.95 or 0.6), 4 * scale, 0, (strong and 2.5 or 1.5) * scale);
    local since = now - (chain.open_at - chains.WAIT - chains.EARLY_MARGIN);
    if since >= 0 and since < FLASH then
        local spread = (since / FLASH) * 6 * scale;
        corner[1], corner[2], far[1], far[2] = x - spread, y - spread, x + width + spread, y + height + spread;
        list:AddRect(corner, far, theme.u32(color, 0.8 * (1 - since / FLASH)), 6 * scale, 0, 2 * scale);
    end
end

-- The level's tag: Lv and the level in the chain's color on a rounded tag. Returns its width.
local TAGS = { 'Lv 1', 'Lv 2', 'Lv 3', 'Lv 4' };
local tag_fill = { 0, 0, 0, 0.45 };
local function tag_width(chain, size, scale)
    local text = TAGS[chain.tier];
    if not text then return 0; end
    local text_size = max(8, floor(size * 0.8 + 0.5));
    return metrics.width(look.font, text, text_size, text_size) + 10 * scale, text, text_size;
end
local function tag(list, chain, x, y, size, scale)
    local width, text, text_size = tag_width(chain, size, scale);
    if not text then return 0; end
    local color = chain_color(chain) or { 1, 1, 1, 1 };
    local text_width, height = width - 10 * scale, size + 2 * scale;
    corner[1], corner[2], far[1], far[2] = x, y, x + width, y + height;
    list:AddRectFilled(corner, far, theme.u32(tag_fill), height / 2);
    list:AddRect(corner, far, theme.u32(color), height / 2, 0, 1);
    box.text(list, look, text, x + 5 * scale, y + (height - text_size) / 2 - scale, text_size, theme.u32(color), text_width + 2);
    return width;
end

-- The ring on the big badge: an arc from the top, clockwise, as long as the share of the window left.
local RING_SEGMENTS = 48;
local function ring(list, cx, cy, radius, share, thickness, ink)
    local count = max(1, floor(RING_SEGMENTS * share + 0.5));
    local step = share * 2 * math.pi / count;
    local angle = -math.pi / 2;
    for _ = 1, count do
        local next_angle = angle + step;
        line_to(list, cx + math.cos(angle) * radius, cy + math.sin(angle) * radius,
            cx + math.cos(next_angle) * radius, cy + math.sin(next_angle) * radius, ink, thickness);
        angle = next_angle;
    end
end

-- The big burst badge: a square split into the burst elements' colors with the time left on it. It fades in as the
-- window opens and, over the last 3 seconds, pulses harder as the time runs out. It is drawn a little under its room
-- so the pulse fits.
local FADE_IN, PULSE_FROM, PULSE_HZ, PULSE_FADE, PULSE_GROW = 0.25, 3, 3, 0.5, 0.08;
local shadow_ink;
local function big_badge(list, chain, elements, config, s, x, y, width, room, now)
    local opened = chain.open_at - chains.WAIT - chains.EARLY_MARGIN;
    local alpha, grow = min(1, max(0, (now - opened) / FADE_IN)), 1;
    local left = chain.burst or 0;
    if left < PULSE_FROM then
        local strength = 1 - left / PULSE_FROM;
        local wave = (math.sin(now * PULSE_HZ * 2 * math.pi) + 1) / 2;
        alpha, grow = alpha * (1 - PULSE_FADE * strength * wave), 1 + PULSE_GROW * strength * wave;
    end
    local side = room / (1 + PULSE_GROW) * grow;
    local center_x, center_y = x + width / 2, y + room / 2;
    local count = max(1, #elements);
    local strip = side / count;
    corner[2], far[2] = center_y - side / 2, center_y + side / 2;
    for index = 1, count do
        corner[1] = center_x - side / 2 + (index - 1) * strip;
        far[1] = corner[1] + strip;
        list:AddRectFilled(corner, far, theme.u32(chains.ELEMENT_COLORS[elements[index]] or s.text_color, alpha), 0);
    end
    if config.show_symbols then
        -- Each element's shape in black at the foot of its strip.
        local mark = min(strip * 0.6, side * 0.22);
        for index = 1, count do
            local shape = SHAPES[elements[index]];
            if shape then
                local cx = center_x - side / 2 + (index - 0.5) * strip;
                shape(list, cx, center_y + side / 2 - mark * 0.75, mark * 0.45, theme.u32({ 0, 0, 0, 1 }, alpha * 0.75), max(1, mark / 8));
            end
        end
    end
    corner[1], far[1] = center_x - side / 2, center_x + side / 2;
    list:AddRect(corner, far, theme.u32({ 0, 0, 0, 1 }, alpha * 0.8), 0, 0, 2);
    if config.show_ring then
        local share = min(1, max(0, left / max(0.1, chain.ends_at - opened)));
        if share > 0 then
            local thickness = max(2, side * 0.05);
            ring(list, center_x, center_y, side * 0.4, share, thickness + 2, theme.u32({ 0, 0, 0, 1 }, alpha * 0.6));
            ring(list, center_x, center_y, side * 0.4, share, thickness, theme.u32({ 1, 1, 1, 1 }, alpha * 0.9));
        end
    end
    local text = tenths(left);
    local size = max(10, floor(room * 0.36 + 0.5));
    local text_width = metrics.width(look.font, text, size, size);
    local text_x, text_y = center_x - text_width / 2, center_y - size / 2 - 2;
    shadow_ink = shadow_ink or theme.u32({ 0, 0, 0, 0.85 });
    box.text(list, look, text, text_x + 2, text_y + 2, size, shadow_ink, text_width + 2);
    box.text(list, look, text, text_x, text_y, size, theme.u32({ 1, 1, 1, 1 }, max(0.6, alpha)), text_width + 2);
end

-- The flash as the window opens, the best closer's gold, and how long the damage floats.
local CUE, FLOAT, FLOAT_IN = 0.8, 1.2, 0.15;
local BEST = { 1, 0.84, 0.3, 1 };
local float_shadow = { 0, 0, 0, 0.85 };

-- The chain's damage as it forms: it rises from under the first line at the right and fades, in the chain's color, or
-- dimmed with absorbed when the mob took it.
local function float_damage(list, chain, config, s, right, y, font_size, line, now)
    if not chain or (chain.tier or 0) == 0 or not chain.damage then return; end
    local since = now - (chain.open_at - chains.WAIT - chains.EARLY_MARGIN);
    if since < 0 or since >= FLOAT then return; end
    local alpha = since < FLOAT_IN and since / FLOAT_IN or 1 - (since - FLOAT_IN) / (FLOAT - FLOAT_IN);
    local text = chain.absorbed and join('absorbed ', tostring(chain.damage)) or tostring(chain.damage);
    local size = floor(font_size * 1.4 + 0.5);
    local width = metrics.width(look.font, text, size, size);
    local top = y - (since / FLOAT) * line * 1.5;
    local color = chain.absorbed and config.dim_color or chain_color(chain) or s.text_color;
    float_shadow[4] = 0.85 * alpha;
    box.text(list, look, text, right - width + 1, top + 1, size, theme.u32(float_shadow), width + 2);
    box.text(list, look, text, right - width, top, size, theme.u32(color, alpha), width + 2);
end

-- A plain line too long for its row, cut at spaces into rows: the first beside any time at the right, the rest the
-- whole width. A word longer than a row is cut at the edge. Worked out once for each text, font, size and room, and the
-- kept rows are let go after 256 texts.
local wraps, wrap_count = {}, 0;
local function rows(text, font, size, first, rest)
    local held = wraps[text];
    if held and held.font == font and held.size == size and held.first == first and held.rest == rest then return held; end
    if not held then
        if wrap_count >= 256 then wraps, wrap_count = {}, 0; end
        held, wrap_count = {}, wrap_count + 1;
        wraps[text] = held;
    end
    held.font, held.size, held.first, held.rest = font, size, first, rest;
    local count, start, room, length = 0, 1, first, #text;
    while start <= length do
        local stop, at = nil, start;
        while true do
            local space = text:find(' ', at, true);
            local finish = space and space - 1 or length;
            if stop and metrics.width(font, text:sub(start, finish), size, size) > room then break; end
            stop = finish;
            if not space then break; end
            at = space + 1;
        end
        count = count + 1;
        held[count] = text:sub(start, stop);
        start, room = stop + 2, rest;
    end
    held.count = count;
    return held;
end

-- A line's rows when it is plain text too long for its row, else nil. inner is the width inside the box's margins.
local function line_rows(item, inner, font_size, config, scale)
    if item.icon or item.symbol or item.dot or item.spells or item.elements or item.pill then return nil; end
    local first = inner;
    if item.right then first = first - countdown.measure(look.font, item.right, font_size, config) - 8 * scale; end
    if metrics.width(look.font, item.text, font_size, font_size) <= first then return nil; end
    return rows(item.text, look.font, font_size, first, inner);
end

-- Draws one display. Returns the chain under the mouse, for its tooltip.
local function draw_one(id, view, settings, now, callbacks, moving)
    local config, frame = settings[id], frames[id];
    if type(config) ~= 'table' or not config.enabled then frame:cancel(); return nil; end
    if FOLDS[id] and combined(settings, id) then frame:cancel(); return nil; end
    if not config.preview and not moving.editing and not conditions.shown(id) then frame:cancel(); return nil; end
    local s = settings.style;
    local scale = s.scale;
    local font_size = s.font_size * scale;
    local line = font_size + 4 * scale;
    local bar_height = max(4, floor(font_size * 0.35 + 0.5));
    local badge_height = (config.big_size or 96) * scale;
    local steps_height = max(5, floor(font_size * 0.45 + 0.5));
    local rule_height = max(3, floor(5 * scale + 0.5));
    counts[id] = 0;
    local source = config.preview and chains.samples(now) or view or EMPTY;
    local shown = FILLS[id](source, config, s, now, config.preview, settings);
    -- The chain log under Skillchain's other parts, by its own ticks, while it shows there.
    if id == 'skillchain' and combined(settings, 'chain_log') then
        local before = counts.skillchain;
        local log = settings.chain_log;
        if before > 0 then rule(config); end
        if fill_log(source, log, s, now, nil, settings, 'skillchain') then shown = true; end
        -- A line with nothing after it goes.
        if counts.skillchain > before and pools.skillchain[counts.skillchain].dim == 'rule' then counts.skillchain = counts.skillchain - 1; end
    end
    local count = counts[id];
    local heading = config.show_heading and not s.minimal and ((s.title_size > 0 and s.title_size or s.font_size) + 10) * scale or 4 * scale;
    local wanted = heading + 6 * scale;
    -- A long plain line takes a row for each part it wraps into, at the width the box has.
    look.font = s.font;
    local inner = min(config.width, moving.screen_width) - 16 * scale;
    for index = 1, count do
        local item = pools[id][index];
        local dim = item.dim;
        local badge = item.config and (item.config.big_size or 96) * scale or badge_height;
        local wrapped = not (dim == 'bar' or dim == 'badge' or dim == 'steps' or dim == 'rule') and line_rows(item, inner, font_size, config, scale);
        wanted = wanted + (dim == 'bar' and bar_height + 4 * scale or dim == 'badge' and badge + 6 * scale
            or dim == 'steps' and (item.right and line or steps_height + 4 * scale) or dim == 'rule' and rule_height
            or line * (wrapped and wrapped.count or 1));
    end
    if count == 0 then wanted = wanted + line; end
    local rect, movable = frame:place(config, settings, callbacks, moving, wanted, shown, chains.MIN_WIDTH);
    if not rect then return nil; end
    look.font = s.font;
    fonts.push(look.font, font_size);
    local hovered;
    local list = frame:open(rect, movable, s, config.preview);
    -- The flash as the wait ends: how strong it is now, 0 once it is over.
    local cue = 0;
    local chain = source.chain;
    if id == 'skillchain' and config.show_go_cue and chain and not chain.over and not chain.wait and chain.go then
        local since = now - chain.open_at;
        if since >= 0 and since < CUE then cue = 1 - since / CUE; end
    end
    if list then
        local x, y, width = rect.x, rect.y, rect.width;
        local bottom = y + rect.height + 0.001;
        if config.show_heading and not s.minimal then
            local size = (s.title_size > 0 and s.title_size or s.font_size) * scale;
            box.text(list, look, config.preview and SAMPLE_LABELS[id] or LABELS[id], x + 8 * scale, y + 4 * scale, size, theme.u32(s.title_color), width - 16 * scale);
        end
        local left, right = x + 8 * scale, x + width - 8 * scale;
        local top = y + heading;
        for index = 1, count do
            local item = pools[id][index];
            if item.dim == 'bar' then
                if top + bar_height > bottom then break; end
                bar(list, source.chain, config, s, left, top + 1, right - left, bar_height, now);
                if cue > 0 then
                    corner[1], corner[2], far[1], far[2] = left, top + 1, right, top + 1 + bar_height;
                    list:AddRectFilled(corner, far, theme.u32(config.go_color, 0.7 * cue), 2);
                end
                top = top + bar_height + 4 * scale;
            elseif item.dim == 'steps' then
                if item.right then
                    -- The dots with the burst's time left at the right, on a row as tall as a line.
                    if top + line > bottom then break; end
                    steps(list, source.chain, s, left, top + (line - steps_height) / 2, steps_height);
                    local right_width = countdown.measure(look.font, item.right, font_size, config);
                    countdown.draw(list, look.font, item.right, right - right_width, top + 2 * scale, font_size, item.right_ink, config, false, box.point);
                    top = top + line;
                else
                    if top + steps_height > bottom then break; end
                    steps(list, source.chain, s, left, top + 1, steps_height);
                    top = top + steps_height + 4 * scale;
                end
            elseif item.dim == 'rule' then
                if top + rule_height > bottom then break; end
                corner[1], corner[2], far[1], far[2] = left, top + floor(rule_height / 2), right, top + floor(rule_height / 2) + 1;
                list:AddRectFilled(corner, far, theme.u32(s.detail_color or s.text_color, 0.25), 0);
                top = top + rule_height;
            elseif item.dim == 'badge' then
                local height = item.config and (item.config.big_size or 96) * scale or badge_height;
                if top + height > bottom then break; end
                big_badge(list, source.chain, item.elements, item.config or config, s, left, top + 2 * scale, right - left, height, now);
                top = top + height + 6 * scale;
            else
                if top + line > bottom then break; end
                local wrapped = line_rows(item, right - left, font_size, config, scale);
                local tall = line * (wrapped and wrapped.count or 1);
                if item.best then
                    corner[1], corner[2], far[1], far[2] = left - 4 * scale, top, right + 4 * scale, top + tall;
                    list:AddRectFilled(corner, far, theme.u32(BEST, 0.16), 3 * scale);
                    list:AddRect(corner, far, theme.u32(BEST, 0.55), 3 * scale, 0, 1);
                end
                if item.title and cue > 0 then
                    corner[1], corner[2], far[1], far[2] = left - 4 * scale, top, right + 4 * scale, top + tall;
                    list:AddRectFilled(corner, far, theme.u32(config.go_color, 0.35 * cue), 3 * scale);
                end
                local right_width = 0;
                if item.right then
                    right_width = countdown.measure(look.font, item.right, font_size, config);
                    countdown.draw(list, look.font, item.right, right - right_width, top + 2 * scale, font_size, item.right_ink, config, false, box.point);
                end
                local room = right - left - (right_width > 0 and right_width + 8 * scale or 0);
                local text_x = left;
                -- The skill's icon, then the element's shape, each a square as tall as the text, in front of it.
                local mark = font_size + 2 * scale;
                if item.icon then
                    recast_icons.draw(list, item.icon, s.recast_icon_art, text_x, top + scale, mark, 1);
                    text_x, room = text_x + mark + 4 * scale, room - mark - 4 * scale;
                end
                if item.symbol then
                    symbol(list, item.symbol, text_x, top + scale, mark, 1);
                    text_x, room = text_x + mark + 4 * scale, room - mark - 4 * scale;
                end
                if item.dot then
                    local color = item.dot.tier > 0 and chain_color(item.dot) or s.detail_color or s.text_color;
                    dot(list, text_x + mark * 0.3, top + scale + mark / 2, mark * 0.28, theme.u32(color));
                    text_x, room = text_x + mark * 0.6 + 4 * scale, room - mark * 0.6 - 4 * scale;
                end
                if item.spells then
                    -- The burst's words, then each spell as its icon, or its name in its element's color. A spell
                    -- that wouldn't land in time is dimmed.
                    local name_width = min(metrics.width(look.font, item.text, font_size, font_size), room);
                    box.text(list, look, item.text, text_x, top + 2 * scale, font_size, item.ink, name_width + 1);
                    local limit = text_x + room;
                    text_x = text_x + name_width + 8 * scale;
                    for index = 1, item.spells.count do
                        local spell = item.spells[index];
                        local drawn = false;
                        if spell.icon then
                            if text_x + mark > limit then break; end
                            drawn = recast_icons.draw(list, spell.icon, s.recast_icon_art, text_x, top + scale, mark, spell.dim and 0.4 or 1);
                            if drawn then text_x = text_x + mark + 4 * scale; end
                        end
                        if not drawn then
                            local word_width = metrics.width(look.font, spell.name, font_size, font_size);
                            if text_x + word_width > limit then break; end
                            box.text(list, look, spell.name, text_x, top + 2 * scale, font_size, spell.ink, word_width + 1);
                            text_x = text_x + word_width + 8 * scale;
                        end
                    end
                elseif item.elements or item.pill then
                    -- The level's tag and the elements after the chain's name. The tag and the shapes keep their room
                    -- and the name is cut short; element names come after the name, as room allows.
                    local kept = item.pill and tag_width(item.pill, font_size, scale) + 6 * scale or 0;
                    if config.show_symbols and item.elements then kept = kept + #item.elements * (mark + 4 * scale); end
                    local name_width = min(metrics.width(look.font, item.text, font_size, font_size), max(0, room - (kept > 0 and kept + 10 * scale or 0)));
                    box.text(list, look, item.text, text_x, top + 2 * scale, font_size, item.ink, name_width + 1);
                    local limit = text_x + room;
                    text_x = text_x + name_width + 10 * scale;
                    if item.pill then
                        text_x = text_x + tag(list, item.pill, text_x, top + scale, font_size, scale) + 6 * scale;
                    end
                    if config.show_symbols then
                        -- As shapes, each in its own color.
                        for _, element in ipairs(item.elements or EMPTY) do
                            if text_x + mark > limit then break; end
                            symbol(list, element, text_x, top + scale, mark, item.faded and 0.45 or 1);
                            text_x = text_x + mark + 4 * scale;
                        end
                    end
                    for _, element in ipairs((config.show_symbols or not item.elements) and EMPTY or item.elements) do
                        local word = config.show_letters and chains.ELEMENT_LETTERS[element] or chains.ELEMENTS[element];
                        local word_width = metrics.width(look.font, word, font_size, font_size);
                        if text_x + word_width > limit then break; end
                        box.text(list, look, word, text_x, top + 2 * scale, font_size, theme.u32(chains.ELEMENT_COLORS[element]), word_width + 1);
                        text_x = text_x + word_width + 8 * scale;
                    end
                elseif wrapped then
                    for row = 1, wrapped.count do
                        if row > 1 then
                            if top + 2 * line > bottom then break; end
                            top = top + line;
                        end
                        box.text(list, look, wrapped[row], text_x, top + 2 * scale, font_size, item.ink, row == 1 and room or right - left);
                    end
                else
                    box.text(list, look, item.text, text_x, top + 2 * scale, font_size, item.ink, room);
                end
                top = top + line;
            end
        end
        if id == 'skillchain' and config.show_glow then glow(list, source.chain, x, y, width, rect.height, scale, now); end
        if id == 'skillchain' and config.show_float then float_damage(list, chain, config, s, right, y + heading + line, font_size, line, now); end
        if source.chain and (id == 'skillchain' or id == 'burst') and box.over(moving, movable, x, y, width, rect.height) then hovered = source.chain; end
    end
    frame:close(list, rect, movable, s, config.preview, config);
    fonts.pop();
    return hovered;
end

-- The badge: the chain's name and its time over the mob followed, above its overhead icons, while those show the mob.
local function draw_badge(view, settings, now)
    local config = settings.skillchain;
    local chain = view and view.chain;
    if not config.enabled or not config.show_badge or not chain or config.preview then return; end
    local plan = require('core.overhead').plan;
    if not plan.valid then return; end
    local unit;
    for index = 1, plan.count do
        if plan.units[index].id == chain.target then unit = plan.units[index]; break; end
    end
    if not unit then return; end
    local list = require('imgui').GetBackgroundDrawList();
    if not list then return; end
    local s = settings.style;
    local size = max(10, floor(s.font_size * (plan.ui or 1) + 0.5));
    local text = chain.tier > 0 and chains.name(chain.chain) or 'Opened';
    local at, ink = clock(chain, config, now);
    local label = join(text, '  ', at);
    look.font = s.font;
    fonts.push(look.font, size);
    local text_width = metrics.width(look.font, label, size, size);
    local elements = config.show_symbols and chain_elements(chain) or EMPTY;
    local width = text_width + (#elements > 0 and #elements * (size + 2) + 4 or 0);
    local dots = config.show_steps and chain.tier > 0;
    local dot_size = max(5, floor(size * 0.45 + 0.5));
    local height = size + (dots and dot_size + 4 or 0);
    local x, y = (unit.anchor_x or unit.x) - width / 2, (unit.anchor_y or unit.y) - (unit.size or size) - height - 8;
    corner[1], corner[2], far[1], far[2] = x - 4, y - 2, x + width + 4, y + height + 4;
    list:AddRectFilled(corner, far, theme.u32({ 0, 0, 0, 0.55 }), 3);
    box.text(list, look, label, x, y, size, chain.tier > 0 and ink or theme.u32(s.text_color), text_width + 2);
    local at_x = x + text_width + 4;
    for _, element in ipairs(elements) do
        symbol(list, element, at_x, y, size, 1);
        at_x = at_x + size + 2;
    end
    if dots then steps(list, chain, s, x + (width - dot_size * 7.4) / 2, y + size + 3, dot_size); end
    fonts.pop();
end

-- Draws the four displays and the badge. Returns the chain under the mouse, for its tooltip.
function display.draw(view, settings, now, callbacks, moving)
    local chain_view = view and view.skillchains;
    local hovered;
    for _, id in ipairs(chains.IDS) do
        local over = draw_one(id, chain_view, settings, now, callbacks, moving);
        hovered = hovered or over;
    end
    draw_badge(chain_view, settings, now);
    return hovered;
end

return display;
