# nix-ibkr

Nix flake providing FHS-environment launchers for Interactive Brokers'
proprietary Linux clients **IBKR Desktop** (ntws) and **Trader Workstation**
(TWS), plus pinned packages for **IB Gateway** and the **Client Portal Gateway**.

## How this fork differs

This fork builds on brandondtb's [original](https://github.com/brandondtb/ibkr-nix) launchers and graphics fixes.

- **System-wide launchers.** Brandon's setup uses Home Manager. This fork
  lets you add the launchers through a Nixpkgs overlay or enable applications
  through the NixOS module. IBKR Desktop and TWS still download a copy of the
  app for each user.
- **One launcher per app.** Brandon's version uses separate
  `ibkr-desktop-install` and `tws-install` commands. In this fork, open the app
  from your application menu or run `ibkr-desktop` or `tws`. The same launcher
  handles first-time setup and opens the app when it's ready. It also keeps
  IBKR from adding a second copy of the app to your menu.
- **Apps live under your local data directory.** New installs normally go
  under `~/.local/share/ibkr`. The launchers can still use existing installs
  in `~/ntws` and `~/Jts`.
- **IB Gateway packages.** This fork adds Stable and Latest packages for
  Gateway and checks both channels for new versions automatically. It also
  includes Client Portal Gateway.

## Packages

