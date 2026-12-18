-- The editor of the skillchain displays (settings.skillchain, settings.burst, settings.chain_list, settings.chain_log),
-- one page on the panel frame. Its Show tab has Skillchain's rows, then a fold each for Magic burst, Chain list and Chain
-- log, every row bound to its own display's settings. It also holds the alerts and Plan a chain, which works a chain out
-- step by step from the weapon skills picked, by the same rule the tracker uses (core/skillchains.lua). The header and
-- the Size and place and When to show tabs change the display picked under Editing, which lists Skillchain and each of
-- the others that has a display of its own.
local conditions_ui = require('ui.condition_settings');
local frame = require('ui.panel_frame');
local chains = require('core.skillchains');
local controls = require('ui.controls');
local skin = require('ui.client_skin');
local rows = require('ui.panel_rows');
local DATA = require('data.skillchains');
local page = {};

local function color_of(id, key) local fresh = chains.make(id); return function() return fresh[key]; end; end;

local function header_of(id, help, samples)
    return {
        frame.line(nil, nil, {
            frame.tick('On', 'enabled', help .. ' Turning it off ends its samples.', {
                tag = '_display', find = 'Show this display', alias = 'Show ' .. chains.NAMES[id] .. ' display Show this panel display',
                write = function(c, on)
                    c.p.enabled = on;
                    if not on then c.p.preview = false; end;
                end }),
            rows.samples(samples, function(c) return c.p.enabled; end, { alias = 'Sample displays' }),
            frame.lock_row,
        }),
    };
end;

-- Plan a chain: up to four skills in turn, each one's result under it. It is kept for this session only. Its lists
-- hold the weapon skills, the avatars' blood pacts and the automaton's weapon skills. Weapon skills, blood pacts and
-- monster moves have ids that never meet (1 to 255, 513 up, 1940 up), so a step keeps the id alone.
local plan = { 0, 0, 0, 0 };
local mine_only = { true };
-- The automaton's weapon skills by their monster move, the ones there by 2007-11-19: all came with Puppetmaster.
-- Bone Crusher, Armor Piercer and Magic Mortar came in the 2008-03-11 update, so they're left out.
-- Source: http://www.playonline.com/pcd/update/ff11/20080311bgyko2/detail.html
-- Source: https://wiki.ffo.jp/html/14821.html
local AUTOMATON = { 1940, 1941, 1942, 1943, 2065, 2066, 2067 };
-- Each avatar's summoning spell, for whether you have its pacts.
local AVATAR_SPELLS = { Carbuncle = 296, Fenrir = 297, Ifrit = 288, Titan = 289, Leviathan = 290, Garuda = 291, Shiva = 292,
    Ramuh = 293, Diabolos = 304 };
