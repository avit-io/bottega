#lang racket/base
;; The two trial worlds of MONDI.md §7: a description is realized into a plan nobody wrote, a
;; description that cannot be realized is refused before anything runs, and a wanted state is
;; reached once.

(require rackunit racket/port racket/string racket/file banco/main)

(define (session . lines)
  (with-output-to-string
    (λ ()
      (call-with-session
       (λ ()
         (define in (open-input-string (apply string-append (map (λ (l) (string-append l "\n")) lines))))
         (let loop ()
           (define stx (read-syntax 'test in))
           (unless (eof-object? stx) (eval-line stx) (loop))))))))

(define (says? out s) (regexp-match? (regexp-quote s) out))

;; --- consegna: the order comes from the needs, not from the order written ---
(define targets
  (string-append "(list (target \"deploy\" (exec \"kubectl\" (list \"apply\")) (list \"test\" \"image\"))"
                 " (target \"image\" (exec \"docker\" (list \"push\")) (list))"
                 " (target \"test\" (exec \"go\" (list \"test\")) (list)))"))
(define (consegna . lines) (apply session "(require cookbook/mondi/lib/consegna)" lines))

(let ([out (consegna (format "(claim d Delivery)\n(define d (delivery ~a))" targets)
                     "(claim tested (Precedes (program? \"go\" \"test\") (program? \"kubectl\" \"apply\") (deliver d)))"
                     "(define tested auto)"
                     "(claim pushed (Precedes (program? \"docker\" \"push\") (program? \"kubectl\" \"apply\") (deliver d)))"
                     "(define pushed auto)")])
  (check-false (says? out "✗") out))

;; a cycle, and a need nobody makes: not a Delivery, and the error says which target has no place
(check-true (says? (consegna (format "(claim d Delivery)\n(define d (delivery ~a))"
                                     (string-replace targets "(list \"push\")) (list))" "(list \"push\")) (list \"deploy\"))")))
                   "no proof of (Holds (placed? (:: \"test\" nil)) \"deploy\")"))
(check-true (says? (consegna (format "(claim d Delivery)\n(define d (delivery ~a))"
                                     (string-replace targets "\"image\"))" "\"scan\"))")))
                   "no proof of (Holds (placed? (:: \"image\" (:: \"test\" nil))) \"deploy\")"))

;; --- files: want makes it so, once; missing-of and the questions only ask ---
(define dir (make-temporary-file "mondi~a" 'directory))
(make-directory (build-path dir "vecchio"))
(define casa "(claim casa (List Files))\n(define casa (list (dir \"note\") (file \"note/oggi.txt\" \"una riga\\n\") (gone \"vecchio\")))")
(define (luogo . lines) (apply session "(require banco/lib/files)" (format "(cd ~s)" (path->string dir)) casa lines))

(check-true (says? (luogo "(missing-of files casa)") "(gone \"vecchio\")"))
(check-true (directory-exists? (build-path dir "vecchio")))              ; asking touched nothing
(check-true (says? (luogo "(entries \".\")") "(list (entry #:name \"vecchio\" #:kind directory)) : (List Entry)"))
(check-true (says? (luogo "(want files casa)" "(missing-of files casa)") "nil : (List Files)"))
(check-equal? (file->string (build-path dir "note" "oggi.txt")) "una riga\n")
(check-false (directory-exists? (build-path dir "vecchio")))
(check-true (says? (luogo "(text \"note/oggi.txt\")") "\"una riga\\n\" : String"))
(check-true (says? (luogo "(entries \"note\")") "(entry #:name \"oggi.txt\" #:kind plain)"))
(check-true (says? (luogo "current-directory") (path->string (resolve-path dir))))
(define stamp (file-or-directory-modify-seconds (build-path dir "note" "oggi.txt")))
(sleep 1.1)
(void (luogo "(want files casa)"))                                               ; again: it is already so
(check-equal? (file-or-directory-modify-seconds (build-path dir "note" "oggi.txt")) stamp)
(void (luogo "(want files (list (file \"note/oggi.txt\" \"un'altra\\n\")))"))    ; another text: it is written
(check-equal? (file->string (build-path dir "note" "oggi.txt")) "un'altra\n")
(delete-directory/files dir)

;; --- M6: who describes sees a world's vocabulary, not what it is made with ---
;; (the described recipes of disegno, with their plans, are in tests/disegno.rkt)
(require bottega/check)
(check-not-exn (λ () (dynamic-require '(lib "cookbook/mondi/shop.rkt") #f)))
(define (describes . lines) (check-string (apply string-append (map (λ (l) (string-append l "\n")) lines))))

;; a description in the world's words checks
(check-not-exn
 (λ () (describes "(require disegno/lib/dagger disegno/lib/release)"
                  "(claim r Release)"
                  "(define r (release (list (target \"out\" (made (dir-at \"out\" empty)) (list)))))")))
;; the plan's constructors, the world's raw requests and its commands are not in scope
(define (hidden name . lines) (check-exn (regexp (regexp-quote name)) (λ () (apply describes "(require disegno/lib/dagger disegno/lib/release disegno/lib/go disegno/lib/aws)" lines)) name))
(hidden "unknown name: then" "(claim x (Export Dir))" "(define x (then (deliver (dir-at \"a\" empty)) (deliver (dir-at \"b\" empty))))")
(hidden "unknown name: overlay" "(claim x (Export Dir))" "(define x (overlay \"out\" empty))")
(hidden "unknown name: branch" "(claim x (→ Dir (Export Dir)))" "(define (x src) (branch (passes? (vetted src)) (deliver (dir-at \"a\" src)) (deliver (dir-at \"b\" src))))")
(hidden "unknown name: with-exec" "(claim c Container)" "(define c (with-exec (from (container) \"alpine:3.20\") (list \"rm\" \"-rf\" \"/\")))")
(hidden "unknown name: wanted" "(claim w Want)" "(define w (wanted (deliver (dir-at \"a\" empty))))")
(hidden "unknown name: s3-sync" "(claim x (→ Aws Bucket (Export Dir)))" "(define (x a b) (s3-sync a empty b /site))")
(check-exn #rx"has no exec" (λ () (describes "(require (only-in banco/lib/files exec))")))
;; a world, in a lib directory, is made with all of it
(check-not-exn (λ () (dynamic-require '(lib "banco/lib/files.rkt") #f)))
(check-not-exn (λ () (dynamic-require '(lib "cookbook/lib/environments.rkt") #f)))

;; --- what completes a description goes by identity, not by the scope of who writes it ---
;; the proof that every target finds its place is not written; written, it is still taken
(check-not-exn
 (λ () (describes "(require disegno/lib/dagger disegno/lib/release)"
                  "(claim r Release)"
                  "(define r (release (list (target \"out\" (made (dir-at \"out\" empty)) (list))) auto))")))
;; two targets with one name
(check-exn #rx"no proof of \\(Holds \\(once\\? "
           (λ () (describes "(require disegno/lib/dagger disegno/lib/release)"
                            "(claim r Release)"
                            "(define r (release (list (target \"a\" (made (dir-at \"a\" empty)) (list)) (target \"a\" (made (dir-at \"b\" empty)) (list)))))")))
;; where something else is expected, the error is about the type, not about a proof
(check-exn #rx"expected Nat, found"
           (λ () (describes "(require disegno/lib/dagger disegno/lib/release)" "(claim n Nat)" "(define n (release (list)))")))
;; auto refutes with constructors the description does not see (⋔-here, of bottega/lib/paths)
(check-not-exn
 (λ () (describes "(require disegno/lib/dagger disegno/lib/files)"
                  "(claim twice (¬ (Disjoint-writes (pipe empty (with-file /a \"1\") (with-file /a \"2\")))))"
                  "(define twice auto)")))

;; --- who makes worlds: a lib directory, or what the launcher says ---
;; the raw library of disegno shows a description its data, not its commands
(check-exn #rx"unknown name: with-exec"
           (λ () (describes "(require disegno/lib/dagger)" "(claim c Container)"
                            "(define c (with-exec (from (container) \"alpine:3.20\") (list \"true\")))")))
(check-exn #rx"unknown name: publish"
           (λ () (describes "(require disegno/lib/dagger)" "(claim x (→ Container (Export Dir)))"
                            "(define (x c) (publish c \"registry.example.com/hello:1\"))")))
;; a test of a world says it is on that side, and sees it all
(check-not-exn
 (λ () (parameterize ([makes-worlds #t])
         (describes "(require disegno/lib/dagger)" "(claim c Container)"
                    "(define c (with-exec (from (container) \"alpine:3.20\") (list \"true\")))"))))
;; a type's fields are exported on the type: the type, and those fields only
(check-not-exn (λ () (describes "(require disegno/lib/dagger)" "(claim c Container)"
                                "(define c (with-workdir (from (container) \"alpine:3.20\") /src))")))

;; --- git: a repository asked how it is, and told how it must be ---
(define repo-dir (make-temporary-file "repo~a" 'directory))
(for ([kv '(("GIT_AUTHOR_NAME" "t") ("GIT_AUTHOR_EMAIL" "t@example.com") ("GIT_COMMITTER_NAME" "t") ("GIT_COMMITTER_EMAIL" "t@example.com")
            ("GIT_CONFIG_GLOBAL" "/dev/null") ("GIT_CONFIG_SYSTEM" "/dev/null"))])
  (putenv (car kv) (cadr kv)))
(define (in-repo . lines) (apply session "(require banco/lib/git)" (format "(cd ~s)" (path->string repo-dir)) lines))
(void (in-repo "(run (git \"init\" \"-q\" \"-b\" \"main\"))"))
(display-to-file "one\n" (build-path repo-dir "a.txt"))
(define (commits) (length (regexp-match* #px"(?m:^[0-9a-f]{40}$)" (in-repo "(run (git \"rev-list\" \"--all\"))"))))

(check-true (says? (in-repo "changes") "(change #:index \"?\" #:tree \"?\" #:path \"a.txt\")"))   ; asking reads git's text as terms
(check-true (says? (in-repo "current-branch") "\"main\""))
(void (in-repo "(want repo (list (staged \"a.txt\") (committed \"the first\")))"))
(check-true (says? (in-repo "changes") "nil : (List Change)"))
(check-true (says? (in-repo "(history 5)") "#:subject \"the first\""))
(check-equal? (commits) 1)
(void (in-repo "(want repo (list (staged \"a.txt\") (committed \"again\")))"))    ; it is already so: no commit
(check-equal? (commits) 1)
(void (in-repo "(want repo (list (on \"work\")))" "(want repo (list (on \"work\")))"))    ; made, then already there
(check-true (says? (in-repo "current-branch") "\"work\""))
(check-true (says? (in-repo "(missing-of repo (list (on \"main\") (on \"work\")))") "(list (on \"main\")) : (List Git)"))
(delete-directory/files repo-dir)

;; want goes through a world that is a value, and a theorem still sees the typed requests: every
;; mkdir comes after the directory was asked for, whatever the answer. (Here and not in the
;; library: the prompt checks its vocabulary at every start.)
(check-not-exn
 (λ () (parameterize ([makes-worlds #t])
         (describes "(require bottega/lib/text bottega/lib/plan bottega/lib/want banco/lib/proc banco/lib/cmd banco/lib/files)"
                    "(claim asked-first (So (all (earlier (program? \"test\" \"-d\") (program? \"mkdir\" \"-p\") false)"
                    "                            (histories (want files (list (dir \"notes\")))))))"
                    "(define asked-first auto)"))))

;; --- a library says what it shows: forgetting to is not a way to show it all ---
(define lib-home (make-temporary-directory))
(make-directory (build-path lib-home "lib"))
(define (lib-file name . lines)
  (define p (build-path lib-home "lib" name))
  (with-output-to-file p #:exists 'truncate (λ () (printf "#lang bottega\n") (for ([l lines]) (printf "~a\n" l))))
  (path->string p))
(define silent (lib-file "silent.rkt" "(require bottega/lib/text bottega/lib/plan)" "(claim two Nat)" "(define two 2)"))
(define open (lib-file "open.rkt" "(require bottega/lib/text bottega/lib/plan)" "(export all-defined)" "(claim two Nat)" "(define two 2)"))
;; a world that requires a world sees all of it, whoever launched: the role is the place's
(define above (lib-file "above.rkt" (format "(require bottega/lib/plan (file ~s))" silent) "(export both)" "(claim both (Cmd ⊤))" "(define both (then skip (then skip (ret tt))))" "(claim four Nat)" "(define four (+ two two))"))
(define (uses file . lines) (apply describes (format "(require (file ~s))" file) lines))

(check-exn #rx"unknown name: two" (λ () (uses silent "(claim n Nat)" "(define n two)")))              ; no export: nothing
(check-not-exn (λ () (uses open "(claim n Nat)" "(define n two)")))                                    ; all-defined: what it defines
(check-exn #rx"unknown name: then" (λ () (uses open "(require bottega/lib/plan)" "(claim p (Cmd ⊤))" "(define p (then skip skip))")))   ; and not what it requires
(check-not-exn (λ () (uses above "(require bottega/lib/plan)" "(claim p (Cmd ⊤))" "(define p both)")))
(check-exn #rx"unknown name: four" (λ () (uses above "(claim n Nat)" "(define n four)")))
;; the launcher's word is for what it launches: what that requires is seen by its own place
(define outside (let ([p (build-path lib-home "outside.rkt")])
                  (with-output-to-file p (λ () (printf "#lang bottega\n(require bottega/lib/plan)\n(claim p (Cmd ⊤))\n(define p (then skip skip))\n")))
                  (path->string p)))
(check-exn #rx"unknown name: then" (λ () (parameterize ([makes-worlds #t]) (uses outside "(require bottega/lib/plan)" "(claim q (Cmd ⊤))" "(define q p)"))))
(delete-directory/files lib-home)
