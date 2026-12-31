<!-- 指南網址：https://steamcommunity.com/sharedfiles/filedetails/?id=3819479336 -->
<!-- Steam guide source (English): the full reference for this mod; the Workshop description only summarizes. Format and sync: pz-family-docs/release.md「完整說明：Steam 指南」 -->
<!-- 標題：📖 Safehouse Mod Guide: Deeds, Claiming, Sharing, Paid Slots & Server Setup -->
<!-- 摘要：Illustrated guide to the Minidoracat Safehouse mod: getting deeds, marking your safehouse area, fixing failed checks, sharing and permissions, the manager window, ground outlines, respawn points and the indoor check, item search and remote take, paid slots, idle release and insurance, plus required server settings, the admin panel, sandbox options, taking over existing safehouses and what to know before removing the mod. -->
=== 🚀 Quick start
[b]繁體中文版：[/b][url=https://steamcommunity.com/sharedfiles/filedetails/?id=3819479307]Safehouse MOD 完整說明[/url]

The mod on Steam Workshop:
https://steamcommunity.com/sharedfiles/filedetails/?id=3819478078
{{img:claim.gif}}
[i]Mark an area on the ground, create it, and it's your safehouse.[/i]
A safehouse system for dedicated multiplayer servers: use a deed to mark your own safehouse area, then share it with friends or your faction, one permission at a time. Roads can't be claimed and are marked red; resource sites are only checked with MiniMap installed.
[olist]
[*] [b]Get a deed[/b]: craft one; the server may also sell deeds in the shop, let them drop as loot, or allow free claims without a deed.
[*] [b]Start[/b]: right-click a deed in your inventory → "Use deed", or open [b]Safehouse Manager[/b] and press "Create safehouse".
[*] [b]Mark the area[/b]: drag with the mouse, or walk to two corners.
[*] [b]Check and create[/b]: stand inside the area and press "Done", adjust as the checks tell you, and press "Create" once everything passes.
[*] [b]Share[/b]: on "Members & sharing" in the manager window, share it with friends or your faction.
[/olist]
[h3]Requirements[/h3]
[list]
[*] [b]Required[/b]: [url=https://steamcommunity.com/sharedfiles/filedetails/?id=3789836701]Minidoracat UI Library[/url]
[*] [b]Optional[/b]: [url=https://steamcommunity.com/sharedfiles/filedetails/?id=3763913359]Minidoracat MiniMap[/url], to keep claims off resource sites.
[*] [b]Optional[/b]: [url=https://steamcommunity.com/sharedfiles/filedetails/?id=3801482125]Minidoracat Economy[/url], to buy or rent extra safehouse slots.
[/list]
[h3]Where it works[/h3]
[list]
[*] [b]Dedicated multiplayer servers only[/b]: single player loads the mod but can't create or manage safehouses; you'll see "Safehouse management only works on a dedicated server." Co-op games you host yourself aren't supported.
[*] [b]Split-screen[/b]: players 2–4 can't create safehouses.
[*] [b]Server admins[/b]: change a few vanilla safehouse settings first; see "Server settings".
[*] [b]Adding mid-save[/b]: the first time you add this mod, eligible safehouses already in the save (vanilla or Better Safehouse) are taken over at server start; see "Taking over existing safehouses".
[*] [b]Protection[/b]: uses vanilla safehouses, so non-members can't enter, take items or drive in (see "Vehicles can't drive in"); by default zombies still spawn inside as in vanilla (see "Known limitations").
[/list]
=== 🧰 Deeds
{{img:02-deed-tooltip-en.jpg}}
[h3]Eight tiers[/h3]
Admins choose how many tiers are enabled (3 by default, up to 8) and can change every tier's size. Defaults:
[table]
[tr][th]Deed[/th][th]Max area[/th][th]Same as[/th][th]Outline limit[/th][/tr]
[tr][td]Tier 1[/td][td]576 tiles[/td][td]24 x 24[/td][td]48[/td][/tr]
[tr][td]Tier 2[/td][td]1,024 tiles[/td][td]32 x 32[/td][td]64[/td][/tr]
[tr][td]Tier 3[/td][td]1,600 tiles[/td][td]40 x 40[/td][td]80[/td][/tr]
[tr][td]Tier 4[/td][td]2,304 tiles[/td][td]48 x 48[/td][td]96[/td][/tr]
[tr][td]Tier 5[/td][td]3,136 tiles[/td][td]56 x 56[/td][td]96[/td][/tr]
[tr][td]Tier 6[/td][td]4,096 tiles[/td][td]64 x 64[/td][td]96[/td][/tr]
[tr][td]Tier 7[/td][td]6,400 tiles[/td][td]80 x 80[/td][td]96[/td][/tr]
[tr][td]Tier 8[/td][td]9,216 tiles[/td][td]96 x 96[/td][td]96[/td][/tr]
[/table]
[list]
[*] [b]Area limit[/b]: the total tiles can't go over the max area; for the shape rules, see "Marking the area".
[*] [b]Outline limit[/b]: the rectangle around the whole safehouse can't be wider or longer than this; by default it's twice the side of a square of the same area, up to 96, and admins can raise it to 150. With Avoid roads on, outlines over 96 tiles need players to stand in the middle of the area to create them, and players on low screen resolutions may not manage at all; over 144, even 1920×1080 or larger may fail. Each tile added to Road margin lowers both numbers by 2.
[*] [b]How big is tier 1[/b]: about one house with its yard.
[*] [b]Large areas[/b]: town roads cut the land into small plots, so tier 3 and up mostly fit in the countryside.
[*] [b]How many you can have[/b]: counted separately for each tier; see "Paid slots".
[*] [b]Hover a deed[/b]: see that tier's size limits on this server, and whether it's enabled.
[/list]
[h3]Getting deeds[/h3]
[list]
[*] [b]Crafting[/b]: each tier can be Disabled, Easy, Standard or Strict; by default only tier 1 is craftable, on Standard. The crafting list shows only the enabled difficulty.
[*] [b]Tier 1 Standard materials[/b]: 4 Sheets of Paper, an ID Card, any town map and a Money Bundle, plus a pen or pencil and a Clipboard (these two aren't used up).
[*] [b]From an admin[/b]: with the vanilla /additem command.
[*] [b]Shop[/b]: with Economy on the server, admins can list deeds in the shop.
[*] [b]Loot[/b] (off by default): once admins turn on "Deeds drop as loot", deeds can appear when an office desk, filing cabinet or safe generates its items for the first time, using each tier's chance.
[/list]
Default chances once "Deeds drop as loot" is on:
[table]
[tr][th]Deed[/th][th]Chance[/th][/tr]
[tr][td]Tier 1[/td][td]1%[/td][/tr]
[tr][td]Tier 2[/td][td]0.3%[/td][/tr]
[tr][td]Tier 3[/td][td]0.1%[/td][/tr]
[tr][td]Tier 4[/td][td]0.03%[/td][/tr]
[tr][td]Tier 5[/td][td]0.01%[/td][/tr]
[tr][td]Tier 6[/td][td]0.005%[/td][/tr]
[tr][td]Tier 7[/td][td]0.002%[/td][/tr]
[tr][td]Tier 8[/td][td]0.001%[/td][/tr]
[/table]
[h3]Free mode[/h3]
[list]
[*] [b]No deed[/b]: when the server sets "Creation mode" to "Free", you can create a safehouse without a deed.
[*] [b]Size[/b]: up to 576 tiles (24 x 24) with a 48-tile outline by default.
[*] [b]Deeds in your inventory[/b]: can't be used to create in free mode.
[*] [b]Slots[/b]: counted as tier 1.
[/list]
[h3]When an admin removes a tier[/h3]
[list]
[*] [b]Deeds you hold[/b]: they stay, but can't be used, don't drop and can't be crafted; they work again once the tier is added back.
[*] [b]Existing safehouses[/b]: stay protected.
[/list]
=== 🧰 Marking the area
{{img:03-select-en.jpg}}
[h3]Opening the create panel[/h3]
[list]
[*] [b]With a deed[/b]: right-click it in your inventory → "Use deed".
[*] [b]From the manager window[/b]: press "Create safehouse".
[/list]
[h3]Three ways to mark[/h3]
[list]
[*] [b]Drag[/b]: hold the left mouse button and drag on the ground to mark a piece; release to add it. A click marks one tile.
[*] [b]Walk to two corners[/b]: stand on one corner and press "Set first corner", walk to the opposite corner, then press "Add this piece" or "Cut this piece".
[*] [b]Controller[/b]: move tile by tile with the D-pad, press "Set first corner", move to the opposite corner, then press "Add this piece" or "Cut this piece"; LB / RB switch buttons.
[/list]
[h3]Building a shape[/h3]
[list]
[*] [b]Add and Cut[/b]: switch with "Add" and "Cut", then mark a piece to add it to the area or cut it out.
[*] [b]Pieces[/b]: up to 4 per safehouse by default (admins can set 1–8), for L, U and other shapes.
[*] [b]One piece[/b]: each part must share an edge with another part; touching corners doesn't count.
[*] [b]No holes[/b]: the area can't enclose an unmarked hole.
[*] [b]Too complex[/b]: fill in the notches, or move the cut-outs to the corners.
[*] [b]"Undo" and "Clear"[/b]: step back or start over anytime.
[/list]
[h3]Watch for these while marking[/h3]
[list]
[*] [b]Red[/b]: a value over its limit is marked red; breaking the shape rules turns the text and the ground area red.
[*] [b]Unselected tiles aren't protected[/b]: only the lit-up tiles are; when tiles inside the outline aren't selected, the panel says how many.
[/list]
[h3]Finishing and creating[/h3]
[olist]
[*] Stand inside the area and press "Done"; the server runs its checks (see "Failed checks"). If you pressed it from outside, walk into the area and press "Check again".
[*] Failed items say why and how to fix them; "Edit area" takes you back to editing with your area kept.
[*] Once everything passes, the same page lets you enter a name (leave blank to use your username) and shows which deed will be used; press "Create" to send it.
[*] You also have to be inside the area when you press "Create"; the server checks again. "Cancel" or Esc takes you straight back to the start.
[/olist]
[h3]Distance to other safehouses[/h3]
[list]
[*] [b]Your own may touch[/b]: safehouses of the same owner only can't overlap.
[*] [b]Your faction may touch by default[/b]: safehouses whose owner is in your faction can touch (not overlap) by default; admins can set a separate gap.
[*] [b]Others need a gap[/b]: at least 2 tiles by default, per the server's setting.
[/list]
=== 🧰 Failed checks
{{img:road.gif}}
[i]The area covers a road, so the check marks those tiles red on the ground.[/i]
The server re-checks every rule when you send the area. Failed items say why and how to fix them; press "Show" to see the ones that passed.
[list]
[*] [b]What's checked[/b]: Character, Your position, Deed, Size, Distance and overlap, Slots, Name, Other players, No-build zones (only when the server has some), Spawn points, Roads, Resource points.
[*] [b]Also marked red[/b]: resource buildings, no-build zones, the protected zone around a new-character spawn point and other safehouses.
[*] [b]After fixing[/b]: press "Edit area" to adjust, or "Check again".
[*] [b]No slot left[/b]: while the tier can still be bought or rented, the panel shows "Get a slot", which opens the slots window with that tier selected.
[/list]
[h3]Common messages[/h3]
[table]
[tr][th]Message[/th][th]What to do[/th][/tr]
[tr][td]You need to stand inside the area.[/td][td]Walk into the marked area and press "Check again".[/td][/tr]
[tr][td]No usable deed was found in your inventory.[/td][td]Keep the deed in your inventory and try again.[/td][/tr]
[tr][td]This deed tier is turned off on this server.[/td][td]Use a deed of an enabled tier.[/td][/tr]
[tr][td]The area is larger than this deed allows.[/td][td]Shrink the area to within the size limit.[/td][/tr]
[tr][td]The shape of the area breaks the rules.[/td][td]Press Edit area and adjust it.[/td][/tr]
[tr][td]The area overlaps another safehouse.[/td][td]Move the area away or make it smaller.[/td][/tr]
[tr][td]The area is too close to another player's safehouse: it needs at least an N-tile gap.[/td][td]Move the area farther away or make it smaller.[/td][/tr]
[tr][td]Another player is standing inside the area.[/td][td]Wait until they leave, then try again.[/td][/tr]
[tr][td]The area covers a road that safehouses can't include.[/td][td]Move the area off the road or make it smaller.[/td][/tr]
[tr][td]The area covers a resource site.[/td][td]Move the area off the resource site or make it smaller.[/td][/tr]
[tr][td]The area covers the protected zone around a new-character spawn point.[/td][td]Move the area off the red part or make it smaller.[/td][/tr]
[tr][td]When giving up the spawn area, the new area must stay inside the current one.[/td][td]Pull back the parts outside the current area.[/td][/tr]
[tr][td]The area covers the no-build zone "name" set by an admin.[/td][td]Move the area out of the no-build zone or make it smaller.[/td][/tr]
[tr][td]Part of the area is too far from you, and the server hasn't loaded the map there.[/td][td]Walk inside the area near its middle, wait a moment, then press "Check again". With an outline over 96 tiles, it may fail even from the middle (more likely on lower screen resolutions and bigger outlines): shrink the outline to 96 or less, or split it into two adjoining safehouses.[/td][/tr]
[tr][td]Resource site data is still loading.[/td][td]Try again in a moment.[/td][/tr]
[tr][td]You have no slots left for this tier.[/td][td]Get a slot for this tier, or abandon a safehouse you no longer need.[/td][/tr]
[tr][td]You've reached the per-player limit for this tier.[/td][td]Use a deed of another tier, or abandon a safehouse of this tier.[/td][/tr]
[tr][td]You haven't survived long enough on this server to claim a safehouse.[/td][td]Survive a while longer and try again.[/td][/tr]
[tr][td]This name can't be used.[/td][td]Use 1 to 40 characters.[/td][/tr]
[tr][td]This exact position clashes with another safehouse's internal ID.[/td][td]Move the area by one tile and try again.[/td][/tr]
[tr][td]Safehouse changes are paused because the server setup is incomplete.[/td][td]Ask an admin to check the Status tab of the safehouse admin panel: if "Fix server settings" is there, press it and confirm; if not, fix the settings or files it lists. If old safehouses are waiting to be taken over, restart the server afterwards.[/td][/tr]
[tr][td]The server has reached its safehouse limit.[/td][td]Tell an admin.[/td][/tr]
[tr][td]The server-wide safehouse member list is full.[/td][td]Tell an admin.[/td][/tr]
[/table]
=== 🧰 Roads and resource sites
[h3]Roads[/h3]
[list]
[*] [b]Tile by tile[/b]: the server looks at the ground of every tile; the area can't include roads.
[*] [b]Roads by default[/b]: main roads, and streets and parking lots.
[*] [b]Not roads by default[/b]: gravel, sidewalks and plazas; admins can add them to "Ground that counts as road".
[*] [b]Margin[/b]: no road within 1 tile outside the area either (adjustable).
[*] [b]Your driveway[/b]: within a few tiles of a home and its detached garage or shed, only main roads and parking lots count, so your own driveway usually fits; go by the tiles marked red on the ground.
[*] [b]Inside buildings[/b]: floors inside the rooms of the map's own buildings never count as road (some houses have road asphalt in the garage); rooms that players wall in themselves are still judged by their ground.
[*] [b]Changed road surfaces[/b]: road surfaces changed with vanilla building, pouring dirt or shoveling are judged by the original surface the server recorded, and the server remembers it across crashes and restarts; gravel you pour on grass yourself is not road. For surfaces changed before this update, see "Known limitations".
[*] [b]Road surfaces laid with Build Anything[/b]: street, parking lot or main road asphalt laid with Minidoracat Build Anything still counts as road, even where you laid it yourself in the wild, because the safehouse goes by the floor that is there now. The exceptions above for homes and for rooms in the map's own buildings still apply. Three ways to claim the area:
[list]
[*] Use Build Anything to replace the tiles marked red with a floor that isn't a road surface, such as wood, then claim.
[*] Dismantle them, claim, then lay them again; redrawing or upgrading with a deed later checks for roads again.
[*] Ask an admin to draw a road-exempt zone there.
[/list]
[*] [b]Don't cover these surfaces directly with vanilla building[/b]: if you put a vanilla floor (including floors marked Recipe in Build Anything) or poured dirt straight on top, that tile is recorded as having been road all along and keeps counting even if you change the floor later. Dismantle the surface first.
[*] [b]Parking data[/b]: comes from MiniMap; without it, only main roads block near homes.
[/list]
[h3]Resource sites (needs MiniMap)[/h3]
[list]
[*] [b]Whole buildings[/b]: by default military, police, gun stores, medical, pharmacies, fire stations, gas stations and prisons can't be claimed.
[*] [b]Checked area[/b]: also looks as many tiles beyond the area as the "Gap to other safehouses" setting.
[*] [b]Detection[/b] (admin's choice):
[list]
[*] MiniMap resources (default): matches the resources players see on the minimap.
[*] Room data: a building counts if any room in it belongs to a chosen category; also covers map mods' buildings, stricter.
[/list]
[*] [b]Without MiniMap[/b]: resource sites aren't checked.
[/list]
[h3]New-character spawn points[/h3]
[list]
[*] [b]Off limits[/b]: the house where new characters spawn, within 2 tiles of each of its rooms (admins can set 0–16); for a spawn point outdoors, at least 2 tiles around it. Creating, redrawing and upgrading with a deed are all checked, and the tiles in the way are marked red on the ground.
[*] [b]Where spawn points come from[/b]: the spawn regions the server loads at startup, plus the server setting SpawnPoint (changing it while the server runs takes effect right away). If the server got no spawn point data at startup, this check is paused and blocks nothing, and the admin panel shows a warning.
[*] [b]Safehouses that already cover one[/b]: they aren't shrunk or taken back. The admin panel's Exclusions tab lists them, and admins can teleport there or release them.
[*] [b]What owners do[/b]: the manager window shows a notice. While the redraw time is still running, just use "Redraw" to move clear; after that, a "Give up spawn area" button appears with no time or use limit, and it works for taken-over safehouses too.
[*] [b]Rules for giving it up[/b]: the new area must stay inside the current one. As long as it does, only spawn points are checked, not size, gaps, roads, resource sites or no-build zones; the old safehouse stays until the new area is in place.
[/list]
[h3]Admin zones: no-build and road-exempt[/h3]
Admins can draw two kinds of zones in the admin panel:
[list]
[*] [b]No-build zones[/b]: places where safehouses can't be built, such as dirt roads the road check can't detect. If the area covers any tile of one, you can't create or redraw it there. Only touching the edge is fine, and admins are blocked too.
[*] [b]Road-exempt zones[/b]: roads don't block claims here. Useful for letting players build next to a roadside gas station or parking lot without turning off Avoid roads for the whole server. Only the road check is skipped: resource points, no-build zones, size, distance and overlap are still checked, and where a no-build zone overlaps a road-exempt zone, the no-build zone wins. If only part of the area is inside, roads outside it still block, and the check says so.
[*] [b]Where to see them[/b]: with "Show ranges on the ground" on in Safehouse Manager (on by default), nearby zones of both kinds are drawn on the ground.
[*] [b]Existing safehouses[/b]: a no-build zone added later, or a road-exempt zone deleted later, doesn't remove them; the new zones apply the next time they're redrawn.
[/list]
[h3]This server's rules[/h3]
{{img:05-land-rules-en.jpg}}
[list]
[*] The "Land rules" tab in the manager window lists the gap, road, resource and spawn point rules.
[*] They apply when creating or redrawing; existing areas aren't taken back when the rules change.
[/list]
=== 🧰 Redrawing and abandoning
[h3]Redraw[/h3]
[list]
[*] [b]Time limit[/b]: within 30 minutes after creating (adjustable, 0 = off), press "Redraw" on the manager's Overview.
[*] [b]Count[/b]: up to 5 times per safehouse (adjustable 1–20).
[*] [b]No extra deed[/b]: redrawing doesn't use or refund a deed.
[*] [b]Start from the current shape[/b]: your current safehouse stays until the new area is created; after the checks pass, press "Use new area".
[*] [b]Out of time or redraws[/b]: you can still upgrade with a higher-tier deed and redraw the area at the same time (see "Upgrade with deed"); if it covers a new-character spawn point, you can give that part up (see "New-character spawn points"). Only if neither fits do you need to abandon it and create a new one, and the deed isn't refunded.
[*] [b]Taken-over safehouses[/b]: "Redraw" isn't available, but you can redraw while upgrading; if one covers a spawn point, its owner can give that part up.
[/list]
[h3]Upgrade with deed[/h3]
[list]
[*] [b]When it shows up[/b]: when the server uses deeds and you carry a higher-tier deed that's enabled there, the manager window shows "Upgrade with deed"; it isn't available in free mode.
[*] [b]What carries over[/b]: name and sharing list.
[*] [b]Area[/b]: keep it or redraw it at the same time; if your respawn point ends up outside the new area, set it again.
[*] [b]Only upward[/b]: only to a higher tier, never the same or a lower one; it uses one new deed, and your old deed is not refunded.
[*] [b]Slots[/b]: after upgrading, the safehouse counts against the new tier's slots (free or paid, by the new tier), and the old tier's slot frees up; without a slot in the new tier you can't upgrade.
[*] [b]Not a redraw[/b]: it doesn't count as a redraw and ignores the redraw time limit; taken-over safehouses can be upgraded too.
[*] [b]Keep period[/b]: a safehouse kept after its lease expired can't be upgraded.
[*] [b]Idle-release insurance[/b]: insurance is bought per tier, so insurance for the old tier doesn't move to the new one.
[/list]
[h3]Abandon a safehouse[/h3]
[list]
[*] [b]How[/b]: press "Abandon safehouse..." at the bottom of the manager's Overview, and check it's the right one before confirming.
[*] [b]The deed isn't returned[/b]: if you just drew the wrong area, use "Redraw" while it's still available.
[/list]
=== 🧰 Sharing and permissions
{{img:blocked.gif}}
[i]Someone you haven't shared with stops at the edge and can't come in. Once you share it, the same player walks right in.[/i]
Select a safehouse in the manager window and open "Members & sharing". To add someone new: pick permissions first, then press "Share with player" or "Share with faction".
[table]
[tr][th]Permission[/th][th]Allows[/th][/tr]
[tr][td]Member[/td][td]Entering the safehouse, taking and putting items in containers[/td][/tr]
[tr][td]Use appliances[/td][td]Appliances, including taking water, light bulbs and batteries in lamps, and wiring, switching, refueling and repairing generators[/td][/tr]
[tr][td]Move furniture[/td][td]Moving furniture, including picking up generators[/td][/tr]
[tr][td]Build[/td][td]Building, including dismantling, pouring and shoveling dirt, gravel and sand, and forcing doors and windows open with a crowbar. Disassembling player-built walls, stairs and other structures that can't be picked up needs both Move furniture and Build[/td][/tr]
[tr][td]Farm[/td][td]Farming[/td][/tr]
[tr][td]Remote take[/td][td]When the server allows remote take: standing inside the safehouse, take items from a container elsewhere straight into your inventory[/td][/tr]
[tr][td]Invite[/td][td]Adding players who can't enter yet[/td][/tr]
[tr][td]Manage[/td][td]Changing permissions, stopping shares and inviting, for the owner[/td][/tr]
[/table]
[h3]Invite and Manage[/h3]
[list]
[*] [b]Individual players only[/b]: faction shares go up to Remote take.
[*] [b]Invite[/b]: can only add players who can't enter yet, with regular permissions the inviter also has; can't grant Invite or Manage, or change or remove existing members.
[*] [b]Manage[/b]: can add or remove Invite and regular permissions they also have, and the member's other permissions stay; can't grant Manage, or change themselves or others with Manage.
[*] [b]Owner[/b]: can change every member's permissions.
[*] [b]Changing an existing member[/b]: ask the owner or someone with Manage.
[/list]
[h3]Changing members, several at once[/h3]
{{img:share-en.gif}}
[i]Click a member and change permissions; the top right of the card lists what this adds and removes.[/i]
[list]
[*] [b]One member[/b]: click their row, change the permissions and press "Save changes". Only the permissions you clicked change.
[*] [b]Several members[/b]: tick the box at the start of each row, or Ctrl+click; Shift+click picks a range and Ctrl+A selects everyone; Esc or "Clear selection" clears it. On a controller: D-pad to move, A to tick, B to clear.
[*] [b]Changing them together[/b]: with two or more picked, each permission shows how many have it (for example "Use appliances 2/3"); click it to cycle through give to all, remove from all, no change. "Apply to N players..." first lists who each change applies to and asks you to confirm.
[*] [b]Stopping a share[/b]: pick the players and press "Stop sharing..."; after you confirm, they lose every permission in this safehouse. The faction row's "Stop" also asks first. If the safehouse is also shared with a faction, the confirmation notes that anyone still in that faction keeps the faction's permissions.
[*] [b]Typing someone already on the list[/b]: "Share with player" picks their row instead of replacing their permissions.
[*] [b]Rows you can't change[/b]: if you aren't the owner, yourself and others with Manage can't be ticked; hover the row to see why.
[/list]
[h3]Entering a player name[/h3]
[list]
[*] [b]Suggestions[/b]: online players and people you've shared with, matching any part of the name regardless of case; click one to fill it in.
[*] [b]Offline players[/b]: only appear once you type the full name (case-sensitive); you can't list every player on the server by keyword.
[*] [b]The server must know them[/b]: online, recorded on login since the upgrade or listed in the old server roster, given a personal tier 1 free slot count by an admin, or already an owner or member of some safehouse.
[*] [b]Player limit[/b]: up to 8 individually shared players per safehouse by default (admins can set 0–32); faction shares are counted separately.
[/list]
[h3]Faction sharing[/h3]
[list]
[*] [b]Who[/b]: the faction the owner is in now; the server must allow faction sharing (on by default).
[*] [b]Who can do it[/b]: only the owner can share with the faction or resume it; members with Manage can stop it.
[*] [b]Faction size[/b]: if the faction has more than 64 people, leader included, nobody in it is added.
[*] [b]Auto-pause[/b]: if the faction disbands, its leader changes or the owner leaves it, the faction share pauses and anyone who only had access through the faction is removed.
[*] [b]Resume[/b]: while a faction with the same name exists and the owner is in it, the owner presses "Resume sharing" on "Members & sharing".
[/list]
[h3]If it's shared with you[/h3]
[list]
[*] [b]Where[/b]: "Shared with me" in the manager window.
[*] [b]Leaving[/b]: press "Leave safehouse..."; the owner, or a member who can invite you, has to share it with you again before you can come back. If it's also shared with a faction you're still in, you keep the faction's permissions after leaving.
[*] [b]Missing a permission[/b]: anything you aren't allowed to do is blocked, and a message tells you which permission is missing.
[/list]
{{img:07-denied-en.jpg}}
=== 🧰 Safehouse Manager window
{{img:01-overview-en.jpg}}
[list]
[*] [b]Open it[/b]: the [b]Safehouse Manager[/b] button in the User Panel, or the family toolbar.
[*] [b]What you can do[/b]: "Rename" (1–40 characters), check the status, manage sharing, "Find items", "Set as respawn point", "Redraw", "Upgrade with deed" (see "Upgrade with deed"), "Abandon safehouse...".
[*] [b]Vanilla UI[/b]: the vanilla claim-safehouse right-click option is removed; the vanilla safehouse window opens this manager for this mod's safehouses.
[/list]
[h3]Show ranges on the ground[/h3]
{{img:fill.gif}}
[i]Only the edges are drawn by default; turn on "Fill areas" (off by default) to color the whole area. Cyan is your own safehouse, red is a no-build zone.[/i]
A switch under the list (on by default) marks the safehouses and admin zones near you on the ground:
[table]
[tr][th]Kind[/th][th]Color[/th][th]Who sees it[/th][/tr]
[tr][td]Mine[/td][td]Cyan[/td][td]Always[/td][/tr]
[tr][td]Shared with me[/td][td]Blue[/td][td]Always[/td][/tr]
[tr][td]Faction[/td][td]Orange[/td][td]If the server allows it (on by default)[/td][/tr]
[tr][td]Other players[/td][td]Magenta[/td][td]If the server allows it (off by default)[/td][/tr]
[tr][td]No-build zones[/td][td]Bright red[/td][td]Always[/td][/tr]
[tr][td]Road-exempt zones[/td][td]Dashed white (dashed dark gray on the "darker tiles" below)[/td][td]Always[/td][/tr]
[/table]
[list]
[*] [b]Darker tiles[/b]: near characters, and where a building would hide it, the color looks darker; it isn't a different kind of area.
[*] [b]Overlaps[/b]: where a safehouse and a no-build zone overlap, the safehouse's color is shown.
[*] [b]Per kind[/b]: each of the six kinds can be turned on or off.
[*] [b]Stays on[/b]: after you close the window and next time you play; also switchable on the Mods page in Options.
[*] [b]Display only[/b]: the game already sends every safehouse's area to all players, so a server turning a kind off doesn't keep it secret.
[/list]
[h3]Status[/h3]
[table]
[tr][th]Status[/th][th]Meaning[/th][/tr]
[tr][td]Protected[/td][td]Protected normally.[/td][/tr]
[tr][td]Server setup incomplete[/td][td]Creating and changing safehouses is paused. Ask an admin to check the missing settings in the admin panel.[/td][/tr]
[tr][td]Lease expired (kept)[/td][td]Still protected while kept; others can't enter. Renew this tier's slot to restore it. If not renewed in time, protection ends and it is released. Until you renew, you can't change sharing, find items, set a respawn point, rename or redraw it.[/td][/tr]
[tr][td]Faction share paused[/td][td]Open Members & sharing to see why and resume it.[/td][/tr]
[tr][td]Member sync disrupted[/td][td]The member list was changed through vanilla actions and is being restored. Tell an admin if this keeps happening.[/td][/tr]
[tr][td]Held for review, Repair paused[/td][td]Ask an admin to handle it by number in the admin panel.[/td][/tr]
[/table]
[h3]Safehouse respawn point[/h3]
[list]
[*] [b]Set it[/b]: stand inside this safehouse (owners and members alike) and press "Set as respawn point" on the Overview tab.
[*] [b]Respawning[/b]: after you die, your next character always starts on the tile you stood on, whatever you pick in the spawn menu; if you die during the same session, the spawn location menu is skipped.
[*] [b]Upper floors[/b]: if the server can't confirm that floor is still there at that moment (the area isn't loaded, or the floor was dismantled or burned), you start on the same tile at ground level.
[*] [b]One per player[/b]: setting it in another safehouse replaces it; you can also press "Clear respawn point".
[*] [b]Paused[/b]: while the safehouse is released or kept after its lease expired, or you've been removed as a member, you spawn the vanilla way; it works again once you have access back.
[*] [b]Server must allow it[/b]: with the vanilla server option SafehouseAllowRespawn off, it can't be set and isn't used.
[/list]
=== 🧰 Indoor check
{{img:11-indoor-en.jpg}}
Find out whether a house you built counts as indoors on a multiplayer server (warmth, shelter from the wind, body temperature), and where it falls short when it doesn't.
[list]
[*] [b]Open it[/b]: right-click the floor and choose "Check if this counts as indoors" (checks the tile you clicked), or press "Indoor check" in the Safehouse Manager (checks the tile you stand on).
[*] [b]Result[/b]: counts as indoors, gap in the walls, roof isn't finished, only part of it has a roof, only under a roof, or outdoors.
[*] [b]What counts[/b]: the room must be closed in on all sides (walls, door frames, window frames and fences all count, even with a door in a door frame left open or the glass removed; a house garage door only counts while it's closed; a pillar on a tile stops the west-side wall of that tile from counting), and every tile needs a floor on the level right above. With one roof tile missing, body temperature and wind chill follow the outdoors for the whole room.
[/list]
{{img:indoor.gif}}
[i]A missing wall is marked as a bright red wall, and the mark goes away once you build it.[/i]
[list]
[*] [b]Finding the cause[/b]: it lists the missing wall and roof tiles and how far away they are; when a door sits in the gap, the row says "Open door" (close it, then press "Check again") or "Door that isn't a wall" (a door that never counts as a wall even when closed, such as a gate or a two-story door: add a wall or door frame inside it; with Knox Pass 0.8.0 or later, its two-story doors and gates can also have "Counts as indoors" ticked on the reader), and when the tile has a pillar it says "Wall with a pillar" (remove the pillar), instead of asking you to build a wall. With "Mark the spots on the ground" on, missing roof tiles also turn the floor red.
[*] [b]Automatic wall corner[/b]: the corner piece the game adds where two walls meet can stop a wall you later build on that tile from counting. The server removes these leftover corner pieces (when the wall is built, or when someone runs the indoor check there); pillars you built yourself are never removed.
[*] [b]Outdated door record[/b]: a door is closed, but the game still treats it as a gap (for example, opened by Knox Pass and then closed from the right-click menu). Run the indoor check once and the server fixes it on the spot; the window checks again by itself a second or so later. The other way round, a door opened from the right-click menu that the game still treats as a wall is left as it is, and the room keeps counting as indoors.
[*] [b]The same building[/b]: the other rooms on every floor are listed too; click one to look at it. A flat roof with nothing built on top doesn't count as a floor; a roof that sticks out past the walls, or a porch, shows as "Under the eaves".
[*] [b]Rechecks by itself[/b]: while the window is open, it checks again when walls or floors nearby change; once you close it, nothing is checked in the background.
[*] [b]Limits[/b]: only tiles within 40 tiles of you; up to 12 rooms per building, and for a very large building only the part nearest the checked spot; the map's own buildings count the vanilla way; self-built rooms underground never count as indoors.
[/list]
=== 🧰 Item search
{{img:13-storage-en.jpg}}
Pick a safehouse in the manager window and press "Find items" next to its name to list what is in that safehouse's containers. The button isn't there when the admin turns item search off.
[list]
[*] [b]Where it looks[/b]: furniture containers, bags inside containers (one level deep), items on the floor (for a bag on the floor, only the bag itself) and vehicles parked inside the area; items with the same name share one row.
[*] [b]What isn't listed[/b]: locked containers (code lock, or a padlock you have no key for), and vehicles whose doors or trunk are locked when you don't have the car key; the panel only says how many there are. Containers nobody has opened yet have to be opened before their contents show up.
[*] [b]Finding things[/b]: search by name, filter by category and floor, sort by name, count or distance; click a row to see where it is, on which floor and how many tiles away.
[*] [b]List or grid[/b]: switch right of the search box; your last choice is remembered. In the grid, clicking a tile picks the nearest place for you; when the item is in several places, click a card below to pick another.
[*] [b]Guiding[/b]: pick a place and press "Guide me there" to get an on-screen arrow; on another floor it turns into a stairs icon. When you reach it, the loot window switches to that container. Guiding goes on after you close the panel, for up to 10 minutes, or until you press "Stop guiding".
[*] [b]Walk there[/b]: pick a place and press "Walk there", and your character walks next to the container by itself, taking the stairs and opening closed doors; for vehicles it walks to that storage spot. A locked door, a closed window or no way through stops it: the panel says why, and the arrow stays so you can walk there yourself. Moving or cancelling stops it. No running, and it does not go around zombies.
[*] [b]Taking next to a container[/b]: when you stand next to the container (the same distance at which the loot window lists it), press "Take...", enter how many (up to 50 at a time), and the items move into your inventory one by one with the normal vanilla transfer; moving interrupts it, and what you already took stays with you. This works whenever the server allows item search, without the "Remote take" permission. When you are too far away, the button is greyed out with "Stand next to the container to take items." For a bag inside a container, take the bag out first.
[*] [b]What it can see[/b]: only places your game has loaded (about 50–80 tiles around you, more on bigger screens); for places too far away the panel says how many tiles were not loaded, so walk closer and press "Rescan".
[*] [b]Hotkey[/b]: in the game options' key bindings, the "Safehouse" group lets you bind a key to "Toggle item search" (unbound by default). Press it inside your own safehouse or one shared with you to open that safehouse's item search, and press it again to close it; outside a safehouse, it opens your only safehouse's search if you have one, otherwise the manager window. When you apply options from the main menu, keep this mod ticked in the main menu's mod list, or the game clears this key binding.
[/list]
[h3]Remote take[/h3]
[list]
[*] [b]The server has to allow it[/b]: taking without walking over only works when the admin sets "Item search" to "Remote take"; the default is "Guide only".
[*] [b]Who can[/b]: the owner, and members shared with the "Remote take" permission (a faction share can include it). The sharing page only shows this permission while the server allows remote take.
[*] [b]Where to stand[/b]: anywhere inside any piece of that safehouse; the admin can widen this with "reach outside the safehouse" to a few tiles outside it (default 0). Only where you stand changes: the items still have to be in that safehouse's containers.
[*] [b]How[/b]: pick a place, press "Take...", enter how many (up to 50 at a time), then stand still for the normal transfer time and the items go straight into your inventory; walking away interrupts it and nothing moves. Whatever doesn't fit stays where it was.
[*] [b]Walk over for these[/b]: items in vehicles or worn by mannequins have to be taken in person through the loot window; "Walk there" can take you there.
[/list]
=== 🧰 Vehicles can't drive in
{{img:car-blocked.gif}}
[i]The driver isn't allowed into this safehouse, so the car stops before the edge. Magenta marks other players' safehouses; servers hide it by default, and cars are stopped either way.[/i]
[list]
[*] [b]Who gets stopped[/b]: any vehicle with someone aboard who can't enter that safehouse, counting passengers and anyone in a towed vehicle; a towed trailer can't get in either.
[*] [b]Message[/b]: tells you whether it's you or someone aboard who can't enter.
[*] [b]Parked inside[/b]: people who aren't on the share list can't hook it up to tow it, can't load it onto a trailer, and can't drive it away; a trailer parked inside can't be unloaded either; anyone who gets in is taken out of the vehicle, which stays where it is; if that was the driver, the engine is turned off too. The same goes for your own vehicle if someone claims a safehouse around it: ask the owner to add you to the share list or to drive it out for you. A vehicle that only overlaps the edge, with its middle and its seats still outside, can be driven out.
[*] [b]Still allowed in[/b]: owners, people on the share list and admins. This applies to every safehouse, including ones this mod didn't create.
[/list]
=== 🧰 Paid slots (optional Economy)
[list]
[*] [b]Three numbers per tier[/b]: admins set, for each tier, how many safehouses each player can build for free, how many slots they can buy, and how many they can rent at the same time; a player's maximum for the tier is the three added together.
[*] [b]Free slots[/b]: by default only tier 1 has 1; admins can change the tier 1 number for one player.
[*] [b]Paid slots[/b]: once the free slots are used, each extra safehouse needs a slot of its deed tier, bought outright or rented monthly (30-day periods).
[*] [b]Without Economy[/b]: free slots only; everything else works.
[*] [b]Not sold by default[/b]: admins set each tier's Buy / Rent to 1 or more on the Deeds tab to start selling.
[*] [b]Lowering the numbers[/b]: only blocks new purchases; slots already bought or rented keep working and can still be renewed.
[/list]
Default prices (set per tier by admins):
[table]
[tr][th]Deed[/th][th]Rent per period[/th][th]Buy[/th][/tr]
[tr][td]Tier 1[/td][td]100[/td][td]1,200[/td][/tr]
[tr][td]Tier 2[/td][td]300[/td][td]3,600[/td][/tr]
[tr][td]Tier 3 and up[/td][td]700[/td][td]8,400[/td][/tr]
[/table]
[h3]Slots window[/h3]
{{img:08-slots-en.jpg}}
[list]
[*] [b]Open it[/b]: "Slots" in the manager window, or "Get a slot" in the create panel when you're out of slots.
[*] [b]At the limit[/b]: "Buy" and "Rent" are disabled.
[*] [b]Leases[/b]: renew one or toggle "Auto-renew" in that tier's card. Leases aren't tied to a specific safehouse; see "When a lease ends".
[*] [b]A lease doesn't load[/b]: read the reason on that tier's card and press "Retry".
[*] [b]Terms changed[/b]: if the owner changes the period length right as you confirm "Rent" or "Renew", you aren't charged on the new terms; the window stops, says the terms changed, and asks you to review them before paying.
[*] [b]Auto-renew offer after renting[/b]: when the server allows auto-renew, a successful rental payment asks right away whether to turn on "Auto-renew"; press "Turn on auto-renew". If you pick "Not now", you can still turn it on any time.
[/list]
[h3]When a lease ends[/h3]
[list]
[*] [b]Grace[/b]: an expired lease enters grace first; slots in grace can't be used for new safehouses.
[*] [b]Kept[/b]: if you're still over the limit for that tier after grace, your newest paid-slot safehouses of that tier are kept (never more than the number of slots that ended): they stay protected so others can't enter, and the area is kept for 7 days (adjustable). While kept, renew first to change sharing, set a respawn point, use item search (remote take included), rename or redraw.
[*] [b]Restore[/b]: renewing, or getting a slot back for it, restores it; protection ends and the area is released only after the keep period.
[*] [b]Other tiers[/b]: not affected.
[*] [b]Refunds or an admin lowering the numbers (free slots included)[/b]: the excess doesn't put anything into the keep period, it only blocks new safehouses.
[/list]
[h3]Lease reminders[/h3]
[list]
[*] [b]Pop-ups[/b]: when a paid slot lease is about to end, enters grace, has ended, or auto-renew fails to charge, a reminder pops up at the top right.
[*] [b]With auto-renew on[/b]: no reminder before the lease ends.
[*] [b]Keep period[/b]: you also get one reminder when a safehouse enters the keep period because its lease expired, and one when it comes back.
[*] [b]On login[/b]: one summary: how many safehouses are in the keep period, how many slots are in grace, and how many slots end soon without auto-renew.
[/list]
[h3]When a tier closes or Economy is removed[/h3]
[list]
[*] [b]Admin removes a deed tier[/b]: no new slots for that tier can be bought; existing leases can still be renewed or set to auto-renew in the slots window.
[*] [b]Economy removed from the server[/b]: kept safehouses go back to normal; the excess only blocks new ones.
[*] [b]Economy not ready, missing login-name support or a read failure[/b]: paid slot actions pause. Safehouses stay protected and do not enter or leave the keep period as a result. The lease end date only moves if Economy detects that the product is missing and freezes that lease. Update both mods together.
[/list]
=== 🧰 Idle release and insurance
Safehouses nobody comes back to for too long are released automatically, freeing the land.
[h3]How it counts[/h3]
[list]
[*] [b]Visits[/b]: the countdown starts over whenever the owner or anyone on the share list (including faction members it's shared with) steps into the area; the game records this about every 20 seconds.
[*] [b]Being online isn't enough[/b]: if you're online but don't go back, the countdown keeps running.
[*] [b]Release[/b]: after 14 days without a visit by default, it's released like an abandon, and the deed isn't returned.
[*] [b]Bought-slot safehouses[/b]: 30 days by default (0 = never released); if it's set shorter than the regular limit, the regular limit applies.
[*] [b]Rented-slot safehouses[/b]: follow their lease and are never released for being idle.
[*] [b]Which ones paid slots protect[/b]: slots aren't tied to one safehouse. Among an owner's safehouses of the same tier, they go to the ones left unvisited the longest: rented slots first, then bought ones.
[*] [b]Time that doesn't count[/b]: server downtime, and time the server is paused with nobody online.
[*] [b]After the update[/b]: existing safehouses get the full limit, counted from the server's first start after the update.
[*] [b]Losing paid protection[/b]: when a lease ends, a slot is refunded or Economy is removed from the server, that safehouse gets the full limit from that moment.
[*] [b]Admin shortens the limit[/b]: you still get at least the new limit from that moment, so nothing is released right away.
[*] [b]How long is left[/b]: see the "Idle release" row on the manager's Overview; hover it for this safehouse's rules.
[/list]
[h3]Idle-release insurance (needs Economy)[/h3]
Players who can't log in for a while can pay to keep their safehouse longer.
[olist]
[*] Select the safehouse in the manager window and press "Extend" on Overview.
[*] Enter how many days to buy (1–365).
[*] The confirmation shows the daily price, total and the date it's kept until; confirm to pay.
[/olist]
[list]
[*] [b]Shared within a tier[/b]: the insurance covers all your safehouses of the same tier, not just the one you picked.
[*] [b]While insured[/b]: it isn't released.
[*] [b]After it ends[/b]: the countdown starts again from the full limit.
[*] [b]Rented-slot safehouses[/b]: don't need insurance and have no button.
[*] [b]Not sold by default[/b]: admins turn on "Sell idle-release insurance" on the Rules tab.
[*] [b]Refunds[/b]: an admin refund takes back the whole purchase.
[/list]
Default insurance per day (set per tier by admins on the Paid slots tab):
[table]
[tr][th]Deed[/th][th]Insurance per day[/th][/tr]
[tr][td]Tier 1[/td][td]10[/td][/tr]
[tr][td]Tier 2[/td][td]30[/td][/tr]
[tr][td]Tier 3 and up[/td][td]70[/td][/tr]
[/table]
=== ⚙️ Server settings
This mod never changes server settings itself. If any vanilla option below is wrong, the server goes into "Server setup incomplete": creating, sharing and other changes stop, while existing safehouses stay protected, members stay in sync and admins can still act. Online admins get a notice, and an admin who logs in while changes are still paused gets one too.
[h3]Required[/h3]
[table]
[tr][th]Option[/th][th]Must be[/th][th]Why[/th][/tr]
[tr][td]PlayerSafehouse[/td][td]false[/td][td]Vanilla claiming skips every mod check, so deeds, slots, roads and resource sites can't apply[/td][/tr]
[tr][td]AdminSafehouse[/td][td]false[/td][td]Same (the building-safehouse path)[/td][/tr]
[tr][td]SafeHouseRemovalTime[/td][td]0[/td][td]The game deletes safehouses no member has visited for that many real-time hours[/td][/tr]
[tr][td]War[/td][td]false[/td][td]Vanilla war mode deletes safehouses[/td][/tr]
[tr][td]SafehouseAllowTrepass[/td][td]false[/td][td]Non-members must be removed from safehouses[/td][/tr]
[tr][td]SafehouseAllowLoot[/td][td]false[/td][td]Non-members can't take items from safehouses[/td][/tr]
[tr][td]SafehouseAllowFire[/td][td]false[/td][td]No fires in safehouses[/td][/tr]
[tr][td]DisableSafehouseWhenOwnerConnected[/td][td]false[/td][td]Protection can't turn off while the owner is online[/td][/tr]
[tr][td]AntiCheatSafeHouse[/td][td]1, 2 or 3 (3 = log only, recommended)[/td][td]4 turns off the vanilla check on safehouse packets[/td][/tr]
[/table]
[list]
[*] [b]Days survived[/b]: the vanilla days-survived-before-claiming option (SafehouseDaySurvivedToClaim) still applies.
[/list]
[h3]Suggested[/h3]
The admin panel reminds you if these differ; nothing is disabled.
[table]
[tr][th]Option[/th][th]Suggested[/th][th]Why[/th][/tr]
[tr][td]SaveWorldEveryMinutes[/td][td]10–15[/td][td]At 0 (vanilla default) or above 30, a server crash rolls sharing, renames and releases back to the last world save (a just-created safehouse is restored automatically on restart)[/td][/tr]
[tr][td]AllowCoop[/td][td]false[/td][td]Stops split-screen players from typing someone else's name[/td][/tr]
[tr][td]ChatStreams[/td][td]Remove sh[/td][td]Vanilla safehouse chat members don't follow this mod's sharing; factions can use /faction chat[/td][/tr]
[/table]
[h3]Fixing it in game[/h3]
[list]
[*] [b]Where to look[/b]: the admin panel's Status tab lists mismatched options with the suggested value and the reason; when a required setting is off, the tab is marked "(!)".
[*] [b]"Fix server settings"[/b]: only shown when there's something it can fix and your account can change server settings; press it and confirm to fix every required setting.
[*] [b]What the button can't fix[/b]: problems with the sandbox file, safehouse data, duplicated data in the two locations or zones.json; follow the message on the Status tab.
[*] [b]Waiting for takeover[/b]: restart the server after fixing things, so old safehouses can be taken over.
[*] [b]"Apply"[/b]: one per suggested row; SaveWorldEveryMinutes is set to 10, and ChatStreams only loses sh, other channels stay.
[*] [b]How it's done[/b]: after you confirm, the game's /changeoption sets it and /reloadoptions applies it for all players, the same as editing in the vanilla server settings window.
[*] [b]Note[/b]: the server rewrites its settings file with the values in effect, so edits made directly to the file while it runs, and not reloaded yet, are overwritten.
[*] [b]Shutting down[/b]: use quit (or a tool that sends quit); don't kill the process.
[/list]
=== ⚙️ Admin panel
[list]
[*] [b]Who can open it[/b]: roles with the vanilla "set up safehouses" capability (CanSetupSafehouses).
[*] [b]Open it[/b]: the "Admin" button in the Safehouse Manager window.
[*] [b]Apply[/b]: press "Apply changes"; changes are written to the server's sandbox settings at once and synced to online players.
[*] [b]Unapplied changes[/b]: the tab gets a "·"; pressing "Reload" then asks first before discarding them.
[/list]
[h3]Seven tabs[/h3]
{{img:09-admin-rules-en.jpg}}
[i]The Rules tab: creating, sharing, release, zombies and more.[/i]
{{img:10-admin-deeds-en.jpg}}
[i]The Deeds tab: size, crafting and slots for each tier.[/i]
[list]
[*] [b]Status[/b]: the server settings check, "Fix server settings" and the per-row "Apply" for suggestions, takeover results, and safehouses needing attention.
[*] [b]Rules[/b]: creation mode, gaps and pieces, sharing and keeping, idle release and insurance sales, redraws, ground display, item search and zombies; ranges and defaults are in "Sandbox options and defaults".
[*] [b]Deeds[/b]: only enabled tiers, with "Add tier N" / "Remove tier N" below the table (up to 8 tiers; takes effect on "Apply changes").
[list]
[*] The master "Deeds drop as loot" switch; the loot column is greyed out while it's off.
[*] Each tier's max area, outline limit and loot chance. With Avoid roads on, an outline over 96 shows a warning (the free-mode outline on the Rules tab too); see the outline limit in "Deeds" for the reason.
[*] Crafting difficulty: hover the Crafting cell to preview the recipe.
[*] The slot columns "Free", "Buy" and "Rent" take numbers (free safehouses per player, max bought, max rented at the same time); "Max/player" shows the three added together.
[*] With a supported Economy, an extra "List in the Economy shop" button.
[/list]
[*] [b]Exclusions[/b]: roads, margin and road kinds; resource detection and categories (only with MiniMap).
[*] [b]Exclusions: admin zones[/b] (no-build and road-exempt): press "Manage zones" to open the zone window.
[list]
[*] "Add zone": pick the kind, then mark the area with the same tool as creating a safehouse, or use "Enter coordinates" (type two opposite corners of a piece and press "Add this piece", no need to walk there); name it and press "Save no-build zone" or "Save road-exempt zone". Up to 100 zones of both kinds together.
[*] The list can be filtered by kind and searched by name; press "Teleport" to go to a zone's center (needs the teleport-to-coordinates permission) or "Delete". Safehouses already inside a zone are listed under it; they aren't removed, so the admin decides what to do.
[*] The top line shows where zones.json is. You can also edit the file directly; see "Editing zones.json" in "Where data is stored".
[/list]
[*] [b]Exclusions: new-character spawn points[/b]: the on/off switch and margin; a warning if the server got no spawn point data at startup. Below that, the safehouses covering a protected zone (up to 50), each with "Teleport" (to the spawn point) and "Release…".
[*] [b]Players[/b]: server-side paged search (50 per page); "Tier 1 free slots…" changes one player's tier 1 free slots (tier 1 only; leave it empty to use the server default), view, or release on their behalf (logged to the audit log).
[*] [b]Vanilla safehouses[/b]: vanilla safehouses this mod doesn't manage; see "Vanilla safehouses" below.
[*] [b]Paid slots[/b] (with Economy available): buy price, rent per period and insurance per day for each enabled tier, plus shared currency, period, grace, reminder and auto-renew.
[list]
[*] Only currencies enabled in the Economy are listed; you're warned if the current one gets disabled.
[*] Whether a tier is sold, and how many slots each player can buy or rent, is set on the Deeds tab.
[/list]
[/list]
[h3]Safehouses needing attention[/h3]
[list]
[*] [b]Where[/b]: "Claims needing attention" on the Status tab.
[*] [b]"Rebind"[/b]: rebinds the owner and restores protection.
[*] [b]"Release…"[/b]: protection ends at once and can't be undone.
[/list]
[h3]Vanilla safehouses[/h3]
[list]
[*] [b]Where[/b]: the admin panel's Vanilla safehouses tab lists the vanilla safehouses this mod doesn't manage (left over from the takeover, or created after this mod was installed).
[*] [b]How long nobody has gone in[/b]: server downtime counts here, unlike idle release; the ones past the idle release days are marked. Up to 20 are listed, longest unvisited first.
[*] [b]"Teleport"[/b]: takes you to its center (needs the teleport-to-coordinates permission).
[*] [b]"Release…"[/b]: removes that safehouse's protection; what's inside stays where it is, and it can't be undone.
[*] [b]Notice[/b]: when new vanilla safehouses show up on the server, online admins get a notice in the top-right corner.
[*] [b]Vanilla safehouse list[/b]: this mod's safehouses show their real owner and member count followed by "(this mod)", one row per piece with the piece number; pressing "View" on someone else's opens the Players tab of this mod's admin panel with that owner expanded.
[/list]
[h3]Don't use vanilla admin commands[/h3]
[list]
[*] [b]Name matching[/b]: /releasesafehouse, /addtosafehouse and /kickfromsafehouse pick the first safehouse with that name, so a duplicate name hits the wrong one.
[*] [b]Added players don't stay[/b]: anyone added to this mod's safehouses that way is removed on the next pass.
[*] [b]Instead[/b]: handle this mod's safehouses in the admin panel.
[/list]
=== ⚙️ Sandbox options and defaults
Everything is on the "Minidoracat Safehouse" sandbox page and can be set before the server starts. After that, change them in the admin panel (applies at once); the vanilla server settings screen also works and syncs to online players within about a minute.
[table]
[tr][th]Option[/th][th]Default[/th][/tr]
[tr][td]Creation mode[/td][td]Deed required (can be Free)[/td][/tr]
[tr][td]Free mode max area / outline limit[/td][td]576 tiles (24 x 24) / 48[/td][/tr]
[tr][td]Gap to other safehouses[/td][td]2 tiles (0–16)[/td][/tr]
[tr][td]Gap to faction safehouses[/td][td]0 tiles (0–16; 0 = may touch)[/td][/tr]
[tr][td]Max pieces per safehouse[/td][td]4 (1–8)[/td][/tr]
[tr][td]Shared players per safehouse[/td][td]8[/td][/tr]
[tr][td]Allow faction sharing[/td][td]On[/td][/tr]
[tr][td]Redraw time limit[/td][td]30 minutes (0 = off)[/td][/tr]
[tr][td]Redraw limit per safehouse[/td][td]5 (1–20)[/td][/tr]
[tr][td]Keep lapsed safehouses[/td][td]7 days[/td][/tr]
[tr][td]Release idle safehouses (days)[/td][td]14 (0 = never, bought-slot safehouses included)[/td][/tr]
[tr][td]Release idle bought-slot safehouses (days)[/td][td]30 (0 = never; if not longer than the regular limit above, that one applies)[/td][/tr]
[tr][td]Sell idle-release insurance (needs Economy)[/td][td]Off[/td][/tr]
[tr][td]Avoid roads / Road margin[/td][td]On / 1 tile[/td][/tr]
[tr][td]Ground that counts as road[/td][td]Main roads, streets and parking lots[/td][/tr]
[tr][td]Avoid resource sites (needs MiniMap)[/td][td]On[/td][/tr]
[tr][td]Resource site detection[/td][td]MiniMap resources[/td][/tr]
[tr][td]Resource categories to avoid[/td][td]Military, police, gun stores, medical, pharmacies, fire stations, gas stations, prisons[/td][/tr]
[tr][td]Avoid new-character spawn points / Spawn point margin[/td][td]On / 2 tiles (0–16)[/td][/tr]
[tr][td]Show faction / other players' safehouse ranges[/td][td]On / Off[/td][/tr]
[tr][td]Item search[/td][td]Guide only (Off / Guide only / Remote take)[/td][/tr]
[tr][td]Remote take: reach outside the safehouse[/td][td]0 tiles (0–50; 0 = stand inside the safehouse)[/td][/tr]
[tr][td]Enabled deed tiers[/td][td]3 (1–8)[/td][/tr]
[tr][td]Each tier's max area and outline limit[/td][td]See "Deeds"[/td][/tr]
[tr][td]Each tier's free slots (Tier<N>FreeSlots)[/td][td]Tier 1: 1, others 0 (0–100; how many safehouses of that tier each player can build for free; tier 1 can be changed per player on the admin panel's Players tab)[/td][/tr]
[tr][td]Each tier's buyable slots (Tier<N>BuySlots, needs Economy)[/td][td]0 (0–100; how many each player can buy, 0 = not sold)[/td][/tr]
[tr][td]Each tier's rentable slots (Tier<N>RentSlots, needs Economy)[/td][td]0 (0–10; how many each player can rent at the same time, 0 = not rented)[/td][/tr]
[tr][td]Each tier's deed crafting[/td][td]Tier 1 Standard, tiers 2–8 Disabled[/td][/tr]
[tr][td]Deeds drop as loot[/td][td]Off (chances per tier in "Deeds")[/td][/tr]
[tr][td]No zombie spawns inside safehouses[/td][td]Off (dedicated servers only; what it does is in "Known limitations")[/td][/tr]
[tr][td]Clear zombies inside safehouses while someone is home[/td][td]Off (dedicated servers only; what it does is in "Known limitations")[/td][/tr]
[tr][td]Home clearing: wait after creation (hours)[/td][td]24 (0 = clear right after creation)[/td][/tr]
[/table]
[h3]Updating from an older version: set the slots again[/h3]
[list]
[*] [b]Old settings aren't carried over[/b]: the old ClaimsPerPlayer, Tier<N>Free, Tier<N>Buy, Tier<N>Rent and Tier<N>PerPlayer aren't moved to the new settings.
[*] [b]What to do[/b]: after updating, open the admin panel's Deeds tab, set each tier's "Free", "Buy" and "Rent" numbers again, then press "Apply changes".
[*] [b]Until then[/b]: each player only gets 1 free tier 1 safehouse and no new slots can be bought; slots already bought or rented keep working and can still be renewed.
[*] [b]Per-player numbers[/b]: numbers set on the Players tab are kept, and now only count as tier 1 free slots.
[/list]
[h3]Before raising "Max pieces per safehouse"[/h3]
Each piece is a separate vanilla safehouse in the game, so a higher limit means:
[list]
[*] [b]Login data[/b]: more safehouse data for players to download when they join.
[*] [b]Member list capacity[/b]: the server-wide list (each piece counts separately) fills faster; once it's full, no one can create or share safehouses.
[*] [b]Stutter[/b]: with complex shapes, each change while marking the area can briefly stutter.
[*] [b]Slower removal[/b]: a removed member is more likely to land in another piece of the same safehouse and wait one more check before being moved out.
[*] [b]Lowering it[/b]: only affects new safehouses and redraws; existing ones stay as they are.
[/list]
[h3]Removing this mod from Mods= clears these settings[/h3]
[list]
[*] On the next server start, this mod's whole section is deleted from the sandbox file; adding the mod back restores the defaults.
[*] Before removing it temporarily or downgrading, back up the server's <server name>_SandboxVars.lua.
[/list]
=== ⚙️ Taking over existing safehouses
The first time you add this mod, eligible safehouses already in the save (made by Better Safehouse, vanilla or other mods) are taken over automatically at server start, and admins don't have to review them one by one. Set the required options and remove Better Safehouse first (steps below); any that aren't taken over keep vanilla protection.
[list]
[*] [b]Only once[/b]: takeover happens only on servers that already had safehouses the first time this mod started; vanilla safehouses that appear later aren't taken over.
[/list]
[h3]Steps[/h3]
[olist]
[*] [b]One restart[/b]: stop the server and back up the whole save folder, both safehouse folders (see below), the mod list, the server settings file and Zomboid/Logs. Set the required options from "Server settings", remove Better Safehouse from Mods=, add this mod (after UI Library) and start the server.
[*] [b]Taken over at start[/b]: every safehouse without problems becomes this mod's safehouse, keeping its owner, area, name and members, and players can use it right away. The admin panel's Status tab shows the migration as "done" with how many were taken over and left as vanilla; the audit log has a MIGRATION_ADOPTED line.
[*] [b]Waiting if something's missing[/b]: if the required settings aren't fixed or Better Safehouse is still in the mod list, nothing is taken over and the panel shows "waiting" with the reason; it happens automatically on the next start after you fix it. Meanwhile old safehouses keep vanilla protection.
[/olist]
[h3]After the takeover[/h3]
[list]
[*] [b]Members[/b]: existing members (including Better Safehouse co-managers) become regular shares with Member, Use appliances, Move furniture, Build and Farm, without Invite or Manage; the owner can adjust them later.
[*] [b]Slots[/b]: taken-over safehouses all count as tier 1 and use the owner's tier 1 free slots first; any beyond that are kept too and need no paid slots, but to build another tier 1 safehouse the owner needs a free slot to open up or a paid slot.
[*] [b]Roads, resource sites and spawn points[/b]: old safehouses covering them are kept too; those covering a new-character spawn point are listed in the admin panel, and their owners can give that part up.
[*] [b]Redraw[/b]: taken-over safehouses don't have this button. To redraw one, upgrade it with a higher-tier deed; if it covers a spawn point, its owner can give that part up.
[*] [b]Names[/b]: names over 40 characters are shortened.
[*] [b]Respawn points[/b]: a vanilla or Better Safehouse "respawn in safehouse" tick becomes this mod's respawn point (the middle of that safehouse).
[*] [b]Not carried over[/b]: safehouse chat.
[*] [b]Better Safehouse data[/b]: its records in the world data are neither read nor changed.
[*] [b]Better Safehouse deeds[/b]: its own deed items (5 kinds in 3.1.1) disappear from players and containers on the first load after it's removed from Mods=, and don't come back if it's re-added.
[*] [b]Compensation[/b]: if you want to compensate players, hand out this mod's deeds instead; announce it before switching.
[*] [b]Crash after takeover[/b]: if the server crashes before the world saves, it's repaired automatically on the next start. Anything that really doesn't match shows under "Claims needing attention"; press "Rebind" or "Release…".
[/list]
[h3]Left as vanilla safehouses[/h3]
These stay where they are as vanilla safehouses; this mod doesn't manage them or delete them on its own:
[list]
[*] Invalid area or invalid owner name.
[*] Same area or same top-left corner as another safehouse.
[*] Over the server-wide limit of 384.
[*] So many members that taking them over would crowd out future safehouses and shares (taken over oldest first, using at most half of the data space).
[/list]
[list]
[*] [b]List[/b]: the skip lines in the safehouse folder listed below, in migration-completion.txt.
[*] [b]They never expire[/b]: idle reclaim leaves them alone, and the vanilla expiry is off because SafeHouseRemovalTime must be 0, so they never go away on their own; the same goes for vanilla safehouses that appear after this mod is installed.
[*] [b]Handling them[/b]: "Teleport" there to take a look, or "Release…" them, from the admin panel's Vanilla safehouses tab.
[/list]
[h3]Rolling back[/h3]
[list]
[*] [b]To undo the takeover[/b]: stop the server and restore the save, server settings file, mod list and both safehouse folders from the step 1 backup.
[*] [b]Keep migration-completion.txt[/b]: crash repair needs it.
[/list]
=== ⚙️ Before removing this mod
[list]
[*] [b]Back up first[/b]: stop the server, then back up the world save, server settings file, mod list and both safehouse folders together.
[*] [b]Deeds disappear[/b]: on the first load after removal, and they don't come back if you reinstall.
[*] [b]Safehouses it created or took over[/b]: stay in the world, members keep vanilla protection and can leave with the vanilla "Quit Safehouse". The original owner is only a member now, so an admin has to manage them with vanilla tools.
[*] [b]Vanilla safehouses it never took over[/b]: not affected.
[*] [b]Going back to before the takeover[/b]: restore the whole backup you made before it; see "Rolling back" in "Taking over existing safehouses".
[*] [b]SafeHouseRemovalTime[/b]: if you later set it above 0, vanilla deletes safehouses no member has entered for that many real-time hours.
[*] [b]Back up the sandbox file too[/b]: this mod's settings are cleared from <server name>_SandboxVars.lua (see "Sandbox options and defaults").
[/list]
=== ⚙️ Where data is stored
Server-side data:
[table]
[tr][th]What[/th][th]Where[/th][/tr]
[tr][td]Safehouse list (area, owner, sharing, status)[/td][td]global_mod_data.bin in the world save (readable by everyone: no Steam accounts or private data)[/td][/tr]
[tr][td]The vanilla safehouses themselves[/td][td]map_meta.bin in the world save[/td][/tr]
[tr][td]Offline sharing roster, personal tier 1 free slots, players' respawn points[/td][td]private.txt — Zomboid/mod_storage/minidoracatsafehousefor42/MinidoracatSafehouse/<server name>/ (files written by 42.22 or earlier stay in Zomboid/Lua/MinidoracatSafehouse/<server name>/)[/td][/tr]
[tr][td]Takeover records[/td][td]migration-completion.txt in the same folder[/td][/tr]
[tr][td]Creation records for crash recovery[/td][td]crash-journal.txt in the same folder (only the highest ID remains after a verified replay with nothing to recover)[/td][/tr]
[tr][td]No-build and road-exempt zones set by admins[/td][td]zones.json in the same folder (hand-editable, see below); an old zones.txt is moved into zones.json at the first start-up and the original is left as it is; zones-migration.txt in the same folder records that move, so do not edit or delete it[/td][/tr]
[tr][td]Original surface of road tiles players changed[/td][td]roads-<save name>.txt in the same folder[/td][/tr]
[tr][td]Audit log[/td][td]Zomboid/Logs/*_MinidoracatSafehouse.txt (one line per event; refusals summed up once a minute)[/td][/tr]
[/table]
[list]
[*] Paths are relative to the server cache (usually Zomboid). The mod needs 42.23.0 or later. For each file it reads the new location first; if missing, it can still read the old file under Lua. Edit only the active zones.json shown in the zone window. Never delete a new file to reveal the old one.
[*] [b]Data in both folders[/b]: if an older version of the mod ran on 42.23, both folders may hold a file with the same name. Since 0.22.1 the server merges them into one at start-up, with nothing for you to do: it first saves the new-folder file as .premerge.txt, then merges, and never touches the old-folder file. It only stops when it cannot tell how to merge (an incomplete file, a downgrade to 42.22 in between, or an old crash-recovery record listing a safehouse the world save does not know). The server console and audit log (BOTH_ROOTS) then name the file. If the road record stops, only road-related actions pause. For the other records safehouse changes pause and the Status tab explains it (admin rescue commands still work if the roster file conflicts, so keep the server stopped). In that case stop the server and back up both folders. On the copy, compare size, line count, highest ID and modified time. If the old version rewrote the new copy (for example a single H line), move the copy you do not keep to your backup. If it appended to it (roster and slots, roads, takeover record), join the added lines in their original order after the old file, save that as the new-folder copy, then move the old-folder copy to your backup. Do not reorder lines or write a marker yourself, and start the server twice to confirm. See the README section on data in both folders. If unsure, restore the whole pre-upgrade backup.
[*] Before upgrading or restoring, stop the server and back up the world, settings, mod list and both folders together, including .state.txt, .before.txt, .premerge.txt and .guard.txt files. Restore to empty destinations from the same snapshot. Do not mix dates or write both copies: an old journal can bring back released claims.
[*] If the server cannot save a recovery marker, it blocks building or digging that could cover an unrecorded road. Check file permissions and free space.
[*] If data is unreadable or a write was interrupted (a .state.txt exists in either folder but does not match), keep both. Check permissions and the server log. Restore a verified set and restart. To downgrade, use a matching pre-upgrade snapshot; reconcile later claims and roster entries offline first if you need to keep them.
[*] Even with road avoidance off, unsafe records block building and digging on unrecorded roads, including placing walls or furniture. WRITE_LOST may mean only the final marker failed. Preserve both folders first. If you cannot verify the records, restore the entire pre-incident backup. Check vanilla safehouses marked "Origin needs verification" against your backup. New houses are not taken over automatically after migration.
[*] For a new world, use a new server name or a separate data folder. If you must reuse the name, stop the server and move both of its entire safehouse folders, including companion files, to an archive outside the live directories. Moving only the road file can bring back old claims, spawn points and zones. Review and reapply only the settings you want to keep.
[*] [b]Editing zones.json[/b]: saved changes apply within about 5–10 seconds (the server looks every 5 seconds and only applies a version it read the same twice, so a half-saved file is never picked up), or press "Reload" in the zone window to apply right away; admins online then get "zones.json applied (added, removed, changed)". Format: [code]{"zones": [{"id": 1, "kind": "nobuild", "name": "Spawn road", "rects": [{"x": 10600, "y": 9300, "w": 40, "h": 12}]}, {"id": 2, "kind": "roadexempt", "name": "Clover Lake base", "rects": [{"x": 5800, "y": 12250, "w": 122, "h": 96}]}]}[/code]Every entry needs all four fields, and any other field rejects the whole file: id is any unique integer from 1 to 999999999 (no need to be consecutive), kind is nobuild or roadexempt, name, and rects (1–8 pieces; x, y is the top-left corner and w, h the size; pieces can't overlap, must form one connected shape without holes, and the outline is at most 1000 tiles per side). JSON has no comments; adding or deleting in game rewrites the whole file, one zone per line.
[*] [b]If zones.json has an error[/b]: while the server is running, none of it is applied, both kinds keep the previous version, and admins online get one notice. The zone window says where the error is (line, entry or field), and zones can't be added or deleted in game until the file is fixed, so your hand edits aren't overwritten. If it's already broken at start-up, there's no previous version to keep, so creating safehouses is paused (the admin panel's Status tab says so) until the file is fixed; no restart needed. The same pause happens if an old zones.txt can't be moved in on the first start-up, and the zone window says what to do.
[*] [b]To clear all zones[/b]: change the contents to [code]{"zones":[]}[/code] instead of deleting the file.
[*] [b]Rules[/b]: live in the server's sandbox file; see "Sandbox options and defaults".
[/list]
=== ⚠️ Known limitations
[list]
[*] [b]Zombies[/b]: by default zombies still spawn inside safehouses as in vanilla. When admins turn on the sandbox option "No zombie spawns inside safehouses" (also on the admin panel's Rules tab; dedicated servers only), zombies that appear inside a safehouse (vanilla safehouses included) are removed right away: respawns, zombies that appear as players come near, indoor zombies when an unexplored building first loads, random event zombies, and zombies spawned there by admin commands, debug tools or other mods. Zombies that walk in from outside and corpses that get up are not removed right away; they are removed once no players are near that area and it unloads and later loads again. Players who turn after death are never removed.
[*] [b]Clearing zombies while someone is home[/b]: when admins turn on the sandbox option "Clear zombies inside safehouses while someone is home" (also on the admin panel's Rules tab; dedicated servers only), while the owner or a member (a player shared with the "Member" permission, or a faction member when shared with a faction) is inside the safehouse, the server checks once a second and removes every zombie inside that safehouse: ones that walk in, ones that chase someone in, and ones already there. A zombie is gone within about a second of stepping in; no corpse and no loot are left, and a weapon stuck in the zombie goes with it. Nothing is removed while no owner or member is inside; players not on the list (admins included) do not count. Players who turn after death and zombies that are already killed are not removed. Characters other mods build on zombies are removed too. Vanilla safehouses count as well.
[*] [b]New safehouses wait before clearing[/b]: a safehouse starts clearing only after it has existed for "Home clearing: wait after creation (hours)" (default 24, real time; time while the server is off counts). Redrawing the area or upgrading with a deed starts the wait again. 0 = clear right after creation. The wait applies only to home clearing; "No zombie spawns inside safehouses" works as usual. To also stop brand-new characters from claiming, set the vanilla server option SafehouseDaySurvivedToClaim (days survived before claiming, default 0).
[*] [b]The two zombie options are independent[/b]: both off = vanilla. Only "No zombie spawns inside safehouses" = nothing new appears inside, but zombies that walk in stay until that area reloads. Only "Clear zombies inside safehouses while someone is home" = the safehouse is cleared while someone is home (once it is old enough); while nobody is home zombies spawn and walk in as in vanilla, and they go about a second after someone comes home. Both on = nothing new appears inside even while nobody is home, and zombies that walk in are cleared while someone is home.
[*] [b]Vanilla protection[/b]: the server stops vanilla clients, but modified clients may get around protection that's only checked client-side; the fine-grained permissions (Use appliances, Move furniture, Build, Farm) are only reliable against vanilla clients. Vehicles too: a modified client may drive in, and the server then takes anyone aboard who can't enter out of the vehicle and outside, leaving the vehicle where it is. Ladders too: the check that stops you climbing in runs on the client, and anyone inside who can't enter is moved outside by the vanilla periodic check.
[*] [b]No door or window permission[/b]: the server can't stop opening doors with E or toggling windows directly; whether non-members can open doors follows vanilla. Forcing a locked door or window open with a crowbar is the exception: it needs the Build permission.
[*] [b]No visitors[/b]: "Member" covers both entering and container access, so there's no "enter but don't take" role.
[*] [b]Safehouse data is public[/b]: vanilla sends every safehouse's area, owner and members to every player who logs in, so modified clients can see it.
[*] [b]Members removing themselves[/b]: a member who removes themselves with vanilla commands is teleported outside; the list is fixed on the next pass, the position isn't.
[*] [b]Multi-piece safehouses[/b]: each piece is a separate vanilla safehouse, so a removed player may first land in another piece and is moved out again within about 20 seconds; the higher the piece limit, the more often.
[*] [b]Server crashes[/b]: changes since the last world save roll back to the save. A just-created safehouse is the exception: it's restored on restart with the area, name and tier it was created with (sharing added later must be set again); released ones aren't restored. If the server crashed within 3½ minutes of creating it, the deed may have gone back to the owner, so it's listed under "Claims needing attention" in the admin panel (marked CRASH_UNCONFIRMED) instead: ask the owner, then press "Release…" if they still have the deed, or "Rebind" it to the original owner if they don't.
[*] [b]Crash after an upgrade[/b]: if the server crashes after an upgrade with a deed but before the world save, and the new deed was already confirmed as used, only the upgraded safehouse remains after restart; if not, the whole upgrade is rolled back, the old safehouse stays protected, and the audit log records UPGRADE_ROLLED_BACK (the deed should still be in the owner's inventory; if not, an admin should give it back). If two upgrades happen before a save and the server crashes before the second deed is confirmed as used, the safehouse goes back to the tier in the save and the deed used by the first upgrade is not refunded; that audit entry's confirmedTier says which tier to give back.
[*] [b]Server-wide limit[/b]: 384 safehouses (taken-over ones included). "Server-wide usage" on the Status tab of the admin panel shows how many are in use, and online admins get one reminder at 90% and one at 100%.
[*] [b]What item search can see[/b]: what's inside bags on the floor, corpses and what players carry are not listed, and bags inside containers are opened one level deep only. The game already sends the contents of nearby containers to every player, so the search reveals nothing new.
[*] [b]Road surfaces changed before this update[/b]: the server's road records only cover surfaces changed after this update; surfaces changed earlier aren't recorded and may not be judged as road, so admins can cover them with a no-build zone when needed.
[/list]
=== ⚠️ Player identity, required versions and what's not included
[h3]Player identity[/h3]
[list]
[*] [b]Login name[/b]: Multiplayer uses the primary player's original, case-sensitive server login. Changing Steam accounts does not change the safehouses, shares or slots for that login. Keep the entire private file when upgrading. Only the names from old bindings and transfer receipts are used for offline sharing.
[*] [b]Reconnect[/b]: If the login name changes on the same player object, reconnect before managing your safehouses.
[*] [b]Limits[/b]: Extra split-screen seats cannot manage safehouses. Lua cannot distinguish accounts recreated under the same name or every respawn and hosting case. The game may supply only the primary name at character creation. Do not recycle names that still own assets.
[/list]
[h3]Required versions[/h3]
[list]
[*] [b]MiniMap 42.21.0-0.42.0 or later[/b]: parking lots near homes; older versions only block main roads near homes.
[*] [b]MiniMap 42.21.0-0.43.0 or later[/b]: minimap safehouse labels show the real owner; older ones show the service account @MSH:<number>.
[*] [b]MiniMap 42.21.0-0.43.1 or later[/b]: multi-piece safehouses merge into one outline on the minimap; older ones draw each piece.
[*] [b]Economy[/b]: needs a version that supports safehouse slots; with an older one, paid slots don't work.
[/list]
[h3]Not included[/h3]
[list]
[*] Blocking zombies that walk in from outside while no owner or member is home ("Clear zombies inside safehouses while someone is home" is off by default, and only clears while someone is home).
[*] Moving or expanding a safehouse (only redrawing right after creation and upgrading with a deed).
[*] Buying and selling land.
[*] A server-wide map browser or teleporting (only admins can teleport to admin zones from the zone window, using the vanilla command).
[*] Keeping vanilla safehouse chat in sync.
[*] Adding new deed kinds in game (8 tiers max).
[/list]
=== ❓ FAQ
[h3]Does it work in single player or a co-op game I host?[/h3]
[list]
[*] This mod only supports dedicated multiplayer servers; in single player you'll see "Safehouse management only works on a dedicated server."
[/list]
[h3]It keeps saying the area covers a road?[/h3]
[list]
[*] By default main roads, streets and parking lots can't be claimed, and none may be within 1 tile outside the area; your own driveway is usually fine, but go by the tiles marked red.
[*] Look for the tiles marked red on the ground and move the area off them; large areas mostly fit in the countryside. How roads are judged is in "Roads and resource sites".
[/list]
[h3]I marked the wrong area?[/h3]
[list]
[*] The owner presses "Redraw" on "Overview"; no extra deed is used. By default: within 30 minutes of creating it, up to 5 times.
[*] Out of time or redraws? With a higher-tier deed you can redraw while upgrading. If that isn't possible, abandon it and create a new one; abandoning doesn't refund the deed.
[/list]
[h3]Want a higher-tier safehouse?[/h3]
[list]
[*] With a higher-tier deed in your inventory and an open slot in the new tier, press "Upgrade with deed" in the manager window; there's no need to abandon and rebuild. Your old deed is not refunded.
[*] The name and sharing list carry over; if your respawn point ends up outside the new area, set it again.
[/list]
[h3]Sharing says the player isn't known?[/h3]
[list]
[*] The name must match exactly, including case; picking from the suggestions under the box is safest.
[*] The server doesn't know players who never joined; share once they're online.
[/list]
[h3]My safehouse says "Lease expired (kept)"?[/h3]
[list]
[*] The paid slot's lease ended and the grace period is over.
[*] It stays protected while kept. Renew in the slots window to restore it; if not renewed within the keep period (7 days by default), protection ends and it is released.
[/list]
[h3]My safehouse was released?[/h3]
[list]
[*] Safehouses nobody visits for too long are released like an abandon, and the deed isn't returned; the "Idle release" row on Overview shows how long is left.
[*] If you can't log in for a while and the server sells it, press "Extend" to buy insurance first.
[/list]
[h3]Why are there zombies inside?[/h3]
[list]
[*] They spawn inside by default, as in vanilla. Ask an admin to turn on "No zombie spawns inside safehouses" (stops new ones) and "Clear zombies inside safehouses while someone is home" (also clears ones that walk in), then press "Apply changes".
[*] Still there with both on: after you create, redraw or upgrade a safehouse, home clearing starts 24 real-time hours later (the server can change this); players who turn after death are never removed. Every case is in "Known limitations".
[/list]
[h3]Others can open my doors?[/h3]
[list]
[*] Doors and windows have no permission and follow vanilla rules; the server can't stop opening doors with E or toggling windows directly. Forcing a locked door or window open with a crowbar is the exception: it needs the Build permission.
[/list]
[h3]Removed, then back inside?[/h3]
[list]
[*] When a safehouse has several pieces, a removed player may land in another piece first and is moved out again within about 20 seconds.
[/list]
[h3]Several outlines for one safehouse on the minimap, or an @MSH label?[/h3]
[list]
[*] Update MiniMap to 42.21.0-0.43.1 or later to get one outline and the real owner's name.
[/list]
[h3]Are safehouses kept if the server removes this mod?[/h3]
[list]
[*] Safehouses stay and members keep vanilla protection, but deeds disappear.
[*] For safehouses this mod created or took over, the original owner is only a member and an admin has to handle them; vanilla safehouses it never took over aren't affected.
[*] Read "Before removing this mod" first.
[/list]
=== 💬 Feedback
[list]
[*] [b][url=https://discord.gg/Gur2V67]Discord[/url][/b] or [b][url=https://github.com/Minidoracat/MinidoracatSafehouseFor42/issues]GitHub Issues[/url][/b]: please include
[list]
[*] the server's mod list and versions
[*] what happened and the steps
[*] any messages or errors on screen
[*] the safehouse's number from the manager window
[/list]
[*] [b]Related[/b]:
[list]
[*] [url=https://steamcommunity.com/sharedfiles/filedetails/?id=3789836701]Minidoracat UI Library[/url]
[*] [url=https://steamcommunity.com/sharedfiles/filedetails/?id=3763913359]Minidoracat MiniMap[/url]
[*] [url=https://steamcommunity.com/sharedfiles/filedetails/?id=3801482125]Minidoracat Economy[/url]
[*] [url=https://steamcommunity.com/sharedfiles/filedetails/?id=3809297109]Full collection[/url]
[/list]
[/list]
