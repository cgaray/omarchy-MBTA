// Unit tests for Mbta.js. Run with: node tests/mbta-test.js
// Fixtures in tests/fixtures/ are captured live from api-v3.mbta.com.
"use strict"

var fs = require("fs")
var path = require("path")
var assert = require("assert")

var Mbta = require("../Mbta.js")

function loadFixture(name) {
  return JSON.parse(fs.readFileSync(path.join(__dirname, "fixtures", name), "utf8"))
}

// Tiny harness: each case is [name, fn]; a throw fails the case.
function run(cases) {
  var failed = 0
  for (var i = 0; i < cases.length; i++) {
    try {
      cases[i][1]()
      console.log("  ok  " + cases[i][0])
    } catch (e) {
      failed++
      console.log("FAIL  " + cases[i][0] + "\n      " + e.message)
    }
  }
  console.log(failed === 0 ? "all passed (" + cases.length + ")" : failed + " failed of " + cases.length)
  process.exit(failed === 0 ? 0 : 1)
}

// Fixed "now": 2026-08-22 07:30:00 -04:00
var NOW = new Date("2026-08-22T07:30:00-04:00").getTime()

function prediction(id, opts) {
  opts = opts || {}
  return {
    id: id,
    type: "prediction",
    attributes: {
      arrival_time: opts.arrival || null,
      // Null only where a trip ends, so default to leaving on arrival.
      departure_time: opts.departure === undefined ? opts.arrival || null : opts.departure,
      direction_id: opts.direction === undefined ? 0 : opts.direction,
      status: opts.status || null
    },
    relationships: {
      route: { data: { id: opts.route, type: "route" } },
      trip: { data: { id: id + "-trip", type: "trip" } },
      stop: { data: { id: opts.stop, type: "stop" } }
    }
  }
}

function includedRoute(id, attrs) {
  return { id: id, type: "route", attributes: attrs }
}

function includedStop(id, name, parent) {
  return {
    id: id,
    type: "stop",
    attributes: { name: name },
    relationships: parent
      ? { parent_station: { data: { id: parent, type: "stop" } } }
      : {}
  }
}

function iso(minutesFromNow) {
  return new Date(NOW + minutesFromNow * 60000).toISOString()
}

function alertPayload(id, effect, entities, severity) {
  return { id: id, type: "alert", attributes: { effect: effect, severity: severity || 5,
    header: id + " header", informed_entity: entities } }
}

// Two Red Line rows at one station, a commuter rail row, and an empty station.
function alertBoard() {
  function row(route, trip, stop, headsign, direction, minute) {
    return { routeId: route, tripId: trip, stopId: stop, headsign: headsign,
      directionId: direction, departureMs: NOW + minute * 60000, status: "", realtime: true }
  }
  return Mbta.buildBoard([
    row("Red", "t1", "place-dwnxg", "Ashmont", 0, 2),
    row("Red", "t2", "place-dwnxg", "Alewife", 1, 3),
    row("CR-Lowell", "first", "place-north", "Lowell", 0, 4),
    row("CR-Lowell", "later", "place-north", "Lowell", 0, 40)
  ], Mbta.indexIncluded([includedRoute("Red", { type: 1 }), includedRoute("CR-Lowell", { type: 2 })]),
  ["place-dwnxg", "place-north", "place-empty"], NOW, 3)
}

