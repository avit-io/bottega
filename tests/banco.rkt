#lang racket/base
;; banco: a line is checked before anything runs, a plan runs, and every failure is a value.

(require rackunit racket/port racket/file racket/path racket/runtime-path banco/main)

;; The output of a session made of these lines (colours are off: the output is not a terminal).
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

;; pure: a value and its type
(check-true (says? (session "(+ 2 2)") "4 : Nat"))
(check-true (says? (session "(claim double (→ Nat Nat))" "(define (double n) (+ n n))" "(double 21)") "42 : Nat"))

;; a program at the prompt runs; into is a pipe
(check-true (says? (session "(echo \"ciao\")") "ciao"))
(check-true (says? (session "(into (echo \"uno\") (grep \"uno\"))") "uno"))

;; a line that does not check runs nothing
(define bad (session "(then (echo \"partito\") (+ 1 \"x\"))"))
(check-false (says? bad "partito"))
(check-true (says? bad "✗"))

;; bind reads the value; then stops at the first failure; attempt makes the failure a value
(check-true (says? (session "(stdout (echo \"preso\"))") "\"preso\\n\" : String"))
(check-false (says? (session "(then (ls \"/non/esiste\") (echo \"dopo\"))") "dopo"))
(check-true (says? (session "(then (ls \"/non/esiste\") (echo \"dopo\"))") "ls /non/esiste: exit 2"))
(check-true (says? (session "(attempt (ls \"/non/esiste\"))") "(failed (exited 2 \"ls /non/esiste\")) : (Outcome Out)"))
(check-true (says? (session "(succeeds? (ls \"/non/esiste\"))") "false : Bool"))
(check-true (says? (session "(run (exec \"non-esiste-davvero\" nil))") "non-esiste-davvero: no such program"))

;; the reader: JSON led by the type; extra keys ignored, a missing Maybe is nothing; the errors say where
(define shapes
  (list "(data Phase running pending crash-loop-back-off)"
        "(record Pod (name String) (phase Phase) (restarts Nat) (ready Bool) (node (Maybe String)))"))
(define (read-pods json) (apply session (append shapes (list (format "(read-as (List Pod) (stdout (echo ~s)))" json)))))

(check-true (says? (read-pods "[{\"name\":\"a\",\"phase\":\"CrashLoopBackOff\",\"restarts\":14,\"ready\":false,\"extra\":1}]")
                   "(list (pod \"a\" crash-loop-back-off 14 false nothing)) : (List Pod)"))
(check-true (says? (read-pods "[{\"name\":\"a\",\"phase\":\"Unknown\",\"restarts\":0,\"ready\":true}]")
                   "[0].phase: expected one of running, pending, crash-loop-back-off, found \"Unknown\""))
(check-true (says? (read-pods "[{\"name\":\"a\",\"phase\":\"Running\",\"ready\":true}]") "[0]: the field restarts is missing"))
(check-true (says? (read-pods "non è json") "the output is not JSON"))
(check-true (says? (apply session (append shapes (list "(attempt (read-as Pod (stdout (echo \"[]\"))))")))
                   "(failed (unreadable \"the output: expected an object, found []\")) : (Outcome Pod)"))
;; a key in camelCase is a field in kebab-case
(check-true (says? (session "(record Meta (last-modified Nat))" "(read-as Meta (stdout (echo \"{\\\"lastModified\\\": 7}\")))")
                   "(meta 7) : Meta"))

