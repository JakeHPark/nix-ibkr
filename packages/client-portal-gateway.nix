{
  coreutils,
  fetchurl,
  jdk21_headless,
  lib,
  stdenvNoCC,
  runtimeShell,
  unzip,
  util-linux,
}:

stdenvNoCC.mkDerivation {
  pname = "ibkr-client-portal-gateway";
  version = "2023-04-24";

  src = fetchurl {
    url = "https://download2.interactivebrokers.com/portal/clientportal.gw.zip";
    hash = "sha256-Ly04Cy+UJFIP9fnBH+Regu85RZMprAViWKMnS+pvdvk=";
  };

  nativeBuildInputs = [ unzip ];
  sourceRoot = ".";
  dontBuild = true;

  installPhase = ''
    runHook preInstall

    gateway="$out/share/ibkr-client-portal-gateway"
    mkdir -p "$gateway" "$out/bin"
    cp -r build dist root "$gateway/"
    install -Dm755 bin/run.sh "$gateway/run.sh"
    substituteInPlace "$gateway/run.sh" \
      --replace-fail '#!/bin/bash' '#!${runtimeShell}' \
      --replace-fail 'java \' 'exec ${jdk21_headless}/bin/java \'

    # Opentern connects from the same machine. Drop the vendor's broader IP allowances.
    substituteInPlace "$gateway/root/conf.yaml" \
      --replace-fail '        - 192.*' "" \
      --replace-fail '        - 131.216.*' ""

    cat > "$out/bin/ibkr-client-portal-gateway" <<EOF_WRAPPER
    #!${runtimeShell}
    set -eu
    umask 077

    case "\''${XDG_STATE_HOME:-}" in
      /*) stateHome="\$XDG_STATE_HOME" ;;
      *) stateHome="\$HOME/.local/state" ;;
    esac
    stateDir="\$stateHome/ibkr-client-portal-gateway"
    ${coreutils}/bin/mkdir -p -- "\$stateDir"
    cd -- "\$stateDir"
    exec 9>gateway.lock
    if ! ${util-linux}/bin/flock -n 9; then
      echo "The IBKR Client Portal Gateway is already running." >&2
      exit 1
    fi

    for directory in build dist root; do
      ${coreutils}/bin/ln -sfnT -- "$gateway/\$directory" "\$directory"
    done
    exec "$gateway/run.sh" root/conf.yaml
    EOF_WRAPPER
    chmod +x "$out/bin/ibkr-client-portal-gateway"

    runHook postInstall
  '';

  meta = {
    description = "Interactive Brokers Client Portal Gateway for the Web API";
    homepage = "https://www.interactivebrokers.com/docs/web-api/authentication/cpgw/installation-authentication";
    license = lib.licenses.unfree;
    mainProgram = "ibkr-client-portal-gateway";
    platforms = [ "x86_64-linux" ];
    sourceProvenance = [ lib.sourceTypes.binaryBytecode ];
  };
}
