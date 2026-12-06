"""The frame harness answers two of the game's reads as the game does, so its frames do no work play wouldn't.

Each frame reads the graphics device, to tell a new one, and the game gives it every time. The catalog asks the client
for an effect's name once and keeps it. Without them the harness's frames ran a failed device read each frame and
asked for names over and over. Skipped without the client.
"""
from pathlib import Path
import os
import tempfile
import unittest

import benchmark_frame

GAME = Path(os.environ['ASHITA_LIBS']).resolve().parent.parent / 'SquareEnix/FINAL FANTASY XI'

# Counts the device reads and the failed ones, and each time something asks the client for a name, over 60 frames.
COUNT = r"""
local read = AshitaCore.GetDirect3DDevice
local reads, failed = 0, 0
AshitaCore.GetDirect3DDevice = function(...)
    reads = reads + 1
    if not read then failed = failed + 1; error('No graphics device.') end
    return read(...)
end
local resources, asked = AshitaCore:GetResourceManager(), 0
local counted = setmetatable({}, { __index = function(_, name)
    if name == 'GetString' then asked = asked + 1 end
    return resources[name]
end })
AshitaCore.GetResourceManager = function() return counted end
H.run(60)
return reads, failed, asked
"""


class FrameHarnessGameReadsTests(unittest.TestCase):
    def setUp(self):
        if not (GAME / 'ROM/119/51.DAT').is_file():
            self.skipTest('No local client art')

    def test_the_harness_answers_as_the_game_does(self):
        for scenario in ('solo', 'party6', 'cooldowns'):
            with self.subTest(scenario=scenario), tempfile.TemporaryDirectory(prefix='vantage_frame_') as folder:
                lua = benchmark_frame.harness(folder, scenario)
                lua.globals().H.run(60)
                reads, failed, asked = lua.execute(COUNT)
                self.assertGreaterEqual(reads, 60, 'The device is read each frame.')
                self.assertEqual(failed, 0, 'Each read finds the device.')
                self.assertEqual(asked, 0, 'Once warm, no frame asks the client for a name again.')


if __name__ == '__main__':
    unittest.main()
