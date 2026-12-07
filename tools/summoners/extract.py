#!/usr/bin/env python3
"""Fortune Summoners (SotES) art extractor — reference prototype for the LuaJIT re-implementation.

    extract.py GAME_DIR OUT_DIR [--only=KEY,KEY] [--no-entities] [--no-frames] [--bgm]

GAME_DIR = a Fortune Summoners install: old EN (Steam 203510: sotes.exe + sotesd/sotesp/sotesw.dll) or the Special
Edition (Steam 1381770: sotes.exe / sotes_en.exe + sotesd.dll, sotesd_en.dll, sotesp.dll, sotesw.dll, sotesx_*.dll).
The Steam exes are SteamStub-packed: only .text is encrypted, .rdata / .data / .rsrc are plain, which is all this reads.
0-byte placeholder files are skipped; DLLs are also looked for in GAME_DIR/rhost-assets (the OpenSummoners staging).

Everything is read from the FILES (PE parsed by hand, no LoadLibrary), the way the LuaJIT side will do it.  Nothing it
writes may be committed or shipped (it is the user's game art).  Python 3 stdlib only; PIL, if present, only adds text
labels to the contact sheets.  Spec + recipes: recettear-mods docs/mods/summoners-assets.md.

Output: OUT_DIR/manifest.json, OUT_DIR/<group>/<key>/{contact_<res>.png, clips.png, frames/<res>_<i>.png, ...}.
"""
import json
import os
import struct
import sys
import zlib

# ── PE ─────────────────────────────────────────────────────────────────────────────────────────────────────────────


class PE:
    """A PE file read from disk: sections + the resource tree (type -> name -> first language)."""

    def __init__(self, path):
        with open(path, 'rb') as f:
            self.d = f.read()
        d = self.d
        e = struct.unpack_from('<I', d, 0x3c)[0]
        if d[e:e + 4] != b'PE\0\0':
            raise ValueError('not a PE: ' + path)
        nsec, optsz = struct.unpack_from('<H', d, e + 6)[0], struct.unpack_from('<H', d, e + 20)[0]
        opt = e + 24
        self.image_base = struct.unpack_from('<I', d, opt + 28)[0]
        rsrc_rva = struct.unpack_from('<I', d, opt + 96 + 2 * 8)[0]
        self.secs = {}
        for i in range(nsec):
            o = opt + optsz + 40 * i
            name = d[o:o + 8].rstrip(b'\0').decode('latin1')
            vsize, va, rsize, raw = struct.unpack_from('<IIII', d, o + 8)
            self.secs[name] = (va, vsize, raw, rsize)
        self.res = {}
        if rsrc_rva:
            self._walk(self.off(rsrc_rva))

    def off(self, rva):
        for va, vs, raw, rs in self.secs.values():
            if va <= rva < va + max(vs, rs):
                return rva - va + raw
        raise ValueError('rva %#x outside every section' % rva)

    def va_bytes(self, va, n):
        o = self.off(va - self.image_base)
        return self.d[o:o + n]

    def _walk(self, base):
        d = self.d

        def entries(o):
            nn, ni = struct.unpack_from('<HH', d, o + 12)
            for i in range(nn + ni):
                nm, tg = struct.unpack_from('<II', d, o + 16 + 8 * i)
                if nm & 0x80000000:
                    so = base + (nm & 0x7fffffff)
                    n = struct.unpack_from('<H', d, so)[0]
                    nm = d[so + 2:so + 2 + 2 * n].decode('utf-16le')
                yield nm, tg & 0x7fffffff

        for t, tg in entries(base):
            for n, ng in entries(base + tg):
                for _l, lg in entries(base + ng):
                    rva, size = struct.unpack_from('<II', d, base + lg)
                    self.res.setdefault((t, n), (rva, size))
                    break

    def resource(self, rtype, rid):
        r = self.res.get((rtype, rid))
        if r is None:
            return None
        o = self.off(r[0])
        return self.d[o:o + r[1]]


# ── the Lizsoft sheet container (engine 0x5b7c10 / 0x5b7800, OpenSummoners src/bitmap_session.c) ──────────────────

def sheet_header(b):
    """(w, h, bpp, pixel_offset) of a DATA sheet blob, or None.  Self-rebasing table: every field is stored + base."""
    if b is None or len(b) < 0x458:
        return None
    u = lambda o: struct.unpack_from('<i', b, o)[0]
    base = u(0x448)
    if u(0x438) - base != 0x2711:
        return None
    po = u(0x450) - base
    if not 0 <= po <= 0x80:
        return None
    bpp = (struct.unpack_from('<h', b, 0x430)[0] - base) & 0xffff
    hi, wi = u(0x18) - base, u(0x440) - base
    try:
        h = u(0x420 + 4 * hi) - base
        w = u(4 + 4 * wi) - base
    except struct.error:
        return None
    if bpp not in (8, 24) or not (0 < w <= 8192 and 0 < h <= 16384):
        return None
    return w, h, bpp, 0x458 + po


