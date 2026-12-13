# Changelog

## v1.4.3
- **Redesigned Commendation Cards:** Replaced the 3D character model cutout with custom framed emblem artwork for each commendation category (`Smooth & Skilled`, `Helpful & Patient`, `Chill & Friendly`, and `Great Leader`), displaying `<player> commended you` and your total commendations directly on the card.
- **Retail & Forever Stability:** Hardened unit/instance info checks and optional UI skin/LibStub detection for cleaner compatibility across both WoW Retail and WoW: Forever.

## v1.4.2
- **Redesigned Commendation Cards:** Replaced the 3D character model cutout with custom framed emblem artwork for each commendation category (`Smooth & Skilled`, `Helpful & Patient`, `Chill & Friendly`, and `Great Leader`), displaying `<player> commended you` and your total commendations directly on the card.
- **Retail & Forever Stability:** Hardened unit/instance info checks and optional UI skin/LibStub detection for cleaner compatibility across both WoW Retail and WoW: Forever.

## v1.4.1
- **Ledger & Popup Layout Fix:** Added a dedicated `ContentFrame` container and 1px footer divider inside native windows so character summaries never overlap the title bar and synced database counts never collide with footer buttons.
- **Tab Spacing & Chrome Consistency:** Fixed overlapping `My Standing` / `Recent Runs` / `Top Commended` tabs with proper padding and positive spacing, and removed Blizzard title/red-X chrome when DaylightUI skinning is active.

## v1.4.0
- **Full Native Blizzard Settings (`Settings.lua`):** Moved all options, card duration slider, skin dropdown, preview buttons, pruning, and position reset into Blizzard's native Settings panel (`ESC -> Options -> AddOns -> GoodStanding`) using `Settings.RegisterVerticalLayoutCategory` (with `RegisterCanvasLayoutCategory` fallback).
- **Native Blizzard FrameXML Chrome (`UI.lua`):** Rebuilt the Reputation Ledger and End-of-Run Commendation Popup using native `BasicFrameTemplateWithInset`, `PanelTabButtonTemplate`, and `UIPanelButtonTemplate` with clean alternating list rows.
- **Native-First Skinning (`Skin.lua`):** Defaults to native Blizzard frame chrome out of the box (preserving FlareUI's enhanced bronze style) while still cleanly supporting DaylightUI, ElvUI, and EllesmereUI.

## v1.3.1
- **Code Quality & Performance Optimization:** Eliminated unused globals/frame names, removed deprecated API fallbacks (`IsAddOnLoaded`, `table.unpack`), replaced `O(N)` queue shifting with `O(1)` ring/head-tail queues, added indexed player run/commendation lookups in `Database.lua`, and throttled `OnUpdate` text/alpha calls to avoid per-frame allocations.

## v1.3.0
- **P2P Anti-Tampering & Corroborated Trust:** Added strict peer-to-peer verification so hand-edited `WTF` files cannot spread forged commendations: rejects self-reported commendations, verifies `PARTY`/`INSTANCE_CHAT` broadcasts match the sender's party GUID, never delta-broadcasts your own received commendations, and quarantines uncorroborated third-party syncs until backed by a neutral run witness or `2+` independent peers.
- **FlareUI Support:** Added auto-detection and warm bronze-gold skinning support for **FlareUI** (`Skin.lua` + Settings tab).

## v1.2.0
- **Retail & Forever Support:** Added native support for **Retail** (`120200, 120107`) alongside **WoW: Forever** (`16001`).
- **Retail Dungeon Finder & Mythic+ Completion:** Added `LFG_COMPLETION_REWARD` and `CHALLENGE_MODE_COMPLETED` completion hooks so Mythic+ and Dungeon Finder runs unlock commendations automatically.
- **13-Class Support & Midnight 12.x Safety:** Added Death Knight, Monk, Demon Hunter, and Evoker class colors/icons, taint-free tooltip tracking, `InCombatLockdown` queue pausing, and `issecretvalue` guards for Retail `12.x`.

## v1.1.0
- Added collectible 3D character **Commendation Card Toasts** (`CardToast.lua`) with custom `.tga` frames (`card_skilled.tga`, `card_helpful.tga`, `card_chill.tga`, `card_leader.tga`), unified dark portrait backing, `PlayerModel` framing, queue, sound, and configurable auto-hide duration (default `3s`).
- Added a draggable **Minimap Shield Icon** (`Minimap.lua`, `Media/icon.tga`) with `LibDataBroker-1.1` / `LibDBIcon-1.0` support and standalone fallback.
- Added **Universal UI Skinning** (`Skin.lua` + `_G.GoodStandingSkinAPI`) supporting DaylightUI, ElvUI / AddOnSkins, EllesmereUI, Ace3 / LibSharedMedia-3.0, and Blizzard.
- Added the **Settings** tab in `/gs` with notification toggles, auto-hide duration controls, live skin mode selector, and popup/card preview buttons.

## v1.0.0
- Initial WoW: Forever (`1.60.1`, `## Interface: 16001`) release with positive-only commendations, dual-run tracking (`totalRuns` vs. `addonRuns`), anti-boosting validation, throttled P2P sync, unit tooltip integration, and `/gs` ledger UI.
