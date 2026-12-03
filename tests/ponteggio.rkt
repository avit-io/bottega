#lang racket/base
;; ponteggio: il modello (l'esempio in issue.rkt, e ogni invariante rotta che lo rifiuta), la
;; luogo scritto come valore, il luogo di bottega come JSON, e la composizione di una issue
;; con i suoi messaggi d'errore.

(require rackunit racket/file racket/string racket/list racket/runtime-path racket/port racket/system json
         racket/unix-socket net/base64
         bottega/check
         ponteggio/read ponteggio/compose ponteggio/main ponteggio/factotum)

(define-runtime-path root "..")
(define model (build-path root "ponteggio" "issue.rkt"))

;; --- il modello ---

(define (check-source src)
  (with-handlers ([exn:fail? exn-message])
    (let ()
      (check-string (cadr (regexp-match #px"^#lang bottega\n(.*)$" src))))
    #f))

(check-false (check-source (file->string model)))

(define (rejects-change from to expected)
  (define src (string-replace (file->string model) from to #:all? #f))
  (check-true (string-contains? src to))
  (define msg (check-source src))
  (check-true (and msg (string-contains? msg expected) #t) (format "~a → ~a: expected «~a», got ~s" from to expected msg)))

;; web montato due volte: lo stesso nome, quindi lo stesso percorso (mnt/api); lo rifiuta già il luogo
(rejects-change "(input \"web\" \"~/src/web\"" "(input \"api\" \"~/src/web\"" "example: auto")
;; due servizi sulla stessa porta, da due luoghi diversi
(rejects-change "(service \"vite\" 5173)" "(service \"vite\" 5432)" "ports-ok")
;; la issue chiede go 1.27, ma web si legge soltanto e resta a 1.24: ⊥, erano due issue
(rejects-change "read-only))\n         (list (tool \"go\" \"1.24\"))" "read-only))\n         (list (tool \"go\" \"1.27\"))" "lands")
;; due servizi dello stesso luogo sulla stessa porta: il luogo stesso non si costruisce
(rejects-change "(list (service \"postgres\" 5432))" "(list (service \"postgres\" 5432) (service \"admin\" 5432))" "auto")
;; il lavoro a metà: api passa a 1.23, sotto l'atterraggio, e la issue non si chiude
(rejects-change "(list (tool \"go\" \"1.24\") (tool \"golangci-lint\"" "(list (tool \"go\" \"1.23\") (tool \"golangci-lint\"" "closes")
;; una versione che non è una versione
(rejects-change "(tool \"node\" \"22\")" "(tool \"node\" \"22.x\")" "is not a valid Version")

;; --- la superficie, e il luogo di bottega come dato ---

;; Nei test un luogo si scrive a sezioni, (uses …) (tools …) (services …) (secrets …) (projection …),
;; per brevità: place-source ne fa il ponteggio.rkt, un valore Place in #lang bottega.
(define (place-source src)
  (define sections (for/hasheq ([s (with-input-from-string src (λ () (for/list ([d (in-port)]) d)))])
                     (values (car s) (cdr s))))
  (define (section k) (hash-ref sections k '()))
  (define (text x) (format "~s" (if (symbol? x) (symbol->string x) x)))
  (format "#lang bottega\n(require ponteggio/lib)\n(claim the-place Place)\n(define the-place\n  (place ~a ~a ~a ~a ~a auto))\n"
          (format "(list ~a)" (string-join (for/list ([u (section 'uses)])
                                              (format "(input ~a ~s ~a ~a)" (text (car u)) (cadr u) (text (caddr u))
                                                      (if (eq? (cadddr u) 'write) 'read-write 'read-only)))))
          (format "(list ~a)" (string-join (for/list ([t (section 'tools)])
                                              (format "(tool ~a ~s)" (text (car t)) (if (pair? (cdr t)) (cadr t) "")))))
          (format "(list ~a)" (string-join (for/list ([s (section 'services)]) (format "(service ~a ~a)" (text (car s)) (cadr s)))))
          (format "(list ~a)" (string-join (for/list ([s (section 'secrets)])
                                              (if (pair? s) (format "(secret ~a true)" (text (car s))) (format "(secret ~a false)" (text s))))))
          (let ([p (section 'projection)]) (if (null? p) "nothing" (format "(just (projection ~s ~s))" (car p) (cadr p))))))

(define (place-file dir name src)
  (make-directory* (build-path dir name))
  (display-to-file (place-source src) (build-path dir name "ponteggio.rkt") #:exists 'truncate)
  (build-path dir name "ponteggio.rkt"))

(define (error-of thunk) (with-handlers ([exn:fail? exn-message]) (thunk) #f))

(check-equal? (read-place (simplify-path (build-path root "ponteggio.rkt")))
              (hasheq 'inputs '()
                      'tools (list (hasheq 'name "racket" 'version "9.1") (hasheq 'name "dagger" 'version "1.0.0"))
                      'services '()
                      'secrets '()))

(let ([dir (make-temporary-directory)])
  (define (says src expected)
    (define msg (error-of (λ () (read-place (place-file dir "x" src)))))
    (check-true (and msg (string-contains? msg expected) #t) (format "~s: expected «~a», got ~s" src expected msg)))
  (check-equal? (hash-ref (read-place (place-file dir "x" "(tools (agda) (go \"1.24\"))\n(secrets DB_PASSWORD)\n")) 'tools)
                (list (hasheq 'name "agda" 'version "") (hasheq 'name "go" 'version "1.24")))
  (says "(tools (go \"1.x\"))" "«1.x» is not a valid Version")
  (check-equal? (hash-ref (read-place (place-file dir "x" "(secrets A (B confirm))\n")) 'secrets)
                (list (hasheq 'name "A" 'confirm #f) (hasheq 'name "B" 'confirm #t)))
  ;; la prova del luogo: niente porte, strumenti o ingressi doppi
  (says "(services (postgres 5432) (admin 5432))" "auto")
  (says "(tools (go \"1.24\") (go \"1.22\"))" "auto")
  (says "(uses (x \"~/x\" main write) (x \"~/y\" main read))" "auto")
  (says "(tools (go 1.24))" "invalid expression: 1.24")
  (delete-directory/files dir))

;; --- una issue: due repo git con il loro ponteggio.rkt, e la issue che li usa ---

(define (sh dir . args)                               ; git in dir, senza config dell'utente
  (parameterize ([current-output-port (open-output-nowhere)] [current-error-port (open-output-nowhere)])
    (apply system* (find-executable-path "git") "-C" dir "-c" "user.name=t" "-c" "user.email=t@t" args)))

(let ([dir (make-temporary-directory)])
  (define (repo name src)                             ; un repo con un commit sul branch main
    (place-file dir name src)
    (define d (path->string (build-path dir name)))
    (sh d "init" "-q" "-b" "main") (sh d "add" ".") (sh d "commit" "-qm" "x"))
  (define (issue src) (place-file dir "issue" src))
  (define (in-issue . p) (apply build-path dir "issue" p))
  (define (mounted name src)                          ; il lavoro nel montaggio
    (display-to-file (place-source src) (in-issue "mnt" name "ponteggio.rkt") #:exists 'truncate))
  (define (compose) (compose-issue (in-issue)))
  (define (names landing) (sort (for/list ([t landing]) (list (hash-ref t 'name) (hash-ref t 'version))) string<? #:key car))
  (define (uses a-access b-access)
    (format "(uses (a ~s main ~a) (b ~s main ~a))\n" (path->string (build-path dir "a")) a-access (path->string (build-path dir "b")) b-access))
  (repo "a" "(tools (go \"1.22\"))\n(services (postgres 5432))\n")
  (repo "b" "(tools (go \"1.24\") (nodejs \"22\"))\n")
  (issue (uses "write" "read"))
  (define-values (landing converged?) (compose))
  (check-equal? (names landing) '(("go" "1.24") ("nodejs" "22")))
  (check-false converged?)
  ;; i file del luogo
  (check-equal? (file->string (in-issue "status")) "composed\n")
  (check-equal? (file->string (in-issue "check" "lands")) "ok\n")
  (check-equal? (file->string (in-issue "check" "converged")) "fail\na dichiara go 1.22, l'atterraggio è 1.24\n")
  (check-equal? (file->string (in-issue "landing")) "go 1.24\nnodejs 22\n")
  (check-true (string-prefix? (file->string (in-issue "term")) "#lang bottega"))
  ;; il lock fissa i commit, e i montaggi sono worktree: a su un branch col nome della issue, b staccato
  (define lock (file->string (in-issue "lock")))
  (check-regexp-match #px"^a [0-9a-f]{40}\nb [0-9a-f]{40}\n$" lock)
  (check-equal? (git (path->string (in-issue "mnt" "a")) "branch" "--show-current") "issue")
  (check-equal? (git (path->string (in-issue "mnt" "b")) "branch" "--show-current") "")
  (repo "b" "(tools (go \"1.30\"))\n")                ; b va avanti fuori: la issue non lo vede
  (compose)
  (check-equal? (file->string (in-issue "lock")) lock)
  (check-equal? (file->string (in-issue "landing")) "go 1.24\nnodejs 22\n")
  ;; la porta: ogni repo al suo percorso di sempre, il .git comune in /n/<issue>/git/<nome>, e sopra il
  ;; file .git del worktree uno che porta lì; b si monta in lettura
  (let ([args (bwrap-args (in-issue))])
    (define (bound? flag from to)
      (let loop ([l args])
        (and (>= (length l) 3) (or (equal? (take l 3) (list flag from to)) (loop (cdr l))))))
    (define (home r) (path->string (build-path dir r)))
    (define (mnt r) (path->string (in-issue "mnt" r)))
    (define (gitfile r) (path->string (in-issue ".ponteggio" "git" r)))
    (check-true (bound? "--bind" (string-append (home "a") "/.git") "/n/issue/git/a"))
    (check-true (bound? "--bind" (mnt "a") (home "a")))
    (check-true (bound? "--ro-bind" (string-append (home "b") "/.git") "/n/issue/git/b"))
    (check-true (bound? "--ro-bind" (mnt "b") (home "b")))
    (check-true (bound? "--ro-bind" (mnt "b") (mnt "b")))
    (for ([r '("a" "b")])
      (check-true (bound? "--ro-bind" (gitfile r) (string-append (home r) "/.git")))
      (check-true (bound? "--ro-bind" (gitfile r) (string-append (mnt r) "/.git"))))
    (check-false (member "--chdir" args))               ; da dove si parte lo decide la porta
    (gitfiles! (in-issue))
    (check-equal? (file->string (gitfile "a")) "gitdir: /n/issue/git/a/worktrees/a\n")
    ;; la porta parte da dove la si apre: mnt/a diventa il percorso di sempre, che resta com'è, e
    ;; fuori dal luogo si parte dalla radice. Un bwrap finto dice con che --chdir lo si chiama.
    (define sh-exe (path->string (find-executable-path "sh")))
    (define fake (build-path dir "bwrap"))
    (display-to-file (format "#!~a\nfor a; do printf '%s\\n' \"$a\"; done\n" sh-exe) fake)
    (file-or-directory-permissions fake #o755)
    (define door (build-path dir "door"))
    (display-to-file (door-script (in-issue) (path->string fake) "/env") door)
    (define (starts from)
      (define out (with-output-to-string
                    (λ () (system* sh-exe "-c" "cd \"$1\" && exec sh \"$2\"" "_" (path->string from) (path->string door)))))
      (cadr (member "--chdir" (string-split out "\n"))))
    (make-directory* (in-issue "mnt" "a" "sub"))
    (check-equal? (starts (in-issue "mnt" "a")) (home "a"))
    (check-equal? (starts (in-issue "mnt" "a" "sub")) (string-append (home "a") "/sub"))
    (check-equal? (starts (build-path dir "b")) (home "b"))
    ;; un percorso di sempre resta se c'è anche nel worktree; se c'è solo fuori, la radice del repo
    (make-directory* (build-path dir "a" "sub"))
    (check-equal? (starts (build-path dir "a" "sub"))(string-append (home "a") "/sub"))
    (make-directory* (build-path dir "a" "only-outside"))
    (check-equal? (starts (build-path dir "a" "only-outside")) (home "a"))
    (check-equal? (starts (in-issue "check")) (path->string (in-issue "check")))
    (check-equal? (starts dir) (path->string (in-issue)))
    (delete-directory (build-path dir "a" "only-outside"))
    (delete-directory (build-path dir "a" "sub"))
    (delete-directory (in-issue "mnt" "a" "sub")))
  (define flake (file->string (in-issue ".ponteggio" "flake.nix")))
  ;; l'istanza non vede il termine: riceve i repo e landing, un link come term
  (check-true (string-contains? flake "projection.lib.cantiere.env {"))
  (check-true (string-contains? flake "github:avit-io/bottega"))
  (check-true (string-contains? flake "repos = { };"))   ; nessun repo ha un flake
  (check-true (string-contains? flake "landing = builtins.readFile ./landing;"))
  (check-false (string-contains? flake "term.rkt"))
  (check-true (link-exists? (in-issue "landing")))
  (check-equal? (file->string (in-issue ".ponteggio" "landing")) "go 1.24\nnodejs 22\n")
  ;; il lavoro fatto nel montaggio: a passa a 1.24, e la issue si chiude
  (mounted "a" "(tools (go \"1.24\"))\n(services (postgres 5432))\n")
  (define-values (_ closed?) (compose))
  (check-true closed?)
  (check-equal? (file->string (in-issue "check" "converged")) "ok\n")
  ;; la proiezione scelta nella issue
  (issue (string-append (uses "write" "read") "(projection \"git+file:///altrove\" \"lib.shell\")\n"))
  (compose)
  (check-true (string-contains? (file->string (in-issue ".ponteggio" "flake.nix")) "projection.lib.shell.env {"))
  ;; b si legge soltanto: se la issue chiede go 1.27, non si apre, e il messaggio dice perché
  (issue (string-append (uses "write" "read") "(tools (go \"1.27\"))\n"))
  (check-regexp-match #rx"b si legge soltanto e dichiara go 1.24, ma l'atterraggio è 1.27" (error-of compose))
  (check-equal? (file->string (in-issue "status")) "failed\n")
  (check-equal? (file->string (in-issue "check" "lands")) "fail\n")
  ;; due repo sulla stessa porta
  (mounted "b" "(tools (go \"1.24\"))\n(services (pg 5432))\n")
  (issue (uses "write" "read"))
  (check-regexp-match #rx"porta 5432: postgres \\(a\\), pg \\(b\\)" (error-of compose))
  ;; un repo che usa un altro repo
  (mounted "b" (uses "write" "write"))
  (check-regexp-match #rx"b: solo una issue ha ingressi" (error-of compose))
  ;; un repo senza ponteggio.rkt non dichiara niente
  (delete-file (in-issue "mnt" "b" "ponteggio.rkt"))
  (define-values (only-a __) (compose))
  (check-equal? (names only-a) '(("go" "1.24")))
  ;; uno senza ponteggio.rkt ma con flake.nix: i suoi vincoli li riflette l'istanza della issue, dal
  ;; montaggio così com'è; un read finto dice con che cosa lo si chiama
  (display-to-file "{ }\n" (in-issue "mnt" "b" "flake.nix"))
  (define asked #f)
  (define-values (with-b ___)
    (parameterize ([current-reflect (λ (gen attr repos)
                                      (set! asked (list gen attr repos))
                                      (hash "b" (hasheq 'go "1.24" 'agda "")))])
      (compose)))
  (check-equal? asked (list (in-issue ".ponteggio") "lib.cantiere" (list (cons "b" (in-issue "mnt" "b")))))
  (check-equal? (names with-b) '(("agda" "") ("go" "1.24")))
  (check-equal? (file->string (in-issue "landing")) "agda\ngo 1.24\n")
  (check-true (string-contains? (file->string (in-issue ".ponteggio" "flake.nix")) "\"b\" = inputs.repo-1;"))
  ;; un flake che l'istanza non sa leggere: b non dichiara niente, e resta fuori dalla devShell
  (define-values (unread ____) (parameterize ([current-reflect (λ _ (hash))]) (compose)))
  (check-equal? (names unread) '(("go" "1.24")))
  (check-true (string-contains? (file->string (in-issue ".ponteggio" "flake.nix")) "repos = { };"))
  (delete-file (in-issue "mnt" "b" "flake.nix"))
  ;; i segreti: l'istanza dà un senso a GIT_EXAMPLE (git su git.example) e a id_prova (una chiave
  ;; ssh), non a NOPE; il factotum legge .ponteggio/secrets, e la porta monta i suoi socket, dà a git
  ;; il suo helper per quell'host solo, e a ssh il suo agent; di ~/.ssh nessuna chiave privata
  (issue (string-append (uses "write" "read") "(secrets (GIT_EXAMPLE confirm) id_prova aws-p kube-k NOPE)\n"))
  ;; la porta copre ~/.ssh solo se c'è: nel sandbox di nix flake check HOME è una directory vuota
  (make-directory* (build-path (getenv "HOME") ".ssh"))
  (define asked-secrets #f)
  (parameterize ([current-secret-meaning (λ (gen attr names)
                                           (set! asked-secrets names)
                                           (hash "GIT_EXAMPLE" '("git" . "git.example") "id_prova" '("ssh" . "id_prova") "aws-p" '("aws" . "p") "kube-k" '("kube" . "k")))]
                 [current-error-port (open-output-nowhere)])
    (compose))
  (check-equal? asked-secrets '("GIT_EXAMPLE" "id_prova" "aws-p" "kube-k" "NOPE"))
  (check-equal? (file->string (in-issue ".ponteggio" "secrets")) "GIT_EXAMPLE git git.example confirm\nid_prova ssh id_prova\naws-p aws p\nkube-k kube k\n")
  (check-equal? (read-secrets (in-issue)) '(("GIT_EXAMPLE" "git" "git.example" "confirm") ("id_prova" "ssh" "id_prova") ("aws-p" "aws" "p") ("kube-k" "kube" "k")))
  (let ([args (bwrap-args (in-issue))])
    (define (set? k v) (let loop ([l args]) (and (>= (length l) 3) (or (equal? (take l 3) (list "--setenv" k v)) (loop (cdr l))))))
    (define (in-ssh f) (string-append (getenv "HOME") "/.ssh/" f))
    (check-true (set? "PONTEGGIO_FACTOTUM" "/n/issue/factotum/sock"))
    (check-true (set? "GIT_CONFIG_COUNT" "2"))
    (check-true (set? "GIT_CONFIG_KEY_0" "credential.https://git.example.helper"))
    (check-true (set? "GIT_CONFIG_VALUE_0" ""))
    (check-true (set? "SSH_AUTH_SOCK" "/n/issue/factotum/agent"))
    (check-true (and (member "/n/issue/factotum" args) #t))
    ;; bwrap applica le opzioni in ordine: una variabile prima di --clearenv sparirebbe
    (check-true (and (member "PONTEGGIO_FACTOTUM" (member "--clearenv" args)) #t))
    (check-true (and (member "SSH_AUTH_SOCK" (member "--clearenv" args)) #t))
    ;; ~/.ssh: un tmpfs, e dentro solo config, known_hosts e il .pub dichiarato
    (check-true (and (member (in-ssh "id_prova.pub") args) #t))
    (check-false (member (in-ssh "id_prova") args))
    (define (has? . triple) (let loop ([l args]) (and (>= (length l) 3) (or (equal? (take l 3) triple) (loop (cdr l))))))
    (check-true (has? "--ro-bind-try" (path->string (in-issue ".ponteggio" "ssh" "config")) (in-ssh "config")))
    (check-true (set? "KUBECONFIG" (path->string (in-issue ".ponteggio" "kube" "config"))))
    ;; ~/.aws: solo la config della porta, coi profili dichiarati
    (check-true (set? "AWS_CONFIG_FILE" (path->string (in-issue ".ponteggio" "aws" "config"))))
    (check-true (set? "AWS_SHARED_CREDENTIALS_FILE" "/dev/null"))
    (check-false (has? "--ro-bind-try" (in-ssh "config") (in-ssh "config")))
    (check-false (has? "--ro-bind-try" (in-ssh "") (in-ssh "")))
    (check-false (has? "--ro-bind-try" (string-append (getenv "HOME") "/.ssh") (string-append (getenv "HOME") "/.ssh"))))
  (issue (uses "write" "read"))
  (compose)
  (check-equal? (file->string (in-issue ".ponteggio" "secrets")) "")
  (check-false (member "PONTEGGIO_FACTOTUM" (bwrap-args (in-issue))))
  (check-false (member "SSH_AUTH_SOCK" (bwrap-args (in-issue))))
  ;; un ref che non c'è, una directory che non è un repo, una issue senza ingressi, una senza issue
  (make-directory* (build-path dir "c"))
  (issue (format "(uses (c ~s main read))\n" (path->string (build-path dir "c"))))
  (check-regexp-match #rx"c: .* non è un repo git" (error-of compose))
  (issue (format "(uses (z ~s nope read))\n" (path->string (build-path dir "a"))))
  (check-regexp-match #rx"z: nope non è un ref" (error-of compose))
  (issue "(tools (go \"1.24\"))\n")
  (check-regexp-match #rx"non ha ingressi" (error-of compose))
  (make-directory* (build-path dir "vuota"))
  (check-regexp-match #rx"non ha ponteggio.rkt: la issue" (error-of (λ () (compose-issue (build-path dir "vuota")))))
  (delete-directory/files dir))

;; --- l'agent di confine, su pipe: un agent finto fuori con due chiavi, di cui una sola dichiarata ---

(define (u32 n) (integer->integer-bytes n 4 #f #t))
(define (str b) (bytes-append (u32 (bytes-length b)) b))
(define (write-msg out b) (write-bytes (str b) out) (flush-output out))
(define (read-msg in)
  (define h (read-bytes 4 in))
  (and (bytes? h) (read-bytes (integer-bytes->integer h #f #t) in)))
(define (identities-of ids) (apply bytes-append (bytes 12) (u32 (length ids)) (for/list ([i ids]) (bytes-append (str (car i)) (str (cdr i))))))

;; fuori: risponde a 11 con key-a e key-b, firma tutto, accetta session-bind, rifiuta il resto
(define (fake-agent)
  (define-values (from-us to-agent) (make-pipe))
  (define-values (from-agent to-us) (make-pipe))
  (thread (λ ()
            (let loop ()
              (define m (read-msg from-us))
              (when (bytes? m)
                (write-msg to-us (case (bytes-ref m 0)
                                   [(11) (identities-of '((#"key-a" . #"a") (#"key-b" . #"b")))]
                                   [(13) (bytes-append (bytes 14) (str #"firma"))]
                                   [(27) (bytes 6)]
                                   [else (bytes 5)]))
                (loop)))))
  (values from-agent to-agent))

;; la configurazione di sistema di ssh, con gli Include espansi: nel luogo un file di root non vale
(let ([d (make-temporary-directory)])
  (display-to-file "Host *.vsock\n  ProxyCommand x" (build-path d "20-a.conf"))
  (check-equal? (inline-includes (format "Host *\nInclude ~a/*.conf\nInclude relativo.conf\n" (path->string d)))
                (format "Host *\n# Include ~a/*.conf\nHost *.vsock\n  ProxyCommand x\nInclude relativo.conf\n\n" (path->string d)))
  (delete-directory/files d))

;; --- la casa di chi entra: intera in lettura, lo stato si scrive, le credenziali coperte ---

(let ([home (make-temporary-directory)])
  (define (mk . ps) (for ([p ps]) (make-directory* (build-path home p))))
  (define (in p) (path->string (build-path home p)))
  (mk ".config/nvim" ".local/share/nvim" ".local/share/keyrings" ".local/state/nvim" ".cache" ".aws" ".config/gh")
  (display-to-file "x" (build-path home ".netrc"))
  (define args (home-args (path->string home)))
  (define (has? . t) (let loop ([l args]) (and (>= (length l) (length t)) (or (equal? (take l (length t)) t) (loop (cdr l))))))
  (check-equal? (take args 3) (list "--ro-bind" (path->string home) (path->string home)))   ; prima la casa, intera
  (check-true (has? "--bind" (in ".local/share") (in ".local/share")))   ; i plugin, mason: si scrivono
  (check-true (has? "--bind" (in ".local/state") (in ".local/state")))   ; undo, shada: gli stessi di fuori
  (check-true (has? "--bind" (in ".cache") (in ".cache")))
  (check-false (has? "--bind" (in ".claude") (in ".claude")))           ; non c'è: niente
  (check-true (has? "--tmpfs" (in ".aws")))
  (check-true (has? "--tmpfs" (in ".config/gh")))
  (check-true (has? "--ro-bind" "/dev/null" (in ".netrc")))
  (check-false (has? "--tmpfs" (in ".kube")))                             ; non c'è: sotto una casa in lettura non si crea
  (check-false (has? "--tmpfs" (in ".config/nvim")))                      ; la configurazione si vede, come fuori
  ;; i keyring dentro ~/.local/share: coperti dopo, quindi vince la copertura
  (check-true (< (length (member "--bind" (member (in ".local/share") (reverse args))))
                 (length (member (in ".local/share/keyrings") (reverse args)))))
  (delete-directory/files home))

;; la porta carica l'ambiente con bash, e apre la shell di chi entra se è un'altra
(check-equal? (env-tail "/nix/store/x-nushell/bin/nu") "exec '/nix/store/x-nushell/bin/nu'\n")
(check-equal? (env-tail "/run/current-system/sw/bin/bash") "")
(check-equal? (env-tail "bash") "")

;; --- aws ---

(let ([secrets '(("aws-p" "aws" "p") ("aws-prod" "aws" "prod" "confirm"))]
      [export (λ (p) (format "{\"Version\": 1, \"AccessKeyId\": \"~a\"}" p))])
  (define (ask p [ok? (λ _ "")]) (call-with-values (λ () (answer-named "aws" p secrets export #:confirm ok?)) list))
  (check-equal? (ask "p") '("{\"Version\": 1, \"AccessKeyId\": \"p\"}" "factotum: aws-p per aws p"))
  (check-equal? (ask "altro") '("" "factotum: aws altro non è dichiarato, niente"))
  (check-equal? (ask "prod" (λ _ #f)) '("" "factotum: aws-prod per aws prod non confermato, niente"))
  (check-equal? (cadr (ask "prod" (λ _ "confermato"))) "factotum: aws-prod per aws prod, confermato"))

(let ([outside "[default]\nregion = eu-south-1\n\n[profile p]\noutput = json\nregion=eu-west-1\n[profile q]\n"])
  (check-equal? (aws-region outside "p") "eu-west-1")
  (check-equal? (aws-region outside "default") "eu-south-1")
  (check-false (aws-region outside "q"))
  (check-false (aws-region outside "manca"))
  (check-equal? (aws-config '("p" "q" "default") outside "/bin/ponteggio")
                (string-append "[profile p]\nregion = eu-west-1\ncredential_process = /bin/ponteggio aws p\n\n"
                               "[profile q]\ncredential_process = /bin/ponteggio aws q\n\n"
                               "[default]\nregion = eu-south-1\ncredential_process = /bin/ponteggio aws default\n\n")))

;; --- kube ---

;; le credenziali di fuori come ExecCredential: token e certificato impacchettati, un exec eseguito
(let ([pem "-----BEGIN CERTIFICATE-----\nx\n"])
  (define b64 (bytes->string/utf-8 (base64-encode (string->bytes/utf-8 pem) #"")))
  (define cred (string->jsexpr (exec-credential (hasheq 'token "t" 'client-certificate-data b64 'client-key-data b64) void)))
  (check-equal? (hash-ref cred 'kind) "ExecCredential")
  (check-equal? (hash-ref cred 'status) (hasheq 'token "t" 'clientCertificateData pem 'clientKeyData pem))
  (define ran #f)
  (check-equal? (exec-credential (hasheq 'exec (hasheq 'command "aws" 'args '("eks" "get-token")
                                                       'env (list (hasheq 'name "AWS_PROFILE" 'value "p"))))
                                 (λ (c a e) (set! ran (list c a e)) "{}"))
                "{}")
  (check-equal? ran '("aws" ("eks" "get-token") (("AWS_PROFILE" . "p"))))
  (check-equal? (exec-credential (hasheq 'auth-provider (hasheq)) void) ""))

;; il kubeconfig del luogo: cluster e namespace di fuori, e per utente solo l'exec verso il factotum
(let* ([view (hasheq 'clusters (list (hasheq 'name "c" 'cluster (hasheq 'server "https://k.example" 'certificate-authority-data "CA")))
                     'contexts (list (hasheq 'name "c" 'context (hasheq 'cluster "c" 'user "u" 'namespace "ns")))
                     'users (list (hasheq 'name "u" 'user (hasheq 'token "segreto" 'client-key-data "chiave"))))]
       [kc (place-kubeconfig (list (cons "k" view)) "/bin/ponteggio")])
  (check-equal? (hash-ref kc 'current-context) "k")
  (check-equal? (hash-ref kc 'clusters) (list (hasheq 'name "k" 'cluster (hasheq 'server "https://k.example" 'certificate-authority-data "CA"))))
  (check-equal? (hash-ref kc 'contexts) (list (hasheq 'name "k" 'context (hasheq 'cluster "k" 'user "k" 'namespace "ns"))))
  (check-equal? (hash-ref kc 'users)
                (list (hasheq 'name "k" 'user (hasheq 'exec (hasheq 'apiVersion "client.authentication.k8s.io/v1beta1"
                                                                      'command "/bin/ponteggio" 'args '("kube" "k")
                                                                      'interactiveMode "Never")))))
  (check-false (regexp-match? #rx"segreto|chiave" (jsexpr->string kc))))   ; nessuna credenziale nel luogo

;; --- la chiusura ---
;; a in scrittura dichiara go 1.22, b in lettura 1.24: la issue non si chiude finché a non è a 1.24,
;; né con lavoro non committato; chiusa, i worktree se ne vanno e il branch di a resta, coi suoi commit

(let ([dir (make-temporary-directory)])
  (define (repo name src)
    (place-file dir name src)
    (define d (path->string (build-path dir name)))
    (sh d "init" "-q" "-b" "main") (sh d "add" ".") (sh d "commit" "-qm" "x"))
  (define (in-issue . p) (apply build-path dir "chiusa" p))
  (repo "a" "(tools (go \"1.22\"))\n")
  (repo "b" "(tools (go \"1.24\"))\n")
  (repo "c" "(tools (go \"1.24\"))\n")
  (place-file dir "chiusa"
              (format "(uses (a ~s main write) (b ~s main read) (c ~s main write))\n"
                      (path->string (build-path dir "a")) (path->string (build-path dir "b")) (path->string (build-path dir "c"))))
  (define (close) (close-issue (in-issue) "github:avit-io/bottega"))
  (check-regexp-match #rx"non si chiude, i repo non sono all'atterraggio: a dichiara go 1.22, l'atterraggio è 1.24"
                      (error-of close))
  (define a (path->string (in-issue "mnt" "a")))
  (display-to-file (place-source "(tools (go \"1.24\"))\n") (build-path a "ponteggio.rkt") #:exists 'truncate)
  (check-regexp-match #rx"lavoro non committato in a" (error-of close))
  (sh a "commit" "-qam" "go 1.24")
  (check-equal? (close) '("a: il branch chiusa ha 1 commit, pronto per la PR"
                          "b: in lettura, tolto"
                          "c: nessun commit, tolto anche il branch chiusa"))
  (check-equal? (file->string (in-issue "status")) "closed\n")
  (check-false (directory-exists? (in-issue "mnt" "a")))
  (check-false (directory-exists? (in-issue "mnt" "b")))
  (check-equal? (git (path->string (build-path dir "a")) "log" "-1" "--format=%s" "chiusa") "go 1.24")
  (check-false (git (path->string (build-path dir "c")) "rev-parse" "--verify" "--quiet" "refs/heads/chiusa"))
  (check-regexp-match #rx"chiusa\na: il branch chiusa ha 1 commit" (file->string (in-issue "log")))
  (delete-directory/files dir))

;; --- la conferma ---

(let ()
  (define answers '(no once session no))
  (define asked '())
  (define ok? (make-confirm (λ (name what) (set! asked (cons name asked)) (begin0 (car answers) (set! answers (cdr answers))))))
  (check-false (ok? "P" "git p"))                         ; no
  (check-equal? (ok? "P" "git p") "confermato")          ; sì, questa volta
  (check-equal? (ok? "P" "git p") "confermato per la sessione")
  (check-equal? (ok? "P" "git p") "già confermato per la sessione")   ; non si chiede più
  (check-false (ok? "Q" "firma ssh"))                     ; un altro segreto si chiede da sé
  (check-equal? (reverse asked) '("P" "P" "P" "Q")))

;; git: un segreto con conferma, detto no e poi sì
(let ([secrets '(("PROD" "git" "prod.example" "confirm"))]
      [fill (λ (req) "username=u\npassword=p\n")])
  (define (ask yes?) (call-with-values (λ () (answer "get" '(("host" . "prod.example")) secrets fill
                                                     #:confirm (λ _ (and yes? "confermato"))))
                                       list))
  (check-equal? (ask #f) '("" "factotum: PROD per git prod.example non confermato, niente"))
  (check-equal? (ask #t) '("username=u\npassword=p\n" "factotum: PROD per git prod.example, confermato")))

;; ssh: una chiave con conferma
(let ()
  (define logged '())
  (define-values (from-place to-factotum) (make-pipe))
  (define-values (from-factotum to-place) (make-pipe))
  (define yes? #f)
  (thread (λ () (agent-session from-place to-place '(("id_prod" #"key-a" #t)) fake-agent
                               (λ (l) (set! logged (cons l logged)))
                               #:confirm (λ _ (and yes? "confermato")))))
  (define (sign) (write-msg to-factotum (bytes-append (bytes 13) (str #"key-a") (str #"dati") (u32 0))) (read-msg from-factotum))
  (check-equal? (sign) (bytes 5))
  (set! yes? #t)
  (check-equal? (sign) (bytes-append (bytes 14) (str #"firma")))
  (check-equal? (reverse logged) '("factotum: id_prod firma per ssh non confermata, niente"
                                   "factotum: id_prod firma per ssh, confermato"))
  (close-output-port to-factotum))

;; --- il factotum ---

;; la regola: solo get, solo per un host dichiarato, e ogni richiesta si dice
(let ([secrets '(("GIT_EXAMPLE" "git" "git.example") ("id_prova" "ssh" "id_prova"))]
      [fill (λ (req) "username=u\npassword=p\n")])
  (define (ask action host) (call-with-values (λ () (answer action (list (cons "protocol" "https") (cons "host" host)) secrets fill)) list))
  (check-equal? (ask "get" "git.example") '("username=u\npassword=p\n" "factotum: GIT_EXAMPLE per git git.example"))
  (check-equal? (ask "get" "altro.example") '("" "factotum: git altro.example non è dichiarato, niente"))
  (check-equal? (ask "store" "git.example") '("" #f))
  (check-equal? (read-request (open-input-string "protocol=https\nhost=a=b\n\nignorata=1\n"))
                '(("protocol" . "https") ("host" . "a=b"))))

;; un giro vero: il factotum su un socket, l'helper che gli chiede, il log della issue
(let ([dir (make-temporary-directory)]
      [run (make-temporary-directory "/tmp/pf~a")])          ; corto: un socket unix non passa ~108 byte
  (make-directory* (build-path dir ".ponteggio"))
  (display-to-file "GIT_EXAMPLE git git.example\nid_a ssh id_a\naws-p aws p\nkube-k kube k\n" (build-path dir ".ponteggio" "secrets"))
  (putenv "XDG_RUNTIME_DIR" (path->string run))
  (define keys (make-temporary-directory))
  (display-to-file (format "ssh-ed25519 ~a a@x\n" (base64-encode #"key-a" #"")) (build-path keys "id_a.pub"))
  (define server
    (parameterize ([current-key-dir keys])
      (thread (λ () (serve dir "i" #:fill (λ (req) (format "username=~a\npassword=p\n" (cdr (assoc "protocol" req))))
                           #:upstream fake-agent #:export (λ (p) (format "{\"p\": \"~a\"}" p)) #:kube (λ (k) (format "{\"k\": \"~a\"}" k)))))))
  (define sock (build-path (socket-dir "i") "sock"))
  (let wait ([n 100]) (unless (or (file-exists? sock) (zero? n)) (sleep 0.05) (wait (sub1 n))))
  (putenv "PONTEGGIO_FACTOTUM" (path->string sock))
  (define (helper action req)
    (with-output-to-string
      (λ () (parameterize ([current-input-port (open-input-string req)]) (credential action)))))
  (parameterize ([current-output-port (open-output-nowhere)])
    (check-equal? (helper "get" "protocol=https\nhost=git.example\n\n") "username=https\npassword=p\n")
    (check-equal? (helper "get" "protocol=https\nhost=altro.example\n\n") "")
    (check-equal? (helper "store" "protocol=https\nhost=git.example\n\n") ""))
  (sleep 0.1)
  (define log (file->string (build-path dir "log")))
  (check-regexp-match #rx"factotum: GIT_EXAMPLE per git git.example" log)
  (check-regexp-match #rx"altro.example non è dichiarato" log)
  (check-false (regexp-match? #rx"password" log))          ; il valore non va nel log
  (putenv "PONTEGGIO_FACTOTUM" "/non/esiste")             ; senza factotum: nessuna risposta, nessun errore
  (check-equal? (helper "get" "protocol=https\nhost=git.example\n\n") "")
  ;; aws, dallo stesso socket: solo un profilo dichiarato
  (define (aws-ask p [kind "aws"])
    (let-values ([(in out) (unix-socket-connect sock)])
      (write-string (format "~a\n~a\n" kind p) out)
      (close-output-port out)
      (port->string in)))
  (check-equal? (aws-ask "p") "{\"p\": \"p\"}")
  (check-equal? (aws-ask "altro") "")
  (check-equal? (aws-ask "k" "kube") "{\"k\": \"k\"}")
  (check-equal? (aws-ask "p" "kube") "")                 ; p è un profilo aws, non un kubeconfig
  (check-regexp-match #rx"factotum: aws-p per aws p" (file->string (build-path dir "log")))
  ;; ssh, dal socket agent: si vede solo la chiave dichiarata
  (let-values ([(in out) (unix-socket-connect (build-path (socket-dir "i") "agent"))])
    (write-msg out (bytes 11))
    (check-equal? (read-msg in) (identities-of '((#"key-a" . #"a"))))
    (close-output-port out))
  (sleep 0.1)
  (kill-thread server)
  (delete-directory/files keys)
  (delete-directory/files dir)
  (delete-directory/files run))

(let ([keys (make-temporary-directory)])
  (display-to-file (format "ssh-ed25519 ~a a@x\n" (base64-encode #"key-a" #"")) (build-path keys "id_a.pub"))
  (define declared
    (parameterize ([current-key-dir keys])
      (declared-keys '(("id_a" "ssh" "id_a") ("id_manca" "ssh" "id_manca") ("G" "git" "git.example")))))
  (check-equal? declared '(("id_a" #"key-a" #f)))       ; una chiave senza .pub non esiste
  (define logged '())
  (define-values (from-place to-factotum) (make-pipe))
  (define-values (from-factotum to-place) (make-pipe))
  (define session (thread (λ () (agent-session from-place to-place declared fake-agent (λ (l) (set! logged (cons l logged)))))))
  (define (ask b) (write-msg to-factotum b) (read-msg from-factotum))
  (define (sign key) (bytes-append (bytes 13) (str key) (str #"dati") (u32 0)))
  (check-equal? (ask (bytes 11)) (identities-of '((#"key-a" . #"a"))))
  (check-equal? (ask (sign #"key-a")) (bytes-append (bytes 14) (str #"firma")))
  (check-equal? (ask (sign #"key-b")) (bytes 5))           ; c'è fuori, ma non è dichiarata
  (check-equal? (ask (bytes-append (bytes 27) (str #"session-bind@openssh.com") #"hostkey")) (bytes 6))
  (check-equal? (ask (bytes-append (bytes 27) (str #"altro@openssh.com"))) (bytes 5))
  (check-equal? (ask (bytes-append (bytes 17) (str #"chiave"))) (bytes 5))   ; aggiungere una chiave: no
  (check-equal? (ask (bytes 22)) (bytes 5))                  ; bloccare l'agent: no
  (check-equal? (reverse logged)
                '("factotum: id_a firma per ssh" "factotum: ssh, una chiave non dichiarata, niente"
                  "factotum: ssh, richiesta 17 rifiutata" "factotum: ssh, richiesta 22 rifiutata"))
  ;; senza un agent fuori: niente chiavi, nessuna firma
  (define-values (p2 t2) (make-pipe))
  (define-values (f2 o2) (make-pipe))
  (thread (λ () (agent-session p2 o2 declared (λ () (values #f #f)) void)))
  (write-msg t2 (bytes 11))
  (check-equal? (read-msg f2) (bytes 5))
  (close-output-port to-factotum)
  (close-output-port t2)
  (delete-directory/files keys))
