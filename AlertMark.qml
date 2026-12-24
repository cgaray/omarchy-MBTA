import QtQuick
import qs.Commons
import qs.Commons as Commons

// The "!" that ties a departure row to the notice explaining it.
Rectangle {
  id: root

  property string level: "warning"
  // Color.warning is newer than the oldest shell this plugin runs on.
  readonly property color tint: root.level === "severe" ? Commons.Color.urgent
    : (root.level === "warning"
      ? (Commons.Color.warning !== undefined ? Commons.Color.warning : "#E0A030")
      // Not muted: some themes make it too dark to read as text.
      : Commons.Color.accent)

  width: Style.space(16)
  height: width
  radius: width / 2
  color: Qt.alpha(root.tint, 0.20)

  Text {
    textFormat: Text.PlainText
    anchors.centerIn: parent
    text: root.level === "info" ? "i" : "!"
    color: root.tint
    font.family: Style.font.family
    font.pixelSize: Style.font.caption
    font.bold: true
  }
}
