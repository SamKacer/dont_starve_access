# Don't Starve Access User Manual

## Early Alpha
Currently, the mod is an early prototype. The core game should be fully playable, however late game content has not been playtested. Game controls are provisional and subject to change. Care is taken to not corrupt save files between mod upgrades, but cannot be guaranteed, so do not get too attached while playtesting the mod.

Currently, only the base game has been playtestedc. DLC and multiplayer support is absolutely on the roadmap, however, for now, only the base game is supported.

## Game Controls

The mod combines the game's keyboard and controller controls. The latter are designed to work without a mouse so work well with a mouseless setup.

The mod defines its own set of default game control bindings that are applied when the mod is loaded for the first time. It is recommended to stick to these as they have been playtested for compatibility. If you wish to customize them, caution is advised, as the game doesn't seem to work well with all possible key bindings. Actions added by the mod (e.g. scanner keys) are currently not configurable.

### Menu Navigation

| Action | Default Key|
| ------ | ------|
| Menu Move Up | Up Arrow|
| Menu Move Down | Down Arrow|
| Menu Move Right | Right Arrow|
| Menu Move Left | Left Arrow|
| Accept | Enter|
| Cancel | Esc |
| Scroll Down | Page Down |
| Scroll Up | Page Up |
| Spinner Next Value | ] |
| Spinner Previous Value | [ |

Navigating menus follows the game's own keyboard menu  navigation. Some menus are oriented horizontally (left to right) and some vertically (top to bottom). To help you navigate, available directions from the current menu item are spoken after its name.

### Basic Controls

| Action | Default Key |
| --- | --- |
| Move Up | W |
| Move Down | S |
| Move Left | A |
| Move Right | Down D |
| Main Action | Spacebar |
| Alternative Action | Backspace |
| Attack | F |
| Open/Close Pause Menu | Esc |

The game is top down and the camera is locked to face north. It uses WASD for movement. So W moves the character north, S south, A west, and D east. The camera follows the player character as they move.

The main action and alternative action buttons interact with a nearby interactible object if there is one. The target is picked by the game automatically based on proximmity, the way the character is facing, and priority rules. Whenever the action target changes, the name of the target is spoken along with what the main and alternative actions are, if available. Typical main actions include picking up objects off of the ground, picking grass, saplings, berry bushes, and chopping a tree or mining a boulder. Typical alternative actions are digging up a tree stump with a shovel, igniting something with a torch, and cooking with a crockpot.

The attack target is also based on proximity and is seperate from the action target. This one isn't spoken out when it changes.

### Checking Player and Game Status

| Action | Default Key |
| --- | -- |
| Speak Health | H |
| Speak Sanity | J |
| Speak Hunger | K |
| Speak Time | T |

**Note**: For the thre core stats (health, sanity, and hunger), the higher the number, the better. So a higher hunger number means you are fuller and a lower number means you are hungrier.

### Inventory

| Action | Default Key |
| ----- | --- |
| Move Inventory Cursor Left | Left Arrow |
| Move Inventory Cursor Right | Right Arrow |
| Move Inventory Cursor Up | Up Arrow |
| Move Inventory Cursor Down | Down Arrow |
| Use Item Self | E |
| Use Item Scene | Q |
| Drop Item | Delete |
| Inspect Item | Ctrl + Up Arrow |
| Pick up/Put down Item | Enter |
| Expand/Collapse Inventory | V |

The inventory cursor represents the currently selected inventory item. This determines which item a given action operates on. Moving the cursor left and right typically moves it within the same container and up/down is typically used for moving the cursor between containers, although some have a grid layout like the 3 x 3 storage chest. When you start a new game, until you have a container, you won't have anything to move up/down to and all your items will be left to right.

The "Item Use Self" action (E) typically uses the currently selected item on the character, for example equipping/unequipping and eating, but it also includes things such as planting a pinecone or murdering a caught rabbit. When an item slot is spoken, its Use Self action is spoken if it has one, i.e. equip/eat/murder/etc.

The "Use Item Scene" (Q) uses the currently selected item on something in the world. This is the same target as for the main and alt actions, so if there is an item use scene available, it is spoken. This is used for things such as adding fuel to a fire, cooking, and other interactions with structures.

The inspect action (Ctrl + Up Arrow) will have your character speak something about the currently selected item. Like all talking, it only works while the game is unpaused.

Drop (Delete) is more or less self-explanatory.

Expanding/Collapsing the inventory (V) has no effect on inventory cursor navigation. Its main effect is visual, however it does pause the game in single player, so can be utilized to go through your inventory in peace. All of the item use actions don't work while the game is paused except for dropping, so you will have to collapse the inventory back down before using the selected item on yourself, the scene, or to examine it.

You can rearrange items by picking up the currently selected item with Enter, moving the inventory cursor to another selected slot, and dropping it  by pressing Enter again. If there is an item already in the destination slot, then the two items are swapped. If it is a stackable item and it is dropped onto an item of the same type, the stacks are combined.

### Inventory Quick Keys

If you want a specific type of item in your inventory, you can navigate faster using the inventory quick keys, by default bound to the number row (1-0).

| Number | Action |
| -- | ----- |
| 1 | Select next edible |
| 2 | Select next murderable* |
| 3 | Select next burnable |
| 4 | Equip next light source** |
| 5 | Select next sleeping bag |
| 6 | Select next misc. equipable*** |
| 7 | Select next melee weapon |
| 8 | Select next armor |
| 9 | Select next tool |
| 0 | Select next ranged weapon |

*Murderable are any creatures that you trapped, like rabbits.

**Light source is equipped instead of just selected so you can get out of the dark ASAP.

***Misc. equipable here means any equipable item that isn't covered by the other quick keys, i.e. tools, weapons, armor, light sources, and generally covers clothes.

*Note*: originally, in the game the number row is for quickly using an item in the corresponding inventory slot. However, with equipping, unequipping, stacks merging, and so on, it is never predictable what is in a given inventory slot, so this is generally much more useful.

### Crafting

| Action | Default Key |
| --- | -- |
| Open/Close Crafting | C |
| Next Recipe | D |
| Previous Recipe | A |
| Next Recipe Category | S |
| Previous Recipe Category | W |
| Craft | Enter |

Unlike the inventory, crafting has to be open to use it. It uses the movement keys (WASD) to move between recipes. Think of the crafting menu as a 2D grid where Up/Down moves between different categories like tools, light, survival, etc. and left/right moves between recipes in a category.

Pressing Enter will craft the selected recipe if you meet all the prerequisites. If you can't craft it, the crafting menu is just closed (that's how it works in the game, I didn't design that). Items like a torch or an axe are placed in your inventory and potentially autoequipped if  the corresponding equipment slot is empty. However, structures usually need to be placed as part of crafting (see placement section).

**Note**: The mod pauses the game while crafting is open so you can browse recipes stress-free.

### Scanner

| Action | Default Key |
| --- | -- |
| Next Scanner Item | U |
| Previous Scanner Item | Shift + U |
| Next Scanner Category | Ctrl + U |
| Previous Scanner Category | Shift + Ctrl + U |
| Speak current scanner Cursor | I |
| Interact with Scanner Cursor (Main Action) | O |
| Walk to Scanner Cursor | Shift + O |
| Examine Scanner Cursor | Ctrl + O |
| Interact with  Scanner Cursor (Alt Action) | Ctrl + Shift + O |
| Use Item on Scanner Cursor | Ctrl + I |

For checking what is around you and  precise interaction with specific objects.

Examining (Ctrl + O) will have your character speak something about the object. As with any character speech it only works while the game is unpaused.

Distance and direction to the scanner cursor is reported. Typically this is from the player, but during placement mode, it is from the placement cursor.

There are also various categories that have dedicated hotkeys. The corresponding hotkey will directly cycle through the corresponding scanner category, no matter which one is selected for cycling with the main scanner hotkey (U). Holding shift cycles backwards.

| Category | Key |
| --- | -- |
| Pickable | P |
| Creatures | N |
| Structures | ; |
|Bookmarks | B |
| Unexplored | L |

### World Map Scanner

The game also has a world map. More of it becomes revealed as you explore the world. While you have it open, the scanner can be used to review the objects that appear as icons on the map. Map icons transmit less information than seeing the object on screen, so the scanner also gives less information. Not all game objects have map icons, so not all appear in the scanner while the world map is open.

You can also move your point of reference to the currently selected scanner object (End) and reset it back to the player (Home). Doing so calculates distances from the reference point and sorts scanner objects accordingly.

| Action | Default Key |
| --- | -- |
| Open/Close World Map | Tab |
| Next Scanner Item | U |
| Previous Scanner Item | Shift + U |
| Next Scanner Category | Ctrl + U |
| Previous Scanner Category | Shift + Ctrl + U |
| Speak current scanner Cursor | I |
| Reset reference point | Home |
| Set reference point to current scanner cursor | End |

The world map scanner has a different set of categories from the normal scanner. It shares some, lacks others, and has some additional ones. As such, it also has different category hotkeys:

| Category | Key |
| --- | -- |
| Structures | ; |
|Bookmarks | B |
| Unexplored | L |

### Quickmarks

You can save the location of your current scanner cursr as a quickmark for easy reference. You have 4 slots that are mapped to F9-12. Pressing Ctrl + a quickmark key saves the current scanner cursr to that slot. Pressing a quickmark key on its own selects that quickmark with the scanner.

*Note*: A quickmark is not the same as the scanner cursor item that it was created from. It is a special bookmark (see below) created at the location of the scanner cursor. For example, say you set a quickmark for a sapling. When you select that quickmark, you can't use the scanner interact key (O) to pick that sapling. Same as other bookmarks, quickmarks  only support the walk to action (Shift + O).

Common use cases include saving the location of your base. Say you save it to quickmark 1 (F9), you can press F9 and Shift + O to walk to your base from anywhere in the world. Another use is saving a far away location you want to go, e.g. bookmark or unexplored area, then as you walk there you can freely use the scanner to check what is around you and quickly reselect your destination with the quickmark. Finally, quickmarks are very useful for walking to something far away on the world map. Let's say you use the world map to check the nearest gold bearing boulder, you can save its location to a quickmark, close the world map, and issue a walk to command (Shift + O).

### Placement
Certain crafting recipes, like campfire or deployable inventory items like pinecone require the player to select placement. You are alerted to when placement mode is entered/exitted. In placement mode, there is a placement cursor that moves independently of the player character.

The position of the cursor at the start of a fresh placement session starts at the player's current position. Moving the player does not automatically move the placement cursor. Walking too far away from the placement cursor will autocancel placement mode.

If you are placing from a stack of placeable items, such as walls, fences, and pinecones, the placement session does not automatically end when you confirm the placement. Instead it will continue so you can place more of the same item while you have more in your inventory. The position of the placement cursor is not reset in the same placement session so you can easily place walls in a line for example.

| Action | Default Key |
| --- | -- |
| Move Placement Cursor | Arrow Keys |
| Confirm | Spacebar |
| Cancel | Backspace |
| Snap placement cursor to player's current position | Home |
| Snap placement Cursor to Scanner Cursor | End |

Every  press of a movement key moves the cursor by 1 metre. Unless you are placing something like turf, which snaps to the centre of the closest tile. Tiles are 4 x 4 metres. In that case every key press moves the cursor by 4 metres (1 tile). However, such items are rare and the vast majority move at 1 metre increments.

**Note**: Inventory movement keys are used for placement cursor movement, the main action key is used to confirm, and the alt action to cancel, so such actions are unavailable during placement mode.

## Bookmarks

To save notable locations for later, such as your base, a bunch of boulders you want to mine later, or a danger to avoid, you can create bookmarks. Press Ctrl + B in the game to open the bookmarks manager.

It should be very self explanatory. There are two columns. One is a vertical list of all your bookmarks. The right column is a vertical list of actions.

- New: Create a new bookmark at your current location. A naming dialog will pop up. Just type in the desired name and hit enter or hit Esc to cancel
- Rename: Rename currently selected bookmark using the same editable dialog as for creating new bookmarks
- Delete: Delete currently selected bookmark
- Close: Close bookmarks manager window

Your bookmarks appear in their own scanner category. Understandably, you can't interact with them like game objects, but you can still issue the walk to command (Shift + O) or snap the placement cursor to them (End).

## Configuration

You can configure the mod via the mods screen. Open it via the main menu and select Don't Starve Access. Then open "configure mod". you can change the values of the option spinners with [ and ] by default.

