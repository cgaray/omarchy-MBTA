import QtQuick
import qs.Commons
import qs.Commons as Commons

// The panel's one button: a quiet fill that wakes on hover, tinted when active.
// Corners follow the theme, so square themes get square buttons.
Rectangle {
  id: root

  property string text: ""
  property string accessibleName: text
  property bool active: false
  property bool quiet: false
  property color foreground: Commons.Color.foreground
  property real fontSize: Style.font.bodySmall
  property alias glyphRotation: label.rotation

  signal clicked()

  implicitWidth: Math.max(implicitHeight, label.implicitWidth + Style.space(18))
  implicitHeight: Style.space(26)
  width: implicitWidth
  height: implicitHeight
  radius: Math.min(height / 2, Style.cornerRadius)
  color: root.active ? Style.selectedFillFor(root.foreground, Commons.Color.accent)
    : (area.containsMouse ? Style.hoverFillFor(root.foreground, Commons.Color.accent)
      : (root.quiet ? "transparent" : Style.normalFillFor(root.foreground, Commons.Color.accent)))
  Behavior on color { ColorAnimation { duration: 90 } }

  Text {
    id: label
    anchors.centerIn: parent
    text: root.text
    textFormat: Text.PlainText
    color: root.active ? Commons.Color.accent : root.foreground
    font.family: Style.font.family
    font.pixelSize: root.fontSize
    font.bold: root.active
  }

  MouseArea {
    id: area
    anchors.fill: parent
    cursorShape: Qt.PointingHandCursor
    hoverEnabled: true
    onClicked: root.clicked()

    Accessible.role: Accessible.Button
    Accessible.name: root.accessibleName
    Accessible.onPressAction: root.clicked()
  }
}
