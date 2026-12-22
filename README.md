# Photo Mode

A photo mode for HELLDIVERS (2015), for the [Obsidian](https://github.com/Alomare/ObsidianLauncher) mod manager.

Photo Mode stops the mission, clears the HUD and hands you the camera. A control panel sets the lens, depth of field, filters, fog, time of day and sun, places up to 8 lights, poses the Helldiver part by part and changes the Helldiver's equipment. A solid backdrop hides the level behind one flat color (green, blue, magenta, white, grey or black), for pictures to cut out. Pictures are saved to `Pictures\Helldivers`.

## How to use

Press **F7**, or pick **PHOTO MODE** in the pause menu, during a mission or on the ship. Press Esc or F7 to leave: Photo Mode asks first, then everything goes back as it was. The question can be turned off on the Settings tab.

| Key | What it does |
|---|---|
| W A S D, Q E | Move the camera |
| Right mouse button | Look around |
| Mouse wheel | Field of view, distance or zoom |
| Shift, Alt | Faster, slower |
| Left mouse button, twice | Focus on the point under the cursor |
| P | Take a picture |
| H | Hide or show the panel |
| U | Undo the last change to a pose |

P, H, U and F7 can be changed in the Keys tab of Photo Mode in Obsidian.

## Posing

The Pose tab works with nobody else in the lobby. It shows handles on the Helldiver:

- Drag a handle to move that part. Hands and feet pull the arm or leg along, the chest and head lean, and the hips move the body while the feet stay in place. The handle on the ground moves the whole Helldiver.
- Click a handle to pick the part. Drag one of the three rings to turn the part, or use the sliders in the panel.
- While dragging, the wheel pushes the part away or pulls it closer, and Alt moves it slower.
- Set Handles to Cape to shape the cape. Let the cape hang drops the cape the way it would fall in the pose.
- Pick a hand to get a shape and a slider for each finger. In a close view every finger has a handle: drag the handle to bend the finger or turn the finger to a side.
- Mirroring, undo and saved poses are on the same tab. A game animation can be the start of a pose.

Click a bot or an enemy in the picture to pose that one. Enemies have a handle on every joint: drag the end of a limb to pull the limb along, or the body to move the enemy. Click the player to go back.

A saved pose can be written to the photo folder as a Lua file, to share or to use in a mod. `src/pose.lua` describes the format.

## Equipment

The Helldiver tab shows any helmet, armor, cape and weapon from the game or from installed mods, owned or not. These changes are only on this screen: other players do not see them, nothing is saved, and the Helldiver's equipment returns when Photo Mode closes. Weapons can be changed in missions only.

## Known issues

- With other players in the lobby, the game keeps running: pausing one game would split it from the others.
- In exclusive fullscreen, pictures can come out black. Use borderless or windowed mode.
- Photo Mode does not open while Third Person Camera is installed.
- With the Fix skies option on, the solid backdrop works in missions. Smoke and fire from the level, and tracers still in the air, stay in front of it.
- Grey turns lighter or darker with the planet. The other backdrop colors are pure (green is 0, 255, 0).

## Credits

The sky fix follows the one found by the Third Person Camera mod.
