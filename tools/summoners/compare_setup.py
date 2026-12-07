#!/usr/bin/env python3
"""Compare the summoners mod's setup output (mods/summoners/setup.lua, LuaJIT) with the Python prototype.

    compare_setup.py LUA_OUT PROTO_OUT GAME_DIR [-v]

LUA_OUT   = the mod's data folder after the setup ran (manifest.lua + TGAs + WMAs), e.g. <run>/mod_data/summoners
PROTO_OUT = extract.py's output for the same edition (manifest.json, frames/*.png, portraits/, tiles/, ...)
GAME_DIR  = the SotES install both read (for what the prototype only wrote as contact sheets: palette variants,
            effects; those are decoded here with extract.py's own functions)

Pixels: alpha must match everywhere, RGB wherever alpha != 0 (the Lua side writes transparent pixels as 0,0,0,0;
the prototype keeps the key colour under alpha 0).  Manifest: frame cell / trim rects, anims (frames, ticks, loop,
loop_to, per-cel dx / dy, VA, sheet), variants, portrait / effect / tile / background / BGM lists and sizes.
Entity sheets are written cropped to the right-facing rows: only frames below the kept limit are compared, the
left-facing twins are counted as skipped.  Exit 0 = everything matches.
"""
import json
import os
import re
import sys

import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import extract as X  # noqa: E402


# ── a reader for the manifest's Lua literal (data only) ───────────────────────────────────────────────────────────
TOK = re.compile(r'\s*(?:--[^\n]*\n\s*)*(?:(?P<str>"(?:\\.|[^"\\])*")|(?P<num>-?(?:0x[0-9a-fA-F]+|\d+(?:\.\d*)?(?:[eE][-+]?\d+)?))'
                 r'|(?P<name>[A-Za-z_]\w*)|(?P<p>[{}\[\]=,;]))')


def lua_literal(text):
    text = re.sub(r'^\s*(--[^\n]*\n\s*)*return\s+', '', text, count=1)
    toks, pos = [], 0
    while pos < len(text):
        m = TOK.match(text, pos)
        if not m or m.end() == pos:
            if text[pos:].strip() == '':
                break
            raise ValueError('manifest.lua: cannot parse at %d: %r' % (pos, text[pos:pos + 40]))
        pos = m.end()
        k = m.lastgroup
        toks.append((k, m.group(k)))
    i = 0

    def val():
        nonlocal i
        k, v = toks[i]
        i += 1
        if k == 'str':
            return bytes(v[1:-1], 'latin1').decode('unicode_escape')
        if k == 'num':
            return int(v, 0) if re.fullmatch(r'-?(0x[0-9a-fA-F]+|\d+)', v) else float(v)
        if k == 'name':
            return {'true': True, 'false': False, 'nil': None}[v]
        assert v == '{', v
        arr, d = [], {}
        while toks[i][1] != '}':
            if toks[i][1] == '[':
                i += 1
                key = val()
                assert toks[i][1] == ']'
                assert toks[i + 1][1] == '='
                i += 2
                d[key] = val()
            elif toks[i][0] == 'name' and toks[i + 1][1] == '=':
                key = toks[i][1]
                i += 2
                d[key] = val()
            else:
                arr.append(val())
            if toks[i][1] in (',', ';'):
                i += 1
        i += 1
        if not arr:
            return d
        if d:
            d.update({n + 1: x for n, x in enumerate(arr)})
            return d
        return arr
    return val()


# ── images ────────────────────────────────────────────────────────────────────────────────────────────────────────
def read_tga(path):
    b = open(path, 'rb').read()
    idlen, cmap, kind = b[0], b[1], b[2]
    w, h, bpp, desc = int.from_bytes(b[12:14], 'little'), int.from_bytes(b[14:16], 'little'), b[16], b[17]
    assert cmap == 0 and bpp == 32 and kind in (2, 10), (path, kind, bpp)
    p = 18 + idlen
    if kind == 2:
        a = np.frombuffer(b, np.uint8, w * h * 4, p).reshape(h, w, 4)
    else:
        out, n = bytearray(), w * h * 4
        while len(out) < n:
            c = b[p]
            p += 1
            if c & 0x80:
                out += b[p:p + 4] * ((c & 0x7f) + 1)
                p += 4
            else:
                k = (c + 1) * 4
                out += b[p:p + k]
                p += k
        a = np.frombuffer(bytes(out[:n]), np.uint8).reshape(h, w, 4)
    if not desc & 0x20:
        a = a[::-1]
    return a[:, :, [2, 1, 0, 3]]          # BGRA -> RGBA


