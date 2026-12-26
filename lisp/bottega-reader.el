;;; bottega-reader.el --- reading bottega, with positions  -*- lexical-binding: t -*-

;; Copyright (C) 2026 Alvise Vitturi
;; SPDX-License-Identifier: LGPL-3.0-or-later

;;; Commentary:
;; The reader, for what bottega writes: lists in ( ) or [ ], strings, numbers,
;; symbols, #:keywords, comments (; #| |# #;). Every datum comes with its position, so that an
;; error stops at its line and column, as a compiler says it. Emacs's own reader cannot do this: it
;; gives no positions, and it reads nil, ?x and #:x as something else.

;;; Code:

(require 'bottega-term)

(define-error 'bottega-read-error "bottega: cannot read" 'bottega-error)

(defvar bt-r-text nil)
(defvar bt-r-i 0)
(defvar bt-r-line 1)
(defvar bt-r-bol 0)                     ; the index where the current line begins
(defvar bt-r-source nil)
(defvar bt-r-base 0)                    ; positions are counted from the start of the file

(defun bt-r-peek () (and (< bt-r-i (length bt-r-text)) (aref bt-r-text bt-r-i)))
(defun bt-r-next ()
  (let ((c (aref bt-r-text bt-r-i)))
    (setq bt-r-i (1+ bt-r-i))
    (when (eq c ?\n) (setq bt-r-line (1+ bt-r-line) bt-r-bol bt-r-i))
    c))

(defun bt-r-loc (start-i start-line start-bol)
  (bt-srcloc bt-r-source start-line (- start-i start-bol) (+ bt-r-base start-i 1) (- bt-r-i start-i)))

(defun bt-r-fail (fmt &rest args)
  (let ((where (format "%s:%s:%s" bt-r-source bt-r-line (- bt-r-i bt-r-bol))))
    (signal 'bottega-read-error
            (list (concat where ": " (apply #'format fmt args))
                  (bt-srcloc bt-r-source bt-r-line (- bt-r-i bt-r-bol) (+ bt-r-base bt-r-i 1) 1)))))

(defun bt-r-delimiter-p (c)
  (or (null c) (memq c '(?\s ?\t ?\n ?\r ?\f ?\( ?\) ?\[ ?\] ?\{ ?\} ?\" ?\; ?' ?` ?,))))

(defun bt-r-skip ()
  "Skips whitespace and comments."
  (let ((go t))
    (while go
      (let ((c (bt-r-peek)))
        (cond ((null c) (setq go nil))
              ((memq c '(?\s ?\t ?\n ?\r ?\f)) (bt-r-next))
              ((eq c ?\;) (while (and (bt-r-peek) (not (eq (bt-r-peek) ?\n))) (bt-r-next)))
              ((and (eq c ?#) (eq (bt-r-peek2) ?|))
               (bt-r-next) (bt-r-next)
               (let ((depth 1))
                 (while (> depth 0)
                   (cond ((null (bt-r-peek)) (bt-r-fail "unterminated #| comment"))
                         ((and (eq (bt-r-peek) ?|) (eq (bt-r-peek2) ?#)) (bt-r-next) (bt-r-next) (setq depth (1- depth)))
                         ((and (eq (bt-r-peek) ?#) (eq (bt-r-peek2) ?|)) (bt-r-next) (bt-r-next) (setq depth (1+ depth)))
                         (t (bt-r-next))))))
              ((and (eq c ?#) (eq (bt-r-peek2) ?\;)) (bt-r-next) (bt-r-next) (bt-r-datum))
              (t (setq go nil)))))))

(defun bt-r-peek2 () (and (< (1+ bt-r-i) (length bt-r-text)) (aref bt-r-text (1+ bt-r-i))))

(defun bt-r-datum ()
  "The next datum, as syntax; nil at the end."
  (bt-r-skip)
  (let ((c (bt-r-peek)) (i bt-r-i) (line bt-r-line) (bol bt-r-bol))
    (cond
     ((null c) nil)
     ((memq c '(?\( ?\[))
      (bt-r-next)
      (let ((close (if (eq c ?\() ?\) ?\])) (items nil))
        (while (progn (bt-r-skip) (not (eq (bt-r-peek) close)))
          (unless (bt-r-peek) (bt-r-fail "expected a `%c' to close the `%c'" close c))
          (when (memq (bt-r-peek) '(?\) ?\])) (bt-r-fail "unexpected `%c'" (bt-r-peek)))
          (push (bt-r-datum) items))
        (bt-r-next)
        (bt-stx (nreverse items) (bt-r-loc i line bol))))
     ((memq c '(?\) ?\])) (bt-r-fail "unexpected `%c'" c))
     ((eq c ?\") (bt-r-next) (let ((s (bt-r-string))) (bt-stx s (bt-r-loc i line bol))))
     ((eq c ?') (bt-r-next)
      (let ((d (bt-r-datum)))
        (bt-stx (list (bt-stx 'quote (bt-r-loc i line bol)) d) (bt-r-loc i line bol))))
     ((and (eq c ?#) (eq (bt-r-peek2) ?:))
      (bt-r-next) (bt-r-next)
      (let ((name (bt-r-token)))
        (bt-stx (bt-keyword name) (bt-r-loc i line bol))))
     (t
      (let ((tok (bt-r-token)))
        (when (string= tok "") (bt-r-fail "unexpected `%c'" c))
        (when (string-prefix-p "#" tok) (bt-r-fail "bad syntax `%s'" tok))
        (bt-stx (cond ((string-match-p "\\`[+-]?[0-9]+\\'" tok) (string-to-number tok))
                      ((string-match-p "\\`[+-]?\\([0-9]+\\.[0-9]*\\|\\.[0-9]+\\)\\'" tok) (string-to-number tok))
                      (t (bt-intern tok)))
                (bt-r-loc i line bol)))))))

(defun bt-r-token ()
  (let ((start bt-r-i))
    (while (not (bt-r-delimiter-p (bt-r-peek))) (bt-r-next))
    (substring bt-r-text start bt-r-i)))

(defun bt-r-string ()
  (let ((out nil) (done nil))
    (while (not done)
      (let ((c (bt-r-peek)))
        (cond ((null c) (bt-r-fail "unterminated string"))
              ((eq c ?\") (bt-r-next) (setq done t))
              ((eq c ?\\)
               (bt-r-next)
               (let ((e (bt-r-next)))
                 (push (pcase e
                         (?n ?\n) (?t ?\t) (?r ?\r) (?a 7) (?b 8) (?v 11) (?f 12) (?e 27) (?0 0)
                         (?\" ?\") (?\\ ?\\) (?' ?')
                         ((or ?u ?x)
                          (let ((start bt-r-i))
                            (while (and (bt-r-peek) (< (- bt-r-i start) (if (eq e ?u) 4 2))
                                        (string-match-p "[0-9a-fA-F]" (string (bt-r-peek))))
                              (bt-r-next))
                            (string-to-number (substring bt-r-text start bt-r-i) 16)))
                         (?\n nil)
                         (_ (bt-r-fail "unknown escape \\%c" e)))
                       out)))
              (t (push (bt-r-next) out)))))
    (apply #'string (delq nil (nreverse out)))))

(defun bottega-read-forms (text source &optional start)
  "The forms of TEXT, as syntax, from index START (0); SOURCE names it in positions."
  (let ((bt-r-text text) (bt-r-i (or start 0)) (bt-r-line 1) (bt-r-bol 0)
        (bt-r-source source) (bt-r-base 0) (forms nil))
    ;; the lines before start
    (let ((j 0))
      (while (< j bt-r-i)
        (when (eq (aref text j) ?\n) (setq bt-r-line (1+ bt-r-line) bt-r-bol (1+ j)))
        (setq j (1+ j))))
    (let (d)
      (while (setq d (bt-r-datum)) (push d forms)))
    (nreverse forms)))

(defun bottega-module-text-start (text)
  "Where a module's forms begin: after its #lang line, if it has one."
  (if (string-match "\\`#lang bottega[ \t]*\\(?:\n\\|\\'\\)" text) (match-end 0) 0))

(provide 'bottega-reader)

;; Local Variables:
;; byte-compile-warnings: (not docstrings)
;; read-symbol-shorthands: (("bt-" . "bottega--"))
;; End:
;;; bottega-reader.el ends here
