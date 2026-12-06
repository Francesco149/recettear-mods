-- Boss Retry (4.4) on crown-slime-wipe --cut 36200 (MODCFG="rebalance.boss_retry=true rebalance.boss_bar=true"): the
-- crown slime (Jade Way 5F) wipes the party (f36152), the Retry box, Yes, the floor again from its start (fade, the
-- boss's intro, the boss back at full HP with the bar).  One clip, cut in showcase2.py.  Same run as the loader's
-- tests/lua/boss_retry.lua.
local D, ui = mod.game.dungeon, mod.ui.native
local clip = rec(35900, 99999, "retry")
live(function()
  wait_until(function() return (D.floor_end()) == 1 end)
  wait_until(function() return ui.yes_no_up() end, 600)
  wait(80)
  mod.input.inject(mod.input.PAD.A)                                   -- Yes
  wait(10)
  wait_until(function() return (D.floor_end()) == 0 and D.control() and (D.hud_slide() or 1) < 0.5 and #D.bosses() > 0 end, 6000)
  clip.t1 = mod.tick() + 240
  finish(clip.t1 + 5)
end)
