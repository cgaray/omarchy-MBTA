import QtQuick
import qs.Commons
import qs.Commons as Commons

Item {
  id: root

  property string routeLabel: ""
  property string routeColorHex: "7C878E"
  property string headsign: ""
  property string selectedStopId: ""
  property var stops: []
  property var vehicles: []
  property bool loading: false
  property string errorText: ""
  property color foreground: Commons.Color.foreground
  property real maxViewportHeight: Style.space(310)
  property int activeVehicleIndex: -1
  onVehiclesChanged: activeVehicleIndex = -1
  onStopsChanged: {
    activeVehicleIndex = -1
    Qt.callLater(root.showSelectedStop)
  }
  readonly property int selectedIndex: {
    for (var i = 0; i < root.stops.length; i++)
      if (String(root.stops[i].id) === root.selectedStopId) return i
    return -1
  }

  // Open on the rider's own stop, with a little of the line before it.
  function showSelectedStop() {
    var top = Math.max(0, root.selectedIndex - 2) * root.rowHeight
    stripViewport.contentY = Math.max(0, Math.min(top, stripViewport.contentHeight - stripViewport.height))
  }

  function stopNameFor(stopId) {
    for (var i = 0; i < root.stops.length; i++)
      if (String(root.stops[i].id) === String(stopId)) return String(root.stops[i].name)
    return ""
  }

  function statusText(status) {
    if (status === "STOPPED_AT") return "At stop"
    if (status === "INCOMING_AT") return "Approaching"
    if (status === "IN_TRANSIT_TO") return "On the way to"
    return "Live"
  }

  readonly property color routeColor: routeColorHex.length === 6 ? ("#" + routeColorHex) : "#7C878E"
  readonly property real rowHeight: Style.space(30)
  readonly property bool blockingError: root.errorText !== "" && root.stops.length === 0

  implicitHeight: header.implicitHeight + Style.space(8) + Math.min(root.maxViewportHeight, stripContent.height)

  Column {
    anchors.fill: parent
    spacing: Style.space(8)

    Row {
      id: header
      width: parent.width
      spacing: Style.space(7)

      Text {
        textFormat: Text.PlainText
        text: root.loading ? "Loading route…" : (root.vehicles.length + (root.vehicles.length === 1 ? " live vehicle" : " live vehicles"))
        color: Qt.alpha(root.foreground, 0.62)
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
      }

      Text {
        textFormat: Text.PlainText
        visible: root.errorText !== "" && !root.blockingError
        width: Math.max(0, parent.width - x)
        text: root.errorText
        color: Commons.Color.urgent
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        elide: Text.ElideRight
      }
    }

    Flickable {
      id: stripViewport
      width: parent.width
      height: Math.min(root.maxViewportHeight, stripContent.height)
      contentWidth: width
      contentHeight: stripContent.height
      clip: true
      boundsBehavior: Flickable.StopAtBounds

      Item {
        id: stripContent
        width: stripViewport.width
        height: root.blockingError ? errorLabel.implicitHeight : Math.max(root.rowHeight, root.stops.length * root.rowHeight)

        Text {
          id: errorLabel
          textFormat: Text.PlainText
          visible: root.blockingError
          text: root.errorText
          color: Commons.Color.urgent
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }

        Repeater {
          model: root.blockingError ? [] : root.stops

          Item {
            required property int index
            required property var modelData
            readonly property bool selectedStop: String(modelData.id) === root.selectedStopId
            x: 0
            y: index * root.rowHeight
            width: stripContent.width
            height: root.rowHeight

            readonly property bool passed: index < root.selectedIndex
            readonly property bool terminal: index === 0 || index === root.stops.length - 1

            Rectangle {
              x: Style.space(14)
              y: root.rowHeight / 2
              width: Style.space(5)
              height: index < root.stops.length - 1 ? root.rowHeight : 0
              color: root.routeColor
            }

            // White stops on a solid line, the way the MBTA draws its maps.
            Rectangle {
              x: Style.space(16.5) - width / 2
              y: (root.rowHeight - height) / 2
              width: parent.selectedStop ? Style.space(17) : (parent.terminal ? Style.space(13) : Style.space(9))
              height: width
              radius: width / 2
              color: "#FFFFFF"
              border.width: parent.selectedStop ? Style.space(4) : Style.space(2)
              border.color: root.routeColor
            }

            Text {
              x: Style.space(36)
              anchors.verticalCenter: parent.verticalCenter
              width: parent.width - x - Style.space(8)
              text: modelData.name
              textFormat: Text.PlainText
              color: Qt.alpha(root.foreground, parent.selectedStop ? 1 : (parent.passed ? 0.5 : 0.85))
              font.family: Style.font.family
              font.pixelSize: parent.selectedStop ? Style.font.body : Style.font.bodySmall
              font.bold: parent.selectedStop
              elide: Text.ElideRight
            }
          }
        }

        Repeater {
          model: root.errorText === "" ? root.vehicles : []

          Rectangle {
            id: vehicleMarker
            required property int index
            required property var modelData
            x: Style.space(16.5) - width / 2
            y: root.rowHeight / 2 - height / 2 + modelData.fraction * Math.max(0, stripContent.height - root.rowHeight)
            width: Style.space(20)
            height: width
            radius: width / 2
            color: root.routeColor
            border.width: root.activeVehicleIndex === index ? 3 : 2
            border.color: "#FFFFFF"

            Text {
              textFormat: Text.PlainText
              anchors.centerIn: parent
              text: "›"
              rotation: 90
              // The glyph sits low in its box, which a quarter turn makes "left".
              anchors.horizontalCenterOffset: Style.space(1.5)
              color: "#FFFFFF"
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              font.bold: true
            }

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: root.activeVehicleIndex = root.activeVehicleIndex === vehicleMarker.index
                ? -1 : vehicleMarker.index

              Accessible.role: Accessible.Button
              Accessible.name: (vehicleMarker.modelData.label !== "" ? vehicleMarker.modelData.label : "Vehicle")
                + ", " + root.statusText(vehicleMarker.modelData.status) + " "
                + root.stopNameFor(vehicleMarker.modelData.stopId)
              Accessible.onPressAction: root.activeVehicleIndex = root.activeVehicleIndex === vehicleMarker.index
                ? -1 : vehicleMarker.index
            }
          }
        }

        Rectangle {
          id: vehicleBubble
          readonly property bool shown: root.activeVehicleIndex >= 0
            && root.activeVehicleIndex < root.vehicles.length
          readonly property real markerY: shown
            ? root.rowHeight / 2 - height / 2
              + root.vehicles[root.activeVehicleIndex].fraction * Math.max(0, stripContent.height - root.rowHeight)
            : 0
          visible: shown
          x: Style.space(32)
          y: Math.max(Style.space(4), Math.min(stripContent.height - height - Style.space(4), markerY))
          width: bubbleContent.implicitWidth + Style.space(16)
          height: bubbleContent.implicitHeight + Style.space(10)
          radius: Math.min(6, Style.cornerRadius)
          color: Commons.Color.popups.background
          border.width: 1
          border.color: root.routeColor

          Column {
            id: bubbleContent
            anchors.centerIn: parent
            spacing: 1

            Text {
              text: vehicleBubble.shown && root.vehicles[root.activeVehicleIndex].label !== ""
                ? root.vehicles[root.activeVehicleIndex].label : (vehicleBubble.shown ? "Vehicle" : "")
              textFormat: Text.PlainText
              color: root.foreground
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              font.bold: true
            }

            Text {
              text: vehicleBubble.shown
                ? root.statusText(root.vehicles[root.activeVehicleIndex].status) + " "
                  + root.stopNameFor(root.vehicles[root.activeVehicleIndex].stopId) : ""
              textFormat: Text.PlainText
              color: root.foreground
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }
          }

          MouseArea {
            anchors.fill: parent
            onClicked: root.activeVehicleIndex = -1
          }
        }
      }

      Rectangle {
        visible: stripViewport.contentHeight > stripViewport.height + 1
        x: stripViewport.width - width
        y: stripViewport.contentY + stripViewport.contentY / stripViewport.contentHeight * stripViewport.height
        width: Style.space(3)
        height: stripViewport.height * stripViewport.height / Math.max(1, stripViewport.contentHeight)
        radius: width / 2
        color: Qt.alpha(root.foreground, 0.28)
      }
    }
  }
}
