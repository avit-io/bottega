# I mondi come tagli: si descrive, non si dice come

Stato: **proposta** (2026-12-04). Tre prove girano (§7); il resto è da fare. I principi che ne
seguono sono in `PRINCIPLES.md`, M1–M6, con i debiti di ciò che c'è oggi. Unisce `IDEA.md` e
`bottegaos/ARCHITECTURE.md`, non li sostituisce.

## 1. In una frase

> **Si scrive solo che cosa si vuole. Il come non lo scrive nessuno: lo ricava un mondo. Bottega
> non sa farlo in generale, e non ci prova: un mondo è un linguaggio ristretto, tagliato in modo
> che realizzare ciò che descrive sia sempre possibile. Scrivere un'app è scegliere in quali mondi
> descriverla.**

Non è completare un buco quando il tipo è abbastanza stretto: quella è una ricerca, può fallire, e
sceglie di nascosto. Qui il come non è nemmeno esprimibile, come in SQL non si scrive il piano di
esecuzione e in Nix non si scrive l'ordine di build. È l'architettura dei solutori SMT: un nucleo
comune e tante teorie, ognuna con la sua procedura. Nessuno chiede al nucleo di decidere tutto.

## 2. Che cos'è un mondo

Oggi (L5, B2) un mondo porta descrizioni, righe di `Req` e un gestore. Ne porterebbe quattro:

1. **un linguaggio di descrizioni**: un tipo di bottega in cui il come non si può dire;
2. **un realizzatore**: una funzione totale, scritta in bottega, da una descrizione a un piano;
3. **la riflessione**: leggere il mondo vivo come descrizione, per dire che cosa manca;
4. **il grado** (§3): quanto il sistema garantisce di ciò che il mondo fa.

Chi usa un mondo vede solo le descrizioni, le domande e `want`: ciò con cui il mondo è fatto (i
costruttori del piano, i comandi) non è nel suo scope (M6). Il come si scrive solo dentro un mondo.

Bottega resta tre cose: il linguaggio con cui si calcolano le descrizioni, la logica con cui se ne
provano le proprietà, il kernel che controlla. Le funzioni scritte (`++`, `map`, `histories`) non
sono un vecchio stile che sopravvive: calcolano descrizioni, come le funzioni di Nix calcolano
derivazioni. Non dicono mai come si esegue qualcosa.

`Cmd` non sparisce, cambia posto: non è più ciò che si scrive, è ciò che un realizzatore produce.
`,plan` diventa l'`EXPLAIN` di SQL: mostra il come scelto. Le storie e `Precedes` restano, come
proprietà di ciò che un realizzatore produce.

**L'adeguatezza non è un teorema.** Che dopo aver realizzato lo stato valga davvero lo dice il
mondo, non bottega. Si può riosservare alla fine, e fallire se non vale: è la regola di `IDEA.md`,
«finito è ciò che il testimone ha visto». I teoremi restano sulla struttura del piano.

## 3. Tre gradi

Il taglio non è sì o no. Un programma che esiste (vim, kubectl) non si descrive: se ne descrive il
bordo, che cosa gli si dà e che cosa si osserva dopo.

| grado | che cosa garantisce il sistema | esempi |
|---|---|---|
| **descritto** | il come lo ricava il mondo; le proprietà sono teoremi | prospettiva, `Machine`, le prove del §7 |
| **osservato** | il mezzo è opaco, ma dichiara che cosa stabilisce, e lo si verifica dopo | `kubectl apply`, `docker push` |
| **confinato** | niente sull'effetto: vale solo il permesso | vim, un browser |

Vim «avviato e basta» è il terzo grado: un passo che apre una scatola nera con un permesso stretto
(il `Grant` di `IDEA.md`) e risponde con ciò che si osserva alla chiusura. La forma c'è già: è
`open` di affresco, «anche una persona è un mondo» (B2). Il tipo di un piano deve dire quanta parte
di sé è descritta e quanta è solo confinata.

## 4. I mondi, definiti

