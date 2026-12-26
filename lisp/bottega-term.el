;;; bottega-term.el --- terms, values, surface nodes, syntax  -*- lexical-binding: t -*-

;; Copyright (C) 2026 Alvise Vitturi
;; SPDX-License-Identifier: LGPL-3.0-or-later

;;; Commentary:
;; The data of the checker: terms, values, surface nodes, positions. Every node is a vector
;; whose first slot is its tag: (bt-tvar 0) is [tvar 0], so that pcase takes it apart with
;; `[tvar ,i] and equal compares it.
;;
;; Two things Emacs Lisp reads differently from bottega, settled here once:
;;   nil      is the empty list in Emacs; in bottega it is the constructor of List. The reader
;;            gives it as `bt-nil', an uninterned symbol named "nil": a symbol like any other.
;;   #:name   a keyword, (pod #:name "a"): the symbol named "#:name", which no bottega name can be.

;;; Code:

(require 'cl-lib)
(require 'subr-x)

(defmacro bt-defnode (name &rest fields)
  "A node NAME with FIELDS: constructor, predicate, accessors and setters, all inline."
  (let* ((pfx (concat "bottega--" (symbol-name name)))
         (i 0))
    `(progn
       (defsubst ,(intern pfx) ,fields (vector ',name ,@fields))
       (defsubst ,(intern (concat pfx "-p")) (x) (and (vectorp x) (eq (aref x 0) ',name)))
       ,@(mapcan (lambda (f)
                   (setq i (1+ i))
                   (list `(defsubst ,(intern (concat pfx "-" (symbol-name f))) (x) (aref x ,i))
                         `(defsubst ,(intern (concat "bottega--set-" (symbol-name name) "-" (symbol-name f))) (x v)
                            (aset x ,i v))))
                 fields))))

;;; --- symbols ---

;; defvar, not defconst: loading the file again must not make another one, or the modules read
;; before would name a nil no one knows.
(defvar bt-nil (make-symbol "nil") "Bottega's nil: List's constructor, a symbol and not the empty list.")

(defun bt-intern (s)
  "The bottega name written S."
  (if (equal s "nil") bt-nil (intern s)))

(defun bt-keyword-p (x) (and (symbolp x) x (string-prefix-p "#:" (symbol-name x))))
(defun bt-keyword (s) (intern (concat "#:" s)))
(defun bt-keyword-name (k) (substring (symbol-name k) 2))

(defsubst bt-box (v) (list v))
(defsubst bt-unbox (b) (car b))
(defsubst bt-set-box (b v) (setcar b v))

;;; --- terms: variables are de Bruijn indices (0 = the innermost) ---

(bt-defnode tvar index)
(bt-defnode tglob name)
(bt-defnode tapp fn arg vis)
(bt-defnode tlam name vis body)
(bt-defnode tpi name vis dom cod)
(bt-defnode ttype level)                ; a natural, or a level variable (bottega-level.el)
(bt-defnode tstr s)
(bt-defnode tnum n)                     ; zero/add1 in the logic, an integer here
(bt-defnode tann term type)
(bt-defnode tmeta id)
(bt-defnode timeta id)                  ; a metavariable applied to the whole context

;;; --- values: variables are de Bruijn levels (0 = the outermost) ---
;; A spine is the list of a stuck head's arguments, in order: (value . visibility).

(bt-defnode vlam name vis env body)
(bt-defnode vpi name vis dom env cod)
(bt-defnode vtype level)
(bt-defnode vrigid level spine)
(bt-defnode vflex meta spine)
;; A global that does not reduce (yet). Its last slot remembers what forcing it gave: a slot of
;; the value itself costs nothing, where a weak table keyed by the value made Emacs collect
;; garbage for 40% of the time.
(defsubst bt-vglob (name spine) (vector 'vglob name spine nil))
(defsubst bt-vglob-p (x) (and (vectorp x) (eq (aref x 0) 'vglob)))
(defsubst bt-vglob-name (x) (aref x 1))
(defsubst bt-vglob-spine (x) (aref x 2))
(defsubst bt-vglob-memo (x) (aref x 3))
(defsubst bt-set-vglob-memo (x v) (aset x 3 v))
(bt-defnode vstr s)
(bt-defnode vnum n)

(defsubst bt-vvar (level) (bt-vrigid level nil))

;;; --- run-time clauses ---

(bt-defnode pvar slot)
(bt-defnode pdot)
(bt-defnode pcon name args)
(bt-defnode rt-clause patterns size body)

(defun bt-explicit-names (v)
  "The names of a function type's explicit binders, in order (`_' where it names none)."
  (cond ((bt-vpi-p v) (let ((rest (bt-explicit-names (bt-vpi-cod v))))
                        (if (eq (bt-vpi-vis v) 'e) (cons (bt-vpi-name v) rest) rest)))
        ((bt-tpi-p v) (let ((rest (bt-explicit-names (bt-tpi-cod v))))
                        (if (eq (bt-tpi-vis v) 'e) (cons (bt-tpi-name v) rest) rest)))
        (t nil)))

;;; --- positions and syntax ---

;; A position: the file, the line (from 1), the column (from 0), the offset (from 1), the span.
(bt-defnode srcloc source line column position span)

(defun bt-srcloc-string (l)
  (format "%s:%s:%s" (bt-srcloc-source l) (bt-srcloc-line l) (bt-srcloc-column l)))

;; What the reader gives: a datum with its position. A list's datum is a list of syntax.
(bt-defnode stx e loc)

(defun bt-syntax->datum (s)
  (cond ((bt-stx-p s) (bt-syntax->datum (bt-stx-e s)))
        ((consp s) (mapcar #'bt-syntax->datum s))
        (t s)))

(defun bt-datum->syntax (like datum)
  "DATUM as syntax at LIKE's position; the syntax already inside it keeps its own."
  (cond ((bt-stx-p datum) datum)
        ((consp datum) (bt-stx (mapcar (lambda (d) (bt-datum->syntax like d)) datum) (and like (bt-stx-loc like))))
        (t (bt-stx datum (and like (bt-stx-loc like))))))

(defun bt-syntax-list (s)
  "The parts of S if it is a list, or :none."
  (let ((e (bt-stx-e s))) (if (listp e) e :none)))

(defun bt-id-p (s) (let ((e (bt-stx-e s))) (and e (symbolp e) (not (bt-keyword-p e)))))
(defun bt-stx-sym (s) (bt-stx-e s))

;;; --- the surface, after reading: every node has its position in slot 1 ---

(bt-defnode s-name loc sym)
(bt-defnode s-lit loc value)
(bt-defnode s-type loc level)
(bt-defnode s-app loc head args)
(bt-defnode s-arrow loc binders result)
(bt-defnode s-lam loc names body)
(bt-defnode s-let loc bindings body)
(bt-defnode s-the loc type expr)
(bt-defnode s-list loc items)
(bt-defnode s-match loc scrutinees clauses)
(bt-defnode s-named loc name expr)
(bt-defnode s-hole loc)
(bt-defnode s-auto loc)
(bt-defnode binder name vis type)
(bt-defnode clause loc patterns body)

(defsubst bt-node-loc (e) (aref e 1))

(defvar bt-as-tag (make-symbol "as"))
(defun bt-as-pattern-p (p) (and (consp p) (eq (car p) bt-as-tag)))

(bt-defnode d-data loc name type constructors)
(bt-defnode d-define loc name type clauses doc)
(bt-defnode d-extern loc name type spec)
(bt-defnode d-builtin loc key name)
(bt-defnode d-coercion loc name)
(bt-defnode d-open loc name)
(bt-defnode d-prop loc name)
(bt-defnode d-extend loc name constructors)

(defun bt-unparse (e)
  "Back to an s-expression, for messages."
  (cond
   ((bt-s-name-p e) (bt-s-name-sym e))
   ((bt-s-lit-p e) (bt-s-lit-value e))
   ((bt-s-type-p e) (if (bt-s-type-level e) (list 'Type (bt-s-type-level e)) 'Type))
   ((bt-s-app-p e) (cons (bt-unparse (bt-s-app-head e))
                         (mapcan (lambda (a) (if (bt-s-named-p a)
                                                 (list (bt-keyword (symbol-name (bt-s-named-name a))) (bt-unparse (bt-s-named-expr a)))
                                               (list (bt-unparse a))))
                                 (bt-s-app-args e))))
   ((bt-s-arrow-p e) `(→ ,@(mapcar (lambda (b) (bt-unparse (bt-binder-type b))) (bt-s-arrow-binders e)) ,(bt-unparse (bt-s-arrow-result e))))
   ((bt-s-lam-p e) `(λ ,(bt-s-lam-names e) ,(bt-unparse (bt-s-lam-body e))))
   ((bt-s-let-p e) `(let ,(mapcar (lambda (b) (list (car b) (bt-unparse (cdr b)))) (bt-s-let-bindings e)) ,(bt-unparse (bt-s-let-body e))))
   ((bt-s-the-p e) `(the ,(bt-unparse (bt-s-the-type e)) ,(bt-unparse (bt-s-the-expr e))))
   ((bt-s-list-p e) `(list ,@(mapcar #'bt-unparse (bt-s-list-items e))))
   ((bt-s-match-p e) `(match ,@(mapcar #'bt-unparse (bt-s-match-scrutinees e)) …))
   ((bt-s-hole-p e) 'TODO)
   ((bt-s-auto-p e) 'auto)
   (t e)))

(defun bt-mentioned-names (e)
  (cond
   ((bt-s-name-p e) (list (bt-s-name-sym e)))
   ((bt-s-app-p e) (mapcan #'bt-mentioned-names (cons (bt-s-app-head e) (bt-s-app-args e))))
   ((bt-s-named-p e) (bt-mentioned-names (bt-s-named-expr e)))
   ((bt-s-arrow-p e) (append (bt-mentioned-names (bt-s-arrow-result e))
                             (mapcan (lambda (b) (bt-mentioned-names (bt-binder-type b))) (bt-s-arrow-binders e))))
   ((bt-s-lam-p e) (bt-mentioned-names (bt-s-lam-body e)))
   ((bt-s-let-p e) (append (bt-mentioned-names (bt-s-let-body e))
                           (mapcan (lambda (b) (bt-mentioned-names (cdr b))) (bt-s-let-bindings e))))
   ((bt-s-the-p e) (append (bt-mentioned-names (bt-s-the-type e)) (bt-mentioned-names (bt-s-the-expr e))))
   ((bt-s-list-p e) (mapcan #'bt-mentioned-names (bt-s-list-items e)))
   ((bt-s-match-p e) (append (mapcan #'bt-mentioned-names (bt-s-match-scrutinees e))
                             (mapcan (lambda (c) (and (bt-clause-body c) (bt-mentioned-names (bt-clause-body c))))
                                     (bt-s-match-clauses e))))
   (t nil)))

;;; --- printing as Racket does: messages, goals and the generated headers keep its notation ---

(defun bt-write-string (s)
  (concat "\""
          (mapconcat (lambda (c)
                       (pcase c
                         (?\" "\\\"") (?\\ "\\\\") (?\n "\\n") (?\t "\\t") (?\r "\\r")
                         (7 "\\a") (8 "\\b") (11 "\\v") (12 "\\f") (27 "\\e")
                         (_ (if (or (< c 32) (= c 127)) (format "\\u%04X" c) (string c)))))
                     s "")
          "\""))

(defun bt-write-symbol (x)
  (let ((s (symbol-name x)))
    (if (or (string-prefix-p "#:" s)
            (not (or (string= s "") (string= s ".")
                     (string-match-p "[][ \t\n(){}\",'`;|\\]" s)
                     (and (string-prefix-p "#" s) (not (string-prefix-p "#%" s)))
                     (string-match-p "\\`[+-]?\\([0-9]+\\.?[0-9]*\\|\\.[0-9]+\\)\\'" s))))
        s
      (concat "|" s "|"))))

(defun bt-print (x write)
  "X as Racket's write (WRITE non-nil) or display prints it."
  (cond ((null x) "()")
        ((stringp x) (if write (bt-write-string x) x))
        ((symbolp x) (if write (bt-write-symbol x) (symbol-name x)))
        ((integerp x) (number-to-string x))
        ((floatp x) (cond ((= x 1.0e+INF) "+inf.0") ((= x -1.0e+INF) "-inf.0") (t (format "%s" x))))
        ((consp x)
         (let ((parts nil))
           (while (consp x) (push (bt-print (car x) write) parts) (setq x (cdr x)))
           (concat "(" (string-join (nreverse parts) " ") (if x (concat " . " (bt-print x write)) "") ")")))
        ((vectorp x) (concat "#(" (mapconcat (lambda (y) (bt-print y write)) x " ") ")"))
        (t (format "%S" x))))

(defun bt-format (fmt &rest args)
  "Racket's format, for ~a, ~s and ~~."
  (let ((out nil) (i 0) (n (length fmt)))
    (while (< i n)
      (let ((c (aref fmt i)))
        (if (and (eq c ?~) (< (1+ i) n))
            (let ((d (aref fmt (1+ i))))
              (push (pcase d
                      (?a (bt-print (pop args) nil))
                      (?s (bt-print (pop args) t))
                      (?~ "~")
                      (_ (string c d)))
                    out)
              (setq i (+ i 2)))
          (push (string c) out)
          (setq i (1+ i)))))
    (apply #'concat (nreverse out))))

(provide 'bottega-term)

;; Local Variables:
;; byte-compile-warnings: (not docstrings)
;; read-symbol-shorthands: (("bt-" . "bottega--"))
;; End:
;;; bottega-term.el ends here
