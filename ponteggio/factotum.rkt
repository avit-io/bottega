#lang racket/base
;; Il factotum della issue (ARCHITECTURE.md §7, «Segreti alla factotum»), primo passo: git.
;;   ponteggio factotum DIR      fuori dal luogo: ascolta sul socket della issue, e per un host che la
;;                               issue dichiara chiede le credenziali al git di fuori (gli helper di
;;                               sempre); per gli altri non risponde. Ogni richiesta va in DIR/log.
;;   ponteggio credential AZIONE dentro: il credential.helper di git, che gira la richiesta al socket
;; Il valore passa dal socket al processo git che l'ha chiesto, e basta: nessun file del luogo lo
;; contiene. Quali host: .ponteggio/secrets, righe «NOME HOST», scritte da compose con l'istanza.
;; ponytail: solo `get`; `store` ed `erase` non si girano fuori (gli helper di fuori, come gh, non ne
;; hanno bisogno). Un token scaduto si rinnova fuori.

(require racket/unix-socket racket/string racket/port racket/system racket/file racket/date)
(provide socket-dir read-secrets read-request answer serve credential)

;; Il socket sta fuori, con un percorso corto (un socket unix non passa i ~108 byte), uno per issue.
;; Nel luogo si monta la directory, non il socket: un factotum riavviato si ritrova.
(define (socket-dir name)
  (build-path (or (getenv "XDG_RUNTIME_DIR") (format "/tmp/ponteggio-~a" (or (getenv "USER") "")))
              "ponteggio" name))

;; .ponteggio/secrets → ((nome . host) …)
(define (read-secrets dir)
  (define f (build-path dir ".ponteggio" "secrets"))
  (if (file-exists? f)
      (for/list ([l (file->lines f)] #:when (= (length (string-split l)) 2))
        (define ws (string-split l))
        (cons (car ws) (cadr ws)))
      '()))

;; Il protocollo di git: righe «chiave=valore» fino a una riga vuota.
(define (read-request in)
  (for*/list ([l (in-lines in)] #:break (string=? l "") [m (in-value (regexp-match #rx"^([^=]*)=(.*)$" l))] #:when m)
    (cons (cadr m) (caddr m))))

(define (request->string req) (string-append* (for/list ([kv req]) (format "~a=~a\n" (car kv) (cdr kv)))))

;; La regola, pura: → (values risposta riga-di-log). fill chiede fuori, ed è un argomento così i test
;; non chiamano git.
(define (answer action req secrets fill)
  (define host (cond [(assoc "host" req) => cdr] [else ""]))
  (define declared (for/first ([s secrets] #:when (equal? (cdr s) host)) (car s)))
  (cond [(not (equal? action "get")) (values "" #f)]
        [(not declared) (values "" (format "factotum: git ~a non è dichiarato, niente" host))]
        [else (values (fill req) (format "factotum: ~a per git ~a" declared host))]))

;; Le credenziali di fuori, dagli helper di sempre; senza prompt: se nessuno le ha, niente.
(define (outside-fill req)
  (define git (find-executable-path "git"))
  (define out (open-output-string))
  (define env (environment-variables-copy (current-environment-variables)))
  (environment-variables-set! env #"GIT_TERMINAL_PROMPT" #"0")
  (define ok
    (and git
         (parameterize ([current-output-port out]
                        [current-error-port (open-output-nowhere)]
                        [current-input-port (open-input-string (string-append (request->string req) "\n"))]
                        [current-environment-variables env])
           (system* git "credential" "fill"))))
  (if ok (get-output-string out) ""))

(define (stamp) (parameterize ([date-display-format 'iso-8601]) (date->string (current-date) #t)))

;; Fuori dal luogo: una richiesta per connessione, la prima riga è l'azione.
(define (serve dir name #:fill [fill outside-fill])
  (define sd (socket-dir name))
  (make-directory* sd)
  (define sock (build-path sd "sock"))
  (when (file-exists? sock) (delete-file sock))
  (define listener (unix-socket-listen sock))
  (printf "factotum di ~a: ~a\n" name (string-join (for/list ([s (read-secrets dir)]) (format "~a (git ~a)" (car s) (cdr s))) ", "))
  (let loop ()
    (define-values (in out) (unix-socket-accept listener))
    (thread
     (λ ()
       (define action (string-trim (or (read-line in) "")))
       (define-values (resp log-line) (answer action (read-request in) (read-secrets dir) fill))
       (write-string resp out)
       (close-output-port out)
       (close-input-port in)
       (when log-line
         (define l (format "~a ~a" (stamp) log-line))
         (displayln l)
         (with-output-to-file (build-path dir "log") #:exists 'append (λ () (displayln l))))))
    (loop)))

;; Dentro: git chiama «ponteggio credential get» con la richiesta su stdin. Senza socket (il factotum
;; non gira) non risponde: git va avanti senza credenziali, come con un helper che non sa.
(define (credential action)
  (define sock (getenv "PONTEGGIO_FACTOTUM"))
  (define req (read-request (current-input-port)))
  (when (and sock (equal? action "get"))
    (with-handlers ([exn:fail? void])
      (define-values (in out) (unix-socket-connect sock))
      (write-string (format "~a\n~a\n" action (request->string req)) out)
      (close-output-port out)
      (copy-port in (current-output-port))
      (close-input-port in))))
