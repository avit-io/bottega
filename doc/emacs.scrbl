#lang scribble/manual
@(require "common.rkt")
@(require racket/runtime-path)
@(define-runtime-path stagioni "esempio-emacs.bot")

@title[#:tag "emacs"]{Verso Emacs}

Un affresco non si dipingeva sul cartone. Il cartone stava in bottega,
con tutte le sue correzioni; sul muro arrivava soltanto lo spolvero, i
puntini lungo le linee del disegno, quanto bastava per dipingere. Ma il
disegno sul muro era quello del cartone, perché era stato preso da lì.

Bottega è scritto in Emacs Lisp, e un suo modulo arriva in Emacs allo
stesso modo. In un file Emacs Lisp:

@verbatim|{
(eval-when-compile (require 'bottega))
(bottega-require "modulo.bot" nome)
}|

Quando il file si compila, il modulo passa dal kernel: un errore o un
@tt{TODO} fermano la compilazione, alla riga del modulo. Poi ogni @tt{define} diventa una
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
costruita: è l'espansione di @tt{bottega-require}, e anche il file che
scrive @tt{emacs --batch -l bottega -f bottega-batch-compile modulo.bot nome}. Il teorema @tt{un-anno} non c'è: è nel commento in testa al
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
gira. @tt{tests/bottega-test.el} fa calcolare a Emacs gli stessi fatti
che @tt{tests/esempi.bot} dimostra, e controlla che il codice si compili
senza un avviso.

@section{Mentre si scrive}

Un file @tt{.bot} si apre in @tt{bottega-mode}. A ogni pausa il modulo si
controlla: gli errori e i @tt{TODO}, con le ipotesi e l'obiettivo,
compaiono in flymake al loro posto; il tipo della dichiarazione sotto il
cursore compare in eldoc. I moduli richiesti non si ricontrollano a ogni
pausa: ciò che lasciano si ricorda finché non cambiano.

@section{Che cosa si lascia}

Gli effetti: un modulo restituisce dati, e il codice di Emacs li esegue.
La modifica dal vivo di una funzione. Le chiamate in coda, che Emacs Lisp
non garantisce.

Gli @tt{extern} sono pochi, quelli del testo che servono a chi scrive per
Emacs (@tt{concat}, @tt{show}, @tt{contains?}, @tt{distinct?},
@tt{string-length}, @tt{substring}, @tt{split}), e hanno tutti la loro
traduzione.

@section{Chi lo usa}

@(scalpello), un Emacs già configurato e il banco di lavoro di
garzoncello e di bottega, scrive così i suoi pezzi: i comandi, le
applicazioni, il modello di ciò che gira su un cluster. È lui che ha
detto che cosa serviva qui, e nient'altro.
