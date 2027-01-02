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
  engines = [ "chromium" "firefox" "webkit" ];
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
  runtime = name: selected: branded: withPython:
    let
      browsers = playwright-driver.selectBrowsers {
        withChromium = false;
        withChromiumHeadlessShell = builtins.elem "chromium" selected;
        withFirefox = builtins.elem "firefox" selected;
        withWebkit = builtins.elem "webkit" selected;
        withFfmpeg = false;
      };
      python = if selected == [] then pkgs.python3 else
        pkgs.python3.withPackages (ps: [ ps.playwright ps.pillow ]);
      bins = [ pkgs.nodejs_24 pkgs.coreutils ] ++ lib.optional withPython python ++ lib.optional branded chrome;
    in pkgs.writeShellScriptBin "browser" ''
      export FUNCTORIUM_BROWSER_RUNTIME="$(dirname "$(dirname "$(realpath "$0")")")"
      export FUNCTORIUM_BROWSER_ENGINE=${name}
      export PATH=${lib.makeBinPath bins}:$PATH
      unset NODE_PATH NODE_OPTIONS PYTHONPATH PYTHONHOME PLAYWRIGHT_NODEJS_PATH PLAYWRIGHT_HOST_PLATFORM_OVERRIDE
      ${lib.optionalString pkgs.stdenv.hostPlatform.isLinux "unset CHROMIUM WEBKIT FIREFOX"}
      export PYTHONNOUSERSITE=1
      ${lib.optionalString pkgs.stdenv.hostPlatform.isLinux ''
        ${lib.optionalString branded "export FUNCTORIUM_CHROME_PROFILE=${chromeProfile}"}
        export FONTCONFIG_FILE=${fonts}
        ${lib.optionalString (builtins.elem "webkit" selected) ''
          ${lib.optionalString withPython "export FUNCTORIUM_DISPLAY=${observer}"}
          # Paint tiles on the CPU. The headless runners have no GPU.
          # Keep native compositing through EGL, including cold shaders.
          export WEBKIT_SKIA_ENABLE_CPU_RENDERING=1
          # Headless WPE needs a Mesa EGL vendor even without a display server.
          export __EGL_VENDOR_LIBRARY_FILENAMES=${pkgs.mesa}/share/glvnd/egl_vendor.d/50_mesa.json
          export LIBGL_DRIVERS_PATH=${pkgs.mesa}/lib/dri
        ''}
      ''}
      ${lib.optionalString (selected != []) ''
        export FUNCTORIUM_DRIVER=${playwright-driver}
        export PLAYWRIGHT_BROWSERS_PATH=${browsers}
      ''}
      exec "$@"
    '';
in lib.listToAttrs (map (engine: lib.nameValuePair "browser-${engine}"
  (runtime engine [ engine ] false true)) engines) //
  lib.listToAttrs (map (engine: lib.nameValuePair "browser-node-${engine}"
    (runtime engine [ engine ] false false)) engines) // {
  browsers = runtime "all" engines pkgs.stdenv.hostPlatform.isLinux true;
} // lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
  browser-chrome = runtime "chrome" [] true true;
}
