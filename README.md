# GoodStanding

A positive-only, Uber-style reputation and dungeon tracker for **World of Warcraft: Retail & Forever**. Earn collectible 3D character commendation cards from PUG runs without toxicity, blacklists, or friend-boosting.

## Supported Game Versions
- **Retail (Midnight):** `120200, 120107` (Mythic+ `CHALLENGE_MODE_COMPLETED`, Dungeon Finder `LFG_COMPLETION_REWARD`, 13-class support, taint-free tooltip hooks, and Midnight `12.x` secret-value/combat safety)
- **WoW: Forever:** `16001` (`BOSS_KILL` / `ENCOUNTER_END` + 15-minute run tracking, `TooltipDataProcessor` / `OnTooltipSetUnit`)

## Features
- **Strictly Positive-Only:** Give one of four positive commendations (**Smooth & Skilled**, **Helpful & Patient**, **Chill & Friendly**, **Great Leader**) or leave no rating at all. Zero negative scores, blacklists, or free-text fields.
- **Fair Dual-Run Tracking:** Automatically logs completed 5-man dungeons and tracks both **Total Witnessed Runs** and **Addon-Eligible Runs** (runs where another PUG teammate actually had GoodStanding active and was legally eligible to commend you).
- **Anti-Abuse & Anti-Boosting Rules:**
  - Blocks self-votes and same-guild commendations.
  - Enforces PUG diversity (`>= 3` distinct guilds, max 2 sharing a guild).
  - Caps pair votes at **1 per unique dungeon** with a **14-day cross-dungeon cooldown**.
  - Blocks commendations between frequent teammates (`>= 3` prior shared runs).
  - **P2P Anti-Tampering & Corroborated Trust:** Rejects self-reported commendations, authenticates party broadcasts against the sender's party GUID, and quarantines third-party delta commendations until backed by a neutral run witness or `2+` independent peers.
- **3D Commendation Card Toasts:** Displays a collectible 3D `PlayerModel` card framed in custom `.tga` artwork when a party member or synced peer commends you, with configurable auto-hide duration (default `3s`, hover to pause).
- **Throttled P2P Gossip Sync:** Exchanges deduplicated run and commendation records over `C_ChatInfo.SendAddonMessage` (`GOODSTANDING`) in `<= 250`-byte chunks at safe rates.
- **Minimap Shield, Native Blizzard Settings & UI Skinning:** Includes a draggable minimap icon (`LibDBIcon-1.0` compatible), native Blizzard Settings (`ESC -> Options -> AddOns -> GoodStanding`), native FrameXML Ledger/Popup windows (`BasicFrameTemplateWithInset` + `PanelTabButtonTemplate`), and auto-skinning support for **Blizzard Native**, **DaylightUI**, **FlareUI**, **ElvUI / AddOnSkins**, **EllesmereUI**, and **Ace3**.

## Slash Commands
- `/gs` or `/goodstanding` — Open the Reputation Ledger window
- `/gs settings` — Open native Blizzard Settings (`Options -> AddOns -> GoodStanding`)
- `/gs test` — Preview the End-of-Run Commendation Popup with mock party & anti-boost locks
- `/gs card [skilled|helpful|chill|leader|all]` — Preview 3D Commendation Card Toasts
- `/gs duration <1-15>` — Set card auto-hide duration in seconds (default `3`)
- `/gs minimap` — Toggle the minimap icon
- `/gs rate` — Reopen the popup for your latest qualifying run
- `/gs prune` — Prune records older than 180 days
