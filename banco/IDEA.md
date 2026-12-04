# Una shell in cui la riga è codice

*Bozza, nella forma di un articolo. Il dettaglio tecnico sta in `ARCHITECTURE.md`: qui c'è solo
l'idea.*

## Il fastidio

Una mattina qualunque, in una shell qualunque:

```sh
kubectl get pods -n prod | grep -v Running | awk '{print $1}' | xargs -n1 kubectl logs -n prod
```

Funziona, finché funziona. Ma guardiamo che cosa stiamo facendo davvero:

- `kubectl` sa benissimo che cos'è un pod: ha un nome, una fase, un numero di riavvii. Ce lo
  stampa come **testo**, e noi con `grep` e `awk` proviamo a **indovinare** di nuovo la struttura
  che c'era un attimo prima;
- se sbagliamo qualcosa, un namespace, una colonna, un nome, lo scopriamo **solo eseguendo**.
  E a volte metà del lavoro è già fatta;
- domani questa riga è una stringa nella cronologia. Per farne uno script la si ricopia a mano, e
  la si sistema.

Bottega ha già risolto questo problema, ma in grande. Un programma disegno è un piano: prima lo
si controlla, poi lo si guarda, e solo alla fine Dagger lo esegue. **Banco è la stessa cosa in
piccolo: una riga alla volta, al prompt.**

## L'idea in una frase

> Al prompt si scrive in bottega. Prima di eseguire, banco controlla la riga; quello che esegue
> è un dato che puoi guardare; quello che torna è un dato che puoi usare.

## Una giornata con banco

*Allineato il 2026-12-04 a `MONDI.md` e a `PRINCIPLES.md` M1–M6: al prompt si chiede e si vuole, e
un comando eseguito è un gesto detto.*

Si entra nella issue con ponteggio, come oggi. Al posto di bash si trova banco, con i colori di
Ocra Scura.

**Si chiede, e la risposta è un dato.** Un repository è un mondo: gli si chiede com'è.

```racket
[pagamenti] banco> changes
(list (change #:index " " #:tree "M" #:path "api/pay.go")) : (List Change)
```

**Si vuole, e si dice come deve essere.** Non che cosa fare: `want` fa solo ciò che manca, e poi
riguarda. Una seconda volta non fa niente.

```racket
[pagamenti] banco> (want repo (list (staged "api/pay.go") (committed "fix: il timeout")))
```

**Un comando qualunque è una descrizione, e si esegue dicendolo.** `(make "test")` è un valore
come gli altri: la riga lo mostra. Eseguirlo è un gesto con il suo nome, un atto alla volta.

```racket
[pagamenti] banco> (make "test")
(make "test") : Proc
[pagamenti] banco> (run (make "test"))
```

**Un errore si vede prima.** La issue non dichiara `kubectl`, quindi per banco quel comando non
esiste. Non è un *command not found* a metà di uno script: banco rifiuta la riga, e non parte
niente.

```racket
[pagamenti] banco> (run (kubectl "get" "pods"))
✗ kubectl: non è uno strumento di questo luogo
```

**Prima di eseguire si può guardare.** Il come non lo scrive chi sta al prompt: lo ricava il
mondo, e `,plan` lo mostra senza toccare niente, come l'`EXPLAIN` di una query.

```racket
[pagamenti] banco> ,plan (want repo (list (staged "api/pay.go")))
```

**Il risultato è un dato vero, non testo.** Supponiamo di aver aggiunto `kubectl` alla issue. Al
posto della riga con `grep` e `awk`:

```racket
[pagamenti] banco> (not-ready "prod")
(list "worker-2c1" "job-1") : (List String)
```

`pods` risponde con una lista di `Pod`, e su quella si lavora con le funzioni del linguaggio
(`filter`, `map`, `ready?`), non con `awk`. Oggi quel lavoro sta nel mondo, che offre la domanda
già fatta, `not-ready`. Lavorare su una risposta direttamente al prompt è un punto aperto
(`MONDI.md` §9): a chi descrive va data una cosa sua, non un pezzo del piano.

Da dove viene `pods`? Nessuno ha scritto un parser per `kubectl`. Qualcuno ha scritto **la
forma** che gli interessa, cioè i campi che vuole e non tutti quelli che `kubectl` stampa, e
la riga di comando che produce il JSON. La forma segue l'annidamento del JSON (`items`,
`metadata.name`, `status`), e prende solo i campi che servono. Sta in un mondo della casa, un
modulo in una cartella `lib`: lì un piano si può scrivere, e da fuori se ne vede solo la domanda.

