#lang racket/base
;; ponteggio DIR [BOTTEGA-URL]        compone la issue di DIR (compose.rkt)
;; ponteggio enter DIR [BOTTEGA-URL]  la compone ed entra (ponteggio/ARCHITECTURE.md §6): una sessione
;;                                    tmux col nome della issue, e ogni sua finestra è nel luogo
;; Il luogo è un namespace bwrap: /nix, /etc e il sistema in lettura, la issue in scrittura, i repo in
;; lettura o in scrittura secondo la issue, una HOME vuota tranne git, ssh e Claude Code. Gli strumenti
;; sono quelli d'atterraggio, dalla devShell della issue (.ponteggio/env).
;; ponytail: il PATH del profilo utente resta dopo l'atterraggio (claude, tmux, git vengono da lì);
;; un luogo che non vede altro chiederà di dichiarare anche questi.

(require racket/string racket/system racket/list racket/file racket/port "compose.rkt" "read.rkt")
(provide bwrap-args)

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

;; Gli argomenti di bwrap per il luogo di dir: ciò che si vede, e come.
(define (bwrap-args dir)
  (define d (path->string dir))
  (define home (getenv "HOME"))
  (define (in-home p) (string-append home "/" p))
  (define here (read-place (build-path dir "ponteggio.rkt")))
  (append
   '("--ro-bind" "/nix" "/nix" "--ro-bind" "/etc" "/etc"
     "--ro-bind-try" "/run/current-system" "/run/current-system"
     "--dev" "/dev" "--proc" "/proc" "--tmpfs" "/tmp" "--unshare-pid" "--unshare-ipc")
   (list "--tmpfs" home)
   (append* (for/list ([p '(".gitconfig" ".config/git" ".ssh")]) (list "--ro-bind-try" (in-home p) (in-home p))))
   (append* (for/list ([p '(".claude" ".claude.json")]) (list "--bind-try" (in-home p) (in-home p))))
   (list "--bind" d d)
   ;; un worktree scrive nel .git del repo: lo si vede con lo stesso accesso del montaggio
   (append* (for/list ([i (hash-ref here 'inputs)])
              (define m (path->string (build-path dir "mnt" (hash-ref i 'name))))
              (define common (git m "rev-parse" "--path-format=absolute" "--git-common-dir"
                                  #:or-fail (format "~a: il .git del montaggio" (hash-ref i 'name))))
              (if (equal? (hash-ref i 'access) "read-only")
                  (list "--ro-bind" common common "--ro-bind" m m)
                  (list "--bind" common common))))
   (list "--chdir" d "--clearenv"
         "--setenv" "HOME" home
         "--setenv" "USER" (or (getenv "USER") "")
         "--setenv" "TERM" (or (getenv "TERM") "xterm-256color")
         "--setenv" "LANG" (or (getenv "LANG") "C.UTF-8")
         "--setenv" "PATH" (format "/etc/profiles/per-user/~a/bin:/run/current-system/sw/bin" (or (getenv "USER") "")))))

(define (sh-quote s) (string-append "'" (string-replace s "'" "'\\''") "'"))

;; .ponteggio/env: la devShell; .ponteggio/shell: la porta, un comando che apre una shell nel luogo.
(define (door! dir)
  (define gen (build-path dir ".ponteggio"))
  (define env (build-path gen "env"))
  (define nix (or (find-executable-path "nix") (oops* "nix non è nel PATH")))
  (define dev (with-output-to-string (λ () (unless (system* nix "print-dev-env" (string-append "path:" (path->string gen)))
                                             (oops* "la devShell della issue non si costruisce")))))
  (call-with-output-file env #:exists 'truncate
    (λ (out)
      (write-string dev out)
      (fprintf out "\nexport TMPDIR=/tmp TMP=/tmp TEMP=/tmp TEMPDIR=/tmp\nPS1=~a\n"
               (sh-quote (format "[~a] \\w \\$ " (issue-name dir))))))
  (define bwrap (or (find-executable-path "bwrap") (oops* "bwrap non è nel PATH")))
  (define shell (build-path gen "shell"))
  (call-with-output-file shell #:exists 'truncate
    (λ (out)
      (fprintf out "#!/bin/sh\n# La porta della issue, scritta da ponteggio enter: una shell nel luogo.\nexec ~a \\\n  ~a \\\n  bash --rcfile ~a -i\n"
               (sh-quote (path->string bwrap))
               (string-join (map sh-quote (bwrap-args dir)) " ")
               (sh-quote (path->string env)))))
  (file-or-directory-permissions shell #o755)
  (path->string shell))

(define (enter dir bottega)
  (compose! dir bottega)
  (define shell (with-handlers ([exn:fail? (λ (e) (eprintf "non si entra: ~a\n" (exn-message e)) (exit 1))])
                  (door! dir)))
  (define name (issue-name dir))
  (define tmux (find-executable-path "tmux"))
  (cond
    [(not tmux) (exit (if (system* shell) 0 1))]
    [else
     ;; rientrare riattacca la stessa sessione; ogni finestra nuova apre la stessa porta
     (unless (parameterize ([current-error-port (open-output-nowhere)]) (system* tmux "has-session" "-t" (string-append "=" name)))
       (system* tmux "new-session" "-d" "-s" name "-c" (path->string dir) shell)
       (system* tmux "set-option" "-t" name "default-command" shell))
     (exit (if (system* tmux (if (getenv "TMUX") "switch-client" "attach-session") "-t" (string-append "=" name)) 0 1))]))

(module+ main
  (define args (vector->list (current-command-line-arguments)))
  (define-values (verb rest) (if (and (pair? args) (equal? (car args) "enter")) (values enter (cdr args)) (values compose! args)))
  (when (null? rest) (eprintf "uso: ponteggio [enter] DIR [BOTTEGA-URL]\n") (exit 2))
  (verb (expand (car rest)) (if (pair? (cdr rest)) (cadr rest) "github:avit-io/bottega")))
