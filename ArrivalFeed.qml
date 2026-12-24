import QtQuick
import "Mbta.js" as Mbta
import "MbtaApi.js" as MbtaApi
import "PollingPolicy.js" as PollingPolicy

// Arrival domain workflow. PollingPolicy decides when work is due,
// RequestCoordinator executes it, and this module owns only board semantics.
Item {
  id: root
  visible: false
  width: 0
  height: 0

  required property var requests
  property var configuredStopIds: []
  property int refreshSec: 60
  property int perGroupCap: 3
  property bool scheduleFallback: true
  property string pinnedLineKey: ""
  // True while the screen is locked: nothing polls, and the feed catches up the
  // moment it clears.
  property bool paused: false
  // Injected by the host so all workflows share one descriptor seam; the
  // default keeps the component usable standalone.
  property var api: MbtaApi.create(Mbta)

  property var board: null
  property bool loading: false
  property string errorText: ""
  property date lastUpdated: new Date(0)
  property real nowMs: Date.now()
  readonly property bool stale: lastUpdated.getTime() <= 0
    || nowMs - lastUpdated.getTime() >= refreshSec * 1000
  readonly property var barCountdown: Mbta.barCountdown(board, pinnedLineKey, nowMs)
  readonly property string nextLabel: barCountdown.label
  readonly property bool nextLabelPinned: barCountdown.pinned
  readonly property bool hasData: board !== null && nextLabel !== ""

  property var lastRows: []
  property var lastIndex: ({ route: Mbta.dictionary(), trip: Mbta.dictionary(), stop: Mbta.dictionary() })
  property real lastRefreshStartedMs: 0
  property var pollingState: PollingPolicy.create()

  // Service alerts for the configured stops. They ride along with each board
  // refresh instead of polling on their own; SessionCache sets the real cadence.
  property var alerts: []
  property real alertsUpdatedMs: 0
  readonly property var placedAlerts: Mbta.placeAlerts(alerts, board)

  signal boardRefreshed()

  QtObject { id: arrivalOwner }
  QtObject { id: alertOwner }

  function refreshAlerts() {
    // Outlive a few failed requests, but never show a long-dead alert.
    if (root.alerts.length && Date.now() - root.alertsUpdatedMs > 900000) root.alerts = []
    if (!root.configuredStopIds.length) return
    root.requests.request(alertOwner, root.api.stopAlerts(root.configuredStopIds),
      root.requests.supplemental, function(outcome) {
        if (outcome.status !== "ok") return
        root.alerts = outcome.value
        // A cache hit is at most three minutes old, so "now" is close enough.
        root.alertsUpdatedMs = Date.now()
      })
  }

  function demand() {
    return {
      jobId: "arrivals",
      revision: root.stopsRevision,
      mode: "interval",
      enabled: root.configuredStopIds.length > 0 && !root.paused,
      ready: true,
      everyMs: root.refreshSec * 1000
    }
  }

  function rebuildBoard() {
    root.board = Mbta.buildBoard(root.lastRows || [], root.lastIndex,
      root.configuredStopIds, root.nowMs, root.perGroupCap)
  }

  function scheduleWake(nextWakeMs) {
    pollWake.stop()
    if (nextWakeMs === null || nextWakeMs === undefined) return
    pollWake.interval = Math.max(1, Number(nextWakeMs) - Date.now())
    pollWake.start()
  }

  function reconcilePolling() {
    var result = PollingPolicy.reconcile(root.pollingState, Date.now(), [root.demand()])
    root.pollingState = result.state
    for (var i = 0; i < result.effects.length; i++) {
      var effect = result.effects[i]
      if (effect.type === "cancel") {
        root.requests.cancelOwner(arrivalOwner)
        root.loading = false
      } else if (effect.type === "start") {
        root.startPredictions(effect.token)
      }
    }
    root.scheduleWake(result.nextWakeMs)
  }

  function finishPoll(token) {
    root.refreshAlerts()
    var completed = PollingPolicy.complete(root.pollingState, Date.now(), {
      token: token, disposition: "success"
    })
    root.pollingState = completed.state
    root.reconcilePolling()
  }

  function startPredictions(token) {
    root.loading = true
    root.lastRefreshStartedMs = Date.now()
    var request = root.api.predictions(root.configuredStopIds, Date.now())
    root.requests.request(arrivalOwner, request, root.requests.background, function(outcome) {
      if (outcome.status !== "ok") {
        root.loading = false
        root.errorText = outcome.error.kind === "rate-limited"
          ? "MBTA rate limit reached; retrying soon" : "MBTA request failed"
        root.finishPoll(token)
        return
      }
      var accepted = outcome.value
      root.lastIndex = accepted.index
      root.lastRows = accepted.rows
      if (!accepted.rows.length && root.scheduleFallback) {
        root.startSchedules(token)
        return
      }
      root.loading = false
      root.errorText = ""
      root.lastUpdated = new Date()
      root.rebuildBoard()
      root.boardRefreshed()
      root.finishPoll(token)
    })
  }

  function startSchedules(token) {
    var window = Mbta.scheduleWindow(new Date())
    var request = root.api.schedules(root.configuredStopIds, window, Date.now())
    root.requests.request(arrivalOwner, request, root.requests.background, function(outcome) {
      root.loading = false
      if (outcome.status === "ok") {
        root.lastIndex = outcome.value.index
        root.lastRows = outcome.value.rows
        root.errorText = ""
        root.lastUpdated = new Date()
      } else {
        root.errorText = outcome.error.kind === "rate-limited"
          ? "MBTA rate limit reached; retrying soon" : "MBTA request failed"
      }
      root.rebuildBoard()
      root.boardRefreshed()
      root.finishPoll(token)
    })
  }

  function refreshIfStale() { root.reconcilePolling() }

  function refreshNow() {
    root.pollingState = PollingPolicy.force(root.pollingState, Date.now(), "arrivals").state
    root.reconcilePolling()
  }

  // Every settings write rebuilds the configuredStopIds array, so watch its
  // content: pinning a row must not throw away the alerts.
  readonly property string stopsRevision: Mbta.serializeStopIds(configuredStopIds)
  onStopsRevisionChanged: {
    root.requests.cancelOwner(alertOwner)
    root.alerts = []
    root.rebuildBoard()
    root.reconcilePolling()
  }
  onPausedChanged: {
    if (!root.paused) root.nowMs = Date.now()
    root.reconcilePolling()
  }
  onPerGroupCapChanged: root.rebuildBoard()
  onRefreshSecChanged: root.reconcilePolling()
  onNowMsChanged: {
    if (root.board && !isNaN(root.board.nextMs) && root.board.nextMs <= root.nowMs)
      root.rebuildBoard()
  }

  Timer {
    interval: 5000
    running: !root.paused
    repeat: true
    onTriggered: root.nowMs = Date.now()
  }

  Timer {
    id: pollWake
    repeat: false
    onTriggered: root.reconcilePolling()
  }

  Component.onCompleted: root.reconcilePolling()
  Component.onDestruction: {
    root.requests.cancelOwner(arrivalOwner)
    root.requests.cancelOwner(alertOwner)
  }
}
