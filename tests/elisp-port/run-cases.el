;;; run-cases.el --- tests/core.rkt's accepts and rejects, run by the Emacs Lisp checker  -*- lexical-binding: t -*-
(require 'bottega)
(defun cases-check (src)
  "nil if SRC checks, else the message."
  (condition-case err (progn (bottega-check-string src) nil)
    (bottega-error (cadr err))
    (error (format "CRASH %S" err))))
(let ((pass 0) (fail 0))
  (with-temp-buffer
    (insert-file-contents (car command-line-args-left))
    (goto-char (point-min))
    (while (not (eobp))
      (let* ((c (read (current-buffer))) (kind (car c)) (src (cadr c)) (msg (cases-check src)))
        (if (if (equal kind "accepts") (null msg) (and msg (string-search (caddr c) msg)))
            (setq pass (1+ pass))
          (setq fail (1+ fail))
          (princ (format "FAIL %s\n%s\n  expected: %s\n  got:      %s\n\n" kind src (caddr c) msg))))
      (skip-chars-forward " \n")))
  (princ (format "%d passed, %d failed\n" pass fail)))
