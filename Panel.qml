import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "PanelActivity.js" as PanelActivity

Panel {
  id: root
  moduleName: "io.github.cgaray.omarchy-mbta"
  manageIpc: false

  property var anchorItem: null

  // The bar tracks the widget mounted in its slot — BarWidget.qml — not this
  // nested panel. Everything the bar identifies a panel by has to be that
  // widget: popout coordination and switchPanelFrom both compare against it.
  property var hostWidget: null
  readonly property var barIdentity: hostWidget || root

  // Data feed lives on the always-mounted bar widget; this panel only renders it.
  readonly property var feed: hostWidget || null
  readonly property var board: feed ? feed.arrivals.board : null
  readonly property var placedAlerts: feed ? feed.arrivals.placedAlerts : null
  readonly property real nowMs: feed ? feed.arrivals.nowMs : 0
  readonly property bool loading: feed ? feed.arrivals.loading : false
  readonly property string errorText: feed ? feed.arrivals.errorText : ""
  readonly property bool scheduledMode: board ? !board.realtime : false
  readonly property var configuredStopIds: feed ? feed.mbtaSettings.configuredStopIds : []
  readonly property string activeLineKey: feed ? feed.line.activeLineKey : ""
  readonly property bool lineVisible: feed ? feed.line.lineVisible : false
  readonly property var activity: PanelActivity.derive({
    loaded: true,
    opened: root.opened,
    managing: root.managing,
    lineSelected: root.lineVisible,
    sideBySide: boardLayout.sideBySide
  })

  // Read-only view compatibility over the nonvisual picker state machine.
  readonly property bool managing: panelSession.managing
  readonly property string pickerMode: panelSession.pickerMode
  readonly property string stationQuery: panelSession.stationQuery
  readonly property var stationResults: panelSession.stationResults
  readonly property int resultIndex: panelSession.resultIndex
  readonly property bool askingToShare: !!root.feed && root.feed.finder.consentPending

  // Panel text sits on the themed popup, so it takes the theme's foreground.
  // barForeground follows the wallpaper when the bar is transparent.
  readonly property color textColor: root.bar && root.bar.foreground !== undefined
    ? root.bar.foreground : Commons.Color.popups.text
  readonly property color dimColor: Qt.alpha(root.textColor, 0.62)

  function stationName(id, fallback) {
    var cache = root.feed ? root.feed.finder.stationsCache : null
    if (fallback !== id || !cache) return fallback
    for (var i = 0; i < cache.length; i++) if (cache[i].id === id) return cache[i].name
    return fallback
  }

  // Two sides of one street share a name; the stop number says which is which.
  function chipLabel(id) {
    var stops = root.board ? root.board.stops : []
    var name = id
    for (var i = 0; i < stops.length; i++) if (stops[i].id === id) name = stops[i].name
    for (var s = 0; s < stops.length; s++)
      if (stops[s].id !== id && stops[s].name === name) return name + " · stop " + id
    return root.stationName(id, name)
  }

  PanelSession {
    id: panelSession
    feed: root.feed
    preferences: root.feed ? root.feed.mbtaSettings : null
  }

  Connections {
    target: panelSession
    function onFocusIntent(target) {
      Qt.callLater(function() {
        if (target === "station") stationField.forceActiveFocus()
        else if (target === "address") addressField.forceActiveFocus()
        else keyCatcher.forceActiveFocus()
      })
    }
  }

  function open() {
    root.controller.show()
    if (feed) feed.arrivals.refreshIfStale()
  }

  function close() {
    if (root.managing) panelSession.stopManaging()
    root.controller.hide()
  }

  function toggle() {
    if (root.opened) root.close()
    else root.open()
  }

  function switchPanel(direction) {
    if (root.bar && typeof root.bar.switchPanelFrom === "function")
      return root.bar.switchPanelFrom(root.barIdentity, direction)
    return false
  }

  function updatedLabel() {
    if (!feed || feed.arrivals.lastUpdated.getTime() <= 0) return ""
    return Qt.formatDateTime(feed.arrivals.lastUpdated, "HH:mm")
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    focusTarget: root.askingToShare ? shareConfirm : keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(root.lineVisible && !root.managing ? 820 : 430))
    // The confirmation covers the picker, so leave it room even when that is short.
    contentHeight: panel.fittedContentHeight(root.askingToShare
      ? Math.max(content.implicitHeight, Style.space(300)) : content.implicitHeight)

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onCloseRequested: {
        if (root.managing && root.stationQuery !== "") {
          panelSession.clearStationQuery()
        } else if (root.managing) {
          panelSession.stopManaging()
        } else {
          root.close()
        }
      }
      onTabRequested: function(direction) { root.switchPanel(direction) }
    }

    // Omarchy's own confirmation, shown before the first nearby search sends
    // anything. It opens on "Not now", so a second Enter never means consent.
    ConfirmDialog {
      id: shareConfirm
      anchors.fill: parent
      z: 20
      opened: root.askingToShare
      message: "Allow nearby search to share your location? Addresses go to OpenStreetMap to find their coordinates, and coordinates go to the MBTA. Your last search is saved on this computer, unencrypted."
      cancelText: "Not now"
      confirmText: "Allow"
      onOpenedChanged: {
        selectedIndex = 0
        if (opened) forceActiveFocus()
        else if (root.managing) panelSession.requestPickerFocus()
      }
      Keys.onPressed: function(event) {
        handleKey(event)
        event.accepted = true
      }
      onCanceled: panelSession.declineSharing()
      onConfirmed: panelSession.allowSharing()
    }

    Column {
      id: content
      width: parent.width
      spacing: Style.space(14)

      // ---- Header: brand, freshness, and primary controls.
      Item {
        width: parent.width
        height: Style.space(36)

        Rectangle {
          id: brandMark
          width: Style.space(34)
          height: width
          radius: height / 2
          color: "#DA291C"
          anchors.verticalCenter: parent.verticalCenter

          Text {
            textFormat: Text.PlainText
            anchors.centerIn: parent
            text: "T"
            color: "#FFFFFF"
            font.family: Style.font.family
            font.pixelSize: Style.font.title
            font.bold: true
          }
        }

        Column {
          anchors.left: brandMark.right
          anchors.leftMargin: Style.space(11)
          anchors.right: headerActions.left
          anchors.rightMargin: Style.space(8)
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(1)

          Text {
            textFormat: Text.PlainText
            text: root.managing ? "Your stations" : "Departures"
            color: root.textColor
            font.family: Style.font.family
            font.pixelSize: Style.font.title
            font.bold: true
          }

          Row {
            width: parent.width
            spacing: Style.space(6)

            Rectangle {
              id: liveDot
              anchors.verticalCenter: parent.verticalCenter
              width: Style.space(6)
              height: width
              radius: width / 2
              color: root.errorText !== "" ? Commons.Color.urgent
                : (root.scheduledMode || !root.board ? Commons.Color.muted : "#42B883")
            }

            Text {
              textFormat: Text.PlainText
              width: parent.width - liveDot.width - parent.spacing
              text: {
                if (root.errorText !== "") return root.errorText
                if (!root.board) return "Waiting for data…"
                var stamp = root.updatedLabel()
                return (root.scheduledMode ? "Scheduled times" : "Live")
                  + (stamp !== "" ? ", updated " + stamp : "")
              }
              color: root.errorText !== "" ? Commons.Color.urgent : root.dimColor
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
            }
          }
        }

        Row {
          id: headerActions
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(4)

          PillButton {
            text: root.managing ? "Done" : "Stations"
            accessibleName: root.managing ? "Done managing stations" : "Manage stations"
            active: root.managing
            foreground: root.textColor
            onClicked: root.managing ? panelSession.stopManaging() : panelSession.startManaging()
          }

          PillButton {
            id: refreshButton
            text: "⟳"
            accessibleName: "Refresh departures"
            quiet: true
            fontSize: Style.font.title
            foreground: root.loading ? root.dimColor : root.textColor
            onClicked: if (root.feed) root.feed.arrivals.refreshNow()

            RotationAnimation on glyphRotation {
              running: root.loading
              from: 0; to: 360
              duration: 900
              loops: Animation.Infinite
            }
          }
        }
      }

      // ---- Departure board and one shared line-detail pane.
      Row {
        id: boardLayout
        visible: !root.managing
        width: parent.width
        spacing: sideBySide ? Style.space(16) : 0
        readonly property bool sideBySide: width >= Style.space(680)

        Item {
          id: arrivalsPane
          visible: !root.lineVisible || boardLayout.sideBySide
          width: visible ? (boardLayout.sideBySide ? Math.round((parent.width - boardLayout.spacing) * 0.45) : parent.width) : 0
          height: visible ? Math.min(arrivalsContent.implicitHeight, Style.space(500)) : 0
          implicitHeight: height

          Flickable {
            id: arrivalsViewport
            // Rows highlight slightly wider than their text; leave them the room.
            readonly property real bleed: Style.space(6)
            anchors.fill: parent
            anchors.leftMargin: -bleed
            anchors.rightMargin: arrivalsScrollTrack.visible ? Style.space(5) : -bleed
            contentWidth: width
            contentHeight: arrivalsContent.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
              id: arrivalsContent
              x: arrivalsViewport.bleed
              width: arrivalsViewport.width - arrivalsViewport.bleed * 2
              spacing: Style.space(16)

              // Lines with no departures left to carry a badge.
              AlertList {
                width: parent.width
                alerts: root.placedAlerts ? root.placedAlerts.other : []
                limit: 3
                foreground: root.textColor
              }

              Repeater {
                model: root.board ? root.board.stops : []

                Column {
                  id: stopSection
                  required property var modelData
                  width: parent.width
                  spacing: Style.space(6)

                  Text {
                    width: parent.width
                    text: root.stationName(stopSection.modelData.id, stopSection.modelData.name)
                    textFormat: Text.PlainText
                    color: root.textColor
                    font.family: Style.font.family
                    font.pixelSize: Style.font.body
                    font.bold: true
                    elide: Text.ElideRight
                  }

                  Rectangle {
                    width: parent.width
                    height: 1
                    color: Qt.alpha(root.textColor, 0.14)
                  }

                  Column {
                    width: parent.width
                    spacing: Style.space(2)

                    AlertList {
                      width: parent.width
                      alerts: root.placedAlerts && root.placedAlerts.stops[stopSection.modelData.id]
                        ? root.placedAlerts.stops[stopSection.modelData.id] : []
                      foreground: root.textColor
                    }

                    Repeater {
                      model: stopSection.modelData.groups

                      ArrivalRow {
                        required property var modelData
                        width: parent.width
                        group: modelData
                        nowMs: root.nowMs
                        alerts: root.placedAlerts
                          && root.placedAlerts.groups[modelData.stopId + "|" + modelData.key]
                          ? root.placedAlerts.groups[modelData.stopId + "|" + modelData.key] : []
                        foreground: root.textColor
                        selected: root.lineVisible && root.activeLineKey === modelData.key
                          && root.feed.line.activeLineStopId === modelData.stopId
                        onActivated: if (root.feed) root.feed.line.toggleLine(modelData)
                      }
                    }

                    Text {
                      textFormat: Text.PlainText
                      // A closed station's notice already says why it is empty.
                      visible: stopSection.modelData.groups.length === 0
                        && !(root.placedAlerts && root.placedAlerts.stops[stopSection.modelData.id])
                      text: root.scheduledMode ? "No departures" : "No live departures"
                      topPadding: Style.space(4)
                      color: root.dimColor
                      font.family: Style.font.family
                      font.pixelSize: Style.font.caption
                    }
                  }
                }
              }

              Text {
                textFormat: Text.PlainText
                visible: !!root.board && root.board.stops.every(function(s) { return s.groups.length === 0 })
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: "No service at your stations right now.\nAdd stations or check mbta.com."
                color: root.dimColor
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
              }
            }
          }

          Rectangle {
            id: arrivalsScrollTrack
            visible: arrivalsViewport.contentHeight > arrivalsViewport.height + 1
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: Style.space(3)
            radius: width / 2
            color: "transparent"

            Rectangle {
              width: parent.width
              height: Math.max(Style.space(24), parent.height * arrivalsViewport.height / arrivalsViewport.contentHeight)
              y: arrivalsViewport.contentHeight <= arrivalsViewport.height ? 0
                : (parent.height - height) * arrivalsViewport.contentY
                  / (arrivalsViewport.contentHeight - arrivalsViewport.height)
              radius: width / 2
              color: Qt.alpha(root.textColor, 0.28)
            }
          }
        }

        Rectangle {
          visible: boardLayout.sideBySide
          width: visible ? 1 : 0
          height: Math.max(arrivalsPane.implicitHeight, linePane.implicitHeight)
          color: Qt.alpha(root.textColor, 0.07)
        }

        Column {
          id: linePane
          visible: root.lineVisible
          width: visible ? (boardLayout.sideBySide
            ? parent.width - arrivalsPane.width - boardLayout.spacing * 2 - 1
            : parent.width) : 0
          spacing: Style.space(9)

          Row {
            width: parent.width
            spacing: Style.space(8)

            RouteBadge {
              anchors.verticalCenter: parent.verticalCenter
              badgeLabel: root.feed && root.feed.line.activeLineBadge ? root.feed.line.activeLineBadge.label : ""
              badgeColorHex: root.feed && root.feed.line.activeLineBadge ? root.feed.line.activeLineBadge.color : "7C878E"
              badgeTextHex: root.feed && root.feed.line.activeLineBadge ? root.feed.line.activeLineBadge.textColor : "FFFFFF"
            }

            Text {
              anchors.verticalCenter: parent.verticalCenter
              width: Math.max(0, parent.width - x - pinLineButton.width - closeLineButton.width - parent.spacing * 2)
              text: root.feed ? root.feed.line.activeLineHeadsign : ""
              textFormat: Text.PlainText
              color: root.textColor
              font.family: Style.font.family
              font.pixelSize: Style.font.subtitle
              font.bold: true
              elide: Text.ElideRight
            }

            PillButton {
              id: pinLineButton
              anchors.verticalCenter: parent.verticalCenter
              // activeLineKey is cleared briefly during close transitions;
              // without this guard both keys compare "" === "" and flash Pinned.
              readonly property bool pinned: !!root.feed && root.feed.line.activeLineKey !== ""
                && root.feed.mbtaSettings.pinnedLineKey === root.feed.line.activeLinePinKey
              text: pinned ? "Pinned" : "Pin to bar"
              accessibleName: pinned ? "Unpin this departure row from the bar" : "Pin this departure row to the bar"
              active: pinned
              foreground: root.textColor
              onClicked: panelSession.togglePinnedLine()
            }

            PillButton {
              id: closeLineButton
              anchors.verticalCenter: parent.verticalCenter
              text: boardLayout.sideBySide ? "✕" : "← Back"
              accessibleName: boardLayout.sideBySide ? "Close line details" : "Back to departures"
              quiet: true
              foreground: root.textColor
              onClicked: if (root.feed) root.feed.line.closeLine()
            }
          }

          AlertList {
            id: lineNotices
            width: parent.width
            alerts: root.feed ? root.feed.line.lineAlerts : []
            foreground: root.textColor
          }

          StripMap {
            width: parent.width
            routeLabel: root.feed && root.feed.line.activeLineBadge ? root.feed.line.activeLineBadge.label : ""
            routeColorHex: root.feed && root.feed.line.activeLineBadge ? root.feed.line.activeLineBadge.color : "7C878E"
            headsign: root.feed ? root.feed.line.activeLineHeadsign : ""
            selectedStopId: root.feed ? root.feed.line.activeLineStopId : ""
            stops: root.feed ? root.feed.line.lineStops : []
            vehicles: root.feed ? root.feed.line.lineVehicles : []
            loading: root.feed ? root.feed.line.lineLoading : false
            errorText: root.feed ? root.feed.line.lineError : ""
            foreground: root.textColor
            // Notices take room from the map instead of growing the panel.
            maxViewportHeight: Math.max(Style.space(220), Style.space(420)
              - (lineNotices.visible ? lineNotices.height : 0))
          }
        }

      }

      // ---- Station picker (manage view)
      Column {
        visible: root.managing
        width: parent.width
        spacing: Style.space(9)

        // Mode toggle: search by name, or scan around an address/point.
        Row {
          spacing: Style.space(4)

          Repeater {
            model: [
              { mode: "name", label: "By name" },
              { mode: "nearby", label: "Near address" }
            ]

            PillButton {
              id: modeTab
              required property var modelData
              text: modeTab.modelData.label
              active: root.pickerMode === modeTab.modelData.mode
              accessibleName: "Search stations " + modeTab.modelData.label
                + (modeTab.active ? ", active" : "")
              quiet: true
              foreground: root.textColor
              onClicked: panelSession.setPickerMode(modeTab.modelData.mode)
            }
          }
        }

        // Name-search mode.
        Column {
          visible: root.pickerMode === "name"
          width: parent.width
          spacing: Style.space(8)

          TextField {
            id: stationField
            width: parent.width
            placeholderText: "Search stations — e.g. Davis, North Station"
            foreground: root.textColor

            onTextChanged: {
              panelSession.setStationQuery(text)
            }

            Keys.onPressed: function(event) {
              if (event.key === Qt.Key_Escape) {
                if (text !== "") { text = ""; panelSession.clearStationQuery() }
                else panelSession.stopManaging()
                event.accepted = true
              } else if (event.key === Qt.Key_Down) {
                panelSession.moveResultSelection(1)
                event.accepted = true
              } else if (event.key === Qt.Key_Up) {
                panelSession.moveResultSelection(-1)
                event.accepted = true
              } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                panelSession.pickResult(root.resultIndex)
                event.accepted = true
              }
            }
          }

          StationResultsView {
            width: parent.width
            results: root.stationResults
            selectedIndex: root.resultIndex
            configuredStopIds: root.configuredStopIds
            emptyText: panelSession.stationMessage
            onPick: function(at) { panelSession.pickResult(at) }
            onHoveredRow: function(at) { panelSession.resultIndex = at }
          }
        }

        // Nearby mode: address or raw coordinates plus a radius in km.
        Column {
          visible: root.pickerMode === "nearby"
          width: parent.width
          spacing: Style.space(8)

          Row {
            width: parent.width
            spacing: Style.space(6)

            TextField {
              id: addressField
              width: Math.max(Style.space(120), parent.width - locateButton.width - radiusWrap.width - findButton.width - parent.spacing * 3)
              placeholderText: "Your address, place, or lat,lon"
              foreground: root.textColor
              text: panelSession.addressText
              onTextChanged: panelSession.addressText = text

                Keys.onPressed: function(event) {
                  if (event.key === Qt.Key_Escape) {
                    if (text !== "") { text = "" }
                    else panelSession.stopManaging()
                    event.accepted = true
                  } else if (event.key === Qt.Key_Down) {
                    panelSession.moveResultSelection(1)
                    event.accepted = true
                  } else if (event.key === Qt.Key_Up) {
                    panelSession.moveResultSelection(-1)
                    event.accepted = true
                  } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                    panelSession.submitNearby()
                    event.accepted = true
                  }
                }
            }

            Item {
              id: radiusWrap
              width: Style.space(44)
              height: addressField.height
              anchors.verticalCenter: parent.verticalCenter

              TextField {
                id: radiusField
                anchors.fill: parent
                placeholderText: "km"
                foreground: root.textColor
                text: panelSession.radiusText
                onTextChanged: panelSession.radiusText = text

                Keys.onPressed: function(event) {
                  if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                    panelSession.triggerNearbySearch()
                    event.accepted = true
                  }
                }
              }
            }

            PillButton {
              id: locateButton
              anchors.verticalCenter: parent.verticalCenter
              text: "⌖ Saved"
              accessibleName: "Search near your saved location"
              foreground: root.textColor
              onClicked: panelSession.useSavedLocation()
            }

            PillButton {
              id: findButton
              anchors.verticalCenter: parent.verticalCenter
              text: "Find"
              accessibleName: "Find nearby stations"
              active: true
              foreground: root.textColor
              onClicked: panelSession.triggerNearbySearch()
            }
          }

          Text {
            width: parent.width
            text: {
              if (!root.feed) return ""
              if (root.feed.finder.locating) return "Finding location…"
              if (root.feed.finder.nearbyLoading) return "Scanning stops…"
              if (root.feed.finder.nearbyError !== "") return root.feed.finder.nearbyError
              if (root.feed.finder.geocodeCandidates.length > 0) return "Several places match — pick one"
              if (root.feed.finder.lastOrigin) return "Origin: " + root.feed.finder.lastOrigin.source
              return "Enter an address, paste coordinates, or use your saved one"
            }
            textFormat: Text.PlainText
            color: root.feed && root.feed.finder.nearbyError !== "" ? Commons.Color.urgent : root.dimColor
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
          }

          Column {
            visible: root.feed && root.feed.finder.geocodeCandidates.length > 0
            width: parent.width
            spacing: Style.space(2)

            Repeater {
              model: root.feed ? root.feed.finder.geocodeCandidates : []

              Rectangle {
                id: candidateRow
                required property int index
                required property var modelData
                width: parent.width
                height: Style.space(24)
                radius: Math.min(4, Style.cornerRadius)
                color: candidateArea.containsMouse
                  ? Style.hoverFillFor(root.textColor, Commons.Color.accent)
                  : Qt.alpha(root.textColor, 0.04)

                Text {
                  anchors.fill: parent
                  anchors.leftMargin: Style.space(8)
                  anchors.rightMargin: Style.space(8)
                  text: candidateRow.modelData.name
                  textFormat: Text.PlainText
                  elide: Text.ElideRight
                  color: root.textColor
                  font.family: Style.font.family
                  font.pixelSize: Style.font.bodySmall
                  verticalAlignment: Text.AlignVCenter
                }

                MouseArea {
                  id: candidateArea
                  anchors.fill: parent
                  cursorShape: Qt.PointingHandCursor
                  hoverEnabled: true
                  onClicked: if (root.feed) root.feed.finder.useGeocodeCandidate(candidateRow.index)
                }

                Accessible.role: Accessible.Button
                Accessible.name: candidateRow.modelData.name
                Accessible.onPressAction: if (root.feed) root.feed.finder.useGeocodeCandidate(candidateRow.index)
              }
            }
          }

          StationResultsView {
            width: parent.width
            results: root.feed ? root.feed.finder.nearbyResults : []
            selectedIndex: root.resultIndex
            configuredStopIds: root.configuredStopIds
            showDistances: true
            onPick: function(at) { panelSession.pickResult(at) }
            onHoveredRow: function(at) { panelSession.resultIndex = at }
          }
        }

        Flow {
          width: parent.width
          spacing: Style.space(6)

          Repeater {
            model: root.configuredStopIds

            Rectangle {
              id: chip
              required property string modelData
              property string chipName: root.chipLabel(modelData)

              height: Style.space(26)
              width: chipNameLabel.implicitWidth + removeMark.width + Style.space(24)
              radius: Math.min(height / 2, Style.cornerRadius)
              color: chipArea.containsMouse ? Style.hoverFillFor(root.textColor, Commons.Color.accent)
                : Style.normalFillFor(root.textColor, Commons.Color.accent)

              Row {
                anchors.centerIn: parent
                spacing: Style.space(8)

                Text {
                  id: chipNameLabel
                  text: chip.chipName
                  textFormat: Text.PlainText
                  color: root.textColor
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                  anchors.verticalCenter: parent.verticalCenter
                }

                Text {
                  id: removeMark
                  textFormat: Text.PlainText
                  text: "✕"
                  color: root.dimColor
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                  font.bold: true
                  anchors.verticalCenter: parent.verticalCenter
                }
              }

              MouseArea {
                id: chipArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: panelSession.toggleStop(chip.modelData)

                Accessible.role: Accessible.Button
                Accessible.name: "Remove " + chip.chipName + " from my stations"
                Accessible.onPressAction: panelSession.toggleStop(chip.modelData)
              }
            }
          }

          Rectangle {
            visible: root.configuredStopIds.length === 0
            height: Style.space(20)
            width: emptyHint.implicitWidth + Style.space(12)
            radius: height / 2
            color: "transparent"

            Text {
              id: emptyHint
              textFormat: Text.PlainText
              anchors.centerIn: parent
              text: "No stations yet — search above"
              color: Commons.Color.urgent
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }
          }
        }
      }

    }
  }
}
