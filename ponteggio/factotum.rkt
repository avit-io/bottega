#lang racket/base
;; Il factotum della issue (ARCHITECTURE.md §7, «Segreti alla factotum»): git, ssh, aws, kube.
;;   ponteggio factotum DIR      fuori dal luogo: due socket nella directory della issue, e una regola
;;                               sola, risponde soltanto per i segreti che la issue dichiara
;;     sock                      git: per un host dichiarato chiede le credenziali al git di fuori
;;                               (gli helper di sempre); per gli altri non risponde. Sullo stesso
;;                               socket, aws: per un profilo dichiarato le credenziali di fuori
;;                               (aws configure export-credentials), nel formato di credential_process;
;;                               kube: per un kubeconfig dichiarato un ExecCredential, dalle sue
;;                               credenziali di fuori (un exec eseguito fuori, un token, un certificato)
;;     agent                     ssh: un agent di confine davanti a quello di fuori. Fa vedere e
;;                               firmare solo le chiavi dichiarate, rifiuta il resto (aggiungere,
;;                               togliere, bloccare); la chiave privata non entra mai nel luogo
;;   ponteggio credential AZIONE dentro: il credential.helper di git, che gira la richiesta al socket
;;   ponteggio aws PROFILO       dentro: il credential_process di aws, scritto nel ~/.aws/config del luogo
;;   ponteggio kube NOME         dentro: il plugin exec degli utenti del ~/.kube/config del luogo
;; Ogni uso, dato o rifiutato, va in DIR/log; il valore mai. Quali segreti: .ponteggio/secrets, righe
;; «NOME git HOST», «NOME ssh CHIAVE» (~/.ssh/CHIAVE.pub), «NOME aws PROFILO» o «NOME kube K» (vedi
;; kube-source), scritte da compose
;; con l'istanza; con
;; «confirm» in fondo, il factotum chiede un sì nella sua finestra, fuori dal luogo, prima di ogni uso
;; (o una volta per la sessione). Dal luogo non si può rispondere: il terminale è fuori.
;; ponytail: git solo `get`; `store` ed `erase` non si girano fuori (gli helper di fuori, come gh, non
;; ne hanno bisogno). Un token scaduto si rinnova fuori.

(require racket/unix-socket racket/string racket/port racket/system racket/file racket/date net/base64 json)
(provide socket-dir read-secrets read-request answer answer-named serve credential named-credentials
         kube-source kube-view exec-credential
         current-key-dir declared-keys agent-session make-confirm)

;; Il socket sta fuori, con un percorso corto (un socket unix non passa i ~108 byte), uno per issue.
;; Nel luogo si monta la directory, non i socket: un factotum riavviato si ritrova.
(define (socket-dir name)
  (build-path (or (getenv "XDG_RUNTIME_DIR") (format "/tmp/ponteggio-~a" (or (getenv "USER") "")))
              "ponteggio" name))

