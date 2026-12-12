"""ADUN area map server: static web app + public-reports API + news collector.

Collects public news (Google News RSS, which also carries public posts from
news outlets' Facebook pages) that names a place inside N.21 Duyong or
N.18 Ayer Molek, sorts each item into an issue type with keyword rules, and
places it on the map using the gazetteer (gazetteer.json).

Only the headline, outlet, date and link are stored: no author names, no
copies of posts. Staff mark items "case" or "ignored" from the app.

Run:  python3 server.py --port 8780 --web /workspace/adun-map-web --db reports.db
API:
  GET  /api/public?area=duyong[&all=1]   items, newest first (all=1 adds politics/mentions)
  POST /api/public/<id>                  {"status": "new"|"ignored"|"case", "case_id": "R-301"}
  POST /api/collect                      run the collector now
  GET  /api/health
"""
import argparse
import email.utils
import hashlib
import html
import json
import mimetypes
import os
import re
import sqlite3
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET
from datetime import datetime, timezone
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer

HERE = os.path.dirname(os.path.abspath(__file__))
UA = 'Mozilla/5.0 (compatible; adun-map-prototype/0.1)'
INTERVAL = 30 * 60  # seconds between collector runs
WINDOW = '45d'  # how far back the general news searches look
ISSUE_WINDOW = '1y'  # how far back the issue searches look
ISSUE_TERMS = '(banjir OR longkang OR parit OR "jalan rosak" OR berlubang OR kebakaran OR bantuan OR "pokok tumbang" OR flood OR fire)'

# Issue types, matched in order; the first hit wins. Malay and English.
RULES = [
    ('help', r'kebakaran|terbakar|rumah musnah|mangsa|bantuan|miskin|asnaf|terkandas|pindah ke pps|dipindahkan|evakuasi|'
             r'warga emas|orang kurang upaya|\boku\b|fire\b|evacuat|stranded|victims?\b|needy|welfare'),
    ('flood', r'banjir|air naik|limpah|air pasang|ribut|hujan lebat|flood|high tide|storm|heavy rain'),
    ('drain', r'longkang|parit|saliran|tersumbat|sungai cetek|drain|clogged|sewer|monsoon drain'),
    ('road', r'jalan rosak|berlubang|lubang jalan|jalan runtuh|tanah runtuh|pokok tumbang|tanah mendap|lampu isyarat|'
             r'pothole|road damage|landslide|fallen tree|sinkhole|cave-?in'),
    ('other', r'sampah|bekalan air|air putus|gangguan air|bekalan elektrik|blackout|lampu jalan|nyamuk|denggi|aedes|'
              r'kemalangan|pencemaran|bau busuk|garbage|rubbish|water supply|water cut|street ?light|dengue|pollution|'
              r'accident|aduan|complain|keluhan'),
]
# Election coverage: shown under "All mentions" even when it names an issue.
ELECTION = (r'\bprn\b|#prn|pilihan raya|calon|kempen|pengundi|\bundi\b|manifesto|election|polls?\b|candidate|'
            r'campaign|voters?\b')
POLITICS = (r'\bprn\b|pilihan raya|undi|pengundi|calon|kempen|majoriti|manifesto|mandat|menang|sokong|wakil rakyat|'
            r'keputusan|saluran|\bbn\b|\bph\b|\bpn\b|umno|pkr|\bdap\b|\bamk\b|pakatan|barisan|perikatan|election|'
            r'polls?\b|voter|votes?\b|candidate|campaign|incumbent|hopeful|wins\b|takes on|#prn')


def now():
    return datetime.now(timezone.utc).isoformat(timespec='seconds')


class Store:
    def __init__(self, path):
        self.path = path
        self.lock = threading.Lock()
        with self.db() as c:
            c.execute('''CREATE TABLE IF NOT EXISTS items (
                id TEXT PRIMARY KEY, area TEXT, district TEXT, place TEXT, x REAL, y REAL,
                category TEXT, title TEXT, source TEXT, url TEXT, published TEXT,
                fetched TEXT, status TEXT DEFAULT 'new', case_id TEXT, query TEXT)''')
            c.execute('CREATE INDEX IF NOT EXISTS items_area ON items(area, published)')

    def db(self):
        c = sqlite3.connect(self.path)
        c.row_factory = sqlite3.Row
        return c

    def upsert(self, it):
        """Insert a new item; returns True if it was new."""
        with self.lock, self.db() as c:
            if c.execute('SELECT 1 FROM items WHERE id=?', (it['id'],)).fetchone():
                return False
            c.execute('INSERT INTO items (id, area, district, place, x, y, category, title, source, url, published, '
                      'fetched, query) VALUES (:id,:area,:district,:place,:x,:y,:category,:title,:source,:url,'
                      ':published,:fetched,:query)', it)
            return True

    def list(self, area, include_all):
        q = 'SELECT * FROM items WHERE area=?'
        if not include_all:
            q += " AND category NOT IN ('politics','mention')"
        q += ' ORDER BY published DESC LIMIT 300'
        with self.db() as c:
            return [dict(r) for r in c.execute(q, (area,))]

    def set_status(self, item_id, status, case_id):
        with self.lock, self.db() as c:
            n = c.execute('UPDATE items SET status=?, case_id=? WHERE id=?', (status, case_id, item_id)).rowcount
            return n > 0


