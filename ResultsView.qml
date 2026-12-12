import QtQuick
import QtQuick.Controls
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Scrollable multi-select table hosted inside the Hyprland-tiled FloatingWindow.
// Features:
//  - Full keyboard arrow navigation (Up/Down/Space/Return/Ctrl+A/Ctrl+O/p/r/Esc)
//  - Interactive Target-Folder Chip Bar + Drill-Down Folder Browser for folder-based scans
//  - Sort pills (Size / Age / Name), Open/Reveal per row, Exact Bash Command Preview
//  - Context-aware 3-action bar; stays OPEN after every action until explicitly closed.
Item {
  id: view

  property var strings: null
  property string category: ""
  property string title: ""
  property string note: ""
  property string errorText: ""
  property bool loading: false
  property bool busy: false
  property string busyLabel: ""
  property int keptCount: 0
  property var items: []
  property string statusMessage: ""
  property bool statusIsError: false
  property string accentOverride: ""

  // Folder targeting state (fed by StaleBot & folders.sh)
  property bool supportsFolders: false
  property var activeFolders: []       // ["~/Projects", "~/Work"]
  property var homeFolders: []         // [{ name, path, absPath, isGit }]
  property string browseCurrent: "~"
  property string browseParent: "~"
  property bool browseCanGoUp: false
  property var browseFolders: []       // [{ name, path, absPath, isGit, hasChildren }]
  property bool folderPickerOpen: false

  // Command preview drawer & snapshot-bound confirmation state
  property bool previewOpen: false
  property var previewCommands: []
  property bool previewLoading: false
  property string previewLoadedAction: ""
  property string previewLoadedSignature: ""
  property var previewLoadedItems: []
  property string previewMode: "remove"

  // Selection, Focus & Sort state
  property var selectedMap: ({})
  property int selectedCount: 0
  property real selectedBytes: 0
  property int focusedIndex: 0
  property string filterText: ""
  property string sortBy: "size"
  property bool sortDesc: true
  property string pendingConfirmAction: "" // "" | "remove" | "remove-permanent"
  property string pendingConfirmSignature: ""
  property var pendingConfirmItems: []
  readonly property bool confirmPermanent: pendingConfirmAction !== ""
  readonly property bool previewMatchesConfirmation: {
    if (pendingConfirmAction === "" || previewLoading) return false
    if (!previewOpen) return false
    if (!previewCommands || previewCommands.length === 0) return false
    if (previewLoadedAction !== pendingConfirmAction) return false
    if (previewLoadedSignature === "" || previewLoadedSignature !== pendingConfirmSignature) return false
    if (!previewLoadedItems || previewLoadedItems.length === 0) return false
    return true
  }

  signal actionRequested(string action, var selectedItems)
  signal previewRequested(string mode, var selectedItems, string signature)
  signal clearPreviewRequested()
  signal revealRequested(var item)
  signal rescanRequested()
  signal restoreKeptRequested()
  signal closeRequested()
  signal pointerMoved(real nx, real ny, bool active)
  signal rowToggled(int count)
  signal toggleFolderRequested(string folderPath)
  signal browseFolderRequested(string folderPath)

  readonly property color bg: Commons.Color.menu.background
  readonly property color fg: Commons.Color.menu.text
  readonly property color subtleFg: Util.alpha(fg, 0.58)
  readonly property color accent: (accentOverride && accentOverride.length >= 4)
                                  ? accentOverride : Commons.Color.accent
  readonly property color danger: Commons.Color.urgent
  readonly property string fontFamily: Style.font.family

  // Context-aware labels for the 3 actions depending on category
  readonly property string primaryActionLabel: {
    if (category === "dev-ports" || category === "dev-hogs") return "Stop"
    if (category === "dev-docker-live") return "Stop"
    if (category === "dev-git-dirty") return "Open Terminal"
    if (category === "dev-git-branches") return "Delete / Prune"
    if (category === "doc-services") return "Restart"
    if (category === "doc-health") return "Run Fix"
    return t("win.remove")
  }
  readonly property string secondaryActionLabel: {
    if (category === "dev-ports" || category === "dev-hogs") return "Force Kill"
    if (category === "dev-docker-live") return "Restart"
    if (category === "dev-git-dirty") return "Git Pull"
    if (category === "dev-git-branches") return "Force Delete"
    if (category === "doc-services") return "Stop Service"
    if (category === "doc-health") return "Force Fix"
    return t("win.removePermanent")
  }
  readonly property bool primaryNeedsConfirm: {
    if (category === "doc-health" || category === "apps") return true
    if (category === "dev-caches") {
      var sel = selectedItemsList()
      for (var i = 0; i < sel.length; i++) {
        if (sel[i].kind === "pacman-cache") return true
      }
    }
    return false
  }
  readonly property bool secondaryNeedsConfirm: category !== "dev-docker-live" && category !== "dev-git-dirty" && category !== "doc-services"

  function t(key) { return strings ? strings.t(key) : key }

  function humanBytes(b) {
    if (!b || b <= 0) return "0 B"
    if (b >= 1073741824) return (b / 1073741824).toFixed(1) + " GB"
    if (b >= 1048576) return (b / 1048576).toFixed(1) + " MB"
    if (b >= 1024) return (b / 1024).toFixed(1) + " KB"
    return Math.round(b) + " B"
  }

  function hasRevealPath(it) {
    if (!it) return false
    var p = it.revealPath || it.path || ""
    return p.indexOf("/") === 0
  }

  function isFolderActive(p) {
    var list = activeFolders || []
    for (var i = 0; i < list.length; i++) if (list[i] === p) return true
    return false
  }

  function toggleSort(key) {
    if (sortBy === key) sortDesc = !sortDesc
    else { sortBy = key; sortDesc = (key !== "name") }
  }

  readonly property var filteredItems: {
    var q = (filterText || "").trim().toLowerCase()
    var src = items || []
    var out = []
    for (var i = 0; i < src.length; i++) {
      var it = src[i]
      if (q !== "") {
        var hay = ((it.name || "") + " " + (it.detail || "") + " " + (it.path || "")).toLowerCase()
        if (hay.indexOf(q) < 0) continue
      }
      out.push(it)
    }
    var dir = sortDesc ? -1 : 1
    out.sort(function(a, b) {
      if (sortBy === "size") {
        var ds = Number(a.sizeBytes || 0) - Number(b.sizeBytes || 0)
        if (ds !== 0) return ds * dir
      } else if (sortBy === "age") {
        var da = Number(a.ageDays || 0) - Number(b.ageDays || 0)
        if (da !== 0) return da * dir
      }
      var na = String(a.name || "").toLowerCase()
      var nb = String(b.name || "").toLowerCase()
      if (na < nb) return -1 * dir
      if (na > nb) return 1 * dir
      return 0
    })
    return out
  }

  readonly property real totalBytes: {
    var sum = 0
    var src = filteredItems || []
    for (var i = 0; i < src.length; i++) sum += Number(src[i].sizeBytes || 0)
    return sum
  }

  function moveFocus(delta) {
    var n = filteredItems.length
    if (n === 0) return
    focusedIndex = Math.max(0, Math.min(n - 1, focusedIndex + delta))
    listView.positionViewAtIndex(focusedIndex, ListView.Contain)
    // Make corner bot eyes follow keyboard row focus too!
    var ny = n > 1 ? ((focusedIndex / (n - 1)) * 1.6 - 0.8) : 0
    view.pointerMoved(-0.35, ny, true)
  }

  function recomputeSelectionStats() {
    var c = 0, bytes = 0
    var src = items || []
    for (var i = 0; i < src.length; i++) {
      if (selectedMap[src[i].id]) { c++; bytes += Number(src[i].sizeBytes || 0) }
    }
    selectedCount = c
    selectedBytes = bytes
    if (c === 0) {
      confirmPermanent = false; previewOpen = false; previewCommands = []
    } else if (previewOpen) {
      view.previewRequested(previewMode, selectedItemsList())
    }
  }

  function selectionSignature(mode, itemList) {
    return String(view.category || "") + "|" + String(mode || "") + "|" + JSON.stringify(itemList || [])
  }

  function cancelConfirmationAndPreview(closeDrawer) {
    pendingConfirmAction = ""
    pendingConfirmSignature = ""
    pendingConfirmItems = []
    if (closeDrawer) previewOpen = false
    view.clearPreviewRequested()
  }

  function requestPreviewFor(mode, itemList) {
    var frozen = []
    try { frozen = JSON.parse(JSON.stringify(itemList || [])) } catch (e) { frozen = [] }
    var sig = selectionSignature(mode, frozen)
    previewMode = mode
    previewOpen = true
    view.previewRequested(mode, frozen, sig)
    return { items: frozen, signature: sig }
  }

  function beginConfirmation(mode) {
    var sel = selectedItemsList()
    if (!sel || sel.length === 0) return
    var req = requestPreviewFor(mode, sel)
    pendingConfirmAction = mode
    pendingConfirmItems = req.items
    pendingConfirmSignature = req.signature
  }

  function clearSelection() {
    selectedMap = ({})
    cancelConfirmationAndPreview(true)
    recomputeSelectionStats()
  }

  function toggleRow(id) {
    if (busy) return
    var next = Object.assign({}, selectedMap)
    if (next[id]) delete next[id]
    else next[id] = true
    selectedMap = next
    cancelConfirmationAndPreview(false)
    recomputeSelectionStats()
    if (previewOpen && selectedCount > 0) {
      requestPreviewFor(previewMode, selectedItemsList())
    } else if (selectedCount === 0) {
      previewOpen = false
    }
    view.rowToggled(selectedCount)
  }

  function selectAllFiltered() {
    if (busy) return
    var next = Object.assign({}, selectedMap)
    var list = filteredItems || []
    for (var i = 0; i < list.length; i++) next[list[i].id] = true
    selectedMap = next
    cancelConfirmationAndPreview(false)
    recomputeSelectionStats()
    if (previewOpen && selectedCount > 0) {
      requestPreviewFor(previewMode, selectedItemsList())
    }
    view.rowToggled(selectedCount)
  }

  function selectedItemsList() {
    var out = []
    var src = items || []
    for (var i = 0; i < src.length; i++) if (selectedMap[src[i].id]) out.push(src[i])
    return out
  }

  onItemsChanged: {
    var valid = {}
    var src = items || []
    for (var i = 0; i < src.length; i++) valid[src[i].id] = true
    var next = {}
    for (var k in selectedMap) if (valid[k]) next[k] = true
    selectedMap = next
    cancelConfirmationAndPreview(true)
    if (focusedIndex >= src.length) focusedIndex = Math.max(0, src.length - 1)
    recomputeSelectionStats()
  }

  // Full keyboard navigation inside tiled Results Window!
  focus: true
  Keys.onPressed: function(event) {
    if (event.key === Qt.Key_Escape) {
      if (confirmPermanent) cancelConfirmationAndPreview(true)
      else if (folderPickerOpen) folderPickerOpen = false
      else if (previewOpen) { previewOpen = false; view.clearPreviewRequested() }
      else if (filterInput.text !== "") filterInput.text = ""
      else view.closeRequested()
      event.accepted = true
    } else if (event.key === Qt.Key_Down || event.key === Qt.Key_J) {
      moveFocus(1); event.accepted = true
    } else if (event.key === Qt.Key_Up || event.key === Qt.Key_K) {
      moveFocus(-1); event.accepted = true
    } else if (event.key === Qt.Key_PageDown) {
      moveFocus(8); event.accepted = true
    } else if (event.key === Qt.Key_PageUp) {
      moveFocus(-8); event.accepted = true
    } else if (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
      if (filteredItems.length > 0 && focusedIndex >= 0 && focusedIndex < filteredItems.length) {
        toggleRow(filteredItems[focusedIndex].id)
      }
      event.accepted = true
    } else if (event.key === Qt.Key_A && (event.modifiers & Qt.ControlModifier)) {
      selectAllFiltered(); event.accepted = true
    } else if ((event.key === Qt.Key_F && (event.modifiers & Qt.ControlModifier)) || event.key === Qt.Key_Slash) {
      filterInput.forceActiveFocus(); event.accepted = true
    } else if (event.key === Qt.Key_O && (event.modifiers & Qt.ControlModifier)) {
      if (filteredItems.length > 0 && focusedIndex >= 0 && focusedIndex < filteredItems.length) {
        var it = filteredItems[focusedIndex]
        if (hasRevealPath(it)) view.revealRequested(it)
      }
      event.accepted = true
    } else if (event.key === Qt.Key_P && selectedCount > 0 && !confirmPermanent) {
      if (previewOpen) { previewOpen = false; view.clearPreviewRequested() }
      else requestPreviewFor("remove", selectedItemsList())
      event.accepted = true
    } else if (event.key === Qt.Key_F5 || (event.key === Qt.Key_R && (event.modifiers & Qt.ControlModifier))) {
      view.rescanRequested(); event.accepted = true
    }
  }

  Rectangle { anchors.fill: parent; color: view.bg }

  HoverHandler {
    id: pointerTracker
    onPointChanged: {
      if (view.width > 0 && view.height > 0) {
        var nx = (point.position.x / view.width) * 2.0 - 1.0
        var ny = (point.position.y / view.height) * 2.0 - 1.0
        view.pointerMoved(nx, ny, true)
      }
    }
    onHoveredChanged: { if (!hovered) view.pointerMoved(0, 0, false) }
  }

  Column {
    anchors.fill: parent
    anchors.margins: Style.space(18)
    spacing: Style.space(9)

    // ---- Header ----
    Row {
      id: headerRow
      width: parent.width
      spacing: Style.space(10)

      Column {
        width: parent.width - headerButtons.implicitWidth - Style.space(10)
        spacing: Style.space(3)
        Row {
          spacing: Style.space(8)
          Text {
            textFormat: Text.PlainText
            text: view.title || "Results"
            color: view.fg
            font.family: view.fontFamily
            font.pixelSize: Style.font.title + 2
            font.bold: true
          }
          Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            radius: Style.space(6)
            color: Util.alpha(view.accent, 0.18)
            width: countBadge.implicitWidth + Style.space(14)
            height: countBadge.implicitHeight + Style.space(6)
            Text {
              id: countBadge
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: (view.filteredItems.length) + (view.totalBytes > 0 ? (" · " + view.humanBytes(view.totalBytes)) : "")
              color: view.accent
              font.family: view.fontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
            }
          }
        }
        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: view.note
          color: view.subtleFg
          font.family: view.fontFamily
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
        }
      }

      Row {
        id: headerButtons
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(8)

        Rectangle {
          visible: view.keptCount > 0 && !view.busy
          radius: Style.cornerRadius > 0 ? Style.cornerRadius : Style.space(6)
          color: restoreArea.containsMouse ? Util.alpha(view.fg, 0.14) : Util.alpha(view.fg, 0.07)
          border.width: 1; border.color: Util.alpha(view.fg, 0.18)
          implicitWidth: restoreLbl.implicitWidth + Style.space(16); implicitHeight: Style.space(32)
          Text { id: restoreLbl; anchors.centerIn: parent; textFormat: Text.PlainText; text: view.t("win.restoreKept").arg(view.keptCount); color: view.fg; font.family: view.fontFamily; font.pixelSize: Style.font.caption }
          MouseArea { id: restoreArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: view.restoreKeptRequested() }
        }

        Rectangle {
          radius: Style.cornerRadius > 0 ? Style.cornerRadius : Style.space(6)
          color: rescanArea.containsMouse ? Util.alpha(view.accent, 0.22) : Util.alpha(view.fg, 0.08)
          border.width: 1; border.color: Util.alpha(view.accent, 0.4)
          implicitWidth: rescanLbl.implicitWidth + Style.space(18); implicitHeight: Style.space(32)
          opacity: (view.loading || view.busy) ? 0.5 : 1.0
          Text { id: rescanLbl; anchors.centerIn: parent; textFormat: Text.PlainText; text: "\u{F0450}  " + view.t("win.rescan"); color: view.fg; font.family: view.fontFamily; font.pixelSize: Style.font.caption; font.bold: true }
          MouseArea { id: rescanArea; anchors.fill: parent; hoverEnabled: true; enabled: !view.loading && !view.busy; cursorShape: Qt.PointingHandCursor; onClicked: view.rescanRequested() }
        }

        Rectangle {
          radius: Style.cornerRadius > 0 ? Style.cornerRadius : Style.space(6)
          color: closeArea.containsMouse ? Util.alpha(view.danger, 0.25) : Util.alpha(view.fg, 0.08)
          border.width: 1; border.color: closeArea.containsMouse ? view.danger : Util.alpha(view.fg, 0.2)
          implicitWidth: closeLbl.implicitWidth + Style.space(18); implicitHeight: Style.space(32)
          Text { id: closeLbl; anchors.centerIn: parent; textFormat: Text.PlainText; text: "\u{F0156}  " + view.t("win.close"); color: view.fg; font.family: view.fontFamily; font.pixelSize: Style.font.caption; font.bold: true }
          MouseArea { id: closeArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: view.closeRequested() }
        }
      }
    }

    // ---- Target Folders Chip Bar (1-click folder targeting for folder-based scans!) ----
    Rectangle {
      id: folderScopeBar
      visible: view.supportsFolders
      width: parent.width
      height: visible ? (folderFlow.implicitHeight + Style.space(12)) : 0
      radius: Style.cornerRadius > 0 ? Style.cornerRadius : Style.space(6)
      color: Util.alpha(view.fg, 0.04)
      border.width: 1
      border.color: view.folderPickerOpen ? view.accent : Util.alpha(view.fg, 0.14)

      Flow {
        id: folderFlow
        anchors.left: parent.left; anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: Style.space(10); anchors.rightMargin: Style.space(10)
        spacing: Style.space(6)

        Text {
          height: Style.space(24)
          verticalAlignment: Text.AlignVCenter
          textFormat: Text.PlainText
          text: "\u{F024B} Target folders:"
          color: view.subtleFg
          font.family: view.fontFamily
          font.pixelSize: Style.font.caption
          font.bold: true
        }

        Repeater {
          model: view.activeFolders
          delegate: Rectangle {
            required property string modelData
            height: Style.space(24)
            width: fChipRow.implicitWidth + Style.space(14)
            radius: Style.space(5)
            color: Util.alpha(view.accent, 0.18)
            border.width: 1; border.color: Util.alpha(view.accent, 0.5)
            Row {
              id: fChipRow
              anchors.centerIn: parent
              spacing: Style.space(6)
              Text { textFormat: Text.PlainText; text: modelData; color: view.fg; font.family: view.fontFamily; font.pixelSize: Style.font.caption }
              Text { textFormat: Text.PlainText; text: "\u00D7"; color: view.accent; font.family: view.fontFamily; font.pixelSize: Style.font.body; font.bold: true }
            }
            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: view.toggleFolderRequested(modelData)
            }
          }
        }

        // "+ Pick / Browse folders" toggle button
        Rectangle {
          height: Style.space(24)
          width: pickFLbl.implicitWidth + Style.space(16)
          radius: Style.space(5)
          color: view.folderPickerOpen ? view.accent : (pickFArea.containsMouse ? Util.alpha(view.accent, 0.25) : Util.alpha(view.fg, 0.09))
          border.width: 1; border.color: Util.alpha(view.accent, 0.55)
          Text {
            id: pickFLbl
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: view.folderPickerOpen ? "Done picking" : "+ Pick / Browse folders"
            color: view.folderPickerOpen ? view.bg : view.accent
            font.family: view.fontFamily
            font.pixelSize: Style.font.caption
            font.bold: true
          }
          MouseArea {
            id: pickFArea
            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            onClicked: {
              view.folderPickerOpen = !view.folderPickerOpen
              if (view.folderPickerOpen) view.browseFolderRequested(view.browseCurrent || "~")
            }
          }
        }
      }
    }

    // ---- Visual Folder Browser & Quick-Pick Drawer ----
    Rectangle {
      id: folderDrawer
      visible: view.supportsFolders && view.folderPickerOpen
      width: parent.width
      height: visible ? Style.space(168) : 0
      radius: Style.cornerRadius > 0 ? Style.cornerRadius : Style.space(8)
      color: Util.alpha(view.fg, 0.05)
      border.width: 1; border.color: Util.alpha(view.accent, 0.5)
      clip: true

      Column {
        anchors.fill: parent
        anchors.margins: Style.space(10)
        spacing: Style.space(7)

        // Row 1: 1-click Home Quick-Pick chips
        Flickable {
          width: parent.width
          height: Style.space(26)
          contentWidth: quickHomeRow.implicitWidth
          clip: true
          Row {
            id: quickHomeRow
            spacing: Style.space(6)
            Text {
              height: Style.space(24); verticalAlignment: Text.AlignVCenter
              textFormat: Text.PlainText; text: "Quick pick:"
              color: view.subtleFg; font.family: view.fontFamily; font.pixelSize: Style.font.caption
            }
            Repeater {
              model: view.homeFolders
              delegate: Rectangle {
                required property var modelData
                readonly property bool on: view.isFolderActive(modelData.path)
                height: Style.space(24)
                width: qhLbl.implicitWidth + Style.space(14)
                radius: Style.space(5)
                color: on ? view.accent : Util.alpha(view.fg, 0.08)
                border.width: 1; border.color: on ? view.accent : Util.alpha(view.fg, 0.16)
                Text {
                  id: qhLbl; anchors.centerIn: parent; textFormat: Text.PlainText
                  text: (on ? "\u2713 " : "+ ") + modelData.path
                  color: on ? view.bg : view.fg
                  font.family: view.fontFamily; font.pixelSize: Style.font.caption; font.bold: on
                }
                MouseArea {
                  anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                  onClicked: view.toggleFolderRequested(modelData.path)
                }
              }
            }
          }
        }

        // Row 2: Drill-down header (current path + Up button + "+ Target current")
        Row {
          width: parent.width
          spacing: Style.space(8)
          Rectangle {
            visible: view.browseCanGoUp
            height: Style.space(24); width: upLbl.implicitWidth + Style.space(14); radius: Style.space(5)
            color: Util.alpha(view.fg, 0.10)
            Text { id: upLbl; anchors.centerIn: parent; textFormat: Text.PlainText; text: "\u2190 Up"; color: view.fg; font.family: view.fontFamily; font.pixelSize: Style.font.caption }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: view.browseFolderRequested(view.browseParent) }
          }
          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "Browse: " + view.browseCurrent
            color: view.accent
            font.family: view.fontFamily; font.pixelSize: Style.font.caption; font.bold: true
          }
          Rectangle {
            height: Style.space(24); width: addCurLbl.implicitWidth + Style.space(14); radius: Style.space(5)
            readonly property bool curOn: view.isFolderActive(view.browseCurrent)
            color: curOn ? Util.alpha(view.danger, 0.22) : Util.alpha(view.accent, 0.22)
            border.width: 1; border.color: curOn ? view.danger : view.accent
            Text {
              id: addCurLbl; anchors.centerIn: parent; textFormat: Text.PlainText
              text: parent.curOn ? "Remove " + view.browseCurrent : "+ Target " + view.browseCurrent
              color: view.fg; font.family: view.fontFamily; font.pixelSize: Style.font.caption; font.bold: true
            }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: view.toggleFolderRequested(view.browseCurrent) }
          }
        }

        // Row 3: Scrollable subfolder grid (click name to drill in, click + to target directly!)
        ListView {
          id: subList
          width: parent.width
          height: parent.height - Style.space(64)
          orientation: ListView.Horizontal
          spacing: Style.space(6)
          clip: true
          model: view.browseFolders
          delegate: Rectangle {
            required property var modelData
            readonly property bool on: view.isFolderActive(modelData.path)
            height: Style.space(54)
            width: Math.max(Style.space(130), subCol.implicitWidth + Style.space(22))
            radius: Style.space(6)
            color: on ? Util.alpha(view.accent, 0.20) : Util.alpha(view.fg, 0.06)
            border.width: 1; border.color: on ? view.accent : Util.alpha(view.fg, 0.14)

            Column {
              id: subCol
              anchors.fill: parent; anchors.margins: Style.space(7); spacing: Style.space(4)
              Row {
                spacing: Style.space(5)
                Text { textFormat: Text.PlainText; text: modelData.isGit ? "\u{F02A2}" : "\u{F024B}"; color: view.accent; font.family: view.fontFamily; font.pixelSize: Style.font.caption }
                Text { textFormat: Text.PlainText; text: modelData.name; color: view.fg; font.family: view.fontFamily; font.pixelSize: Style.font.caption; font.bold: true }
              }
              Row {
                spacing: Style.space(6)
                Rectangle {
                  height: Style.space(20); width: tgtL.implicitWidth + Style.space(10); radius: Style.space(4)
                  color: on ? view.accent : Util.alpha(view.fg, 0.12)
                  Text { id: tgtL; anchors.centerIn: parent; textFormat: Text.PlainText; text: on ? "\u2713 Targeted" : "+ Target"; color: on ? view.bg : view.fg; font.family: view.fontFamily; font.pixelSize: Style.font.caption - 1; font.bold: true }
                  MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: view.toggleFolderRequested(modelData.path) }
                }
                Rectangle {
                  visible: !!modelData.hasChildren
                  height: Style.space(20); width: opL.implicitWidth + Style.space(10); radius: Style.space(4)
                  color: Util.alpha(view.fg, 0.10)
                  Text { id: opL; anchors.centerIn: parent; textFormat: Text.PlainText; text: "Open \u2192"; color: view.subtleFg; font.family: view.fontFamily; font.pixelSize: Style.font.caption - 1 }
                  MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: view.browseFolderRequested(modelData.path) }
                }
              }
            }
          }
        }
      }
    }

    // ---- Search, Sort & Bulk Selection Bar ----
    Row {
      id: toolbarRow
      width: parent.width
      spacing: Style.space(8)

      Rectangle {
        width: Math.max(Style.space(140), parent.width - sortButtons.implicitWidth - bulkButtons.implicitWidth - Style.space(16))
        height: Style.space(34)
        radius: Style.cornerRadius > 0 ? Style.cornerRadius : Style.space(6)
        color: Util.alpha(view.fg, 0.06)
        border.width: 1; border.color: filterInput.activeFocus ? view.accent : Util.alpha(view.fg, 0.18)

        Text {
          id: searchGlyph
          anchors.left: parent.left; anchors.leftMargin: Style.space(10); anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText; text: "\u{F0349}"; color: view.subtleFg; font.family: view.fontFamily; font.pixelSize: Style.font.body
        }
        TextInput {
          id: filterInput
          anchors.left: searchGlyph.right; anchors.leftMargin: Style.space(8); anchors.right: parent.right; anchors.rightMargin: Style.space(10); anchors.verticalCenter: parent.verticalCenter
          color: view.fg; selectionColor: view.accent; selectedTextColor: view.bg
          font.family: view.fontFamily; font.pixelSize: Style.font.body; clip: true
          onTextChanged: { view.filterText = text; view.focusedIndex = 0 }
          Keys.onDownPressed: { view.forceActiveFocus(); view.moveFocus(0) }
          Keys.onEscapePressed: {
            if (text !== "") text = ""
            view.forceActiveFocus()
          }
          Text { anchors.fill: parent; verticalAlignment: Text.AlignVCenter; textFormat: Text.PlainText; visible: !filterInput.text; text: view.t("win.search") + "  ( / )"; color: view.subtleFg; font: filterInput.font }
        }
      }

      Row {
        id: sortButtons
        spacing: Style.space(4)
        Repeater {
          model: [
            { key: "size", labelKey: "win.sortSize" },
            { key: "age",  labelKey: "win.sortAge" },
            { key: "name", labelKey: "win.sortName" }
          ]
          delegate: Rectangle {
            required property var modelData
            readonly property bool active: view.sortBy === modelData.key
            radius: Style.cornerRadius > 0 ? Style.cornerRadius : Style.space(6)
            color: active ? Util.alpha(view.accent, 0.22) : (sArea.containsMouse ? Util.alpha(view.fg, 0.12) : Util.alpha(view.fg, 0.06))
            border.width: 1; border.color: active ? view.accent : Util.alpha(view.fg, 0.15)
            implicitWidth: sLbl.implicitWidth + Style.space(14); implicitHeight: Style.space(34)
            Text { id: sLbl; anchors.centerIn: parent; textFormat: Text.PlainText; text: view.t(modelData.labelKey) + (active ? (view.sortDesc ? " \u2193" : " \u2191") : ""); color: active ? view.accent : view.fg; font.family: view.fontFamily; font.pixelSize: Style.font.caption; font.bold: active }
            MouseArea { id: sArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: view.toggleSort(modelData.key) }
          }
        }
      }

      Row {
        id: bulkButtons
        spacing: Style.space(6)
        Rectangle {
          radius: Style.cornerRadius > 0 ? Style.cornerRadius : Style.space(6)
          color: selAllArea.containsMouse ? Util.alpha(view.fg, 0.14) : Util.alpha(view.fg, 0.07)
          border.width: 1; border.color: Util.alpha(view.fg, 0.16)
          implicitWidth: selAllLbl.implicitWidth + Style.space(14); implicitHeight: Style.space(34)
          Text { id: selAllLbl; anchors.centerIn: parent; textFormat: Text.PlainText; text: view.t("win.selectAll"); color: view.fg; font.family: view.fontFamily; font.pixelSize: Style.font.caption }
          MouseArea { id: selAllArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: view.selectAllFiltered() }
        }
        Rectangle {
          visible: view.selectedCount > 0
          radius: Style.cornerRadius > 0 ? Style.cornerRadius : Style.space(6)
          color: clrArea.containsMouse ? Util.alpha(view.fg, 0.14) : Util.alpha(view.fg, 0.07)
          border.width: 1; border.color: Util.alpha(view.fg, 0.16)
          implicitWidth: clrLbl.implicitWidth + Style.space(14); implicitHeight: Style.space(34)
          Text { id: clrLbl; anchors.centerIn: parent; textFormat: Text.PlainText; text: view.t("win.clearSel"); color: view.fg; font.family: view.fontFamily; font.pixelSize: Style.font.caption }
          MouseArea { id: clrArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: view.clearSelection() }
        }
      }
    }

    // ---- Status / Feedback Banner ----
    Rectangle {
      id: statusBanner
      visible: view.statusMessage !== "" || view.errorText !== ""
      width: parent.width
      height: visible ? (statusTxt.implicitHeight + Style.space(14)) : 0
      radius: Style.cornerRadius > 0 ? Style.cornerRadius : Style.space(6)
      color: (view.statusIsError || view.errorText !== "") ? Util.alpha(view.danger, 0.18) : Util.alpha(view.accent, 0.16)
      border.width: 1; border.color: (view.statusIsError || view.errorText !== "") ? Util.alpha(view.danger, 0.6) : Util.alpha(view.accent, 0.5)

      Text {
        id: statusTxt
        anchors.left: parent.left; anchors.right: dismissBanner.left; anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: Style.space(12); anchors.rightMargin: Style.space(8)
        textFormat: Text.PlainText; wrapMode: Text.Wrap
        text: view.errorText !== "" ? view.errorText : view.statusMessage
        color: view.fg; font.family: view.fontFamily; font.pixelSize: Style.font.caption
      }
      Text {
        id: dismissBanner
        anchors.right: parent.right; anchors.rightMargin: Style.space(10); anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText; text: "\u{F0156}"; color: view.subtleFg; font.family: view.fontFamily; font.pixelSize: Style.font.caption
        MouseArea { anchors.fill: parent; anchors.margins: -6; cursorShape: Qt.PointingHandCursor; onClicked: { view.statusMessage = ""; view.errorText = "" } }
      }
    }

    // ---- Column Header + Keyboard Hint ----
    Rectangle {
      id: colHeader
      width: parent.width
      height: Style.space(26)
      radius: Style.space(4)
      color: Util.alpha(view.fg, 0.05)

      Row {
        anchors.fill: parent
        anchors.leftMargin: Style.space(12); anchors.rightMargin: Style.space(18)
        spacing: Style.space(10)
        Item { width: Style.space(22); height: parent.height }
        Text {
          width: parent.width - Style.space(22) - Style.space(34) - Style.space(96) - Style.space(110) - Style.space(40)
          anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText
          text: view.t("win.colName") + "    \u2191\u2193 move · Space select · Ctrl+O reveal · p preview"
          color: view.subtleFg; font.family: view.fontFamily; font.pixelSize: Style.font.caption; elide: Text.ElideRight
        }
        Item { width: Style.space(34); height: parent.height }
        Text { width: Style.space(96); horizontalAlignment: Text.AlignRight; anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText; text: view.t("win.colSize"); color: view.subtleFg; font.family: view.fontFamily; font.pixelSize: Style.font.caption; font.bold: true }
        Text { width: Style.space(110); horizontalAlignment: Text.AlignRight; anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText; text: view.t("win.colAge"); color: view.subtleFg; font.family: view.fontFamily; font.pixelSize: Style.font.caption; font.bold: true }
      }
    }

    // ---- Scrollable Results List ----
    Rectangle {
      id: listFrame
      width: parent.width
      height: Math.max(Style.space(110),
        parent.height
        - headerRow.height
        - (folderScopeBar.visible ? folderScopeBar.height + Style.space(9) : 0)
        - (folderDrawer.visible ? folderDrawer.height + Style.space(9) : 0)
        - toolbarRow.height
        - (statusBanner.visible ? statusBanner.height + Style.space(9) : 0)
        - colHeader.height
        - (previewDrawer.visible ? previewDrawer.height + Style.space(9) : 0)
        - (actionBar.visible ? actionBar.height + Style.space(9) : 0)
        - Style.space(9) * 3)
      radius: Style.cornerRadius > 0 ? Style.cornerRadius : Style.space(8)
      color: Util.alpha(view.fg, 0.03)
      border.width: 1; border.color: Util.alpha(view.fg, 0.12)
      clip: true

      Text { visible: view.loading; anchors.centerIn: parent; textFormat: Text.PlainText; text: "Scanning..."; color: view.subtleFg; font.family: view.fontFamily; font.pixelSize: Style.font.subtitle }
      Text { visible: !view.loading && view.filteredItems.length === 0 && view.errorText === ""; anchors.centerIn: parent; textFormat: Text.PlainText; text: view.t("win.empty"); color: view.subtleFg; font.family: view.fontFamily; font.pixelSize: Style.font.subtitle }

      ListView {
        id: listView
        anchors.fill: parent
        anchors.margins: Style.space(4)
        visible: !view.loading && view.filteredItems.length > 0
        model: view.filteredItems
        spacing: Style.space(3)
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded; width: Style.space(8) }

        delegate: Rectangle {
          id: rowRect
          required property var modelData
          required property int index
          readonly property bool isSelected: !!view.selectedMap[modelData.id]
          readonly property bool isFocused: view.focusedIndex === index
          readonly property bool canReveal: view.hasRevealPath(modelData)
          readonly property bool isBoss: Number(modelData.sizeBytes || 0) >= 1073741824

          width: listView.width - Style.space(10)
          height: Style.space(52)
          radius: Style.cornerRadius > 0 ? Math.min(Style.cornerRadius, Style.space(8)) : Style.space(6)
          color: isSelected
                 ? Util.alpha(view.accent, 0.22)
                 : (isFocused ? Util.alpha(view.fg, 0.10) : (rowArea.containsMouse ? Util.alpha(view.fg, 0.07) : "transparent"))
          border.width: isFocused ? 1.5 : (isSelected ? 1 : 0)
          border.color: isFocused ? view.accent : (isSelected ? Util.alpha(view.accent, 0.55) : "transparent")

          MouseArea {
            id: rowArea
            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            onClicked: {
              view.focusedIndex = rowRect.index
              view.forceActiveFocus()
              view.toggleRow(rowRect.modelData.id)
            }
          }

          Row {
            anchors.fill: parent
            anchors.leftMargin: Style.space(10); anchors.rightMargin: Style.space(10)
            spacing: Style.space(10)

            Rectangle {
              anchors.verticalCenter: parent.verticalCenter
              width: Style.space(18); height: Style.space(18); radius: Style.space(4)
              color: rowRect.isSelected ? view.accent : "transparent"
              border.width: 1.5; border.color: rowRect.isSelected ? view.accent : Util.alpha(view.fg, 0.42)
              Text { visible: rowRect.isSelected; anchors.centerIn: parent; textFormat: Text.PlainText; text: "\u{F012C}"; color: view.bg; font.family: view.fontFamily; font.pixelSize: Style.space(12); font.bold: true }
            }

            Column {
              width: parent.width - Style.space(18) - Style.space(34) - Style.space(96) - Style.space(110) - Style.space(40)
              anchors.verticalCenter: parent.verticalCenter; spacing: Style.space(2)
              Row {
                width: parent.width; spacing: Style.space(6)
                Rectangle {
                  visible: rowRect.isBoss
                  anchors.verticalCenter: parent.verticalCenter
                  radius: Style.space(4)
                  color: Util.alpha(view.danger, 0.22)
                  border.width: 1; border.color: view.danger
                  implicitWidth: bossTxt.implicitWidth + Style.space(8); implicitHeight: Style.space(16)
                  Text { id: bossTxt; anchors.centerIn: parent; textFormat: Text.PlainText; text: "BOSS +200 XP"; color: view.danger; font.family: view.fontFamily; font.pixelSize: Style.font.caption - 2; font.bold: true }
                }
                Text {
                  width: parent.width - (rowRect.isBoss ? Style.space(86) : 0)
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText; text: rowRect.modelData.name || rowRect.modelData.id
                  color: view.fg; font.family: view.fontFamily; font.pixelSize: Style.font.body; font.bold: rowRect.isSelected || rowRect.isFocused; elide: Text.ElideMiddle
                }
              }
              Text { width: parent.width; textFormat: Text.PlainText; text: rowRect.modelData.detail || rowRect.modelData.path || ""; color: view.subtleFg; font.family: view.fontFamily; font.pixelSize: Style.font.caption; elide: Text.ElideMiddle }
            }

            Item {
              width: Style.space(34); height: parent.height
              Rectangle {
                visible: rowRect.canReveal
                anchors.centerIn: parent; width: Style.space(28); height: Style.space(28); radius: Style.space(6)
                color: revArea.containsMouse ? Util.alpha(view.accent, 0.25) : Util.alpha(view.fg, 0.06)
                border.width: revArea.containsMouse ? 1 : 0; border.color: view.accent
                Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: "\u{F0256}"; color: revArea.containsMouse ? view.accent : view.subtleFg; font.family: view.fontFamily; font.pixelSize: Style.font.body }
                MouseArea {
                  id: revArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                  onClicked: function(mouse) { mouse.accepted = true; view.revealRequested(rowRect.modelData) }
                }
              }
            }

            Text { width: Style.space(96); anchors.verticalCenter: parent.verticalCenter; horizontalAlignment: Text.AlignRight; textFormat: Text.PlainText; text: rowRect.modelData.size || "—"; color: view.fg; font.family: view.fontFamily; font.pixelSize: Style.font.body; font.bold: true }

            Column {
              width: Style.space(110); anchors.verticalCenter: parent.verticalCenter; spacing: Style.space(1)
              Text {
                width: parent.width; horizontalAlignment: Text.AlignRight; textFormat: Text.PlainText
                text: (rowRect.modelData.ageDays > 0) ? view.t("win.ageDays").arg(rowRect.modelData.ageDays) : (rowRect.modelData.lastUsed || view.t("win.today"))
                color: view.fg; font.family: view.fontFamily; font.pixelSize: Style.font.caption; font.bold: true
              }
              Text {
                visible: rowRect.modelData.ageDays > 0
                width: parent.width; horizontalAlignment: Text.AlignRight; textFormat: Text.PlainText
                text: rowRect.modelData.lastUsed || ""; color: view.subtleFg; font.family: view.fontFamily; font.pixelSize: Style.font.caption - 1
              }
            }
          }
        }
      }
    }

    // ---- Exact Bash Command Preview Drawer ----
    Rectangle {
      id: previewDrawer
      visible: view.previewOpen && view.selectedCount > 0
      width: parent.width
      height: visible ? Math.min(Style.space(124), Style.space(34) + previewText.implicitHeight + Style.space(16)) : 0
      radius: Style.cornerRadius > 0 ? Style.cornerRadius : Style.space(8)
      color: Util.alpha(view.fg, 0.06)
      border.width: 1; border.color: Util.alpha(view.accent, 0.45)
      clip: true

      Column {
        anchors.fill: parent; anchors.margins: Style.space(10); spacing: Style.space(6)
        Row {
          width: parent.width; spacing: Style.space(8)
          Text {
            anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText
            text: "\u{F018D}  Exact commands (" + (view.previewMode === "remove-permanent" ? view.secondaryActionLabel : view.primaryActionLabel) + "):"
            color: view.accent; font.family: view.fontFamily; font.pixelSize: Style.font.caption; font.bold: true
          }
          Rectangle {
            visible: !view.confirmPermanent
            radius: Style.space(4); color: Util.alpha(view.fg, 0.12)
            implicitWidth: swLbl.implicitWidth + Style.space(12); implicitHeight: Style.space(22)
            Text { id: swLbl; anchors.centerIn: parent; textFormat: Text.PlainText; text: view.previewMode === "remove-permanent" ? ("Show " + view.primaryActionLabel) : ("Show " + view.secondaryActionLabel); color: view.fg; font.family: view.fontFamily; font.pixelSize: Style.font.caption - 1 }
            MouseArea {
              anchors.fill: parent; cursorShape: Qt.PointingHandCursor
              onClicked: {
                var nextMode = (view.previewMode === "remove") ? "remove-permanent" : "remove"
                view.requestPreviewFor(nextMode, view.selectedItemsList())
              }
            }
          }
        }
        Flickable {
          width: parent.width; height: parent.height - Style.space(28)
          contentWidth: previewText.width; contentHeight: previewText.implicitHeight; clip: true
          Text {
            id: previewText; width: parent.width; textFormat: Text.PlainText; wrapMode: Text.WrapAnywhere
            text: view.previewLoading
                  ? "Loading exact command plan..."
                  : ((view.previewCommands && view.previewCommands.length > 0)
                     ? view.previewCommands.map(function(c) { return "$ " + c }).join("\n")
                     : "Preview unavailable — rescan or cancel.")
            color: view.fg; font.family: view.fontFamily; font.pixelSize: Style.font.caption
          }
        }
      }
    }

    // ---- 3-Action Bar (visible when >= 1 row selected) ----
    Rectangle {
      id: actionBar
      visible: view.selectedCount > 0
      width: parent.width
      height: visible ? (view.confirmPermanent ? Style.space(62) : Style.space(52)) : 0
      radius: Style.cornerRadius > 0 ? Style.cornerRadius : Style.space(8)
      color: view.confirmPermanent ? Util.alpha(view.danger, 0.16) : Util.alpha(view.accent, 0.12)
      border.width: 1; border.color: view.confirmPermanent ? view.danger : Util.alpha(view.accent, 0.45)

      Row {
        visible: !view.confirmPermanent
        anchors.fill: parent; anchors.leftMargin: Style.space(14); anchors.rightMargin: Style.space(14); spacing: Style.space(10)

        Text {
          anchors.verticalCenter: parent.verticalCenter
          width: parent.width - actionBtns.implicitWidth - Style.space(10)
          textFormat: Text.PlainText
          text: view.busy ? view.busyLabel : (view.t("win.selected").arg(view.selectedCount) + (view.selectedBytes > 0 ? ("  (" + view.humanBytes(view.selectedBytes) + ")") : ""))
          color: view.fg; font.family: view.fontFamily; font.pixelSize: Style.font.body; font.bold: true; elide: Text.ElideRight
        }

        Row {
          id: actionBtns
          anchors.verticalCenter: parent.verticalCenter; spacing: Style.space(8)

          Rectangle {
            radius: Style.cornerRadius > 0 ? Style.cornerRadius : Style.space(6)
            color: view.previewOpen ? Util.alpha(view.accent, 0.25) : (prevArea.containsMouse ? Util.alpha(view.fg, 0.16) : Util.alpha(view.fg, 0.08))
            border.width: 1; border.color: view.previewOpen ? view.accent : Util.alpha(view.fg, 0.22)
            implicitWidth: prevLbl.implicitWidth + Style.space(16); implicitHeight: Style.space(34)
            Text { id: prevLbl; anchors.centerIn: parent; textFormat: Text.PlainText; text: "\u{F018D}  " + view.t("win.previewCmd"); color: view.previewOpen ? view.accent : view.fg; font.family: view.fontFamily; font.pixelSize: Style.font.caption }
            MouseArea {
              id: prevArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
              onClicked: {
                if (view.previewOpen) { view.previewOpen = false; view.clearPreviewRequested() }
                else view.requestPreviewFor("remove", view.selectedItemsList())
              }
            }
          }

          // Action 1 (Remove / Stop / Open Terminal / Restart / Run Fix)
          Rectangle {
            radius: Style.cornerRadius > 0 ? Style.cornerRadius : Style.space(6)
            color: remArea.containsMouse ? Util.alpha(view.accent, 0.92) : view.accent
            implicitWidth: remLbl.implicitWidth + Style.space(18); implicitHeight: Style.space(34)
            opacity: view.busy ? 0.5 : 1.0
            Text { id: remLbl; anchors.centerIn: parent; textFormat: Text.PlainText; text: "\u{F01B4}  " + view.primaryActionLabel; color: view.bg; font.family: view.fontFamily; font.pixelSize: Style.font.caption; font.bold: true }
            MouseArea {
              id: remArea; anchors.fill: parent; hoverEnabled: true; enabled: !view.busy; cursorShape: Qt.PointingHandCursor
              onClicked: {
                if (view.primaryNeedsConfirm) {
                  view.beginConfirmation("remove")
                } else {
                  view.actionRequested("remove", view.selectedItemsList())
                }
              }
            }
          }

          // Action 2 (Remove Permanently / Force Kill / Git Pull / Stop Service)
          Rectangle {
            radius: Style.cornerRadius > 0 ? Style.cornerRadius : Style.space(6)
            color: permArea.containsMouse ? view.danger : Util.alpha(view.danger, 0.82)
            implicitWidth: permLbl.implicitWidth + Style.space(18); implicitHeight: Style.space(34)
            opacity: view.busy ? 0.5 : 1.0
            Text { id: permLbl; anchors.centerIn: parent; textFormat: Text.PlainText; text: "\u{F0A7A}  " + view.secondaryActionLabel; color: view.bg; font.family: view.fontFamily; font.pixelSize: Style.font.caption; font.bold: true }
            MouseArea {
              id: permArea; anchors.fill: parent; hoverEnabled: true; enabled: !view.busy; cursorShape: Qt.PointingHandCursor
              onClicked: {
                if (view.secondaryNeedsConfirm) {
                  view.beginConfirmation("remove-permanent")
                } else {
                  view.actionRequested("remove-permanent", view.selectedItemsList())
                }
              }
            }
          }

          // Action 3 (Keep)
          Rectangle {
            radius: Style.cornerRadius > 0 ? Style.cornerRadius : Style.space(6)
            color: keepArea.containsMouse ? Util.alpha(view.fg, 0.20) : Util.alpha(view.fg, 0.10)
            border.width: 1; border.color: Util.alpha(view.fg, 0.30)
            implicitWidth: keepLbl.implicitWidth + Style.space(18); implicitHeight: Style.space(34)
            opacity: view.busy ? 0.5 : 1.0
            Text { id: keepLbl; anchors.centerIn: parent; textFormat: Text.PlainText; text: "\u{F012C}  " + view.t("win.keep"); color: view.fg; font.family: view.fontFamily; font.pixelSize: Style.font.caption; font.bold: true }
            MouseArea { id: keepArea; anchors.fill: parent; hoverEnabled: true; enabled: !view.busy; cursorShape: Qt.PointingHandCursor; onClicked: view.actionRequested("keep", view.selectedItemsList()) }
          }
        }
      }

      // Inline confirmation for destructive / privileged actions (shows concrete command preview above!)
      Row {
        visible: view.confirmPermanent
        anchors.fill: parent; anchors.leftMargin: Style.space(14); anchors.rightMargin: Style.space(14); spacing: Style.space(10)
          Text {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - confirmBtns.implicitWidth - Style.space(10)
            textFormat: Text.PlainText; wrapMode: Text.Wrap
            text: view.previewMatchesConfirmation
                  ? ((view.pendingConfirmAction === "remove" ? view.primaryActionLabel : view.secondaryActionLabel) + " on " + view.pendingConfirmItems.length + " selected item(s)? Review exact plan above.")
                  : "Loading exact command plan for selected item(s)..."
            color: view.fg; font.family: view.fontFamily; font.pixelSize: Style.font.caption; font.bold: true
          }
          Row {
            id: confirmBtns; anchors.verticalCenter: parent.verticalCenter; spacing: Style.space(8)
            Rectangle {
              readonly property bool canConfirm: !view.busy && view.previewMatchesConfirmation
              radius: Style.cornerRadius > 0 ? Style.cornerRadius : Style.space(6)
              color: canConfirm ? (yesPermArea.containsMouse ? view.danger : Util.alpha(view.danger, 0.88)) : Util.alpha(view.fg, 0.12)
              opacity: canConfirm ? 1.0 : 0.55
              implicitWidth: yesPermLbl.implicitWidth + Style.space(18); implicitHeight: Style.space(34)
              Text {
                id: yesPermLbl; anchors.centerIn: parent; textFormat: Text.PlainText
                text: parent.canConfirm
                      ? ("Confirm " + (view.pendingConfirmAction === "remove" ? view.primaryActionLabel : view.secondaryActionLabel))
                      : "Waiting for plan..."
                color: parent.canConfirm ? view.bg : view.subtleFg
                font.family: view.fontFamily; font.pixelSize: Style.font.caption; font.bold: true
              }
              MouseArea {
                id: yesPermArea; anchors.fill: parent; hoverEnabled: true
                enabled: !view.busy && view.previewMatchesConfirmation
                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ForbiddenCursor
                onClicked: {
                  if (!view.previewMatchesConfirmation) return
                  var act = view.previewLoadedAction
                  var confirmedItems = view.previewLoadedItems.slice()
                  view.cancelConfirmationAndPreview(true)
                  view.actionRequested(act, confirmedItems)
                }
              }
            }
            Rectangle {
              radius: Style.cornerRadius > 0 ? Style.cornerRadius : Style.space(6)
              color: noPermArea.containsMouse ? Util.alpha(view.fg, 0.20) : Util.alpha(view.fg, 0.10)
              border.width: 1; border.color: Util.alpha(view.fg, 0.30)
              implicitWidth: noPermLbl.implicitWidth + Style.space(18); implicitHeight: Style.space(34)
              Text { id: noPermLbl; anchors.centerIn: parent; textFormat: Text.PlainText; text: view.t("win.cancelBtn"); color: view.fg; font.family: view.fontFamily; font.pixelSize: Style.font.caption }
              MouseArea { id: noPermArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: view.cancelConfirmationAndPreview(true) }
            }
          }
      }
    }
  }
}
