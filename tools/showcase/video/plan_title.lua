-- the title menu (unlock-menu: all 8 rows), --save @fresh --lockstep: from the menu ready (scene 0, page 0, no
-- submenu) + the fade-in, ~8 s; the cursor two rows down and back up, slowly (taps far apart: retail wants >= 8 idle
-- ticks between presses)
local m = mod.mem
local function ready() return mod.game.scene.id() == 0 and mod.game.title.page() == 0 and (m.read_i32(0x9643520) or 0) == 0 end
local function tap(b) mod.input.inject(b); wait(1) end
live(function()
  wait_until(ready)
  wait(tonumber(mod.config.get("fade")) or 40)                       -- the menu's fade-in
  local c = rec(mod.tick() + 1, mod.tick() + 480, "title")
  wait(90);  tap(0x8)                                                 -- down
  wait(70);  tap(0x8)                                                 -- down
  wait(110); tap(0x4)                                                 -- up
  wait(70);  tap(0x4)                                                 -- up
  wait_until(function() return mod.tick() > c.t1 end)
  finish(mod.tick() + 5)
end)
