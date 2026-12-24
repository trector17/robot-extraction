# Scrapline playtest build: Dec 24 (new pilot body)

Same download as before: `Scrapline-Windows.zip`, extract it, run `Scrapline.exe`.

## What's new

**Your own pilot has the new body in the hub.** The detailed pilot model that the Plaza crowd already uses now walks, runs and stands as you. Skin, jacket and hair colour come from your saved pilot, so you still look like yourself.

| Before | After |
|---|---|
| ![Old pilot body](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-24/pilot-before.jpg) | ![New pilot body](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-24/pilot-after.jpg) |

![Plaza with the new pilot body](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-24/plaza-after.jpg)

**Shop shelf tags read properly.** The rarity dots on the Gearhead shelf tags use a dot the 3D label font actually has, so they no longer risk showing as empty boxes on Windows.

## What to expect

- Most creator choices do not show on the new body yet: **body width, outfit, hair style, headset, visor, pants, accessory and facial hair**. They stay saved in your pilot and will appear once matching pieces exist. Only skin, jacket and hair colour carry over.
- The old pilot figure still appears in the pilot creator preview, the fitting room, the link rig, bench seats and conversations (the game switches to it automatically whenever the camera focuses on one of those scenes).
- Frame rate should be the same as the last build. This change adds one animated figure. We have not published FPS numbers.

## What to try first
1. Walk and run around the Plaza and look at your pilot.
2. Open the pilot creator and change colours.
3. Sit at a link pod and talk to someone: the old figure takes over, then the new body returns.

## Known issues
- The first start after a fresh install can take 35 to 45 seconds.
- The tests that ran for this release: the player pilot, district art, pilot, hub, hub companion, draw distance and sign suites, the hub and raid-load suites, and c84 and garage on their own. The full suite was not run (a small change in one area).
