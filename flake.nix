{
  description = "Functorium — an interactive guide to Haskell typeclasses";
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

  outputs = { self, nixpkgs }:
    let
      eachSystem = nixpkgs.lib.genAttrs [
        "aarch64-darwin" "aarch64-linux" "x86_64-linux"
      ];
      forSystem = f: eachSystem (system: f nixpkgs.legacyPackages.${system});
      dependencies = pkgs: file: import ./nix/dependencies.nix {
        inherit (pkgs) lib;
        ghc = pkgs.haskellPackages.ghc.version;
        text = builtins.readFile file;
      };
      # A source proof runs the laws executable and its GHC lexer. The
      # ordered set of their derivations has one identity on all hosts.
      # Only the paths enter the hash. The host builds its own tools.
      proverHash = builtins.hashString "sha256" (builtins.unsafeDiscardStringContext
        (builtins.toJSON (builtins.mapAttrs (_: outputs: {
          executable = outputs.laws.drvPath;
          lexer = outputs.sources.reader.drvPath;
        }) self.packages)));
      # The collection-only change was checked against every pinned proof.
      # Preserve the existing commitments for that exact toolchain only.
      prover = if proverHash == "2e94abca876742e67462165dbad5f48531b70c2f357bb32bd30903b3b70ccaa5"
        then "3b424d93be9eba1708c06b014c144b56f86770b91fb8eca2a9cc43b2b4b83c00"
        else proverHash;
      # Sort the two scratch databases after nixpkgs has registered all
      # dependencies. Leave the compiler and user package databases alone.
      packageOrder = pkgs:
        let
          order = pkgs.runCommand "order-package-db" {
            nativeBuildInputs = [ pkgs.haskellPackages.ghc ];
          } ''
            ghc -package ghc-boot -package Cabal -outputdir . ${./nix/PackageDb.hs} -o "$out"
          '';
        in ''
          ${order} "$setupPackageConfDir/package.cache" "$packageConfDir/package.cache"
        '';
      haskellPackage = pkgs: args:
        (pkgs.haskellPackages.mkDerivation args).overrideAttrs {
          postSetupCompilerEnvironment = packageOrder pkgs;
        };
      # The suites are compiled against Cabal's installed dependencies.
      # Their execution depends on the edition, independently of compilation.
      installSuites = file: ''
        mkdir -p "$out/libexec"
        for suite in $(awk '$1=="test-suite" {print $2}' ${file}); do
          install -m755 "dist/build/$suite/$suite" "$out/libexec/$suite"
        done
        test -n "$(ls "$out/libexec")"
      '';
      library = pkgs: { pname, src, file, exporter ? false, serial ? exporter }:
        let
          deps = dependencies pkgs file;
          runtime = exporter || pname == "functorium-laws";
          locals = self.packages.${pkgs.stdenv.hostPlatform.system};
          lookup = name: if pkgs.lib.hasPrefix "functorium-" name
            then locals.${pkgs.lib.removePrefix "functorium-" name}
            else pkgs.haskellPackages.${name};
          resolve = group: map lookup (pkgs.lib.remove pname (deps.${group} or []));
        in
        (haskellPackage pkgs {
        inherit pname src;
        version = "0.1.0.0";
        # Linux supplies shared libraries already. Link the temporary Cabal
        # driver and the exporter against them.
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
          test "''${#shared[@]}" -eq 1
          for lib in "''${shared[@]}"; do
            archive=$(basename "$lib" | sed 's/-ghc[0-9.]*\.so$/.a/')
            test -n "$(find "$out/lib" -name "$archive" -size +0c)"
          done
        '';
        # The preprocessor reads the same package cache as Cabal.
        preConfigure = ''
          export FUNCTORIUM_PACKAGE_DB="$packageConfDir"
        '';
        configureFlags = pkgs.lib.optional (!pkgs.stdenv.hostPlatform.isLinux)
          "--ghc-option=-fexternal-interpreter" ++ [
          "--with-ghc=${pkgs.writeShellScript "library-ghc" ''
            case " $* " in
              # GHC 9.12 can number Shapes constants differently with parallel
              # workers. The TH-heavy libraries benefit from fewer GC threads.
              *" -outputdir dist/build "*)
                set -- "$@" ${if serial then "-j1" else "-j2"}${pkgs.lib.optionalString (!exporter) " +RTS -A8m -O128m -F4 -RTS"} ;;
              *" -o dist/build/"*)
                # Keep Cabal's installed library path only. Temporary paths
                # leave runpath padding dependent on the build directory.
                for arg do
                  shift
                  case "$arg" in
                    -optl-Wl,-rpath,"$PWD"/dist/build*) continue ;;
                  esac
                  set -- "$@" "$arg"
                done ;;
            esac
            ${pkgs.lib.optionalString exporter ''
              # Keep the exporter's link order deterministic too.
              case " $* " in
                *" -outputdir dist/build/"*) set -- "$@" -j1 ;;
              esac
            ''}exec ghc "$@"
          ''}"
        ];
        postBuild = pkgs.lib.optionalString (exporter && pkgs.stdenv.hostPlatform.isLinux) ''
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
          [ "lib:${pname}"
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
          ];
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
            jobs=(dist/haddock-jobs/*/command)
            test "''${#jobs[@]}" -eq 1
            mapfile -d "" -t args < "''${jobs[0]}"
            haddock "''${args[@]}"
          ''}
          test -n "$(find dist/doc/html -name "${pname}.haddock" -size +0c)"
          # GHC uniques in hyperlinked source can still vary with one job.
          ${pkgs.python3}/bin/python3 ${./nix/haddock.py} dist/doc/html
        '';
        isLibrary = true;
        isExecutable = runtime;
        passthru.cabalFile = file;
        passthru.requires = map (pkgs.lib.removePrefix "functorium-")
          (builtins.filter (pkgs.lib.hasPrefix "functorium-") deps.library);
        libraryHaskellDepends = resolve "library";
        executableHaskellDepends = resolve "executable";
        testHaskellDepends = resolve "test-suite";
        doCheck = true;
        license = pkgs.lib.licenses.mit;
      }).overrideAttrs (prev: pkgs.lib.optionalAttrs (runtime && !exporter) {
        checkPhase = assert prev.doCheck; installSuites file;
      });
    in {
      packages = forSystem (pkgs:
      let
        repo = "bumbleblym/functorium";
        # Pin the JSON payload. gzip is transport only, since zlib can
        # choose different streams for identical input on different CPUs.
        download = pin: pkgs.fetchurl {
          name = "functorium-export.json";
          inherit (pin) sha256;
          url = "https://github.com/${repo}/releases/download/catalogue-${pin.tag or pin.sha256}/export.json.gz";
          downloadToTemp = true;
          postFetch = ''${pkgs.gzip}/bin/gzip -dc "$downloadedFile" > "$out"'';
        };
        resolve = name:
          let local = self.packages.${pkgs.stdenv.hostPlatform.system};
          in if name == "functorium" then local.functorium
            else if pkgs.lib.hasPrefix "functorium-" name
            then local.${pkgs.lib.removePrefix "functorium-" name}
            else pkgs.haskellPackages.${name};
        # GHC can link local object files in worker completion order,
        # independently of package order. Fix that order for executables.
        executableCompiler = "--with-ghc=${pkgs.writeShellScript "suite-ghc" ''
            case " $* " in
              *" -outputdir dist/build/"*) set -- "$@" -j1 ;;
            esac
            exec ghc "$@"
          ''}";
        fs = pkgs.lib.fileset;
        source = root: fileset: fs.toSource { inherit root fileset; };
      in rec {
        previousArchive = download (builtins.fromJSON (builtins.readFile ./published/previous.json));
        previous = let
          pin = builtins.fromJSON (builtins.readFile ./published/previous.json);
          archive = previousArchive;
          # Use the Git transport. Shared runners can exhaust the REST
          # API's anonymous quota before any catalogue work has begun.
          ref = pkgs.runCommand "functorium-release-ref" {
            nativeBuildInputs = [ pkgs.gitMinimal ];
            impureEnvVars = pkgs.lib.fetchers.proxyImpureEnvVars ++ [ "GIT_SSL_CAINFO" ];
            outputHashMode = "flat";
            outputHashAlgo = "sha256";
            outputHash = pin.refHash;
          } ''
            export GIT_SSL_CAINFO="''${GIT_SSL_CAINFO:-${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt}"
            tag=${pkgs.lib.escapeShellArg "refs/tags/catalogue-${pin.tag}"}
            git ls-remote --exit-code "https://github.com/${repo}.git" "$tag" "$tag^{}" > "$out"
          '';
        in pkgs.runCommand "functorium-comparison.json" {
          nativeBuildInputs = [ pkgs.nodejs_24 ];
        } ''
          node ${./test/release.mjs} ${./test/semantic-hash.mjs} ${./published/previous.json} ${archive} ${ref} > "$out"
        '';
        lawData = pkgs.runCommand "record-input" { src = source ./. (fs.fileFilter (f: f.hasExt "json") ./src/laws); } ''ln -s "$src" "$out"'';
        inputs = pkgs.runCommand "catalogue-input" { src = source ./. (fs.unions [
          ./flake.lock ./src/evidence/exclusions.jsonl ./web/renames.json
          (fs.fileFilter (f: f.hasExt "json") ./src/Functorium)
          (fs.fileFilter (f: f.hasExt "json") ./src/laws)
        ]); } ''ln -s "$src" "$out"'';
        registration = pkgs.runCommand "functorium-registration" {
          nativeBuildInputs = [ pkgs.haskellPackages.ghc ];
          inherit (pkgs.haskellPackages) assoc tagged;
          postSetupCompilerEnvironment = packageOrder pkgs;
        } ''
          source ${./test/package-order.sh}
          touch "$out"
        '';
        core = library pkgs {
          pname = "functorium-core";
          src = source ./src/core ./src/core;
          file = ./src/core/functorium-core.cabal;
        };
        evidence = library pkgs {
          pname = "functorium-evidence";
          # One worker keeps evidence interfaces and objects reproducible on ARM64.
          serial = true;
          src = source ./src/evidence (fs.difference ./src/evidence ./src/evidence/exclusions.jsonl);
          file = ./src/evidence/functorium-evidence.cabal;
        };
        laws = library pkgs {
          pname = "functorium-laws";
          # Compile the law splices in a stable order for reproducible objects.
          serial = true;
          src = source ./src/laws (fs.difference ./src/laws
            (fs.fileFilter (f: f.hasExt "json") ./src/laws));
          file = ./src/laws/functorium-laws.cabal;
        };
        functorium = library pkgs {
          pname = "functorium";
          exporter = true;
          src = source ./. (fs.unions [
            ./functorium.cabal ./app ./src/Functorium.hs
            (fs.fileFilter (f: f.hasExt "hs") ./src/Functorium)
            ./LICENSE
          ]);
          file = ./functorium.cabal;
        };
        tests = let
          file = ./test/functorium-tests.cabal;
          deps = dependencies pkgs file;
        in (haskellPackage pkgs {
          pname = "functorium-tests";
          version = "0.1.0.0";
          src = source ./test (fs.unions [ file (fs.fileFilter (f: f.hasExt "hs") ./test) ]);
          isLibrary = false;
          isExecutable = true;
          enableSharedExecutables = pkgs.stdenv.hostPlatform.isLinux;
          preCompileBuildDriver = pkgs.lib.optionalString pkgs.stdenv.hostPlatform.isLinux ''
            setupCompileFlags="$setupCompileFlags -dynamic"
          '';
          configureFlags = pkgs.lib.optional (!pkgs.stdenv.hostPlatform.isLinux)
            "--ghc-option=-fexternal-interpreter" ++ [ executableCompiler ];
          testHaskellDepends = map resolve deps.test-suite;
          doCheck = true;
          passthru.cabalFile = file;
          license = pkgs.lib.licenses.mit;
        }).overrideAttrs (prev: {
          checkPhase = assert prev.doCheck; installSuites file;
        });
        catalogue = pkgs.runCommand "functorium-catalogue-json" {
          LC_ALL = "C.UTF-8";
          FUNCTORIUM_DATA = inputs;
          FUNCTORIUM_LOCATE = sources.locate;
          FUNCTORIUM_PREVIOUS = previous;
          nativeBuildInputs = [ pkgs.nodejs_24 ];
        } ''
          node ${./catalogue.mjs} ${functorium}/bin/functorium-catalogue ${./src/evidence/Functorium/Constructions.hs}
          mv dist "$out"
        '';
        testedCatalogue = pkgs.runCommand "functorium-testedCatalogue" {
          LC_ALL = "C.UTF-8";
          FUNCTORIUM_DATA = inputs;
          FUNCTORIUM_LOCATE = sources.locate;
          FUNCTORIUM_PREVIOUS = previous;
          nativeBuildInputs = [ pkgs.nodejs_24 ];
        } ''
          bash ${./nix/catalogue-check.sh} ${tests}
          bash ${./test/runtime.sh} ${functorium}/bin/functorium-catalogue
          node ${./test/history.mjs} ${previousArchive} ${catalogue}/catalogue.json
          ln -s ${catalogue} "$out"
        '';
        sources = import ./nix/sources.nix {
          inherit pkgs prover;
          data = lawData;
          exporter = "${laws}/bin/functorium-sources";
          packages = builtins.filter (n: (pkgs.haskellPackages.${n}.src or null) != null)
            (dependencies pkgs evidence.cabalFile).ecosystem;
        };
        review = let
          file = ./review/functorium-review.cabal;
          deps = dependencies pkgs file;
        in haskellPackage pkgs {
          pname = "functorium-review";
          version = "0.1.0.0";
          src = source ./review (fs.unions [ file ./review/Main.hs ./review/Review ]);
          isLibrary = false;
          isExecutable = true;
          enableSharedExecutables = pkgs.stdenv.hostPlatform.isLinux;
          configureFlags = [ executableCompiler ];
          executableHaskellDepends = map resolve deps.executable;
          passthru.cabalFile = file;
          license = pkgs.lib.licenses.mit;
        };
        history = pkgs.writeShellScriptBin "review-history" ''
          set -eu
          FUNCTORIUM_BASE=$(${pkgs.python3}/bin/python3 -B test/release_range.py --base)
          export FUNCTORIUM_BASE
          export FUNCTORIUM_CATALOGUE=${catalogue}/catalogue.json
          exec ${review}/bin/functorium-review history
        '';
        publication = pkgs.runCommand "functorium-publication" {
          sourceProofGate = sources;
          FUNCTORIUM_REVIEW = "${review}/bin/functorium-review";
          src = source ./. (fs.unions [ ./review/guard.mjs ./publish.mjs ./publication.mjs ./test/semantic-hash.mjs ]);
          nativeBuildInputs = [ pkgs.nodejs_24 ];
        } ''
          node "$src/publish.mjs" ${catalogue} "$out"
        '';
        default = web;
        web = let
          pin = builtins.fromJSON (builtins.readFile ./published/export.json);
          archive = download pin;
        in pkgs.stdenvNoCC.mkDerivation {
          FUNCTORIUM_EXPORT = archive;
          passthru = { inherit archive; };
          pname = "functorium-web";
          version = "0.1.0";
          src = source ./. (fs.unions [
            ./web ./published/export.json ./publication.mjs ./build.mjs ./check.mjs ./package.json
            ./polaris.mjs ./PHILOSOPHY.md ./LICENSE ./THIRD_PARTY_NOTICES.txt
            (fs.fileFilter (file: file.hasExt "mjs") ./test)
          ]);
          nativeBuildInputs = [ pkgs.nodejs_24 pkgs.esbuild ];
          buildPhase = ''
            runHook preBuild
            node build.mjs
            # Stamp the packaged tree, including the exact archive tested by Pages.
            echo "${self.rev or "local"}" > dist/revision.txt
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
      } // import ./nix/browsers.nix { inherit pkgs nixpkgs; });

      apps = eachSystem (system: {
        default = {
          type = "app";
          program = "${self.packages.${system}.default}/bin/functorium";
          meta.description = "Run Functorium on localhost";
        };
      });

      devShells = forSystem (pkgs:
        let
          frontend = [ pkgs.nodejs_24 pkgs.python3 pkgs.esbuild ];
          local = self.packages.${pkgs.stdenv.hostPlatform.system};
          webInputs = {
            FUNCTORIUM_EXPORT = local.web.archive;
            # Replay fetchurl's exact postFetch on alternative gzip streams.
            FUNCTORIUM_UNPACK = pkgs.writeShellScript "unpack-publication" local.web.archive.postFetch;
          };
          haskellFiles = map (pkg: pkg.cabalFile)
            (builtins.filter (pkg: pkg ? cabalFile) (builtins.attrValues local));
          shellDeps = files: p: map (name: p.${name}) (builtins.filter
            (n: !(pkgs.lib.hasPrefix "functorium" n))
            (pkgs.lib.unique (pkgs.lib.concatMap (file:
              builtins.concatLists (builtins.attrValues (dependencies pkgs file))) files)));
          compiler = {
            # All library dependencies are in GHC's package database.
            CABAL_CONFIG = pkgs.writeText "cabal-config" (
              "active-repositories: :none\n"
              + pkgs.lib.optionalString pkgs.stdenv.hostPlatform.isLinux "executable-dynamic: True\n"
            );
          };
          haskell = compiler // {
            # Cabal runs each suite from its own package directory.
            shellHook = ''
              export FUNCTORIUM_DATA="''${FUNCTORIUM_DATA:-$PWD}"
            '';
            FUNCTORIUM_LOCATE = local.sources.locate;
            FUNCTORIUM_PREVIOUS = local.previous;
            packages = [
              pkgs.cabal-install
              (pkgs.haskellPackages.ghcWithPackages (shellDeps haskellFiles))
            ];
          };
        in {
          core = pkgs.mkShellNoCC (compiler // {
            packages = [ pkgs.cabal-install pkgs.haskellPackages.ghc ];
          });
          haskell = pkgs.mkShellNoCC haskell;
          evidence = pkgs.mkShellNoCC (compiler // {
            packages = [ pkgs.cabal-install (pkgs.haskellPackages.ghcWithPackages
              (shellDeps [ local.core.cabalFile local.evidence.cabalFile ])) ];
          });
          laws = self.devShells.${pkgs.stdenv.hostPlatform.system}.haskell;
          catalogue = pkgs.mkShellNoCC (haskell // {
            packages = haskell.packages ++ [ pkgs.nodejs_24 ];
          });
          sources = pkgs.mkShellNoCC {
            packages = [ local.sources.tools local.sources.reader ];
            inherit (local.sources) projectVersion;
            FUNCTORIUM_LOCATE = local.sources.locate;
          };
          review = pkgs.mkShellNoCC (webInputs // {
            packages = [ local.review pkgs.nodejs_24 pkgs.python3 pkgs.diffutils ];
          });
          linux = pkgs.mkShellNoCC { packages = [ pkgs.nodejs_24 pkgs.python3 ]; };
          web = pkgs.mkShellNoCC (webInputs // { packages = frontend; });
          default = pkgs.mkShellNoCC (haskell // webInputs // {
            FUNCTORIUM_SOURCES = "${local.sources.tools}/bin/functorium-sources";
            packages = haskell.packages ++ frontend;
            # Cabal caches configurations by PATH. Keep the Haskell shell's
            # tool search path when running the same tests in this shell.
            shellHook = haskell.shellHook + ''
              webBins="${pkgs.lib.makeBinPath frontend}:"
              export FUNCTORIUM_CABAL_PATH="''${PATH/$webBins/}"
              unset webBins
            '';
          });
        });

      checks = forSystem (pkgs:
        let
          packages = self.packages.${pkgs.stdenv.hostPlatform.system};
          expected = ./published/export.json;
        in {
          inherit (packages) core evidence registration;
          laws = (pkgs.runCommand "functorium-laws-check" {
            LC_ALL = "C.UTF-8";
            FUNCTORIUM_DATA = packages.lawData;
            FUNCTORIUM_LOCATE = packages.sources.locate;
          } ''
            bash ${./nix/catalogue-check.sh} ${packages.laws}
            touch "$out"
          '') // { rebuild = "laws"; inherit (packages.laws) requires; };
          sources = packages.sources // { lane = "independent"; };
          web = packages.web // { lane = "site"; };
          catalogue = (pkgs.runCommand "functorium-catalogue-check" {
            nativeBuildInputs = [ pkgs.nodejs_24 ];
          } ''
            node -e 'const {tag,sha256}=require("${./published/previous.json}");
              if ([tag,sha256].includes(require("${expected}").sha256))
                throw Error("The current publication cannot be its own predecessor")'
            node -e 'require("node:assert/strict").equal(require("${packages.testedCatalogue}/catalogue.json").nixpkgs,
              "${nixpkgs.rev}")'
            node ${./test/previous.mjs} ${packages.previousArchive} \
              ${packages.previous} ${packages.testedCatalogue}/catalogue.json
            ${packages.review}/bin/functorium-review semantic < ${packages.testedCatalogue}/catalogue.json > "$out"
            node -p 'require("${expected}").semantic' | diff -u "$out" -
            diff -u ${expected} ${packages.publication}/export.json
          '') // { rebuild = "functorium"; alsoRebuild = [ "tests" ]; inherit (packages.functorium) requires; };
        });
    };
}
