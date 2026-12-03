#lang scribble/manual
@(require "doc.rkt")

@title[#:tag "banco"]{Banco: the shell}

Banco is a shell whose every line is a bottega term. A line is checked before anything runs: a
path that is not one, an argument of the wrong type, a name that does not exist are errors before
the world is touched. A line that checks is computed into a plan, and the plan runs.

@verbatim{nix run github:avit-io/bottega#banco}

@section{A line is a term}

A value prints as the term that reads it back, with its type.

@example{(+ 2 2)
         (list "a" "b")
         (record Pod (name String) (restarts Nat))
         (list (pod #:name "shop-api" #:restarts 14)
               (pod #:name "worker" #:restarts 0))}

A definition needs its claim, as in a file: the prompt is not a language of its own. When the
claim is missing, the error says the one to write.

@section{Programs are descriptions}

A command is a function of its arguments: @tt{(git "status")} is a description of a process,
and running it is a step. @tt{,plan} shows the plan a line computes, without running it: its
normal form, written back with the names in scope, so the steps show (@tt{run}) and what a name
stands for does not.

@example{,plan (git "status")
         ,plan (into (git "log" "--oneline") (grep "fix"))
         ,plan (then (cd "src") (ls "-la"))}

@section{Data from the world}

Inside banco there are only terms; bytes stay at the edges. A tool's output becomes a value once,
where it enters, with a type you declare: a record is the shape you expect, and a field that is
missing is an error there, not three steps later.

@example{(claim kubectl Command)
         (define kubectl (command "kubectl"))
         (record Pod (name String) (restarts Nat))
         ,plan (read-as (List Pod)
                        (stdout (kubectl "get" "pods" "-o" "json")))}

A value is saved as its print, and loaded back with its type: the file is a term, and it is
checked as a line is.

@example{(record Pod (name String) (restarts Nat))
         ,plan (save "pods" (list (pod #:name "a" #:restarts 1)))
         ,plan (load (List Pod) "pods")}

@section{The prompt}

The prompt shows a line of context (the directory, the git branch, the issue, the outcome and
duration of the last line) and then @tt{❯}. The line of context is a term of the home,
@tt{prompt-line : Cmd (List Part)}, which the home's init can redefine:

@verbatim|{
(claim prompt-line (Cmd (List Part)))
(define prompt-line
  (bind (getenv "AWS_PROFILE")
        (λ (p) (ret (match p
                      (nothing (list cwd git-branch last-status))
                      ((just x) (list (painted accent "aws") (painted muted x) cwd git-branch last-status)))))))
}|
