# Keep the branded Chrome pipe test distinct from Playwright's headless shell.
{ pkgs, nixpkgs }:
let
  inherit (pkgs) lib playwright-driver;
  system = pkgs.stdenv.hostPlatform.system;
  chrome = (import nixpkgs {
    inherit system;
    config.allowUnfreePredicate = pkg: lib.getName pkg == "google-chrome";
  }).google-chrome;
  # Ubuntu restricts unprivileged user namespaces by executable path.
  # Use the same sandbox facility for this build as for /opt/google/chrome.
  chromeProfile = pkgs.writeText "functorium-chrome.apparmor" ''
    abi <abi/4.0>,
    include <tunables/global>
    profile functorium-chrome ${chrome}/share/google/chrome/chrome flags=(unconfined) {
      userns,
    }
  '';
  engines = builtins.attrNames (builtins.removeAttrs (builtins.fromJSON
    (builtins.readFile ../test/engines.json)) [ "chrome" ]);
  observer = pkgs.runCommandCC "wpe-display.so" {
    nativeBuildInputs = [ pkgs.pkg-config ];
    buildInputs = [ pkgs.glib ];
  } ''
    $CC -shared -fPIC ${./display.c} -o "$out" $(pkg-config --cflags --libs gobject-2.0) -ldl
  '';
  # makeFontsConf also scans host directories and /etc/fonts/conf.d.
  # Bind the same system families inside and outside the build sandbox.
  fonts = pkgs.writeText "browser-fonts.conf" ''
    <?xml version="1.0"?>
    <!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
    <fontconfig>
      <dir>${pkgs.dejavu_fonts}</dir>
      <dir>${pkgs.liberation_ttf}</dir>
      <dir>${pkgs.noto-fonts}</dir>
      <dir>${pkgs.noto-fonts-color-emoji}</dir>
      <cachedir prefix="xdg">fontconfig</cachedir>
      <alias><family>system-ui</family><prefer><family>Noto Sans</family></prefer></alias>
      <alias><family>sans-serif</family><prefer><family>Noto Sans</family></prefer></alias>
      <alias><family>serif</family><prefer><family>Noto Serif</family></prefer></alias>
      <alias><family>monospace</family><prefer><family>DejaVu Sans Mono</family></prefer></alias>
      <match target="pattern"><edit name="family" mode="append_last" binding="weak"><string>Noto Sans</string></edit></match>
    </fontconfig>
  '';
  runtime = name: selected: branded: live:
    let
      chromium = builtins.elem "chromium" selected;
      browsers = playwright-driver.selectBrowsers {
        withChromium = false;
        withChromiumHeadlessShell = chromium;
        withFirefox = builtins.elem "firefox" selected;
        withWebkit = builtins.elem "webkit" selected;
        withFfmpeg = false;
      };
      # AppArmor matches the actual executable, past the Playwright revision
      # symlink. Reject an ambiguous layout instead of broadening the rule.
      chromiumProfile = pkgs.runCommand "functorium-chromium.apparmor" {} ''
        set -- ${browsers}/chromium_headless_shell-*/chrome-headless-shell-*/chrome-headless-shell
        test "$#" = 1 && test -x "$1" || exit 1
        binary=$(realpath "$1")
        cat > "$out" <<PROFILE
        abi <abi/4.0>,
        include <tunables/global>
        profile functorium-chromium $binary flags=(unconfined) {
          userns,
        }
        PROFILE
      '';
      bins = [ pkgs.nodejs_24 pkgs.coreutils ] ++ lib.optional branded chrome;
    in pkgs.writeShellScriptBin "browser" ''
      export PATH=${lib.makeBinPath bins}:$PATH
      unset NODE_PATH NODE_OPTIONS PLAYWRIGHT_NODEJS_PATH PLAYWRIGHT_HOST_PLATFORM_OVERRIDE
      unset CHROMIUM WEBKIT FIREFOX MOZ_DISABLE_CONTENT_SANDBOX WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS
      export FUNCTORIUM_DRIVER=${playwright-driver}
      ${lib.optionalString branded "export FUNCTORIUM_CHROME=${chrome}/bin/google-chrome"}
      ${lib.optionalString pkgs.stdenv.hostPlatform.isLinux ''
        ${lib.optionalString branded "export FUNCTORIUM_CHROME_PROFILE=${chromeProfile}"}
        ${lib.optionalString chromium "export FUNCTORIUM_CHROMIUM_PROFILE=${chromiumProfile}"}
        export FONTCONFIG_FILE=${fonts}
        ${lib.optionalString (builtins.elem "webkit" selected) ''
          ${lib.optionalString live "export FUNCTORIUM_DISPLAY=${observer}"}
          # CPU tile painting with native compositing and cold EGL shaders.
          export WEBKIT_SKIA_ENABLE_CPU_RENDERING=1
          export __EGL_VENDOR_LIBRARY_FILENAMES=${pkgs.mesa}/share/glvnd/egl_vendor.d/50_mesa.json
          export LIBGL_DRIVERS_PATH=${pkgs.mesa}/lib/dri
        ''}
      ''}
      ${lib.optionalString (selected != []) "export PLAYWRIGHT_BROWSERS_PATH=${browsers}"}
      exec "$@"
    '';
  build = engine: live:
    runtime engine (lib.optional (engine != "chrome") engine) (engine == "chrome") live;
  matrix = engines ++ [ "chrome" ];
in lib.listToAttrs (map (engine: lib.nameValuePair "browser-${engine}" (build engine true)) matrix) //
  lib.listToAttrs (map (engine: lib.nameValuePair "browser-node-${engine}" (build engine false)) matrix) // {
    browsers = runtime "all" engines true true;
  }
