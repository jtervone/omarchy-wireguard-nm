# omarchy-wireguard-nm

WireGuard connections from NetworkManager in the [Omarchy](https://omarchy.org) bar, styled like the built-in Wi-Fi panel.

![WireGuard panel](preview.png)

- Bar icon lights up while any WireGuard tunnel is up; the tooltip names it.
- Click it for a panel listing every WireGuard profile NetworkManager knows, each with its own switch.
- Click a row (or press Enter) to bring that tunnel up or down. Failures show NetworkManager's reason inline.
- Follows `nmcli monitor`, so tunnels toggled elsewhere show up immediately. One `nmcli monitor` process runs in the background for as long as the widget is on the bar, shared by the widgets on every screen; if it keeps exiting, the plugin retries with a growing delay and stops after five failures until it reloads.
- Keyboard: `j`/`k` or arrows to move, `Enter` to toggle, `r` to refresh, `Esc` to close, `Tab` to the next panel. As in Omarchy's built-in panels, the first arrow or `j`/`k` press shows the cursor, and `Enter` acts once it is shown.
- English and Finnish; follows the Omarchy language setting.

Unlike `wg-quick`-based tools, this manages the profiles NetworkManager already has, so tunnels imported with `nmcli` work as they are.

## Requirements

- Omarchy 4 (the Quickshell bar)
- NetworkManager, with `nmcli` on the `PATH` (installed with Omarchy)
- At least one NetworkManager WireGuard profile (see below)

There are no other dependencies: the plugin is QML only and calls `nmcli` for everything. It does not need `wireguard-tools` or `wg-quick`, and never reads or stores keys.

## Install

```bash
omarchy plugin add https://github.com/jtervone/omarchy-wireguard-nm --enable
```

Without `--enable`, enable it later with `omarchy plugin enable jtervone.wireguard-nm`.

## Remove

```bash
omarchy plugin remove jtervone.wireguard-nm
```

This takes the widget off the bar and deletes the plugin folder. Your WireGuard profiles stay in NetworkManager untouched.

## Adding a tunnel

```bash
nmcli connection import type wireguard file ~/path/to/wg0.conf
```

It appears in the panel right away. To keep a tunnel off until you switch it on:

```bash
nmcli connection modify wg0 connection.autoconnect no
```

If the tunnel only routes some networks (split tunnel), leave out the `DNS =` line from the `.conf`, or NetworkManager sends every DNS lookup into the tunnel and nothing resolves.

## Development

```bash
node --test tests/
```

The tests cover the `nmcli` parsing in `Model.js`, including markup-shaped names and translated error output.

## License

MIT