class Collector:
    def __init__(self, store, gazetteer, data):
        self.store = store
        self.places = sorted(gazetteer, key=lambda o: -len(o['name']))  # longest (most specific) first
        self.data = data
        self.running = threading.Lock()
        self.last = {'at': None, 'new': 0, 'seen': 0, 'errors': []}
        for o in self.places:
            o['re'] = re.compile(r'(?<![a-z])' + re.escape(o['name'].lower()) + r'(?![a-z])')

    def queries(self):
        qs = []
        for aid, a in self.data['AREAS'].items():
            names = [a['name']] + [d['name'] for d in a['D']]
            names += [o['name'] for o in self.places if o['area'] == aid and o['kind'] == 'alias']
            for n in dict.fromkeys(names):
                qs.append(f'"{n}" Melaka when:{WINDOW}')
                qs.append(f'"{n}" Melaka {ISSUE_TERMS} when:{ISSUE_WINDOW}')
        # Issue searches across Melaka; the gazetteer keeps only items inside the two DUNs.
        for w in ['banjir', 'banjir kilat', 'longkang tersumbat', 'jalan berlubang', 'pokok tumbang',
                  'kebakaran rumah', 'tanah runtuh', 'air putus']:
            qs.append(f'{w} Melaka when:{WINDOW}')
        return qs

    def fetch(self, q, lang):
        hl, ceid = ('ms-MY', 'MY:ms') if lang == 'ms' else ('en-MY', 'MY:en')
        url = 'https://news.google.com/rss/search?' + urllib.parse.urlencode(
            {'q': q, 'hl': hl, 'gl': 'MY', 'ceid': ceid})
        req = urllib.request.Request(url, headers={'User-Agent': UA})
        for attempt in range(3):
            try:
                with urllib.request.urlopen(req, timeout=30) as r:
                    root = ET.fromstring(r.read())
                break
            except urllib.error.HTTPError as e:
                if e.code != 429 or attempt == 2:
                    raise
                time.sleep(60 * (attempt + 1))  # rate limited: back off and retry
        for i in root.iter('item'):
            title = html.unescape(i.findtext('title') or '')
            source = i.findtext('source') or ''
            if source and title.endswith(' - ' + source):
                title = title[: -len(source) - 3]
            title = re.sub(r'^Malaysia Gazette\.\s*\.\s*', '', title)
            title = ' '.join(title.split())
            if len(title) > 220:
                title = title[:217].rsplit(' ', 1)[0] + '...'
            try:
                pub = email.utils.parsedate_to_datetime(i.findtext('pubDate')).astimezone(timezone.utc)
                pub = pub.isoformat(timespec='seconds')
            except Exception:
                pub = now()
            yield {'title': title.strip(), 'source': source, 'url': i.findtext('link') or '', 'published': pub}

    def match(self, text, query):
        t = text.lower()
        if re.search(r'terengganu|pulau duyong', t):  # the other Duyong
            return None
        t = re.sub(r'kandang (babi|lembu|ayam|kambing|kuda|kerbau|haiwan)', ' ', t)  # an animal pen, not the place
        melaka = re.search(r'melaka|malacca|mbmb', t)
        for o in self.places:
            if not o['re'].search(t):
                continue
            # One-word names (Duyong, Semabok, Kandang...) are also ordinary words or other
            # places: accept them only next to "Melaka" or from their own Melaka search.
            if ' ' not in o['name'] and not melaka and f'"{o["name"]}"' not in query:
                continue
            return o
        return None

    @staticmethod
    def classify(text):
        t = text.lower()
        if re.search(ELECTION, t):
            return 'politics'
        for cat, rx in RULES:
            if re.search(rx, t):
                return cat
        return 'politics' if re.search(POLITICS, t) else 'mention'

    def run(self):
        if not self.running.acquire(blocking=False):
            return self.last
        try:
            new = seen = 0
            errors = []
            titles = set()
            for q in self.queries():
                for lang in ('ms', 'en'):
                    try:
                        for it in self.fetch(q, lang):
                            seen += 1
                            key = re.sub(r'\W+', ' ', it['title'].lower()).strip()
                            if not key or key in titles:
                                continue
                            titles.add(key)
                            place = self.match(it['title'], q)
                            if not place:
                                continue
                            item = {
                                'id': hashlib.sha1(key.encode()).hexdigest()[:16],
                                'area': place['area'], 'district': place['district'], 'place': place['name'],
                                'x': place['x'], 'y': place['y'], 'category': self.classify(it['title']),
                                'title': it['title'], 'source': it['source'], 'url': it['url'],
                                'published': it['published'], 'fetched': now(), 'query': q,
                            }
                            if self.store.upsert(item):
                                new += 1
                    except Exception as e:  # one bad feed must not stop the run
                        errors.append(f'{q} [{lang}]: {e}')
                    time.sleep(3)  # be polite to the feed
            self.last = {'at': now(), 'new': new, 'seen': seen, 'errors': errors[-5:]}
            print(f'[collector] {self.last["at"]} new={new} seen={seen} errors={len(errors)}', flush=True)
            return self.last
        finally:
            self.running.release()

    def loop(self):
        while True:
            try:
                self.run()
            except Exception as e:
                print('[collector] failed:', e, flush=True)
            time.sleep(INTERVAL)


