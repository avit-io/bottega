#lang racket/base
;; Il factotum della issue (ARCHITECTURE.md §7, «Segreti alla factotum»): git e ssh.
;;   ponteggio factotum DIR      fuori dal luogo: due socket nella directory della issue, e una regola
;;                               sola, risponde soltanto per i segreti che la issue dichiara
;;     sock                      git: per un host dichiarato chiede le credenziali al git di fuori
;;                               (gli helper di sempre); per gli altri non risponde
;;     agent                     ssh: un agent di confine davanti a quello di fuori. Fa vedere e
;;                               firmare solo le chiavi dichiarate, rifiuta il resto (aggiungere,
;;                               togliere, bloccare); la chiave privata non entra mai nel luogo
;;   ponteggio credential AZIONE dentro: il credential.helper di git, che gira la richiesta al socket
;; Ogni uso, dato o rifiutato, va in DIR/log; il valore mai. Quali segreti: .ponteggio/secrets, righe
;; «NOME git HOST» o «NOME ssh CHIAVE» (~/.ssh/CHIAVE.pub), scritte da compose con l'istanza.
;; ponytail: git solo `get`; `store` ed `erase` non si girano fuori (gli helper di fuori, come gh, non
;; ne hanno bisogno). Un token scaduto si rinnova fuori.

(require racket/unix-socket racket/string racket/port racket/system racket/file racket/date net/base64)
(provide socket-dir read-secrets read-request answer serve credential
         current-key-dir declared-keys agent-session)

;; Il socket sta fuori, con un percorso corto (un socket unix non passa i ~108 byte), uno per issue.
;; Nel luogo si monta la directory, non i socket: un factotum riavviato si ritrova.
(define (socket-dir name)
  (build-path (or (getenv "XDG_RUNTIME_DIR") (format "/tmp/ponteggio-~a" (or (getenv "USER") "")))
              "ponteggio" name))

