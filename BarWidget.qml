import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui
import "Mbta.js" as Mbta
import "MbtaApi.js" as MbtaApi

// MBTA bar widget: a transit icon plus the next departure across every
// configured stop, refreshed live from api-v3.mbta.com. Clicking opens the
// departure-board panel, which also hosts the station picker.
BarWidget {
  id: root
  moduleName: "io.github.cgaray.omarchy-mbta"

  // ---- Panel-facing surface. The panel reads each concern from the module
  // that owns it; new panel needs belong there, not as members here.
  readonly property var mbtaSettings: settingsAdapter
  readonly property var arrivals: arrivalFeed
  readonly property var line: routeExplorer
  readonly property var finder: stationFinder

  readonly property string fetchHelper: String(Qt.resolvedUrl("bin/mbta-fetch")).replace(/^file:\/\//, "")
  readonly property var api: MbtaApi.create(Mbta)
  // Omarchy versions without this flag leave it undefined: never pause there.
  readonly property bool sessionLocked: !!root.bar && root.bar.sessionLocked === true

  RequestCoordinator {
    id: requests
    helper: root.fetchHelper
  }

  StationFinder {
    id: stationFinder
    requests: requests
    api: root.api
    sharingAllowed: settingsAdapter.shareLocation
  }

  // MbtaSettings owns all interpretation and mutations; this adapter only
  // echoes and persists a complete entry.
  QtObject {
    id: settingsOwnerAdapter

    function applySettingsEntry(entry) {
      root.settings = entry
      if (root.bar && root.bar.shell && typeof root.bar.shell.updateEntryInline === "function")
        root.bar.shell.updateEntryInline(root.moduleName, entry)
    }
  }

  MbtaSettings {
    id: settingsAdapter
    ownerAdapter: settingsOwnerAdapter
    source: root.settings || ({})
  }

  ArrivalFeed {
    id: arrivalFeed
    requests: requests
    api: root.api
    configuredStopIds: settingsAdapter.configuredStopIds
    refreshSec: settingsAdapter.refreshSec
    perGroupCap: settingsAdapter.perGroupCap
    scheduleFallback: settingsAdapter.scheduleFallback
    pinnedLineKey: settingsAdapter.pinnedLineKey
    paused: root.sessionLocked
  }

  RouteExplorer {
    id: routeExplorer
    requests: requests
    api: root.api
    board: arrivalFeed.board
    boardAlerts: arrivalFeed.alerts
    activityMode: panelLoader.item ? panelLoader.item.activity.mode : "hidden"
    paused: root.sessionLocked
  }

  // ---- Panel lifecycle plumbing (shape contract for summon/hide routing).
  readonly property bool opened: panelLoader.item ? panelLoader.item.opened === true : false
  property string pendingPanelAction: ""

  function open() {
    if (panelLoader.item && panelLoader.item.open) {
      panelLoader.item.open()
      return
    }
    root.pendingPanelAction = "open"
    panelLoader.active = true
  }

  function close() {
    root.pendingPanelAction = ""
    if (panelLoader.item && panelLoader.item.close) panelLoader.item.close()
  }

  function toggle() {
    if (panelLoader.item && panelLoader.item.toggle) {
      panelLoader.item.toggle()
      return
    }
    root.pendingPanelAction = "open"
    panelLoader.active = true
  }

  readonly property bool popoutSwitchClosing: panelLoader.item ? panelLoader.item.popoutSwitchClosing === true : false

  function closeForPopoutSwitch() {
    if (panelLoader.item) panelLoader.item.closeForPopoutSwitch()
  }

  function injectPanel() {
    var target = panelLoader.item
    if (!target) return
    if ("bar" in target) target.bar = root.bar
    if ("settings" in target) target.settings = root.settings
    if ("anchorItem" in target) target.anchorItem = button
    if ("hostWidget" in target) target.hostWidget = root
  }

  function completePanelLoad() {
    root.injectPanel()
    var action = root.pendingPanelAction
    root.pendingPanelAction = ""
    if (action === "open" && panelLoader.item && panelLoader.item.open)
      panelLoader.item.open()
  }

  // WidgetButton's default width only accounts for one icon. Reserve the
  // custom icon-and-countdown row so the next bar module cannot overlap it.
  implicitWidth: contentRow.implicitWidth + Style.space(14)
  implicitHeight: button.implicitHeight

  onBarChanged: injectPanel()
  onSettingsChanged: injectPanel()

  Loader {
    id: panelLoader
    active: false
    source: Qt.resolvedUrl("Panel.qml")
    visible: false
    onLoaded: {
      root.injectPanel()
      Qt.callLater(root.completePanelLoad)
    }
  }

  IpcHandler {
    target: root.moduleName

    function open(): void { root.open() }
    function close(): void { root.close() }
    function show(): void { root.open() }
    function hide(): void { root.close() }
    function toggle(): void { root.toggle() }
    function refresh(): void { arrivalFeed.refreshNow() }

    function status(): string {
      var stops = []
      if (arrivalFeed.board && arrivalFeed.board.stops) {
        for (var i = 0; i < arrivalFeed.board.stops.length; i++) {
          var stop = arrivalFeed.board.stops[i]
          var lines = []
          for (var g = 0; g < stop.groups.length; g++) {
          var group = stop.groups[g]
          // Recompute at call time; stored labels go stale between fetches.
          var labels = group.times.map(function(t) { return Mbta.countdownLabel(t.ms - Date.now()) })
          lines.push(group.badge.label + (group.headsign ? " → " + group.headsign : "") + ": " + labels.join(" "))
          }
          stops.push({ stop: stop.name, id: stop.id, lines: lines })
        }
      }
      return JSON.stringify({
        ok: arrivalFeed.errorText === "",
        next: arrivalFeed.nextLabel,
        loading: arrivalFeed.loading,
        error: arrivalFeed.errorText,
        updated: arrivalFeed.lastUpdated.getTime() > 0 ? arrivalFeed.lastUpdated.toISOString() : null,
        stops: stops,
        alerts: arrivalFeed.alerts.map(function(alert) {
          return { effect: alert.effect, severity: alert.severity, header: alert.header }
        })
      })
    }
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    labelVisible: false
    hasVisualContent: true
    tooltipText: arrivalFeed.hasData
      ? "MBTA — " + (arrivalFeed.nextLabelPinned ? "pinned departure " : "next departure ") + arrivalFeed.nextLabel + ", click for arrivals"
      : "MBTA — no live departures"

    onPressed: function(b) {
      if (b === Qt.LeftButton) root.toggle()
      else if (b === Qt.MiddleButton) arrivalFeed.refreshNow()
      else if (b === Qt.RightButton) arrivalFeed.refreshNow()
    }

    // Vector train asset (assets/train.svg) — crisp at any bar size, same
    // Image-asset pattern the agents plugin uses for provider marks.
    Row {
      id: contentRow
      anchors.centerIn: parent
      spacing: Style.space(7)

      Image {
        source: Qt.resolvedUrl("assets/train.svg")
        sourceSize.width: Math.round(button.height * 0.72)
        sourceSize.height: Math.round(button.height * 0.72)
        fillMode: Image.PreserveAspectFit
        anchors.verticalCenter: parent.verticalCenter
      }

      Text {
        textFormat: Text.PlainText
        visible: !(button.bar && button.bar.vertical) && text !== ""
        anchors.verticalCenter: parent.verticalCenter
        text: arrivalFeed.errorText !== "" ? "!" : (arrivalFeed.hasData ? arrivalFeed.nextLabel : "")
        color: arrivalFeed.errorText !== "" ? button.activeColor : (arrivalFeed.hasData ? button.foreground : Qt.alpha(button.foreground, 0.55))
        font.family: button.fontFamily
        font.pixelSize: button.fontSize
      }
    }
  }
}
