# Scrapline playtest build: Dec 25 (third build): everything since the first Dec 25 build

Same download as before: `Scrapline-Windows.zip`, extract it, run `Scrapline.exe`. This build replaces the earlier Dec 25 builds. It carries every change made since scrapline-2026-12-25, so you can test it all at once.

## What to review (checklist)
1. **Pilot Bay pod and fitting room:** your pilot looks right sitting in the pod and in the fitting-room busts.
2. **Plaza and Vendor Row:** people in the crowd and the five shopkeepers have their own faces and clothes. The noodle stand is gone.
3. **Signs and text:** nothing floats over loot or wrecks. Walk up to a container, a dropped part or a wreck and read the prompt.
4. **Textures:** roads, concrete, rust, wood and metal in the hub and Rustfield. Rusty objects keep their orange-brown.
5. **Container Port:** ten container designs, solid, with the forklift.
6. **Cars, tyres, barrels, boxes** around Pike Street and the yards.
7. **Hills:** robots lean with the slope and the ridges are solid.
8. **The vault:** find a code slip, then open the vault with the keypad.
9. **Graphics presets:** Medium now uses lighter surface shaders. Compare Medium and High.

## What's new

**The vault opens with a code.** The Vault Works vault in the Red Yard is now a real room. Each raid has its own four-digit code. It is written on a **Vault Code** slip that turns up in ordinary containers, more often in the Red Yard and near the vault, and you will find it within about 14 searched containers. The slip takes a cargo cell. If your bag is full it stays in the container until you make room. Walk up to the keypad beside the round door, punch in the digits (type them or click), and the door swings open. Three wrong tries lock the keypad for 20 seconds and raise the alarm. Robots drive inside to reach the strongroom chests. The slip is for that raid only.

| Sealed | Keypad | Open |
|---|---|---|
| ![The vault door, sealed](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-25c/vault-sealed.jpg) | ![The keypad with the first digits typed](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-25c/vault-keypad.jpg) | ![The vault door swinging open](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-25c/vault-open.jpg) |

**The noodle stand is gone,** and loot prompts say more again. Up close, the prompt shows affix names, a Jackpot part, "your stash" and the runs left on your own lost bot. Nothing floats over loot or wrecks.

**People in the hub look like your pilot.** The crowd, the Plaza regulars and the other hub characters are built on the same detailed body as your pilot, with their own clothes and hair. The five Vendor Row shopkeepers have their own faces, hair and outfits. Your pilot also looks right in the Pilot Bay pod and the fitting-room busts.

![People in the Plaza](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-25c/plaza-people.jpg)
![A Vendor Row shopkeeper](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-25c/shopkeeper.jpg)

**Real textures instead of flat, dirty surfaces.** Roads, concrete, rust, wood, plaster and metal in the hub, on robots and across Rustfield use painted textures with wear on edges, joints and screws. Rustfield has dirt roads, windows show rooms behind the glass, and steam and smoke look like real puffs. Rusty objects keep their orange-brown. On the Medium preset the surfaces use lighter shaders with fewer texture reads; High and Ultra keep the full ones.

**Ten shipping container designs.** The Container Port is stacked with ten hand-modelled liveries with doors, locking bars and corrugated sides. They are solid, so you can no longer walk through them or the forklift.

![A container in the Container Port](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-25c/container-port.jpg)
![The Container Port yard](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-25c/container-yard.jpg)

**Real car wrecks, round tyres, barrels and boxes** with rust and detail, sitting on the ground.

| Car wrecks | Barrels | Tyres |
|---|---|---|
| ![Car wrecks](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-25c/car-wrecks.jpg) | ![Barrels](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-25c/barrels.jpg) | ![Tyres](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-25c/tyres.jpg) |

**Robots and wrecks tilt on hills, and ridges are solid.** **Fewer signs and less text:** painted water towers, a clear market street, fewer name boards.

## What to expect
- Nobody has measured the frame rate of the new models and textures on a real graphics card. The Medium shader savings are counted texture reads, not timed. Please tell us how it feels, especially on Medium.
- The download is much larger than before (new textures, models and containers).
- The vault slip chance is tuned by feel. Tell us if finding it takes too long or is too easy.

## Known issues
- The code slip is lost if your robot is destroyed before you reach the vault (a new raid has a new code).

## Tests that ran
Full suite once on the combined build. See the report below the notes for flakes.
