#!/usr/bin/env python3
"""showcase3.py — the third showcase video (2026-12-08): the second one with (a) every beat that shows a 2D backdrop
re-captured with wide-backgrounds on (title, town map, fusion at the guild, the map after a defeat) and (b) the
Fortune Summoners crossover: the Summoners' Camp on the town map, the guests in the Adventurers' Guild, each guest's
moves and skills, and the Tonkiness Catacombs with its boss.  Same look, music and encodes as showcase.py /
showcase2.py (imported).

  tools/showcase/showcase3.py OLD_PARTS OLD2_PARTS CLIPS2 CLIPS3 DECK MUSIC.wav [-o OUTDIR] [--preview] [--only SEG] [--copies]

OLD_PARTS = showcase.py's parts (02_wide … 09_overlay are reused as rendered); OLD2_PARTS = showcase2.py's parts (the
rebalance and Deck segments that show no backdrop are reused as rendered); CLIPS2 = the 2nd showcase's clips; CLIPS3 =
the new clips (README.md "3rd showcase": wine_cap.sh with EXTRA_MODS=wide-backgrounds, summ_cap.sh), which win over
CLIPS2 by name.  Output: OUTDIR/showcase3_1080p60.mp4, _discord (< 20 MB), _readme (< 10 MB), _site (45 MB).
--crossover: only the summoners segments (the parts already rendered) + an end plate → showcase3_crossover_1080p60.mp4
and showcase3_crossover_discord.mp4 (< 20 MB).
"""
import argparse, os, subprocess, sys, tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import showcase as sc
import showcase2 as s2
from showcase import Seg, chip, pill, note, headline, W, H, FPS, CREAM, AMBER
from showcase2 import pieces, zoom

OLD = ["02_wide", "03_display", "04_hirefresh", "05_free", "06_fp", "07_wpage", "08_wardrobe"]
REDO2 = ["16_rb_map", "18_rb_fusion", "19c_rb_ins"]      # showcase2 segments rebuilt from the new clips
KICK = "mod · summoners"

# plan_summ.lua's move scripts (ticks): 40 lead-in, then per move 12 + the script's length
MOVES = {
    "arche": [("Three-hit combo", 93), ("Charged flame thrust", 155), ("Somersault slash", 91), ("Wave slash", 111)],
    "sana": [("Staff", 51), ("Charged shot: three water bolts", 140), ("Wind Cutter", 91), ("Ice: press again to raise it early", 127),
             ("Homing magic", 111), ("Orb ring", 121), ("Warp", 131)],
    "stella": [("Dagger", 51), ("Charge magic", 140), ("Explosion", 101), ("Ice: press again to raise it early", 127), ("Homing magic", 111),
               ("Orb ring", 121), ("Warp", 131)],
}


def move_times(who):
    """[(label, start s, length s)] of each move inside F<who>_moves.mkv"""
    t, out = 40, []
    for lab, n in MOVES[who]:
        t += 12
        out.append((lab, t / 60.0, n / 60.0))
        t += n
    return out


