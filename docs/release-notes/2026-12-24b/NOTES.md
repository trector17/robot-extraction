# Scrapline playtest build: Dec 24 (second build): pilot body everywhere, solid props

Same download as before: `Scrapline-Windows.zip`, extract it, run `Scrapline.exe`.

## What's new

**Your pilot keeps the new body when sitting and talking.** On the Plaza benches, in the link rig (sit-down, link-up) and in conversations, you now stay in the new body instead of switching to the old figure.

**Big Rustfield props are solid.** The forklift, shipping containers, the wreck, substation, pipe skid, scrap heaps and the annex walls no longer let you phase through them. Your robot, enemy bots and shots all stop at them. Weeds stay walk-through.

![Container Port forklift and container](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-24b/forklift-port.jpg)

## What to expect

- Props are solid by simple boxes, so a rounded edge can feel up to about 0.2 m bigger than it looks.
- Enemy bots still plan routes as before; if one chases you around a prop it may slide along it rather than path around it.
- The pilot creator preview and the fitting room still use the old body for now. The visor glow on the pilot's head during the link-rig sit-down does not show on the new body yet.
- The creator options without a matching piece on the new body (body width, outfit, hair style, headset, visor, pants, accessory, facial hair) stay saved but do not show yet.
- Frame rate should be the same as the last build; the props add 279 static boxes to a raid, well under the budget.

## What to try first
1. Sit on a Plaza bench, then talk to someone.
2. Use the link rig and watch the sit-down.
3. In a raid, walk into the Container Port forklift and the containers.

## Known issues
- The first start after a fresh install can take 35 to 45 seconds.
- Tests that ran: the full suite once on both changes combined. Only the known flaky tests (c84, garage, hud_layering, raid_container_reach) failed in that run; each passed when run alone. We have not measured frame rate in a real raid.