| mondo | si descrive | realizza | si osserva | grado |
|---|---|---|---|---|
| **prospettiva** | un modello e i suoi ambienti | una proiezione pura; Nix costruisce i file | rileggendo con la stessa regola (B4) | descritto, per intero |
| **disegno** | un artefatto, e dove deve trovarsi | Dagger; l'ordine dalle dipendenze, non da `then` | la cache per contenuto; il registro, il cluster | descritto il costruire, osservato il consegnare |
| **affresco** | un processo che dialoga con una persona | il runtime, nel browser o nel terminale | lo stato come termine, il risultato | descritto |
| **BottegaOS** | la macchina | NixOS e systemd | `reflect` | descritto |
| **ponteggio** | che cosa un lavoro può vedere e toccare | bwrap | — | è ciò che dà senso a «confinato» |
| **i processi** | un'invocazione (`Proc`) | il sistema operativo | l'esito, e ciò che cambia intorno | confinato, o osservato |

- **Prospettiva** è il mondo in cui realizzare è proiettare. Resta com'è, ed è il modello degli altri.
- **Disegno** è il mondo di ciò che si costruisce e si consegna. `Container` e `Directory` sono già
  descrizioni; una pipeline con `then` è un come, e diventa artefatti con le loro dipendenze.
- **Affresco** è il mondo di ciò che dialoga con una persona. Un `Program` è già una descrizione
  completa e totale di un processo. Cambia la vista: che cosa si offre, non con quali tag.
- **Banco non è un mondo: sono due cose con un nome solo.** Il banco di lavoro è il posto da cui si
  parla a tutti i mondi, con tre gesti: chiedere, volere, guardare il piano. Uscire dal modello è un
  quarto gesto, solo lì, un atto alla volta (M6). Il mondo dei processi
  (`exec`, `into`), che oggi vive dentro banco, è il bordo con ciò che non è descritto. Separati,
  i comandi sono un mondo tra gli altri, e il meno garantito.

I mondi descritti si realizzano chiamando mondi più bassi. In fondo c'è sempre il mondo dei
processi, dentro un permesso di ponteggio.

## 5. La composizione

È quella di oggi (L4, B6), un livello sopra. Una descrizione di un mondo può contenere, come
valore, una descrizione di un altro; il realizzatore non la interpreta, emette una richiesta, e
`apply` la passa al mondo a cui appartiene. Il piano che esce è composito, e nessuno l'ha scritto.

La decidibilità regge perché i mondi si annidano e si passano valori, ma non risolvono mai vincoli
insieme: una descrizione è un dato finito, e ogni realizzatore è totale sulla sua parte. Una
proprietà che attraversa i mondi si enuncia sul piano composito, dove le storie sono definite per
ogni riga della tabella.

## 6. Che cosa cambia

| pezzo | cambia? | che cosa |
|---|---|---|
| moduli | sì | nomi privati ed esportazione esplicita: oggi `require` è transitivo e niente nasconde il come. È il primo lavoro, e non tocca il kernel |
| nucleo | no | i debiti già scritti diventano urgenti: gli alberi (ricorsione mutua), e decisioni che dicano perché falliscono, non solo ⊥ |
| `Cmd`, `apply`, storie | poco | restano, come uscita dei realizzatori; serve un costruttore per ciò che è indipendente |
| gestori Racket | no | restano le foglie |
| `PRINCIPLES.md` | sì | *fatto*: M1–M6, e i rimandi in B1, B2, B7 e L5. B1 resta vero: un realizzatore è una funzione di bottega, quindi il piano lo calcola ancora `eval` |
| banco, il prompt | poco | la riga resta un termine; `,plan` resta |
| banco, il vocabolario | molto | `posix.rkt` passa da vocabolario di base a «fuori dal modello»; gli script del cookbook si riscrivono |
| disegno | molto | cambia ciò che vede chi lo usa: `pipe`, `with-exec`, `publish`, `branch` restano, ma solo per chi scrive mondi (M6); le ricette si riscrivono come `cookbook/mondi/hello.rkt` |
| prospettiva | no | — |
| affresco | medio | la vista |
| ponteggio, BottegaOS, `IDEA.md`, flussi | vanno già lì | `Goal` è lo stato voluto, il testimone è l'osservazione, `Grant` è il confinamento |

