# Le app come ricette: dal controllare al generare

Stato: **proposta, niente è implementato** (2026-12-04). Sta sopra `bottegaos/ARCHITECTURE.md` e
accanto a `IDEA.md`: non cambia nessuno dei due, dice dove portarli. Dove contraddice
`PRINCIPLES.md` ha torto lei.

## 1. In una frase

> **Un'app è un file che dichiara un comportamento. Il sistema la controlla, dove può la genera,
> la disegna in un modo solo e le lascia fare solo ciò che il suo tipo dice.**

Bottega ne ha già più di metà. Un programma affresco è già un file-ricetta (`Program`: `init`,
`update`, `view`, `subs`, `result`), totale, con gli effetti in una tabella sola (`Req`) e un
`apply` solo. Le sue prove sono già il suo comportamento dichiarato. Mancano quattro cose:

1. **generare**: oggi il comportamento si scrive due volte, il programma e le prove. `auto` decide,
   non costruisce; `TODO` stampa l'obiettivo e si ferma;
2. **una vista che non sia HTML**: B6 promette «servire al browser o disegnare nel terminale», ma
   la vista è `Html`, con tag e classi come stringhe;
3. **i permessi nel tipo**: un `Cmd` può chiedere qualunque riga di `Req`;
4. **i programmi vivi come termini**: lo stato di un programma aperto sta nel runtime Racket, e
   `Page` è opaca.

## 2. Un esperimento: le prove non fissano il programma

In `cookbook/affresco/counter.rkt` ho cambiato `update` così: `inc` somma 2, `dec` toglie 2.
**Le otto prove passano tutte** (`raco make`, exit 0). Come controllo, `reset` che porta a 1 è
rifiutato: `reset-zero: refl: expected (≡ 1 0), found (≡ 1 1)`.

Le prove di oggi determinano il contatore solo a meno di ciò che non osservano. Finché il programma
lo scrive una persona non importa. Se lo genera il sistema, importa: tra i programmi che soddisfano
le prove ne va scelto uno, e la scelta deve essere la stessa ogni volta (§4, passo 1).

## 3. Che cosa cambia, pezzo per pezzo

| pezzo | oggi | con la proposta | tocca il nucleo? |
|---|---|---|---|
| nucleo | controlla ogni termine | lo stesso; in più un tipo per ciò che non finisce (passo 5) | solo il passo 5 |
| `auto`, `TODO` | decide; stampa l'obiettivo | un mondo «sintesi» propone un termine per il buco, il kernel lo ricontrolla | no |
| affresco | `view : Model → Html Msg` | `view : Model → View Msg`; `Html` resta, come una delle proiezioni | no |
| Ocra | `ocra-shapes`: una regex sulla classe `btn` | vero per costruzione: solo `action` porta un click | no |
| piano comune | `Cmd A` chiede qualunque riga | un teorema sulle storie, «solo queste righe»; poi un piano indicizzato | no |
| `IDEA.md` | `Grant` è un'idea | `Grant` è il termine da cui si proiettano il tipo del piano e il namespace | no |
| banco | REPL dei piani | anche dei programmi vivi: leggerne lo stato, mandare un messaggio | no |
| BottegaOS | `Machine` = servizi | `Machine` = servizi e app, con i loro permessi | no |
| `flake.nix` | `lib.affresco` compila e serve | la stessa derivazione genera, ricontrolla e proietta i permessi | — |

Che cosa **non** cambia: `eval` e `apply` restano uno; la tabella resta un `data` aperto; nessun
`#lang` nuovo, nessuna forma nuova nella superficie; i mondi esistenti e il cookbook restano
come sono. Il sintetizzatore non è fidato: ciò che produce passa dal kernel come una riga scritta a
mano, quindi L3 regge.

## 4. Il piano

Ogni passo lascia i test verdi, ed è utile anche se i successivi non arrivano.

**Passo 1. Generare un `update` dalle sue prove.** La specifica è il tipo:

```racket
(claim update (Σ ((u (→ Msg Model Model))) (Spec u)))   ; Spec: le prove di oggi, come record
(define update (synth))
```

`synth` enumera termini guidata dai tipi (costruttori, `match` sugli argomenti, proiezioni), in
ordine di grandezza, e si ferma al primo che il kernel accetta. La scelta canonica è quella: il
termine più piccolo, in un ordine fissato e scritto. Deterministico, senza rete, senza orologio.
*Fatto quando*: il contatore si genera; con le prove di oggi esce un programma e lo si legge, e
aggiungendo «`inc` aumenta di uno» esce quello giusto. Se non esiste, `synth` dice fin dove ha
cercato.