local SMN, PUP = 15, 18;
local all_skills, by_id;
local function skill_list()
    if all_skills then return all_skills; end;
    all_skills, by_id = {}, {};
    for id, row in pairs(DATA.weaponskills) do all_skills[#all_skills + 1] = { id = id, name = row.name, properties = row.properties }; end;
    for id, row in pairs(DATA.pet_skills) do
        all_skills[#all_skills + 1] = { id = id, name = row.name .. ' (' .. row.avatar .. ')', properties = row.properties,
            avatar = row.avatar, level = row.level };
    end;
    for _, id in ipairs(AUTOMATON) do
        local properties = DATA.mob_skills[id];
        if properties then
            all_skills[#all_skills + 1] = { id = id, name = chains.skill_name('automaton', id), properties = properties,
                automaton = true };
        end;
    end;
    table.sort(all_skills, function(a, b) return a.name < b.name; end);
    for _, skill in ipairs(all_skills) do by_id[skill.id] = skill; end;
    return all_skills;
end;
-- Whether you have a skill: a weapon skill you've learned, a pact of an avatar you have at your Summoner level, main or
-- support, or any automaton weapon skill while Puppetmaster is your main or support job, as the game doesn't say which
-- ones your automaton knows.
local function has(skill)
    local player = AshitaCore and AshitaCore:GetMemoryManager():GetPlayer();
    if not player then return false; end;
    if skill.automaton then return player:GetMainJob() == PUP or player:GetSubJob() == PUP; end;
    if not skill.avatar then return player:HasWeaponSkill(skill.id) == true; end;
    local level = player:GetMainJob() == SMN and player:GetMainJobLevel() or player:GetSubJob() == SMN and player:GetSubJobLevel() or 0;
    local spell = AVATAR_SPELLS[skill.avatar];
    return level >= skill.level and spell ~= nil and player:HasSpell(spell) == true;
end;
local function property_names(properties)
    local names = {};
    for _, property in ipairs(properties or {}) do names[#names + 1] = DATA.types[property].name; end;
    return table.concat(names, ', ');
end;

local function draw_planner(imgui, c, item)
    if imgui.Checkbox('Only skills I have##chain_plan_mine', mine_only) then plan[1], plan[2], plan[3], plan[4] = 0, 0, 0, 0; end;
    frame.lit(c, item);
    c.tip(item.help);
    local state;
    for step = 1, 4 do
        if step > 1 and plan[step - 1] == 0 then break; end;
        skill_list();
        local picked = by_id[plan[step]];
        controls.label(imgui, step == 1 and 'Opener' or 'Step ' .. step);
        imgui.SetNextItemWidth(-1);
        skin.prepare_menu(imgui, c.look);
        if imgui.BeginCombo('##chain_plan_' .. step, picked and picked.name or 'Choose a skill') then
            skin.menu(imgui, c.look, 'popup');
            if imgui.Selectable('None##chain_plan_none_' .. step, plan[step] == 0) then
                for later = step, 4 do plan[later] = 0; end;
            end;
            for _, skill in ipairs(skill_list()) do
                if not mine_only[1] or has(skill) then
                    -- After the opener, what would chain comes with its result.
                    local made = state and chains.combine(chains.held(state), skill.properties);
                    local label = made and skill.name .. '  > ' .. chains.name(made) or skill.name;
                    if (step == 1 or made or not mine_only[1]) and imgui.Selectable(label .. '##chain_plan_' .. step .. '_' .. skill.id, plan[step] == skill.id) then
                        plan[step] = skill.id;
                        for later = step + 1, 4 do plan[later] = 0; end;
                    end;
                end;
            end;
            imgui.EndCombo();
        end;
        picked = by_id[plan[step]];
        if not picked then break; end;
        if not state then
            state = { tier = 0, properties = picked.properties, step = 0 };
            imgui.TextUnformatted('Opens with ' .. property_names(picked.properties) .. '.');
        else
            local made = chains.combine(chains.held(state), picked.properties);
            if made and state.tier < 4 then
                state = { tier = chains.level(made), chain = made, step = state.step + 1 };
                local multiplier = chains.multiplier(state.tier, state.step);
                imgui.TextUnformatted(chains.name(made) .. ', step ' .. state.step .. '. Bursts ' .. chains.bonus(state.step) .. ' percent more, chain damage '
                    .. math.floor(multiplier * 100 + 0.5) .. ' percent of the closing hit.');
            else
                state = { tier = 0, properties = picked.properties, step = 0 };
                imgui.TextUnformatted('No chain. It starts a new one with ' .. property_names(picked.properties) .. '.');
            end;
        end;
    end;
    if state and state.tier > 0 then
        local window = math.max(chains.WAIT, chains.OPEN - state.step) - chains.WAIT;
        imgui.TextUnformatted(('Next step: from 3 seconds to %d seconds after this one.'):format(chains.WAIT + window));
    end;
end;

local function alerts_off(c) return not c.s.alerts.enabled or c.s.alerts.muted; end;

local skillchain_rows = {
    frame.radio('Follow', 'follow', { 'target', 'battle' }, { target = 'My target', battle = 'My target, or my party\'s newest chain' },
        'Which mob the display shows. The second falls back to the newest chain on any mob when you target none.'),
    frame.tick('Show the timer', 'show_timer', 'Wait while it\'s too early, then Go with the time left to make the next step, and a bar of the window.'),
    frame.tick('Show the skills it came from', 'show_route', 'Each skill in the chain so far, in order.'),
    frame.tick('Name the skill in place of the mob', 'name_skill', 'The first line starts with the last skill that landed in place of the mob, like Vorpal Thrust: Compression in place of Lesser Colibri: Opened: Compression, or Transfixion: Distortion once a chain forms. It starts off.'),
    frame.tick('Show why it started over', 'show_reason', 'When a skill lands too early or doesn\'t combine, it starts a new chain. This says which it was, for a few seconds.'),
    frame.tick('Show the chain\'s damage', 'show_damage', 'The damage the last chain did, or that the mob absorbed it.'),
    frame.tick('Only show mine', 'only_mine', 'Only what you can add to the chain: your closers and your spells that burst. The party\'s closers, the skills others ready and the chains on players are left out, whatever their own ticks say. It starts off.'),
    frame.tick('Show what my weapon skills make', 'show_yours', 'Your weapon skills that continue the chain and what each makes, the best first. Dimmed under 1000 TP. Blue magic you have set shows under Chain Affinity. Your avatar\'s blood pacts show while it\'s out, dimmed while Blood Pact: Rage is on its recast, and the weapon skill your automaton will use, dimmed under 1000 TP of its own.'),
    frame.number('Most of mine shown', 'max_yours', 1, 12, 'What is past this, or past the display\'s room, is not shown.', { only = function(c) return c.p.show_yours; end, shown_by = 'Show what my weapon skills make' }),
    frame.tick('Show what my party can make', 'show_party', 'Weapon skills each party member was seen using this session that continue the chain, dimmed under 1000 TP. A member shows once they have used one. Their pet\'s pacts and automaton weapon skills show the same way and are never dimmed, as the game doesn\'t send their TP or recast.'),
    frame.number('Most party lines shown', 'max_party', 1, 12, 'What is past this, or past the display\'s room, is not shown.', { only = function(c) return c.p.show_party; end, shown_by = 'Show what my party can make' }),
    frame.tick('Warn me about skills being readied', 'show_incoming', 'A mob\'s move, a pet\'s or a player\'s weapon skill being readied on the mob, and what it would do to the chain. A player\'s weapon skill lands right after it readies, so its warning is brief.'),
    frame.heading('In this display', 'These start on. Each puts the lines of another display here and hides that display. Each needs that display on.'),
    frame.tick('Show magic burst here', 'show_burst', 'While the chain can be burst, one line near the foot of this display shows the burst bonus, how many burst and your spells that burst, and the Magic burst display stays hidden. The big burst badge shows at the top. The Magic burst fold below picks what shows. It needs Magic burst on.'),
    frame.tick('Show the time left to burst', 'show_burst_time', 'The time left to burst, at the right of the step dots, or on the burst line when the dots are off.', { only = function(c) return c.p.show_burst; end, shown_by = 'Show magic burst here' }),
    frame.tick('Show other mobs here', 'show_others', 'The chains on other mobs, one line each at the foot of this display, the newest first, and the Chain list display stays hidden. The Chain list fold below picks how many and how they look. It needs Chain list on.'),
    frame.tick('Show the chain log here', 'show_log', 'The lines of Chain log at the foot of this display, under the other mobs, and the Chain log display stays hidden. The Chain log fold below picks how many lines and which. It needs Chain log on.'),
    frame.heading('Look', 'These start on.'),
    frame.tick('Show skill icons', 'show_icons', 'The game\'s own icon in front of each weapon skill and blood pact, as the recast panels draw them.'),
    frame.tick('Show element shapes', 'show_symbols', 'A small shape for each of the chain\'s elements after its name, and after each skill that would continue it, for the chain that skill makes: a flame for fire, a snowflake for ice, gusts for wind, a block for earth, a bolt for thunder, a drop for water, a sun for light and a ring for dark. With the badge over the mob on, they show there too.'),
    frame.tick('Shapes in place of chain names', 'shapes_only', 'The lines of skills that would continue the chain end in the shapes of the chain each makes, without its name, like Backhand Blow > and the gusts for wind. It starts off.', {
        only = function(c) return c.p.show_symbols; end, shown_by = 'Show element shapes' }),
    frame.tick('Show the level as a tag', 'show_pill', 'A small tag like Lv 2 in the chain\'s color after its name, in place of the words.'),
    frame.tick('Show the step dots', 'show_steps', 'Five dots under the chain\'s name, one filled for each step, in the chain\'s color. With the badge over the mob on, they show there too.'),
    frame.tick('Show a border in the chain\'s color', 'show_glow', 'A thin border for a level 2 chain and a bright one, gold or purple, for Light and Darkness. It flashes when a step forms.'),
    frame.tick('Flash when the window opens', 'show_go_cue', 'The first line and the bar flash in the Go color as the wait ends.'),
    frame.tick('Mark my best closer', 'show_best', 'A soft gold mark behind the first of your closers that is ready, the one that makes the highest level chain.'),
    frame.tick('Float the chain\'s damage', 'show_float', 'When a chain forms, its damage rises and fades at the right of the display, in the chain\'s color.'),
    frame.tick('Show lines between parts', 'show_dividers', 'A thin line between the chain, the closers, the burst and the chains on players.'),
    frame.heading('More', 'These start off.'),
    frame.tick('Show the chain damage multiplier', 'show_multiplier', 'What the chain\'s damage is of the closing hit, by its level and step, before resistance.'),
    frame.tick('Tell me to hold my closer', 'show_hold', 'While a party mage casts a spell that would burst on the chain, a line asks you to wait so the burst lands first.'),
    frame.tick('Show chains on me and my party', 'show_on_players', 'Chains mobs are making on you and your party, for a burst they could land.'),
    frame.tick('Show the badge over the mob', 'show_badge', 'The chain\'s name and its time over the mob, above its overhead icons. It needs Overhead icons on and showing that mob.'),
    frame.tick('Show elements as letters', 'show_letters', 'Puts the letters of a chain\'s elements after its name, like FL for Fusion, for when colors are hard to tell apart.'),
    rows.heading('Show the display\'s title.'),
    frame.color('Wait color', 'wait_color', nil, { fallback = color_of('skillchain', 'wait_color') }),
    frame.color('Go color', 'go_color', nil, { fallback = color_of('skillchain', 'go_color') }),
    frame.color('Ending color', 'ending_color', 'The time left at 2 seconds or less.', { fallback = color_of('skillchain', 'ending_color') }),
    frame.color('Dimmed color', 'dim_color', nil, { fallback = color_of('skillchain', 'dim_color') }),
    frame.color('Warning color', 'warn_color', nil, { fallback = color_of('skillchain', 'warn_color') }),
    frame.heading('Alerts', 'Notices like your other alerts. They start off and need Alerts on and not muted.'),
    frame.tick('Tell me when the window opens', 'alert_window', 'A notice when the next step starts to count on the mob you follow.'),
    frame.tick('Tell me when the window is closing', 'alert_closing', 'A notice at 2 seconds left to make the next step.'),
    frame.tick('Tell me when a chain forms', 'alert_formed', 'A notice with the chain\'s name and its burst elements.'),
    frame.tick('Tell me when a burst lands', 'alert_burst', 'A notice when someone bursts on the mob you follow.'),
    frame.tick('Tell me when a chain is started over', 'alert_reset', 'A notice when a skill lands too early or doesn\'t combine.'),
    frame.note('Alerts are off or muted, so these notices don\'t show.', { tone = 'problem_messages', only = alerts_off }),
    frame.fold('Plan a chain', 'Pick an opener and the skills after it to see what they make, by Phoenix\'s rules.', {
        frame.custom('Plan a chain', 'Skills you have, or every one: weapon skills, blood pacts and the automaton\'s weapon skills. Each step lists what would chain first.', draw_planner, { alias = 'Skillchain planner combo route' }),
    }, { key = 'plan', alias = 'Skillchain planner' }),
};

local burst_rows = {
    frame.tick('Show the burst elements', 'show_elements', 'The elements a magic burst takes on this chain, each in its own color.'),
    frame.tick('Show the burst bonus', 'show_bonus', 'Burst damage goes up with each step of the chain.'),
    frame.tick('Show how many burst', 'show_count', 'Bursts that landed on this chain so far.'),
    frame.tick('Show my spells that burst', 'show_spells', 'Your spells of the chain\'s elements, damage first. Blue magic shows under Burst Affinity.'),
    frame.number('Most spells shown', 'max_spells', 1, 12, 'What is past this, or past the display\'s room, is not shown.', { only = function(c) return c.p.show_spells; end, shown_by = 'Show my spells that burst' }),
    frame.heading('Look', 'These start on.'),
    frame.tick('Show spell icons', 'show_icons', 'The game\'s own icon in front of each spell, as the recast panels draw them.'),
    frame.tick('Show element shapes', 'show_symbols', 'A small shape for each element: in front of each spell, in place of the burst elements\' names, and on the big badge.'),
    frame.tick('Show a ring on the big badge', 'show_ring', 'A ring on the big burst badge that runs down as the window does.', { only = function(c) return c.p.show_big; end, shown_by = 'Show a big burst badge' }),
    frame.heading('More', 'These start off.'),
    frame.tick('Dim spells too slow to land', 'show_fit', 'Shows each spell\'s base cast time and dims the ones that wouldn\'t finish before the window ends. Fast Cast and haste aren\'t counted.'),
    frame.tick('Show elements as letters', 'show_letters', 'Puts a letter for each spell\'s element in front of it, and the burst elements as letters.'),
    frame.tick('Show a big burst badge', 'show_big', 'A large square in the burst elements\' colors with the time left on it, at the top of the display. It pulses over the last 3 seconds.'),
    frame.number('Badge size', 'big_size', 40, 300, 'How tall and wide the badge is.', { only = function(c) return c.p.show_big; end, shown_by = 'Show a big burst badge' }),
    rows.heading('Show the display\'s title.'),
    frame.color('Timer color', 'bar_color', nil, { fallback = color_of('burst', 'bar_color') }),
    frame.color('Dimmed color', 'dim_color', nil, { fallback = color_of('burst', 'dim_color') }),
};

local list_rows = {
    frame.number('Most chains shown', 'max_rows', 1, 30, 'What is past this, or past the display\'s room, is not shown.'),
    frame.tick('Show elements as letters', 'show_letters', 'Puts the letters of a chain\'s elements after its name.'),
    frame.tick('Show element shapes', 'show_symbols', 'A dot in the chain\'s color in front of each mob and its elements\' shapes after the chain\'s name. An opened chain has a grey dot.'),
    rows.heading('Show the display\'s title.'),
};

local log_rows = {
    frame.number('Most lines shown', 'max_rows', 1, 30, 'What is past this, or past the display\'s room, is not shown.'),
    frame.tick('Show bursts', 'show_bursts', 'A line for each magic burst.'),
    frame.tick('Show resets', 'show_resets', 'A line for each skill that started a chain over, and why.'),
    frame.tick('Show the counts', 'show_stats', 'Chains, bursts and resets this session, and the best chain damage.'),
    frame.tick('Show icons', 'show_icons', 'The game\'s own icon of the skill or spell in front of each line. A monster\'s move has none.'),
    frame.tick('Show element shapes', 'show_symbols', 'The shapes of a chain\'s elements after its line.'),
    frame.button('Clear the log', 'Clears the log and the counts.', function(c) c.call('clear_chain_log'); end),
    rows.heading('Show the display\'s title.'),
    frame.color('Reset color', 'reset_color', nil, { fallback = color_of('chain_log', 'reset_color') }),
    frame.color('Burst color', 'burst_color', nil, { fallback = color_of('chain_log', 'burst_color') }),
};

local place_rows = rows.box_place(chains.MIN_WIDTH, 'display', 'what it shows');

-- A row bound to one display: its key in that display's settings, and what it works out from c.p read there, whichever
-- display the page edits. Its label is tagged with the display, so two rows of one name on the page stay apart.
local function as_display(id, fn)
    if not fn then return nil; end;
    return function(c, ...)
        local held = c.p;
        c.p = c.s[id];
        local a, b = fn(c, ...);
        c.p = held;
        return a, b;
    end;
end;
local function bind(list, id)
    for _, item in ipairs(list) do
        if item.rows then bind(item.rows, id); end;
        for _, name in ipairs({ 'only', 'locks', 'read', 'write', 'refuse' }) do item[name] = as_display(id, item[name]); end;
        if item.kind ~= 'fold' and item.kind ~= 'group' and item.kind ~= 'line' then
            if item.key and not item.of then item.of = function(c) return c.s[id]; end; end;
            if item.text and item.label then
                item.tag = (item.tag or '') .. '_' .. id;
                item.label, item.bare = item.text .. '##frame' .. item.tag, '##frame_' .. item.text .. item.tag;
            end;
        end;
    end;
    return list;
end;

-- Each of the other three's fold: its On, then its rows.
local function section(id, help, list)
    local on = frame.tick('On', 'enabled', help .. ' Turning it off ends its samples.', {
        find = chains.NAMES[id] .. ' on', alias = 'Show ' .. chains.NAMES[id],
        write = function(c, value) c.p.enabled = value; if not value then c.p.preview = false; end; end });
    table.insert(list, 1, on);
    return frame.fold(chains.NAMES[id], help, bind(list, id), { key = id });
end;

local show_rows = bind(skillchain_rows, 'skillchain');
show_rows[#show_rows + 1] = section('burst', 'While a chain on your target can be burst: its elements, its bonus, the time left and your spells.', burst_rows);
show_rows[#show_rows + 1] = section('chain_list', 'Every mob with a chain, the newest first, with its time.', list_rows);
show_rows[#show_rows + 1] = section('chain_log', 'Chains, bursts and resets, newest first, and this session\'s counts.', log_rows);

-- What the header and the Size and place and When to show tabs change. Skillchain, or another that has its own display.
local FOLDED = { burst = 'show_burst', chain_list = 'show_others', chain_log = 'show_log' };
local function own_display(s, id)
    if id == 'skillchain' then return true; end;
    local chain_config, config = s.skillchain, s[id];
    if type(config) ~= 'table' or not config.enabled then return false; end;
    return not (type(chain_config) == 'table' and chain_config.enabled and chain_config[FOLDED[id]]);
end;
local editing = { id = 'skillchain' };
local shown_ids = {};
local function editable(c)
    for index = #shown_ids, 1, -1 do shown_ids[index] = nil; end;
    for _, id in ipairs(chains.IDS) do if own_display(c.s, id) then shown_ids[#shown_ids + 1] = id; end; end;
    return shown_ids;
end;

frame.register({ id = 'skillchain', name = 'Skillchains', fold_page = 'Skillchain', panels = { 'burst', 'chain_list', 'chain_log' },
    tabs = { show = show_rows, place = place_rows, when = conditions_ui.rows },
    header = header_of('skillchain', 'The chain on your target: the wait, the time left, and what continues it. Magic burst, Chain list and Chain log show in it, and their folds are below.', 'A sample chain in the display, to arrange it with none going.'),
    under = { frame.pick('Editing', 'id', chains.IDS, chains.NAMES,
        'Which display On, Show samples, Size and place and When to show change. Magic burst, Chain list and Chain log are listed while they have a display of their own.', {
        only = function(c) return #editable(c) > 1; end, transient = true, buttons = true,
        choices_of = editable, of = function() return editing; end, write = function(_, id) frame.open(id); end }) },
    fill = function(c) c.id = own_display(c.s, editing.id) and editing.id or 'skillchain'; end,
    pick = function(id) if chains.NAMES[id] then editing.id = id; end; end,
    title_of = function(c) return c.id == 'skillchain' and 'Skillchains' or 'Skillchains: ' .. chains.NAMES[c.id]; end,
    name_of = function(c) return chains.NAMES[c.id]; end,
});

return page;
