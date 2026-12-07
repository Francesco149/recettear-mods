#!/usr/bin/env python3
"""Package mods/wide-backgrounds/strips/ as the GitHub release the mod's setup.lua downloads.

  tools/widebg/release_strips.py [--out DIR] [--publish]

Writes DIR (default out/widebg-release/<tag>/) = the strips + index.txt + SHA256SUMS; the tag is
wide-backgrounds-strips-<[setup] version of mods/wide-backgrounds/mod.toml>.  --publish runs `gh release create` on
Francesco149/recettear-mods with those files (outward-facing: only when the owner says so).  New strips = bump
[setup] version in mod.toml (the mod's update then re-runs the setup and fetches the new tag).
"""
import argparse, hashlib, pathlib, re, shutil, subprocess, sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
MOD = ROOT / 'mods' / 'wide-backgrounds'


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--out')
    ap.add_argument('--publish', action='store_true')
    a = ap.parse_args()
    toml = (MOD / 'mod.toml').read_text()
    m = re.search(r'\[setup\][^\[]*?version\s*=\s*"([^"]+)"', toml, re.S)
    if not m:
        sys.exit('no [setup] version in mod.toml')
    tag = 'wide-backgrounds-strips-' + m.group(1)
    src = MOD / 'strips'
    idx = src / 'index.txt'
    if not idx.exists():
        sys.exit(f'{idx} missing (tools/widebg/run.py export)')
    files = ['index.txt']
    for line in idx.read_text().splitlines():
        p = line.split()
        if len(p) >= 3 and not p[0].startswith('#'):
            files += [p[1], p[2]]
    out = pathlib.Path(a.out) if a.out else ROOT / 'out' / 'widebg-release' / tag
    out.mkdir(parents=True, exist_ok=True)
    sums = []
    for f in dict.fromkeys(files):
        shutil.copy2(src / f, out / f)
        sums.append(f'{hashlib.sha256((src / f).read_bytes()).hexdigest()}  {f}')
    (out / 'SHA256SUMS').write_text('\n'.join(sums) + '\n')
    total = sum((out / f).stat().st_size for f in dict.fromkeys(files))
    print(f'{tag}: {len(sums)} files, {total / 1e6:.1f} MB -> {out}')
    if a.publish:
        assets = [str(out / 'SHA256SUMS')] + [str(out / f) for f in dict.fromkeys(files)]
        subprocess.run(['gh', 'release', 'create', tag, '--repo', 'Francesco149/recettear-mods', '--title',
                        f'Wide Backgrounds strips {m.group(1)}', '--notes',
                        'Side strips for the wide-backgrounds mod, downloaded by its first-time setup. '
                        'Not a mod release: install the mod from the launcher.'] + assets, check=True)


if __name__ == '__main__':
    main()
