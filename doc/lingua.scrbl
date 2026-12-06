#lang scribble/manual
@(require "common.rkt")

@title[#:tag "lingua"]{La lingua}

Un apprendista non riceveva un trattato. Riceveva pochi attrezzi, sempre
quelli, e un modo di tenerli in mano; il resto si imparava usandoli. La
lingua di bottega è piccola allo stesso modo, e le sue regole stanno in
una pagina.

@itemlist[
  @item{@bold{Scheme con i tipi.} Si dichiara il tipo con
        @tt{(claim nome tipo)}, poi si definisce con
        @tt{(define (nome x …) corpo)}. Solo parentesi tonde.}
  @item{@bold{Totale.} La ricorsione è strutturale, i casi di un
        @tt{match} sono tutti coperti, i tipi di dati sono strettamente
        positivi, gli universi sono stratificati, cumulativi e polimorfi.
        Un kernel ricontrolla ogni termine; i controlli intorno a lui
        (livelli, positività, copertura, terminazione) sono fidati quanto
        lui.}
  @item{@bold{Si controlla compilando.} Un errore ferma @tt{raco make}
        alla sua riga, e DrRacket o racket-langserver lo mostrano
        nell'editor, con il tipo di ogni dichiarazione al passaggio del
        mouse.}
  @item{@bold{@tt{TODO}}, come in Pie: un buco nel corpo. Il kernel
        stampa le ipotesi che si hanno e l'obiettivo da raggiungere.}
  @item{@bold{@tt{auto}} dimostra ciò che si decide calcolando.}
  @item{@bold{Si calcola solo quello che serve.} Una @tt{define} applicata
        resta com'è scritta finché non serve la sua testa (δ pigra, come in
        Lean e Coq), e quello che si calcola si ricorda: @tt{(* 1000 n)} non
        diventa mille somme.}
  @item{@bold{Ogni modulo ha i suoi nomi.} Vede ciò che richiede, e una
        sua definizione nasconde quella importata. I nomi del nucleo
        (@tt{≡}, @tt{refl}, @tt{So}, @tt{if} e gli altri del prelude) non
        si ridefiniscono. Un nome che due moduli richiesti definiscono in
        modo diverso è ambiguo dove lo si usa, e il @tt{require} dice quale
        si intende: @tt{prefix-in}, @tt{only-in}, @tt{except-in}, come in
        Racket.}
  @item{@bold{Un @tt{data} può essere aperto}: @tt{(data T : … #:open)}, e
        un altro modulo gli aggiunge costruttori con @tt{(extend T …)}. Un
        @tt{match} su un @tt{data} aperto ha sempre il caso @tt{_}.}
  @item{@bold{Un @tt{data} dice se è una proposizione}:
        @tt{(data ≤ : (→ Nat Nat Prop) …)}. Oggi @tt{Prop} è @tt{Type} con
        una marca.}
  @item{@bold{@tt{extern} e @tt{builtin}} stanno solo nelle librerie di
        @tt{bottega/lib}: un modulo qualunque non può dichiarare una
        primitiva.}]

@section{Il repository}

@headed-table['("Dove" "Che cosa c'è")
 (list @tt{bottega/core/} "il nucleo: kernel, elaborazione, universi, valutazione, stampa")
 (list @tt{bottega/check.rkt} @elem{il controllo di un modulo, e @tt{#lang bottega}})
 (list @tt{bottega/elisp.rkt} @elem{il backend Emacs Lisp (@secref["emacs"])})
 (list @tt{bottega/lib/} "il prelude e il testo")
 (list @tt{book/} "nove capitoli sui tipi dipendenti, con le soluzioni degli esercizi")
 (list @tt{tests/} "che cosa il nucleo accetta, che cosa rifiuta e perché")
 (list @tt{ocra/} "Ocra, il sistema visivo: i colori come dati, e i temi che ne escono")
 (list @tt{doc/} "questo sito")
 (list @tt{tools/logo.rkt} "il logo, disegnato a puntini")]
