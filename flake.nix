{
  description = "Bottega: a total language with dependent types, in the shape of Pie";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";
  # The applications tried on top of the language live in the branch storico. Other flakes still
  # take them from here (lib.banco, packages.bottega with Ocra inside): this flake
  # hands them on as that branch gives them, so nothing that names github:avit-io/bottega breaks.
  # ponytail: a forward, not a home; drop it when those flakes name the branch themselves.
  inputs.storico = { url = "github:avit-io/bottega/storico"; inputs.nixpkgs.follows = "nixpkgs"; };
  # Ocra, the visual language of avit-io, for the colours of the site. As source, without
  # evaluating its flake.
  inputs.ocra = { url = "github:avit-io/ocra"; flake = false; };

  outputs = { self, nixpkgs, storico, ocra, ... }:
    let
      # ponytail: x86_64-linux only; genAttrs over systems when needed.
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};

      # What the checks and the site read: the language, its tests and book, the site. Not the
      # whole repository: flake.lock may be rewritten while the flake is evaluated, and a source that
      # changes under evaluation stops Nix.
      source = pkgs.lib.fileset.toSource {
        root = ./.;
        fileset = pkgs.lib.fileset.unions [ ./lisp ./bottega ./tests ./book ./doc ./tools ./logo.svg ./Makefile ];
      };

      # The site, doc/: Scribble in the colours of Ocra. Every module it shows is checked by Emacs
      # while it is built, and the Emacs Lisp it shows is computed then (doc/common.rkt). Racket is
      # here for Scribble only.
      site = pkgs.runCommand "bottega-site" { nativeBuildInputs = [ pkgs.racket pkgs.emacs-nox ]; } ''
        export HOME=$TMPDIR
        cp -r ${source} src && chmod -R u+w src && cd src
        make site OCRA=${ocra}/lisp
        cp -r _build/bottega $out
      '';
    in {
      inherit (storico) nixosModules templates;
      # Not lib.ponteggio: the name is avit-io/ponteggio's now, and nothing takes it from here.
      lib = removeAttrs storico.lib [ "ponteggio" ];
      # The site is this branch's; the rest is handed on from storico.
      packages.${system} = storico.packages.${system} // { inherit site; };

      # nix flake check: lisp/ compiles without a warning, and the tests pass (make test), from
      # scratch: the book, the cases of the core, the backend run by Emacs, the mode, Ocra.
      checks.${system} = {
        tests = pkgs.runCommand "bottega-tests" { nativeBuildInputs = [ pkgs.emacs-nox ]; } ''
          export HOME=$TMPDIR
          cp -r ${source} src && chmod -R u+w src && cd src
          make test
          touch $out
        '';
        inherit site;
      };

      # Emacs for the language, Racket for the site.
      devShells.${system}.default = pkgs.mkShell {
        packages = [ pkgs.emacs-nox pkgs.racket ];
      };
    };
}
