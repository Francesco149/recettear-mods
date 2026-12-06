-- scout: one frame every video.step ticks from 0 to video.stop
rec(tonumber(mod.config.get("start")) or 0, tonumber(mod.config.get("stop")) or 20000, "s")
