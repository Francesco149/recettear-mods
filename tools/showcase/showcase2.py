#!/usr/bin/env python3
"""showcase2.py — the second showcase video (2026-12-06): the first video's segments 01–09 as rendered (their parts
are reused as they are), then Rebalance + QoL, the Steam Deck (the owner's phone recording, its sound dropped) and a
new end plate (with the "not played through yet, feedback welcome" line).  Same look as showcase.py (its plates,
motion and encodes are imported), same music (the user's own bgm/open.wav, looped).

  tools/showcase/showcase2.py OLD_PARTS CLIPS DECK MUSIC.wav [-o OUTDIR] [--preview] [--only SEG] [--copies]

OLD_PARTS = showcase.py's parts dir (01_title.mp4 … 09_overlay.mp4); CLIPS = the new clips (rml runs of the
scenario movies with tools/showcase/video plan_*.lua under wine, encoded per clip: CREQ_deal.mkv …; README.md "2nd
showcase"); DECK = a.mkv / b.mkv, 1080p cuts of the Deck recording (3 s and 29 s in).  Output: OUTDIR/
showcase2_1080p60.mp4, showcase2_discord.mp4 (< 20 MB, 720p60), showcase2_readme.mp4 (< 10 MB).
"""
import argparse, os, subprocess, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import showcase as sc
from showcase import Seg, chip, pill, note, headline, W, H, FPS, CREAM, AMBER

OLD = ["01_title", "02_wide", "03_display", "04_hirefresh", "05_free", "06_fp", "07_wpage", "08_wardrobe", "09_overlay"]
REPO = sc.REPO


def pieces(parts, extra=""):
    """[(input index, start s, duration s, speed, per-piece filter)] → one [v] (concatenated, W×H, FPS)"""
    g, labels = "", []
    for k, (i, st, d, sp, f) in enumerate(parts):
        g += (f"[{i}:v]trim=start={st}:duration={d * sp + 0.1:.3f},setpts=(PTS-STARTPTS)/{sp},fps={FPS},"
              f"scale={W}:{H}:out_color_matrix=bt709:out_range=tv:flags=lanczos{f},trim=duration={d:.3f},"
              f"setpts=PTS-STARTPTS,format=yuv444p[p{k}];")
        labels.append(f"[p{k}]")
    return g + "".join(labels) + f"concat=n={len(labels)}:v=1:a=0{extra}[v]"


def zoom(x, y, w=960, h=540):
    """punch in on a W×H/2 window at (x, y) (small text: the morning line)"""
    return f",crop={w}:{h}:{x}:{y},scale={W}:{H}:flags=lanczos"


DECK_GRADE = ",eq=brightness=0.02:contrast=1.04:saturation=1.05"


