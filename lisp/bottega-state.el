;;; bottega-state.el --- the checker's state  -*- lexical-binding: t -*-

;; Copyright (C) 2026 Alvise Vitturi
;; SPDX-License-Identifier: LGPL-3.0-or-later

;;; Commentary:
;; The checker's state: errors with positions, globals, builtins and metavariables, in special
;; variables bound with let.
;;
;; One change: a global's info is never mutated in place, a new global replaces it in the table.
;; The tables of a checked module can then be shared by copying them (bottega-check.el, worlds).

;;; Code:

(require 'bottega-term)

;;; --- errors ---

;; data: (message where), where a srcloc or nil. A unify failure is not an error:
;; where it is a struct that is raised, a handler for errors does not catch it.
(define-error 'bottega-error "bottega")
(define-error 'bottega-no-claim "bottega" 'bottega-error)   ; data: (message where name body)
(put 'bottega-unify-failure 'error-conditions '(bottega-unify-failure))
(put 'bottega-unify-failure 'error-message "bottega: unification failed")
(put 'bottega-todo-pending 'error-conditions '(bottega-todo-pending))
(put 'bottega-todo-pending 'error-message "bottega: a TODO")
(put 'bottega-goal-found 'error-conditions '(bottega-goal-found))
(put 'bottega-goal-found 'error-message "bottega: a goal")

(defun bt-error-message (err) (cadr err))
(defun bt-error-where (err) (nth 2 err))

(defvar bt-here nil "The position of the form being elaborated, or nil.")

(defmacro bt-at (loc &rest body)
  "BODY with LOC as the current position, if it has one."
  (declare (indent 1))
  `(let ((bottega--here (or ,loc bottega--here))) ,@body))

(defun bt-oops (fmt &rest args)
  (let* ((msg (apply #'bt-format fmt args))
         (where (and bt-here (bt-srcloc-string bt-here))))
    (signal 'bottega-error (list (if where (concat where ": " msg) msg) bt-here))))

;;; --- what has been computed ---

(defvar bt-generation 0)
(defsubst bt-changed () (setq bt-generation (1+ bt-generation)))

;;; --- globals ---
;; kind  data    info: the names of its constructors
;;       con     info: the name of its data
;;       def     info: (arity . run-time clauses), nil while the define is being checked
;;       extern  info: (spec . explicit argument names)
;;
;; A global whose type has level variables has a scheme, and each use of it has levels of its own.
;; The kernel finds them and does not need them afterwards: bt-uses keeps them for who says the
;; global again elsewhere (bottega-sigillo-level.el).  It gives (store . uses), one for all that a
;; form declares; a use is (term . renaming), where term is the very tglob that the kernel saw.

(bt-defnode global kind type info)

(defvar bt-globals (make-hash-table :test 'eq))
(defvar bt-schemes (make-hash-table :test 'eq))
(defvar bt-uses (make-hash-table :test 'eq))
(defvar bt-used nil)
(defvar bt-declared nil)
(defvar bt-open (make-hash-table :test 'eq))
(defvar bt-props (make-hash-table :test 'eq))
(defvar bt-scope (make-hash-table :test 'eq))
(defvar bt-own (make-hash-table :test 'eq))
(defvar bt-origin "<string>")
(defvar bt-names (make-hash-table :test 'eq))
(defvar bt-sealed (make-hash-table :test 'eq))
(defvar bt-builtins (make-hash-table :test 'eq))
(defvar bt-builtin-of (make-hash-table :test 'eq))
(defvar bt-coercions (bt-box nil))
(defvar bt-privileged nil)
(defvar bt-metas (make-hash-table :test 'eql))
(defvar bt-signatures (make-hash-table :test 'eq))
(defvar bt-counter (bt-box 0))

(defsubst bt-lookup (name) (and name (symbolp name) (gethash name bt-globals)))

(defun bt-set-info (name info)
  "NAME's info is now INFO: a new global in its place."
  (bt-changed)
  (let ((g (gethash name bt-globals)))
    (puthash name (bt-global (bt-global-kind g) (bt-global-type g) info) bt-globals)))

(defun bt-define-global (name g)
  "NAME is G from now on. It was nothing: what was checked with another G would not hold any more."
  (when (gethash name bt-globals) (bt-oops "~a is already defined in the core" name))
  (bt-changed)
  (puthash name g bt-globals)
  (when bt-declared (bt-set-box bt-declared (cons name (bt-unbox bt-declared)))))

(defun bt-global-kind-p (name kind) (let ((g (bt-lookup name))) (and g (eq (bt-global-kind g) kind))))
(defun bt-constructor-p (name) (bt-global-kind-p name 'con))

(defun bt-open-data-p (name) (gethash name bt-open))
(defun bt-mark-open (name) (puthash name t bt-open))
(defun bt-prop-data-p (name) (gethash name bt-props))
(defun bt-mark-prop (name) (puthash name t bt-props))

;;; --- builtins ---

(defconst bt-builtin-keys
  (let ((h (make-hash-table :test 'eq)))
    (dolist (p `((nat . data) (zero . con) (suc . con)
                 (bool . data) (true . con) (false . con)
                 (unit . data) (tt . con) (empty . data) (eq . data) (refl . con) (sigma . data)
                 (list . data) (,bt-nil . con) (cons . con) (nothing . con) (just . con)
                 (string . extern)
                 (if . def) (concat . extern)
                 (plus . def) (monus . def) (times . def) (leq\? . def) (lt\? . def) (nat-eq\? . def)))
      (puthash (car p) (cdr p) h))
    h))

(defun bt-builtin-key-kind (key) (and key (gethash key bt-builtin-keys)))
(defsubst bt-builtin (key) (gethash key bt-builtins))
(defsubst bt-builtin-is (name key) (and name (eq name (gethash key bt-builtins))))
(defsubst bt-builtin-key (name) (gethash name bt-builtin-of))
(defun bt-bind-builtin (key name)
  (bt-changed)
  (puthash key name bt-builtins)
  (puthash name key bt-builtin-of))

;;; --- names: every module has its own ---

(defun bt-display-name (n) (car (gethash n bt-names (list n))))
(defun bt-origin-of (n) (cdr (gethash n bt-names (cons n "?"))))

(defun bt-resolve (x)
  (let ((n (bt-scope-ref x)))
    (if (consp n)
        (bt-oops "~a is ambiguous: ~a" x (string-join (sort (mapcar #'bt-origin-of n) #'string<) ", "))
      n)))

;; What the core writes for a global when it makes up syntax: a name no module can write.
(defvar bt-written (make-hash-table :test 'eq :weakness 'key))
(defun bt-name-of (n)
  (let ((s (make-symbol (symbol-name (bt-display-name n)))))
    (puthash s n bt-written)
    s))
(defun bt-builtin-name (key what)
  (bt-name-of (or (bt-builtin key) (bt-oops "~a: the library that defines it is not required" what))))

(defun bt-scope-ref (x)
  (or (gethash x bt-written)
      (let ((n (gethash x bt-scope :none)))
        (if (eq n :none) (and (bt-core-name-p x) x) n))))
(defun bt-core-name-p (x) (and (symbolp x) x (string-prefix-p "%" (symbol-name x))))

(defun bt-seal (scope)
  (maphash (lambda (_ n) (when (and n (symbolp n)) (puthash n t bt-sealed))) scope))
(defun bt-sealed-p (n)
  (and n (symbolp n) (or (gethash n bt-sealed) (bt-builtin-key-kind (bt-builtin-key n)))))

(defun bt-declare (x)
  (when (gethash x bt-own) (bt-oops "~a is already defined" x))
  (when (bt-sealed-p (gethash x bt-scope)) (bt-oops "~a is a name of the core: it cannot be redefined" x))
  (let ((n (if (bt-lookup x) (bt-intern (format "%%%s~%s" (symbol-name x) (bt-fresh-number))) x)))
    (puthash x t bt-own)
    (puthash x n bt-scope)
    (puthash n (cons x bt-origin) bt-names)
    n))

(defun bt-import-scope (s)
  (maphash (lambda (x n)
             (let ((old (gethash x bt-scope)))
               (puthash x (if (or (not old) (equal old n))
                              n
                            (delete-dups (append (if (consp old) old (list old)) (if (consp n) n (list n)))))
                        bt-scope)))
           s))

(defun bt-coercion-list () (bt-unbox bt-coercions))
(defun bt-add-coercion (f) (bt-set-box bt-coercions (cons f (bt-coercion-list))))

;;; --- metavariables ---

(bt-defnode hole solution name type)

(defun bt-new-meta (name type)
  (let ((id (1+ (hash-table-count bt-metas))))
    (puthash id (bt-hole nil name type) bt-metas)
    id))
(defsubst bt-meta-solution (id) (bt-hole-solution (gethash id bt-metas)))
(defsubst bt-meta-name (id) (bt-hole-name (gethash id bt-metas)))
(defsubst bt-meta-type (id) (bt-hole-type (gethash id bt-metas)))
(defun bt-solve-meta (id v)
  (bt-changed)
  (bt-set-hole-solution (gethash id bt-metas) v))
(defun bt-metas-snapshot ()
  (let (s) (maphash (lambda (_ h) (push (cons h (bt-hole-solution h)) s)) bt-metas) s))
(defun bt-metas-restore (s)
  (bt-changed)
  (dolist (p s) (bt-set-hole-solution (car p) (cdr p))))

;;; --- signatures as written, fresh numbers ---

(defun bt-record-signature (name tm) (puthash name tm bt-signatures))
(defun bt-signature-of (name) (gethash name bt-signatures))

(defun bt-fresh-number ()
  (bt-set-box bt-counter (1+ (bt-unbox bt-counter))))

(defmacro bt-with-fresh-state (&rest body)
  `(progn
     (bottega--changed)
     (let ((bottega--globals (make-hash-table :test 'eq))
           (bottega--open (make-hash-table :test 'eq))
           (bottega--props (make-hash-table :test 'eq))
           (bottega--builtins (make-hash-table :test 'eq))
           (bottega--builtin-of (make-hash-table :test 'eq))
           (bottega--coercions (bottega--box nil))
           (bottega--metas (make-hash-table :test 'eql))
           (bottega--signatures (make-hash-table :test 'eq))
           (bottega--schemes (make-hash-table :test 'eq))
           (bottega--uses (make-hash-table :test 'eq))
           (bottega--counter (bottega--box 0))
           (bottega--scope (make-hash-table :test 'eq))
           (bottega--own (make-hash-table :test 'eq))
           (bottega--sealed (make-hash-table :test 'eq))
           (bottega--names (make-hash-table :test 'eq)))
       ,@body)))

(provide 'bottega-state)

;; Local Variables:
;; byte-compile-warnings: (not docstrings)
;; read-symbol-shorthands: (("bt-" . "bottega--"))
;; End:
;;; bottega-state.el ends here
