#lang scribble/manual
@(require "common.rkt")

@title[#:tag "libro"]{Il libro}

Prima di dipingere si copiava. L'apprendista rifaceva i disegni del
maestro, linea per linea, finché la mano non sapeva da sé dove andare.
Il libro di bottega chiede lo stesso: ogni capitolo è un modulo, e si
legge battendolo, perché il kernel risponde a ogni riga.

Sono nove capitoli sui tipi dipendenti, nell'ordine in cui si impara a
dimostrare: prima che cosa vuol dire costruire un valore, poi come lo si
usa, poi le funzioni, la ricorsione, i tipi che dipendono da valori,
l'uguaglianza, l'esistenza, «oppure» e «non», e infine le prove come
programmi. Le soluzioni degli esercizi stanno in @tt{book/solutions/}.

@headed-table['("Capitolo" "Di che cosa parla")
 (list @on-github["book/01-introductions.rkt"]{1. Il significato è nelle introduzioni} "un tipo è ciò che si costruisce con i suoi costruttori")
 (list @on-github["book/02-eliminations.rkt"]{2. Eliminare con armonia} "usare un valore è prepararsi a ogni modo in cui è stato costruito")
 (list @on-github["book/03-functions.rkt"]{3. Funzioni} "anche le funzioni hanno un'introduzione, λ, e un'eliminazione")
 (list @on-github["book/04-recursion.rkt"]{4. Ricorsione e totalità} "quale ricorsione è ammessa, e perché proprio quella")
 (list @on-github["book/05-dependent-types.rkt"]{5. Tipi che dipendono da valori} "il primo di una lista che non può essere vuota")
 (list @on-github["book/06-equality.rkt"]{6. L'uguaglianza} @elem{@tt{≡} come tipo: prove che si costruiscono invece di calcolarle})
 (list @on-github["book/07-exists.rkt"]{7. Esiste} "una prova di «esiste» è un testimone, con la sua prova")
 (list @on-github["book/08-or-and-nothing.rkt"]{8. Oppure, e il nulla} "l'ultimo connettivo, e che cosa resta del terzo escluso")
 (list @on-github["book/09-proofs-as-programs.rkt"]{9. Le prove come programmi} @elem{le relazioni induttive, e che cosa fa @tt{auto}})]

Chi arriva da @(garzoncello), il libro di SICP in italiano, trova qui la
stessa voce e la stessa abitudine: gli esempi si scrivono, non si
guardano.
