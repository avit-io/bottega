# Flussi di lavoro come file

Stato: **idea, non implementata**. Questo documento fissa i punti concordati, perché non si perdano
e perché ogni modifica futura sia una differenza esplicita rispetto a qui. Il racconto con l'esempio
sta nella bozza del blog, `content/blog/un-flusso-e-una-directory.md`.

Da rileggere con `IDEA.md` (2026-12-03), che viene prima: lì `state/` non lo scrive il lavoratore
(chi lavora non si certifica da solo), `run/` sono richieste della tabella (`Req`) ed `effects` è una
vista del giornale del testimone, non un secondo giornale.

## 1. Il problema e il vantaggio

Oggi il lavoro con un agente vive nella sua sessione, e la sessione è legata a un repository: n
Claude Code aperti in tmux, uno per repo, ognuno con il suo contesto che muore con lui.

Qui invece:

- **un flusso è legato a un intento, non a un repository.** Un flusso può toccare più repo, oppure
  nessuno: i repo sono risorse montate, non la sua identità;
- **lo stato sta nei file, non nella sessione.** Un flusso si ripristina, si ispeziona e si guida
  scrivendo;
- **molti flussi in parallelo con molti agenti**, governati da uno scheduler, invece di n terminali
  da sorvegliare a mano.

## 2. La regola

> **Ciò che non è nei file del flusso non esiste.**

- ripristinabile: riaprire i file basta, nessun processo deve restare vivo;
- ispezionabile: leggere non cambia niente;
- interagibile: si agisce solo scrivendo, per l'uomo come per l'agente;
- la memoria dell'agente sta nei file (`notes`), non nella sessione.

## 3. Da Plan 9

- ogni risorsa ha l'interfaccia di un file; dietro un file c'è un server;
- namespace per processo: ciò che non è montato, per quel processo non esiste;
- il funtore verso «nomi e byte» è dimenticante: la struttura persa la ridanno i tipi bottega (§5).

## 4. Il flusso

```
<flusso>/
  goal/      stato desiderato (spec)
  state/     stato osservato (status), con aligned-to <commit del goal>
  notes      memoria dell'agente
  ask/       domande: ask/n, risposta in ask/n.answer
  run/       richieste di azione: run/new/n, risultato in run/done/n
  effects    azioni irreversibili già fatte nel mondo
  out/       interfaccia pubblica per i flussi che dipendono da questo
  world/     risorse montate (repo, adattatori, altri flussi in sola lettura)
  source     da dove viene (es. una issue)
```

| percorso | chi scrive | come |
|---|---|---|
| `goal/` | solo l'uomo; l'agente propone via `ask/` | sostituzione, ogni modifica un commit |
| `state/`, `out/` | il lavoratore | sostituzione |
| `notes` | il lavoratore | in coda |
| `ask/n` / `ask/n.answer` | il lavoratore / l'uomo | una volta |
| `run/new/n` | il lavoratore | una volta, mai modificata |
| `run/done/n`, `effects` | solo il motore | `effects` in coda, mai cancellato |

- la directory è un repo git, ogni passo un commit: ripristino = checkout, cronaca = `git log`;
- il checkout non annulla il mondo: per questo `effects` è separato e fa parte dello stato osservato.

## 5. Il formato: l'albero è il termine

- directory = costruttore o record; nome di file = campo; contenuto = atomo (una riga);
- prosa solo nei campi di tipo prosa (`goal/intent`, `notes`, testo di `ask/n`);
- niente Scheme nei file, niente YAML/JSON monolitico: la struttura la porta l'albero;
- ogni percorso ha un tipo; ogni scrittura si controlla contro il tipo del suo percorso;
- condizioni: `goal/require/<nome>/check` sceglie il costruttore, gli altri file ne sono i campi.

## 6. Riconciliazione

- il lavoratore confronta `goal/` con `state/` + `effects` e fa solo quello che manca;
- «finito» = allineato al goal di un commit; cambiare il goal riapre il flusso da solo;
- l'allineamento lo decidono le condizioni di `require/`, non il giudizio dell'agente;
- l'LLM non è idempotente: `effects` evita di rifare ciò che è già fuori.

## 7. L'agente è muto

- strumenti: solo lettura e scrittura di file, limitate al flusso; niente shell;
- sandbox: montata solo la directory del flusso; niente binari, home, credenziali;
- rete: solo verso l'API del modello (l'unico buco, dichiarato);
- ogni azione sul mondo è una richiesta in `run/`, in un vocabolario chiuso e tipato;
- ogni adattatore offre **osservazioni** (i `check`) e **azioni** (le richieste di `run/`): un solo
  vocabolario.

## 8. Il motore: solo meccanismo

Il motore è piccolo, deterministico, ed è l'unico di cui ci si fida. Fa:

1. sveglia un lavoratore solo quando cambia qualcosa nel suo flusso (goal, risposta, risultato,
   `out/` di un flusso da cui dipende); se non c'è niente da fare non si sveglia nessuno;
2. controlla i tipi di ogni scrittura;
3. esegue `run/` tramite gli adattatori, scrive `run/done/` ed `effects`;
4. monta le dipendenze in sola lettura e **rifiuta i cicli**: l'aciclicità è un invariante del
   motore, non una politica;
5. se il flusso scheduler manca o non tipa, non sveglia nessuno.

