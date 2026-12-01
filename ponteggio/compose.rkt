#lang racket/base
;; Compone il luogo di DIR, una issue (ponteggio/ARCHITECTURE.md §6, §7):
;;   DIR/ponteggio.rkt   la issue, scritta a mano in #lang ponteggio: (uses …) e, se servono, i suoi
;;                       vincoli e la proiezione
;;   DIR/lock            i commit fissati, uno per ingresso: si scrive una volta
;;   DIR/mnt/<nome>      i repo, worktree al commit del lock: in scrittura su un branch col nome
;;                       della issue, in lettura staccati
;;   DIR/term            il termine: la issue, i luoghi dei montaggi letti dal loro ponteggio.rkt, la
;;                       composizione, i teoremi d'ingresso, e the-place con l'atterraggio
;;   DIR/landing         le versioni d'atterraggio, una per strumento
;;   DIR/check/<nome>    ok | fail, all'ultima composizione
;;   DIR/status          composed | failed
;;   DIR/.ponteggio/     term.rkt e flake.nix: la devShell del luogo, la proiezione (di default
;;                       bottega.lib.ponteggio) su term.rkt; gli strumenti che non sono in nixpkgs
;;                       vengono dai flake dei repo, al commit del lock
;; Tutto tranne ponteggio.rkt, lock e mnt/ si rigenera a ogni composizione.

(require racket/list racket/string racket/pretty racket/file racket/port racket/system json
         bottega/core/state (only-in bottega/core/primitives version<=?) "read.rkt")
(provide compose-issue git)

(define (field h k [default #f]) (hash-ref h k default))
(define (expand p) (simplify-path (path->complete-path (expand-user-path p))))
(define (oops* fmt . args) (raise-user-error (apply format fmt args)))

;; --- dati → forme di prospettiva ---

(define (place-form p)
  `(place (list ,@(for/list ([i (field p 'inputs '())])
                    `(input ,(field i 'name) ,(field i 'path) ,(field i 'ref) ,(string->symbol (field i 'access)))))
          (list ,@(for/list ([t (field p 'tools '())]) `(tool ,(field t 'name) ,(field t 'version))))
          (list ,@(for/list ([s (field p 'services '())]) `(service ,(field s 'name) ,(port (field s 'port)))))
          (list ,@(for/list ([s (field p 'secrets '())]) `(secret ,(field s 'name))))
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

;; Il ponteggio.rkt di un montaggio. Un repo che non ne ha uno non dichiara niente: la issue dice per
;; lui ciò che serve, finché il repo non lo dice da sé.
(define (declaration dest)
  (define file (build-path dest "ponteggio.rkt"))
  (if (file-exists? file) (read-place file) (hasheq)))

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
  (unless (file-exists? file) (oops* "~a non ha ponteggio.rkt: la issue, con i suoi (uses …)" dir))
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
  (define places
    (for/list ([i inputs] [d dests])
      (define p (declaration d))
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
  (define gen (build-path dir ".ponteggio"))
  (make-directory* gen)
  (define term (build-path gen "term.rkt"))
  (call-with-output-file term #:exists 'truncate
    (λ (out)
      (displayln "#lang prospettiva" out)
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
  (mark! "converged" (if converged? "ok" "fail"))
  (put (build-path dir "landing")
       (string-append* (for/list ([t (field landed 'tools)]) (format "~a ~a\n" (field t 'name) (dotted (field t 'version))))))
  (put (build-path dir "status") "composed\n")
  (put (build-path gen "flake.nix")
       (flake bottega here (for/list ([il lock] [d dests] #:when (file-exists? (build-path d "flake.nix")))
                             (cons (repo-dir (car il)) (cdr il)))))
  (values (field landed 'tools) converged?))

;; repos: (dir . commit) dei montaggi che hanno un flake.nix.
(define (flake bottega here repos)
  (define inputs (for/list ([r repos] [k (in-naturals 1)])
                   (format "  inputs.repo-~a.url = ~s;\n" k (format "git+file://~a?rev=~a" (path->string (car r)) (cdr r)))))
  (define tools (if (null? repos) "{ }"
                    (string-join (for/list ([k (in-range 1 (add1 (length repos)))])
                                   (format "(inputs.repo-~a.packages.x86_64-linux or { })" k))
                                 "\n          // ")))
  (define p (field here 'projection))
  (string-append
   "# La devShell della issue, composta da ponteggio/compose.rkt: non si modifica a mano.\n"
   "{\n"
   (format "  inputs.projection.url = ~s;\n" (if p (field p 'flake) bottega))
   (string-append* inputs)
   "\n  outputs = { projection, ... }@inputs: {\n"
   (format "    devShells.x86_64-linux.default = projection.~a {\n" (if p (field p 'function) "lib.ponteggio"))
   "      file = ./term.rkt;\n"
   ;; ponytail: two repos exporting the same tool: the last one wins, whatever its version.
   (format "      tools = ~a;\n" tools)
   "    };\n"
   "  };\n"
   "}\n"))