def moves_seg(name, who, clip, title, sub, cuts, zx, zy, zw=1152):
    """a guest's moves: for each move a piece (skip s into the move, length s, speed), a pill naming it"""
    mt = move_times(who)
    ps, t, s = [], 0.0, Seg(name, 0.0)
    labels = []
    for (lab, st, ln), cut in zip(mt, cuts):
        if cut is None:
            continue
        skip, d, sp = cut
        ps.append((0, st + skip, d, sp, zoom(zx, zy, zw, zw * 9 // 16)))
        labels.append((lab, t, t + d))
        t += d
    s.dur = t
    s.add(chip(KICK, title, sub), "tr", 0.4, min(t - 0.3, 6.0), my=40)
    for lab, a, b in labels:
        s.add(pill(lab, size=30, fill=AMBER), "bl", a + 0.08, b - 0.05, my=60, slide=0)
    return s, clip, pieces(ps)


def build(a):
    cdir = a.merged
    c = lambda n: ["-i", os.path.join(cdir, n + ".mkv")]
    segs = {}

    # 1 — the title screen, widened: what this is; the unlocked menu; the loader's line bottom left
    s = Seg("01_title", 5.6)
    s.add(headline(["Recettear", "Mod Loader"], "quality-of-life, widescreen and new content\nfor the Steam release"), "cr", 0.35, 3.0, y=560)
    s.add(chip("mod · unlock-menu", "Full title menu", "New Game+, Survival and the rest,\nwhatever your saves hold"), "cr", 3.1, y=620)
    segs[s.name] = (s, c("TITLE_title"), sc.game(a.title_start, s.dur))

    # S1 — the town map: the way to the camp
    s = Seg("24_sm_map", a.cmap_len)
    s.add(chip(KICK, "A New Place in Town", "the Summoners' Camp, Down from Recettear:\na crossover with Fortune Summoners"), "tr", 0.4, my=40)
    segs[s.name] = (s, c("Fcamp_map"), pieces([(0, a.cmap_start, s.dur, 1.0, "")]))

    # S2 — the camp: the day's story scene (sped up), then its menu
    s = Seg("25_sm_camp", a.camp_a_len + a.camp_b_len)
    s.add(chip(KICK, "The Summoners' Camp", "a story scene each day, chats, a daily gift;\nthe art comes from your own copy of Fortune Summoners"), "tc", 0.4, my=36, slide=0)
    s.add(note(f"{a.camp_speed:g}× speed"), "br", 0.4, a.camp_a_len - 0.1, my=40)
    segs[s.name] = (s, c("Fcamp_camp"), pieces([(0, a.camp_a, a.camp_a_len, a.camp_speed, ""), (0, a.camp_b, a.camp_b_len, 1.0, "")]))

    # S3 — the Adventurers' Guild: Left / Right on a row puts the guest on it
    s = Seg("26_sm_guild", 3 * a.guild_len)
    s.add(chip(KICK, "Three Guest Adventurers", "Left / Right on a row of the Adventurers' Guild:\nArche, Sana and Stella, with their own level and gear"), "tl", 0.4, my=40)
    segs[s.name] = (s, c("Farche_guild") + c("Fsana_guild") + c("Fstella_guild"),
                    pieces([(i, a.guild_start, a.guild_len, 1.0, "") for i in range(3)]))

    # S4..S6 — each guest's moves, zoomed in on her
    segs["27_sm_arche"] = moves_seg("27_sm_arche", "arche", c("Farche_moves"), "Arche", "a swordswoman, fighting in her own\nFortune Summoners animations",
                                    [(0.0, 1.5, 1.0), (0.8, 1.7, 1.0), (0.0, 1.2, 1.0), (0.2, 1.2, 1.0)], a.zx, a.zy)
    segs["28_sm_sana"] = moves_seg("28_sm_sana", "sana", c("Fsana_moves"), "Sana", "a mage of water and wind",
                                   [(0.0, 0.85, 1.0), (0.9, 1.4, 1.0), (0.2, 1.2, 1.0), (0.2, 1.8, 1.0), (0.0, 1.4, 1.0), (0.2, 1.5, 1.0),
                                    (0.3, 1.8, 1.0)], a.zx, a.zy)
    segs["29_sm_stella"] = moves_seg("29_sm_stella", "stella", c("Fstella_moves"), "Stella", "a sorceress with a dagger\nand a book of spells",
                                     [(0.0, 0.85, 1.0), (0.9, 1.4, 1.0), (0.15, 1.2, 1.0), (0.2, 1.8, 1.0), (0.0, 1.4, 1.0), (0.2, 1.5, 1.0),
                                      (0.3, 1.8, 1.0)], a.zx, a.zy)

    # S7 — the Catacombs: the guild's dungeon map, the floor banner, a floor per guest, the boss
    s = Seg("30_sm_cata", 0.0)
    ps = [(0, a.dmap_start, a.dmap_len, 1.0, ""), (1, a.enter_start, a.enter_len, 1.0, ""),
          (2, a.f2_start, a.fl_len, 1.0, ""), (3, a.f3_start, a.fl_len, 1.0, ""), (4, a.f4_start, a.fl_len, 1.0, "")]
    t1 = a.dmap_len + a.enter_len
    s.dur = t1 + 3 * a.fl_len
    s.add(chip(KICK, "A New Dungeon", "the Tonkiness Catacombs: on the guild's map,\nUp from Jade Way"), "bl", 0.4, t1 - 0.1, my=40)
    s.add(pill("five floors of Fortune Summoners' monsters", size=28, fill=AMBER), "tc", t1 + 0.2, my=36, slide=0)
    segs[s.name] = (s, c("Farche_dmap") + c("Farche_enter") + c("Farche_f2") + c("Fsana_f3") + c("Fstella_f1"), pieces(ps))

    s = Seg("31_sm_boss", a.boss_a_len + a.boss_b_len)
    s.add(chip(KICK, "The Master Ghost", "a new boss on 5F: it summons\nghosts and myconids"), "bl", 0.4, my=40)
    segs[s.name] = (s, c("Fboss_boss"), pieces([(0, a.boss_a, a.boss_a_len, 1.0, ""), (0, a.boss_b, a.boss_b_len, 1.0, "")]))

    # the crossover-only cut's end plate, over the boss fight going on (dimmed)
    s = Seg("32_sm_outro", 6.0)
    s.add(headline(["Fortune Summoners:", "Elemental Guests"],
                   f"a crossover mod for the Recettear Mod Loader\n{sc.REPO}\nfree + open source (MIT)  ·  you need your own copies of both games",
                   "center"), "cc", 0.6, 5.9)
    dim = ",eq=brightness=-0.10:saturation=0.85,gblur=sigma=3:enable='gte(t,0.5)'"
    segs[s.name] = (s, c("Fboss_boss"), sc.game(a.boss_b + a.boss_b_len, s.dur, dim))
    return segs


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("old"); ap.add_argument("old2"); ap.add_argument("clips2"); ap.add_argument("clips3"); ap.add_argument("deck")
    ap.add_argument("music")
    ap.add_argument("-o", "--outdir", default=os.path.expanduser("~/Videos/showcase"))
    ap.add_argument("--preview", action="store_true"); ap.add_argument("--only"); ap.add_argument("--copies", action="store_true")
    ap.add_argument("--crossover", action="store_true", help="only the summoners segments + an end plate -> showcase3_crossover_1080p60.mp4 / _discord.mp4")
    f = lambda n, d: ap.add_argument("--" + n, type=float, default=d)
    f("title-start", 0.6)
    f("cmap-start", 0.4); f("cmap-len", 4.1)
    f("camp-a", 3.0); f("camp-a-len", 5.0); f("camp-speed", 2.0); f("camp-b", 28.6); f("camp-b-len", 3.2)
    f("guild-start", 0.4); f("guild-len", 2.2)
    f("zx", 60); f("zy", 150)
    f("dmap-start", 0.2); f("dmap-len", 2.1); f("enter-start", 0.0); f("enter-len", 2.4)
    f("f2-start", 0.3); f("f3-start", 5.3); f("f4-start", 0.4); f("fl-len", 2.8)
    f("boss-a", 0.3); f("boss-a-len", 3.2); f("boss-b", 10.0); f("boss-b-len", 3.8)
    a = ap.parse_args()
    a.zx, a.zy = int(a.zx), int(a.zy)
    out = lambda n: os.path.join(a.outdir, n + ("_preview" if a.preview else "") + ".mp4")
    if a.copies:
        final = out("showcase3_1080p60")
        dur = dur_of(final)
        sc.small(final, os.path.join(a.outdir, "showcase3_discord.mp4"), dur, sc.DISCORD_MB)
        sc.small(final, os.path.join(a.outdir, "showcase3_readme.mp4"), dur, sc.README_MB, akb=96)
        sc.small(final, os.path.join(a.outdir, "showcase3_site.mp4"), dur, s2.SITE_MB, akb=160)
        return
    tmp = os.path.join(a.outdir, "parts_showcase3" + ("_preview" if a.preview else ""))
    os.makedirs(tmp, exist_ok=True)
    # CLIPS3 over CLIPS2, by name
    a.merged = tempfile.mkdtemp(prefix="sc3clips")
    for d in (a.clips2, a.clips3):
        for n in os.listdir(d):
            if n.endswith(".mkv"):
                p = os.path.join(a.merged, n)
                if os.path.lexists(p):
                    os.remove(p)
                os.symlink(os.path.join(os.path.abspath(d), n), p)
    new = build(a)
    # showcase2's own segments, rebuilt where a clip changed (its default cut points)
    a2 = s2_parser().parse_args(["-", "-", "-", "-"])
    a2.clips, a2.deck = a.merged, a.deck
    two = {seg.name: (seg, i, g) for seg, i, g in s2.build(a2)}

    def render(name, spec):
        p = os.path.join(tmp, name + ".mp4")
        if not a.only or name.startswith(a.only):
            print(" ", name, flush=True)
            sc.render_seg(spec[0], spec[1], spec[2], p, tmp, a.preview)
        return p

    if a.crossover:
        order = []
        for name in sorted(n for n in new if n != "01_title"):
            p = os.path.join(tmp, name + ".mp4")
            order.append(p if os.path.exists(p) and name != "32_sm_outro" else render(name, new[name]))
        final = out("showcase3_crossover_1080p60")
        dur = sc.assemble(order, [dur_of(p) for p in order], a.music, final, a.preview)
        print(final, f"{dur:.1f} s  {os.path.getsize(final) / 1048576:.1f} MB")
        if not a.preview:
            sc.small(final, os.path.join(a.outdir, "showcase3_crossover_discord.mp4"), dur, sc.DISCORD_MB)
        return
    order = []
    order.append(render("01_title", new["01_title"]))
    order += [os.path.join(a.old, n + ".mp4") for n in OLD]
    for name in two:                                              # the rebalance segments (the Deck and outro come later)
        if name.startswith(("21_", "22_", "23_")):
            continue
        order.append(render(name, two[name]) if name in REDO2 else os.path.join(a.old2, name + ".mp4"))
    for name in sorted(n for n in new if n not in ("01_title", "32_sm_outro")):
        order.append(render(name, new[name]))
    order += [os.path.join(a.old2, "21_deck_launcher.mp4"), os.path.join(a.old2, "22_deck_play.mp4"),
              os.path.join(a.old, "09_overlay.mp4"), os.path.join(a.old2, "23_outro.mp4")]
    if a.only:
        return
    durs = [dur_of(p) for p in order]
    final = out("showcase3_1080p60")
    dur = sc.assemble(order, durs, a.music, final, a.preview)
    print(final, f"{dur:.1f} s  {os.path.getsize(final) / 1048576:.1f} MB")
    if not a.preview:
        sc.small(final, os.path.join(a.outdir, "showcase3_discord.mp4"), dur, sc.DISCORD_MB)
        sc.small(final, os.path.join(a.outdir, "showcase3_readme.mp4"), dur, sc.README_MB, akb=96)
        sc.small(final, os.path.join(a.outdir, "showcase3_site.mp4"), dur, s2.SITE_MB, akb=160)


def dur_of(p):
    return float(subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", p],
                                capture_output=True, text=True).stdout)


def s2_parser():
    """showcase2's argument parser (its cut-point defaults), without running its main"""
    src = open(s2.__file__).read()
    body = src[src.index("    ap = argparse.ArgumentParser"):src.index("    a = ap.parse_args()")]
    ns = {"argparse": argparse, "os": os, "__doc__": ""}
    exec("def mk():\n" + body + "    return ap\n", ns)
    return ns["mk"]()


if __name__ == "__main__":
    main()
