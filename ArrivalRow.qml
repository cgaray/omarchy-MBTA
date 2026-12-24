import QtQuick
import qs.Commons
import qs.Commons as Commons
import "Mbta.js" as Mbta

// One departure-board line: route bullet, headsign, then countdown chips.
// Pure presentation — the group object comes fully built from Mbta.js and
// nothing here touches processes, settings, or files.
Item {
  id: root

  property var group: null
  property real nowMs: 0
  property color foreground: Commons.Color.foreground
  property color accentColor: Commons.Color.accent
  property bool selected: false
  property var alerts: []
  // Alerts arrive most serious first, so the first one sets the badge.
  readonly property var topAlert: root.alerts && root.alerts.length > 0 ? root.alerts[0] : null
  readonly property color routeColor: root.group && root.group.badge
    ? ("#" + root.group.badge.color) : root.accentColor
  readonly property int hiddenTimeCount: root.group && root.group.times
    ? Math.max(0, root.group.times.length - 3) + Number(root.group.more || 0) : 0
  // Beside an open line the board is narrow: the destination matters more there
  // than the third departure.
  readonly property bool compact: width < Style.space(380)

  signal activated()
  signal hoverStateChanged(var group, bool hovered)

  property real spacing: Style.space(8)
  height: Style.space(32)

  readonly property string primaryLabel: root.group && root.group.times
    && root.group.times.length > 0 && root.nowMs > 0
    ? Mbta.countdownLabel(root.group.times[0].ms - root.nowMs) : ""

  readonly property string accessibleText: (root.group && root.group.badge
      ? root.group.badge.label + " " : "")
    + (root.group && root.group.headsign !== "" ? "toward " + root.group.headsign : "Departures")
    + (primaryLabel !== "" ? ", next " + primaryLabel : "")
    + (root.topAlert ? ", alert: " + root.topAlert.effectLabel : "")
    + (root.selected ? ", selected" : "")

  Rectangle {
    anchors.fill: parent
    anchors.leftMargin: -Style.space(6)
    anchors.rightMargin: -Style.space(6)
    radius: Style.cornerRadius
    color: root.selected ? Qt.alpha(root.routeColor, 0.20)
      : (rowArea.containsMouse ? Qt.alpha(root.foreground, 0.06) : "transparent")
    Behavior on color { ColorAnimation { duration: 90 } }
  }

  // One width for every route, so destinations share a left edge.
  RouteBadge {
    id: badge
    anchors.left: parent.left
    anchors.verticalCenter: parent.verticalCenter
    width: Style.space(56)
    badgeLabel: root.group ? root.group.badge.label : ""
    badgeColorHex: root.group ? root.group.badge.color : ""
    badgeTextHex: root.group ? root.group.badge.textColor : ""
  }

  Text {
    anchors.left: badge.right
    anchors.leftMargin: Style.space(10)
    anchors.right: notes.left
    anchors.rightMargin: root.spacing
    anchors.verticalCenter: parent.verticalCenter
    text: root.group && root.group.headsign !== "" ? root.group.headsign : "Departures"
    textFormat: Text.PlainText
    color: root.foreground
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    elide: Text.ElideRight
  }

  Row {
    id: notes
    anchors.right: times.left
    anchors.rightMargin: root.spacing
    anchors.verticalCenter: parent.verticalCenter
    spacing: Style.space(6)

    // Live prediction status ("Delayed", "Approaching", …) when the API
    // reports one for the next departure; schedules leave it blank.
    Text {
      id: statusLabel
      readonly property string value: root.group && root.group.times
        && root.group.times.length > 0 ? String(root.group.times[0].status || "") : ""
      visible: value !== "" && !(root.compact && !!root.topAlert)
      width: Math.min(implicitWidth, Style.space(90))
      anchors.verticalCenter: parent.verticalCenter
      text: value
      textFormat: Text.PlainText
      elide: Text.ElideRight
      color: Qt.alpha(root.foreground, 0.65)
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
    }

    // Something is wrong on this line; opening the row explains what.
    AlertMark {
      visible: !!root.topAlert
      level: root.topAlert ? root.topAlert.level : "warning"
      anchors.verticalCenter: parent.verticalCenter
    }
  }

  // Right-aligned fixed columns: scanning down compares like with like.
  Row {
    id: times
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter

    Text {
      id: nextTime
      textFormat: Text.PlainText
      width: Style.space(38)
      horizontalAlignment: Text.AlignRight
      text: root.primaryLabel
      color: root.foreground
      font.family: Style.font.family
      font.pixelSize: Style.font.subtitle
      font.bold: true
    }

    Repeater {
      model: root.compact ? 1 : 2

      Text {
        textFormat: Text.PlainText
        required property int index
        readonly property var time: root.group && root.group.times ? root.group.times[index + 1] : null
        width: Style.space(36)
        anchors.baseline: nextTime.baseline
        horizontalAlignment: Text.AlignRight
        text: time && root.nowMs > 0 ? Mbta.countdownLabel(time.ms - root.nowMs) : ""
        color: Qt.alpha(root.foreground, 0.62)
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
      }
    }

    Text {
      textFormat: Text.PlainText
      visible: !root.compact
      width: Style.space(32)
      anchors.baseline: nextTime.baseline
      horizontalAlignment: Text.AlignRight
      text: root.hiddenTimeCount > 0 ? "+" + root.hiddenTimeCount : ""
      color: Qt.alpha(root.foreground, 0.45)
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
    }
  }

  MouseArea {
    id: rowArea
    anchors.fill: parent
    cursorShape: Qt.PointingHandCursor
    hoverEnabled: true
    onEntered: root.hoverStateChanged(root.group, true)
    onExited: root.hoverStateChanged(root.group, false)
    onClicked: root.activated()

    Accessible.role: Accessible.Button
    Accessible.name: root.accessibleText
    Accessible.selected: root.selected
    Accessible.onPressAction: root.activated()
  }
}
