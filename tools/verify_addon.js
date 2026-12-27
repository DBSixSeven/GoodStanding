const fs = require("fs");
const path = require("path");

const WORKSPACE = path.resolve(__dirname, "..");
const REQUIRED_FILES = [
    "GoodStanding.toc",
    "CardToast.lua",
    "Core.lua",
    "Skin.lua",
    "Database.lua",
    "Sync.lua",
    "Tracker.lua",
    "Tooltip.lua",
    "Settings.lua",
    "UI.lua",
    "Minimap.lua",
    "CHANGELOG.md",
    "LICENSE",
    ".luarc.json",
    ".pkgmeta",
    "Media",
    "tools",
];

const EXPECTED_LUA_ORDER = [
    "CardToast.lua",
    "Core.lua",
    "Skin.lua",
    "Database.lua",
    "Sync.lua",
    "Tracker.lua",
    "Tooltip.lua",
    "Settings.lua",
    "UI.lua",
    "Minimap.lua",
];

const EXPECTED_MEDIA = new Set([
    "icon.tga",
    "card_skilled.tga",
    "card_helpful.tga",
    "card_chill.tga",
    "card_leader.tga",
]);

const errors = [];

for (const req of REQUIRED_FILES) {
    if (!fs.existsSync(path.join(WORKSPACE, req))) {
        errors.push(`Missing required file/directory: ${req}`);
    }
}

const tocContent = fs.readFileSync(path.join(WORKSPACE, "GoodStanding.toc"), "utf8");
const tocLines = tocContent.split(/\r?\n/).map((l) => l.trim());
if (!tocLines.includes("## Interface: 120200, 120107, 16001")) {
    errors.push("GoodStanding.toc missing '## Interface: 120200, 120107, 16001'");
}
if (!tocLines.includes("## SavedVariables: GoodStandingDB")) {
    errors.push("GoodStanding.toc missing '## SavedVariables: GoodStandingDB'");
}

const tocVerMatch = tocContent.match(/^## Version:\s*(.+)$/m);
const coreSrc = fs.readFileSync(path.join(WORKSPACE, "Core.lua"), "utf8");
const coreVerMatch = coreSrc.match(/GS\.VERSION\s*=\s*"([^"]+)"/);
if (!tocVerMatch || !coreVerMatch) {
    errors.push("Missing version in GoodStanding.toc or Core.lua");
} else if (tocVerMatch[1].trim() !== coreVerMatch[1].trim()) {
    errors.push(`Version mismatch: GoodStanding.toc=${tocVerMatch[1].trim()} != Core.lua=${coreVerMatch[1].trim()}`);
}

const tocLua = tocLines.filter((l) => l && !l.startsWith("#"));
if (JSON.stringify(tocLua) !== JSON.stringify(EXPECTED_LUA_ORDER)) {
    errors.push(`GoodStanding.toc load order mismatch: ${JSON.stringify(tocLua)}`);
}
for (const relPath of tocLua) {
    const diskPath = path.join(WORKSPACE, relPath.replace(/\\/g, path.sep));
    if (!fs.existsSync(diskPath)) {
        errors.push(`TOC entry missing on disk: ${relPath}`);
    }
}

