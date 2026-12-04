#lang racket/base
;; banco: a line is checked before anything runs, a plan runs, and every failure is a value.

(require rackunit racket/port racket/string racket/list racket/file racket/path racket/runtime-path racket/system banco/main)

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
(define (says-term? out s) (says? (regexp-replace* #px"\\s+" out " ") s))   ; however it is laid out

;; pure: a value and its type
(check-true (says? (session "(+ 2 2)") "4 : Nat"))
(check-true (says? (session "(claim double (→ Nat Nat))" "(define (double n) (+ n n))" "(double 21)") "42 : Nat"))

;; a program is a description, run is the step; into is a pipe. A line is read as written: a
;; program's name is not a name of the language, wherever it is written.
(check-true (says? (session "(run (exec \"echo\" (list \"ciao\")))") "ciao"))
(check-true (says? (session "(run (into (exec \"echo\" (list \"uno\")) (exec \"grep\" (list \"uno\"))))") "uno"))
(check-true (says? (session "(kubectl \"get\")") "unknown name: kubectl"))   ; not declared: not a name
(check-true (says? (session "(run (echo \"ciao\"))") "ciao\n"))                ; banco/lib/posix declares it
(check-true (says? (session "(run (exec \"echo\" (list \"x\")))") "x\n"))
;; a description of a process is a value: a line shows it, and run, said, makes it a step (M6)
(check-true (says? (session "(echo \"ciao\")") "(echo \"ciao\") : Proc"))   ; as it is written: it reads back
(check-false (says? (session "(echo \"ciao\")") "ciao\n"))

;; a program as a function of as many arguments as it is given (Fn): declared, never guessed
(define echo "(claim echo Command)\n(define echo (command \"echo\"))")
(check-true (says? (session echo "(run (echo \"uno\" \"due\" \"tre\"))") "uno due tre"))
(check-true (says? (session echo "(begin (echo \"a\") (echo))") "a\n"))
(check-true (says? (session echo "(echo 3)") "3: expected Argv (or String, Abs, (List String)), found Nat"))
;; an argument is a piece of argv (bottega/lib/argv): a word, a path, or the words of a list
(check-true (says? (session echo "(run (echo \"a\" (list \"b\" \"c\") /tmp))") "a b c /tmp\n"))
;; a λ is elaborated after the arguments that say its argument's type: f is a String, from xs
(define xs "(claim xs (List String))\n(define xs (list \"u\" \"v\"))")
(check-true (says? (session echo xs "(for-each (λ (f) (echo f)) xs)") "u\nv\n"))
(check-true (says? (session echo xs "(claim each-echo (→ (List String) (Cmd ⊤)))" "(define (each-echo fs) (for-each (λ (f) (echo f)) fs))" "(each-echo xs)") "u\nv\n"))
(check-true (says? (session "((command \"echo\") \"subito\")") "subito"))
;; a program is a description: it composes into pipes and files, and is a step where one is expected
(define grep "(claim grep Command)\n(define grep (command \"grep\"))")
(check-true (says? (session echo grep "(into (echo \"uno\") (grep \"u\"))") "uno"))
(check-false (says? (session echo grep "(into (echo \"uno\") (grep \"z\"))") "uno\n"))
(check-true (says? (session echo grep "(when (succeeds? (into (echo \"si\") (grep \"-q\" \"s\"))) (echo \"trovato\"))") "trovato"))

;; a line that does not check runs nothing
(define bad (session "(then (run (exec \"echo\" (list \"partito\"))) (+ 1 \"x\"))"))
(check-false (says? bad "partito"))
(check-true (says? bad "✗"))

;; bind reads the value; then stops at the first failure; attempt makes the failure a value
(check-true (says? (session "(stdout (run (exec \"echo\" (list \"preso\"))))") "\"preso\\n\" : String"))
(check-false (says? (session "(then (run (exec \"ls\" (list \"/non/esiste\"))) (run (exec \"echo\" (list \"dopo\"))))") "dopo"))
(check-true (says? (session "(then (run (exec \"ls\" (list \"/non/esiste\"))) (run (exec \"echo\" (list \"dopo\"))))") "✗ (exited 2 \"ls /non/esiste\")"))   ; the ✗ line is the failure's print
(check-true (says? (session "(attempt (run (exec \"ls\" (list \"/non/esiste\"))))") "(failed (exited 2 \"ls /non/esiste\")) : (Outcome Out)"))
(check-true (says? (session "(succeeds? (run (exec \"ls\" (list \"/non/esiste\"))))") "false : Bool"))
(check-true (says? (session "(run (exec \"non-esiste-davvero\" nil))") "(missing \"non-esiste-davvero\")"))
;; or-else is bash's ||: the second's answer is the plan's
(check-true (says? (session "(or-else (ls \"/non/esiste\") (echo \"ripiego\"))") "ripiego"))
(check-true (says? (session "(or-else (echo \"primo\") (echo \"mai\"))") "primo"))
(check-false (says? (session "(or-else (echo \"primo\") (echo \"mai\"))") "mai"))

;; stderr: to a file with errors-to, dropped with quiet
(define err-file (make-temporary-file))
(void (session (format "(run (errors-to ~s (ls \"/non/esiste\")))" (path->string err-file))))
(check-true (says? (file->string err-file) "/non/esiste"))
(delete-file err-file)
(check-equal? (with-output-to-string
                (λ () (parameterize ([current-error-port (current-output-port)])
                        (session "(quiet (ls \"/non/esiste\"))"))))
              "")

;; a script's arguments: (args), none at the prompt
(parameterize ([current-command-line-arguments (vector "uno" "due")])
  (check-true (says? (session "args") "(list \"uno\" \"due\") : (List String)")))

;; the reader: JSON led by the type, by the common rule (bottega/data.rkt): a key is the field's
;; name, a string the constructor's, as written; extra keys ignored, a missing Maybe is nothing
(define shapes
  (list "(data Phase Running Pending CrashLoopBackOff)"
        "(record Pod (name String) (phase Phase) (restarts Nat) (ready Bool) (node (Maybe String)))"))
(define (read-pods json) (apply session (append shapes (list (format "(read-as (List Pod) (stdout (run (exec \"echo\" (list ~s)))))" json)))))

(check-true (says-term? (read-pods "[{\"name\":\"a\",\"phase\":\"CrashLoopBackOff\",\"restarts\":14,\"ready\":false,\"extra\":1}]")
                   "(list (pod #:name \"a\" #:phase CrashLoopBackOff #:restarts 14 #:ready false #:node nothing)) : (List Pod)"))
(check-true (says? (read-pods "[{\"name\":\"a\",\"phase\":\"Unknown\",\"restarts\":0,\"ready\":true}]")
                   "[0].phase: expected one of Running, Pending, CrashLoopBackOff, found \\\"Unknown\\\""))
(check-true (says? (read-pods "[{\"name\":\"a\",\"phase\":\"running\",\"restarts\":0,\"ready\":true}]")
                   "[0].phase: expected one of Running"))                  ; nothing is guessed: no case folding
(check-true (says? (read-pods "[{\"name\":\"a\",\"phase\":\"Running\",\"ready\":true}]") "[0]: the field restarts is missing"))
(check-true (says? (read-pods "non è json") "the output is not JSON"))
(check-true (says? (apply session (append shapes (list "(attempt (read-as Pod (stdout (run (exec \"echo\" (list \"[]\"))))))")))
                   "(failed (unreadable \"the output: expected an object, found []\")) : (Outcome Pod)"))
;; a key is the field's name as the tool writes it; another spelling is another field
(define (read-meta field json) (session (format "(record Meta (~a Nat))" field) (format "(read-as Meta (stdout (run (exec \"echo\" (list ~s)))))" json)))
(check-true (says? (read-meta "lastModified" "{\"lastModified\": 7}") "(meta #:lastModified 7) : Meta"))
(check-true (says? (read-meta "last-modified" "{\"lastModified\": 7}") "the field last-modified is missing"))

;; a record prints by field name, and what prints reads back (L1, B4); arguments by name in any order
(define rec "(record Pod (name String) (restarts Nat))")
(check-true (says? (session rec "(pod #:restarts 1 #:name \"a\")") "(pod #:name \"a\" #:restarts 1) : Pod"))
(check-true (says? (session rec "(Pod.restarts (pod #:name \"a\" #:restarts 1))") "1 : Nat"))
(check-true (says? (session rec "(pod \"a\" #:restarts 1)") "(pod #:name \"a\" #:restarts 1) : Pod"))
(check-true (says? (session rec "(pod #:name \"a\")") "the argument restarts is missing"))
(check-true (says? (session rec "(pod #:nome \"a\" #:restarts 1)") "no argument named nome; it has (name restarts)"))
(check-true (says? (session rec "(pod #:name \"a\" #:name \"b\" #:restarts 1)") "name given twice"))
;; a long value goes on more lines, and a field is never split from its value
(let ([out (session rec (format "(list ~a)" (string-join (for/list ([i 4]) (format "(pod #:name \"pod-number-~a\" #:restarts ~a)" i i)))))])
  (check-true (says-term? out "(pod #:name \"pod-number-3\" #:restarts 3)) : (List Pod)"))
  (check-false (regexp-match? #px"#:[a-z]+\\s*\n" out)))
;; a refined literal is its text, both ways: read back by the elaborator, its proofs by auto
(define (read-port json) (session "(require bottega/lib/net)" (format "(read-as Port (stdout (run (exec \"echo\" (list ~s)))))" json)))
(check-true (says? (read-port "8080") ": Port"))
(check-true (says? (read-port "99999") "unreadable"))

;; a session as a module: a line that does not check stops everything before anything runs;
;; replay runs every line and says whether the world made one fail
(define (forms . lines)
  (define in (open-input-string (apply string-append (map (λ (l) (string-append l "\n")) lines))))
  (let loop () (define s (read-syntax 'test in)) (if (eof-object? s) '() (cons s (loop)))))

(define never (make-temporary-file "never~a" 'directory))
(delete-directory never)
(check-exn #rx"expected Nat, found String"
           (λ () (replay (forms (format "(want files (list (dir ~s)))" (path->string never)) "(+ 1 \"x\")"))))
(check-false (directory-exists? never))          ; checked whole first: nothing ran
(check-true (parameterize ([current-output-port (open-output-nowhere)]) (replay (forms "(missing-of files (list (dir \"/tmp\")))" "(+ 1 1)"))))
(check-false (parameterize ([current-output-port (open-output-nowhere)] [current-error-port (open-output-nowhere)])
               (replay (forms "(text \"/non/esiste\")" "(+ 1 1)"))))

;; cd is a step of the plan: the steps after it run there; a directory that is not there is a failure
(parameterize ([current-directory (current-directory)])
  (check-true (says? (session "(then (cd \"/\") (run (exec \"pwd\" nil)))") "/\n"))
  (check-true (says? (session "(cd \"/non/esiste\")") "cd /non/esiste: no such directory")))

;; ask: a request is a line of the table of primitives (Req), and its type says what the world
;; answers. Asking something that is not a request, or the wrong answer, is a type error: nothing runs.
(check-true (says? (session "(the (Cmd Nat) (ask 3))") "expected (Req Nat), found Nat"))
(check-true (says? (session "(the (Cmd Nat) (ask (process (exec \"true\" nil))))") "expected (Req Nat), found (Req Out)"))

;; One environment (L5): disegno is written at the prompt, with no require, and composes with a
;; process in the same plan; ,plan shows which line of the table each step asks.
(define (shown cmd line)
  (with-output-to-string (λ () (call-with-session (λ () (show-line cmd (read-syntax 'test (open-input-string line))))))))
(define plan-out (regexp-replace* #px"\\s+" (shown 'plan "(begin (overlay \"out\" (with-file empty /x \"y\")) (run (exec \"cat\" (list \"out/x\"))))") " "))
(check-true (says? plan-out "(then (overlay \"out\""))
(check-true (says? plan-out "(run (cat \"out/x\"))"))   ; folded back on the names in scope
(check-true (says? (shown 'type "(passes? (pipe container (from \"alpine\")))") "(Cmd Bool)"))
(check-true (says? (shown 'type "(exec \"echo\" (list \"x\"))") "Proc"))      ; ,type: the term as written
(check-true (says? (shown 'type "(git \"status\")") "Proc"))   ; posix's git hides the short name Query.git (Dagger)
(check-true (says? (session "(http \"x\")") "unknown name: http"))   ; Query names no type: Query.http has no short name
(check-true (says? (shown 'plan "(run ((command \"echo\") \"-n\" \"x\"))") "(run (echo \"-n\" \"x\"))"))   ; the arity, seen
;; ,plan folds the normal form back on the names in scope, through the coercions, so it reads back.
(check-true (says? (shown 'plan "(stdout (git \"status\"))") "(stdout (git \"status\"))"))
(check-true (says? (shown 'plan "(bind (glob \"*.go\") (λ (fs) (wc \"-l\" fs \"x\")))") "(bind (glob \"*.go\") (λ (fs) (run (wc \"-l\" fs \"x\"))))"))
(check-true (says? (session "(enter \"/\")") "enter /: not an issue"))

;; disegno is a world: its pipelines are checked at the prompt, and the type says who runs them.
;; Without a Dagger session, and no dagger to open one, the step is a failure, not an exception;
;; a % name is the core's only.
(define-runtime-path root "..")   ; at the prompt a require is by name or absolute, never relative
(define (with-01 . lines)
  (parameterize ([current-directory root]
                 [current-environment-variables (make-environment-variables #"PATH" #"")])
    (apply session (format "(require (file ~s))" (path->string (simplify-path (build-path root "cookbook/01-files.rkt")))) lines)))
(check-true (says? (parameterize ([current-directory root]) (session "(require \"cookbook/01-files.rkt\")"))
                   "a relative require at the prompt"))   ; the saved session would name another file
(check-true (says? (with-01 "(main 3)") "expected (Obj Kind.directory), found Nat"))
(check-true (says? (with-01 "(main (host \"cookbook/hello\"))") "no Dagger session"))
(check-true (says? (with-01 "(succeeds? (main (host \"cookbook/hello\")))") "false : Bool"))
(check-true (says? (with-01 "(%host-dir \"/etc\")") "%host-dir is reserved to the core"))

;; Everyday: setenv is a step, and the processes after it see the variable; glob is a request.
;; Its paths go among a program's arguments as any list does, through bind.
(define-runtime-path globs "../cookbook/hello")
(parameterize ([current-directory globs])
  (check-true (says? (session "(glob \"*.go\")") "(list \"main.go\") : (List String)"))
  (check-true (says? (session "(glob \"*.nope\")") ": (List String)"))
  (check-true (says? (session "(bind (glob \"*.go\") (λ (fs) (wc \"-l\" fs)))") "main.go"))
  ;; Tab in a string: a path, from the directory of the steps; a directory gets /, a file closes
  (check-equal? (open-string "(ls \"ma") "ma")
  (check-false (open-string "(ls \"a\" "))
  (check-equal? (path-completions "ma") '("in.go\""))
  (check-equal? (path-completions "") (sort (for/list ([f (directory-list)] #:unless (regexp-match? #rx"^[.]" (path->string f)))
                                              (string-append (path->string f) (if (directory-exists? f) "/" "\"")))
                                            string<?))
  (check-true (says? (session "(bind (glob \"*.go\") (λ (fs) (run (exec \"echo\" (++ (list \"x\") fs)))))") "x main.go"))
  (check-true (says? (session "(run (exec \"echo\" (list (glob \"*.go\"))))") "expected String")))
;; Tab elsewhere: the names that check against the goal at the cursor, a λ's own included (a
;; coercion counts); no goal (the operator's place), #f, and Tab offers every name.
(call-with-session
 (λ ()
   (check-equal? (type-completions "(bind (glob \"*\") (λ (files) (wc \"-l\" fi" "") '("files" "(filter "))
   (check-equal? (type-completions "(the String tr" ")") '("(trim "))   ; a function that, applied, gives the goal
   (check-equal? (type-completions "(the Nat (+ 1 " "))") '("zero"))
   (check-false (type-completions "(wc (" ""))
   ;; the line's colours by role: operator, type, literal (path too), parens; names and keywords ink
   (define v (roles "(wc (the Nat x) /tmp)"))
   (define (at i) (vector-ref v i))
   (check-equal? (map at '(0 1 5 9 13 16 20)) (list 7 4 -1 6 -1 2 7))))
(check-true (says? (session "(then (setenv \"BANCO_TEST\" \"visto\") (run (exec \"sh\" (list \"-c\" \"echo $BANCO_TEST\"))))") "visto"))
(check-true (says? (session "(setenv \"A=B\" \"x\")") "not a variable name"))

;; Inside a place a program is looked for among its tools first (PONTEGGIO_PATH, the landing's PATH),
;; then the home's (BANCO_HOME_PATH): the world answers when the step runs. The line means the same
;; with any PATH.
(define tools (make-temporary-directory))
(with-output-to-file (build-path tools "saluta") (λ () (printf "#!/bin/sh\necho \"dal luogo\"\n")))
(file-or-directory-permissions (build-path tools "saluta") #o755)
(parameterize ([current-environment-variables (environment-variables-copy (current-environment-variables))])
  (putenv "PONTEGGIO_PATH" (path->string tools))
  (check-true (says? (session "(run (exec \"saluta\" nil))") "dal luogo"))
  (putenv "PATH" "")
  (check-true (says? (session "(run (exec \"nessuno\" nil))") "(missing \"nessuno\")")))
(delete-directory/files tools)

;; Completing banco, in the language: files are a part of the pipe's description; a step for each
;; element of a list; a variable read from the world; text cut in lines. "~" is a character like the others.
(define scratch (make-temporary-directory))
(parameterize ([current-directory scratch])
  (check-true (says? (session "(then (run (write-to \"o.txt\" (into (exec \"echo\" (list \"uno\")) (exec \"cat\" nil)))) (run (exec \"cat\" (list \"o.txt\"))))") "uno"))
  (check-true (says? (session "(then (run (append-to \"o.txt\" (exec \"echo\" (list \"due\")))) (run (read-from \"o.txt\" (exec \"wc\" (list \"-l\")))))") "2"))
  (check-true (says? (regexp-replace* #px"\\s+" (shown 'plan "(run (write-to \"o.txt\" (exec \"ls\" nil)))") " ")
                     "(run (write-to \"o.txt\" ls))"))
  (define nowhere (session "(run (write-to \"no/dir/x\" (exec \"echo\" (list \"partito\"))))"))
  (check-true (says? nowhere "echo partito > no/dir/x: No such file or directory"))
  (check-false (file-exists? "no/dir/x"))
  (check-true (says? (session "(each (λ (s) (stdout (run (exec \"echo\" (list s))))) (list \"a\" \"b\"))") "(list \"a\\n\" \"b\\n\") : (List String)"))
  (check-true (says? (session "(for-each (λ (s) (run (exec \"echo\" (list \"file\" s)))) (list \"a\" \"b\"))") "file a\nfile b"))
  (check-false (says? (session "(then (for-each (λ (d) (run (exec \"ls\" (list \"-d\" d)))) (list \"/non\" \"/\")) (run (exec \"echo\" (list \"dopo\"))))") "dopo"))
  (check-true (says? (session "(lines \"a\\nb\\n\")") "(list \"a\" \"b\") : (List String)"))
  (check-true (says? (session "(trim \" x\\n\")") "\"x\" : String"))
  (check-true (says? (session "(cd \"~\")") "cd ~: no such directory")))
(delete-directory/files scratch)
(parameterize ([current-environment-variables (environment-variables-copy (current-environment-variables))])
  (putenv "BANCO_TEST" "visto")
  (check-true (says? (session "(getenv \"BANCO_TEST\")") "(just \"visto\") : (Maybe String)"))
  (check-true (says? (session "(getenv \"BANCO_NON_C_E\")") "nothing : (Maybe String)"))
  ;; a match in the λ of bind: its result is not known yet, a clause's body gives it
  (check-true (says? (session "(bind (getenv \"BANCO_TEST\") (λ (v) (match v (nothing (echo \"no\")) ((just s) (echo \"si\" s)))))") "si visto")))

;; The init: the home's own definitions, read before the first line written. A line of it that does
;; not check is said and skipped; the saved session opens with the ones that did.
(define init (make-temporary-file "init-~a.banco"))
(with-output-to-file init #:exists 'truncate
  (λ () (printf "#!/usr/bin/env banco\n(claim saluto Proc)\n(define saluto (echo \"dall'avvio\"))\n(claim bad Nat)\n(define bad \"x\")\n(claim act (Cmd Out))\n(define act (run (echo \"no\")))\n")))
(define state (make-temporary-directory))
(parameterize ([current-environment-variables (environment-variables-copy (current-environment-variables))]
               [current-input-port (open-input-string "(run saluto)\n")])
  (putenv "BANCO_INIT" (path->string init))
  (putenv "XDG_STATE_HOME" (path->string state))
  (define out (with-output-to-string prompt))
  (check-true (says? out "dall'avvio"))
  (check-true (says? out "bad: \"x\": expected Nat, found String"))
  (define saved (file->string (car (directory-list (build-path state "banco") #:build? #t))))
  (check-true (says? out "unknown name: run"))                    ; the init is a file: run is the prompt's
  (check-true (says? saved "(define saluto (echo \"dall'avvio\"))"))
  (check-true (says? saved "; said at the prompt:\n; (run saluto)"))   ; an act is kept as what was said
  (check-false (says? saved "bad")))
(delete-file init)
(delete-directory/files state)

;; The line of context is a term of the home: prompt-line, redefined in the init. What it is made
;; with (bind, ret) is not the prompt's to write: it is in a lib directory of the home, where worlds
;; are made, and the init names it.
(define prompt-home (make-temporary-directory))
(make-directory (build-path prompt-home "lib"))
(with-output-to-file (build-path prompt-home "lib" "line.rkt")
  (λ () (printf "#lang bottega\n(require bottega/lib/text bottega/lib/plan banco/lib/cmd banco/lib/prompt)\n(export aws-line)\n(claim aws-line (Cmd (List Part)))\n(define aws-line (bind (getenv \"P\") (λ (p) (ret (match p (nothing (list last-status)) ((just x) (list (painted accent \"aws\") (painted muted x) last-status)))))))\n")))
(define prompt-init (make-temporary-file "init-~a.banco"))
(with-output-to-file prompt-init #:exists 'truncate
  (λ () (printf "(require (file ~s))\n(claim prompt-line (Cmd (List Part)))\n(define prompt-line aws-line)\n" (path->string (build-path prompt-home "lib" "line.rkt")))))
(define prompt-state (make-temporary-directory))
(parameterize ([current-environment-variables (environment-variables-copy (current-environment-variables))]
               [current-input-port (open-input-string "(nope)\n")])
  (putenv "BANCO_INIT" (path->string prompt-init))
  (putenv "XDG_STATE_HOME" (path->string prompt-state))
  (putenv "P" "dev")
  (define out (with-output-to-string prompt))
  (check-true (says? out "aws  dev\n❯ "))
  (check-true (says? out "aws  dev  ✗\n❯ ")))
(delete-file prompt-init)
(delete-directory/files prompt-state)
(delete-directory/files prompt-home)

;; Inside a place (P5): the tools the place declares are commands, the term's names are there
;; (the-place, Place.tools), and a name the prompt has stays its own (enter, the request).
(define term (make-temporary-file "term-~a.rkt"))
(define term-state (make-temporary-directory))
(with-output-to-file term #:exists 'truncate
  (λ () (printf "#lang bottega\n(require ponteggio/lib)\n(claim the-place Place)\n(define the-place (place (list) (list (tool \"printf\" \"\")) (list) (list) nothing auto))\n")))
(parameterize ([current-environment-variables (environment-variables-copy (current-environment-variables))]
               [current-input-port (open-input-string "(run (printf \"%s-%s\" \"a\" \"b\"))\n(map Tool.name (Place.tools the-place))\n,type enter\n")])
  (putenv "PONTEGGIO_TERM" (path->string term))
  (putenv "XDG_STATE_HOME" (path->string term-state))
  (define out (with-output-to-string prompt))
  (check-true (says? out "a-b"))
  (check-true (says? out "(list \"printf\") : (List String)"))
  (check-true (says? out "(→ String (Cmd ⊤))")))
(delete-file term)
(delete-directory/files term-state)

;; the cookbook: every recipe checks and runs, from its own directory (cookbook/banco). The one
;; with disegno is only checked: the sandbox has no Dagger engine. The one with git too: no repository.
(define-runtime-path recipes "../cookbook/banco")
(define-runtime-path banco-main "../banco/main.rkt")
(for ([f (directory-list recipes)] #:when (regexp-match? #rx"^[0-9].*\\.banco$" (path->string f)))
  (parameterize ([current-directory recipes])
    (if (regexp-match? #rx"disegno|git" (path->string f))
        (check-not-exn (λ () (check-session (read-forms f))) (path->string f))
        (check-true (parameterize ([current-output-port (open-output-nowhere)] [current-error-port (open-output-nowhere)])
                      (system* (find-system-path 'exec-file) (path->string banco-main) (path->string f)))
                    (path->string f)))))

;; save and load (B8): a value's print in a file, read back with its type, checked as a line
(let* ([dir (make-temporary-directory)] [f (path->string (build-path dir "pods"))])
  (define (in-dir . lines) (apply session rec lines))
  (check-true (says-term? (in-dir (format "(save ~s (list (pod #:name \"a\" #:restarts 1)))" f) (format "(load (List Pod) ~s)" f))
                          "(list (pod #:name \"a\" #:restarts 1)) : (List Pod)"))
  (check-true (says? (file->string f) "; (List Pod), saved by banco"))
  (check-true (says? (in-dir (format "(load (List String) ~s)" f)) "unreadable"))
  (with-output-to-file f #:exists 'truncate (λ () (display "1 2")))
  (check-true (says? (in-dir (format "(load Nat ~s)" f)) "more than one term"))
  (delete-directory/files dir))

;; an unknown name says the names in scope a slip away from it
(check-true (says? (session "(gti \"status\")") "unknown name: gti; did you mean git?"))
(check-true (says? (session "(lenght (list 1))") "did you mean length?"))

;; a define without its claim is refused, as in a file; the error says the claim to write
(check-true (says? (session "(define x 1)") "x: the claim is missing; write (claim x Nat)"))
(check-true (says? (session "(define (f y) y)") "f: the claim is missing, (claim f type)"))
(check-true (says? (session "(define x 1)" "x") "unknown name: x"))

;; a long list of atoms fills its lines before it breaks, as Lisp lays it out
(let ([out (session (format "(list ~a)" (string-join (for/list ([i 30]) (format "\"word-~a\"" i)))))])
  (check-true (says-term? out "(list \"word-0\" \"word-1\""))
  (check-true (regexp-match? #px"\n +\"word-[0-9]+\" \"word-[0-9]+\"" out)))

;; Order properties (bottega/lib/plan.rkt): a request counts as done only if it succeeded. Tests
;; before the deploy holds with then, and is refused with attempt or or-else, which go on after a failure.
(define theorem-lines (list
  "(claim go Command)"
  "(define go (command \"go\"))"
  "(claim kubectl Command)"
  "(define kubectl (command \"kubectl\"))"
  "(claim release (Cmd Out))"
  "(define release (then (go \"test\" \"./...\") (then (git \"push\") (kubectl \"apply\" \"-f\" \"k8s/\"))))"
  "(claim tested (Precedes (program? \"go\" \"test\") (program? \"kubectl\" \"apply\") release))"
  "(define tested auto)"
  "(claim careless (Cmd Out))"
  "(define careless (then (attempt (go \"test\" \"./...\")) (kubectl \"apply\" \"-f\" \"k8s/\")))"
  "(claim careless-refused (¬ (Precedes (program? \"go\" \"test\") (program? \"kubectl\" \"apply\") careless)))"
  "(define careless-refused auto)"
  "(claim fallback (Cmd Out))"
  "(define fallback (or-else (go \"test\" \"./...\") (kubectl \"apply\" \"-f\" \"k8s/\")))"
  "(claim fallback-refused (¬ (Precedes (program? \"go\" \"test\") (program? \"kubectl\" \"apply\") fallback)))"
  "(define fallback-refused auto)"
  "(claim guarded (Cmd Out))"
  "(define guarded (or-else (then (go \"test\" \"./...\") (kubectl \"apply\" \"-f\" \"k8s/\")) (fail \"tests failed\")))"
  "(claim guarded-ok (Precedes (program? \"go\" \"test\") (program? \"kubectl\" \"apply\") guarded))"
  "(define guarded-ok auto)"
))
(check-false (says? (apply session theorem-lines) "✗"))   ; from the side of who makes worlds: then is written
(check-true (says? (apply session (append (take theorem-lines 10)
                                          (list "(claim careless-ok (Precedes (program? \"go\" \"test\") (program? \"kubectl\" \"apply\") careless))"
                                                "(define careless-ok auto)")))
                   "reduces to ⊥"))   ; an attempt goes on after the tests fail
;; stdout transforms the answer (fmap) and chooses nothing: a plan that reads it still has its histories.
(check-false (says? (apply session (append (take theorem-lines 4)
                                                           (list "(claim read-then (Cmd Out))"
                                                                 "(define read-then (then (stdout (go \"test\" \"./...\")) (kubectl \"apply\" \"-f\" \"k8s/\")))"
                                                                 "(claim read-then-ok (Precedes (program? \"go\" \"test\") (program? \"kubectl\" \"apply\") read-then))"
                                                                 "(define read-then-ok auto)"))) "✗"))

;; --- the prompt describes (PRINCIPLES.md M6): questions, states, descriptions; run is its gesture ---
(define (at-prompt . lines)
  (define st (make-temporary-directory))
  (define where (make-temporary-directory))
  (begin0
    (parameterize ([current-environment-variables (environment-variables-copy (current-environment-variables))]
                   [current-directory (current-directory)]   ; cd is the session's: put back after it
                   [current-input-port (open-input-string (apply string-append (format "(cd ~s)\n" (path->string where))
                                                                 (map (λ (l) (string-append l "\n")) lines)))])
      (putenv "XDG_STATE_HOME" (path->string st))
      (putenv "BANCO_INIT" "")
      (with-output-to-string prompt))
    (delete-directory/files st)
    (delete-directory/files where)))

;; a description of a process is shown; said, it runs: one act
(let ([out (at-prompt "(echo \"ciao\")" "(run (echo \"partito\"))")])
  (check-true (says? out ": Proc"))
  (check-false (says? out "ciao\n"))
  (check-true (says? out "partito\n")))
;; what a plan is made with is not the prompt's, and requiring the plan does not bring it
(check-true (says? (at-prompt "(then (run (echo \"a\")) (run (echo \"b\")))") "unknown name: then"))
(check-true (says? (at-prompt "(require bottega/lib/plan)" "(then (run (echo \"a\")) (run (echo \"b\")))") "unknown name: then"))
(check-true (says? (at-prompt "(bind (glob \"*\") (λ (fs) (run (echo fs))))") "unknown name: bind"))
(check-true (says? (at-prompt "(run (exec \"rm\" (list \"-rf\" \"x\")))") "unknown name: exec"))
(check-true (says? (at-prompt "(for-each (λ (f) (run (rm f))) (list \"a\"))") "unknown name: for-each"))
;; the worlds are there: asking answers with terms, wanting makes what is missing
(let ([out (at-prompt "(want files (list (dir \"note\") (file \"note/a.txt\" \"uno\\n\")))" "(entries \"note\")" "(text \"note/a.txt\")" "(missing-of files (list (dir \"note\") (gone \"note\")))")])
  (check-true (says? out "(list (entry #:name \"a.txt\" #:kind plain)) : (List Entry)"))
  (check-true (says? out "\"uno\\n\" : String"))
  (check-true (says? out "(list (gone \"note\")) : (List Files)")))
;; a file describes, and has no run: a script, checked whole, is refused before its first line
(check-exn #rx"unknown name: run" (λ () (replay (list (datum->syntax #f (quote (run (echo "a"))))))))
(check-exn #rx"unknown name: then" (λ () (replay (list (datum->syntax #f (quote (then (cd "/tmp") (cd "/tmp"))))))))
(check-true (replay (list (datum->syntax #f (quote (missing-of files (list (dir "/tmp"))))))))
;; an answer is worked on with the functions of the language: fmap transforms it, and chooses no step
(let ([out (at-prompt "(want files (list (dir \"a\") (dir \"b\") (file \"c.txt\" \"x\\n\")))"
                      "(fmap (λ (es) (map Entry.name (filter (λ (e) (match (Entry.kind e) (directory true) (plain false))) es))) (entries \".\"))")])
  (check-true (says? out "(list \"a\" \"b\") : (List String)")))
