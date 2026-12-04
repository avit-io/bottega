{
  description = "Bottega: one language, many worlds (disegno, banco, ponteggio, prospettiva, affresco)";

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
          raco make bottega/main.rkt bottega/run.rkt ocra/main.rkt bottega/lib/*.rkt prospettiva/render.rkt \
                    disegno/run.rkt disegno/lib/*.rkt \
                    affresco/run.rkt affresco/lib/*.rkt \
                    ponteggio/world.rkt ponteggio/lib/*.rkt \
                    banco/main.rkt banco/lib/*.rkt \
                    bottegaos/machine.rkt bottegaos/lib/reflect.rkt
        '';
        installPhase = ''
          mkdir -p $out/share/bottega
          cp -r info.rkt bottega prospettiva disegno affresco ponteggio banco bottegaos ocra $out/share/bottega/
          makeWrapper ${pkgs.racket}/bin/racket $out/bin/racket --set PLTCOLLECTS "$out/share/bottega:"
          makeWrapper ${pkgs.racket}/bin/raco $out/bin/raco --set PLTCOLLECTS "$out/share/bottega:"
        '';
      };

      # banco, with its home: the packages whose programs are names inside a ponteggio place too,
      # beside the place's own tools (banco/ARCHITECTURE.md, P5). Declared, so it is reproduced.
      #   bottega.lib.banco { home = [ pkgs.git pkgs.tmux my-neovim ]; init = ./init.banco; collections = [ ./lib ]; }
      # init: a banco file of the user's own definitions, read before the first line (main.rkt).
      # collections: directories of the user's libraries, required by name: (require shop/deploy) is
      # lib/shop/deploy.rkt. At the prompt a require is by name or absolute, never relative (main.rkt).
      # dagger and bottega's engine are there for the session banco opens at the first step of Dagger.
      banco = { home ? [ ], init ? null, collections ? [ ] }:
        pkgs.runCommand "banco" { nativeBuildInputs = [ pkgs.makeWrapper ]; meta.mainProgram = "banco"; } ''
          makeWrapper ${pkgs.racket}/bin/racket $out/bin/banco --set PLTCOLLECTS "${pkgs.lib.concatMapStrings (c: "${c}:") collections}${bottega}/share/bottega:" \
            --suffix PATH : ${dagger}/bin --set-default BOTTEGA_ENGINE ${engine} \
            --set BANCO_HOME_PATH "${pkgs.lib.makeBinPath home}" \
            ${pkgs.lib.optionalString (init != null) "--set BANCO_INIT ${init}"} \
            --add-flags "${bottega}/share/bottega/banco/main.rkt"
        '';

      # A prospettiva model, built: its types and theorems are checked, and every environment
      # becomes <env>/values.yaml in the output. No IFD: Nix builds the files, it does not read them.
      #   bottega.lib.prospettiva { src = ./.; model = "model.rkt"; }
      # ponytail: one derivation for all the environments; one each would mean listing them here too.
      prospettiva = { src, model, name ? "prospettiva" }:
        pkgs.runCommand name { } ''
          export HOME=$TMPDIR
          ${bottega}/bin/racket ${src}/${model} run $out
        '';

      # What reads a repo's ponteggio.rkt, and composes an issue: only the core, prospettiva and
      # ponteggio, so that a change elsewhere in bottega does not make every devShell evaluate it again.
      projector = pkgs.stdenvNoCC.mkDerivation {
        pname = "ponteggio";
        version = "0.1";
        src = pkgs.lib.fileset.toSource {
          root = ./.;
          fileset = pkgs.lib.fileset.unions [ ./info.rkt ./bottega ./prospettiva
            ./ponteggio/lib.rkt ./ponteggio/project.rkt ./ponteggio/compose.rkt ./ponteggio/main.rkt ./ponteggio/factotum.rkt ./ponteggio/read.rkt
          ];
        };
        nativeBuildInputs = [ pkgs.racket pkgs.makeWrapper ];
        meta.mainProgram = "ponteggio";
        buildPhase = ''
          export HOME=$TMPDIR PLTCOLLECTS="$PWD:"
          raco make ponteggio/project.rkt ponteggio/main.rkt
        '';
        installPhase = ''
          mkdir -p $out/share && cp -r . $out/share/bottega
          makeWrapper ${pkgs.racket}/bin/racket $out/bin/ponteggio-project \
            --set PLTCOLLECTS "$out/share/bottega:" --add-flags "$out/share/bottega/ponteggio/project.rkt"
          makeWrapper ${pkgs.racket}/bin/racket $out/bin/ponteggio --suffix PATH : ${pkgs.lib.makeBinPath [ pkgs.git pkgs.bubblewrap pkgs.awscli2 pkgs.kubectl ]} \
            --set PLTCOLLECTS "$out/share/bottega:" --set PONTEGGIO "$out/bin/ponteggio" --add-flags "$out/share/bottega/ponteggio/main.rkt"
        '';
      };

      # A tool { name, version } as a package: a nixpkgs attribute, or one of `tools`, at least at
      # the version. A package without a version (a wrapper) passes only a tool declared without one.
      # ponytail: a pre-release (1.0.0-beta.28) is compared by its numbers only, like a Version (§5).
      package = tools: t:
        let
          p = (pkgs // tools).${t.name} or (throw "ponteggio: ${t.name} is neither in nixpkgs nor in tools");
          release = v: builtins.head (builtins.split "-" v);
        in if t.version == "" then p
           else if !(p ? version) then throw "ponteggio: ${t.name} ${t.version} declared, but the package has no version"
           else if pkgs.lib.versionAtLeast (release p.version) t.version then p
           else throw "ponteggio: ${t.name} ${t.version} declared, ${p.version} available";

      # A repo's place as a devShell: its ponteggio.rkt, whose tools are its landing (§3). Import from
      # derivation: Nix runs the place to know the packages, once per version of the file.
      #   devShells.default = bottega.lib.ponteggio { file = ./ponteggio.rkt; };
      ponteggio = { file, tools ? { }, shellHook ? "" }:
        let
          json = pkgs.runCommand "ponteggio-place.json" { } ''
            export HOME=$TMPDIR
            ${projector}/bin/ponteggio-project ${file} > $out
          '';
          place = builtins.fromJSON (builtins.readFile json);
        in pkgs.mkShell { packages = map (package tools) place.tools; inherit shellHook; };

      # The empty building site: the default instance of an issue (ponteggio/ARCHITECTURE.md §4).
      # It never sees the term: `env` reads the landing file, "name version" or "name" per line, and
      # takes the tools that are not in nixpkgs from the repos' packages; `read` reflects nothing,
      # since a repo of this world says what it needs in its ponteggio.rkt.
      # ponytail: two repos exporting the same tool: the last one wins, whatever its version.
      cantiere = {
        read = _: { };
        # A secret named like an ssh key (id_ed25519) means that key, ~/.ssh/<name>.pub: the factotum
        # signs with it, the private key stays outside the place.
        # A secret named aws-<profile> means that profile of ~/.aws/config: the factotum hands its
        # credentials to the process that asks, through credential_process.
        # A secret named kube-<name> means ~/.kube/<name>.config (or the context <name> of ~/.kube/config):
        # the place gets its cluster, and its credentials through an exec plugin. Nothing else has a meaning.
        secret = name:
          if builtins.substring 0 3 name == "id_" then { ssh = name; }
          else if builtins.substring 0 4 name == "aws-" then { aws = builtins.substring 4 (builtins.stringLength name) name; }
          else if builtins.substring 0 5 name == "kube-" then { kube = builtins.substring 5 (builtins.stringLength name) name; }
          else null;
        env = { repos, landing }:
          let
            tools = builtins.foldl' (acc: r: acc // (r.packages.${system} or { })) { } (builtins.attrValues repos);
            line = l: let w = pkgs.lib.splitString " " l; in
              { name = builtins.head w; version = if builtins.length w > 1 then builtins.elemAt w 1 else ""; };
          in pkgs.mkShell {
            packages = map (l: package tools (line l)) (builtins.filter (l: l != "") (pkgs.lib.splitString "\n" landing));
          };
      };

      # An affresco program: compiling it checks its types and proofs; bin/<name> PORT serves it.
      #   bottega.lib.affresco { src = ./.; program = "app.rkt"; name = "app"; }
      affresco = { src, program, name ? "affresco" }:
        pkgs.runCommand name { nativeBuildInputs = [ pkgs.makeWrapper ]; meta.mainProgram = name; } ''
          export HOME=$TMPDIR
          mkdir -p $out/share $out/bin
          cp -r ${src} $out/share/app && chmod -R u+w $out/share/app
          ${bottega}/bin/raco make $out/share/app/${program}
          makeWrapper ${bottega}/bin/racket $out/bin/${name} --add-flags "$out/share/app/${program} run"
        '';
      # The site, docs/: Scribble, styled by Ocra. Every example is a banco session that bottega checks
      # and computes while the site is built (docs/doc.rkt), so a broken example breaks the build.
      site = pkgs.runCommand "bottega-site" { nativeBuildInputs = [ pkgs.racket pkgs.git ]; } ''
        export HOME=$TMPDIR PLTCOLLECTS="${bottega}/share/bottega:"
        cp -r ${self}/docs docs && chmod -R u+w docs
        racket ${bottega}/share/bottega/ocra/main.rkt css > ocra.css
        scribble --htmls ++style ocra.css ++style docs/site.css --dest out docs/bottega.scrbl
        cp -r out/bottega $out
      '';
    in {
      packages.${system} = {
        inherit dagger bottega site;
        ponteggio = projector;                         # nix run .#ponteggio -- [enter] DIR: compose an issue, enter it
        banco = banco { };                             # nix run .#banco: the prompt, with an empty home
        default = bottega;
        example = prospettiva { src = ./cookbook/prospettiva; model = "service.rkt"; name = "service"; };
        counter = affresco { src = ./cookbook/affresco; program = "counter.rkt"; name = "counter"; };
        # BottegaOS, the whole round in a VM: the projected machine boots, its services run with their
        # PORT, banco's reflection inside it agrees, and banco is what the terminal and tmux open.
        # By hand, nix build .#vm -L: not a check, for without KVM (WSL) it takes minutes. ponytail: into checks when the machine has KVM.
        vm = pkgs.testers.runNixOSTest {
          name = "bottegaos-vm";
          nodes.machine = { ... }: {
            imports = [ self.nixosModules.machine self.nixosModules.session ];
            users.users.u = { isNormalUser = true; uid = 1000; linger = true; };
            services.getty.autologinUser = "u";
          };
          testScript =
            let reflect = pkgs.writeText "reflect.banco" "(require bottegaos/lib/reflect bottegaos/machine)\n(reflect the-machine)\n";
            in ''
              def u(cmd): return machine.succeed(f"su - u -c 'XDG_RUNTIME_DIR=/run/user/1000 {cmd}'")
              machine.wait_for_unit("multi-user.target")
              machine.wait_until_succeeds("su - u -c 'XDG_RUNTIME_DIR=/run/user/1000 systemctl --user is-active eco api'")
              assert "PORT=8080" in u("systemctl --user show eco -p Environment")
              assert "PORT=8081" in u("systemctl --user show api -p Environment")
              whole = u("banco ${reflect}")
              print(whole)
              assert "(List Service)" in whole and "eco" not in whole and "api" not in whole, whole
              u("systemctl --user stop api")
              broken = u("banco ${reflect}")
              print(broken)
              assert "api" in broken and "eco" not in broken, broken
              # the session: tty1 logs u in, and the line it takes is banco's, not sh's; so is a tmux window's
              line = '(run (exec "touch" (list "/tmp/from-{}")))'
              machine.send_chars(line.format("tty") + "\n")
              machine.wait_for_file("/tmp/from-tty")
              u("tmux new-session -d -s t")
              u("tmux send-keys -t t \"$(cat ${pkgs.writeText "line.banco" ''(run (exec "touch" (list "/tmp/from-tmux")))''})\" Enter")
              machine.wait_for_file("/tmp/from-tmux")
            '';
        };
      };

      lib = { inherit prospettiva affresco ponteggio cantiere banco; };

      # BottegaOS: bottegaos/machine.rkt projected to systemd user services (bottegaos/ARCHITECTURE.md §5).
      nixosModules.machine = ./bottegaos/module.nix;
      nixosModules.session = import ./bottegaos/session.nix { banco = self.packages.${system}.banco; };   # banco opens at the terminal

      # nix flake check: the example's theorems, and the test suite.
      checks.${system} = {
        example = self.packages.${system}.example;
        counter = self.packages.${system}.counter;
        site = self.packages.${system}.site;             # the documentation's examples still check
        devshell = self.devShells.${system}.default;    # bottega's own ponteggio.rkt, projected
        # The machine, projected: the module evaluates in a NixOS system, and each unit carries its port.
        machine =
          let
            units = (nixpkgs.lib.nixosSystem { inherit system; modules = [ self.nixosModules.machine ]; }).config.systemd.user.units;
            services = (builtins.fromJSON (builtins.readFile ./bottegaos/machine.json)).services;
          in pkgs.runCommand "bottegaos-machine" { } (pkgs.lib.concatMapStrings (s: ''
            grep -qx 'Environment="PORT=${toString s.port}"' ${units."${s.name}.service".unit}/${s.name}.service
          '') services + "touch $out\n");
        tests = pkgs.runCommand "bottega-tests" { nativeBuildInputs = [ pkgs.git ]; } ''
          export HOME=$TMPDIR
          cp -r ${self} src && chmod -R u+w src && cd src
          PLTCOLLECTS="$PWD:" ${pkgs.racket}/bin/raco test tests/ disegno/graphql.rkt bottega/core/primitives.rkt ocra/main.rkt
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
            export PLTCOLLECTS="$(git rev-parse --show-toplevel 2>/dev/null || pwd):"   # from a subdirectory too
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