def make_handler(store, collector, web_dir):
    class H(SimpleHTTPRequestHandler):
        def __init__(self, *a, **k):
            super().__init__(*a, directory=web_dir, **k)

        def log_message(self, fmt, *args):  # keep the journal quiet
            if not self.path.startswith('/api/'):
                return
            super().log_message(fmt, *args)

        def end_headers(self):
            if self.path.startswith('/api/'):
                self.send_header('Access-Control-Allow-Origin', '*')
                self.send_header('Access-Control-Allow-Headers', 'Content-Type')
                self.send_header('Access-Control-Allow-Methods', 'GET, POST, OPTIONS')
                self.send_header('Cache-Control', 'no-store')
            super().end_headers()

        def _json(self, obj, code=200):
            body = json.dumps(obj, ensure_ascii=False).encode()
            self.send_response(code)
            self.send_header('Content-Type', 'application/json; charset=utf-8')
            self.send_header('Content-Length', str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def do_OPTIONS(self):
            self.send_response(204)
            self.end_headers()

        def do_GET(self):
            u = urllib.parse.urlparse(self.path)
            if u.path == '/api/health':
                return self._json({'ok': True, 'collector': collector.last})
            if u.path == '/api/public':
                qs = urllib.parse.parse_qs(u.query)
                area = (qs.get('area') or ['duyong'])[0]
                if area not in collector.data['AREAS']:
                    return self._json({'error': 'unknown area'}, 400)
                items = store.list(area, (qs.get('all') or ['0'])[0] == '1')
                return self._json({'area': area, 'updated': collector.last['at'], 'items': items})
            if u.path.startswith('/api/'):
                return self._json({'error': 'not found'}, 404)
            return super().do_GET()

        def do_POST(self):
            u = urllib.parse.urlparse(self.path)
            if u.path == '/api/collect':
                threading.Thread(target=collector.run, daemon=True).start()
                return self._json({'started': True})
            m = re.fullmatch(r'/api/public/([0-9a-f]{16})', u.path)
            if not m:
                return self._json({'error': 'not found'}, 404)
            try:
                n = int(self.headers.get('Content-Length') or 0)
                body = json.loads(self.rfile.read(min(n, 10000)) or b'{}')
            except Exception:
                return self._json({'error': 'bad json'}, 400)
            status = body.get('status')
            if status not in ('new', 'ignored', 'case'):
                return self._json({'error': 'status must be new, ignored or case'}, 400)
            case_id = str(body.get('case_id') or '')[:20] or None
            if not store.set_status(m.group(1), status, case_id):
                return self._json({'error': 'no such item'}, 404)
            return self._json({'ok': True})

    return H


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--port', type=int, default=8780)
    ap.add_argument('--web', default=os.path.join(HERE, '..', 'app', 'build', 'web'))
    ap.add_argument('--db', default=os.path.join(HERE, 'reports.db'))
    ap.add_argument('--data', default=os.path.join(HERE, '..', 'app', 'assets', 'data.json'))
    ap.add_argument('--once', action='store_true', help='run the collector once and exit')
    a = ap.parse_args()
    mimetypes.add_type('application/wasm', '.wasm')
    store = Store(a.db)
    collector = Collector(store, json.load(open(os.path.join(HERE, 'gazetteer.json'))), json.load(open(a.data)))
    if a.once:
        print(json.dumps(collector.run(), indent=1))
        return
    threading.Thread(target=collector.loop, daemon=True).start()
    srv = ThreadingHTTPServer(('0.0.0.0', a.port), make_handler(store, collector, a.web))
    print(f'serving {a.web} and /api on :{a.port}', flush=True)
    srv.serve_forever()


if __name__ == '__main__':
    main()
