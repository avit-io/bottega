# Bottega: everything runs in Emacs; Racket only builds the site (Scribble).
#
#   make            compile lisp/ and run the tests
#   make test       the tests: the book, the cases of the core, the backend, the mode, Ocra
#   make check M=book/03-functions.bot     check one module (or several: M="a.bot b.bot")
#   make site       the site, in _build/bottega (raco scribble)
#   make logo       logo.svg, drawn again (it is the same: the seed is fixed)
#   make ocra O=css                        one of Ocra's outputs (css, tmux, nvim, …), on stdout

EMACS ?= emacs
RACO  ?= raco
BATCH  = $(EMACS) --batch -Q -L lisp

LISP = $(wildcard lisp/bottega*.el)

all: compile test

compile: $(LISP:.el=.elc)

lisp/%.elc: lisp/%.el
	@$(BATCH) --eval '(setq byte-compile-error-on-warn t load-prefer-newer t)' -f batch-byte-compile $<

# The modules a test reads are compiled with everything: a stale .elc is never loaded.
test: compile
	$(BATCH) -l tests/bottega-test.el -f ert-run-tests-batch-and-exit

check: compile
	$(BATCH) -l bottega -f bottega-batch-check $(M)

site: compile
	mkdir -p _build
	$(BATCH) -l bottega-ocra -f bottega-ocra-batch css > _build/ocra.css
	BOTTEGA_EMACS="$(EMACS)" $(RACO) scribble --htmls ++style _build/ocra.css ++style doc/style.css \
	  --dest _build doc/bottega.scrbl
	@echo "Open _build/bottega/index.html"

logo:
	$(EMACS) --batch -Q -l tools/logo.el > logo.svg

ocra:
	@$(BATCH) -l bottega-ocra -f bottega-ocra-batch $(O)

clean:
	rm -f lisp/*.elc tests/*.elc
	rm -rf _build

.PHONY: all compile test check site logo ocra clean
