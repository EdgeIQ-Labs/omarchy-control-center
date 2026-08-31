import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Ui
import qs.Commons

Item {
  id: root
  property var bar
  property string moduleName
  property var settings

  implicitWidth: 44
  implicitHeight: bar ? bar.barSize : 34

  readonly property color accentColor: "#ff9944"

  readonly property var notificationService: bar && bar.shell ? bar.shell.firstPartyServiceFor("omarchy.notifications") : null
  readonly property var idleService: bar && bar.shell ? bar.shell.firstPartyServiceFor("omarchy.idle") : null
  readonly property var nightlightService: bar && bar.shell ? bar.shell.firstPartyServiceFor("omarchy.nightlight") : null

  readonly property bool dndActive: notificationService ? notificationService.doNotDisturb : false
  readonly property bool stayAwakeActive: idleService ? !idleService.stayAwake : false
  readonly property bool nightLightActive: nightlightService ? nightlightService.enabled : false
  property int reminderCount: 0
  property bool recordingActive: false
  property string dictationState: "idle"
  property bool bluetoothActive: false

  Process {
    id: btProc
    command: ["bash", "-c", "bluetoothctl show | grep -q 'Powered: yes' && echo 1 || echo 0"]
    stdout: SplitParser {
      onRead: function(data) { root.bluetoothActive = (String(data).trim() === "1") }
    }
  }

  Process {
    id: reminderProc
    command: ["omarchy-reminder", "show", "--json"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try { var data = JSON.parse(text); root.reminderCount = Number(data.count || 0) }
        catch(e) { root.reminderCount = 0 }
      }
    }
  }

  Process {
    id: recordingProc
    command: ["pgrep", "--quiet", "-f", "^gpu-screen-recorder"]
    onExited: function(exitCode) { root.recordingActive = (exitCode === 0) }
  }

  Process {
    id: dictationProc
    command: ["bash", "-c", "omarchy-voxtype-status"]
    running: true
    stdout: SplitParser {
      onRead: function(data) {
        try { var d = JSON.parse(data); root.dictationState = String(d.alt || d.class || "idle") }
        catch(e) { root.dictationState = "idle" }
      }
    }
  }

  // Security log collector (UFW blocks + Elastic events)
  property bool ufwActive: false
  property bool elasticActive: false
  property var ufwBlocks: []
  property var elasticEvents: []

  Process {
    id: securityProc
    command: root.settings && root.settings.securityLogScript ? ["bash", root.settings.securityLogScript] : ["echo", "{}"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          var d = JSON.parse(text)
          root.ufwActive = !!d.ufw_active
          root.elasticActive = !!d.elastic_active
          root.ufwBlocks = d.ufw_blocks || []
          root.elasticEvents = d.elastic_events || []
        } catch(e) { /* keep previous state */ }
      }
    }
  }

  // MPRIS media state
  property string mediaTitle: ""
  property string mediaArtist: ""
  property string mediaPlayer: ""
  property bool mediaPlaying: false
  property bool mediaAvailable: false

  // Omalava lava lamp state
  property bool omalavaOn: false
  property bool omalavaPaused: false
  property string omalavaPalette: "theme"
  property real omalavaSpeed: 1.0
  property int omalavaBlobs: 5
  property real omalavaSize: 1.0
  property string omalavaQuality: "medium"
  property bool omalavaFsPause: true
  property bool lavaExpanded: false

  Process {
    id: omalavaProc
    command: ["bash", "-c", "omarchy-shell omalava status 2>/dev/null || echo '{}'"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          var d = JSON.parse(String(text).trim())
          root.omalavaOn = !!d.enabled
          root.omalavaPaused = !!d.manualPaused
          if (d.palette) root.omalavaPalette = String(d.palette)
          if (d.speed !== undefined) root.omalavaSpeed = Number(d.speed)
          if (d.blobs !== undefined) root.omalavaBlobs = Number(d.blobs)
          if (d.size !== undefined) root.omalavaSize = Number(d.size)
          if (d.quality) root.omalavaQuality = String(d.quality)
          if (d.pauseOnFullscreen !== undefined) root.omalavaFsPause = !!d.pauseOnFullscreen
        } catch(e) { /* keep previous */ }
      }
    }
  }

  function lavaSet(key, val) {
    Quickshell.execDetached(["omarchy-shell", "omalava", key, String(val)])
    Qt.callLater(function(){ omalavaProc.running = true })
  }

  Process {
    id: mediaProc
    command: ["bash", "-c", "if playerctl --player=mpv status >/dev/null 2>&1; then playerctl --player=mpv metadata --format '{{playerName}}\\t{{status}}\\t{{title}}\\t{{artist}}' 2>/dev/null; else playerctl metadata --format '{{playerName}}\\t{{status}}\\t{{title}}\\t{{artist}}' 2>/dev/null; fi || echo 'none'"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var line = String(text).trim()
        if (!line || line === 'none' || line.indexOf('No players found') !== -1) {
          root.mediaAvailable = false
          root.mediaTitle = ''
          root.mediaArtist = ''
          root.mediaPlayer = ''
          root.mediaPlaying = false
          return
        }
        var parts = line.split('\t')
        root.mediaAvailable = true
        root.mediaPlayer = parts[0] || ''
        root.mediaPlaying = (parts[1] === 'Playing')
        root.mediaTitle = parts[2] || 'Unknown'
        root.mediaArtist = parts[3] || ''
      }
    }
  }

  function mediaCmd(cmd) {
    if (root.mediaPlayer.indexOf('mpv') !== -1) {
      Quickshell.execDetached(['playerctl', '--player=mpv', cmd])
    } else {
      Quickshell.execDetached(['playerctl', cmd])
    }
    Qt.callLater(function(){ mediaProc.running = true })
  }

  function refreshAll() {
    reminderProc.running = true
    recordingProc.running = true
    btProc.running = true
    securityProc.running = true
    mediaProc.running = true
    omalavaProc.running = true
    if (!dictationProc.running) dictationProc.running = true
  }

  Component.onCompleted: refreshAll()

  Timer { interval: 5000; repeat: true; running: popup.open; onTriggered: refreshAll() }

  Item {
    id: triggerBtn
    anchors.centerIn: parent
    width: 30; height: 30
    Text {
      anchors.centerIn: parent
      text: "\uf03b"
      font.pixelSize: 16
      font.family: "JetBrainsMono Nerd Font"
      color: root.accentColor
      opacity: triggerMa.containsMouse ? 1.0 : 0.85
      Behavior on opacity { NumberAnimation { duration: 100 } }
    }
    MouseArea {
      id: triggerMa
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: popup.open = !popup.open
    }
  }

  PopupCard {
    id: popup
    anchorItem: triggerBtn
    bar: root.bar
    owner: root
    contentWidth: 280
    contentHeight: Math.min(800, root.bar && root.bar.screen ? root.bar.screen.height - (root.bar.barSize || 34) - 24 : 800)
    triggerMode: "click"

    Flickable {
      anchors.fill: parent
      contentHeight: toggleCol.implicitHeight + 32
      clip: true
      boundsBehavior: Flickable.StopAtBounds
      ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

    Column {
      id: toggleCol
      width: parent.width
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.margins: 14
      spacing: 8

      // --- NOW PLAYING ---
      Column {
        visible: root.mediaAvailable
        width: parent.width
        spacing: 6

        Text {
          text: "Now Playing"
          font.pixelSize: 12
          font.weight: Font.Bold
          color: root.accentColor
          anchors.horizontalCenter: parent.horizontalCenter
        }

        Item {
          width: parent.width; height: 44
          Rectangle {
            anchors.fill: parent; radius: 6
            color: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.08)
          }
          Column {
            anchors.centerIn: parent
            spacing: 2
            Text {
              text: root.mediaTitle || 'Unknown'
              font.pixelSize: 12; font.weight: Font.DemiBold; color: "#ffffff"
              width: 220; elide: Text.ElideRight; horizontalAlignment: Text.AlignHCenter
            }
            Text {
              text: root.mediaArtist || root.mediaPlayer
              font.pixelSize: 10; color: Qt.rgba(1,1,1,0.55)
              width: 220; elide: Text.ElideRight; horizontalAlignment: Text.AlignHCenter
            }
          }
        }

        Row {
          anchors.horizontalCenter: parent.horizontalCenter
          spacing: 18

          Repeater {
            model: [
              { icon: "\uf04a", cmd: 'previous' },
              { icon: root.mediaPlaying ? "\uf04c" : "\uf04b", cmd: 'play-pause' },
              { icon: "\uf04e", cmd: 'next' }
            ]
            delegate: Item {
              width: 36; height: 36
              Rectangle {
                anchors.fill: parent; radius: 18
                color: mMa.containsMouse ? Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.25) : Qt.rgba(1,1,1,0.05)
                Behavior on color { ColorAnimation { duration: 120 } }
              }
              Text {
                anchors.centerIn: parent
                text: modelData.icon
                font.pixelSize: modelData.cmd === 'play-pause' ? 16 : 14
                font.family: "JetBrainsMono Nerd Font"
                color: root.accentColor
              }
              MouseArea {
                id: mMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.mediaCmd(modelData.cmd)
              }
            }
          }
        }
      }

      Rectangle { visible: root.mediaAvailable; width: parent.width; height: 1; color: root.accentColor; opacity: 0.3 }

      Text {
        text: "Toggles"
        font.pixelSize: 12
        font.weight: Font.Bold
        color: root.accentColor
        anchors.horizontalCenter: parent.horizontalCenter
      }
      Rectangle { width: parent.width; height: 1; color: root.accentColor; opacity: 0.3 }

      // DND
      Item {
        width: parent.width; height: 34
        Rectangle {
          anchors.fill: parent; radius: 6
          color: dndMa.containsMouse ? Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.15) : "transparent"
          Behavior on color { ColorAnimation { duration: 120 } }
        }
        MouseArea { id: dndMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
          onClicked: { if (root.notificationService) root.notificationService.setDoNotDisturb(!root.dndActive) } }
        Row {
          anchors.left: parent.left; anchors.leftMargin: 10; anchors.verticalCenter: parent.verticalCenter; spacing: 10
          Text { text: "\uf09b"; font.pixelSize: 16; font.family: "JetBrainsMono Nerd Font"; color: root.dndActive ? root.accentColor : Qt.rgba(1,1,1,0.45); width: 24; horizontalAlignment: Text.AlignHCenter }
          Text { text: "Do Not Disturb"; font.pixelSize: 12; font.weight: root.dndActive ? Font.DemiBold : Font.Normal; color: root.dndActive ? "#ffffff" : Qt.rgba(1,1,1,0.6) }
        }
        Rectangle {
          anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
          width: 36; height: 20; radius: 10
          color: root.dndActive ? root.accentColor : Qt.rgba(1,1,1,0.15)
          Behavior on color { ColorAnimation { duration: 150 } }
          Rectangle { width: 16; height: 16; radius: 8; anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: root.dndActive ? 18 : 2; color: "#ffffff"
            Behavior on anchors.leftMargin { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } } }
        }
      }

      // Stay Awake
      Item {
        width: parent.width; height: 34
        Rectangle {
          anchors.fill: parent; radius: 6
          color: stayMa.containsMouse ? Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.15) : "transparent"
          Behavior on color { ColorAnimation { duration: 120 } }
        }
        MouseArea { id: stayMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
          onClicked: { if (root.idleService) root.idleService.setIdleEnabled(root.stayAwakeActive) } }
        Row {
          anchors.left: parent.left; anchors.leftMargin: 10; anchors.verticalCenter: parent.verticalCenter; spacing: 10
          Text { text: "\uf176"; font.pixelSize: 16; font.family: "JetBrainsMono Nerd Font"; color: root.stayAwakeActive ? root.accentColor : Qt.rgba(1,1,1,0.45); width: 24; horizontalAlignment: Text.AlignHCenter }
          Text { text: "Stay Awake"; font.pixelSize: 12; font.weight: root.stayAwakeActive ? Font.DemiBold : Font.Normal; color: root.stayAwakeActive ? "#ffffff" : Qt.rgba(1,1,1,0.6) }
        }
        Rectangle {
          anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
          width: 36; height: 20; radius: 10
          color: root.stayAwakeActive ? root.accentColor : Qt.rgba(1,1,1,0.15)
          Behavior on color { ColorAnimation { duration: 150 } }
          Rectangle { width: 16; height: 16; radius: 8; anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: root.stayAwakeActive ? 18 : 2; color: "#ffffff"
            Behavior on anchors.leftMargin { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } } }
        }
      }

      // Night Light
      Item {
        width: parent.width; height: 34
        Rectangle {
          anchors.fill: parent; radius: 6
          color: nightMa.containsMouse ? Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.15) : "transparent"
          Behavior on color { ColorAnimation { duration: 120 } }
        }
        MouseArea { id: nightMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
          onClicked: { if (root.nightlightService) root.nightlightService.setNightlight(!root.nightLightActive) } }
        Row {
          anchors.left: parent.left; anchors.leftMargin: 10; anchors.verticalCenter: parent.verticalCenter; spacing: 10
          Text { text: "\uf5ce"; font.pixelSize: 16; font.family: "JetBrainsMono Nerd Font"; color: root.nightLightActive ? root.accentColor : Qt.rgba(1,1,1,0.45); width: 24; horizontalAlignment: Text.AlignHCenter }
          Text { text: "Night Light"; font.pixelSize: 12; font.weight: root.nightLightActive ? Font.DemiBold : Font.Normal; color: root.nightLightActive ? "#ffffff" : Qt.rgba(1,1,1,0.6) }
        }
        Rectangle {
          anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
          width: 36; height: 20; radius: 10
          color: root.nightLightActive ? root.accentColor : Qt.rgba(1,1,1,0.15)
          Behavior on color { ColorAnimation { duration: 150 } }
          Rectangle { width: 16; height: 16; radius: 8; anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: root.nightLightActive ? 18 : 2; color: "#ffffff"
            Behavior on anchors.leftMargin { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } } }
        }
      }

      // Reminders
      Item {
        width: parent.width; height: 34
        Rectangle {
          anchors.fill: parent; radius: 6
          color: remMa.containsMouse ? Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.15) : "transparent"
          Behavior on color { ColorAnimation { duration: 120 } }
        }
        MouseArea { id: remMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
          onClicked: {
            if (root.reminderCount > 0) Quickshell.execDetached(["omarchy-reminder", "show"])
            else Quickshell.execDetached(["omarchy-reminder", "-i"])
          } }
        Row {
          anchors.left: parent.left; anchors.leftMargin: 10; anchors.verticalCenter: parent.verticalCenter; spacing: 10
          Text { text: "\uf8ac"; font.pixelSize: 16; font.family: "JetBrainsMono Nerd Font"; color: root.reminderCount > 0 ? root.accentColor : Qt.rgba(1,1,1,0.45); width: 24; horizontalAlignment: Text.AlignHCenter }
          Text { text: "Reminders"; font.pixelSize: 12; font.weight: root.reminderCount > 0 ? Font.DemiBold : Font.Normal; color: root.reminderCount > 0 ? "#ffffff" : Qt.rgba(1,1,1,0.6) }
          Text { text: root.reminderCount > 0 ? String(root.reminderCount) : ""; visible: root.reminderCount > 0; font.pixelSize: 10; font.weight: Font.Bold; color: root.accentColor }
        }
        Rectangle {
          anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
          width: 36; height: 20; radius: 10
          color: root.reminderCount > 0 ? root.accentColor : Qt.rgba(1,1,1,0.15)
          Behavior on color { ColorAnimation { duration: 150 } }
          Rectangle { width: 16; height: 16; radius: 8; anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: root.reminderCount > 0 ? 18 : 2; color: "#ffffff"
            Behavior on anchors.leftMargin { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } } }
        }
      }

      // Screen Recording
      Item {
        width: parent.width; height: 34
        Rectangle {
          anchors.fill: parent; radius: 6
          color: recMa.containsMouse ? Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.15) : "transparent"
          Behavior on color { ColorAnimation { duration: 120 } }
        }
        MouseArea { id: recMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
          onClicked: {
            var cmd = root.recordingActive
              ? "omarchy-capture-screenrecording --stop-recording"
              : "omarchy-menu toggle trigger.capture.screenrecord"
            Quickshell.execDetached(["bash", "-c", cmd])
          } }
        Row {
          anchors.left: parent.left; anchors.leftMargin: 10; anchors.verticalCenter: parent.verticalCenter; spacing: 10
          Text { text: "\ufec2"; font.pixelSize: 16; font.family: "JetBrainsMono Nerd Font"; color: root.recordingActive ? root.accentColor : Qt.rgba(1,1,1,0.45); width: 24; horizontalAlignment: Text.AlignHCenter }
          Text { text: "Screen Recording"; font.pixelSize: 12; font.weight: root.recordingActive ? Font.DemiBold : Font.Normal; color: root.recordingActive ? "#ffffff" : Qt.rgba(1,1,1,0.6) }
        }
        Rectangle {
          anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
          width: 36; height: 20; radius: 10
          color: root.recordingActive ? root.accentColor : Qt.rgba(1,1,1,0.15)
          Behavior on color { ColorAnimation { duration: 150 } }
          Rectangle { width: 16; height: 16; radius: 8; anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: root.recordingActive ? 18 : 2; color: "#ffffff"
            Behavior on anchors.leftMargin { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } } }
        }
      }

      // Dictation
      Item {
        width: parent.width; height: 34
        Rectangle {
          anchors.fill: parent; radius: 6
          color: dictMa.containsMouse ? Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.15) : "transparent"
          Behavior on color { ColorAnimation { duration: 120 } }
        }
        MouseArea { id: dictMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
          onClicked: {
            Quickshell.execDetached(["bash", "-c", "omarchy-launch-floating-terminal-with-presentation 'voxtype configure'"])
          } }
        Row {
          anchors.left: parent.left; anchors.leftMargin: 10; anchors.verticalCenter: parent.verticalCenter; spacing: 10
          Text { text: "\uf36c"; font.pixelSize: 16; font.family: "JetBrainsMono Nerd Font"; color: root.dictationState !== "idle" ? root.accentColor : Qt.rgba(1,1,1,0.45); width: 24; horizontalAlignment: Text.AlignHCenter }
          Text { text: "Dictation"; font.pixelSize: 12; font.weight: root.dictationState !== "idle" ? Font.DemiBold : Font.Normal; color: root.dictationState !== "idle" ? "#ffffff" : Qt.rgba(1,1,1,0.6) }
        }
        Rectangle {
          anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
          width: 36; height: 20; radius: 10
          color: root.dictationState !== "idle" ? root.accentColor : Qt.rgba(1,1,1,0.15)
          Behavior on color { ColorAnimation { duration: 150 } }
          Rectangle { width: 16; height: 16; radius: 8; anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: root.dictationState !== "idle" ? 18 : 2; color: "#ffffff"
            Behavior on anchors.leftMargin { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } } }
        }
      }

      // --- SYSTEM SECTION ---
      Rectangle { width: parent.width; height: 1; color: root.accentColor; opacity: 0.3; anchors.left: parent.left; anchors.right: parent.right }
      Text {
        text: "System"
        font.pixelSize: 12
        font.weight: Font.Bold
        color: root.accentColor
        anchors.horizontalCenter: parent.horizontalCenter
      }

      // OmaGPU — summons GPU telemetry panel
      Item {
        width: parent.width; height: 34
        Rectangle {
          anchors.fill: parent; radius: 6
          color: gpuMa.containsMouse ? Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.15) : "transparent"
          Behavior on color { ColorAnimation { duration: 120 } }
        }
        MouseArea { id: gpuMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
          onClicked: {
            Quickshell.execDetached(["omarchy-shell", "shell", "toggle", "ucmz851.omagpu"])
          }
        }
        Row {
          anchors.left: parent.left; anchors.leftMargin: 10; anchors.verticalCenter: parent.verticalCenter; spacing: 10
          Text { text: "\uf26c"; font.pixelSize: 16; font.family: "JetBrainsMono Nerd Font"; color: "#44ddff"; width: 24; horizontalAlignment: Text.AlignHCenter }
          Text { text: "GPU Monitor"; font.pixelSize: 12; font.weight: Font.DemiBold; color: "#ffffff" }
        }
        Text {
          anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
          text: "\uf054"; font.pixelSize: 10; font.family: "JetBrainsMono Nerd Font"; color: Qt.rgba(1,1,1,0.3)
        }
      }

      // Workload — summons neon dashboard
      Item {
        width: parent.width; height: 34
        Rectangle {
          anchors.fill: parent; radius: 6
          color: wlMa.containsMouse ? Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.15) : "transparent"
          Behavior on color { ColorAnimation { duration: 120 } }
        }
        MouseArea { id: wlMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
          onClicked: {
            Quickshell.execDetached(["omarchy-shell", "shell", "toggle", "techywilbur.workload"])
          }
        }
        Row {
          anchors.left: parent.left; anchors.leftMargin: 10; anchors.verticalCenter: parent.verticalCenter; spacing: 10
          Text { text: "\uf080"; font.pixelSize: 16; font.family: "JetBrainsMono Nerd Font"; color: "#ff66cc"; width: 24; horizontalAlignment: Text.AlignHCenter }
          Text { text: "Workload"; font.pixelSize: 12; font.weight: Font.DemiBold; color: "#ffffff" }
        }
        Text {
          anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
          text: "\uf054"; font.pixelSize: 10; font.family: "JetBrainsMono Nerd Font"; color: Qt.rgba(1,1,1,0.3)
        }
      }

      // --- SECURITY SECTION ---
      Rectangle { width: parent.width; height: 1; color: root.accentColor; opacity: 0.3; anchors.left: parent.left; anchors.right: parent.right }
      Text {
        text: "Security"
        font.pixelSize: 12
        font.weight: Font.Bold
        color: root.accentColor
        anchors.horizontalCenter: parent.horizontalCenter
      }

      // Network Scanner — summons nosignal.network-scan panel
      Item {
        width: parent.width; height: 34
        Rectangle {
          anchors.fill: parent; radius: 6
          color: nsMa.containsMouse ? Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.15) : "transparent"
          Behavior on color { ColorAnimation { duration: 120 } }
        }
        MouseArea { id: nsMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
          onClicked: {
            Quickshell.execDetached(["omarchy-shell", "shell", "toggle", "nosignal.network-scan"])
          }
        }
        Row {
          anchors.left: parent.left; anchors.leftMargin: 10; anchors.verticalCenter: parent.verticalCenter; spacing: 10
          Text { text: "\uf6ff"; font.pixelSize: 16; font.family: "JetBrainsMono Nerd Font"; color: "#44ddff"; width: 24; horizontalAlignment: Text.AlignHCenter }
          Text { text: "Network Scanner"; font.pixelSize: 12; font.weight: Font.DemiBold; color: "#ffffff" }
        }
        Text {
          anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
          text: "\uf054"; font.pixelSize: 10; font.family: "JetBrainsMono Nerd Font"; color: Qt.rgba(1,1,1,0.3)
        }
      }

      // Firewall — summons srozen.ufw panel
      Item {
        width: parent.width; height: 34
        Rectangle {
          anchors.fill: parent; radius: 6
          color: fwMa.containsMouse ? Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.15) : "transparent"
          Behavior on color { ColorAnimation { duration: 120 } }
        }
        MouseArea { id: fwMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
          onClicked: {
            Quickshell.execDetached(["omarchy-shell", "srozen.ufw", "open"])
          }
        }
        Row {
          anchors.left: parent.left; anchors.leftMargin: 10; anchors.verticalCenter: parent.verticalCenter; spacing: 10
          Text { text: "\uf132"; font.pixelSize: 16; font.family: "JetBrainsMono Nerd Font"; color: root.ufwActive ? "#00ff66" : "#ff5555"; width: 24; horizontalAlignment: Text.AlignHCenter }
          Text { text: "Firewall"; font.pixelSize: 12; font.weight: Font.DemiBold; color: root.ufwActive ? "#ffffff" : "#ff5555" }
          Text { text: root.ufwActive ? "UFW Active" : "UFW Down"; font.pixelSize: 10; color: Qt.rgba(1,1,1,0.4) }
        }
        Text {
          anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
          text: "\uf054"; font.pixelSize: 10; font.family: "JetBrainsMono Nerd Font"; color: Qt.rgba(1,1,1,0.3)
        }
      }

      // SIEM Status
      Item {
        width: parent.width; height: 28
        Row {
          anchors.left: parent.left; anchors.leftMargin: 10; anchors.verticalCenter: parent.verticalCenter; spacing: 10
          Text { text: "\uf21e"; font.pixelSize: 14; font.family: "JetBrainsMono Nerd Font"; color: root.elasticActive ? "#00ff66" : "#ff5555"; width: 24; horizontalAlignment: Text.AlignHCenter }
          Text { text: "Elastic SIEM"; font.pixelSize: 11; color: root.elasticActive ? Qt.rgba(1,1,1,0.7) : "#ff5555" }
          Text { text: root.elasticActive ? "Running" : "Down"; font.pixelSize: 10; color: root.elasticActive ? "#00ff66" : "#ff5555" }
        }
      }

      // Recent UFW Blocks
      Column {
        width: parent.width
        spacing: 2
        Text {
          text: "Recent Blocks (" + root.ufwBlocks.length + ")"
          font.pixelSize: 10; font.weight: Font.Bold; color: Qt.rgba(1,1,1,0.4)
          anchors.left: parent.left; anchors.leftMargin: 10
        }
        Repeater {
          model: root.ufwBlocks.length > 0 ? Math.min(root.ufwBlocks.length, 5) : 0
          delegate: Row {
            width: parent ? parent.width : 200
            anchors.leftMargin: 10
            spacing: 6
            Text { text: root.ufwBlocks[index].time || ""; font.pixelSize: 9; font.family: "JetBrainsMono Nerd Font"; color: Qt.rgba(1,1,1,0.3); width: 50 }
            Text { text: root.ufwBlocks[index].src || ""; font.pixelSize: 9; font.family: "JetBrainsMono Nerd Font"; color: "#ff9944"; width: 80; elide: Text.ElideRight }
            Text { text: "→ " + (root.ufwBlocks[index].proto || "") + ":" + (root.ufwBlocks[index].dpt || ""); font.pixelSize: 9; font.family: "JetBrainsMono Nerd Font"; color: Qt.rgba(1,1,1,0.5) }
            Text { text: "(" + (root.ufwBlocks[index].count || 0) + "x)"; font.pixelSize: 9; font.family: "JetBrainsMono Nerd Font"; color: Qt.rgba(1,1,1,0.35) }
          }
        }
        Text {
          visible: root.ufwBlocks.length === 0
          text: "No recent blocks"
          font.pixelSize: 9; font.italic: true; color: Qt.rgba(1,1,1,0.25)
          anchors.left: parent.left; anchors.leftMargin: 10
        }
      }

      // --- MEDIA SECTION ---
      Rectangle { width: parent.width; height: 1; color: root.accentColor; opacity: 0.3; anchors.left: parent.left; anchors.right: parent.right }
      Text {
        text: "Media"
        font.pixelSize: 12
        font.weight: Font.Bold
        color: root.accentColor
        anchors.horizontalCenter: parent.horizontalCenter
      }

      // Radio Atlas — summons globe overlay
      Item {
        width: parent.width; height: 34
        Rectangle {
          anchors.fill: parent; radius: 6
          color: raMa.containsMouse ? Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.15) : "transparent"
          Behavior on color { ColorAnimation { duration: 120 } }
        }
        MouseArea { id: raMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
          onClicked: {
            Quickshell.execDetached(["omarchy-shell", "shell", "toggle", "akshar.radio-atlas"])
          }
        }
        Row {
          anchors.left: parent.left; anchors.leftMargin: 10; anchors.verticalCenter: parent.verticalCenter; spacing: 10
          Text { text: "\uf0ac"; font.pixelSize: 16; font.family: "JetBrainsMono Nerd Font"; color: "#66bbff"; width: 24; horizontalAlignment: Text.AlignHCenter }
          Text { text: "Radio Atlas"; font.pixelSize: 12; font.weight: Font.DemiBold; color: "#ffffff" }
        }
        Text {
          anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
          text: "\uf054"; font.pixelSize: 10; font.family: "JetBrainsMono Nerd Font"; color: Qt.rgba(1,1,1,0.3)
        }
      }

      // Wallpaper Manager — summons wallpaper panel
      Item {
        width: parent.width; height: 34
        Rectangle {
          anchors.fill: parent; radius: 6
          color: wmMa.containsMouse ? Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.15) : "transparent"
          Behavior on color { ColorAnimation { duration: 120 } }
        }
        MouseArea { id: wmMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
          onClicked: {
            Quickshell.execDetached(["omarchy-shell", "shell", "toggle", "io.github.guiestrela.wallpaperomarchymanager"])
          }
        }
        Row {
          anchors.left: parent.left; anchors.leftMargin: 10; anchors.verticalCenter: parent.verticalCenter; spacing: 10
          Text { text: "\uf03e"; font.pixelSize: 16; font.family: "JetBrainsMono Nerd Font"; color: "#cc77ff"; width: 24; horizontalAlignment: Text.AlignHCenter }
          Text { text: "Wallpapers"; font.pixelSize: 12; font.weight: Font.DemiBold; color: "#ffffff" }
        }
        Text {
          anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
          text: "\uf054"; font.pixelSize: 10; font.family: "JetBrainsMono Nerd Font"; color: Qt.rgba(1,1,1,0.3)
        }
      }

      // Omalava — live lava lamp toggle + expandable settings
      Column {
        width: parent.width
        spacing: 0

        Item {
          width: parent.width; height: 34
          Rectangle {
            anchors.fill: parent; radius: 6
            color: lavaMa.containsMouse ? Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.15) : "transparent"
            Behavior on color { ColorAnimation { duration: 120 } }
          }
          MouseArea { id: lavaMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            onClicked: {
              Quickshell.execDetached(["omarchy-shell", "omalava", "toggle"])
              Qt.callLater(function(){ omalavaProc.running = true })
            }
          }
          Row {
            anchors.left: parent.left; anchors.leftMargin: 10; anchors.verticalCenter: parent.verticalCenter; spacing: 10
            Text { text: "󰟕"; font.pixelSize: 16; font.family: "JetBrainsMono Nerd Font"; color: root.omalavaOn ? (root.omalavaPaused ? "#e5c07b" : "#ff6644") : Qt.rgba(1,1,1,0.45); width: 24; horizontalAlignment: Text.AlignHCenter }
            Text { text: "Lava Lamp"; font.pixelSize: 12; font.weight: root.omalavaOn ? Font.DemiBold : Font.Normal; color: root.omalavaOn ? "#ffffff" : Qt.rgba(1,1,1,0.6) }
            Text { text: root.omalavaOn ? (root.omalavaPaused ? "Paused" : "Live") : "Off"; font.pixelSize: 10; color: Qt.rgba(1,1,1,0.4) }
          }
          Row {
            anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter; spacing: 8
            Rectangle {
              width: 36; height: 20; radius: 10
              color: root.omalavaOn ? root.accentColor : Qt.rgba(1,1,1,0.15)
              Behavior on color { ColorAnimation { duration: 150 } }
              Rectangle { width: 16; height: 16; radius: 8; anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: root.omalavaOn ? 18 : 2; color: "#ffffff"
                Behavior on anchors.leftMargin { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } } }
            }
            Text {
              text: root.lavaExpanded ? "\uf078" : "\uf054"
              font.pixelSize: 10; font.family: "JetBrainsMono Nerd Font"; color: Qt.rgba(1,1,1,0.4)
              MouseArea {
                anchors.fill: parent; anchors.margins: -6
                cursorShape: Qt.PointingHandCursor
                onClicked: root.lavaExpanded = !root.lavaExpanded
              }
            }
          }
        }

        // Expandable settings sub-panel
        Column {
          visible: root.lavaExpanded
          width: parent.width
          spacing: 8
          anchors.left: parent.left; anchors.leftMargin: 10; anchors.right: parent.right; anchors.rightMargin: 10

          // Palette chips
          Text { text: "Palette"; font.pixelSize: 10; font.weight: Font.Bold; color: Qt.rgba(1,1,1,0.5) }
          Flow {
            width: parent.width; spacing: 6
            Repeater {
              model: [
                { name: "theme", color: "#ff9944" },
                { name: "classic", color: "#cc4422" },
                { name: "ocean", color: "#2288cc" },
                { name: "acid", color: "#66ff33" },
                { name: "sunset", color: "#cc6644" },
                { name: "ember", color: "#ff3311" },
                { name: "ice", color: "#88ccff" }
              ]
              delegate: Rectangle {
                width: 28; height: 28; radius: 14
                color: modelData.color
                border.width: root.omalavaPalette === modelData.name ? 2 : 0
                border.color: "#ffffff"
                MouseArea {
                  anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                  onClicked: root.lavaSet("setPalette", modelData.name)
                }
              }
            }
          }

          // Speed slider
          Row {
            width: parent.width; spacing: 8
            Text { text: "Speed"; font.pixelSize: 10; color: Qt.rgba(1,1,1,0.5); width: 40 }
            Slider {
              id: speedSlider
              width: parent.width - 80; height: 20
              from: 0.25; to: 3.0; stepSize: 0.25
              value: root.omalavaSpeed
              onMoved: root.lavaSet("setSpeed", value.toFixed(2))
              background: Rectangle { width: parent.width; height: 4; radius: 2; color: Qt.rgba(1,1,1,0.15); anchors.verticalCenter: parent.verticalCenter
                Rectangle { width: speedSlider.visualPosition * parent.width; height: 4; radius: 2; color: root.accentColor } }
              handle: Rectangle { x: speedSlider.visualPosition * (speedSlider.availableWidth); y: (speedSlider.height - height) / 2; width: 14; height: 14; radius: 7; color: "#ffffff" }
            }
            Text { text: root.omalavaSpeed.toFixed(1) + "×"; font.pixelSize: 10; color: Qt.rgba(1,1,1,0.6); width: 30 }
          }

          // Blobs slider
          Row {
            width: parent.width; spacing: 8
            Text { text: "Blobs"; font.pixelSize: 10; color: Qt.rgba(1,1,1,0.5); width: 40 }
            Slider {
              id: blobsSlider
              width: parent.width - 80; height: 20
              from: 3; to: 12; stepSize: 1
              value: root.omalavaBlobs
              onMoved: root.lavaSet("setBlobs", Math.round(value))
              background: Rectangle { width: parent.width; height: 4; radius: 2; color: Qt.rgba(1,1,1,0.15); anchors.verticalCenter: parent.verticalCenter
                Rectangle { width: blobsSlider.visualPosition * parent.width; height: 4; radius: 2; color: root.accentColor } }
              handle: Rectangle { x: blobsSlider.visualPosition * (blobsSlider.availableWidth); y: (blobsSlider.height - height) / 2; width: 14; height: 14; radius: 7; color: "#ffffff" }
            }
            Text { text: String(root.omalavaBlobs); font.pixelSize: 10; color: Qt.rgba(1,1,1,0.6); width: 30 }
          }

          // Size slider
          Row {
            width: parent.width; spacing: 8
            Text { text: "Size"; font.pixelSize: 10; color: Qt.rgba(1,1,1,0.5); width: 40 }
            Slider {
              id: sizeSlider
              width: parent.width - 80; height: 20
              from: 0.5; to: 1.6; stepSize: 0.1
              value: root.omalavaSize
              onMoved: root.lavaSet("setSize", value.toFixed(1))
              background: Rectangle { width: parent.width; height: 4; radius: 2; color: Qt.rgba(1,1,1,0.15); anchors.verticalCenter: parent.verticalCenter
                Rectangle { width: sizeSlider.visualPosition * parent.width; height: 4; radius: 2; color: root.accentColor } }
              handle: Rectangle { x: sizeSlider.visualPosition * (sizeSlider.availableWidth); y: (sizeSlider.height - height) / 2; width: 14; height: 14; radius: 7; color: "#ffffff" }
            }
            Text { text: root.omalavaSize.toFixed(1); font.pixelSize: 10; color: Qt.rgba(1,1,1,0.6); width: 30 }
          }

          // Quality dropdown row
          Row {
            width: parent.width; spacing: 8
            Text { text: "Quality"; font.pixelSize: 10; color: Qt.rgba(1,1,1,0.5); width: 40 }
            Repeater {
              model: ["low", "medium", "high"]
              delegate: Rectangle {
                width: 50; height: 22; radius: 4
                color: root.omalavaQuality === modelData ? root.accentColor : Qt.rgba(1,1,1,0.1)
                Text {
                  anchors.centerIn: parent
                  text: modelData.charAt(0).toUpperCase() + modelData.slice(1)
                  font.pixelSize: 9; color: root.omalavaQuality === modelData ? "#000000" : Qt.rgba(1,1,1,0.6)
                }
                MouseArea {
                  anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                  onClicked: root.lavaSet("setQuality", modelData)
                }
              }
            }
          }

          // Fullscreen pause toggle
          Item {
            width: parent.width; height: 24
            Text {
              anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
              text: "Pause on fullscreen"; font.pixelSize: 10; color: Qt.rgba(1,1,1,0.5)
            }
            Rectangle {
              anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
              width: 30; height: 16; radius: 8
              color: root.omalavaFsPause ? root.accentColor : Qt.rgba(1,1,1,0.15)
              Behavior on color { ColorAnimation { duration: 150 } }
              Rectangle { width: 12; height: 12; radius: 6; anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: root.omalavaFsPause ? 16 : 2; color: "#ffffff"
                Behavior on anchors.leftMargin { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } } }
              MouseArea {
                anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor
                onClicked: root.lavaSet("setPauseOnFullscreen", root.omalavaFsPause ? "false" : "true")
              }
            }
          }
        }
      }
    }
    }
  }
}
