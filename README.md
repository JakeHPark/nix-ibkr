# nix-ibkr

Nix flake providing FHS-environment launchers for Interactive Brokers'
proprietary Linux clients: **IBKR Desktop** (ntws) and **Trader Workstation**
(TWS).

This is a fork of [brandondtb/ibkr-nix](https://github.com/brandondtb/ibkr-nix).
It keeps the original FHS launchers and graphics workarounds. It replaces the
Home Manager module with a NixOS module that installs the launchers system-wide.
The separate `ibkr-desktop-install` and `tws-install` wrappers have been removed.
Run `ibkr-desktop` or `tws` directly. Each launcher opens the installer when its
app is missing and starts the app after setup.

## Packages

| Package | Purpose |
|---|---|
| `ibkr-desktop` | Installs IBKR Desktop on first launch, then opens it |
| `tws` | Installs Trader Workstation on first launch, then opens it |

## System-wide installation

Add the flake input:

```nix
inputs.nix-ibkr.url = "github:JakeHPark/nix-ibkr";
```

In a NixOS module with `inputs` in scope:

```nix
{
  imports = [ inputs.nix-ibkr.nixosModules.default ];

  programs.ibkr = {
    enable = true;
    desktop.enable = true; # default
    tws.enable = false; # enable to install the TWS launcher
  };
}
```

If you used the original Home Manager module, remove that import and move
your `programs.ibkr` settings to the NixOS configuration.

### Run without installing the launcher

```sh
nix run github:JakeHPark/nix-ibkr
nix run github:JakeHPark/nix-ibkr#tws
```

## First run and updates

Launch either app from the menu or run `ibkr-desktop` or `tws` in a graphical
session. If the launcher cannot find an existing installation, it downloads
IBKR's graphical installer. Use `~/ntws` for IBKR Desktop and the default
location under `~/Jts` for Trader Workstation. After you finish the wizard,
the launcher opens the app. Each user has a separate installation, and IBKR
manages its own app updates.

If IBKR Desktop's updater leaves the launcher executable missing, starting
`ibkr-desktop` again offers setup. Update logs are under
`~/ntws/.install4j/updater.log`.

## Environment notes (why the wrappers look the way they do)

- **X11/XWayland required.** IBKR Desktop bundles its own Qt without a
  wayland plugin, so the launcher forces `QT_QPA_PLATFORM=xcb`. TWS is
  Swing and needs an X display too.
- **EGL instead of GLX.** On NVIDIA and hybrid systems, GLX context
  creation via glvnd is fragile (a driver userspace/kernel mismatch makes it
  fail outright); the launcher points glvnd's EGL vendor dir at the host
  driver and forces Qt's xcb-EGL integration. Both cover nvidia and mesa.
  Disable via `programs.ibkr.desktop.gpuWorkarounds = false` if unwanted.
- **Qt Quick render loop and QtWebEngine GPU flags.** Under XWayland +
  `xcb_egl`, Qt Quick's default `threaded` render loop can lose VSync pacing
  and stutter, so the launcher defaults to `QSG_RENDER_LOOP=basic` (override
  via env if desired). It also passes `--ignore-gpu-blocklist` and
  `--enable-gpu-rasterization` (plus `--enable-zero-copy` on non-NVIDIA
  systems) to QtWebEngine so embedded charts don't fall back to software
  rasterization.
- **JVM GC tuning (`~/ntws/ntws.vmoptions`).** IBKR Desktop defaults to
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
