#lang racket/base
;; racket ponteggio/compose.rkt DIR [BOTTEGA-URL]: compone il luogo di DIR, una issue.
;;   DIR/ponteggio.rkt  la issue, scritta a mano in #lang ponteggio: (uses …) e, se servono, i suoi
;;                      vincoli e la proiezione
;;   DIR/term.rkt       il termine, composto: la issue, i luoghi dei suoi ingressi letti dai loro
;;                      ponteggio.rkt, la composizione, i teoremi d'ingresso, e the-place: il luogo
;;                      con l'atterraggio, presentato come un repo
;;   DIR/flake.nix      la devShell del luogo: la proiezione (di default bottega.lib.ponteggio) su
;;                      term.rkt; gli strumenti che non sono in nixpkgs vengono dai flake dei repo
;; term.rkt e flake.nix si rigenerano a ogni composizione: non si modificano a mano.
;; Esce con 1 se la issue non si compone, e dice perché con i nomi degli strumenti e dei repo.

(require racket/list racket/string racket/pretty racket/file racket/port racket/system json
         bottega/core/state (only-in bottega/core/primitives version<=?) "read.rkt")
(provide compose-issue)

(define (field h k [default #f]) (hash-ref h k default))
(define (expand p) (path->complete-path (expand-user-path p)))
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

;; --- gli errori del mondo: detti per nome ---

(define (branch dir)                                  ; il branch del checkout, se git lo sa
  (define git (find-executable-path "git"))
  (define out (and git (with-output-to-string
                         (λ () (parameterize ([current-error-port (open-output-nowhere)])
                                 (system* git "-C" dir "rev-parse" "--abbrev-ref" "HEAD"))))))
  (define b (and out (string-trim out)))
  (and b (non-empty-string? b) (not (equal? b "HEAD")) b))         ; HEAD: nessun commit, o staccato

(define (declaration i)                               ; il ponteggio.rkt di un ingresso
  (define dir (expand (field i 'path)))
  (define file (build-path dir "ponteggio.rkt"))
  (cond [(not (directory-exists? dir))
         (oops* "~a: ~a non esiste" (field i 'name) (field i 'path))]
        [(not (file-exists? file))
         (oops* "~a: ~a non ha ponteggio.rkt~a" (field i 'name) (field i 'path)
                (let ([b (branch dir)]) (if b (format " (il checkout è sul branch ~a, la issue chiede ~a)" b (field i 'ref)) "")))]
        [else file]))

(define (dotted v) (if (equal? v "") "qualunque" v))

;; Perché un teorema d'ingresso non vale, dai dati: lo stesso giudizio del kernel, detto con i nomi.
(define (explain theorem here places)
  (define named (for/list ([i (field here 'inputs)] [p places]) (cons i p)))
  (define all-tools (append (append-map (λ (ip) (field (cdr ip) 'tools)) named) (field here 'tools)))
  (define (top name) (for/fold ([v ""]) ([t all-tools] #:when (equal? (field t 'name) name))
                       (if (version<=? v (field t 'version)) (field t 'version) v)))
  (case theorem
    [(lands)
     (string-join
      (for*/list ([ip named] #:when (equal? (field (car ip) 'access) "read-only")
                  [t (field (cdr ip) 'tools)] #:unless (version<=? (top (field t 'name)) (field t 'version)))
        (format "~a si legge soltanto e dichiara ~a ~a, ma l'atterraggio è ~a: o si monta in scrittura, o erano due issue"
                (field (car ip) 'name) (field t 'name) (dotted (field t 'version)) (top (field t 'name))))
      "; ")]
    [(ports)
     (define owned (append (for*/list ([ip named] [s (field (cdr ip) 'services)]) (list (port (field s 'port)) (field s 'name) (field (car ip) 'name)))
                           (for/list ([s (field here 'services)]) (list (port (field s 'port)) (field s 'name) "la issue"))))
     (string-join
      (for/list ([g (group-by car owned)] #:when (> (length g) 1))
        (format "porta ~a: ~a" (caar g) (string-join (for/list ([o g]) (format "~a (~a)" (cadr o) (caddr o))) ", ")))
      "; ")]
    [else #f]))

;; --- la composizione ---

;; → (values landing converged?): term.rkt e flake.nix sono scritti in dir.
(define (compose-issue dir [bottega "github:avit-io/bottega"])
  (define file (build-path dir "ponteggio.rkt"))
  (unless (file-exists? file) (oops* "~a non ha ponteggio.rkt: la issue, con i suoi (uses …)" dir))
  (define here (read-place file))
  (when (null? (field here 'inputs))
    (oops* "~a non ha ingressi: è un luogo come un repo, e la sua devShell la fa il suo flake.nix" dir))
  (define places
    (for/list ([i (field here 'inputs)])
      (define p (read-place (declaration i)))
      (unless (null? (field p 'inputs))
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
  (define term (build-path dir "term.rkt"))
  (call-with-output-file term #:exists 'truncate
    (λ (out)
      (displayln "#lang prospettiva" out)
      (displayln "; Il termine della issue, composto da ponteggio/compose.rkt: non si modifica a mano." out)
      (newline out)
      (write '(require ponteggio/lib) out)
      (newline out)
      (for ([f forms]) (newline out) (parameterize ([pretty-print-columns 100]) (pretty-write f out)))))
  (define landed
    (with-handlers ([exn:fail:bottega?
                     (λ (e)
                       (define m (exn-message e))
                       (define why (cond [(regexp-match? #px"\\blands:" m) (explain 'lands here places)]
                                         [(regexp-match? #rx"ports-ok" m) (explain 'ports here places)]
                                         [else #f]))
                       (if (and why (non-empty-string? why)) (oops* "~a" why) (raise e)))])
      (read-place term)))
  (call-with-output-file (build-path dir "flake.nix") #:exists 'truncate
    (λ (out) (write-string (flake bottega here) out)))
  (values (field landed 'tools) (read-value term (quote converged))))

(define (flake bottega here)
  (define inputs (for/list ([i (field here 'inputs)] [k (in-naturals 1)])
                   (format "  inputs.repo-~a.url = ~s;\n" k (string-append "git+file://" (path->string (expand (field i 'path)))))))
  (define tools (string-join (for/list ([k (in-range 1 (add1 (length inputs)))])
                               (format "(inputs.repo-~a.packages.x86_64-linux or { })" k))
                             "\n          // "))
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

(module+ main
  (define args (current-command-line-arguments))
  (define dir (expand (vector-ref args 0)))
  (with-handlers ([(λ (e) (or (exn:fail:bottega? e) (exn:fail:user? e)))
                   (λ (e) (eprintf "non si compone: ~a\n" (exn-message e)) (exit 1))])
    (define-values (landing converged?) (if (> (vector-length args) 1) (compose-issue dir (vector-ref args 1)) (compose-issue dir)))
    (printf "composta: ~a\n" (path->string (build-path dir "term.rkt")))
    (for ([t landing]) (printf "  ~a ~a\n" (field t 'name) (dotted (field t 'version))))
    (displayln (if converged? "convergente: si può chiudere" "aperta: i repo non sono ancora all'atterraggio"))))