## 9. Molti flussi

- radice comune `flows/`, come `/proc`; la panoramica è un comando (`grep -r . flows/*/state/aligned-to`);
- **casella dell'uomo** = gli `ask/n` senza `.answer` in tutti i flussi; il Claude Code interattivo
  aperto su `flows/` aiuta a leggerli e rispondere;
- **da una issue a un flusso:** l'importatore scrive `goal/intent` e `source`; `goal/require/` lo
  propone l'agente in `ask/`, lo approva l'uomo;
- **dipendenze:** A monta B in `world/flows/B/` in sola lettura e lo osserva con un `check`
  (`flow-aligned`); legge solo `out/` di B, mai `state/`. Un flusso non comanda mai un altro: se A
  ha bisogno di B, lo chiede all'uomo (`ask/`) o in `run/`, con approvazione;
- **lo scheduler è un flusso** il cui lavoratore è un programma deterministico, non un LLM:
  `goal/` = politica (priorità, budget di token, concorrenza), `out/` = decisioni (chi svegliare,
  budget residuo). Il motore legge il suo `out/` come qualunque dipendenza.

Un lavoratore quindi è **un agente o un programma**: il modello non li distingue.

## 10. Dove sta bottega

- il **tipo di un flusso**: percorsi, tipo di ciascuno, chi scrive, forma di `out/`;
- il **vocabolario degli adattatori**: costruttori di `check` e di richieste `run/`;
- leggere l'albero = costruire un termine e farlo controllare dal kernel; scrivere = apply;
- l'agente muto sta tutto dalla parte di eval: produce termini; gli apply li fa il motore.

**`cartone`: una libreria per i tipi, non per i flussi.** Il cartone era il disegno preparatorio a
grandezza naturale che si trasferiva sul muro con lo *spolvero*, e lo stesso cartone serviva per più
pareti. Qui:

- **il cartone è il tipo:** `cartone/lib` dà i tipi con cui si scrive la forma di un flusso
  (percorsi, chi scrive, `out/`) e i vocabolari degli adattatori, in `#lang bottega` come ogni
  mondo (PRINCIPLES.md L5: un mondo è una libreria, non un `#lang`);
- **la parete è il flusso:** una directory di file, mai un programma;
- **lo spolvero è l'istanza:** aprire un flusso nuovo da un cartone. Un cartone, molti flussi.

Il cartone non è l'opera, è la forma che l'opera segue: i flussi non si scrivono in Scheme.

## 11. Passi

1. modello dei file, sulla carta (questo documento);
2. un flusso a mano: directory, git, un agente lanciato a mano, l'uomo al posto del motore; misurare
   il costo di una sessione per passo;
3. i tipi in `cartone/lib` e un controllo che valida una directory di flusso;
4. il motore e la sandbox;
5. gli adattatori (forge, k8s, cloud): solo qui il mondo entra nel sistema.

## 12. Domande aperte

- sessione per passo (pura, costosa) o attesa bloccante su `run/done/n` (economica, fragile);
- come scrivere `notes` perché servano davvero al risveglio;
- crash tra l'azione nel mondo e la scrittura di `effects` (vedi suggerimento sotto);
- come si rende verificabile, non solo dichiarato, il confine della sandbox.

## 13. Suggerimenti e lavori vicini

**Suggerimenti per questo documento:**

- **effects come write-ahead log.** Il motore scrive `pending n` in `effects` *prima* di eseguire e
  `done n` dopo. Al riavvio, un `pending` senza `done` si verifica con un'osservazione invece di
  essere rifatto. Chiude la domanda sul crash.
- **invarianti numerati e testabili.** Le regole del §8 dovrebbero diventare teoremi o test del
  passo 3: chi scrive che cosa, aciclicità, `effects` solo in coda.
- **il consumo come stato.** Il motore scrive i token usati in `state/usage`: lo scheduler legge
  quello, non stime.
- **non-obiettivi espliciti**: non è un CI, non è un orchestratore di container, non sostituisce il
  tracker delle issue.

**Lavori vicini** (verificati solo da README, articoli e un preprint, non provati):

- *AGFS* (github.com/lyrictian/agfs): servizi esposti come file, dichiaratamente alla Plan 9, con
  code di task tra agenti. Vicino al §3; non ha tipi né riconciliazione.
- *AgentFS* di Turso: filesystem per agenti su SQLite, copy-on-write e log di ogni operazione.
  Idea utile per `world/repo/` (overlay reversibile).
- *Beads* (Steve Yegge): issue tracker in git pensato per agenti, con grafo di dipendenze e
  `bd ready`. Vicino al §9 (dipendenze, casella); è un tracker, non un ambiente di lavoro.
- *Gas Town* (Steve Yegge): orchestratore di decine di Claude Code in tmux con ruoli, stato in git.
  È proprio la forma «n sessioni in tmux» che qui si vuole superare; costi segnalati alti.
- preprint arXiv 2601.11672, «From Everything is a File to Files Are All You Need»: argomento
  teorico per i file come interfaccia degli agenti.

Ciò che qui sembra non esserci altrove: **i tipi sui percorsi**, **la riconciliazione goal/state**
e **l'agente muto** con le azioni in un vocabolario chiuso. Da riverificare prima di affermarlo in
pubblico.
