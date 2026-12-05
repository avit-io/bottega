#lang scribble/manual
@(require "common.rkt")
@(require racket/runtime-path)
@(define-runtime-path stagioni "esempio-emacs.rkt")

@title[#:tag "emacs"]{Verso Emacs}

Un affresco non si dipingeva sul cartone. Il cartone stava in bottega,
con tutte le sue correzioni; sul muro arrivava soltanto lo spolvero, i
puntini lungo le linee del disegno, quanto bastava per dipingere. Ma il
disegno sul muro era quello del cartone, perché era stato preso da lì.

Un modulo di bottega si può portare in Emacs allo stesso modo:

@verbatim|{
racket -l bottega/elisp -- modulo.rkt nome > nome.el
}|

Il modulo passa prima dal kernel, lo stesso di @tt{raco make}: un errore
o un @tt{TODO} fermano la compilazione. Poi ogni @tt{define} diventa una
@tt{defun}. In Emacs arriva ciò che calcola; le prove restano in bottega,
con il loro enunciato nel commento in testa al file, perché non calcolano
niente. Ma restano vere del codice che è arrivato, perché sono state
controllate su quello. Curry–Howard sta dov'è sempre stato: nel
controllo.

@section{Un esempio}

Le stagioni, che cosa viene dopo ciascuna, e un teorema: dopo quattro
passi si torna dove si era.

@(checked stagioni)

Ecco che cosa ne fa il backend, calcolato mentre questa pagina veniva
costruita. Il teorema @tt{un-anno} non c'è: è nel commento in testa al
file, come enunciato.

@(compiled stagioni "stagioni")

@section{I valori sono quelli di Emacs}

Il codice compilato e quello scritto a mano si parlano senza traduzioni:

@headed-table['("In bottega" "In Emacs Lisp")
 (list @tt{Nat} "un intero")
 (list @tt{Bool} @elem{@tt{t} o @tt{nil}})
 (list @tt{List} "una lista")
 (list @tt{Maybe} @elem{@tt{nil}, o una lista di un elemento})
 (list @tt{String} "una stringa")
 (list "un altro costruttore" @elem{@tt{(nome argomento …)}})]

Gli argomenti di tipo si cancellano. Una prova che sta dentro un dato
resta, ma come valore canonico: non si ricalcola mai mentre il programma
gira. @tt{tests/elisp.rkt} fa calcolare a Emacs gli stessi fatti che
@tt{tests/elisp/esempi.rkt} dimostra, e controlla che il codice si
compili senza un avviso.

@section{Che cosa si lascia}

Gli effetti: un modulo restituisce dati, e il codice di Emacs li esegue.
La modifica dal vivo di una funzione. Le chiamate in coda, che Emacs Lisp
non garantisce. E gli @tt{extern} senza traduzione: ne hanno una soltanto
quelli del testo che servono a chi scrive per Emacs (@tt{concat},
@tt{show}, @tt{contains?}, @tt{distinct?}, @tt{string-length},
@tt{substring}, @tt{split}). Un modulo che ne usa un altro non si
compila, e l'errore dice quale.

@section{Chi lo usa}

@(scalpello), un Emacs già configurato e il banco di lavoro di
garzoncello e di bottega, scrive così i suoi pezzi: i comandi, le
applicazioni, il modello di ciò che gira su un cluster. È lui che ha
detto che cosa serviva qui, e nient'altro.
