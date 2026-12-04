#lang scribble/manual
@(require "doc.rkt")

@title[#:tag "banco"]{Banco: the shell}

Banco is a shell whose every line is a bottega term. A line is checked before anything runs: a
path that is not one, an argument of the wrong type, a name that does not exist are errors before
the world is touched.

At the prompt one @emph{asks} and @emph{wants}. A world answers a question with terms, and is told
how it must be; how it gets there is the world's, written once. The sessions on this page ran
while the site was built, in an empty directory: what is under a line is what banco printed.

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

@section{Asking and wanting: files}

The world of files is told how a directory must be: this directory is there, this file is there
with this text, this is gone. @tt{want} makes only what is missing, then looks again; a second
time, it does nothing. @tt{missing-of} asks what is missing, and touches nothing.

@live{(missing-of files (list (dir "notes")))
      (want files (list (dir "notes")
                        (file "notes/today.txt" "write to Vasari\n")))
      (entries ".")
      (entries "notes")
      (text "notes/today.txt")
      (missing-of files (list (dir "notes") (gone "notes/today.txt")))}

What a shell does with @tt{mkdir -p}, a redirection, @tt{ls}, @tt{cat} and @tt{test} is in the
world (@tt{banco/lib/files.rkt}), once. The answers are terms: @tt{(entries ".")} is a list of
records, not text to cut.

@section{Asking and wanting: git}

A repository is a world too. @tt{changes}, @tt{current-branch} and @tt{history} answer with terms
read from git's text; @tt{staged}, @tt{committed}, @tt{on} and @tt{pushed} are states of the world
@tt{repo}.

@live{(run (git "init" "-q" "-b" "main"))
      (want files (list (file "README.md" "a place to work\n")))
      changes
      (want repo (list (staged "README.md") (committed "the readme")))
      changes
      (history 3)
      (want repo (list (staged "README.md") (committed "again")))
      (history 3)
      (want repo (list (on "work")))
      current-branch}

The second @tt{want} with the same states made no commit: it was already so.

@section{Programs are descriptions, and @tt{run} is said}

A command is a function of its arguments: @tt{(git "status")} is a description of a process, a
value like any other. A line that is a description shows it. Running it is said, @tt{(run …)}: one
act, the gesture that leaves what banco can describe. A pipe is a description too, so it is one act.

@live{(git "status" "-sb")
      (run (git "init" "-q" "-b" "main"))
      (run (git "status" "-sb"))
      (run (into (echo "one\ntwo\nthree") (grep "t")))
      (run (write-to "out.txt" (echo "kept")))
      (text "out.txt")}

A program that is not there is declared once, in the home's init:

@example{(claim kubectl Command)
         (define kubectl (command "kubectl"))
         (kubectl "get" "pods")
         ,type (run (kubectl "get" "pods"))}

@section{What the prompt does not have}

What a plan is made with is not in the prompt's scope: no sequence, no reading an answer to
choose the next step, no loop over steps, no program by its bare name. They are how a world does
what it is asked, and they are written where worlds are made.

@refused{(then (run (echo "a")) (run (echo "b")))
         (bind (glob "*.go") (λ (fs) (run (wc "-l" fs))))
         (for-each (λ (f) (run (rm f))) (list "a" "b"))
         (run (exec "rm" (list "-rf" "x")))}

Requiring the plan does not bring them: a library shows who describes what it exports.

@refused-at-last{(require bottega/lib/plan)
         (then (run (echo "a")) (run (echo "b")))}

@section{A file describes}

A script (@tt{banco file}, or @tt{#!/usr/bin/env banco}) and the home's init see what the prompt
sees, without @tt{run}: questions, wanted states, definitions. It is checked whole before its first
line runs. So a file is never a row of commands; what is done again and again asks for a world.

@verbatim|{
#!/usr/bin/env banco
(want files (list (dir "notes") (file "notes/today.txt" "write to Vasari\n")))
(entries "notes")
}|

The session is saved as such a file. An act said at the prompt is kept in it as what was said, a
comment: running the session again does not run it again.

@section{From commands to descriptions}

What was a line of commands is now a question, a state, or an act that is said.

@tabular[#:sep @hspace[2] #:style 'boxed
  (list (list @bold{before} @bold{now})
        (list @tt{(git "status")} @tt{changes})
        (list @tt{(begin (git "add" "f") (git "commit" "-m" "m"))} @tt{(want repo (list (staged "f") (committed "m")))})
        (list @tt{(git "switch" "-c" "work")} @tt{(want repo (list (on "work")))})
        (list @tt{(mkdir "-p" "notes")} @tt{(want files (list (dir "notes")))})
        (list @tt{(write-to "f" (echo "text"))} @tt{(want files (list (file "f" "text\n")))})
        (list @tt{(rm "-rf" "old")} @tt{(want files (list (gone "old")))})
        (list @tt{(ls "-la")} @tt{(entries ".")})
        (list @tt{(cat "f")} @tt{(text "f")})
        (list @tt{(make "test")} @tt{(run (make "test"))})
        (list @tt{(then a b), (bind a f)} "in a world, in a lib directory"))]

@section{A world of the home}

When something is done again and again, it asks for a world: a module in a directory named
@tt{lib}, where the plan's constructors are seen. It says what it shows with @tt{export}; the rest
is its own. This one answers what Kubernetes says about pods, as records:

@world{(require bottega/lib/text bottega/lib/plan banco/lib/proc banco/lib/cmd)

(export (Pod name restarts) pods restarting)

(record Pod (name String) (restarts Nat))

(claim kubectl Command)
(define kubectl (command "kubectl"))

; the tool's JSON, read once, where it enters: a field that is missing is a clear error
(claim pods (Cmd (List Pod)))
(define pods (read-as (List Pod) (stdout (run (kubectl "get" "pods" "-o" "json")))))

(claim restarting (→ (List Pod) (List Pod)))
(define (restarting ps) (filter (λ (p) (not (nat=? (Pod.restarts p) 0))) ps))
}

The home names its directory (@tt{bottega.lib.banco @"{" collections = [ ./lib ]; @"}"}), and at
the prompt @tt{(require pods)} brings @tt{pods} and @tt{restarting}: not @tt{kubectl}, not
@tt{read-as}.

@section{The prompt}

The prompt shows a line of context (the directory, the git branch, the issue, the outcome and
the duration of the last line) and then @tt{❯}. The line of context is a term of the home,
@tt{prompt-line}. One that reads the world to choose its parts is made in a world of the home:

@world{(require bottega/lib/text bottega/lib/plan banco/lib/cmd banco/lib/prompt)

(export aws-line)

(claim aws-line (Cmd (List Part)))
(define aws-line
  (bind (getenv "AWS_PROFILE")
        (λ (p) (ret (match p
                      (nothing (list cwd git-branch last-status))
                      ((just x) (list (painted accent "aws") (painted muted x) cwd git-branch last-status)))))))
}

and the init names it:

@verbatim|{
(require line)
(claim prompt-line (Cmd (List Part)))
(define prompt-line aws-line)
}|

@section{A guarantee is a line}

A plan is data, so a property of it is a function, and a guarantee is a theorem: a claim, and its
proof. The plan is not written: a world gives it for a description, and the theorem is about the
plan nobody wrote. Here a release of disegno says what it wants and what each target needs; the
order comes from the needs.

@example{(require disegno/lib/release disegno/lib/go)
         (claim shop (→ Dir Release))
         (define (shop src)
           (release (list (target "image" (made (image-at (serving (binary src)) "registry.example.com/shop-api:1"))
                                  (list "vetted"))
                          (target "vetted" (gate (passing (vetted src)) (list)) (list)))))
         (claim tested (Π ((src Dir)) (Before test? publish? (realize (shop src)))))
         (define (tested src) auto)}

That every target finds its place is checked, not written. A need nobody makes is refused, and
the error says which target has no place, and which have:

@refused-at-last{(require disegno/lib/release disegno/lib/go)
         (claim shop (→ Dir Release))
         (define (shop src)
           (release (list (target "image" (made (image-at (serving (binary src)) "registry.example.com/shop-api:1"))
                                  (list "scanned"))
                          (target "vetted" (gate (passing (vetted src)) (list)) (list)))))}
