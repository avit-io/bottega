#lang bottega
; banco's requests, as functions of the common plan (bottega/lib/plan.rkt).

(require bottega/lib/text bottega/lib/plan bottega/lib/argv banco/lib/proc disegno/lib/engine)

; What who describes sees (PRINCIPLES.md M6): a command as a description, the states of the
; session (its directory, its variables), the questions, and what a theorem talks about. Not run,
; which makes a description a step: it is the gesture of the prompt (banco/main.rkt), and no file
; has it. Not each, for-each and stdout, which compose steps.
(export Command command Argv word path words cd setenv getenv glob args save load host runs? program?)

; A program is a description, a Proc; run makes it a step: (run (exec "git" (list "status"))).
; Declared as a coercion, run is inserted where a Proc is found and a plan expected, and a line
; of banco is a step: (begin (git "add" ".") (git "commit")) and (git "status") run.

(claim run (→ Proc (Cmd Out)))
(define (run p) (ask (process p)))
(coercion run)

; A command as a function of its arguments, as many as it is given (Fn, in the prelude), that
; makes a description: (define git (command "git")), then (git "status") is (exec "git"
; (list "status")); an argument is a piece of argv (bottega/lib/argv), and it composes: (into (git "log") (grep "fix")), (write-to "f" (ls)).
(claim Command (Type 1))
(define Command (∀ ((n Nat)) (Fn n Argv Proc)))

(claim command (∀ ((n Nat)) (→ String (Fn n Argv Proc))))
(define (command name) (collect n (λ (args) (exec name (argv-words args)))))

(claim cd (→ String (Cmd ⊤)))              ; the directory of the steps that follow
(define (cd d) (ask (chdir d)))

(claim setenv (→ String String (Cmd ⊤)))   ; (setenv "GOOS" "linux"): the processes that follow see it
(define (setenv k v) (ask (environment k v)))

(claim getenv (→ String (Cmd (Maybe String))))   ; (getenv "HOME"): nothing if it is not set
(define (getenv k) (ask (variable k)))

; The paths that match a pattern, sorted, from the directory the steps run in; none is the empty list.
; Among a program's arguments: (bind (glob "*.go") (λ (fs) (run (exec "ls" (++ (list "-l") fs))))).
(claim glob (→ String (Cmd (List String))))
(define (glob p) (ask (matches p)))

; A step for each element, one after the other, as Lisp's map and for-each: each reads every answer
; and gives them back in a list; for-each talks to the terminal and gives back nothing. Both stop at
; the first failure: (for-each (λ (f) (run (exec "wc" (list "-l" f)))) files). A list of plans cannot be written (List
; wants a Type, a Cmd is one universe up): the function makes the steps, the list holds the data.
(claim each (∀ ((A Type) (B Type)) (→ (→ A (Cmd B)) (List A) (Cmd (List B)))))
(define (each f xs)
  (match xs
    (nil       (ret (list)))
    ((:: x xs) (bind (f x) (λ (y) (bind (each f xs) (λ (ys) (ret (:: y ys)))))))))

(claim for-each (∀ ((A Type) (B Type)) (→ (→ A (Cmd B)) (List A) (Cmd ⊤))))
(define (for-each f xs)
  (match xs
    (nil       skip)
    ((:: x xs) (then (f x) (for-each f xs)))))

(claim stdout (→ (Cmd Out) (Cmd String)))
(define (stdout c) (fmap Out.stdout c))

; A value in a file, as its print (PRINCIPLES.md B8), and back with its type, checked as a line is:
; (save "pods" ps), then (load (List Pod) "pods"). The file is a term: it reads, it diffs, it edits.
(claim save (∀ ((A Type)) (→ String A (Cmd ⊤))))
(define (save f v) (ask (keep f v)))

(claim load (Π ((A Type)) (→ String (Cmd A))))
(define (load A f) (read-term A (ask (contents f))))

; A directory of the host, for Dagger: (host "src"). A relative path is from the directory the step
; runs in (cd), when it runs.
(claim host (→ String Directory))
(define (host p) (%host-dir p))

; The arguments the script was run with (banco script.rkt a b), none at the prompt.
(claim args (Cmd (List String)))
(define args (ask arguments))

; For order properties (bottega/lib/plan.rkt): a pipe that runs a program with this first argument,
; anywhere in it. The program is the name the plan asks for, not the bottega name: (define go
; (command "go")) is transparent. (Precedes (program? "go" "test") (program? "kubectl" "apply") release)
(claim runs? (→ String String Proc Bool))
(define (runs? name arg p)
  (match p
    ((exec n (:: a _))  (and (same? n name) (same? a arg)))
    ((exec _ nil)       false)
    ((into a b)         (or (runs? name arg a) (runs? name arg b)))
    ((write-to _ q)     (runs? name arg q))
    ((append-to _ q)    (runs? name arg q))
    ((read-from _ q)    (runs? name arg q))
    ((errors-to _ q)    (runs? name arg q))))

(claim program? (→ String String Event Bool))
(define (program? name arg) (process? (runs? name arg)))
