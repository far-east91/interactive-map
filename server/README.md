# ADUN area map — server

One small Python program (standard library only) that:

- serves the Flutter web build of the app, and
- collects **public reports** for N.21 Duyong and N.18 Ayer Molek every 30 minutes.

## How public reports are found

1. Google News RSS searches for each DUN, polling district and common spelling
   (`"Semabok" Melaka`, plus a 12-month search with issue words such as banjir, longkang,
   jalan rosak, kebakaran, bantuan). Google News also carries public Facebook and Instagram
   posts from news outlets' pages.
2. Each headline is matched to a place in `gazetteer.json` (names inside each DUN from
   OpenStreetMap and the app data, with polling district). One-word names (Duyong, Semabok,
   Kandang) must appear next to "Melaka" or come from their own search; Pulau Duyong
   (Terengganu) and "kandang babi/lembu" are excluded.
3. Keyword rules sort it: needs help, flooding, drain, road, other issue, politics, mention.
   Election coverage goes to politics even when it names an issue.
4. Only headline, outlet, date, link and place are stored (SQLite). Staff mark items
   "case" or "ignored" from the app.

Not covered: Facebook groups, TikTok, WhatsApp (no official access), Reddit (blocks servers),
X (paid API). The ADUN's own Facebook page can be added with the page's API access.

## Run

    python3 server.py --port 8780 --web /workspace/adun-map-web --db /workspace/adun-map-data/reports.db
    python3 server.py --once --db /tmp/test.db     # one collection run, prints a summary
    python3 -m unittest test_server

API: `GET /api/public?area=duyong[&all=1]`, `POST /api/public/<id>` `{"status": "case", "case_id": "R-301"}`,
`POST /api/collect`, `GET /api/health`.

Rebuild the place list (needs an Overpass export of the two DUNs' bounding box):

    python3 build_gazetteer.py osm_places.json ../app/assets/data.json gazetteer.json

On this VM it runs as the systemd service `adun-map-web` on port 8780.
