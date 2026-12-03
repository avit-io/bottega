#lang racket/base
;; Compone il luogo di DIR, una issue (ponteggio/ARCHITECTURE.md §6, §7):
;;   DIR/ponteggio.rkt   la issue, scritta a mano: un Place (ponteggio/lib.rkt) con i suoi ingressi
;;                       e, se servono, i suoi vincoli e la proiezione
;;   DIR/lock            i commit fissati, uno per ingresso: si scrive una volta
;;   DIR/mnt/<nome>      i repo, worktree al commit del lock: in scrittura su un branch col nome
;;                       della issue, in lettura staccati
;;   DIR/term            il termine: la issue, i luoghi dei montaggi letti dal loro ponteggio.rkt, la
;;                       composizione, i teoremi d'ingresso, e the-place con l'atterraggio
;;   DIR/landing         le versioni d'atterraggio, una per strumento: «nome versione», o «nome»
;;   DIR/check/<nome>    ok | fail, all'ultima composizione
;;   DIR/status          composed | failed
;;   DIR/.ponteggio/     term.rkt, landing e flake.nix: la devShell del luogo. L'istanza (di default
;;                       bottega.lib.cantiere) non vede il termine: legge landing, come chiunque nel
;;                       luogo, e i flake dei repo al commit del lock (ARCHITECTURE.md §4)
;; Un montaggio senza ponteggio.rkt ma con flake.nix: i suoi vincoli li riflette l'istanza (read).
;; Tutto tranne ponteggio.rkt, lock e mnt/ si rigenera a ogni composizione.

(require racket/list racket/string racket/pretty racket/file racket/port racket/system json
         bottega/core/state (only-in bottega/core/primitives version<=?) "read.rkt")
(provide compose-issue git current-reflect current-secret-meaning read-lock)

(define (field h k [default #f]) (hash-ref h k default))
(define (expand p) (simplify-path (path->complete-path (expand-user-path p))))
(define (oops* fmt . args) (raise-user-error (apply format fmt args)))

;; --- dati → forme di prospettiva ---

(define (place-form p)
  `(place (list ,@(for/list ([i (field p 'inputs '())])
                    `(input ,(field i 'name) ,(field i 'path) ,(field i 'ref) ,(string->symbol (field i 'access)))))
          (list ,@(for/list ([t (field p 'tools '())]) `(tool ,(field t 'name) ,(field t 'version))))
          (list ,@(for/list ([s (field p 'services '())]) `(service ,(field s 'name) ,(port (field s 'port)))))
          (list ,@(for/list ([s (field p 'secrets '())]) `(secret ,(field s 'name) ,(if (field s 'confirm) 'true 'false))))
          ,(let ([j (field p 'projection)]) (if j `(just (projection ,(field j 'flake) ,(field j 'function))) 'nothing))
          auto))

(define (port p) (if (string? p) (string->number p) p))

;; --- il mondo: git, il lock, i montaggi ---

