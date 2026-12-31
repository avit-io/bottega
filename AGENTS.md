# Bottega

A total language with dependent types, in the shape of Pie, written in Emacs Lisp. What it is and how
it is made: `README.md` and `lisp/README.md`.

Before changing anything read, whole:

- a module, `*.bottega`: `.agents/skills/bottega/SKILL.md`.
- the Emacs Lisp: `.agents/skills/law-first/SKILL.md`, the order of a change, and
  `.agents/skills/good-parts/SKILL.md`, how it is written. If nothing has to behave in a new way,
  `.agents/skills/refactoring/SKILL.md` in place of the first.
- a new kind of value, in either: `.agents/skills/in-and-out/SKILL.md`.

**That what is false has no proof comes before everything else.** What the kernel does not look at again
is trusted: levels, positivity, patterns, coverage, termination, the primitives. A change there starts from
a case in `tests/cases.txt` that is accepted and must not be, and looks for others like it. When in
doubt it refuses.

- `good-parts` holds for new code, and for the edges: the reader, the backend, the mode, the line. The
  evaluator, the unifier and what stands on them were ported form for form and assign for speed: do
  not rewrite them on the way.
- A primitive depends on its arguments and on nothing that Emacs lets one set, and the backend's
  is the same function.
- Documents, the book and the site are in Italian; code, its comments, commits and pull requests in English.
- `doc/esempio-emacs.el` is written by `make doc`: do not edit it.

Tests: `make test`, which compiles without warnings too. One module: `make check M=…`.
The path through Sigillo has its own: `make sigillo`, with Sigillo beside this clone or `SIGILLO=…`.

The skills named in `.agents/external-skills` come from other repositories: do not edit them here.
