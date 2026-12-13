# Data sources

All endpoints below were called live from a Linux box on **14 Dec 2026 (AWST)** unless marked otherwise. Captured responses are in 'Tests/SkyGlassCoreTests/Fixtures/' and the decoders are tested against them.

| Source | Endpoint(s) used | Key? | Verified | Limits / terms |
|---|---|---|---|---|
| **adsb.lol** (default) | 'GET https://api.adsb.lol/v2/point/{lat}/{lon}/{radiusNM}' · '/v2/hex/{hex}' · '/v2/callsign/{cs}' · '/v2/reg/{reg}' · (also '/v2/mil', '/v2/sqk/{code}') | No | ✅ 200, root 'ac', 'now' in **ms**, 'alt_baro' number or '"ground"', 'dbFlags&1' = military | Open data, ODbL 1.0. No published hard limit; app polls ≥ 3 s, radius ≤ 250 nm, backs off on errors/429. |
| **adsb.fi** | 'GET https://opendata.adsb.fi/api/v2/lat/{lat}/lon/{lon}/dist/{nm}' · '/v2/hex/{hex}' · '/v2/callsign/{cs}' · '/v2/registration/{reg}' | No | ✅ 200 (point), root 'aircraft', 'now' in **seconds**, includes 'desc' | 1 request/s, ≤ 250 nm, personal non-commercial use. Lookup paths not individually verified. |
| **airplanes.live** | 'GET https://api.airplanes.live/v2/point/{lat}/{lon}/{nm}' | **Yes (since 2026)** | ⚠️ 403 '{"message":"Missing or invalid API key"}' | Optional source with 'X-API-Key' header from Settings. Personal non-commercial use. |
| **OpenSky Network** (fallback) | 'GET https://opensky-network.org/api/states/all?lamin&lomin&lamax&lomax&extended=1' | No (anonymous) | ❌ Not reachable from the build box (TLS reset). Decoder built from the documented state-vector format and tested on a synthetic fixture. | Anonymous: daily credit budget (~400 credits/day, cost grows with area), 10 s resolution. App polls ≥ 15 s, radius ≤ 150 nm. Non-commercial; cite OpenSky. |
| **adsbdb.com** (routes + aircraft) | 'GET https://api.adsbdb.com/v0/callsign/{cs}' · 'GET https://api.adsbdb.com/v0/aircraft/{hex}' | No | ✅ 200; unknown callsign returns '{"response":"unknown callsign"}' | Free community API; app caches per session and only queries on opening a flight. |
| adsb.lol routeset | 'POST https://api.adsb.lol/api/0/routeset' | No | ⚠️ Returned **201 with empty body** for valid callsigns, so it's **not used** | — |
| **planespotters.net** photos | 'GET https://api.planespotters.net/pub/photos/hex/{hex}' (fallback '/reg/{reg}') | No | ✅ 200 **only with a User-Agent containing a contact URL**; otherwise 403 | Terms: credit the photographer next to the photo; the photo must link to the 'link' URL unchanged; JSON cacheable ≤ 24 h; **image binaries must not be stored**, which is why the app uses an ephemeral, memory-only URLSession; no proxying; no AI/ML use. |
| **Open-Meteo** | 'GET https://api.open-meteo.com/v1/forecast?…&timezone=auto&forecast_days=10&wind_speed_unit=kn' (current, hourly incl. cloud layers & 850 hPa wind, daily) | No | ✅ 200; 'X-RateLimit-Limit: 600' headers present | Free for non-commercial use, < 10k calls/day; attribution "Weather data by Open-Meteo.com" (CC BY 4.0). App reloads at most every 10 min / 5 nm. |
| **RainViewer** | 'GET https://api.rainviewer.com/public/weather-maps.json' → tiles '{host}{path}/256/{z}/{x}/{y}/2/1_1.png' | No | ✅ JSON 200 (13 past frames, empty nowcast); tiles 200 'image/png' at z6 and z9 | Free public API with attribution. Recent API changes limited zoom levels and colour schemes, so the app requests ≤ z7 natively and upscales deeper zoom levels client-side. Colour scheme 2. |
| **aviationweather.gov** (NOAA AWC) | 'GET https://aviationweather.gov/api/data/metar?bbox={lat0},{lon0},{lat1},{lon1}&format=json' (fallback wider bbox); also verified '?ids=YPPH', '/stationinfo', '/airport', '/taf' | No | ✅ 200; 'visib' is a string like '"6+"'; 'cache-control: max-age=60' | US government public data. Keep requests modest (the documented guidance is ≤ 100 req/min); the app queries once per weather refresh. |
| Apple MapKit | SwiftUI 'Map', 'MKMapView' | No | n/a | Included with iOS. |

## Polling strategy (AircraftStore + PollingPolicy)
- One request per poll covering the **visible viewport**: centre plus a radius derived from the span, clamped to 5–250 nm. Small pans and zooms don't trigger a refetch; moving more than 35 % of the radius or zooming more than ±40 % does.
- Interval = max(user setting 3–60 s, per-source floor). On failure it backs off exponentially (×2ⁿ, capped at 120 s) with 0–15 % jitter. On HTTP 429 it waits at least the 'Retry-After' time.
- On failure it falls back through adsb.lol → adsb.fi → airplanes.live (only with a key) → OpenSky. This can be turned off.
- Polling stops when the app leaves the foreground.
- Between polls, positions are extrapolated from ground speed, track and track rate, capped at 30 s.

## Attribution in the app
Settings → About & data attribution credits every source above. Photos show "© photographer · planespotters.net" and link back to the original photo page.
