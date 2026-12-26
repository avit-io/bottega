;;; bottega.el --- a total language with dependent types, in Emacs  -*- lexical-binding: t -*-

;; Copyright (C) 2026 Alvise Vitturi
;; SPDX-License-Identifier: LGPL-3.0-or-later

;; Version: 0.1
;; Package-Requires: ((emacs "29.1"))

;;; Commentary:
;; Bottega, checked and compiled by Emacs itself: the checker (bottega-term … bottega-check) and
;; the Emacs Lisp backend (bottega-elisp). They were first written in Racket and ported form
;; for form; that implementation is in the repository's history. Around them:
;;
;;   `bottega-require'  in an Emacs Lisp file, a bottega module's defines as defuns. The module
;;                      is checked when the file is compiled (or loaded uncompiled): an error, a
;;                      TODO, a broken proof stop it, at the module's line. Nothing is generated
;;                      beside it: the code is the expansion.
;;   `bottega-mode'     the module's buffer: errors and TODO goals in flymake, at their place;
;;                      the type of the declaration at point in eldoc.
;;   batch              emacs --batch -l bottega -f bottega-batch-compile MODULE FEATURE
;;                      writes the module's Emacs Lisp, as a file.
;;
;; A module is a file of bottega: the same syntax as #lang bottega, without the #lang line (a
;; mode line is the custom), in a .bottega file. A #lang line, if there is one, is skipped.

;;; Code:

