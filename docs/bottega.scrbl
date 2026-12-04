#lang scribble/manual
@; The site of bottega: nix build .#site. Every example is checked by bottega while it is built.
@(require "doc.rkt")

@title{Bottega: one language, many worlds}

Bottega is a total language with dependent types, written in Racket. A program computes a
@emph{plan}, and a plan is data: the type checker proves its properties, and a single
@tt{apply} runs it, asking each step of the world it belongs to.

The language is one, @tt{#lang bottega}; a world is a library. It brings its descriptions (a
container, a process, a place), its lines in the table of the world's primitives, and a handler
that answers them. The control (@tt{then}, @tt{branch}, @tt{bind}, @tt{or-else}, @tt{attempt}) is
the common plan's, for every world, so the worlds compose in one plan, and a theorem about a
plan, such as "the tests run before the deploy", looks into all of them.

@tabular[#:sep @hspace[2] #:style 'boxed
  (list (list @bold{world} @bold{what it describes} @bold{who answers})
        (list @tt{bottega} "the logic: Π, Σ, ≡, data, records, dependent match; the common plan" "—")
        (list @tt{banco} "processes: a shell whose every line is a term" "the operating system")
        (list @tt{disegno} "pipelines, as containers and directories" "Dagger")
        (list @tt{ponteggio} "the place of an issue, a value" "bwrap and tmux")
        (list @tt{prospettiva} "a model, environments as its projections" "Nix")
        (list @tt{affresco} "Elm's architecture, total, on the server" "a Racket HTTP runtime"))]

@section{A taste}

What bottega prints, it reads back: a value is a term, and a record prints by its fields.

@example{(record Pod (name String) (restarts Nat))
         (pod #:restarts 14 #:name "shop-api")
         (Pod.restarts (pod #:name "worker" #:restarts 0))}

@section{Principles, in short}

@itemlist[
  @item{@bold{Everything is a term.} A program, the plan it computes, the value it prints, a shell
        session, the place of an issue. An external format (JSON, YAML, HTML, argv) is a
        projection of a term, never where a thing lives.}
  @item{@bold{A small, safe core.} The kernel rechecks every elaborated term; the rest is built
        on top, without tricks.}
  @item{@bold{Eval and apply.} Evaluation is pure and total and computes a plan; apply runs it.
        The world enters only as an answer.}
  @item{@bold{Inside, only terms; bytes at the edges.} Data from the world is decoded once, where
        it enters, with a declared type; between two processes bytes stay bytes.}]

The reasoning behind them, in Italian, is in the repository's
@hyperlink["https://github.com/avit-io/bottega/blob/main/PRINCIPLES.md"]{@tt{PRINCIPLES.md}}.

@include-section["banco.scrbl"]
