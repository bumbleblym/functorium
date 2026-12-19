{
  description = "Functorium — an interactive guide to Haskell typeclasses";
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";

  outputs = { self, nixpkgs }:
    let
      eachSystem = nixpkgs.lib.genAttrs [
        "aarch64-darwin" "x86_64-darwin"
        "aarch64-linux" "x86_64-linux"
      ];
      forSystem = f: eachSystem (system: f nixpkgs.legacyPackages.${system});
      buildTools = pkgs: [ pkgs.nodejs_24 pkgs.typescript ];
    in {
      packages = forSystem (pkgs: {
        default = pkgs.stdenvNoCC.mkDerivation {
          pname = "functorium";
          version = "0.1.0";
          src = self;
          nativeBuildInputs = buildTools pkgs;
          buildPhase = ''
            runHook preBuild
            tsc
            node build.mjs
            runHook postBuild
          '';
          doCheck = true;
          checkPhase = ''
            runHook preCheck
            node check.mjs
            runHook postCheck
          '';
          installPhase = ''
            runHook preInstall
            mkdir -p "$out/bin" "$out/share"
            cp -R dist "$out/share/functorium"
            cat > "$out/bin/functorium" <<SCRIPT
            #!${pkgs.runtimeShell}
            exec ${pkgs.python3}/bin/python3 -I -u -m http.server "\''${1:-8000}" --bind 127.0.0.1 --directory "$out/share/functorium"
            SCRIPT
            chmod +x "$out/bin/functorium"
            runHook postInstall
          '';
          meta = {
            mainProgram = "functorium";
            license = pkgs.lib.licenses.mit;
          };
        };
      });

      apps = eachSystem (system: {
        default = {
          type = "app";
          program = "${self.packages.${system}.default}/bin/functorium";
          meta.description = "Run Functorium on localhost";
        };
      });

      devShells = forSystem (pkgs: {
        default = pkgs.mkShellNoCC {
          packages = buildTools pkgs ++ [ pkgs.python3 ];
        };
      });

      checks = eachSystem (system: {
        default = self.packages.${system}.default;
      });
    };
}