def img_np(img):
    return np.frombuffer(bytes(img.px), np.uint8).reshape(img.h, img.w, 4)


def png(path):
    return np.asarray(Image.open(path).convert('RGBA'))


def same(a, b):
    """alpha equal everywhere, RGB equal where opaque -> (ok, differing pixel count)"""
    if a.shape != b.shape:
        return False, -1
    bad = (a[:, :, 3] != b[:, :, 3]) | ((a[:, :, 3] != 0) & (a[:, :, :3] != b[:, :, :3]).any(axis=2))
    return not bad.any(), int(bad.sum())


class Report:
    def __init__(self, verbose):
        self.verbose, self.fails, self.counts = verbose, [], {}

    def ok(self, what, n=1):
        self.counts[what] = self.counts.get(what, 0) + n

    def fail(self, msg):
        self.fails.append(msg)
        if self.verbose or len(self.fails) <= 40:
            print('  FAIL', msg)


def main(argv):
    args = [a for a in argv[1:] if not a.startswith('-')]
    if len(args) != 3:
        sys.exit(__doc__)
    lua_out, proto, game = args
    R = Report('-v' in argv)
    man = lua_literal(open(os.path.join(lua_out, 'manifest.lua'), encoding='latin1').read())
    pm = json.load(open(os.path.join(proto, 'manifest.json')))
    ed, mods = X.open_install(game)
    print('edition: lua %s, prototype %s, game %s' % (man['edition'], pm['edition'], ed))
    if not man['edition'] == pm['edition'] == ed:
        R.fail('edition differs')
    ents = {e[0]: e for e in X.ENTITIES}

    def tga(rel):
        return read_tga(os.path.join(lua_out, rel))

    # ── entities ──
    for key, e in sorted(man['entities'].items()):
        pe = pm['entities'].get(key)
        if pe is None:
            R.fail('%s: not in the prototype' % key)
            continue
        bw, bh, dx, dy = ents[key][4]
        if e['box'] != {'w': pe['box']['w'], 'h': pe['box']['h'], 'cell_dx': pe['box']['cell_dx'], 'cell_dy': pe['box']['cell_dy']}:
            R.fail('%s: box %r vs %r' % (key, e['box'], pe['box']))
        psheets = {s['res']: s for s in pe['sheets']}
        if sorted(s['res'] for s in e['sheets']) != sorted(psheets):
            R.fail('%s: sheets %r vs %r' % (key, [s['res'] for s in e['sheets']], sorted(psheets)))
        by_index = {}
        for si, s in enumerate(e['sheets'], 1):
            ps = psheets.get(s['res'])
            if ps is None:
                continue
            by_index[si] = s['res']
            for a, b in (('cell_w', 'cell_w'), ('cell_h', 'cell_h'), ('mirror', 'mirror_offset'), ('cols', 'cols'),
                         ('full_h', 'sheet_h'), ('w', 'sheet_w')):
                if s[a] != ps[b]:
                    R.fail('%s/%d: %s %r vs %r' % (key, s['res'], a, s[a], ps[b]))
            if [s['anchor']['x'], s['anchor']['y']] != ps['anchor_in_cell']:
                R.fail('%s/%d: anchor' % (key, s['res']))
            img = tga(s['file'])
            if img.shape[:2] != (s['h'], s['w']):
                R.fail('%s: %s is %r, manifest %dx%d' % (key, s['file'], img.shape, s['w'], s['h']))
            cells_kept = s['cols'] * s['rows']
            frames = s['frames']
            if isinstance(frames, list):
                frames = {n + 1: x for n, x in enumerate(frames)}
            pf = {f['i']: f for f in ps['frames']}
            for i, f in pf.items():
                if i >= cells_kept or (s['mirror'] and i not in frames and i >= s['mirror']):
                    R.ok('entity frames skipped (left-facing, not written)')
                    continue
                lf = frames.get(i)
                if lf is None:
                    R.fail('%s/%d: frame %d missing' % (key, s['res'], i))
                    continue
                if [lf['x'], lf['y'], lf['w'], lf['h']] != f['rect'] or [lf['tx'], lf['ty'], lf['tw'], lf['th']] != f['trim']:
                    R.fail('%s/%d: frame %d rects' % (key, s['res'], i))
                fp = os.path.join(proto, pe['group'], key, 'frames', '%d_%03d.png' % (s['res'], i))
                if os.path.exists(fp):
                    ok, n = same(img[lf['y']:lf['y'] + lf['h'], lf['x']:lf['x'] + lf['w']], png(fp))
                    if ok:
                        R.ok('entity frame PNGs equal')
                    else:
                        R.fail('%s/%d: frame %d: %d pixels differ' % (key, s['res'], i, n))
                else:
                    R.fail('%s: no prototype frame %s' % (key, fp))
            for i in frames:
                if i not in pf:
                    R.fail('%s/%d: frame %d not in the prototype' % (key, s['res'], i))
            R.ok('entity frames (manifest rects)', len(frames))
            # the whole kept sheet (empty cells too) against extract.py's decoder
            mod = [m for m, r, _ in ents[key][3] if r == s['res']][0]
            ref = img_np(X.decode_sheet(mods['exe' if mod == 'exe' else mod].resource('DATA', s['res'])))
            ok, n = same(img, ref[:img.shape[0]])
            R.ok('entity sheets equal') if ok else R.fail('%s/%d: sheet: %d pixels differ' % (key, s['res'], n))
        # variants
        pv = {v['name']: v for v in pe['variants']}
        for vk, v in sorted(e['variants'].items()):
            p = pv.get(v['name'])
            if p is None or p.get('swap_va') is None:
                R.fail('%s: variant %s not in the prototype' % (key, v['name']))
                continue
            if p['res'] != v['res'] or by_index.get(v['sheet']) != v['res']:
                R.fail('%s: variant %s res / sheet' % (key, vk))
            if p['contact'] != 'variant_%s.png' % vk:
                R.fail('%s: variant key %s vs %s' % (key, vk, p['contact']))
            mod = [m for m, r, _ in ents[key][3] if r == v['res']][0]
            swap = mods['exe'].va_bytes(int(p['swap_va'], 16), 0x208)
            ref = img_np(X.decode_sheet(mods['exe' if mod == 'exe' else mod].resource('DATA', v['res']), swap=swap))
            img = tga(v['file'])
            ok, n = same(img, ref[:img.shape[0]])
            R.ok('variant sheets equal') if ok else R.fail('%s: variant %s: %d pixels differ' % (key, vk, n))
        for name, p in pv.items():
            if p.get('swap_va') and not any(v['name'] == name for v in e['variants'].values()):
                R.fail('%s: prototype variant %s missing' % (key, name))
        # anims vs clips
        pc = pe['clips']
        if set(e['anims']) != set(pc):
            R.fail('%s: anims differ: lua-only %s, proto-only %s' % (key, sorted(set(e['anims']) - set(pc)),
                                                                     sorted(set(pc) - set(e['anims']))))
        for name, a in e['anims'].items():
            c = pc.get(name)
            if c is None:
                continue
            want = (c['frames'], c['ticks'], not c['oneshot'], c['loop_to'], c['dx'], c['dy'], int(c['va'], 16),
                    int(c['enold_va'], 16), c['sheet'], c['offset_mode'], c['group'])
            got = (a['frames'], a['ticks'], a['loop'], a['loop_to'], a['dx'], a['dy'], int(a['va'], 16),
                   int(a['enold_va'], 16), by_index.get(a['sheet']), a['offset_mode'], a['group'])
            if want != got:
                R.fail('%s: anim %s: %r vs %r' % (key, name, got, want))
            else:
                R.ok('anims equal')
    for key in pm['entities']:
        if key not in man['entities'] and key in ents and key in (
                'arche', 'sana', 'stella', 'chiffon', 'slime', 'bat', 'snake', 'myconid', 'mothbee', 'skeleton',
                'kobold', 'ghost', 'cocorat', 'masterghost', 'selene', 'vileskeleton'):
            R.fail('entity %s missing' % key)

    # ── portraits ──
    for who, p in sorted(man['portraits'].items()):
        pp = pm['portraits'].get(who, {})
        for kind, pkey, fn in (('busts', 'busts_160x176', 'bust_%d.png'), ('faces', 'face_crops_176x144', 'face_%d.png')):
            ids = [x['res'] for x in p[kind]]
            want = [r for r in pp.get(pkey, []) if os.path.exists(os.path.join(proto, 'portraits', who, fn % r))]
            if ids != want:
                R.fail('%s %s: %r vs %r' % (who, kind, ids, want))
            for x in p[kind]:
                f = os.path.join(proto, 'portraits', who, fn % x['res'])
                if os.path.exists(f):
                    ok, n = same(tga(x['file']), png(f))
                    R.ok('portraits equal') if ok else R.fail('%s %s %d: %d pixels differ' % (who, kind, x['res'], n))
        for x in p.get('icons', []):
            f = os.path.join(proto, 'portraits', 'icons', 'icon_%d.png' % x['res'])
            if not os.path.exists(f):
                R.fail('icon %d: no prototype file' % x['res'])
                continue
            ok, n = same(tga(x['file']), png(f))
            R.ok('icons equal') if ok else R.fail('icon %d: %d pixels differ' % (x['res'], n))

    # ── effects (the prototype wrote contact sheets only: decode here) ──
    for res, x in sorted(man['effects'].items()):
        pe = pm['effects'].get(str(res))
        if pe is None or [pe['sheet_w'], pe['sheet_h'], pe['cell_w'], pe['cell_h'], pe['cells']] != \
                [x['w'], x['h'], x['cell_w'], x['cell_h'], x['cells']]:
            R.fail('effect %d: manifest %r vs %r' % (res, x, pe))
        k = X.RES[res][3]
        ref = img_np(X.decode_sheet(mods['d'].resource('DATA', res), key=(None if k is None else 0)))
        ok, n = same(tga(x['file']), ref)
        R.ok('effects equal') if ok else R.fail('effect %d: %d pixels differ' % (res, n))

    # ── tiles, backgrounds ──
    for res, x in sorted(man['tiles'].items()):
        if pm['tiles'].get(str(res)) != [x['w'], x['h']]:
            R.fail('tiles %d: size' % res)
        ok, n = same(tga(x['file']), png(os.path.join(proto, 'tiles', 'tiles_%d.png' % res)))
        R.ok('tiles equal') if ok else R.fail('tiles %d: %d pixels differ' % (res, n))
        for name, rects in x['rects'].items():
            for r in rects:
                if r['x'] + r['w'] > x['w'] or r['y'] + r['h'] > x['h']:
                    R.fail('tiles %d: rect %s outside the sheet' % (res, name))
    for res, x in sorted(man['backgrounds'].items()):
        if pm['backgrounds'].get(str(res)) != [x['w'], x['h']]:
            R.fail('background %d: size' % res)
        ok, n = same(tga(x['file']), png(os.path.join(proto, 'backgrounds', 'bg_%d.png' % res)))
        R.ok('backgrounds equal') if ok else R.fail('background %d: %d pixels differ' % (res, n))

    # ── BGM: byte-identical to the prototype's --bgm files (else to the resource itself) ──
    pb = {b['res']: b['bytes'] for b in pm['bgm']}
    for res, x in sorted(man['bgm'].items()):
        data = open(os.path.join(lua_out, x['file']), 'rb').read()
        if pb.get(res) != x['bytes'] or len(data) != x['bytes']:
            R.fail('bgm %d: size' % res)
        f = os.path.join(proto, 'bgm', 'bgm_%d.wma' % res)
        ref = open(f, 'rb').read() if os.path.exists(f) else mods['w'].resource('DATA', res)
        R.ok('bgm byte-identical') if data == ref else R.fail('bgm %d: bytes differ' % res)

    for k, v in sorted(R.counts.items()):
        print('  %-48s %d' % (k, v))
    print('%s: %d failure(s)' % ('MATCH' if not R.fails else 'DIFFER', len(R.fails)))
    return 0 if not R.fails else 1


if __name__ == '__main__':
    sys.exit(main(sys.argv))
