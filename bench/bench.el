;;; bench.el --- the code of the clauses beside that of the judged terms  -*- lexical-binding: t -*-

;; Copyright (C) 2026 Alvise Vitturi
;; SPDX-License-Identifier: LGPL-3.0-or-later

;;; Commentary:
;; make bench SIGILLO=../sigillo
;;
;; First how long it takes to check: Bottega alone, and Sigillo after it.  Then how long the
;; compiled code runs, for each function of bench.bottega: the clauses, the judged terms, and the
;; judged terms without the arithmetic of Emacs.  The three have to give the same value.  A time is
;; the least of several runs, without garbage collection, in milliseconds.

;;; Code:

(require 'benchmark)
(require 'bytecomp)
(require 'bottega-sigillo-elisp)

(defconst bottega-bench-directory (file-name-directory (or load-file-name buffer-file-name)))

(defun bottega-bench-file (name) (expand-file-name name bottega-bench-directory))

(defun bottega-bench-time (repeat thunk)
  "The least time that THUNK, called REPEAT times, takes on one call, in milliseconds."
  (seq-min (seq-map (lambda (_)
                      (garbage-collect)
                      (let ((gc-cons-threshold most-positive-fixnum))
                        (/ (* 1000 (car (benchmark-call thunk repeat))) repeat)))
                    (number-sequence 1 7))))

(defun bottega-bench-define (feature defuns)
  "Compile DEFUNS, of FEATURE, and define them."
  (ignore feature)
  (let ((byte-compile-warnings nil))
    (seq-do (lambda (form)
              (fset (cadr form) (byte-compile (bottega--el-real `(lambda ,@(cddr form))))))
            defuns)))

(defun bottega-bench-checking (path)
  "How long the module at PATH takes: (BOTTEGA SIGILLO), its own names and what it stands on."
  (let ((forms (bottega--read-module-forms path)) (path (bottega--normal path)))
    (list (bottega-bench-time 1 (lambda ()
                                  (let ((bottega--worlds nil))
                                    (bottega-with-checked path forms nil))))
          (cdr (bottega-with-checked path forms
                 (bottega-bench-time 1 #'bottega-sigillo-judge-all))))))

(defun bottega-bench-cases ()
  "What is run: each (NAME REPEAT ARGUMENT ...)."
  (let ((numbers (seq-map (lambda (n) (% (* n 7919) 1009)) (number-sequence 1 400))))
    `((sum 200 ,numbers)
      (rev-onto 200 ,numbers nil)
      (sorted 5 ,numbers)
      (grow 20 10)
      (weight 20 ,(funcall 'clauses-grow 10))
      (mapped 100 ,numbers)
      (joined 100 ,numbers)
      (arithmetic 100000 25 30)
      (compared 100000 300 300))))

(defun bottega-bench ()
  "Print the times."
  (bottega-sigillo-available-p)
  (princ "checking, ms                                  Bottega   Sigillo\n")
  (seq-do (lambda (name)
            (princ (apply #'format "  %-42s %8.0f  %8.0f\n" name
                          (bottega-bench-checking (bottega-bench-file name)))))
          '("../bottega/lib/prelude.bottega" "bench.bottega" "../book/04-recursion.bottega"
            "../book/09-proofs-as-programs.bottega" "../tests/esempi.bottega"))
  (let ((path (bottega-bench-file "bench.bottega")) (max-lisp-eval-depth 100000))
    (bottega-bench-define "clauses"
                          (cdr (cdr (bottega-with-checked (bottega--normal path) (bottega--read-module-forms path)
                                      (bottega--module-forms (bottega--read-module-forms path) "clauses")))))
    (bottega-bench-define "judged" (cddr (bottega-sigillo-module path "judged")))
    (let ((bottega-sigillo-accelerate nil))
      (bottega-bench-define "unary" (cddr (bottega-sigillo-module path "unary"))))
    (princ "running, ms            clauses    judged   judged/clauses     unary\n")
    (seq-do (pcase-lambda (`(,name ,repeat . ,arguments))
              (let* ((functions (seq-map (lambda (feature) (intern (format "%s-%s" feature name)))
                                         '("clauses" "judged" "unary")))
                     (values (seq-map (lambda (function) (apply function arguments)) functions))
                     (times (seq-map (lambda (function)
                                       (bottega-bench-time repeat (lambda () (apply function arguments))))
                                     functions)))
                (unless (= (length (seq-uniq values)) 1) (error "%s: the three do not agree" name))
                (princ (format "  %-16s %10.4f %10.4f %12.2f %14.4f\n" name (nth 0 times) (nth 1 times)
                               (/ (nth 1 times) (nth 0 times)) (nth 2 times)))))
            (bottega-bench-cases))))

(provide 'bottega-bench)
;;; bench.el ends here
