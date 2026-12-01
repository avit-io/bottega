#lang racket/base
;; racket ponteggio/compose.rkt DIR [BOTTEGA-URL]: apre la issue di DIR.
;;   DIR/issue.rkt   la richiesta, scritta a mano: (define wants (request …))
;;   DIR/term.rkt    il termine della issue, composto: le dichiarazioni dei repo, lette dai loro
;;                   ponteggio.rkt, la composizione, i teoremi d'ingresso, e needs: il luogo
;;                   presentato come un repo, con l'atterraggio
;;   DIR/flake.nix   la devShell del luogo: bottega.lib.ponteggio su term.rkt; gli strumenti
;;                   che non sono in nixpkgs vengono dai pacchetti dei flake dei repo
;; term.rkt e flake.nix si rigenerano a ogni composizione: non si modificano a mano.
;; Esce con 1 se la issue non si compone: il messaggio dice quale teorema non vale.

(require racket/list racket/string racket/pretty racket/file racket/port racket/system json
         prospettiva/render bottega/core/state)
(provide compose-issue)

(define (data file name) (string->jsexpr (value-json file name)))
(define (field h k) (hash-ref h k))

;; --- dati → forme di prospettiva ---

(define (tool-form t) `(tool ,(field t 'name) (list ,@(field t 'version))))
(define (port p) (if (string? p) (string->number p) p))
(define (environment-form e)
  `(environment (list ,@(map tool-form (field e 'tools)))
                (list ,@(for/list ([s (field e 'services)]) `(service ,(field s 'name) ,(port (field s 'port)))))
                (list ,@(for/list ([s (field e 'secrets)]) `(secret ,(field s 'name))))
                auto))

(define (expand p) (path->complete-path (expand-user-path p)))

;; --- gli errori del mondo: detti per nome, non come tracce di Racket ---

(define (oops fmt . args) (raise-user-error (apply format fmt args)))

(define (branch dir)                                  ; il branch del checkout, se git lo sa
  (define git (find-executable-path "git"))
  (define out (and git (with-output-to-string
                         (λ () (parameterize ([current-error-port (open-output-nowhere)])
                                 (system* git "-C" dir "rev-parse" "--abbrev-ref" "HEAD"))))))
  (define b (and out (string-trim out)))
  (and b (non-empty-string? b) (not (equal? b "HEAD")) b))         ; HEAD: nessun commit, o staccato

(define (declaration r)                               ; il ponteggio.rkt di un repo della richiesta
  (define dir (expand (field r 'path)))
  (define file (build-path dir "ponteggio.rkt"))
  (cond [(not (directory-exists? dir))
         (oops "~a: ~a non esiste" (field r 'name) (field r 'path))]
        [(not (file-exists? file))
         (oops "~a: ~a non ha ponteggio.rkt~a" (field r 'name) (field r 'path)
               (let ([b (branch dir)]) (if b (format " (il checkout è sul branch ~a, la richiesta chiede ~a)" b (field r 'ref)) "")))]
        [else file]))

;; → (values landing converged?): term.rkt e flake.nix sono scritti in dir.
(define (compose-issue dir [bottega "github:avit-io/bottega"])
  (unless (file-exists? (build-path dir "issue.rkt"))
    (oops "~a non ha issue.rkt: la richiesta che apre la issue" dir))
  (define wants (data (build-path dir "issue.rkt") 'wants))
  (define repos (field wants 'repos))
  (define names (for/list ([i (in-naturals 1)] [_ repos]) (string->symbol (format "env-~a" i))))
  (define forms
    (append
     (for*/list ([(r env) (in-parallel repos names)]
                 [f (list `(claim ,env Environment)
                          `(define ,env ,(environment-form (data (declaration r) 'needs))))])
       f)
     `((claim the-issue Issue)
       (define the-issue
         (issue (list ,@(for/list ([r repos] [env names])
                          `(repo ,(field r 'name) ,(field r 'ref) ,(string->symbol (field r 'access)) ,env)))
                (list ,@(map tool-form (field wants 'targets)))))
       (claim ns Namespace)
       (define ns (compose the-issue))
       (claim paths-ok (Distinct-paths ns))
       (define paths-ok auto)
       (claim ports-ok (Distinct-ports ns))
       (define ports-ok auto)
       (claim lands (Lands ns))
       (define lands auto)
       (claim converged Bool)
       (define converged (converged? ns))
       (claim needs Environment)
       (define needs (environment (land ns) (services ns) (secrets-of ns) auto)))))
  (define term (build-path dir "term.rkt"))
  (call-with-output-file term #:exists 'truncate
    (λ (out)
      (displayln "#lang prospettiva" out)
      (displayln "; Il termine della issue, composto da ponteggio/compose.rkt: non si modifica a mano." out)
      (newline out)
      (write '(require ponteggio/lib) out)
      (newline out)
      (for ([f forms]) (newline out) (parameterize ([pretty-print-columns 100]) (pretty-write f out)))))
  (call-with-output-file (build-path dir "flake.nix") #:exists 'truncate
    (λ (out) (write-string (flake bottega repos) out)))
  (values (field (data term 'needs) 'tools) (data term 'converged)))

(define (flake bottega repos)
  (define inputs (for/list ([r repos] [i (in-naturals 1)])
                   (format "  inputs.repo-~a.url = ~s;\n" i (string-append "git+file://" (path->string (expand (field r 'path)))))))
  (define tools (string-join (for/list ([i (in-range 1 (add1 (length repos)))])
                               (format "(inputs.repo-~a.packages.x86_64-linux or { })" i))
                             "\n          // "))
  (string-append
   "# La devShell della issue, composta da ponteggio/compose.rkt: non si modifica a mano.\n"
   "{\n"
   (format "  inputs.bottega.url = ~s;\n" bottega)
   (string-append* inputs)
   "\n  outputs = { bottega, ... }@inputs: {\n"
   "    devShells.x86_64-linux.default = bottega.lib.ponteggio {\n"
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
    (for ([t landing])
      (define v (field t 'version))
      (printf "  ~a ~a\n" (field t 'name) (if (null? v) "qualunque" (string-join (map number->string v) "."))))
    (displayln (if converged? "convergente: si può chiudere" "aperta: i repo non sono ancora all'atterraggio"))))
