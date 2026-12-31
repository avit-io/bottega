# Bottega: everything runs in Emacs.
#
#   make            compile lisp/ and run the tests
#   make test       the tests: the book, the cases of the core, the backend, the mode
#   make check M=book/03-functions.bottega     check one module (or several: M="a.bottega b.bottega")
#   make doc        doc/esempio-emacs.el, the Emacs Lisp the site shows, compiled again
#   make site       the site, in _build/bottega
#   make sigillo    the judged path: its tests, with Sigillo beside this clone or SIGILLO=…
#   make judge M=book/04-recursion.bottega     what Sigillo says of a module (or several)
#   make bench      how long the two kinds of code take, to check and to run
#   make logo       logo.svg, drawn again (it is the same: the seed is fixed)

EMACS ?= emacs
# Ocra (avit-io/ocra), which writes the site: a clone beside this one, or OCRA=… its lisp/.
OCRA  ?= ../ocra/lisp
# Sigillo (avit-io/sigillo), the small kernel that judges again: a clone beside this one, or
# SIGILLO=… its root. Only the three targets that name it read it.
SIGILLO ?= ../sigillo
BATCH  = $(EMACS) --batch -Q -L lisp
JUDGE  = $(BATCH) -L $(SIGILLO)/lisp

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

sigillo: compile
	$(JUDGE) -l tests/bottega-sigillo-test.el -f ert-run-tests-batch-and-exit

judge: compile
	$(JUDGE) -l bottega-sigillo-elisp -f bottega-sigillo-batch-check $(M)

bench: compile
	$(JUDGE) -l bench/bench.el -f bottega-bench

# The name is that of the example in the text. A test holds that the file is this one.
doc: compile
	$(BATCH) -l bottega -f bottega-batch-compile doc/esempio-emacs.bottega stagioni > _esempio.el
	mv _esempio.el doc/esempio-emacs.el

site:
	$(EMACS) --batch -Q -L $(OCRA) -l ocra-libro -f ocra-libro-batch doc _build/bottega
	@echo "Open _build/bottega/index.html"

logo:
	$(EMACS) --batch -Q -l tools/logo.el > logo.svg

clean:
	rm -f lisp/*.elc tests/*.elc
	rm -rf _build

.PHONY: all compile test check sigillo judge bench doc site logo clean
