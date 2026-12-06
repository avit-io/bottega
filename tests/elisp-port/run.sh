#!/bin/sh
# The Emacs Lisp checker on bottega's own tests. From the repository: sh tests/elisp-port/run.sh
# With racket in the PATH, also: the Emacs Lisp it generates is the Racket backend's, byte for byte.
set -e
cd "$(dirname "$0")/../.."
E="emacs --batch -Q -L lisp"
$E -f batch-byte-compile lisp/bottega*.el
$E -l tests/elisp-port/run-book.el
$E -l tests/elisp-port/run-cases.el tests/elisp-port/cases.txt
$E -l tests/elisp-port/run-modules.el
$E -l tests/elisp-port/run-mode.el
$E -l tests/elisp-port/run-require.el 2>/dev/null
if command -v racket >/dev/null; then
  t=$(mktemp -d)
  PLTCOLLECTS="$PWD:" racket -l bottega/elisp -- tests/elisp/esempi.rkt esempi > "$t/racket.el"
  $E -l bottega -f bottega-batch-compile tests/elisp/esempi.rkt esempi > "$t/emacs.el"
  cmp "$t/racket.el" "$t/emacs.el" && echo "esempi.el: the two backends write the same file"
  rm -r "$t"
fi
