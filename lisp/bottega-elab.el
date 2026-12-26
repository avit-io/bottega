;;; bottega-elab.el --- the elaborator  -*- lexical-binding: t -*-

;; Copyright (C) 2026 Alvise Vitturi
;; SPDX-License-Identifier: LGPL-3.0-or-later

;;; Commentary:
;; The elaborator (untrusted): from surface nodes to terms. It resolves names, inserts implicit
;; arguments as metavariables, reads literals by their expected type and proves auto by
;; computation. Every term it produces is rechecked by the kernel (bottega-define.el).
;; Where two values come out, they are a cons: (term . type).

;;; Code:

(require 'bottega-print)

;;; --- the context ---

(bt-defnode ctx level env types names defs)
(defconst bt-empty-ctx (bt-ctx 0 nil nil nil nil))

(defun bt-bind-var (c x ty)
  (bt-ctx (1+ (bt-ctx-level c)) (cons (bt-vvar (bt-ctx-level c)) (bt-ctx-env c)) (cons ty (bt-ctx-types c))
          (cons x (bt-ctx-names c)) (bt-ctx-defs c)))

(defun bt-define-local (c x v ty)
  (bt-ctx (bt-ctx-level c) (bt-ctx-env c) (bt-ctx-types c) (bt-ctx-names c) (cons (list x v ty) (bt-ctx-defs c))))

(defun bt-local-p (c x) (or (memq x (bt-ctx-names c)) (assq x (bt-ctx-defs c))))

(defun bt-show (c v) (bt-term->sexp (bt-ctx-names c) (bt-reify (bt-ctx-level c) v)))

(defun bt-show-both (c a b)
  "The two types of a mismatch, to print: (a b note). If they print alike, with their levels."
  (let ((x (bt-show c a)) (y (bt-show c b)))
    (if (equal x y)
        (let ((bt-written-levels (make-hash-table :test 'eql)))
          (list (bt-show c a) (bt-show c b) "; they differ in their universe levels"))
      (list x y ""))))

(defun bt-attempt (thunk)
  "Whether THUNK unifies; a failed attempt leaves no level constraints behind."
  (let ((s (bt-levels-snapshot)))
    (condition-case nil (progn (funcall thunk) t)
      (bottega-unify-failure (bt-levels-restore s) nil))))
(defun bt-unifies (c a b) (bt-attempt (lambda () (bt-unify (bt-ctx-level c) a b))))
(defun bt-subtypes (c a b) (bt-attempt (lambda () (bt-subtype (bt-ctx-level c) a b))))

(defvar bt-in-signature nil)
(defvar bt-in-domain nil)
(defvar bt-applied nil "Whether the application being inferred is the head of another.")
(defvar bt-definer nil "The procedure that checks a definition (bottega-define.el).")
(defvar bt-clause-result-function nil)
(defvar bt-blame nil)
(defvar bt-defining nil "The defines in progress, innermost first.")
(defvar bt-goal-probe nil)
(defvar bt-todos nil "A box of message thunks, for the define being checked.")

;;; --- names ---

(defun bt-core-reserved-p (x) (string-prefix-p "%" (symbol-name x)))

(defun bt-unknown-name (x)
  (let ((near (bt-near-names x (hash-table-keys bt-scope))))
    (bt-oops "unknown name: ~a~a" x
             (if (null near) "" (format "; did you mean %s?" (mapconcat #'symbol-name near ", "))))))

(defun bt-near-names (x names)
  (let* ((s (symbol-name x))
         (most (if (>= (length s) 5) 2 1))
         (found (mapcan (lambda (n)
                          (and n (symbolp n)
                               (let ((d (bt-edit-distance s (symbol-name n))))
                                 (and (<= 1 d most) (list (cons d n))))))
                        names)))
    (setq found (sort found (lambda (a b) (or (< (car a) (car b))
                                              (and (= (car a) (car b)) (string< (symbol-name (cdr a)) (symbol-name (cdr b))))))))
    (mapcar #'cdr (cl-subseq found 0 (min 3 (length found))))))

(defun bt-edit-distance (a b)
  "Levenshtein, with a swap of two letters as one edit."
  (let ((la (length a)) (lb (length b)))
    (if (> (abs (- la lb)) 2)
        3
      (let ((d (make-vector (1+ la) nil)))
        (dotimes (i (1+ la)) (aset d i (make-vector (1+ lb) 0)) (aset (aref d i) 0 i))
        (dotimes (j (1+ lb)) (aset (aref d 0) j j))
        (cl-flet ((at (i j) (aref (aref d i) j)))
          (cl-loop for i from 1 to la do
                   (cl-loop for j from 1 to lb do
                            (let* ((cost (if (eq (aref a (1- i)) (aref b (1- j))) 0 1))
                                   (v (min (1+ (at (1- i) j)) (1+ (at i (1- j))) (+ (at (1- i) (1- j)) cost))))
                              (aset (aref d i) j
                                    (if (and (> i 1) (> j 1)
                                             (eq (aref a (1- i)) (aref b (- j 2)))
                                             (eq (aref a (- i 2)) (aref b (1- j))))
                                        (min v (1+ (at (- i 2) (- j 2))))
                                      v)))))
          (at la lb))))))

(defun bt-qualified (f)
  "Short names: → ((type . global) …) for the names Type.f in scope."
  (let ((suffix (concat "." (symbol-name f))) (out nil))
    (maphash (lambda (x n)
               (when (and n (symbolp n))
                 (let ((s (symbol-name x)))
                   (when (and (> (length s) (length suffix)) (string-suffix-p suffix s))
                     (let ((T (bt-scope-ref (bt-intern (substring s 0 (- (length s) (length suffix)))))))
                       (when (and T (symbolp T) (bt-lookup T)) (push (cons T n) out)))))))
             bt-scope)
    (sort (nreverse out) (lambda (a b) (string< (symbol-name (cdr a)) (symbol-name (cdr b)))))))

(defun bt-short-name-p (c f)
  (and (not (bt-local-p c f)) (not (bt-lookup (bt-resolve f))) (consp (bt-qualified f))))

(defun bt-self-type (n)
  "The type of the first explicit argument, reified."
  (let ((tt (bt-force (bt-global-type (bt-lookup n)))) (l 0) (out :loop))
    (while (eq out :loop)
      (pcase tt
        (`[vpi ,_ i ,_ ,_ ,_] (setq tt (bt-force (bt-pi-codomain tt (bt-vvar l))) l (1+ l)))
        (`[vpi ,_ e ,a ,_ ,_] (setq out (bt-reify l a)))
        (_ (setq out nil))))
    out))

(defun bt-string-type ()
  (if (bt-builtin 'string) (bt-vglob (bt-builtin 'string) nil) (bt-oops "string literals need String")))
(defun bt-nat-type ()
  (if (bt-builtin 'nat) (bt-vglob (bt-builtin 'nat) nil) (bt-oops "numeric literals need the nat builtin")))

;;; --- inference: → (term . type) ---

(defun bt-infer (c e) (bt-at (bt-node-loc e) (bt-infer* c e)))

(defun bt-infer* (c e)
  (pcase e
    (`[s-type ,_ ,n]
     (let ((l (or n (if bt-in-domain (bt-fresh-level) 0))))
       (cons (bt-ttype l) (bt-vtype (bt-level-succ l)))))
    (`[s-lit ,_ ,(and s (pred stringp))] (cons (bt-tstr s) (bt-string-type)))
    (`[s-lit ,_ ,n] (cons (bt-tnum n) (bt-nat-type)))
    (`[s-name ,_ ,x] (bt-infer-name c x))
    (`[s-hole ,_] (bt-oops "TODO: the type is not known here; annotate it with (the T TODO)"))
    (`[s-auto ,_] (bt-oops "auto needs an expected type"))
    ((pred bt-s-match-p) (bt-oops "match needs an expected type: write (the T (match …))"))
    ((pred bt-s-lam-p) (bt-oops "λ needs an expected type: write (the T (λ …))"))
    (`[s-let ,_ ,bs ,body] (bt-infer (bt-bind-lets c bs) body))
    (`[s-the ,_ ,type ,x]
     (let* ((ta (car (bt-check-type c type)))
            (ty (bt-evaluate (bt-ctx-env c) ta)))
       (cons (bt-tann (bt-check c x ty) ta) ty)))
    (`[s-arrow ,_ ,bs ,result]
     (pcase-let ((`(,tm . ,n) (bt-elaborate-arrow c bs result)))
       (cons tm (bt-vtype n))))
    (`[s-list ,loc ,items] (bt-infer c (bt-list->conses loc items)))
    (`[s-app ,loc ,head ,args]
     (cond ((cl-some #'bt-s-named-p args) (bt-infer c (bt-s-app loc head (bt-in-order c e head args))))
           ((and (bt-s-name-p head) (bt-short-name-p c (bt-s-name-sym head)))
            (bt-infer-short-name c e (bt-s-name-sym head) args))
           (t (let ((last (not bt-applied)))
                (pcase-let ((`(,tm . ,ty) (let ((bt-applied t)) (bt-infer c head))))
                  (bt-apply-args c e tm ty args nil last))))))))

(defun bt-in-order (c e head args)
  "Arguments given by name, in the order of the binders the head's type names."
  (let* ((k (or (cl-position-if #'bt-s-named-p args) (length args)))
         (pos (cl-subseq args 0 k)) (named (nthcdr k args)))
    (unless (cl-every #'bt-s-named-p named) (bt-oops "~s: a positional argument after a named one" (bt-unparse e)))
    (let ((names (bt-explicit-names (bt-force (cdr (let ((bt-applied t)) (bt-infer c head)))))))
      (when (> (length pos) (length names)) (bt-oops "too many arguments in ~s" (bt-unparse e)))
      (let ((rest (nthcdr (length pos) names)))
        (dolist (a named)
          (unless (memq (bt-s-named-name a) rest)
            (bt-at (bt-node-loc a)
              (bt-oops "~s: no argument named ~a~a" (bt-unparse head) (bt-s-named-name a)
                       (if (memq '_ rest) "" (bt-format "; it has ~a" rest)))))
          (when (< 1 (cl-count-if (lambda (b) (eq (bt-s-named-name b) (bt-s-named-name a))) named))
            (bt-at (bt-node-loc a) (bt-oops "~s: ~a given twice" (bt-unparse head) (bt-s-named-name a)))))
        (append pos (mapcar (lambda (n)
                              (let ((a (cl-find-if (lambda (a) (eq (bt-s-named-name a) n)) named)))
                                (unless a (bt-oops "~s: the argument ~a is missing" (bt-unparse e) n))
                                (bt-s-named-expr a)))
                            rest))))))

(defun bt-infer-name (c x)
  (let (i d n)
    (cond ((eq x '_) (bt-oops "_ is not a term"))
          ((setq i (cl-position x (bt-ctx-names c))) (cons (bt-tvar i) (nth i (bt-ctx-types c))))
          ((setq d (assq x (bt-ctx-defs c))) (cons (bt-reify (bt-ctx-level c) (cadr d)) (caddr d)))
          ((and (not bt-privileged) (bt-core-reserved-p x)) (bt-oops "~a is reserved to the core" x))
          ((setq n (bt-resolve x)) (cons (bt-tglob n) (bt-instance-type n)))
          (t (bt-unknown-name x)))))

(defun bt-infer-short-name (c e f args)
  "The first argument is elaborated once: its type picks the global."
  (pcase-let* ((`(,t1 . ,ty1) (let ((r (bt-infer c (car args)))) (bt-insert c (car r) (cdr r))))
               (self (bt-reify (bt-ctx-level c) ty1))
               (n (cl-loop for q in (bt-qualified f)
                           when (and (equal (bt-self-type (cdr q)) self)
                                     (bt-unifies c (bt-evaluate nil (bt-tglob (car q))) ty1))
                           return (cdr q))))
    (if n
        (bt-apply-args c e (bt-tglob n) (bt-instance-type n) args (cons t1 ty1) (not bt-applied))
      (bt-oops "~a does not exist for ~s" f (bt-show c ty1)))))

(defun bt-apply-args (c e tm ty args pre last)
  "Applies TM : TY to ARGS. PRE: the first argument already elaborated, (term . type), or nil."
  (if (null args)
      (pcase-let* ((`(,t2 . ,ty2) (if last (bt-insert c tm ty) (cons tm ty)))
                   (picked (and last (bt-pick-case c ty2 nil))))
        (if picked (cons t2 picked) (cons tm ty)))
    (pcase-let ((`(,tm . ,ty) (bt-insert c tm ty)))
      (cond
       ((and (bt-vpi-p ty) (eq (bt-vpi-vis ty) 'e) (not pre) (consp (cdr args)) (bt-s-lam-p (car args))
             (let ((d (bt-force (bt-vpi-dom ty)))) (and (bt-vpi-p d) (bt-vflex-p (bt-force (bt-vpi-dom d))))))
        ;; a λ whose argument type is not known yet: the arguments after it go first, and may say it
        (let* ((dom (bt-vpi-dom ty))
               (m (bt-timeta (bt-new-meta nil nil)))
               (mv (bt-evaluate (bt-ctx-env c) m))
               (r (bt-apply-args c e (bt-tapp tm m 'e) (bt-pi-codomain ty mv) (cdr args) nil last))
               (u (let ((bt-applied nil)) (bt-check c (car args) dom))))
          (unless (bt-unifies c mv (bt-evaluate (bt-ctx-env c) u))
            (bt-oops "~s: expected ~s" (bt-unparse (car args)) (bt-show c dom)))
          r))
       ((and (bt-vpi-p ty) (eq (bt-vpi-vis ty) 'e))
        (let* ((dom (bt-vpi-dom ty))
               (u (if pre
                      (progn (unless (bt-subtypes c (cdr pre) dom)
                               (pcase-let ((`(,want ,found ,note) (bt-show-both c dom (cdr pre))))
                                 (bt-oops "~s: expected ~s, found ~s~a" (bt-unparse (car args)) want found note)))
                             (car pre))
                    (let ((bt-applied nil)) (bt-check c (car args) dom)))))
          (bt-apply-args c e (bt-tapp tm u 'e) (bt-pi-codomain ty (bt-evaluate (bt-ctx-env c) u)) (cdr args) nil last)))
       (t (let ((more (bt-pick-case c ty t)))
            (if more
                (bt-apply-args c e tm more args pre last)
              (bt-oops "too many arguments in ~s" (bt-unparse e)))))))))

;;; --- a type computed by cases on an implicit argument ---

(defun bt-pick-case (c ty more)
  (let ((v (bt-force ty)))
    (pcase v
      ((and `[vglob ,g ,sp ,_] (guard (and (bt-global-kind-p g 'def) (bt-global-info (bt-lookup g)))))
       (let ((clauses (cdr (bt-global-info (bt-lookup g)))))
         (cl-loop
          for a in sp
          for i from 0
          thereis
          (when (bt-vflex-p (bt-force (car a)))
            (let ((cands (cl-loop for k in (bt-case-constructors clauses i)
                                  for cv = (bt-constructor-value c k)
                                  when (let ((r (bt-force (bt-apply-spine (bt-vglob g nil)
                                                                          (bt-list-set sp i (cons cv (cdr a)))))))
                                         (if more (bt-vpi-p r) (not (or (bt-vpi-p r) (bt-stuck-on-meta-p r)))))
                                  collect cv)))
              (and (= (length cands) 1)
                   (bt-unifies c (car a) (car cands))
                   (bt-force ty)))))))
      (_ nil))))

(defun bt-list-set (l i x) (let ((c (copy-sequence l))) (setcar (nthcdr i c) x) c))

(defun bt-case-constructors (clauses i)
  (cl-loop for cl in clauses
           thereis (let ((p (nth i (bt-rt-clause-patterns cl))))
                     (and (bt-pcon-p p) (bt-global-info (bt-lookup (bt-global-info (bt-lookup (bt-pcon-name p)))))))))

(defun bt-constructor-value (c k)
  "K applied to new metavariables, as a value in C."
  (let ((tm (bt-tglob k)) (kt (bt-force (bt-instance-type k))))
    (while (bt-vpi-p kt)
      (let ((m (bt-timeta (bt-new-meta nil nil))))
        (setq tm (bt-tapp tm m (bt-vpi-vis kt))
              kt (bt-force (bt-pi-codomain kt (bt-evaluate (bt-ctx-env c) m))))))
    (bt-evaluate (bt-ctx-env c) tm)))

(defun bt-stuck-on-meta-p (v)
  (and (bt-vglob-p v) (cl-some (lambda (a) (bt-vflex-p (bt-force (car a)))) (bt-vglob-spine v))))

(defun bt-insert (c tm ty)
  "Applies the leading implicit arguments, as metavariables. → (term . forced type)"
  (let ((p (bt-force ty)))
    (while (and (bt-vpi-p p) (eq (bt-vpi-vis p) 'i))
      (let ((m (bt-timeta (bt-new-meta nil nil))))
        (setq tm (bt-tapp tm m 'i)
              p (bt-force (bt-pi-codomain p (bt-evaluate (bt-ctx-env c) m))))))
    (cons tm p)))

(defun bt-bind-lets (c bindings)
  (dolist (b bindings c)
    (pcase-let ((`(,tm . ,ty) (bt-infer c (cdr b))))
      (setq c (bt-define-local c (car b) (bt-evaluate (bt-ctx-env c) tm) ty)))))

(defun bt-list->conses (loc items)
  (unless (bt-builtin 'cons) (bt-oops "lists need the list builtins"))
  (let ((acc (bt-s-name loc (bt-name-of (bt-builtin bt-nil)))))
    (dolist (x (reverse items) acc)
      (setq acc (bt-s-app loc (bt-s-name loc (bt-name-of (bt-builtin 'cons))) (list x acc))))))

;;; --- types ---

(defun bt-check-type (c e)
  "→ (term . level)"
  (pcase-let ((`(,tm . ,ty) (bt-infer c e)))
    (bt-at (bt-node-loc e)
      (pcase (bt-force ty)
        (`[vtype ,n] (cons tm n))
        ((and m (pred bt-vflex-p)) (let ((l (bt-fresh-level))) (bt-unify (bt-ctx-level c) m (bt-vtype l)) (cons tm l)))
        (_ (bt-oops "~s is not a type" (bt-unparse e)))))))

(defun bt-elaborate-arrow (c bs result)
  "→ (term . level)"
  (if (null bs)
      (bt-check-type c result)
    (let* ((b (car bs)) (x (bt-binder-name b)) (vis (bt-binder-vis b))
           (a (let ((bt-in-domain bt-in-signature)) (bt-check-type c (bt-binder-type b))))
           (r (bt-elaborate-arrow (bt-bind-var c x (bt-evaluate (bt-ctx-env c) (car a))) (cdr bs) result)))
      (cons (bt-tpi x vis (car a) (car r)) (bt-level-max (cdr a) (cdr r))))))

;;; --- checking: → term ---

(defun bt-check (c e ty) (bt-at (bt-node-loc e) (bt-check* c e ty)))

(defun bt-check* (c e ty)
  (let ((want (bt-force ty)))
    (pcase e
      ((and `[s-app ,loc ,head ,args] (guard (cl-some #'bt-s-named-p args)))
       (bt-check c (bt-s-app loc head (bt-in-order c e head args)) ty))
      (`[s-hole ,_] (bt-todo-hole c ty))
      (`[s-auto ,_] (bt-auto c ty))
      ((pred bt-s-match-p) (bt-check-match c e want))
      (`[s-let ,_ ,bs ,body] (bt-check (bt-bind-lets c bs) body ty))
      (`[s-lam ,_ ,xs ,body] (bt-check-lambda c xs body ty))
      ((and `[s-list ,_ ,items] (guard (bt-builtin-type-p want 'list))) (bt-list-term c items want))
      ((and `[s-app ,_ [s-name ,_ ,f] ,_] (guard (and (not (bt-local-p c f)) (bt-resolve f))))
       (or (bt-check-introduction c e want) (bt-check-inferred c e ty)))
      (_ (bt-check-inferred c e ty)))))

(defun bt-builtin-type-p (v key) (and (bt-vglob-p v) (bt-builtin-is (bt-vglob-name v) key)))

(defun bt-check-inferred (c e ty)
  (pcase-let ((`(,tm . ,ty2) (let ((r (bt-infer c e))) (bt-insert c (car r) (cdr r)))))
    (or (and (bt-subtypes c ty2 ty) tm)
        (let ((picked (bt-pick-case c ty2 nil))) (and picked (bt-subtypes c picked ty) tm))
        (bt-coerce-into c tm (or (bt-pick-case c ty2 nil) ty2) ty)
        (bt-coerce c e tm ty2 ty)
        (let ((from (bt-coercible-from c ty)))
          (pcase-let ((`(,want ,found ,note) (bt-show-both c ty ty2)))
            (bt-oops "~s: expected ~s~a, found ~s~a" (bt-unparse e) want
                     (if (null from) "" (concat " (or " (mapconcat (lambda (x) (bt-format "~s" x)) from ", ") ")"))
                     found note))))))

(defun bt-coercible-from (c want)
  "The types a declared coercion makes a WANT from."
  (pcase (bt-force want)
    (`[vglob ,n ,_ ,_]
     (delete-dups
      (cl-loop for f in (reverse (bt-coercion-list))
               for fty = (bt-force (bt-instance-type f))
               when (and (bt-vpi-p fty)
                         (pcase (bt-force (bt-pi-codomain fty (bt-vvar (bt-ctx-level c))))
                           (`[vglob ,m ,_ ,_] (eq m n))))
               collect (bt-show c (bt-vpi-dom fty)))))
    (_ nil)))

(bt-defnode pending vis meta value arg dom)

(defun bt-check-introduction (c e want)
  "An application of a global, checked against the expected type: the result first, then the arguments."
  (let* ((f (bt-s-name-sym (bt-s-app-head e))) (args (bt-s-app-args e)))
    (when (and (not bt-privileged) (bt-core-reserved-p f)) (bt-oops "~a is reserved to the core" f))
    (let* ((g (bt-resolve f)) (kt (bt-instance-type g)) (spine nil) (result nil) (fail nil))
      (while (not (or result fail))
        (let ((p (bt-force kt)))
          (cond ((and (bt-vpi-p p) (or (eq (bt-vpi-vis p) 'i) args))
                 (let* ((m (bt-timeta (bt-new-meta nil nil))) (mv (bt-evaluate (bt-ctx-env c) m)))
                   (if (eq (bt-vpi-vis p) 'i)
                       (progn (setq kt (bt-pi-codomain p mv)) (push (bt-pending 'i m nil nil nil) spine))
                     (setq kt (bt-pi-codomain p mv))
                     (push (bt-pending 'e m mv (car args) (bt-vpi-dom p)) spine)
                     (setq args (cdr args)))))
                (args (setq fail t))
                (t (setq result p)))))
      (and (not fail)
           (bt-subtypes c result want)
           (let* ((elaborate (lambda (s)
                               (let ((u (bt-check c (bt-pending-arg s) (bt-pending-dom s))))
                                 (unless (bt-unifies c (bt-pending-value s) (bt-evaluate (bt-ctx-env c) u))
                                   (bt-oops "~s: inconsistent argument" (bt-unparse e)))
                                 (cons s u))))
                  (explicit (cl-remove-if-not (lambda (s) (eq (bt-pending-vis s) 'e)) (reverse spine)))
                  (lams (cl-remove-if-not (lambda (s) (bt-s-lam-p (bt-pending-arg s))) explicit))
                  (us (append (mapcar elaborate (cl-remove-if (lambda (s) (bt-s-lam-p (bt-pending-arg s))) explicit))
                              (mapcar elaborate lams)))
                  (tm (bt-tglob g)))
             (dolist (s (reverse spine) tm)
               (setq tm (if (eq (bt-pending-vis s) 'i)
                            (bt-tapp tm (bt-pending-meta s) 'i)
                          (bt-tapp tm (cdr (assq s us)) 'e)))))))))

(defun bt-check-lambda (c xs body ty)
  "(λ (x y) body) against a Π. An implicit Π gets an implicit λ by itself."
  (if (null xs)
      (bt-check c body ty)
    (let ((p (bt-force ty)))
      (if (bt-vpi-p p)
          (let* ((implicit (eq (bt-vpi-vis p) 'i))
                 (name (if implicit '_ (car xs)))
                 (inner (bt-check-lambda (bt-bind-var c name (bt-vpi-dom p)) (if implicit xs (cdr xs)) body
                                         (bt-pi-codomain p (bt-vvar (bt-ctx-level c))))))
            (bt-tlam (if implicit (bt-vpi-name p) name) (bt-vpi-vis p) inner))
        (bt-oops "λ: expected ~s, which is not a function" (bt-show c ty))))))

(defun bt-list-term (c items want)
  (let* ((a (car (car (bt-vglob-spine want)))) (l (bt-ctx-level c))
         (acc (bt-tapp (bt-tglob (bt-builtin bt-nil)) (bt-reify l a) 'i)))
    (dolist (x (reverse items) acc)
      (setq acc (bt-tapp (bt-tapp (bt-tapp (bt-tglob (bt-builtin 'cons)) (bt-reify l a) 'i) (bt-check c x a) 'e) acc 'e)))))

(defun bt-coerce (c e tm ty2 ty)
  "The literal stays, the type changes: (k value auto …) when the other fields are propositions."
  (pcase (bt-force ty)
    ((and `[vglob ,n nil ,_] (guard (bt-global-kind-p n 'data)))
     (cl-some (lambda (k) (bt-coerce-with c e tm ty2 k n)) (bt-global-info (bt-lookup n))))
    (_ nil)))

(defun bt-coerce-with (c e tm ty2 k tname)
  (let ((kt (bt-force (bt-instance-type k))))
    (and (bt-vpi-p kt) (eq (bt-vpi-vis kt) 'e)
         (bt-unifies c ty2 (bt-vpi-dom kt))
         (let ((x (bt-tapp (bt-tglob k) tm 'e))
               (kt (bt-force (bt-pi-codomain kt (bt-evaluate (bt-ctx-env c) tm))))
               (out :loop))
           (while (eq out :loop)
             (if (bt-vpi-p kt)
                 (let ((p (bt-force (bt-vpi-dom kt))))
                   (cond ((not (bt-proposition-p p (bt-ctx-level c))) (setq out nil))
                         ((bt-builtin-type-p p 'empty)
                          (bt-oops "«~a» is not a valid ~a"
                                   (if (bt-s-lit-p e) (bt-s-lit-value e) (bt-show c (bt-evaluate (bt-ctx-env c) tm)))
                                   tname))
                         (t (let ((proof (bt-auto c p)))
                              (setq x (bt-tapp x proof 'e)
                                    kt (bt-force (bt-pi-codomain kt (bt-evaluate (bt-ctx-env c) proof))))))))
               (setq out x)))
           out))))

(defun bt-coerce-into (c tm found want)
  "A declared coercion f : A → B, where an A is found and a B expected: (f tm)."
  (cl-some (lambda (f)
             (pcase-let ((`(,ft . ,fty) (bt-insert c (bt-tglob f) (bt-instance-type f))))
               (and (bt-vpi-p fty) (eq (bt-vpi-vis fty) 'e)
                    (bt-subtypes c found (bt-vpi-dom fty))
                    (bt-subtypes c (bt-pi-codomain fty (bt-evaluate (bt-ctx-env c) tm)) want)
                    (bt-tapp ft tm 'e))))
           (bt-coercion-list)))

(defun bt-explicit-args (k)
  "The explicit argument positions (levels) of a constructor, last first."
  (let ((tt (bt-force (bt-global-type (bt-lookup k)))) (l 0) (acc nil))
    (while (bt-vpi-p tt)
      (when (eq (bt-vpi-vis tt) 'e) (push l acc))
      (setq tt (bt-force (bt-pi-codomain tt (bt-vvar l))) l (1+ l)))
    acc))

;;; --- auto: proofs by computation ---

(defun bt-auto (c ty)
  (let ((v (bt-force ty)) a)
    (cond ((bt-builtin-type-p v 'unit) (bt-tglob (bt-builtin 'tt)))
          ((bt-builtin-type-p v 'eq) (bt-check c (bt-s-name nil (bt-name-of (bt-builtin 'refl))) ty))
          ((bt-builtin-type-p v 'empty) (bt-oops "auto: the proposition reduces to ⊥, not to true"))
          ((setq a (bt-negated v)) (bt-refutation c v a))
          (t (let ((b (bt-box nil)))
               (or (let ((bt-blame b)) (bt-search c v 32 t))
                   (bt-oops "auto: no proof of ~s" (bt-show c (or (bt-unbox b) ty)))))))))

(defun bt-negated (v)
  (and (bt-vpi-p v) (eq (bt-vpi-vis v) 'e)
       (bt-builtin-type-p (bt-force (bt-pi-codomain v (bt-vvar 0))) 'empty)
       (bt-vpi-dom v)))

(defun bt-refutation (c v a)
  (unless (= (bt-ctx-level c) 0) (bt-oops "auto: refutation only on closed propositions"))
  (let ((pats (or (bt-refute a 8) (bt-oops "auto: no refutation of ~s" (bt-show c a))))
        (name (bt-intern (format "%%auto%s" (bt-fresh-number)))))
    (funcall bt-definer name (bt-reify 0 v) (mapcar (lambda (p) (bt-clause nil (list p) nil)) pats))
    (bt-tglob name)))

(defun bt-refute (ty depth)
  "The patterns covering TY with absurdities, or nil."
  (let ((v (bt-force ty)))
    (when (and (bt-vglob-p v) (> depth 0) (bt-global-kind-p (bt-vglob-name v) 'data)
               (not (bt-has-meta-p (bt-reify 0 v))))
      (let ((ks (bt-global-info (bt-lookup (bt-vglob-name v)))) (acc nil) (ok t))
        (while (and ok ks)
          (let ((r (bt-refute-constructor (car ks) v depth)))
            (if (null r) (setq ok nil)
              (unless (eq r 'impossible) (setq acc (append acc r)))
              (setq ks (cdr ks)))))
        (and ok (if (null acc) (list nil) acc))))))

(defun bt-refute-constructor (k goal depth)
  (let ((kt (bt-force (bt-instance-type k))) (fields nil))
    (while (bt-vpi-p kt)
      (let ((m (bt-meta-value (bt-new-meta nil nil))))
        (when (eq (bt-vpi-vis kt) 'e) (setq fields (append fields (list (bt-vpi-dom kt)))))
        (setq kt (bt-force (bt-pi-codomain kt m)))))
    (let ((r (condition-case err (progn (bt-unify 0 kt goal) 'ok)
               (bottega-unify-failure (cadr err)))))
      (cond ((eq r 'conflict) 'impossible)
            ((not (eq r 'ok)) nil)
            (t (cl-loop for f in fields
                        for i from 0
                        thereis (let ((ps (bt-refute f (1- depth))))
                                  (and ps (mapcar (lambda (p)
                                                    (cons k (cl-loop for j below (length fields) collect (if (= i j) p '_))))
                                                  ps)))))))))

(defun bt-search (c goal depth conj)
  "Bounded depth-first search, the first constructor that succeeds."
  (let ((g (bt-force goal)))
    (when (and (bt-vglob-p g) (> depth 0) (not (bt-has-meta-p (bt-reify (bt-ctx-level c) g))))
      (let ((n (bt-vglob-name g)))
        (or (pcase (bt-builtin-key n)
              ('unit (bt-tglob (bt-builtin 'tt)))
              ('eq (condition-case nil (bt-check c (bt-s-name nil (bt-name-of (bt-builtin 'refl))) g)
                     (error nil) (bottega-unify-failure nil)))
              (_ (and (bt-global-kind-p n 'data)
                      (cl-some (lambda (k) (bt-try-constructor c k g depth conj)) (bt-global-info (bt-lookup n))))))
            (progn (when (and conj bt-blame (not (bt-unbox bt-blame)) (not (memq (bt-builtin-key n) '(sigma unit empty))))
                     (bt-set-box bt-blame g))
                   nil))))))

(defun bt-try-constructor (c k goal depth conj)
  (let ((sigma-pair (bt-builtin-is (bt-global-info (bt-lookup k)) 'sigma))
        (tm (bt-tglob k)) (kt (bt-force (bt-instance-type k))) (holes nil))
    (while (bt-vpi-p kt)
      (let* ((m (bt-timeta (bt-new-meta nil nil))) (mv (bt-evaluate (bt-ctx-env c) m)))
        (setq tm (bt-tapp tm m (bt-vpi-vis kt)))
        (when (eq (bt-vpi-vis kt) 'e) (push (cons mv (bt-vpi-dom kt)) holes))
        (setq kt (bt-force (bt-pi-codomain kt mv)))))
    (and (bt-unifies c kt goal)
         (cl-every (lambda (h)
                     (or (not (bt-vflex-p (bt-force (car h))))
                         (let ((u (bt-search c (cdr h) (1- depth) (and conj sigma-pair))))
                           (and u (bt-unifies c (car h) (bt-evaluate (bt-ctx-env c) u))))))
                   (reverse holes))
         tm)))

;;; --- match on a computed value: an auxiliary define, f/matchN ---

(defun bt-check-match (c e want)
  (let ((scrutinees (bt-s-match-scrutinees e)) (clauses (bt-s-match-clauses e)))
    (dolist (cl clauses)
      (when (bt-clause-body cl)
        (let ((called (cl-find-if (lambda (d) (memq d (bt-mentioned-names (bt-clause-body cl)))) bt-defining)))
          (when called
            (bt-oops "match on a computed value: it cannot call ~a, which is being defined; use match on the define's arguments" called)))))
    (let* ((l (bt-ctx-level c))
           (scrs (mapcar (lambda (x) (bt-infer c x)) scrutinees))
           (names (reverse (bt-ctx-names c)))
           (defs (cl-remove-if (lambda (d) (memq (car d) names)) (reverse (bt-ctx-defs c))))
           (binders (append (cl-loop for x in names for a in (reverse (bt-ctx-types c)) for j from 0
                                     collect (list x (bt-reify j a)))
                            (mapcar (lambda (d) (list (car d) (bt-reify l (caddr d)))) defs)))
           (k (length binders))
           (type-with (lambda (result)
                        (let ((acc result))
                          (cl-loop for s in (reverse scrs) for j downfrom (1- (length scrs))
                                   do (setq acc (bt-tpi '_ 'e (bt-reify (+ k j) (cdr s)) acc)))
                          (dolist (b (reverse binders) acc) (setq acc (bt-tpi (car b) 'e (cadr b) acc))))))
           (result (lambda () (bt-reify (+ k (length scrs)) want)))
           (pattern-names (named-let loop ((ns (mapcar #'car binders)))
                            (cond ((null ns) nil)
                                  ((memq (car ns) (cdr ns)) (cons '_ (loop (cdr ns))))
                                  (t (cons (car ns) (loop (cdr ns)))))))
           (aux (bt-intern (format "%s/match%s" (if bt-defining (symbol-name (car bt-defining)) "match") (bt-fresh-number))))
           (probe (funcall type-with (bt-tglob (bt-builtin 'unit)))))
      (when (and (bt-has-meta-p (funcall result)) (not (bt-has-meta-p probe)))
        ;; the first clause whose body tells the result type: for what that call solves
        (catch 'told
          (dolist (cl clauses)
            (when (and (bt-clause-body cl)
                       (funcall bt-clause-result-function probe (append pattern-names (bt-clause-patterns cl))
                                (bt-clause-body cl) want))
              (throw 'told t)))))
      (let ((ty (funcall type-with (funcall result))))
        (when (bt-has-meta-p ty)
          (bt-oops "match: the type of the scrutinee or of the result is not known yet; annotate it with the"))
        (funcall bt-definer aux ty (mapcar (lambda (cl) (bt-clause (bt-clause-loc cl) (append pattern-names (bt-clause-patterns cl))
                                                                    (bt-clause-body cl)))
                                           clauses))
        (let ((tm (bt-tglob aux)))
          (dolist (a (append (cl-loop for j below l collect (bt-tvar (- l 1 j)))
                             (mapcar (lambda (d) (bt-reify l (cadr d))) defs)
                             (mapcar #'car scrs))
                     tm)
            (setq tm (bt-tapp tm a 'e))))))))

;;; --- signatures ---

(defun bt-variable-shaped-p (x)
  "A letter, then digits (A, x, n2): only these quantify themselves in a signature."
  (let ((s (symbol-name x)))
    (and (> (length s) 0)
         (memq (get-char-code-property (aref s 0) 'general-category) '(Lu Ll Lt Lm Lo Nl))
         (cl-every (lambda (ch) (memq (get-char-code-property ch 'general-category) '(Nd Nl No))) (substring s 1)))))

(defun bt-pattern-symbols (pats)
  (mapcan (lambda (p) (cond ((and p (symbolp p)) (list p)) ((consp p) (bt-pattern-symbols (cdr p))) (t nil))) pats))

(defun bt-free-variables (e)
  "The free variables of a signature, in order of first occurrence."
  (let ((found nil))
    (named-let walk ((e e) (bound nil))
      (pcase e
        (`[s-name ,loc ,x]
         (unless (or (eq x '_) (memq x bound) (memq x found) (bt-resolve x))
           (if (bt-variable-shaped-p x) (push x found) (bt-at loc (bt-unknown-name x)))))
        (`[s-lam ,_ ,xs ,body] (walk body (append xs bound)))
        (`[s-let ,_ ,bs ,body]
         (walk body (let ((bound bound)) (dolist (b bs bound) (walk (cdr b) bound) (push (car b) bound)))))
        (`[s-arrow ,_ ,bs ,result]
         (walk result (let ((bound bound)) (dolist (b bs bound) (walk (bt-binder-type b) bound) (push (bt-binder-name b) bound)))))
        ((and `[s-app ,_ [s-name ,_ ,f] ,args]
              (guard (and (not (memq f bound)) (not (bt-resolve f)) (consp (bt-qualified f)))))
         (dolist (a args) (walk a bound)))
        (`[s-app ,_ ,head ,args] (walk head bound) (dolist (a args) (walk a bound)))
        (`[s-the ,_ ,type ,x] (walk type bound) (walk x bound))
        (`[s-list ,_ ,items] (dolist (x items) (walk x bound)))
        (`[s-named ,_ ,_ ,x] (walk x bound))
        (`[s-match ,_ ,scrs ,cls]
         (dolist (s scrs) (walk s bound))
         (dolist (cl cls)
           (when (bt-clause-body cl)
             (walk (bt-clause-body cl) (append (bt-pattern-symbols (bt-clause-patterns cl)) bound)))))))
    (nreverse found)))

(defun bt-elaborate-signature (e)
  "A signature becomes a closed term: its free variables are implicit arguments."
  (let ((bt-in-signature t)) (bt-elaborate-signature* e)))

(defun bt-elaborate-signature* (e)
  (let ((generalized nil) (done nil))
    (while (not done)
      (let* ((opened nil)
             (tm (named-let go ((c bt-empty-ctx) (vs (append (mapcar #'cdr generalized) (bt-free-variables e))))
                   (if (null vs)
                       (car (bt-check-type c e))
                     (let* ((x (car vs))
                            (a (cond ((memq x (mapcar #'cdr generalized)) (bt-ttype (bt-fresh-level)))
                                     ((assq x generalized) (car (bt-check-type c (bt-s-name nil (cdr (assq x generalized))))))
                                     (t (let ((m (bt-new-meta x nil)))
                                          (push (cons x m) opened)
                                          (bt-timeta m))))))
                       (bt-tpi x 'i a (go (bt-bind-var c x (bt-evaluate (bt-ctx-env c) a)) (cdr vs)))))))
             (unsolved (cl-remove-if (lambda (p) (bt-meta-solution (cdr p))) opened)))
        (if (null unsolved)
            (setq done (bt-zonked 0 nil tm))
          (setq generalized (append generalized
                                    (mapcar (lambda (p) (cons (car p) (bt-intern (format "%s:type" (car p))))) unsolved))))))
    done))

;;; --- zonking: substitutes the solved metavariables ---

(defun bt-zonk (l env tm)
  (pcase tm
    ((or `[tmeta ,_] `[timeta ,_]) (bt-reify l (bt-evaluate env tm) #'bt-force-metas))
    (`[tapp ,f ,u ,i] (bt-tapp (bt-zonk l env f) (bt-zonk l env u) i))
    (`[tlam ,x ,i ,body] (bt-tlam x i (bt-zonk (1+ l) (cons (bt-vvar l) env) body)))
    (`[tpi ,x ,i ,a ,b] (bt-tpi x i (bt-zonk l env a) (bt-zonk (1+ l) (cons (bt-vvar l) env) b)))
    (`[tann ,e ,ty] (bt-tann (bt-zonk l env e) (bt-zonk l env ty)))
    (_ tm)))

(defun bt-has-meta-p (tm)
  (pcase tm
    ((or `[tmeta ,_] `[timeta ,_]) t)
    (`[tapp ,f ,u ,_] (or (bt-has-meta-p f) (bt-has-meta-p u)))
    (`[tlam ,_ ,_ ,body] (bt-has-meta-p body))
    (`[tpi ,_ ,_ ,a ,b] (or (bt-has-meta-p a) (bt-has-meta-p b)))
    (`[tann ,e ,ty] (or (bt-has-meta-p e) (bt-has-meta-p ty)))
    (_ nil)))

(defun bt-zonked (l env tm)
  (let ((z (bt-zonk l env tm)))
    (when (and bt-todos (consp (bt-unbox bt-todos))) (signal 'bottega-todo-pending nil))
    (when (bt-has-meta-p z) (bt-oops "cannot infer the implicit arguments in ~s" (bt-term->sexp nil z)))
    z))

(defun bt-spine-of (tm)
  "→ (head . arguments)"
  (let ((args nil))
    (while (bt-tapp-p tm) (push (bt-tapp-arg tm) args) (setq tm (bt-tapp-fn tm)))
    (cons tm args)))

;;; --- TODO, as in Pie: a hole in a define's body ---

(defun bt-fits (thunk)
  "Whether THUNK elaborates, leaving no trace."
  (let ((levels (bt-levels-snapshot)) (metas (bt-metas-snapshot)))
    (prog1 (condition-case nil (progn (funcall thunk) t)
             (bottega-unify-failure nil) (bottega-error nil))
      (bt-levels-restore levels)
      (bt-metas-restore metas))))

(defun bt-todo-hole (c ty)
  (when bt-goal-probe (signal 'bottega-goal-found (list c ty)))
  (unless bt-todos (bt-oops "TODO goes in the body of a define"))
  (let ((p bt-here))
    (bt-set-box bt-todos (cons (lambda () (bt-todo-message p c ty)) (bt-unbox bt-todos)))
    (bt-timeta (bt-new-meta 'TODO nil))))

(defun bt-todo-message (p c ty)
  (let* ((l (bt-ctx-level c)) (names (bt-ctx-names c))
         (hypotheses
          (cl-loop for i downfrom (1- l) to 0
                   unless (string-prefix-p "%" (symbol-name (nth i names)))
                   collect (bt-format "  ~a : ~s" (nth i names)
                                      (bt-term->sexp (nthcdr (1+ i) names) (bt-reify (- l i 1) (nth i (bt-ctx-types c)))))))
         (definitions
          (mapcar (lambda (d) (bt-format "  ~a = ~s : ~s" (car d) (bt-show c (cadr d)) (bt-show c (caddr d))))
                  (reverse (bt-ctx-defs c)))))
    (concat (if p (concat (bt-srcloc-string p) ": ") "")
            "TODO"
            (mapconcat (lambda (h) (concat "\n" h)) (append hypotheses definitions) "")
            "\n  ──────────\n  "
            (bt-format "~s" (bt-show c ty)))))

(defun bt-flush-todos ()
  (let ((messages (mapcar #'funcall (reverse (bt-unbox bt-todos)))))
    (when messages (signal 'bottega-error (list (string-join messages "\n") nil)))))

(provide 'bottega-elab)

;; Local Variables:
;; byte-compile-warnings: (not docstrings)
;; read-symbol-shorthands: (("bt-" . "bottega--"))
;; End:
;;; bottega-elab.el ends here
