# L'idea: intenti, permessi, testimoni

Stato: **idea, da completare**. È l'idea del lavoro: viene prima di `ponteggio/` e `flussi/`, che
si ricavano da qui, non il contrario. Non è l'idea di BottegaOS, che sta sotto (§6). Dove un documento la
contraddice, è lui a cambiare, o questo documento con una differenza detta.

## 1. In una frase

> **Un intento ha uno scopo e dei permessi. Chi lavora agisce dentro quei permessi. Fuori dal
> luogo, qualcuno decide, qualcuno agisce con autorità e qualcuno fa da testimone. L'intento è
> finito quando ciò che il testimone ha visto dimostra lo scopo.**

## 2. Perché

I pezzi di oggi rispondono bene a due domande: **dove** si lavora (il luogo di ponteggio) e
**come** (la riconciliazione dei flussi). Non rispondono alla terza: **chi può fare che cosa, per
conto di chi**. Il luogo serve insieme alla comodità (la casa come fuori, le versioni d'accordo) e
alla fiducia (un agente che non usa la produzione in silenzio), e nessun documento dice quale vince.
I difetti più seri trovati nella revisione del 2026-12-03 stanno tutti lì in mezzo: scritture che
fanno eseguire codice fuori dal luogo, garanzie relative a un elenco nascosto, due modelli d'agente.

Plan 9 le teneva separate: il namespace è che cosa si può nominare, factotum è con quale autorità si
agisce. Qui si era preso il primo e lasciato il secondo a un caso particolare.

## 3. I pezzi

**L'intento** (`Intent`) è l'unità del lavoro, al posto del repo o della issue:

- **lo scopo** (`Goal`): vincoli sul mondo, la definizione di finito (§4);
- **i permessi** (`Grant`): che cosa si legge, che cosa si scrive, che cosa si chiede;
- **chi ci lavora**: una persona o un agente. Sono la stessa cosa con permessi diversi.

**Il luogo** (`Place`) non è un'idea a sé: è ciò che i permessi rendono visibile. Il namespace è la
proiezione dei permessi, come un `flake.nix` è la proiezione di un modello. La casa visibile è un
permesso di lettura come gli altri: una persona lo dà ai suoi intenti, un agente lo ha solo se
l'intento glielo dà.

**Fuori dal luogo** ci sono tre ruoli, e da dentro nessuno dei tre si raggiunge:

| ruolo | che cosa fa | oggi |
|---|---|---|
| chi decide | scrive lo scopo, dà i permessi, conferma | l'utente; la finestra del factotum |
| chi agisce con autorità | usa i segreti per conto di chi lavora | factotum |
| il testimone | registra ogni atto e il suo esito | Vasari (da fare) |

Dentro il luogo c'è solo chi lavora, e il suo lavoro.

## 4. Finito: deciso e raggiunto

Lo scopo ha due momenti, e ciascuno ha il suo strumento.

**Deciso, alla CUE.** Un vincolo è un valore, i vincoli si unificano, e lo scopo è deciso quando è
concreto:

- unificare è prendere l'incontro: «go ≥ 1.24» e «go ≥ 1.27» danno «go ≥ 1.27»;
- se l'unificazione dà ⊥, erano due intenti;
- concreto vuol dire che nessun campo resta aperto: «go 1.27».

È ciò che fanno oggi `Lands` e l'atterraggio di ponteggio, qui come regola generale e non come un
caso degli strumenti.

**Raggiunto, con bottega.** Lo scopo concreto è una proposizione sulle osservazioni, e «finito» è
un termine che la prova, costruito con le voci del testimone. «api compila con go 1.27» non lo prova
il `ponteggio.rkt` di api che dice 1.27: lo prova la voce di Vasari di un `go build` riuscito nel
luogo dell'intento, con quell'atterraggio.

CUE dice quando lo scopo è deciso, bottega quando è raggiunto, il testimone dà la materia della
prova.

## 5. Le regole che ne seguono

- **Un permesso non è più grande di ciò che dice.** Una scrittura che fa eseguire codice fuori dal
  luogo (un hook di git, un plugin dell'editor, un `.envrc` autorizzato) è un permesso più grande di
  quello concesso: non si dà, o si dà in sola lettura.
- **Chi lavora non si certifica da solo.** Una dichiarazione di chi lavora non è un'osservazione:
  la prova di finito viene solo dal testimone.
- **Il luogo nella voce lo scrive il testimone**, da dove la voce arriva, non chi lavora.
- **Le garanzie si dicono rispetto a ciò che è scritto.** Un luogo che parte dalla casa garantisce
  ciò che i permessi dicono, e i permessi sono un termine che si legge, non un elenco nel codice.
  Un luogo che parte dal vuoto garantisce che non c'è altro.

## 6. Che cosa diventano i pezzi di oggi

- **ponteggio**: una libreria di vincoli e permessi per i repo: i bisogni (`Needs`, oggi `Place`),
  l'atterraggio, i worktree, la chiusura. `Converged` oggi confronta dichiarazioni: diventa una prova
  dalle osservazioni.
- **flussi**: la forma a file di un intento, per un lavoratore con i permessi minimi (l'agente muto).
  `run/` sono richieste (`Req`), il motore è `apply` con i suoi gestori, `effects` è una vista del
  giornale di Vasari, non un secondo giornale. `state/` non lo scrive più il lavoratore. `cartone`
  diventa una libreria, non un `#lang`.
- **factotum**: resta com'è; è il pezzo che già segue l'idea.
- **Vasari**: il testimone, servito da fuori; le sue voci sono termini su cui si ragiona.
- **banco**: il luogo in cui chi decide e chi lavora parlano al sistema.

Questa è l'idea del **lavoro**, non del sistema. BottegaOS sta sotto e non dipende da essa: gli
intenti sono un'applicazione sopra il sistema, come in Plan 9 acme e rio stanno sopra «tutto è un
file». Ciò che il lavoro chiede al sistema (un contesto con certi gestori, un namespace, un
testimone) il sistema lo offre a chiunque, anche a chi non lavora a un intento.

## 7. Domande aperte

- **La prova dalle voci.** Che forma ha una voce perché un teorema la usi? Quanto deve dire
  (argomenti, luogo, atterraggio, esito) senza portare segreti? È la parte più nuova e meno provata.
- **Le osservazioni che invecchiano.** Una build riuscita ieri prova lo scopo di oggi? Una voce
  vale per un commit, un atterraggio, un luogo: va detto quali.
- **La forma dei permessi.** Un reticolo anch'esso (l'incontro di due concessioni)? Per intento, per
  lavoratore, per azione (la conferma)?
- **CUE senza CUE.** Quanto del reticolo serve davvero (vincoli «almeno» ed «esattamente», ⊥,
  concretezza) e che cosa no (disgiunzioni, default, strutture aperte e chiuse).
- **Intenti dentro intenti.** Un intento grande fatto di intenti piccoli: lo scopo si unifica, i
  permessi si restringono?

## 8. Che cosa non è

- non è un CI: il testimone registra, non decide la qualità del codice;
- non è un issue tracker: un intento può nascere da una issue, ma non la sostituisce;
- non è un sandbox generico: i permessi sono dati a un lavoro, non a un programma.
