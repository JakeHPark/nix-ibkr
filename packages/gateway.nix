{
  pkgs,
  targetPkgs,
  useHomeFromEtc,
  fontConf,
}:

let
  pins = builtins.fromJSON (builtins.readFile ./gateway-sources.json);

  gateway =
    channel:
    let
      stable = channel == "stable";
      pname = if stable then "ib-gateway" else "ib-gateway-latest";
      desktopName = if stable then "IB Gateway" else "IB Gateway (Latest)";
      inherit (pins.${channel}) version url hash;
      meta = {
        description = "Standalone Interactive Brokers API gateway (${channel})";
        homepage = "https://www.interactivebrokers.com/en/trading/ibgateway-stable.php";
        license = pkgs.lib.licenses.unfree;
        mainProgram = pname;
        platforms = [ "x86_64-linux" ];
      };

      payload = pkgs.stdenvNoCC.mkDerivation {
        inherit pname version meta;
        src = pkgs.fetchurl {
          inherit url hash;
          name = "ibgateway-${channel}-${version}-linux-x64.sh";
        };
        nativeBuildInputs = [ pkgs.patchelf ];
        dontUnpack = true;
        dontBuild = true;
        dontStrip = true;

        installPhase = ''
          runHook preInstall

          export HOME="$TMPDIR/home"
          export INSTALL4J_TEMP="$TMPDIR/install4j"
          mkdir -p "$HOME" "$INSTALL4J_TEMP" "$TMPDIR/jre" "$out/libexec"

          # Use the installer's bundled JRE during the build, with Nix’s ELF loader.
          bash "$src" __i4j_extract_and_exit
          jreArchives=( "$INSTALL4J_TEMP"/*/jre.tar.gz )
          jreArchive="''${jreArchives[0]}"
          tar -xzf "$jreArchive" -C "$TMPDIR/jre"
          for executable in bin/java lib/jspawnhelper; do
            patchelf --set-interpreter ${pkgs.stdenv.cc.bintools.dynamicLinker} "$TMPDIR/jre/$executable"
          done

          INSTALL4J_DISABLE_BUNDLED_JRE=true \
            INSTALL4J_JAVA_HOME_OVERRIDE="$TMPDIR/jre" \
            LD_LIBRARY_PATH=${
              pkgs.lib.makeLibraryPath [
                pkgs.stdenv.cc.cc.lib
                pkgs.zlib
              ]
            } \
            bash "$src" -q -dir "$out/libexec/ibgateway"
          test -x "$out/libexec/ibgateway/ibgateway"

          # Keep the original bundled JRE for the FHS runtime.
          mkdir -p "$out/libexec/ibgateway/jre"
          tar -xzf "$jreArchive" -C "$out/libexec/ibgateway/jre"

          runHook postInstall
        '';
      };

      desktopItem = pkgs.makeDesktopItem {
        name = pname;
        inherit desktopName;
        exec = pname;
        icon = pname;
        startupWMClass = "install4j-ibgateway-GWClient";
        comment = "Interactive Brokers API gateway";
        categories = [
          "Office"
          "Finance"
        ];
      };
    in
    pkgs.buildFHSEnv {
      inherit
        pname
        version
        targetPkgs
        meta
        ;
      extraPreBwrapCmds = useHomeFromEtc;
      runScript = pkgs.writeShellScript "${pname}-launcher" ''
        export FONTCONFIG_FILE=${fontConf}
        exec ${payload}/libexec/ibgateway/ibgateway "$@"
      '';
      extraInstallCommands = ''
        install -Dm644 ${desktopItem}/share/applications/${pname}.desktop \
          "$out/share/applications/${pname}.desktop"
        install -Dm644 ${payload}/libexec/ibgateway/.install4j/ibgateway.png \
          "$out/share/icons/hicolor/128x128/apps/${pname}.png"
      '';
    };
in
{
  ib-gateway = gateway "stable";
  ib-gateway-latest = gateway "latest";
}
