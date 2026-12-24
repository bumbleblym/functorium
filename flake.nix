{
  description = "Functorium — an interactive guide to Haskell typeclasses";
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

  outputs = { self, nixpkgs }:
    let
      eachSystem = nixpkgs.lib.genAttrs [
        "aarch64-darwin" "aarch64-linux" "x86_64-linux"
      ];
      forSystem = f: eachSystem (system: f nixpkgs.legacyPackages.${system});
      evidencePackages = p: map (name: p.${name})
        (nixpkgs.lib.splitString "\n" (nixpkgs.lib.removeSuffix "\n" (builtins.readFile ./src/evidence/packages)));
      library = pkgs: pkgs.haskellPackages.mkDerivation {
        pname = "functorium";
        version = "0.1.0.0";
        src = pkgs.lib.fileset.toSource {
          root = ./.;
          fileset = pkgs.lib.fileset.unions [
            ./functorium.cabal ./src ./app
            (pkgs.lib.fileset.fileFilter (file: file.hasExt "hs") ./test)
            ./LICENSE ./README.md ./THIRD_PARTY_NOTICES.txt
          ];
        };
        # ghc-pkg in the preprocessor must see the DB used by Cabal.
        preConfigure = ''
          export FUNCTORIUM_PACKAGE_DB="$packageConfDir"
        '';
        # The site and both test executables use the ordinary libraries.
        # Building a second set of .p_o files reruns both GHC splices.
        enableLibraryProfiling = false;
        isLibrary = true;
        isExecutable = true;
        libraryHaskellDepends = with pkgs.haskellPackages;
          [ aeson base binary bytestring containers text template-haskell ] ++ evidencePackages pkgs.haskellPackages;
        executableHaskellDepends = with pkgs.haskellPackages; [ aeson base bytestring ];
        testHaskellDepends = with pkgs.haskellPackages;
          [ aeson base containers text template-haskell ] ++ evidencePackages pkgs.haskellPackages;
        doCheck = true;
        license = pkgs.lib.licenses.mit;
      };
      # Reuse all four exports across frontend builds. Only the executable,
      # snippet source and export logic enter this derivation.
      catalogue = pkgs: pkgs.runCommand "functorium-catalogue-json" {
        nativeBuildInputs = [ pkgs.nodejs_24 ];
      } ''
        node ${./catalogue.mjs} ${library pkgs}/bin/functorium-catalogue ${./src/Functorium/Constructions.hs}
        mv dist "$out"
      '';
    in {
      packages = forSystem (pkgs: {
        functorium = library pkgs;
        default = pkgs.stdenvNoCC.mkDerivation {
          pname = "functorium";
          version = "0.1.0";
          src = self;
          nativeBuildInputs = [ pkgs.nodejs_24 ];
          buildPhase = ''
            runHook preBuild
            node build.mjs --frontend
            # Stamp the packaged tree, including the exact archive tested by Pages.
            echo "${self.rev or "local"}" > dist/revision.txt
            cp ${catalogue pkgs}/*.json dist/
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

      devShells = forSystem (pkgs:
        let
          frontend = [ pkgs.nodejs_24 pkgs.python3 ];
          haskell = {
            packages = [
              pkgs.cabal-install
              (pkgs.haskellPackages.ghcWithPackages (p: [ p.aeson ] ++ evidencePackages p))
            ];
            # All library dependencies are in GHC's package database.
            CABAL_CONFIG = pkgs.writeText "cabal-config" "active-repositories: :none\n";
          };
        in {
          haskell = pkgs.mkShellNoCC haskell;
          frontend = pkgs.mkShellNoCC {
            packages = frontend;
            FUNCTORIUM_FRONTEND_ONLY = "1";
          };
          default = pkgs.mkShellNoCC (haskell // {
            packages = haskell.packages ++ frontend;
            FUNCTORIUM_FRONTEND_ONLY = "0";
            # Cabal includes PATH in its configuration cache key. Use the
            # Haskell shell's path for Cabal, even inside npm scripts.
            shellHook = ''
              frontendBins="${pkgs.lib.makeBinPath frontend}:"
              export FUNCTORIUM_CABAL_PATH="''${PATH/$frontendBins/}"
              unset frontendBins
            '';
          });
        });

      checks = eachSystem (system: {
        default = self.packages.${system}.default;
      });
    };
}
