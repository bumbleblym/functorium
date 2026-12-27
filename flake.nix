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
      libraries = [ "core" "functorium-evidence" "functorium-laws" "functorium" ];
      library = pkgs: pkgs.haskellPackages.mkDerivation {
        pname = "functorium";
        version = "0.1.0.0";
        src = pkgs.lib.fileset.toSource {
          root = ./.;
          fileset = pkgs.lib.fileset.unions [
            ./functorium.cabal ./src ./app ./web/renames.json
            (pkgs.lib.fileset.fileFilter (file: file.hasExt "hs") ./test)
            ./LICENSE ./README.md ./THIRD_PARTY_NOTICES.txt
          ];
        };
        # Linux supplies shared libraries already. Link the temporary Cabal
        # driver, the two test executables and the exporter against them.
        preCompileBuildDriver = pkgs.lib.optionalString pkgs.stdenv.hostPlatform.isLinux ''
          setupCompileFlags="$setupCompileFlags -dynamic"
        '';
        enableSharedExecutables = pkgs.stdenv.hostPlatform.isLinux;
        # Cabal's --enable-static additionally runs GHC -staticlib to bundle
        # all dependencies for foreign linking. Nothing installs or uses
        # these bundles. Keep --enable-library-vanilla and --enable-shared.
        enableStaticLibraries = !pkgs.stdenv.hostPlatform.isLinux;
        postInstall = pkgs.lib.optionalString pkgs.stdenv.hostPlatform.isLinux ''
          # Each installed library must still support both link modes.
          mapfile -t shared < <(find "$out/lib" -name 'libHS*.so' -size +0c)
          test "''${#shared[@]}" -eq ${toString (builtins.length libraries)}
          for lib in "''${shared[@]}"; do
            archive=$(basename "$lib" | sed 's/-ghc[0-9.]*\.so$/.a/')
            test -n "$(find "$out/lib" -name "$archive" -size +0c)"
          done
        '';
        # ghc-pkg in the preprocessor must see the DB used by Cabal.
        preConfigure = ''
          export FUNCTORIUM_PACKAGE_DB="$packageConfDir"
        '';
        # GHC hashes the paths and contents of libraries loaded by TH.
        # Use build-relative paths in Cabal's private package database.
        # On Linux, give the in-process interpreter its own copies with
        # the temporary Nix install prefixes removed from the runpaths.
        # Cabal still installs the original shared libraries.
        configureFlags = pkgs.lib.optional (!pkgs.stdenv.hostPlatform.isLinux)
          "--ghc-option=-fexternal-interpreter" ++ [
          # Only the public library writes directly into dist/build. Even
          # with -fobject-determinism, GHC 9.12 can number Shapes constants
          # differently with parallel workers. TH then hashes different objects.
          "--with-ghc=${pkgs.writeShellScript "public-library-ghc" ''
            # These components have a mostly serial chain of splices.
            # Avoid four parallel GC workers per compiler while the
            # development shell builds concurrently on the same runner.
            case " $* " in
              *" -outputdir dist/build/functorium-laws "*|*" -outputdir dist/build/functorium-evidence "*)
                set -- "$@" -j2 +RTS -A8m -O128m -F4 -RTS ;;
              *" -outputdir dist/build "*) set -- "$@" -j1 ;;
              # Cabal supplies the installed library directory as well as
              # temporary sublibrary paths. Shrinking RUNPATH after linking
              # leaves padding proportional to the length of the build root.
              *" -o dist/build/functorium-catalogue/functorium-catalogue "*)
                for arg do
                  shift
                  case "$arg" in
                    -optl-Wl,-rpath,"$PWD"/dist/build/*) continue ;;
                  esac
                  set -- "$@" "$arg"
                done ;;
            esac
            exec ghc "$@"
          ''}"
          "--with-ghc-pkg=${pkgs.writeShellScript "in-tree-ghc-pkg" ''
            set -eu
            if [[ "$*" == "recache --package-db=dist/package.conf.inplace" ]]; then
              ${if pkgs.stdenv.hostPlatform.isLinux then ''
                mkdir -p dist/th
                for lib in dist/build/*/libHS*.so; do
                  target=dist/th/$(basename "$lib")
                  if [[ "$lib" -nt "$target" ]]; then
                    cp "$lib" "$target"
                    ${pkgs.patchelf}/bin/patchelf --shrink-rpath "$target"
                  fi
                done
                sed -i -E "/^dynamic-library-dirs:/,/^$/s|$PWD/dist/build/[^ ]+|dist/th|g" \
                  dist/package.conf.inplace/*.conf
              '' else ''
                sed -i -E "/^library-dirs(-static)?:/,/^$/s|$PWD/dist/build/|dist/build/|g" \
                  dist/package.conf.inplace/*.conf
              ''}
            fi
            exec ghc-pkg "$@"
          ''}"
        ];
        postBuild = pkgs.lib.optionalString pkgs.stdenv.hostPlatform.isLinux ''
          # Check before fixup, even when two build roots have equal length.
          exe=dist/build/functorium-catalogue/functorium-catalogue
          runpath=$(${pkgs.patchelf}/bin/patchelf --print-rpath "$exe")
          if [[ "$runpath" == *"$PWD"* ]]; then
            echo "Temporary build path in exporter RUNPATH" >&2
            exit 1
          fi
        '';
        # The site and both test executables use the ordinary libraries.
        # Building a second set of .p_o files reruns both GHC splices.
        enableLibraryProfiling = false;
        # Setup copies the build tree twice per component, even for
        # executables and tests that do not produce documentation.
        haddockFlags = pkgs.lib.optionals pkgs.stdenv.hostPlatform.isLinux
          ((map (lib: "lib:${lib}") libraries) ++ [
            "--with-haddock=${pkgs.writeShellScript "queue-haddock" (builtins.readFile ./nix/haddock.sh)}"
            # Only the documentation pass needs temporary splice dependencies.
            # Interpret them without producing a second set of native objects.
            "--haddock-option=--optghc=-fprefer-byte-code"
            "--haddock-option=--optghc=-fbyte-code"
            # Haddock retains the interfaces and source annotations through
            # HTML generation. Give its old generation more room between
            # full collections. These RTS flags apply only to Haddock.
            "--haddock-option=+RTS"
            "--haddock-option=-O256m"
            "--haddock-option=-F6"
            "--haddock-option=-A8m"
            "--haddock-option=-RTS"
          ]);
        # Haddock 2.32 interns module names in completion order. Restrict
        # its -j flag to one worker, leaving GHC and the tests parallel.
        preHaddock = ''
          buildCores="$NIX_BUILD_CORES"
          NIX_BUILD_CORES=1
          mkdir dist/haddock-jobs
        '';
        postHaddock = ''
          NIX_BUILD_CORES="$buildCores"
          ${pkgs.lib.optionalString pkgs.stdenv.hostPlatform.isLinux ''
            # Each renderer stays at -j1. Preserve every argument and
            # propagate a failure from any of the four invocations.
            jobs=(dist/haddock-jobs/*/command)
            test "''${#jobs[@]}" -eq ${toString (builtins.length libraries)}
            printf '%s\0' "''${jobs[@]}" | xargs -0 -n1 -P "$buildCores" bash -ec '
              mapfile -d "" -t args < "$1"
              exec haddock "''${args[@]}"
            ' _
          ''}
          for lib in ${pkgs.lib.concatStringsSep " " libraries}; do
            test -n "$(find dist/doc/html -name "$lib.haddock" -size +0c)"
          done
          # GHC uniques in hyperlinked source can still vary with one job.
          ${pkgs.python3}/bin/python3 ${./nix/haddock.py} dist/doc/html
        '';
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
        sources = import ./nix/sources.nix { inherit pkgs; readings = ./src/laws/readings.json; };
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
            CABAL_CONFIG = pkgs.writeText "cabal-config" (
              "active-repositories: :none\n"
              + pkgs.lib.optionalString pkgs.stdenv.hostPlatform.isLinux "executable-dynamic: True\n"
            );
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
        sources = self.packages.${system}.sources;
      });
    };
}