**Passo 2. Proprietà di ogni stato raggiungibile.** Oggi le prove dicono «per ogni stato, un
passo». «Sotto zero non si va, mai» è un'induzione su una lista di messaggi:
`(Π ((ms (List Msg))) (P (run-all ms init)))`. Per un `update` puro si scrive già; è una libreria
(`affresco/lib/reach.rkt`), non una modifica al nucleo. Per un `update` che chiede al mondo vale
«per ogni risposta», come in `banco/THEOREMS.md` T4.

**Passo 3. La vista astratta e il terminale.** `View M` in `affresco/lib/view.rkt`: `column`,
`row`, `label`, `field`, `action`, con la stessa codifica a fratelli di `Html` (figli e fratelli nel
costruttore), così ogni funzione resta strutturale e il debito sulla ricorsione mutua non blocca.
Due proiezioni: `html-of : View M → Html M`, e un gestore di `page` che disegna su una griglia di
celle. Le leggi sono teoremi: `clicks (html-of v) ≡ actions v`, e la proiezione di una `column` è
la sovrapposizione delle proiezioni. Quale gestore risponde lo sceglie il contesto (B6).
*Fatto quando*: `counter.rkt` gira nel browser e nel terminale dallo stesso termine, e le sue prove
non cambiano.

**Passo 4. I permessi.** Prima un predicato sulle storie, che c'è quasi: `(Only rows plan)`, ogni
evento di ogni storia è di una riga ammessa; `auto` lo decide sui piani senza `bind`. Poi il
`Grant` di `IDEA.md` come termine, con tre proiezioni (§5 e §6). Infine, se serve, il piano
indicizzato dalle righe: è «i contesti come valori» di `ARCHITECTURE.md` §5.5.

**Passo 5. I programmi vivi, e ciò che non finisce.** `page` prende un `Program` (già annotato in
`affresco/lib/page.rkt`). Lo stato di un programma aperto si legge come termine, e un messaggio
gli arriva decodificato al bordo con `read-term` (B8). Se la ricetta cambia a programma aperto
serve `migrate : Model → Model'` con la prova che le invarianti reggono. Qui, e solo qui, il
nucleo cresce: un tipo per ciò che non finisce (codata con produttività, o una misura), che è la
domanda aperta di `ARCHITECTURE.md` §6.

**Passo 6. La sintesi reattiva.** Con messaggi e stato astratto finiti, uno strumento GR(1)
esterno produce un automa; lo si traduce in un termine e il kernel lo ricontrolla. Ha senso solo
dopo 1 e 2, e solo se il passo 1 mostra dove l'enumerazione non arriva.

## 5. Il legame con Nix

Nix fa già qui tre lavori: costruisce (`lib.affresco`, `lib.prospettiva`), dà gli strumenti
(`lib.ponteggio`, `lib.banco`), descrive la macchina (`nixosModules`). La proposta li usa tutti e
tre, senza aggiungerne un quarto.

- **Installare è controllare.** `bottega.lib.affresco` compila il programma, e compilare è provare.
  Con il passo 1 la stessa derivazione genera: `synth` gira nel sandbox di Nix, e per questo deve
  essere deterministico e senza rete. Il termine generato è un file dell'output, stampato come
  ogni termine (L1), accanto al programma compilato.
- **Lo store è la cache della sintesi.** Stessa ricetta e stesso bottega, stesso percorso: la
  sintesi non si rifà, e una cache binaria la condivide. Un sintetizzatore lento costa una volta.
- **Niente IFD, come oggi.** Nix costruisce il termine generato, non lo legge per valutare.
  Dove Nix deve leggerlo (i permessi nel modulo NixOS), vale la regola di `machine.json`: un file
  versionato, e un test che lo prova aggiornato. Il termine generato si può versionare allo stesso
  modo, così una revisione lo vede nel diff.
- **I permessi si proiettano nel modulo.** Un `Grant` diventa le opzioni dell'unità systemd
  (`ReadOnlyPaths`, `BindPaths`, `PrivateNetwork`, `RestrictAddressFamilies`), come un `Service`
  oggi diventa `systemd.user.services`. Il teorema sta dalla parte di bottega: ciò che la
  proiezione concede non supera ciò che il `Grant` dice.
- **Le generazioni sono le versioni delle ricette.** Un `nixos-rebuild switch` cambia le ricette,
  e il rollback le riporta indietro. Lo stato no: sta fuori dallo store, come stampa di un termine
  con il suo tipo (B8). Per questo `migrate` serve nei due versi, o il rollback va rifiutato quando
  lo stato non si rilegge con il tipo vecchio.
