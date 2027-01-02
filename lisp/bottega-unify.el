;;; bottega-unify.el --- unification, and the kernel  -*- lexical-binding: t -*-

;; Copyright (C) 2026 Alvise Vitturi
;; SPDX-License-Identifier: LGPL-3.0-or-later

;;; Commentary:
;; Unification, and the kernel. Unification of values at level l: without metavariables it is the
;; kernel's conversion check. Metavariables are solved by Miller pattern unification. The kernel
;; rechecks every elaborated term. It does not see the clauses of a define: what is unified for
;; their patterns is trusted as it is, with the checks of bottega-define.el.

;;; Code:

(require 'bottega-eval)

;;; --- the indices of a pattern ---

;; To check a term, unification may guess: ?M := V because (f ?M) is (f V) is a good guess, and the
;; kernel looks at the term again. Nobody looks again at a pattern: there, that two indices differ
;; is a case left out, and what a variable becomes is a fact. So only what is injective is taken
;; apart, constructors and the names of types. Of a function that is stuck, or of the body of one, it
;; is known that equal arguments give equal values, and nothing else: (f 0) and (f 1) may be the same.

(defvar bt-inverting nil "Whether the two sides are the indices of a pattern.")
(defvar bt-frozen nil "Whether metavariables stay as they are.")

(defun bt-unify-indices (a b)
  (let ((bt-inverting t)) (bt-unify 0 a b)))

(defun bt-unify-within (thunk)
  "THUNK unifies what is inside a function: of the indices of a pattern, it only says if they are the same."
  (if (not bt-inverting)
      (funcall thunk)
    (condition-case nil (let ((bt-frozen t)) (funcall thunk))
      (bottega-unify-failure (bt-fail-unify 'stuck)))))

(defun bt-injective-p (n)
  (or (bt-constructor-p n) (bt-global-kind-p n 'data)))

;;; --- unification ---

(defun bt-unify (l a b)
  (unless (bt-same-value-p a b) (bt-unify-forced l a b)))

(defun bt-same-spine-p (s1 s2)
  (and (= (length s1) (length s2))
       (cl-every (lambda (x y) (and (eq (cdr x) (cdr y)) (bt-same-value-p (car x) (car y)))) s1 s2)))

(defun bt-same-value-p (a b)
  "Equal as they are, without computing anything."
  (pcase a
    (`[vnum ,n] (pcase b (`[vnum ,m] (= n m))))
    (`[vstr ,s] (pcase b (`[vstr ,u] (string= s u))))
    (`[vrigid ,x ,s1] (pcase b (`[vrigid ,y ,s2] (and (= x y) (bt-same-spine-p s1 s2)))))
    (`[vglob ,n ,s1 ,_] (pcase b (`[vglob ,m ,s2 ,_] (and (eq n m) (bt-same-spine-p s1 s2)))))))

(defun bt-unify-forced (l a b)
  (let ((fa (bt-force-metas a)) (fb (bt-force-metas b)))
    (cond ((and (bt-vflex-p fa) (bt-vflex-p fb) (eql (bt-vflex-meta fa) (bt-vflex-meta fb))) (bt-unify-computed l a b))
          ((and (bt-vflex-p fa) (not (bt-vflex-p fb)))
           (bt-solve-as-written l (bt-vflex-meta fa) (bt-vflex-spine fa) fb (lambda () (bt-unify-computed l a b))))
          ((and (bt-vflex-p fb) (not (bt-vflex-p fa)))
           (bt-solve-as-written l (bt-vflex-meta fb) (bt-vflex-spine fb) fa (lambda () (bt-unify-computed l a b))))
          (t (bt-unify-computed l a b)))))

(defun bt-solve-as-written (l m sp v otherwise)
  "?M := V as it is, without computing it; only if that is out of scope, OTHERWISE."
  (condition-case err
      (bt-solve l m sp v)
    (bottega-unify-failure
     (if (memq (cadr err) '(scope occurs)) (funcall otherwise) (signal (car err) (cdr err))))))

(defun bt-unify-computed (l a b)
  (let ((a (bt-force a)) (b (bt-force b)))
    (cond
     ;; η for functions: compare the bodies on a fresh variable
     ((or (bt-vlam-p a) (bt-vlam-p b))
      (let ((i (bt-vlam-vis (if (bt-vlam-p a) a b))))
        (bt-unify-within
         (lambda () (bt-unify (1+ l) (bt-apply-value a (bt-vvar l) i) (bt-apply-value b (bt-vvar l) i))))))
     ((and (bt-vpi-p a) (bt-vpi-p b) (eq (bt-vpi-vis a) (bt-vpi-vis b)))
      (bt-unify l (bt-vpi-dom a) (bt-vpi-dom b))
      (bt-unify-within
       (lambda () (bt-unify (1+ l) (bt-pi-codomain a (bt-vvar l)) (bt-pi-codomain b (bt-vvar l))))))
     ((and (bt-vtype-p a) (bt-vtype-p b))
      (unless (bt-level= (bt-vtype-level a) (bt-vtype-level b)) (bt-fail-unify 'mismatch)))
     ((and (bt-vstr-p a) (bt-vstr-p b))
      (unless (string= (bt-vstr-s a) (bt-vstr-s b)) (bt-fail-unify 'conflict)))
     ((and (bt-vrigid-p a) (bt-vrigid-p b) (= (bt-vrigid-level a) (bt-vrigid-level b)))
      (bt-unify-within (lambda () (bt-unify-spines l (bt-vrigid-spine a) (bt-vrigid-spine b)))))
     ((and (bt-vglob-p a) (bt-vglob-p b))
      (let ((n (bt-vglob-name a)) (m (bt-vglob-name b)))
        (cond ((and (eq n m) (bt-injective-p n)) (bt-unify-spines l (bt-vglob-spine a) (bt-vglob-spine b)))
              ((eq n m) (bt-unify-within (lambda () (bt-unify-spines l (bt-vglob-spine a) (bt-vglob-spine b)))))
              ((and (bt-constructor-p n) (bt-constructor-p m)) (bt-fail-unify 'conflict))
              (t (bt-fail-unify 'mismatch)))))
     ((and (bt-vflex-p a) (bt-vflex-p b) (eql (bt-vflex-meta a) (bt-vflex-meta b)))
      (bt-unify-within (lambda () (bt-unify-spines l (bt-vflex-spine a) (bt-vflex-spine b)))))
     ;; flex-flex: solve the one with the longer spine, so the other stays in its scope
     ((and (bt-vflex-p a) (bt-vflex-p b) (< (length (bt-vflex-spine a)) (length (bt-vflex-spine b))))
      (bt-solve l (bt-vflex-meta b) (bt-vflex-spine b) a))
     ((bt-vflex-p a) (bt-solve l (bt-vflex-meta a) (bt-vflex-spine a) b))
     ((bt-vflex-p b) (bt-solve l (bt-vflex-meta b) (bt-vflex-spine b) a))
     ((and (bt-vnum-p a) (bt-vnum-p b)) (unless (= (bt-vnum-n a) (bt-vnum-n b)) (bt-fail-unify 'conflict)))
     ((bt-vnum-p a) (bt-unify-numeral l (bt-vnum-n a) b))
     ((bt-vnum-p b) (bt-unify-numeral l (bt-vnum-n b) a))
     (t (bt-fail-unify 'mismatch)))))

(defun bt-subtype (l a b)
  "A is a B: as unify, but a universe is in every higher one (cumulativity)."
  (let ((a (bt-force a)) (b (bt-force b)))
    (cond ((and (bt-vtype-p a) (bt-vtype-p b))
           (unless (bt-level<= (bt-vtype-level a) (bt-vtype-level b)) (bt-fail-unify 'mismatch)))
          ((and (bt-vpi-p a) (bt-vpi-p b) (eq (bt-vpi-vis a) (bt-vpi-vis b)))
           (bt-unify l (bt-vpi-dom a) (bt-vpi-dom b))
           (bt-subtype (1+ l) (bt-pi-codomain a (bt-vvar l)) (bt-pi-codomain b (bt-vvar l))))
          (t (bt-unify l a b)))))

(defun bt-unify-numeral (l n v)
  (pcase v
    (`[vglob ,k ((,x . ,_)) ,_]
     (cond ((bt-builtin-is k 'suc) (if (= n 0) (bt-fail-unify 'conflict) (bt-unify l (bt-vnum (1- n)) x)))
           ((bt-constructor-p k) (bt-fail-unify 'conflict))
           (t (bt-fail-unify 'mismatch))))
    (`[vglob ,k ,_ ,_] (if (bt-constructor-p k) (bt-fail-unify 'conflict) (bt-fail-unify 'mismatch)))
    (_ (bt-fail-unify 'mismatch))))

(defun bt-unify-spines (l s1 s2)
  (unless (= (length s1) (length s2)) (bt-fail-unify 'mismatch))
  (cl-mapc (lambda (x y) (bt-unify l (car x) (car y))) s1 s2))

(defun bt-solve (l m sp rhs)
  "?M applied to SP equals RHS: ?M := λ x1 … xn. RHS, renamed into the λs' scope."
  (when bt-frozen (bt-fail-unify 'stuck))
  (let ((body (bt-rename m (length sp) l (bt-invert sp) rhs)))
    (dolist (a (reverse sp)) (setq body (bt-tlam 'x (cdr a) body)))
    (bt-solve-meta m (bt-evaluate nil body))))

(defun bt-invert (sp)
  "The spine must be distinct bound variables: → renaming, level in the context → in the solution."
  (let ((ren nil) (k 0))
    (dolist (a sp ren)
      (pcase (bt-force (car a))
        ((and `[vrigid ,x nil] (guard (not (assq x ren)))) (push (cons x k) ren))
        (_ (bt-fail-unify 'stuck)))
      (setq k (1+ k)))))

(defun bt-rename (m dom cod ren v)
  "V into the solution's scope, nothing computed on the way."
  (cl-flet ((spine (head sp) (dolist (a sp head) (setq head (bt-tapp head (bt-rename m dom cod ren (car a)) (cdr a)))))
            (under (f) (bt-rename m (1+ dom) (1+ cod) (cons (cons cod dom) ren) (funcall f (bt-vvar cod)))))
    (pcase (bt-force-metas v)
      (`[vflex ,m2 ,sp] (if (eql m2 m) (bt-fail-unify 'occurs) (spine (bt-tmeta m2) sp)))
      (`[vrigid ,x ,sp] (let ((p (assq x ren)))
                          (if p (spine (bt-tvar (- dom (cdr p) 1)) sp) (bt-fail-unify 'scope))))
      (`[vglob ,n ,sp ,_] (spine (bt-tglob n) sp))
      ((and f `[vlam ,x ,i ,_ ,_]) (bt-tlam x i (under (lambda (y) (bt-apply-value f y i)))))
      ((and p `[vpi ,x ,i ,a ,_ ,_]) (bt-tpi x i (bt-rename m dom cod ren a) (under (lambda (y) (bt-pi-codomain p y)))))
      (`[vtype ,n] (bt-ttype n))
      (`[vstr ,s] (bt-tstr s))
      (`[vnum ,n] (bt-tnum n)))))

;;; --- the kernel: Π and Type, stratified universes ---

(defun bt-kernel-infer (env types l tm)
  (pcase tm
    (`[tvar ,i] (nth i types))
    (`[tglob ,n] (if (bt-lookup n) (bt-instance-type n tm) (bt-oops "kernel: ~a does not exist" n)))
    (`[ttype ,n] (bt-vtype (bt-level-succ n)))
    (`[tstr ,_] (if (bt-builtin 'string) (bt-vglob (bt-builtin 'string) nil) (bt-oops "kernel: no String")))
    (`[tnum ,_] (bt-vglob (bt-builtin 'nat) nil))
    (`[tann ,e ,ty] (bt-kernel-level (bt-kernel-infer env types l ty))
                    (let ((v (bt-evaluate env ty))) (bt-kernel-check env types l e v) v))
    (`[tpi ,_ ,_ ,a ,b]
     (let* ((la (bt-kernel-level (bt-kernel-infer env types l a)))
            (lb (bt-kernel-level (bt-kernel-infer (cons (bt-vvar l) env) (cons (bt-evaluate env a) types) (1+ l) b))))
       (bt-vtype (bt-level-max la lb))))
    (`[tapp ,f ,u ,i]
     (let ((p (bt-force (bt-kernel-infer env types l f))))
       (if (and (bt-vpi-p p) (eq (bt-vpi-vis p) i))
           (progn (bt-kernel-check env types l u (bt-vpi-dom p))
                  (bt-pi-codomain p (bt-evaluate env u)))
         (bt-oops "kernel: ill-typed application"))))
    (_ (bt-oops "kernel: term not inferable ~s" tm))))

(defun bt-kernel-check (env types l tm ty)
  (let ((p (bt-force ty)))
    (if (and (bt-tlam-p tm) (bt-vpi-p p) (eq (bt-tlam-vis tm) (bt-vpi-vis p)))
        (bt-kernel-check (cons (bt-vvar l) env) (cons (bt-vpi-dom p) types) (1+ l) (bt-tlam-body tm)
                         (bt-pi-codomain p (bt-vvar l)))
      (condition-case nil
          (bt-subtype l (bt-kernel-infer env types l tm) p)
        (bottega-unify-failure (bt-oops "kernel: wrong type"))))))

(defun bt-kernel-level (ty)
  (pcase (bt-force ty)
    (`[vtype ,n] n)
    (_ (bt-oops "kernel: expected a type"))))

(defun bt-kernel-type-level (tm) (bt-kernel-level (bt-kernel-infer nil nil 0 tm)))

(provide 'bottega-unify)

;; Local Variables:
;; byte-compile-warnings: (not docstrings)
;; read-symbol-shorthands: (("bt-" . "bottega--"))
;; End:
;;; bottega-unify.el ends here