;; git -C dir args …: l'uscita, o #f se git fallisce; con #:or-fail, l'errore di git detto per nome.
(define (git dir #:or-fail [what #f] . args)
  (define exe (or (find-executable-path "git") (oops* "git non è nel PATH")))
  (define out (open-output-string))
  (define err (open-output-string))
  (define ok (parameterize ([current-output-port out] [current-error-port err])
               (apply system* exe "-C" dir args)))
  (cond [ok (string-trim (get-output-string out))]
        [what (oops* "~a: ~a" what (string-trim (get-output-string err)))]
        [else #f]))

(define (repo-dir i)                                  ; la directory di un ingresso, che sia un repo
  (define dir (expand (field i 'path)))
  (unless (directory-exists? dir) (oops* "~a: ~a non esiste" (field i 'name) (field i 'path)))
  (git dir "rev-parse" "--git-dir" #:or-fail (format "~a: ~a non è un repo git" (field i 'name) (field i 'path)))
  dir)

;; Il ref diventa un commit: quello del remote se c'è, perché un branch locale può essere indietro.
;; ponytail: fetch best effort; senza rete vale quello che il repo sa già.
(define (resolve i)
  (define dir (repo-dir i))
  (define ref (field i 'ref))
  (git dir "fetch" "--quiet" "origin" ref)
  (or (git dir "rev-parse" "--verify" "--quiet" (format "refs/remotes/origin/~a^{commit}" ref))
      (git dir "rev-parse" "--verify" "--quiet" (format "~a^{commit}" ref))
      (oops* "~a: ~a non è un ref di ~a" (field i 'name) ref (field i 'path))))

;; lock: una riga per ingresso, «nome commit». Rientrare ritrova gli stessi commit.
(define (read-lock file)
  (if (file-exists? file)
      (for/hash ([l (file->lines file)] #:when (non-empty-string? (string-trim l)))
        (define ws (string-split l))
        (values (car ws) (cadr ws)))
      (hash)))

;; mnt/<nome>: un worktree al commit del lock. In scrittura su un branch col nome della issue, da cui
;; nasce la PR; in lettura staccato. Se c'è già, è il lavoro in corso: non si tocca.
(define (mount! i commit mnt branch)
  (define dest (build-path mnt (field i 'name)))
  (unless (directory-exists? dest)
    (define dir (repo-dir i))
    (define d (path->string dest))
    (apply git dir "worktree" "add" "--quiet"
           #:or-fail (format "~a: il worktree in ~a" (field i 'name) d)
           (cond [(equal? (field i 'access) "read-only") (list "--detach" d commit)]
                 [(git dir "rev-parse" "--verify" "--quiet" (string-append "refs/heads/" branch)) (list d branch)]
                 [else (list "-b" branch d commit)])))
  dest)

;; Ciò che dichiara un montaggio: il suo ponteggio.rkt; se non ce l'ha, ciò che l'istanza riflette dal
;; suo flake (reflected: tool → versione); se nemmeno, niente: la issue dice per lui ciò che serve.
(define (declaration dest reflected)
  (define file (build-path dest "ponteggio.rkt"))
  (cond [(file-exists? file) (read-place file)]
        [reflected (hasheq 'tools (for/list ([n (sort (hash-keys reflected) symbol<?)])
                                    (hasheq 'name (symbol->string n) 'version (hash-ref reflected n))))]
        [else (hasheq)]))

;; Il significato dei segreti, dall'istanza: secret : nome → { git = host; } | { ssh = chiave; } |
;; { aws = profilo; } | { kube = nome; } | null.
;; (gen attr (nome …)) → hash nome → (tipo . valore). Un'istanza senza `secret` non dà significato a
;; niente.
(define current-secret-meaning
  (make-parameter
   (λ (gen attr names)
     (define nix (or (find-executable-path "nix") (oops* "nix non è nel PATH: serve a dare un senso ai segreti")))
     (define expr
       (format "let i = (builtins.getFlake ~s).inputs.projection.~a; s = i.secret or (_: null); in builtins.listToAttrs (map (n: { name = n; value = let m = s n; in if m == null then null else m; }) [ ~a])"
               (string-append "path:" (path->string gen)) attr (string-append* (for/list ([n names]) (format "~s " n)))))
     (define out (open-output-string))
     (define err (open-output-string))
     (unless (parameterize ([current-output-port out] [current-error-port err])
               (system* nix "eval" "--json" "--impure" "--expr" expr))
       (oops* "l'istanza non dà un senso ai segreti: ~a" (string-trim (get-output-string err))))
     (for*/hash ([(k v) (string->jsexpr (get-output-string out))]
                 #:when (hash? v)
                 [kind '(git ssh aws kube)]
                 #:when (string? (hash-ref v kind #f)))
       (values (symbol->string k) (cons (symbol->string kind) (hash-ref v kind)))))))

(define (reflects? dest)
  (and (not (file-exists? (build-path dest "ponteggio.rkt"))) (file-exists? (build-path dest "flake.nix"))))

;; read dell'istanza sui montaggi così come sono: il lavoro in corso conta, come per ponteggio.rkt.
;; (gen attr ((nome . percorso) …)) → hash nome → (hasheq tool → versione). L'istanza è quella che
;; fissa il flake della issue. Un parametro, così i test non chiamano nix.
;; Un repo alla volta: un errore di Nix non si cattura dentro Nix (un attributo che manca non è un
;; throw), e un flake che l'istanza non sa leggere non deve fermare gli altri. Quel repo non
;; dichiara niente, e lo si dice.
(define current-reflect
  (make-parameter
   (λ (gen attr repos)
     (define nix (or (find-executable-path "nix") (oops* "nix non è nel PATH: serve a leggere i repo senza ponteggio.rkt")))
     (for*/hash ([r repos]
                 [v (in-value
                     (let ([out (open-output-string)] [err (open-output-string)])
                       (define expr (format "(builtins.getFlake ~s).inputs.projection.~a.read (/. + ~s)"
                                            (string-append "path:" (path->string gen)) attr (path->string (cdr r))))
                       (if (parameterize ([current-output-port out] [current-error-port err])
                             (system* nix "eval" "--json" "--impure" "--expr" expr))
                           (string->jsexpr (get-output-string out))
                           (let ([why (or (for/last ([l (string-split (get-output-string err) "\n")]
                                                     #:when (regexp-match? #rx"error:" l))
                                            (string-trim l))
                                          "errore di nix")])
                             (eprintf "~a: l'istanza non sa leggere il suo flake, non dichiara niente (~a)\n" (car r) why)
                             #f))))]
                 #:when v)
       (values (car r) v)))))

(define (dotted v) (if (equal? v "") "qualunque" v))

;; Perché un teorema d'ingresso non vale, dai dati: lo stesso giudizio del kernel, detto con i nomi.
(define (explain theorem here places)
  (define named (for/list ([i (field here 'inputs)] [p places]) (cons i p)))
  (define all-tools (append (append-map (λ (ip) (field (cdr ip) 'tools '())) named) (field here 'tools)))
  (define (top name) (for/fold ([v ""]) ([t all-tools] #:when (equal? (field t 'name) name))
                       (if (version<=? v (field t 'version)) (field t 'version) v)))
  (case theorem
    [(lands)
     (string-join
      (for*/list ([ip named] #:when (equal? (field (car ip) 'access) "read-only")
                  [t (field (cdr ip) 'tools '())] #:unless (version<=? (top (field t 'name)) (field t 'version)))
        (format "~a si legge soltanto e dichiara ~a ~a, ma l'atterraggio è ~a: o si monta in scrittura, o erano due issue"
                (field (car ip) 'name) (field t 'name) (dotted (field t 'version)) (top (field t 'name))))
      "; ")]
    [(ports)
     (define owned (append (for*/list ([ip named] [s (field (cdr ip) 'services '())]) (list (port (field s 'port)) (field s 'name) (field (car ip) 'name)))
                           (for/list ([s (field here 'services)]) (list (port (field s 'port)) (field s 'name) "la issue"))))
     (string-join
      (for/list ([g (group-by car owned)] #:when (> (length g) 1))
        (format "porta ~a: ~a" (caar g) (string-join (for/list ([o g]) (format "~a (~a)" (cadr o) (caddr o))) ", ")))
      "; ")]
    [else #f]))

;; --- la composizione ---

(define (put file s) (call-with-output-file file #:exists 'truncate (λ (out) (write-string s out))))

;; → (values landing converged?): i file del §7 sono scritti in dir.
(define (compose-issue dir* [bottega "github:avit-io/bottega"])
  (define dir (expand dir*))
  (define file (build-path dir "ponteggio.rkt"))
  (unless (file-exists? file) (oops* "~a non ha ponteggio.rkt: la issue, con i suoi ingressi" dir))
  (define here (read-place file))
  (define inputs (field here 'inputs))
  (when (null? inputs)
    (oops* "~a non ha ingressi: è un luogo come un repo, e la sua devShell la fa il suo flake.nix" dir))
  (define issue-name (let-values ([(_ n __) (split-path dir)]) (path->string n)))
  ;; il lock: i commit che mancano si risolvono, gli altri restano
  (define old (read-lock (build-path dir "lock")))
  (define lock (for/list ([i inputs]) (cons i (hash-ref old (field i 'name) (λ () (resolve i))))))
  (put (build-path dir "lock") (string-append* (for/list ([il lock]) (format "~a ~a\n" (field (car il) 'name) (cdr il)))))
  ;; i montaggi, e ciò che dichiarano
  (define mnt (build-path dir "mnt"))
  (make-directory* mnt)
  (define dests (for/list ([il lock]) (mount! (car il) (cdr il) mnt issue-name)))
  ;; la devShell dipende solo dal lock e dall'istanza: si scrive prima di unificare, e read usa
  ;; l'istanza che fissa
  (define gen (build-path dir ".ponteggio"))
  (make-directory* gen)
  (define proj (field here 'projection))
  (define attr (if proj (field proj 'function) "lib.cantiere"))
  (define (flake! unreadable)
    (put (build-path gen "flake.nix")
         (flake (if proj (field proj 'flake) bottega) attr
                (for/list ([il lock] [d dests] #:when (file-exists? (build-path d "flake.nix"))
                                               #:unless (member (field (car il) 'name) unreadable))
                  (list (field (car il) 'name) (repo-dir (car il)) (cdr il))))))
  (flake! '())
  (define to-reflect (for/list ([i inputs] [d dests] #:when (reflects? d)) (cons (field i 'name) d)))
  (define reflected (if (null? to-reflect) (hash) ((current-reflect) gen attr to-reflect)))
  ;; un repo che l'istanza non sa leggere resta fuori anche dalla devShell: lo romperebbe
  (define unreadable (for/list ([r to-reflect] #:unless (hash-has-key? reflected (car r))) (car r)))
  (unless (null? unreadable) (flake! unreadable))
  (define places
    (for/list ([i inputs] [d dests])
      (define p (declaration d (hash-ref reflected (field i 'name) #f)))
      (unless (null? (field p 'inputs '()))
        (oops* "~a: solo una issue ha ingressi, e ~a ne ha" (field i 'name) (field i 'name)))
      p))
  (define names (for/list ([k (in-naturals 1)] [_ places]) (string->symbol (format "input-~a" k))))
  (define forms
    (append
     `((claim here Place)
       (define here ,(place-form here)))
     (append* (for/list ([n names] [p places]) `((claim ,n Place) (define ,n ,(place-form p)))))
     `((claim ns Namespace)
       (define ns (enter here (list ,@names)))
       (claim paths-ok (Distinct-paths ns))
       (define paths-ok auto)
       (claim ports-ok (Distinct-ports ns))
       (define ports-ok auto)
       (claim lands (Lands ns))
       (define lands auto)
       (claim converged Bool)
       (define converged (converged? ns))
       (claim the-place Place)
       (define the-place (place (list) (land ns) (services ns) (secrets-of ns) nothing auto)))))
  (define term (build-path gen "term.rkt"))
  (call-with-output-file term #:exists 'truncate
    (λ (out)
      (displayln "#lang bottega" out)
      (displayln "; Il termine della issue, composto da ponteggio/compose.rkt: non si modifica a mano." out)
      (newline out)
      (write '(require ponteggio/lib) out)
      (newline out)
      (for ([f forms]) (newline out) (parameterize ([pretty-print-columns 100]) (pretty-write f out)))))
  (unless (link-exists? (build-path dir "term")) (make-file-or-directory-link ".ponteggio/term.rkt" (build-path dir "term")))
  ;; check/: un file per teorema
  (define check (build-path dir "check"))
  (when (directory-exists? check) (delete-directory/files check))
  (make-directory* check)
  (define (mark! name v) (put (build-path check name) (string-append v "\n")))
  (define landed
    (with-handlers ([exn:fail:bottega?
                     (λ (e)
                       (define m (exn-message e))
                       (define failed (cond [(regexp-match? #px"\\blands:" m) 'lands]
                                            [(regexp-match? #rx"ports-ok" m) 'ports]
                                            [(regexp-match? #rx"paths-ok" m) 'paths]
                                            [else #f]))
                       (when failed (mark! (symbol->string failed) "fail"))
                       (put (build-path dir "status") "failed\n")
                       (define why (and failed (explain failed here places)))
                       (if (and why (non-empty-string? why)) (oops* "~a" why) (raise e)))])
      (read-place term)))
  (define converged? (read-value term 'converged))
  (for ([t '("paths" "ports" "lands")]) (mark! t "ok"))
  ;; check/converged: e, se no, perché: un repo in scrittura che dichiara meno dell'atterraggio
  (define top (for/hash ([t (field landed 'tools)]) (values (field t 'name) (field t 'version))))
  (define behind
    (for*/list ([(i p) (in-parallel inputs places)] #:unless (equal? (field i 'access) "read-only")
                [t (field p 'tools '())]
                #:unless (version<=? (hash-ref top (field t 'name) "") (field t 'version)))
      (format "~a dichiara ~a ~a, l'atterraggio è ~a\n" (field i 'name) (field t 'name) (dotted (field t 'version))
              (hash-ref top (field t 'name)))))
  (put (build-path check "converged") (string-append* (if converged? "ok\n" "fail\n") behind))
  ;; landing: quello che l'istanza legge, nel flake e alla radice (un link, come term)
  (put (build-path gen "landing")
       (string-append* (for/list ([t (field landed 'tools)])
                         (string-append (string-trim (format "~a ~a" (field t 'name) (field t 'version))) "\n"))))
  (define link (build-path dir "landing"))
  (when (and (file-exists? link) (not (link-exists? link))) (delete-file link))   ; una issue di prima
  (unless (link-exists? link) (make-file-or-directory-link ".ponteggio/landing" link))
  ;; secrets: che cosa vuol dire ogni segreto dichiarato, per l'istanza; il factotum legge questo
  ;; lo stesso segreto dichiarato da più luoghi: uno solo, e chiede conferma se uno la chiede
  (define declared (field landed 'secrets '()))
  (define secret-names (remove-duplicates (for/list ([s declared]) (field s 'name))))
  (define (confirm? n) (for/or ([s declared]) (and (equal? (field s 'name) n) (field s 'confirm))))
  (define meaning (if (null? secret-names) (hash) ((current-secret-meaning) gen attr secret-names)))
  (for ([n secret-names] #:unless (hash-ref meaning n #f))
    (eprintf "~a: l'istanza non gli dà un significato, nel luogo non esiste\n" n))
  (put (build-path gen "secrets")
       (string-append* (for/list ([n secret-names] #:when (hash-ref meaning n #f)) (format "~a ~a ~a~a\n" n (car (hash-ref meaning n)) (cdr (hash-ref meaning n)) (if (confirm? n) " confirm" "")))))
  (put (build-path dir "status") "composed\n")
  (values (field landed 'tools) converged?))

;; repos: (nome dir commit) dei montaggi che hanno un flake.nix. L'istanza riceve i repo come flake
;; (nome → flake) e landing come testo: il termine resta qui.
(define (flake url attr repos)
  (string-append
   "# La devShell della issue, composta da ponteggio/compose.rkt: non si modifica a mano.\n"
   "{\n"
   (format "  inputs.projection.url = ~s;\n" url)
   (string-append* (for/list ([r repos] [k (in-naturals 1)])
                     (format "  inputs.repo-~a.url = ~s;\n" k (format "git+file://~a?rev=~a" (path->string (cadr r)) (caddr r)))))
   "\n  outputs = { projection, ... }@inputs: {\n"
   (format "    devShells.x86_64-linux.default = projection.~a.env {\n" attr)
   (format "      repos = { ~a};\n" (string-append* (for/list ([r repos] [k (in-naturals 1)]) (format "~s = inputs.repo-~a; " (car r) k))))
   "      landing = builtins.readFile ./landing;\n"
   "    };\n"
   "  };\n"
   "}\n"))
