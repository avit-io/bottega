;;; bottega-surface.el --- the surface: Scheme with types  -*- lexical-binding: t -*-

;; Copyright (C) 2026 Alvise Vitturi
;; SPDX-License-Identifier: LGPL-3.0-or-later

;;; Commentary:
;; The surface: syntax comes in, surface nodes go out, positions kept on every node. The
;; patterns of each form are tried in order, by their shape.

;;; Code:

(require 'bottega-state)

(defun bt-syntax-loc (s) (bt-stx-loc s))
(defun bt-rebuild (like datum) (bt-datum->syntax like datum))

(defconst bt-declaration-keywords '(claim define data record extern builtin coercion extend))

;;; --- shapes ---

(defun bt-parts (s) "The parts of S, if it is a list; else :none." (bt-syntax-list s))
(defun bt-head-is (parts &rest syms)
  (and (listp parts) parts (memq (bt-stx-e (car parts)) syms) (bt-id-p (car parts))))
(defun bt-ids-p (s) (let ((p (bt-parts s))) (and (listp p) (cl-every #'bt-id-p p))))
(defun bt-binding-list-p (s)
  "((x:id A) ...)"
  (let ((p (bt-parts s)))
    (and (listp p) (cl-every (lambda (b) (let ((q (bt-parts b))) (and (listp q) (= (length q) 2) (bt-id-p (car q))))) p))))
(defun bt-natural-stx-p (s) (natnump (bt-stx-e s)))

;;; --- expressions ---

(defun bt-parse-expr (stx)
  (let* ((loc (bt-syntax-loc stx)) (e (bt-stx-e stx)) (parts (bt-parts stx)) (n (and (listp parts) (length parts))))
    (cond
     ((eq e 'TODO) (bt-s-hole loc))
     ((eq e 'auto) (bt-s-auto loc))
     ((eq e 'Type) (bt-s-type loc nil))
     ((bt-id-p stx) (bt-s-name loc e))
     ((stringp e) (bt-s-lit loc e))
     ((natnump e) (bt-s-lit loc e))
     ((and (bt-head-is parts 'Type) (= n 2) (bt-natural-stx-p (cadr parts))) (bt-s-type loc (bt-stx-e (cadr parts))))
     ((and (bt-head-is parts 'Π) (= n 3) (bt-binding-list-p (cadr parts)))
      (bt-s-arrow loc (bt-binders 'e (cadr parts)) (bt-parse-expr (caddr parts))))
     ((and (bt-head-is parts '∀) (= n 3) (bt-binding-list-p (cadr parts)))
      (bt-s-arrow loc (bt-binders 'i (cadr parts)) (bt-parse-expr (caddr parts))))
     ((and (bt-head-is parts '→) (>= n 3))
      (bt-s-arrow loc (mapcar (lambda (a) (bt-binder '_ 'e (bt-parse-expr a))) (butlast (cdr parts)))
                  (bt-parse-expr (car (last parts)))))
     ((and (bt-head-is parts 'λ 'lambda) (= n 3) (bt-ids-p (cadr parts)))
      (bt-s-lam loc (bt-syntax->datum (cadr parts)) (bt-parse-expr (caddr parts))))
     ((and (bt-head-is parts 'let 'let*) (= n 3) (bt-binding-list-p (cadr parts)))
      (bt-s-let loc (mapcar (lambda (b) (let ((q (bt-parts b))) (cons (bt-stx-e (car q)) (bt-parse-expr (cadr q)))))
                            (bt-parts (cadr parts)))
                (bt-parse-expr (caddr parts))))
     ((and (bt-head-is parts 'the) (= n 3)) (bt-s-the loc (bt-parse-expr (cadr parts)) (bt-parse-expr (caddr parts))))
     ((bt-head-is parts 'list) (bt-s-list loc (mapcar #'bt-parse-expr (cdr parts))))
     ((and (bt-head-is parts 'pipe) (>= n 2)) (bt-parse-pipe (bt-parse-expr (cadr parts)) (cddr parts)))
     ((and (bt-head-is parts 'match) (>= n 3))
      (bt-s-match loc (list (bt-parse-expr (cadr parts))) (bt-parse-clauses (cddr parts) 1)))
     ((and (bt-head-is parts 'match*) (>= n 3) (consp (bt-parts (cadr parts))))
      (let ((xs (bt-parts (cadr parts))))
        (bt-s-match loc (mapcar #'bt-parse-expr xs) (bt-parse-clauses (cddr parts) (length xs)))))
     ((and (bt-head-is parts 'cond) (>= n 2)) (bt-parse-cond (cdr parts)))
     ((and (bt-head-is parts 'string-append) (= n 1)) (bt-s-lit loc ""))
     ((bt-head-is parts 'string-append)
      (let ((acc nil))
        (dolist (x (reverse (mapcar #'bt-parse-expr (cdr parts))) acc)
          (setq acc (if acc (bt-s-app loc (bt-s-name loc (bt-builtin-name 'concat "string-append")) (list x acc)) x)))))
     ((and (consp parts) (bt-id-p (car parts)) (memq (bt-stx-e (car parts)) bt-declaration-keywords))
      (bt-at loc (bt-oops "~a: it is a declaration, not an expression" (bt-stx-e (car parts)))))
     ((and (consp parts) (>= n 2)) (bt-s-app loc (bt-parse-expr (car parts)) (bt-parse-args (cdr parts))))
     ((consp parts) (bt-s-app loc (bt-parse-expr (car parts)) nil))
     (t (bt-at loc (bt-oops "invalid expression: ~s" (bt-syntax->datum stx)))))))

(defun bt-binders (vis s)
  (mapcar (lambda (b) (let ((q (bt-parts b))) (bt-binder (bt-stx-e (car q)) vis (bt-parse-expr (cadr q)))))
          (bt-parts s)))

(defun bt-parse-args (stxs)
  "Arguments: expressions, or #:name and an expression."
  (cond ((null stxs) nil)
        ((bt-keyword-p (bt-stx-e (car stxs)))
         (let ((loc (bt-syntax-loc (car stxs))))
           (when (null (cdr stxs)) (bt-at loc (bt-oops "~a: the argument is missing" (bt-stx-e (car stxs)))))
           (cons (bt-s-named loc (bt-intern (bt-keyword-name (bt-stx-e (car stxs)))) (bt-parse-expr (cadr stxs)))
                 (bt-parse-args (cddr stxs)))))
        (t (cons (bt-parse-expr (car stxs)) (bt-parse-args (cdr stxs))))))

(defun bt-parse-pipe (first steps)
  "(pipe x (f a) g) is (g (f x a))."
  (let ((acc first))
    (dolist (s steps acc)
      (let ((p (bt-parts s)))
        (setq acc (if (consp p)
                      (bt-s-app (bt-syntax-loc s) (bt-parse-expr (car p)) (cons acc (mapcar #'bt-parse-expr (cdr p))))
                    (bt-s-app (bt-syntax-loc s) (bt-parse-expr s) (list acc))))))))

(defun bt-parse-cond (clauses)
  "(cond (c e) … (else e)) is a chain of if, the prelude's."
  (let* ((c (car clauses)) (p (bt-parts c)) (loc (bt-syntax-loc c)))
    (cond ((and (listp p) (= (length p) 2) (bt-id-p (car p)) (eq (bt-stx-e (car p)) 'else))
           (if (null (cdr clauses)) (bt-parse-expr (cadr p)) (bt-at loc (bt-oops "cond: else goes last"))))
          ((and (listp p) (= (length p) 2))
           (if (null (cdr clauses))
               (bt-at loc (bt-oops "cond: else is missing"))
             (bt-s-app loc (bt-s-name nil (bt-builtin-name 'if "cond"))
                       (list (bt-parse-expr (car p)) (bt-parse-expr (cadr p)) (bt-parse-cond (cdr clauses))))))
          (t (bt-at loc (bt-oops "cond: malformed clause ~s" (bt-syntax->datum c)))))))

;;; --- clauses and patterns ---

(defun bt-split-clause (cl n)
  "→ (patterns . body-syntax-or-nil)"
  (let ((parts (bt-parts cl)))
    (unless (and (listp parts) (<= 1 (length parts) 2))
      (bt-at (bt-syntax-loc cl) (bt-oops "match: malformed clause ~s" (bt-syntax->datum cl))))
    (let ((pats (if (= n 1) (list (bt-syntax->datum (car parts))) (bt-syntax->datum (car parts)))))
      (unless (and (listp pats) (= (length pats) n))
        (bt-at (bt-syntax-loc cl) (bt-oops "match*: ~a patterns expected in ~s" n (bt-syntax->datum cl))))
      (cons pats (cadr parts)))))

(defun bt-parse-clauses (cls n)
  (mapcar (lambda (cl)
            (let ((pb (bt-split-clause cl n)))
              (bt-clause (bt-syntax-loc cl) (car pb) (and (cdr pb) (bt-parse-expr (cdr pb))))))
          cls))

(defun bt-pattern-var-p (x pats)
  (cl-some (lambda (p)
             (cond ((bt-as-pattern-p p) (bt-pattern-var-p x (list (caddr p))))
                   ((consp p) (bt-pattern-var-p x (cdr p)))
                   (t (eq p x))))
           pats))

(defun bt-subst-patterns (pats xs qs)
  "Substitutes XS by QS in PATS, all together; the argument keeps its name in the case."
  (let ((rebound (flatten-tree qs)))
    (named-let loop ((pats pats))
      (mapcar (lambda (p)
                (let ((i (and p (symbolp p) (cl-position p xs))))
                  (cond (i (let ((q (nth i qs)))
                             (if (or (null q) (memq p rebound)) q (list bt-as-tag p q))))
                        ((bt-as-pattern-p p) (list bt-as-tag (cadr p) (car (loop (list (caddr p))))))
                        ((consp p) (cons (car p) (loop (cdr p))))
                        (t p))))
              pats))))

(defun bt-define-clauses (pats body)
  "(match x clause …) at the head of a define's body, on its arguments: one clause per case."
  (let* ((parts (bt-parts body)) (n (and (listp parts) (length parts))))
    (cl-flet ((expand (xs cls)
                (apply #'append
                       (mapcar (lambda (cl)
                                 (let* ((pb (bt-split-clause cl (length xs)))
                                        (new (bt-subst-patterns pats xs (car pb))))
                                   (if (cdr pb)
                                       (bt-define-clauses new (cdr pb))
                                     (list (bt-clause (bt-syntax-loc cl) new nil)))))
                               cls)))
              (on-args (xs) (cl-every (lambda (x) (bt-pattern-var-p x pats)) xs)))
      (cond
       ((and (bt-head-is parts 'match) (>= n 3) (bt-id-p (cadr parts)) (on-args (list (bt-stx-e (cadr parts)))))
        (expand (list (bt-stx-e (cadr parts))) (cddr parts)))
       ((and (bt-head-is parts 'match*) (>= n 3) (consp (bt-parts (cadr parts))) (bt-ids-p (cadr parts))
             (on-args (bt-syntax->datum (cadr parts))))
        (expand (bt-syntax->datum (cadr parts)) (cddr parts)))
       (t (list (bt-clause (bt-syntax-loc body) pats (bt-parse-expr body))))))))

;;; --- declarations ---

(defun bt-parse-program (stxs)
  "→ the declarations, in order. A claim waits for its define."
  (let* ((claims (make-hash-table :test 'eq))
         (decls (apply #'append (mapcar (lambda (s) (bt-parse-declaration s claims)) stxs))))
    (maphash (lambda (name c) (bt-at (car c) (bt-oops "~a: claim without define" name))) claims)
    decls))

(defun bt-constructor-specs-p (specs)
  "(k:id : kt) ..."
  (cl-every (lambda (s) (let ((q (bt-parts s)))
                          (and (listp q) (= (length q) 3) (bt-id-p (car q)) (eq (bt-stx-e (cadr q)) ':))))
            specs))

(defun bt-parse-declaration (stx claims)
  (let* ((loc (bt-syntax-loc stx)) (parts (bt-parts stx)) (n (and (listp parts) (length parts)))
         (p1 (and (consp parts) (cadr parts))))
    (cond
     ((and (bt-head-is parts 'claim) (= n 3) (bt-id-p p1))
      (let ((name (bt-stx-e p1)))
        (when (gethash name claims) (bt-at loc (bt-oops "~a: already claimed, the define is missing" name)))
        (puthash name (cons loc (bt-parse-expr (caddr parts))) claims)
        nil))
     ((and (bt-head-is parts 'define) (memql n '(3 4)) (consp (bt-parts p1)) (bt-ids-p p1)
           (or (= n 3) (stringp (bt-stx-e (caddr parts)))))
      (let ((names (bt-syntax->datum p1)))
        (list (bt-make-define loc claims (car names) (and (= n 4) (caddr parts))
                              (bt-define-clauses (cdr names) (car (last parts)))))))
     ((and (bt-head-is parts 'define) (memql n '(3 4)) (bt-id-p p1) (or (= n 3) (stringp (bt-stx-e (caddr parts)))))
      (let ((body (car (last parts))))
        (list (bt-make-define loc claims (bt-stx-e p1) (and (= n 4) (caddr parts))
                              (list (bt-clause (bt-syntax-loc body) nil (bt-parse-expr body)))))))
     ((and (bt-head-is parts 'data) (>= n 5) (bt-id-p p1) (eq (bt-stx-e (nth 2 parts)) ':)
           (eq (bt-stx-e (nth 4 parts)) (bt-keyword "open")) (bt-constructor-specs-p (nthcdr 5 parts)))
      (append (bt-data-declarations loc p1 (nth 3 parts) (nthcdr 5 parts))
              (list (bt-d-open loc (bt-stx-e p1)))))
     ((and (bt-head-is parts 'extend) (>= n 2) (bt-id-p p1) (bt-constructor-specs-p (cddr parts)))
      (list (bt-d-extend loc (bt-stx-e p1)
                         (mapcar (lambda (s) (let ((q (bt-parts s))) (cons (bt-stx-e (car q)) (bt-parse-expr (caddr q)))))
                                 (cddr parts)))))
     ((and (bt-head-is parts 'data) (>= n 4) (bt-id-p p1) (eq (bt-stx-e (nth 2 parts)) ':)
           (bt-constructor-specs-p (nthcdr 4 parts)))
      (bt-data-declarations loc p1 (nth 3 parts) (nthcdr 4 parts)))
     ((and (bt-head-is parts 'data) (>= n 2) (bt-id-p p1))
      (cons (bt-d-data loc (bt-stx-e p1) (bt-s-type nil nil)
                       (mapcar (lambda (k) (bt-short-constructor p1 k)) (cddr parts)))
            (apply #'append (mapcar (lambda (d) (bt-parse-declaration d claims)) (bt-name-declarations stx)))))
     ((and (bt-head-is parts 'record) (>= n 2))
      (apply #'append (mapcar (lambda (d) (bt-parse-declaration d claims)) (bt-record->declarations stx))))
     ((and (bt-head-is parts 'extern) (= n 5) (bt-id-p p1) (eq (bt-stx-e (nth 2 parts)) ':))
      (list (bt-d-extern loc (bt-stx-e p1) (bt-parse-expr (nth 3 parts)) (bt-syntax->datum (nth 4 parts)))))
     ((and (bt-head-is parts 'builtin) (= n 3) (bt-id-p p1) (bt-id-p (caddr parts)))
      (list (bt-d-builtin loc (bt-stx-e p1) (bt-stx-e (caddr parts)))))
     ((and (bt-head-is parts 'coercion) (= n 2) (bt-id-p p1))
      (list (bt-d-coercion loc (bt-stx-e p1))))
     (t (bt-at loc (bt-oops "unknown declaration: ~s" (bt-syntax->datum stx)))))))

(defun bt-data-declarations (loc name type specs)
  "(data D : T (k : kt) …). A signature that ends in Prop is the same with Type, and D a proposition."
  (pcase-let ((`(,sig . ,prop) (bt-prop-signature type)))
    (cons (bt-d-data loc (bt-stx-e name) (bt-parse-expr sig)
                     (mapcar (lambda (s) (let ((q (bt-parts s))) (cons (bt-stx-e (car q)) (bt-parse-expr (caddr q))))) specs))
          (if prop (list (bt-d-prop loc (bt-stx-e name))) nil))))

(defun bt-prop-signature (stx)
  "→ (signature . whether it ended in Prop)"
  (let ((p (bt-parts stx)))
    (cond ((eq (bt-stx-e stx) 'Prop) (cons (bt-datum->syntax stx 'Type) t))
          ((and (consp p) (cdr p) (bt-id-p (car p)) (memq (bt-stx-e (car p)) '(→ Π ∀)))
           (pcase-let ((`(,r . ,prop) (bt-prop-signature (car (last p)))))
             (cons (bt-datum->syntax stx (append (butlast p) (list r))) prop)))
          (t (cons stx nil)))))

(defun bt-make-define (loc claims name doc clauses)
  (let ((c (or (gethash name claims)
               (bt-at loc
                 (condition-case err
                     (bt-oops "~a: the claim is missing, (claim ~a type)" name name)
                   (bottega-error
                    (signal 'bottega-no-claim
                            (list (bt-error-message err) (bt-error-where err) name
                                  (and (= (length clauses) 1) (null (bt-clause-patterns (car clauses)))
                                       (bt-clause-body (car clauses)))))))))))
    (remhash name claims)
    (bt-d-define (car c) name (cdr c) clauses (and doc (bt-stx-e doc)))))

(defun bt-short-constructor (d ctor)
  "In the short form (k A B) is a constructor of type (→ A B D), and k or (k) of type D."
  (let ((p (bt-parts ctor)))
    (cond ((bt-id-p ctor) (cons (bt-stx-e ctor) (bt-parse-expr d)))
          ((and (consp p) (null (cdr p)) (bt-id-p (car p))) (cons (bt-stx-e (car p)) (bt-parse-expr d)))
          ((and (consp p) (bt-id-p (car p)))
           (cons (bt-stx-e (car p)) (bt-parse-expr (bt-rebuild ctor `(→ ,@(cdr p) ,d)))))
          (t (bt-at (bt-syntax-loc ctor) (bt-oops "malformed constructor: ~s" (bt-syntax->datum ctor)))))))

(defun bt-name-declarations (stx)
  "A data of constructors without arguments also has D.name : (→ D String)."
  (let* ((parts (bt-parts stx)) (ks (cddr parts)))
    (if (and ks (bt-builtin 'string)
             (cl-every (lambda (k) (or (bt-id-p k) (let ((q (bt-parts k))) (and (consp q) (null (cdr q)) (bt-id-p (car q))))))
                       ks))
        (let* ((d (bt-stx-e (cadr parts)))
               (name (bt-intern (format "%s.name" (symbol-name d))))
               (names (mapcar (lambda (k) (bt-syntax->datum (if (bt-id-p k) k (car (bt-parts k))))) ks)))
          (list (bt-rebuild stx `(claim ,name (→ ,d ,(bt-builtin 'string))))
                (bt-rebuild stx `(define (,name %x) (match %x ,@(mapcar (lambda (k) (list k (symbol-name k))) names))))))
      nil)))

(defun bt-record->declarations (stx)
  (let ((p (bt-parts stx)))
    (cond ((and (>= (length p) 3) (eq (bt-stx-e (nth 2 p)) ':) (>= (length p) 4) (bt-fields-p (nthcdr 4 p)))
           (bt-record->declarations* stx (nth 1 p) (nth 3 p) (nthcdr 4 p)))
          ((bt-fields-p (nthcdr 2 p))
           (bt-record->declarations* stx (nth 1 p) (bt-datum->syntax stx 'Type) (nthcdr 2 p)))
          (t (bt-at (bt-syntax-loc stx) (bt-oops "record: bad syntax"))))))

(defun bt-fields-p (fs)
  (cl-every (lambda (f) (let ((q (bt-parts f))) (and (listp q) (= (length q) 2) (bt-id-p (car q))))) fs))

(defun bt-record->declarations* (stx head U fs)
  (let* ((hp (bt-parts head))
         (name (if (bt-id-p head) (bt-stx-e head) (bt-stx-e (car hp))))
         (params (if (bt-id-p head)
                     nil
                   (mapcar (lambda (p) (if (bt-id-p p)
                                           (list (bt-stx-e p) 'Type)
                                         (let ((q (bt-parts p))) (list (bt-stx-e (car q)) (cadr q)))))
                           (cdr hp))))
         (fields (mapcar (lambda (f) (let ((q (bt-parts f))) (list (bt-stx-e (car q)) (cadr q)))) fs))
         (self (if (null params) name (cons name (mapcar #'car params))))
         (s (symbol-name name))
         (k (bt-intern (concat (downcase (substring s 0 1)) (substring s 1))))
         (data-type (if (null params) (bt-syntax->datum U) `(Π ,params ,(bt-syntax->datum U)))))
    (cl-flet* ((proj (f) (bt-intern (format "%s.%s" name f)))
               (forall (body) (if (null params) body `(∀ ,params ,body)))
               (pi (bs body) (if (null bs) body `(Π ,bs ,body))))
      (cons (bt-rebuild stx `(data ,name : ,data-type (,k : ,(forall (pi fields self)))))
            (apply #'append
                   (cl-loop for field in fields
                            for i from 0
                            collect
                            (let* ((earlier (mapcar #'car (cl-subseq fields 0 i)))
                                   (type (bt-replace-fields (cadr field) earlier #'proj))
                                   (pattern `(,k ,@(cl-loop for j below (length fields) collect (if (= i j) '%v '_)))))
                              (list (bt-rebuild stx `(claim ,(proj (car field)) ,(forall `(Π ((%r ,self)) ,type))))
                                    (bt-rebuild stx `(define (,(proj (car field)) %r) (match %r (,pattern %v))))))))))))

(defun bt-replace-fields (tm earlier proj)
  "An earlier field f in TM → (R.f %r)."
  (let ((p (bt-parts tm)))
    (cond ((and (bt-id-p tm) (memq (bt-stx-e tm) earlier)) (bt-rebuild tm `(,(funcall proj (bt-stx-e tm)) %r)))
          ((listp p) (bt-rebuild tm (mapcar (lambda (q) (bt-replace-fields q earlier proj)) p)))
          (t tm))))

(provide 'bottega-surface)

;; Local Variables:
;; byte-compile-warnings: (not docstrings)
;; read-symbol-shorthands: (("bt-" . "bottega--"))
;; End:
;;; bottega-surface.el ends here
