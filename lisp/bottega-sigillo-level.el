;;; bottega-sigillo-level.el --- a global of Bottega, at some levels  -*- lexical-binding: t -*-

;; Copyright (C) 2026 Alvise Vitturi
;; SPDX-License-Identifier: LGPL-3.0-or-later

;;; Commentary:
;; A global of Bottega holds at every level: in (≡ Nat 1 2) and in (≡ Type Nat Bool) it is the
;; same ≡.  Sigillo has only numerals, so there each is a name of its own, with a judgment of its
;; own: ≡, and ≡{1.1}.  Such a name is an instance.
;;
;;   NAME           the global at the least levels that it can have: for most, all 0
;;   NAME{1.0}      the global where its level variables, in order, are 1 and 0
;;
;; No name of Bottega has a brace in it.  A constructor is at the levels of its data, and is
;; written with those.
;;
;; The levels of each use are those that Bottega's kernel found, which are constraints, at their
;; least (`bottega--uses').  Nothing here is trusted: at a wrong level Sigillo refuses.
;;
;; What the rest of the translation reads, the type and the clauses of an instance, has no level
;; variable left, and each global in it is an instance.

;;; Code:

(require 'seq)
(require 'bottega-check)

;;;; The name of an instance

(defun bottega-sigillo-instance-p (name)
  "Whether NAME is a global at levels that are not its least."
  (string-suffix-p "}" (symbol-name name)))

(defun bottega-sigillo-base (name)
  "The global of Bottega that NAME is an instance of."
  (if (bottega-sigillo-instance-p name)
      (bottega--intern (car (split-string (symbol-name name) "{")))
    name))

(defun bottega-sigillo--lookup (name)
  "What Bottega has for the global that NAME is an instance of."
  (bottega--lookup (bottega-sigillo-base name)))

(defun bottega-sigillo--shown (name)
  "NAME as the person wrote it, and its levels."
  (let ((base (bottega-sigillo-base name)))
    (format "%s%s" (bottega--display-name base)
            (substring (symbol-name name) (length (symbol-name base))))))

(defun bottega-sigillo--owner (base)
  "The global whose levels those of BASE are: for a constructor, its data."
  (let ((global (bottega--lookup base)))
    (if (eq (bottega--global-kind global) 'con) (bottega--global-info global) base)))

(defun bottega-sigillo--at (base levels)
  "The name of BASE where the variables of its owner are LEVELS."
  (if (equal levels (bottega-sigillo--least-levels (bottega-sigillo--owner base)))
      base
    (bottega--intern (format "%s{%s}" base (mapconcat #'number-to-string levels ".")))))

(defun bottega-sigillo--levels (name)
  "The levels of the instance NAME, one for each variable of its owner."
  (if (bottega-sigillo-instance-p name)
      (seq-map #'string-to-number
               (split-string (cadr (split-string (symbol-name name) "[{}]")) "\\."))
    (bottega-sigillo--least-levels (bottega-sigillo--owner name))))

(defun bottega-sigillo--constructors (name)
  "The constructors of the data NAME, at its levels."
  (let ((levels (bottega-sigillo--levels name)))
    (seq-map (lambda (constructor) (bottega-sigillo--at constructor levels))
             (bottega--global-info (bottega-sigillo--lookup name)))))

(defun bottega-sigillo--data-of (name)
  "The data that the constructor NAME builds, at its levels."
  (bottega-sigillo--at (bottega--global-info (bottega-sigillo--lookup name))
                       (bottega-sigillo--levels name)))

;;;; The least levels

(defun bottega-sigillo--level-variables (base)
  "The level variables of the type of BASE."
  (car (gethash base bottega--schemes)))

(defun bottega-sigillo--store (base)
  "The constraints on levels that are left from where BASE was declared."
  (car (gethash base bottega--uses)))

(defun bottega-sigillo--least (store known variable)
  "The least that VARIABLE can be in STORE, where KNOWN gives some others: an alist."
  (or (cdr (assq variable known))
      (let ((distances (bottega--distances store variable)))
        ;; A distance D to another says that the other is at most D more.
        (seq-max (cons 0 (seq-keep (pcase-lambda (`(,other . ,at))
                                     (let ((distance (gethash other distances)))
                                       (and distance (- at distance))))
                                   (cons '(zero . 0) known)))))))

(defun bottega-sigillo--least-levels (base)
  "The least levels of BASE."
  (pcase-let ((`(,variables ,constraints ,_) (gethash base bottega--schemes)))
    ;; The scheme has what follows from all the constraints: (X Y C) says that X is at most Y + C.
    (seq-map (lambda (variable)
               (seq-max (cons 0 (seq-keep (pcase-lambda (`(,x ,y ,c)) (and (eq x 'zero) (eql y variable) (- c)))
                                          constraints))))
             variables)))

