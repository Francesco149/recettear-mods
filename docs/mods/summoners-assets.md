# Fortune Summoners (SotES) art in Recettear: extraction spec

Input spec for a Recettear mod that turns SotES characters into adventurers and adds a SotES dungeon and boss.
Everything is read at runtime from the **user's own** SotES install. Nothing extracted is committed or shipped.
Reference prototype: `tools/summoners/extract.py` (Python stdlib; PIL optional, only for text labels).
It parses the files the way the LuaJIT side should: no `LoadLibrary`, the PE is read by hand. Its tables (`RES`,
`ENTITIES`, `CLIPS`, `EDITION_VA`, `PORTRAITS`, …) are the single source of truth for ids and addresses. This doc
explains them.

Sources: OpenSummoners (`src/bitmap_session.c` decoder, `src/anim_clip.h` clip layout, `src/char_init.c` /
`src/char_def.h` per-character setup, `src/asset_register.c` banks, `docs/findings/engine-quirks.md` #47/#48),
the IDA exports in `/mnt/ephemeral/opensummoners/decompiled-ida/{enold,ense-en,ense-jp}` (bank registrations,
clip cross-refs), `sotes-mod-loader` (`core/lua/sprites.lua`, `core/bgmfix.c`, `docs/STEAMDECK.md`).

Verified 2026-12-07 by running the prototype on enold (unpacked + the packed Steam exe), SE-EN (the packed Steam
`sotes_en.exe`) and SE-JP (`sotes.exe`, clips only). Contact sheets were checked by eye: upright, correct colours,
clean cells, and palette variants apply.

## 1. Containers and editions

| file | old EN (Steam 203510, "enold") | Special Edition (Steam 1381770, "SE") | what we read |
|---|---|---|---|
| `sotes.exe` / SE `sotes_en.exe` (EN), `sotes.exe` (JP) | SteamStub | SteamStub | `.rsrc` DATA: party sheets; `.rdata`: animation clips + palette-variant tables |
| `sotesd.dll` | 759 DATA + 436 WAVE | 757 DATA + 467 WAVE | every other sprite / portrait / tile / background; WAVE: combat voices (§5h) |
| `sotesd_en.dll` | — | 11 DATA | SE's localized images (name-labelled faces, title text) |
| `sotesw.dll` | 47 DATA (46 WMA) | same layout, different bytes | BGM |
| `sotesp.dll` | 1 DATA + 31 WAVE | 14 DATA + 42 WAVE (+2 WMA: 1051, 24001) | a palette seed; SFX; a few combat voices (§5h) |
| `sotesx_d2.dll`, `_d3` | — | SE extras (arranged BGM, art) | `_d2` 21003 (art) |
| `sotesx_s.dll` | — | 1448 WAVE (JP voices: dialogue + deluxe combat) | deluxe combat voices (§5h) |

**SteamStub:** only `.text` is encrypted. Packed and unpacked exes have byte-identical `.rdata`, `.data` and
`.rsrc` sections (verified on both editions: 0 differing pages). Everything this spec needs lives in `.rsrc`
(sheets) and `.rdata` (clips, swap tables), so the **packed Steam exe works as-is**. Nothing comes from `.text`.
The bank cell sizes and mirror offsets are immediates in code, which is why they are baked into the `RES` table.

**Edition detection:** use the exe's `.rdata` section (VA, VirtualSize).

| edition | `.rdata` VA | VirtualSize |
|---|---|---|
| enold | `0x5cc000` | `0x287536` |
| SE-EN (`sotes_en.exe`) | `0x5fd000` | `0x2c0fc4` |
| SE-JP (`sotes.exe`) | `0x5fb000` | `0x2c0f6c` |

Image base is `0x400000` everywhere, and the asset DLLs are resource-only.

**Ids are the same in both editions.** Every character, monster, boss, effect, portrait and tile sheet keeps its
DATA id and its pixels: 749 of 766 sheets are identical, and the changed ones are UI/logo art. SE moved localized
art to `sotesd_en.dll`. For example, the framed faces with name labels are enold `sotesd 1408/1409/1410` and SE
`sotesd_en 1007/1008/1009`. Only the exe `.rdata` addresses (the clips) differ per edition (§4).

## 2. PE resources from the file

Standard PE walk:

1. `e_lfanew` → `IMAGE_NT_HEADERS`.
2. Optional header data directory 2 (resource) gives the RVA.
3. Section table: offset = rva − sec.VA + sec.PointerToRawData.
4. The resource directory has three levels: type → name → language.
   - Type is the string `"DATA"` for every asset; `"WAVE"` is SFX.
   - Ids are integer names. Take the first language entry: the DLLs are single-language, LANG 1041.
5. The leaf `IMAGE_RESOURCE_DATA_ENTRY` gives (RVA, size).

In LuaJIT, `ffi.cast` over a file buffer read with `io.open(...,"rb"):read("*a")` is enough. `sotesd.dll` is
160 MB, so read the headers first and then `seek`/`read` only the blobs you need.

Pitfall: **the same numeric id means different things in different modules/types.** For example, `0x570` is
Arche's sheet in the exe DATA but a WAVE in `sotesd`. Always pick the module from the tables.

## 3. The sheet container (engine `0x5b7c10` / `0x5b7800`)

A DATA blob is a "compressed" (really: obfuscated-header) DIB. Let `u32(o)` be a LE i32 at byte `o`.

```
base   = u32(0x448)
check  : u32(0x438) - base == 0x2711          (else: not a sheet)
pixoff = u32(0x450) - base                     (0..0x80)
bpp    = (i16(0x430) - base) & 0xffff          (8 or 24)
w      = u32(4     + 4*(u32(0x440) - base)) - base
h      = u32(0x420 + 4*(u32(0x18)  - base)) - base
palette= 256 x {B,G,R,0} at 0x20               (8bpp only)
pixels = at 0x458 + pixoff, stride = (w*bpp/8 + 3) & ~3, rows BOTTOM-UP (a DIB)
```

**Transparency** (engine quirk #47 + the 8→16/24 converters): a bank's colour key only switches keying on or
off.

- **8bpp:** a pixel whose **palette index** equals the bank's key value is transparent. That value is 0 for every
  character, monster and effect sheet, so index 0 (black) is clear.
- **24bpp:** `0xFF00FF` magenta is transparent. This covers portraits and face icons.
- Banks registered with `0x1ffffff` (backgrounds, CGs) are opaque.

There is no alpha channel. The engine has a separate 24bpp "brightness" pass (`scale_flag`, quirk #46) that
character art doesn't need.

**Palette variants** (monster recolours) are clones of the base bank plus a 520-byte table in exe `.rdata`
(engine `0x417bc0`). Format:

- u16 source selector: 0 = within-palette, the only kind used here.
- `dst[i]` = byte `2+i`, `src[i]` = byte `0x102+i`, for i = 0.. until `src == 0`.
- Apply `palette[dst[i]] = palette[src[i]]`, using the palette as it was **before** the loop (copy it first).

Then decode as usual. The table VAs are in `ENTITIES` (enold VA, mapped per edition through `EDITION_VA`).

**Cells / frames.** A sheet is a grid of `cell_w × cell_h` cells, row-major: `frame i` = column `i % cols`, row
`i / cols`, with `cols = sheet_w / cell_w`. The engine trims each cell to its opaque bounding box and remembers
the offset, so drawing the full cell at a fixed anchor is equivalent. The prototype records both the cell rect
and the trim rect.

**Facing / mirror.** Base frames face **right**. The engine never flips: a left-facing character draws
`frame + mirror_offset` (the bank descriptor's first u16), which is a hand-drawn copy further down the sheet.
For example, Arche bank 139 uses +152: her right-facing frames are 0..135 and their left-facing twins are
152..287. A Recettear actor can either flip the right-facing cel or use the twin. The twins are the genuine art
(asymmetric details such as the sword hand).

**Anchor.** Each character's body box comes from its init (`entity_setup`: w, h in 1/100 px; dx, dy = the cell's
top-left relative to the box). The foot point inside the cell is `(-dx + w/200, -dy + h/100)`. For every entity
here this is the **bottom-centre of the cell**, ±2 px; the manifest has `anchor_in_cell`. Exceptions:

- flyers (bat, bee, ghost, harpy, Master Ghost) hover with their feet above the cell bottom;
- Selene's anchor is (64, 116) in a 128 cell.

**Pixel scale.** SotES runs at 640×480 with no scaling. Party members are about 56 px tall (body box 20×56) in an
80×80 cell. Recettear adventurers are about 2× that on screen, so scale by 2 (nearest) or keep them small.

## 4. Animation clips (exe `.rdata`)

Animations are **data**, not code. Every clip is an `anim_clip` (OpenSummoners `src/anim_clip.h`, size 0x154):

```
+0x00 i16  base            +0x02 i16[32] delta    -> frame f = base + delta[f]
+0x42 u16  count (1..32)   +0x44 u16 ticks/frame  +0x48 i32 oneshot (0 loop, 1 hold last)
+0x4c i32  offset mode     +0x50 i32[32] dx, +0xd0 i32[32] dy  (per-cel draw offset, 1/100 px)
+0x152 u16 loop_to (frame to jump to when a loop wraps)
```

Clips sit in `.rdata` every 0x198 bytes. They are referenced from the character inits (state clips) and from
each character's skill code (attack/cast clips).

**Timing:** one tick = one simulation tick. SotES runs its sim at **60 Hz**, so `ticks/frame × 16.7 ms`. The
stepper (`0x54f980`) does `timer++; if timer >= ticks: frame++`. A one-shot clip freezes on its last cel; a loop
wraps to `loop_to`.

**Addresses per edition.** The prototype carries the **enold VA** of every clip used (`CLIPS`) and a table
`EDITION_VA[enold_va] = (se_en_va, se_jp_va)`. The table was built by byte-matching each enold clip and swap table
against the SE `.rdata` (exact 0x154 / 0x208 bytes, nearest to the running address delta).

- All 412 entries map. The deltas are piecewise constant (enold→SE-EN −0x28ea8 … −0x29cf0), and SE-JP = SE-EN −0x2000.
- One exception: **Cerberus's swap table `0x6746c8` has no SE match** (SE changed it), so its SE variant is skipped.
- The SE-JP clips were re-read and match enold's frames and timings.

The LuaJIT side should copy these numbers. They are addresses, not game data. A clip is read from the file at
`(va - 0x400000) - sec.VA + sec.raw` of `.rdata`.

**Named state clips** (field the init stores them in → meaning):

| name | engine field | meaning |
|---|---|---|
| `stand` | `+0x15914` | idle loop (usually a 20-cel breathing cycle, 12–16 ticks/cel) |
| `walk` | `+0x15980` | walk loop |
| `run` | `+0x15994` | run loop |
| `air0` / `air1` | `+0x15918` / `+0x1591c` | rising / falling |
| `jump0..2` | `+0x159b4..bc` | take-off, rise, apex |
| `crouch0..2`, `crawl` | `+0x159dc..e8` | crouch, crawl |
| `hit` | `+0x159f0` | hurt (usually one cel, 16 ticks, one-shot) |
| `up0` / `up1` | `+0x15a18` / `+0x15a1c` | look-up / guard |
| `fast` | `+0x15920` | hurtling |
| `carry0/1` | | carrying |
| `x15924` / `x15928` | | unnamed engine poses |

`skill_<va>` = a clip used by that character's skill code: attacks, casts, specials. They are not individually
named by the engine. Their order and frames are in the manifest and `clips.png`, and §5 names the useful ones.
`party_<va>` = shared party clips (hurt / knocked down / get up / tired), drawn on the character's own sheet.

**Death:** monsters have **no death clip**. The engine plays `hit` and then removes/fades the actor.
Party members have a real down sequence (see Arche). For a monster death in Recettear, use the `hit` cel plus a
fade.

## 5. Per-asset recipes

The tables below give: DATA id (module), sheet size, cell, mirror offset, and the clips to use. The full lists are
in `manifest.json` and `<group>/<key>/clips.png`. Frame numbers are right-facing. Clip format is
`frames × ticks, loop|once`.

### 5a. Playable characters

The request named "Ectorica". **No such character exists in either edition** (EN/JP strings checked). The third
playable girl is **Stella**. "Ruu" is not an EN name either. The wind-elemental mascot is **Chiffon**, who is
included.

**Arche** (exe DATA, all 8bpp, body box 20×56, foot (40, 80)):

| id | sheet | cell | mirror | use |
|---|---|---|---|---|
| 1392 | 640×2880 | 80×80 | 152 | body, sword sheathed: idle/walk/run/jump/hurt/down |
| 1393 | 640×4000 | 80×80 | 192 | sword drawn: same move set + every sword skill (96–183) |
| 1394 | 640×192 | 80×96 | 8 | tall cels (leaping slash) |
| 1395 | 320×640 | 80×80 | 16 | lying / sleeping / sitting poses |

- **idle** `stand` 0..3 ×14 loop.
- **walk** 8..15 ×6.
- **run** 16..21 ×5.
- **jump** `jump0` 24 → `jump1` 25,26 ×4 → `jump2` 27 → `air0` 28,29 ×4 loop, fall `air1` 30.
- **crouch** 31,32.
- **hurt** `hit` (10 cels ×2) or `party_62ca40` 36,37 ×8.
- **knocked into the air** `party_62cbd8` 40,41 ×8 loop.
- **fall → down** `party_62cf08` 42,44 ×12, lying `party_62da30` 44.
- **get up** `party_62d0a0` 33,32,31 ×8.
- **tired/low HP** `party_62dd60` 61..63 ×8 loop.

On **1393** (sword drawn):

- **draw sword** `skill_62e090` 96..103 ×7 once.
- **ground combo**, each stage a 1-cel wind-up then the swing:
  - `skill_631b28` 160 → `skill_631cbc` 161 (×6)
  - → `skill_631e50` 162 ×10 → `skill_631fe4` 163,164 ×8
  - → `skill_632178` 168,169 ×6 → `skill_63230c` 170
  - → `skill_6324a0` thrust 171,172 ×10.
- **thrust** `skill_62ea20` 112,113 ×4.
- **multi-thrust** `skill_62f070` 113,117..119,116,116 ×4.
- **charge thrust** `skill_62f3a0` 144..149 ×10.
- **somersault slash** `skill_6358d0` 136..142 ×5 and `skill_635a68` 176..183 ×2.
- **downstab (air)** `skill_63101c` 129,130 ×6 loop, landing `skill_6311b0` 131,132.
- **jump attack** `skill_630e88` 128.
- **long flourish (victory-like)** `skill_62f538` 120..127 ×12 once.

**Sana** (exe 1396 640×2720, 80×80, mirror 136; 1397 320×640 extras). Same box/foot as Arche.

- Shares Arche's state clips. Her init passes the same `.rdata` clips; `stand`/`walk`/`run`/`jump`/`hit` frame
  numbers are the same.
- Skill clips (code `0x45e830`):
  - **staff swing** `skill_637568` 64..67 ×3 once, and `skill_638208` / `skill_638ea8` the same ×4.
  - **staff thrust** `skill_637890` 85,86.
  - **cast / chant** `skill_636728` 120..123 ping-pong ×12 (11 cels).
  - **long cast** `skill_6368c0` 112..116 ×10 (21 cels).
  - **big spell (crouch-and-rise)** `skill_6363f8` / `skill_636590` 131..135 ×10.
- Hurt/down: the `party_*` clips, as for Arche.

**Stella** (exe 1398 640×3040, mirror 160; 1399 extras). Same state clips, except `stand` is `0x62aa60`
(0..4, 24 cels).

- Her spells run through the same caster code as Sana's. Cels that are **blank** on Stella's sheet in that clip
  set belong to Sana: use `skill_636728` (chant 120..123), `skill_637568` 64..67 (cast throw), 112..116 (thrust
  with fire).
- Frames 144..157 are Stella-only: `skill_63a008` 144..146 ×10 loop, `skill_63a1a0` 147..157 ×8.

**Chiffon** (exe 1404 256×832, 64×64, mirror 32; floats, box 20×20, foot (32, 42)): `stand` 0..3 ×14,
`run` 4,5 ×6, plus 14 skill clips (1..24).

### 5b. Portraits and faces (sotesd.dll, 24bpp, magenta key; same ids in both editions)

| who | 160×176 busts (one expression per id) | 176×144 dialogue crops | icons |
|---|---|---|---|
| Arche | 1426–1457, 1503, 1504, 1547–1550, 1769–1772 | 1823–1843 | 1537 (384×96 = 4 round 96×96 faces), 1544 (128×128 framed), 1408* |
| Sana | 1505–1536 (no 1518, 1533), 1540–1543 | 1862–1878 | 1538, 1545, 1409* |
| Stella | 1591–1624, 1773, 1774, 1814–1817 | 1879–1896 | 1539, 1546, 1410* |
| Chiffon | 1661–1694, 1704, 1705 | 1844–1861 | — |

\* With the English name label: enold `sotesd`. SE has `sotesd_en` 1007/1008/1009.

- The town NPCs' busts are 2022–2155.
- The busts have a beige panel behind the shoulders that is part of the art, not the key.
- Recettear's adventurer busts are also 160×176 (the SotES mod-loader's crossover already maps one to the other).

### 5c. Monsters (sotesd.dll, 8bpp, index-0 key)

| key / name | id | sheet | cell | mirror | idle | walk | attack | hurt | variants (swap) |
|---|---|---|---|---|---|---|---|---|---|
| Green Slime | 1094 (+1708 160×160 tendril cels) | 320×960 | 80 | 24 | 0,1,2,1 ×6 | same | lunge `skill_65b660` 4..7 ×4; tendril 16..18 ×6 | 0..2 | Blue/Yellow/Red/Pink/Purple |
| Huge Bat (cave) | 1088 | 320×640 | 80 | 8 | 0,1,2,1 ×8 (flaps) | same | dive `skill_662a10` 5,6 ×4 | — | Killer, Vile Bat |
| Snake (forest) | 1095 | 320×960 | 80 | 24 | 0..2 ×6 | 4..6 ×6 | bite `skill_6636d0` 8,9,9 ×6 | 18,20 ×8 | Viper, Rattlesnake |
| Myconid (cave) | 1090 | 384×1344 | 96 | 28 | 0..2 ×8 | 4..7 ×8 | spores `skill_665e64` 12..14 ×4 | 0..2 | Poison, Trippy |
| Mothbee (forest) | 1089 | 320×640 | 80 | 16 | 0,1,2,1 ×6 | same | sting `skill_661ef8` 4,5 ×2 | — | Poison Mothbee |
| Skeletal Soldier (ruins) | 1943 | 1024×1280 | 128 | 40 | 0..2 ×12 | 8..13 ×5 | slash 16, 20..22; rise from bones `skill_6591f0` 32..35 | 0..2 | Skeletal Corporal |
| Kobold (forest) | 1638 | 768×960 | 96 | 40 | 0..3 ×14 | 8..13 ×5 | `skill_651018` 16,17 ×8; combo `skill_651cb8` 16,24,25 ×6; leap 29..31 | 14 ×16 | Kobold Ace |
| Merkid (shrine) | 1641 | 640×2304 | 160×128 | 36 | 0..3 ×10 | 4..7 ×8 | trident 12,13,13 / 24,25 / 28..31 ×6 | 21 ×16 | Merkid Mage, Lead Merkid, Salamandra |
| Org | 1755 (Swordmaster/Boss Org 1092, Centurion 2052, Archer 1091) | 640×2240 | 160 | 28 | 0..2 ×16 | 4..7 ×8 | club 16,17 / 20..22 ×7–8 | 15 ×16 | Org Lackey; Archer→Bowman |
| Ghost (ruins) | 1821 | 1024×1024 | 128 | 32 | 0..2 ×12 (floats) | same | 8,9,9 ×6; rush 17,18 | 7 ×16 | Ghost Mage, Ghost Warlock |
| Harpy | 1977 | 1024×768 | 128 | 24 | 0..3 ×6 (flying) | same | 12,13 ×4; cast 16 | 5 | Young / Black Harpy |
| Sabercat | 1339 | 512×1792 | 128 | 28 | 0..3 ×14 | 4..7 ×6 | pounce 8,9 / 20,21 ×6 | 25 ×16 | Saber-Panther, Black Panther, Cerberus (enold only) |
| Dragon Pup | 2238 | 512×1536 | 128 | 24 | 0..2 ×14 | same | fire breath 8..10 ×3; bite 16..19 | 5 | Ice Dragon Pup |
| Cocorat | 1709 | 768×768 | 96 | 32 | 0..2 ×14 | 8..11 ×4 | 16 ×8; 20 ×16 | 4 ×16 | Vicious Cocorat |
| Baby Aquamage | 2004 | 640×640 | 80 | 32 | 0..2 ×12 | same | cast 20,21 / 16,17 ×6–8 | 4 ×16 | Baby Blazemage |

Rough theming: **forest** (Snake, Mothbee, Kobold, Cocorat, Slime), **cave** (Bat, Myconid, Slime, Dragon Pup),
**ruins/catacomb** (Skeletal Soldier, Ghost, Org).

### 5c'. Bosses

| name | id | sheet | cell | mirror | notes |
|---|---|---|---|---|---|
| **Vile Skeleton** (boss 1) | 1093 | 1024×1280 | 128 | 40 | Same layout and clips as the Skeletal Soldier, unique art. Swap `0x6740b0` = Hopeful Skeleton / Skeletal Sergeant. |
| **Great Scorpion** | 1336 | 960×3840 | 240 | 32 | `stand` 0..2 ×16, `walk` 4..7 ×10, claw 16,17 ×10, tail sting 24,25 ×8, rear-up 26. Body box 100×64, foot (120, 239). |
| **Master Ghost** | 1964 | 896×1536 | 224×256 | 12 | Floats. `stand` 0..2 ×12, rush 8,9 ×8, cast 6,5 ×8, hurt 4. |
| **Dark Witch Selene** (final) | 2161 | 1024×2560 | 128 | 80 | `stand` 0..4 ×14, float 24..27, spear thrusts 40..47 ×6, cloak spin 33..38, spell 56..60 ×12, down 56..60 / hurt 32. Best "big boss" set: 98 non-empty cels. |
| Wyvern | 1987–1991 | — | 96…368 | 0 | **Not usable as a sprite.** The engine composes it from rotated part sheets (scales, claws, head at many angles); the clips index a part. Skip it, or use only the CG. |

Recommended boss for the SotES dungeon: **Selene** (humanoid, full move set) or the **Great Scorpion** (big
monster). Both have only a 16-tick `hit` cel for hurt, so add a fade for death.

### 5d. Effects (sotesd.dll, 8bpp, index-0 key)

| id | cell | content |
|---|---|---|
| 1033 | 64×64 | fireball / flame, 16 cels |
| 2054 | 160×160 | fire explosion ring, 16 cels |
| 2021 | 64×64 | green flame / poison, 16 cels |
| 1030 | 64×64 | water and ice orbs, bubbles, shards, glow ring |
| 1083 | 96×96 | ice crystal (2) |
| 1186 | 144×108 | crystal shards |
| 1087 | 160×192 | whirlwind, 3 cels |
| 2000 | 80×96 | small whirlwind |
| 1040 | 128×96 | wind feathers |
| 1086 | 64×64 | crescent slashes (purple, blue, orange) |
| 2003 | 192×96 | sword-slash streak |
| 1796 | 64×64 | smoke puff |
| 1031, 1036–1038, 1425 | — | glows / rings |
| 1150 | 64×64 | arrows at 8 angles |
| 2164 | 160×160 | hammer |
| 2168 | 64×64 | spinning sword |
| 1981 | 64×64 | music notes |

Draw additively or alpha-keyed. They are 8bpp with a black key and have no alpha. A soft glow looks better with
additive blending on black.

### 5e. Tiles and backgrounds (sotesd.dll)

Map cells are **32×32 px** (`0xc80` units). Tilesets are unregistered sheets that the map renderer cuts per tile.
For a 3D floor/wall retexture, crop these (x, y, w, h in px):

| theme | sheet | wall | floor / top |
|---|---|---|---|
| cave (rock) | 1045 512×256 | 64×64 seamless rock blocks: (0,0), (64,0), (128,0) … row 0–1 (light), (256,128), (320,128) (dark) | 1044 lower half (0,128,128,128); edge lines 1047, 1048 |
| dungeon grey brick | 1052 256×128 | (0,0,128,64) bricks; (128,32,64,32) cracked | ledge tiles (0,96,64,32), (96,96,32,32) |
| ruins sandstone | 1636 512×512 | (0,320,256,64) block wall; carved panels (192,128,64,64), (256,128,64,64) | (0,256,320,64) slab top |
| catacomb grey stone | 1973 256×192 | (0,0,128,64) | (0,64,128,64) |
| forest | 1059, 1060, 1061, 1075 | grass ledges / vine walls | — |

- Arches and doors: 1049 (cave mouths), 1051 / 1634 (stone arches, door), 1046 / 1058 / 1702 / 1969 (big doors).
- Stalactites: 1050, 1759, 1763, 1963.
- Menu / backdrop pictures (24bpp, opaque):

| id | picture |
|---|---|
| 1971 / 1972 | 640×480 mountain forest, day / night |
| 2169 | dark crystal cave |
| 1000–1003 | 640×352 parallax skies |
| 2321 | title art: Arche + Sana |
| 2271–2277 | 368×276 event CGs |

### 5f. BGM

- `sotesw.dll` DATA 1000–1047. 1023 is absent, and 1039 is the 12-byte `MUSICWMA` signature, not audio. Each
  track is a complete **ASF/WMA** file (GUID `3026b275…`), stereo, 5 s – 4.5 min. SE has the same ids with
  different bytes, plus `sotesp.dll` 1051 and 24001 and the arranged tracks in `sotesx_d2.dll`.
- The engine maps a BGM *index* to a DATA id in `0x5752e0` (calls to `0x5bc7c0`). It picks the index in
  `bgm_pick` (`0x40d9b0`) from the room's BGM kind and the encounter state:

| situation | index | DATA id |
|---|---|---|
| battle (foes near) | 40 | **1000** |
| strong-foe battle (threat ≥ 40) | 41 | **1001** |
| tier 3 (outmatched) | 42 | 1036 |
| town day / night | 1 / 43 | 1013 / 1019 |
| room kind 4/9/10 | 7 | 1024 |
| room kind 5/6/7 | 37 | 1037 |
| room kind 11/12 | 8 | 1034 |
| room kind 13/14 | 33 | 1021 |
| room kind 15/16 | 39 | 1026 |
| room kind 17 | 36 | 1035 |
| room kind 2/18 | 34 | 1003 |

  Which kind is cave vs. shrine is **not established**. Bosses use a per-room BGM override (roominfo `+0x144`) or
  event scripts.
- Good candidates: 1041 (272 s, the longest: likely the final/boss theme), 1000 / 1001 (battle). Listen before
  choosing. `extract.py --bgm` writes `bgm/bgm_<id>.wma`, and the OpenSummoners `res_explorer` plays them.
- **Playing them inside Recettear.** Recettear plays BGM as WAV through DirectMusic 8 segments (openrecet
  `docs/findings/audio-backend.md`), so the mod needs PCM.
  - On Windows, decode the WMA in-process with **Media Foundation**: `MFCreateMFByteStreamOnStream` or a temp
    file → `MFCreateSourceReaderFromByteStream` → set the output to `MFAudioFormat_PCM` → read samples → wrap them
    in a RIFF header → `IDirectMusicLoader8::GetObject(DMUS_OBJ_MEMORY)`.
  - Alternatives: **WMVCore** `WMCreateSyncReader` (XP-era, works on IStream), DirectShow `RenderFile` on a temp
    `.wma` (what SotES itself does), or MCI `open … type mpegvideo` (DirectShow underneath).
  - **Wine/Proton (Steam Deck) has no WMA decoder.** The SotES loader's `bgmfix` documents that Proton's GStreamer
    can't load libav, so there is no sound and a video placeholder window appears. Transcode offline with the system
    ffmpeg (as `sotes-mod-loader/steamdeck/bgm_transcode.py` does) to WAV/Ogg in `mod_data\`.

### 5g. Pitfalls

- **Rows are bottom-up.** Flip them, or every sheet comes out upside down.
- **Two keys.** 8bpp sheets key on palette **index** 0, not on the colour black: index 0 *is* black, but other
  indices can be black too and must stay opaque. 24bpp sheets key on magenta. Backgrounds and CGs have no key.
- **Palettes are embedded per sheet** (256 BGRx at `+0x20`). There is no shared palette.
  - Monster colour variants are palette-index remaps (§3) applied to the *same* pixels.
  - The party's outfit colours (SE "50+ colours") and the wardrobe mod rewrite palette ramps in the same way.
- **Two Arche sheets.** Drawing the sword swaps 1392 ↔ 1393 with identical frame numbers. Sword skills only exist
  on 1393.
- **Mirror twins.** Left-facing frames are `frame + mirror`, which differs per sheet (Arche 152 sheathed, 192
  drawn). The trailing rows past `2 × mirror` are empty.
- **Party sheets live in the exe**, everything else in `sotesd.dll`. The id collides with a WAVE in sotesd.
- **Edition-dependent:** only the `.rdata` clip/swap-table addresses (use `EDITION_VA`) and the localized UI art
  (`sotesd_en.dll` in SE). Character and monster ids, cells, mirrors, palettes and pixels are identical.
- **Not from files alone:**
  - bank cell sizes and mirror offsets (code immediates: baked into `RES`);
  - which clip is "the combo" (skill code: §5 names them by eye);
  - BGM room kinds;
  - monster death (engine behaviour, no art);
  - the Wyvern's part composition (code).

### 5h. Combat voices

Every party member has a **voice set**: up to 75 numbered *groups* (one per action). A cue plays one line of the
group at random. The lines come from the exe's **voice-line table**: 36-byte `.rdata` rows, ended by code 0.

| edition | table VA | rows |
|---|---|---|
| enold | `0x691018` | 283 |
| SE-EN (`sotes_en.exe`) | `0x65b0e8` | 294 |
| SE-JP (`sotes.exe`) | `0x6590e8` | 294 |

Readers: the per-character voice init `0x4289f0` (enold) and the SE boot sound registrar `0x59b3b0` (current
SE-EN build).

| off | type | field |
|---|---|---|
| +0x00 | u32 | character code: 50010 Arche, 50011 Sana, 50012 Stella, 50013 Chiffon |
| +0x04 | u16 | group (the action) |
| +0x08 | u16 | sound-slot index (sys+0x364 table; edition-specific) |
| +0x0a | u16 | **non-deluxe WAVE id** (0 = none) |
| +0x0c | i32 | cooldown ms |
| +0x18 | i32 | **non-deluxe bank**: 0 `sotesd.dll`, -1 `sotesp.dll`, 1 the exe itself |
| +0x1c | u16 | **deluxe WAVE id** in `sotesx_s.dll` (0 or 0x7fff = no deluxe line) |
| +0x20 | i32 | volume bias |

- **Banks.**
  - "Non-deluxe" = the original combat grunts, in every edition. Mostly `sotesd`; a few rows use `sotesp` or the exe.
  - "Deluxe" = re-recorded lines in `sotesx_s.dll`. Only the SE ships that file, and only the JP-SE engine loads it
    natively (`game-editions-and-voice.md`).
- **Format.** All clips are standard RIFF WAVE: PCM, mono, 22050 Hz, 16-bit, 0.1–4.8 s. They are resource type
  `"WAVE"`, integer ids, one language (1041). `setup.lua`'s `PE:resource` only walks type `"DATA"`. It needs a
  type parameter before it can read these.
- **Shared ids.** Non-deluxe ids and bytes are the **same in enold and SE**. All 186 shared clips are byte-identical.
  So one id table serves both editions.
- **Group numbers.**
  - Groups ≤ 26 and 72 mean the same thing in every edition.
  - The SE renumbered the skill groups (Arche +2, Sana +3, Stella +3..+5) and added new ones. Key on **(character,
    clip id)**, not on the group.
  - The table below uses SE groups. SE-JP has the same rows as SE-EN.

Common groups (identified from the cue sites in the enold engine; transcribed by Gemini 4 Hydrogen (`transcripts.tsv` in the listening set) and spot-checked blind):

| grp | action | cue site (enold) |
|---|---|---|
| 1 / 2 / 3 / 4 / 5 | attack shouts ("ei!", "haa!", "yaa!", "taa!") | Arche: sword skills (`0x461790`): 1 Snap Slash / Snap Thrust, 2 Thrust / Arcing Slash, 3 Combo Wide Slash, 4 Combo Slash / Wind Thrust, 5 Knight's Thrust / Leaping Slash. Sana / Stella (`0x45e830`): 1 the staff swing (Sana) / Stab (Stella), 3 / 5 the Water Shoot / Fire Handling variants |
| 6 | Fire Handling's rising column (Stella), Chiffon's attack | `0x45e830`, `0x456d30` |
| 7 | evade (Arche's backward roll, the Leap Back flip) | `0x461790`, `0x45e830`, the evade handlers |
| 8 | Arche pushing a crate (after 40 ticks) | pose 114 |
| 9 | hurt (the flinch) | `0x442a70` poses 0x68..0x6a, `0x457ff0` 98 / 99 |
| 11 | knocked down: the stagger meter breaks (pose 107, then "fallen" on landing) | `0x457ff0` |
| 12 | **KO** (the death pose 111 / 115) and the blown-back fall 112 | `0x457ff0` |
| 13 | fell into a pit / off the map, respawned | `0x4895c0` |
| 16 | falls asleep (the sleep status, pose 117) | `0x442a70` |
| 17 | hurt by fire (hit kind 8 / 14, 20 %), or a lava pit ("atsui!") | `0x457ff0` / `0x4895c0` |
| 18 | hurt by ice (hit kind 12, 20 %), or another pit ("tsumetai!") | same |
| 19 | hurt by hit kind 13 / 16 (always) | `0x457ff0` |
| 21 | battle start: foes near, the top threat < 40 | `0x58e780` (the party broadcaster `0x409520`) |
| 22 | battle start against a strong foe (threat ≥ 40) | same |
| 23 | victory fanfare ("daishouri!"; boss / event won, BGM 31) | `0x408730(0)` from the story scripts |
| 24 | Mark of Heroism obtained (BGM 30) | `0x408730(1)` |
| 25 / 26 | Sana / Stella pose 10, crouching on the ground: 25 "eetto..." (um...), then 26 queued "atta!" (found it!) | `0x45e830` pose 10 |
| 72 | **level up** ("reberu ga agatta!") | `0x55fdb0` (enold group 67) |
| 20 | sleep loop: no audio in either bank | — |

Ids per character, as **non-deluxe / deluxe**. A bare id is in `sotesd`; `p` = `sotesp`, `x` = the exe; deluxe is
always `sotesx_s`.

**Arche (50010)**

- **attack:** 1: 1341,1342 / 2235,2236 · 2: 1551,1552 / 2237,2238 · 3: 1343,1553,1554 / 2239,2240,2241 ·
  4: 1567,1568 / 2244,2245 · 5: 1344,1345 / 2242,2243
- **evade / effort:** evade 7: 1626,1627,1628 / 2246,2247,2248 · crate 8: 1629,1630 / 2279,2455
- **hurt / down:** hurt 9: 1304,1305,1346,1560,1561 / 2255..2259 · knockdown 11: 1347,1348,1564 / 2273,2274,2275 ·
  **KO 12: 1562,1563 / 2260,2261** · fell 13: 1579,1580,1581 / 2269,2270,2271 · asleep 16: 1578 / 2268 ·
  fire 17: 1575 / 2264 · ice 18: 1584 / 2263 · 19: 1576,1577 / 2265,2266
- **events:** battle 21: 1569,1570,1571 / 2249,2250,2251 · strong foe 22: 1572,1573 / 2252,2253 ·
  **victory 23: 1574 / 2254** · heroism 24: 1582 / 2272 · **level up 72: 1349,1583 / 2276,2277**
- **skills:**
  - Downstab 29: 1555,1556 / 2228,2241
  - Wind Thrust 30: 1559 / 2234
  - Twirling Slash 31 ("shinkuugiri!"): p1008 / 2233
  - The Full Moon 32 ("engetsu!"): p1007 / 2231
  - Final Combo Slash 34 (SE only; pose 10123, says "shouryuuken!"): p22004 / 2242
  - Buster Tornado 58+59 ("basutaa!" + "toruneedo!"; code: Buster Tornado II): 1565+1566 / 2278+2454
  - Unison with Chiffon 70+71 ("kaze yo waga chikara to nare" + "yunizon!"): 1307+1308 / 2280+2456
  - Cartwheel / Wide Slash / Jumpkick (33) are silent.

**Sana (50011)**

- **attack:** 1: 1386..1390 / 2281..2285 · 3: 1391..1394 / 2286..2289 · 5: 1395,1396,1397 / 2290,2291,2292
- **evade 7:** p1009,2011,p1010,2013 / 2293..2296
- **hurt / down:** hurt 9: 1311,1312,1328,1329,1330 / 2303..2307 · knockdown 11: 1359,1360,1361 / 2321,2322,2323 ·
  **KO 12: 1351,1352 / 2308,2309** · fell 13: 1369,1370,p1012 / 2317,2318,2319 · asleep 16: 1358,1373 / 2315,2316 ·
  fire 17: 1354 / 2311 · ice 18: 1353 / 2310 · 19: 1355,1356,1357 / 2312,2313,2314
- **events:** battle 21: 1363 / 2297 · strong foe 22: 1364,p1011 / 2298,2299 · **victory 23: 1366 / 2300** ·
  heroism 24: 1372 / 2320 · crouch 25 / found-it 26: 1415 / 2349, 1414 / 2348 · **level up 72: 1362 / 2324**
- **spells:**
  - Heal Water I–III 35: 1331,1413 / 2332,2333
  - Diamond Dust I–III 36: 1334,1399 / 2326,2327
  - Disillusion 38: 1333 / 2328
  - Antidote 39: 1398 / 2325
  - Illusion 40: 1400 / 2334
  - Mermaid Robe 41: 1401 / 2335
  - Teleportation 42: 1633 / 2343
  - Force Field 44: 1778 / 2329
  - Turbid Squall 45: 1779 / 2342
  - Splash 49: 1788 / 2341
  - Water Blow 51: 1945 / 2344
  - Heal Mist 52: 2242,2243 / 2330,2331
  - Crystal Bloom 53 (SE only): p22005,p22006,p22007 / —
  - Mirror Image 54: 1402 / 2336
  - Shield 55: 1403 / 2338
  - Sleep Mist 56: 1404,1405 / 2339,2340
  - Revival 57: 1406 / 2337
- **SE only:** "Sana is under attack!" call 27 (Arche leads): x22001,x22002 / —, and 28 (another leader):
  x22003,x22004 / —. Both are cued from `0x4957d0`.

**Stella (50012)**

- **attack:** 1: 1314,1315,1458 / 2393,2394,2395 · 3: 1459,1460 / 2396,2397 · 5: 1461,1462 / 2398,2399 ·
  6: 1463,1464 / 2400,2401
- **evade 7:** 1484,1485,1486 / 2402,2403,2404
- **hurt / down:** hurt 9: 1317,1318,1466,1467,1468 / 2411..2415 · knockdown 11: 1469,1470,1471 / 2429,2430,2431 ·
  **KO 12: 1489,1490,1491 / 2416,2417,2418** · fell 13: 1481,1482,1483 / 2425,2426,2427 ·
  asleep 16: 1476,1477 / 2423,2424 · fire 17: 1473 / 2420 · ice 18: 1472 / 2419 · 19: 1474,1475 / 2421,2422
- **events:** battle 21: 1478,1479,1480 / 2405,2406,2407 · strong foe 22: 1585,1586 / 2408,2409 ·
  **victory 23: 1487 / 2410** · heroism 24: 1587 / 2428 · crouch 25 / found-it 26: 1589,1590 / 2451,2452, 1588 / 2450 ·
  **level up 72: 1488 / 2432**
- **spells:**
  - Phoenix I/II 37: 1750 / 2446
  - Illusion 40: 1783 / 2442
  - Interceptor 46: 1984 / 2444
  - Shooting Star 47 (SE only): p22002,p22003 / —
  - Cerberus 48: 2305 / 2434
  - Life Force 50: 1780 / 2445
  - Dancing Swords 63 (SE only): p22001 / —
  - Blade 64: 1492 / 2433
  - Chaser I–III 65: 1493,1494 / 2436,2435
  - Disintegrate 66: 1495 / 2437
  - Explosion I/II 67: 1496,1497 / 2439,2438
  - Fire Wall I/II 68: 1498,1499 / 2441,2440
  - Inferno 69: 1500 / 2443

**Chiffon (50013)**

- attack 6: 1789,1790,1792,1793 / 2350..2353
- 14 ("sonnaaa!", queued in her handler `0x456d30`): 1794 / 2360
- battle 21: 1729,1730,1731 / 2354,2355,2356 · strong foe 22: 1732,1733 / 2357,2358
- victory 23: 1734 / 2359 · heroism 24: 1735 / 2361
- Unison 71 ("yunizon!"): 1791 / 2362

**Edition caveats:**

- **enold:** has every non-deluxe id above except the `p22xxx` / `x22xxx` SE additions (SE-only skills and the call
  for help). It has no `sotesx_s`, so there are no deluxe lines.
- **SE:**
  - Ships both banks. `sotesp 22001..22007` and the SE exe's own WAVE 22001..22005 are different resources with
    overlapping ids, so pick the module by the bank column.
  - The SE-only rows have no deluxe line. Deluxe 0 means nothing is registered. 0x7fff means deliberately silent in
    deluxe mode.
- **Deluxe is the voice the JP-SE engine plays by default.** EN-SE `sotes_en.exe` plays the non-deluxe set unless the
  OpenSummoners `ennse_voice` patch is installed.
- **For a Recettear guest:** attack = 1 (or 1–5), hurt = 9, KO = 12, victory = 23, level up = 72, battle start =
  21. Offer deluxe when `sotesx_s.dll` is present, else non-deluxe.

Reference listening set: `/mnt/ephemeral/recettear-mod-loader/summoners-voices/` (`index.tsv`, `transcripts.tsv`, `index.html`, one WAV
per id: `<who>/<action>_<module>_<id>.wav`).

## 6. Running the prototype

```
python3 tools/summoners/extract.py GAME_DIR OUT_DIR [--only=arche,kobold] [--no-entities] [--no-frames] [--bgm]
```

It writes `OUT_DIR/manifest.json` with, per entity: sheets (id, module, size, cell, mirror, anchor, non-empty
frames with cell and trim rects), clips (VA, frames, ticks, oneshot, loop_to, per-cel dx/dy), the box, and variants.
Images:

- `<group>/<key>/contact_<id>.png`: indexed cell grid.
- `clips.png`: every clip as a strip.
- `variant_*.png`
- `frames/<id>_<i>.png`: full cells, RGBA.
- `portraits/`, `effects/`, `tiles/`, `backgrounds/`, `bgm/`.

About 2.5 min and 120 MB per edition. Local runs: `/mnt/ephemeral/recettear-mod-loader/summoners-extract/{enold,ense}/`.