```racket
(export (Pod metadata status) pods not-ready)

(record Meta (name String))
(record Container (ready Bool) (restart-count Nat))
(record Status (phase String) (container-statuses (Maybe (List Container))))
(record Pod (metadata Meta) (status Status))
(record PodList (items (List Pod)))

(claim pods (→ String (Cmd (List Pod))))
(define (pods ns)
  (fmap PodList.items
        (read-as PodList (stdout (run (kubectl "get" "pods" "-n" ns "-o" "json"))))))

(claim not-ready (→ String (Cmd (List String))))
(define (not-ready ns)
  (fmap (λ (ps) (map name (filter (λ (p) (not (ready? p))) ps))) (pods ns)))
```

Il resto lo fa una regola sola, la stessa per ogni strumento: un oggetto JSON diventa un record
per nome di campo.

**Le proprie funzioni restano.** Calcolano descrizioni. Uno stato che si vuole spesso diventa una
funzione:

```racket
[pagamenti] banco> (claim saved (→ String (List Git)))
[pagamenti] banco> (define (saved msg) (list (staged ".") (committed msg)))
[pagamenti] banco> (want repo (saved "fix: il timeout"))
```

Ciò che si ripete e ha bisogno di passi in fila, o di leggere una risposta per scegliere il
seguente, chiede un mondo.

**A fine giornata la sessione è un file di descrizioni.** Banco ha salvato le righe accettate in
un file che si può rileggere, ricontrollare e rieseguire: le domande, gli stati voluti, le
funzioni scritte durante la giornata. Un atto detto al prompt ci resta come ciò che è stato detto,
un commento: rieseguire la sessione non lo riesegue.

## Le tre idee che tengono tutto

1. **La riga è codice.** Si controlla come un programma bottega. Gli errori di nome e di tipo si
   vedono prima di eseguire.
2. **Il risultato è un dato.** Dove lo strumento sa dare struttura (quasi sempre: JSON), banco la
   conserva, e si lavora con le funzioni invece di riparsare testo. Dove non la dà, si hanno i
   byte come oggi.
3. **La sessione è una descrizione.** Ciò che si scrive al prompt e ciò che si salva in uno script
   sono la stessa cosa, tranne il gesto con cui si esce dal modello: `run` si dice al prompt, e
   un file non lo ha.

È questa l'omoiconicità: ciò che si chiede, ciò che si vuole, il risultato e la cronologia sono
tutti termini dello stesso linguaggio.

## Come è fatto

Banco ha quattro pezzi. Il checker esiste già (è bottega); gli altri tre sono nuovi e piccoli.

```
  tu scrivi           ┌──────────────┐   ┌─────────────┐  piano  ┌──────────────┐
  una riga  ────────▶ │ 1. prompt    │──▶│ 2. checker  │───────▶ │ 3. esecutore │──▶ il mondo
                      │ legge, colora│   │ controlla,  │         │ lancia i     │   (processi)
                      │ salva        │   │ calcola     │         │ processi     │
                      └──────────────┘   └─────────────┘         └──────────────┘
                              ▲                                          │ byte
                              │ un dato  ┌──────────────┐                │
                              └───────── │ 4. lettore   │ ◀──────────────┘
                                         │ byte → dato, │
                                         │ guidato dal  │
                                         │ tipo         │
                                         └──────────────┘
```

1. **Il prompt** (nuovo, piccolo). Legge la riga, la colora con Ocra, stampa il risultato e, se
   la riga è stata accettata, la aggiunge al file della sessione.
2. **Il checker** (esiste già: il nucleo di bottega). Fa con la riga quello che fa con ogni
   programma: controlla i tipi e calcola. Il risultato del calcolo non è un'azione ma un
   **piano**, cioè un dato che descrive i processi da lanciare. È lo stesso meccanismo di
   disegno, dove il piano descrive una pipeline Dagger.
3. **L'esecutore** (nuovo, piccolo). Prende il piano e lancia i processi veri, con le pipe e i
   file. È l'unico pezzo che tocca il mondo, e non prende decisioni: esegue un piano già
   controllato e restituisce quello che il mondo ha risposto, cioè byte ed exit code.
4. **Il lettore** (nuovo, piccolo, uno solo). Trasforma i byte in un dato seguendo un tipo.
   È la regola di prospettiva letta al contrario. Prospettiva trasforma un valore in YAML così:
   un record diventa una mappa per nome di campo, un'enumerazione il nome del costruttore, un
   `Maybe` una chiave che può mancare. Il lettore fa il cammino inverso, dal JSON al valore. Non
   conosce nessuno strumento: conosce solo i tipi.

