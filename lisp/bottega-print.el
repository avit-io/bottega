;;; bottega-print.el --- terms back to s-expressions  -*- lexical-binding: t -*-

;; Copyright (C) 2026 Alvise Vitturi
;; SPDX-License-Identifier: LGPL-3.0-or-later

;;; Commentary:
;; Printing terms: for error messages, TODO goals, the editor and the headers of compiled files.

;;; Code:

(require 'bottega-unify)

(defvar bt-written-levels nil "A table id → name: every Type says its level.")

(defun bt-level->sexp (n)
  (cl-flet ((name (id)
              (or (gethash id bt-written-levels)
                  (let* ((i (hash-table-count bt-written-levels))
                         (s (if (< i 6) (intern (string (aref "uvwxyz" i))) (intern (format "u%d" i)))))
                    (puthash id s bt-written-levels)))))
    (pcase n
      (`[lvar ,id 0] (name id))
      (`[lvar ,id ,k] (intern (format "%s+%s" (name id) k)))
      (_ n))))

(defun bt-term->sexp (names tm)
  "TM as an s-expression; NAMES the bound variables, innermost first."
  (pcase tm
    (`[tvar ,i] (if (< i (length names)) (nth i names) (list 'var i)))
    (`[tglob ,n] (bt-display-name n))
    (`[tstr ,s] s)
    (`[tnum ,n] n)
    (`[ttype ,n] (cond (bt-written-levels (list 'Type (bt-level->sexp n)))
                       ((and (integerp n) (> n 0)) (list 'Type n))
                       (t 'Type)))
    (`[tann ,e ,ty] (list 'the (bt-term->sexp names ty) (bt-term->sexp names e)))
    ((or `[tmeta ,m] `[timeta ,m]) (intern (format "?%s" m)))
    (`[tlam ,x ,_ ,body] `(λ (,x) ,(bt-term->sexp (cons x names) body)))
    (`[tpi _ ,_ ,a ,b] `(→ ,(bt-term->sexp names a) ,(bt-term->sexp (cons '_ names) b)))
    (`[tpi ,x i ,a ,b] `(∀ ((,x ,(bt-term->sexp names a))) ,(bt-term->sexp (cons x names) b)))
    (`[tpi ,x ,_ ,a ,b] `(Π ((,x ,(bt-term->sexp names a))) ,(bt-term->sexp (cons x names) b)))
    ((pred bt-tapp-p)                    ; only the explicit arguments are shown
     (pcase-let* ((`(,head . ,args) (bt-explicit-spine tm))
                  (fields (bt-record-fields head (length args))))
       (cond ((null args) (bt-term->sexp names head))
             (fields (cons (bt-term->sexp names head)
                           (cl-mapcan (lambda (f x) (list (bt-keyword (symbol-name f)) (bt-term->sexp names x)))
                                      fields args)))
             (t (mapcar (lambda (x) (bt-term->sexp names x)) (cons head args))))))))

(defun bt-record-fields (head n)
  "A record's constructor applied to all its explicit arguments prints by name: their names, or nil."
  (pcase head
    (`[tglob ,k]
     (and (bt-constructor-p k)
          (let ((cs (bt-global-info (bt-lookup (bt-global-info (bt-lookup k)))))
                (fs (bt-explicit-names (bt-global-type (bt-lookup k)))))
            (and (listp cs) (= (length cs) 1) (= (length fs) n) fs (not (memq '_ fs)) fs))))))

(defun bt-explicit-spine (tm)
  "→ (head . explicit arguments)."
  (let ((args nil))
    (while (bt-tapp-p tm)
      (when (eq (bt-tapp-vis tm) 'e) (push (bt-tapp-arg tm) args))
      (setq tm (bt-tapp-fn tm)))
    (cons tm args)))

(provide 'bottega-print)

;; Local Variables:
;; byte-compile-warnings: (not docstrings)
;; read-symbol-shorthands: (("bt-" . "bottega--"))
;; End:
;;; bottega-print.el ends here