(require 'bottega-elisp)
(require 'flymake)
(require 'eldoc)


;;; --- in an Emacs Lisp file ---

(defvar bottega-cache-directory
  (expand-file-name "bottega/" (or (getenv "XDG_CACHE_HOME") (expand-file-name "~/.cache")))
  "Where `bottega-require' keeps what it expanded: a module
that has not changed, with its requires and bottega itself, is not checked again.
nil: nowhere.")

(defvar bottega--code-hash nil)
(defun bottega--code-hash ()
  "What bottega is: its own sources. Another checker, another expansion."
  (or bottega--code-hash
      (setq bottega--code-hash
            (secure-hash 'sha1 (mapconcat #'bottega--file-text
                                          (directory-files (expand-file-name "lisp" bottega-root) t "\\`bottega.*\\.el\\'")
                                          "")))))

(defun bottega--expansion-key (path feature)
  "The module at PATH as FEATURE, its requires, bottega: a name for all of it."
  (secure-hash 'sha1 (prin1-to-string
                      (list (bottega--code-hash) feature path (secure-hash 'sha1 (car (bottega--module-read path)))
                            (mapcar (lambda (d) (cons (car d) (secure-hash 'sha1 (car (bottega--module-read (car d))))))
                                    (bottega--dependencies path (cdr (bottega--module-read path))))))))

(defun bottega--cache-file (feature key)
  (and bottega-cache-directory (expand-file-name (format "%s-%s.eld" feature key) bottega-cache-directory)))

(defun bottega--cached (file)
  (and file (file-readable-p file)
       (with-temp-buffer
         (let ((coding-system-for-read 'utf-8)) (insert-file-contents file))
         (ignore-errors (read (current-buffer))))))

(defun bottega--cache (feature file expansion)
  "Keeps EXPANSION in FILE, and forgets FEATURE's older ones. Where it cannot, nothing."
  (ignore-errors
    (make-directory (file-name-directory file) t)
    (dolist (old (file-expand-wildcards (expand-file-name (format "%s-*.eld" feature) (file-name-directory file))))
      (delete-file old))
    (let ((tmp (make-temp-file (expand-file-name "tmp" (file-name-directory file))))
          (print-length nil) (print-level nil) (print-escape-nonascii nil) (print-circle nil))
      (with-temp-file tmp
        (set-buffer-file-coding-system 'utf-8-unix)
        (prin1 expansion (current-buffer)))
      (rename-file tmp file t))))

(defun bottega--expand (path feature)
  "The defuns of the module at PATH as FEATURE, checked: from the cache, or now."
  (let* ((file (bottega--cache-file feature (bottega--expansion-key path feature))))
    (or (bottega--cached file)
        (let* ((forms (bottega--read-module-forms path))
               (r (condition-case err
                      (cdr (bottega-with-checked path forms (bottega--module-forms forms (symbol-name feature))))
                    (bottega-error (error "%s" (cadr err)))))
               (expansion
                `(progn
                   ,@(mapcar #'bottega--el-real (cdr r))
                   (put ',feature 'bottega-theorems
                        ',(mapcar (lambda (th) (bottega--format "~a : ~s" (car th) (cdr th))) (car r)))
                   ;; plain Emacs Lisp: a compiled file loads without bottega
                   (put ',feature 'bottega-source ,path)
                   (let ((p ,path))
                     (when (and (file-readable-p p)
                                (not (equal ,(secure-hash 'sha1 (car (bottega--module-read path)))
                                            (with-temp-buffer
                                              (let ((coding-system-for-read 'utf-8)) (insert-file-contents p))
                                              (secure-hash 'sha1 (buffer-string))))))
                       (display-warning 'bottega (format "%s changed since %s was compiled: compile it again"
                                                         p ',feature)))))))
          (when file (bottega--cache feature file expansion))
          expansion))))

;;;###autoload
(defun bottega-load (path feature)
  "Checks the module at PATH and defines its functions as FEATURE-name, now.
What `bottega-require' does when a file is compiled, done while Emacs runs: for a module that is
loaded and not compiled, as the tavole of Scalpello. Kept as `bottega-require' keeps it: checked
once, until it or its requires change. An error stops it, and says the module's line."
  (eval (bottega--expand (expand-file-name path) feature) t)
  feature)

;;;###autoload
(defmacro bottega-require (module feature)
  "The defines of the bottega MODULE, as functions FEATURE-name.
MODULE is a path relative to this file (\"../core/harpoon\"), or a collection path
\(bottega/lib/text). It is checked when this form is expanded: when the file is
byte-compiled, or loaded without compiling (then once, kept in
`bottega-cache-directory'). The theorems it proves are left out of the code, and
listed on FEATURE's `bottega-theorems' property. The expansion is plain Emacs Lisp:
a compiled file needs only `(eval-when-compile (require \='bottega))'."
  (let* ((from (or (macroexp-file-name) (expand-file-name "x" default-directory)))
         (path (bottega--resolve-module-path module from)))
    (unless (and path (file-exists-p path)) (error "bottega-require: no module %s from %s" module from))
    (bottega--expand (expand-file-name path) feature)))

;;; --- the module's buffer ---

(defvar bottega-mode-syntax-table
  (let ((st (make-syntax-table lisp-data-mode-syntax-table)))
    (modify-syntax-entry ?\[ "(]" st)
    (modify-syntax-entry ?\] ")[" st)
    st))

(defconst bottega-font-lock-keywords
  `((,(concat "(" (regexp-opt '("claim" "define" "data" "record" "extern" "builtin" "coercion" "extend") t)
              "\\_>[ \t]*(?\\(\\(?:\\sw\\|\\s_\\)+\\)?")
     (1 font-lock-keyword-face) (2 font-lock-function-name-face nil t))
    (,(concat "(" (regexp-opt '("require" "match" "match*" "λ" "lambda" "let" "let*" "the" "cond" "pipe") t) "\\_>")
     (1 font-lock-keyword-face))
    (,(regexp-opt '("Π" "∀" "→" "Type" "Prop" "else") 'symbols) . font-lock-type-face)
    ("\\_<TODO\\_>" 0 font-lock-warning-face t)
    ("\\_<auto\\_>" . font-lock-constant-face)
    ("#:\\(?:\\sw\\|\\s_\\)+" . font-lock-builtin-face)))

(defvar bottega-indent-specs
  '(("claim" . 1) ("define" . 1) ("data" . 1) ("record" . 1) ("extend" . 1)
    ("match" . 1) ("match*" . 1) ("λ" . 1) ("lambda" . 1) ("let" . 1) ("let*" . 1)
    ("Π" . 1) ("∀" . 1) ("the" . 1) ("cond" . 0) ("pipe" . 1)))

(defun bottega-indent-function (indent-point state)
  "As `lisp-indent-function', with bottega's forms."
  (let* ((head (save-excursion
                 (goto-char (1+ (nth 1 state)))
                 (and (looking-at "\\(?:\\sw\\|\\s_\\)+") (match-string-no-properties 0))))
         (spec (and head (assoc head bottega-indent-specs))))
    (if spec
        (cl-letf (((get (intern head) 'lisp-indent-function) (cdr spec)))
          (lisp-indent-function indent-point state))
      (lisp-indent-function indent-point state))))

(defvar-local bottega--tips nil "The last check's hover tips: ((start end text) …).")

;;;###autoload
(define-derived-mode bottega-mode lisp-data-mode "Bottega"
  "A bottega module. The kernel checks it as you write: see `flymake-mode'."
  :syntax-table bottega-mode-syntax-table
  (setq-local font-lock-defaults '(bottega-font-lock-keywords))
  (setq-local lisp-indent-function #'bottega-indent-function)
  (setq-local comment-start ";")
  (add-hook 'flymake-diagnostic-functions #'bottega-flymake nil t)
  (add-hook 'eldoc-documentation-functions #'bottega-eldoc nil t)
  (flymake-mode 1))

;;;###autoload
(add-to-list 'auto-mode-alist '("\\.bot\\(?:tega\\)?\\'" . bottega-mode))
;;;###autoload
(add-to-list 'magic-mode-alist '("#lang bottega" . bottega-mode))

(defun bottega--diagnostics (buffer path message where)
  "Flymake diagnostics for a check's MESSAGE: one for each position it names."
  (let ((re (concat (regexp-quote path) ":\\([0-9]+\\):\\([0-9]+\\): ")) (starts nil) (i 0) (prefix ""))
    (while (string-match re message i)
      (push (list (match-beginning 0) (string-to-number (match-string 1 message)) (string-to-number (match-string 2 message))
                  (match-end 0))
            starts)
      (setq i (match-end 0)))
    (setq starts (nreverse starts))
    ;; what comes before the first position says which define: it goes with each of them
    (setq prefix (if starts (substring message 0 (car (car starts))) ""))
    (if (null starts)
        (let ((beg (or (and where (bottega--srcloc-position where)) (point-min))))
          (list (flymake-make-diagnostic buffer beg (min (point-max) (1+ beg)) :error message)))
      (cl-loop for (_mb line col me) in starts
               for next in (append (mapcar #'car (cdr starts)) (list (length message)))
               collect
               (let* ((text (string-trim (substring message me next)))
                      (pos (with-current-buffer buffer
                             (save-excursion (goto-char (point-min)) (forward-line (1- line))
                                             (min (point-max) (+ (point) col)))))
                      (end (with-current-buffer buffer
                             (save-excursion (goto-char pos) (ignore-errors (forward-sexp)) (max (point) (1+ pos))))))
                 (flymake-make-diagnostic buffer pos (min end (point-max))
                                          (if (string-prefix-p "TODO" text) :note :error)
                                          (concat prefix text)))))))

(defun bottega-flymake (report-fn &rest _)
  "Checks the buffer as a module: what is written, saved or not."
  (let* ((buffer (current-buffer))
         (path (or buffer-file-name (expand-file-name "untitled.bottega")))
         (text (save-restriction (widen) (buffer-substring-no-properties (point-min) (point-max)))))
    (let ((result
           (while-no-input
             (condition-case err
                 (let ((forms (bottega-read-forms text path (bottega-module-text-start text))))
                   (cons 'ok (car (bottega-with-checked path forms nil))))
               (bottega-error (cons 'error err))))))
      (pcase result
        (`(ok . ,tips) (setq bottega--tips tips) (funcall report-fn nil))
        (`(error . ,err)
         (funcall report-fn (bottega--diagnostics buffer path (cadr err) (nth 2 err))))
        (_ nil)))))                     ; input arrived: flymake asks again

(defun bottega-eldoc (callback &rest _)
  "The type of what the declaration at point declares: its claim, its define or its data."
  (let ((name (save-excursion
                (ignore-errors (end-of-line) (beginning-of-defun))
                (and (looking-at "(\\(?:claim\\|define\\|data\\|record\\|extern\\)[ \t\n]+(?\\([^][ \t\n()]+\\)")
                     (match-string-no-properties 1)))))
    (when name
      (let ((tip (cl-find-if (lambda (tp) (string-prefix-p (concat name " : ") (caddr tp))) bottega--tips)))
        (when tip (funcall callback (caddr tip)))))))

(provide 'bottega)

;; Local Variables:
;; byte-compile-warnings: (not docstrings)
;; read-symbol-shorthands: (("bt-" . "bottega--"))
;; End:
;;; bottega.el ends here