**Dove sta ciò che riguarda gli strumenti.** Mai in bottega. Il nucleo e la sua libreria non
sanno che `kubectl` esiste. Banco non ha un parser per strumento, né lo ha la sua libreria.
Quello che resta per strumento è una forma (`Pod`) e una riga di comando, ed è dichiarazione, non
codice che legge testo. Sta dove serve: in un modulo di chi la usa, o nel luogo della issue.
Uno strumento che non dà JSON resta testo, come oggi, e nessuno gli scrive un parser apposta.

**Che cosa succede quando premi invio**, per `(pods "prod")`:

1. il checker controlla che `pods` esista e che `"prod"` sia del tipo giusto. Se no, si ferma qui;
2. calcola il piano: «lancia `kubectl get pods -n prod -o json`, poi leggi l'uscita
   come `PodList`, e prendine `items`»;
3. l'esecutore lancia `kubectl` e restituisce i byte del JSON;
4. il lettore legge il JSON come `PodList`: prende `items`, e di ogni pod `metadata.name` e `status`, e
   ignora gli altri. Il valore che costruisce passa dal kernel, come ogni termine. Se un campo
   manca o ha il tipo sbagliato, il lettore non forza niente: l'esito è un fallimento con il nome
   del campo («`items[0].status: the field phase is missing`»);
5. il prompt guarda l'esito: se è riuscito stampa la lista, se è fallito stampa perché. In tutti
   e due i casi aggiunge la riga alla sessione.

Il passo 4 è il punto in cui la struttura torna. Il mondo dà solo byte; la forma la dà il tipo,
non un parser scritto a mano.

**Che cosa vuol dire il tipo di `pods`.** `pods` non legge il mondo. Il suo tipo è
`String → Cmd (List Pod)`: restituisce un piano, e calcolarlo è una funzione qualunque, che
termina sempre. Il piano, eseguito, non promette dei pod: promette un **esito**, o i pod o un
fallimento con le sue ragioni. Il fallimento non è un'eccezione nascosta: è un valore,
`failed`, che un mondo può prendere e guardare con `attempt`. Se non lo fa, lo prende il prompt.

**Come banco sa quali comandi ci sono.** Entrando dalla porta di ponteggio, banco legge il luogo
della issue (lo stesso `term` che ponteggio ha già calcolato) e mette in scope un nome per ogni
strumento dichiarato: una descrizione, che `run` esegue. Un programma per nome e argv, `exec`, lo
scrive solo chi fa un mondo.

**Che cosa riusa e che cosa aggiunge:**

| pezzo | da dove viene |
|---|---|
| tipi, controllo, calcolo | il nucleo di bottega, così com'è |
| il piano come dato | lo schema di disegno |
| gli strumenti disponibili | il luogo di ponteggio |
| i colori | `ocra/main.rkt` |
| prompt, esecutore, lettore | nuovi, qualche centinaio di righe in tutto |
| la regola tipo ↔ dato | quella di prospettiva, letta al contrario |
| le forme degli strumenti (`Pod`) | dichiarazioni di chi le usa, mai in bottega |

## Che cosa non promette

Bottega è un linguaggio totale, e totale non vuol dire solo che la ricorsione termina. Vuol dire
anche che ogni caso è coperto e che nessun tipo mente. Banco tiene tutte e tre le cose, perché
**ogni passo di calcolo è totale** (il piano, la lettura, quello che si fa con una risposta) e il
mondo non entra mai nel calcolo: entra solo come risposta, controllata dal kernel.

Quello che banco non promette è che il *mondo* collabori. Un server può non rispondere, un comando
può fallire o non finire mai. Questo però non è nascosto: sta nel tipo, come esito possibile, e
viene sempre gestito, dal piano o dal prompt, che lo dice con le parole, in cinabro.

## Dove sta

- **ponteggio** decide *dove* si lavora: quali repo, quali strumenti. Banco è il modo di *starci
  dentro*, ed è per questo che conosce già gli strumenti disponibili.
- **Ocra** è il suo aspetto. Il codice che si scrive è colorato in base a ciò che fa: quello che
  esegue qualcosa in blu di Prussia, i valori in terra verde. Banco non indovina i colori, li sa,
  perché ha già controllato la riga.
- **flussi**, più avanti: l'agente che non ha shell potrebbe chiedere le sue azioni proprio come
  righe di banco.

## Da dove si comincia

1. un prompt che controlla e valuta bottega, già con i colori di Ocra;
2. i comandi veri, eseguiti come processi, e `,plan`;
3. il lettore, e il primo comando che restituisce un dato (per esempio `go list -json` come
   lista di pacchetti);
4. la sessione salvata come programma;
5. banco come porta di ponteggio, al posto di bash.
