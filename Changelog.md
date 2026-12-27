### v0.5.0
- Add quickmarks feature (check readme)
- Turn off sonar for dead creatures
- Report number of empty inventory slots in Report Time command (T)
- Make script error screen accessible (covers various error popups)
- Ping action button target when it changes (enabled by default)
- Add Ewecus to hostiles

### v0.4.0
- Add world map scanner (check readme for details)
- Fix pressing Esc on bookmarks manager opening pause menu
- Modulate pitch for scanner ping based on vertical position
- Change sound for scanner ping and error
- Play scanner ping for distance command (I)
- Pan the game's sounds for health up/down, hunger up/down, and sanity up/down as well as speak the stat percentage when it changes due to a non-periodic event, such as eating food, using healing item, getting hit by an attack, etc.
- Report periodic stat changes at configured percentage interval (By default enabled with interval of 10%)
- Add sonar for hostiles
- Rework how the game's inventory number keys work

### v0.3.0
- Announce container name when moving inventory cursor
- Alert about more hostile creatures: tallbirds, guard pigs, and many more
- Play bonk sound when player character is stuck while moving

### v0.2.1
- Report thermal stone temperature when in innventory as well
- Fix endless speech loops when error occurs during speech stack processing
- Reduce distance at which talker lines are spoken from 50 metres to 30 which corresponds to how much a sighted player can see

### v0.2.0
- Add "Use item on scanner cursor" action (Ctrl + I)
- Add minerals scanner category
- Fix shadow hand and cave light not appearing in scanner
- Restore the game's original pause sound mixing 
- Announce when given item in more situations
- Add Pig King to creatures scanner category
- Report time action (T) reports moon phase when visible
- Don't report time when not available for sighted players, such as inside a cave
- Scanner filters out objects in darkness
- Scanner filters out hidden entities, namely fireflies during the day, as well as tentacles and depth worms while underground
- Add lights scanner category
- Clear scanner  cursor when it goes into the inventory or a container
- Set scanner range to 30 after investigating max visible distance for sighted players
- Clean up menu focus announcements
- Make DLC selection in new game screen accessible
- Make settings screen accessible
- Make death screen accessible
- Speak character and DLC indicator for save slots in load game screen
- Fix not all available menu navigation directions being reported
- Make morgue screen accessible
- Make mods screen accessible
- Make credits screen accessible
- Make World Customization in New Game screen accessible
- Make end game dialog accessible

### v0.1.0
- First version published for alpha testing