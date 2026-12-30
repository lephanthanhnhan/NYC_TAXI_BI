"""Tạo bản đồ TopoJSON (kinh độ, vĩ độ) cho Power BI Shape map từ data/raw/taxi_zones.zip.

Chạy từ thư mục gốc của project:  python powerbi/build_zone_map.py
Thuộc tính Zone trùng cách ghi zone_label của DIM_LOCATION (tên trùng thì kèm mã) để nối với DIM_LOCATION[Zone].
"""
import csv, json, math, struct, sys, zipfile
from collections import Counter
from pathlib import Path

ROOT = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parent.parent
OUT = Path(sys.argv[2]) if len(sys.argv) > 2 else ROOT / 'powerbi' / 'taxi_zones_topo.json'
RAW = ROOT / 'data' / 'raw'
GRID = 8000   # số ô lưới lượng tử hóa mỗi chiều (~7 m)

# ---- NAD83 / New York Long Island (ftUS), phép chiếu Lambert conformal conic -> kinh độ, vĩ độ
A, F = 6378137.0, 1 / 298.257222101
E = math.sqrt(2 * F - F * F)
FT = 0.304800609601219
LON0, LAT1, LAT2, LAT0 = map(math.radians, (-74.0, 41 + 2 / 60, 40 + 40 / 60, 40 + 10 / 60))
_m = lambda p: math.cos(p) / math.sqrt(1 - (E * math.sin(p)) ** 2)
_t = lambda p: math.tan(math.pi / 4 - p / 2) / ((1 - E * math.sin(p)) / (1 + E * math.sin(p))) ** (E / 2)
N = (math.log(_m(LAT1)) - math.log(_m(LAT2))) / (math.log(_t(LAT1)) - math.log(_t(LAT2)))
C = _m(LAT1) / (N * _t(LAT1) ** N)
RHO0 = A * C * _t(LAT0) ** N


def lonlat(x, y):
    x, y = (x - 984250.0) * FT, y * FT
    rho = math.hypot(x, RHO0 - y)
    t = (rho / (A * C)) ** (1 / N)
    p = math.pi / 2 - 2 * math.atan(t)
    for _ in range(6):
        s = E * math.sin(p)
        p = math.pi / 2 - 2 * math.atan(t * ((1 - s) / (1 + s)) ** (E / 2))
    return math.degrees(math.atan2(x, RHO0 - y) / N + LON0), math.degrees(p)


def read_dbf(b):
    n, head, size = struct.unpack('<IHH', b[4:12])
    fields, o = [], 32
    while b[o] != 13:
        fields.append((b[o:o + 11].split(b'\0')[0].decode(), b[o + 16])); o += 32
    rows = []
    for i in range(n):
        p, d = head + i * size + 1, {}
        for name, width in fields:
            d[name] = b[p:p + width].decode().strip(); p += width
        rows.append(d)
    return rows


def read_shp(b):
    shapes, o = [], 100
    while o < len(b):
        size = struct.unpack('>i', b[o + 4:o + 8])[0] * 2
        rec = b[o + 8:o + 8 + size]; o += 8 + size
        assert struct.unpack('<i', rec[:4])[0] == 5, 'chỉ hỗ trợ Polygon'
        parts, points = struct.unpack('<2i', rec[36:44])
        start = list(struct.unpack(f'<{parts}i', rec[44:44 + 4 * parts])) + [points]
        xy = struct.unpack(f'<{2 * points}d', rec[44 + 4 * parts:44 + 4 * parts + 16 * points])
        shapes.append([[(xy[2 * i], xy[2 * i + 1]) for i in range(a, z)] for a, z in zip(start, start[1:])])
    return shapes


area = lambda r: sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(r, r[1:])) / 2


def inside(pt, ring):
    c = False
    for (x1, y1), (x2, y2) in zip(ring, ring[1:]):
        if (y1 > pt[1]) != (y2 > pt[1]) and pt[0] < (x2 - x1) * (pt[1] - y1) / (y2 - y1) + x1:
            c = not c
    return c


with zipfile.ZipFile(RAW / 'taxi_zones.zip') as z:
    rows = read_dbf(z.read('taxi_zones/taxi_zones.dbf'))
    shapes = read_shp(z.read('taxi_zones/taxi_zones.shp'))
assert len(rows) == len(shapes)
lookup = {int(r['LocationID']): r for r in csv.DictReader(open(RAW / 'taxi_zone_lookup.csv', encoding='utf-8-sig'))}
same = Counter(r['Zone'].strip().casefold() for r in lookup.values())

geo = [[[lonlat(*p) for p in ring] for ring in s] for s in shapes]
xs, ys = zip(*(p for s in geo for r in s for p in r))
x0, y0, kx, ky = min(xs), min(ys), (max(xs) - min(xs)) / GRID, (max(ys) - min(ys)) / GRID

arcs, geoms = [], []
for row, rings in zip(rows, geo):
    q = []
    for ring in rings:
        r = []
        for x, y in ring:
            p = (round((x - x0) / kx), round((y - y0) / ky))
            if not r or r[-1] != p:
                r.append(p)
        if len(r) >= 4 and area(r):
            q.append(r)
    polys = [[r] for r in q if area(r) < 0]                    # shapefile: vòng ngoài theo chiều kim đồng hồ
    for hole in (r for r in q if area(r) > 0):
        next(p for p in polys if inside(hole[0], p[0]) or inside(hole[1], p[0])).append(hole)
    assert polys, row
    refs = []
    for poly in polys:
        pr = []
        for r in poly:
            arcs.append([list(r[0])] + [[b[0] - a[0], b[1] - a[1]] for a, b in zip(r, r[1:])])
            pr.append([len(arcs) - 1])
        refs.append(pr)
    i = int(row['LocationID']); lk = lookup[i]; name = lk['Zone'].strip()
    geoms.append({'type': 'MultiPolygon', 'id': str(i), 'arcs': refs, 'properties': {
        'Zone': f'{name} ({i})' if same[name.casefold()] > 1 else name, 'LocationID': str(i), 'Borough': lk['Borough'].strip()}})

topo = {'type': 'Topology', 'bbox': [x0, y0, max(xs), max(ys)], 'transform': {'scale': [kx, ky], 'translate': [x0, y0]},
        'objects': {'taxi_zones': {'type': 'GeometryCollection', 'geometries': geoms}}, 'arcs': arcs}
OUT.write_text(json.dumps(topo, ensure_ascii=False, separators=(',', ':')), encoding='utf-8')
print(f'{OUT}: {len(geoms)} zones, {len(arcs)} arcs, {OUT.stat().st_size:,} byte, bbox {topo["bbox"]}')
