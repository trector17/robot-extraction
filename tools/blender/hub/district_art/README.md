# Hub fixtures

Use the rendering branch's `tools/blender/districts/build.py` and `audit.py` with the adjacent `catalog.py`. The [hub placement guide](../../../../docs/hub-district-art.md) describes the live modules and camera marks. The catalogue builds 30 of the 51 district GLBs, three independent meshes for each of ten new assets. Pilot Bay also uses the existing characters, pod, charging station and relay bench.

| Asset | Location | Clip | Loop |
| --- | --- | --- | --- |
| `station_clock` | Scrapline Plaza | `Clockwork` | 60 s |
| `parts_case` | Your Base | Fixed to the wall | — |
| `bridge_hoist` | Hangar | `Hoist_Travel` | 10 s |
| `speaker_stack` | Ring Road, The Ring | `Sound_Check` | 4 s |
| `ring_emblem` | The Ring | `Main_Event` | 5 s |
| `skewer_stand` | Neon Strip, Ring Road | `Grill_Service` | 6 s |
| `casino_portal` | Lucky Bolt | `Lucky_Bolt` | 10 s |
| `food_truck` | Market Street | `Food_Service` | 6 s |
| `vendor_rack` | Quartermaster, Vendor Row | Shelf display | — |
| `arcade_cabinet` | Arcade | `Insert_Coin` | 15 s |

## Mounting and contact points

The source axes are Blender X, depth, height. These notes give **Godot** coordinates in metres. The service side is +Z. The bridge trolley is mounted from above, the hook reaches down 3.568 m and the drum rotates with the two reeved cables. The emblem, arch and tool case bolt to walls, with depth measured from their rear face. The clock's two faces share the original lamp pole and its seconds hand ticks through a minute. Its fixed hour and minute hands do not indicate raid time.

The cook stands at (0, 0, −0.15). The active skewer grips are at (±0.26, 1.151, 0.31) before their lift. During a turn the grip rises by 0.095 m and travels 0.05 m towards the cook. The lift uses the fourth power of the positive half of a three-second sine, alternating sides. Keep the chef and counter phase offset identical.

The joystick ball is at (−0.19, 1.306, 0.293) and the centre red button at (0.176, 1.222, 0.293) in the rest mesh. The game poses both arms over these targets. The new cabinet goes on the decorative row so live game screens, token slots, prizes and controls remain available.

The lights printed on these props are small emissive surfaces. They do not create shadow-casting game lights. Use the review viewer's V key to isolate the optional local lights and Space to inspect the original surroundings.
