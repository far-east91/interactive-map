# ADUN area map (prototype)

A phone-first map prototype for Melaka state seats: N.21 Duyong and N.18 Ayer Molek. Each ADUN sees only their own area. It shows flood zones, relief centres (PPS), households reported as needing help and other resident reports. It has demo logins for the ADUN, office staff and residents (by IC number).

Open `index.html` in a browser, or use the GitHub Pages link for this repository.

**Prototype only.** DUN borders come from SPR open data. Polling-area lines, flood zones, cases, river level and IC numbers are estimates or sample data. Real data sources are listed in the app under "Data sources and what is sample".

Base map © OpenStreetMap contributors. Satellite imagery © Esri.

## Flood early warning

The Overview tab combines the daily rainfall forecast from [Open-Meteo](https://open-meteo.com/) for each area with MET Malaysia's text forecast and warnings for Melaka Tengah from [data.gov.my](https://developer.data.gov.my/realtime-api/weather). It then gives each flood zone a level for the next 3 days: Normal, Watch, Alert or Danger. The starter thresholds are 15, 30 and 60 mm of rain a day, and they should be tuned with JPS. A "Simulate heavy rain" switch is there for demos.
