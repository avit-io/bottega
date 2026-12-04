#lang bottega
; The world of git (PRINCIPLES.md M2, M3): a repository is asked how it is, and told how it must
; be. Asking answers with terms, read from git's text here, once; wanting is the common want
; (bottega/lib/want), which does only what is missing and then looks again:
;
;   (changes)                                            what differs, as (List Change)
;   (want repo (list (staged "README.md") (committed "docs: the readme")))
;   (want repo (list (pushed)))                          again: it is already so, nothing runs
;
; Which git commands, with which flags, and what their text means is known here and nowhere else.

(require bottega/lib/text bottega/lib/plan bottega/lib/want banco/lib/proc banco/lib/cmd banco/lib/posix)

; What who describes sees (PRINCIPLES.md M6): the questions, the states, the world.
(export (Change index tree path) (Commit id subject)
        changes current-branch history
        Git staged committed on pushed repo)


; --- asking ---

; A path that differs, as git status says it: the index against the last commit, the tree against
; the index. " " is no difference, M modified, A added, D deleted, ? not tracked.
; ponytail: a rename is one path, "old -> new"; two fields when someone needs them.
(record Change
  (index String)
  (tree String)
  (path String))

(claim change-of (→ String (List Change)))             ; a line of git status --porcelain, or none
(define (change-of line)
  (match (groups "(.)(.) (.*)" line)
    ((:: x (:: y (:: p nil))) (list (change x y p)))
    (_                        nil)))

(claim changes (Cmd (List Change)))
(define changes (fmap (λ (o) (concat-map change-of (lines (Out.stdout o)))) (run (git "status" "--porcelain"))))

(claim current-branch (Cmd String))                    ; "" on a detached head
(define current-branch (fmap (λ (o) (trim (Out.stdout o))) (run (git "branch" "--show-current"))))

(record Commit
  (id String)
  (subject String))

(claim commit-of (→ String (List Commit)))
(define (commit-of line)
  (match (groups "([0-9a-f]+)\t(.*)" line)
    ((:: i (:: s nil)) (list (commit i s)))
    (_                 nil)))

(claim history (→ Nat (Cmd (List Commit))))            ; the last n commits, newest first
(define (history n)
  (fmap (λ (o) (concat-map commit-of (lines (Out.stdout o))))
        (run (git "log" "-n" (show n) "--format=%h%x09%s"))))

; --- wanting ---

(data Git
  (staged String)            ; this path is in the index as it is in the tree
  (committed String)         ; nothing staged is left out of a commit; the message, if one is made
  (on String)                ; the head is this branch, made here if it is not there
  (pushed))                  ; the upstream has every commit of the branch

(claim says? (→ Proc String String (Cmd Bool)))        ; does a line of p match? flags: grep's
(define (says? p flags pattern) (succeeds? (run (quiet (into p (grep flags pattern))))))

(claim holds? (→ Git (Cmd Bool)))
(define (holds? g)
  (match g
    ((staged p)    (fmap not (says? (git "status" "--porcelain" "--" p) "-q" "^.[^ ]")))
    ((committed _) (succeeds? (run (quiet (git "diff" "--cached" "--quiet")))))
    ((on b)        (says? (git "branch" "--show-current") "-qxF" b))
    (pushed        (says? (git "rev-list" "--count" "@{u}..HEAD") "-qx" "0"))))

; ponytail: a branch without an upstream is pushed to origin; a remote as a field when one has two.
(claim make (→ Git (Cmd ⊤)))
(define (make g)
  (match g
    ((staged p)    (then (run (git "add" "--" p)) skip))
    ((committed m) (then (run (git "commit" "-m" m)) skip))
    ((on b)        (then (or-else (run (quiet (git "switch" b))) (run (git "switch" "-c" b))) skip))
    (pushed        (then (or-else (run (quiet (git "push"))) (run (git "push" "-u" "origin" "HEAD"))) skip))))

(claim repo (World Git))
(define repo (world holds? make))
