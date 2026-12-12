"""Build gazetteer.json: named places inside each DUN, with polling district.

Usage: python3 build_gazetteer.py osm_places.json ../app/assets/data.json gazetteer.json
osm_places.json comes from an Overpass query (place, residential areas, schools,
mosques/temples, markets, clinics) over the bounding box of both DUNs.
"""
import json, sys

def in_poly(x, y, p):
    c = False
    j = len(p) - 1
    for i in range(len(p)):
        xi, yi = p[i]; xj, yj = p[j]
        if (yi > y) != (yj > y) and x < (xj - xi) * (y - yi) / (yj - yi) + xi:
            c = not c
        j = i
    return c

ALIASES = {'Air Molek': 'Ayer Molek', 'Duyung': 'Duyong', 'Pengkalan Rama': 'Pengkalan Rama Tengah',
           'Padang Semabok': 'Kg Padang Semabok'}

SKIP = {'melaka', 'bandaraya melaka', 'malaysia', 'pulau melaka'}

def main(osm_path, data_path, out_path):
    osm = json.load(open(osm_path))
    data = json.load(open(data_path))
    out, seen = [], set()

    def add(name, x, y, kind):
        name = ' '.join(name.split())
        key = name.lower()
        if len(key) < 4 or key in SKIP or key in seen or ';' in name or not name.isascii():
            return
        for aid, a in data['AREAS'].items():
            if in_poly(x, y, a['OUT']):
                d = None if kind == 'dun' else next((d['id'] for d in a['D'] if in_poly(x, y, d['poly'])), None)
                out.append({'name': name, 'area': aid, 'district': d, 'x': round(x, 6), 'y': round(y, 6), 'kind': kind})
                seen.add(key)
                return

    # Polling districts and relief centres from the app data first (most trusted).
    for aid, a in data['AREAS'].items():
        add(a['name'], *centroid(a['OUT']), 'dun')
        for d in a['D']:
            add(d['name'], d['c'][0], d['c'][1], 'polling district')
        for p in a['PPS']:
            add(p['name'], p['x'], p['y'], 'relief centre')
    # Spellings people use in posts.
    for name, ref in ALIASES.items():
        o = next((o for o in out if o['name'] == ref), None)
        if o:
            add(name, o['x'], o['y'], 'alias')
            if out[-1]['name'] == name:
                out[-1]['district'] = o['district']  # same place, same district (None for a whole DUN)
    for e in osm:
        t = e.get('tags', {})
        if 'name' not in t:
            continue
        x = e.get('lon', e.get('center', {}).get('lon'))
        y = e.get('lat', e.get('center', {}).get('lat'))
        if x is None:
            continue
        kind = t.get('place') or t.get('amenity') or t.get('landuse')
        add(t['name'], x, y, kind)
        # "Kampung X" is often written just "Kg X" or "X" in posts.
        if t['name'].startswith('Kampung '):
            add('Kg ' + t['name'][8:], x, y, kind)
    out.sort(key=lambda o: (o['area'], -len(o['name'])))
    json.dump(out, open(out_path, 'w'), ensure_ascii=False, indent=1)
    for aid in data['AREAS']:
        names = [o['name'] for o in out if o['area'] == aid]
        print(aid, len(names), names[:60])

def centroid(p):
    return sum(q[0] for q in p) / len(p), sum(q[1] for q in p) / len(p)

if __name__ == '__main__':
    main(*sys.argv[1:4])