(defun bottega-sigillo--known (name)
  "For each level variable of the owner of the instance NAME, its level: an alist."
  (seq-mapn #'cons
            (bottega-sigillo--level-variables (bottega-sigillo--owner (bottega-sigillo-base name)))
            (bottega-sigillo--levels name)))

;;;; A term without level variables

(defun bottega-sigillo--settled (name store uses term)
  "TERM, of the declaration of the instance NAME, with each level and each global settled.
STORE has the constraints on its levels, and USES the levels of its globals."
  (let* ((known (bottega-sigillo--known name))
         ;; Where no edge is negative nothing asks for more than 0, and there is nothing to look for.
         (least (if (and (null known)
                         (not (seq-some (pcase-lambda (`(,_ . ,edges))
                                          (seq-some (lambda (edge) (< (cdr edge) 0)) edges))
                                        store)))
                    (lambda (_) 0)
                  (lambda (variable) (bottega-sigillo--least store known variable)))))
    (named-let settle ((term term))
      (pcase term
        (`[ttype ,(and level (pred bottega--lvar-p))]
         (bottega--ttype (+ (bottega--lvar-k level) (funcall least (bottega--lvar-id level)))))
        (`[tglob ,base]
         (let* ((owner (bottega-sigillo--owner base))
                (variables (bottega-sigillo--level-variables base))
                ;; What is declared together has the same variables, and no renaming.
                (renaming (cdr (assq term uses)))
                (levels (seq-map (lambda (variable)
                                   (funcall least (if renaming (gethash variable renaming) variable)))
                                 variables)))
           (if (null (bottega-sigillo--level-variables owner)) term
             (bottega--tglob
              (bottega-sigillo--at
               base
               (if (eq owner base) levels
                 (let ((given (seq-mapn #'cons variables levels))
                       (store (bottega-sigillo--store owner)))
                   (seq-map (lambda (variable) (bottega-sigillo--least store given variable))
                            (bottega-sigillo--level-variables owner)))))))))
        (`[tapp ,function ,argument ,way]
         (bottega--tapp (settle function) (settle argument) way))
        (`[tlam ,x ,way ,body] (bottega--tlam x way (settle body)))
        (`[tpi ,x ,way ,domain ,result] (bottega--tpi x way (settle domain) (settle result)))
        (`[tann ,body ,type] (bottega--tann (settle body) (settle type)))
        (_ term)))))

(defun bottega-sigillo--type-of (name)
  "The type of the instance NAME, as a term, with its defines folded."
  (let* ((base (bottega-sigillo-base name))
         (written (bottega--signature-of base)))
    (if written
        ;; The kernel has seen this very term, and has said the levels of what is in it.
        (pcase-let ((`(,store . ,uses) (gethash base bottega--uses)))
          (bottega-sigillo--settled name store uses written))
      (let ((type (bottega--reify 0 (bottega--global-type (bottega--lookup base))
                                  #'bottega--force-metas))
            (bottega--levels (bottega--box (bottega-sigillo--store base)))
            (bottega--used (bottega--box nil)))
        (bottega--kernel-type-level type)
        (bottega-sigillo--settled name (bottega--levels-snapshot) (bottega--unbox bottega--used) type)))))

(defun bottega-sigillo--clauses-of (name)
  "The clauses of the instance NAME of a define."
  (pcase-let ((`(,store . ,uses) (gethash (bottega-sigillo-base name) bottega--uses)))
    (seq-map (lambda (clause)
               (bottega--rt-clause (bottega--rt-clause-patterns clause)
                                   (bottega--rt-clause-size clause)
                                   (bottega-sigillo--settled name store uses (bottega--rt-clause-body clause))))
             (cdr (bottega--global-info (bottega-sigillo--lookup name))))))

(provide 'bottega-sigillo-level)

;; Local Variables:
;; byte-compile-warnings: (not docstrings)
;; End:
;;; bottega-sigillo-level.el ends here
