;;; bottega-define.el --- declarations: data, define, extern, builtin  -*- lexical-binding: t -*-

;; Copyright (C) 2026 Alvise Vitturi
;; SPDX-License-Identifier: LGPL-3.0-or-later

;;; Commentary:
;; Declarations. A define is checked in three steps: its clauses (patterns, then the body,
;; rechecked by the kernel), their coverage, and termination. Data are checked for universe
;; levels and strict positivity.

;;; Code:

(require 'bottega-elab)

(defun bt-check-declaration (d)
  (let ((declared (bt-box nil)))
    (let ((bt-levels (bt-new-level-store)) (bt-declared declared) (bt-used (bt-box nil)))
      (pcase d
        ((pred bt-d-data-p) (bt-at (bt-node-loc d) (bt-check-data d)))
        ((pred bt-d-define-p) (bt-check-define d))
        ((pred bt-d-extern-p) (bt-at (bt-node-loc d) (bt-check-extern d)))
        (`[d-builtin ,loc ,key ,name] (bt-at loc (bt-check-builtin key name)))
        (`[d-coercion ,loc ,name] (bt-at loc (bt-check-coercion name)))
        (`[d-open ,loc ,name] (bt-at loc (bt-mark-open (bt-resolve name))))
        (`[d-prop ,loc ,name] (bt-at loc (bt-mark-prop (bt-resolve name))))
        ((pred bt-d-extend-p) (bt-at (bt-node-loc d) (bt-check-extend d))))
      (let ((uses (cons (bt-levels-snapshot) (bt-unbox bt-used))))
        (dolist (n (bt-unbox declared))
          (bt-generalize n)
          (puthash n uses bt-uses))))))

(defun bt-generalize (n)
  (let* ((tm (bt-reify 0 (bt-global-type (bt-lookup n)))) (vs (bt-term-levels tm)))
    (when vs (puthash n (list vs (bt-project vs) tm) bt-schemes))))

(defun bt-show-level (l)
  (if (bt-lvar-p l)
      (format "a variable%s" (if (zerop (bt-lvar-k l)) "" (format " + %s" (bt-lvar-k l))))
    l))

(defconst bt-reserved-words '(→ Type Prop _ TODO pipe auto let λ the))

(defun bt-fresh-name (n)
  (when (memq n bt-reserved-words) (bt-oops "~a is a reserved word" n))
  (when (bt-core-reserved-p n) (bt-oops "~a is reserved to the core" n))
  (bt-declare n))

;;; ============================================================================================
;;; data
;;; ============================================================================================

(bt-defnode field vis level type whole)   ; whole: the type with every define unfolded
(bt-defnode telescope fields indices)

(defun bt-check-data (d)
  (let* ((name (bt-fresh-name (bt-d-data-name d)))
         (written (bt-elaborate-signature (bt-d-data-type d)))
         (v (bt-fresh-level))
         (tm (if (eql (bt-data-level (bt-evaluate nil written)) 0) (bt-result-level written v) written)))
    (bt-kernel-type-level tm)
    (let* ((dv (bt-evaluate nil tm))
           (level (bt-data-level dv)))
      (bt-define-global name (bt-global 'data (bt-evaluate nil tm) nil))
      (let* ((constructors (mapcar (lambda (k) (cons (bt-fresh-name (car k)) (cdr k))) (bt-d-data-constructors d)))
             (types (bt-while-open name (lambda () (mapcar (lambda (k) (bt-elaborate-signature (cdr k))) constructors))))
             (teles (cl-mapcar (lambda (k ct) (bt-constructor-telescope name (car k) ct)) constructors types))
             (params (bt-parameter-positions teles)))
        (unless params (bt-level= v 0))
        (cl-mapc (lambda (k ct tl)
                   (bt-same-parameters name dv params (car k) tl)
                   (bt-own-levels (car k) params ct tl)
                   (bt-check-constructor name level params (car k) tl))
                 constructors types teles)
        (cl-mapc (lambda (k ct) (bt-define-global (car k) (bt-global 'con (bt-evaluate nil ct) name))) constructors types)
        (bt-set-info name (mapcar #'car constructors))))))

(defun bt-while-open (name thunk)
  "THUNK with the data NAME open: until its constructors are there, a match cannot say it has none."
  (puthash name t bt-open)
  (prog1 (funcall thunk) (remhash name bt-open)))

(defun bt-check-extend (d)
  "(extend D (k : T) …): constructors of an open data D, from another module.
All its constructors are looked at again, as if they had been written together in the data: a new one
can make an index of what was a parameter, and D has to have room for each, at the least of its levels."
  (let* ((name* (bt-d-extend-name d))
         (name (or (bt-resolve name*) (bt-oops "extend: ~a is not a data" name*))))
    (unless (bt-global-kind-p name 'data) (bt-oops "extend: ~a is not a data" name*))
    (unless (bt-open-data-p name) (bt-oops "extend: ~a is not open; write (data ~a : … #:open …)" name* name*))
    (let* ((dv (bt-global-type (bt-lookup name)))
           (level (bt-least-level name (bt-data-level dv)))
           (known (bt-global-info (bt-lookup name)))
           (constructors (mapcar (lambda (k) (cons (bt-fresh-name (car k)) (cdr k))) (bt-d-extend-constructors d)))
           (types (mapcar (lambda (k) (bt-elaborate-signature (cdr k))) constructors))
           (teles (cl-mapcar (lambda (k ct) (bt-constructor-telescope name (car k) ct)) constructors types))
           (known-teles (mapcar (lambda (k) (bt-constructor-telescope name k (bt-reify 0 (bt-global-type (bt-lookup k))))) known))
           (params (bt-parameter-positions (append known-teles teles))))
      (cl-mapc (lambda (k ct tl)
                 (bt-same-parameters name dv params (car k) tl)
                 (bt-own-levels (car k) nil ct tl))
               constructors types teles)
      (cl-mapc (lambda (k tl) (bt-check-constructor name level params k tl))
               (append known (mapcar #'car constructors)) (append known-teles teles))
      (cl-mapc (lambda (k ct) (bt-define-global (car k) (bt-global 'con (bt-evaluate nil ct) name))) constructors types)
      (bt-set-info name (append (bt-global-info (bt-lookup name)) (mapcar #'car constructors))))))

(defun bt-result-level (tm v)
  (pcase tm
    (`[tpi ,x ,i ,a ,b] (bt-tpi x i a (bt-result-level b v)))
    (`[ttype 0] (bt-ttype v))
    (_ tm)))

(defun bt-least-level (d l)
  "The least that L, the level of the data D, is where D is used: D's scheme says from where it starts."
  (if (integerp l) l
    (let ((from (cl-find-if (lambda (c) (and (eq (car c) 'zero) (eql (cadr c) (bt-lvar-id l))))
                            (cadr (gethash d bt-schemes)))))
      (+ (bt-lvar-k l) (if from (max 0 (- (caddr from))) 0)))))

(defun bt-own-levels (k params ct tl)
  "A constructor has no levels of its own: only its parameters' are variables, the rest are 0."
  (let ((allowed (mapcan (lambda (p)
                           (bt-term-levels
                            (bt-field-type (nth (bt-vrigid-level (bt-force (car (nth p (bt-telescope-indices tl)))))
                                                (bt-telescope-fields tl)))))
                         params)))
    (dolist (id (bt-term-levels ct))
      (unless (memql id allowed)
        (unless (bt-level<= (bt-lvar id 0) 0) (bt-oops "~a: a Type that is not a parameter's must be Type 0" k))))))

(defun bt-data-level (v)
  (let ((v (bt-force v)) (l 0))
    (while (bt-vpi-p v) (setq v (bt-force (bt-pi-codomain v (bt-vvar l))) l (1+ l)))
    (if (bt-vtype-p v) (bt-vtype-level v) (bt-oops "the type of a data must end in Type"))))

(defun bt-constructor-telescope (d k tm)
  (bt-kernel-type-level tm)
  (let ((env nil) (types nil) (l 0) (fields nil))
    (while (bt-tpi-p tm)
      (let* ((a (bt-tpi-dom tm)) (va (bt-evaluate env a))
             (f (bt-field (bt-tpi-vis tm) (bt-kernel-level (bt-kernel-infer env types l a)) (bt-reify l va)
                         (bt-reify l va #'bt-force))))
        (setq env (cons (bt-vvar l) env) types (cons va types) l (1+ l) tm (bt-tpi-cod tm))
        (push f fields)))
    (pcase (bt-force (bt-evaluate env tm))
      ((and `[vglob ,n ,sp ,_] (guard (eq n d))) (bt-telescope (nreverse fields) sp))
      (_ (bt-oops "constructor ~a must return ~a" k d)))))

(defun bt-same-parameters (d dv params k tl)
  "A parameter is the data's own: the binder that holds it has the type of the data's argument."
  (let ((n (length (bt-telescope-fields tl))) (v (bt-force dv)) (ixs (bt-telescope-indices tl)) (p 0))
    (while (and (bt-vpi-p v) ixs)
      (let ((ix (car ixs)))
        (when (memql p params)
          (let* ((x (bt-vrigid-level (bt-force (car ix))))
                 (fv (bt-evaluate (cl-loop for j downfrom (1- x) to 0 collect (bt-vvar j))
                                  (bt-field-type (nth x (bt-telescope-fields tl))))))
            (condition-case nil (bt-unify n fv (bt-vpi-dom v))
              (bottega-unify-failure (bt-oops "~a: its parameter has another type than in ~a" k d)))))
        (setq v (bt-force (bt-pi-codomain v (car ix))) ixs (cdr ixs) p (1+ p))))))

(defun bt-parameter-positions (teles)
  "A parameter: an index position held in every constructor by a bare implicit variable."
  (and teles
       (cl-loop for p below (length (bt-telescope-indices (car teles)))
                when (cl-every (lambda (tl)
                                 (pcase (bt-force (car (nth p (bt-telescope-indices tl))))
                                   (`[vrigid ,x nil] (eq 'i (bt-field-vis (nth x (bt-telescope-fields tl)))))))
                               teles)
                collect p)))

(defun bt-check-constructor (d level params k tl)
  (let ((exempt (mapcar (lambda (p) (bt-vrigid-level (bt-force (car (nth p (bt-telescope-indices tl)))))) params))
        (l 0))
    (dolist (f (bt-telescope-fields tl))
      (unless (or (memql l exempt)
                  (if (integerp (bt-field-level f))
                      (<= (bt-field-level f) (if (bt-lvar-p level) 0 level))
                    (bt-level<= (bt-field-level f) level)))
        (bt-oops "~a: a field of level ~a does not fit in ~a, of level ~a" k (bt-show-level (bt-field-level f)) d (bt-show-level level)))
      (unless (bt-strictly-positive-p d (bt-field-whole f))
        (bt-oops "~a: ~a does not occur strictly positively" k d))
      (setq l (1+ l)))
    (dolist (a (bt-telescope-indices tl))
      (when (bt-reaches-p d (bt-reify (length (bt-telescope-fields tl)) (car a)))
        (bt-oops "~a: ~a in its own indices" k d)))))

;; An open data D gains constructors after other data were defined, and those may mention D in
;; their own fields: (extend Cmd (open : (→ (App M Msg R) (Cmd R)))), where App's fields hold
;; plans. Then D and they are defined together, as one mutual definition, and D must occur
;; strictly positively in their fields too: otherwise a record with a field (→ D Nat) would let
;; D take a function from itself, and a total language would loop. A closed D was defined
;; after every data it can name, and none of them can mention it: for it, mentioning is enough.

(defun bt-globals-in (tm)
  (pcase tm
    (`[tglob ,n] (list n))
    (`[tapp ,f ,u ,_] (append (bt-globals-in f) (bt-globals-in u)))
    (`[tlam ,_ ,_ ,body] (bt-globals-in body))
    (`[tpi ,_ ,_ ,a ,b] (append (bt-globals-in a) (bt-globals-in b)))
    (`[tann ,e ,ty] (append (bt-globals-in e) (bt-globals-in ty)))
    (_ nil)))

(defun bt-constructor-domains (k)
  "The types of the binders of the constructor K, every define unfolded."
  (let ((tm (bt-reify 0 (bt-global-type (bt-lookup k)) #'bt-force)) doms)
    (while (bt-tpi-p tm) (push (bt-tpi-dom tm) doms) (setq tm (bt-tpi-cod tm)))
    doms))

(defun bt-made-of (d n)
  "The terms the global N is made of, among which the data D may be.
A define, its clauses: a match written in a constructor's type is one, and its name does not say
what is in it. A data, its fields, if D is open: a closed D is defined after it."
  (let ((g (bt-lookup n)))
    (pcase (bt-global-kind g)
      ('def (mapcar (lambda (c) (bt-rt-clause-body c)) (cdr (bt-global-info g))))
      ('data (and (bt-open-data-p d) (apply #'append (mapcar #'bt-constructor-domains (bt-global-info g))))))))

(defun bt-reaches-p (d tm)
  "Whether D is in TM, or in what the globals of TM are made of."
  (named-let look ((todo (bt-globals-in tm)) (seen nil))
    (pcase todo
      ('nil nil)
      (`(,n . ,rest)
       (cond ((eq n d) t)
             ((memq n seen) (look rest seen))
             (t (look (append (apply #'append (mapcar #'bt-globals-in (bt-made-of d n))) rest) (cons n seen))))))))

(defun bt-strictly-positive-p (d tm &optional seen)
  (pcase-let ((`(,head . ,args) (bt-spine-of tm)))
    (or (not (bt-reaches-p d tm))
        (and (bt-tpi-p tm) (not (bt-reaches-p d (bt-tpi-dom tm))) (bt-strictly-positive-p d (bt-tpi-cod tm) seen))
        (and (equal head (bt-tglob d)) (not (cl-some (lambda (a) (bt-reaches-p d a)) args)))
        ;; nested in a list: (List D) is fine, List is strictly positive in its parameter
        (and (bt-builtin 'list) (equal head (bt-tglob (bt-builtin 'list))) (= (length args) 1)
             (bt-strictly-positive-p d (car args) seen))
        ;; nested in a data that reaches D: D strictly positive in each of its fields, the data
        ;; itself taken as positive while its own fields are looked at
        (and (bt-tglob-p head) (bt-global-kind-p (bt-tglob-name head) 'data)
             (not (cl-some (lambda (a) (bt-reaches-p d a)) args))
             (let ((n (bt-tglob-name head)))
               (or (memq n seen)
                   (cl-every (lambda (k) (cl-every (lambda (a) (bt-strictly-positive-p d a (cons n seen)))
                                                   (bt-constructor-domains k)))
                             (bt-global-info (bt-lookup n)))))))))

;;; ============================================================================================
;;; define
;;; ============================================================================================

(defun bt-check-define (d)
  (let* ((loc (bt-d-define-loc d)) (name* (bt-d-define-name d))
         (name (bt-at loc (bt-fresh-name name*)))
         (tm (bt-at loc (bt-elaborate-signature (bt-d-define-type d)))))
    (bt-record-signature name tm)
    (bt-naming name* (lambda () (bt-check-definition name tm (bt-d-define-clauses d))))))

(defun bt-naming (name thunk)
  "An error inside a define says which."
  (condition-case err
      (funcall thunk)
    (bottega-error
     (let* ((where (bt-error-where err))
            (prefix (if where (concat (bt-srcloc-string where) ": ") ""))
            (msg (substring (bt-error-message err) (length prefix))))
       (if (string-match-p (concat "\\`" (regexp-quote (symbol-name name)) "[: ]") msg)
           (signal (car err) (cdr err))
         (signal 'bottega-error (list (concat prefix (symbol-name name) ": " msg) where)))))))

(defun bt-check-definition (name tm clauses)
  "Also used by the elaborator, for the auxiliary defines of match and auto."
  (bt-kernel-type-level tm)
  (let ((ty (bt-evaluate nil tm)))
    (bt-define-global name (bt-global 'def ty nil))
    (let ((patterns (mapcar (lambda (cl) (bt-at (bt-clause-loc cl) (mapcar #'bt-normalize-pattern (bt-clause-patterns cl))))
                            clauses)))
      (unless (apply #'= (mapcar #'length patterns))
        (bt-oops "~a: the clauses have different numbers of patterns" name))
      (let* ((checked (let ((bt-todos (bt-box nil)) (bt-defining (cons name bt-defining)))
                        (prog1 (cl-mapcar (lambda (cl ps)
                                            (condition-case nil
                                                (bt-at (bt-clause-loc cl) (bt-check-clause name ty ps (bt-clause-body cl)))
                                              (bottega-todo-pending (cons nil nil))))
                                          clauses patterns)
                          (bt-flush-todos))))
             (runtime (delq nil (mapcar #'car checked))))
        (bt-check-apart tm runtime)
        (bt-cover name ty (mapcar #'cdr checked))
        (bt-check-termination name runtime)
        (bt-set-info name (if (null runtime) (list 0)
                                   (cons (length (bt-rt-clause-patterns (car runtime))) runtime)))))))

(setq bt-definer #'bt-check-definition)

(defvar bt-current-clause nil)

(defun bt-clause-result (ty pats body want)
  "For a match whose result is not known yet: a clause's body is checked against it, and gives it."
  (condition-case nil
      (let ((bt-current-clause (bt-fresh-clause)))
        (bt-check-patterns (bt-evaluate nil ty) (mapcar #'bt-normalize-pattern pats))
        (bt-check (bt-clause-context) body want)
        (let ((r (bt-reify 0 want)))
          (and (not (bt-has-meta-p r)) (bt-closed-p r 0))))
    ((error bottega-todo-pending bottega-unify-failure) nil)))
(setq bt-clause-result-function #'bt-clause-result)

(defun bt-closed-p (tm depth)
  (pcase tm
    (`[tvar ,i] (< i depth))
    (`[tapp ,f ,u ,_] (and (bt-closed-p f depth) (bt-closed-p u depth)))
    (`[tlam ,_ ,_ ,b] (bt-closed-p b (1+ depth)))
    (`[tpi ,_ ,_ ,a ,b] (and (bt-closed-p a depth) (bt-closed-p b (1+ depth))))
    (`[tann ,e ,ty] (and (bt-closed-p e depth) (bt-closed-p ty depth)))
    (_ t)))

(defun bt-normalize-pattern (p)
  (cond ((bt-as-pattern-p p) (list bt-as-tag (cadr p) (bt-normalize-pattern (caddr p))))
        ((null p) nil)                                  ; the absurd pattern
        ((natnump p) (if (zerop p) 'zero (list 'add1 (bt-normalize-pattern (1- p)))))
        ((symbolp p) (if (bt-constructor-p (bt-scope-ref* p)) (bt-scope-ref* p) p))
        ((and (consp p) (bt-constructor-p (bt-scope-ref* (car p))))
         (cons (bt-scope-ref* (car p)) (mapcar #'bt-normalize-pattern (cdr p))))
        (t (bt-oops "invalid pattern: ~s" p))))

;;; --- the state of the clause being checked ---

(bt-defnode clause-state pmetas absurds implicits aliases)
(defun bt-fresh-clause () (bt-clause-state nil nil nil nil))
(defun bt-pmetas () (bt-clause-state-pmetas bt-current-clause))
(defun bt-new-pattern-var (name type)
  (let ((m (bt-new-meta name type)))
    (bt-set-clause-state-pmetas bt-current-clause (cons m (bt-pmetas)))
    m))

;;; --- patterns, step A: variables are metavariables, so unifying the indices solves them ---

(bt-defnode tree-var meta)
(bt-defnode tree-con name args)

(defun bt-check-patterns (ty pats)
  "→ (trees remaining-type explicit-trees)"
  (let ((used (flatten-tree pats)) (trees nil) (explicit nil) (out nil))
    (while (not out)
      (let ((v (bt-force ty)))
        (if (and (null pats) (not (and (bt-vpi-p v) (eq (bt-vpi-vis v) 'i) (null explicit))))
            (setq out (list (reverse trees) ty (reverse explicit)))
          (cond
           ((and (bt-vpi-p v) (eq (bt-vpi-vis v) 'i))
            (let ((m (bt-new-pattern-var (if (memq (bt-vpi-name v) used) '_ (bt-vpi-name v)) (bt-vpi-dom v))))
              (bt-set-clause-state-implicits bt-current-clause (cons m (bt-clause-state-implicits bt-current-clause)))
              (setq ty (bt-pi-codomain v (bt-meta-value m)))
              (push (bt-tree-var m) trees)))
           ((bt-vpi-p v)
            (pcase-let ((`(,tree . ,val) (bt-check-pattern (car pats) (bt-vpi-dom v))))
              (setq ty (bt-pi-codomain v val) pats (cdr pats))
              (push tree trees)
              (push tree explicit)))
           (t (bt-oops "too many patterns"))))))
    out))

(defun bt-check-pattern (p ty)
  "→ (tree . value)"
  (cond
   ((bt-as-pattern-p p)
    (let ((r (bt-check-pattern (caddr p) ty)))
      (bt-set-clause-state-aliases bt-current-clause (cons (list (cadr p) (cdr r) ty) (bt-clause-state-aliases bt-current-clause)))
      r))
   ((null p)
    (bt-set-clause-state-absurds bt-current-clause (cons ty (bt-clause-state-absurds bt-current-clause)))
    (let ((m (bt-new-pattern-var '_ ty))) (cons (bt-tree-var m) (bt-meta-value m))))
   ((and (symbolp p) (bt-constructor-here-p p ty)) (bt-check-pattern (list p) ty))
   ((symbolp p) (let ((m (bt-new-pattern-var p ty))) (cons (bt-tree-var m) (bt-meta-value m))))
   (t (bt-check-constructor-pattern p ty))))

(defun bt-constructor-here-p (p ty)
  "A symbol is a constructor only if it is a constructor of the expected type."
  (and (bt-constructor-p p)
       (pcase (bt-force ty)
         (`[vglob ,n ,_ ,_] (eq (bt-global-info (bt-lookup p)) n))
         ((pred bt-vflex-p) t)
         (_ nil))))

(defun bt-check-constructor-pattern (p ty)
  (let ((k (car p)) (kt (bt-instance-type (car p))) (ps (cdr p)) (trees nil) (spine nil) (out nil))
    (while (not out)
      (let ((q (bt-force kt)))
        (cond
         ((and (bt-vpi-p q) (eq (bt-vpi-vis q) 'i))
          (let ((m (bt-new-pattern-var '_ (bt-vpi-dom q))))
            (setq kt (bt-pi-codomain q (bt-meta-value m)))
            (push (bt-tree-var m) trees)
            (push (cons (bt-meta-value m) 'i) spine)))
         ((and (bt-vpi-p q) ps)
          (pcase-let ((`(,tree . ,v) (bt-check-pattern (car ps) (bt-vpi-dom q))))
            (setq kt (bt-pi-codomain q v) ps (cdr ps))
            (push tree trees)
            (push (cons v 'e) spine)))
         ((bt-vpi-p q) (bt-oops "wrong number of arguments in ~s" p))
         (ps (bt-oops "wrong number of arguments in ~s" p))
         (t (bt-unify-indices q ty)
            (setq out (cons (bt-tree-con k (reverse trees)) (bt-vglob k (reverse spine))))))))
    out))

(defun bt-check-absurd (ty)
  "An absurd pattern: every constructor of its type must conflict with the indices."
  (let ((v (bt-force ty)))
    (if (and (bt-vglob-p v) (bt-global-kind-p (bt-vglob-name v) 'data))
        (progn
          (when (bt-open-data-p (bt-vglob-name v))
            (bt-oops "() is not absurd: ~a is open, other modules add constructors to it" (bt-term->sexp nil (bt-reify 0 v))))
          (dolist (k (bt-global-info (bt-lookup (bt-vglob-name v))))
            (let* ((saved-pmetas (bt-pmetas))
                   (saved (mapcar (lambda (m) (cons m (bt-meta-solution m))) saved-pmetas))
                   (r (condition-case err
                          (progn (bt-check-pattern (cons k (mapcar (lambda (_) '_) (bt-explicit-args k))) v) 'ok)
                        (bottega-unify-failure (cadr err)))))
              (dolist (s saved) (bt-solve-meta (car s) (cdr s)))
              (bt-set-clause-state-pmetas bt-current-clause saved-pmetas)
              (unless (eq r 'conflict)
                (bt-oops "() is not absurd: ~a is possible in ~s" k (bt-term->sexp nil (bt-reify 0 v)))))))
      (bt-oops "() needs an inductive type, not ~s" (bt-term->sexp nil (bt-reify 0 v))))))

(defun bt-tree->syntax (tr)
  "The resolved syntax of a tree, for coverage."
  (pcase tr
    (`[tree-var ,m] (or (bt-meta-name m) '_))
    (`[tree-con ,k ,args]
     (cons k (named-let loop ((kt (bt-force (bt-global-type (bt-lookup k)))) (ts args) (l 0))
               (if (and (bt-vpi-p kt) ts)
                   (let ((rest (loop (bt-force (bt-pi-codomain kt (bt-vvar l))) (cdr ts) (1+ l))))
                     (if (eq (bt-vpi-vis kt) 'e) (cons (bt-tree->syntax (car ts)) rest) rest))
                 nil))))))

;;; --- patterns, step B: the body ---

(defun bt-written-pattern (p)
  (cond ((bt-as-pattern-p p) (bt-written-pattern (caddr p)))
        ((consp p) (mapcar #'bt-written-pattern p))
        (t p)))

(defun bt-check-clause (f ty pats* body)
  "→ (run-time clause or nil . resolved explicit patterns)"
  (let ((pats (mapcar #'bt-written-pattern pats*))
        (bt-current-clause (bt-fresh-clause)))
    (pcase-let ((`(,trees ,rest ,explicit)
                 (condition-case nil (bt-check-patterns ty pats*)
                   (bottega-unify-failure (bt-oops "~a: the case ~s is impossible or ill-typed" f (cons f pats))))))
      (mapc #'bt-check-absurd (bt-clause-state-absurds bt-current-clause))
      (let ((resolved (mapcar #'bt-tree->syntax explicit)))
        (cond (body (cons (bt-check-clause-body f pats body trees rest) resolved))
              ((null (bt-clause-state-absurds bt-current-clause))
               (bt-oops "~a: clause ~s without a body and without ()" f pats))
              (t (cons nil resolved)))))))

(defun bt-check-clause-body (f pats body trees rest)
  (let* ((implicits (bt-clause-state-implicits bt-current-clause))
         (named (delq '_ (mapcar #'bt-meta-name (cl-remove-if (lambda (m) (memql m implicits)) (bt-pmetas))))))
    (when (bt-check-duplicates named) (bt-oops "~a: repeated variable in ~s" f (cons f pats)))
    (pcase-let* ((`(,c . ,free) (bt-clause-context*))
                 (tm (bt-zonked (bt-ctx-level c) (bt-ctx-env c) (bt-check c body rest))))
      (bt-kernel-check (bt-ctx-env c) (bt-ctx-types c) (bt-ctx-level c) tm rest)
      (bt-rt-clause (mapcar (lambda (tr) (bt-runtime-pattern tr free)) trees) (bt-ctx-level c) tm))))

(defun bt-check-duplicates (xs)
  (cl-loop for (x . rest) on xs thereis (and (memq x rest) x)))

(defun bt-clause-context* ()
  "→ (context . free pattern variables)"
  (let* ((free (bt-dependency-order (cl-remove-if #'bt-meta-solution (reverse (bt-pmetas)))))
         (c bt-empty-ctx))
    (dolist (m free)
      (let ((c2 (bt-bind-var c (bt-meta-name m) (bt-meta-type m))))
        (bt-solve-meta m (bt-vvar (bt-ctx-level c)))
        (setq c c2)))
    (dolist (m (reverse (bt-pmetas)))
      (unless (or (memql m free) (eq (bt-meta-name m) '_))
        (setq c (bt-define-local c (bt-meta-name m) (bt-meta-value m) (bt-meta-type m)))))
    (dolist (a (reverse (bt-clause-state-aliases bt-current-clause)))
      (setq c (bt-define-local c (car a) (cadr a) (caddr a))))
    (cons c free)))
(defun bt-clause-context () (car (bt-clause-context*)))

(defun bt-dependency-order (ms)
  (cl-flet ((deps (m)
              (named-let walk ((tm (bt-reify 0 (bt-meta-type m))))
                (pcase tm
                  (`[tmeta ,id] (list id))
                  (`[tapp ,f ,u ,_] (append (walk f) (walk u)))
                  (`[tlam ,_ ,_ ,b] (walk b))
                  (`[tpi ,_ ,_ ,a ,b] (append (walk a) (walk b)))
                  (_ nil)))))
    (let ((todo ms) (done nil))
      (while todo
        (let ((m (cl-find-if (lambda (m) (cl-every (lambda (d) (or (eql d m) (memql d done) (not (memql d ms)))) (deps m)))
                             todo)))
          (unless m (bt-oops "circular dependencies between patterns"))
          (setq todo (remq m todo) done (cons m done))))
      (nreverse done))))

(defun bt-runtime-pattern (tr free)
  (pcase tr
    (`[tree-var ,m] (let ((i (cl-position m free))) (if i (bt-pvar i) (bt-pdot))))
    (`[tree-con ,k ,args] (bt-pcon k (mapcar (lambda (a) (bt-runtime-pattern a free)) args)))))

;;; ============================================================================================
;;; coverage: a candidate is split until every possible case is taken by a clause
;;; ============================================================================================

(defun bt-fresh-variable () (bt-intern (format "?%s" (bt-fresh-number))))
(defun bt-fresh-variable-p (x) (and x (symbolp x) (string-prefix-p "?" (symbol-name x))))

(defun bt-show-case (f cand)
  (cl-labels ((pat (p) (cond ((bt-fresh-variable-p p) '_)
                             ((and (consp p) (null (cdr p))) (pat (car p)))
                             ((consp p) (mapcar #'pat p))
                             (t p))))
    (bt-format "~s" (cons f (mapcar #'pat cand)))))

(defun bt-possible-case-p (f ty cand)
  (condition-case err (progn (bt-check-patterns ty cand) t)
    (bottega-unify-failure
     (if (eq (cadr err) 'conflict) nil
       (bt-oops "~a: cannot decide whether the case ~a is possible" f (bt-show-case f cand))))))

(defvar bt-others nil "The constructors another module may add to an open data.")
(defun bt-other-p (x) (and bt-others (gethash x bt-others)))

(defun bt-cover (f ty clause-patterns)
  (let ((bt-others (make-hash-table :test 'eq))
        (todo (list (mapcar (lambda (_) (bt-fresh-variable)) (car clause-patterns)))))
    (while todo
      (let ((cand (car todo))
            (bt-current-clause (bt-fresh-clause)))
        (if (not (bt-possible-case-p f ty cand))
            (setq todo (cdr todo))
          (let ((r (cl-loop for q in clause-patterns
                            thereis (let ((r (bt-match-cases q cand))) (and (not (eq r 'no)) r)))))
            (cond ((eq r 'yes) (setq todo (cdr todo)))
                  (r (setq todo (append (bt-split f r cand) (cdr todo))))
                  ((bt-empty-split-p f ty cand) (setq todo (cdr todo)))
                  ((cl-some #'bt-other-p (flatten-tree cand))
                   (bt-oops "~a: missing case ~a: the data is open, other modules add constructors to it" f (bt-show-case f cand)))
                  (t (bt-oops "~a: missing case ~a" f (bt-show-case f cand))))))))))

(defun bt-empty-split-p (f ty cand)
  "A case no clause takes is covered anyway if one of its variables has an empty type."
  (cl-flet ((impossible (c)
              (let ((bt-current-clause (bt-fresh-clause)))
                (condition-case err (progn (bt-check-patterns ty c) nil)
                  (bottega-unify-failure (eq (cadr err) 'conflict))))))
    (cl-some (lambda (x)
               (let ((bt-current-clause (bt-fresh-clause)))
                 (bt-check-patterns ty cand)
                 (let* ((m (cl-find-if (lambda (m) (eq (bt-meta-name m) x)) (bt-pmetas)))
                        (tt (and m (bt-force (bt-meta-type m)))))
                   (and (bt-vglob-p tt) (bt-global-kind-p (bt-vglob-name tt) 'data) (not (bt-open-data-p (bt-vglob-name tt)))
                        (cl-every #'impossible (bt-split f x cand))))))
             (cl-remove-if-not (lambda (x) (and (bt-fresh-variable-p x) (not (bt-other-p x)))) (flatten-tree cand)))))

(defun bt-match-case (q c)
  "A clause's pattern against a candidate's: yes, no, or the candidate's variable to split."
  (cond ((symbolp q) 'yes)                       ; a variable, or (): the position is empty (verified)
        ((bt-other-p c) 'no)
        ((and c (symbolp c)) c)
        ((not (eq (car q) (car c))) 'no)
        (t (bt-match-cases (cdr q) (cdr c)))))

(defun bt-match-cases (qs cs)
  (let ((rs (cl-mapcar #'bt-match-case qs cs)))
    (cond ((memq 'no rs) 'no)
          ((cl-find-if (lambda (r) (not (eq r 'yes))) rs))
          (t 'yes))))

(defun bt-split (f x cand)
  "Replaces X, in the candidate, by each constructor of its type."
  (let* ((m (cl-find-if (lambda (m) (eq (bt-meta-name m) x)) (bt-pmetas)))
         (ty (bt-force (bt-meta-type m))))
    (unless (and (bt-vglob-p ty) (bt-global-kind-p (bt-vglob-name ty) 'data)) (bt-oops "~a: cannot split ~a" f x))
    (cl-labels ((subst-x (new) (named-let subst ((tm cand))
                                 (cond ((eq tm x) new) ((consp tm) (mapcar #'subst tm)) (t tm)))))
      (append
       (mapcar (lambda (k) (subst-x (cons k (mapcar (lambda (_) (bt-fresh-variable)) (bt-explicit-args k)))))
               (bt-global-info (bt-lookup (bt-vglob-name ty))))
       (if (bt-open-data-p (bt-vglob-name ty))
           (let ((o (bt-fresh-variable))) (puthash o t bt-others) (list (subst-x o)))
         nil)))))

;;; ============================================================================================
;;; termination: in every recursive call a fixed argument is a strict subterm
;;; ============================================================================================

(defun bt-check-apart (type clauses)
  "A define made for a match, inside another, does not call the others: their termination is looked
for in their own clauses, and would not see it. It is looked for in the terms, where a name is one."
  (let ((called (cl-find-if (lambda (n) (memq n bt-defining))
                            (apply #'append (bt-globals-in type)
                                   (mapcar (lambda (c) (bt-globals-in (bt-rt-clause-body c))) clauses)))))
    (when called
      (bt-oops "match on a computed value: it cannot call ~a, which is being defined; use match on the define's arguments"
               (bt-display-name called)))))

(defun bt-check-termination (f clauses)
  (cl-labels ((calls (tm d)
                (pcase-let ((`(,head . ,args) (bt-spine-of tm)))
                  (append (if (equal head (bt-tglob f)) (list (cons args d)) nil)
                          (pcase head
                            (`[tlam ,_ ,_ ,body] (calls body (1+ d)))
                            (`[tpi ,_ ,_ ,a ,b] (append (calls a d) (calls b (1+ d))))
                            (`[tann ,e ,ty] (append (calls e d) (calls ty d)))
                            (_ nil))
                          (mapcan (lambda (a) (calls a d)) args))))
              (inside (l p)
                (pcase p
                  (`[pvar ,s] (eql s l))
                  (`[pcon ,_ ,ps] (cl-some (lambda (q) (inside l q)) ps))
                  (_ nil)))
              (decreases (call i c)
                (let ((args (car call)))
                  (and (> (length args) i)
                       (let ((a (nth i args)) (p (nth i (bt-rt-clause-patterns c))))
                         (and (bt-tvar-p a) (bt-pcon-p p)
                              (cl-some (lambda (q) (inside (- (cdr call) (bt-tvar-index a) 1) q)) (bt-pcon-args p))))))))
    (let ((all-calls (mapcar (lambda (c) (calls (bt-rt-clause-body c) (bt-rt-clause-size c))) clauses)))
      (unless (or (cl-every #'null all-calls)
                  (cl-loop for i below (length (bt-rt-clause-patterns (car clauses)))
                           thereis (cl-every (lambda (c cs) (cl-every (lambda (call) (decreases call i c)) cs))
                                             clauses all-calls)))
        (bt-oops "~a: recursion is not structural" f)))))

;;; ============================================================================================
;;; extern and builtin: reserved to the standard library
;;; ============================================================================================

(defun bt-check-extern (d)
  (unless bt-privileged (bt-oops "extern is reserved to the standard library"))
  (let* ((spec* (bt-d-extern-spec d))
         (spec (if (and spec* (symbolp spec*)) (list spec*) spec*))
         (name (bt-fresh-name (bt-d-extern-name d)))
         (tm (bt-elaborate-signature (bt-d-extern-type d))))
    (bt-kernel-type-level tm)
    (let ((r tm) (names nil))
      (while (bt-tpi-p r)
        (when (eq (bt-tpi-vis r) 'e) (push (bt-tpi-name r) names))
        (setq r (bt-tpi-cod r)))
      (let ((head (car (bt-spine-of r))))
        (unless (or (bt-ttype-p r)
                    (assq (car spec) bt-primitives)
                    (and (bt-tglob-p head) (not (bt-builtin-is (bt-tglob-name head) 'string))
                         (bt-global-kind-p (bt-tglob-name head) 'extern)))
          (bt-oops "~a: an extern must return an opaque type" name))
        (bt-define-global name (bt-global 'extern (bt-evaluate nil tm) (cons spec (nreverse names))))))))

(defun bt-check-builtin (key name*)
  (let ((name (bt-resolve name*)))
    (unless bt-privileged (bt-oops "builtin is reserved to the standard library"))
    (let ((kind (bt-builtin-key-kind key)))
      (when (bt-builtin key) (bt-oops "builtin: ~a is already bound to ~a" key (bt-builtin key)))
      (unless (or (not kind) (bt-global-kind-p name kind)) (bt-oops "builtin ~a: ~a is not a ~a" key name kind))
      (bt-bind-builtin key name))))

(defun bt-check-coercion (name*)
  (unless bt-privileged (bt-oops "coercion is reserved to the standard library"))
  (let ((name (bt-resolve name*)))
    (unless (bt-global-kind-p name 'def) (bt-oops "coercion: ~a is not a function" name*))
    (let ((ty (bt-force (bt-instance-type name))))
      (if (and (bt-vpi-p ty) (eq (bt-vpi-vis ty) 'e))
          (bt-add-coercion name)
        (bt-oops "coercion: ~a must take one explicit argument" name*)))))

(defun bt-scope-ref* (x) (let ((n (bt-scope-ref x))) (and n (symbolp n) n)))

(provide 'bottega-define)

;; Local Variables:
;; byte-compile-warnings: (not docstrings)
;; read-symbol-shorthands: (("bt-" . "bottega--"))
;; End:
;;; bottega-define.el ends here
