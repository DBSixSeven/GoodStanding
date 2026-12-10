# <span style="color:#f3c64f">GoodStanding</span> — Positive-Only Reputation for WoW: Retail & Forever

**<span style="color:#6cf">GoodStanding</span>** brings a fair, Uber-inspired commendation system to **World of Warcraft: Retail & Forever**. Instead of toxic blacklists or revenge-voting, GoodStanding lets players reward great PUG teammates with collectible 3D commendation cards while automatically tracking verified dungeon completions.

***

## ![](https://media.forgecdn.net/attachments/2368/805/skarmbild-2026-12-10-000335-png.png)

## <span style="color:#f3c64f">Why GoodStanding?</span>

Traditional reputation addons often fail because they turn into tools for drama and review-bombing. **GoodStanding** solves this with three core design principles:

*   **<span style="color:#3f9">Strictly Positive-Only:</span>** You can only award positive commendations or leave no review at all. There are no negative ratings, no blacklists, and no toxic comment boxes.
*   **<span style="color:#6cf">Fair Dual-Run Counter:</span>** Never look "unrated" just because your teammates didn't have the addon installed. Tooltips display both **Total Witnessed Runs** and **Addon-Eligible Runs** (e.g., `24 Runs (5 with addon) | 4 Commendations`), giving group leaders an accurate commendation ratio.
*   **<span style="color:#ffb84d">Built-In Anti-Boosting Protection:</span>** Designed from the ground up to keep scores authentic across the server.

***

## <span style="color:#f3c64f">Collectible 3D Commendation Cards</span>

When a teammate vouches for you after a dungeon run, a custom **Commendation Card** pops up on your screen featuring your own live **3D character model** inside one of four themed frames (with customizable auto-hide duration in Settings — default 3 seconds, pauses on hover):

*   **<span style="color:#4da6ff">Smooth &amp; Skilled</span>** — Clean execution, strong mechanics, and reliable play.
*   **<span style="color:#3f9">Helpful &amp; Patient</span>** — Explains fights, assists newer players, and keeps the run smooth.
*   **<span style="color:#ffb84d">Chill &amp; Friendly</span>** — Great attitude, positive energy, and relaxed vibes.
*   **<span style="color:#c6f">Great Leader</span>** — Solid pacing, clear callouts, and smooth group coordination.

![](https://media.forgecdn.net/attachments/description/null/description_bd021324-22d6-4ee7-b0e0-d8cbfa486b14.png) - ![](https://media.forgecdn.net/attachments/description/null/description_d12c3a74-b750-4319-aa85-580855316bc3.png) - ![](https://media.forgecdn.net/attachments/description/null/description_020eae81-a7e0-4c6d-951f-ffc66476f13b.png) - ![](https://media.forgecdn.net/attachments/description/null/description_e2f3bc54-512a-42b3-aeca-66d78e2ab0bb.png)

***

## <span style="color:#f3c64f">Anti-Abuse &amp; Anti-Boosting Rules</span>

To ensure every commendation reflects genuine PUG teamwork rather than guild or friend stat-padding, GoodStanding enforces strict client-side validation:

1.  **No Same-Guild Commendations:** Guildmates cannot vouch for each other.
2.  **PUG Diversity Requirement:** Commendations only unlock in dungeon groups with at least **3 distinct guilds** (or unguilded players). Guild runs still count toward your Total Runs, but lock voting.
3.  **1 Vote Per Unique Dungeon:** A player can commend the same teammate at most once per unique dungeon ID, with a 14-day cooldown across different dungeons.
4.  **Premade Cutoff:** Teammates who have already logged 3 or more shared runs together are treated as regular friends and cannot farm commendations off each other.
5.  **Verified Runs Only:** Voting only unlocks after defeating a dungeon boss, finishing a Mythic+ / Dungeon Finder run, or spending at least 15 minutes together inside a 5-player instance.

***

## <span style="color:#f3c64f">UI Skinning &amp; Minimap Ledger</span>

*   **Minimap Shield Icon:** Left-click to open your Reputation Ledger, right-click to jump straight to Settings & Previews, or drag to reposition around the minimap.
*   **Automatic UI Styling:** Built-in skinning support for **DaylightUI**, **ElvUI / AddOnSkins**, **FlareUI**, **EllesmereUI**, **Ace3**, and **Blizzard**, with a live theme selector inside Settings.

***

## <span style="color:#f3c64f">How Public Syncing Works</span>

GoodStanding requires **zero external apps or websites**. When you group up, join a raid/guild, or pass other addon users in cities, GoodStanding silently exchanges compressed, deduplicated run and commendation records via standard in-game addon channels (`PARTY`, `INSTANCE_CHAT`, `RAID`, `GUILD`, `YELL`) with built-in chat throttling so it never impacts performance or latency.

![](https://media.forgecdn.net/attachments/description/null/description_effcf0d4-24ac-481d-97e6-4731e306d9c3.png)

## ![](https://media.forgecdn.net/attachments/2368/809/skarmbild-2026-12-10-000247-png.png)

## <span style="color:#f3c64f">Slash Commands</span>

*   **`/gs`** or **`/goodstanding`** — Open the GoodStanding Ledger to view your personal stats, recent runs, server leaderboard, and settings.
*   **`/gs settings`** — Open the Settings tab to configure card duration, sound, minimap icon, UI skinning, and live previews.
*   **`/gs test`** — Preview the End-of-Run Commendation Popup with sample party members.
*   **`/gs card`** — Preview your live 3D Commendation Card toast (`skilled`, `helpful`, `chill`, `leader`, or `all`).
*   **`/gs duration <1-15>`** — Set how many seconds Commendation Cards stay on screen (default `3`).
*   **`/gs minimap`** — Toggle the minimap shield icon.
*   **`/gs prune`** — Clean up records older than 180 days to keep `SavedVariables` lightweight.

***

## <span style="color:#f3c64f">Supported Versions &amp; Installation</span>

*   **Retail:** `_retail_\Interface\AddOns\`
*   **WoW: Forever:** `_forever_\Interface\AddOns\`

1.  Install via the **CurseForge App** or extract the **`GoodStanding`** folder into your `_retail_\Interface\AddOns\` or `_forever_\Interface\AddOns\` directory.
2.  Restart World of Warcraft and ensure **GoodStanding** is enabled in your AddOns list.
