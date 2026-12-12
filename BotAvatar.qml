import QtQuick
import qs.Commons
import qs.Commons as Commons

// Expressive, addictive animated robot companion with a handheld vacuum cleaner.
// Moods:
//   "thinking"    -> opening state: holds vacuum cleaner in hand, curious glance & thought dots
//   "scanning"    -> visor radar sweep
//   "sniffing"    -> excited rapid sniff hunting biggest space hog
//   "presenting"  -> "here you are" (tracks mouse smoothly when trackingMouse is true)
//   "cleaning"    -> energetic vacuum sweep move with suction streaks & clean sparkles
//   "celebrating" -> confetti burst + victory hop + floating "+X GB FREED!" reward
//   "petted"      -> rosy blushes, floating hearts, happy wiggle when user pets the bot
//   "sleepy"      -> drowsy - - eyes with floating zZz when idle
//   "editing"     -> attentive pose while customizing
Item {
  id: bot

  property string mood: "thinking"
  property string botMode: "sweep"   // "sweep" | "dev" | "doctor" | "focus" | "plugins" | "agents"
  property string wardrobe: "auto"   // "auto" | "classic" | "shades" | "cats" | "crown" | "wizard" | "halo"
  property string systemAlert: ""    // "" | "ram" | "disk"
  property string miniStatusText: "" // shown above bot in Mini Pet Mode
  property bool faceLeft: true
  property real botScale: 1.0
  property string accentOverride: ""
  property int botLevel: 1
  property bool trackingMouse: false
  property real trackX: 0
  property real trackY: 0
  property string rewardText: ""

  readonly property string activeHat: {
    if (wardrobe && wardrobe !== "auto") return wardrobe
    if (botLevel >= 6) return "halo"
    if (botLevel >= 5) return "wizard"
    if (botLevel >= 4) return "crown"
    if (botLevel >= 3) return "cats"
    if (botLevel >= 2) return "shades"
    return "classic"
  }
  readonly property bool goldenVacuum: activeHat === "halo" || botLevel >= 6

  readonly property color accent: (accentOverride && accentOverride.length >= 4)
                                  ? accentOverride : Commons.Color.accent
  readonly property color surface: Commons.Color.popups.background
  readonly property color ink: Commons.Color.popups.text
  readonly property color danger: Commons.Color.urgent

  implicitWidth: Math.round(Style.space(126) * botScale)
  implicitHeight: Math.round(Style.space(116) * botScale)

  property real bobOffset: 0
  property real idleTilt: 0
  property real idleEyeX: 0
  property real idleEyeY: 0
  property bool blinking: false
  property real scanPhase: 0
  property real dotPhase: 0
  property real cleanSweep: 0
  property real suctionPhase: 0
  property real selectPop: 0
  property real partyPhase: 0
  property real petPhase: 0
  property real sleepPhase: 0
  property real rewardProgress: 0

  function pulseSelect() {
    selectPopAnim.restart()
  }

  function triggerReward(label) {
    rewardText = label || ""
    rewardAnim.restart()
  }

  function triggerPet() {
    petAnim.restart()
  }

  SequentialAnimation {
    id: selectPopAnim
    NumberAnimation { target: bot; property: "selectPop"; to: 1; duration: 100; easing.type: Easing.OutCubic }
    NumberAnimation { target: bot; property: "selectPop"; to: 0; duration: 220; easing.type: Easing.OutBounce }
  }

  SequentialAnimation {
    id: rewardAnim
    NumberAnimation { target: bot; property: "rewardProgress"; from: 0; to: 1; duration: 1900; easing.type: Easing.OutCubic }
    ScriptAction { script: { bot.rewardText = ""; bot.rewardProgress = 0 } }
  }

  SequentialAnimation {
    id: petAnim
    NumberAnimation { target: bot; property: "petPhase"; from: 0; to: 1; duration: 1400; easing.type: Easing.OutCubic }
    ScriptAction { script: { bot.petPhase = 0 } }
  }

  // Gentle hover / float
  SequentialAnimation on bobOffset {
    running: bot.visible && bot.mood !== "cleaning" && bot.mood !== "celebrating"
    loops: Animation.Infinite
    NumberAnimation { to: bot.mood === "sleepy" ? -2 : -4; duration: bot.mood === "sleepy" ? 1800 : 1050; easing.type: Easing.InOutSine }
    NumberAnimation { to: bot.mood === "sleepy" ? 2 : 3; duration: bot.mood === "sleepy" ? 1800 : 1050; easing.type: Easing.InOutSine }
  }

  // Energetic vacuum sweep when cleaning or sniffing
  SequentialAnimation on cleanSweep {
    running: bot.visible && (bot.mood === "cleaning" || bot.mood === "sniffing")
    loops: Animation.Infinite
    NumberAnimation { to: 1.0; duration: bot.mood === "sniffing" ? 220 : 280; easing.type: Easing.InOutSine }
    NumberAnimation { to: -1.0; duration: bot.mood === "sniffing" ? 220 : 310; easing.type: Easing.InOutSine }
  }

  // Confetti + celebration bounce
  NumberAnimation on partyPhase {
    running: bot.visible && bot.mood === "celebrating"
    loops: Animation.Infinite
    from: 0; to: 1; duration: 1200
  }

  // Sleepy zZz float
  NumberAnimation on sleepPhase {
    running: bot.visible && bot.mood === "sleepy"
    loops: Animation.Infinite
    from: 0; to: 1; duration: 2400
  }

  // Continuous suction particles loop
  NumberAnimation on suctionPhase {
    running: bot.visible && (bot.mood === "cleaning" || bot.mood === "thinking" || bot.mood === "sniffing")
    loops: Animation.Infinite
    from: 0; to: 1
    duration: (bot.mood === "cleaning" || bot.mood === "sniffing") ? 390 : 1600
  }

  // Curious head tilt while thinking
  SequentialAnimation on idleTilt {
    running: bot.visible && bot.mood === "thinking"
    loops: Animation.Infinite
    NumberAnimation { to: bot.faceLeft ? -5 : 5; duration: 1300; easing.type: Easing.InOutQuad }
    PauseAnimation { duration: 650 }
    NumberAnimation { to: bot.faceLeft ? 3 : -3; duration: 1200; easing.type: Easing.InOutQuad }
    PauseAnimation { duration: 550 }
  }

  // Eyes glance while thinking
  SequentialAnimation on idleEyeX {
    running: bot.visible && bot.mood === "thinking"
    loops: Animation.Infinite
    NumberAnimation { to: bot.faceLeft ? -3.5 : 3.5; duration: 480; easing.type: Easing.OutCubic }
    PauseAnimation { duration: 1100 }
    NumberAnimation { to: bot.faceLeft ? 2.5 : -2.5; duration: 560; easing.type: Easing.InOutCubic }
    PauseAnimation { duration: 950 }
    NumberAnimation { to: 0; duration: 460; easing.type: Easing.OutCubic }
    PauseAnimation { duration: 850 }
  }

  SequentialAnimation on idleEyeY {
    running: bot.visible && bot.mood === "thinking"
    loops: Animation.Infinite
    NumberAnimation { to: -2.2; duration: 680; easing.type: Easing.OutCubic }
    PauseAnimation { duration: 1500 }
    NumberAnimation { to: 0; duration: 580; easing.type: Easing.InOutCubic }
    PauseAnimation { duration: 1300 }
  }

  // Scanning visor sweep
  NumberAnimation on scanPhase {
    running: bot.visible && (bot.mood === "scanning" || bot.mood === "sniffing")
    loops: Animation.Infinite
    from: 0; to: 1; duration: 820
  }

  NumberAnimation on dotPhase {
    running: bot.visible
    loops: Animation.Infinite
    from: 0; to: Math.PI * 2; duration: 1300
  }

  onMoodChanged: {
    if (mood !== "thinking") {
      idleTilt = 0; idleEyeX = 0; idleEyeY = 0
    }
    if (mood !== "cleaning" && mood !== "sniffing") {
      cleanSweep = 0
    }
  }

  Timer {
    interval: 3300
    running: bot.visible && bot.mood !== "sleepy"
    repeat: true
    onTriggered: { bot.blinking = true; unblink.restart() }
  }
  Timer { id: unblink; interval: 120; onTriggered: bot.blinking = false }

  readonly property bool activeTrack: bot.trackingMouse && (bot.mood === "presenting" || bot.mood === "thinking")
  readonly property real targetEyeX: activeTrack
      ? Math.max(-5.5, Math.min(5.5, bot.trackX * 5.5))
      : ((bot.mood === "cleaning" || bot.mood === "sniffing") ? (bot.cleanSweep * 3.5) : bot.idleEyeX)
  readonly property real targetEyeY: activeTrack
      ? Math.max(-3.8, Math.min(3.8, bot.trackY * 3.8))
      : (bot.mood === "cleaning" ? 1.5 : bot.idleEyeY)
  readonly property real targetHeadTilt: activeTrack
      ? Math.max(-10, Math.min(10, bot.trackX * 8.5))
      : (bot.mood === "petted" ? Math.sin(bot.petPhase * Math.PI * 4) * 11
         : (bot.mood === "celebrating" ? Math.sin(bot.partyPhase * Math.PI * 4) * 10
            : ((bot.mood === "cleaning" || bot.mood === "sniffing") ? (bot.cleanSweep * 9) : bot.idleTilt)))

  // Floating mini-status pill (Mini Pet Mode countdown / RAM alert / hover hint)
  Rectangle {
    visible: bot.miniStatusText !== "" && !(bot.rewardText !== "" && bot.rewardProgress > 0 && bot.rewardProgress < 0.99)
    z: 19
    anchors.horizontalCenter: parent.horizontalCenter
    y: -Style.space(8)
    radius: Style.space(8)
    color: bot.systemAlert !== "" ? bot.danger : bot.surface
    border.width: 1.5
    border.color: bot.systemAlert !== "" ? bot.danger : bot.accent
    width: miniLbl.implicitWidth + Style.space(12)
    height: miniLbl.implicitHeight + Style.space(4)
    Text {
      id: miniLbl
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: bot.miniStatusText
      color: bot.systemAlert !== "" ? bot.surface : bot.accent
      font.family: Style.font.family
      font.pixelSize: Style.font.caption - 1
      font.bold: true
    }
  }

  // Floating reward popup ("+1.4 GB FREED!" / "LEVEL UP!") — unmirrored so text is always readable
  Rectangle {
    visible: bot.rewardText !== "" && bot.rewardProgress > 0 && bot.rewardProgress < 0.99
    z: 20
    anchors.horizontalCenter: parent.horizontalCenter
    y: Style.space(18) - bot.rewardProgress * Style.space(26)
    opacity: bot.rewardProgress < 0.7 ? 1.0 : Math.max(0, (1.0 - bot.rewardProgress) / 0.3)
    radius: Style.space(8)
    color: bot.accent
    width: rewardLbl.implicitWidth + Style.space(14)
    height: rewardLbl.implicitHeight + Style.space(6)
    Text {
      id: rewardLbl
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: bot.rewardText
      color: bot.surface
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
      font.bold: true
    }
  }

  // Scaled + mirrored character scene
  Item {
    id: scene
    width: Style.space(126)
    height: Style.space(116)
    anchors.centerIn: parent
    transform: [
      Scale {
        origin.x: scene.width / 2
        origin.y: scene.height / 2
        xScale: (bot.faceLeft ? 1 : -1) * bot.botScale
        yScale: bot.botScale
      }
    ]

    // Level 5+ or Wizard/Halo subtle turbo aura glow behind bot
    Rectangle {
      visible: bot.botLevel >= 5 || bot.activeHat === "wizard" || bot.activeHat === "halo"
      x: Style.space(36)
      y: Style.space(24)
      width: Style.space(70)
      height: Style.space(70)
      radius: width / 2
      color: Util.alpha(bot.activeHat === "halo" ? "#fbbf24" : bot.accent, 0.12 + 0.06 * Math.sin(bot.dotPhase))
    }

    // Soft floating shadow underneath
    Rectangle {
      x: Style.space(45) + (bot.mood === "cleaning" ? bot.cleanSweep * 4 : 0)
      anchors.bottom: parent.bottom
      anchors.bottomMargin: Style.space(3)
      width: Style.space(48) - bot.bobOffset * 0.7
      height: Style.space(7)
      radius: height / 2
      color: Util.alpha(bot.accent, 0.25)
    }

    // Thought dots (thinking / scanning)
    Row {
      visible: bot.mood === "thinking" || bot.mood === "scanning"
      x: Style.space(60)
      y: Style.space(6)
      spacing: Style.space(4)
      Repeater {
        model: 3
        Rectangle {
          required property int index
          width: Style.space(5)
          height: width
          radius: width / 2
          color: bot.accent
          opacity: 0.45 + 0.55 * (0.5 + 0.5 * Math.sin(bot.dotPhase - index * 0.9))
          transform: Translate { y: -3 * Math.sin(bot.dotPhase - index * 0.9) }
        }
      }
    }

    // Sleepy floating zZz
    Item {
      visible: bot.mood === "sleepy"
      anchors.fill: parent
      Repeater {
        model: [
          { ch: "z", offset: 0.0, dx: 74 },
          { ch: "Z", offset: 0.33, dx: 82 },
          { ch: "z", offset: 0.66, dx: 90 }
        ]
        Text {
          required property var modelData
          readonly property real p: (bot.sleepPhase + modelData.offset) % 1.0
          x: Style.space(modelData.dx)
          y: Style.space(30) - p * Style.space(24)
          text: modelData.ch
          textFormat: Text.PlainText
          color: bot.accent
          font.family: Style.font.family
          font.pixelSize: Style.space(10) + p * 3
          font.bold: true
          opacity: Math.sin(p * Math.PI)
        }
      }
    }

    // Floating hearts when user pets the bot!
    Item {
      visible: bot.mood === "petted" || bot.petPhase > 0
      anchors.fill: parent
      Repeater {
        model: [
          { dx: 48, off: 0.0 },
          { dx: 68, off: 0.18 },
          { dx: 86, off: 0.36 }
        ]
        Text {
          required property var modelData
          readonly property real p: Math.max(0, Math.min(1, (bot.petPhase - modelData.off) / 0.64))
          visible: bot.petPhase > modelData.off
          x: Style.space(modelData.dx) + Math.sin(p * Math.PI * 2) * 4
          y: Style.space(32) - p * Style.space(28)
          text: "\u2665"
          textFormat: Text.PlainText
          color: bot.danger
          font.pixelSize: Style.space(12)
          opacity: Math.sin(p * Math.PI)
        }
      }
    }

    // Clean sparkles during vacuum sweep
    Item {
      visible: bot.mood === "cleaning"
      anchors.fill: parent
      Repeater {
        model: [
          { px: 10, py: 28, phase: 0.0 },
          { px: 28, py: 14, phase: 2.1 },
          { px: 100, py: 18, phase: 4.2 }
        ]
        Text {
          required property var modelData
          x: Style.space(modelData.px)
          y: Style.space(modelData.py) - 4 * Math.sin(bot.dotPhase * 1.5 + modelData.phase)
          text: "\u2726"
          textFormat: Text.PlainText
          color: bot.accent
          font.pixelSize: Style.space(12)
          opacity: 0.35 + 0.65 * Math.abs(Math.sin(bot.dotPhase * 1.4 + modelData.phase))
          scale: 0.75 + 0.4 * Math.abs(Math.sin(bot.dotPhase * 1.4 + modelData.phase))
        }
      }
    }

    // Confetti burst during celebration!
    Item {
      visible: bot.mood === "celebrating"
      anchors.fill: parent
      Repeater {
        model: [
          { vx: -36, vy: -34, col: "#34d399", rot: 45 },
          { vx: -18, vy: -44, col: "#fbbf24", rot: -30 },
          { vx: 4,   vy: -48, col: "#38bdf8", rot: 60 },
          { vx: 26,  vy: -40, col: "#f472b6", rot: -55 },
          { vx: 42,  vy: -26, col: "#a78bfa", rot: 35 },
          { vx: -42, vy: -14, col: "#fb7185", rot: 80 },
          { vx: 18,  vy: -32, col: "#4ade80", rot: -40 }
        ]
        Rectangle {
          required property var modelData
          readonly property real p: bot.partyPhase
          x: Style.space(66) + modelData.vx * p
          y: Style.space(42) + modelData.vy * p + (p * p * 34)
          width: Style.space(5)
          height: Style.space(3.5)
          radius: 1
          color: modelData.col
          rotation: modelData.rot * p * 3
          opacity: p < 0.75 ? 1.0 : Math.max(0, (1.0 - p) / 0.25)
        }
      }
    }

    // ---- Main Bot Figure ----
    Item {
      id: figure
      x: Style.space(38) + ((bot.mood === "cleaning" || bot.mood === "sniffing") ? bot.cleanSweep * 5 : 0)
      anchors.bottom: parent.bottom
      anchors.bottomMargin: Style.space(11)
      width: Style.space(76)
      height: Style.space(82)
      transform: Translate {
        y: (bot.mood === "celebrating"
            ? -Math.abs(Math.sin(bot.partyPhase * Math.PI * 3)) * 10
            : (bot.mood === "petted"
               ? -Math.abs(Math.sin(bot.petPhase * Math.PI * 3)) * 7
               : ((bot.mood === "cleaning" || bot.mood === "sniffing")
                  ? -Math.abs(bot.cleanSweep) * 4
                  : bot.bobOffset))) - bot.selectPop * 4
      }

      // Vacuum canister (Sweep mode)
      Rectangle {
        id: canister
        visible: bot.botMode === "sweep"
        x: Style.space(52) + (bot.mood === "cleaning" ? Math.sin(bot.suctionPhase * Math.PI * 6) * 1.3 : 0)
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Style.space(1)
        width: Style.space(22)
        height: Style.space(16)
        radius: Style.space(7)
        color: bot.surface
        border.width: 2
        border.color: bot.accent

        Rectangle {
          anchors.right: parent.right
          anchors.rightMargin: Style.space(2)
          anchors.bottom: parent.bottom
          anchors.bottomMargin: -Style.space(3)
          width: Style.space(8)
          height: width
          radius: width / 2
          color: bot.accent
        }
        Rectangle {
          anchors.left: parent.left
          anchors.leftMargin: Style.space(5)
          anchors.verticalCenter: parent.verticalCenter
          width: Style.space(5)
          height: width
          radius: width / 2
          color: (bot.mood === "cleaning" || bot.mood === "sniffing") ? bot.danger : bot.accent
        }
      }

      // Flexible curved vacuum hose (Sweep mode)
      Canvas {
        id: hoseCanvas
        visible: bot.botMode === "sweep"
        x: -Style.space(36)
        y: Style.space(30)
        width: Style.space(112)
        height: Style.space(56)
        property real sweep: bot.cleanSweep
        property color strokeColor: bot.accent
        onSweepChanged: requestPaint()
        onStrokeColorChanged: requestPaint()
        onVisibleChanged: if (visible) requestPaint()
        onPaint: {
          var ctx = getContext("2d")
          ctx.clearRect(0, 0, width, height)
          ctx.strokeStyle = strokeColor
          ctx.lineWidth = Math.max(2, Style.space(2.5))
          ctx.lineCap = "round"
          ctx.beginPath()
          var sx = width - Style.space(18)
          var sy = height - Style.space(16)
          var ex = Style.space(38) + sweep * Style.space(5)
          var ey = Style.space(26) + Math.abs(sweep) * Style.space(2)
          ctx.moveTo(sx, sy)
          ctx.bezierCurveTo(sx - Style.space(8), sy + Style.space(18),
                            ex + Style.space(12), ey + Style.space(22),
                            ex, ey)
          ctx.stroke()
        }
      }

      // Torso
      Rectangle {
        id: bodyRect
        x: Style.space(14)
        anchors.bottom: parent.bottom
        width: Style.space(40)
        height: Style.space(24)
        radius: Style.space(10)
        color: bot.surface
        border.width: 2
        border.color: bot.accent

        // Chest core LED (or Doctor health cross badge)
        Rectangle {
          visible: bot.botMode !== "doctor"
          anchors.centerIn: parent
          width: Style.space(16)
          height: Style.space(6)
          radius: height / 2
          color: Util.alpha(bot.accent, (bot.mood === "scanning" || bot.mood === "cleaning" || bot.mood === "celebrating") ? 0.98 : 0.68)
          SequentialAnimation on opacity {
            running: bot.visible
            loops: Animation.Infinite
            NumberAnimation { to: 0.38; duration: 850; easing.type: Easing.InOutSine }
            NumberAnimation { to: 1.0; duration: 850; easing.type: Easing.InOutSine }
          }
        }
        Text {
          visible: bot.botMode === "doctor"
          anchors.centerIn: parent
          text: "+"
          textFormat: Text.PlainText
          color: bot.danger
          font.family: Style.font.family
          font.pixelSize: Style.space(15)
          font.bold: true
        }
      }

      // Back arm
      Rectangle {
        width: Style.space(8)
        height: Style.space(16)
        radius: width / 2
        color: bot.surface
        border.width: 2
        border.color: bot.accent
        x: bodyRect.x + bodyRect.width - Style.space(2)
        y: bodyRect.y + Style.space(2)
        transformOrigin: Item.Top
        rotation: bot.mood === "celebrating"
                  ? (-130 + Math.sin(bot.partyPhase * Math.PI * 6) * 18)
                  : (bot.mood === "cleaning" ? (-18 - bot.cleanSweep * 14) : -14)
        Behavior on rotation { NumberAnimation { duration: 150 } }
      }

      // Front arm holding vacuum cleaner wand
      Item {
        id: vacuumArmGroup
        x: bodyRect.x + Style.space(2)
        y: bodyRect.y + Style.space(4)
        width: Style.space(10)
        height: Style.space(10)
        transformOrigin: Item.TopLeft
        rotation: (bot.mood === "cleaning" || bot.mood === "sniffing")
                  ? (bot.cleanSweep * 24)
                  : (bot.mood === "celebrating"
                     ? (26 + Math.sin(bot.partyPhase * Math.PI * 6) * 14)
                     : (bot.activeTrack
                        ? Math.max(-14, Math.min(14, bot.trackY * 12))
                        : (bot.mood === "thinking" ? (Math.sin(bot.dotPhase) * 4) : -6)))
        Behavior on rotation {
          enabled: bot.mood !== "cleaning" && bot.mood !== "sniffing" && bot.mood !== "celebrating"
          NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
        }

        Rectangle {
          x: -Style.space(13)
          y: 0
          width: Style.space(16)
          height: Style.space(8)
          radius: height / 2
          color: bot.surface
          border.width: 2
          border.color: bot.accent
          rotation: -14
        }

        Item {
          id: vacuumWand
          visible: bot.botMode === "sweep"
          x: -Style.space(34)
          y: -Style.space(8)
          width: Style.space(28)
          height: Style.space(34)

          Rectangle {
            x: Style.space(16)
            y: Style.space(6)
            width: Style.space(8)
            height: Style.space(5)
            radius: Style.space(2)
            color: bot.accent
            rotation: -35
          }
          Rectangle {
            x: Style.space(5)
            y: Style.space(14)
            width: Style.space(20)
            height: Style.space(4)
            radius: Style.space(2)
            color: bot.ink
            border.width: 1
            border.color: bot.accent
            rotation: -42
          }
          Rectangle {
            x: -Style.space(2)
            y: Style.space(22)
            width: Style.space(15)
            height: Style.space(7)
            radius: Style.space(3)
            color: bot.goldenVacuum ? "#fbbf24" : bot.accent
            border.width: 1.5
            border.color: bot.surface
            rotation: bot.mood === "cleaning" ? (-10 + bot.cleanSweep * 12) : -6
          }

          // Suction air streaks
          Item {
            visible: bot.mood === "cleaning" || bot.mood === "thinking" || bot.mood === "sniffing"
            x: -Style.space(16)
            y: Style.space(17)
            width: Style.space(18)
            height: Style.space(18)
            Repeater {
              model: 3
              Rectangle {
                required property int index
                readonly property real p: (bot.suctionPhase + index * 0.33) % 1.0
                width: (bot.mood === "cleaning" || bot.mood === "sniffing") ? Style.space(5.5) : Style.space(3)
                height: Style.space(2.2)
                radius: height / 2
                color: bot.accent
                x: p * Style.space(13)
                y: Style.space(3 + index * 5) + Math.sin(p * Math.PI) * (index - 1) * 2
                opacity: ((bot.mood === "cleaning" || bot.mood === "sniffing") ? 0.95 : 0.45) * (1.0 - Math.abs(p - 0.5) * 1.8)
              }
            }
          }
        }

        // DEV MODE PROP: Glowing Wrench + Radar Pulse
        Item {
          visible: bot.botMode === "dev"
          x: -Style.space(30)
          y: -Style.space(12)
          width: Style.space(24)
          height: Style.space(24)
          Text {
            anchors.centerIn: parent
            text: "\u{F018D}"
            textFormat: Text.PlainText
            color: bot.accent
            font.family: Style.font.family
            font.pixelSize: Style.space(18)
            rotation: -12 + Math.sin(bot.dotPhase) * 8
          }
          Rectangle {
            anchors.centerIn: parent
            width: Style.space(16) + Math.abs(Math.sin(bot.dotPhase)) * Style.space(10)
            height: width
            radius: width / 2
            color: "transparent"
            border.width: 1.5
            border.color: Util.alpha(bot.accent, 0.55 - 0.45 * Math.abs(Math.sin(bot.dotPhase)))
          }
        }

        // DOCTOR MODE PROP: Stethoscope / Heartbeat Scanner
        Item {
          visible: bot.botMode === "doctor"
          x: -Style.space(30)
          y: -Style.space(10)
          width: Style.space(24)
          height: Style.space(24)
          Text {
            anchors.centerIn: parent
            text: "\u{F02D1}"
            textFormat: Text.PlainText
            color: bot.danger
            font.family: Style.font.family
            font.pixelSize: Style.space(18)
          }
        }

        // PLUGINS MODE PROP: Glowing Puzzle Piece with soft halo
        Item {
          visible: bot.botMode === "plugins"
          x: -Style.space(30)
          y: -Style.space(12)
          width: Style.space(24)
          height: Style.space(24)
          Rectangle {
            anchors.centerIn: parent
            width: Style.space(20)
            height: width
            radius: Style.space(6)
            color: Util.alpha(bot.accent, 0.16)
            border.width: 1.2
            border.color: Util.alpha(bot.accent, 0.55)
            rotation: Math.sin(bot.dotPhase) * 6
          }
          Text {
            anchors.centerIn: parent
            text: "\u{F0431}"
            textFormat: Text.PlainText
            color: bot.accent
            font.family: Style.font.family
            font.pixelSize: Style.space(16)
          }
        }

        // AGENTS MODE PROP: Glowing AI Sparkle Core with Orbit Ring
        Item {
          visible: bot.botMode === "agents"
          x: -Style.space(31)
          y: -Style.space(13)
          width: Style.space(26)
          height: Style.space(26)
          Rectangle {
            anchors.centerIn: parent
            width: Style.space(18) + Math.abs(Math.sin(bot.dotPhase)) * Style.space(6)
            height: width
            radius: width / 2
            color: Util.alpha(bot.accent, 0.14)
            border.width: 1.5
            border.color: Util.alpha(bot.accent, 0.65 - 0.35 * Math.abs(Math.sin(bot.dotPhase)))
          }
          Text {
            anchors.centerIn: parent
            text: "\u2726"
            textFormat: Text.PlainText
            color: bot.accent
            font.family: Style.font.family
            font.pixelSize: Style.space(17)
            font.bold: true
            scale: 0.92 + 0.14 * Math.sin(bot.dotPhase * 1.4)
          }
        }

        // FOCUS MODE PROP: Warm Coffee Mug with rising steam!
        Item {
          visible: bot.botMode === "focus"
          x: -Style.space(28)
          y: -Style.space(6)
          width: Style.space(22)
          height: Style.space(22)
          Rectangle {
            x: Style.space(4); y: Style.space(7)
            width: Style.space(12); height: Style.space(11); radius: Style.space(3)
            color: bot.surface; border.width: 1.8; border.color: bot.accent
          }
          Rectangle {
            x: Style.space(15); y: Style.space(9)
            width: Style.space(5); height: Style.space(6); radius: Style.space(2.5)
            color: "transparent"; border.width: 1.5; border.color: bot.accent
          }
          Text {
            x: Style.space(6)
            y: -Style.space(2) - Math.abs(Math.sin(bot.dotPhase)) * 4
            text: "~"
            textFormat: Text.PlainText
            color: Util.alpha(bot.accent, 0.75)
            font.family: Style.font.family
            font.pixelSize: Style.space(11)
            rotation: 90
          }
        }
      }

      // ---- Head Assembly ----
      Item {
        id: headGroup
        x: Style.space(5)
        anchors.bottom: bodyRect.top
        anchors.bottomMargin: -Style.space(3)
        width: Style.space(58)
        height: Style.space(50)
        rotation: bot.faceLeft ? bot.targetHeadTilt : -bot.targetHeadTilt
        transformOrigin: Item.Bottom
        Behavior on rotation { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

        // ---- UNLOCKABLE WARDROBE COSMETICS ----
        // Lv.3: Cute Cat Ears
        Item {
          visible: bot.activeHat === "cats"
          anchors.horizontalCenter: parent.horizontalCenter
          anchors.bottom: headShell.top
          anchors.bottomMargin: -Style.space(2)
          width: Style.space(42); height: Style.space(14)
          Rectangle {
            x: Style.space(2); y: Style.space(2); width: Style.space(11); height: Style.space(11); radius: Style.space(2)
            rotation: 45; color: bot.surface; border.width: 2; border.color: bot.accent
            Rectangle { anchors.centerIn: parent; width: Style.space(4); height: width; radius: 1; color: "#f472b6" }
          }
          Rectangle {
            anchors.right: parent.right; anchors.rightMargin: Style.space(2); y: Style.space(2); width: Style.space(11); height: Style.space(11); radius: Style.space(2)
            rotation: 45; color: bot.surface; border.width: 2; border.color: bot.accent
            Rectangle { anchors.centerIn: parent; width: Style.space(4); height: width; radius: 1; color: "#f472b6" }
          }
        }

        // Lv.4: Golden Crown
        Text {
          visible: bot.activeHat === "crown"
          anchors.horizontalCenter: parent.horizontalCenter
          anchors.bottom: headShell.top
          anchors.bottomMargin: Style.space(9)
          text: "\u265B"
          textFormat: Text.PlainText
          color: "#fbbf24"
          font.pixelSize: Style.space(15)
        }

        // Lv.5: Wizard Hat with Star
        Item {
          visible: bot.activeHat === "wizard"
          anchors.horizontalCenter: parent.horizontalCenter
          anchors.bottom: headShell.top
          anchors.bottomMargin: -Style.space(2)
          width: Style.space(44); height: Style.space(22)
          Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            width: Style.space(42); height: Style.space(5); radius: Style.space(3)
            color: "#7c3aed"; border.width: 1.5; border.color: "#fbbf24"
          }
          Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom; anchors.bottomMargin: Style.space(4)
            width: Style.space(22); height: Style.space(16); radius: Style.space(4)
            color: "#6d28d9"; border.width: 1.5; border.color: "#c4b5fd"
            Text { anchors.centerIn: parent; text: "\u2726"; textFormat: Text.PlainText; color: "#fbbf24"; font.pixelSize: Style.space(9) }
          }
        }

        // Lv.6: Glowing Neon Halo
        Rectangle {
          visible: bot.activeHat === "halo"
          anchors.horizontalCenter: parent.horizontalCenter
          anchors.bottom: headShell.top
          anchors.bottomMargin: Style.space(11) + Math.sin(bot.dotPhase) * 2
          width: Style.space(34); height: Style.space(8); radius: height / 2
          color: "transparent"
          border.width: 2.2
          border.color: "#fbbf24"
        }

        // Live RAM/Disk stress sweat drop!
        Rectangle {
          visible: bot.systemAlert !== ""
          x: headShell.x + headShell.width - Style.space(6)
          y: headShell.y + Style.space(4) + Math.abs(Math.sin(bot.dotPhase * 1.6)) * Style.space(5)
          width: Style.space(5); height: Style.space(8); radius: width / 2
          color: "#38bdf8"
          opacity: 0.9
        }

        // Antenna stalk & orb (hidden only when wearing Wizard Hat)
        Rectangle {
          visible: bot.activeHat !== "wizard" && bot.activeHat !== "cats"
          anchors.horizontalCenter: parent.horizontalCenter
          anchors.bottom: headShell.top
          width: Style.space(3)
          height: Style.space(8)
          color: bot.accent
        }
        Rectangle {
          visible: bot.activeHat !== "wizard" && bot.activeHat !== "cats"
          anchors.horizontalCenter: parent.horizontalCenter
          anchors.bottom: headShell.top
          anchors.bottomMargin: Style.space(6)
          width: Style.space(9)
          height: width
          radius: width / 2
          color: (bot.mood === "cleaning" || bot.mood === "celebrating") ? bot.danger : bot.accent
          scale: (bot.mood === "scanning" || bot.mood === "cleaning" || bot.mood === "sniffing")
                 ? (1.0 + 0.25 * Math.sin(bot.dotPhase * 2))
                 : (1.0 + bot.selectPop * 0.28)
          border.width: 1.5
          border.color: bot.ink
        }

        // FOCUS MODE HEADPHONES BAND over head!
        Rectangle {
          visible: bot.botMode === "focus"
          anchors.horizontalCenter: parent.horizontalCenter
          anchors.bottom: headShell.top
          anchors.bottomMargin: -Style.space(12)
          width: headShell.width + Style.space(10)
          height: Style.space(24)
          radius: Style.space(16)
          color: "transparent"
          border.width: 3
          border.color: bot.accent
        }

        // Ear pods (enlarged headphone cushions in Focus mode!)
        Rectangle {
          anchors.right: headShell.left
          anchors.rightMargin: -1
          anchors.verticalCenter: headShell.verticalCenter
          width: bot.botMode === "focus" ? Style.space(8) : Style.space(5)
          height: bot.botMode === "focus" ? Style.space(20) : Style.space(14)
          radius: Style.space(4)
          color: bot.accent
        }
        Rectangle {
          anchors.left: headShell.right
          anchors.leftMargin: -1
          anchors.verticalCenter: headShell.verticalCenter
          width: bot.botMode === "focus" ? Style.space(8) : Style.space(5)
          height: bot.botMode === "focus" ? Style.space(20) : Style.space(14)
          radius: Style.space(4)
          color: bot.accent
        }

        // Head shell
        Rectangle {
          id: headShell
          anchors.horizontalCenter: parent.horizontalCenter
          anchors.bottom: parent.bottom
          width: Style.space(52)
          height: Style.space(36)
          radius: Style.space(13)
          color: bot.surface
          border.width: bot.botLevel >= 3 ? 2.5 : 2
          border.color: bot.accent

          Rectangle {
            id: visor
            anchors.centerIn: parent
            width: parent.width - Style.space(10)
            height: parent.height - Style.space(10)
            radius: Style.space(8)
            color: Util.alpha(bot.ink, 0.10)
            border.width: 1
            border.color: Util.alpha(bot.accent, 0.45)
            clip: true

            // Radar sweep
            Rectangle {
              visible: bot.mood === "scanning" || bot.mood === "sniffing"
              width: Style.space(10)
              height: parent.height
              x: bot.scanPhase * (parent.width + width) - width
              gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop { position: 0.5; color: Util.alpha(bot.accent, 0.78) }
                GradientStop { position: 1.0; color: "transparent" }
              }
            }

            // Rosy cheeks when petted or celebrating!
            Rectangle {
              visible: bot.mood === "petted" || bot.mood === "celebrating"
              x: Style.space(3)
              anchors.bottom: parent.bottom
              anchors.bottomMargin: Style.space(4)
              width: Style.space(6)
              height: Style.space(3.5)
              radius: height / 2
              color: Util.alpha("#fb7185", 0.75)
            }
            Rectangle {
              visible: bot.mood === "petted" || bot.mood === "celebrating"
              anchors.right: parent.right
              anchors.rightMargin: Style.space(3)
              anchors.bottom: parent.bottom
              anchors.bottomMargin: Style.space(4)
              width: Style.space(6)
              height: Style.space(3.5)
              radius: height / 2
              color: Util.alpha("#fb7185", 0.75)
            }

            // Lv.2 Wardrobe: Cyber Visor Shades overlay!
            Rectangle {
              visible: bot.activeHat === "shades"
              z: 5
              anchors.centerIn: parent
              width: parent.width - Style.space(4)
              height: Style.space(11)
              radius: Style.space(3)
              color: Util.alpha("#0f172a", 0.86)
              border.width: 1.5
              border.color: "#38bdf8"
              Rectangle {
                x: Style.space(4); anchors.verticalCenter: parent.verticalCenter
                width: parent.width - Style.space(8); height: Style.space(2); radius: 1
                color: Util.alpha("#38bdf8", 0.85)
              }
            }

            // Eyes row
            Row {
              id: eyesRow
              anchors.centerIn: parent
              anchors.horizontalCenterOffset: bot.faceLeft ? bot.targetEyeX : -bot.targetEyeX
              anchors.verticalCenterOffset: bot.targetEyeY - (happyArcEyes ? 1 : 0)
              spacing: Style.space(9)

              Behavior on anchors.horizontalCenterOffset { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }
              Behavior on anchors.verticalCenterOffset { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }

              readonly property bool happyArcEyes: (bot.mood === "presenting" && !bot.activeTrack)
                                                   || bot.mood === "cleaning"
                                                   || bot.mood === "celebrating"
                                                   || bot.mood === "petted"
              readonly property bool closedEyes: bot.mood === "sleepy" || bot.blinking

              // Left Eye
              Item {
                width: Style.space(9); height: Style.space(10)
                Rectangle {
                  visible: !eyesRow.happyArcEyes
                  anchors.centerIn: parent
                  width: Style.space(8) + bot.selectPop * 1.8
                  height: eyesRow.closedEyes ? Style.space(2) : (Style.space(8.5) + bot.selectPop * 1.8)
                  radius: width / 2
                  color: bot.accent
                  Behavior on height { NumberAnimation { duration: 70 } }
                  Rectangle {
                    visible: bot.activeTrack && !eyesRow.closedEyes
                    width: Style.space(2.5); height: width; radius: width / 2
                    color: bot.ink
                    x: Math.max(1, Math.min(parent.width - width - 1, parent.width * 0.5 + (bot.faceLeft ? bot.trackX : -bot.trackX) * 2.0 - width * 0.5))
                    y: Math.max(1, Math.min(parent.height - height - 1, parent.height * 0.5 + bot.trackY * 2.0 - height * 0.5))
                  }
                }
                Text {
                  visible: eyesRow.happyArcEyes
                  anchors.centerIn: parent
                  text: "^"; textFormat: Text.PlainText
                  color: bot.accent
                  font.family: Style.font.family; font.pixelSize: Style.space(15); font.bold: true
                }
              }

              // Right Eye
              Item {
                width: Style.space(9); height: Style.space(10)
                Rectangle {
                  visible: !eyesRow.happyArcEyes
                  anchors.centerIn: parent
                  width: Style.space(8) + bot.selectPop * 1.8
                  height: eyesRow.closedEyes ? Style.space(2) : ((bot.mood === "thinking" ? Style.space(7) : Style.space(8.5)) + bot.selectPop * 1.8)
                  radius: width / 2
                  color: bot.accent
                  Behavior on height { NumberAnimation { duration: 70 } }
                  Rectangle {
                    visible: bot.activeTrack && !eyesRow.closedEyes
                    width: Style.space(2.5); height: width; radius: width / 2
                    color: bot.ink
                    x: Math.max(1, Math.min(parent.width - width - 1, parent.width * 0.5 + (bot.faceLeft ? bot.trackX : -bot.trackX) * 2.0 - width * 0.5))
                    y: Math.max(1, Math.min(parent.height - height - 1, parent.height * 0.5 + bot.trackY * 2.0 - height * 0.5))
                  }
                }
                Text {
                  visible: eyesRow.happyArcEyes
                  anchors.centerIn: parent
                  text: "^"; textFormat: Text.PlainText
                  color: bot.accent
                  font.family: Style.font.family; font.pixelSize: Style.space(15); font.bold: true
                }
              }
            }

            // Mouth
            Rectangle {
              visible: bot.mood === "presenting" || bot.mood === "cleaning" || bot.mood === "celebrating" || bot.mood === "petted"
              anchors.horizontalCenter: parent.horizontalCenter
              anchors.bottom: parent.bottom
              anchors.bottomMargin: Style.space(3)
              width: (bot.mood === "cleaning" || bot.mood === "celebrating") ? Style.space(8) : Style.space(10)
              height: (bot.mood === "cleaning" || bot.mood === "celebrating") ? Style.space(4) : Style.space(2.5)
              radius: height / 2
              color: bot.accent
            }
            Rectangle {
              visible: bot.mood === "thinking" || bot.mood === "sleepy"
              anchors.horizontalCenter: parent.horizontalCenter
              anchors.horizontalCenterOffset: bot.mood === "sleepy" ? 0 : -2
              anchors.bottom: parent.bottom
              anchors.bottomMargin: Style.space(3)
              width: Style.space(6); height: Style.space(2); radius: 1
              color: Util.alpha(bot.accent, 0.75)
            }
          }
        }
      }
    }
  }
}