;; a session as a module: a line that does not check stops everything before anything runs;
;; replay runs every line and says whether the world made one fail
(define (forms . lines)
  (define in (open-input-string (apply string-append (map (λ (l) (string-append l "\n")) lines))))
  (let loop () (define s (read-syntax 'test in)) (if (eof-object? s) '() (cons s (loop)))))

(define rejected-out
  (with-output-to-string
    (λ () (check-exn #rx"expected Nat, found String"
                     (λ () (replay (forms "(echo \"non devo partire\")" "(+ 1 \"x\")")))))))
(check-false (says? rejected-out "non devo partire"))
(check-true (parameterize ([current-output-port (open-output-nowhere)]) (replay (forms "(echo \"uno\")" "(+ 1 1)"))))
(check-false (parameterize ([current-output-port (open-output-nowhere)] [current-error-port (open-output-nowhere)])
               (replay (forms "(ls \"/non/esiste\")" "(echo \"due\")"))))

;; cd is a step of the plan: the steps after it run there; a directory that is not there is a failure
(parameterize ([current-directory (current-directory)])
  (check-true (says? (session "(then (cd \"/\") (pwd))") "/\n"))
  (check-true (says? (session "(cd \"/non/esiste\")") "cd /non/esiste: no such directory")))

;; ask: a request is a line of the table of primitives (Req), and its type says what the world
;; answers. Asking something that is not a request, or the wrong answer, is a type error: nothing runs.
(check-true (says? (session "(the (Cmd Nat) (ask 3))") "expected (Req Nat), found Nat"))
(check-true (says? (session "(the (Cmd Nat) (ask (process (exec \"true\" nil))))") "expected (Req Nat), found (Req Out)"))

;; One environment (L5): disegno is written at the prompt, with no require, and composes with a
;; process in the same plan; ,plan shows which line of the table each step asks.
(define (shown cmd line)
  (with-output-to-string (λ () (call-with-session (λ () (show-line cmd (read-syntax 'test (open-input-string line))))))))
(define plan-out (regexp-replace* #px"\\s+" (shown 'plan "(begin (overlay \"out\" (with-file empty /x \"y\")) (cat \"out/x\"))") " "))
(check-true (says? plan-out "(ask (effect (overlay! \"out\""))
(check-true (says? plan-out "(ask (process (exec \"cat\" (list \"out/x\"))))"))
(check-true (says? (shown 'type "(passes? (pipe container (from \"alpine\")))") "(Cmd Bool)"))
(check-true (says? (session "(enter \"/\")") "enter /: not an issue"))

;; disegno is a world: its pipelines are checked at the prompt, and the type says who runs them.
;; Without a Dagger session, and no dagger to open one, the step is a failure, not an exception;
;; a % name is the core's only.
(define-runtime-path root "..")   ; raco test runs here, in tests/; a require at the prompt is from the current directory
(define (with-01 . lines)
  (parameterize ([current-directory root]
                 [current-environment-variables (make-environment-variables #"PATH" #"")])
    (apply session "(require \"cookbook/01-files.rkt\")" lines)))
(check-true (says? (with-01 "(main 3)") "expected (Obj Kind.directory), found Nat"))
(check-true (says? (with-01 "(main (host \"cookbook/hello\"))") "no Dagger session"))
(check-true (says? (with-01 "(succeeds? (main (host \"cookbook/hello\")))") "false : Bool"))
(check-true (says? (with-01 "(%host-dir \"/etc\")") "%host-dir is reserved to the core"))

;; Everyday: setenv is a step, and the processes after it see the variable; glob is a request,
;; and among a program's arguments its paths are spliced in; a line that is only a program runs it.
(define-runtime-path globs "../cookbook/hello")
(parameterize ([current-directory globs])
  (check-true (says? (session "(glob \"*.go\")") "(list \"main.go\") : (List String)"))
  (check-true (says? (session "(glob \"*.nope\")") ": (List String)"))
  (check-true (says? (session "(echo \"x\" (glob \"*.go\") \"y\")") "x main.go y"))
  (check-true (says? (regexp-replace* #px"\\s+" (shown 'plan "(echo (glob \"*.go\"))") " ")
                     "(bind (ask (matches \"*.go\")) (λ (%g1) (ask (process (exec \"echo\" %g1)))))")))
(check-true (says? (session "(then (setenv \"BANCO_TEST\" \"visto\") (sh \"-c\" \"echo $BANCO_TEST\"))") "visto"))
(check-true (says? (session "(setenv \"A=B\" \"x\")") "not a variable name"))
(check-true (says? (session "pwd") (regexp-replace #rx"/$" (path->string (current-directory)) "")))

;; Inside a place the programs are its tools (P5): PONTEGGIO_PATH, the landing's PATH. A program
;; of the host the place does not declare is refused before anything runs; exec is the service door.
(define tools (make-temporary-directory))
(with-output-to-file (build-path tools "saluta") (λ () (printf "#!/bin/sh\necho \"$@\"\n")))
(file-or-directory-permissions (build-path tools "saluta") #o755)
(parameterize ([current-environment-variables (environment-variables-copy (current-environment-variables))])
  (putenv "PONTEGGIO_PATH" (path->string tools))
  (check-true (says? (session "(saluta \"dal luogo\")") "dal luogo"))
  (check-true (says? (session "(ls \"/\")") "ls: not a tool of this place"))
  (check-false (says? (session "(then (echo \"partito\") (ls))") "partito"))
  (check-true (says? (session "(exec \"ls\" (list \"-d\" \"/\"))") "/"))
  ;; the home declares its own, as a PATH the flake sets: then its programs are names in the place too
  (putenv "BANCO_HOME_PATH" (path->string (path-only (find-executable-path "ls"))))
  (check-true (says? (session "(ls \"-d\" \"/\")") "/"))
  (putenv "BANCO_HOME_PATH" "")
  (check-true (says? (session "(cat \"/dev/null\")") "cat: not a tool of this place, nor of banco's home")))
(delete-directory/files tools)
