import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Multi-mode Omarchy corner companion (Sweep | Dev | Doctor | Focus)
// + Hyprland-tiled multi-select results window + keyboard arrow navigation + visual folder browser.
// Keybind: SUPER + SHIFT + C (omarchy-shell shell toggle io.github.youssofashraf.omarchy-bot)
Item {
  id: root

  property var shell: null
  property var manifest: null

  property bool opened: false
  // Bot UI state: "thinking" | "scanning" | "sniffing" | "presenting" | "cleaning" | "celebrating" | "petted" | "sleepy" | "editing"
  property string botState: "thinking"
  // Active bot mode: "sweep" | "dev" | "doctor" | "focus" | "plugins" | "agents"
  property string botMode: "sweep"
  readonly property var modeOrder: ["sweep", "dev", "doctor", "focus", "plugins", "agents"]

  // Plugins & AI Agents launcher state
  property var installedPlugins: []
  property string pluginFilter: ""
  property string pluginScope: "all"   // "all" | "thirdparty" | "builtin"
  property var installedAgents: []
  property var pendingAgentChoice: null
  property int agentChoiceIdx: 0
  property string launchToast: ""

  // Keyboard selection cursor inside bot menu
  property int menuIndex: 0

  property string activeCategory: ""
  property string activeCategoryLabel: ""
  property string activeCustomScanCmd: ""
  property string activeCustomRemoveCmd: ""
  property string activeCustomPermCmd: ""
  property bool resultsVisible: false

  // Live mouse/keyboard tracking fed from ResultsView
  property bool trackingMouse: false
  property real trackX: 0
  property real trackY: 0
  property bool cleanAnimPending: false
  property string hypeHeadline: ""
  property string petQuip: ""
  property int petQuipIdx: 0

  readonly property var petQuips: [
    "Hehe, that tickles! Ready to eat some GBs?",
    "Feed me node_modules and stale Docker images!",
    "Try Left/Right arrows to switch Sweep, Dev, Doctor & Focus!",
    "Every GB swept levels up your Disk Rank!",
    "Click 'Sniff biggest mess!' for instant dopamine!"
  ]

  // Mini Pet Mode (collapses bubble, keeps tiny animated bot in corner without stealing keyboard focus)
  property bool pinnedMini: false
  property bool questsOpen: false
  property string globalQuery: ""

  // Session Combo Multiplier (climbs x1 -> x5 on rapid sweeps!)
  property int sessionCombo: 0
  property int pendingBossCount: 0

  // ---- Persistent Customizable Settings (~/.config/omarchy/stale-bot.json) ----
  property string corner: "bottom-right"
  property real botScale: 1.0
  property string botName: "Omarchy Bot"
  property string accentOverride: ""
  property string wardrobe: "auto"       // "auto" | "classic" | "shades" | "cats" | "crown" | "wizard" | "halo"
  property string personality: "buddy"   // "buddy" | "janitor" | "cyber" | "zen"
  property bool soundEnabled: true
  property int largeFileMinMb: 100
  property int staleDays: 30
  property string projectDirs: "~/Projects,~/Work"
  property string largeFileDirs: "~"
  property string dupDirs: "~/Downloads,~/Documents,~/Pictures,~/Videos"
  property string scheduleMode: "off"
  property int lowDiskGb: 25
  property bool breakWaveEnabled: false
  property var hiddenCategories: ({})
  property var customTargets: []
  property var pinnedCommands: [
    { id: "p1", label: "Restart Omarchy Shell", cmd: "omarchy restart shell" },
    { id: "p2", label: "Docker Running Containers", cmd: "xdg-terminal-exec -e bash -lc 'docker ps -a; read -p \"Press Enter...\"'" },
    { id: "p3", label: "Disk Usage Summary", cmd: "xdg-terminal-exec -e bash -lc 'df -h; read -p \"Press Enter...\"'" }
  ]

  // Focus Mode Sprint Timer state
  property bool focusRunning: false
  property int focusTotalSec: 1500
  property int focusRemainingSec: 1500
  property string focusToast: ""
  property string newPinLabel: ""
  property string newPinCmd: ""

  // Folder browser state (for visual folder targeting)
  property var homeFolders: []
  property string browseCurrent: "~"
  property string browseParent: "~"
  property bool browseCanGoUp: false
  property var browseFolders: []

  // Edit-me drafts
  property int editTab: 0
  property string savedCorner: "bottom-right"
  property real savedBotScale: 1.0
  property string savedAccentOverride: ""
  property string savedWardrobe: "auto"
  property string draftCorner: "bottom-right"
  property real draftBotScale: 1.0
  property string draftBotName: "Omarchy Bot"
  property string draftAccentOverride: ""
  property string draftWardrobe: "auto"
  property string draftPersonality: "buddy"
  property bool draftSoundEnabled: true
  property string draftMinMb: "100"
  property string draftStaleDays: "30"
  property string draftProjectDirs: "~/Projects,~/Work"
  property string draftScheduleMode: "off"
  property int draftLowDiskGb: 25
  property var draftHiddenCategories: ({})
  property var draftCustomTargets: []
  property string newCustomLabel: ""
  property string newCustomScanCmd: ""
  property string newCustomRemCmd: ""

  // ---- Gamification Stats + Live System Pulse + Daily Quests + Trophies + Quick Rail ----
  property int xp: 0
  property int level: 1
  property string rank: "Rookie Sweeper"
  property int floorXp: 0
  property int nextLevelXp: 150
  property string totalFreedHuman: "0 B"
  property int totalCleanedItems: 0
  property int streakDays: 0
  property int diskFreeGb: 0
  property int diskTotalGb: 1
  property int diskCleanScore: 60
  property int ramPct: 0
  property real ramUsedGb: 0
  property real ramTotalGb: 1
  property int cpuPct: 0
  property string timeOfDay: "day"
  property string alertType: ""
  property string alertText: ""
  property var quests: []
  property int questsDone: 0
  property int questsTotal: 3
  property var trophies: []
  property int trophiesUnlocked: 0
  property int trophiesTotal: 7
  property var quickRail: []
  property var favoriteKeys: []

  function voicePrompt() {
    var p = root.personality || "buddy"
    if (root.botState === "petted" && root.petQuip !== "") return root.petQuip
    if (root.botMode === "agents" && root.pendingAgentChoice !== null) {
      return "Launch " + root.pendingAgentChoice.name + " as Desktop or CLI?"
    }
    var map = {
      buddy: {
        sweep: strings.t("prompt"),
        dev: strings.t("prompt.dev"),
        doctor: strings.t("prompt.doctor"),
        focus: strings.t("prompt.focus"),
        plugins: strings.t("prompt.plugins"),
        agents: strings.t("prompt.agents")
      },
      janitor: {
        sweep: "Alright, what mess did you leave behind today ?",
        dev: "Which runaway dev process do I need to evict ?",
        doctor: "Let's see what broke while you weren't looking...",
        focus: "Lock in, stop tab-hopping, pick a sprint!",
        plugins: "Which plugin do you want me to drag open ?",
        agents: "Summoning the AI interns — who's on shift ?"
      },
      cyber: {
        sweep: "SELECT TARGET SECTOR FOR PURGE //",
        dev: "DIAGNOSTIC RADAR ONLINE — SELECT VECTOR //",
        doctor: "SYSTEM INTEGRITY PROBE READY //",
        focus: "NEURAL FOCUS PROTOCOL ARMED //",
        plugins: "SHELL MODULE MATRIX — SELECT MODULE //",
        agents: "AI NEURAL LINK — SELECT AGENT NODE //"
      },
      zen: {
        sweep: "A light disk brings a calm mind. What shall we release ?",
        dev: "Observe your running processes with clarity.",
        doctor: "Let us gently check your system's harmony.",
        focus: "Breathe deeply and begin a mindful sprint.",
        plugins: "Which tool calls to you in this moment ?",
        agents: "Choose the AI companion for your next creation."
      }
    }
    var pack = map[p] || map.buddy
    return pack[root.botMode] || pack.sweep
  }

  function voiceLine(kind) {
    var p = root.personality || "buddy"
    if (kind === "hereYouAre") {
      if (p === "janitor") return "there's the mess!"
      if (p === "cyber") return "TARGET LOCKED //"
      if (p === "zen") return "behold, with clarity"
      return strings.t("hereYouAre")
    }
    if (kind === "cleaning") {
      if (p === "janitor") return "taking out the trash!"
      if (p === "cyber") return "PURGING SECTORS..."
      if (p === "zen") return "releasing clutter..."
      return strings.t("cleaning")
    }
    if (kind === "celebrating") {
      if (p === "janitor") return "finally spotless!"
      if (p === "cyber") return "PURGE COMPLETE //"
      if (p === "zen") return "peace restored."
      return strings.t("celebrating")
    }
    return ""
  }

  function nextPetQuip() {
    var p = root.personality || "buddy"
    var sets = {
      buddy: [
        "Hehe, that tickles! Ready to eat some GBs?",
        "Feed me node_modules and stale Docker images!",
        "Try / to fuzzy-jump across scans, plugins & AI agents!",
        "Complete daily quests to unlock Wardrobe hats!",
        "Pin me to the corner for Mini Pet Mode!"
      ],
      janitor: [
        "Hey! Watch the vacuum hose!",
        "4 GB of build cache? Bold lifestyle choice.",
        "I don't work for free — feed me XP!",
        "Stop poking me and sweep those Downloads!"
      ],
      cyber: [
        "TACTILE INPUT REGISTERED. +5 XP ALLOCATED.",
        "ALL 6 MODULES NOMINAL. READY FOR DEPLOYMENT.",
        "TIP: PRESS / FOR UNIVERSAL COMMAND JUMP."
      ],
      zen: [
        "Gentleness earns +5 XP.",
        "Even a single deleted cache lightens the drive.",
        "Pin me softly in the corner while you focus."
      ]
    }
    var arr = sets[p] || sets.buddy
    var q = arr[root.petQuipIdx % arr.length]
    root.petQuipIdx++
    return q
  }

  function timeBadgeText() {
    if (root.timeOfDay === "night") return "Late-night shipping"
    if (root.timeOfDay === "morning") return "Morning boost"
    if (root.timeOfDay === "evening") return "Evening wind-down"
    return ""
  }

  function isFavorited(key) {
    return (root.favoriteKeys || []).indexOf(key) >= 0
  }

  // ---- Results State ----
  property var resultItems: []
  property string resultTitle: ""
  property string resultNote: ""
  property string resultError: ""
  property int resultKeptCount: 0
  property bool scanning: false
  property bool actionBusy: false
  property string actionBusyLabel: ""
  property string statusMessage: ""
  property bool statusIsError: false
  property var previewCommands: []
  property bool previewLoading: false
  property int previewSeq: 0
  property string previewLoadedAction: ""
  property string previewLoadedSignature: ""
  property var previewLoadedItems: []
  property var queuedPreview: null

  function clearPreview() {
    root.previewSeq++
    root.queuedPreview = null
    root.previewLoading = false
    root.previewCommands = []
    root.previewLoadedAction = ""
    root.previewLoadedSignature = ""
    root.previewLoadedItems = []
  }

  function startPreviewRequest(req) {
    if (!req) return
    previewProc.reqSeq = req.seq
    previewProc.reqAction = req.mode
    previewProc.reqSignature = req.signature
    previewProc.reqItems = req.items
    previewProc.command = [
      "bash", root.actionScript,
      root.activeCategory, "preview-" + req.mode,
      req.payloadJson,
      root.activeCustomRemoveCmd, root.activeCustomPermCmd
    ]
    previewProc.running = true
  }

  readonly property bool isTopCorner: corner === "top-left" || corner === "top-right"
  readonly property bool isLeftCorner: corner === "top-left" || corner === "bottom-left"

  readonly property string pluginDir: Qt.resolvedUrl(".").toString().replace(/^file:\/\//, "")
  readonly property string scanScript: pluginDir + "scripts/scan.sh"
  readonly property string actionScript: pluginDir + "scripts/action.sh"
  readonly property string statsScript: pluginDir + "scripts/stats.sh"
  readonly property string soundScript: pluginDir + "scripts/sound.sh"
  readonly property string monitorScript: pluginDir + "scripts/monitor.sh"
  readonly property string foldersScript: pluginDir + "scripts/folders.sh"
  readonly property string launcherScript: pluginDir + "scripts/launcher.sh"
  readonly property string configPath: Quickshell.env("HOME") + "/.config/omarchy/stale-bot.json"

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  readonly property color bg: Commons.Color.popups.background
  readonly property color fg: Commons.Color.popups.text
  readonly property color subtleFg: Util.alpha(fg, 0.62)
  readonly property color accent: (accentOverride && accentOverride.length >= 4)
                                  ? accentOverride : Commons.Color.accent
  readonly property color danger: Commons.Color.urgent
  readonly property var borderSpec: Border.surfaceSpec("popups", "border", accent, Math.max(1, Style.space(2)))
  readonly property string fontFamily: Style.font.family

  readonly property var builtinCategories: [
    { key: "large-files",       icon: "\u{F0214}", labelKey: "opt.largeFiles" },
    { key: "apps",              icon: "\u{F003B}", labelKey: "opt.apps" },
    { key: "docker-images",     icon: "\u{F0868}", labelKey: "opt.dockerImages" },
    { key: "docker-containers", icon: "\u{F03D6}", labelKey: "opt.dockerContainers" },
    { key: "docker-volumes",    icon: "\u{F01BC}", labelKey: "opt.dockerVolumes" },
    { key: "projects",          icon: "\u{F024B}", labelKey: "opt.projects" },
    { key: "omarchy-plugins",   icon: "\u{F0431}", labelKey: "opt.omarchyPlugins" },
    { key: "build-artifacts",   icon: "\u{F0196}", labelKey: "opt.buildArtifacts" },
    { key: "dev-caches",        icon: "\u{F02C5}", labelKey: "opt.devCaches" },
    { key: "downloads-trash",   icon: "\u{F01DA}", labelKey: "opt.downloadsTrash" }
  ]

  readonly property var devCategories: [
    { key: "dev-ports",        icon: "\u{F0318}", labelKey: "dev.ports" },
    { key: "dev-hogs",         icon: "\u{F035B}", labelKey: "dev.hogs" },
    { key: "dev-docker-live",  icon: "\u{F0868}", labelKey: "dev.dockerLive" },
    { key: "dev-git-dirty",    icon: "\u{F02A2}", labelKey: "dev.gitDirty" },
    { key: "dev-git-branches", icon: "\u{F062C}", labelKey: "dev.gitBranches" }
  ]

  readonly property var doctorCategories: [
    { key: "doc-services",   icon: "\u{F0493}", labelKey: "doc.services" },
    { key: "doc-duplicates", icon: "\u{F018F}", labelKey: "doc.duplicates" },
    { key: "doc-health",     icon: "\u{F02D1}", labelKey: "doc.health" }
  ]

  // Universal instant search across ALL 6 modes (Sweep, Dev, Doctor, Focus, Plugins, Agents)
  readonly property var universalResults: {
    var q = (globalQuery || "").trim().toLowerCase()
    if (q === "") return []
    var out = []
    function matchStr(s) { return String(s || "").toLowerCase().indexOf(q) >= 0 }

    // 1) AI Agents (including direct Desktop & CLI entries when both exist!)
    var alist = installedAgents || []
    for (var a = 0; a < alist.length; a++) {
      var ag = alist[a]
      if (matchStr(ag.name + " " + ag.id + " agent ai desktop cli")) {
        if (ag.hasDesktop && ag.hasCli && (q.indexOf("desk") >= 0 || q.indexOf("cli") >= 0)) {
          if (q.indexOf("desk") >= 0) out.push({ key: "uag:d:" + ag.id, agent: ag, forceAgentMode: "desktop", icon: "\u{F0379}", label: ag.name + " (Desktop)", badge: "Desktop", isAgent: true, isHighlight: true })
          if (q.indexOf("cli") >= 0) out.push({ key: "uag:c:" + ag.id, agent: ag, forceAgentMode: "cli", icon: "\u{F018D}", label: ag.name + " (CLI)", badge: "CLI", isAgent: true, isHighlight: true })
        } else {
          out.push({
            key: "uag:" + ag.id, agent: ag, icon: ag.icon || "\u2726", label: ag.name,
            badge: (ag.hasDesktop && ag.hasCli) ? "Desktop + CLI" : (ag.hasDesktop ? "Desktop" : "CLI"),
            isAgent: true, isHighlight: (ag.hasDesktop && ag.hasCli)
          })
        }
      }
    }
    // 2) Focus sprints (e.g. "25m", "sprint", "focus")
    var sprints = [15, 25, 50]
    for (var sp = 0; sp < sprints.length; sp++) {
      var mins = sprints[sp]
      if (matchStr(mins + "m focus sprint timer pomodoro")) {
        out.push({ key: "usprint:" + mins, sprintMinutes: mins, icon: "\u{F02CB}", label: "Start " + mins + "m Focus Sprint", badge: "Focus", isSprint: true })
      }
    }
    // 3) Sweep / Dev / Doctor targets
    if (matchStr("sniff biggest mess hog")) out.push({ key: "__sniff__", icon: "\u2726", label: strings.t("opt.sniff"), badge: "Sweep", isHighlight: true })
    for (var b = 0; b < builtinCategories.length; b++) {
      var bc = builtinCategories[b]; var bl = strings.t(bc.labelKey)
      if (matchStr(bl + " " + bc.key + " sweep clean")) out.push({ key: bc.key, icon: bc.icon, label: bl, badge: "Sweep" })
    }
    for (var d = 0; d < devCategories.length; d++) {
      var dc = devCategories[d]; var dl = strings.t(dc.labelKey)
      if (matchStr(dl + " " + dc.key + " dev")) out.push({ key: dc.key, icon: dc.icon, label: dl, badge: "Dev" })
    }
    for (var k = 0; k < doctorCategories.length; k++) {
      var kc = doctorCategories[k]; var kl = strings.t(kc.labelKey)
      if (matchStr(kl + " " + kc.key + " doctor health")) out.push({ key: kc.key, icon: kc.icon, label: kl, badge: "Doctor" })
    }
    // 4) Installed Plugins
    var plist = installedPlugins || []
    for (var p = 0; p < plist.length; p++) {
      var pl = plist[p]
      if (matchStr(pl.name + " " + pl.id + " " + pl.kindBadge + " plugin")) {
        out.push({ key: "uplg:" + pl.id, pluginId: pl.id, icon: pl.icon || "\u{F0431}", label: pl.name, badge: pl.kindBadge || "plugin", subBadge: !pl.enabled ? "off" : "", isPlugin: true })
      }
    }
    return out.slice(0, 30)
  }

  // Active list options for the currently selected mode (or Universal Search when typing!)
  readonly property var activeMenuOptions: {
    if ((globalQuery || "").trim() !== "") return universalResults
    var out = []
    if (botMode === "sweep") {
      out.push({ key: "__sniff__", icon: "\u2726", label: strings.t("opt.sniff"), isHighlight: true })
      for (var i = 0; i < builtinCategories.length; i++) {
        var b = builtinCategories[i]
        if (!hiddenCategories[b.key]) {
          out.push({ key: b.key, icon: b.icon, label: strings.t(b.labelKey), isCustom: false })
        }
      }
      var customs = customTargets || []
      for (var j = 0; j < customs.length; j++) {
        var c = customs[j]
        if (c && c.id && c.label && c.scanCmd) {
          out.push({
            key: "custom:" + c.id, icon: "\u{F018D}", label: c.label, isCustom: true,
            scanCmd: c.scanCmd, removeCmd: c.removeCmd || "", permCmd: c.permCmd || ""
          })
        }
      }
    } else if (botMode === "dev") {
      for (var d = 0; d < devCategories.length; d++) {
        out.push({ key: devCategories[d].key, icon: devCategories[d].icon, label: strings.t(devCategories[d].labelKey) })
      }
    } else if (botMode === "doctor") {
      for (var k = 0; k < doctorCategories.length; k++) {
        out.push({ key: doctorCategories[k].key, icon: doctorCategories[k].icon, label: strings.t(doctorCategories[k].labelKey) })
      }
    } else if (botMode === "plugins") {
      var q = (pluginFilter || "").trim().toLowerCase()
      var plist = installedPlugins || []
      for (var p = 0; p < plist.length; p++) {
        var pl = plist[p]
        if (pluginScope === "thirdparty" && pl.firstParty) continue
        if (pluginScope === "builtin" && !pl.firstParty) continue
        if (q !== "" && (pl.name + " " + pl.id + " " + pl.kindBadge).toLowerCase().indexOf(q) < 0) continue
        out.push({
          key: "plugin:" + pl.id,
          favKey: "plugin:" + pl.id,
          pluginId: pl.id,
          icon: pl.icon || "\u{F0431}",
          label: pl.name,
          badge: pl.kindBadge || "plugin",
          subBadge: !pl.enabled ? "off" : (!pl.firstParty ? "3rd" : ""),
          isPlugin: true
        })
      }
    } else if (botMode === "agents") {
      var alist = installedAgents || []
      for (var a = 0; a < alist.length; a++) {
        var ag = alist[a]
        var bTxt = (ag.hasDesktop && ag.hasCli) ? "Desktop + CLI" : (ag.hasDesktop ? "Desktop" : "CLI")
        out.push({
          key: "agent:" + ag.id,
          favKey: "agent:" + ag.id,
          agent: ag,
          icon: ag.icon || "\u2726",
          label: ag.name,
          badge: bTxt,
          isHighlight: (ag.hasDesktop && ag.hasCli),
          isAgent: true
        })
      }
    }
    return out
  }

  // Categories that support the inline Target-Folder Chip Bar & Drill-Down Folder Browser
  readonly property bool activeCategorySupportsFolders: {
    return activeCategory === "large-files"
        || activeCategory === "projects"
        || activeCategory === "build-artifacts"
        || activeCategory === "dev-git-dirty"
        || activeCategory === "dev-git-branches"
        || activeCategory === "doc-duplicates"
  }

  function dirsStringForCategory(cat) {
    if (cat === "large-files") return root.largeFileDirs || "~"
    if (cat === "doc-duplicates") return root.dupDirs || "~/Downloads,~/Documents,~/Pictures,~/Videos"
    return root.projectDirs || "~/Projects,~/Work"
  }

  function parseDirList(csv) {
    var out = []
    var parts = String(csv || "").split(",")
    for (var i = 0; i < parts.length; i++) {
      var s = parts[i].trim()
      if (s !== "" && out.indexOf(s) < 0) out.push(s)
    }
    return out
  }

  readonly property var activeCategoryFolders: parseDirList(dirsStringForCategory(activeCategory))

  function toggleCategoryFolder(folderPath) {
    var cat = root.activeCategory
    var list = parseDirList(dirsStringForCategory(cat))
    var idx = list.indexOf(folderPath)
    if (idx >= 0) {
      if (list.length > 1) list.splice(idx, 1)
    } else {
      // If switching from "~" to a specific folder in large-files, replace "~" cleanly
      if (cat === "large-files" && list.length === 1 && list[0] === "~" && folderPath !== "~") {
        list = [folderPath]
      } else {
        list.push(folderPath)
      }
    }
    var joined = list.join(",")
    if (cat === "large-files") root.largeFileDirs = joined
    else if (cat === "doc-duplicates") root.dupDirs = joined
    else root.projectDirs = joined
    root.saveConfig()
    root.startScan(root.activeCategory, root.activeCategoryLabel, root.activeCustomScanCmd, root.activeCustomRemoveCmd, root.activeCustomPermCmd)
  }

  function toggleDraftProjectFolder(folderPath) {
    var list = parseDirList(root.draftProjectDirs)
    var idx = list.indexOf(folderPath)
    if (idx >= 0) {
      if (list.length > 1) list.splice(idx, 1)
    } else {
      list.push(folderPath)
    }
    root.draftProjectDirs = list.join(",")
  }

  function switchModeDelta(delta) {
    var cur = modeOrder.indexOf(botMode)
    if (cur < 0) cur = 0
    var next = (cur + delta + modeOrder.length) % modeOrder.length
    botMode = modeOrder[next]
    menuIndex = 0
    pendingAgentChoice = null
    launchToast = ""
    if (botMode === "plugins") loadInstalledPlugins()
    if (botMode === "agents") loadInstalledAgents()
    wakeUp()
  }

  function selectMode(modeId) {
    botMode = modeId
    menuIndex = 0
    pendingAgentChoice = null
    launchToast = ""
    if (modeId === "plugins") loadInstalledPlugins()
    if (modeId === "agents") loadInstalledAgents()
    wakeUp()
    botStage.forceActiveFocus()
  }

  function moveMenu(delta) {
    var n = activeMenuOptions.length
    if (n === 0) return
    menuIndex = Math.max(0, Math.min(n - 1, menuIndex + delta))
    catListView.positionViewAtIndex(menuIndex, ListView.Contain)
    wakeUp()
  }

  function activateMenuItem(opt) {
    if (!opt) return
    if (opt.key === "__sniff__") { root.globalQuery = ""; root.startSniff(); return }
    if (opt.isSprint) { root.globalQuery = ""; root.botMode = "focus"; root.startFocusSprint(opt.sprintMinutes); return }
    if (opt.isPlugin) { root.globalQuery = ""; root.launchPlugin(opt.pluginId, opt.label); return }
    if (opt.isAgent) {
      root.globalQuery = ""
      if (opt.forceAgentMode) { root.launchAgent(opt.agent.id, opt.forceAgentMode, opt.agent.name); return }
      root.botMode = "agents"
      root.selectAgent(opt.agent)
      return
    }
    root.globalQuery = ""
    root.pickScanOption(opt)
  }

  function recordLaunchStat(kind, id, label, mode) {
    Quickshell.execDetached(["bash", root.statsScript, "launch", kind, id, label || id, mode || ""])
  }

  function toggleFavorite(kind, id, label) {
    statsProc.mode = "read"
    statsProc.command = ["bash", root.statsScript, "toggle-fav", kind, id, label || id, ""]
    statsProc.running = true
  }

  function launchQuickRailItem(item) {
    if (!item) return
    if (item.kind === "plugin") root.launchPlugin(item.id, item.label)
    else if (item.kind === "agent") {
      if (item.mode === "desktop" || item.mode === "cli") {
        root.launchAgent(item.id, item.mode, item.label)
      } else {
        for (var i = 0; i < root.installedAgents.length; i++) {
          if (root.installedAgents[i].id === item.id) { root.botMode = "agents"; root.selectAgent(root.installedAgents[i]); return }
        }
      }
    }
  }

  function loadInstalledPlugins() {
    if (pluginsListProc.running) return
    pluginsListProc.command = ["bash", root.launcherScript, "list-plugins"]
    pluginsListProc.running = true
  }

  function loadInstalledAgents() {
    if (agentsListProc.running) return
    agentsListProc.command = ["bash", root.launcherScript, "list-agents"]
    agentsListProc.running = true
  }

  function launchPlugin(pluginId, label) {
    if (!pluginId || launchActionProc.running) return
    wakeUp()
    root.launchToast = "Opening " + (label || pluginId) + "..."
    avatar.pulseSelect()
    avatar.triggerReward("OPEN!")
    root.recordLaunchStat("plugin", pluginId, label || pluginId, "")
    launchActionProc.command = ["bash", root.launcherScript, "open-plugin", pluginId]
    launchActionProc.running = true
  }

  function selectAgent(agent) {
    if (!agent) return
    wakeUp()
    if (agent.hasDesktop && agent.hasCli) {
      root.pendingAgentChoice = agent
      root.agentChoiceIdx = 0
      root.launchToast = ""
      avatar.pulseSelect()
      botStage.forceActiveFocus()
      return
    }
    if (agent.hasDesktop) root.launchAgent(agent.id, "desktop", agent.name)
    else if (agent.hasCli) root.launchAgent(agent.id, "cli", agent.name)
  }

  function launchAgent(agentId, mode, label) {
    if (!agentId || launchActionProc.running) return
    wakeUp()
    root.pendingAgentChoice = null
    root.launchToast = "Launching " + (label || agentId) + " (" + (mode === "desktop" ? "Desktop" : "CLI") + ")..."
    avatar.pulseSelect()
    avatar.triggerReward(mode === "desktop" ? "DESKTOP!" : "CLI!")
    root.recordLaunchStat("agent", agentId, label || agentId, mode)
    launchActionProc.command = ["bash", root.launcherScript, "open-agent", agentId, mode]
    launchActionProc.running = true
  }

  function formatCountdown(sec) {
    var m = Math.floor(Math.max(0, sec) / 60)
    var s = Math.max(0, sec) % 60
    return (m < 10 ? "0" : "") + m + ":" + (s < 10 ? "0" : "") + s
  }

  function startFocusSprint(minutes) {
    root.focusTotalSec = minutes * 60
    root.focusRemainingSec = minutes * 60
    root.focusRunning = true
    root.focusToast = "Focus sprint started (" + minutes + "m) — you've got this!"
    avatar.triggerReward("FOCUS " + minutes + "m!")
  }

  function runPinnedCommand(item) {
    if (!item || !item.cmd) return
    Quickshell.execDetached(["bash", "-lc", item.cmd])
    root.focusToast = "Ran: " + item.label
    avatar.pulseSelect()
  }

  function humanBytes(b) {
    if (!b || b <= 0) return "0 B"
    if (b >= 1073741824) return (b / 1073741824).toFixed(1) + " GB"
    if (b >= 1048576) return (b / 1048576).toFixed(1) + " MB"
    if (b >= 1024) return (b / 1024).toFixed(1) + " KB"
    return Math.round(b) + " B"
  }

  // ---- Config Persistence ----
  FileView {
    id: cfgFile
    path: root.configPath
    preload: false
    printErrors: false
    onLoaded: root.parseConfig(text())
  }
  Process { id: saveCfgProc }

  function loadConfig() { cfgFile.reload() }

  function parseConfig(raw) {
    if (!raw) return
    try {
      var c = JSON.parse(raw)
      if (c.corner === "top-left" || c.corner === "top-right" || c.corner === "bottom-left" || c.corner === "bottom-right") root.corner = c.corner
      if (Number(c.botScale) >= 0.7 && Number(c.botScale) <= 1.4) root.botScale = Number(c.botScale)
      if (typeof c.botName === "string" && c.botName.trim() !== "") root.botName = c.botName.trim().slice(0, 28)
      if (typeof c.accentOverride === "string") root.accentOverride = c.accentOverride.trim()
      if (typeof c.wardrobe === "string" && c.wardrobe.trim() !== "") root.wardrobe = c.wardrobe.trim()
      if (typeof c.personality === "string" && c.personality.trim() !== "") root.personality = c.personality.trim()
      if (typeof c.soundEnabled === "boolean") root.soundEnabled = c.soundEnabled
      if (Number(c.largeFileMinMb) > 0) root.largeFileMinMb = Math.round(Number(c.largeFileMinMb))
      if (Number(c.staleDays) >= 0) root.staleDays = Math.round(Number(c.staleDays))
      if (typeof c.projectDirs === "string" && c.projectDirs.trim() !== "") root.projectDirs = c.projectDirs.trim()
      if (typeof c.largeFileDirs === "string" && c.largeFileDirs.trim() !== "") root.largeFileDirs = c.largeFileDirs.trim()
      if (typeof c.dupDirs === "string" && c.dupDirs.trim() !== "") root.dupDirs = c.dupDirs.trim()
      if (c.scheduleMode === "off" || c.scheduleMode === "daily" || c.scheduleMode === "weekly") root.scheduleMode = c.scheduleMode
      if (Number(c.lowDiskGb) >= 0) root.lowDiskGb = Math.round(Number(c.lowDiskGb))
      if (typeof c.breakWaveEnabled === "boolean") root.breakWaveEnabled = c.breakWaveEnabled
      if (c.hiddenCategories && typeof c.hiddenCategories === "object") root.hiddenCategories = c.hiddenCategories
      if (Array.isArray(c.customTargets)) root.customTargets = c.customTargets
      if (Array.isArray(c.pinnedCommands)) root.pinnedCommands = c.pinnedCommands
    } catch (e) {}
  }

  function saveConfig() {
    var payload = JSON.stringify({
      corner: root.corner,
      botScale: root.botScale,
      botName: root.botName,
      accentOverride: root.accentOverride,
      wardrobe: root.wardrobe,
      personality: root.personality,
      soundEnabled: root.soundEnabled,
      largeFileMinMb: root.largeFileMinMb,
      staleDays: root.staleDays,
      projectDirs: root.projectDirs,
      largeFileDirs: root.largeFileDirs,
      dupDirs: root.dupDirs,
      scheduleMode: root.scheduleMode,
      lowDiskGb: root.lowDiskGb,
      breakWaveEnabled: root.breakWaveEnabled,
      hiddenCategories: root.hiddenCategories,
      customTargets: root.customTargets,
      pinnedCommands: root.pinnedCommands
    }, null, 2)
    saveCfgProc.command = [
      "python3", "-c",
      "import pathlib, sys; p = pathlib.Path(sys.argv[1]); p.parent.mkdir(parents=True, exist_ok=True); p.write_text(sys.argv[2] + '\\n')",
      root.configPath, payload
    ]
    saveCfgProc.running = true
  }

  // ---- Folder Browser Helpers ----
  function loadHomeFolders() {
    if (homeFoldersProc.running) return
    homeFoldersProc.command = ["bash", root.foldersScript, "home"]
    homeFoldersProc.running = true
  }

  function browseFolder(path) {
    browseFoldersProc.command = ["bash", root.foldersScript, "list", path || "~"]
    browseFoldersProc.running = true
  }

  // ---- Gamification Stats & Sniffer ----
  function refreshStats() {
    if (statsProc.running) return
    statsProc.mode = "read"
    statsProc.command = ["bash", root.statsScript, "read", String(root.lowDiskGb)]
    statsProc.running = true
  }

  function awardStats(freedBytes, itemsCount, eventType) {
    statsProc.mode = "award"
    statsProc.pendingFreed = freedBytes
    statsProc.pendingCount = itemsCount
    var combo = Math.max(1, Math.min(5, root.sessionCombo || 1))
    var bosses = root.pendingBossCount || 0
    root.pendingBossCount = 0
    statsProc.command = [
      "bash", root.statsScript, "award",
      String(Math.round(freedBytes || 0)),
      String(itemsCount || 0),
      String(combo),
      String(bosses),
      eventType || "clean"
    ]
    statsProc.running = true
  }

  function petBot() {
    wakeUp()
    avatar.triggerPet()
    root.petQuip = root.nextPetQuip()
    if (!root.resultsVisible && root.botState !== "editing") {
      root.botState = "petted"
      petResetTimer.restart()
    }
    if (!statsProc.running) {
      statsProc.mode = "pet"
      statsProc.command = ["bash", root.statsScript, "pet"]
      statsProc.running = true
    }
  }

  function startSniff() {
    if (sniffProc.running || scanProc.running) return
    wakeUp()
    root.botState = "sniffing"
    sniffProc.command = ["bash", root.statsScript, "sniff", String(root.largeFileMinMb), String(root.staleDays), root.projectDirs]
    sniffProc.running = true
  }

  function playCleanSound(comboLvl) {
    if (!root.soundEnabled) return
    Quickshell.execDetached(["bash", root.soundScript, String(Math.max(1, Math.min(5, comboLvl || 1)))])
  }

  function wakeUp() {
    idleSleepTimer.restart()
    if (root.botState === "sleepy") root.botState = root.resultsVisible ? "presenting" : "thinking"
  }

  function applyStats(raw, mode) {
    try {
      var s = JSON.parse(raw)
      root.xp = Number(s.xp || 0)
      root.level = Number(s.level || 1)
      root.rank = String(s.rank || "Rookie Sweeper")
      root.floorXp = Number(s.floorXp || 0)
      root.nextLevelXp = Number(s.nextLevelXp || 150)
      root.totalFreedHuman = String(s.totalFreedHuman || "0 B")
      root.totalCleanedItems = Number(s.totalCleanedItems || 0)
      root.streakDays = Number(s.streakDays || 0)
      root.diskFreeGb = Number(s.diskFreeGb || 0)
      root.diskTotalGb = Math.max(1, Number(s.diskTotalGb || 1))
      root.diskCleanScore = Number(s.diskCleanScore || 55)
      root.ramPct = Number(s.ramPct || 0)
      root.ramUsedGb = Number(s.ramUsedGb || 0)
      root.ramTotalGb = Math.max(1, Number(s.ramTotalGb || 1))
      root.cpuPct = Number(s.cpuPct || 0)
      root.timeOfDay = String(s.timeOfDay || "day")
      root.alertType = String(s.alertType || "")
      root.alertText = String(s.alertText || "")
      root.quests = Array.isArray(s.quests) ? s.quests : []
      root.questsDone = Number(s.questsDone || 0)
      root.questsTotal = Number(s.questsTotal || 3)
      root.trophies = Array.isArray(s.trophies) ? s.trophies : []
      root.trophiesUnlocked = Number(s.trophiesUnlocked || 0)
      root.trophiesTotal = Number(s.trophiesTotal || 7)
      root.quickRail = Array.isArray(s.quickRail) ? s.quickRail : []
      root.favoriteKeys = Array.isArray(s.favoriteKeys) ? s.favoriteKeys : []

      if (mode === "award") {
        var fb = statsProc.pendingFreed || 0
        var cnt = statsProc.pendingCount || 0
        var qDone = Array.isArray(s.newlyCompletedQuests) && s.newlyCompletedQuests.length > 0
        var rewardStr = fb > 0 ? ("+" + root.humanBytes(fb) + " FREED!") : ("+" + (s.xpGained || 25) + " XP!")
        if (s.bossDefeated) rewardStr = "BOSS SLAIN! +" + (s.xpGained || 200) + " XP"
        if (qDone) rewardStr = "QUEST DONE! +" + (s.questBonusXp || 100) + " XP"
        if (s.leveledUp) rewardStr = "LEVEL UP! Lv." + root.level + " " + root.rank
        avatar.triggerReward(rewardStr)

        if (s.leveledUp) root.hypeHeadline = "LEVEL UP! " + root.rank + "!"
        else if (s.bossDefeated) root.hypeHeadline = "BOSS DEFEATED! " + root.humanBytes(fb) + " GONE!"
        else if (qDone) root.hypeHeadline = "DAILY QUEST COMPLETE!"
        else if (root.sessionCombo >= 2) root.hypeHeadline = "COMBO x" + root.sessionCombo + "! " + (fb > 0 ? root.humanBytes(fb) + " GONE!" : "")
        else if (fb >= 500 * 1048576 || cnt >= 4) root.hypeHeadline = "MEGA SWEEP! " + root.humanBytes(fb) + " GONE!"
        else root.hypeHeadline = root.voiceLine("celebrating")
      } else if (mode === "pet") {
        avatar.triggerReward("+5 XP \u2665")
      }
    } catch (e) {}
  }

  // ---- Omarchy Shell Overlay Lifecycle ----
  function open(payloadJson) {
    root.loadConfig()
    root.refreshStats()
    root.loadHomeFolders()
    root.loadInstalledPlugins()
    root.loadInstalledAgents()
    root.opened = true
    root.pinnedMini = false
    root.questsOpen = false
    root.globalQuery = ""
    root.petQuip = ""
    root.menuIndex = 0
    root.pendingAgentChoice = null
    root.launchToast = ""
    idleSleepTimer.restart()
    var cat = "", forcedMood = "", forcedMode = ""
    if (payloadJson) {
      try {
        var parsed = JSON.parse(String(payloadJson))
        if (parsed && typeof parsed.category === "string") cat = parsed.category
        if (parsed && typeof parsed.mood === "string") forcedMood = parsed.mood
        if (parsed && typeof parsed.mode === "string") forcedMode = parsed.mode
        if (parsed && parsed.mini === true) root.pinnedMini = true
        if (parsed && parsed.quests === true) root.questsOpen = true
        if (parsed && typeof parsed.query === "string") root.globalQuery = parsed.query
      } catch (e) {}
    }
    if (modeOrder.indexOf(forcedMode) >= 0) {
      root.botMode = forcedMode
    }
    if (payloadJson) {
      try {
        var p2 = JSON.parse(String(payloadJson))
        if (p2 && typeof p2.pickAgent === "string" && p2.pickAgent !== "") {
          for (var ai = 0; ai < root.installedAgents.length; ai++) {
            if (root.installedAgents[ai].id === p2.pickAgent) {
              root.botMode = "agents"
              root.pendingAgentChoice = root.installedAgents[ai]
              root.agentChoiceIdx = 0
              break
            }
          }
        }
      } catch (e) {}
    }
    if (forcedMood === "editing") { openEditor(); return }
    if (forcedMood !== "") {
      root.botState = forcedMood
      return
    }
    if (cat !== "") {
      if (cat.indexOf("dev-") === 0) root.botMode = "dev"
      else if (cat.indexOf("doc-") === 0) root.botMode = "doctor"
      root.startScan(cat, cat, "", "", "")
      return
    }
    if (!root.resultsVisible && !root.pinnedMini) {
      root.botState = "thinking"
      Qt.callLater(function() { botStage.forceActiveFocus() })
    }
  }

  function close() {
    root.resultsVisible = false
    root.opened = false
    root.pinnedMini = false
    root.botState = "thinking"
    idleSleepTimer.stop()
  }

  function dismiss() {
    root.resultsVisible = false
    root.opened = false
    root.pinnedMini = false
    root.questsOpen = false
    root.globalQuery = ""
    root.botState = "thinking"
    idleSleepTimer.stop()
    if (root.shell && typeof root.shell.hide === "function")
      root.shell.hide((root.manifest && root.manifest.id) || "io.github.youssofashraf.omarchy-bot")
  }

  function toggle() {
    if (root.opened && root.pinnedMini) {
      root.pinnedMini = false
      root.refreshStats()
      Qt.callLater(function() { botStage.forceActiveFocus() })
    } else if (root.opened) {
      root.dismiss()
    } else {
      root.open("{}")
    }
  }

  function openEditor() {
    root.loadHomeFolders()
    root.pinnedMini = false
    root.questsOpen = false
    root.savedCorner = root.corner
    root.savedBotScale = root.botScale
    root.savedAccentOverride = root.accentOverride
    root.savedWardrobe = root.wardrobe
    root.draftCorner = root.corner
    root.draftBotScale = root.botScale
    root.draftBotName = root.botName
    root.draftAccentOverride = root.accentOverride
    root.draftWardrobe = root.wardrobe
    root.draftPersonality = root.personality
    root.draftSoundEnabled = root.soundEnabled
    root.draftMinMb = String(root.largeFileMinMb)
    root.draftStaleDays = String(root.staleDays)
    root.draftProjectDirs = root.projectDirs
    root.draftScheduleMode = root.scheduleMode
    root.draftLowDiskGb = root.lowDiskGb
    root.draftHiddenCategories = Object.assign({}, root.hiddenCategories)
    root.draftCustomTargets = JSON.parse(JSON.stringify(root.customTargets || []))
    root.newCustomLabel = ""; root.newCustomScanCmd = ""; root.newCustomRemCmd = ""
    root.editTab = 0
    root.botState = "editing"
    idleSleepTimer.stop()
  }

  function pickScanOption(opt) {
    wakeUp()
    root.startScan(opt.key, opt.label, opt.scanCmd || "", opt.removeCmd || "", opt.permCmd || "")
  }

  function startScan(category, label, customScanCmd, customRemCmd, customPermCmd) {
    if (scanProc.running) return
    root.activeCategory = category
    if (label) root.activeCategoryLabel = label
    root.activeCustomScanCmd = customScanCmd || ""
    root.activeCustomRemoveCmd = customRemCmd || ""
    root.activeCustomPermCmd = customPermCmd || ""
    root.scanning = true
    root.resultError = ""
    root.statusMessage = ""
    root.statusIsError = false
    root.clearPreview()
    root.botState = "scanning"
    var scanDirs = dirsStringForCategory(category)
    scanProc.command = [
      "bash", root.scanScript,
      category,
      String(root.largeFileMinMb),
      String(root.staleDays),
      scanDirs,
      root.activeCustomScanCmd,
      root.activeCategoryLabel
    ]
    scanProc.running = true
  }

  function applyScanResult(raw) {
    root.scanning = false
    try {
      var data = JSON.parse(raw)
      root.resultTitle = data.title || root.activeCategoryLabel || root.activeCategory
      root.resultNote = data.note || ""
      root.resultError = data.error || ""
      root.resultItems = Array.isArray(data.items) ? data.items : []
      root.resultKeptCount = Number(data.keptCount || 0)
    } catch (e) {
      root.resultTitle = root.activeCategoryLabel || root.activeCategory
      root.resultNote = ""
      root.resultError = "Could not parse scan output."
      root.resultItems = []
    }
    root.resultsVisible = true
    root.botState = "presenting"
    Qt.callLater(function() { resultsView.forceActiveFocus() })
  }

  function runAction(action, selectedItems) {
    if (actionProc.running) return
    if (action !== "clear-kept" && (!selectedItems || selectedItems.length === 0)) return

    root.clearPreview()
    root.actionBusy = true
    root.statusMessage = ""
    root.statusIsError = false
    if (action === "keep") root.actionBusyLabel = "Saving keep list..."
    else if (action === "remove" || action === "remove-permanent") {
      var bosses = 0
      for (var bi = 0; bi < (selectedItems || []).length; bi++) {
        if (Number(selectedItems[bi].sizeBytes || 0) >= 1073741824) bosses++
      }
      root.pendingBossCount = bosses
      root.sessionCombo = Math.min(5, (root.sessionCombo || 0) + 1)
      comboResetTimer.restart()
      root.actionBusyLabel = action === "remove" ? "Executing action..." : "Running permanent action..."
      root.botState = "cleaning"
      root.cleanAnimPending = true
      root.playCleanSound(root.sessionCombo)
      cleanHoldTimer.restart()
    } else root.actionBusyLabel = "Restoring kept items..."

    actionProc.pendingAction = action
    actionProc.command = [
      "bash", root.actionScript,
      root.activeCategory, action,
      JSON.stringify(selectedItems || []),
      root.activeCustomRemoveCmd,
      root.activeCustomPermCmd
    ]
    actionProc.running = true
  }

  function runPreview(mode, selectedItems, expectedSignature) {
    // Always wipe any stale preview immediately before starting the async preview!
    root.previewSeq++
    root.previewCommands = []
    root.previewLoadedAction = ""
    root.previewLoadedSignature = ""
    root.previewLoadedItems = []
    if (!selectedItems || selectedItems.length === 0) {
      root.previewLoading = false
      root.queuedPreview = null
      return
    }
    var payloadJson = JSON.stringify(selectedItems)
    var frozenItems = []
    try { frozenItems = JSON.parse(payloadJson) } catch (e) { frozenItems = [] }
    var sig = (expectedSignature && expectedSignature !== "")
              ? expectedSignature
              : (root.activeCategory + "|" + mode + "|" + payloadJson)
    var req = {
      seq: root.previewSeq,
      mode: mode,
      signature: sig,
      items: frozenItems,
      payloadJson: payloadJson
    }
    root.previewLoading = true
    if (previewProc.running) {
      root.queuedPreview = req
    } else {
      root.queuedPreview = null
      root.startPreviewRequest(req)
    }
  }

  function revealItem(item) {
    if (!item) return
    revealProc.command = ["bash", root.actionScript, root.activeCategory, "reveal", JSON.stringify([item])]
    revealProc.running = true
  }

  function applyActionResult(raw) {
    root.actionBusy = false
    root.actionBusyLabel = ""
    var act = actionProc.pendingAction
    try {
      var res = JSON.parse(raw)
      root.statusMessage = res.summary || ""
      root.statusIsError = !res.ok
      if (act === "clear-kept") {
        root.startScan(root.activeCategory, root.activeCategoryLabel, root.activeCustomScanCmd, root.activeCustomRemoveCmd, root.activeCustomPermCmd)
        return
      }
      var doneIds = {}
      var okList = res.succeeded || []
      for (var i = 0; i < okList.length; i++) doneIds[okList[i]] = true
      if (okList.length > 0) {
        var remaining = []
        for (var j = 0; j < root.resultItems.length; j++) {
          if (!doneIds[root.resultItems[j].id]) remaining.push(root.resultItems[j])
        }
        root.resultItems = remaining
        if (act === "keep") root.resultKeptCount += okList.length
        else if (act === "remove" || act === "remove-permanent") root.awardStats(Number(res.freedBytes || 0), okList.length)
      }
    } catch (e) {
      root.statusMessage = "Action finished with unexpected output."
      root.statusIsError = true
    }
    if (root.botState === "cleaning" && !root.cleanAnimPending) startCelebrationOrPresent()
  }

  function startCelebrationOrPresent() {
    if (!root.statusIsError && (actionProc.pendingAction === "remove" || actionProc.pendingAction === "remove-permanent")) {
      root.botState = "celebrating"
      celebrateTimer.restart()
    } else {
      root.botState = root.resultsVisible ? "presenting" : "thinking"
    }
  }

  function handleResultsClosed() {
    if (!root.resultsVisible) return
    root.resultsVisible = false
    root.trackingMouse = false
    root.cleanAnimPending = false
    cleanHoldTimer.stop()
    celebrateTimer.stop()
    resultsView.clearSelection()
    root.clearPreview()
    resultsView.folderPickerOpen = false
    root.refreshStats()
    if (root.opened) {
      root.botState = "thinking"
      idleSleepTimer.restart()
      Qt.callLater(function() { botStage.forceActiveFocus() })
    }
  }

  // ---- Timers ----
  Timer {
    id: cleanHoldTimer
    interval: 1500
    onTriggered: {
      root.cleanAnimPending = false
      if (!root.actionBusy && root.botState === "cleaning") root.startCelebrationOrPresent()
    }
  }
  Timer {
    id: celebrateTimer
    interval: 1900
    onTriggered: { if (root.botState === "celebrating") root.botState = root.resultsVisible ? "presenting" : "thinking" }
  }
  Timer {
    id: petResetTimer
    interval: 2800
    onTriggered: { if (root.botState === "petted") root.botState = root.resultsVisible ? "presenting" : "thinking" }
  }
  Timer {
    id: idleSleepTimer
    interval: 45000
    onTriggered: { if (root.opened && !root.resultsVisible && root.botState === "thinking" && !root.focusRunning) root.botState = "sleepy" }
  }
  Timer {
    id: comboResetTimer
    interval: 90000
    onTriggered: root.sessionCombo = 0
  }

  // Focus Sprint countdown tick (1s)
  Timer {
    id: focusTickTimer
    interval: 1000
    running: root.focusRunning
    repeat: true
    onTriggered: {
      if (root.focusRemainingSec > 1) {
        root.focusRemainingSec--
      } else {
        root.focusRunning = false
        root.focusRemainingSec = 0
        root.focusToast = "Sprint complete! +100 XP!"
        root.playCleanSound(3)
        root.awardStats(0, 4, "sprint")
        if (root.opened) {
          root.botState = "celebrating"
          root.hypeHeadline = "FOCUS SPRINT COMPLETE!"
          celebrateTimer.restart()
        }
        Quickshell.execDetached(["notify-send", "-a", root.botName, "Focus Sprint Complete!", "Great session! Take a quick stretch."])
      }
    }
  }

  // Gentle hourly break / hydration wave
  Timer {
    id: breakWaveTimer
    interval: 3600000
    running: root.breakWaveEnabled
    repeat: true
    onTriggered: {
      Quickshell.execDetached(["notify-send", "-a", root.botName, root.botName + " says hi!", "Time for a quick stretch & sip of water."])
    }
  }

  // Background monitor (low disk alert + scheduled auto-summon)
  Timer { id: monitorTimer; interval: 1800000; running: true; repeat: true; onTriggered: root.runMonitor() }
  Timer { id: startupMonitorTimer; interval: 12000; running: true; onTriggered: root.runMonitor() }

  function runMonitor() {
    if (monitorProc.running) return
    monitorProc.command = ["bash", root.monitorScript, String(root.lowDiskGb), root.scheduleMode]
    monitorProc.running = true
  }

  // ---- Processes ----
  Process {
    id: scanProc
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.applyScanResult(text) }
    onExited: function(code) {
      if (root.scanning && code !== 0) {
        root.scanning = false; root.resultError = "Scan exited with code " + code
        root.resultsVisible = true; root.botState = "presenting"
      }
    }
  }
  Process {
    id: actionProc
    property string pendingAction: ""
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.applyActionResult(text) }
    onExited: function(code) {
      if (root.actionBusy && code !== 0) {
        root.actionBusy = false; root.statusMessage = "Action failed (exit " + code + ")"; root.statusIsError = true
      }
    }
  }
  Process {
    id: previewProc
    property int reqSeq: 0
    property string reqAction: ""
    property string reqSignature: ""
    property var reqItems: []
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        // Ignore stale output from any superseded or cleared preview request!
        if (previewProc.reqSeq !== root.previewSeq) return
        root.previewLoading = false
        try {
          var d = JSON.parse(text)
          var cmds = (d && d.ok && Array.isArray(d.commands)) ? d.commands : []
          if (cmds.length > 0) {
            root.previewCommands = cmds
            root.previewLoadedAction = previewProc.reqAction
            root.previewLoadedSignature = previewProc.reqSignature
            root.previewLoadedItems = previewProc.reqItems
          } else {
            root.previewCommands = []
            root.previewLoadedAction = ""
            root.previewLoadedSignature = ""
            root.previewLoadedItems = []
          }
        } catch (e) {
          root.previewCommands = []
          root.previewLoadedAction = ""
          root.previewLoadedSignature = ""
          root.previewLoadedItems = []
        }
      }
    }
    onExited: function(code) {
      if (root.queuedPreview !== null) {
        var nextReq = root.queuedPreview
        root.queuedPreview = null
        if (nextReq.seq === root.previewSeq) {
          root.startPreviewRequest(nextReq)
          return
        }
      }
      if (previewProc.reqSeq === root.previewSeq && code !== 0) {
        root.previewLoading = false
        root.previewCommands = []
        root.previewLoadedAction = ""
        root.previewLoadedSignature = ""
        root.previewLoadedItems = []
      }
    }
  }
  Process {
    id: revealProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try { var d = JSON.parse(text); if (d.summary) { root.statusMessage = d.summary; root.statusIsError = !d.ok } }
        catch (e) {}
      }
    }
  }
  Process {
    id: statsProc
    property string mode: "read"
    property real pendingFreed: 0
    property int pendingCount: 0
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.applyStats(text, statsProc.mode) }
  }
  Process {
    id: sniffProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          var d = JSON.parse(text)
          if (d.found && d.category) {
            root.hypeHeadline = "Sniffed " + d.totalHuman + " in " + d.title + "!"
            avatar.triggerReward(d.totalHuman + " FOUND!")
            root.startScan(d.category, d.title, "", "", "")
            return
          }
        } catch (e) {}
        root.botState = "thinking"
        root.petQuip = "Everything looks spotless — no big mess found!"
      }
    }
  }
  Process {
    id: monitorProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: { try { var m = JSON.parse(text); if (m.summonBot && !root.opened) root.open("{}") } catch (e) {} }
    }
  }
  Process {
    id: homeFoldersProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: { try { var d = JSON.parse(text); root.homeFolders = d.folders || [] } catch (e) {} }
    }
  }
  Process {
    id: browseFoldersProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          var d = JSON.parse(text)
          root.browseCurrent = d.current || "~"
          root.browseParent = d.parent || "~"
          root.browseCanGoUp = !!d.canGoUp
          root.browseFolders = d.folders || []
        } catch (e) {}
      }
    }
  }
  Process {
    id: pluginsListProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try { var d = JSON.parse(text); if (Array.isArray(d.plugins)) root.installedPlugins = d.plugins }
        catch (e) {}
      }
    }
  }
  Process {
    id: agentsListProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try { var d = JSON.parse(text); if (Array.isArray(d.agents)) root.installedAgents = d.agents }
        catch (e) {}
      }
    }
  }
  Process {
    id: launchActionProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          var d = JSON.parse(text)
          root.launchToast = d.summary || ""
          if (d.ok && d.dismiss) {
            Qt.callLater(function() { root.dismiss() })
          }
        } catch (e) {}
      }
    }
  }

  Component.onCompleted: {
    root.loadConfig()
    root.refreshStats()
    root.loadHomeFolders()
    root.loadInstalledPlugins()
    root.loadInstalledAgents()
  }

  // =========================================================================
  // 1) Animated Bot Corner Layer-Shell Window (Full Keyboard Arrow Support!)
  // =========================================================================
  PanelWindow {
    id: botWindow
    visible: root.opened
    color: "transparent"
    WlrLayershell.namespace: "omarchy-bot"
    WlrLayershell.layer: WlrLayer.Overlay
    // Exclusive keyboard focus while bot menu/editor is active so arrow keys work immediately on SUPER+SHIFT+C;
    // None while tiled ResultsView or Mini Pet Mode is active so user apps own keyboard focus!
    WlrLayershell.keyboardFocus: (root.resultsVisible || root.pinnedMini) ? WlrKeyboardFocus.None : WlrKeyboardFocus.Exclusive
    exclusionMode: ExclusionMode.Ignore

    anchors {
      top: root.isTopCorner
      bottom: !root.isTopCorner
      left: root.isLeftCorner
      right: !root.isLeftCorner
    }
    margins {
      top: Style.space(44)
      bottom: Style.space(18)
      left: Style.space(18)
      right: Style.space(18)
    }

    implicitWidth: Math.max(Style.space(146), botStage.implicitWidth + Style.space(24))
    implicitHeight: Math.max(Style.space(135), botStage.implicitHeight + Style.space(24))

    Item {
      id: botStage
      anchors.fill: parent
      anchors.margins: Style.space(12)
      readonly property int gap: Style.space(12)
      implicitWidth: root.pinnedMini ? avatar.implicitWidth : (bubbleCard.width + gap + avatar.implicitWidth)
      implicitHeight: root.pinnedMini ? (avatar.implicitHeight + Style.space(18)) : Math.max(bubbleCard.height + Style.space(8), avatar.implicitHeight + Style.space(10))

      HoverHandler {
        onHoveredChanged: if (hovered) root.wakeUp()
        onPointChanged: {
          if (!root.resultsVisible && botStage.width > 0 && botStage.height > 0) {
            root.trackX = (point.position.x / botStage.width) * 2.0 - 1.0
            root.trackY = (point.position.y / botStage.height) * 2.0 - 1.0
            root.trackingMouse = true
            root.wakeUp()
          }
        }
      }

      focus: !root.resultsVisible && root.botState !== "editing"
      Keys.onPressed: function(event) {
        if (root.botState === "editing") {
          if (event.key === Qt.Key_Escape) {
            root.corner = root.savedCorner
            root.botScale = root.savedBotScale
            root.accentOverride = root.savedAccentOverride
            root.wardrobe = root.savedWardrobe
            root.botState = "thinking"
            event.accepted = true
          }
          return
        }
        if (root.questsOpen) {
          if (event.key === Qt.Key_Escape || event.key === Qt.Key_Backspace || event.key === Qt.Key_Q) {
            root.questsOpen = false
            event.accepted = true
          }
          return
        }
        // Sub-chooser active: pick Desktop vs CLI for selected AI agent!
        if (root.botMode === "agents" && root.pendingAgentChoice !== null) {
          if (event.key === Qt.Key_Escape || event.key === Qt.Key_Backspace) {
            root.pendingAgentChoice = null
            event.accepted = true
          } else if (event.key === Qt.Key_Left || event.key === Qt.Key_Right || event.key === Qt.Key_Up || event.key === Qt.Key_Down || event.key === Qt.Key_Tab) {
            root.agentChoiceIdx = root.agentChoiceIdx === 0 ? 1 : 0
            event.accepted = true
          } else if (event.key === Qt.Key_1) {
            root.launchAgent(root.pendingAgentChoice.id, "desktop", root.pendingAgentChoice.name)
            event.accepted = true
          } else if (event.key === Qt.Key_2) {
            root.launchAgent(root.pendingAgentChoice.id, "cli", root.pendingAgentChoice.name)
            event.accepted = true
          } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
            root.launchAgent(root.pendingAgentChoice.id, root.agentChoiceIdx === 0 ? "desktop" : "cli", root.pendingAgentChoice.name)
            event.accepted = true
          }
          return
        }
        if (event.key === Qt.Key_Escape) {
          if (root.globalQuery !== "") { root.globalQuery = ""; root.menuIndex = 0; event.accepted = true }
          else { root.dismiss(); event.accepted = true }
        } else if (event.key === Qt.Key_Left) {
          root.switchModeDelta(-1); event.accepted = true
        } else if (event.key === Qt.Key_Right || event.key === Qt.Key_Tab) {
          root.switchModeDelta(1); event.accepted = true
        } else if (event.key === Qt.Key_Down || event.key === Qt.Key_J) {
          if (root.botMode !== "focus" || root.globalQuery !== "") { root.moveMenu(1); event.accepted = true }
        } else if (event.key === Qt.Key_Up || event.key === Qt.Key_K) {
          if (root.botMode !== "focus" || root.globalQuery !== "") { root.moveMenu(-1); event.accepted = true }
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
          if ((root.botMode !== "focus" || root.globalQuery !== "") && root.menuIndex >= 0 && root.menuIndex < root.activeMenuOptions.length) {
            root.activateMenuItem(root.activeMenuOptions[root.menuIndex])
            event.accepted = true
          }
        } else if (event.key === Qt.Key_Slash) {
          globalSearchIn.forceActiveFocus(); event.accepted = true
        } else if (event.key === Qt.Key_1) {
          root.selectMode("sweep"); event.accepted = true
        } else if (event.key === Qt.Key_2) {
          root.selectMode("dev"); event.accepted = true
        } else if (event.key === Qt.Key_3) {
          root.selectMode("doctor"); event.accepted = true
        } else if (event.key === Qt.Key_4) {
          root.selectMode("focus"); event.accepted = true
        } else if (event.key === Qt.Key_5) {
          root.selectMode("plugins"); event.accepted = true
        } else if (event.key === Qt.Key_6) {
          root.selectMode("agents"); event.accepted = true
        } else if (event.key === Qt.Key_E) {
          root.openEditor(); event.accepted = true
        } else if (event.key === Qt.Key_Q) {
          root.questsOpen = !root.questsOpen; event.accepted = true
        } else if (event.key === Qt.Key_P) {
          root.pinnedMini = true; event.accepted = true
        }
      }

      BorderSurface {
        id: bubbleCard
        visible: !root.pinnedMini
        x: root.isLeftCorner ? (avatar.implicitWidth + botStage.gap) : 0
        y: root.isTopCorner ? Style.space(4) : Math.max(0, botStage.height - height - Style.space(4))

        readonly property bool compactBubble: root.botState === "presenting"
                                              || root.botState === "cleaning"
                                              || root.botState === "celebrating"
                                              || root.botState === "sleepy"

        width: compactBubble
               ? Math.max(Style.space(210), compactContentWidth + contentLeftInset + contentRightInset)
               : Style.space(440)
        readonly property real compactContentWidth: root.botState === "cleaning" ? cleanCol.implicitWidth
                                                    : (root.botState === "celebrating" ? celebCol.implicitWidth
                                                       : (root.botState === "sleepy" ? sleepCol.implicitWidth
                                                          : presentCol.implicitWidth))

        height: contentTopInset + contentBottomInset + bubbleBody.implicitHeight
        radius: Style.cornerRadius > 0 ? Math.max(Style.cornerRadius, Style.space(12)) : Style.space(12)
        color: root.bg
        borderSpec: root.borderSpec
        padding: Style.space(14)

        opacity: root.opened ? 1 : 0
        scale: root.opened ? 1 : 0.94
        Behavior on opacity { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutBack } }

        Item {
          id: bubbleBody
          x: bubbleCard.contentLeftInset
          y: bubbleCard.contentTopInset
          width: bubbleCard.width - bubbleCard.contentLeftInset - bubbleCard.contentRightInset
          implicitHeight: root.botState === "presenting" ? presentCol.implicitHeight
                        : (root.botState === "cleaning" ? cleanCol.implicitHeight
                           : (root.botState === "celebrating" ? celebCol.implicitHeight
                              : (root.botState === "sleepy" ? sleepCol.implicitHeight
                                 : (root.botState === "editing" ? editCol.implicitHeight
                                    : ((root.botState === "scanning" || root.botState === "sniffing") ? scanCol.implicitHeight
                                       : thinkCol.implicitHeight)))))

          // ---- STATE A: MAIN MULTI-MODE BOT MENU ----
          Column {
            id: thinkCol
            visible: root.botState === "thinking" || root.botState === "petted"
            width: parent.width
            spacing: Style.space(6)

            // Header: Name + Rank + Quests/Trophies Pill + Mini Pet Pin Button
            Item {
              width: parent.width
              height: Style.space(22)
              Row {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(5)
                Text {
                  anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText
                  text: (root.level >= 4 ? "\u265B " : "") + root.botName
                  color: root.accent; font.family: root.fontFamily; font.pixelSize: Style.font.caption; font.bold: true
                }
                Rectangle {
                  anchors.verticalCenter: parent.verticalCenter; radius: Style.space(4); color: Util.alpha(root.accent, 0.16)
                  implicitWidth: rankTxt.implicitWidth + Style.space(8); implicitHeight: rankTxt.implicitHeight + Style.space(4)
                  Text { id: rankTxt; anchors.centerIn: parent; textFormat: Text.PlainText; text: "Lv." + root.level + " " + root.rank; color: root.accent; font.family: root.fontFamily; font.pixelSize: Style.font.caption - 1; font.bold: true }
                }
              }
              Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(5)
                // Daily Quests & Trophy Shelf Toggle Pill
                Rectangle {
                  id: questPill
                  anchors.verticalCenter: parent.verticalCenter
                  radius: Style.space(5)
                  color: root.questsOpen ? root.accent : (qPillArea.containsMouse ? Util.alpha(root.accent, 0.24) : Util.alpha(root.fg, 0.08))
                  border.width: 1; border.color: root.questsOpen ? root.accent : Util.alpha(root.accent, 0.4)
                  implicitWidth: qPillTxt.implicitWidth + Style.space(10); implicitHeight: Style.space(20)
                  Text {
                    id: qPillTxt; anchors.centerIn: parent; textFormat: Text.PlainText
                    text: "\u2605 " + root.questsDone + "/" + root.questsTotal + " · \u265B " + root.trophiesUnlocked + "/" + root.trophiesTotal
                    color: root.questsOpen ? root.bg : root.accent
                    font.family: root.fontFamily; font.pixelSize: Style.font.caption - 2; font.bold: true
                  }
                  MouseArea {
                    id: qPillArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: { root.questsOpen = !root.questsOpen; root.wakeUp() }
                  }
                }
                // Mini Pet Mode Pin Button
                Rectangle {
                  id: pinBtn
                  anchors.verticalCenter: parent.verticalCenter
                  radius: Style.space(5)
                  color: pinArea.containsMouse ? Util.alpha(root.accent, 0.25) : Util.alpha(root.fg, 0.08)
                  border.width: 1; border.color: Util.alpha(root.fg, 0.18)
                  implicitWidth: Style.space(22); implicitHeight: Style.space(20)
                  Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: "\u{F0403}"; color: pinArea.containsMouse ? root.accent : root.subtleFg; font.family: root.fontFamily; font.pixelSize: Style.font.caption - 1 }
                  MouseArea {
                    id: pinArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: { root.pinnedMini = true; root.questsOpen = false }
                  }
                }
              }
            }

            // Live System Pulse & Alert Strip (sweats & offers 1-click rescue when RAM >= 82% or Disk is low!)
            Rectangle {
              visible: root.alertType !== "" && !root.questsOpen
              width: parent.width; height: Style.space(26); radius: Style.space(6)
              color: Util.alpha(root.danger, 0.16)
              border.width: 1; border.color: root.danger
              Row {
                anchors.fill: parent; anchors.leftMargin: Style.space(8); anchors.rightMargin: Style.space(8); spacing: Style.space(6)
                Text { anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText; text: "\u{F0026}"; color: root.danger; font.family: root.fontFamily; font.pixelSize: Style.font.caption }
                Text { anchors.verticalCenter: parent.verticalCenter; width: parent.width - Style.space(68); textFormat: Text.PlainText; text: root.alertText; color: root.fg; font.family: root.fontFamily; font.pixelSize: Style.font.caption - 1; font.bold: true; elide: Text.ElideRight }
                Text { anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText; text: "Fix \u2192"; color: root.danger; font.family: root.fontFamily; font.pixelSize: Style.font.caption - 1; font.bold: true }
              }
              MouseArea {
                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                onClicked: {
                  if (root.alertType === "ram") { root.botMode = "dev"; root.startScan("dev-hogs", "RAM & CPU Hogs", "", "", "") }
                  else root.startSniff()
                }
              }
            }

            // Universal Instant Command Search (> Jump across ALL 6 modes, 64 plugins, AI agents, Focus sprints!)
            Rectangle {
              visible: !root.questsOpen
              width: parent.width; height: Style.space(26); radius: Style.space(6)
              color: Util.alpha(root.fg, 0.07)
              border.width: 1; border.color: globalSearchIn.activeFocus ? root.accent : Util.alpha(root.fg, 0.15)
              Row {
                anchors.fill: parent; anchors.leftMargin: Style.space(8); anchors.rightMargin: Style.space(6); spacing: Style.space(6)
                Text { anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText; text: ">"; color: root.accent; font.family: root.fontFamily; font.pixelSize: Style.font.caption; font.bold: true }
                TextInput {
                  id: globalSearchIn
                  width: parent.width - Style.space(32); height: parent.height
                  verticalAlignment: Text.AlignVCenter
                  text: root.globalQuery
                  onTextChanged: { root.globalQuery = text; root.menuIndex = 0 }
                  color: root.fg; font.family: root.fontFamily; font.pixelSize: Style.font.caption; clip: true
                  Keys.onPressed: function(ev) {
                    if (ev.key === Qt.Key_Down || ev.key === Qt.Key_Up) {
                      botStage.forceActiveFocus()
                      root.moveMenu(ev.key === Qt.Key_Down ? 1 : -1)
                      ev.accepted = true
                    } else if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) {
                      if (root.activeMenuOptions.length > 0) root.activateMenuItem(root.activeMenuOptions[Math.max(0, Math.min(root.menuIndex, root.activeMenuOptions.length - 1))])
                      ev.accepted = true
                    } else if (ev.key === Qt.Key_Escape) {
                      root.globalQuery = ""; botStage.forceActiveFocus(); ev.accepted = true
                    }
                  }
                  Text {
                    anchors.fill: parent; verticalAlignment: Text.AlignVCenter; visible: !parent.text
                    text: "/ jump anywhere: scans, plugins, AI agents, 25m..."
                    color: root.subtleFg; font: parent.font
                  }
                }
                Text {
                  visible: root.globalQuery !== ""
                  anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText; text: "\u{F0156}"
                  color: root.subtleFg; font.family: root.fontFamily; font.pixelSize: Style.font.caption
                  MouseArea { anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor; onClicked: { root.globalQuery = ""; botStage.forceActiveFocus() } }
                }
              }
            }

            // Favorites & Most-Used Quick-Launch Rail (1-click access to top plugins & AI agents!)
            Flow {
              visible: !root.questsOpen && root.globalQuery === "" && root.quickRail.length > 0
              width: parent.width; spacing: Style.space(4)
              Text { height: Style.space(20); verticalAlignment: Text.AlignVCenter; textFormat: Text.PlainText; text: "\u2605"; color: root.accent; font.family: root.fontFamily; font.pixelSize: Style.font.caption }
              Repeater {
                model: root.quickRail
                delegate: Rectangle {
                  required property var modelData
                  height: Style.space(20); width: qrLbl.implicitWidth + Style.space(12); radius: Style.space(5)
                  color: qrArea.containsMouse ? Util.alpha(root.accent, 0.28) : Util.alpha(root.accent, 0.12)
                  border.width: 1; border.color: Util.alpha(root.accent, 0.42)
                  Text {
                    id: qrLbl; anchors.centerIn: parent; textFormat: Text.PlainText
                    text: modelData.label + (modelData.mode ? (" (" + modelData.mode + ")") : "")
                    color: root.fg; font.family: root.fontFamily; font.pixelSize: Style.font.caption - 2; font.bold: true
                  }
                  MouseArea { id: qrArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.launchQuickRailItem(modelData) }
                }
              }
            }

            // ---- DAILY QUESTS & TROPHY SHELF DRAWER ----
            Column {
              visible: root.questsOpen
              width: parent.width; spacing: Style.space(6)

              Text { textFormat: Text.PlainText; text: "\u2605 Today's Quests (" + root.questsDone + "/" + root.questsTotal + ")"; color: root.accent; font.family: root.fontFamily; font.pixelSize: Style.font.caption; font.bold: true }
              Repeater {
                model: root.quests
                delegate: Rectangle {
                  required property var modelData
                  width: thinkCol.width; height: Style.space(38); radius: Style.space(6)
                  color: modelData.done ? Util.alpha(root.accent, 0.18) : Util.alpha(root.fg, 0.05)
                  border.width: 1; border.color: modelData.done ? root.accent : Util.alpha(root.fg, 0.12)
                  Column {
                    anchors.fill: parent; anchors.margins: Style.space(6); spacing: Style.space(3)
                    Row {
                      width: parent.width
                      Text { width: parent.width * 0.68; textFormat: Text.PlainText; text: (modelData.done ? "\u2713 " : "\u25CB ") + modelData.title; color: modelData.done ? root.accent : root.fg; font.family: root.fontFamily; font.pixelSize: Style.font.caption; font.bold: modelData.done; elide: Text.ElideRight }
                      Text { width: parent.width * 0.32; horizontalAlignment: Text.AlignRight; textFormat: Text.PlainText; text: modelData.done ? ("+" + modelData.rewardXp + " XP!") : modelData.progressLabel; color: modelData.done ? root.accent : root.subtleFg; font.family: root.fontFamily; font.pixelSize: Style.font.caption - 1; font.bold: modelData.done }
                    }
                    Rectangle {
                      width: parent.width; height: Style.space(4); radius: height / 2; color: Util.alpha(root.fg, 0.12)
                      Rectangle { width: Math.max(Style.space(4), parent.width * (Number(modelData.pct || 0) / 100.0)); height: parent.height; radius: height / 2; color: root.accent }
                    }
                  }
                }
              }

              Text { textFormat: Text.PlainText; text: "\u265B Trophy Shelf (" + root.trophiesUnlocked + "/" + root.trophiesTotal + ")"; color: root.accent; font.family: root.fontFamily; font.pixelSize: Style.font.caption; font.bold: true }
              Flow {
                width: parent.width; spacing: Style.space(5)
                Repeater {
                  model: root.trophies
                  delegate: Rectangle {
                    required property var modelData
                    height: Style.space(24); width: trTxt.implicitWidth + Style.space(14); radius: Style.space(5)
                    color: modelData.unlocked ? Util.alpha(root.accent, 0.22) : Util.alpha(root.fg, 0.04)
                    border.width: 1; border.color: modelData.unlocked ? root.accent : Util.alpha(root.fg, 0.12)
                    Text { id: trTxt; anchors.centerIn: parent; textFormat: Text.PlainText; text: modelData.icon + " " + modelData.name; color: modelData.unlocked ? root.accent : root.subtleFg; font.family: root.fontFamily; font.pixelSize: Style.font.caption - 1; font.bold: modelData.unlocked; opacity: modelData.unlocked ? 1.0 : 0.6 }
                  }
                }
              }

              Rectangle {
                width: parent.width; height: Style.space(26); radius: Style.space(5)
                color: qBackArea.containsMouse ? Util.alpha(root.fg, 0.15) : Util.alpha(root.fg, 0.07)
                Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: "\u2190 Back to Bot Hub (Esc)"; color: root.fg; font.family: root.fontFamily; font.pixelSize: Style.font.caption }
                MouseArea { id: qBackArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.questsOpen = false; botStage.forceActiveFocus() } }
              }
            }

            // 6-Mode Switcher Grid (2 rows x 3 cols): Sweep | Dev | Doctor / Focus | Plugins | Agents
            Grid {
              visible: !root.questsOpen && root.globalQuery === ""
              width: parent.width
              columns: 3
              columnSpacing: Style.space(5)
              rowSpacing: Style.space(5)
              Repeater {
                model: [
                  { id: "sweep",   num: "1", icon: "\u{F01B4}", labelKey: "mode.sweep" },
                  { id: "dev",     num: "2", icon: "\u{F018D}", labelKey: "mode.dev" },
                  { id: "doctor",  num: "3", icon: "\u{F02D1}", labelKey: "mode.doctor" },
                  { id: "focus",   num: "4", icon: "\u{F02CB}", labelKey: "mode.focus" },
                  { id: "plugins", num: "5", icon: "\u{F0431}", labelKey: "mode.plugins" },
                  { id: "agents",  num: "6", icon: "\u2726",    labelKey: "mode.agents" }
                ]
                delegate: Rectangle {
                  required property var modelData
                  readonly property bool active: root.botMode === modelData.id
                  width: (thinkCol.width - Style.space(10)) / 3
                  height: Style.space(27)
                  radius: Style.space(6)
                  color: active ? root.accent : (mArea.containsMouse ? Util.alpha(root.fg, 0.14) : Util.alpha(root.fg, 0.06))
                  border.width: 1
                  border.color: active ? root.accent : Util.alpha(root.fg, 0.14)
                  Row {
                    anchors.centerIn: parent; spacing: Style.space(5)
                    Text { textFormat: Text.PlainText; text: modelData.icon; color: active ? root.bg : root.accent; font.family: root.fontFamily; font.pixelSize: Style.font.caption }
                    Text { textFormat: Text.PlainText; text: strings.t(modelData.labelKey); color: active ? root.bg : root.fg; font.family: root.fontFamily; font.pixelSize: Style.font.caption; font.bold: active }
                  }
                  MouseArea {
                    id: mArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: root.selectMode(modelData.id)
                  }
                }
              }
            }

            // Live Disk Cleanliness + RAM/CPU Pulse Bar (in Sweep & Doctor modes)
            Column {
              visible: !root.questsOpen && root.globalQuery === "" && (root.botMode === "sweep" || root.botMode === "doctor")
              width: parent.width; spacing: Style.space(3)
              Row {
                width: parent.width
                Text { width: parent.width * 0.66; textFormat: Text.PlainText; text: "Clean " + root.diskCleanScore + "% · " + root.diskFreeGb + "G free · RAM " + root.ramPct + "%"; color: root.subtleFg; font.family: root.fontFamily; font.pixelSize: Style.font.caption - 1; elide: Text.ElideRight }
                Text { width: parent.width * 0.34; horizontalAlignment: Text.AlignRight; textFormat: Text.PlainText; text: (root.streakDays > 0 ? ("\u{F0238}" + root.streakDays + "d · ") : "") + root.xp + "/" + root.nextLevelXp + " XP"; color: root.accent; font.family: root.fontFamily; font.pixelSize: Style.font.caption - 1; font.bold: true }
              }
              Rectangle {
                width: parent.width; height: Style.space(5); radius: height / 2; color: Util.alpha(root.fg, 0.12)
                Rectangle {
                  width: Math.max(Style.space(8), parent.width * Math.min(1.0, root.diskCleanScore / 100.0))
                  height: parent.height; radius: height / 2
                  color: root.diskCleanScore < 35 ? root.danger : root.accent
                  Behavior on width { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
                }
              }
            }

            // Speech bubble prompt (personality-aware + time-of-day vibe!)
            Text {
              visible: !root.questsOpen
              width: parent.width; textFormat: Text.PlainText; wrapMode: Text.Wrap
              text: root.globalQuery !== ""
                    ? ("Matching '" + root.globalQuery + "' (" + root.activeMenuOptions.length + " found)")
                    : root.voicePrompt()
              color: root.fg; font.family: root.fontFamily; font.pixelSize: Style.font.subtitle; font.bold: true
            }

            // ---- MODE 5 PLUGINS QUICK FILTER BAR ----
            Row {
              visible: !root.questsOpen && root.globalQuery === "" && root.botMode === "plugins"
              width: parent.width
              spacing: Style.space(5)
              Rectangle {
                width: parent.width - pluginScopeRow.implicitWidth - Style.space(5)
                height: Style.space(26); radius: Style.space(6)
                color: Util.alpha(root.fg, 0.07)
                border.width: 1; border.color: pluginFilterIn.activeFocus ? root.accent : Util.alpha(root.fg, 0.16)
                TextInput {
                  id: pluginFilterIn
                  anchors.fill: parent; anchors.leftMargin: Style.space(8); anchors.rightMargin: Style.space(8)
                  verticalAlignment: Text.AlignVCenter
                  text: root.pluginFilter
                  onTextChanged: { root.pluginFilter = text; root.menuIndex = 0 }
                  color: root.fg; font.family: root.fontFamily; font.pixelSize: Style.font.caption; clip: true
                  Keys.onPressed: function(ev) {
                    if (ev.key === Qt.Key_Down || ev.key === Qt.Key_Up) {
                      botStage.forceActiveFocus()
                      root.moveMenu(ev.key === Qt.Key_Down ? 1 : -1)
                      ev.accepted = true
                    } else if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) {
                      if (root.activeMenuOptions.length > 0) root.activateMenuItem(root.activeMenuOptions[Math.max(0, Math.min(root.menuIndex, root.activeMenuOptions.length - 1))])
                      ev.accepted = true
                    } else if (ev.key === Qt.Key_Escape) {
                      if (root.pluginFilter !== "") { root.pluginFilter = ""; botStage.forceActiveFocus() }
                      else { botStage.forceActiveFocus() }
                      ev.accepted = true
                    }
                  }
                  Text {
                    anchors.fill: parent; verticalAlignment: Text.AlignVCenter
                    visible: !parent.text; text: "/ filter " + root.installedPlugins.length + " plugins..."
                    color: root.subtleFg; font: parent.font
                  }
                }
              }
              Row {
                id: pluginScopeRow; spacing: Style.space(3)
                Repeater {
                  model: [{ id: "all", l: "All" }, { id: "thirdparty", l: "3rd" }, { id: "builtin", l: "Core" }]
                  delegate: Rectangle {
                    required property var modelData
                    readonly property bool active: root.pluginScope === modelData.id
                    height: Style.space(26); width: pScLbl.implicitWidth + Style.space(12); radius: Style.space(5)
                    color: active ? root.accent : Util.alpha(root.fg, 0.07)
                    Text { id: pScLbl; anchors.centerIn: parent; textFormat: Text.PlainText; text: modelData.l; color: active ? root.bg : root.fg; font.family: root.fontFamily; font.pixelSize: Style.font.caption - 1; font.bold: active }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.pluginScope = modelData.id; root.menuIndex = 0; botStage.forceActiveFocus() } }
                  }
                }
              }
            }

            // ---- MODE 6 AGENT DESKTOP vs CLI CHOOSER (when both are installed!) ----
            Column {
              visible: root.botMode === "agents" && root.pendingAgentChoice !== null
              width: parent.width
              spacing: Style.space(8)

              Row {
                width: parent.width
                spacing: Style.space(8)

                // Choice 0: Desktop App
                Rectangle {
                  readonly property bool focused: root.agentChoiceIdx === 0
                  width: (parent.width - Style.space(8)) / 2
                  height: Style.space(92)
                  radius: Style.space(8)
                  color: focused ? Util.alpha(root.accent, 0.24) : (deskArea.containsMouse ? Util.alpha(root.fg, 0.13) : Util.alpha(root.fg, 0.06))
                  border.width: focused ? 2 : 1
                  border.color: focused ? root.accent : Util.alpha(root.fg, 0.18)

                  Column {
                    anchors.centerIn: parent
                    width: parent.width - Style.space(16)
                    spacing: Style.space(4)
                    Text {
                      anchors.horizontalCenter: parent.horizontalCenter
                      textFormat: Text.PlainText; text: "\u{F0379}"
                      color: root.accent; font.family: root.fontFamily; font.pixelSize: Style.font.title + 6
                    }
                    Text {
                      anchors.horizontalCenter: parent.horizontalCenter
                      textFormat: Text.PlainText; text: "Desktop App"
                      color: root.fg; font.family: root.fontFamily; font.pixelSize: Style.font.body; font.bold: true
                    }
                    Text {
                      width: parent.width; horizontalAlignment: Text.AlignHCenter
                      textFormat: Text.PlainText; elide: Text.ElideRight
                      text: root.pendingAgentChoice ? (root.pendingAgentChoice.desktopLabel || "GUI Window") : ""
                      color: root.subtleFg; font.family: root.fontFamily; font.pixelSize: Style.font.caption - 1
                    }
                  }
                  MouseArea {
                    id: deskArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onEntered: root.agentChoiceIdx = 0
                    onClicked: if (root.pendingAgentChoice) root.launchAgent(root.pendingAgentChoice.id, "desktop", root.pendingAgentChoice.name)
                  }
                }

                // Choice 1: CLI Terminal
                Rectangle {
                  readonly property bool focused: root.agentChoiceIdx === 1
                  width: (parent.width - Style.space(8)) / 2
                  height: Style.space(92)
                  radius: Style.space(8)
                  color: focused ? Util.alpha(root.accent, 0.24) : (cliArea.containsMouse ? Util.alpha(root.fg, 0.13) : Util.alpha(root.fg, 0.06))
                  border.width: focused ? 2 : 1
                  border.color: focused ? root.accent : Util.alpha(root.fg, 0.18)

                  Column {
                    anchors.centerIn: parent
                    width: parent.width - Style.space(16)
                    spacing: Style.space(4)
                    Text {
                      anchors.horizontalCenter: parent.horizontalCenter
                      textFormat: Text.PlainText; text: "\u{F018D}"
                      color: root.accent; font.family: root.fontFamily; font.pixelSize: Style.font.title + 6
                    }
                    Text {
                      anchors.horizontalCenter: parent.horizontalCenter
                      textFormat: Text.PlainText; text: "CLI Terminal"
                      color: root.fg; font.family: root.fontFamily; font.pixelSize: Style.font.body; font.bold: true
                    }
                    Text {
                      width: parent.width; horizontalAlignment: Text.AlignHCenter
                      textFormat: Text.PlainText; elide: Text.ElideRight
                      text: root.pendingAgentChoice ? (root.pendingAgentChoice.cliLabel || "Terminal CLI") : ""
                      color: root.subtleFg; font.family: root.fontFamily; font.pixelSize: Style.font.caption - 1
                    }
                  }
                  MouseArea {
                    id: cliArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onEntered: root.agentChoiceIdx = 1
                    onClicked: if (root.pendingAgentChoice) root.launchAgent(root.pendingAgentChoice.id, "cli", root.pendingAgentChoice.name)
                  }
                }
              }

              Rectangle {
                width: parent.width; height: Style.space(26); radius: Style.space(5)
                color: backAgArea.containsMouse ? Util.alpha(root.fg, 0.14) : Util.alpha(root.fg, 0.06)
                Text {
                  anchors.centerIn: parent; textFormat: Text.PlainText
                  text: "\u2190 Back to installed agents (Esc · 1 Desktop · 2 CLI)"
                  color: root.subtleFg; font.family: root.fontFamily; font.pixelSize: Style.font.caption - 1
                }
                MouseArea {
                  id: backAgArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                  onClicked: { root.pendingAgentChoice = null; botStage.forceActiveFocus() }
                }
              }
            }

            // ---- MODE LISTS: Sweep / Dev / Doctor / Plugins / Agents / Universal Search ----
            ListView {
              id: catListView
              visible: !root.questsOpen && ((root.globalQuery !== "") || (root.botMode !== "focus" && !(root.botMode === "agents" && root.pendingAgentChoice !== null)))
              width: parent.width
              height: Math.min(Style.space(220), Math.max(1, root.activeMenuOptions.length) * Style.space(35))
              model: root.activeMenuOptions
              spacing: Style.space(4)
              clip: true
              boundsBehavior: Flickable.StopAtBounds
              ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded; width: Style.space(6) }

              delegate: Rectangle {
                id: optRow
                required property var modelData
                required property int index
                readonly property bool isHighlight: !!modelData.isHighlight
                readonly property bool isKeyFocused: root.menuIndex === index
                readonly property string rowBadge: modelData.badge || ""
                readonly property string rowSubBadge: modelData.subBadge || ""
                readonly property bool canStar: !!(modelData.favKey)
                readonly property bool isStarred: canStar && root.isFavorited(modelData.favKey)

                width: catListView.width - (catListView.contentHeight > catListView.height ? Style.space(8) : 0)
                height: Style.space(31)
                radius: Style.cornerRadius > 0 ? Math.min(Style.cornerRadius, Style.space(7)) : Style.space(6)
                color: isKeyFocused
                       ? Util.alpha(root.accent, isHighlight ? 0.34 : 0.22)
                       : (optArea.containsMouse ? Util.alpha(root.fg, 0.13) : (isHighlight ? Util.alpha(root.accent, 0.13) : Util.alpha(root.fg, 0.04)))
                border.width: isKeyFocused ? 1.5 : (isHighlight || optArea.containsMouse ? 1 : 0)
                border.color: isKeyFocused ? root.accent : Util.alpha(root.accent, 0.55)

                Row {
                  anchors.fill: parent; anchors.leftMargin: Style.space(10); anchors.rightMargin: Style.space(8); spacing: Style.space(8)
                  Text {
                    anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText
                    text: optRow.modelData.icon
                    color: (optRow.isHighlight || optRow.isKeyFocused || optRow.modelData.isCustom) ? root.accent : root.subtleFg
                    font.family: root.fontFamily; font.pixelSize: Style.font.body
                  }
                  Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - Style.space(26) - (optBadgeRow.visible ? (optBadgeRow.implicitWidth + Style.space(8)) : 0)
                    textFormat: Text.PlainText
                    text: optRow.modelData.label
                    color: optRow.isHighlight ? root.accent : root.fg
                    font.family: root.fontFamily; font.pixelSize: Style.font.body
                    font.bold: optRow.isHighlight || optRow.isKeyFocused
                    elide: Text.ElideRight
                  }
                  Row {
                    id: optBadgeRow
                    visible: optRow.rowBadge !== "" || optRow.rowSubBadge !== "" || optRow.canStar
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Style.space(4)
                    Rectangle {
                      visible: optRow.rowSubBadge !== ""
                      radius: Style.space(4)
                      color: optRow.rowSubBadge === "off" ? Util.alpha(root.danger, 0.22) : Util.alpha(root.fg, 0.10)
                      implicitWidth: subBdgTxt.implicitWidth + Style.space(8); implicitHeight: Style.space(18)
                      Text { id: subBdgTxt; anchors.centerIn: parent; textFormat: Text.PlainText; text: optRow.rowSubBadge; color: optRow.rowSubBadge === "off" ? root.danger : root.subtleFg; font.family: root.fontFamily; font.pixelSize: Style.font.caption - 2; font.bold: true }
                    }
                    Rectangle {
                      visible: optRow.rowBadge !== ""
                      radius: Style.space(4)
                      color: optRow.isHighlight ? Util.alpha(root.accent, 0.24) : Util.alpha(root.fg, 0.10)
                      implicitWidth: bdgTxt.implicitWidth + Style.space(10); implicitHeight: Style.space(18)
                      Text { id: bdgTxt; anchors.centerIn: parent; textFormat: Text.PlainText; text: optRow.rowBadge; color: optRow.isHighlight ? root.accent : root.subtleFg; font.family: root.fontFamily; font.pixelSize: Style.font.caption - 2; font.bold: optRow.isHighlight }
                    }
                    Text {
                      visible: optRow.canStar
                      anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText
                      text: optRow.isStarred ? "\u2605" : "\u2606"
                      color: optRow.isStarred ? "#fbbf24" : root.subtleFg
                      font.family: root.fontFamily; font.pixelSize: Style.font.body
                      MouseArea {
                        anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor
                        onClicked: function(m) {
                          m.accepted = true
                          if (optRow.modelData.isPlugin) root.toggleFavorite("plugin", optRow.modelData.pluginId, optRow.modelData.label)
                          else if (optRow.modelData.isAgent) root.toggleFavorite("agent", optRow.modelData.agent.id, optRow.modelData.label)
                        }
                      }
                    }
                  }
                }
                MouseArea {
                  id: optArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                  onEntered: root.menuIndex = optRow.index
                  onClicked: root.activateMenuItem(optRow.modelData)
                }
              }
            }

            // Inline launch toast (for background services or status feedback)
            Text {
              visible: root.launchToast !== "" && (root.botMode === "plugins" || root.botMode === "agents")
              width: parent.width; textFormat: Text.PlainText; elide: Text.ElideRight
              text: root.launchToast
              color: root.accent; font.family: root.fontFamily; font.pixelSize: Style.font.caption
            }

            // ---- MODE 4: FOCUS BUDDY (Sprint Timer + Quick Pinned Commands + Break Wave) ----
            Column {
              visible: !root.questsOpen && root.globalQuery === "" && root.botMode === "focus"
              width: parent.width
              spacing: Style.space(7)

              // Focus Sprint Timer box
              Rectangle {
                width: parent.width
                height: Style.space(64)
                radius: Style.space(8)
                color: Util.alpha(root.accent, 0.10)
                border.width: 1; border.color: Util.alpha(root.accent, 0.4)

                Row {
                  anchors.fill: parent; anchors.margins: Style.space(10); spacing: Style.space(10)
                  Column {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - sprintBtns.implicitWidth - Style.space(10)
                    Text {
                      textFormat: Text.PlainText
                      text: root.formatCountdown(root.focusRemainingSec)
                      color: root.accent; font.family: root.fontFamily; font.pixelSize: Style.font.title + 6; font.bold: true
                    }
                    Text {
                      textFormat: Text.PlainText
                      text: root.focusRunning ? "Focus sprint active (+100 XP)" : "Pick a sprint duration"
                      color: root.subtleFg; font.family: root.fontFamily; font.pixelSize: Style.font.caption - 1
                    }
                  }
                  Row {
                    id: sprintBtns; anchors.verticalCenter: parent.verticalCenter; spacing: Style.space(5)
                    Repeater {
                      model: root.focusRunning ? [] : [15, 25, 50]
                      delegate: Rectangle {
                        required property int modelData
                        radius: Style.space(5); implicitWidth: Style.space(42); implicitHeight: Style.space(28)
                        color: root.accent
                        Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: modelData + "m"; color: root.bg; font.family: root.fontFamily; font.pixelSize: Style.font.caption; font.bold: true }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.startFocusSprint(modelData) }
                      }
                    }
                    Rectangle {
                      visible: root.focusRunning
                      radius: Style.space(5); implicitWidth: Style.space(64); implicitHeight: Style.space(28)
                      color: Util.alpha(root.danger, 0.85)
                      Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: "Stop"; color: root.bg; font.family: root.fontFamily; font.pixelSize: Style.font.caption; font.bold: true }
                      MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.focusRunning = false; root.focusRemainingSec = root.focusTotalSec } }
                    }
                  }
                }
              }

              // Hourly Break / Hydration Wave Toggle
              Rectangle {
                width: parent.width; height: Style.space(28); radius: Style.space(6)
                color: root.breakWaveEnabled ? Util.alpha(root.accent, 0.16) : Util.alpha(root.fg, 0.05)
                border.width: 1; border.color: root.breakWaveEnabled ? root.accent : Util.alpha(root.fg, 0.14)
                Row {
                  anchors.fill: parent; anchors.leftMargin: Style.space(10); anchors.rightMargin: Style.space(10); spacing: Style.space(8)
                  Text { anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText; text: "\u{F058C}"; color: root.accent; font.family: root.fontFamily; font.pixelSize: Style.font.body }
                  Text { anchors.verticalCenter: parent.verticalCenter; width: parent.width - Style.space(66); textFormat: Text.PlainText; text: "Hourly hydration & stretch wave"; color: root.fg; font.family: root.fontFamily; font.pixelSize: Style.font.caption }
                  Text { anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText; text: root.breakWaveEnabled ? "ON" : "OFF"; color: root.breakWaveEnabled ? root.accent : root.subtleFg; font.family: root.fontFamily; font.pixelSize: Style.font.caption; font.bold: true }
                }
                MouseArea {
                  anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                  onClicked: { root.breakWaveEnabled = !root.breakWaveEnabled; root.saveConfig() }
                }
              }

              // Quick Pinned Commands
              Text { textFormat: Text.PlainText; text: "Quick Pinned Commands (1-click run)"; color: root.subtleFg; font.family: root.fontFamily; font.pixelSize: Style.font.caption }
              ListView {
                id: pinListView
                width: parent.width
                height: Math.min(Style.space(98), (root.pinnedCommands.length || 1) * Style.space(32))
                model: root.pinnedCommands
                spacing: Style.space(4); clip: true
                delegate: Rectangle {
                  required property var modelData
                  required property int index
                  width: pinListView.width; height: Style.space(28); radius: Style.space(5)
                  color: pArea.containsMouse ? Util.alpha(root.fg, 0.13) : Util.alpha(root.fg, 0.05)
                  Row {
                    anchors.fill: parent; anchors.leftMargin: Style.space(8); anchors.rightMargin: Style.space(8); spacing: Style.space(6)
                    Text { anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText; text: "\u{F018D}"; color: root.accent; font.family: root.fontFamily; font.pixelSize: Style.font.caption }
                    Text { anchors.verticalCenter: parent.verticalCenter; width: parent.width - Style.space(42); textFormat: Text.PlainText; text: modelData.label; color: root.fg; font.family: root.fontFamily; font.pixelSize: Style.font.caption; elide: Text.ElideRight }
                    Text {
                      anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText; text: "\u{F0156}"; color: root.subtleFg; font.family: root.fontFamily; font.pixelSize: Style.font.caption
                      MouseArea {
                        anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor
                        onClicked: function(m) {
                          m.accepted = true
                          var arr = root.pinnedCommands.slice(); arr.splice(index, 1); root.pinnedCommands = arr; root.saveConfig()
                        }
                      }
                    }
                  }
                  MouseArea { id: pArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.runPinnedCommand(modelData) }
                }
              }

              // Inline + Pin command row
              Row {
                width: parent.width; spacing: Style.space(5)
                Rectangle {
                  width: parent.width * 0.36; height: Style.space(26); radius: Style.space(5)
                  color: Util.alpha(root.fg, 0.07); border.width: 1; border.color: pinLIn.activeFocus ? root.accent : Util.alpha(root.fg, 0.18)
                  TextInput {
                    id: pinLIn; anchors.fill: parent; anchors.margins: Style.space(5); verticalAlignment: Text.AlignVCenter
                    text: root.newPinLabel; onTextChanged: root.newPinLabel = text
                    color: root.fg; font.family: root.fontFamily; font.pixelSize: Style.font.caption; clip: true
                    Text { anchors.fill: parent; verticalAlignment: Text.AlignVCenter; visible: !parent.text; text: "Pin label"; color: root.subtleFg; font: parent.font }
                  }
                }
                Rectangle {
                  width: parent.width * 0.64 - Style.space(54); height: Style.space(26); radius: Style.space(5)
                  color: Util.alpha(root.fg, 0.07); border.width: 1; border.color: pinCIn.activeFocus ? root.accent : Util.alpha(root.fg, 0.18)
                  TextInput {
                    id: pinCIn; anchors.fill: parent; anchors.margins: Style.space(5); verticalAlignment: Text.AlignVCenter
                    text: root.newPinCmd; onTextChanged: root.newPinCmd = text
                    color: root.fg; font.family: root.fontFamily; font.pixelSize: Style.font.caption; clip: true
                    Text { anchors.fill: parent; verticalAlignment: Text.AlignVCenter; visible: !parent.text; text: "bash command..."; color: root.subtleFg; font: parent.font }
                  }
                }
                Rectangle {
                  width: Style.space(44); height: Style.space(26); radius: Style.space(5)
                  color: (root.newPinLabel.trim() !== "" && root.newPinCmd.trim() !== "") ? root.accent : Util.alpha(root.fg, 0.12)
                  Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: "+"; color: root.bg; font.family: root.fontFamily; font.pixelSize: Style.font.subtitle; font.bold: true }
                  MouseArea {
                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                    onClicked: {
                      var l = root.newPinLabel.trim(), c = root.newPinCmd.trim()
                      if (!l || !c) return
                      var arr = root.pinnedCommands.slice()
                      arr.push({ id: "p" + Date.now(), label: l, cmd: c })
                      root.pinnedCommands = arr; root.newPinLabel = ""; root.newPinCmd = ""; root.saveConfig()
                    }
                  }
                }
              }

              Text {
                visible: root.focusToast !== ""
                textFormat: Text.PlainText; text: root.focusToast; color: root.accent
                font.family: root.fontFamily; font.pixelSize: Style.font.caption
              }
            }

            Rectangle { width: parent.width; height: 1; color: Util.alpha(root.fg, 0.10) }

            // Footer: Edit me + Clean thanks + Keyboard hint
            Row {
              width: parent.width; spacing: Style.space(6)
              Rectangle {
                width: Style.space(106); height: Style.space(32); radius: Style.space(6)
                color: editBtnArea.containsMouse ? Util.alpha(root.fg, 0.16) : Util.alpha(root.fg, 0.07)
                border.width: editBtnArea.containsMouse ? 1 : 0; border.color: Util.alpha(root.accent, 0.55)
                Row {
                  anchors.centerIn: parent; spacing: Style.space(6)
                  Text { textFormat: Text.PlainText; text: "\u{F0493}"; color: root.accent; font.family: root.fontFamily; font.pixelSize: Style.font.body }
                  Text { textFormat: Text.PlainText; text: strings.t("opt.editMe"); color: root.fg; font.family: root.fontFamily; font.pixelSize: Style.font.caption; font.bold: true }
                }
                MouseArea { id: editBtnArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.openEditor() }
              }
              Rectangle {
                width: parent.width - Style.space(106) - Style.space(6); height: Style.space(32); radius: Style.space(6)
                color: cleanBtnArea.containsMouse ? Util.alpha(root.accent, 0.25) : Util.alpha(root.accent, 0.09)
                border.width: cleanBtnArea.containsMouse ? 1 : 0; border.color: Util.alpha(root.accent, 0.6)
                Row {
                  anchors.centerIn: parent; spacing: Style.space(6)
                  Text { textFormat: Text.PlainText; text: "\u{F012C}"; color: root.accent; font.family: root.fontFamily; font.pixelSize: Style.font.body }
                  Text { textFormat: Text.PlainText; text: strings.t("opt.clean"); color: root.accent; font.family: root.fontFamily; font.pixelSize: Style.font.caption; font.bold: true }
                }
                MouseArea { id: cleanBtnArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.dismiss() }
              }
            }

            Text {
              visible: !root.questsOpen
              width: parent.width; horizontalAlignment: Text.AlignHCenter; textFormat: Text.PlainText
              text: "\u2190\u2192 mode (1-6) · / jump · q quests · p mini pet · Esc hide"
              color: root.subtleFg; opacity: 0.72; font.family: root.fontFamily; font.pixelSize: Style.font.caption - 1
            }
          }

          // ---- STATE B: SCANNING / SNIFFING ----
          Column {
            id: scanCol
            visible: root.botState === "scanning" || root.botState === "sniffing"
            width: parent.width; spacing: Style.space(6)
            Text { width: parent.width; textFormat: Text.PlainText; wrapMode: Text.Wrap; text: root.botState === "sniffing" ? strings.t("sniffing") : strings.t("scanning").arg(root.activeCategoryLabel || root.activeCategory); color: root.fg; font.family: root.fontFamily; font.pixelSize: Style.font.subtitle; font.bold: true }
            Text { width: parent.width; textFormat: Text.PlainText; text: root.botState === "sniffing" ? "Comparing disk space across targets..." : "Executing bash scan script..."; color: root.subtleFg; font.family: root.fontFamily; font.pixelSize: Style.font.caption }
          }

          // ---- STATE C: PRESENTING ("here you are") ----
          Column {
            id: presentCol
            visible: root.botState === "presenting"
            spacing: Style.space(4)
            Text { textFormat: Text.PlainText; text: root.voiceLine("hereYouAre"); color: root.accent; font.family: root.fontFamily; font.pixelSize: Style.font.title; font.bold: true }
            Text { textFormat: Text.PlainText; text: (root.resultTitle || root.activeCategoryLabel) + " (" + root.resultItems.length + ")"; color: root.subtleFg; font.family: root.fontFamily; font.pixelSize: Style.font.caption }
          }

          // ---- STATE C2: CLEANING ----
          Column {
            id: cleanCol
            visible: root.botState === "cleaning"
            spacing: Style.space(4)
            Text { textFormat: Text.PlainText; text: root.voiceLine("cleaning"); color: root.accent; font.family: root.fontFamily; font.pixelSize: Style.font.title; font.bold: true }
            Text { textFormat: Text.PlainText; text: root.actionBusyLabel !== "" ? root.actionBusyLabel : (root.statusMessage || root.resultTitle); color: root.subtleFg; font.family: root.fontFamily; font.pixelSize: Style.font.caption }
          }

          // ---- STATE C3: CELEBRATING ----
          Column {
            id: celebCol
            visible: root.botState === "celebrating"
            spacing: Style.space(4)
            Text { textFormat: Text.PlainText; text: root.hypeHeadline || strings.t("celebrating"); color: root.accent; font.family: root.fontFamily; font.pixelSize: Style.font.subtitle + 1; font.bold: true }
            Text { textFormat: Text.PlainText; text: "Lv." + root.level + " " + root.rank + " · " + root.diskCleanScore + "% Clean"; color: root.subtleFg; font.family: root.fontFamily; font.pixelSize: Style.font.caption }
          }

          // ---- STATE C4: SLEEPY ----
          Column {
            id: sleepCol
            visible: root.botState === "sleepy"
            spacing: Style.space(3)
            Text { textFormat: Text.PlainText; text: strings.t("sleepy"); color: root.subtleFg; font.family: root.fontFamily; font.pixelSize: Style.font.body; font.bold: true }
          }

          // ---- STATE D: TABBED "EDIT ME" PANEL (Look | List | Rules with Visual Folder Chips!) ----
          Column {
            id: editCol
            visible: root.botState === "editing"
            width: parent.width; spacing: Style.space(8)

            Row {
              width: parent.width; spacing: Style.space(6)
              Text { anchors.verticalCenter: parent.verticalCenter; width: parent.width - editTabsRow.implicitWidth - Style.space(6); textFormat: Text.PlainText; text: "\u{F0493}  " + strings.t("edit.title"); color: root.accent; font.family: root.fontFamily; font.pixelSize: Style.font.subtitle; font.bold: true }
              Row {
                id: editTabsRow; spacing: Style.space(4)
                Repeater {
                  model: [{ idx: 0, labelKey: "edit.tabLook" }, { idx: 1, labelKey: "edit.tabList" }, { idx: 2, labelKey: "edit.tabRules" }]
                  delegate: Rectangle {
                    required property var modelData
                    readonly property bool active: root.editTab === modelData.idx
                    radius: Style.space(5); color: active ? root.accent : Util.alpha(root.fg, 0.08)
                    implicitWidth: tLbl.implicitWidth + Style.space(14); implicitHeight: Style.space(26)
                    Text { id: tLbl; anchors.centerIn: parent; textFormat: Text.PlainText; text: strings.t(modelData.labelKey); color: active ? root.bg : root.fg; font.family: root.fontFamily; font.pixelSize: Style.font.caption; font.bold: active }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.editTab = modelData.idx }
                  }
                }
              }
            }

            // TAB 0: LOOK
            Column {
              visible: root.editTab === 0; width: parent.width; spacing: Style.space(7)
              Text { textFormat: Text.PlainText; text: strings.t("edit.corner"); color: root.subtleFg; font.family: root.fontFamily; font.pixelSize: Style.font.caption }
              Grid {
                columns: 2; columnSpacing: Style.space(6); rowSpacing: Style.space(6); width: parent.width
                Repeater {
                  model: [{ id: "top-left", labelKey: "edit.corner.tl" }, { id: "top-right", labelKey: "edit.corner.tr" }, { id: "bottom-left", labelKey: "edit.corner.bl" }, { id: "bottom-right", labelKey: "edit.corner.br" }]
                  delegate: Rectangle {
                    required property var modelData
                    readonly property bool active: root.draftCorner === modelData.id
                    width: (editCol.width - Style.space(6)) / 2; height: Style.space(28); radius: Style.space(6)
                    color: active ? root.accent : Util.alpha(root.fg, 0.07); border.width: 1; border.color: active ? root.accent : Util.alpha(root.fg, 0.16)
                    Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: strings.t(modelData.labelKey); color: active ? root.bg : root.fg; font.family: root.fontFamily; font.pixelSize: Style.font.caption; font.bold: active }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.draftCorner = modelData.id; root.corner = modelData.id } }
                  }
                }
              }
              Row {
                width: parent.width; spacing: Style.space(8)
                Column {
                  width: parent.width * 0.58; spacing: Style.space(3)
                  Text { textFormat: Text.PlainText; text: strings.t("edit.size"); color: root.subtleFg; font.family: root.fontFamily; font.pixelSize: Style.font.caption }
                  Row {
                    spacing: Style.space(4)
                    Repeater {
                      model: [{ v: 0.85, k: "edit.size.sm" }, { v: 1.0, k: "edit.size.md" }, { v: 1.2, k: "edit.size.lg" }]
                      delegate: Rectangle {
                        required property var modelData
                        readonly property bool active: Math.abs(root.draftBotScale - modelData.v) < 0.05
                        radius: Style.space(5); implicitWidth: szL.implicitWidth + Style.space(14); implicitHeight: Style.space(28)
                        color: active ? root.accent : Util.alpha(root.fg, 0.07)
                        Text { id: szL; anchors.centerIn: parent; textFormat: Text.PlainText; text: strings.t(modelData.k); color: active ? root.bg : root.fg; font.family: root.fontFamily; font.pixelSize: Style.font.caption; font.bold: active }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.draftBotScale = modelData.v; root.botScale = modelData.v } }
                      }
                    }
                  }
                }
                Column {
                  width: parent.width * 0.42 - Style.space(8); spacing: Style.space(3)
                  Text { textFormat: Text.PlainText; text: strings.t("edit.sound"); color: root.subtleFg; font.family: root.fontFamily; font.pixelSize: Style.font.caption }
                  Rectangle {
                    width: parent.width; height: Style.space(28); radius: Style.space(5)
                    color: root.draftSoundEnabled ? Util.alpha(root.accent, 0.22) : Util.alpha(root.fg, 0.07)
                    border.width: 1; border.color: root.draftSoundEnabled ? root.accent : Util.alpha(root.fg, 0.18)
                    Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: root.draftSoundEnabled ? "\u{F057E} On" : "\u{F0581} Off"; color: root.draftSoundEnabled ? root.accent : root.subtleFg; font.family: root.fontFamily; font.pixelSize: Style.font.caption; font.bold: true }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.draftSoundEnabled = !root.draftSoundEnabled }
                  }
                }
              }
              Column {
                width: parent.width; spacing: Style.space(3)
                Text { textFormat: Text.PlainText; text: strings.t("edit.name"); color: root.subtleFg; font.family: root.fontFamily; font.pixelSize: Style.font.caption }
                Rectangle {
                  width: parent.width; height: Style.space(28); radius: Style.space(6); color: Util.alpha(root.fg, 0.07); border.width: 1; border.color: nameIn.activeFocus ? root.accent : Util.alpha(root.fg, 0.2)
                  TextInput { id: nameIn; anchors.fill: parent; anchors.leftMargin: Style.space(8); anchors.rightMargin: Style.space(8); verticalAlignment: Text.AlignVCenter; text: root.draftBotName; onTextChanged: root.draftBotName = text; color: root.fg; font.family: root.fontFamily; font.pixelSize: Style.font.caption }
                }
              }
              Column {
                width: parent.width; spacing: Style.space(4)
                Text { textFormat: Text.PlainText; text: strings.t("edit.accent"); color: root.subtleFg; font.family: root.fontFamily; font.pixelSize: Style.font.caption }
                Row {
                  spacing: Style.space(8)
                  Repeater {
                    model: [{ hex: "", lbl: "Theme" }, { hex: "#34d399", lbl: "" }, { hex: "#38bdf8", lbl: "" }, { hex: "#fbbf24", lbl: "" }, { hex: "#f472b6", lbl: "" }, { hex: "#a78bfa", lbl: "" }]
                    delegate: Rectangle {
                      required property var modelData
                      readonly property bool active: root.draftAccentOverride === modelData.hex
                      width: modelData.lbl !== "" ? Style.space(58) : Style.space(26); height: Style.space(26); radius: Style.space(6)
                      color: modelData.hex !== "" ? modelData.hex : Util.alpha(Commons.Color.accent, 0.25)
                      border.width: active ? 2 : 1; border.color: active ? root.fg : Util.alpha(root.fg, 0.25)
                      Text { visible: modelData.lbl !== ""; anchors.centerIn: parent; textFormat: Text.PlainText; text: modelData.lbl; color: root.fg; font.family: root.fontFamily; font.pixelSize: Style.font.caption - 1; font.bold: active }
                      MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.draftAccentOverride = modelData.hex; root.accentOverride = modelData.hex } }
                    }
                  }
                }
              }
              // Unlockable Wardrobe Cosmetics (live-previews on bot!)
              Column {
                width: parent.width; spacing: Style.space(4)
                Text { textFormat: Text.PlainText; text: "Wardrobe (unlock with XP — current Lv." + root.level + ")"; color: root.subtleFg; font.family: root.fontFamily; font.pixelSize: Style.font.caption }
                Flow {
                  width: parent.width; spacing: Style.space(5)
                  Repeater {
                    model: [
                      { id: "auto",    lbl: "Auto",       req: 1 },
                      { id: "classic", lbl: "Classic",    req: 1 },
                      { id: "shades",  lbl: "Shades",     req: 2 },
                      { id: "cats",    lbl: "Cat Ears",   req: 3 },
                      { id: "crown",   lbl: "Crown",      req: 4 },
                      { id: "wizard",  lbl: "Wizard",     req: 5 },
                      { id: "halo",    lbl: "Halo+Gold",  req: 6 }
                    ]
                    delegate: Rectangle {
                      required property var modelData
                      readonly property bool unlocked: root.level >= modelData.req
                      readonly property bool active: root.draftWardrobe === modelData.id
                      height: Style.space(24); width: wdLbl.implicitWidth + Style.space(12); radius: Style.space(5)
                      color: active ? root.accent : (unlocked ? Util.alpha(root.fg, 0.08) : Util.alpha(root.fg, 0.03))
                      border.width: 1; border.color: active ? root.accent : Util.alpha(root.fg, unlocked ? 0.18 : 0.08)
                      Text {
                        id: wdLbl; anchors.centerIn: parent; textFormat: Text.PlainText
                        text: unlocked ? modelData.lbl : ("\u{F033E} " + modelData.lbl + " Lv." + modelData.req)
                        color: active ? root.bg : (unlocked ? root.fg : root.subtleFg)
                        opacity: unlocked ? 1.0 : 0.6
                        font.family: root.fontFamily; font.pixelSize: Style.font.caption - 1; font.bold: active
                      }
                      MouseArea {
                        anchors.fill: parent; cursorShape: unlocked ? Qt.PointingHandCursor : Qt.ForbiddenCursor
                        onClicked: if (unlocked) { root.draftWardrobe = modelData.id; root.wardrobe = modelData.id }
                      }
                    }
                  }
                }
              }

              // Personality Voice Pack
              Column {
                width: parent.width; spacing: Style.space(4)
                Text { textFormat: Text.PlainText; text: "Personality voice"; color: root.subtleFg; font.family: root.fontFamily; font.pixelSize: Style.font.caption }
                Row {
                  width: parent.width; spacing: Style.space(5)
                  Repeater {
                    model: [
                      { id: "buddy",   lbl: "Buddy" },
                      { id: "janitor", lbl: "Janitor" },
                      { id: "cyber",   lbl: "Cyber AI" },
                      { id: "zen",     lbl: "Zen" }
                    ]
                    delegate: Rectangle {
                      required property var modelData
                      readonly property bool active: root.draftPersonality === modelData.id
                      width: (editCol.width - Style.space(15)) / 4; height: Style.space(26); radius: Style.space(5)
                      color: active ? root.accent : Util.alpha(root.fg, 0.07)
                      border.width: 1; border.color: active ? root.accent : Util.alpha(root.fg, 0.16)
                      Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: modelData.lbl; color: active ? root.bg : root.fg; font.family: root.fontFamily; font.pixelSize: Style.font.caption - 1; font.bold: active }
                      MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.draftPersonality = modelData.id }
                    }
                  }
                }
              }
            }

            // TAB 1: LIST
            Column {
              visible: root.editTab === 1; width: parent.width; spacing: Style.space(6)
              Text { textFormat: Text.PlainText; text: strings.t("edit.categories"); color: root.subtleFg; font.family: root.fontFamily; font.pixelSize: Style.font.caption }
              ListView {
                id: editCatList; width: parent.width; height: Style.space(132); model: root.builtinCategories; spacing: Style.space(3); clip: true
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded; width: Style.space(6) }
                delegate: Rectangle {
                  required property var modelData
                  readonly property bool shown: !root.draftHiddenCategories[modelData.key]
                  width: editCatList.width - Style.space(8); height: Style.space(26); radius: Style.space(5)
                  color: shown ? Util.alpha(root.accent, 0.12) : Util.alpha(root.fg, 0.04)
                  Row {
                    anchors.fill: parent; anchors.leftMargin: Style.space(8); anchors.rightMargin: Style.space(8); spacing: Style.space(8)
                    Text { anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText; text: shown ? "\u{F0132}" : "\u{F0131}"; color: shown ? root.accent : root.subtleFg; font.family: root.fontFamily; font.pixelSize: Style.font.body }
                    Text { anchors.verticalCenter: parent.verticalCenter; width: parent.width - Style.space(24); textFormat: Text.PlainText; text: strings.t(modelData.labelKey); color: shown ? root.fg : root.subtleFg; font.family: root.fontFamily; font.pixelSize: Style.font.caption; elide: Text.ElideRight }
                  }
                  MouseArea {
                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                    onClicked: {
                      var next = Object.assign({}, root.draftHiddenCategories)
                      if (next[modelData.key]) delete next[modelData.key]; else next[modelData.key] = true
                      root.draftHiddenCategories = next
                    }
                  }
                }
              }
              Column {
                visible: root.draftCustomTargets.length > 0; width: parent.width; spacing: Style.space(3)
                Repeater {
                  model: root.draftCustomTargets
                  delegate: Rectangle {
                    required property var modelData; required property int index
                    width: parent.width; height: Style.space(24); radius: Style.space(5); color: Util.alpha(root.accent, 0.10)
                    Row {
                      anchors.fill: parent; anchors.leftMargin: Style.space(8); anchors.rightMargin: Style.space(8); spacing: Style.space(6)
                      Text { anchors.verticalCenter: parent.verticalCenter; width: parent.width - Style.space(24); textFormat: Text.PlainText; text: "\u{F018D} " + modelData.label; color: root.fg; font.family: root.fontFamily; font.pixelSize: Style.font.caption; elide: Text.ElideRight }
                      Text {
                        anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText; text: "\u{F0156}"; color: root.danger; font.family: root.fontFamily; font.pixelSize: Style.font.caption
                        MouseArea { anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor; onClicked: { var arr = root.draftCustomTargets.slice(); arr.splice(index, 1); root.draftCustomTargets = arr } }
                      }
                    }
                  }
                }
              }
              Text { textFormat: Text.PlainText; text: "+ " + strings.t("edit.customAdd"); color: root.accent; font.family: root.fontFamily; font.pixelSize: Style.font.caption; font.bold: true }
              Row {
                width: parent.width; spacing: Style.space(6)
                Rectangle {
                  width: parent.width * 0.40; height: Style.space(26); radius: Style.space(5); color: Util.alpha(root.fg, 0.07); border.width: 1; border.color: custLblIn.activeFocus ? root.accent : Util.alpha(root.fg, 0.18)
                  TextInput { id: custLblIn; anchors.fill: parent; anchors.margins: Style.space(5); verticalAlignment: Text.AlignVCenter; text: root.newCustomLabel; onTextChanged: root.newCustomLabel = text; color: root.fg; font.family: root.fontFamily; font.pixelSize: Style.font.caption; clip: true; Text { anchors.fill: parent; verticalAlignment: Text.AlignVCenter; visible: !parent.text; text: "Label"; color: root.subtleFg; font: parent.font } }
                }
                Rectangle {
                  width: parent.width * 0.60 - Style.space(6); height: Style.space(26); radius: Style.space(5); color: Util.alpha(root.fg, 0.07); border.width: 1; border.color: custCmdIn.activeFocus ? root.accent : Util.alpha(root.fg, 0.18)
                  TextInput { id: custCmdIn; anchors.fill: parent; anchors.margins: Style.space(5); verticalAlignment: Text.AlignVCenter; text: root.newCustomScanCmd; onTextChanged: root.newCustomScanCmd = text; color: root.fg; font.family: root.fontFamily; font.pixelSize: Style.font.caption; clip: true; Text { anchors.fill: parent; verticalAlignment: Text.AlignVCenter; visible: !parent.text; text: "find ~/tmp -type f"; color: root.subtleFg; font: parent.font } }
                }
              }
              Row {
                width: parent.width; spacing: Style.space(6)
                Rectangle {
                  width: parent.width - Style.space(62); height: Style.space(26); radius: Style.space(5); color: Util.alpha(root.fg, 0.07); border.width: 1; border.color: custRemIn.activeFocus ? root.accent : Util.alpha(root.fg, 0.18)
                  TextInput { id: custRemIn; anchors.fill: parent; anchors.margins: Style.space(5); verticalAlignment: Text.AlignVCenter; text: root.newCustomRemCmd; onTextChanged: root.newCustomRemCmd = text; color: root.fg; font.family: root.fontFamily; font.pixelSize: Style.font.caption; clip: true; Text { anchors.fill: parent; verticalAlignment: Text.AlignVCenter; visible: !parent.text; text: strings.t("edit.customRem"); color: root.subtleFg; font: parent.font } }
                }
                Rectangle {
                  width: Style.space(56); height: Style.space(26); radius: Style.space(5)
                  color: (root.newCustomLabel.trim() !== "" && root.newCustomScanCmd.trim() !== "") ? root.accent : Util.alpha(root.fg, 0.12)
                  Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: "Add"; color: root.bg; font.family: root.fontFamily; font.pixelSize: Style.font.caption; font.bold: true }
                  MouseArea {
                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                    onClicked: {
                      var l = root.newCustomLabel.trim(), c = root.newCustomScanCmd.trim()
                      if (!l || !c) return
                      var arr = root.draftCustomTargets.slice()
                      arr.push({ id: "t" + Date.now(), label: l, scanCmd: c, removeCmd: root.newCustomRemCmd.trim(), permCmd: "" })
                      root.draftCustomTargets = arr; root.newCustomLabel = ""; root.newCustomScanCmd = ""; root.newCustomRemCmd = ""
                    }
                  }
                }
              }
            }

            // TAB 2: RULES (Thresholds + 1-Click Visual Folder Chips + Schedule + Low Disk)
            Column {
              visible: root.editTab === 2; width: parent.width; spacing: Style.space(7)
              Row {
                width: parent.width; spacing: Style.space(8)
                Column {
                  width: (parent.width - Style.space(8)) / 2; spacing: Style.space(3)
                  Text { textFormat: Text.PlainText; text: strings.t("edit.minMb"); color: root.subtleFg; font.family: root.fontFamily; font.pixelSize: Style.font.caption }
                  Rectangle {
                    width: parent.width; height: Style.space(28); radius: Style.space(6); color: Util.alpha(root.fg, 0.07); border.width: 1; border.color: minMbIn.activeFocus ? root.accent : Util.alpha(root.fg, 0.2)
                    TextInput { id: minMbIn; anchors.fill: parent; anchors.leftMargin: Style.space(8); anchors.rightMargin: Style.space(8); verticalAlignment: Text.AlignVCenter; text: root.draftMinMb; onTextChanged: root.draftMinMb = text; color: root.fg; font.family: root.fontFamily; font.pixelSize: Style.font.body; inputMethodHints: Qt.ImhDigitsOnly }
                  }
                }
                Column {
                  width: (parent.width - Style.space(8)) / 2; spacing: Style.space(3)
                  Text { textFormat: Text.PlainText; text: strings.t("edit.staleDays"); color: root.subtleFg; font.family: root.fontFamily; font.pixelSize: Style.font.caption }
                  Rectangle {
                    width: parent.width; height: Style.space(28); radius: Style.space(6); color: Util.alpha(root.fg, 0.07); border.width: 1; border.color: staleIn.activeFocus ? root.accent : Util.alpha(root.fg, 0.2)
                    TextInput { id: staleIn; anchors.fill: parent; anchors.leftMargin: Style.space(8); anchors.rightMargin: Style.space(8); verticalAlignment: Text.AlignVCenter; text: root.draftStaleDays; onTextChanged: root.draftStaleDays = text; color: root.fg; font.family: root.fontFamily; font.pixelSize: Style.font.body; inputMethodHints: Qt.ImhDigitsOnly }
                  }
                }
              }

              // 1-Click Visual Target Folder Chips (replaces raw typing!)
              Column {
                width: parent.width; spacing: Style.space(4)
                Text { textFormat: Text.PlainText; text: strings.t("edit.projectDirs"); color: root.subtleFg; font.family: root.fontFamily; font.pixelSize: Style.font.caption }
                Flow {
                  width: parent.width; spacing: Style.space(5)
                  Repeater {
                    model: root.homeFolders
                    delegate: Rectangle {
                      required property var modelData
                      readonly property bool active: root.parseDirList(root.draftProjectDirs).indexOf(modelData.path) >= 0
                      height: Style.space(24); width: fChipL.implicitWidth + Style.space(14); radius: Style.space(5)
                      color: active ? root.accent : Util.alpha(root.fg, 0.07)
                      border.width: 1; border.color: active ? root.accent : Util.alpha(root.fg, 0.16)
                      Text { id: fChipL; anchors.centerIn: parent; textFormat: Text.PlainText; text: (active ? "\u2713 " : "+ ") + modelData.name; color: active ? root.bg : root.fg; font.family: root.fontFamily; font.pixelSize: Style.font.caption - 1; font.bold: active }
                      MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.toggleDraftProjectFolder(modelData.path) }
                    }
                  }
                }
              }

              Column {
                width: parent.width; spacing: Style.space(3)
                Text { textFormat: Text.PlainText; text: strings.t("edit.schedule"); color: root.subtleFg; font.family: root.fontFamily; font.pixelSize: Style.font.caption }
                Row {
                  spacing: Style.space(6)
                  Repeater {
                    model: [{ id: "off", l: "Off" }, { id: "daily", l: "Daily" }, { id: "weekly", l: "Weekly" }]
                    delegate: Rectangle {
                      required property var modelData
                      readonly property bool active: root.draftScheduleMode === modelData.id
                      radius: Style.space(5); implicitWidth: scL.implicitWidth + Style.space(18); implicitHeight: Style.space(26)
                      color: active ? root.accent : Util.alpha(root.fg, 0.07)
                      Text { id: scL; anchors.centerIn: parent; textFormat: Text.PlainText; text: modelData.l; color: active ? root.bg : root.fg; font.family: root.fontFamily; font.pixelSize: Style.font.caption; font.bold: active }
                      MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.draftScheduleMode = modelData.id }
                    }
                  }
                }
              }

              Column {
                width: parent.width; spacing: Style.space(3)
                Text { textFormat: Text.PlainText; text: strings.t("edit.lowDisk"); color: root.subtleFg; font.family: root.fontFamily; font.pixelSize: Style.font.caption }
                Row {
                  spacing: Style.space(5)
                  Repeater {
                    model: [{ v: 0, l: "Off" }, { v: 15, l: "15 GB" }, { v: 25, l: "25 GB" }, { v: 50, l: "50 GB" }, { v: 100, l: "100 GB" }]
                    delegate: Rectangle {
                      required property var modelData
                      readonly property bool active: root.draftLowDiskGb === modelData.v
                      radius: Style.space(5); implicitWidth: ldL.implicitWidth + Style.space(14); implicitHeight: Style.space(26)
                      color: active ? root.accent : Util.alpha(root.fg, 0.07)
                      Text { id: ldL; anchors.centerIn: parent; textFormat: Text.PlainText; text: modelData.l; color: active ? root.bg : root.fg; font.family: root.fontFamily; font.pixelSize: Style.font.caption; font.bold: active }
                      MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.draftLowDiskGb = modelData.v }
                    }
                  }
                }
              }
            }

            // Save / Back footer
            Row {
              width: parent.width; spacing: Style.space(8)
              Rectangle {
                width: (parent.width - Style.space(8)) / 2; height: Style.space(32); radius: Style.space(6)
                color: saveArea.containsMouse ? Util.alpha(root.accent, 0.9) : root.accent
                Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: strings.t("edit.save"); color: root.bg; font.family: root.fontFamily; font.pixelSize: Style.font.caption; font.bold: true }
                MouseArea {
                  id: saveArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                  onClicked: {
                    root.corner = root.draftCorner
                    root.botScale = root.draftBotScale
                    if (root.draftBotName.trim() !== "") root.botName = root.draftBotName.trim().slice(0, 28)
                    root.accentOverride = root.draftAccentOverride
                    root.wardrobe = root.draftWardrobe
                    root.personality = root.draftPersonality
                    root.soundEnabled = root.draftSoundEnabled
                    var mb = parseInt(root.draftMinMb, 10); if (!isNaN(mb) && mb >= 1) root.largeFileMinMb = mb
                    var d = parseInt(root.draftStaleDays, 10); if (!isNaN(d) && d >= 0) root.staleDays = d
                    if (root.draftProjectDirs.trim() !== "") root.projectDirs = root.draftProjectDirs.trim()
                    root.scheduleMode = root.draftScheduleMode
                    root.lowDiskGb = root.draftLowDiskGb
                    root.hiddenCategories = Object.assign({}, root.draftHiddenCategories)
                    root.customTargets = JSON.parse(JSON.stringify(root.draftCustomTargets))
                    root.saveConfig()
                    root.botState = "thinking"
                    idleSleepTimer.restart()
                    Qt.callLater(function() { botStage.forceActiveFocus() })
                  }
                }
              }
              Rectangle {
                width: (parent.width - Style.space(8)) / 2; height: Style.space(32); radius: Style.space(6)
                color: backArea.containsMouse ? Util.alpha(root.fg, 0.16) : Util.alpha(root.fg, 0.08)
                border.width: 1; border.color: Util.alpha(root.fg, 0.2)
                Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: strings.t("edit.back"); color: root.fg; font.family: root.fontFamily; font.pixelSize: Style.font.caption }
                MouseArea {
                  id: backArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                  onClicked: {
                    root.corner = root.savedCorner
                    root.botScale = root.savedBotScale
                    root.accentOverride = root.savedAccentOverride
                    root.wardrobe = root.savedWardrobe
                    root.loadConfig()
                    root.botState = "thinking"
                    idleSleepTimer.restart()
                    Qt.callLater(function() { botStage.forceActiveFocus() })
                  }
                }
              }
            }
          }
        }
      }

      Rectangle {
        visible: root.opened && !root.pinnedMini
        width: Style.space(8); height: width; radius: width / 2; color: root.accent
        x: root.isLeftCorner ? (bubbleCard.x - width - Style.space(2)) : (bubbleCard.x + bubbleCard.width + Style.space(2))
        y: root.isTopCorner ? (avatar.y + Style.space(38)) : (avatar.y + Style.space(42))
      }

      BotAvatar {
        id: avatar
        x: root.pinnedMini ? 0 : (root.isLeftCorner ? 0 : (bubbleCard.width + botStage.gap))
        y: root.pinnedMini ? Style.space(14) : (root.isTopCorner ? 0 : Math.max(0, botStage.height - height))
        mood: root.botState
        botMode: root.botMode
        wardrobe: root.wardrobe
        systemAlert: root.alertType
        miniStatusText: root.pinnedMini
                        ? (root.focusRunning
                           ? ("\u{F02CB} " + root.formatCountdown(root.focusRemainingSec))
                           : (root.alertType === "ram"
                              ? ("RAM " + root.ramPct + "%!")
                              : (avatarHover.containsMouse ? root.botName : "")))
                        : ""
        faceLeft: !root.isLeftCorner
        botScale: root.botScale
        accentOverride: root.accentOverride
        botLevel: root.level
        trackingMouse: root.trackingMouse
        trackX: root.trackX
        trackY: root.trackY

        MouseArea {
          id: avatarHover
          anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
          onClicked: {
            if (root.pinnedMini) {
              root.pinnedMini = false
              root.refreshStats()
              Qt.callLater(function() { botStage.forceActiveFocus() })
            } else if (root.botState === "sleepy") root.wakeUp()
            else if (root.botState === "presenting") root.botState = "thinking"
            else root.petBot()
          }
        }
      }
    }
  }

  // =========================================================================
  // 2) Tiled / Dwindle / Scrollable Hyprland Results Window
  // =========================================================================
  FloatingWindow {
    id: resultsWindow
    visible: root.resultsVisible
    title: root.botName + " — " + (root.resultTitle || "Results")
    color: Commons.Color.menu.background
    implicitWidth: Style.space(1040)
    implicitHeight: Style.space(680)
    minimumSize: Qt.size(600, 440)

    onClosed: root.handleResultsClosed()
    onVisibleChanged: if (!visible && root.resultsVisible) root.handleResultsClosed()

    ResultsView {
      id: resultsView
      anchors.fill: parent
      strings: strings
      category: root.activeCategory
      title: root.resultTitle
      note: root.resultNote
      errorText: root.resultError
      loading: root.scanning
      busy: root.actionBusy
      busyLabel: root.actionBusyLabel
      keptCount: root.resultKeptCount
      items: root.resultItems
      statusMessage: root.statusMessage
      statusIsError: root.statusIsError
      accentOverride: root.accentOverride
      previewCommands: root.previewCommands
      previewLoading: root.previewLoading
      previewLoadedAction: root.previewLoadedAction
      previewLoadedSignature: root.previewLoadedSignature
      previewLoadedItems: root.previewLoadedItems

      supportsFolders: root.activeCategorySupportsFolders
      activeFolders: root.activeCategoryFolders
      homeFolders: root.homeFolders
      browseCurrent: root.browseCurrent
      browseParent: root.browseParent
      browseCanGoUp: root.browseCanGoUp
      browseFolders: root.browseFolders

      onActionRequested: function(action, selectedItems) { root.runAction(action, selectedItems) }
      onPreviewRequested: function(mode, selectedItems, signature) { root.runPreview(mode, selectedItems, signature) }
      onClearPreviewRequested: { root.clearPreview() }
      onRevealRequested: function(item) { root.revealItem(item) }
      onRescanRequested: {
        root.startScan(root.activeCategory, root.activeCategoryLabel, root.activeCustomScanCmd, root.activeCustomRemoveCmd, root.activeCustomPermCmd)
      }
      onRestoreKeptRequested: { root.runAction("clear-kept", []) }
      onCloseRequested: { root.handleResultsClosed() }
      onPointerMoved: function(nx, ny, active) {
        root.trackX = nx
        root.trackY = ny
        root.trackingMouse = active
      }
      onRowToggled: function(count) {
        root.trackingMouse = true
        avatar.pulseSelect()
      }
      onToggleFolderRequested: function(folderPath) { root.toggleCategoryFolder(folderPath) }
      onBrowseFolderRequested: function(folderPath) { root.browseFolder(folderPath) }
    }
  }
}
