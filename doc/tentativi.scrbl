#lang scribble/manual
@(require "common.rkt")

@title[#:tag "tentativi"]{I tentativi}

Nelle botteghe si conservavano i disegni che non erano diventati opere:
le prove di una mano, una composizione abbandonata, un'idea da
riprendere. Non stavano sul muro, ma non si buttavano.

Sopra questo linguaggio sono state provate delle applicazioni: una shell
in cui ogni riga è un termine, pipeline di build, un modello di
configurazione, programmi interattivi alla maniera di Elm. Non sono qui.
Stanno nei rami, come tentativi: @tt{storico} è l'ultimo stato in cui
c'erano tutte. Il flake di questo ramo passa ancora le loro uscite
(@tt{lib.ponteggio}, @tt{lib.banco}, @tt{packages.bottega}) così come le
dà @tt{storico}, per chi le prende da qui.
