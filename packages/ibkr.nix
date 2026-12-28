# FHS environment wrappers for Interactive Brokers' proprietary Linux clients.
#
# Both apps are installed by IBKR's install4j installers into $HOME
# (~/Jts for TWS, ~/ntws for IBKR Desktop) and manage their own updates,
# so these wrappers deliberately only provide the runtime environment --
# they never need rebuilding when IBKR ships a new version.
#
# gpuWorkarounds covers two EGL/GLX fixes needed on NVIDIA and hybrid
# NVIDIA+AMD systems; they are harmless elsewhere but can be disabled if
# they ever interfere with a working single-vendor setup.
{
  pkgs,
  gpuWorkarounds ? true,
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
  # Regular + Semibold into ~/ntws/fonts. Qt asks fontconfig for every other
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

  installerCleanup = app: ''
    # Clean up desktop files created by the installer (these packages provide
    # their own)
    rm -f "$HOME/Desktop/${app}"*.desktop 2>/dev/null || true
    rm -f "$HOME/.local/share/applications/${app}"*.desktop 2>/dev/null || true
  '';

  clientTargetPkgs =
    p:
    targetPkgs p
    ++ [
      p.curl
      p.util-linux
    ];

  firstRun =
    {
      command,
      app,
      installerUrl,
    }:
    ''
      set -e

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
          curl --fail --silent --show-error --location --proto '=https' --proto-redir '=https' \
            --output "$installer" "${installerUrl}"
          chmod +x -- "$installer"
          if ! "$installer" 9>&-; then
            echo "${app} setup did not complete. Run ${command} again to retry." >&2
            exit 1
          fi

          ${installerCleanup app}
        ) 9>"$stateDir/install.lock"

        client=$(findClient)
        if [ -z "$client" ]; then
          echo "${app} was not found under $INSTALL_DIR after setup." >&2
          echo "Run ${command} again and select $INSTALL_DIR in the installer." >&2
          exit 1
        fi
      fi
    '';

  ibkrDesktopItem = pkgs.makeDesktopItem {
    name = "ibkr-desktop";
    desktopName = "IBKR Desktop";
    comment = "Interactive Brokers desktop trading platform";
    exec = "ibkr-desktop";
    icon = "ibkr-desktop";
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
    icon = "tws";
    terminal = false;
    type = "Application";
    categories = [
      "Office"
      "Finance"
    ];
  };
in
{
  tws = pkgs.buildFHSEnv {
    name = "tws";
    targetPkgs = clientTargetPkgs;
    runScript = pkgs.writeShellScript "tws-launcher" ''
      INSTALL_DIR="$HOME/Jts"
      findClient() {
        latest=$(
          for candidate in "$INSTALL_DIR"/[0-9]*/tws; do
            if [ -f "$candidate" ] && [ -x "$candidate" ]; then
              printf '%s\n' "$candidate"
            fi
          done | sort -V | tail -n 1
        )
        if [ -n "$latest" ]; then
          printf '%s\n' "$latest"
        elif [ -f "$INSTALL_DIR/tws" ] && [ -x "$INSTALL_DIR/tws" ]; then
          printf '%s\n' "$INSTALL_DIR/tws"
        fi
      }

      ${firstRun {
        command = "tws";
        app = "Trader Workstation";
        installerUrl = "https://download2.interactivebrokers.com/installers/tws/latest-standalone/tws-latest-standalone-linux-x64.sh";
      }}

      export FONTCONFIG_FILE=${fontConf}
      export _JAVA_OPTIONS="''${_JAVA_OPTIONS:-} -Dawt.useSystemAAFontSettings=on -Dswing.aatext=true"
      exec "$client" "$@"
    '';
    extraInstallCommands = ''
      cp -r ${twsDesktopItem}/share $out/
    '';
    meta = {
      description = "Interactive Brokers Trader Workstation";
      mainProgram = "tws";
    };
  };

  ibkr-desktop = pkgs.buildFHSEnv {
    name = "ibkr-desktop";
    targetPkgs = clientTargetPkgs;
    runScript = pkgs.writeShellScript "ibkr-desktop-launcher" ''
      INSTALL_DIR="$HOME/ntws"
      findClient() {
        if [ -x "$INSTALL_DIR/ntws" ] && [ -f "$INSTALL_DIR/ntws" ]; then
          printf '%s\n' "$INSTALL_DIR/ntws"
        elif [ -d "$HOME/Jts" ]; then
          find "$HOME/Jts" -maxdepth 2 -name ntws -type f -executable -print -quit
        fi
      }

      ${firstRun {
        command = "ibkr-desktop";
        app = "IBKR Desktop";
        installerUrl = "https://download2.interactivebrokers.com/installers/ntws/latest-standalone/ntws-latest-standalone-linux-x64.sh";
      }}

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

      exec "$client" "$@"
    '';
    extraInstallCommands = ''
      cp -r ${ibkrDesktopItem}/share $out/
    '';
    meta = {
      description = "Interactive Brokers IBKR Desktop";
      mainProgram = "ibkr-desktop";
    };
  };
}
