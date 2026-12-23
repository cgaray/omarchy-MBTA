import QtQuick
import qs.Commons
import qs.Commons as Commons

// Service-alert notices: severity mark, effect, and the MBTA's own header
// text. Pure presentation — alerts arrive normalized and ordered by Mbta.js.
Column {
  id: root

  property var alerts: []
  property int limit: 2
  property int maxLines: 3
  property color foreground: Commons.Color.foreground
  readonly property int hiddenCount: Math.max(0, root.alerts.length - root.limit)

  visible: root.alerts.length > 0
  spacing: Style.space(4)

  // Color.warning is newer than the oldest shell this plugin runs on.
  function levelColor(level) {
    if (level === "severe") return Commons.Color.urgent
    if (level === "warning")
      return Commons.Color.warning !== undefined ? Commons.Color.warning : "#E0A030"
    return Commons.Color.muted
  }

  Repeater {
    model: root.alerts.slice(0, root.limit)

    Rectangle {
      id: notice
      required property var modelData
      readonly property color tint: root.levelColor(notice.modelData.level)
      width: root.width
      height: noticeText.implicitHeight + Style.space(12)
      radius: Math.min(6, Style.cornerRadius)
      color: Qt.alpha(notice.tint, 0.10)
      border.width: 1
      border.color: Qt.alpha(notice.tint, 0.32)

      Accessible.role: Accessible.StaticText
      Accessible.name: notice.modelData.effectLabel + ": " + notice.modelData.header

      Column {
        id: noticeText
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: Style.space(8)
        anchors.rightMargin: Style.space(8)
        spacing: Style.space(2)

        Text {
          width: parent.width
          text: notice.modelData.effectLabel.toUpperCase()
          textFormat: Text.PlainText
          color: notice.tint
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          font.bold: true
          font.letterSpacing: 0.45
          elide: Text.ElideRight
        }

        Text {
          width: parent.width
          text: notice.modelData.header
          textFormat: Text.PlainText
          color: root.foreground
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          wrapMode: Text.Wrap
          maximumLineCount: root.maxLines
          elide: Text.ElideRight
        }
      }
    }
  }

  Text {
    visible: root.hiddenCount > 0
    text: "+" + root.hiddenCount + (root.hiddenCount === 1 ? " more alert" : " more alerts")
    color: Commons.Color.muted
    font.family: Style.font.family
    font.pixelSize: Style.font.caption
  }
}