function stripLuaCommentsAndStrings(src, filename) {
    let out = "";
    let i = 0;
    const n = src.length;
    let line = 1;
    while (i < n) {
        const ch = src[i];
        if (ch === "\n") {
            line++;
            out += "\n";
            i++;
        } else if (src.slice(i, i + 2) === "--") {
            const m = src.slice(i).match(/^--\[(=*)\[/);
            if (m) {
                const endPat = "]" + m[1] + "]";
                const endIdx = src.indexOf(endPat, i + m[0].length);
                if (endIdx === -1) {
                    errors.push(`${filename}: Unclosed long comment at line ${line}`);
                    return "";
                }
                const chunk = src.slice(i, endIdx + endPat.length);
                const nl = (chunk.match(/\n/g) || []).length;
                out += "\n".repeat(nl);
                line += nl;
                i = endIdx + endPat.length;
            } else {
                const endIdx = src.indexOf("\n", i);
                i = endIdx === -1 ? n : endIdx;
            }
        } else if (ch === "'" || ch === '"') {
            const quote = ch;
            i++;
            let closed = false;
            while (i < n) {
                if (src[i] === "\\") {
                    i += 2;
                    continue;
                }
                if (src[i] === "\n") {
                    errors.push(`${filename}: Unclosed string at line ${line}`);
                    break;
                }
                if (src[i] === quote) {
                    closed = true;
                    i++;
                    break;
                }
                i++;
            }
            if (!closed) {
                errors.push(`${filename}: Unclosed string literal near line ${line}`);
            }
            out += " STR ";
        } else if (ch === "[") {
            const m = src.slice(i).match(/^\[(=*)\[/);
            if (m) {
                const endPat = "]" + m[1] + "]";
                const endIdx = src.indexOf(endPat, i + m[0].length);
                if (endIdx === -1) {
                    errors.push(`${filename}: Unclosed long string at line ${line}`);
                    return "";
                }
                const chunk = src.slice(i, endIdx + endPat.length);
                const nl = (chunk.match(/\n/g) || []).length;
                out += " STR " + "\n".repeat(nl);
                line += nl;
                i = endIdx + endPat.length;
            } else {
                out += ch;
                i++;
            }
        } else {
            out += ch;
            i++;
        }
    }
    return out;
}

function checkLuaFile(filename) {
    const src = fs.readFileSync(path.join(WORKSPACE, filename), "utf8");

    if (src.includes("WOW_PROJECT_CLASSIC")) {
        errors.push(`${filename}: Forbidden WOW_PROJECT_CLASSIC gating found`);
    }
    if (src.includes("C_TooltipInfo")) {
        errors.push(`${filename}: Forbidden Retail-only C_TooltipInfo found`);
    }
    if (/\bMouseIsOver\s*\(/.test(src)) {
        errors.push(`${filename}: Deprecated global MouseIsOver() found (use :IsMouseOver())`);
    }
    if (/local\s+addonName\s*,\s*GS\s*=\s*\.\.\./.test(src) && (src.match(/\baddonName\b/g) || []).length <= 1) {
        errors.push(`${filename}: Unused local addonName`);
    }
    if (/(?<!\.)\bIsAddOnLoaded\b/.test(src)) {
        errors.push(`${filename}: Deprecated global IsAddOnLoaded found`);
    }
    if (/\btable\.unpack\b/.test(src)) {
        errors.push(`${filename}: Deprecated/Lua5.2+ table.unpack reference found`);
    }
    for (const tmpl of ["InterfaceOptionsCheckButtonTemplate", "OptionsSliderTemplate"]) {
        if (src.includes(tmpl)) {
            errors.push(`${filename}: Deprecated XML template '${tmpl}' found`);
        }
    }
    const cfMatches = [...src.matchAll(/CreateFrame\([^,]+,\s*"([^"]+)"/g)].map((m) => m[1]);
    for (const frameName of cfMatches) {
        if (frameName !== "GoodStandingMainFrame" && frameName !== "LibDBIcon10_GoodStanding") {
            errors.push(`${filename}: Unnecessary global frame name '${frameName}'`);
        }
    }
    if ((filename === "Sync.lua" || filename === "CardToast.lua") && /table\.remove\([^,]+,\s*1\)/.test(src)) {
        errors.push(`${filename}: O(N) table.remove(..., 1) found in queue`);
    }
    const srcLines = src.split(/\r?\n/);
    for (let li = 0; li < srcLines.length; li++) {
        const lm = srcLines[li].match(/^\s*local\s+([A-Za-z_][A-Za-z0-9_]*)\s*=/);
        if (lm && lm[1] !== "_") {
            const vName = lm[1];
            const cnt = (src.match(new RegExp("\\b" + vName + "\\b", "g")) || []).length;
            if (cnt <= 1) {
                errors.push(`${filename}:L${li + 1} unused local '${vName}'`);
            }
        }
    }

    const cleaned = stripLuaCommentsAndStrings(src, filename);
    if (cleaned.includes("//")) {
        errors.push(`${filename}: Lua 5.3+ floor division '//' found`);
    }

    const stack = [];
    const pairs = { "(": ")", "[": "]", "{": "}" };
    const closing = { ")": "(", "]": "[", "}": "{" };
    for (const ch of cleaned) {
        if (pairs[ch]) {
            stack.push(ch);
        } else if (closing[ch]) {
            if (!stack.length || stack[stack.length - 1] !== closing[ch]) {
                errors.push(`${filename}: Mismatched bracket '${ch}'`);
                break;
            }
            stack.pop();
        }
    }
    if (stack.length) {
        errors.push(`${filename}: Unclosed brackets ${JSON.stringify(stack)}`);
    }

    const tokens = [];
    const lines = cleaned.split("\n");
    for (let ln = 0; ln < lines.length; ln++) {
        const lineTokens = lines[ln].match(/\b[A-Za-z_][A-Za-z0-9_]*\b|\.\.\.|\d+(?:\.\d+)?|[.:]/g) || [];
        for (const t of lineTokens) tokens.push({ tok: t, line: ln + 1 });
    }
    const blockStack = [];
    for (let i = 0; i < tokens.length; i++) {
        const { tok, line } = tokens[i];
        const prev = i > 0 ? tokens[i - 1].tok : "";
        if (prev === "." || prev === ":") continue;

        if (tok === "function" || tok === "if" || tok === "for" || tok === "while" || tok === "repeat") {
            blockStack.push({ tok, line });
        } else if (tok === "do") {
            const top = blockStack[blockStack.length - 1];
            if (top && (top.tok === "for" || top.tok === "while")) {
                top.tok = top.tok + "_do";
            } else {
                blockStack.push({ tok: "do", line });
            }
        } else if (tok === "end") {
            if (!blockStack.length) {
                errors.push(`${filename}: Extra 'end' keyword at line ${line}`);
                break;
            }
            const top = blockStack.pop();
            if (top.tok === "repeat") {
                errors.push(`${filename}: 'repeat' at line ${top.line} closed with 'end' at line ${line}`);
                break;
            }
        } else if (tok === "until") {
            if (!blockStack.length || blockStack[blockStack.length - 1].tok !== "repeat") {
                errors.push(`${filename}: 'until' without matching 'repeat' at line ${line}`);
                break;
            }
            blockStack.pop();
        }
    }
    if (blockStack.length) {
        errors.push(`${filename}: Unclosed Lua blocks: ${JSON.stringify(blockStack)}`);
    }
}

for (const f of EXPECTED_LUA_ORDER) {
    checkLuaFile(f);
}

const actualMedia = new Set(fs.readdirSync(path.join(WORKSPACE, "Media")));
if (JSON.stringify([...EXPECTED_MEDIA].sort()) !== JSON.stringify([...actualMedia].sort())) {
    errors.push(`Media files mismatch: ${JSON.stringify([...actualMedia])}`);
}

for (const tgaName of EXPECTED_MEDIA) {
    const buf = fs.readFileSync(path.join(WORKSPACE, "Media", tgaName));
    const isIcon = tgaName === "icon.tga";
    const expW = isIcon ? 128 : 256;
    const expH = isIcon ? 128 : 512;
    const expSize = 18 + expW * expH * 4;
    if (buf.length !== expSize) {
        errors.push(`${tgaName}: unexpected byte size ${buf.length} != ${expSize}`);
    } else if (buf[2] !== 2 || buf.readUInt16LE(12) !== expW || buf.readUInt16LE(14) !== expH || buf[16] !== 32) {
        errors.push(`${tgaName}: invalid TGA header`);
    }
}

// Optional Locales/ key + format specifier sync check
const localesDir = path.join(WORKSPACE, "Locales");
if (fs.existsSync(localesDir)) {
    const localeFiles = fs.readdirSync(localesDir).filter((f) => f.endsWith(".lua") && f !== "Locales.lua");
    if (localeFiles.length > 0) {
        const parseLocaleKeys = (filePath) => {
            const txt = fs.readFileSync(filePath, "utf8");
            const map = new Map();
            const re = /L\[(["'])(.*?)\1\]\s*=\s*(["'])(.*?)\3/g;
            let m;
            while ((m = re.exec(txt)) !== null) {
                map.set(m[2], m[4]);
            }
            return map;
        };
        const baseFile = localeFiles.find((f) => f === "enUS.lua") || localeFiles[0];
        const baseMap = parseLocaleKeys(path.join(localesDir, baseFile));
        const fmtSpec = (s) => (s.match(/%(?:\d+\$)?[-+ #0]*\d*(?:\.\d+)?[sdifuxXo]/g) || []).join(",");
        for (const lf of localeFiles) {
            if (lf === baseFile) continue;
            const curMap = parseLocaleKeys(path.join(localesDir, lf));
            for (const [k, v] of baseMap.entries()) {
                if (!curMap.has(k)) {
                    errors.push(`Locales/${lf}: missing key '${k}'`);
                } else if (fmtSpec(v) !== fmtSpec(curMap.get(k))) {
                    errors.push(`Locales/${lf}: format specifier mismatch for '${k}'`);
                }
            }
        }
    }
}

const checks = [
    ["Core.lua", ["1209600", "180 * 86400", "900", "SKILLED", "HELPFUL", "CHILL", "LEADER", "/gs", "/goodstanding", "icon.tga", "card_skilled.tga", "GetFlavorLabel", "SetClassIcon", "IsSecret", "pendingCommendations"]],
    ["Skin.lua", ["DaylightUI", "FlareUI", "FLAREUI", "ElvUI", "EllesmereUI", "GoodStandingSkinAPI", "CreateButton", "CreateCheckBox", "NineSlice"]],
    ["Database.lua", ["Guildmates cannot commend each other to prevent boosting.", "SELF_VOTE", "GUILD_RUN", "SAME_GUILD", "SAME_DUNGEON", "COOLDOWN", "FREQUENT_TEAMMATE", "SELF_REPORTED", "PENDING_CORROBORATION"]],
    ["Tooltip.lua", ["TooltipDataProcessor", "OnTooltipSetUnit", "No eligible voters yet", "No runs logged yet", "IsSecret"]],
    ["Sync.lua", ["RegisterAddonMessagePrefix", "SendAddonMessage", "250", "PING", "PONG", "HELLO", "REQ", "OnCommendationReceived", "IsSecret", "ResolvePartySenderGUID"]],
    ["Tracker.lua", ["BOSS_KILL", "ENCOUNTER_END", "IsInInstance", "MIN_RUN_SECONDS", "LFG_COMPLETION_REWARD", "CHALLENGE_MODE_COMPLETED"]],
    ["Settings.lua", ["RegisterVerticalLayoutCategory", "RegisterAddOnSetting", "CreateCheckbox", "CreateSlider", "CreateDropdown", "OpenToCategory"]],
    ["CardToast.lua", ["playerNameText", "vouchText", "countText", "commended you", "PreviewCard", "SMOOTH & SKILLED"]],
    ["UI.lua", ["BasicFrameTemplateWithInset", "PanelTabButtonTemplate", "GoodStanding — Run Complete", "ShowTestPopup", "POPUP_TIMEOUT_SECONDS", "GetFlavorLabel"]],
    ["Minimap.lua", ["LibDBIcon-1.0", "LibDataBroker-1.1", "LibDBIcon10_GoodStanding", "ICON_PATH"]],
];

for (const [file, reqs] of checks) {
    const content = fs.readFileSync(path.join(WORKSPACE, file), "utf8");
    for (const r of reqs) {
        if (!content.includes(r)) {
            errors.push(`${file} missing expected token/text: ${r}`);
        }
    }
}

const tipSrc = fs.readFileSync(path.join(WORKSPACE, "Tooltip.lua"), "utf8");
if (tipSrc.includes("_gsLineAdded")) {
    errors.push("Tooltip.lua still writes _gsLineAdded onto GameTooltip (use weak table instead)");
}

if (errors.length) {
    console.error("VERIFICATION FAILED:");
    for (const e of errors) console.error(" -", e);
    process.exit(1);
}

console.log(`VERIFICATION PASSED (v${tocVerMatch[1].trim()}): All files present, Retail+Forever TOC valid, Lua 5.1 syntax/blocks balanced, and all checks passed.`);
