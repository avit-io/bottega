#lang bottega
; The world of files (PRINCIPLES.md M2, M3): a directory is asked how it is, and told how it must
; be. What a shell does with ls, cat, pwd, mkdir, rm and a redirection:
;
;   current-directory                      where the steps run
;   (entries ".")                          what is there, as (List Entry)
;   (text "notes/today.txt")               a file's text
;   (want files (list (dir "notes") (file "notes/today.txt" "write to Vasari\n") (gone "old")))
;
; Wanting is the common want (bottega/lib/want): it makes only what is missing, and looks again.
; A path is from the directory the steps run in.

(require bottega/lib/text bottega/lib/plan bottega/lib/want banco/lib/proc banco/lib/cmd)

; What who describes sees (PRINCIPLES.md M6): the questions, the states, the world.
(export (Entry name kind) Kind directory plain  current-directory entries text
        Files dir file gone files)

; --- asking ---

(data Kind
  (directory)
  (plain))                             ; anything that is not a directory

(record Entry
  (name String)
  (kind Kind))

(claim entry-of (→ String (List Entry)))               ; a line of ls -1Ap: a directory ends in /
(define (entry-of line)
  (match (groups "(.*)/" line)
    ((:: n nil) (list (entry n directory)))
    (_          (if (same? line "") nil (list (entry line plain))))))

(claim entries (→ String (Cmd (List Entry))))          ; hidden ones too, not . and ..
(define (entries d)
  (fmap (λ (o) (concat-map entry-of (lines (Out.stdout o))))
        (run (exec "ls" (list "-1Ap" "--" d)))))

(claim text (→ String (Cmd String)))
(define (text p) (fmap Out.stdout (run (exec "cat" (list "--" p)))))

(claim current-directory (Cmd String))
(define current-directory (fmap (λ (o) (trim (Out.stdout o))) (run (exec "pwd" nil))))

; --- wanting ---

(data Files
  (dir String)                        ; this directory is there
  (file String String)                ; this file is there, with exactly this text
  (gone String))                      ; this is not there

(claim written (→ String Proc))                        ; a process that writes the text, as it is
(define (written s) (exec "printf" (list "%s" s)))

(claim holds? (→ Files (Cmd Bool)))
(define (holds? w)
  (match w
    ((dir p)    (succeeds? (run (quiet (exec "test" (list "-d" p))))))
    ((file p s) (succeeds? (run (quiet (into (written s) (exec "cmp" (list "-s" "--" p "-")))))))
    ((gone p)   (fmap not (succeeds? (run (quiet (exec "test" (list "-e" p)))))))))

(claim make (→ Files (Cmd ⊤)))
(define (make w)
  (match w
    ((dir p)    (then (run (exec "mkdir" (list "-p" "--" p))) skip))
    ((file p s) (then (run (write-to p (written s))) skip))
    ((gone p)   (then (run (exec "rm" (list "-rf" "--" p))) skip))))

(claim files (World Files))
(define files (world holds? make))

; want goes through a world that is a value, and a theorem still sees the typed requests: every
; mkdir comes after the directory was asked for, whatever the answer.
(claim asked-first (So (all (earlier (program? "test" "-d") (program? "mkdir" "-p") false)
                            (histories (want files (list (dir "notes")))))))
(define asked-first auto)
