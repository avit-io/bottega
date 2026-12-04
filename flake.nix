{
  description = "Bottega: a total language with dependent types, in the shape of Pie";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";

  outputs = { self, nixpkgs, ... }:
    let
      # ponytail: x86_64-linux only; genAttrs over systems when needed.
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};
    in {
      # nix flake check: the test suite, from scratch.
      checks.${system}.tests = pkgs.runCommand "bottega-tests" { } ''
        export HOME=$TMPDIR
        cp -r ${self} src && chmod -R u+w src && cd src
        PLTCOLLECTS="$PWD:" ${pkgs.racket}/bin/raco test tests/ bottega/core/primitives.rkt ocra/main.rkt
        touch $out
      '';

      # PLTCOLLECTS: the repository is the bottega collection, without raco pkg install.
      devShells.${system}.default = pkgs.mkShell {
        packages = [ pkgs.racket ];
        shellHook = ''export PLTCOLLECTS="$(git rev-parse --show-toplevel 2>/dev/null || pwd):"'';
      };
    };
}