| Package | Purpose |
|---|---|
| `ibkr-desktop` | Installs IBKR Desktop on first launch, then opens it |
| `ibkr-tws` | Provides the `tws` command, which installs Trader Workstation on first launch and opens it |
| `ib-gateway` | Pinned IB Gateway Stable offline build |
| `ib-gateway-latest` | Pinned IB Gateway Latest offline build |
| `ibkr-client-portal-gateway` | Client Portal Gateway for the IBKR Web API, used by apps such as [Opentern](https://github.com/ahaan-shah/opentern) |

## System-wide installation

Add the flake input:

```nix
inputs.nix-ibkr.url = "github:JakeHPark/nix-ibkr";
```

### Install individual packages

Add the overlay in a NixOS module with `inputs` and `pkgs` in scope. Select the
packages you want in `environment.systemPackages`.

```nix
{
  nixpkgs.overlays = [ inputs.nix-ibkr.overlays.default ];
  environment.systemPackages = [
    pkgs.ibkr-desktop
    pkgs.ibkr-tws
    pkgs.ib-gateway
    # pkgs.ib-gateway-latest
    pkgs.ibkr-client-portal-gateway
  ];
}
```

### NixOS module

Import `nixosModules.default` once to enable IBKR Desktop, IB Gateway, or both.
The module works without adding the overlay.

#### IBKR Desktop

```nix
{
  imports = [ inputs.nix-ibkr.nixosModules.default ];
  programs.ibkr-desktop = {
    enable = true;
    gpuWorkarounds = true; # default
  };
}
```

Set `programs.ibkr-desktop.package` to use a custom IBKR Desktop launcher.
`gpuWorkarounds` configures the module's default launcher. A custom package
is installed as supplied.

If IBKR Desktop shows a black window after the splash screen, try
`programs.ibkr-desktop.softwareRendering = true;`. The default launcher
then uses Mesa software rendering. This can help when the NVIDIA graphics
path produces a blank login screen.

#### IB Gateway

Enabling this module installs Stable and opens both API ports by default. If you're
only going to access Gateway from the same machine, you can just add
`pkgs.ib-gateway` to `environment.systemPackages` instead of bothering with this
module.

```nix
{
  programs.ib-gateway = {
    enable = true;
    livePort = 4001;
    paperPort = 4002;
    openFirewall = true;
  };
}
```

To select Latest, add the overlay and set the package in a module with
`inputs` and `pkgs` in scope:

```nix
nixpkgs.overlays = [ inputs.nix-ibkr.overlays.default ];
programs.ib-gateway.package = pkgs.ib-gateway-latest;
```

Set `openFirewall = false` if your API clients connect from the same machine
over `127.0.0.1`. For clients on another machine, configure remote access and
trusted client IPs in Gateway's API settings. The module manages firewall
rules. Set the Socket Port in Gateway and point your client at that same port.
Gateway defaults to TCP 4001 for live sessions and TCP 4002 for paper sessions.
[IBKR API configuration](https://www.interactivebrokers.com/campus/trading-lessons/installing-configuring-tws-for-the-api/)

### Migrating from previous modules

Replace `programs.ibkr.enable` and `programs.ibkr.desktop.enable` with
`programs.ibkr-desktop.enable`. Replace `programs.ibkr.desktop.gpuWorkarounds` with
`programs.ibkr-desktop.gpuWorkarounds`. Replace `programs.ibkr.tws.enable`
with `pkgs.ibkr-tws` in `environment.systemPackages` and add the overlay.

### Run without installing the launcher

```sh
nix run github:JakeHPark/nix-ibkr
nix run github:JakeHPark/nix-ibkr#ibkr-tws
nix run github:JakeHPark/nix-ibkr#ib-gateway
nix run github:JakeHPark/nix-ibkr#ib-gateway-latest
```

## Client Portal Gateway

Run the gateway in a terminal and leave it running.

```sh
nix run github:JakeHPark/nix-ibkr#ibkr-client-portal-gateway
```

For a system-wide installation, add `pkgs.ibkr-client-portal-gateway` to
`environment.systemPackages` using the overlay, allow it in your Nixpkgs
unfree-package configuration, and run `ibkr-client-portal-gateway`.

Open `https://localhost:5000` in your browser and sign in. The gateway ships a
self-signed certificate, so a warning at that local address is expected.

The package defaults to allowing only local requests. Logs are stored under
`$XDG_STATE_HOME/ibkr-client-portal-gateway/logs`, which defaults to
`~/.local/state/ibkr-client-portal-gateway/logs`. IBKR requires a browser login
each day and allows one active brokerage session per username.
[Client Portal Gateway FAQ](https://www.interactivebrokers.com/docs/web-api/authentication/cpgw/client-portal-gateway-faq) · [IBKR session documentation](https://www.interactivebrokers.com/docs/web-api/authentication/sessions)

GitHub Actions checks IBKR's Client Portal Gateway archive every 30 minutes.
When the ZIP changes, it reads the build date from the archive, updates the
hash, and builds the package before publishing the new pin.

## First run and updates

Launch either app from the menu or run `ibkr-desktop` or `tws` in a graphical
session. If the launcher cannot find an existing installation, it downloads
IBKR's installer. Menu launches show a download notification, and terminal
launches show a download progress bar. The installer opens its progress
window after the download, then the launcher opens the app. Each user has a
separate installation, and IBKR manages its own app updates.

Use the IBKR Desktop or Trader Workstation entry in your application menu.
These entries start the apps with the settings they need on NixOS. The
launchers stop IBKR from adding a second menu entry. When you open an app,
its launcher also removes old IBKR shortcuts to that same copy of the app
from your menu and desktop.

New installations go under `$XDG_DATA_HOME/ibkr`.

| App | Default install directory |
|---|---|
| IBKR Desktop | `~/.local/share/ibkr/ntws` |
| Trader Workstation | `~/.local/share/ibkr/tws` |

The launchers still detect older installs in `~/ntws` and `~/Jts` and use them
in place. If both locations contain the same app, the XDG location takes
precedence. A nonempty, absolute `XDG_DATA_HOME` overrides `~/.local/share`.

For IBKR Desktop installed under `$XDG_DATA_HOME/ibkr/ntws`, the launcher
stores settings and logs in `$XDG_DATA_HOME/ibkr/ntws-settings`. On first
launch with the new layout, it copies existing settings from `~/ntws` if that
folder contains only app data. TWS installed by the flake stores its settings
and logs in `$XDG_DATA_HOME/ibkr/Jts` (normally `~/.local/share/ibkr/Jts`).
On first launch, it copies settings from `~/Jts` if that folder contains
app data only. Your original folders stay available as backups.

If IBKR Desktop's updater leaves the launcher executable missing, starting
`ibkr-desktop` again runs setup. Look for `.install4j/updater.log` in the
installation directory.

## IB Gateway releases

Choose `pkgs.ib-gateway` for Stable or `pkgs.ib-gateway-latest` for Latest.
The Gateway packages are proprietary. Allow the selected package in your
NixOS Nixpkgs unfree-package configuration.

Both packages unpack the official standalone distributions into the Nix store
at build time. GitHub Actions checks the two upstream channels every 30 minutes,
pins the new version and SHA-256 when either changes, and builds both packages
before publishing the update. Update your `nix-ibkr` flake input to get a newer
Gateway version.

IBKR publishes moving channel URLs. A historical pin may require the Nix
store to already have the matching installer or built package after IBKR
replaces the download. The hash prevents a newer installer from silently
replacing the pinned one.

## Environment notes (why the wrappers look the way they do)

- **Launching from `/etc`.** Both launchers switch to your home directory
  before entering the FHS environment, which exposes only selected host
  paths under `/etc`. Launches from other directories keep their working
  directory.
- **X11/XWayland required.** IBKR Desktop bundles its own Qt without a
  wayland plugin, so the launcher forces `QT_QPA_PLATFORM=xcb`. TWS is
  Swing and needs an X display too.
- **EGL instead of GLX.** On NVIDIA and hybrid systems, GLX context
  creation via glvnd is fragile (a driver userspace/kernel mismatch makes it
  fail outright); the launcher points glvnd's EGL vendor dir at the host
  driver and forces Qt's xcb-EGL integration. Both cover nvidia and mesa.
  Disable via `programs.ibkr-desktop.gpuWorkarounds = false` if unwanted.
- **Qt Quick render loop and QtWebEngine GPU flags.** Under XWayland +
  `xcb_egl`, Qt Quick's default `threaded` render loop can lose VSync pacing
  and stutter, so the launcher defaults to `QSG_RENDER_LOOP=basic` (override
  via env if desired). It also passes `--ignore-gpu-blocklist` and
  `--enable-gpu-rasterization` (plus `--enable-zero-copy` on non-NVIDIA
  systems) to QtWebEngine so embedded charts don't fall back to software
  rasterization.
- **JVM GC tuning.** In the IBKR Desktop installation directory,
  `ntws.vmoptions` defaults to
  `-XX:+UseParallelGC` (stop-the-world) and `-Xmx3g`, which can cause
  periodic UI stutters. On the bundled Java 25 JRE, replacing
  `-XX:+UseParallelGC` with `-XX:+UseZGC` and placing `-Xmx6g` below
  `### keep on update` noticeably reduces frame hitches.
- **Source Sans 3.** The IBKR Desktop installer bundles only Regular and
  Semibold of its UI font; every other style resolves through fontconfig.
  The launcher injects a `FONTCONFIG_FILE` that layers the full family (by
  store path -- avoids stale shared fontconfig caches for `/usr/share/fonts`
  from other FHS envs) on top of the host configuration.
- **TWS text rendering on Wayland sessions.** Under some Wayland compositors
  (observed with KDE Plasma 6 + XWayland), all Java/Swing apps -- not just
  TWS -- render bilevel (aliased) text. This is a JDK-level issue outside
  the wrapper's control; TWS in an X11 session renders normally.

## Requirements

- x86_64-linux
- A graphical session (X11, or Wayland with XWayland)

## License

The nix expressions in this repository are MIT licensed. The Interactive
Brokers software they wrap is proprietary and subject to IBKR's terms; it is
downloaded at install time, never redistributed here.

The IBKR Desktop and TWS shortcut icons come from their official installers.
