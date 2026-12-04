# BottegaOS: un sistema omoiconico

Stato: **il giro è fatto su un pezzo solo**, i servizi utente (2026-12-03), e provato in una VM; il
resto è idea (§5). Sostituisce la
revisione 2, che metteva al centro il luogo di ponteggio e il cronista: erano idee del lavoro, non
del sistema, e stanno in `IDEA.md`, sopra BottegaOS.

## 1. L'idea

> **Un OS omoiconico: ogni cosa del sistema (programmi, configurazione, stato, storia) è un termine
> di bottega, con una forma sola che si legge, si stampa, si controlla e si esegue. Banco ne è il
> REPL. NixOS sta sotto.**

È L1 (`PRINCIPLES.md`) portato dal linguaggio al sistema. Dentro bottega l'omoiconicità c'è già:
un record si stampa e si rilegge, un `Failure` è un termine, una funzione si stampa come `λ`, un
piano si guarda prima di eseguirlo. Manca il bordo con il sistema, nei due versi:

- **leggere** il sistema vivo come termine (la riflessione);
- **scriverlo** da un termine (la proiezione verso NixOS);
- e un teorema che giustifichi il giro: senza, un termine `Machine` è una lista Nix scritta in
  un'altra lingua.

Gli antenati sono la Lisp Machine, Smalltalk ed Emacs: un linguaggio solo per tutto. La differenza
sta nei tipi dipendenti (le proprietà del sistema sono teoremi), nella totalità (un piano si guarda
e termina) e nella dichiarazione al posto dell'immagine mutabile: si scrive un termine nuovo, lo si
controlla, lo si applica.

Se riflessione e proiezione non arrivano, quello che resta è banco su NixOS: utile, ma non un OS.

## 2. Che cosa vuol dire, e fin dove vale oggi

| proprietà | oggi |
|---|---|
| ciò che vedi si rilegge | vero per ciò che bottega produce e per ciò che qualcuno ha tipato al bordo (B8); il resto del sistema parla a byte. `Page` è opaca |
| un programma si guarda prima di eseguirlo | fino al primo `bind` su dati: dopo, «per ogni risposta» (B2) |
| il sistema si riflette | un pezzo: i servizi utente dichiarati che non girano (§5, passo 2) |
| i tipi parlano del sistema | sui piani e sui modelli sì; sul sistema vivo, su un pezzo: nomi e porte dei servizi utente |

## 3. Nativo e facile

| nativo, nel sistema | facile, sopra |
|---|---|
| termini, lettore e stampante, il controllo dei tipi | i luoghi (ponteggio): un luogo è un termine, entrarci è una richiesta |
| banco come REPL del sistema | gli intenti e i flussi (`IDEA.md`) |
| la tabella delle richieste, aperta | la cronaca: i piani eseguiti restano termini |
| la riflessione e la proiezione | |

## 4. La fattibilità, provata (2026-12-03)

| pezzo | prova | esito | costo |
|---|---|---|---|
| tabella aperta | `(data Req : … #:open)` e `(extend Req …)` nel nucleo; ogni mondo porta le sue righe | 971 test verdi, cookbook invariato, `plan.rkt` non conosce nessun mondo | un `match` su un `data` aperto ha sempre `_`; un `data` aperto non è mai vuoto |
| riflessione | i servizi utente di systemd (`systemctl --user list-units --output=json`) letti con `read-as` come `List Unit` e confrontati con i dichiarati | trova il solo servizio mancante, 2,3 s | ogni pezzo chiede un tipo e una fonte strutturata; `ss`, per le porte, ha solo testo |
| proiezione | un `Machine` con il teorema «due servizi non sulla stessa porta» → JSON (`value-json`) → `systemd.user.services` in un `nixosSystem` valutato | due porte uguali: il kernel rifiuta | il canale è quello di `lib.ponteggio` |
| VM | un `nixosTest` minimo | passa | WSL qui non ha KVM: 4,5 minuti di avvio emulato, 8 in tutto |

Una prima prova della tabella aperta, con i mondi come valori (`World` in `Type 2` che descrive le
sue richieste come dato comune), funzionava ma toglieva ai teoremi le richieste tipate: un mondo
generico non si divide. Il `data` aperto le tiene.

## 5. Il percorso

1. **La tabella aperta.** Fatta: è in `main` (`#:open` ed `extend` nel nucleo).
   Ne segue una cosa che prima non si poteva: la riga `page` di affresco potrebbe prendere un
   `Program` invece di una `Page` opaca.
2. **Il giro su un pezzo: i servizi utente.** Un termine `Machine` con i servizi e il teorema sulle
   porte; la proiezione verso un modulo NixOS, scritta in un file versionato che un controllo prova
   aggiornato (niente IFD); la riflessione al prompt di banco, che confronta il dichiarato con il vivo.
   Fatti il termine e la proiezione: `lib.rkt` (`Machine`, con nomi e porte distinti), `machine.rkt`,
   `project.rkt` → `machine.json` → `module.nix`; `tests/bottegaos.rkt` prova il file aggiornato, il
   check `machine` del flake costruisce le unità e ci cerca `PORT`. Fatta anche la riflessione:
   `lib/reflect.rkt`, al prompt `(reflect the-machine)` dà i servizi dichiarati che non girano. Confronta
   i nomi, non le porte, e in un verso solo.
3. **La VM.** Fatta: `nix build .#vm -L`, un `nixosTest` che avvia la macchina proiettata, trova i
   servizi con la loro `PORT` e lancia la riflessione con banco dentro la VM (`nil`; fermato `api`,
   solo `api`). Sette minuti senza KVM. **Fuori da
   `nix flake check`**: senza KVM costa otto minuti, quindi si lancia a mano. Rientra nel check
   quando la macchina avrà KVM.
4. **Banco come sessione.** Banco non è la shell di login in `/etc/passwd`: NixOS prepara l'ambiente
   con una shell POSIX, e ssh, scp, rsync, git e tmux lanciano `$SHELL -c`. Il terminale, tmux e la
   porta di un luogo aprono banco; se banco non parte si apre `sh`.
   Fatto: `session.nix` (`nixosModules.session`). Una shell interattiva su un terminale apre banco,
   una volta; tmux lo apre nelle sue finestre. Provato nella VM: la riga battuta su tty1 e quella
   in una finestra di tmux le prende banco. Non provato: la caduta su `sh` se banco non parte.
5. Poi, un pezzo alla volta: altri pezzi del sistema riflessi (processi, montaggi, rete), un tipo
   per ciò che non finisce (servizi, demoni), i contesti come valori (quali gestori ha un
   programma: l'equivalente di `rfork` e `bind`).

## 6. Domande aperte

- **Dove vivono i termini?** File di termini, con lo store di Nix come immagine immutabile?
- **Quali parti del sistema vivo si leggono come termini**, e chi le tiene aggiornate?
- **Il confine con il mondo a testo**: lettori al bordo (B4) per ciò che ha una forma, e il resto?
- **Quanto è veloce il giro** scrivere, controllare, applicare? Bottega impiega meno di un secondo
  e mezzo; `nixos-rebuild` è il collo di bottiglia.
- **Ciò che non finisce.** Il ciclo del REPL sta in Racket, non è un termine; servizi e demoni non
  hanno un tipo.
