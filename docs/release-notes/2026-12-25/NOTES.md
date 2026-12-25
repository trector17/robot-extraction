# Scrapline playtest build: Dec 25 (everything so far)

Same download as before: `Scrapline-Windows.zip`, extract it, run `Scrapline.exe`. This build carries all the graphics and fixes made since the last published build, so it also covers the Dec 24 changes that were merged without their own release.

## What's new

**Your pilot is built from new pieces.** The pilot you walk around the hub is now put together from a new body, a jacket (or a cotton hoodie), cargo trousers, boots, fingerless gloves, swept hair and a visor headset. Skin, jacket and hair colour carry over from your saved pilot, and new pilots start with swept hair. Slim and Broad body widths are in the game. If a piece is ever missing, the game falls back to the old figure.

![Your pilot in the Plaza](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-25/pilot-jacket.jpg)

**Hub streets and rooms have more detail.** Recessed shopfronts, street furniture, drains, wear along the walking routes, and workshop and venue interiors with softer lighting. Sign glare on the public screen, job board and casino tables is lower. Camera turns by the pipe, cabinets and the Wanted board are clear, and the tool case now sits in the workshop bay.

![Plaza street detail](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-25/plaza-street.jpg)

**Rustfield looks weathered.** Driving lanes, service entrances, river approaches and yard shoulders are worn and repaired, the Pike Street waterworks carry into the neighbouring walls and drains, and the Scrap Hills winch, crane and magnet sit properly on their ground. There are also 45 improved routes. Hilltops stay clear of canyons and building pads.

| Pike Street | Scrap Hills |
|---|---|
| ![Pike Street](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-25/pike-street.jpg) | ![Scrap Hills](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-25/scrap-hills.jpg) |

**Raid enemies have real heads.** Regular enemies and bosses used to wear a small sensor on top of new bodies. Each enemy type now has a fitting head. This is looks only: health, hitboxes and loot are unchanged.

**Raid fights run smoother.** The game does much less work per frame during fights: the container scan, floating label scaling, the scan card and sleeping drones are cheaper, and bots swap models a few at a time instead of all at once, so the first seconds of a fight hitch less. Nothing looks or plays differently.

**Also in this build** (from the Dec 24 builds): the pilot keeps the new body on benches, in the link rig and in conversations; the forklift, containers and other big Rustfield props are solid; and the Plaza has a Wire board (press E to read today's paper again).

## What to expect

- The new pilot supports: body width (Slim, Standard, Broad), jacket or hoodie, bald or swept hair, no headset or the visor headset, and skin, jacket and hair colour. Pants, the visor row, other hair styles, other headsets, facial hair and accessories have no piece yet: they stay saved, and the pilot shows the nearest piece (jacket, swept hair, visor headset).
- The old figure still appears for crowd people and in a few staged scenes.
- A raid map takes about one second longer to build on our slow test machine (about 13.8 s against 12.9 s). Fight smoothness is measured in the game's own profiler, not on a real PC, so tell us how it feels.
- The download is a little larger because of the new pilot pieces and Rustfield detail.

## What to try first
1. Walk around the Plaza and look at your pilot, then open the creator or fitting room and try Slim and Broad.
2. Walk the hub streets and the Wanted board area.
3. Deploy to Rustfield and look at Pike Street, Scrap Hills and the river crossings.
4. Fight a few enemies and a boss and look at their heads.

## Known issues
- The first start after a fresh install can take 35 to 45 seconds.
- Tests that ran: the full suite once on everything in this build. Only three known load-sensitive tests failed in that run (c84 loadout bag, garage, raid container reach); each passed when run alone. We also timed a raid load against the previous build and fixed a minimap error that fired when a pickup was freed. We have not measured frame rate on a real PC.
