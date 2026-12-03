#lang racket/base
;; ponteggio DIR [BOTTEGA-URL]        compone la issue di DIR (compose.rkt)
;; ponteggio enter DIR [BOTTEGA-URL]  la compone ed entra (ponteggio/ARCHITECTURE.md §6): una sessione
;;                                    tmux col nome della issue, una finestra alla radice e una sul
;;                                    primo repo in scrittura, e ogni finestra è nel luogo; fuori, il
;;                                    factotum. Gli altri repo sono ai percorsi di sempre: ci si va con cd
;; ponteggio close DIR [BOTTEGA-URL]  la chiude (§6, §9 passo 5): rifiuta finché i repo non convergono
;;                                    o c'è lavoro non committato; poi chiude la sessione e il factotum,
;;                                    toglie i worktree e lascia i branch con dei commit, per la PR
;; ponteggio factotum DIR             il factotum della issue, fuori dal luogo (factotum.rkt, §7)
;; ponteggio credential AZIONE        dentro: il credential.helper di git
;; ponteggio aws PROFILO              dentro: il credential_process di aws
;; ponteggio kube NOME                dentro: il plugin exec di kubectl
;; Il luogo è un namespace bwrap: /nix, /etc e il sistema in lettura, la issue in scrittura, i repo in
;; lettura o in scrittura secondo la issue, ai loro percorsi di sempre, la HOME di chi entra in lettura (lo stato in scrittura), ssh senza
;; chiavi private (le firma il factotum) e Claude Code. Gli strumenti sono quelli d'atterraggio, dalla devShell della issue (.ponteggio/env).
;; ponytail: il PATH del profilo utente resta dopo l'atterraggio (claude, tmux, git vengono da lì);
;; un luogo che non vede altro chiederà di dichiarare anche questi.

(require racket/string racket/system racket/list racket/file racket/port racket/path file/glob json "compose.rkt" "read.rkt" "factotum.rkt")
(provide bwrap-args home-args env-tail door-script gitfiles! ssh-config! inline-includes close-issue aws-config aws-region place-kubeconfig)

(define (oops* fmt . args) (raise-user-error (apply format fmt args)))
(define (expand p) (simplify-path (path->complete-path (expand-user-path p))))
(define (dotted v) (if (equal? v "") "qualunque" v))
(define (issue-name dir) (let-values ([(_ n __) (split-path dir)]) (path->string n)))

(define (compose! dir bottega)
  (with-handlers ([exn:fail? (λ (e) (eprintf "non si compone: ~a\n" (exn-message e)) (exit 1))])
    (define-values (landing converged?) (compose-issue dir bottega))
    (printf "composta: ~a\n" (path->string dir))
    (for ([t landing]) (printf "  ~a ~a\n" (hash-ref t 'name) (dotted (hash-ref t 'version))))
    (displayln (if converged? "convergente: si può chiudere" "aperta: i repo non sono ancora all'atterraggio"))))

;; I montaggi di dir, ciascuno con i suoi nomi. Dentro il luogo un repo sta al percorso di sempre,
;; quello scritto in (uses …): ~/personal/bottega è il worktree della issue, e fuori resta il
;; checkout di sempre. Lo stesso nome, un altro oggetto, secondo il namespace (§6).
;; Il nome però faceva due lavori: la cartella del repo e la strada per il suo .git, che il file .git
;; del worktree indica come ~/personal/bottega/.git/worktrees/<wt>. Dentro, i due lavori si separano:
;;   git-home  /n/<issue>/git/<nome>: il .git comune, lo stesso di fuori, con l'accesso del montaggio
;;   gitfile   .ponteggio/git/<nome>: «gitdir: <git-home>/worktrees/<wt>», montato sopra il file .git
;;             del worktree, al percorso di sempre e in mnt/. Il file vero non cambia: fuori il
;;             worktree resta quello che è, e git ne ritrova i metadati.
(struct mount (name access mnt home common git-home wt gitfile))