;; .ponteggio/secrets → ((nome tipo valore ["confirm"]) …), tipo "git" o "ssh"
(define (read-secrets dir)
  (define f (build-path dir ".ponteggio" "secrets"))
  (if (file-exists? f)
      (for/list ([l (file->lines f)] #:when (memv (length (string-split l)) '(3 4)))
        (string-split l))
      '()))

(define (confirm? s) (and (= (length s) 4) (equal? (list-ref s 3) "confirm")))

;; --- la conferma ---
;; ask: (nome che-cosa) → 'once | 'session | 'no. make-confirm ne fa (nome che-cosa) → #f, o come
;; è stato detto sì: ricorda i sì per la sessione (la vita del factotum), e fa una domanda alla volta.
(define (make-confirm ask)
  (define session (make-hash))
  (define one-at-a-time (make-semaphore 1))
  (λ (name what)
    (call-with-semaphore
     one-at-a-time
     (λ ()
       (cond [(hash-ref session name #f) "già confermato per la sessione"]
             [else (case (ask name what)
                     [(session) (hash-set! session name #t) "confermato per la sessione"]
                     [(once) "confermato"]
                     [else #f])])))))

;; Nella finestra del factotum: avvisa la sessione tmux, chiede, aspetta un minuto; il silenzio è no.
(define (terminal-ask issue)
  (λ (name what)
    (define tmux (and (getenv "TMUX") (find-executable-path "tmux")))
    (when tmux
      (system* tmux "display-message" "-t" (string-append "=" issue)
               (format "factotum: ~a (~a) chiede conferma, nella finestra factotum" name what)))
    (printf "\a~a (~a): s = sì, questa volta · t = sì, per la sessione · altro = no › " name what)
    (flush-output)
    (define l (sync/timeout 60 (read-line-evt (current-input-port) 'any)))
    (newline)
    (cond [(equal? l "s") 'once] [(equal? l "t") 'session] [else 'no])))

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
(define (answer action req secrets fill #:confirm [ok? (λ _ "")])
  (define host (cond [(assoc "host" req) => cdr] [else ""]))
  (define s (for/first ([s (of-kind "git" secrets)] #:when (equal? (caddr s) host)) s))
  (define how (and s (if (confirm? s) (ok? (car s) (format "git ~a" host)) "")))
  (cond [(not (equal? action "get")) (values "" #f)]
        [(not s) (values "" (format "factotum: git ~a non è dichiarato, niente" host))]
        [(not how) (values "" (format "factotum: ~a per git ~a non confermato, niente" (car s) host))]
        [else (values (fill req) (format "factotum: ~a per git ~a~a" (car s) host
                                         (if (equal? how "") "" (string-append ", " how))))]))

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

;; --- aws: credential_process ---

;; La regola per aws e kube, pura come answer: un segreto del tipo kind col valore v, se dichiarato
;; (e confermato) → (values (get v) riga-di-log). get chiede fuori.
(define (answer-named kind v secrets get #:confirm [ok? (λ _ "")])
  (define s (for/first ([s (of-kind kind secrets)] #:when (equal? (caddr s) v)) s))
  (define how (and s (if (confirm? s) (ok? (car s) (format "~a ~a" kind v)) "")))
  (cond [(not s) (values "" (format "factotum: ~a ~a non è dichiarato, niente" kind v))]
        [(not how) (values "" (format "factotum: ~a per ~a ~a non confermato, niente" (car s) kind v))]
        [else (values (get v) (format "factotum: ~a per ~a ~a~a" (car s) kind v
                                      (if (equal? how "") "" (string-append ", " how))))]))

;; Le credenziali di fuori, per i profili di sempre (chiavi, SSO, ruoli): l'AWS CLI di fuori le sa
;; risolvere tutte, e le dà già nel formato di credential_process. Se non può, niente.
(define (outside-export profile)
  (define aws (find-executable-path "aws"))
  (define out (open-output-string))
  (define ok (and aws (parameterize ([current-output-port out] [current-error-port (open-output-nowhere)])
                        (system* aws "configure" "export-credentials" "--profile" profile "--format" "process"))))
  (if ok (get-output-string out) ""))

;; --- kube: il plugin exec ---

;; Dove sta un kubeconfig di nome K, fuori: ~/.kube/K.config col suo contesto corrente (un file per
;; cluster), o il contesto K di ~/.kube/config. → (values file contesto-o-#f)
(define (kube-source k)
  (define dir (build-path (find-system-path 'home-dir) ".kube"))
  (define own (build-path dir (string-append k ".config")))
  (if (file-exists? own) (values own #f) (values (build-path dir "config") k)))

;; Il pezzo di kubeconfig che serve a K, con i file inclusi (CA, certificati): un jsexpr, o #f.
(define (kube-view k)
  (define kubectl (find-executable-path "kubectl"))
  (define-values (file context) (kube-source k))
  (define out (open-output-string))
  (define env (environment-variables-copy (current-environment-variables)))
  (environment-variables-set! env #"KUBECONFIG" (path->bytes file))
  (and kubectl (file-exists? file)
       (parameterize ([current-output-port out] [current-error-port (open-output-nowhere)]
                      [current-environment-variables env])
         (apply system* kubectl "config" "view" "--raw" "--minify" "--flatten" "-o" "json"
                (if context (list "--context" context) '())))
       (with-handlers ([exn:fail? (λ (_) #f)]) (string->jsexpr (get-output-string out)))))

;; L'utente di fuori come ExecCredential: un exec si esegue (run: comando argomenti env → testo), un
;; token o un certificato si impacchettano. Altro (auth-provider) non si sa dare: "".
(define (exec-credential user run)
  (define (field k) (hash-ref user k #f))
  (define (pem k) (and (field k) (bytes->string/utf-8 (base64-decode (string->bytes/utf-8 (field k))))))
  (cond
    [(field 'exec)
     => (λ (e) (run (hash-ref e 'command)
                    (or (hash-ref e 'args #f) '())
                    (for/list ([v (or (hash-ref e 'env #f) '())]) (cons (hash-ref v 'name) (hash-ref v 'value)))))]
    [(or (field 'token) (field 'client-certificate-data))
     (jsexpr->string
      (hasheq 'apiVersion "client.authentication.k8s.io/v1beta1" 'kind "ExecCredential"
              'status (for/hasheq ([kv (list (cons 'token (field 'token))
                                             (cons 'clientCertificateData (pem 'client-certificate-data))
                                             (cons 'clientKeyData (pem 'client-key-data)))]
                                   #:when (cdr kv))
                        (values (car kv) (cdr kv)))))]
    [else ""]))

(define (outside-run command args env)
  (define exe (or (find-executable-path command) command))
  (define e (environment-variables-copy (current-environment-variables)))
  (for ([kv env]) (environment-variables-set! e (string->bytes/utf-8 (car kv)) (string->bytes/utf-8 (cdr kv))))
  (define out (open-output-string))
  (define ok (parameterize ([current-output-port out] [current-error-port (open-output-nowhere)]
                            [current-environment-variables e])
               (apply system* exe args)))
  (if ok (get-output-string out) ""))

(define (outside-kube k)
  (define view (kube-view k))
  (define users (and view (hash-ref view 'users #f)))
  (if (pair? users) (exec-credential (hash-ref (car users) 'user) outside-run) ""))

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

;; Le chiavi dichiarate, ((nome blob confirm?) …): il blob è la seconda parola del .pub, in base64.
;; Una chiave senza .pub non si può riconoscere, quindi non esiste.
(define (declared-keys secrets)
  (for*/list ([s (of-kind "ssh" secrets)]
              [f (in-value (build-path (current-key-dir) (string-append (caddr s) ".pub")))]
              #:when (file-exists? f)
              [ws (in-value (string-split (file->string f)))]
              #:when (>= (length ws) 2))
    (list (car s) (base64-decode (string->bytes/utf-8 (cadr ws))) (confirm? s))))

(define (identities body)                             ; 12 → ((blob . commento) …)
  (define in (open-input-bytes (subbytes body 1)))
  (define n (integer-bytes->integer (read-bytes 4 in) #f #t))
  (for/list ([_ (in-range n)]) (let* ([b (read-framed in)] [c (read-framed in)]) (cons b c))))

(define (identities-answer ids)
  (apply bytes-append (bytes 12) (u32 (length ids))
         (for/list ([i ids]) (bytes-append (ssh-string (car i)) (ssh-string (cdr i))))))

;; Una connessione dal luogo. upstream: → (values in out) verso l'agent di fuori, o (values #f #f).
(define (agent-session in out keys upstream log! #:confirm [ok? (λ _ "")])
  (define-values (ain aout) (upstream))
  (define (ask msg) (if aout (begin (write-framed aout msg) (or (read-framed ain) failure)) failure))
  (define (key-of blob) (for/first ([k keys] #:when (equal? (cadr k) blob)) k))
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
               (define how (and k (if (caddr k) (ok? (car k) "firma ssh") "")))
               (cond [(not k) (log! "factotum: ssh, una chiave non dichiarata, niente") failure]
                     [(not how) (log! (format "factotum: ~a firma per ssh non confermata, niente" (car k))) failure]
                     [else (log! (format "factotum: ~a firma per ssh~a" (car k)
                                         (if (equal? how "") "" (string-append ", " how))))
                           (ask msg)])]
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
(define (serve dir name #:fill [fill outside-fill] #:upstream [upstream outside-agent] #:export [export outside-export] #:kube [kube outside-kube]
               #:ask [ask (terminal-ask name)])
  (define ok? (make-confirm ask))
  (define sd (socket-dir name))
  (make-directory* sd)
  (define (log! line)
    (define l (format "~a ~a" (stamp) line))
    (displayln l)
    (with-output-to-file (build-path dir "log") #:exists 'append (λ () (displayln l))))
  (define git-listener (listen sd "sock"))
  (define agent-listener (listen sd "agent"))
  (printf "factotum di ~a: ~a\n" name
          (string-join (for/list ([s (read-secrets dir)]) (format "~a (~a ~a~a)" (car s) (cadr s) (caddr s) (if (confirm? s) ", con conferma" ""))) ", "))
  (thread (λ () (accept-loop agent-listener
                             (λ (in out) (agent-session in out (declared-keys (read-secrets dir)) upstream log! #:confirm ok?)))))
  (accept-loop git-listener
               (λ (in out)
                 (define action (string-trim (or (read-line in) "")))
                 (define-values (resp log-line)
                   (case action
                     [("aws") (answer-named "aws" (string-trim (or (read-line in) "")) (read-secrets dir) export #:confirm ok?)]
                     [("kube") (answer-named "kube" (string-trim (or (read-line in) "")) (read-secrets dir) kube #:confirm ok?)]
                     [else (answer action (read-request in) (read-secrets dir) fill #:confirm ok?)]))
                 (write-string resp out)
                 (when log-line (log! log-line)))))

;; Dentro: aws chiama «ponteggio aws PROFILO», kubectl «ponteggio kube NOME», e vogliono il JSON su
;; stdout. Senza risposta (non dichiarato, non confermato, nessun factotum) lo si dice e si esce con 1.
(define (named-credentials kind v)
  (define sock (getenv "PONTEGGIO_FACTOTUM"))
  (define resp
    (or (and sock
             (with-handlers ([exn:fail? (λ (_) #f)])
               (define-values (in out) (unix-socket-connect sock))
               (write-string (format "~a\n~a\n" kind v) out)
               (close-output-port out)
               (begin0 (port->string in) (close-input-port in))))
        ""))
  (cond [(non-empty-string? resp) (write-string resp) (exit 0)]
        [else (eprintf "ponteggio: il factotum non dà credenziali per ~a ~a (vedi il log della issue)\n" kind v)
              (exit 1)]))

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
