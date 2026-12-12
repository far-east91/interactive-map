# MyDUN — Flutter app

*Peta banjir & aduan kawasan anda* (flood map and area reports for your DUN).

Native iPhone (and web) version of the [web prototype](../index.html): flood planning and
help-needed cases for an ADUN's office and residents in Melaka.

Same features as the web app: area login (ADUN, Staff, Resident IC), DUN borders, flood zones,
relief centres and case pins, rain-based flood early warning (Open-Meteo + MET Malaysia),
case tracker, and reporting a problem with a map pin, current location and a photo.
Reports are saved on the phone (demo data, no server).

The map uses MapLibre and opens in **3D satellite view**: tilt with two fingers, rotate, and use
the **2D/3D** button to flatten it. The map button switches satellite and street map. Sources:
Esri World Imagery (satellite), OpenStreetMap (street tiles), OpenFreeMap / OpenMapTiles
(3D building shapes and road names, from OpenStreetMap; many houses are not mapped yet, so
they stay flat on the photo).

## Run on your iPhone (Mac)

1. Install Flutter and Xcode (`flutter doctor` should show no iOS errors).
2. `cd app && flutter pub get`
3. Plug in the iPhone, unlock it, tap **Trust**. On the iPhone turn on
   Settings → Privacy & Security → **Developer Mode** (restart when asked).
4. `open ios/Runner.xcworkspace` → select **Runner** → **Signing & Capabilities** →
   tick *Automatically manage signing* and pick your Apple ID team (a free Apple ID works).
   If the bundle ID is taken, change `my.adunmap.adunMap` to something unique.
5. `flutter run --release` and pick your iPhone.
6. First launch only: Settings → General → VPN & Device Management → trust your developer app.

With a free Apple ID the app works for 7 days, then run step 5 again.

## Data

`assets/data.json` is extracted from `../index.html` so both stay in sync:

    node tool/extract_data.js ../index.html assets/data.json

## Web test links

The web build accepts `?as=adun`, `?as=staff`, or `?as=<demo IC>` (plus `&area=molek`, `&tab=1`)
to sign in directly.