class Image:
    """RGBA, top-down rows."""

    def __init__(self, w, h, px=None):
        self.w, self.h = w, h
        self.px = px if px is not None else bytearray(w * h * 4)

    def crop(self, x, y, w, h):
        out = Image(w, h)
        for r in range(h):
            sy = y + r
            if 0 <= sy < self.h:
                x0, x1 = max(x, 0), min(x + w, self.w)
                if x1 > x0:
                    out.px[(r * w + x0 - x) * 4:(r * w + x1 - x) * 4] = self.px[(sy * self.w + x0) * 4:(sy * self.w + x1) * 4]
        return out

    def paste(self, src, dx, dy, alpha=True):
        for r in range(src.h):
            y = dy + r
            if not 0 <= y < self.h:
                continue
            for c in range(src.w):
                x = dx + c
                if not 0 <= x < self.w:
                    continue
                s = (r * src.w + c) * 4
                if alpha and src.px[s + 3] == 0:
                    continue
                o = (y * self.w + x) * 4
                self.px[o:o + 4] = src.px[s:s + 4]

    def fill(self, rgba):
        self.px = bytearray(bytes(rgba) * (self.w * self.h))

    def opaque_rect(self):
        """Tight bbox of alpha != 0 (the engine's trim, 0x5b6f80), or None when empty."""
        xs, ys = [], []
        w = self.w
        for y in range(self.h):
            row = self.px[y * w * 4 + 3:(y + 1) * w * 4:4]
            if any(row):
                ys.append(y)
                nz = [i for i, a in enumerate(row) if a]
                xs += (nz[0], nz[-1])
        if not ys:
            return None
        return [min(xs), ys[0], max(xs) - min(xs) + 1, ys[-1] - ys[0] + 1]

    def scaled(self, s):
        out = Image(self.w * s, self.h * s)
        for y in range(out.h):
            sr = (y // s) * self.w
            row = bytearray()
            for x in range(self.w):
                row += self.px[(sr + x) * 4:(sr + x) * 4 + 4] * s
            out.px[y * out.w * 4:(y + 1) * out.w * 4] = row
        return out

    def save(self, path):
        raw = b''.join(b'\0' + bytes(self.px[y * self.w * 4:(y + 1) * self.w * 4]) for y in range(self.h))

        def chunk(t, data):
            c = struct.pack('>I', len(data)) + t + data
            return c + struct.pack('>I', zlib.crc32(t + data) & 0xffffffff)
        png = b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', self.w, self.h, 8, 6, 0, 0, 0))
        png += chunk(b'IDAT', zlib.compress(raw, 6)) + chunk(b'IEND', b'')
        with open(path, 'wb') as f:
            f.write(png)


def decode_sheet(blob, key='auto', swap=None):
    """A DATA sheet -> Image.  Rows are stored bottom-up (a DIB).  Key (engine quirk #47 + the 8bpp converters):
    8bpp: pixels whose INDEX == the bank's colour key (0 for every character / monster / effect bank) are transparent;
    24bpp: pixels == 0xFF00FF (magenta) are transparent; key=None = opaque (banks registered with 0x1ffffff).
    swap = a 520-byte palette-variant table (engine 0x417bc0): palette[dst[i]] = palette[src[i]]."""
    w, h, bpp, po = sheet_header(blob)
    stride = (w * bpp // 8 + 3) & ~3
    img = Image(w, h)
    px = img.px
    if bpp == 8:
        pal = bytearray(blob[0x20:0x420])          # 256 x B G R x
        if swap is not None:
            src = list(pal)
            for i in range(256):
                d, s = swap[2 + i], swap[0x102 + i]
                if s == 0:
                    break
                pal[4 * d:4 * d + 4] = bytes(src[4 * s:4 * s + 4])
        k = 0 if key == 'auto' else key
        lut = [bytes((pal[4 * i + 2], pal[4 * i + 1], pal[4 * i], 0 if i == k else 255)) for i in range(256)]
        for y in range(h):
            row = blob[po + (h - 1 - y) * stride:po + (h - 1 - y) * stride + w]
            px[y * w * 4:(y + 1) * w * 4] = b''.join(lut[i] for i in row)
    else:
        keyed = key is not None
        for y in range(h):
            row = blob[po + (h - 1 - y) * stride:po + (h - 1 - y) * stride + 3 * w]
            out = bytearray(w * 4)
            out[0::4], out[1::4], out[2::4] = row[2::3], row[1::3], row[0::3]
            a = bytearray(b'\xff' * w)
            if keyed:
                for x in range(w):
                    if row[3 * x] == 0xff and row[3 * x + 1] == 0 and row[3 * x + 2] == 0xff:
                        a[x] = 0
            out[3::4] = a
            px[y * w * 4:(y + 1) * w * 4] = out
    return img


# ── tables (RE'd from the engine; numbers only, no game data) ───────────────────────────────────────────────────────

# res -> (cell w, cell h, mirror offset, colour key).  From the bank registrations (enold 0x5748c0 calls + the inline
# ones; SE 0x5937c0) and the bank descriptors' first u16 (the left-facing frame offset).  Identical in both editions.
# key: 0 = 8bpp index 0 / 24bpp magenta, None = opaque (0x1ffffff), 'm' = magenta (0xff00ff).
RES = {
    # party (EXE-embedded DATA)
    1392: (80, 80, 152, 0), 1393: (80, 80, 192, 0), 1394: (80, 96, 8, 0), 1395: (80, 80, 16, 0),
    1396: (80, 80, 136, 0), 1397: (80, 80, 16, 0), 1398: (80, 80, 160, 0), 1399: (80, 80, 16, 0),
    1404: (64, 64, 32, 0),
    # monsters / bosses (sotesd.dll)
    1094: (80, 80, 24, 0), 1708: (160, 160, 8, 0), 1088: (80, 80, 8, 0), 1095: (80, 80, 24, 0), 1090: (96, 96, 28, 0),
    1089: (80, 80, 16, 0), 1943: (128, 128, 40, 0), 1093: (128, 128, 40, 0), 1638: (96, 96, 40, 0),
    1641: (160, 128, 36, 0), 1755: (160, 160, 28, 0), 1092: (160, 160, 32, 0), 2052: (160, 160, 32, 0),
    1091: (160, 160, 32, 0), 1821: (128, 128, 32, 0), 1977: (128, 128, 24, 0), 1339: (128, 128, 28, 0),
    2238: (128, 128, 24, 0), 1709: (96, 96, 32, 0), 2004: (80, 80, 32, 0), 1964: (224, 256, 12, 0),
    1336: (240, 240, 32, 0), 2161: (128, 128, 80, 0),
    1987: (144, 144, 0, 0), 1988: (240, 240, 0, 0), 1989: (144, 144, 0, 0), 1990: (96, 96, 0, 0), 1991: (368, 368, 0, 0),
    # effects
    1030: (64, 64, 0, 0), 1031: (96, 96, 0, 0), 1033: (64, 64, 0, 0), 1036: (128, 128, 0, 0), 1037: (176, 176, 0, 0),
    1038: (80, 80, 0, 0), 1040: (128, 96, 12, 0), 1083: (96, 96, 1, 0), 1086: (64, 64, 40, 0), 1087: (160, 192, 0, 0),
    1150: (64, 64, 0, 0), 1186: (144, 108, None, None), 1425: (144, 144, 0, 0), 1796: (64, 64, 0, 0),
    1981: (64, 64, 0, 0), 2000: (80, 96, 0, 0), 2003: (192, 96, 1, 0), 2021: (64, 64, 0, 0), 2054: (160, 160, 0, 0),
    2164: (160, 160, 12, 0), 2168: (64, 64, 24, 0),
    # faces
    1537: (96, 96, None, 'm'), 1538: (96, 96, None, 'm'), 1539: (96, 96, None, 'm'),
}

# Body box from the character init (entity_setup: w, h in 1/100 px; dx, dy = where the cell's top-left sits relative to
# the box's top-left).  Foot anchor in the cell = (-dx + w/200, -dy + h/100): bottom-centre for every one below.
ENTITIES = [
    # key, English name, group, sheets [(module, res, role)], box (w, h, dx, dy), variants [(name, swap VA, res)],
    # clip sheets {clip group: res} (named = engine-state clips, skill = the skill code's clips, common = party shared)
    ('arche', 'Arche', 'party', [('exe', 1392, 'body, sword sheathed (bank 139)'),
                                 ('exe', 1393, 'body, sword drawn: every sword skill (bank 140)'),
                                 ('exe', 1394, 'tall 80x96 cels: leaping / overhead skills (bank 141)'),
                                 ('exe', 1395, 'down / sleep / sit poses (bank 142)')],
     (2000, 5600, -30, -24), [], {'named': 1392, 'skill': 1393, 'common': 1392}),
    ('sana', 'Sana', 'party', [('exe', 1396, 'body + every spell (bank 143)'), ('exe', 1397, 'down / sleep / sit (144)')],
     (2000, 5600, -30, -24), [], {'named': 1396, 'skill': 1396, 'common': 1396}),
    ('stella', 'Stella', 'party', [('exe', 1398, 'body + every spell (bank 145)'), ('exe', 1399, 'down / sleep / sit (146)')],
     (2000, 5600, -30, -24), [], {'named': 1398, 'skill': 1398, 'common': 1398}),
    ('chiffon', 'Chiffon (wind elemental)', 'party', [('exe', 1404, 'body (bank 336)')], (2000, 2000, -22, -22), [],
     {'named': 1404, 'skill': 1404}),
    ('slime', 'Green Slime', 'monster', [('d', 1094, 'body (bank 268)'), ('d', 1708, 'Yellow+ slimes: tendril strike (269)')],
     (3200, 3200, -24, -46), [('Blue Slime', 0x672440, 1094), ('Yellow Slime', 0x672648, 1094), ('Red Slime', 0x672850, 1094),
                              ('Pink Slime', 0x672A58, 1094), ('Purple Slime', 0x672C60, 1094)], {'named': 1094, 'skill': 1094}),
    ('bat', 'Huge Bat', 'monster', [('d', 1088, 'body (bank 288)')], (4000, 4000, -20, -20),
     [('Killer Bat', 0x672E68, 1088), ('Vile Bat', 0x673070, 1088)], {'named': 1088, 'skill': 1088}),
    ('snake', 'Snake', 'monster', [('d', 1095, 'body (bank 294)')], (5600, 4000, -12, -40),
     [('Viper', 0x672E68, 1095), ('Rattlesnake', 0x673070, 1095)], {'named': 1095, 'skill': 1095}),
    ('myconid', 'Myconid', 'monster', [('d', 1090, 'body (bank 291)')], (3200, 6400, -32, -32),
     [('Poison Myconid', 0x6748D0, 1090), ('Trippy Myconid', 0x674AD8, 1090)], {'named': 1090, 'skill': 1090}),
    ('mothbee', 'Mothbee', 'monster', [('d', 1089, 'body (bank 297)')], (4000, 4000, -20, -20),
     [('Poison Mothbee', 0x6748D0, 1089)], {'named': 1089, 'skill': 1089}),
    ('skeleton', 'Skeletal Soldier', 'monster', [('d', 1943, 'body (bank 301)')], (3600, 8000, -48, -48),
     [('Skeletal Corporal', 0x6740B0, 1943)], {'named': 1943, 'skill': 1943}),
    ('kobold', 'Kobold', 'monster', [('d', 1638, 'body (bank 314)')], (3200, 5600, -32, -40),
     [('Kobold Ace', 0x673480, 1638)], {'named': 1638, 'skill': 1638}),
    ('merkid', 'Merkid', 'monster', [('d', 1641, 'body (bank 322)')], (3200, 7200, -64, -56),
     [('Merkid Mage', 0x6748D0, 1641), ('Lead Merkid', 0x674AD8, 1641), ('Salamandra', 0x674CE0, 1641)],
     {'named': 1641, 'skill': 1641}),
    ('org', 'Org', 'monster', [('d', 1755, 'Org (bank 264)'), ('d', 1092, 'Org Swordmaster / Boss Org (262)'),
                               ('d', 2052, 'Org Centurion (263)'), ('d', 1091, 'Org Archer (266)')],
     (3600, 7800, -64, -82), [('Org Lackey', 0x6748D0, 1755), ('Org Bowman', 0x6748D0, 1091)], {'named': 1755, 'skill': 1755}),
    ('ghost', 'Ghost', 'monster', [('d', 1821, 'body (bank 279)')], (4000, 4800, -44, -48),
     [('Ghost Mage', 0x673688, 1821), ('Ghost Warlock', 0x673890, 1821)], {'named': 1821, 'skill': 1821}),
    ('harpy', 'Harpy', 'monster', [('d', 1977, 'body (bank 283)')], (3200, 6400, -48, -48),
     [('Young Harpy', 0x673A98, 1977), ('Black Harpy', 0x673CA0, 1977)], {'named': 1977, 'skill': 1977}),
    ('panther', 'Sabercat', 'monster', [('d', 1339, 'body (bank 309)')], (6400, 4800, -32, -80),
     [('Saber-Panther', 0x6742B8, 1339), ('Black Panther', 0x6744C0, 1339), ('Cerberus', 0x6746C8, 1339)],
     {'named': 1339, 'skill': 1339}),
    ('dragonpup', 'Dragon Pup', 'monster', [('d', 2238, 'body (bank 286)')], (6400, 6400, -32, -32),
     [('Ice Dragon Pup', 0x673EA8, 2238)], {'named': 2238, 'skill': 2238}),
    ('cocorat', 'Cocorat', 'monster', [('d', 1709, 'body (bank 319)')], (4000, 6400, -28, -32),
     [('Vicious Cocorat', 0x6748D0, 1709)], {'named': 1709, 'skill': 1709}),
    ('babymage', 'Baby Aquamage', 'monster', [('d', 2004, 'body (bank 316)')], (3200, 4800, -24, -32),
     [('Baby Blazemage', 0x673278, 2004)], {'named': 2004, 'skill': 2004}),
    ('vileskeleton', 'Vile Skeleton', 'boss', [('d', 1093, 'body (bank 299)')], (3600, 8000, -48, -48),
     [('Hopeful Skeleton / Skeletal Sergeant', 0x6740B0, 1093)], {'named': 1093, 'skill': 1093}, 'skeleton'),
    ('masterghost', 'Master Ghost', 'boss', [('d', 1964, 'body (bank 282)')], (8000, 9600, -72, -96), [],
     {'named': 1964, 'skill': 1964}),
    ('scorpion', 'Great Scorpion', 'boss', [('d', 1336, 'body (bank 303)')], (10000, 6400, -70, -175), [],
     {'named': 1336, 'skill': 1336}),
    ('selene', 'Dark Witch Selene', 'boss', [('d', 2161, 'body (bank 318)')], (2400, 8800, -52, -28), [],
     {'named': 2161, 'skill': 2161}),
    ('wyvern', 'Wyvern', 'boss', [('d', 1989, 'body (bank 306)'), ('d', 1987, 'part (304)'), ('d', 1988, 'part (305)'),
                                  ('d', 1990, 'part (307)'), ('d', 1991, 'part (308)')],
     (12000, 12000, 0, -40), [], {'named': 1989, 'skill': 1989}),
]

PORTRAITS = {   # 160x176 24bpp busts, magenta key, one expression per DATA id (sotesd.dll; both editions)
    'arche': list(range(1426, 1458)) + [1503, 1504] + list(range(1547, 1551)) + list(range(1769, 1773)),
    'sana': list(range(1505, 1537)) + list(range(1540, 1544)),
    'stella': list(range(1591, 1625)) + [1773, 1774] + list(range(1814, 1818)),
    'chiffon': list(range(1661, 1695)) + [1704, 1705],
}
FACE_CROPS = {   # 176x144 24bpp dialogue-window crops of the same art (sotesd.dll)
    'arche': list(range(1823, 1844)), 'chiffon': list(range(1844, 1862)),
    'sana': list(range(1862, 1879)), 'stella': list(range(1879, 1897)),
}
ICONS = [(1537, 'Arche round face icons 96x96 x4'), (1538, 'Sana round face icons'), (1539, 'Stella round face icons'),
         (1544, 'Arche framed face 128x128 (no label)'), (1545, 'Sana framed face'), (1546, 'Stella framed face'),
         (1408, 'Arche framed + name label (enold; SE: sotesd_en.dll 1007)'), (1409, 'Sana (SE 1008)'), (1410, 'Stella (SE 1009)')]
BACKGROUNDS = [1971, 1972, 1000, 1001, 1002, 1003, 2169, 2321, 2271, 2272, 2273, 2274, 2276, 2277]
TILESETS = [1044, 1045, 1047, 1048, 1049, 1050, 1051, 1052, 1054, 1055, 1057, 1634, 1635, 1636, 1973, 1059, 1060, 1061, 1075]

# enold clip VA -> (SE-EN VA, SE-JP VA).  Generated by byte-matching each enold clip (0x154 B) / swap table (0x208 B)
# against the SE exes' .rdata, nearest to the running address delta (see docs/mods/summoners-assets.md).
EDITION_VA = {
    0x62a730: (0x600a40, 0x5fea40), 0x62a8c8: (0x600bd8, 0x5febd8), 0x62aa60: (0x600d70, 0x5fed70),
    0x62abf8: (0x600f08, 0x5fef08), 0x62ad90: (0x6010a0, 0x5ff0a0), 0x62af28: (0x601238, 0x5ff238),
    0x62b258: (0x601568, 0x5ff568), 0x62b588: (0x601898, 0x5ff898), 0x62b720: (0x601a30, 0x5ffa30),
    0x62b8b8: (0x601bc8, 0x5ffbc8), 0x62ba50: (0x601d60, 0x5ffd60), 0x62bbe8: (0x601ef8, 0x5ffef8),
    0x62bd80: (0x602090, 0x600090), 0x62bf18: (0x602228, 0x600228), 0x62c0b0: (0x6023c0, 0x6003c0),
    0x62c248: (0x602558, 0x600558), 0x62c3e0: (0x6026f0, 0x6006f0), 0x62c578: (0x602888, 0x600888),
    0x62c710: (0x602a20, 0x600a20), 0x62c8a8: (0x602bb8, 0x600bb8), 0x62ca40: (0x602d50, 0x600d50),
    0x62cbd8: (0x602ee8, 0x600ee8), 0x62cd70: (0x603080, 0x601080), 0x62cf08: (0x603218, 0x601218),
    0x62d0a0: (0x6033b0, 0x6013b0), 0x62d238: (0x603548, 0x601548), 0x62d3d0: (0x6036e0, 0x6016e0),
    0x62d568: (0x603878, 0x601878), 0x62d700: (0x603a10, 0x601a10), 0x62d898: (0x603ba8, 0x601ba8),
    0x62da30: (0x603d40, 0x601d40), 0x62dbc8: (0x603ed8, 0x601ed8), 0x62dd60: (0x604070, 0x602070),
    0x62def8: (0x604208, 0x602208), 0x62e090: (0x6043a0, 0x6023a0), 0x62e228: (0x604538, 0x602538),
    0x62e3c0: (0x6046d0, 0x6026d0), 0x62e558: (0x604868, 0x602868), 0x62e6f0: (0x604a00, 0x602a00),
    0x62e888: (0x604b98, 0x602b98), 0x62ea20: (0x604d30, 0x602d30), 0x62ebb4: (0x604ec4, 0x602ec4),
    0x62eedc: (0x6051ec, 0x6031ec), 0x62f070: (0x605380, 0x603380), 0x62f208: (0x605518, 0x603518),
    0x62f3a0: (0x6056b0, 0x6036b0), 0x62f538: (0x605848, 0x603848), 0x62f6d0: (0x6059e0, 0x6039e0),
    0x630e88: (0x607198, 0x605198), 0x63101c: (0x60732c, 0x60532c), 0x6311b0: (0x6074c0, 0x6054c0),
    0x631344: (0x607654, 0x605654), 0x6314d8: (0x6077e8, 0x6057e8), 0x63166c: (0x60797c, 0x60597c),
    0x631800: (0x607b10, 0x605b10), 0x631994: (0x607ca4, 0x605ca4), 0x631b28: (0x607e38, 0x605e38),
    0x631cbc: (0x607fcc, 0x605fcc), 0x631e50: (0x608160, 0x606160), 0x631fe4: (0x6082f4, 0x6062f4),
    0x632178: (0x608488, 0x606488), 0x63230c: (0x60861c, 0x60661c), 0x6324a0: (0x6087b0, 0x6067b0),
    0x632634: (0x608944, 0x606944), 0x6327c8: (0x609128, 0x607128), 0x632e18: (0x609778, 0x607778),
    0x633468: (0x609dc8, 0x607dc8), 0x633ab8: (0x60a418, 0x608418), 0x634108: (0x60aa68, 0x608a68),
    0x634758: (0x60b0b8, 0x6090b8), 0x634da8: (0x60b708, 0x609708), 0x634f40: (0x60b8a0, 0x6098a0),
    0x6350d8: (0x60ba38, 0x609a38), 0x635270: (0x60bbd0, 0x609bd0), 0x635408: (0x60bd68, 0x609d68),
    0x6355a0: (0x60bf00, 0x609f00), 0x635738: (0x60c098, 0x60a098), 0x6358d0: (0x60c230, 0x60a230),
    0x635a68: (0x60c3c8, 0x60a3c8), 0x635c00: (0x60c560, 0x60a560), 0x635d98: (0x60cd58, 0x60ad58),
    0x635f30: (0x60cef0, 0x60aef0), 0x6360c8: (0x60d088, 0x60b088), 0x636260: (0x60d220, 0x60b220),
    0x6363f8: (0x60d3b8, 0x60b3b8), 0x636590: (0x60d550, 0x60b550), 0x636728: (0x60d6e8, 0x60b6e8),
    0x6368c0: (0x60d880, 0x60b880), 0x637568: (0x60e528, 0x60c528), 0x6376fc: (0x60e6bc, 0x60c6bc),
    0x637890: (0x60e850, 0x60c850), 0x637a24: (0x60e9e4, 0x60c9e4), 0x637bb8: (0x60eb78, 0x60cb78),
    0x637d4c: (0x60ed0c, 0x60cd0c), 0x637ee0: (0x60eea0, 0x60cea0), 0x638074: (0x60f034, 0x60d034),
    0x638208: (0x60f1c8, 0x60d1c8), 0x638858: (0x60f818, 0x60d818), 0x638ea8: (0x60fe68, 0x60de68),
    0x6394f8: (0x6104b8, 0x60e4b8), 0x639b48: (0x610b08, 0x60eb08), 0x63a008: (0x610fc8, 0x60efc8),
    0x63a1a0: (0x611160, 0x60f160), 0x63a338: (0x6112f8, 0x60f2f8), 0x63a4d0: (0x611490, 0x60f490),
    0x63a668: (0x611628, 0x60f628), 0x63ab28: (0x611ae8, 0x60fae8), 0x63acbc: (0x611c7c, 0x60fc7c),
    0x63ae50: (0x611e10, 0x60fe10), 0x63afe4: (0x611fa4, 0x60ffa4), 0x63b178: (0x612138, 0x610138),
    0x63b7c8: (0x612788, 0x610788), 0x63be18: (0x612dd8, 0x610dd8), 0x63c2d8: (0x613298, 0x611298),
    0x63c798: (0x613758, 0x611758), 0x63d8f8: (0x6148b8, 0x6128b8), 0x63da90: (0x614a50, 0x612a50),
    0x63dc28: (0x614be8, 0x612be8), 0x63ddc0: (0x614d80, 0x612d80), 0x63df58: (0x614f18, 0x612f18),
    0x63e0f0: (0x6150b0, 0x6130b0), 0x63e288: (0x615248, 0x613248), 0x63e420: (0x6153e0, 0x6133e0),
    0x63e5b8: (0x615578, 0x613578), 0x63e750: (0x615710, 0x613710), 0x63ea80: (0x615a40, 0x613a40),
    0x63ec18: (0x615bd8, 0x613bd8), 0x63edb0: (0x615d70, 0x613d70), 0x63ef48: (0x615f08, 0x613f08),
    0x63f0e0: (0x6160a0, 0x6140a0), 0x63f278: (0x616238, 0x614238), 0x63f8c8: (0x616888, 0x614888),
    0x63ff18: (0x616ed8, 0x614ed8), 0x6403d8: (0x617398, 0x615398), 0x64056c: (0x61752c, 0x61552c),
    0x640700: (0x6176c0, 0x6156c0), 0x640894: (0x617854, 0x615854), 0x640a28: (0x6179e8, 0x6159e8),
    0x640bbc: (0x617b7c, 0x615b7c), 0x640d50: (0x617d10, 0x615d10), 0x640ee4: (0x617ea4, 0x615ea4),
    0x641078: (0x618038, 0x616038), 0x641b88: (0x618b48, 0x616b48), 0x641d20: (0x618ce0, 0x616ce0),
    0x641eb8: (0x618e78, 0x616e78), 0x642050: (0x619010, 0x617010), 0x6421e8: (0x6191a8, 0x6171a8),
    0x642380: (0x619340, 0x617340), 0x642518: (0x6194d8, 0x6174d8), 0x6426b0: (0x619670, 0x617670),
    0x642848: (0x619808, 0x617808), 0x6429e0: (0x6199a0, 0x6179a0), 0x642b78: (0x619b38, 0x617b38),
    0x642d10: (0x619cd0, 0x617cd0), 0x642ea8: (0x619e68, 0x617e68), 0x643040: (0x61a000, 0x618000),
    0x6431d8: (0x61a198, 0x618198), 0x643370: (0x61a330, 0x618330), 0x647ff0: (0x61f148, 0x61d148),
    0x648188: (0x61f2e0, 0x61d2e0), 0x648320: (0x61f478, 0x61d478), 0x6484b8: (0x61f610, 0x61d610),
    0x649160: (0x6202b8, 0x61e2b8), 0x6497b0: (0x620908, 0x61e908), 0x649948: (0x620aa0, 0x61eaa0),
    0x649ae0: (0x620c38, 0x61ec38), 0x649c78: (0x620dd0, 0x61edd0), 0x649e10: (0x620f68, 0x61ef68),
    0x649fa8: (0x621100, 0x61f100), 0x64a5f8: (0x621750, 0x61f750), 0x64b758: (0x6228b0, 0x6208b0),
    0x64b8f0: (0x622a48, 0x620a48), 0x64ba88: (0x622be0, 0x620be0), 0x64bc20: (0x622d78, 0x620d78),
    0x64bdb8: (0x622f10, 0x620f10), 0x64bf50: (0x6230a8, 0x6210a8), 0x64c0e8: (0x623240, 0x621240),
    0x64c280: (0x6233d8, 0x6213d8), 0x64cf28: (0x624080, 0x622080), 0x64d578: (0x6246d0, 0x6226d0),
    0x64dbc8: (0x624d20, 0x622d20), 0x64e218: (0x625370, 0x623370), 0x64e3ac: (0x625504, 0x623504),
    0x64e540: (0x625698, 0x623698), 0x64e6d4: (0x62582c, 0x62382c), 0x64e868: (0x6259c0, 0x6239c0),
    0x64ea00: (0x625b58, 0x623b58), 0x64eb98: (0x625cf0, 0x623cf0), 0x64ed30: (0x625e88, 0x623e88),
    0x64eec8: (0x626020, 0x624020), 0x64f060: (0x6261b8, 0x6241b8), 0x64f1f8: (0x626350, 0x624350),
    0x64f848: (0x6269a0, 0x6249a0), 0x64fe98: (0x626ff0, 0x624ff0), 0x6504f0: (0x627648, 0x625648),
    0x650688: (0x6277e0, 0x6257e0), 0x650820: (0x627978, 0x625978), 0x6509b8: (0x627b10, 0x625b10),
    0x650b50: (0x627ca8, 0x625ca8), 0x650ce8: (0x627e40, 0x625e40), 0x650e80: (0x627fd8, 0x625fd8),
    0x651018: (0x628170, 0x626170), 0x651668: (0x6287c0, 0x6267c0), 0x651cb8: (0x628e10, 0x626e10),
    0x652308: (0x629460, 0x627460), 0x652958: (0x629ab0, 0x627ab0), 0x652aec: (0x629c44, 0x627c44),
    0x652c80: (0x629dd8, 0x627dd8), 0x652e14: (0x629f6c, 0x627f6c), 0x652fa8: (0x62a100, 0x628100),
    0x653140: (0x62a298, 0x628298), 0x6532d8: (0x62a430, 0x628430), 0x653470: (0x62a5c8, 0x6285c8),
    0x653608: (0x62a760, 0x628760), 0x6537a0: (0x62a8f8, 0x6288f8), 0x653938: (0x62aa90, 0x628a90),
    0x653ad0: (0x62ac28, 0x628c28), 0x653c68: (0x62adc0, 0x628dc0), 0x653e00: (0x62af58, 0x628f58),
    0x653f98: (0x62b0f0, 0x6290f0), 0x6545e8: (0x62b740, 0x629740), 0x654c38: (0x62bd90, 0x629d90),
    0x654dcc: (0x62bf24, 0x629f24), 0x654f60: (0x62c0b8, 0x62a0b8), 0x6550f4: (0x62c24c, 0x62a24c),
    0x655420: (0x62c578, 0x62a578), 0x6555b8: (0x62c710, 0x62a710), 0x655750: (0x62c8a8, 0x62a8a8),
    0x6558e8: (0x62ca40, 0x62aa40), 0x655a80: (0x62cbd8, 0x62abd8), 0x655c18: (0x62cd70, 0x62ad70),
    0x655db0: (0x62cf08, 0x62af08), 0x655f48: (0x62d0a0, 0x62b0a0), 0x6560e0: (0x62d238, 0x62b238),
    0x656278: (0x62d3d0, 0x62b3d0), 0x6568c8: (0x62da20, 0x62ba20), 0x656f18: (0x62e070, 0x62c070),
    0x657240: (0x62e398, 0x62c398), 0x6573d4: (0x62e52c, 0x62c52c), 0x657568: (0x62e6c0, 0x62c6c0),
    0x657d4c: (0x62eea4, 0x62cea4), 0x657ee0: (0x62f038, 0x62d038), 0x658074: (0x62f1cc, 0x62d1cc),
    0x658208: (0x62f360, 0x62d360), 0x65839c: (0x62f4f4, 0x62d4f4), 0x658530: (0x62f688, 0x62d688),
    0x6586c8: (0x62f820, 0x62d820), 0x658860: (0x62f9b8, 0x62d9b8), 0x6589f8: (0x62fb50, 0x62db50),
    0x658b90: (0x62fce8, 0x62dce8), 0x658d28: (0x62fe80, 0x62de80), 0x658ec0: (0x630018, 0x62e018),
    0x659058: (0x6301b0, 0x62e1b0), 0x6591f0: (0x630348, 0x62e348), 0x659388: (0x6304e0, 0x62e4e0),
    0x6599d8: (0x630b30, 0x62eb30), 0x659b6c: (0x630cc4, 0x62ecc4), 0x659d00: (0x630e58, 0x62ee58),
    0x659e94: (0x630fec, 0x62efec), 0x65ab38: (0x631c90, 0x62fc90), 0x65acd0: (0x631e28, 0x62fe28),
    0x65ae68: (0x631fc0, 0x62ffc0), 0x65b000: (0x632158, 0x630158), 0x65b198: (0x6322f0, 0x6302f0),
    0x65b330: (0x632488, 0x630488), 0x65b4c8: (0x632620, 0x630620), 0x65b660: (0x6327b8, 0x6307b8),
    0x65b7f8: (0x632950, 0x630950), 0x65b990: (0x632ae8, 0x630ae8), 0x65bb28: (0x632c80, 0x630c80),
    0x65bcc0: (0x632e18, 0x630e18), 0x65be58: (0x632fb0, 0x630fb0), 0x65bff0: (0x633148, 0x631148),
    0x65c188: (0x6332e0, 0x6312e0), 0x65c7d8: (0x633930, 0x631930), 0x65ce28: (0x633f80, 0x631f80),
    0x65cfbc: (0x634114, 0x632114), 0x65d150: (0x6342a8, 0x6322a8), 0x65d2e4: (0x63443c, 0x63243c),
    0x65d478: (0x6345d0, 0x6325d0), 0x65d60c: (0x634764, 0x632764), 0x65d7a0: (0x6348f8, 0x6328f8),
    0x65d934: (0x634a8c, 0x632a8c), 0x65dac8: (0x634c20, 0x632c20), 0x65dc5c: (0x634db4, 0x632db4),
    0x65e120: (0x635278, 0x633278), 0x65e2b8: (0x635410, 0x633410), 0x65e450: (0x6355a8, 0x6335a8),
    0x65e5e8: (0x635740, 0x633740), 0x65e780: (0x6358d8, 0x6338d8), 0x65e918: (0x635a70, 0x633a70),
    0x65eab0: (0x635c08, 0x633c08), 0x65ef70: (0x6360c8, 0x6340c8), 0x65f430: (0x636588, 0x634588),
    0x65f8f0: (0x636a48, 0x634a48), 0x65fa84: (0x636bdc, 0x634bdc), 0x65fc18: (0x636d70, 0x634d70),
    0x65fdac: (0x636f04, 0x634f04), 0x65ff40: (0x637098, 0x635098), 0x6600d8: (0x637230, 0x635230),
    0x660270: (0x6373c8, 0x6353c8), 0x660408: (0x637560, 0x635560), 0x6605a0: (0x6376f8, 0x6356f8),
    0x660738: (0x637890, 0x635890), 0x660d88: (0x637ee0, 0x635ee0), 0x660f20: (0x638078, 0x636078),
    0x661898: (0x6389f0, 0x6369f0), 0x661a30: (0x638b88, 0x636b88), 0x661bc8: (0x638d20, 0x636d20),
    0x661d60: (0x638eb8, 0x636eb8), 0x661ef8: (0x639050, 0x637050), 0x66208c: (0x6391e4, 0x6371e4),
    0x662220: (0x639378, 0x637378), 0x6623b4: (0x63950c, 0x63750c), 0x662548: (0x6396a0, 0x6376a0),
    0x6626e0: (0x639838, 0x637838), 0x662878: (0x6399d0, 0x6379d0), 0x662a10: (0x639b68, 0x637b68),
    0x662ba8: (0x639d00, 0x637d00), 0x662d40: (0x639e98, 0x637e98), 0x662ed8: (0x63a030, 0x638030),
    0x663070: (0x63a1c8, 0x6381c8), 0x663208: (0x63a360, 0x638360), 0x6633a0: (0x63a4f8, 0x6384f8),
    0x663538: (0x63a690, 0x638690), 0x6636d0: (0x63a828, 0x638828), 0x663d20: (0x63ae78, 0x638e78),
    0x664508: (0x63b660, 0x639660), 0x664b58: (0x63bcb0, 0x639cb0), 0x665340: (0x63c498, 0x63a498),
    0x6654d8: (0x63c630, 0x63a630), 0x665670: (0x63c7c8, 0x63a7c8), 0x665808: (0x63c960, 0x63a960),
    0x6659a0: (0x63caf8, 0x63aaf8), 0x665cd0: (0x63ce28, 0x63ae28), 0x665e64: (0x63cfbc, 0x63afbc),
    0x665ff8: (0x63d150, 0x63b150), 0x66618c: (0x63d2e4, 0x63b2e4), 0x666c98: (0x63ddf0, 0x63bdf0),
    0x6672e8: (0x63e440, 0x63c440), 0x667480: (0x63e5d8, 0x63c5d8), 0x667618: (0x63e770, 0x63c770),
    0x6677b0: (0x63e908, 0x63c908), 0x667948: (0x63eaa0, 0x63caa0), 0x667ae0: (0x63ec38, 0x63cc38),
    0x667c78: (0x63edd0, 0x63cdd0), 0x667e0c: (0x63ef64, 0x63cf64), 0x667fa0: (0x63f0f8, 0x63d0f8),
    0x668134: (0x63f28c, 0x63d28c), 0x6682c8: (0x63f420, 0x63d420), 0x668460: (0x63f5b8, 0x63d5b8),
    0x6685f8: (0x63f750, 0x63d750), 0x668790: (0x63f8e8, 0x63d8e8), 0x668928: (0x63fa80, 0x63da80),
    0x668ac0: (0x63fc18, 0x63dc18), 0x668c58: (0x63fdb0, 0x63ddb0), 0x6692a8: (0x640400, 0x63e400),
    0x669440: (0x640598, 0x63e598), 0x6695d8: (0x640730, 0x63e730), 0x669c28: (0x640d80, 0x63ed80),
    0x669dc0: (0x640f18, 0x63ef18), 0x66a410: (0x641568, 0x63f568), 0x66a5a8: (0x641700, 0x63f700),
    0x66a740: (0x641898, 0x63f898), 0x66a8d8: (0x641a30, 0x63fa30), 0x66aa70: (0x641bc8, 0x63fbc8),
    0x66ac08: (0x641d60, 0x63fd60), 0x66b718: (0x642870, 0x640870), 0x66bd68: (0x642ec0, 0x640ec0),
    0x66c3b8: (0x643510, 0x641510), 0x66c550: (0x6436a8, 0x6416a8), 0x66c6e8: (0x643840, 0x641840),
    0x66c880: (0x6439d8, 0x6419d8), 0x66ca18: (0x643b70, 0x641b70), 0x66cbb0: (0x643d08, 0x641d08),
    0x66cd48: (0x643ea0, 0x641ea0), 0x66cedc: (0x644034, 0x642034), 0x66d070: (0x6441c8, 0x6421c8),
    0x66d204: (0x64435c, 0x64235c), 0x66dea8: (0x645000, 0x643000), 0x66e03c: (0x645194, 0x643194),
    0x66e1d0: (0x645328, 0x643328), 0x66e364: (0x6454bc, 0x6434bc), 0x66e4f8: (0x645650, 0x643650),
    0x66eb48: (0x645ca0, 0x643ca0), 0x66f198: (0x6462f0, 0x6442f0), 0x66f7e8: (0x646940, 0x644940),
    0x670488: (0x6475e0, 0x6455e0), 0x670ad8: (0x647c30, 0x645c30), 0x670f98: (0x6480f0, 0x6460f0),
    0x671458: (0x6485b0, 0x6465b0), 0x672440: (0x649598, 0x647598), 0x672648: (0x6497a0, 0x6477a0),
    0x672850: (0x6499a8, 0x6479a8), 0x672a58: (0x649bb0, 0x647bb0), 0x672c60: (0x649db8, 0x647db8),
    0x672e68: (0x649fc0, 0x647fc0), 0x673070: (0x64a1c8, 0x6481c8), 0x673278: (0x64a3d0, 0x6483d0),
    0x673480: (0x64a5d8, 0x6485d8), 0x673688: (0x64a7e0, 0x6487e0), 0x673890: (0x64a9e8, 0x6489e8),
    0x673a98: (0x64abf0, 0x648bf0), 0x673ca0: (0x64adf8, 0x648df8), 0x673ea8: (0x64b000, 0x649000),
    0x6740b0: (0x64b208, 0x649208), 0x6742b8: (0x64b410, 0x649410), 0x6744c0: (0x64b618, 0x649618),
    0x6746c8: (None, None), 0x6748d0: (0x64ba28, 0x649a28), 0x674ad8: (0x64bc30, 0x649c30),
    0x674ce0: (0x64be38, 0x649e38),
}
CLIPS = {   # entity -> (named clips: engine state -> enold VA, other clips used by its skill code (enold VAs))
    'arche': ({'stand': 0x62a8c8, 'air0': 0x62c578, 'air1': 0x62c710, 'fast': 0x62af28, 'walk': 0x62abf8, 'run': 0x62ad90, 'jump0': 0x62c0b0, 'jump1': 0x62c248, 'jump2': 0x62c3e0, 'crouch0': 0x62b720, 'crouch1': 0x62b8b8, 'crouch2': 0x62ba50, 'crawl': 0x62bbe8, 'hit': 0x62bf18, 'x15924': 0x62d238, 'x15928': 0x62d3d0, 'carry0': 0x62d568, 'carry1': 0x62d700},
        [0x62e090, 0x62e228, 0x62e6f0, 0x62e888, 0x62ea20, 0x62ebb4, 0x62eedc, 0x62f070, 0x62f208, 0x62f3a0, 0x62f538,
        0x62f6d0, 0x630e88, 0x63101c, 0x6311b0, 0x631344, 0x6314d8, 0x63166c, 0x631800, 0x631994, 0x631b28, 0x631cbc,
        0x631e50, 0x631fe4, 0x632178, 0x63230c, 0x6324a0, 0x632634, 0x6327c8, 0x632e18, 0x633468, 0x633ab8, 0x634108,
        0x634758, 0x634da8, 0x634f40, 0x6350d8, 0x635270, 0x635408, 0x6355a0, 0x635738, 0x6358d0, 0x635a68, 0x635c00]),
    'sana': ({'stand': 0x62a8c8, 'air0': 0x62c578, 'air1': 0x62c710, 'fast': 0x62af28, 'walk': 0x62abf8, 'run': 0x62ad90, 'jump0': 0x62c0b0, 'jump1': 0x62c248, 'jump2': 0x62c3e0, 'crouch0': 0x62b720, 'crouch1': 0x62b8b8, 'crouch2': 0x62ba50, 'crawl': 0x62bbe8, 'hit': 0x62bf18, 'x15924': 0x62d238, 'x15928': 0x62d3d0, 'carry0': 0x62d568, 'carry1': 0x62d700, 'up0': 0x6360c8},
        [0x635d98, 0x635f30, 0x636260, 0x6363f8, 0x636590, 0x636728, 0x6368c0, 0x637568, 0x6376fc, 0x637890, 0x637a24,
        0x637bb8, 0x637d4c, 0x637ee0, 0x638074, 0x638208, 0x638858, 0x638ea8, 0x6394f8, 0x639b48, 0x63a008, 0x63a1a0,
        0x63a338, 0x63a4d0, 0x63a668, 0x63ab28, 0x63acbc, 0x63ae50, 0x63afe4, 0x63b178, 0x63b7c8, 0x63be18, 0x63c2d8,
        0x63c798]),
    'stella': ({'stand': 0x62aa60, 'air0': 0x62c578, 'air1': 0x62c710, 'fast': 0x62af28, 'walk': 0x62abf8, 'run': 0x62ad90, 'jump0': 0x62c0b0, 'jump1': 0x62c248, 'jump2': 0x62c3e0, 'crouch0': 0x62b720, 'crouch1': 0x62b8b8, 'crouch2': 0x62ba50, 'crawl': 0x62bbe8, 'hit': 0x62bf18, 'x15924': 0x62d238, 'x15928': 0x62d3d0, 'carry0': 0x62d568, 'carry1': 0x62d700, 'up0': 0x62e3c0, 'up1': 0x62e558},
        [0x635d98, 0x635f30, 0x636260, 0x6363f8, 0x636590, 0x636728, 0x6368c0, 0x637568, 0x6376fc, 0x637890, 0x637a24,
        0x637bb8, 0x637d4c, 0x637ee0, 0x638074, 0x638208, 0x638858, 0x638ea8, 0x6394f8, 0x639b48, 0x63a008, 0x63a1a0,
        0x63a338, 0x63a4d0, 0x63a668, 0x63ab28, 0x63acbc, 0x63ae50, 0x63afe4, 0x63b178, 0x63b7c8, 0x63be18, 0x63c2d8,
        0x63c798]),
    'chiffon': ({'stand': 0x641b88, 'run': 0x641d20},
        [0x641eb8, 0x642050, 0x6421e8, 0x642380, 0x642518, 0x6426b0, 0x642848, 0x6429e0, 0x642b78, 0x642d10, 0x642ea8,
        0x643040, 0x6431d8, 0x643370]),
    'slime': ({'stand': 0x65ab38, 'air0': 0x65b330, 'air1': 0x65b4c8, 'walk': 0x65acd0, 'jump0': 0x65ae68, 'jump1': 0x65b000, 'jump2': 0x65b198, 'hit': 0x65ab38, 'crouch0': 0x65bb28, 'crouch1': 0x65bcc0, 'crouch2': 0x65be58},
        [0x65b660, 0x65b7f8, 0x65b990, 0x65bff0, 0x65c188, 0x65c7d8, 0x65ce28, 0x65cfbc, 0x65d150, 0x65d2e4, 0x65d478,
        0x65d60c, 0x65d7a0, 0x65d934, 0x65dac8, 0x65dc5c]),
    'bat': ({'stand': 0x662548, 'air0': 0x6626e0, 'air1': 0x6626e0, 'walk': 0x662548, 'jump0': 0x662548, 'jump1': 0x662548, 'jump2': 0x662548, 'hit': 0x662548},
        [0x662878, 0x662a10]),
    'snake': ({'stand': 0x662ba8, 'air0': 0x6633a0, 'air1': 0x662ed8, 'walk': 0x662d40, 'jump0': 0x662ed8, 'jump1': 0x663070, 'jump2': 0x663208, 'hit': 0x663538},
        [0x6636d0, 0x663d20, 0x664508, 0x664b58]),
    'myconid': ({'stand': 0x665340, 'air0': 0x665808, 'air1': 0x6654d8, 'walk': 0x62a730, 'jump0': 0x6654d8, 'jump1': 0x665670, 'jump2': 0x665670, 'hit': 0x665340, 'up1': 0x6659a0, 'up0': 0x6659a0},
        [0x665cd0, 0x665e64, 0x665ff8, 0x66618c, 0x666c98]),
    'mothbee': ({'stand': 0x661bc8, 'air0': 0x661d60, 'air1': 0x661d60, 'walk': 0x661bc8, 'jump0': 0x661bc8, 'jump1': 0x661bc8, 'jump2': 0x661bc8, 'hit': 0x661bc8},
        [0x661ef8, 0x66208c, 0x662220, 0x6623b4]),
    'skeleton': ({'stand': 0x658530, 'air0': 0x658d28, 'air1': 0x6589f8, 'walk': 0x6586c8, 'run': 0x6586c8, 'up0': 0x658860, 'up1': 0x658860, 'hit': 0x658530, 'jump0': 0x658b90, 'jump1': 0x658d28, 'jump2': 0x658d28},
        [0x658ec0, 0x659058, 0x6591f0, 0x659388, 0x6599d8, 0x659b6c, 0x659d00, 0x659e94]),
    'kobold': ({'stand': 0x6504f0, 'air0': 0x650688, 'air1': 0x650820, 'walk': 0x650e80, 'run': 0x650e80, 'up0': 0x650b50, 'up1': 0x650b50, 'hit': 0x650ce8, 'jump0': 0x650820, 'jump1': 0x6509b8, 'jump2': 0x6509b8},
        [0x651018, 0x651668, 0x651cb8, 0x652308, 0x652958, 0x652aec, 0x652c80, 0x652e14]),
    'merkid': ({'stand': 0x64b758, 'air0': 0x64b8f0, 'air1': 0x64ba88, 'walk': 0x64bf50, 'jump0': 0x64bc20, 'jump1': 0x64bdb8, 'jump2': 0x64bdb8, 'up0': 0x64c0e8, 'up1': 0x64c0e8, 'hit': 0x64c280},
        [0x64cf28, 0x64d578, 0x64dbc8, 0x64e218, 0x64e3ac, 0x64e540, 0x64e6d4]),
    'org': ({'stand': 0x66c3b8, 'air0': 0x66c880, 'air1': 0x66c550, 'walk': 0x62a730, 'jump0': 0x66c6e8, 'jump1': 0x66c880, 'jump2': 0x66c880, 'hit': 0x66cbb0, 'up0': 0x66ca18, 'up1': 0x66ca18},
        [0x66cd48, 0x66cedc, 0x66d070, 0x66d204, 0x66dea8, 0x66e03c, 0x66e1d0, 0x66e364, 0x66e4f8, 0x66eb48, 0x66f198,
        0x66f7e8, 0x670488, 0x670ad8, 0x670f98, 0x671458]),
    'ghost': ({'stand': 0x6497b0, 'air0': 0x6497b0, 'air1': 0x6497b0, 'jump0': 0x6497b0, 'jump1': 0x6497b0, 'jump2': 0x6497b0, 'walk': 0x6497b0, 'hit': 0x649948, 'x15928': 0x649948},
        [0x649ae0, 0x649c78, 0x649e10, 0x649fa8, 0x64a5f8]),
    'harpy': ({'stand': 0x65ff40, 'air0': 0x6600d8, 'air1': 0x6600d8, 'walk': 0x65ff40, 'jump0': 0x65ff40, 'jump1': 0x65ff40, 'jump2': 0x65ff40, 'hit': 0x660270, 'x15924': 0x660408, 'x15928': 0x660270, 'up0': 0x6605a0, 'up1': 0x6605a0},
        [0x660738, 0x660d88, 0x660f20, 0x661898, 0x661a30]),
    'panther': ({'stand': 0x652fa8, 'air0': 0x653140, 'air1': 0x6532d8, 'walk': 0x653938, 'run': 0x653938, 'jump0': 0x653470, 'jump1': 0x653608, 'jump2': 0x6537a0, 'x15924': 0x655420, 'hit': 0x6555b8},
        [0x653ad0, 0x653c68, 0x653e00, 0x653f98, 0x6545e8, 0x654c38, 0x654dcc, 0x654f60, 0x6550f4]),
    'dragonpup': ({'stand': 0x65e120, 'air0': 0x65e2b8, 'air1': 0x65e2b8, 'walk': 0x65e120, 'jump0': 0x65e120, 'jump1': 0x65e120, 'jump2': 0x65e120, 'hit': 0x65e450, 'x15924': 0x65e5e8, 'x15928': 0x65e450, 'up0': 0x65e780, 'up1': 0x65e780},
        [0x65e918, 0x65eab0, 0x65ef70, 0x65f430, 0x65f8f0, 0x65fa84, 0x65fc18, 0x65fdac]),
    'cocorat': ({'stand': 0x64e868, 'air0': 0x64ea00, 'air1': 0x64eb98, 'walk': 0x64f060, 'run': 0x64f060, 'hit': 0x64eec8, 'jump0': 0x64eb98, 'jump1': 0x64ed30, 'jump2': 0x64ed30},
        [0x64f1f8, 0x64f848, 0x64fe98]),
    'babymage': ({'stand': 0x66a410, 'air0': 0x66a410, 'air1': 0x66a410, 'walk': 0x66a410, 'jump0': 0x66a410, 'jump1': 0x66a410, 'jump2': 0x66a410, 'hit': 0x66a5a8, 'x15924': 0x66a740, 'x15928': 0x66a5a8, 'up0': 0x66aa70, 'up1': 0x66aa70},
        [0x66a8d8, 0x66ac08, 0x66b718, 0x66bd68]),
    'scorpion': ({'stand': 0x655750, 'air0': 0x655db0, 'air1': 0x655a80, 'walk': 0x6558e8, 'jump0': 0x655a80, 'jump1': 0x655c18, 'up0': 0x6560e0},
        [0x655f48, 0x656278, 0x6568c8, 0x656f18, 0x657240, 0x6573d4, 0x657568, 0x657d4c, 0x657ee0, 0x658074, 0x658208,
        0x65839c]),
    'masterghost': ({'stand': 0x647ff0, 'air0': 0x647ff0, 'air1': 0x647ff0, 'jump0': 0x647ff0, 'jump1': 0x647ff0, 'jump2': 0x647ff0, 'walk': 0x647ff0, 'hit': 0x648188, 'x15928': 0x648188},
        [0x648320, 0x6484b8, 0x649160]),
    'selene': ({'stand': 0x63d8f8, 'air0': 0x63dc28, 'air1': 0x63df58, 'walk': 0x63e0f0, 'run': 0x63e0f0, 'x15924': 0x63ea80, 'x15928': 0x63e288, 'up0': 0x63e750, 'up1': 0x63e750, 'hit': 0x63e288, 'hit2': 0x63e420, 'jump0': 0x63df58, 'jump1': 0x63ddc0, 'jump2': 0x63ddc0},
        [0x63da90, 0x63e5b8, 0x63ec18, 0x63edb0, 0x63ef48, 0x63f0e0, 0x63f278, 0x63f8c8, 0x63ff18, 0x6403d8, 0x64056c,
        0x640700, 0x640894, 0x640a28, 0x640bbc, 0x640d50, 0x640ee4, 0x641078]),
    'wyvern': ({'stand': 0x6672e8, 'air0': 0x6672e8, 'air1': 0x6672e8, 'walk': 0x6672e8, 'jump0': 0x6672e8, 'jump1': 0x6672e8, 'jump2': 0x6672e8, 'x15924': 0x6677b0, 'x15928': 0x6677b0, 'hit': 0x667618},
        [0x667480, 0x667948, 0x667ae0, 0x667c78, 0x667e0c, 0x667fa0, 0x668134, 0x6682c8, 0x668460, 0x6685f8, 0x668790,
        0x668928, 0x668ac0, 0x668c58, 0x6692a8, 0x669440, 0x6695d8, 0x669c28, 0x669dc0]),
    'party_common': ({}, [0x62b258, 0x62b588, 0x62bd80, 0x62c8a8, 0x62ca40, 0x62cbd8, 0x62cd70, 0x62cf08, 0x62d0a0, 0x62d898, 0x62da30, 0x62dbc8, 0x62dd60]),
}

EDITIONS = {   # exe .rdata (VA, virtual size) -> edition
    (0x5cc000, 0x287536): 'enold', (0x5fd000, 0x2c0fc4): 'se_en', (0x5fb000, 0x2c0f6c): 'se_jp',
}


def clip_at(exe, va):
    """anim_clip (OpenSummoners src/anim_clip.h): 0x154 bytes, laid out every 0x198 in .rdata."""
    b = exe.va_bytes(va, 0x154)
    base = struct.unpack_from('<h', b, 0)[0]
    delta = struct.unpack_from('<32h', b, 2)
    n, dur = struct.unpack_from('<HH', b, 0x42)
    oneshot, absf = struct.unpack_from('<ii', b, 0x48)
    ox, oy = struct.unpack_from('<32i', b, 0x50), struct.unpack_from('<32i', b, 0xd0)
    loop_to = struct.unpack_from('<H', b, 0x152)[0]
    if not (1 <= n <= 32 and 1 <= dur <= 1000):
        return None
    return {'frames': [base + d for d in delta[:n]], 'ticks': dur, 'oneshot': bool(oneshot), 'loop_to': loop_to,
            'dx': [v // 100 for v in ox[:n]], 'dy': [v // 100 for v in oy[:n]], 'offset_mode': absf}


# ── install discovery ───────────────────────────────────────────────────────────────────────────────────────────────

def find_file(game, names):
    for sub in ('', 'rhost-assets'):
        for n in names:
            p = os.path.join(game, sub, n)
            if os.path.isfile(p) and os.path.getsize(p) > 0:
                return p
    return None


def open_install(game):
    exe = None
    for names in (('sotes_en.exe', 'sotes_en.unpacked.exe'), ('sotes.exe', 'sotes.unpacked.exe')):
        p = find_file(game, names)
        if p:
            exe = PE(p)
            break
    if exe is None:
        sys.exit('no sotes.exe / sotes_en.exe in ' + game)
    rd = exe.secs.get('.rdata')
    ed = EDITIONS.get((exe.image_base + rd[0], rd[1])) if rd else None
    if ed is None:
        sys.exit('unknown edition (.rdata %r)' % (rd,))
    mods = {'exe': exe}
    for k, n in (('d', 'sotesd.dll'), ('den', 'sotesd_en.dll'), ('p', 'sotesp.dll'), ('w', 'sotesw.dll'),
                 ('x2', 'sotesx_d2.dll')):
        p = find_file(game, (n,))
        if p:
            mods[k] = PE(p)
    if 'd' not in mods:
        sys.exit('no sotesd.dll')
    return ed, mods


def ed_va(ed, va):
    if ed == 'enold':
        return va
    m = EDITION_VA.get(va)
    return m and m[0 if ed == 'se_en' else 1]


# ── output helpers ──────────────────────────────────────────────────────────────────────────────────────────────────

try:
    from PIL import Image as PILImage, ImageDraw
except ImportError:
    PILImage = None


def save_labelled(img, path, labels):
    """labels: [(x, y, text)]; drawn only when PIL is available."""
    img.save(path)
    if PILImage is None or not labels:
        return
    im = PILImage.open(path).convert('RGBA')
    dr = ImageDraw.Draw(im)
    for x, y, t in labels:
        dr.text((x + 1, y + 1), t, fill=(0, 0, 0, 255))
        dr.text((x, y), t, fill=(255, 255, 0, 255))
    im.save(path)


BG = (48, 48, 56, 255)


def contact_sheet(sheet, cw, ch, path, skip_empty=True):
    cols, rows = sheet.w // cw, sheet.h // ch
    pad = 12
    out = Image(cols * (cw + 2), rows * (ch + pad + 2))
    out.fill(BG)
    labels = []
    for r in range(rows):
        for c in range(cols):
            i = r * cols + c
            cel = sheet.crop(c * cw, r * ch, cw, ch)
            x, y = c * (cw + 2), r * (ch + pad + 2)
            box = Image(cw, ch)
            box.fill((24, 24, 28, 255))
            out.paste(box, x, y + pad, alpha=False)
            out.paste(cel, x, y + pad)
            labels.append((x + 1, y, str(i)))
    save_labelled(out, path, labels)


def clip_strip(sheets_by_res, cw_ch, clips, path):
    """One row per clip: its cels in play order, cell-aligned (the cel's own draw offset dx/dy applied)."""
    if not clips:
        return
    maxn = max(len(c['frames']) for c in clips)
    rowh = max(cw_ch[r][1] for r in cw_ch) + 14
    colw = max(cw_ch[r][0] for r in cw_ch)
    out = Image(220 + maxn * (colw + 2), len(clips) * rowh)
    out.fill(BG)
    labels = []
    for k, c in enumerate(clips):
        sh = sheets_by_res[c['sheet']]
        cw, ch = cw_ch[c['sheet']]
        cols = sh.w // cw
        y = k * rowh
        labels.append((2, y + 2, '%s  %s' % (c['name'], c['va'])))
        labels.append((2, y + 16, '%d cels x %d ticks %s' % (len(c['frames']), c['ticks'],
                                                            'once' if c['oneshot'] else 'loop')))
        for j, f in enumerate(c['frames']):
            x = 220 + j * (colw + 2)
            if f < 0 or f >= cols * (sh.h // ch):
                continue
            out.paste(sh.crop((f % cols) * cw, (f // cols) * ch, cw, ch), x, y + 12)
            labels.append((x + 1, y, str(f)))
    save_labelled(out, path, labels)


def mkdir(p):
    os.makedirs(p, exist_ok=True)
    return p


# ── main ────────────────────────────────────────────────────────────────────────────────────────────────────────────

def main(argv):
    args = [a for a in argv[1:] if not a.startswith('--')]
    if len(args) != 2:
        sys.exit(__doc__)
    game, out = args
    only = None
    for a in argv:
        if a.startswith('--only='):
            only = set(a[7:].split(','))
    frames_on = '--no-frames' not in argv
    ents_on = '--no-entities' not in argv
    ed, mods = open_install(game)
    exe = mods['exe']
    mkdir(out)
    man = {'edition': ed, 'modules': sorted(mods), 'entities': {}, 'portraits': {}, 'effects': {}, 'tiles': {},
           'backgrounds': {}, 'bgm': []}
    print('edition', ed)

    def load(mod, res, swap=None, key='auto'):
        pe = mods['exe' if mod == 'exe' else mod]
        blob = pe.resource('DATA', res)
        if sheet_header(blob) is None:
            return None
        return decode_sheet(blob, key=key, swap=swap)

    for ent in ENTITIES:
        key, name, group, sheets, box, variants, clipsheet = ent[:7]
        clipkey = ent[7] if len(ent) > 7 else key
        if (only and key not in only) or not ents_on:
            continue
        d = mkdir(os.path.join(out, group, key))
        bw, bh, dx, dy = box
        e = {'name': name, 'group': group, 'box': {'w': bw / 100, 'h': bh / 100, 'cell_dx': dx, 'cell_dy': dy},
             'sheets': [], 'clips': {}, 'variants': []}
        imgs, dims = {}, {}
        for mod, res, role in sheets:
            img = load(mod, res)
            if img is None:
                print('  missing', key, res)
                continue
            cw, ch, mirror, _k = RES[res]
            imgs[res], dims[res] = img, (cw, ch)
            cols, rows = img.w // cw, img.h // ch
            anchor = [-dx + bw // 200, -dy + bh // 100]
            sd = {'res': res, 'module': {'exe': 'sotes exe', 'd': 'sotesd.dll'}[mod], 'role': role,
                  'sheet_w': img.w, 'sheet_h': img.h, 'cell_w': cw, 'cell_h': ch, 'cols': cols, 'rows': rows,
                  'mirror_offset': mirror, 'anchor_in_cell': anchor, 'frames': []}
            if frames_on:
                fd = mkdir(os.path.join(d, 'frames'))
            for i in range(cols * rows):
                cel = img.crop((i % cols) * cw, (i // cols) * ch, cw, ch)
                trim = cel.opaque_rect()
                if trim is None:
                    continue
                sd['frames'].append({'i': i, 'rect': [(i % cols) * cw, (i // cols) * ch, cw, ch], 'trim': trim})
                if frames_on:
                    cel.save(os.path.join(fd, '%d_%03d.png' % (res, i)))
            contact_sheet(img, cw, ch, os.path.join(d, 'contact_%d.png' % res))
            e['sheets'].append(sd)
        # clips
        named, skill = CLIPS[clipkey]
        groups = [('named', list(named.items()))]
        groups.append(('skill', [('skill_%x' % va, va) for va in skill]))
        if group == 'party' and key != 'chiffon':
            groups.append(('common', [('party_%x' % va, va) for va in CLIPS['party_common'][1]]))
        strip = []
        for gname, items in groups:
            for cname, va in items:
                tva = ed_va(ed, va)
                if tva is None:
                    continue
                c = clip_at(exe, tva)
                if c is None:
                    continue
                c.update({'name': cname, 'va': '%#x' % tva, 'enold_va': '%#x' % va, 'group': gname,
                          'sheet': clipsheet.get(gname, sheets[0][1])})
                e['clips'][cname] = c
                if c['sheet'] in imgs:
                    strip.append(c)
        clip_strip(imgs, dims, strip, os.path.join(d, 'clips.png'))
        for vname, swap_va, res in variants:
            tva = ed_va(ed, swap_va)
            if tva is None or res not in imgs:
                e['variants'].append({'name': name, 'swap_va': None})
                continue
            swap = exe.va_bytes(tva, 0x208)
            mod = [m for m, r, _ in sheets if r == res][0]
            img = load(mod, res, swap=swap)
            cw, ch = dims[res]
            fn = 'variant_%s.png' % vname.split(' /')[0].replace(' ', '_').lower()
            contact_sheet(img, cw, ch, os.path.join(d, fn))
            e['variants'].append({'name': vname, 'res': res, 'swap_va': '%#x' % tva, 'contact': fn})
        man['entities'][key] = e
        print('  %-14s %d sheets, %d clips, %d variants' % (key, len(e['sheets']), len(e['clips']), len(e['variants'])))

    if not only:
        # portraits + face crops + icons
        pd = mkdir(os.path.join(out, 'portraits'))
        for who, ids in PORTRAITS.items():
            sub = mkdir(os.path.join(pd, who))
            got = []
            for r in ids:
                img = load('d', r, key=0)
                if img is None:
                    continue
                img.save(os.path.join(sub, 'bust_%d.png' % r))
                got.append(r)
            for r in FACE_CROPS[who]:
                img = load('d', r, key=0)
                if img is not None:
                    img.save(os.path.join(sub, 'face_%d.png' % r))
            man['portraits'][who] = {'busts_160x176': got, 'face_crops_176x144': FACE_CROPS[who]}
            # one contact sheet of every bust (half size)
            cols = 10
            cs = Image(cols * 82, ((len(got) + cols - 1) // cols) * 102)
            cs.fill(BG)
            labels = []
            for k, r in enumerate(got):
                img = load('d', r, key=0)
                small = Image(80, 88)
                for y in range(88):
                    for x in range(80):
                        sx, sy = x * img.w // 80, y * img.h // 88
                        o = (sy * img.w + sx) * 4
                        small.px[(y * 80 + x) * 4:(y * 80 + x) * 4 + 4] = img.px[o:o + 4]
                cs.paste(small, (k % cols) * 82, (k // cols) * 102 + 12)
                labels.append(((k % cols) * 82, (k // cols) * 102, str(r)))
            save_labelled(cs, os.path.join(pd, 'contact_%s.png' % who), labels)
        icd = mkdir(os.path.join(pd, 'icons'))
        for r, what in ICONS:
            src = 'd'
            if ed != 'enold' and r in (1408, 1409, 1410):
                src, r = 'den', {1408: 1007, 1409: 1008, 1410: 1009}[r]
            if src not in mods:
                continue
            img = load(src, r, key=0)
            if img is not None:
                img.save(os.path.join(icd, 'icon_%d.png' % r))
                man['portraits'].setdefault('icons', []).append({'res': r, 'module': src, 'what': what,
                                                                 'w': img.w, 'h': img.h})
        # effects
        efd = mkdir(os.path.join(out, 'effects'))
        for r, (cw, ch, _m, k) in RES.items():
            if r < 1000 or r in (1392, 1393, 1394, 1395, 1396, 1397, 1398, 1399, 1404) or \
                    any(r == s[1] for en in ENTITIES for s in en[3]) or r in (1537, 1538, 1539):
                continue
            img = load('d', r, key=(None if k is None else 0))
            if img is None:
                continue
            contact_sheet(img, cw, ch, os.path.join(efd, 'effect_%d.png' % r))
            man['effects'][r] = {'sheet_w': img.w, 'sheet_h': img.h, 'cell_w': cw, 'cell_h': ch,
                                 'cells': (img.w // cw) * (img.h // ch)}
        # tiles + backgrounds (whole sheets; 32 px map cells)
        td = mkdir(os.path.join(out, 'tiles'))
        for r in TILESETS:
            img = load('d', r)
            if img is not None:
                img.save(os.path.join(td, 'tiles_%d.png' % r))
                man['tiles'][r] = [img.w, img.h]
        bd = mkdir(os.path.join(out, 'backgrounds'))
        for r in BACKGROUNDS:
            img = load('d', r, key=None)
            if img is not None:
                img.save(os.path.join(bd, 'bg_%d.png' % r))
                man['backgrounds'][r] = [img.w, img.h]
        # BGM: list (and with --bgm, write the WMA files)
        if 'w' in mods:
            w = mods['w']
            bgd = mkdir(os.path.join(out, 'bgm')) if '--bgm' in argv else None
            for (t, n), (rva, size) in sorted(w.res.items(), key=lambda x: str(x[0])):
                if t != 'DATA':
                    continue
                b = w.resource(t, n)
                if b[:4] != bytes.fromhex('3026b275'):
                    continue
                man['bgm'].append({'res': n, 'bytes': size})
                if bgd:
                    with open(os.path.join(bgd, 'bgm_%d.wma' % n), 'wb') as f:
                        f.write(b)
    with open(os.path.join(out, 'manifest.json'), 'w') as f:
        json.dump(man, f, indent=1)
    print('wrote', out)


if __name__ == '__main__':
    main(sys.argv)
