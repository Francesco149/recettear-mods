# Fortune Summoners: Elemental Guests — a crossover for Recettear

A proof of concept of how much **new content** a mod can add to the original PC *Recettear* at runtime, with
nothing changed on disk and saves that stay loadable by the unmodded game. It needs your own copy of
*Fortune Summoners: Secret of the Elemental Stone* (Steam: the Special Edition or the original English
release). Without it the mod stays off quietly.

## What it adds

- **Three guest adventurers** in the Adventurers' Guild: **Arche** (a swordswoman, on Louie's row), **Sana**
  (a mage, on Caillou's row) and **Stella** (a sorceress, on Charme's row). Press **Left / Right** on that row to
  switch between the regular adventurer and the guest. Each guest has her own field sprite (her Fortune
  Summoners animations, retimed onto the row's combat moves), her portrait in the guild (her full-figure art with the Special Edition, her bust framed otherwise), her face in the dungeon
  HUD, her own Fortune Summoners combat voice (the Special Edition's re-recorded lines, else the original ones), her own name, profile, fee and stat growth, and her **own level, EXP and equipment**, kept with your save
  by the mod loader (the save file itself keeps the regular adventurer's record).
- **Their own movesets, in their own animations.** Arche swings a three-hit sword combo (press attack again after each
  hit: an overhead cut, a rising slash, a turn and a lunge) and, holding attack after her first swing, draws the sword
  back to charge a flame thrust; her two skills are a somersault slash and a slash that throws a wave. Sana's staff
  and charged shot splash water, the charged shot flies as three bolts, and her first skill is a Wind Cutter of three
  blades. Stella fights with a dagger and Caillou's spells (charge magic, explosion, ice, homing, orb ring) as a
  sorceress: she gathers a spell with her eyes shut, reads the long ones from her book, and has a pose for each.
  **Ice, for both mages:** press the skill again while its marker is still drifting and the crystal rises right there.
- **The Summoners' Camp**, a new place on the town map (Down from Recettear; with the cursor on Recettear the map
  shows the way): the girls camped at the edge of town. A new story scene each day (the label glows when one is
  waiting) about being stuck in a 3D town with sprites for only left and right, chats any time, and a small gift for
  the shop once a day, from a menu like the Merchants' Guild's with one of the girls as host. Everyone speaks from a
  framed portrait. A visit takes time like any town stop. In widescreen the camp's background is widened too.
- **A new dungeon, the Tonkiness Catacombs**: on the guild's dungeon map, highlight Jade Way and press **Up**.
  Five floors of catacomb stone under a night sky, with Fortune Summoners' monsters (slimes, huge bats, skeletal
  soldiers that rise from their bones, ghosts, myconids), its own name on the map, the floor banner and the HUD,
  Fortune Summoners' battle music, and on 5F a new boss: the **Master Ghost**, who summons ghosts and myconids.
  Its progress is its own: Jade Way's records are left as they were.

Everything is drawn from Fortune Summoners' own art and music, converted once on your computer the first time
the game starts with the mod (the loader asks first; about 110 MB in `mod_data\summoners`).

## Install

Install the [Recettear Mod Loader](https://github.com/Francesco149/recettear-mod-loader) (a version with mod API 1.24 or newer), then add this mod from the launcher's Browse tab. At the next start the loader asks whether to run the
conversion; say Yes. If Fortune Summoners isn't found through Steam, set its folder in the mod's settings
(`summoners.sotes_dir` in `rml_mods.cfg`).

The music needs Windows' WMA decoder (Media Foundation). Where there is none (Proton / Steam Deck), the
Catacombs play Recettear's own music.

## How it is built (for modders)

The mod holds only rules and code; every reusable piece is in the loader core (MOD-FORMAT 1.20):

| piece | loader API |
|---|---|
| reading another game's files, the consent dialog | `[setup]` + `setup.lua`, `mod.fs`, `mod.steam`, `mod.image` |
| sprites from RGBA frames, drawn as a retail character with retail's own timings | `mod.game.sprites.pack / overlay` |
| a new adventurer on a retail slot | `mod.game.adventurers.add` |
| a new dungeon on a retail dungeon's floors, its enemies, skins, textures, music | `mod.game.dungeons.add` |
| another adventurer's moveset, Lua move scripts, hit rules | `adventurers.add{moveset, moves, hits}` |
| attack clips with their own timing, the pose of a retail move, a skill press handled by the mod | `sprites.pack{extra}`, `adventurers.add{anims, on_skill}` |
| a place on the town map with its own scenes, a menu in the guild's style | `mod.game.town.add_place`, `mod.game.dialog.source`, `mod.ui.native.list_menu` |
| names the game draws from pictures | `mod.image.text`, `mod.assets.extract / replace` |
| music | `mod.media.to_wav`, `mod.game.audio.load_track / set_track` |

`setup.lua` converts the art (`docs/mods/summoners-assets.md` is the format spec; `tools/summoners/extract.py`
the reference implementation); `guests.lua` turns it into content.
