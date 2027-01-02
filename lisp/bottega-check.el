;;; bottega-check.el --- checking a module, and the modules it requires  -*- lexical-binding: t -*-

;; Copyright (C) 2026 Alvise Vitturi
;; SPDX-License-Identifier: LGPL-3.0-or-later

;;; Commentary:
;; Checking a module: the prelude, then the requires (each module once, from its source), then
;; the declarations in order. The modules in a lib directory of a collection are the standard
;; library: only there are extern and builtin allowed.
;;
;;   - where a require leads: a relative path, or a collection path (bottega/lib/text) found
;;     under `bottega-collections' or `bottega-collection-roots';
;;   - the order of checking, and a module required twice checked once;
;;   - worlds: what the requires of a module leave behind is kept, keyed by those modules and
;;     their modification times, and a module is checked in a copy of it: an editor that checks
;;     at every pause cannot check every dependency again. A world is the state after loading
;;     modules in an order, so the state a module is checked in is the same as without the
;;     cache: same internal names, same numbers, same compiled code.

;;; Code:

(require 'bottega-define)
(require 'bottega-reader)
(require 'bottega-surface)

(defconst bottega-root
  (file-name-as-directory
   (expand-file-name ".." (file-name-directory (or (locate-library "bottega-check.el" t) load-file-name
                                                   byte-compile-current-file buffer-file-name))))
  "The repository: the bottega collection is its bottega directory.")

(defvar bottega-collection-roots (list bottega-root)
  "Directories that hold collections: bottega/lib/text is ROOT/bottega/lib/text.bottega.")

(defvar bottega-extensions '(".bottega" ".bot")
  "What a module file may end in, the one tried first before the others.
.bot is how it was: it is read until Scalpello and Garzoncello have changed theirs.")

(defvar bottega-collections nil
  "Collections by name: ((\"scalpello\" . DIRECTORY) …). (require scalpello/affresco/app) is
DIRECTORY/affresco/app.bottega, wherever the directory is and whatever it is called. Looked at
before `bottega-collection-roots'.")

(defun bt-prelude-path () (expand-file-name "bottega/lib/prelude.bottega" bottega-root))
(defun bt-normal (p) (expand-file-name p))
(defun bt-prelude-p (path) (and path (string= (bt-normal path) (bt-normal (bt-prelude-path)))))

(defun bt-in-library-p (path)
  (and path
       (let* ((dir (file-name-directory (bt-normal path)))
              (coll (file-name-directory (directory-file-name dir))))
         (and (string= (file-name-nondirectory (directory-file-name dir)) "lib")
              (cl-some (lambda (root) (string= (file-name-as-directory (expand-file-name ".." coll))
                                               (file-name-as-directory (expand-file-name root))))
                       bottega-collection-roots)))))

;;; --- reading ---

(defun bt-file-text (path)
  (with-temp-buffer
    (let ((coding-system-for-read 'utf-8)) (insert-file-contents path))
    (buffer-substring-no-properties (point-min) (point-max))))

(defvar bt-read-modules (make-hash-table :test 'equal)
  "Path → (attributes text . forms): a module read once, until it changes.")

(defun bt-module-read (path)
  "→ (text . forms) of the module file at PATH; read again only if it changed."
  (let* ((path (bt-normal path))
         (attributes (let ((a (file-attributes path))) (list (file-attribute-modification-time a) (file-attribute-size a))))
         (known (gethash path bt-read-modules)))
    (if (equal (car known) attributes)
        (cdr known)
      (let ((text (bt-file-text path)))
        (when (and (string-prefix-p "#lang" text) (= (bottega-module-text-start text) 0))
          (error "bottega: %s: not a bottega module" path))
        (let ((r (cons text (bottega-read-forms text path (bottega-module-text-start text)))))
          (puthash path (cons attributes r) bt-read-modules)
          r)))))

(defun bt-read-module-forms (path)
  "The forms of a module file, after its #lang line if it has one."
  (cdr (bt-module-read path)))

(defun bt-split-requires (forms)
  "→ (require specs . declarations)"
  (let (requires declarations)
    (dolist (f forms)
      (let ((p (bt-syntax-list f)))
        (if (and (consp p) (eq (bt-stx-e (car p)) 'require))
            (setq requires (append requires (cdr p)))
          (push f declarations))))
    (cons requires (nreverse declarations))))

(defun bt-spec-module (d)
  (pcase d
    (`(,(or 'only-in 'except-in) ,m . ,_) m)
    (`(prefix-in ,_ ,m) m)
    (_ d)))

(defun bt-spec-scope (d s)
  "The part of a module's scope its spec lets in."
  (cl-flet ((known (xs) (dolist (x xs) (unless (gethash x s) (bt-oops "require: ~a has no ~a" (bt-spec-module d) x)))))
    (pcase d
      (`(only-in ,_ . ,xs) (known xs)
       (let ((h (make-hash-table :test 'eq))) (dolist (x xs h) (puthash x (gethash x s) h))))
      (`(except-in ,_ . ,xs) (known xs)
       (let ((h (make-hash-table :test 'eq))) (maphash (lambda (x n) (unless (memq x xs) (puthash x n h))) s) h))
      (`(prefix-in ,p ,_)
       (let ((h (make-hash-table :test 'eq))) (maphash (lambda (x n) (puthash (bt-intern (format "%s%s" p x)) n h)) s) h))
      (_ s))))

(defun bt-resolve-module-path (spec from)
  "The file a require names: a relative path from FROM's directory, or a collection path."
  (cl-flet ((with-extension (f)
              (if (file-name-extension f)
                  f
                (cl-find-if #'file-exists-p (mapcar (lambda (e) (concat f e)) bottega-extensions)))))
    (cond ((stringp spec)
           (with-extension (expand-file-name spec (if from (file-name-directory from) default-directory))))
          ((and spec (symbolp spec))
           (let* ((s (symbol-name spec)) (rel (if (string-search "/" s) s (concat s "/main")))
                  (named (assoc (car (split-string rel "/")) bottega-collections)))
             (if named
                 (with-extension (expand-file-name (string-join (cdr (split-string rel "/")) "/") (cdr named)))
               (cl-some (lambda (root) (let ((f (with-extension (expand-file-name rel root)))) (and f (file-exists-p f) f)))
                        bottega-collection-roots)))))))

;;; --- checking ---

(defvar bt-loaded nil "Module path → its scope, or checking: the modules loaded in this state.")

(defun bt-check-forms (path forms &optional no-prelude)
  "Checks FORMS, the module at PATH (or nil), in the current state. → hover tips."
  (pcase-let ((`(,specs . ,declarations) (bt-split-requires forms)))
    (unless (or no-prelude (bt-prelude-p path)) (bt-import-prelude))
    (dolist (s specs)
      (bt-at (bt-syntax-loc s)
        (let* ((d (bt-syntax->datum s))
               (file (ignore-errors (bt-resolve-module-path (bt-spec-module d) (and path (bt-normal path))))))
          (unless (and file (file-exists-p file)) (bt-oops "require: module ~s not found" (bt-spec-module d)))
          (bt-import-scope (bt-spec-scope d (bt-load-dependency file))))))
    (let ((bt-privileged (bt-in-library-p path))
          (bt-origin (if path (file-name-nondirectory path) "<string>")))
      (mapcar (lambda (d) (bt-check-declaration d) (bt-tooltip d))
              (condition-case e (bt-parse-program declarations)
                (bottega-no-claim (bt-suggest-claim e)))))))

(defun bt-suggest-claim (e)
  "A define without its claim: the error says the claim to write, if the body's type is known."
  (pcase-let ((`(,_ ,msg ,where ,name ,body) e))
    (ignore msg)
    (let* ((levels (bt-levels-snapshot))
           (type (and body (condition-case nil (bt-show bt-empty-ctx (cdr (bt-infer bt-empty-ctx body)))
                             (error nil)))))
      (bt-levels-restore levels)
      (if (and type (not (bt-unsolved-p type)))
          (bt-at where (bt-oops "~a: the claim is missing; write (claim ~a ~s)" name name type))
        (signal (car e) (cdr e))))))

(defun bt-unsolved-p (d)
  (cond ((and d (symbolp d)) (string-prefix-p "?" (symbol-name d)))
        ((consp d) (or (bt-unsolved-p (car d)) (bt-unsolved-p (cdr d))))
        (t nil)))

(defun bt-tooltip (d)
  "What the editor shows over a declaration: (start end text), positions from 1; or nil."
  (let ((loc (and (memq (aref d 0) '(d-define d-data d-extern)) (aref d 1)))
        (name (and (memq (aref d 0) '(d-define d-data d-extern)) (aref d 2))))
    (and loc (bt-srcloc-position loc) (bt-srcloc-span loc) (bt-lookup (bt-scope-ref name))
         (list (bt-srcloc-position loc) (+ (bt-srcloc-position loc) (bt-srcloc-span loc))
               (bt-format "~a : ~s" name (bt-term->sexp nil (bt-reify 0 (bt-global-type (bt-lookup (bt-scope-ref name))))))))))

(defun bt-load-dependency (path)
  "Checks a required module once, in a scope of its own. → that scope."
  (let* ((key (bt-normal path)) (seen (gethash key bt-loaded)))
    (when (eq seen 'checking) (bt-oops "require: ~a requires itself" path))
    (or seen
        (let ((bt-scope (make-hash-table :test 'eq)) (bt-own (make-hash-table :test 'eq)))
          (puthash key 'checking bt-loaded)
          (bt-check-forms path (bt-read-module-forms path))
          (puthash key bt-scope bt-loaded)
          bt-scope))))

(defun bt-import-prelude ()
  (let ((s (bt-load-dependency (bt-prelude-path))))
    (bt-seal s)
    (bt-import-scope s)))

;;; --- worlds: the state the requires leave, kept ---

;; A world: the values of the state's variables after loading some modules in an order.
(defconst bt-world-variables
  '(bottega--globals bottega--open bottega--props bottega--builtins bottega--builtin-of bottega--coercions
    bottega--metas bottega--signatures bottega--schemes bottega--uses bottega--counter bottega--sealed bottega--names
    bottega--loaded))

(defun bt-copy-value (v)
  (cond ((hash-table-p v) (copy-hash-table v))
        ((consp v) (copy-sequence v))   ; the boxes
        (t v)))

(defun bt-capture-world () (mapcar (lambda (s) (bt-copy-value (symbol-value s))) bt-world-variables))

(defmacro bt-in-world (world &rest body)
  "BODY with the state of a copy of WORLD (from `bt-capture-world'), or a fresh one."
  (declare (indent 1))
  `(bt-with-fresh-state
    (let ((bottega--loaded (make-hash-table :test 'equal)))
      (let ((w ,world))
        (when w (cl-mapc (lambda (s v) (set s (bt-copy-value v))) bt-world-variables w)))
      ,@body)))

(defvar bt-worlds nil "((dependencies . world) …), the newest first; dependencies: ((path . mtime) …), in load order.")
(defvar bottega-worlds-kept 8)

(defun bt-mtime (path) (file-attribute-modification-time (file-attributes path)))

(defun bt-dependencies (path forms)
  "The modules checking FORMS loads, in the order it loads them: ((path . mtime) …)."
  (let ((order nil) (seen (make-hash-table :test 'equal)))
    (named-let visit ((path path) (forms forms))
      (let ((specs (car (bt-split-requires forms))))
        (unless (bt-prelude-p path)
          (let ((p (bt-normal (bt-prelude-path))))
            (unless (gethash p seen)
              (puthash p t seen)
              (visit p (bt-read-module-forms p))
              (push (cons p (bt-mtime p)) order))))
        (dolist (s specs)
          (let ((file (ignore-errors (bt-resolve-module-path (bt-spec-module (bt-syntax->datum s)) (and path (bt-normal path))))))
            (when (and file (file-exists-p file) (not (gethash (bt-normal file) seen)))
              (puthash (bt-normal file) t seen)
              (visit (bt-normal file) (bt-read-module-forms file))
              (push (cons (bt-normal file) (bt-mtime file)) order))))))
    (nreverse order)))

(defun bt-world-for (deps)
  "A world with DEPS loaded, in their order: from the kept one with the longest prefix of them."
  (let ((best nil) (best-n -1))
    (dolist (w bt-worlds)
      (let ((d (car w)) (n 0))
        (while (and d (< n (length deps)) (equal (car d) (nth n deps))) (setq d (cdr d) n (1+ n)))
        (when (and (null d) (> n best-n)) (setq best w best-n n))))
    (if (= best-n (length deps))
        (cdr best)
      (let ((world (bt-in-world (and best (cdr best))
                     (let ((start (max best-n 0)))
                       (dolist (dep (nthcdr start deps))
                         (let ((bt-scope (make-hash-table :test 'eq)) (bt-own (make-hash-table :test 'eq)))
                           (bt-load-dependency (car dep))))
                       (bt-capture-world)))))
        (push (cons deps world) bt-worlds)
        (when (> (length bt-worlds) bottega-worlds-kept) (setq bt-worlds (butlast bt-worlds)))
        world))))

(defun bottega-forget-worlds () "Forgets the kept worlds." (interactive) (setq bt-worlds nil))

;;; --- entry points ---

(defvar bottega-gc-cons-threshold (* 8 1024 1024)
  "Garbage collection while checking: the evaluator allocates much, and lives little.")

(defmacro bottega-with-checked (path forms &rest body)
  "Checks FORMS, the module at PATH, then BODY in the checked state. The value: (tips . BODY's)."
  (declare (indent 2))
  `(let* ((p ,path) (fs ,forms)
          (max-lisp-eval-depth (max max-lisp-eval-depth 20000))
          (gc-cons-threshold (max gc-cons-threshold bottega-gc-cons-threshold))
          (world (bt-world-for (bt-dependencies p fs))))
     (bt-in-world world
       (let ((bottega--scope (make-hash-table :test 'eq)) (bottega--own (make-hash-table :test 'eq)))
         (let ((tips (delq nil (bt-check-forms p fs))))
           (cons tips (progn ,@body)))))))

(defun bottega-check-file (path)
  "Checks the module at PATH: its hover tips, or a bottega-error."
  (car (bottega-with-checked (bt-normal path) (bt-read-module-forms path) nil)))

(defun bottega-check-string (s)
  "Checks the module written S, from the current directory."
  (car (bottega-with-checked nil (bottega-read-forms s "<string>") nil)))

(provide 'bottega-check)

;; Local Variables:
;; byte-compile-warnings: (not docstrings)
;; read-symbol-shorthands: (("bt-" . "bottega--"))
;; End:
;;; bottega-check.el ends here
