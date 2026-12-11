import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Ui
import qs.Commons
import qs.Commons as Commons
import "Model.js" as Model

// WireGuard connections from NetworkManager, in the style of the Wi-Fi panel:
// a bar icon that lights up while any tunnel is up, and a keyboard-driven
// panel listing every WireGuard profile. Click (or Enter) on a row toggles it.
Panel {
  id: root
  moduleName: "jtervone.wireguard-nm"
  ipcTarget: "jtervone.wireguard-nm"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  property var connections: []
  property int selectedIndex: -1
  property bool cursorActive: false

  // In-flight action, one at a time.
  property string actionUuid: ""
  property string actionKind: ""  // "up" | "down"
  property string failureUuid: ""
  property string failureReason: ""
  readonly property bool busy: actionKind !== ""

  readonly property var activeConnections: connections.filter(function(c) { return c.active })
  readonly property bool anyActive: activeConnections.length > 0
  readonly property string activeNames: activeConnections.map(function(c) { return c.name }).join(", ")

  readonly property color hoverFill: bar ? Style.hoverFillFor(bar.foreground, Commons.Color.accent) : "transparent"
  readonly property color selectedFill: bar ? Style.selectedFillFor(bar.foreground, Commons.Color.accent) : "transparent"

  readonly property string iconOn: "󰖂"   // md-vpn
  readonly property string iconOff: "󰦞"  // md-shield_off

  onOpenedChanged: {
    if (opened) {
      refresh()
      cursorActive = false
      selectedIndex = connections.length > 0 ? 0 : -1
    }
  }

  // ---------- data ----------

  property bool refreshAgain: false
  function refresh() {
    if (listProc.running) { refreshAgain = true; return }
    listProc.running = true
  }

  Process {
    id: listProc
    command: ["nmcli", "-t", "-f", "UUID,TYPE,ACTIVE,STATE,NAME", "connection", "show"]
    stdout: StdioCollector { id: listOut; waitForEnd: true }
    onExited: function(exitCode) {
      if (exitCode === 0) {
        var keep = root.selectedIndex >= 0 && root.selectedIndex < root.connections.length
          ? root.connections[root.selectedIndex].uuid : ""
        root.connections = Model.parseConnections(listOut.text)
        var idx = keep !== "" ? Model.indexOfUuid(root.connections, keep) : -1
        root.selectedIndex = idx >= 0 ? idx : (root.connections.length > 0 ? Math.min(Math.max(root.selectedIndex, 0), root.connections.length - 1) : -1)
      }
      if (root.refreshAgain) { root.refreshAgain = false; root.refresh() }
    }
  }

  // NetworkManager pushes a line for every state change. Only one widget (of
  // one per monitor) runs `nmcli monitor`; Model.js tells the others. Every
  // widget coalesces the burst of lines into one refresh.
  property bool monitorOwner: false
  property int monitorFailures: 0
  function becomeMonitorOwner() { monitorOwner = true; monitorProc.running = true }
  function scheduleRefresh() { debounce.restart() }

  Process {
    id: monitorProc
    command: ["nmcli", "monitor"]
    stdout: SplitParser {
      onRead: function(_line) {
        root.monitorFailures = 0
        Model.notifyChanged()
      }
    }
    onExited: {
      if (!root.monitorOwner) return
      root.monitorFailures++
      if (root.monitorFailures > Model.MAX_MONITOR_FAILURES) {
        console.warn("jtervone.wireguard-nm: nmcli monitor keeps exiting; giving up until the plugin reloads")
        return
      }
      monitorRestart.interval = Model.monitorRestartDelay(root.monitorFailures)
      monitorRestart.start()
    }
  }
  Timer { id: monitorRestart; onTriggered: if (root.monitorOwner) monitorProc.running = true }
  Timer { id: debounce; interval: 300; onTriggered: root.refresh() }
  Component.onCompleted: {
    Model.joinMonitor(root)
    refresh()
  }
  Component.onDestruction: {
    monitorOwner = false
    monitorProc.running = false
    Model.leaveMonitor(root)
  }

  function toggleConnection(conn) {
    if (!conn || busy) return
    failureUuid = ""
    failureReason = ""
    actionUuid = conn.uuid
    actionKind = conn.active || conn.activating ? "down" : "up"
    // argv array: the uuid is validated in Model.js and never goes through a shell.
    actionProc.command = ["nmcli", "--wait", "30", "connection", actionKind, "uuid", conn.uuid]
    actionProc.running = true
  }

  function toggleSelected() {
    if (selectedIndex >= 0 && selectedIndex < connections.length) toggleConnection(connections[selectedIndex])
  }

  Process {
    id: actionProc
    stderr: StdioCollector { id: actionErr; waitForEnd: true }
    onExited: function(exitCode) {
      if (exitCode !== 0) {
        root.failureUuid = root.actionUuid
        root.failureReason = Model.errorReason(actionErr.text) || strings.t("failed")
        failureClear.restart()
      }
      root.actionUuid = ""
      root.actionKind = ""
      root.refresh()
    }
  }
  Timer {
    id: failureClear
    interval: 8000
    onTriggered: { root.failureUuid = ""; root.failureReason = "" }
  }

  function selectByDelta(delta) {
    if (connections.length === 0) return
    var next = selectedIndex < 0 ? 0 : selectedIndex + delta
    selectedIndex = Math.max(0, Math.min(connections.length - 1, next))
  }

  // ---------- bar ----------

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.anyActive ? root.iconOn : root.iconOff
    dimmed: !root.anyActive
    active: root.failureReason !== ""
    tooltipText: root.anyActive ? strings.t("tooltipActive").arg(root.activeNames) : strings.t("tooltip")
    onPressed: function(b) {
      if (root.opened) root.close()
      else root.open()
    }
  }

  // ---------- panel ----------

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(340))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)

    content: PanelKeyCatcher {
      id: keyCatcher
      implicitHeight: column.implicitHeight
      anchors.fill: parent

      onMoveRequested: function(dx, dy) {
        if (!root.cursorActive) {
          root.cursorActive = true
          if (root.selectedIndex < 0 && root.connections.length > 0) root.selectedIndex = 0
          return
        }
        if (dy !== 0) root.selectByDelta(dy)
      }
      onActivateRequested: if (root.cursorActive) root.toggleSelected()
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onTextKey: function(t) { if (t === "r" || t === "R") root.refresh() }

      Column {
        id: column
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        spacing: Style.space(12)

        PanelHero {
          id: hero
          width: parent.width
          title: root.anyActive ? root.activeNames : strings.t("title")
          // PanelHero upper-cases meta itself.
          meta: root.anyActive
            ? (root.activeConnections.length > 1
                ? strings.tn("activeCount", root.activeConnections.length).arg(Commons.I18n.formatNumber(root.activeConnections.length))
                : strings.t("connected"))
            : strings.t("notConnected")
          foreground: root.bar.foreground
          fontFamily: root.bar.fontFamily
          iconOpacity: root.anyActive ? 1.0 : 0.5
          iconComponent: Component {
            Text {
              textFormat: Text.PlainText
              text: root.anyActive ? root.iconOn : root.iconOff
              color: root.bar.foreground
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.display
            }
          }
          trailingControl: Component {
            PanelActionButton {
              iconText: "󰑐"  // md-refresh
              tooltipText: strings.t("refresh")
              foreground: root.bar.foreground
              fontFamily: root.bar.fontFamily
              onClicked: root.refresh()
            }
          }
        }

        PanelSeparator { foreground: root.bar.foreground }

        PanelSectionHeader {
          text: strings.t("connections")
          foreground: root.bar.foreground
          fontFamily: root.bar.fontFamily
        }

        Column {
          visible: root.connections.length === 0
          width: parent.width
          spacing: Style.space(4)
          Text {
            textFormat: Text.PlainText
            width: parent.width
            text: strings.t("empty")
            color: root.bar.foreground
            font.family: root.bar.fontFamily
            font.pixelSize: Style.font.body
          }
          Text {
            textFormat: Text.PlainText
            width: parent.width
            wrapMode: Text.Wrap
            text: strings.t("emptyHint")
            color: Qt.darker(root.bar.foreground, 1.5)
            font.family: root.bar.fontFamily
            font.pixelSize: Style.font.caption
          }
        }

        ListView {
          id: connList
          visible: root.connections.length > 0
          width: parent.width
          height: Math.min(contentHeight, Style.space(300))
          spacing: Style.space(4)
          clip: true
          boundsBehavior: Flickable.StopAtBounds
          interactive: contentHeight > height
          ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

          model: root.connections
          currentIndex: root.selectedIndex
          onCurrentIndexChanged: if (currentIndex >= 0) positionViewAtIndex(currentIndex, ListView.Contain)

          delegate: Item {
            required property var modelData
            required property int index
            width: ListView.view.width
            height: row.implicitHeight

            WgRow {
              id: row
              width: parent.width
              conn: modelData
              index: parent.index
            }
          }
        }
      }
    }
  }

  // One WireGuard profile. Row click toggles it; the switch mirrors the state.
  component WgRow: CursorSurface {
    id: row
    required property var conn
    required property int index

    readonly property bool isBusy: root.busy && conn && root.actionUuid === conn.uuid
    readonly property bool isFailed: root.failureReason !== "" && conn && root.failureUuid === conn.uuid
    readonly property bool isUp: conn && (conn.active || conn.activating)

    readonly property string statusText: {
      if (!conn) return ""
      if (isBusy) return root.actionKind === "up" ? strings.t("connecting") : strings.t("disconnecting")
      if (isFailed) return root.failureReason
      if (conn.activating) return strings.t("connecting")
      if (conn.active) return strings.t("connected")
      return ""
    }
    readonly property color statusColor: isFailed ? root.bar.urgent
      : (isUp || isBusy ? root.bar.foreground : Qt.darker(root.bar.foreground, 1.5))

    hasCursor: root.cursorActive && root.selectedIndex === index
    current: conn && conn.active
    foreground: root.bar.foreground
    fill: root.hoverFill
    currentFill: root.selectedFill
    implicitHeight: body.implicitHeight

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: root.busy ? Qt.ArrowCursor : Qt.PointingHandCursor
      enabled: !root.busy
      onContainsMouseChanged: if (containsMouse) { root.cursorActive = true; root.selectedIndex = row.index }
      onClicked: {
        root.cursorActive = true
        root.selectedIndex = row.index
        root.toggleConnection(row.conn)
      }
    }

    Item {
      id: body
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.leftMargin: Style.space(10)
      anchors.rightMargin: Style.space(10)
      implicitHeight: Math.max(icon.implicitHeight, info.implicitHeight, toggle.implicitHeight) + Style.spacing.rowPaddingX

      Text {
        id: icon
        textFormat: Text.PlainText
        text: row.isUp ? root.iconOn : root.iconOff
        color: row.statusColor
        font.family: root.bar.fontFamily
        font.pixelSize: Style.font.title
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
      }

      ToggleSwitch {
        id: toggle
        interactive: false
        checked: row.isBusy ? root.actionKind === "up" : row.isUp
        busy: row.isBusy
        foreground: root.bar.foreground
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
      }

      Column {
        id: info
        spacing: Style.space(1)
        anchors.left: icon.right
        anchors.leftMargin: Style.space(10)
        anchors.right: toggle.left
        anchors.rightMargin: Style.space(8)
        anchors.verticalCenter: parent.verticalCenter

        Text {
          textFormat: Text.PlainText
          text: row.conn ? row.conn.name : ""
          color: root.bar.foreground
          font.family: root.bar.fontFamily
          font.pixelSize: Style.font.body
          elide: Text.ElideRight
          width: parent.width
        }
        Text {
          textFormat: Text.PlainText
          text: row.statusText
          visible: text !== ""
          height: visible ? implicitHeight : 0
          color: row.statusColor
          font.family: root.bar.fontFamily
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
          width: parent.width
        }
      }
    }
  }
}
