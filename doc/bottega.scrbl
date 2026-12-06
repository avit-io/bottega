#lang scribble/manual
@; Il sito di bottega: nix build .#site. Ogni modulo mostrato qui è controllato dal kernel mentre
@; il sito si costruisce, e il codice Emacs Lisp che se ne ricava è calcolato allora (common.rkt).
@(require "common.rkt")
@(require racket/runtime-path)
@(define-runtime-path assaggio "assaggio.bot")

@title{Bottega}

@(logo)

Nella bottega rinascimentale il disegno diventava opera. Il maestro non
lavorava da solo: intorno a lui c'erano chi macinava i colori, chi
preparava le tavole, chi copiava i cartoni; e ognuno, prima di toccare
l'opera, imparava a fare bene una cosa sola, sotto lo sguardo di chi
l'aveva già imparata. Niente usciva dalla bottega senza che qualcuno
l'avesse controllato.

Bottega è un linguaggio fatto così. È un linguaggio totale con tipi
dipendenti, nella forma di Pie, il linguaggio di @italic{The Little
Typer}, scritto in Emacs Lisp: le proposizioni sono tipi e le prove sono
programmi, e un kernel piccolo ricontrolla ogni termine prima che esca.
Un programma che si accetta finisce sempre, e ciò che dice di sé è vero.

Qui c'è soltanto il linguaggio: il controllo dei tipi, la libreria di
base, un libro per impararlo, e una strada verso Emacs.

@bold{Un assaggio.}

Un tipo, una funzione, un fatto che si dimostra calcolando, e una legge
che vale per ogni numero e va dimostrata per induzione. Il modulo è
questo, ed è stato controllato mentre questa pagina veniva costruita:

@(checked assaggio)

@bold{Provarlo.}

Serve Emacs, 29 o più recente; Racket solo per costruire questo sito.

@verbatim|{
make check M=book/03-functions.bot  # un modulo si controlla
make test                           # i test del linguaggio e di Ocra
nix flake check                     # gli stessi, da zero, e questo sito
}|

In Emacs, un file @tt{.bot} si apre in @tt{bottega-mode}: gli errori e i
@tt{TODO} compaiono al loro posto mentre si scrive (@secref["emacs"]).

@table-of-contents[]

@include-section["lingua.scrbl"]
@include-section["libro.scrbl"]
@include-section["emacs.scrbl"]
@include-section["tentativi.scrbl"]
