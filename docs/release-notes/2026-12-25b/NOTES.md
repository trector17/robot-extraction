# Scrapline playtest build: Dec 25 (second build): real textures, hand-modelled props, the vault

Same download as before: `Scrapline-Windows.zip`, extract it, run `Scrapline.exe`. This build also carries the pilot-pod fix from earlier today.

## What's new

**People in the hub look like your pilot.** The crowd, the Plaza regulars and the other hub characters are now built on the same detailed body as your pilot, with their own clothes and hair. The five Vendor Row shopkeepers have their own faces, hair and outfits. Your pilot also looks right in the Pilot Bay pod and the fitting-room busts.

![People in the Plaza](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-25b/plaza-people.jpg)
![A Vendor Row shopkeeper](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-25b/shopkeeper.jpg)

**Real textures instead of flat, dirty surfaces.** Roads, concrete, rust, wood, plaster and metal in the hub, on robots and across Rustfield now use painted textures with wear on edges, joints and screws instead of one grime layer. Rustfield has dirt roads, windows show rooms behind the glass, and steam and smoke look like real puffs.

**Ten shipping container designs.** The Container Port is stacked with ten hand-modelled container liveries (Pike Street, Selene, Tallowgate and more) with doors, locking bars and corrugated sides. They are solid, so you can no longer walk through them or the forklift.

![A container in the Container Port](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-25b/container-port.jpg)
![The Container Port yard](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-25b/container-yard.jpg)

**Real car wrecks, round tyres, barrels and boxes.** The wrecked cars have bonnets, wheels, glass and rust. Tyres are round with tread, barrels no longer merge into one lump, and cardboard boxes open like boxes. They sit on the ground instead of floating or sinking.

| Car wrecks | Barrels | Tyres |
|---|---|---|
| ![Car wrecks](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-25b/car-wrecks.jpg) | ![Barrels](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-25b/barrels.jpg) | ![Tyres](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-25b/tyres.jpg) |

**A vault you can open.** The Vault Works in the Red Yard has a real vault: crack it with a cracker tool or bring a key of the right tier, then loot the strongroom chest inside.

| Sealed | Open |
|---|---|
| ![The vault door, sealed](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-25b/vault-sealed.jpg) | ![The vault open, with the strongroom](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-25b/vault-open.jpg) |

**Robots and wrecks tilt on hills, and ridges are solid.** Robots lean with the slope, wrecks lie along it, and the ridges you could walk through are now solid.

**Fewer signs and less text.** Nothing floats over anything you can loot: walk up and the prompt names it ("Press [E] to search ..."). Water towers are painted, the market street is clear, and the hub has fewer name boards.

## What to expect

- Our code review found the new object textures are not brightness-matched, so robots and crates may look darker than before. We have not confirmed it in a picture yet. Tell us if anything is hard to read.
- Loot prompts show only the name and tier. Affix names and a few wreck states are not in the prompt yet.
- The vault chest is meant to be looted from the doorway. The doorstep may stop a robot walking into the vault room; we have not tested walking in.
- Nobody has measured the frame rate of the new models and textures on a real graphics card. Our tests ran on a software renderer. Please tell us how it feels, especially on Medium.
- The download is larger (new textures and models).

## What to try first
1. Walk the Plaza and Vendor Row and look at the people and shopkeepers.
2. Deploy to Rustfield, go to the Container Port and walk into the containers and the forklift.
3. Find the wrecked cars, tyres and barrels around Pike Street and the yards.
4. Take a bot into the Red Yard Vault Works and crack the vault.
5. Walk up and down the Scrap Hills and watch your robot lean.

## Known issues
- Possible darker robots and crates (see above).
- The new surface shader also runs on the Medium preset, which is heavier than we want for Medium. Not measured on a real PC.

## Tests that ran
Full suite on the combined build: all suites passed. The load-sensitive ones (c84, garage, hud_layering, pilot_cam_refit, raid_container_reach) failed once under load and passed alone. Two tests were updated to match the new rules (modelled containers replace the old freight fittings; wrecks carry no floating tag), and the food-cart steam call was fixed after merging.
