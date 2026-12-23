import QtQuick
import qs.Commons
import qs.Commons as Commons

// One station-picker result row (name search and nearby search share it).
// Pure presentation: props in, pick/hover signals out.
Rectangle {
  id: root

  property var station: null
  property int at: -1
  property bool selected: false
  property bool picked: false
  property string distanceText: ""

  signal pick(int indexAt)
  signal hoveredRow(int indexAt)

  width: parent ? parent.width : 0
  height: Style.space(28)
  radius: Style.cornerRadius
  color: selected ? Style.selectedFillFor(Commons.Color.foreground, Commons.Color.accent)
                  : (picked ? Qt.alpha(Commons.Color.accent, 0.10) : "transparent")

  Row {
    anchors.fill: parent
    anchors.leftMargin: Style.space(8)
    anchors.rightMargin: Style.space(8)
    spacing: Style.space(8)

    Text {
      width: parent.width - parent.spacing * 2
              - (distanceLabel.visible ? distanceLabel.width : 0)
              - addMark.width
      text: root.station
            ? root.station.name + (root.station.municipality !== ""
                && root.station.municipality !== root.station.name
                ? "  ·  " + root.station.municipality : "")
            : ""
      textFormat: Text.PlainText
      elide: Text.ElideRight
      color: Commons.Color.foreground
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
      anchors.verticalCenter: parent.verticalCenter
    }

    Text {
      id: distanceLabel
      visible: root.distanceText !== ""
      text: root.distanceText
      textFormat: Text.PlainText
      color: Qt.alpha(Commons.Color.foreground, 0.62)
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
      anchors.verticalCenter: parent.verticalCenter
    }

    Text {
      id: addMark
      text: root.picked ? "✓" : "+"
      color: root.picked ? Commons.Color.accent : Commons.Color.foreground
      font.family: Style.font.family
      font.pixelSize: Style.font.body
      font.bold: true
      anchors.verticalCenter: parent.verticalCenter
    }
  }

  MouseArea {
    anchors.fill: parent
    cursorShape: Qt.PointingHandCursor
    hoverEnabled: true
    onEntered: root.hoveredRow(root.at)
    onClicked: root.pick(root.at)

    Accessible.role: Accessible.Button
    Accessible.name: (root.station ? root.station.name
        + (root.station.municipality !== "" && root.station.municipality !== root.station.name
          ? ", " + root.station.municipality : "") : "")
      + (distanceText !== "" ? ", " + distanceText : "")
      + (picked ? ", added" : "")
    Accessible.onPressAction: root.pick(root.at)
  }
}
