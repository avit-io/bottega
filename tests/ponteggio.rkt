#lang racket/base
;; ponteggio: il modello (l'esempio in issue.rkt, e ogni invariante rotta che lo rifiuta), la
;; superficie di #lang ponteggio, il luogo di bottega come JSON, e la composizione di una issue
;; con i suoi messaggi d'errore.

(require rackunit racket/file racket/string racket/list racket/runtime-path racket/port racket/system
         bottega/check (only-in prospettiva/dialect languages)
         ponteggio/read ponteggio/compose ponteggio/main)

(define-runtime-path root "..")
(define model (build-path root "ponteggio" "issue.rkt"))

;; --- il modello ---

(define (check-source src)
  (with-handlers ([exn:fail? exn-message])
    (parameterize ([current-languages languages])
      (check-string (cadr (regexp-match #px"^#lang prospettiva\n(.*)$" src))))
    #f))

(check-false (check-source (file->string model)))

(define (rejects-change from to expected)
  (define src (string-replace (file->string model) from to #:all? #f))
  (check-true (string-contains? src to))
  (define msg (check-source src))
  (check-true (and msg (string-contains? msg expected) #t) (format "~a → ~a: expected «~a», got ~s" from to expected msg)))

;; web montato due volte: lo stesso percorso
(rejects-change "(input \"web\" \"~/src/web\"" "(input \"api\" \"~/src/web\"" "paths-ok")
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

(define (place-file dir name src)
  (make-directory* (build-path dir name))
  (display-to-file (string-append "#lang ponteggio\n" src) (build-path dir name "ponteggio.rkt") #:exists 'truncate)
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
  (says "(tools (go 1.24))" "the version of go is a string")
  (says "(services (postgres 5432) (admin 5432))" "postgres and admin are both on port 5432")
  (says "(tool (go \"1.24\"))" "is not one of them")
  (says "(tools (go \"1.24\"))\n(tools (node \"22\"))" "tools appears twice")
  (says "(uses (x \"~/x\" main writable))" "x is write or read")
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
    (display-to-file (string-append "#lang ponteggio\n" src) (in-issue "mnt" name "ponteggio.rkt") #:exists 'truncate))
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
  (check-equal? (file->string (in-issue "check" "converged")) "fail\n")
  (check-equal? (file->string (in-issue "landing")) "go 1.24\nnodejs 22\n")
  (check-true (string-prefix? (file->string (in-issue "term")) "#lang prospettiva"))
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
