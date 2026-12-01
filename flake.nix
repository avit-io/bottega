{
  description = "Bottega: a Racket core with three dialects, disegno, prospettiva and affresco";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";

  outputs = { self, nixpkgs, ... }:
    let
      # ponytail: x86_64-linux only, like disegno; genAttrs over systems when needed.
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};

      # Dagger 1.0, still in beta: the latest one published on dl.dagger.io.
      # ponytail: back to github:dagger/nix when 1.0 is out.
      dagger = pkgs.stdenvNoCC.mkDerivation rec {
        pname = "dagger";
        version = "1.0.0-beta.28";
        src = pkgs.fetchurl {
          url = "https://dl.dagger.io/dagger/releases/${version}/dagger_v${version}_linux_amd64.tar.gz";
          hash = "sha256-q9n36V8DxRfjPPurCRf6FZPXPgiNaTBCWYhPikfMYaE=";
        };
        sourceRoot = ".";
        installPhase = "install -Dm755 dagger $out/bin/dagger";
      };

      # The Dagger engine, behind a TLS-inspecting proxy. Normally the CLI starts its
      # own engine on the host's Docker; behind the proxy that engine cannot pull images. So
      # Bottega starts one with the host's CA bundle mounted: the engine installs the CAs from
      # /usr/local/share/ca-certificates and passes them to the containers it runs.
      # BOTTEGA_HOST_CA picks the bundle: a host path, or none; by default the system's.
      # Prints the engine's name, or nothing if Dagger's own will do.
      # ponytail: if the host's bundle changes, `docker rm -f bottega-engine-v…` and it is recreated.
      engine = pkgs.writeShellScript "bottega-engine" ''
        host_ca="''${BOTTEGA_HOST_CA:-}"
        if [ -z "$host_ca" ] && [ -e /etc/ssl/certs/ca-bundle.crt ]; then
          host_ca=$(readlink -f /etc/ssl/certs/ca-bundle.crt)
        fi
        [ -n "$host_ca" ] && [ "$host_ca" != none ] || exit 0
        name=bottega-engine-v${dagger.version}
        if [ "$(docker inspect -f '{{.State.Running}}' $name 2>/dev/null)" != true ]; then
          docker rm -f $name >/dev/null 2>&1
          docker run -d --privileged --name $name \
            -v "$host_ca:/usr/local/share/ca-certificates/host-bundle.crt:ro" \
            -v $name:/var/lib/dagger registry.dagger.io/engine:v${dagger.version} >/dev/null
        fi
        echo $name
      '';
      # Bottega as a package: the repository's collections, compiled, and a racket that sees them.
      # The flake's source is what git tracks, so compiled/ stays out.
      bottega = pkgs.stdenvNoCC.mkDerivation {
        pname = "bottega";
        version = "0.1";
        src = self;
        nativeBuildInputs = [ pkgs.racket pkgs.makeWrapper ];
        buildPhase = ''
          export HOME=$TMPDIR PLTCOLLECTS="$PWD:"
          raco make bottega/main.rkt bottega/lib/*.rkt prospettiva/render.rkt prospettiva/language.rkt \
                    disegno/run.rkt disegno/language.rkt disegno/lib/*.rkt \
                    affresco/run.rkt affresco/language.rkt affresco/lib/*.rkt \
                    ponteggio/language.rkt ponteggio/lang/reader.rkt
        '';
        installPhase = ''
          mkdir -p $out/share/bottega
          cp -r info.rkt bottega prospettiva disegno affresco ponteggio $out/share/bottega/
          makeWrapper ${pkgs.racket}/bin/racket $out/bin/racket --set PLTCOLLECTS "$out/share/bottega:"
          makeWrapper ${pkgs.racket}/bin/raco $out/bin/raco --set PLTCOLLECTS "$out/share/bottega:"
        '';
      };

      # A prospettiva model, built: its types and theorems are checked, and every environment
      # becomes <env>/values.yaml in the output. No IFD: Nix builds the files, it does not read them.
      #   bottega.lib.prospettiva { src = ./.; model = "model.rkt"; }
      # ponytail: one derivation for all the environments; one each would mean listing them here too.
      prospettiva = { src, model, name ? "prospettiva" }:
        pkgs.runCommand name { } ''
          export HOME=$TMPDIR
          ${bottega}/bin/racket ${src}/${model} render $out
        '';

      # What reads a repo's ponteggio.rkt, and composes an issue: only the core, prospettiva and
      # ponteggio, so that a change elsewhere in bottega does not make every devShell evaluate it again.
      projector = pkgs.stdenvNoCC.mkDerivation {
        pname = "ponteggio";
        version = "0.1";
        src = pkgs.lib.fileset.toSource {
          root = ./.;
          fileset = pkgs.lib.fileset.unions [ ./info.rkt ./bottega ./prospettiva
            ./ponteggio/lib.rkt ./ponteggio/project.rkt ./ponteggio/compose.rkt ./ponteggio/main.rkt ./ponteggio/read.rkt
            ./ponteggio/dialect.rkt ./ponteggio/surface.rkt ./ponteggio/language.rkt ./ponteggio/lang ];
        };
        nativeBuildInputs = [ pkgs.racket pkgs.makeWrapper ];
        meta.mainProgram = "ponteggio";
        buildPhase = ''
          export HOME=$TMPDIR PLTCOLLECTS="$PWD:"
          raco make ponteggio/project.rkt ponteggio/main.rkt ponteggio/language.rkt ponteggio/lang/reader.rkt
        '';
        installPhase = ''
          mkdir -p $out/share && cp -r . $out/share/bottega
          makeWrapper ${pkgs.racket}/bin/racket $out/bin/ponteggio-project \
            --set PLTCOLLECTS "$out/share/bottega:" --add-flags "$out/share/bottega/ponteggio/project.rkt"
          makeWrapper ${pkgs.racket}/bin/racket $out/bin/ponteggio --suffix PATH : ${pkgs.lib.makeBinPath [ pkgs.git pkgs.bubblewrap ]} \
            --set PLTCOLLECTS "$out/share/bottega:" --add-flags "$out/share/bottega/ponteggio/main.rkt"
        '';
      };

      # A place as a devShell: a repo's ponteggio.rkt, or an issue's term.rkt, whose tools are the
      # landing (ponteggio/ARCHITECTURE.md §3). Import from derivation: Nix runs the place to know
      # the packages, once per version of the file.
      #   devShells.default = bottega.lib.ponteggio { file = ./ponteggio.rkt; };
      # A tool is a nixpkgs attribute, or one of `tools`, at least at the declared version.
      # ponytail: a pre-release (1.0.0-beta.28) is compared by its numbers only, like a Version (§5).
      ponteggio = { file, tools ? { }, shellHook ? "" }:
        let
          json = pkgs.runCommand "ponteggio-place.json" { } ''
            export HOME=$TMPDIR
            ${projector}/bin/ponteggio-project ${file} > $out
          '';
          place = builtins.fromJSON (builtins.readFile json);
          release = v: builtins.head (builtins.split "-" v);
          # A package without a version (a wrapper) passes only a tool declared without one.
          package = t:
            let p = (pkgs // tools).${t.name} or (throw "ponteggio: ${t.name} is neither in nixpkgs nor in tools");
            in if t.version == "" then p
               else if !(p ? version) then throw "ponteggio: ${t.name} ${t.version} declared, but the package has no version"
               else if pkgs.lib.versionAtLeast (release p.version) t.version then p
               else throw "ponteggio: ${t.name} ${t.version} declared, ${p.version} available";
        in pkgs.mkShell { packages = map package place.tools; inherit shellHook; };

      # An affresco program: compiling it checks its types and proofs; bin/<name> PORT serves it.
      #   bottega.lib.affresco { src = ./.; program = "app.rkt"; name = "app"; }
      affresco = { src, program, name ? "affresco" }:
        pkgs.runCommand name { nativeBuildInputs = [ pkgs.makeWrapper ]; meta.mainProgram = name; } ''
          export HOME=$TMPDIR
          mkdir -p $out/share $out/bin
          cp -r ${src} $out/share/app && chmod -R u+w $out/share/app
          ${bottega}/bin/raco make $out/share/app/${program}
          makeWrapper ${bottega}/bin/racket $out/bin/${name} --add-flags "$out/share/app/${program} serve"
        '';
    in {
      packages.${system} = {
        inherit dagger bottega;
        ponteggio = projector;                         # nix run .#ponteggio -- [enter] DIR: compose an issue, enter it
        default = bottega;
        example = prospettiva { src = ./cookbook/prospettiva; model = "service.rkt"; name = "service"; };
        counter = affresco { src = ./cookbook/affresco; program = "counter.rkt"; name = "counter"; };
      };

      lib = { inherit prospettiva affresco ponteggio; };

      # nix flake check: the example's theorems, and the test suite.
      checks.${system} = {
        example = self.packages.${system}.example;
        counter = self.packages.${system}.counter;
        devshell = self.devShells.${system}.default;    # bottega's own ponteggio.rkt, projected
        tests = pkgs.runCommand "bottega-tests" { nativeBuildInputs = [ pkgs.git ]; } ''
          export HOME=$TMPDIR
          cp -r ${self} src && chmod -R u+w src && cd src
          PLTCOLLECTS="$PWD:" ${pkgs.racket}/bin/raco test tests/ disegno/graphql.rkt bottega/core/primitives.rkt affresco/ocra.rkt
          touch $out
        '';
      };

      # nix flake init -t github:avit-io/bottega#prospettiva
      templates.prospettiva = {
        path = ./cookbook/prospettiva;
        description = "A prospettiva model: one service, its environments as projections, built by Nix";
      };
      templates.affresco = {
        path = ./cookbook/affresco;
        description = "An affresco program: Elm's architecture, total, on the server; its proofs are its tests";
      };

      devShells.${system} = {
        # The tools are those ponteggio.rkt declares: bottega is a repo like the others.
        # PLTCOLLECTS: the repository is the bottega collection, without raco pkg install.
        default = ponteggio {
          file = ./ponteggio.rkt;
          tools = { inherit dagger; };
          shellHook = ''
            export PLTCOLLECTS="$PWD:"
            export DAGGER_NO_NAG=1
            name=$(${engine})
            if [ -n "$name" ]; then export DAGGER_ENGINE=container://$name; fi
          '';
        };

        # bare: racket without ponteggio, for when ponteggio/lib.rkt itself is broken and the
        # default shell, which needs it to read ponteggio.rkt, cannot start.
        #   nix develop .#bare
        bare = pkgs.mkShell {
          packages = [ pkgs.racket dagger ];
          shellHook = ''export PLTCOLLECTS="$PWD:"'';
        };
      };
    };
}
