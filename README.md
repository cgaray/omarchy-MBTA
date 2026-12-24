# MBTA for Omarchy

Live MBTA departure times in the Omarchy bar. A `T` badge with the next
departure across your stations; click it for a full departure board — subway,
Silver Line, bus, commuter rail, and ferry, with real-time countdowns and the
MBTA's official route colors.

![The departure board for two stations, with the Red Line to Ashmont open beside it](preview.png)

## Install

```sh
omarchy plugin add https://github.com/cgaray/omarchy-MBTA.git --enable
```

Update to the latest version with:

```sh
omarchy plugin update io.github.cgaray.omarchy-mbta
```

### Moving from 1.3.1 or earlier

Version 1.4.0 changed the plugin's ID from `io.github.cgaray.mbta` to
`io.github.cgaray.omarchy-mbta`. Omarchy keeps a widget's settings and bar
position under its ID, so an older install drops off the bar after updating.
These commands move it over with everything intact:

```sh
omarchy plugin update io.github.cgaray.mbta
mv ~/.config/omarchy/plugins/io.github.cgaray.mbta \
   ~/.config/omarchy/plugins/io.github.cgaray.omarchy-mbta
sed -i.bak --follow-symlinks \
  's/"io\.github\.cgaray\.mbta"/"io.github.cgaray.omarchy-mbta"/g' \
  ~/.config/omarchy/shell.json
omarchy-restart-shell
```

The previous settings stay in `shell.json.bak`, beside the real file if yours is a
link into your dotfiles. Delete that copy once the widget is back, since it
includes your saved address. Any keybinding that calls
`omarchy-shell io.github.cgaray.mbta` needs the new ID too.

## Usage

- **Bar pill** shows the next departure at any configured stop, or the exact
  station and destination row pinned from the panel. Middle/right click forces
  a refresh.
- **Click the pill** to open the board: departures grouped per station and
  route/direction. Selecting a row opens a scrollable stop-order strip with
  live vehicle markers; tap a marker for that vehicle's label and position.
- **Service alerts** mark affected rows with a `!`: red when service is missing
  (suspension, shuttle, cancellation, closure), yellow when it is degraded
  (delay, detour, schedule change). Open the row to read the MBTA's notice.
  Closed stations and suspended lines with no departures left get a notice on
  the board itself.
- **Pin to bar** in the line pane makes that station and destination feed the bar
  countdown until it is unpinned.
- **Stations** opens the picker:
  - *By name* — search every station in the system ("Davis", "North Station").
    Bus stops that share a name, usually opposite sides of a street, show their
    stop number.
  - *Near address* — type your address, place, or raw `lat,lon`, set a radius in
    km, and hit **Find**. When several places match the name, candidates are
    listed so you can pick the right one. The location is saved for future
    sessions; **⌖ Saved** reuses it without retyping. The first search asks
    before anything is sent.
- Selected stations persist in shell.json (per-widget settings) and survive
  restarts.

Late at night, when real-time predictions go quiet, the board falls back to
scheduled times and says so in the footer.

Keyboard: `Esc` closes (clears the search field first), `Tab` switches panels,
and `↑`/`↓`+`Enter` select results in the name picker.

## Configure

Everything lives in the widget's settings entry:

```sh
omarchy bar move io.github.cgaray.omarchy-mbta --section right
```

| Setting | Default | What it does |
| --- | --- | --- |
| `stopIds` | Downtown Boston five | Stations on the board (the picker edits this) |
| `refreshSec` | 60 | Prediction fetch interval (60–300s) |
| `perGroupCap` | 3 | Countdown chips kept per route/direction row |
| `scheduleFallback` | true | Show scheduled times when predictions are empty |
| `pinnedLine` | empty | Internal station/line selection set by the panel's Pin control |
| `lastAddress` | empty | Your saved address, place, or coordinates for nearby stations |
| `shareLocation` | false | Whether nearby search may send your location out (the panel asks) |

The plugin uses anonymous MBTA access and does not store API credentials.

> **Your saved address is not encrypted.** The last address, place, or
> coordinates you searched near is kept as plain text (`lastAddress`) in
> Omarchy's `shell.json`. If you publish or sync your dotfiles, delete
> that value first.
>
> **Nearby search shares your location, with your permission.** Addresses and
> place names go to OpenStreetMap's Nominatim service to be turned into
> coordinates, and the coordinates go to the MBTA to find nearby stops. The
> panel asks before the first search and sends nothing until you choose
> **Allow**, which covers later searches too. Set `shareLocation` to false to be
> asked again.

## IPC

```sh
omarchy-shell io.github.cgaray.omarchy-mbta toggle     # open/close the panel
omarchy-shell io.github.cgaray.omarchy-mbta refresh    # force a fetch
omarchy-shell io.github.cgaray.omarchy-mbta status     # JSON summary of the board
omarchy-shell shell summon io.github.cgaray.omarchy-mbta '{}'
```

## Data sources

- [MBTA V3 API](https://www.mbta.com/developers/v3-api) — predictions,
  schedules, stops, nearby search, trips, vehicles, and service alerts. No key required for
  light use.
- [OpenStreetMap Nominatim](https://nominatim.org/) — address → coordinates
  for the "near address" flow (sends an identifying User-Agent).

Predictions are requested at startup and every 60–300 seconds (60 seconds by
default). Empty predictions may use a schedule response cached for five
minutes. A visible line view requests vehicles every 60 seconds; polling stops
when the panel or line view is hidden. All polling pauses while the screen is
locked and resumes with a fresh fetch when you unlock. Service alerts are requested alongside
those refreshes, after departures, and cached for three minutes. All MBTA requests share a conservative
rolling budget of 12 requests per minute, below the anonymous API limit of 20;
throttled line details retry without sending additional requests.
Address requests only occur after the corresponding user action.

The plugin writes in two places:

- Omarchy's widget settings keep your selected stop IDs, optional pinned line,
  picker mode, radius, saved location, and sharing choice.
- `omarchy-mbta-api-rate.json` in `$XDG_RUNTIME_DIR` holds recent request times
  so the budget above is shared. It never contains stations or addresses, and
  the system clears it when you log out.

Runtime dependencies: the system Python 3 (`/usr/bin/python3`) and its standard
library. Network responses are
fetched through the bundled allowlisted adapter with endpoint-specific byte
and time limits.

## Development

The repo is the plugin; sync it into place after edits:

```sh
./dev-sync.sh          # rsync into ~/.config/omarchy/plugins/io.github.cgaray.omarchy-mbta
omarchy-restart-shell  # cold reload, if the automatic plugin reload is not enough
journalctl --user -t omarchy-shell   # plugin QML errors land here
./tests/run.sh         # node tests + contract checks + qmllint
omarchy plugin validate .   # Omarchy's own manifest checks
```

## Remove

```sh
omarchy plugin remove io.github.cgaray.omarchy-mbta
```

Removing the plugin may leave its widget settings in Omarchy's `shell.json`.
Delete the widget's `lastAddress` and `pinnedLine` values there if you want them
gone. The request-time file disappears when you log out.

## License

MIT — see [LICENSE](LICENSE).
