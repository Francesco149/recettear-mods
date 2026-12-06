-- the town map held (town-rounds-week3 --cut 3275: after the first stops, the cursor on the map): the plan walks the
-- cursor over the places, each held long enough to read its trip line ("No extra time…", "A dungeon run from here…")
local t = 3285
rec(3240, 3240 + 1, "map_probe")
t = tap(t, ".*150 R .*150 U .*150 U .*150 L .*150 D .*150 D .*150")
rec(3250, t, "maphold")
finish(t + 5)