def build(a):
    c = lambda n: ["-i", os.path.join(a.clips, n + ".mkv")]
    segs = []

    # R1 — the Rebalance page: rows scrolled at 2×, then the preset switched live
    s = Seg("11_rb_page", a.page_len)
    s.add(chip("mod · rebalance", "Rebalance + QoL", "the rules the game hides, explained;\nbalance options off unless you pick them"), "tr", 0.4, 4.6, my=40)
    s.add(pill("a row per change, presets: Rebalanced · Classic+ · Off", size=26, fill=CREAM), "bl", 4.8, my=30)
    segs.append((s, c("CSET4_set"), pieces([(0, a.page_a, 5.0, 2.0, ""), (0, a.page_b, s.dur - 5.0, 1.0, "")])))

    # R2 — a request: the buy / sell banner, then the deal result line
    s = Seg("12_rb_deal", 5.2)
    s.add(chip("mod · rebalance", "Deal Result Line", "reputation, EXP and combo after each offer;\n“You are selling / buying” above the dial"), "tr", 0.4, my=30)
    segs.append((s, c("CREQ_deal"), pieces([(0, 0.2, s.dur, 1.0, "")])))

    # R3 — a haggle: They haggle · Combo lost · Out of patience
    s = Seg("13_rb_haggle", 4.3)
    s.add(pill("They haggle  ·  Combo x1 lost  ·  Out of patience", size=28), "tr", 0.3, my=40, slide=0)
    segs.append((s, c("CREQ_haggle"), pieces([(0, 0.0, s.dur, 1.0, "")])))

    # R3b — a request over the customer's budget: the hint on the dial, then the walk-off
    s = Seg("13b_rb_budget", 2.9)
    s.add(chip("mod · rebalance", "Over-Budget Hint", "the dial says when your price is more than they can pay;\nnever the price they would accept"), "br", 0.3, my=90)
    segs.append((s, c("CSHOP_overbudget"), pieces([(0, 0.4, s.dur, 1.0, "")])))

    # R4 — Near pin + Tear's first-time tip (Honest Tutorial)
    s = Seg("14_rb_tip", 5.0)
    s.add(chip("mod · rebalance", "Honest Tutorial", "Tear says what the game really rewards;\na tip the first time you see each result"), "tr", 0.5, my=30)
    segs.append((s, c("CREQ_nearpin"), pieces([(0, 1.2, s.dur, 1.0, "")])))

    # R5 — the morning: order reminder + autosave line (zoomed), then the shop with the tracker
    s = Seg("15_rb_morning", 4.6)
    s.add(chip("mod · rebalance", "Order Reminders", "a morning line, a tracker in the corner;\nan autosave to File 100 each day"), "bl", 0.4, my=40)
    segs.append((s, c("COLP_morning"), pieces([(0, 1.3, 2.3, 1.0, zoom(480, 150)), (0, 3.5, 2.3, 1.0, "")])))

    # R6 — the town map: real trip costs, market news
    s = Seg("16_rb_map", a.map_len)
    s.add(chip("mod · rebalance", "Trip Time on the Map", "what a stop or a dungeon run really costs;\nthe market news in force, bottom right"), "bl", 0.4, my=150)
    segs.append((s, c("CTOWN_map1") + c("CTOWN_map2"),
                 pieces([(0, a.map1, 2.6, 0.6, ""), (1, a.map2, a.map_len - 2.6, 0.35, "")])))

    # R7 — the Notebook: customer ledger with faces + deal history, the Orders page
    s = Seg("17_rb_ledger", a.led_len)
    s.add(chip("mod · rebalance", "The Notebook", "pause menu → Notebook: each customer's reputation,\ntheir face, and what they have paid you"), "tr", 0.4, my=40)
    segs.append((s, c("CSHOP_led"), pieces([(0, a.led_start, s.dur, a.led_speed, "")])))

    # R8 — fusion: the box names the copies it takes; stats in the item box
    s = Seg("18_rb_fusion", 4.2)
    s.add(chip("mod · rebalance", "Fusion Uses · Item Stats", "the box names the copies it takes;\ngear shows its stats"), "cl", 0.4, y=330)
    segs.append((s, c("CFUS_fus"), pieces([(0, a.fus_start, 2.7, 0.5, ""), (0, a.fus_start + 1.35, s.dur - 2.7, 1.0, "")])))

    # R9 — dungeon: drop labels (+ companions faded)
    s = Seg("19_rb_drops", a.drops_len)
    s.add(chip("mod · rebalance", "Drop Labels", "names over the loot near the adventurer, New! if it's\nnot in your book; Recette fades out of the way"), "tr", 0.4, my=150)
    segs.append((s, c("CDUN_drops"), pieces([(0, a.drops_start, s.dur, 1.0, "")])))

    # R10 — boss health bar
    s = Seg("20_rb_boss", a.boss_len)
    s.add(chip("mod · rebalance", "Boss Health Bar", "level and HP for the whole fight"), "br", 0.4, my=130)
    segs.append((s, c("CDUN_bossbar"), pieces([(0, a.boss_start, s.dur, 1.0, "")])))

    # D1 — Steam Deck: Steam's Configuration Tool entry opens the mods screen
    s = Seg("21_deck_launcher", 5.9)
    s.add(chip("steam deck", "Steam Deck", "one install from Desktop Mode; in Game Mode the\nConfiguration Tool opens the mods screen"), "tl", 0.4, my=40)
    s.add(note("phone recording  ·  2× / 1.25× speed"), "br", 0.8, my=40)
    segs.append((s, ["-i", os.path.join(a.deck, "a.mkv")],
                 pieces([(0, 0.3, 1.75, 2.0, DECK_GRADE), (0, 11.0, 4.15, 1.25, DECK_GRADE)])))

    # D2 — Steam Deck: the mods in play, right stick cameras
    s = Seg("22_deck_play", 0.0)
    plan = [("16:10 widescreen, every mod on", 0.6, 2.6, 1.0), ("the Notebook", 7.4, 1.9, 1.0),
            ("the mods' Options pages", 13.3, 2.95, 2.0), ("Free Camera  ·  right stick", 22.0, 3.2, 1.25),
            ("First Person  ·  right stick", 26.4, 4.7, 1.5)]
    t, ps = 0.0, []
    for lab, st, d, sp in plan:
        s.add(pill(lab, size=28, fill=AMBER), "tl", t + (0.3 if t == 0 else 0.1), t + d - 0.05, my=40, slide=0)
        ps.append((0, st, d, sp, DECK_GRADE))
        t += d
    s.dur = t
    segs.append((s, ["-i", os.path.join(a.deck, "b.mkv")], pieces(ps)))

    # end plate over a gameplay clip: the repo, licence, and the honest status
    s = Seg("23_outro", 9.0)
    s.add(headline(["Recettear Mod Loader"],
                   f"{REPO}\nfree + open source (MIT)  ·  you need your own copy of the game\n"
                   "early days: not yet played through a full run  ·  feedback welcome", "center"), "cc", 0.8, 8.9)
    dim = ",eq=brightness=-0.10:saturation=0.85,gblur=sigma=3:enable='gte(t,0.6)'"
    segs.append((s, ["-i", a.outro], sc.game(0, s.dur, dim)))
    return segs


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("old"); ap.add_argument("clips"); ap.add_argument("deck"); ap.add_argument("music")
    ap.add_argument("--outro", default=os.path.expanduser("~/data/recettear-mod-loader/win/vid-full2/out/outro.mkv"))
    ap.add_argument("-o", "--outdir", default=os.path.expanduser("~/Videos/showcase"))
    ap.add_argument("--preview", action="store_true"); ap.add_argument("--only"); ap.add_argument("--copies", action="store_true")
    # cut points that depend on the captures (seconds into the clip)
    ap.add_argument("--page-a", type=float, default=0.0); ap.add_argument("--page-b", type=float, default=12.9)
    ap.add_argument("--page-len", type=float, default=10.0)
    ap.add_argument("--map1", type=float, default=4.75); ap.add_argument("--map2", type=float, default=1.95)
    ap.add_argument("--map-len", type=float, default=4.9)
    ap.add_argument("--led-start", type=float, default=1.0); ap.add_argument("--led-len", type=float, default=6.0)
    ap.add_argument("--led-speed", type=float, default=1.5)
    ap.add_argument("--fus-start", type=float, default=1.4)
    ap.add_argument("--drops-start", type=float, default=0.3); ap.add_argument("--drops-len", type=float, default=2.8)
    ap.add_argument("--boss-start", type=float, default=0.0); ap.add_argument("--boss-len", type=float, default=2.8)
    a = ap.parse_args()
    out = lambda n: os.path.join(a.outdir, n + ("_preview" if a.preview else "") + ".mp4")
    if a.copies:
        final = out("showcase2_1080p60")
        dur = float(subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", final],
                                   capture_output=True, text=True).stdout)
        sc.small(final, os.path.join(a.outdir, "showcase2_discord.mp4"), dur, sc.DISCORD_MB)
        sc.small(final, os.path.join(a.outdir, "showcase2_readme.mp4"), dur, sc.README_MB, akb=96)
        return
    tmp = os.path.join(a.outdir, "parts_showcase2" + ("_preview" if a.preview else ""))
    os.makedirs(tmp, exist_ok=True)
    dur_of = lambda p: float(subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", p],
                                            capture_output=True, text=True).stdout)
    parts, durs = [], []
    for n in OLD:
        p = os.path.join(a.old, n + ".mp4")
        parts.append(p); durs.append(dur_of(p))
    new = build(a)
    for seg, inputs, graph in new:
        p = os.path.join(tmp, seg.name + ".mp4")
        if not a.only or seg.name.startswith(a.only):
            print(" ", seg.name, flush=True)
            sc.render_seg(seg, inputs, graph, p, tmp, a.preview)
        parts.append(p); durs.append(dur_of(p) if os.path.exists(p) else seg.dur)
    # the new segments go before the overlay (the loader) and the end plate
    order = list(range(8)) + list(range(9, 9 + len(new) - 1)) + [8, 9 + len(new) - 1]
    parts, durs = [parts[i] for i in order], [durs[i] for i in order]
    if a.only:
        return
    final = out("showcase2_1080p60")
    dur = sc.assemble(parts, durs, a.music, final, a.preview)
    print(final, f"{dur:.1f} s  {os.path.getsize(final) / 1048576:.1f} MB")
    if not a.preview:
        sc.small(final, os.path.join(a.outdir, "showcase2_discord.mp4"), dur, sc.DISCORD_MB)
        sc.small(final, os.path.join(a.outdir, "showcase2_readme.mp4"), dur, sc.README_MB, akb=96)


if __name__ == "__main__":
    main()