(define (mounts dir)
  (define here (read-place (build-path dir "ponteggio.rkt")))
  (for/list ([i (hash-ref here 'inputs)])
    (define name (hash-ref i 'name))
    (define m (path->string (build-path dir "mnt" name)))
    (define (ask what . args) (apply git m #:or-fail (format "~a: ~a" name what) args))
    (mount name (hash-ref i 'access) m
           (path->string (expand (hash-ref i 'path)))
           (ask "il .git del montaggio" "rev-parse" "--path-format=absolute" "--git-common-dir")
           (format "/n/~a/git/~a" (issue-name dir) name)
           ;; il nome sotto .git/worktrees/ lo sceglie git, e in caso di collisione non è il nome
           (path->string (file-name-from-path (ask "il worktree del montaggio" "rev-parse" "--absolute-git-dir")))
           (path->string (build-path dir ".ponteggio" "git" name)))))

(define (gitdir-line m) (format "gitdir: ~a/worktrees/~a\n" (mount-git-home m) (mount-wt m)))

;; Gli argomenti di bwrap per il luogo di dir: ciò che si vede, e come. Da dove si parte lo decide
;; la porta (door-script), secondo la directory in cui la si apre.
(define (bwrap-args dir)
  (define d (path->string dir))
  (define home (getenv "HOME"))
  (define (in-home p) (string-append home "/" p))
  (define secrets (read-secrets dir))
  (define (values-of kind) (for/list ([s secrets] #:when (equal? (cadr s) kind)) (caddr s)))
  (define hosts (values-of "git"))
  (define keys (values-of "ssh"))
  (define profiles (values-of "aws"))
  (define kubes (values-of "kube"))
  (append
   '("--ro-bind" "/nix" "/nix" "--ro-bind" "/etc" "/etc"
     "--ro-bind-try" "/run/current-system" "/run/current-system"
     "--dev" "/dev" "--proc" "/proc" "--tmpfs" "/tmp" "--unshare-pid" "--unshare-ipc")
   (home-args home)
   ;; ~/.ssh senza chiavi private: la configurazione, gli host noti e il .pub delle chiavi dichiarate.
   ;; ssh, quando la privata manca e c'è il .pub, firma con l'agent: quello del factotum (§7).
   ;; Il resto di ~/.ssh si può scrivere (un ControlPath) ma non esce dal luogo.
   ;; config è la copia della porta (ssh-config!): ssh vuole il file suo, e un link nello store è di
   ;; root, che nel namespace utente di bwrap diventa nobody («Bad owner or permissions»).
   ;; Così anche /etc/ssh/ssh_config, montato sul suo bersaglio: bwrap non monta sopra un link.
   (if (directory-exists? (in-home ".ssh"))
       (list "--tmpfs" (in-home ".ssh")
             "--ro-bind-try" (path->string (build-path dir ".ponteggio" "ssh" "config")) (in-home ".ssh/config"))
       '())
   (let ([sys "/etc/ssh/ssh_config"])
     (if (file-exists? sys)
         (list "--ro-bind-try" (path->string (build-path dir ".ponteggio" "ssh" "ssh_config"))
               (path->string (normalize-path sys)))
         '()))
   (if (directory-exists? (in-home ".ssh"))
       (append* (for/list ([p (cons "known_hosts" (for/list ([k keys]) (string-append k ".pub")))])
                  (list "--ro-bind-try" (in-home (string-append ".ssh/" p)) (in-home (string-append ".ssh/" p)))))
       '())
   (list "--bind" d d)
   ;; un worktree scrive nel .git del repo: lo si vede con lo stesso accesso del montaggio
   (append* (for/list ([m (mounts dir)])
              (define b (if (equal? (mount-access m) "read-only") "--ro-bind" "--bind"))
              (append
               (list b (mount-common m) (mount-git-home m)
                     b (mount-mnt m) (mount-home m))
               (if (equal? b "--ro-bind") (list "--ro-bind" (mount-mnt m) (mount-mnt m)) '())
               (list "--ro-bind" (mount-gitfile m) (string-append (mount-home m) "/.git")
                     "--ro-bind" (mount-gitfile m) (string-append (mount-mnt m) "/.git")))))
   (resolver-args)
   ;; il factotum (§7): la directory del suo socket
   (if (null? secrets) '() (list "--bind-try" (path->string (socket-dir (issue-name dir))) (factotum-home dir)))
   ;; l'ambiente: bwrap applica le opzioni in ordine, quindi ogni --setenv va dopo --clearenv
   (list "--clearenv"
         "--setenv" "HOME" home
         "--setenv" "USER" (or (getenv "USER") "")
         "--setenv" "TERM" (or (getenv "TERM") "xterm-256color")
         "--setenv" "LANG" (or (getenv "LANG") "C.UTF-8")
         "--setenv" "PATH" (format "/etc/profiles/per-user/~a/bin:/run/current-system/sw/bin" (or (getenv "USER") "")))
   ;; aws e kubectl leggono la config della porta (aws-config!, kube-config!): i profili e i kubeconfig
   ;; dichiarati, e al posto delle credenziali un processo che chiede al factotum. ~/.aws e ~/.kube
   ;; sono coperti (home-masks); la config sta nella issue, che si scrive (kubectl use-context)
   (if (null? profiles) '()
       (list "--setenv" "AWS_CONFIG_FILE" (path->string (build-path dir ".ponteggio" "aws" "config"))
             "--setenv" "AWS_SHARED_CREDENTIALS_FILE" "/dev/null"))
   (if (null? kubes) '()
       (list "--setenv" "KUBECONFIG" (path->string (build-path dir ".ponteggio" "kube" "config"))))
   ;; ssh e la firma dei commit chiedono all'agent di confine del factotum, che vede solo le chiavi dichiarate
   (if (null? keys) '() (list "--setenv" "SSH_AUTH_SOCK" (string-append (factotum-home dir) "/agent")))
   ;; git chiede al factotum le credenziali degli host dichiarati, e solo a lui: gli helper di sempre
   ;; per quell'host si azzerano (una voce vuota), senza toccare la configurazione di git
   (if (and (null? hosts) (null? profiles) (null? kubes)) '()
       (list "--setenv" "PONTEGGIO_FACTOTUM" (string-append (factotum-home dir) "/sock")))
   (if (null? hosts) '()
       (append
        (list "--setenv" "GIT_CONFIG_COUNT" (number->string (* 2 (length hosts))))
        (append*
         (for/list ([h hosts] [k (in-naturals)])
           (define key (format "credential.https://~a.helper" h))
           (list "--setenv" (format "GIT_CONFIG_KEY_~a" (* 2 k)) key
                 "--setenv" (format "GIT_CONFIG_VALUE_~a" (* 2 k)) ""
                 "--setenv" (format "GIT_CONFIG_KEY_~a" (add1 (* 2 k))) key
                 "--setenv" (format "GIT_CONFIG_VALUE_~a" (add1 (* 2 k))) (format "!~a credential" (self)))))))))

;; La casa di chi entra (§6): intera, in sola lettura, come fuori, così editor, shell e la loro
;; configurazione sono quelli di sempre. Si scrive lo stato (home-state: cache, undo, cronologia,
;; Claude Code), condiviso con fuori; si coprono le credenziali (home-masks), che nel luogo passano
;; solo dal factotum (§7). ~/.ssh lo copre bwrap-args, con dentro ciò che ssh può vedere.
;; Si copre solo ciò che c'è: sotto una casa in sola lettura bwrap non può creare un punto di montaggio.
;; ponytail: un elenco fisso di posti noti; una credenziale altrove si vede, e va aggiunta qui.
(define home-state
  '(".cache" ".local/state" ".local/share" ".claude" ".claude.json"
    ".config/nushell/history.txt" ".bash_history" ".zsh_history"))
(define home-masked-dirs
  '(".aws" ".kube" ".azure" ".config/gcloud" ".config/gh" ".gnupg" ".secrets" ".password-store"
    ".docker" ".config/sops" ".local/share/keyrings"))
(define home-masked-files '(".netrc" ".git-credentials" ".config/git/credentials" ".npmrc" ".pypirc"))

(define (home-args home)
  (define (in-home p) (string-append home "/" p))
  (append
   (list "--ro-bind" home home)
   (append* (for/list ([p home-state] #:when (or (directory-exists? (in-home p)) (file-exists? (in-home p))))
              (list "--bind" (in-home p) (in-home p))))
   ;; dopo lo stato: ~/.local/share si scrive, i keyring dentro no
   (append* (for/list ([p home-masked-dirs] #:when (directory-exists? (in-home p))) (list "--tmpfs" (in-home p))))
   (append* (for/list ([p home-masked-files] #:when (file-exists? (in-home p))) (list "--ro-bind" "/dev/null" (in-home p))))))

;; /etc si vede, ma /etc/resolv.conf è spesso un link fuori da /etc (WSL: /mnt/wsl/resolv.conf,
;; systemd-resolved: /run/systemd/resolve/…): senza il bersaglio, nel luogo i nomi non si risolvono.
(define (resolver-args)
  (define conf "/etc/resolv.conf")
  (define target (and (link-exists? conf) (path->string (normalize-path conf))))
  (if (and target (not (string-prefix? target "/etc/"))) (list "--ro-bind-try" target target) '()))

;; Dentro, il factotum della issue è in /n/<issue>/factotum, come il .git comune in /n/<issue>/git.
(define (factotum-home dir) (format "/n/~a/factotum" (issue-name dir)))

;; ponteggio stesso: il wrapper lo dice in PONTEGGIO; fuori da Nix, quello nel PATH.
(define (self) (or (getenv "PONTEGGIO") (let ([p (find-executable-path "ponteggio")]) (and p (path->string p))) "ponteggio"))

(define (sh-quote s) (string-append "'" (string-replace s "'" "'\\''") "'"))

;; La porta: uno script che apre una shell nel luogo, partendo da dove lo si apre se è nel luogo.
;; Un percorso di sempre resta com'è (dentro è il montaggio), mnt/<nome> diventa il percorso di
;; sempre, il resto della issue resta com'è; fuori dal luogo si parte dalla radice. Così una finestra
;; o uno split di tmux con #{pane_current_path} riparte dove si era: tmux vede da fuori la directory
;; di una shell nel luogo, e la vede col nome di sempre.
(define (door-script dir bwrap env)
  (define d (path->string dir))
  (define ms (mounts dir))
  (string-append
   "#!/bin/sh\n# La porta della issue, scritta da ponteggio enter: una shell nel luogo.\n"
   (format "here=~a\n" (sh-quote d))
   "case \"$PWD/\" in\n"
   (string-append*
    (for/list ([m ms])
      (format "  ~a/*) here=~a${PWD#~a} ;;\n" (sh-quote (mount-mnt m)) (sh-quote (mount-home m)) (sh-quote (mount-mnt m)))))
   ;; una directory che c'è solo nel checkout di sempre (ignorata da git) dentro non esiste: lo si
   ;; chiede da fuori a mnt/<nome>, e se manca si parte dalla radice del repo, invece di un bwrap che
   ;; non riesce a entrarci e chiude la finestra
   (string-append*
    (for/list ([m ms])
      (define-values (h n) (values (sh-quote (mount-home m)) (sh-quote (mount-mnt m))))
      (format "  ~a/*) if [ -d ~a\"${PWD#~a}\" ]; then here=$PWD; else here=~a; fi ;;\n" h n h h)))
   (format "  ~a/*) here=$PWD ;;\nesac\n" (sh-quote d))
   (format "exec ~a \\\n  ~a \\\n  --chdir \"$here\" \\\n  bash --rcfile ~a -i\n"
           (sh-quote bwrap)
           (string-join (map sh-quote (bwrap-args dir)) " ")
           (sh-quote env))))

;; .ponteggio/env: la devShell; .ponteggio/git/<nome>: i file .git del luogo; .ponteggio/shell: la porta.
;; La shell di chi entra: $PONTEGGIO_SHELL (per esempio banco), o quella di tmux, se c'è, o $SHELL. La porta carica l'ambiente
;; d'atterraggio con bash (è il formato di nix print-dev-env) e, se la shell è un'altra, la apre
;; al suo posto: l'ambiente passa, esportato.
(define (user-shell)
  (define tmux (find-executable-path "tmux"))
  (define from-tmux
    (and tmux (let ([o (with-output-to-string
                         (λ () (parameterize ([current-error-port (open-output-nowhere)])
                                 (system* tmux "show-options" "-gv" "default-shell"))))])
                (and (non-empty-string? (string-trim o)) (string-trim o)))))
  (or (getenv "PONTEGGIO_SHELL") from-tmux (getenv "SHELL") "bash"))

(define (env-tail shell)
  (if (regexp-match? #rx"(^|/)bash$" shell) "" (format "exec ~a\n" (sh-quote shell))))

;; Il PATH della devShell, senza quello di fuori che print-dev-env gli accoda: gli strumenti del
;; luogo. Banco ne fa i suoi nomi (banco/ARCHITECTURE.md, P5).
(define (landing-path dev)
  (cond [(regexp-match #rx"\nPATH='([^']*)'\n" dev) => cadr] [else ""]))

(define (door! dir)
  (define gen (build-path dir ".ponteggio"))
  (define env (build-path gen "env"))
  (define nix (or (find-executable-path "nix") (oops* "nix non è nel PATH")))
  (define dev (with-output-to-string (λ () (unless (system* nix "print-dev-env" (string-append "path:" (path->string gen)))
                                             (oops* "la devShell della issue non si costruisce")))))
  (call-with-output-file env #:exists 'truncate
    (λ (out)
      (write-string dev out)
      (fprintf out "\nexport TMPDIR=/tmp TMP=/tmp TEMP=/tmp TEMPDIR=/tmp PONTEGGIO_ISSUE=~a PONTEGGIO_PATH=~a PONTEGGIO_TERM=~a\nPS1=~a\n~a"
               (sh-quote (issue-name dir)) (sh-quote (landing-path dev)) (sh-quote (path->string (build-path gen "term.rkt"))) (sh-quote (format "[~a] \\w \\$ " (issue-name dir))) (env-tail (user-shell)))))
  (gitfiles! dir)
  (ssh-config! dir)
  (aws-config! dir)
  (kube-config! dir)
  (make-directory* (socket-dir (issue-name dir)))
  (define bwrap (or (find-executable-path "bwrap") (oops* "bwrap non è nel PATH")))
  (define shell (build-path gen "shell"))
  (call-with-output-file shell #:exists 'truncate
    (λ (out) (write-string (door-script dir (path->string bwrap) (path->string env)) out)))
  (file-or-directory-permissions shell #o755)
  (path->string shell))

;; .ponteggio/ssh/: copie della configurazione di ssh, di chi entra (vedi bwrap-args). ssh controlla
;; che i suoi file, e quelli che includono, siano dell'utente o di root; nel luogo root è nobody.
;;   config      ~/.ssh/config
;;   ssh_config  /etc/ssh/ssh_config, con gli Include assoluti espansi sul posto
;; Non sono segreti; le chiavi restano fuori.
;; ponytail: un livello di Include, solo percorsi assoluti (quelli del sistema); uno relativo resta com'è.
;; .ponteggio/aws/config: il ~/.aws/config del luogo. Un profilo per segreto aws dichiarato, con
;; la regione di fuori e, al posto delle chiavi, il credential_process che chiede al factotum.
(define (aws-config! dir)
  (define profiles (for/list ([s (read-secrets dir)] #:when (equal? (cadr s) "aws")) (caddr s)))
  (define f (build-path dir ".ponteggio" "aws" "config"))
  (define outside (build-path (getenv "HOME") ".aws" "config"))
  (make-parent-directory* f)
  (call-with-output-file f #:exists 'truncate
    (λ (out) (write-string (aws-config profiles (if (file-exists? outside) (file->string outside) "") (self)) out))))

;; → il testo della config: per ogni profilo la sezione, la regione di fuori se c'è, il processo
(define (aws-config profiles outside self)
  (string-append*
   (for/list ([p profiles])
     (define region (aws-region outside p))
     (string-append (if (equal? p "default") "[default]\n" (format "[profile ~a]\n" p))
                    (if region (format "region = ~a\n" region) "")
                    (format "credential_process = ~a aws ~a\n\n" self p)))))

;; La regione di un profilo in un ~/.aws/config: la sezione [profile P] (o [default]), la riga region.
(define (aws-region text profile)
  (define header (if (equal? profile "default") "[default]" (format "[profile ~a]" profile)))
  (let loop ([ls (string-split text "\n")] [in? #f])
    (cond [(null? ls) #f]
          [else
           (define l (string-trim (car ls)))
           (cond [(string-prefix? l "[") (loop (cdr ls) (equal? l header))]
                 [(and in? (regexp-match #px"^region\\s*=\\s*(\\S+)" l)) => cadr]
                 [else (loop (cdr ls) in?)])])))

;; .ponteggio/kube/config: il ~/.kube/config del luogo. Un contesto per kubeconfig dichiarato, col
;; suo cluster (server e CA: non sono segreti) e, per utente, solo il plugin exec che chiede al factotum.
;; Nessun token, nessun certificato client, nessun comando di fuori.
(define (kube-config! dir)
  (define ks (for/list ([s (read-secrets dir)] #:when (equal? (cadr s) "kube")) (caddr s)))
  (define f (build-path dir ".ponteggio" "kube" "config"))
  (make-parent-directory* f)
  (define views (for*/list ([k ks] [v (in-value (kube-view k))]) (if v (cons k v) (begin (eprintf "~a: kubeconfig non trovato fuori\n" k) #f))))
  (call-with-output-file f #:exists 'truncate
    (λ (out) (write-string (jsexpr->string (place-kubeconfig (filter values views) (self))) out))))

;; views: ((nome . vista di fuori) …) → il kubeconfig del luogo, come jsexpr
(define (place-kubeconfig views self)
  (define (first-of v k) (let ([l (hash-ref v k '())]) (and (pair? l) (car l))))
  (hasheq 'apiVersion "v1" 'kind "Config"
          'current-context (if (pair? views) (car (car views)) "")
          'clusters (for/list ([kv views] #:when (first-of (cdr kv) 'clusters))
                      (hasheq 'name (car kv) 'cluster (hash-ref (first-of (cdr kv) 'clusters) 'cluster)))
          'contexts (for/list ([kv views])
                      (define ctx (let ([c (first-of (cdr kv) 'contexts)]) (if c (hash-ref c 'context) (hasheq))))
                      (hasheq 'name (car kv)
                              'context (let ([base (hasheq 'cluster (car kv) 'user (car kv))])
                                         (if (hash-ref ctx 'namespace #f) (hash-set base 'namespace (hash-ref ctx 'namespace)) base))))
          'users (for/list ([kv views])
                   (define u (let ([u (first-of (cdr kv) 'users)]) (if u (hash-ref u 'user) (hasheq))))
                   (define api (let ([e (hash-ref u 'exec #f)]) (if e (hash-ref e 'apiVersion) "client.authentication.k8s.io/v1beta1")))
                   (hasheq 'name (car kv)
                           'user (hasheq 'exec (hasheq 'apiVersion api 'command self 'args (list "kube" (car kv))
                                                       'interactiveMode "Never"))))))

(define (ssh-config! dir)
  (define gen (build-path dir ".ponteggio" "ssh"))
  (make-directory* gen)
  (define (copy! src name [transform values])
    (define dst (build-path gen name))
    (cond [(file-exists? src)
           (call-with-output-file dst #:exists 'truncate (λ (out) (write-string (transform (file->string src)) out)))
           (file-or-directory-permissions dst #o600)]
          [(file-exists? dst) (delete-file dst)]))
  (copy! (build-path (getenv "HOME") ".ssh" "config") "config")
  (copy! "/etc/ssh/ssh_config" "ssh_config" inline-includes))

(define (inline-includes text)
  (string-append*
   (for/list ([l (string-split text "\n" #:trim? #f)])
     (define m (regexp-match #px"^\\s*Include\\s+(/\\S+)\\s*$" l))
     (define included (if m (glob (cadr m)) '()))
     (if (pair? included)
         (string-append* (format "# ~a\n" l) (for/list ([f included]) (string-append (file->string f) "\n")))
         (string-append l "\n")))))

(define (gitfiles! dir)
  (for ([m (mounts dir)])
    (make-parent-directory* (mount-gitfile m))
    (call-with-output-file (mount-gitfile m) #:exists 'truncate (λ (out) (write-string (gitdir-line m) out)))))

;; Chiudere (§6): uscire chiede la convergenza, e il lavoro non si perde come effetto collaterale.
;; Si ricompone (le dichiarazioni nei montaggi come sono ora), e si rifiuta dicendo perché: ciò che
;; dice check/converged, o i montaggi con lavoro non committato. Altrimenti la sessione tmux si chiude
;; (con lei il factotum, e i sì dati per la sessione), i worktree si tolgono, e per ogni repo in
;; scrittura il branch della issue resta se ha dei commit (è la PR) o si toglie se non ne ha.
;; Restano ponteggio.rkt, lock, term, log: la storia della issue. → le righe del resoconto.
(define (close-issue dir bottega)
  (define name (issue-name dir))
  (define-values (_ converged?) (compose-issue dir bottega))
  (unless converged?
    (oops* "non si chiude, i repo non sono all'atterraggio: ~a"
           (string-join (cdr (file->lines (build-path dir "check" "converged"))) "; ")))
  (define ms (mounts dir))
  (define dirty
    (for/list ([m ms] #:when (non-empty-string? (git (mount-mnt m) "status" "--porcelain" #:or-fail (mount-name m))))
      (mount-name m)))
  (unless (null? dirty)
    (oops* "non si chiude, lavoro non committato in ~a: o un commit, o via" (string-join dirty ", ")))
  (define tmux (find-executable-path "tmux"))
  (when (and tmux (parameterize ([current-error-port (open-output-nowhere)])
                    (system* tmux "has-session" "-t" (string-append "=" name))))
    (system* tmux "kill-session" "-t" (string-append "=" name)))
  (define sd (socket-dir name))
  (when (directory-exists? sd) (delete-directory/files sd))
  (define lock (read-lock (build-path dir "lock")))
  (define report
    (for/list ([m ms])
      (define repo (mount-home m))
      (define read-only? (equal? (mount-access m) "read-only"))
      (define ahead (if read-only? 0
                        (string->number (git (mount-mnt m) "rev-list" "--count" (string-append (hash-ref lock (mount-name m)) "..HEAD")
                                             #:or-fail (mount-name m)))))
      (git repo "worktree" "remove" (mount-mnt m) #:or-fail (format "~a: togliere il worktree" (mount-name m)))
      (cond [read-only? (format "~a: in lettura, tolto" (mount-name m))]
            [(zero? ahead) (git repo "branch" "-D" name #:or-fail (format "~a: togliere il branch ~a" (mount-name m) name))
                           (format "~a: nessun commit, tolto anche il branch ~a" (mount-name m) name)]
            [else (format "~a: il branch ~a ha ~a commit, pronto per la PR" (mount-name m) name ahead)])))
  (call-with-output-file (build-path dir "status") #:exists 'truncate (λ (out) (displayln "closed" out)))
  (call-with-output-file (build-path dir "log") #:exists 'append
    (λ (out) (for ([l (cons "chiusa" report)]) (displayln l out))))
  report)

(define (close! dir bottega)
  (with-handlers ([exn:fail? (λ (e) (eprintf "~a\n" (exn-message e)) (exit 1))])
    (for ([l (close-issue dir bottega)]) (displayln l))
    (printf "chiusa: ~a\n" (path->string dir))))

(define (enter dir bottega)
  (compose! dir bottega)
  (define shell (with-handlers ([exn:fail? (λ (e) (eprintf "non si entra: ~a\n" (exn-message e)) (exit 1))])
                  (door! dir)))
  (define name (issue-name dir))
  (define tmux (find-executable-path "tmux"))
  (cond
    [(not tmux)
     ;; senza tmux la shell ha il terminale: nessuno può confermare, e un segreto con conferma resta chiuso
     (unless (null? (read-secrets dir)) (thread (λ () (serve dir name #:ask (λ _ 'no)))))
     (exit (if (system* shell) 0 1))]
    [else
     ;; rientrare riattacca la stessa sessione; ogni finestra nuova apre la stessa porta, da dove si è.
     ;; Una finestra alla radice (Claude Code vede tutta la issue) e una sul primo repo in scrittura, al
     ;; percorso di sempre: tmux ci entra da fuori, dov'è il checkout di sempre, e la porta lo apre nel
     ;; luogo. Non una per repo: con cento repo sarebbero cento. Gli altri sono ai percorsi di sempre.
     (unless (parameterize ([current-error-port (open-output-nowhere)]) (system* tmux "has-session" "-t" (string-append "=" name)))
       (system* tmux "new-session" "-d" "-s" name "-n" "luogo" "-c" (path->string dir) shell)
       (system* tmux "set-option" "-t" name "default-command" shell)
       ;; il factotum gira fuori dal luogo, nella sua finestra: lì si vede ogni uso di un segreto
       (unless (null? (read-secrets dir))
         (system* tmux "new-window" "-d" "-t" (string-append "=" name ":") "-n" "factotum" "-c" (path->string dir)
                  (format "exec ~a factotum ~a" (sh-quote (self)) (sh-quote (path->string dir)))))
       (for ([m (mounts dir)] #:unless (equal? (mount-access m) "read-only") #:final #t)
         (system* tmux "new-window" "-d" "-t" (string-append "=" name ":") "-n" (mount-name m) "-c" (mount-home m) shell)))
     (exit (if (system* tmux (if (getenv "TMUX") "switch-client" "attach-session") "-t" (string-append "=" name)) 0 1))]))

(module+ main
  (define args (vector->list (current-command-line-arguments)))
  (when (and (pair? args) (member (car args) '("aws" "kube")) (pair? (cdr args)))
    (named-credentials (car args) (cadr args)))
  (when (and (pair? args) (equal? (car args) "credential"))
    (credential (if (pair? (cdr args)) (cadr args) ""))
    (exit 0))
  (when (and (pair? args) (equal? (car args) "factotum") (pair? (cdr args)))
    (define dir (expand (cadr args)))
    (serve dir (issue-name dir)))
  (define-values (verb rest)
    (cond [(and (pair? args) (equal? (car args) "enter")) (values enter (cdr args))]
          [(and (pair? args) (equal? (car args) "close")) (values close! (cdr args))]
          [else (values compose! args)]))
  (when (null? rest) (eprintf "uso: ponteggio [enter | close] DIR [BOTTEGA-URL]\n") (exit 2))
  (verb (expand (car rest)) (if (pair? (cdr rest)) (cadr rest) "github:avit-io/bottega")))
