-- Save Protection (4.12): newgame-plus --cut 1135 (a New Game + from file 001; 001–006 hold other games, 007 is free).
-- Pause → Save: the cursor starts on 007 (retail: 001), up to 006 → "File 006 holds another game (Day N). Overwrite
-- it?" on No.  From tests/lua/save.lua (the loader repo).
local ffi = require("ffi")
local ESC = ffi.cast("void(__cdecl*)(void)", 0x45337b)
local m, P = mod.mem, mod.input.PAD
local ENT, CNT, SEL, SUB, BOX = 0x74b2844, 0x73e154c, 0x74b2878, 0x74b2880, 0x438af34
local function press(b, n) mod.input.inject(b); wait(n or 12) end
live(function()
  wait_until(function() return mod.lockstep.frame() > 1140 end)
  wait(30)
  local c = rec(mod.tick(), mod.tick() + 100000, "save")
  for _ = 1, 20 do
    if mod.game.scene.id() == 9 then break end
    if mod.game.scene.id() == 1 and m.read_i32(0x6a49998) == 0 then ESC() end
    wait(30)
  end
  wait(40)
  local idx
  for i = 0, m.read_i32(CNT) - 1 do if m.read_i32(ENT + 4 * i) == 3 then idx = i end end
  for _ = 1, 8 do if m.read_i32(SEL) == idx then break end press(P.D, 16) end
  wait(20); press(P.A)
  wait_until(function() return m.read_i32(SUB) > 0 end, 120)
  wait(90)                                          -- the cursor on 007, the free file
  press(P.U, 40)                                    -- 006: another game
  press(P.A)
  wait_until(function() return (m.read_i32(BOX) or 0) > 0 end, 60)
  wait(200)                                         -- the box, on No
  press(P.A, 40)
  c.t1 = mod.tick()
  finish(mod.tick() + 5)
end)
