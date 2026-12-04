#lang scribble/manual
@; The site of bottega: nix build .#site. Every example is checked by bottega while it is built.
@(require "doc.rkt")

@title{Bottega: one language, many worlds}

Bottega is a total language with dependent types, written in Racket. One writes @emph{what is
wanted}: a state, an artifact with what it needs, a machine, a process that talks to a person.
@emph{How} to get there is a @emph{plan}, and nobody who describes writes it: a @emph{world} gives
it for a description. A plan is data, so the type checker proves its properties before anything
runs, and a single @tt{apply} runs it, asking each step of the world it belongs to.

The language is one, @tt{#lang bottega}; a world is a library. It brings:

@itemlist[
  @item{its @bold{descriptions}: a type in which order and control cannot be said;}
  @item{its @bold{realizer}: a total function, written in bottega, from a description to a plan;}
  @item{its @bold{reflection}: the living world read as terms, to say what is missing;}
  @item{its lines in the table of the world's primitives, and the handler that answers them.}]

@tabular[#:sep @hspace[2] #:style 'boxed
  (list (list @bold{world} @bold{what one describes} @bold{who makes it so})
        (list @tt{bottega} "the logic: Π, Σ, ≡, data, records, dependent match; the common plan, asking and wanting" "—")
        (list @tt{banco} "files, a repository, a process: a shell whose every line is a term" "the operating system")
        (list @tt{disegno} "a release: targets, what they want, what they need" "Dagger")
        (list @tt{ponteggio} "the place of an issue, a value" "bwrap and tmux")
        (list @tt{prospettiva} "a model, environments as its projections" "Nix")
        (list @tt{affresco} "Elm's architecture, total, on the server" "a Racket HTTP runtime"))]

@section{A taste}

What bottega prints, it reads back: a value is a term, and a record prints by its fields.

@example{(record Pod (name String) (restarts Nat))
         (pod #:restarts 14 #:name "shop-api")
         (Pod.restarts (pod #:name "worker" #:restarts 0))}

@section{A description, and the plan nobody wrote}

A release of disegno says its targets: the image at an address, which needs the check; the check,
which, if it answers no, leaves a report in place of all that follows. They are written here in
the wrong order on purpose: the order comes from the needs. @tt{,plan} shows the plan the world
gives, as @tt{EXPLAIN} shows a query's.

@example{(require disegno/lib/release disegno/lib/go)
         (claim hello (→ Dir Release))
         (define (hello src)
           (release (list (target "image" (made (image-at (serving (binary src)) "registry.example.com/hello:1"))
                                  (list "vetted"))
                          (target "vetted" (gate (passing (vetted src))
                                                 (list (dir-at "reports" (with-file empty /report.txt "go vet does not pass\n"))))
                                  (list)))))
         ,plan (realize (hello (host "hello")))}

Which image builds a Go binary, and which commands, is known in a world (@tt{disegno/lib/go.rkt}),
once. A theorem is about the plan nobody wrote, for every source:

@example{(require disegno/lib/release disegno/lib/go)
         (claim hello (→ Dir Release))
         (define (hello src)
           (release (list (target "image" (made (image-at (serving (binary src)) "registry.example.com/hello:1"))
                                  (list "vetted"))
                          (target "vetted" (gate (passing (vetted src)) (list)) (list)))))
         (claim tested (Π ((src Dir)) (Before test? publish? (realize (hello src)))))
         (define (tested src) auto)}

Take @tt{"vetted"} out of the image's needs, and the theorem is refused: nothing says the check
comes first.

@refused-at-last{(require disegno/lib/release disegno/lib/go)
                 (claim hello (→ Dir Release))
                 (define (hello src)
                   (release (list (target "image" (made (image-at (serving (binary src)) "registry.example.com/hello:1"))
                                          (list))
                                  (target "vetted" (gate (passing (vetted src)) (list)) (list)))))
                 (claim tested (Π ((src Dir)) (Before test? publish? (realize (hello src)))))
                 (define (tested src) auto)}

@section{Asking and wanting}

A world is spoken to in two ways, the same for every world: it is asked how it is, and told how it
must be. @tt{want} makes only what is missing, then looks again: done is what was seen.

@live{(want files (list (dir "notes") (file "notes/today.txt" "write to Vasari\n")))
      (entries "notes")
      (missing-of files (list (dir "notes") (gone "notes/today.txt")))}

The @seclink["banco"]{page on banco} shows it at the prompt, for files and for a repository.

@section{Who describes does not see the how}

A world says what it shows, with @tt{export}: its descriptions, its questions, what a theorem
talks about. What it is made with (the plan's constructors, the commands, the requests) is not in
the scope of who uses it. So a description cannot slip into a script of steps:

@refused{(then (deliver (dir-at "a" empty)) (deliver (dir-at "b" empty)))
         (publish (from (container) "alpine:3.20") "registry.example.com/x:1")
         (with-exec (from (container) "alpine:3.20") (list "rm" "-rf" "/"))}

The how is written where worlds are made: a module in a directory named @tt{lib}. There all of a
required library is seen. This is a whole world, on the common @tt{want}: what it describes, how
it asks whether a description already holds, how it makes it hold, and what it shows.

@world{(require bottega/lib/text bottega/lib/plan bottega/lib/want banco/lib/proc banco/lib/cmd)

(export Shelf shelf absent shelves)

(data Shelf
  (shelf String)                     ; this directory is there
  (absent String))                   ; this is not there

(claim holds? (→ Shelf (Cmd Bool)))                  ; asking: it touches nothing
(define (holds? s)
  (match s
    ((shelf p)  (succeeds? (run (quiet (exec "test" (list "-d" p))))))
    ((absent p) (fmap not (succeeds? (run (quiet (exec "test" (list "-e" p)))))))))

(claim make (→ Shelf (Cmd ⊤)))                       ; the means, used only if it does not hold
(define (make s)
  (match s
    ((shelf p)  (then (run (exec "mkdir" (list "-p" "--" p))) skip))
    ((absent p) (then (run (exec "rm" (list "-rf" "--" p))) skip))))

(claim shelves (World Shelf))
(define shelves (world holds? make))
}

Who requires it writes @tt{(want shelves (list (shelf "notes") (absent "old")))}, and sees neither
@tt{exec} nor @tt{then}. The protection is towards who uses a world, not who writes one: writing
the how is a world's trade, and what keeps it in check is that it is in one place, seen from the
path, and not in the middle of a description.

@section{Principles, in short}

@itemlist[
  @item{@bold{Everything is a term.} A program, the plan a world gives for it, the value it prints,
        a shell session, the place of an issue. An external format (JSON, YAML, HTML, argv) is a
        projection of a term, never where a thing lives.}
  @item{@bold{One writes what is wanted, not how.} The how is a plan, and a world gives it. It is
        not a search: a realizer is a function. The cut is on order and control, not on the leaves:
        what a leaf runs is written by who makes the world.}
  @item{@bold{Asking and wanting.} The same two ways for every world. That the state holds
        afterwards is not a theorem: the world says so, and it is looked at again. Theorems are
        about the plan.}
  @item{@bold{Who describes does not see the how.} A world shows its vocabulary; the scope is about
        what one may write, and what completes what is written (a proof, a name resolved by its
        type) goes by identity.}
  @item{@bold{A small, safe core.} The kernel rechecks every elaborated term; the rest is built
        on top, without tricks.}
  @item{@bold{Eval and apply.} Evaluation is pure and total and computes a plan; apply runs it.
        The world enters only as an answer.}
  @item{@bold{Inside, only terms; bytes at the edges.} Data from the world is decoded once, where
        it enters, with a declared type; between two processes bytes stay bytes.}]

The reasoning behind them, in Italian, is in the repository's
@hyperlink["https://github.com/avit-io/bottega/blob/main/PRINCIPLES.md"]{@tt{PRINCIPLES.md}}.

@include-section["banco.scrbl"]