- **Due velocità.** `nixos-rebuild` è il collo di bottiglia già scritto in `ARCHITECTURE.md` §6.
  Una ricetta al prompt di banco si controlla e si apre in pochi secondi, senza Nix; Nix serve per
  ciò che deve restare (un'app della macchina, un servizio). Lo stesso termine, due strade.
- **Il software che esiste viene da nixpkgs**, per nome e versione, come gli strumenti di un luogo.

Limiti: il flake è solo `x86_64-linux`; `lib.ponteggio` usa già IFD e resta l'eccezione scritta; la
proiezione della macchina chiede NixOS, mentre banco e le ricette girano su ogni Linux con Nix.

## 6. L'interoperabilità con Linux e con ciò che esiste

Non è un kernel nuovo. Il «kernel» della proposta è il nucleo di bottega con `apply` e i gestori,
in spazio utente. Linux, systemd e NixOS stanno sotto e non cambiano.

- **Un programma che esiste è un `Proc`.** Git, kubectl, un editor: si lanciano con `run`, si
  compongono byte a byte con `into`, e ciò che rispondono si decodifica una volta al bordo (B4, B8).
  Niente da riscrivere. Una ricetta e un programma esistente stanno nello stesso piano.
- **Due modi di far rispettare un permesso, e non vanno confusi.** Una ricetta è limitata per
  costruzione: il suo piano non contiene righe che il tipo non ammette. Un binario no: un teorema
  vede il suo argv, non ciò che fa (`banco/THEOREMS.md` §3). Per lui il permesso è il namespace:
  bwrap, come ponteggio, o le opzioni di systemd. Una ricetta che chiede `process` vale quanto il
  namespace in cui quel processo gira, e la proposta lo dice invece di nasconderlo.
- **Il terminale.** Il gestore del passo 3 scrive su un terminale qualunque: dentro tmux, su ssh,
  sulla console. La shell di login resta POSIX (`session.nix`), e ssh, scp, rsync e git continuano
  a funzionare.
- **Il browser resta.** `Html` è una proiezione di `View`, e il runtime HTTP di affresco non
  cambia.
- **I programmi vivi come file, per ultimo e facoltativo.** Un filesystem FUSE (o 9P, che Linux
  monta) sotto `$XDG_RUNTIME_DIR/bottega/<programma>/`: `model` da leggere, `msg` su cui scrivere,
  `recipe`, `type`. Così `cat`, `echo`, uno script di shell e un editor parlano a una ricetta. Una
  scrittura che non ha la forma del tipo è un errore di scrittura, lì. È il funtore dimenticante
  di `flussi/ARCHITECTURE.md` §3: verso «nomi e byte» la struttura si perde, e la ridanno i tipi.
- **systemd.** Un'app della macchina è un'unità utente, come un servizio oggi; il journal è una
  fonte grezza per il testimone di `IDEA.md`.
- **Ciò che non entra.** Un'app grafica esistente (un browser, un editor con la sua finestra) resta
  un processo. La proposta non la sostituisce e non la disegna: la lancia e la confina.

## 7. Domande aperte

- **Quanto arriva lontano l'enumerazione?** Il contatore sì. Un editor di testo no, quasi
  certamente: lì si scrive il programma e si provano le proprietà, come oggi. Il passo 1 serve a
  trovare dov'è il confine.
- **La scelta canonica è stabile?** Aggiungere una prova può cambiare il termine più piccolo. Va
  bene se il termine generato è versionato e il diff lo mostra.
- **Quante osservazioni servono?** L'esperimento del §2 dice che le prove di oggi sono poche per
  generare. Scriverne abbastanza può costare quanto scrivere il programma.
- **`View` basta?** Cinque costruttori dovrebbero reggere il contatore e il cronometro; non è provato. Una tabella, un testo
  lungo che scorre, il fuoco della tastiera nel terminale sono da vedere con un caso vero.
- **I permessi sono un reticolo?** È già una domanda di `IDEA.md` §7; qui diventa urgente, perché
  tre proiezioni devono essere d'accordo.
- **Lo stato e il rollback.** Migrazione nei due versi, o un rollback che si rifiuta?

## 8. Che cosa non è

- non è un sistema operativo nuovo: è una libreria, due gestori e un modulo NixOS;
- non è un sostituto del web: una pagina qualunque non è una ricetta;
- non è generazione con un modello linguistico: `synth` è una ricerca deterministica. Un modello
  può scrivere le prove o proporre un termine, e il kernel lo tratta come ogni altra riga.
