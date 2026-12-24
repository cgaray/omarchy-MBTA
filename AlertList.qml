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
  spacing: Style.space(6)

  Repeater {
    model: root.alerts.slice(0, root.limit)

    Rectangle {
      id: notice
      required property var modelData
      width: root.width
      height: noticeText.implicitHeight + Style.space(16)
      radius: Style.cornerRadius
      color: Qt.alpha(mark.tint, 0.09)

      Accessible.role: Accessible.StaticText
      Accessible.name: notice.modelData.effectLabel + ": " + notice.modelData.header

      AlertMark {
        id: mark
        level: notice.modelData.level
        x: Style.space(9)
        y: Style.space(8)
      }

      Column {
        id: noticeText
        anchors.left: mark.right
        anchors.right: parent.right
        anchors.leftMargin: Style.space(9)
        anchors.rightMargin: Style.space(10)
        y: Style.space(8)
        spacing: Style.space(2)

        Text {
          width: parent.width
          text: notice.modelData.effectLabel
          textFormat: Text.PlainText
          color: mark.tint
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
          font.bold: true
          elide: Text.ElideRight
        }

        Text {
          width: parent.width
          text: notice.modelData.header
          textFormat: Text.PlainText
          color: Qt.alpha(root.foreground, 0.85)
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          lineHeight: 1.1
          wrapMode: Text.Wrap
          maximumLineCount: root.maxLines
          elide: Text.ElideRight
        }
      }
    }
  }

  Text {
    textFormat: Text.PlainText
    visible: root.hiddenCount > 0
    text: "+" + root.hiddenCount + (root.hiddenCount === 1 ? " more alert" : " more alerts")
    color: Qt.alpha(root.foreground, 0.6)
    font.family: Style.font.family
    font.pixelSize: Style.font.caption
  }
}
