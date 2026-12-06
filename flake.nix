{
  description = "Bottega: a total language with dependent types, in the shape of Pie";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";
  # The applications tried on top of the language live in the branch storico. Other flakes still
  # take them from here (lib.ponteggio, lib.banco, packages.bottega with Ocra inside): this flake
  # hands them on as that branch gives them, so nothing that names github:avit-io/bottega breaks.
  # ponytail: a forward, not a home; drop it when those flakes name the branch themselves.
  inputs.storico = { url = "github:avit-io/bottega/storico"; inputs.nixpkgs.follows = "nixpkgs"; };

  outputs = { self, nixpkgs, storico, ... }:
    let
      # ponytail: x86_64-linux only; genAttrs over systems when needed.
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};

      # What the checks and the site read: the language, its tests and book, Ocra, the site. Not the
      # whole repository: flake.lock may be rewritten while the flake is evaluated, and a source that
      # changes under evaluation stops Nix.
      source = pkgs.lib.fileset.toSource {
        root = ./.;
        fileset = pkgs.lib.fileset.unions [ ./bottega ./tests ./book ./ocra ./doc ./logo.svg ];
      };

      # The site, doc/: Scribble in the colours of Ocra. Every module it shows is checked by the
      # kernel while it is built, and the Emacs Lisp it shows is computed then (doc/common.rkt).
      site = pkgs.runCommand "bottega-site" { } ''
        export HOME=$TMPDIR
        cp -r ${source} src && chmod -R u+w src && cd src
        export PLTCOLLECTS="$PWD:"
        ${pkgs.racket}/bin/racket ocra/main.rkt css > ocra.css
        ${pkgs.racket}/bin/raco scribble --htmls ++style ocra.css ++style doc/style.css \
          --dest out doc/bottega.scrbl
        cp -r out/bottega $out
      '';
    in {
      inherit (storico) lib nixosModules templates;
      # The site is this branch's; the rest is handed on from storico.
      packages.${system} = storico.packages.${system} // { inherit site; };

      # nix flake check: the test suite, from scratch.
      # Emacs: tests/elisp.rkt runs the code the Emacs Lisp backend generates.
      checks.${system} = {
        tests = pkgs.runCommand "bottega-tests" { nativeBuildInputs = [ pkgs.emacs-nox ]; } ''
          export HOME=$TMPDIR
          cp -r ${source} src && chmod -R u+w src && cd src
          PLTCOLLECTS="$PWD:" ${pkgs.racket}/bin/raco test tests/ bottega/core/primitives.rkt ocra/main.rkt
          touch $out
        '';
        inherit site;
      };

      # PLTCOLLECTS: the repository is the bottega collection, without raco pkg install.
      devShells.${system}.default = pkgs.mkShell {
        packages = [ pkgs.racket ];
        shellHook = ''export PLTCOLLECTS="$(git rev-parse --show-toplevel 2>/dev/null || pwd):"'';
      };
    };
}
