# FHS environment wrappers for Interactive Brokers' proprietary Linux clients.
#
# Both apps are installed by IBKR's install4j installers under the user's
# XDG data directory and manage their own updates,
# so these wrappers deliberately only provide the runtime environment --
# they never need rebuilding when IBKR ships a new version.
#
# gpuWorkarounds covers two EGL/GLX fixes needed on NVIDIA and hybrid
# NVIDIA+AMD systems; they are harmless elsewhere but can be disabled if
# they ever interfere with a working single-vendor setup.
{
  pkgs,
  gpuWorkarounds ? true,
  softwareRendering ? false,
}:

let
  inherit (pkgs.lib) optionalString;

  targetPkgs =
    p: with p; [
      # X11
      libx11
      libxext
      libxi
      libxrender
      libxtst
      libxxf86vm
      libxcomposite
      libxdamage
      libxfixes
      libxrandr
      libxcb
      xcb-util-cursor
      xcbutilimage
      xcbutilkeysyms
      xcbutilrenderutil
      xcbutilwm
      libxkbfile

      # Graphics
      mesa
      libgbm
      cairo
      pango
      gdk-pixbuf
      gtk3

      # Browser (JxBrowser / Chromium)
      nss
      nspr
      cups
      dbus
      libdrm
      expat
      libxkbcommon
      libxshmfence

      # Text / fonts
      freetype
      fontconfig
      glib
      dejavu_fonts
      liberation_ttf

      # Audio
      alsa-lib
      pulseaudio

      # Accessibility
      at-spi2-core
      at-spi2-atk
      atk

      # Runtime
      gcc-unwrapped.lib
      glibc
      zlib
      zstd
      libglvnd
      krb5
      systemd
    ];

  # The sandbox binds the host's /etc/fonts (buildFHSEnv explicitly skips the
  # FHS env's own /etc/fonts), and NixOS's generated fonts.conf has no
  # /usr/share/fonts dir entry -- so fonts placed in the env via targetPkgs
  # are invisible. Worse, ~/.cache/fontconfig (shared with the host) holds
  # stale caches for /usr/share/fonts from *other* FHS envs, and store paths'
  # epoch mtimes make them look forever-valid. Referencing the font package's
  # unique store path avoids both problems: it is visible in the sandbox (/nix
  # is bound) and no foreign cache entry can exist for it.
  #
  # IBKR Desktop's UI font is Source Sans 3, but the installer only bundles
  # Regular + Semibold into its settings directory. Qt asks fontconfig for every other
  # style (bold/italic/light), and without the family installed it falls back
  # to whatever the host default is -- visibly different metrics.
  fontConf = pkgs.writeText "ibkr-fonts.conf" ''
    <?xml version="1.0"?>
    <!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
    <fontconfig>
      <include>/etc/fonts/fonts.conf</include>
      <dir>${pkgs.source-sans}/share/fonts</dir>
    </fontconfig>
  '';

  # install4j registers menu entries separately from desktop shortcuts.
  # Keep the shim on the client's PATH so its updater uses it too.
  desktopMenu =
    executable:
    pkgs.writeShellScriptBin "xdg-desktop-menu" ''
      if [ "''${1:-}" = install ]; then
        for arg in "$@"; do
          case "''${arg##*/}" in
            install4j_*-${executable}.desktop) exit 0 ;;
          esac
        done
      fi
      exec ${pkgs.xdg-utils}/bin/xdg-desktop-menu "$@"
    '';

  removeVendorShortcuts =
    executable: app:
    ''
      desktopDir=$(${pkgs.xdg-user-dirs}/bin/xdg-user-dir DESKTOP) || desktopDir="$HOME/Desktop"
      for shortcut in "$dataHome"/applications/install4j_*-${executable}.desktop \
        "$HOME"/.local/share/applications/install4j_*-${executable}.desktop \
        "$desktopDir/${app}"*.desktop "$HOME/Desktop/${app}"*.desktop; do
        [ -f "$shortcut" ] || continue
        # An old shortcut must point directly to the app, outside the Nix wrapper.
        while IFS= read -r line; do
          case "$line" in
            "Exec=\"$client\""|"Exec=\"$client\" "*|"Exec=$client"|"Exec=$client "*)
              rm -f -- "$shortcut" || true
              break
              ;;
          esac
        done < "$shortcut"
      done
    '';

  clientTargetPkgs =
    p:
    targetPkgs p
    ++ [
      p.curl
      p.libnotify
      p.util-linux
    ];

  # buildFHSEnv passes the host working directory to Bubblewrap, but exposes
  # only selected entries from the host's /etc.
  useHomeFromEtc = ''
    case "$(pwd -P)" in
      /etc | /etc/*) cd -- "$HOME" || exit 1 ;;
    esac
  '';

  firstRun =
    {
      command,
      app,
      directory,
      installerUrl,
      installerArgs ? [ ],
      configureInstaller ? "",
    }:
    ''
      set -e

      case "''${XDG_DATA_HOME:-}" in
        /*) dataHome="$XDG_DATA_HOME" ;;
        *) dataHome="$HOME/.local/share" ;;
      esac
      INSTALL_DIR="$dataHome/ibkr/${directory}"

      notifySetup() {
        if [ ! -t 2 ]; then
          notify-send --app-name "${app}" "${app}" "$1" >/dev/null 2>&1 || true
        fi
      }

      reportSetupFailure() {
        printf '%s\n' "$1" >&2
        notifySetup "$1"
      }

      initializeSettings() {
        local destination="$1" legacy="$2" lock
        lock="''${destination%/*}/.''${destination##*/}.lock"
        if [ ! -d "$destination" ]; then
          (
            flock -x 9
            if [ ! -d "$destination" ]; then
              stagedSettings=$(mktemp -d "$destination.XXXXXX")
              trap 'rm -rf -- "$stagedSettings"' EXIT
              if [ -d "$legacy" ]; then
                shopt -s dotglob nullglob
                for entry in "$legacy"/*; do
                  case "$entry" in
                    *.session) continue ;;
                  esac
                  cp -a -- "$entry" "$stagedSettings/"
                done
              fi
              mv -T -- "$stagedSettings" "$destination"
            fi
          ) 9>"$lock"
        fi
      }

      client=$(findClient)
      if [ -z "$client" ]; then
        if [ -z "''${DISPLAY:-}" ]; then
          echo "Start ${command} from an X11 or XWayland graphical session to install ${app}." >&2
          exit 1
        fi

        stateDir="''${XDG_STATE_HOME:-$HOME/.local/state}/${command}"
        mkdir -p -- "$stateDir"
        (
          flock -x 9
          # Another launcher may have completed setup while we waited.
          if [ -n "$(findClient)" ]; then
            exit 0
          fi

          installerDir=$(mktemp -d)
          trap 'rm -rf -- "$installerDir"' EXIT
          installer="$installerDir/installer.sh"
          echo "Downloading the ${app} installer..."
          if [ -t 2 ]; then
            progress=--progress-bar
          else
            progress=--silent
            notifySetup "Downloading the installer. A setup window will open when the download finishes."
          fi
          if ! curl "$progress" --fail --show-error --location --proto '=https' --proto-redir '=https' \
            --output "$installer" "${installerUrl}"; then
            reportSetupFailure "The installer download failed. Run ${command} again from a terminal to retry."
            exit 1
          fi
          chmod +x -- "$installer"
          mkdir -p -- "$(dirname -- "$INSTALL_DIR")"
          ${configureInstaller}
          if ! "$installer" -q -dir "$INSTALL_DIR" -splash "Installing ${app}" -alerts ${pkgs.lib.escapeShellArgs installerArgs} 9>&-; then
            reportSetupFailure "${app} setup did not complete. Run ${command} again from a terminal to retry."
            exit 1
          fi
        ) 9>"$stateDir/install.lock"

        client=$(findClient)
        if [ -z "$client" ]; then
          reportSetupFailure "${app} was not found under $INSTALL_DIR after setup. Run ${command} again from a terminal to retry."
          exit 1
        fi
      fi
    '';

  # Use absolute icon paths so cached theme lookups cannot hide the launchers' icons.
  ibkrDesktopIcon = ../assets/ibkr-desktop.png;
  twsIcon = ../assets/tws.png;

  ibkrDesktopItem = pkgs.makeDesktopItem {
    name = "ibkr-desktop";
    desktopName = "IBKR Desktop";
    comment = "Interactive Brokers desktop trading platform";
    exec = "ibkr-desktop";
    icon = "${ibkrDesktopIcon}";
    startupWMClass = "IBKR Desktop";
    terminal = false;
    type = "Application";
    categories = [
      "Office"
      "Finance"
    ];
  };

  twsDesktopItem = pkgs.makeDesktopItem {
    name = "tws";
    desktopName = "IB Trader Workstation";
    comment = "Interactive Brokers trading platform";
    exec = "tws";
    icon = "${twsIcon}";
    startupWMClass = "install4j-jclient-LoginFrame";
    terminal = false;
    type = "Application";
    categories = [
      "Office"
      "Finance"
    ];
  };
in
(import ./gateway.nix {
  inherit
    pkgs
    targetPkgs
    useHomeFromEtc
    fontConf
    ;
})
// {
  ibkr-tws = pkgs.buildFHSEnv {
    name = "ibkr-tws";
    executableName = "tws";
    targetPkgs = clientTargetPkgs;
    extraPreBwrapCmds = useHomeFromEtc;
    runScript = pkgs.writeShellScript "tws-launcher" ''
      export PATH="${desktopMenu "tws"}/bin:$PATH"

      findTwsIn() {
        local directory="$1" candidate latest
        latest=$(
          for candidate in "$directory"/[0-9]*/tws; do
            if [ -f "$candidate" ] && [ -x "$candidate" ]; then
              printf '%s\n' "$candidate"
            fi
          done | sort -V | tail -n 1
        )
        if [ -n "$latest" ]; then
          printf '%s\n' "$latest"
        elif [ -f "$directory/tws" ] && [ -x "$directory/tws" ]; then
          printf '%s\n' "$directory/tws"
        fi
      }

      findClient() {
        local managed
        managed=$(findTwsIn "$INSTALL_DIR")
        if [ -n "$managed" ]; then
          printf '%s\n' "$managed"
        else
          findTwsIn "$HOME/Jts"
        fi
      }

      prepareTwsSettings() {
        local legacy="$HOME/Jts"
        if [ -n "$(findTwsIn "$legacy")" ]; then
          legacy=""
        fi
        initializeSettings "$dataHome/ibkr/Jts" "$legacy"
      }

      ${firstRun {
        command = "tws";
        app = "Trader Workstation";
        directory = "tws";
        configureInstaller = ''
          prepareTwsSettings
          # Install4j creates Jts under HOME before TWS starts.
          export XAUTHORITY="''${XAUTHORITY:-$HOME/.Xauthority}"
          export HOME="$dataHome/ibkr"
        '';
        installerUrl = "https://download2.interactivebrokers.com/installers/tws/latest-standalone/tws-latest-standalone-linux-x64.sh";
      }}

      ${removeVendorShortcuts "tws" "Trader Workstation"}

      export FONTCONFIG_FILE=${fontConf}
      export _JAVA_OPTIONS="''${_JAVA_OPTIONS:-} -Dawt.useSystemAAFontSettings=on -Dswing.aatext=true"
      case "$client" in
        "$INSTALL_DIR/"*)
          prepareTwsSettings
          export _JAVA_OPTIONS="$_JAVA_OPTIONS \"-DjtsConfigDir=$dataHome/ibkr/Jts\""
          ;;
      esac
      exec "$client" "$@"
    '';
    extraInstallCommands = ''
      install -Dm644 ${twsDesktopItem}/share/applications/tws.desktop \
        "$out/share/applications/tws.desktop"
      install -Dm644 ${twsIcon} \
        "$out/share/icons/hicolor/128x128/apps/tws.png"
    '';
    meta = {
      description = "Interactive Brokers Trader Workstation";
      mainProgram = "tws";
    };
  };

  ibkr-desktop = pkgs.buildFHSEnv {
    name = "ibkr-desktop";
    targetPkgs = clientTargetPkgs;
    extraPreBwrapCmds = useHomeFromEtc;
    runScript = pkgs.writeShellScript "ibkr-desktop-launcher" ''
      export PATH="${desktopMenu "ntws"}/bin:$PATH"

      findClient() {
        local candidate
        for candidate in "$INSTALL_DIR/ntws" "$HOME/ntws/ntws"; do
          if [ -f "$candidate" ] && [ -x "$candidate" ]; then
            printf '%s\n' "$candidate"
            return
          fi
        done
        if [ -d "$HOME/Jts" ]; then
          find "$HOME/Jts" -maxdepth 2 -name ntws -type f -executable -print -quit
        fi
      }

      ${firstRun {
        command = "ibkr-desktop";
        app = "IBKR Desktop";
        directory = "ntws";
        installerArgs = [
          "-varfile"
          (pkgs.writeText "ibkr-desktop.varfile" "createDesktopIcon$Boolean=false\n")
        ];
        installerUrl = "https://download2.interactivebrokers.com/installers/ntws/latest-standalone/ntws-latest-standalone-linux-x64.sh";
      }}

      ${removeVendorShortcuts "ntws" "IBKR Desktop"}

      export FONTCONFIG_FILE=${fontConf}

      # IBKR Desktop is Qt (QtJambi + QtWebEngine), not Swing, and it ships
      # its own Qt. KDE sessions export plugin/QML paths for the system Qt,
      # which the bundled Qt rejects at load time -- drop them so it only
      # ever looks at its own.
      unset QT_PLUGIN_PATH QML2_IMPORT_PATH QML_IMPORT_PATH
      unset QT_QPA_PLATFORMTHEME QT_STYLE_OVERRIDE

      # No wayland platform plugin is bundled, so go straight to xcb rather
      # than probing wayland first and failing.
      unset WAYLAND_DISPLAY
      export QT_QPA_PLATFORM=xcb

      ${optionalString gpuWorkarounds ''
        # libglvnd inside the FHS env only sees mesa's EGL ICD (the host
        # driver's lives under /run/opengl-driver/share, which glvnd does not
        # scan), so EGL silently falls back to software rendering on NVIDIA.
        export __EGL_VENDOR_LIBRARY_DIRS=/run/opengl-driver/share/glvnd/egl_vendor.d:/usr/share/glvnd/egl_vendor.d

        # Qt's default xcb GL integration is GLX, which is fragile on XWayland:
        # glvnd picks the nvidia GLX vendor first on hybrid GPU systems, and
        # when that vendor lib is broken (e.g. userspace rebuilt against a
        # newer driver than the loaded kernel module, pre-reboot) GLX context
        # creation fails outright -- the app shows the login window, then dies
        # with "Failed to create RHI". EGL's vendor-dir override above covers
        # both nvidia and mesa ICDs, so sidestep GLX entirely.
        export QT_XCB_GL_INTEGRATION=xcb_egl
      ''}

      ${optionalString softwareRendering ''
        export QT_XCB_GL_INTEGRATION=xcb_egl
        export __EGL_VENDOR_LIBRARY_FILENAMES=/usr/share/glvnd/egl_vendor.d/50_mesa.json
        export LIBGL_ALWAYS_SOFTWARE=1
      ''}

      export QTWEBENGINE_DISABLE_SANDBOX=1

      # Qt Quick's default threaded render loop relies on VSync swap pacing,
      # which stutters and slows refresh over XWayland + xcb_egl.
      export QSG_RENDER_LOOP="''${QSG_RENDER_LOOP:-basic}"

      # QtWebEngine's bundled Chromium blocklists newer Linux GPUs/Mesa
      # drivers by default, falling back to software rasterization.
      # Skip --enable-zero-copy on NVIDIA where it can cause blank views.
      WEBENGINE_FLAGS="--ignore-gpu-blocklist --enable-gpu-rasterization"
      if [ ! -e /dev/nvidia0 ]; then
        WEBENGINE_FLAGS="$WEBENGINE_FLAGS --enable-zero-copy"
      fi
      export QTWEBENGINE_CHROMIUM_FLAGS="''${QTWEBENGINE_CHROMIUM_FLAGS:+$QTWEBENGINE_CHROMIUM_FLAGS }$WEBENGINE_FLAGS"

      # The install4j launcher hardcodes verbose Qt debug logging routed
      # through java.util.logging. _JAVA_OPTIONS is applied after the command
      # line, so it wins.
      export _JAVA_OPTIONS="''${_JAVA_OPTIONS:-} -Dio.qt.debug=false -Dio.qt.log-messages=CRITICAL,FATAL"

      # The installer and the Java launcher have separate directory defaults.
      if [ "$client" = "$INSTALL_DIR/ntws" ]; then
        settingsDir="$dataHome/ibkr/ntws-settings"
        legacySettings="$HOME/ntws"
        if [ -e "$legacySettings/ntws" ]; then
          legacySettings=""
        fi
        initializeSettings "$settingsDir" "$legacySettings"
        export _JAVA_OPTIONS="$_JAVA_OPTIONS \"-DappConfigDir=$settingsDir\""
      fi

      exec "$client" "$@"
    '';
    extraInstallCommands = ''
      install -Dm644 ${ibkrDesktopItem}/share/applications/ibkr-desktop.desktop \
        "$out/share/applications/ibkr-desktop.desktop"
      install -Dm644 ${ibkrDesktopIcon} \
        "$out/share/icons/hicolor/128x128/apps/ibkr-desktop.png"
    '';
    meta = {
      description = "Interactive Brokers IBKR Desktop";
      mainProgram = "ibkr-desktop";
    };
  };
}
