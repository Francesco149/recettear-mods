# Showcase media

Pipelines from the owner's own recordings to showcase videos / pictures (S12 README showcase). Source recordings stay
outside the repo (`~/Videos/`); outputs go to `~/Videos/showcase/` until the showcase picks them.


- `hirefresh.py SRC.MOV [--small]` — the high-refresh video from a 180 fps camera recording of a 144 Hz monitor (stock 60 → Auto 144 → 240 vsync off; the same mouse routine in each). Two three-way wipe sections, real time then slow motion: each clip plays the same stretch of the routine pause to pause (aligned by picture matching), wipes run in the pauses with both sides playing, behind a white divider. It closes on the owner’s own Display Settings visits (Frame Rate stock → Auto; VSYNC off, → 240) at 1/2 speed instead of an end card. `--small` = a 2-pass copy under 19 MB (`hirefresh_60_small.mp4`).
- `hirefresh.py SRC.MOV --cut long [--small]` — the uncut recording in real time (menus included, the mode labelled while the game is on screen), then the slow-motion three-way wipe → `hirefresh_long_60.mp4`. Both cuts carry the colour grade (`GRADE`: the phone footage is underexposed).
- `showcase.py CLIPS_DIR HIREFRESH.MOV MUSIC.wav` — the showcase video (about 1 minute): title menu, widescreen live, Display Settings, the slow-motion high-refresh wipe (hirefresh.py's section), free camera, first person, the Wardrobe page + presets in the shop (2× inset), the developer overlay, end plate over gameplay. Captions are Pillow plates over the footage (no cards on black); music = the user's own `bgm/open.wav`. Output `showcase_1080p60.mp4` (YouTube), `showcase_discord.mp4` (720p60, under 20 MB), `showcase_readme.mp4` (720p60, under 10 MB: GitHub's README upload limit); `--copies` re-encodes the two small ones. **Making another showcase: [RECIPE.md](RECIPE.md)** (the bar, the capture pitfalls, the caption style).
- `video/` — the clips: a tool mod (`plan.lua`: taps, Lua, animations, clips by tick) run on the Windows box by the loader's `tools/win_steam.py … --mods …,video --encode 60`: one BMP per tick (the game runs as slow as the disk; the clip stays 60 fps), encoded there to near-lossless mkv. `plan_overlay.lua` + `--grab N --alttab 5` records the overlay in real time off the desktop (its fps line must be the display's); cut the overlay stretch to `CLIPS_DIR/overlay_rt.mkv` and delete the grab (it shows the desktop before the game is in front).
- **2nd showcase (2026-12-06)** — `showcase2.py OLD_PARTS CLIPS DECK MUSIC.wav [--preview] [--only SEG]`: the first
  video's segments 01–09 reused as rendered, then Rebalance + QoL (settings page, deal line + banner, haggle, Near pin +
  Tear's tip, morning reminder + autosave, trip time + news on the map, the Notebook, fusion + item stats, drop labels,
  boss bar), the Steam Deck (the owner's phone recording `IMG_0123.MOV`, sound dropped, cut to `DECK/a.mkv` = from 3 s
  and `b.mkv` = from 29 s) and an end plate with the "not played through a full run yet · feedback welcome" line.
  Output `showcase2_1080p60.mp4` / `_discord` / `_readme` / `_site` (45 MB 720p60 = the loader's `site/media/showcase.mp4`;
  the README copy was too artifacty for the page, owner 2026-12-06) in `~/Videos/showcase/`.
  Clips come from **wine**, not cutestation: `wine_cap.sh NAME PLAN --movie SCENARIO --pace turbo` replays an openrecet
  scenario movie (or `--save SHA --lockstep`) with a `video/plan_*.lua` and dumps one BMP per tick at 1920×1080 (the
  rebalance moments need game states only the recorded movies reach). Find the moments first with
  `video.plan=plan_scout video.step=30` (a frame every 30 ticks) — the frames used: `plan_req.lua` (request deal f3540,
  haggle f4090, Near pin + tip f5370), `plan_olp.lua` (day-19 reminder f4985), `plan_town.lua`, `plan_fus.lua`,
  `plan_shop.lua` (the ledger after the session), `plan_dun.lua` (dungeon1-charme drops f59540, boss bar f64940; from the
  loader's `tests/lua/dungeon_hud.lua`), `plan_settings.lua` (save `64d43650865f`, `SIMDEF=0`).
  Revision 2 (2026-12-06): `plan_town2.lua` / `plan_town3.lua` (`--cut 3275` / `--cut 3790`: the movie stops on the map,
  each trip line held), `plan_save.lua` (Save Protection: `--movie newgame-plus --cut 1135`), `plan_ext.lua` (Tear's
  Extension: `gameover-loop-dungeon0`, `MODCFG="rebalance.extension=true rebalance.autosave=false"`), `plan_dunq.lua`
  (Insurance + Quick Heal on `dungeon1-run`, the defeat forced as in the loader's `tests/lua/insurance.lua`).  Plans that
  follow the game use `live(fn)` + `wait` / `wait_until` and `rec()`'s returned clip (move its `t1`).  One screenshot per
  tick: clips must not overlap (the later one loses its frames).  Toasts draw in the house / map passes only: a toast
  raised in another scene shows when the shop or the map is back — record from its first drawn tick.
  Revision 3 (2026-12-06): `plan_retry.lua` (Boss Retry: `crown-slime-wipe --cut 36200`, `MODCFG="rebalance.boss_retry=true
  rebalance.boss_bar=true"`; the crown slime's wipe, the box, Yes, the floor's fade + the boss intro) → segment `20b_rb_retry`.
  Revision 4 (2026-12-06, owner: no forced defeat, no slow-motion map, the stock boss plate): `plan_ins.lua` (a real
  wipe: `dungeon0-wipe --cut 2610`, the bag filled once the party has fallen, the Apple kept by hand, the payout on the
  map; the trip's fee 0: a gold change removes that movie's wipe) → `19c_rb_ins` with dungeon1-run's fee clip; Quick
  Heal its own `19b_rb_heal`; `plan_retry.lua` also records "plate" (the pinned stock plate, `20_rb_boss`) and waits
  for the reloaded boss's intro (AI 8) to end. `showcase2_site.mp4` for the Pages site.

- `deck_reddit.py RML_DECK_DIR IMG_0165.MOV [-o OUT]` — both loaders' Steam Deck footage as one clean clip (owner
  2026-12-06, Reddit): showcase2's 21/22 deck cuts then SotES's 13_deck, same cuts / speeds / grade / dissolves, no
  chips or plates, no audio; 1080p60 → `~/Videos/showcase/deck_both_reddit.mp4` (~39 s, ~110 MB).
