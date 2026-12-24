import QtQuick

// Nonvisual station-picker session. The panel translates focusIntent into
// concrete controls; this module owns all picker state and transitions.
Item {
  id: root
  visible: false
  width: 0
  height: 0

  property var feed: null
  property var preferences: null
  property bool managing: false
  property string pickerMode: "name"
  property string stationQuery: ""
  property var stationResults: []
  property int resultIndex: -1
  property string addressText: ""
  property string radiusText: "1"
  // The address and radius the visible nearby results answer.
  property string searchedFor: ""
  readonly property bool stationsReady: !!root.feed && root.feed.finder.stationsCache !== null
  // Why the name search shows no rows. "No match" needs a list to have searched.
  readonly property string stationMessage: {
    if (root.stationQuery.trim() === "" || root.stationResults.length > 0) return ""
    if (root.stationsReady) return "No stations match"
    return root.feed && root.feed.finder.stationsError !== ""
      ? root.feed.finder.stationsError : "Loading stations…"
  }

  signal focusIntent(string target)

  Timer {
    id: searchDebounce
    interval: 120
    onTriggered: root.runStationSearch()
  }

  onStationsReadyChanged: {
    if (root.managing && root.pickerMode === "name" && root.stationQuery !== "")
      searchDebounce.restart()
  }

  Component.onCompleted: {
    if (!root.preferences) return
    root.pickerMode = root.preferences.pickerMode
    root.addressText = root.preferences.location
    root.radiusText = String(root.preferences.lastRadiusKm)
  }

  function resetResults() {
    root.stationQuery = ""
    root.stationResults = []
    root.resultIndex = -1
    searchDebounce.stop()
    root.declineSharing()
  }

  function requestPickerFocus() {
    root.focusIntent(root.pickerMode === "name" ? "station" : "address")
  }

  function startManaging() {
    root.managing = true
    if (root.preferences) {
      root.pickerMode = root.preferences.pickerMode
      root.addressText = root.preferences.location
      root.radiusText = String(root.preferences.lastRadiusKm)
    }
    root.resetResults()
    root.requestPickerFocus()
  }

  function stopManaging() {
    root.managing = false
    root.resetResults()
    root.focusIntent("panel")
  }

  function setPickerMode(mode) {
    var normalized = String(mode || "") === "nearby" ? "nearby" : "name"
    if (root.pickerMode === normalized) return
    root.pickerMode = normalized
    root.resetResults()
    if (root.preferences) root.preferences.setPickerMode(normalized)
    root.requestPickerFocus()
  }

  function setStationQuery(query) {
    root.stationQuery = String(query || "")
    searchDebounce.restart()
  }

  function clearStationQuery() {
    root.stationQuery = ""
    searchDebounce.restart()
  }

  function runStationSearch() {
    if (!root.feed) return
    if (root.stationQuery.trim() !== "" && root.feed.finder.stationsCache === null) {
      root.feed.finder.ensureStations()
      return
    }
    root.stationResults = root.feed.finder.searchStations(root.stationQuery)
    root.resultIndex = root.stationResults.length > 0 ? 0 : -1
  }

  function parseRadius(text) {
    var radiusKm = root.preferences ? root.preferences.normalizeRadius(text) : parseFloat(String(text).replace(",", "."))
    if (isNaN(radiusKm) || radiusKm <= 0) radiusKm = 1
    radiusKm = Math.min(20, radiusKm)
    root.radiusText = String(radiusKm)
    return radiusKm
  }

  function nearbyQuery() { return root.addressText.trim() + "|" + root.radiusText.trim() }

  // Enter picks the highlighted row only while the results still answer what
  // is typed. Otherwise it searches: a stale row must never be added or removed.
  function submitNearby() {
    if (!root.feed) return
    var finder = root.feed.finder
    var current = root.searchedFor === root.nearbyQuery() && !finder.locating
      && !finder.nearbyLoading && finder.nearbyError === "" && finder.geocodeCandidates.length === 0
    if (current && root.resultIndex >= 0 && root.activeResultCount() > 0)
      root.pickResult(root.resultIndex)
    else
      root.triggerNearbySearch()
  }

  function startNearby(address, radiusKm) {
    var started = root.feed.finder.findNearby(address, radiusKm)
    if (started) {
      root.searchedFor = root.nearbyQuery()
      root.resultIndex = -1
    }
    return started
  }

  function triggerNearbySearch() {
    if (!root.feed) return false
    var address = root.addressText
    var radiusKm = root.parseRadius(root.radiusText)
    var started = root.startNearby(address, radiusKm)
    if (started && root.preferences) root.preferences.rememberNearby(address, radiusKm)
    return started
  }

  // Agreeing covers later searches too, and runs the one that was waiting.
  function allowSharing() {
    if (!root.feed || !root.preferences) return false
    root.preferences.allowSharing()
    return root.triggerNearbySearch()
  }

  function declineSharing() {
    if (root.feed) root.feed.finder.consentPending = false
  }

  function useSavedLocation() {
    if (!root.feed || !root.preferences) return false
    var location = root.preferences.location
    root.addressText = location
    var radiusKm = root.parseRadius(root.radiusText)
    var started = root.startNearby(location, radiusKm)
    if (started) root.preferences.rememberRadius(radiusKm)
    return started
  }

  function activeResultCount() {
    return root.pickerMode === "name" ? root.stationResults.length
      : (root.feed ? root.feed.finder.nearbyResults.length : 0)
  }

  function pickResult(at) {
    if (!root.feed || !root.preferences || at < 0 || at >= root.activeResultCount()) return
    var stationId = root.pickerMode === "name"
      ? root.stationResults[at].id : root.feed.finder.nearbyResults[at].id
    root.toggleStop(stationId)
    if (root.pickerMode === "name") searchDebounce.restart()
  }

  // ArrivalFeed refetches when the stop list changes; asking again here would
  // fetch everything twice.
  function toggleStop(stationId) {
    if (root.preferences) root.preferences.toggleStop(stationId)
  }

  function togglePinnedLine() {
    if (root.preferences && root.feed)
      root.preferences.togglePinnedLine(root.feed.line.activeLinePinKey)
  }

  function moveResultSelection(delta) {
    var count = root.activeResultCount()
    if (!count) return
    root.resultIndex = Math.max(0, Math.min(count - 1, root.resultIndex + delta))
  }
}