;; .ponteggio/secrets → ((nome tipo valore) …), tipo "git" o "ssh"
(define (read-secrets dir)
  (define f (build-path dir ".ponteggio" "secrets"))
  (if (file-exists? f)
      (for/list ([l (file->lines f)] #:when (= (length (string-split l)) 3))
        (string-split l))
      '()))

(define (of-kind kind secrets) (filter (λ (s) (equal? (cadr s) kind)) secrets))

(define (stamp) (parameterize ([date-display-format 'iso-8601]) (date->string (current-date) #t)))

;; --- git: credential.helper ---

;; Il protocollo di git: righe «chiave=valore» fino a una riga vuota.
(define (read-request in)
  (for*/list ([l (in-lines in)] #:break (string=? l "") [m (in-value (regexp-match #rx"^([^=]*)=(.*)$" l))] #:when m)
    (cons (cadr m) (caddr m))))

(define (request->string req) (string-append* (for/list ([kv req]) (format "~a=~a\n" (car kv) (cdr kv)))))

;; La regola, pura: → (values risposta riga-di-log). fill chiede fuori, ed è un argomento così i test
;; non chiamano git.
(define (answer action req secrets fill)
  (define host (cond [(assoc "host" req) => cdr] [else ""]))
  (define declared (for/first ([s (of-kind "git" secrets)] #:when (equal? (caddr s) host)) (car s)))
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

;; --- ssh: l'agent di confine ---
;; Il protocollo dell'agent: messaggi «uint32 lunghezza, byte tipo, corpo»; dentro, le stringhe sono
;; «uint32 lunghezza, byte». 11 chiedi le chiavi → 12 eccole; 13 firma → 14 firma; 27 estensione;
;; 5 fallimento.

(define (u32 n) (integer->integer-bytes n 4 #f #t))
(define (ssh-string bs) (bytes-append (u32 (bytes-length bs)) bs))
(define (read-framed in)                              ; un messaggio, o una stringa: stessa cornice
  (define h (read-bytes 4 in))
  (and (bytes? h) (= 4 (bytes-length h))
       (let* ([n (integer-bytes->integer h #f #t)] [b (read-bytes n in)])
         (cond [(zero? n) #""] [(and (bytes? b) (= n (bytes-length b))) b] [else #f]))))
(define (write-framed out body) (write-bytes (ssh-string body) out) (flush-output out))
(define failure (bytes 5))

(define current-key-dir (make-parameter (build-path (find-system-path 'home-dir) ".ssh")))

;; Le chiavi dichiarate, ((nome . blob) …): il blob è la seconda parola del .pub, in base64. Una
;; chiave senza .pub non si può riconoscere, quindi non esiste.
(define (declared-keys secrets)
  (for*/list ([s (of-kind "ssh" secrets)]
              [f (in-value (build-path (current-key-dir) (string-append (caddr s) ".pub")))]
              #:when (file-exists? f)
              [ws (in-value (string-split (file->string f)))]
              #:when (>= (length ws) 2))
    (cons (car s) (base64-decode (string->bytes/utf-8 (cadr ws))))))

(define (identities body)                             ; 12 → ((blob . commento) …)
  (define in (open-input-bytes (subbytes body 1)))
  (define n (integer-bytes->integer (read-bytes 4 in) #f #t))
  (for/list ([_ (in-range n)]) (let* ([b (read-framed in)] [c (read-framed in)]) (cons b c))))

(define (identities-answer ids)
  (apply bytes-append (bytes 12) (u32 (length ids))
         (for/list ([i ids]) (bytes-append (ssh-string (car i)) (ssh-string (cdr i))))))

;; Una connessione dal luogo. upstream: → (values in out) verso l'agent di fuori, o (values #f #f).
(define (agent-session in out keys upstream log!)
  (define-values (ain aout) (upstream))
  (define (ask msg) (if aout (begin (write-framed aout msg) (or (read-framed ain) failure)) failure))
  (define (key-of blob) (for/first ([k keys] #:when (equal? (cdr k) blob)) (car k)))
  (let loop ()
    (define msg (read-framed in))
    (when (and msg (positive? (bytes-length msg)))
      (write-framed
       out
       (case (bytes-ref msg 0)
         [(11) (define r (ask msg))
               (if (= (bytes-ref r 0) 12)
                   (identities-answer (filter (λ (i) (key-of (car i))) (identities r)))
                   r)]
         [(13) (define k (key-of (read-framed (open-input-bytes (subbytes msg 1)))))
               (cond [k (log! (format "factotum: ~a firma per ssh" k)) (ask msg)]
                     [else (log! "factotum: ssh, una chiave non dichiarata, niente") failure])]
         ;; session-bind lega la firma all'host: lo si lascia passare, all'agent di fuori serve
         [(27) (if (equal? (read-framed (open-input-bytes (subbytes msg 1))) #"session-bind@openssh.com")
                   (ask msg)
                   failure)]
         [else (log! (format "factotum: ssh, richiesta ~a rifiutata" (bytes-ref msg 0))) failure]))
      (loop)))
  (when aout (close-output-port aout) (close-input-port ain)))

(define (outside-agent)
  (define p (getenv "SSH_AUTH_SOCK"))
  (if p
      (with-handlers ([exn:fail? (λ (_) (values #f #f))]) (unix-socket-connect p))
      (values #f #f)))

;; --- il servizio ---

(define (listen sd file)
  (define sock (build-path sd file))
  (when (or (file-exists? sock) (link-exists? sock)) (delete-file sock))
  (unix-socket-listen sock))

(define (accept-loop listener handle)
  (let loop ()
    (define-values (in out) (unix-socket-accept listener))
    (thread (λ () (with-handlers ([exn:fail? void]) (handle in out)) (close-output-port out) (close-input-port in)))
    (loop)))

;; Fuori dal luogo: git (una richiesta per connessione, la prima riga è l'azione) e ssh.
(define (serve dir name #:fill [fill outside-fill] #:upstream [upstream outside-agent])
  (define sd (socket-dir name))
  (make-directory* sd)
  (define (log! line)
    (define l (format "~a ~a" (stamp) line))
    (displayln l)
    (with-output-to-file (build-path dir "log") #:exists 'append (λ () (displayln l))))
  (define git-listener (listen sd "sock"))
  (define agent-listener (listen sd "agent"))
  (printf "factotum di ~a: ~a\n" name
          (string-join (for/list ([s (read-secrets dir)]) (format "~a (~a ~a)" (car s) (cadr s) (caddr s))) ", "))
  (thread (λ () (accept-loop agent-listener
                             (λ (in out) (agent-session in out (declared-keys (read-secrets dir)) upstream log!)))))
  (accept-loop git-listener
               (λ (in out)
                 (define action (string-trim (or (read-line in) "")))
                 (define-values (resp log-line) (answer action (read-request in) (read-secrets dir) fill))
                 (write-string resp out)
                 (when log-line (log! log-line)))))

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