Da aggiungere al substrato:

- **un solo `want`, come c'è un solo piano**, altrimenti ogni mondo inventa il suo. Un mondo
  sarebbe un valore: come si osserva, come si ottiene. Da verificare: `bottegaos/ARCHITECTURE.md`
  §4 dice che una prova con i mondi come valori toglieva ai teoremi le richieste tipate. Qui `Req`
  resterebbe aperta;
- **i gradi nel tipo**;
- **riosservare alla fine**, come parte di `want`.

## 7. Tre prove, che girano

Stanno in `cookbook/mondi/`, e `tests/mondi.rkt` le controlla. Nessuna tocca il nucleo.

**`consegna.rkt`: l'ordine non si scrive.** Un bersaglio ha un nome, ciò che lo produce e ciò di
cui ha bisogno. Il realizzatore ricava l'ordine a giri. `shop.rkt` li scrive al contrario:

```racket
(define shop
  (delivery (list (target "deploy" (kubectl "apply" "-f" "k8s/") (list "test" "image"))
                  (target "image"  (docker "push" "registry.example.com/shop-api:1") (list))
                  (target "test"   (go "test" "./...") (list)))
            auto))
```

```
❯ ,plan (deliver shop)
(then (run (docker "push" "registry.example.com/shop-api:1"))
      (then (run (go "test" "./..."))
            (then (run (kubectl "apply" "-f" "k8s/")) skip)))
```

`Precedes` del test e del push sull'apply li prova `auto`, su un piano che nessuno ha scritto. Un
ciclo, o un bisogno che nessuno produce, non è una `Delivery`: la riga è rifiutata prima di ogni passo.

**`luogo.rkt`: chiedere e volere.** Si dice come deve essere una directory:

```racket
❯ (define casa (list (dir "note") (file "note/oggi.txt" "scrivere a Vasari") (gone "vecchio")))
❯ (missing-of casa)        ; chiedere: non tocca niente
(list (dir "note") (file "note/oggi.txt" "scrivere a Vasari") (gone "vecchio")) : (List Want)
❯ (want casa)              ; volere
❯ (missing-of casa)
nil : (List Want)
❯ (want casa)              ; di nuovo: è già così, non fa niente
```

`mkdir`, la scrittura del file e `rm` stanno nel mondo, una volta. Uno script e una riga del prompt
sono la stessa cosa: uno stato voluto, con un nome.

**`rilascio.rkt` e `go.rkt`: una pipeline di disegno, descritta.** `hello.rkt` è la ricetta 03 del
cookbook. Nel file non c'è un comando, un `branch` o un `then`:

```racket
(define (hello src)
  (release #:passing   (list (vetted src))
           #:wants     (list (image-at (serving (binary src)) "registry.example.com/hello:1"))
           #:otherwise (list (dir-at "reports" (with-file empty /report.txt "go vet non passa\n")))))
```

Il come sta in due mondi, scritto una volta: `go.rkt` sa quale immagine e quali comandi fanno un
binario Go (il posto di `buildGoModule` in nixpkgs), `rilascio.rkt` sa che prima si controlla e
poi si pubblica. `racket cookbook/mondi/hello.rkt plan` stampa lo stesso GraphQL di
`cookbook/03-release.rkt plan` (cambia solo la directory di `reports`, relativa al file), e
`test-prima-di-publish` lo prova `auto` come prima. Tolto il controllo da `#:passing`, il teorema
è rifiutato.

**Dove le prove non sono ancora l'idea.**

- `Precedes` è provato per `shop`, non per ogni `Delivery`: il teorema generale va fatto a mano.
- Le foglie di consegna sono processi (`does` è un `Proc`): il che cosa riguarda solo l'ordine.
- Consegna non osserva: rifà tutto. Luogo osserva, ma non riosserva alla fine.
- `image` e `test` escono nello stesso giro, quindi sono indipendenti, ma il piano li mette in fila.
- Una descrizione rifiutata dice «reduces to ⊥», non quale bersaglio non trova posto.
- Ognuna ha il suo `realize` o il suo `want`: quello comune del §6 non c'è.
- Niente fa rispettare M6: `hello.rkt` richiede `disegno/lib/dagger`, e potrebbe scrivere `then`.

