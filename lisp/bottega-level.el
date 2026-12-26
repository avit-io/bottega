;;; bottega-level.el --- universe levels  -*- lexical-binding: t -*-

;; Copyright (C) 2026 Alvise Vitturi
;; SPDX-License-Identifier: LGPL-3.0-or-later

;;; Commentary:
;; Universe levels. A level is a natural, or [lvar id k]: a variable plus k. A constraint x + k ≤ y + j
;; is kept as val(x) - val(y) ≤ j - k, in a graph y → ((x . c) …). The graph is alists, updated
;; by copying the path that changes, so that a snapshot is the graph itself. The graphs are small: one declaration's constraints.

;;; Code:

(require 'bottega-state)

(bt-defnode lvar id k)

(defsubst bt-atom (l) (if (bt-lvar-p l) (bt-lvar-id l) 'zero))
(defsubst bt-off (l) (if (bt-lvar-p l) (bt-lvar-k l) l))

(defun bt-fresh-level () (bt-lvar (bt-fresh-number) 0))
(defun bt-level-succ (l) (if (bt-lvar-p l) (bt-lvar (bt-lvar-id l) (1+ (bt-lvar-k l))) (1+ l)))

(defun bt-new-level-store () (bt-box nil))
(defvar bt-levels (bt-new-level-store))
(defun bt-levels-snapshot () (bt-unbox bt-levels))
(defun bt-levels-restore (s) (bt-set-box bt-levels s))

(defun bt-out-edges (g y) (cdr (assq y g)))

(defun bt-distances (g s)
  "Shortest distances from S (Bellman-Ford with a queue): a hash node → distance."
  (let ((dist (make-hash-table :test 'eql))
        (queued (make-hash-table :test 'eql))
        (queue (list s)) (tail nil))
    (setq tail queue)
    (puthash s 0 dist)
    (puthash s t queued)
    (cl-flet ((relax (x d)
                (when (< d (gethash x dist 1.0e+INF))
                  (puthash x d dist)
                  (unless (gethash x queued)
                    (puthash x t queued)
                    (let ((cell (list x)))
                      (if queue (setcdr tail cell) (setq queue cell))
                      (setq tail cell))))))
      (while queue
        (let* ((n (pop queue)) (d (gethash n dist)) (out (bt-out-edges g n)))
          (remhash n queued)
          (dolist (e out)
            (relax (car e) (+ d (if (and (eq (car e) 'zero) (not (eq n 'zero))) (min 0 (cdr e)) (cdr e)))))
          (unless (or (eq n 'zero) (assq 'zero out)) (relax 'zero d)))))
    dist))

(defun bt-edge (g x y) (let ((e (assq x (bt-out-edges g y)))) (if e (cdr e) 1.0e+INF)))
(defun bt-with-edge (g x y c)
  (let ((out (bt-out-edges g y)))
    (cons (cons y (cons (cons x c) (cl-remove x out :key #'car))) (cl-remove y g :key #'car))))

(defun bt-add (x y c &optional unchecked)
  "Adds val(X) - val(Y) ≤ C: nil, and the store unchanged, if that cannot hold."
  (let ((g (bt-unbox bt-levels)))
    (cond ((eql x y) (>= c 0))
          ((and (eq x 'zero) (>= c 0)) t)
          ((<= (bt-edge g x y) c) t)
          ((and (not unchecked) (< (+ (gethash y (bt-distances g x) 1.0e+INF) c) 0)) nil)
          (t (bt-set-box bt-levels (bt-with-edge g x y c)) t))))

(defun bt-level<= (a b) (bt-add (bt-atom a) (bt-atom b) (- (bt-off b) (bt-off a))))

(defun bt-level= (a b)
  (let ((s (bt-levels-snapshot)))
    (or (and (bt-level<= a b) (bt-level<= b a))
        (progn (bt-levels-restore s) nil))))

(defun bt-level-max (a b)
  (cond ((and (integerp a) (integerp b)) (max a b))
        ((and (eql (bt-atom a) (bt-atom b)) (<= (bt-off a) (bt-off b))) b)
        ((eql (bt-atom a) (bt-atom b)) a)
        ((and (integerp a) (<= a (bt-off b))) b)
        ((and (integerp b) (<= b (bt-off a))) a)
        (t (let ((m (bt-fresh-level))) (bt-level<= a m) (bt-level<= b m) m))))

;;; --- schemes ---

(defun bt-term-levels (tm)
  (let ((found nil))
    (named-let walk ((tm tm))
      (pcase tm
        (`[ttype [lvar ,id ,_]] (unless (memql id found) (push id found)))
        (`[tapp ,f ,u ,_] (walk f) (walk u))
        (`[tlam ,_ ,_ ,b] (walk b))
        (`[tpi ,_ ,_ ,a ,b] (walk a) (walk b))
        (`[tann ,e ,ty] (walk e) (walk ty))))
    (nreverse found)))

(defun bt-rename-levels (tm ren)
  (named-let walk ((tm tm))
    (pcase tm
      (`[ttype [lvar ,id ,k]] (bt-ttype (bt-lvar (gethash id ren id) k)))
      (`[tapp ,f ,u ,i] (bt-tapp (walk f) (walk u) i))
      (`[tlam ,x ,i ,b] (bt-tlam x i (walk b)))
      (`[tpi ,x ,i ,a ,b] (bt-tpi x i (walk a) (walk b)))
      (`[tann ,e ,ty] (bt-tann (walk e) (walk ty)))
      (_ tm))))

(defun bt-project (vs)
  "What the store says about the variables VS: constraints (x y c) among them and zero."
  (let* ((g (bt-unbox bt-levels)) (nodes (cons 'zero vs)) (out nil))
    (dolist (y nodes)
      (let ((dist (bt-distances g y)))
        (dolist (x nodes)
          (unless (eql x y)
            (let ((d (gethash x dist)))
              (when (and d (not (and (eq x 'zero) (>= d 0))))
                (push (list x y d) out)))))))
    (nreverse out)))

(defun bt-instantiate-scheme (vs constraints)
  "Fresh variables for VS, with the scheme's CONSTRAINTS: a hash id → fresh id."
  (let ((ren (make-hash-table :test 'eql)))
    (dolist (v vs) (puthash v (bt-fresh-number) ren))
    (dolist (c constraints)
      (cl-flet ((r (x) (if (eq x 'zero) x (gethash x ren))))
        (bt-add (r (car c)) (r (cadr c)) (caddr c) t)))
    ren))

(provide 'bottega-level)

;; Local Variables:
;; byte-compile-warnings: (not docstrings)
;; read-symbol-shorthands: (("bt-" . "bottega--"))
;; End:
;;; bottega-level.el ends here
