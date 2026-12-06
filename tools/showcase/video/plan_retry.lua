-- Boss Health Bar (4.3, the game's own plate pinned) + Boss Retry (4.4) on crown-slime-wipe --cut 36200
-- (MODCFG="rebalance.boss_retry=true"): "plate" = the fight with the stock plate kept on the crown slime; "retry" = the
-- slime wipes the party (f36152), the Retry box, Yes, the floor again from its start (fade, the boss's intro) and back
-- in play with the plate.  Same run as the loader's tests/lua/boss_retry.lua.
local D, ui = mod.game.dungeon, mod.ui.native
rec(35260, 35560, "plate")
local clip = rec(35900, 99999, "retry")
live(function()
  wait_until(function() return (D.floor_end()) == 1 end)
  wait_until(function() return ui.yes_no_up() end, 600)
  wait(80)
  mod.input.inject(mod.input.PAD.A)                                   -- Yes
  wait(10)
  local function ai() local b = D.bosses()[1] return b and b.ai end
  wait_until(function() return ai() == 8 end, 3000)                   -- the reloaded floor's intro (AI 8) …
  wait_until(function() return (D.floor_end()) == 0 and ai() and ai() ~= 8 end, 6000)   -- … over
  clip.t1 = mod.tick() + 200
  finish(clip.t1 + 5)
end)
