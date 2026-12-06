#!/usr/bin/env python3
"""deck_reddit.py — the Steam Deck footage of both mod loaders as one clean clip (owner 2026-12-06): Recettear's
Deck segments of showcase2.py (21_deck_launcher + 22_deck_play) then SotES's (`../sotes-mods/tools/showcase/showcase.py`
13_deck), the same cuts / speeds / grade / dissolves, but no chips, pills, plates or audio.

  tools/showcase/deck_reddit.py RML_DECK_DIR SOTES_DECK.MOV [-o OUT.mp4]

RML_DECK_DIR = showcase2's DECK (a.mkv / b.mkv); SOTES_DECK.MOV = IMG_0165.MOV.  Output 1080p60 H.264, yuv420p,
faststart, silent (Reddit's player: 1080p max).  Keep the cut lists in sync with the two showcase scripts.
"""
import argparse, os, subprocess

W, H, FPS, XF = 1920, 1080, 60, 0.4
GRADE = ",eq=brightness=0.02:contrast=1.04:saturation=1.05"          # showcase2.DECK_GRADE
RML_A = [(0.3, 1.75, 2.0), (11.0, 4.15, 1.25)]                        # 21_deck_launcher (start, dur, speed)
RML_B = [(0.6, 2.6, 1.0), (7.4, 1.9, 1.0), (13.3, 2.95, 2.0), (22.0, 3.2, 1.25), (26.4, 4.7, 1.5)]   # 22_deck_play
SOTES = [(0.0, 2.8), (3.8, 4.4), (22.1, 2.7), (31.2, 4.0), (41.3, 6.0)]                                # 13_deck
SOTES_XF = 0.3


def piece(i, st, d, sp, f, lab):
    return (f"[{i}:v]trim=start={st}:duration={d * sp + 0.1:.3f},setpts=(PTS-STARTPTS)/{sp},fps={FPS},"
            f"scale={W}:{H}:flags=lanczos{f},trim=duration={d:.3f},setpts=PTS-STARTPTS,format=yuv444p,settb=1/{FPS}[{lab}];")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("rml"); ap.add_argument("sotes")
    ap.add_argument("-o", default=os.path.expanduser("~/Videos/showcase/deck_both_reddit.mp4"))
    a = ap.parse_args()
    g = ""
    # Recettear: two concatenated segments, joined by the showcase's XF dissolve
    for seg, (inp, cuts) in enumerate([(0, RML_A), (1, RML_B)]):
        labs = []
        for k, (st, d, sp) in enumerate(cuts):
            g += piece(inp, st, d, sp, GRADE, f"r{seg}_{k}"); labs.append(f"[r{seg}_{k}]")
        g += "".join(labs) + f"concat=n={len(labs)}:v=1:a=0,settb=1/{FPS}[r{seg}];"
    da = sum(c[1] for c in RML_A); db = sum(c[1] for c in RML_B)
    g += f"[r0][r1]xfade=transition=fade:duration={XF}:offset={da - XF:.3f}[rml];"
    t_rml = da + db - XF
    # SotES: five cuts with short dissolves (showcase.py deck_graph)
    for k, (st, d) in enumerate(SOTES):
        g += (f"[2:v]trim=start={st}:duration={d + SOTES_XF},setpts=PTS-STARTPTS,fps={FPS},"
              f"scale={W}:{H}:flags=lanczos,format=yuv444p,settb=1/{FPS}[s{k}];")
    cur, t = "s0", SOTES[0][1]
    for k in range(1, len(SOTES)):
        g += f"[{cur}][s{k}]xfade=transition=fade:duration={SOTES_XF}:offset={t - SOTES_XF:.3f}[sx{k}];"
        cur, t = f"sx{k}", t - SOTES_XF + SOTES[k][1]
    g += f"[rml][{cur}]xfade=transition=fade:duration={XF}:offset={t_rml - XF:.3f},format=yuv420p[v]"
    cmd = ["ffmpeg", "-y", "-hide_banner", "-loglevel", "error",
           "-i", os.path.join(a.rml, "a.mkv"), "-i", os.path.join(a.rml, "b.mkv"), "-i", a.sotes,
           "-filter_complex", g, "-map", "[v]", "-an", "-r", str(FPS),
           "-c:v", "libx264", "-preset", "slow", "-crf", "18", "-profile:v", "high", "-pix_fmt", "yuv420p",
           "-color_primaries", "bt709", "-color_trc", "bt709", "-colorspace", "bt709",
           "-movflags", "+faststart", a.o]
    subprocess.run(cmd, check=True)
    print(a.o, f"{t_rml + t - XF:.2f} s", f"{os.path.getsize(a.o) / 1e6:.1f} MB")


if __name__ == "__main__":
    main()
