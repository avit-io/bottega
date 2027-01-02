;;; bottega-eval.el --- evaluation, normalization by evaluation  -*- lexical-binding: t -*-

;; Copyright (C) 2026 Alvise Vitturi
;; SPDX-License-Identifier: LGPL-3.0-or-later

;;; Commentary:
;; Evaluation, and the primitives. A define applied is a vglob, unfolded by force when its head
;; is needed (lazy δ), and what force computed is remembered for that very value.

;;; Code:

(require 'bottega-level)

(defun bt-fail-unify (kind) (signal 'bottega-unify-failure (list kind)))

;;; --- primitives: the text functions, on literals only. Trusted, like the kernel ---
;; Each is a function of its arguments: what Emacs lets one set (case-fold-search) must not change
;; it, or a define would have two values, and between the two there is a proof of ⊥.

(defconst bt-primitives
  `((%concat 2 ,#'concat)
    (%show 1 ,#'number-to-string)
    (%contains\? 2 ,(lambda (a b) (and (string-search b a) t)))
    (%distinct\? 2 ,(lambda (a b) (not (string= a b))))
    (%string-length 1 ,#'length)
    (%substring 3 ,(lambda (s a b) (let* ((n (length s)) (a (min a n))) (substring s a (max a (min b n))))))
    (%split 2 ,(lambda (s sep) (let ((case-fold-search nil)) (split-string s (regexp-quote sep)))))))

;;; --- evaluation ---

(defun bt-evaluate (env tm)
  (pcase tm
    (`[tvar ,i] (nth i env))
    (`[tglob ,n] (bt-reduce n nil))
    (`[tapp ,f ,u ,i] (bt-apply-value (bt-evaluate env f) (bt-evaluate env u) i))
    (`[tlam ,x ,i ,body] (bt-vlam x i env body))
    (`[tpi ,x ,i ,a ,b] (bt-vpi x i (bt-evaluate env a) env b))
    (`[ttype ,n] (bt-vtype n))
    (`[tstr ,s] (bt-vstr s))
    (`[tnum ,n] (bt-vnum n))
    (`[tann ,e ,_] (bt-evaluate env e))
    (`[tmeta ,m] (bt-meta-value m))
    (`[timeta ,m] (let ((f (bt-meta-value m)))
                    (dolist (v (reverse env) f) (setq f (bt-apply-value f v 'e)))))
    (_ (error "bottega: not a term: %S" tm))))

(defun bt-meta-value (m) (or (bt-meta-solution m) (bt-vflex m nil)))

(defun bt-instance-type (n &optional use)
  "The type of the global N at this use: its level variables renamed afresh.
USE is the term, if the renaming is to be kept (`bt-uses')."
  (let ((s (gethash n bt-schemes)))
    (if s
        (let ((ren (bt-instantiate-scheme (car s) (cadr s))))
          (when (and use bt-used) (bt-set-box bt-used (cons (cons use ren) (bt-unbox bt-used))))
          (bt-evaluate nil (bt-rename-levels (caddr s) ren)))
      (bt-global-type (bt-lookup n)))))

(defsubst bt-pi-codomain (v u)
  (bt-evaluate (cons u (bt-vpi-env v)) (bt-vpi-cod v)))

(defun bt-apply-value (f u i)
  (pcase f
    (`[vlam ,_ ,_ ,env ,body] (bt-evaluate (cons u env) body))
    (`[vflex ,m ,sp] (bt-vflex m (append sp (list (cons u i)))))
    (`[vrigid ,l ,sp] (bt-vrigid l (append sp (list (cons u i)))))
    (`[vglob ,n ,sp ,_] (bt-reduce n (append sp (list (cons u i)))))
    (_ (bt-fail-unify 'mismatch))))

(defun bt-apply-spine (f sp)
  (dolist (a sp f) (setq f (bt-apply-value f (car a) (cdr a)))))

(defun bt-force (v)
  "Unfolds solved metavariables and reducible globals at the head."
  (pcase v
    (`[vflex ,m ,sp] (let ((s (bt-meta-solution m))) (if s (bt-force (bt-apply-spine s sp)) v)))
    (`[vglob ,_ ,_ ,_] (let ((r (bt-remembered v t)))
                      (if r (bt-force r) (bt-numeral v))))
    (_ v)))

;; What a stuck global reduces to is remembered for that very value, until what computing reads
;; changes, and for one mode of unfolding and of acceleration.
(defvar bt-accelerate t)

(defun bt-remembered (v unfold-arithmetic)
  "What the stuck global V reduces to, or nil; computed once."
  (let* ((key (+ (* 4 bt-generation) (if unfold-arithmetic 2 0) (if bt-accelerate 1 0)))
         (known (bt-vglob-memo v))
         (hit (and known (assq key known))))
    (if hit
        (cdr hit)
      (let ((r (bt-try-reduce (bt-vglob-name v) (bt-vglob-spine v) unfold-arithmetic)))
        (bt-set-vglob-memo v (cons (cons key r) known))
        r))))

(defun bt-force-metas (v)
  (pcase v
    (`[vflex ,m ,sp] (let ((s (bt-meta-solution m))) (if s (bt-force-metas (bt-apply-spine s sp)) v)))
    (_ v)))

(defun bt-force-lazily (v)
  "As force, but arithmetic on what is not known stays as it is."
  (pcase v
    (`[vflex ,m ,sp] (let ((s (bt-meta-solution m))) (if s (bt-force-lazily (bt-apply-spine s sp)) v)))
    (`[vglob ,_ ,_ ,_] (let ((r (bt-remembered v nil)))
                      (if r (bt-force-lazily r) (bt-numeral v))))
    (_ v)))

(defun bt-numeral (v)
  "zero and add1 of a number become numbers."
  (pcase v
    (`[vglob ,n nil ,_] (if (bt-builtin-is n 'zero) (bt-vnum 0) v))
    (`[vglob ,n ((,x . ,_)) ,_]
     (if (bt-builtin-is n 'suc)
         (pcase (bt-force x) (`[vnum ,k] (bt-vnum (1+ k))) (_ v))
       v))
    (_ v)))

;;; --- reduction of globals ---

(defun bt-reduce (n sp)
  (let ((g (bt-lookup n)))
    (or (and (eq (bt-global-kind g) 'extern) (bt-primitive n sp))
        (and (bt-global-info g) (bt-accelerated n sp))
        (bt-vglob n sp))))

(defconst bt-fast-operations
  `((plus 2 ,#'+) (monus 2 ,(lambda (a b) (max 0 (- a b)))) (times 2 ,#'*)
    (leq\? 2 ,#'<=) (lt\? 2 ,#'<) (nat-eq\? 2 ,#'=)))

(defun bt-arithmetic-p (n) (and bt-accelerate (assq (bt-builtin-key n) bt-fast-operations) t))

(defun bt-try-reduce (n sp unfold-arithmetic)
  (let ((g (bt-lookup n)))
    (pcase (bt-global-kind g)
      ('def (and (bt-global-info g)
                 (or (bt-accelerated n sp)
                     (and (or unfold-arithmetic (not (bt-arithmetic-p n)))
                          (let* ((info (bt-global-info g)) (arity (car info)))
                            (and (>= (length sp) arity)
                                 (let ((r (bt-match-clauses (cdr info) (take arity sp))))
                                   (and r (bt-apply-spine r (nthcdr arity sp))))))))))
      ('extern (bt-primitive n sp))
      (_ nil))))

(defun bt-accelerated (n sp)
  (let ((op (and bt-accelerate (cdr (assq (bt-builtin-key n) bt-fast-operations)))))
    (and op (bt-compute op sp #'bt-vnum-p))))

(defun bt-primitive (n sp)
  (let* ((spec (car (bt-global-info (bt-lookup n))))
         (op (cdr (assq (car spec) bt-primitives))))
    (and op (bt-compute op sp (lambda (v) (or (bt-vstr-p v) (bt-vnum-p v)))))))

(defun bt-compute (op sp literal-p)
  (let ((args (mapcar (lambda (a) (bt-force-lazily (car a))) sp)))
    (and (= (length args) (car op))
         (let ((ok t)) (dolist (a args ok) (unless (funcall literal-p a) (setq ok nil))))
         (bt-literal-value (apply (cadr op) (mapcar (lambda (v) (aref v 1)) args))))))

(defun bt-literal-value (r)
  (cond ((stringp r) (bt-vstr r))
        ((numberp r) (bt-vnum r))
        ((consp r)                      ; a list of strings: (:: s … nil)
         (let* ((S (cons (bt-vglob (bt-builtin 'string) nil) 'i))
                (acc (bt-vglob (bt-builtin bt-nil) (list S))))
           (dolist (s (reverse r) acc)
             (setq acc (bt-vglob (bt-builtin 'cons) (list S (cons (bt-vstr s) 'e) (cons acc 'e)))))))
        (r (bt-vglob (bt-builtin 'true) nil))
        (t (bt-vglob (bt-builtin 'false) nil))))

;;; --- matching run-time clauses ---

(defun bt-match-clauses (clauses args)
  "The value of the first clause that matches, or nil if a pattern is stuck or none matches."
  (and clauses
       (let* ((c (car clauses)) (env (make-vector (bt-rt-clause-size c) nil)))
         (pcase (bt-match-all (bt-rt-clause-patterns c) (mapcar #'car args) env)
           ('yes (bt-evaluate (nreverse (append env nil)) (bt-rt-clause-body c)))
           ('no (bt-match-clauses (cdr clauses) args))
           (_ nil)))))

(defun bt-match-all (patterns values env)
  (let ((r 'yes))
    (while (and patterns (eq r 'yes))
      (setq r (bt-match-pattern (pop patterns) (pop values) env)))
    r))

(defun bt-match-pattern (p v env)
  "→ yes, no or stuck."
  (pcase p
    (`[pvar ,slot] (aset env slot v) 'yes)
    (`[pdot] 'yes)
    (`[pcon ,k ,args]
     (pcase (bt-force v)
       (`[vnum ,n] (cond ((and (bt-builtin-is k 'zero) (= n 0)) 'yes)
                         ((and (bt-builtin-is k 'suc) (> n 0)) (bt-match-pattern (car args) (bt-vnum (1- n)) env))
                         (t 'no)))
       (`[vglob ,c ,sp ,_] (if (bt-constructor-p c)
                            (if (eq c k) (bt-match-all args (mapcar #'car sp) env) 'no)
                          'stuck))
       (_ 'stuck)))))

;;; --- reification: values → terms in normal form, at level l ---

(defun bt-reify (l v &optional unfold)
  (let ((unfold (or unfold #'bt-force-lazily)))
    (cl-flet ((spine (head sp) (dolist (a sp head) (setq head (bt-tapp head (bt-reify l (car a) unfold) (cdr a))))))
      (pcase (funcall unfold v)
        (`[vflex ,m ,sp] (spine (bt-tmeta m) sp))
        (`[vrigid ,x ,sp] (spine (bt-tvar (- l x 1)) sp))
        (`[vglob ,n ,sp ,_] (spine (bt-tglob n) sp))
        ((and f `[vlam ,x ,i ,_ ,_]) (bt-tlam x i (bt-reify (1+ l) (bt-apply-value f (bt-vvar l) i) unfold)))
        ((and p `[vpi ,x ,i ,a ,_ ,_]) (bt-tpi x i (bt-reify l a unfold) (bt-reify (1+ l) (bt-pi-codomain p (bt-vvar l)) unfold)))
        (`[vtype ,n] (bt-ttype n))
        (`[vstr ,s] (bt-tstr s))
        (`[vnum ,n] (bt-tnum n))))))

;;; --- propositions ---

(defun bt-proposition-p (v &optional l)
  (let ((l (or l 0)))
    (pcase (bt-force v)
      (`[vglob ,n ,sp ,_]
       (cond ((memq (bt-builtin-key n) '(eq unit empty)) t)
             ((bt-prop-data-p n) t)
             ((and (bt-builtin-is n 'sigma) (= (length sp) 2))
              (and (bt-proposition-p (car (car sp)) l)
                   (bt-proposition-p (bt-apply-value (car (cadr sp)) (bt-vvar l) 'e) (1+ l))))
             (t nil)))
      ((and p (pred bt-vpi-p)) (bt-proposition-p (bt-pi-codomain p (bt-vvar l)) (1+ l)))
      (_ nil))))

(provide 'bottega-eval)

;; Local Variables:
;; byte-compile-warnings: (not docstrings)
;; read-symbol-shorthands: (("bt-" . "bottega--"))
;; End:
;;; bottega-eval.el ends here
