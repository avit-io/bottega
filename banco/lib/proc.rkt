#lang bottega
; banco's descriptions: processes (banco/IDEA.md). Pure data; the plan hands them to the world
; with (ask (process p)), a line of the table this file adds (bottega/lib/plan.rkt).

(require bottega/lib/text bottega/lib/plan)

; What who describes sees (PRINCIPLES.md M6): a process as a description, and how its bytes are
; piped and kept. Not exec, a program by its bare name and argv, nor the requests.
(export Proc into write-to append-to read-from errors-to quiet (Out code stdout) process?)

(record Out (code Nat) (stdout String))

; argv, pipes of bytes between them, and files: (write-to "out.txt" (into (exec "ls" nil) (exec "sort" nil)))
; writes the pipe's output there, append-to adds to the end; (read-from "in.txt" (exec "wc" (list "-l")))
; reads it. (errors-to "err.txt" p) writes the stderr of every program of p there; quiet drops it.
; A path is from the directory the steps run in.
(data Proc
  (exec      String (List String))
  (into      Proc Proc)
  (write-to  String Proc)
  (append-to String Proc)
  (read-from String Proc)
  (errors-to String Proc))

(claim quiet (→ Proc Proc))
(define (quiet p) (errors-to "/dev/null" p))

; The handlers of banco's world (banco/world.rkt) read a Proc by these keys, whatever the names
; are in the module that runs the plan.
(builtin proc-exec exec)
(builtin proc-into into)
(builtin proc-write-to write-to)
(builtin proc-append-to append-to)
(builtin proc-read-from read-from)
(builtin proc-errors-to errors-to)
(builtin proc-out out)

; banco's lines of the table of primitives (bottega/lib/plan.rkt): the plan asks them, the handlers
; of banco/world.rkt answer them, by these keys.
(extend Req
  (process     : (→ Proc (Req Out)))                 ; a pipe of programs
  (chdir       : (→ String (Req ⊤)))                 ; the directory of the steps that follow
  (environment : (→ String String (Req ⊤)))          ; a variable for the processes that follow
  (variable    : (→ String (Req (Maybe String))))    ; a variable's value, if it has one
  (matches     : (→ String (Req (List String))))     ; the paths a glob pattern matches, from here
  (arguments   : (Req (List String)))                ; the arguments the script was run with
  (keep        : (∀ ((B Type)) (→ String B (Req ⊤)))) ; a value's print, in a file (B8)
  (contents    : (→ String (Req String))))           ; a file's text, as keep wrote it
(builtin plan-process process)
(builtin plan-chdir chdir)
(builtin plan-environment environment)
(builtin plan-variable variable)
(builtin plan-matches matches)
(builtin plan-arguments arguments)
(builtin plan-keep keep)
(builtin plan-contents contents)

; An event that runs a pipe p says yes to, done or tried: (process? (runs? "go" "test") n).
(claim process? (→ (→ Proc Bool) Event Bool))
(define (process? f n)
  (match n
    ((did (process p))   (f p))
    ((tried (process p)) (f p))
    (_                   false)))
