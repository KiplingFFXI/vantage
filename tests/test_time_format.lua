-- Times read as (style.time_format): Like the game is the default, and Minutes and seconds reads every countdown as a
-- clock, its seconds rounded up, from the panels to the party strips and the pet display.
local countdown = require('ui.countdown_text');
local hud = require('ui.hud');
local layout = require('ui.party_layout');
local defaults = require('ui.defaults');

assert(defaults.make().style.time_format == 'game', 'Like the game is the default.');
assert(defaults.tidy({ style = { time_format = 'clock' } }).style.time_format == 'clock', 'Minutes and seconds is kept.');
assert(defaults.tidy({ style = { time_format = 'odd' } }).style.time_format == 'game', 'Anything else goes back to the default.');

countdown.set_format('clock');
local cases = {
    { 0, '0:00' }, { 0.01, '0:01' }, { 45, '0:45' }, { 59.9, '1:00' }, { 60, '1:00' }, { 65, '1:05' }, { 119.5, '2:00' },
    { 599, '9:59' }, { 3599, '59:59' }, { 3600, '1:00:00' }, { 3725, '1:02:05' }, { 86400, '24:00:00' },
};
for _, case in ipairs(cases) do
    assert(countdown.time(case[1]) == case[2], case[1] .. ' reads ' .. countdown.time(case[1]));
end
assert(countdown.time(65) == countdown.time(64.5), 'Each text is made once.');
for _, bad in ipairs({ -1, 0 / 0, math.huge, '60' }) do assert(countdown.time(bad) == '', 'A time that isn\'t one shows nothing.'); end
assert(layout.effect_time({ effect = 33, remaining = 65, status = 'server' }) == '1:05', 'The party strips read it too.');
assert(hud.timer_text({ effect = 33, deadline = 165, status = 'server' }, 100) == '1:05', 'And the timer panels.');
assert(hud.timer_text({ domain = 'recast', deadline = 3825, status = 'server' }, 100) == '1:02:05', 'And the recasts.');
assert(layout.effect_time({ effect = 269, remaining = 300, status = 'server' }) == '', 'Level Sync still shows none.');

countdown.set_format('game');
assert(countdown.time(65) == '1m' and countdown.time(45) == '45s', 'Like the game reads as before.');
return 'Times read as: like the game, or minutes and seconds';
