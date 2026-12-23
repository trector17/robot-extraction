# Scrapline playtest build: Dec 23 (flashlight and raid fixes)

Same download as before: `Scrapline-Windows.zip`, extract it, run `Scrapline.exe`.

## What's new

**Flashlight.** Press **T** (gamepad: View + right-stick click) for a head-mounted beam at dusk, at night and in the Underworks. It has a battery that drains while lit and refills while off. A lit beam also makes you easier to spot, so it is a trade. A small chip on the left edge shows the battery. In drone view the beam points at your crosshair.

| Off | On |
|---|---|
| ![Night, flashlight off](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-23e/flashlight-off.jpg) | ![Night, flashlight on](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-23e/flashlight-on.jpg) |

![Flashlight in drone view](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-23e/flashlight-drone.jpg)

**Roofs and upper floors stay up.** Walking into a house or a tower no longer makes the ceiling vanish, so you don't see sky through the roof. The third-person camera stays inside the room.

| Before | After |
|---|---|
| ![Inside a block, roof missing](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-23e/roof-before.jpg) | ![Same spot, roof kept](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-23e/roof-after.jpg) |

![Headset view inside the block](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-23e/roof-headset.jpg)

**Melee needs range.** A swing now only lands on what is actually in reach, including the Buzz Saw. Enemy melee reach is about 0.5 m shorter too. The Ring ratings were recalibrated for it.

**Survey terminals reveal containers.** The always-on boxes around every container are gone from the map. Hack a survey terminal to see the containers and crates near it.

**Smaller things**
- **Return to main menu** in the pause menu. In a raid it counts as a severed link and warns you first.
- **Move parts from a carried chassis hold** straight into a wreck or container.
- **Floating raid text shrinks up close**, and hack progress now shows at the top-right edge, only while you are hacking.
- **The Wire morning paper** is readable.

## What to try first
1. Deploy at night or dusk and press T.
2. Walk into a small house, then a tower, and look up.
3. Swing a melee arm at something just out of reach.
4. Find a survey terminal.

## What to expect
- Frame rate should be about the same as the last build. Rustfield and Plaza draw calls match the last build within a few percent. We have not published FPS numbers.
- The flashlight beam casts shadows on High and Ultra only.

## Known issues
- The first start after a fresh install can take 35 to 45 seconds.
- ChatGPT's new district art (Rustfield machinery and hub fixtures) is not in this build yet.