var cases = [

  ["parseStopIds trims, drops empties and duplicates", function() {
    assert.deepStrictEqual(
      Mbta.parseStopIds(" place-dwnxg , ,place-pktrm, place-dwnxg "),
      ["place-dwnxg", "place-pktrm"]
    )
    assert.deepStrictEqual(Mbta.parseStopIds(null), [])
    assert.deepStrictEqual(Mbta.parseStopIds(""), [])
  }],

  ["untrusted identifier dictionaries have no prototype keys", function() {
    assert.deepStrictEqual(Mbta.parseStopIds("__proto__,constructor,toString"),
      ["__proto__", "constructor", "toString"])
    var index = Mbta.indexIncluded([
      { id: "__proto__", type: "route", attributes: {} },
      { id: "constructor", type: "trip", attributes: {} }
    ])
    assert.strictEqual(Object.getPrototypeOf(index.route), null)
    assert.strictEqual(index.route.__proto__.id, "__proto__")
    assert.strictEqual(index.trip.constructor.id, "constructor")
  }],

  ["serializeStopIds round-trips through parseStopIds", function() {
    var ids = ["place-dwnxg", "place-pktrm"]
    assert.strictEqual(Mbta.parseStopIds(Mbta.serializeStopIds(ids)).join(","), ids.join(","))
  }],

  ["predictionsUrl encodes bounded stop filters", function() {
    var url = Mbta.predictionsUrl(["place-dwnxg", "place-pktrm"], "")
    assert.ok(url.indexOf("https://api-v3.mbta.com/predictions?") === 0, url)
    assert.ok(url.indexOf("filter%5Bstop%5D=place-dwnxg%2Cplace-pktrm") > 0, url)
    assert.ok(url.indexOf("sort=time") > 0, url)
    assert.ok(url.indexOf("include=route%2Ctrip%2Cstop") > 0 || url.indexOf("include=route,trip,stop") > 0, url)
    assert.ok(url.indexOf("fields%5Bprediction%5D=") > 0, url)
    assert.ok(url.indexOf("fields%5Broute%5D=") > 0, url)
    assert.ok(url.indexOf("api_key") < 0, url)
  }],

  ["schedulesUrl bounds the window", function() {
    var url = Mbta.schedulesUrl(["place-sstat"], "2026-08-23", "05:10", "07:20")
    assert.ok(url.indexOf("/schedules?") > 0, url)
    assert.ok(url.indexOf("date%5D=2026-08-23") > 0, url)
    assert.ok(url.indexOf("min_time%5D=05%3A10") > 0 || url.indexOf("min_time%5D=05:10") > 0, url)
    assert.ok(url.indexOf("max_time%5D=07%3A20") > 0 || url.indexOf("max_time%5D=07:20") > 0, url)
    assert.ok(url.indexOf("fields%5Bschedule%5D=") > 0, url)
    assert.ok(url.indexOf("sort=time") > 0, url)
  }],

  ["stationsUrl covers rail stations and street bus stops with sparse fields", function() {
    var url = Mbta.stationsUrl("")
    assert.ok(url.indexOf("location_type%5D=0,1") > 0, url)
    assert.ok(url.indexOf("fields%5Bstop%5D=name,municipality,parent_station") > 0, url)
  }],

  ["dedupeStops collapses platforms into their station's name", function() {
    var merged = Mbta.dedupeStops([
      { id: "70064", attributes: { name: "Davis", municipality: "Somerville", location_type: 0 }, relationships: { parent_station: { data: { id: "place-davis" } } } },
      { id: "place-davis", attributes: { name: "Davis", municipality: "Somerville", location_type: 1 }, relationships: { parent_station: { data: null } } },
      { id: "90001", attributes: { name: "Massachusetts Ave opp Appleton St", municipality: "Arlington", location_type: 0 }, relationships: { parent_station: { data: null } } }
    ])
    assert.strictEqual(merged.length, 2)
    assert.strictEqual(merged[0].id, "place-davis")
    assert.strictEqual(merged[1].id, "90001")
  }],

  ["indexIncluded buckets by type and ignores junk", function() {
    var index = Mbta.indexIncluded([
      includedRoute("Red", { long_name: "Red Line" }),
      { id: "x", type: "vehicle", attributes: {} },
      null
    ])
    assert.ok(index.route["Red"])
    assert.ok(!index.vehicle)
    assert.deepStrictEqual(Object.keys(index.trip), [])
  }],

  ["indexIncluded resists prototype pollution from API-controlled types and ids", function() {
    var index = Mbta.indexIncluded([
      { id: "polluted", type: "__proto__", attributes: { name: "evil" } },
      { id: "constructor", type: "constructor", attributes: {} },
      { id: "toString", type: "stop", attributes: { name: "evil stop" } },
      includedStop("70077", "Downtown Crossing", "place-dwnxg")
    ])
    // Neither the outer index nor Object.prototype gained attacker keys.
    assert.strictEqual(index["__proto__"], undefined)
    assert.strictEqual(Object.prototype.polluted, undefined)
    assert.strictEqual(({}).polluted, undefined)
    assert.strictEqual(({}).evil, undefined)
    // An id like "toString" becomes an own property of the null-prototype
    // bucket — shadowing, never corrupting, inherited members.
    assert.ok(Object.prototype.hasOwnProperty.call(index.stop, "toString"))
    assert.strictEqual(index.stop["70077"].attributes.name, "Downtown Crossing")
    // Unknown types still land nowhere.
    assert.deepStrictEqual(Object.keys(index.route), [])
    assert.deepStrictEqual(Object.keys(index.trip), [])
  }],

  ["readableTextColor flips to dark on light badges", function() {
    assert.strictEqual(Mbta.readableTextColor("FFC72C"), "1B1B1B")
    assert.strictEqual(Mbta.readableTextColor("DA291C"), "FFFFFF")
    assert.strictEqual(Mbta.readableTextColor(""), "FFFFFF")
    assert.strictEqual(Mbta.readableTextColor("zzz"), "FFFFFF")
  }],

  ["routeBadgeLabel prefers short_name then color word then CR", function() {
    assert.strictEqual(Mbta.routeBadgeLabel(includedRoute("Green-B", { short_name: "B", long_name: "Green Line B", type: 0 }).attributes && includedRoute("Green-B", { short_name: "B" }) ? { attributes: { short_name: "B" } } : null), "B")
    assert.strictEqual(Mbta.routeBadgeLabel({ attributes: { short_name: "", long_name: "Red Line", type: 1 } }), "Red")
    assert.strictEqual(Mbta.routeBadgeLabel({ attributes: { short_name: "", long_name: "Framingham/Worcester Line", type: 2 } }), "CR")
    assert.strictEqual(Mbta.routeBadgeLabel({ attributes: { short_name: "", long_name: "CapeFLYER", type: 2 } }), "CR")
    assert.strictEqual(Mbta.routeBadgeLabel({ id: "Boat-F1", attributes: { short_name: "", long_name: "", type: 4 } }), "BOAT")
  }],

  ["routeBadge falls back to type colors", function() {
    var badge = Mbta.routeBadge({ attributes: { color: "", text_color: "", type: 2 } })
    assert.strictEqual(badge.color, "80276C")
    assert.strictEqual(badge.textColor, "FFFFFF")
    var bus = Mbta.routeBadge({ attributes: { color: "FFC72C", type: 3 } })
    assert.strictEqual(bus.textColor, "1B1B1B")
  }],

  ["parentStationMap harvests platform parents", function() {
    var index = Mbta.indexIncluded([includedStop("70078", "Downtown Crossing", "place-dwnxg")])
    var parents = Mbta.parentStationMap(index)
    assert.strictEqual(Object.getPrototypeOf(parents), null)
    assert.strictEqual(parents["place-dwnxg"], "Downtown Crossing")
  }],

  ["resolveConfiguredStopId climbs to the configured parent", function() {
    var index = Mbta.indexIncluded([
      includedStop("70078", "Downtown Crossing", "place-dwnxg"),
      includedStop("place-dwnxg", "Downtown Crossing", null),
      includedStop("90001", "Nowhere", null)
    ])
    var set = { "place-dwnxg": true }
    var parents = Mbta.parentStationMap(index)
    assert.strictEqual(Mbta.resolveConfiguredStopId("70078", index, set, parents), "place-dwnxg")
    assert.strictEqual(Mbta.resolveConfiguredStopId("place-dwnxg", index, set, parents), "place-dwnxg")
    assert.strictEqual(Mbta.resolveConfiguredStopId("90001", index, set, parents), null)
  }],

  ["collectRows keeps upcoming trains and drops past ones", function() {
    var payload = {
      data: [
        prediction("p1", { route: "Red", stop: "70078", arrival: iso(3) }),
        prediction("p2", { route: "Red", stop: "70078", arrival: iso(-1) }), // just left
        prediction("p3", { route: "Red", stop: "70078", arrival: null, departure: iso(9) })
      ]
    }
    payload.data[1].attributes.arrival_time = new Date(NOW - 20 * 1000).toISOString()
    payload.data[1].attributes.departure_time = new Date(NOW - 5 * 1000).toISOString()
    var rows = Mbta.collectRows(payload, NOW, true)
    assert.strictEqual(rows.length, 2)
    assert.strictEqual(rows[0].timeMs < rows[1].timeMs, true)
    assert.strictEqual(rows[0].realtime, true)
  }],

  ["collectRows reads headsigns from trips", function() {
    var payload = {
      data: [prediction("p1", { route: "Red", stop: "70078", arrival: iso(4), direction: 1 })],
      included: [{ id: "p1-trip", type: "trip", attributes: { headsign: "Alewife" } }]
    }
    var rows = Mbta.collectRows(payload, NOW, true)
    assert.strictEqual(rows[0].headsign, "Alewife")
    assert.strictEqual(rows[0].directionId, 1)
  }],

  ["countdown labels count down plainly, no boarding state", function() {
    assert.strictEqual(Mbta.countdownLabel(1000), "1m")
    assert.strictEqual(Mbta.countdownLabel(45001), "1m")
    assert.strictEqual(Mbta.countdownLabel(60000), "1m")
    assert.strictEqual(Mbta.countdownLabel(61000), "2m")
    assert.strictEqual(Mbta.countdownLabel(119000), "2m")
    assert.strictEqual(Mbta.countdownLabel(90 * 60000), "90m")
    assert.strictEqual(Mbta.countdownLabel(91 * 60000), "1h31")
    assert.strictEqual(Mbta.countdownLabel(119 * 60000 + 1), "2h00")
    assert.strictEqual(Mbta.countdownLabel(125 * 60000), "2h05")
    assert.strictEqual(Mbta.countdownLabel(599 * 60000), "9h59")
    assert.strictEqual(Mbta.countdownLabel(635 * 60000), "10h")
  }],

  ["buildBoard groups by route+direction+headsign under the right stop", function() {
    var index = Mbta.indexIncluded([
      includedStop("70077", "Downtown Crossing", "place-dwnxg"),
      includedStop("70075", "Park Street", "place-pktrm"),
      includedRoute("Red", { short_name: "", long_name: "Red Line", color: "DA291C", text_color: "FFFFFF", type: 1 })
    ])
    var payload = {
      data: [
        prediction("a", { route: "Red", stop: "70077", arrival: iso(6), direction: 1 }),
        prediction("b", { route: "Red", stop: "70077", arrival: iso(16), direction: 1 }),
        prediction("c", { route: "Red", stop: "70075", arrival: iso(2), direction: 0 })
      ],
      included: index.route["Red"] ? [index.route["Red"], includedStop("70077", "Downtown Crossing", "place-dwnxg"), includedStop("70075", "Park Street", "place-pktrm")] : []
    }
    // Rebuild included properly (the ternary above was just scaffolding).
    payload.included = [
      includedRoute("Red", { short_name: "", long_name: "Red Line", color: "DA291C", text_color: "FFFFFF", type: 1 }),
      includedStop("70077", "Downtown Crossing", "place-dwnxg"),
      includedStop("70075", "Park Street", "place-pktrm")
    ]

    var rows = Mbta.collectRows(payload, NOW, true)
    var board = Mbta.buildBoard(rows, index, ["place-dwnxg", "place-pktrm"], NOW, 3)

    assert.strictEqual(board.stops.length, 2)
    assert.strictEqual(board.stops[0].id, "place-dwnxg")
    assert.strictEqual(board.stops[0].name, "Downtown Crossing")
    assert.strictEqual(board.stops[0].groups.length, 1)
    assert.strictEqual(board.stops[0].groups[0].badge.label, "Red")
    assert.strictEqual(board.stops[0].groups[0].badge.color, "DA291C")
    assert.strictEqual(board.stops[0].groups[0].times.length, 2)
    assert.strictEqual(board.stops[1].groups[0].key !== board.stops[0].groups[0].key, true)

    // Groups sort by first departure across stops; next is Park Street's 2m train.
    assert.strictEqual(board.nextLabel, "2m")
  }],

  ["buildBoard caps departures per group and counts overflow", function() {
    var index = Mbta.indexIncluded([
      includedStop("70077", "Downtown Crossing", "place-dwnxg"),
      includedRoute("Red", { short_name: "", long_name: "Red Line", color: "DA291C", type: 1 })
    ])
    var data = []
    for (var i = 1; i <= 5; i++) {
      data.push(prediction("t" + i, { route: "Red", stop: "70077", arrival: iso(i * 7) }))
    }
    var rows = Mbta.collectRows({ data: data }, NOW, true)
    var board = Mbta.buildBoard(rows, index, ["place-dwnxg"], NOW, 3)
    assert.strictEqual(board.stops[0].groups.length, 1)
    assert.strictEqual(board.stops[0].groups[0].times.length, 3)
    assert.strictEqual(board.stops[0].groups[0].more, 2)
  }],

  ["buildBoard borrows a scheduled trip's stop order for added trips", function() {
    function row(trip, minute, overrides) {
      return Object.assign({ routeId: "Green-D", tripId: trip, stopId: "a",
        headsign: "Union Square", directionId: 1, departureMs: NOW + minute * 60000,
        status: "", realtime: true }, overrides || {})
    }
    function groups(rows, cap) {
      return Mbta.buildBoard(rows, Mbta.indexIncluded([]), ["a", "b"], NOW, cap).stops[0].groups
    }
    // The scheduled trip sits past the display cap, behind near misses that
    // differ only in headsign, direction, route, or station.
    var group = groups([
      row("ADDED-1", 1),
      row("other-headsign", 2, { headsign: "North Station" }),
      row("other-direction", 3, { directionId: 0 }),
      row("other-route", 4, { routeId: "Green-E" }),
      row("other-stop", 5, { stopId: "b" }),
      row("", 6), row("ADDED-2", 7), row("80072440", 8), row("80072441", 9)
    ], 1)[0]
    assert.strictEqual(group.tripId, "ADDED-1")
    assert.strictEqual(group.stopOrderTripId, "80072440")
    assert.deepStrictEqual(group.times.map(function(t) { return t.tripId }), ["ADDED-1"])
    assert.strictEqual(group.more, 4)

    // A scheduled first trip keeps its own stop order.
    assert.strictEqual(groups([row("80072440", 1), row("ADDED-1", 2), row("80072441", 3)], 3)[0]
      .stopOrderTripId, "80072440")
    // With nothing scheduled the added trip stands, for the pattern fallback.
    assert.strictEqual(groups([row("ADDED-1", 1), row("ADDED-2", 2)], 3)[0]
      .stopOrderTripId, "ADDED-1")
  }],

  ["buildBoard reports each stop's own overflow count", function() {
    function row(stopId, minute) {
      return { routeId: "Red", tripId: "t", stopId: stopId, headsign: "Alewife",
        directionId: 1, departureMs: NOW + minute * 60000, status: "", realtime: true }
    }
    var rows = [row("a", 1), row("a", 2), row("a", 3), row("b", 4)]
    var board = Mbta.buildBoard(rows, Mbta.indexIncluded([]), ["a", "b"], NOW, 1)
    assert.strictEqual(board.stops[0].groups[0].more, 2)
    assert.strictEqual(board.stops[1].groups[0].more, 0)
  }],

  ["buildBoard counts overflow per stop when stops share a group key", function() {
    // Two configured stations served by the same route/direction/headsign
    // (e.g. a bus along one corridor): their hidden-departure counts must
    // not pool into one "+N" chip.
    var index = Mbta.indexIncluded([
      includedStop("70077", "Downtown Crossing", "place-dwnxg"),
      includedStop("70075", "Park Street", "place-pktrm"),
      includedRoute("Red", { short_name: "", long_name: "Red Line", color: "DA291C", type: 1 })
    ])
    var data = []
    for (var i = 1; i <= 8; i++) {
      data.push(prediction("d" + i, { route: "Red", stop: "70077", arrival: iso(i * 5), direction: 0 }))
      data.push(prediction("p" + i, { route: "Red", stop: "70075", arrival: iso(i * 6), direction: 0 }))
    }
    var rows = Mbta.collectRows({ data: data }, NOW, true)
    var board = Mbta.buildBoard(rows, index, ["place-dwnxg", "place-pktrm"], NOW, 3)
    assert.strictEqual(board.stops[0].id, "place-dwnxg")
    assert.strictEqual(board.stops[0].groups.length, 1)
    assert.strictEqual(board.stops[0].groups[0].times.length, 3)
    assert.strictEqual(board.stops[0].groups[0].more, 5)
    assert.strictEqual(board.stops[1].groups[0].times.length, 3)
    assert.strictEqual(board.stops[1].groups[0].more, 5)
  }],

  ["buildBoard separates opposite directions of one route", function() {
    var index = Mbta.indexIncluded([
      includedStop("70077", "Downtown Crossing", "place-dwnxg"),
      includedRoute("Red", { short_name: "", long_name: "Red Line", color: "DA291C", type: 1 })
    ])
    var rows = Mbta.collectRows({
      data: [
        prediction("n", { route: "Red", stop: "70077", arrival: iso(4), direction: 0 }),
        prediction("s", { route: "Red", stop: "70077", arrival: iso(5), direction: 1 })
      ]
    }, NOW, true)
    var board = Mbta.buildBoard(rows, index, ["place-dwnxg"], NOW, 3)
    assert.strictEqual(board.stops[0].groups.length, 2)
  }],

  ["buildBoard keeps configured stops with no service", function() {
    var index = Mbta.indexIncluded([includedStop("70077", "Downtown Crossing", "place-dwnxg")])
    var rows = Mbta.collectRows({ data: [] }, NOW, true)
    var board = Mbta.buildBoard(rows, index, ["place-dwnxg", "place-nowhere"], NOW, 3)
    assert.strictEqual(board.stops.length, 2)
    assert.strictEqual(board.stops[0].groups.length, 0)
    assert.strictEqual(board.realtime, true)
  }],

  ["buildBoard drops rows that expired since the last fetch", function() {
    var index = Mbta.indexIncluded([
      includedRoute("77", { short_name: "77", type: 3 }),
      includedStop("stop-a", "Arlington Heights", null)
    ])
    var rows = [{ routeId: "77", tripId: "past", stopId: "stop-a", headsign: "Harvard",
      directionId: 1, departureMs: NOW - 1000, status: "", realtime: true }]
    var board = Mbta.buildBoard(rows, index, ["stop-a"], NOW, 3)
    assert.strictEqual(board.stops[0].groups.length, 0)
  }],

  ["pinnedNextLabel selects one station and destination row", function() {
    var board = {
      nextLabel: "1m",
      stops: [
        { id: "place-a", groups: [
          { stopId: "place-a", key: "Red|0|Ashmont", times: [{ label: "4m" }] },
          { stopId: "place-a", key: "Red|1|Alewife", times: [{ label: "7m", ms: NOW + 7 * 60000 }] }
        ] },
        { id: "place-b", groups: [
          { stopId: "place-b", key: "Red|1|Alewife", times: [{ label: "2m" }] }
        ] }
      ]
    }
    var pin = Mbta.linePinKey(board.stops[0].groups[1])
    assert.strictEqual(pin, "place-a|Red|1|Alewife")
    assert.strictEqual(Mbta.pinnedNextLabel(board, pin), "7m")
    assert.strictEqual(Mbta.pinnedNextLabel(board, pin, NOW + 5 * 60000), "2m")
    assert.strictEqual(Mbta.pinnedNextLabel(board, "place-b|Red|1|Alewife"), "2m")
    assert.strictEqual(Mbta.pinnedNextLabel(board, "missing"), "")
  }],

  ["barCountdown falls back to the global next label when a pin is dead", function() {
    var board = {
      nextMs: NOW + 3 * 60000,
      stops: [
        { id: "place-a", groups: [
          { stopId: "place-a", key: "Red|0|Ashmont", times: [{ ms: NOW + 4 * 60000 }] }
        ] }
      ]
    }
    var livePin = "place-a|Red|0|Ashmont"

    // Live pin wins and reports itself as pinned.
    assert.deepStrictEqual(Mbta.barCountdown(board, livePin, NOW), { label: "4m", pinned: true })
    // Unpinned: global next.
    assert.deepStrictEqual(Mbta.barCountdown(board, "", NOW), { label: "3m", pinned: false })
    // Dead pin (trip ended, service gap): global next, never blank.
    assert.deepStrictEqual(Mbta.barCountdown(board, "place-a|Red|9|Gone", NOW), { label: "3m", pinned: false })
    // No board at all: empty label.
    assert.deepStrictEqual(Mbta.barCountdown(null, livePin, NOW), { label: "", pinned: false })
  }],

  ["scheduleWindow covers two hours through the schedule cache lifetime", function() {
    var win = Mbta.scheduleWindow(new Date("2026-08-22T07:42:00-04:00"))
    assert.strictEqual(win.min, "07:42")
    assert.strictEqual(win.max, "09:47")
    assert.strictEqual(win.date, "2026-08-22")
    var overnight = Mbta.scheduleWindow(new Date("2026-08-22T23:42:00-04:00"))
    assert.deepStrictEqual(overnight, { date: "2026-08-22", min: "23:42", max: "25:47" })
  }],

  ["scheduleWindow follows Boston time across midnight and clock changes", function() {
    function at(iso) { return Mbta.scheduleWindow(new Date(iso)) }
    // Winter, given in another zone: 19:00 in Los Angeles is 22:00 in Boston.
    assert.deepStrictEqual(at("2026-12-23T19:00:00-08:00"), { date: "2026-12-23", min: "22:00", max: "24:05" })
    // After midnight still belongs to the previous service day, even at New Year.
    assert.deepStrictEqual(at("2027-01-01T01:30:00-05:00"), { date: "2026-12-31", min: "25:30", max: "27:35" })
    // Daylight time starts 2026-03-08 and ends 2026-11-01, both at 2:00.
    assert.strictEqual(at("2026-03-08T06:59:00Z").min, "25:59")
    assert.strictEqual(at("2026-03-08T07:00:00Z").min, "03:00")
    assert.strictEqual(at("2026-11-01T05:59:00Z").min, "25:59")
    assert.strictEqual(at("2026-11-01T06:00:00Z").min, "25:00")
  }],

  ["trips that end at the stop are not departures", function() {
    var rows = Mbta.collectRows({ data: [
      prediction("ends", { route: "CR-Lowell", stop: "NS", arrival: iso(3), departure: null }),
      prediction("starts", { route: "CR-Lowell", stop: "NS", arrival: null, departure: iso(8) })
    ] }, NOW, true)
    assert.deepStrictEqual(rows.map(function(row) { return row.tripId }), ["starts-trip"])
  }],

  ["a train waiting at the platform stays until it departs", function() {
    var payload = { data: [
      prediction("waiting", { route: "Red", stop: "place-x", arrival: iso(1), departure: iso(6) }),
      prediction("next", { route: "Red", stop: "place-x", arrival: iso(4) })
    ] }
    var index = Mbta.indexIncluded([])
    function board(rows, now) { return Mbta.buildBoard(rows, index, ["place-x"], now, 3) }
    function trips(value) {
      return value.stops[0].groups.map(function(g) { return g.times.map(function(t) { return t.tripId }) })
    }
    var rows = Mbta.collectRows(payload, NOW, true)
    assert.deepStrictEqual(trips(board(rows, NOW)), [["waiting-trip", "next-trip"]])
    // It arrives between fetches: re-timed to its departure, and re-ordered.
    var later = board(rows, NOW + 2 * 60000)
    assert.deepStrictEqual(trips(later), [["next-trip", "waiting-trip"]])
    assert.strictEqual(later.nextMs, NOW + 4 * 60000)
    // The same train fetched while already waiting.
    assert.strictEqual(Mbta.collectRows(payload, NOW + 5 * 60000, true).length, 1)
    assert.strictEqual(Mbta.collectRows(payload, NOW + 7 * 60000, true).length, 0)
  }],

  ["both sides of a street stay searchable and tell apart", function() {
    function stop(id, name, parent) {
      return { id: id, attributes: { name: name, municipality: "Cambridge" },
        relationships: { parent_station: { data: parent ? { id: parent } : null } } }
    }
    var list = Mbta.dedupeStops([
      stop("101", "Mass Ave @ Sidney St"), stop("73", "Mass Ave @ Sidney St"),
      stop("5", "Main St"), stop("9070", "Central"), stop("70069", "Central", "place-cntsq"),
      stop("place-cntsq", "Central")
    ])
    var hits = Mbta.filterStations(list, "mass", 16)
    assert.deepStrictEqual(hits.map(function(h) { return h.id }), ["101", "73"])
    assert.strictEqual(Mbta.stationLabel(hits[0], ", "), "Mass Ave @ Sidney St, Cambridge, stop 101")
    assert.strictEqual(Mbta.stationLabel(Mbta.filterStations(list, "main", 16)[0], ", "), "Main St, Cambridge")
    assert.deepStrictEqual(Mbta.filterStations(list, "central", 16).map(function(h) { return h.id }), ["place-cntsq"])
  }],

  ["filterStations ranks prefix over substring", function() {
    var list = loadFixture("stations.json").data
    var hits = Mbta.filterStations(list, "davis", 10)
    assert.ok(hits.length >= 1)
    assert.strictEqual(hits[0].name, "Davis")
    assert.strictEqual(hits[0].id, "place-davis")
    var broad = Mbta.filterStations(list, "", 10)
    assert.strictEqual(broad.length, 0)
    var none = Mbta.filterStations(list, "zzzqqq", 10)
    assert.strictEqual(none.length, 0)
  }],

  ["filterStations matches municipalities as substrings", function() {
    var list = loadFixture("stations.json").data
    var hits = Mbta.filterStations(list, "newton highlands", 5)
    assert.ok(hits.some(function(h) { return h.name === "Newton Highlands" }))
  }],

  ["name search surfaces street bus stops, including Appleton St in Arlington", function() {
    var list = loadFixture("slim-stops.json").data
    assert.strictEqual(list.length, 8044)
    var hits = Mbta.filterStations(list, "appleton", 40)
    assert.ok(hits.length > 0)
    assert.ok(hits.some(function(h) { return h.id === "2291" && h.name === "Massachusetts Ave opp Appleton St" }))
    // Station names stay deduped even with platforms in the mix.
    var davis = Mbta.filterStations(list, "davis", 12).filter(function(h) { return h.name === "Davis" })
    assert.strictEqual(davis.length, 1)
    assert.strictEqual(davis[0].id, "place-davis")
    // Prefix queries rank stations before similarly-named stops.
    var union = Mbta.filterStations(list, "north station", 3)
    assert.ok(union.some(function(h) { return h.id === "place-north" }))
  }],

  ["end-to-end: a configured bus stop builds a yellow-badge board", function() {
    var index = Mbta.indexIncluded([
      includedStop("2291", "Massachusetts Ave opp Appleton St", null),
      includedRoute("77", { short_name: "77", long_name: "Harvard Square–Arlington Heights via Mass Ave", color: "FFC72C", text_color: "1B1B1B", type: 3 })
    ])
    var payload = {
      data: [prediction("b1", { route: "77", stop: "2291", arrival: iso(4), direction: 0 })],
      included: [
        includedStop("2291", "Massachusetts Ave opp Appleton St", null),
        includedRoute("77", { short_name: "77", long_name: "Harvard Square–Arlington Heights via Mass Ave", color: "FFC72C", text_color: "1B1B1B", type: 3 }),
        { id: "b1-trip", type: "trip", attributes: { headsign: "Arlington Heights" } }
      ]
    }
    var rows = Mbta.collectRows(payload, NOW, true)
    var board = Mbta.buildBoard(rows, index, ["2291"], NOW, 3)
    assert.strictEqual(board.stops[0].name, "Massachusetts Ave opp Appleton St")
    assert.strictEqual(board.stops[0].groups[0].badge.label, "77")
    assert.strictEqual(board.stops[0].groups[0].badge.color, "FFC72C")
    assert.strictEqual(board.stops[0].groups[0].badge.textColor, "1B1B1B")
    assert.strictEqual(board.stops[0].groups[0].headsign, "Arlington Heights")
    assert.strictEqual(board.nextLabel, "4m")
  }],

  ["integration: real Downtown Crossing payload builds a sane board", function() {
    var payload = loadFixture("predictions.json")
    var index = Mbta.indexIncluded(payload.included)
    var rows = Mbta.collectRows(payload, Date.now(), true)
    if (!rows.length) {
      console.log("  skip fixture empty at capture time (service may be paused)")
      return
    }
    var board = Mbta.buildBoard(rows, index, ["place-dwnxg", "place-pktrm", "place-sstat"], Date.now(), 3)
    assert.strictEqual(board.stops.length, 3)
    var totalGroups = 0
    board.stops.forEach(function(stop) {
      totalGroups += stop.groups.length
      stop.groups.forEach(function(group) {
        assert.ok(group.badge.label.length >= 1, "badge label present")
        assert.ok(group.times.every(function(t) { return t.label.length >= 1 }))
      })
    })
    assert.ok(totalGroups > 0, "expected some groups from live fixture")
    assert.ok(board.nextMs > Date.now() - 60000)
  }],

  // ---- Nearby / location ----

  ["parseLatLon accepts comma and space forms, rejects junk", function() {
    assert.deepStrictEqual(Mbta.parseLatLon("42.3554,-71.0605"), { latitude: 42.3554, longitude: -71.0605 })
    assert.deepStrictEqual(Mbta.parseLatLon(" 42.3554, -71.0605 "), { latitude: 42.3554, longitude: -71.0605 })
    assert.deepStrictEqual(Mbta.parseLatLon("42.3554 -71.0605"), { latitude: 42.3554, longitude: -71.0605 })
    assert.strictEqual(Mbta.parseLatLon("Davis Square"), null)
    assert.strictEqual(Mbta.parseLatLon("99,99"), null) // out of lon range
    assert.strictEqual(Mbta.parseLatLon(""), null)
    assert.strictEqual(Mbta.parseLatLon(null), null)
  }],

  ["radiusDegrees converts km and clamps extremes", function() {
    assert.ok(Math.abs(Mbta.radiusDegrees(1) - 1 / 111.32) < 1e-9)
    assert.ok(Math.abs(Mbta.radiusDegrees(0.5) - 0.5 / 111.32) < 1e-9)
    assert.strictEqual(Mbta.radiusDegrees(999999), 20 / 111.32)
    assert.strictEqual(Mbta.radiusDegrees(-2), 1 / 111.32)
    assert.strictEqual(Mbta.radiusDegrees("abc"), 1 / 111.32)
  }],

  ["haversineMeters measures known distances", function() {
    assert.strictEqual(Mbta.haversineMeters(42, -71, 42, -71), 0)
    var bostonToNYC = Mbta.haversineMeters(42.3601, -71.0589, 40.7128, -74.0060)
    assert.ok(Math.abs(bostonToNYC - 306000) < 3000, "got " + bostonToNYC)
    var dtxToPark = Mbta.haversineMeters(42.3554, -71.0605, 42.3563, -71.0624)
    assert.ok(dtxToPark > 100 && dtxToPark < 400, "got " + dtxToPark)
  }],

  ["formatDistance renders meters under 1km, km above", function() {
    assert.strictEqual(Mbta.formatDistance(120), "120 m")
    assert.strictEqual(Mbta.formatDistance(849), "849 m")
    assert.strictEqual(Mbta.formatDistance(1234), "1.2 km")
    assert.strictEqual(Mbta.formatDistance(NaN), "")
    assert.strictEqual(Mbta.formatDistance(-5), "")
  }],

  ["nearbyUrl carries lat, lon, and a degree radius", function() {
    var url = Mbta.nearbyUrl(42.3554, -71.0605, 1, "")
    assert.ok(url.indexOf("/stops?") > 0, url)
    assert.ok(url.indexOf("latitude%5D=42.3554") > 0, url)
    assert.ok(url.indexOf("longitude%5D=-71.0605") > 0, url)
    assert.ok(url.indexOf("radius%5D=" + Mbta.radiusDegrees(1)) > 0, url)
    assert.ok(url.indexOf("fields%5Bstop%5D=") > 0, url)
    assert.ok(url.indexOf("location_type%5D=0,1") > 0, url)
    assert.ok(url.indexOf("sort=distance") > 0, url)
    assert.ok(url.indexOf("page%5Blimit%5D=500") > 0, url)
  }],

  ["geocodeUrl encodes Nominatim queries", function() {
    var url = Mbta.geocodeUrl("Mass Ave & Broadway, Arlington MA")
    assert.ok(url.indexOf("nominatim.openstreetmap.org/search") === 8 || url.indexOf("nominatim") >= 0, url)
    assert.ok(url.indexOf("format=jsonv2") > 0, url)
    assert.ok(url.indexOf("%20") > 0 || url.indexOf("Mass") > 0, url)
  }],

  ["shortPlaceName trims Nominatim addresses to two parts", function() {
    assert.strictEqual(
      Mbta.shortPlaceName("1600 Pennsylvania Avenue NW, Washington, DC 20500, USA"),
      "1600 Pennsylvania Avenue NW, Washington"
    )
    assert.strictEqual(Mbta.shortPlaceName("Arlington"), "Arlington")
    assert.strictEqual(Mbta.shortPlaceName(""), "")
  }],

  ["parseGeocoding maps hits and survives garbage", function() {
    var hits = Mbta.parseGeocoding('[{"display_name":"Davis Square, Somerville, MA","lat":"42.3966","lon":"-71.1219"},{"lat":"","lon":""}]')
    assert.strictEqual(hits.length, 1)
    assert.strictEqual(hits[0].name, "Davis Square, Somerville")
    assert.strictEqual(hits[0].latitude, 42.3966)
    assert.deepStrictEqual(Mbta.parseGeocoding("[]"), [])
    assert.deepStrictEqual(Mbta.parseGeocoding("oops"), [])
  }],

  ["collectNearbyStops merges platforms into parents and drops interior stops", function() {
    var payload = {
      data: [
        { id: "70078", attributes: { name: "Downtown Crossing", municipality: "Boston", location_type: 0, latitude: 42.3557, longitude: -71.0603 }, relationships: { parent_station: { data: { id: "place-dwnxg" } } } },
        { id: "place-dwnxg", attributes: { name: "Downtown Crossing", municipality: "Boston", location_type: 1, latitude: 42.3554, longitude: -71.0605 }, relationships: {} },
        { id: "door-dwnxg-cha", attributes: { name: "Chauncy St entrance", location_type: 2, latitude: 42.3550, longitude: -71.0600 }, relationships: {} },
        { id: "90001", attributes: { name: "Washington St @ Temple Pl", municipality: "Boston", location_type: 0, latitude: 42.3545, longitude: -71.0612 }, relationships: {} }
      ]
    }
    var results = Mbta.collectNearbyStops(payload, 42.3554, -71.0605)
    // Door dropped; station + bus stop remain.
    assert.strictEqual(results.length, 2)
    // Platforms merged into the parent id.
    var ids = results.map(function(r) { return r.id })
    assert.ok(ids.indexOf("place-dwnxg") >= 0, ids.join(","))
    assert.ok(ids.indexOf("70078") < 0)
    // Sorted nearest first; station distance is min(station, platform).
    assert.strictEqual(results[0].id, "place-dwnxg")
    assert.ok(results[0].distanceMeters <= 40, "" + results[0].distanceMeters)
    assert.strictEqual(results[0].name, "Downtown Crossing")
  }],

  ["integration: geo capture around Downtown Crossing yields stations sorted by distance", function() {
    var payload = loadFixture("nearby.json")
    var results = Mbta.collectNearbyStops(payload, 42.3554, -71.0605)
    assert.ok(results.length > 5)
    for (var i = 1; i < results.length; i++) {
      assert.ok(results[i - 1].distanceMeters <= results[i].distanceMeters)
    }
    var ids = results.map(function(r) { return r.id })
    assert.ok(ids.indexOf("place-dwnxg") >= 0, "downtown crossing should appear")
    assert.ok(results.every(function(r) { return isFinite(r.distanceMeters) }))
  }],

  // ---- Strip map ----

  ["lineStopsUrl and vehiclesUrl target route+direction", function() {
    var stops = Mbta.lineStopsUrl("trip/with spaces")
    assert.ok(stops.indexOf("/trips/trip%2Fwith%20spaces?") > 0, stops)
    assert.ok(stops.indexOf("include=stops") > 0, stops)
    assert.ok(stops.indexOf("fields%5Btrip%5D=stops") > 0, stops)
    assert.ok(stops.indexOf("fields%5Bstop%5D=name,parent_station") > 0, stops)
    var vehicles = Mbta.vehiclesUrl("77", 0, "k")
    assert.ok(vehicles.indexOf("/vehicles?") > 0, vehicles)
    assert.ok(vehicles.indexOf("route%5D=77") > 0, vehicles)
    assert.ok(vehicles.indexOf("direction_id%5D=0") > 0, vehicles)
    assert.ok(vehicles.indexOf("include=stop") > 0, vehicles)
    assert.ok(vehicles.indexOf("fields%5Bvehicle%5D=") > 0, vehicles)
    assert.ok(vehicles.indexOf("page%5Blimit%5D=200") > 0, vehicles)
  }],

  ["parseLineStops preserves the API's directional order", function() {
    var stops = Mbta.parseLineStops({
      data: { id: "trip-77", type: "trip", relationships: { stops: { data: [
        { id: "heights" }, { id: "porter" }, { id: "harvard" }
      ] } } },
      included: [
        { id: "heights", type: "stop", attributes: { name: "Arlington Heights" } },
        { id: "porter", type: "stop", attributes: { name: "Porter" } },
        { id: "harvard", type: "stop", attributes: { name: "Harvard" } }
      ]
    })
    assert.deepStrictEqual(stops.map(function(s) { return s.name }),
      ["Arlington Heights", "Porter", "Harvard"])
  }],

  ["parseLineStops collapses rail platforms to parent stations", function() {
    var stops = Mbta.parseLineStops({
      data: { relationships: { stops: { data: [{ id: "70077" }, { id: "70075" }] } } },
      included: [
        { id: "70077", type: "stop", attributes: { name: "Downtown Crossing" }, relationships: {
          parent_station: { data: { id: "place-dwnxg" } }
        } },
        { id: "70075", type: "stop", attributes: { name: "South Station" }, relationships: {
          parent_station: { data: { id: "place-sstat" } }
        } }
      ]
    })
    assert.deepStrictEqual(stops.map(function(s) { return s.id }), ["place-dwnxg", "place-sstat"])
  }],

  ["parseVehicles places stopped and moving trains on the strip", function() {
    var stops = [
      { id: "a", name: "Alewife" },
      { id: "b", name: "Davis" },
      { id: "c", name: "Porter" },
      { id: "d", name: "Harvard" }
    ]
    var vehicles = Mbta.parseVehicles({
      data: [
        { id: "v1", attributes: { current_status: "STOPPED_AT" }, relationships: { stop: { data: { id: "c" } }, trip: { data: { id: "t1" } } } },
        { id: "v2", attributes: { current_status: "IN_TRANSIT_TO" }, relationships: { stop: { data: { id: "d" } }, trip: { data: { id: "t2" } } } },
        { id: "v3", attributes: { current_status: "INCOMING_AT" }, relationships: { stop: { data: { id: "platform-d" } }, trip: { data: { id: "t3" } } } }
      ],
      included: [
        { id: "platform-d", type: "stop", relationships: { parent_station: { data: { id: "d" } } } }
      ]
    }, stops)
    assert.strictEqual(vehicles.length, 3)
    assert.strictEqual(vehicles[0].fraction, 2 / 3)          // stopped at Porter
    assert.strictEqual(vehicles[1].fraction, 2.5 / 3)        // between Porter and Harvard
    assert.strictEqual(vehicles[2].fraction, 2.5 / 3)        // incoming at Harvard
    // Sorted by position along the line.
    for (var i = 1; i < vehicles.length; i++)
      assert.ok(vehicles[i - 1].fraction <= vehicles[i].fraction)
  }],

  ["parseVehicles pins a train approaching the first terminal at stop 0", function() {
    var stops = [{ id: "a", name: "Alewife" }, { id: "b", name: "Davis" }]
    var vehicles = Mbta.parseVehicles({
      data: [
        { id: "v1", attributes: { current_status: "INCOMING_AT" }, relationships: { stop: { data: { id: "a" } }, trip: { data: { id: "t1" } } } }
      ],
      included: []
    }, stops)
    assert.strictEqual(vehicles.length, 1)
    assert.strictEqual(vehicles[0].fraction, 0)
  }],

  ["parseVehicles dedupes per trip and survives empty payloads", function() {
    var stops = [{ id: "a", name: "A" }, { id: "b", name: "B" }]
    var duped = Mbta.parseVehicles({
      data: [
        { id: "v1", attributes: { current_status: "STOPPED_AT" }, relationships: { stop: { data: { id: "a" } }, trip: { data: { id: "t9" } } } },
        { id: "v2", attributes: { current_status: "STOPPED_AT" }, relationships: { stop: { data: { id: "b" } }, trip: { data: { id: "t9" } } } }
      ]
    }, stops)
    assert.strictEqual(duped.length, 1)
    assert.strictEqual(duped[0].fraction, 1)
    assert.deepStrictEqual(Mbta.parseVehicles({ data: [] }, stops), [])
    assert.deepStrictEqual(Mbta.parseVehicles(null, []), [])
  }],

  ["parseAlerts normalizes, scopes entities, and orders by seriousness", function() {
    var alerts = Mbta.parseAlerts({ data: [
      alertPayload("delay", "DELAY", [{ route: "Red", route_type: 1 }], 5),
      alertPayload("closed", "STATION_CLOSURE", [
        { stop: "place-dwnxg", route: "Red", route_type: 1, activities: ["BOARD"] },
        { stop: "place-dwnxg", route: "Red", route_type: 1, activities: ["EXIT"] },
        { stop: "70077", route: "Red", route_type: 1 }], 3),
      alertPayload("elsewhere", "STOP_CLOSURE", [{ stop: "place-davis", route: "Red" }]),
      alertPayload("lift", "DELAY", [{ stop: "place-dwnxg", facility: "804" }]),
      alertPayload("odd", "__proto__", [{ route: "Red" }]),
      { id: "blank", attributes: { header: "", informed_entity: [{ route: "Red" }] } },
      null
    ] }, { stopIds: ["place-dwnxg"] })
    assert.deepStrictEqual(alerts.map(function(a) { return a.id + ":" + a.level }),
      ["closed:severe", "delay:warning", "odd:info"])
    assert.strictEqual(alerts[0].entities.length, 1)
    assert.strictEqual(alerts[0].effectLabel, "Station closed")
    assert.deepStrictEqual(Mbta.parseAlerts(null, {}), [])
  }],

  ["placeAlerts matches rows by route, direction, stop, and trip", function() {
    var board = alertBoard()
    function rowsFor(effect, entity) {
      var alerts = Mbta.parseAlerts({ data: [alertPayload("x", effect, [entity])] },
        { stopIds: ["place-dwnxg", "place-north"] })
      return Object.keys(Mbta.placeAlerts(alerts, board).groups).sort()
    }
    var south = "place-dwnxg|Red|0|Ashmont"
    var north = "place-dwnxg|Red|1|Alewife"
    var rail = "place-north|CR-Lowell|0|Lowell"
    assert.deepStrictEqual(rowsFor("DELAY", { route: "Red", route_type: 1 }), [south, north])
    assert.deepStrictEqual(rowsFor("DELAY", { route: "Red", direction_id: 0 }), [south])
    assert.deepStrictEqual(rowsFor("DELAY", { stop: "place-dwnxg" }), [south, north])
    assert.deepStrictEqual(rowsFor("DELAY", { route: "Red", stop: "place-north" }), [])
    assert.deepStrictEqual(rowsFor("DELAY", { route_type: 2 }), [rail])
    assert.deepStrictEqual(rowsFor("DELAY", { route: "CR-Lowell", trip: "later" }), [rail])
    assert.deepStrictEqual(rowsFor("DELAY", { route: "CR-Lowell", trip: "not-shown" }), [])
    assert.deepStrictEqual(rowsFor("CANCELLATION",
      { route: "CR-Lowell", trip: "gone", direction_id: 0 }), [rail])
    assert.deepStrictEqual(rowsFor("CANCELLATION",
      { route: "CR-Lowell", trip: "gone", direction_id: 1 }), [])
  }],

  ["placeAlerts keeps closed stations and suspended lines visible", function() {
    var alerts = Mbta.parseAlerts({ data: [
      alertPayload("closed", "STATION_CLOSURE", [{ stop: "place-empty", route: "Blue" }]),
      alertPayload("suspended", "SUSPENSION", [{ route: "Orange", route_type: 1 }]),
      alertPayload("detour", "DETOUR", [{ route: "39", route_type: 3 }]),
      alertPayload("fyi", "NOTICE", [{ route: "Red" }])
    ] }, { stopIds: ["place-dwnxg", "place-north", "place-empty"] })
    var placed = Mbta.placeAlerts(alerts, alertBoard())
    assert.deepStrictEqual(Object.keys(placed.groups), [])
    assert.deepStrictEqual(placed.stops["place-empty"].map(function(a) { return a.id }), ["closed"])
    assert.deepStrictEqual(placed.other.map(function(a) { return a.id }), ["suspended"])
    assert.deepStrictEqual(Mbta.placeAlerts(alerts, null).other.length, 2)
  }],

  ["lineAlerts merges sources and limits stop alerts to this trip's stops", function() {
    var routeWide = Mbta.parseAlerts({ data: [
      alertPayload("delay", "DELAY", [{ route: "Red" }]),
      alertPayload("ahead", "STATION_CLOSURE", [{ route: "Red", stop: "place-asmnl" }]),
      alertPayload("branch", "STATION_CLOSURE", [{ route: "Red", stop: "place-brntn" }]),
      alertPayload("fyi", "NOTICE", [{ route: "Red" }])
    ] }, { routeId: "Red" })
    var board = Mbta.parseAlerts({ data: [alertPayload("delay", "DELAY", [{ route: "Red" }])] },
      { stopIds: ["place-dwnxg"] })
    var line = { routeId: "Red", routeType: 1, directionId: 0, tripId: "t1",
      stopId: "place-dwnxg", stops: [{ id: "place-dwnxg" }, { id: "place-asmnl" }] }
    assert.deepStrictEqual(Mbta.lineAlerts(routeWide, board, line).map(function(a) { return a.id }),
      ["ahead", "delay", "fyi"])
    line.routeId = ""
    assert.deepStrictEqual(Mbta.lineAlerts(routeWide, board, line), [])
  }],

  ["oversized names, labels and ids are cut before the views lay them out", function() {
    var huge = new Array(100001).join("W")
    assert.ok(Mbta.routeBadgeLabel({ id: "R", attributes: { short_name: huge } }).length <= 12)
    assert.ok(Mbta.routeBadgeLabel({ id: huge }).length <= 12)
    var names = Mbta.parentStationMap(Mbta.indexIncluded([
      { type: "stop", id: "street", attributes: { name: huge } },
      { type: "stop", id: "70078", attributes: { name: huge },
        relationships: { parent_station: { data: { id: "place-dwnxg" } } } }]))
    assert.strictEqual(names.street.length, 160)
    assert.strictEqual(names["place-dwnxg"].length, 160)
    var vehicles = Mbta.parseVehicles({ data: [{ id: huge,
      attributes: { current_status: "STOPPED_AT", label: huge },
      relationships: { stop: { data: { id: "s" } } } }] }, [{ id: "s", name: "S" }])
    assert.ok(vehicles[0].label.length <= 24 && vehicles[0].id.length <= 80)
    var stops = Mbta.parseLineStops({ data: { relationships: { stops: { data: [{ id: huge }] } } },
      included: [{ type: "stop", id: huge, attributes: { name: "S" } }] })
    assert.strictEqual(stops[0].id.length, 80)
  }],

  ["one response cannot flood the board with rows or alert entities", function() {
    var now = Date.UTC(2026, 11, 24, 12)
    var payload = { data: [], included: [] }
    for (var i = 0; i < 200; i++) {
      payload.data.push({ type: "prediction", id: "p" + i,
        attributes: { departure_time: new Date(now + (i + 1) * 1000).toISOString(), direction_id: 0 },
        relationships: { route: { data: { id: "R" } }, trip: { data: { id: "t" + i } },
          stop: { data: { id: "place-dwnxg" } } } })
      payload.included.push({ type: "trip", id: "t" + i, attributes: { headsign: "h" + i } })
    }
    var groups = Mbta.buildBoard(Mbta.collectRows(payload, now, true),
      Mbta.indexIncluded(payload.included), ["place-dwnxg"], now, 3).stops[0].groups
    assert.strictEqual(groups.length, 60)
    assert.strictEqual(groups[0].headsign, "h0")
    var alerts = []
    for (var a = 0; a < 30; a++) {
      var entities = []
      for (var e = 0; e < 70; e++) entities.push({ route: "R", trip: "z" + e })
      alerts.push(alertPayload("a" + a, "DELAY", entities))
    }
    var kept = Mbta.parseAlerts({ data: alerts }, { stopIds: ["place-dwnxg"] })
    assert.strictEqual(kept.reduce(function(sum, alert) { return sum + alert.entities.length }, 0), 1000)
  }]
]

console.log("mbta-test:")
run(cases)
