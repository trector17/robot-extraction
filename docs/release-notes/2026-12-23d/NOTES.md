# Scrapline playtest build: Dec 23 (district art)

Same download as before: `Scrapline-Windows.zip`, extract it, run `Scrapline.exe`. **The download is bigger this time: about 246 MB (it was 139 MB)** because the new models and textures are inside it.

## What's new

**New machinery across Rustfield.** All eight districts get hand-built equipment and fittings: a transformer substation in Rust Town, a cable winch in Scrap Hills, loading gear and freight in the Container Port, the Vault Works lock door, plus filters, a checkpoint booth, crusher rolls, yard lifts, pallets, wrecks, pipe skids, breaker heaps, weeds and a foundry annex. It is scenery only: none of it blocks your path, hides a container, or acts as an exit. It is placed away from loot, crates, patrol routes and the drop zone.

![Rust Town substation](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-23d/rust-town-substation.jpg)
![Scrap Hills winch](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-23d/scrap-hills-winch.jpg)
![Container Port](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-23d/container-port.jpg)
![Vault Works lock](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-23d/vault-works.jpg)

**A livelier hub.** Crew work at the Pilot Bay relay bench, a pilot sits in a pod, and the hub gains fixtures such as a station clock on the Plaza, a bridge hoist in the hangar, the Ring emblem, the casino portal, vendor racks, arcade cabinets, speaker stacks, the skewer stand and the Market Street food truck.

![Technician at the Pilot Bay relay bench](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-23d/pilot-bay.jpg)

## What to try first
1. Deploy to Rustfield and walk through Rust Town and the Container Port.
2. Look at the Vault Works door.
3. Walk into the Pilot Bay and watch the technician at the relay bench.

## What to expect
- Frame rate should be close to the last build, but this one adds models. In our software-renderer check the hub drew slightly fewer objects, and Rustfield drew about the same, except near the new machinery, where it draws a little more. A raid can take about a second or two longer to load. We have not published FPS numbers. If a fight near a district feels slower than before, tell us where.
- If a model ever fails to load, the old scenery stays in its place.

## Known issues
- The first start after a fresh install can take 35 to 45 seconds.
- Crew in the hub can animate while seen through walls from nearby rooms.