## 8. Nix, Linux e ciò che esiste

Non è un sistema operativo nuovo. Linux, systemd e NixOS stanno sotto e non cambiano.

- **Nix è già un mondo descritto, e il più riuscito.** Si descrive una derivazione o una macchina,
  l'ordine non si scrive, lo store dice che cosa c'è già, e il cambio di generazione è atomico.
  Per i pacchetti e per la macchina il realizzatore è lui: bottega calcola la descrizione e la
  prova (`Machine`, `Place`), Nix la realizza. La regola resta quella di oggi: niente IFD, un file
  versionato e un test che lo prova aggiornato (`machine.json`).
- **Ciò che Nix ha e gli altri mondi no** è l'atomicità. Un `want` di luogo che fallisce a metà
  lascia uno stato intermedio. Dove serve, il mondo va costruito sopra Nix o deve dirlo.
- **Due velocità.** Al prompt una descrizione si controlla e si realizza in secondi. Ciò che deve
  restare sulla macchina passa da Nix, e `nixos-rebuild` resta il collo di bottiglia già scritto.
- **Il software che esiste è il mondo dei processi.** Niente da riscrivere: si lancia, si confina,
  e ciò che risponde si decodifica al bordo (B4, B8). I due modi di far rispettare un permesso
  restano distinti: una descrizione non può dire ciò che il suo mondo non ammette; un binario è
  limitato dal namespace (bwrap, le opzioni di systemd) e da nient'altro.
- **Il terminale e il browser restano.** La shell di login resta POSIX (`session.nix`).
- Limiti di oggi: il flake è solo `x86_64-linux`, e la proiezione della macchina chiede NixOS.

## 9. Che cosa può farla fallire

- **Il come che resta raggiungibile.** È il rischio più vicino, e oggi è vero: bottega non ha nomi
  privati, quindi chi usa un mondo vede ciò con cui è fatto, e al prompt di banco `exec` è nello
  scope. Finché è così uno può usare banco come prima, e la descrizione è una scelta di stile.
  M6 dice che non deve essere possibile; il meccanismo è il primo lavoro da fare.
  Deciso (2026-12-04): l'uscita dal modello vale solo al prompt, un atto alla volta, mai in un
  file. Con pochi mondi il banco serve a poco: è il prezzo, e spinge a scriverli.

- **Il costo dei mondi.** Luogo sono quaranta righe; un mondo per git è un progetto. Finché mancano,
  quasi tutto passa dal grado confinato e l'idea non si vede.
- **La via di fuga comoda.** Se `exec` resta più facile di un mondo, nessuno scrive mondi: è ciò
  che è successo al web.
- **Gli atti senza stato**: mandare una mail, riavviare un servizio.
- **Le corse.** Tra osservare e agire il mondo può cambiare.
- **Il come non sparisce, si concentra.** Lo scrive chi fa un mondo. Ogni genere nuovo di app
  chiede che qualcuno abbia fatto il suo.

## 10. L'ordine

È quello di `PRINCIPLES.md`, passi 8–13.

1. Nascondere il come: nomi privati, esportazione esplicita. Senza, il resto è una convenzione.
2. Il `want` comune e i tre gradi, con le prove portate sopra.
3. Un mondo per git: è quello che decide se il banco si usa davvero.
4. Disegno come stati voluti: il caso reale più grande che c'è già.
5. Vim come primo caso confinato, insieme al `Grant`.
6. Affresco: la vista, e il terminale. Compatibile, ma non è il cuore.

## 11. Che cosa non è

- non è sintesi di programmi: nessuna ricerca, nessun buco riempito di nascosto;
- non è un sostituto di ciò che esiste: lo confina e lo osserva;
- non è un linguaggio nuovo: è `#lang bottega`, con un contratto più largo per i mondi.
