;;; bottega-test.el --- bottega's tests  -*- lexical-binding: t -*-

;; Copyright (C) 2026 Alvise Vitturi
;; SPDX-License-Identifier: LGPL-3.0-or-later

;;; Commentary:
;; emacs --batch -Q -L lisp -l tests/bottega-test.el -f ert-run-tests-batch-and-exit
;; (make test, from the repository)
;;
;;   the library and the book    every module checks; hover; acceleration agrees with the clauses
;;   cases.txt                   what the core accepts, what it rejects and why
;;   TODO and namespaces         goals with their context; what a module sees of another
;;   the backend                 esempi.bottega compiled: the code byte-compiles without a warning,
;;                               and Emacs computes the facts the module proves
;;   bottega-require             the same, from an Emacs Lisp file, and a broken proof stops it
;;   bottega-mode                goals and errors in flymake at their place, the type in eldoc

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'flymake)
(require 'bottega)

(defconst bottega-test--dir (file-name-directory (or load-file-name buffer-file-name)))
(defconst bottega-test--root (expand-file-name ".." bottega-test--dir))
(defun bottega-test--file (name) (expand-file-name name bottega-test--root))

(defun bottega-test--message (thunk)
  "nil if THUNK checks, else bottega's message."
  (condition-case err (progn (funcall thunk) nil)
    (bottega-error (cadr err))))

(defun bottega-test--says (message text)
  "MESSAGE contains TEXT."
  (and message (string-search text message) t))

;;;; The library and the book

(defun bottega-test--book ()
  (append (directory-files (bottega-test--file "book") t "^[0-9].*\\.bottega\\'")
          (directory-files (bottega-test--file "book/solutions") t "^[0-9].*\\.bottega\\'")))

(ert-deftest bottega-modules-check ()
  ;; the library, the checks, the examples, and every chapter of the book with its solutions
  (should (= (length (bottega-test--book)) 18))
  (dolist (f (append (mapcar #'bottega-test--file
                             '("bottega/lib/prelude.bottega" "bottega/lib/text.bottega" "tests/checks.bottega"
                               "tests/esempi.bottega" "tests/classico.bottega" "doc/assaggio.bottega" "doc/esempio-emacs.bottega"))
                     (bottega-test--book)))
    (should (equal (list f (bottega-test--message (lambda () (bottega-check-file f)))) (list f nil)))))

(ert-deftest bottega-hover ()
  ;; every declaration's type, for the editor
  (should (member "successore : (→ Nat Nat)"
                  (mapcar #'caddr (bottega-check-file (bottega-test--file "book/03-functions.bottega"))))))

(ert-deftest bottega-acceleration ()
  ;; acceleration is trusted: on small numbers it agrees with the unary clauses
  (bottega-with-checked nil (bottega-read-forms "(claim z Nat)\n(define z 0)" "<string>")
    (dolist (op bottega--fast-operations)
      (dotimes (a 7)
        (dotimes (b 7)
          (let ((tm (bottega--tglob (bottega--builtin (car op)))))
            (dolist (x (take (cadr op) (list a b))) (setq tm (bottega--tapp tm (bottega--tnum x) 'e)))
            (should (equal (list (car op) a b (bottega--reify 0 (bottega--evaluate nil tm)))
                           (list (car op) a b (let ((bottega--accelerate nil))
                                                (bottega--reify 0 (bottega--evaluate nil tm))))))))))))

;;;; What the core accepts, what it rejects and why

(ert-deftest bottega-cases ()
  ;; ("accepts" SOURCE) or ("rejects" SOURCE PART-OF-THE-MESSAGE), from the prelude
  (with-temp-buffer
    (insert-file-contents (expand-file-name "cases.txt" bottega-test--dir))
    (goto-char (point-min))
    (let ((n 0))
      (while (progn (skip-chars-forward " \n") (not (eobp)))
        (let* ((c (read (current-buffer)))
               (message (bottega-test--message (lambda () (bottega-check-string (cadr c))))))
          (setq n (1+ n))
          (if (equal (car c) "accepts")
              (should (equal (list (cadr c) message) (list (cadr c) nil)))
            (should (equal (list (cadr c) (caddr c) (bottega-test--says message (caddr c)))
                           (list (cadr c) (caddr c) t))))))
      (should (= n 96)))))

;;;; What is false has no proof

(ert-deftest bottega-shadowed-recursion ()
  ;; a define that hides an imported one is not called by the name it has in the core: a match on a
  ;; computed value cannot call it all the same
  (should (bottega-test--says
           (bottega-test--modules '(("one.bot" . "(claim f Nat)\n(define f 1)\n"))
                                  "(require \"one.bot\")\n(claim f (→ Nat ⊥))\n(define (f x) (match (the ⊤ tt) (tt (f x))))\n")
           "cannot call f")))

(ert-deftest bottega-primitives-are-functions ()
  ;; a primitive depends on its arguments and on nothing of Emacs, and the backend's is the same
  (dolist (p '(("aXb" "x") ("aXb" "X") ("a.b" ".") ("abc" "") ("" ",") ("ab" "ab")))
    (let ((values (mapcar (lambda (fold)
                            (let ((case-fold-search fold))
                              (list (apply (caddr (assq '%split bottega--primitives)) p)
                                    (eval `(let ((s ,(car p)) (sep ,(cadr p)))
                                             ,(caddr (assq '%split bottega--el-externs)))
                                          t))))
                          '(nil t))))
      (should (equal (cons p (append (car values) (cadr values)))
                     (cons p (make-list 4 (car (car values)))))))))

(ert-deftest bottega-a-global-is-defined-once ()
  ;; the name of an auxiliary define cannot take the place of one that is there
  (bottega-with-checked nil (bottega-read-forms "(claim z Nat)\n(define z 0)" "<string>")
    (should-error (bottega--define-global 'z (bottega--lookup 'z)) :type 'bottega-error)))

;;;; TODO, and what a module sees of another

(ert-deftest bottega-todo ()
  (let ((m (bottega-test--message
            (lambda ()
              (bottega-check-string "(claim plus-zero (Π ((n Nat)) (≡ (+ n 0) n)))
(define (plus-zero n)
  (match n
    (zero TODO)
    ((add1 k) (cong add1 TODO))))")))))
    (should (bottega-test--says m "TODO\n  n = 0 : Nat\n  ──────────\n  (≡ 0 0)"))
    (should (bottega-test--says
             m "<string>:5:25: TODO\n  k : Nat\n  n = (add1 k) : Nat\n  ──────────\n  (≡ (+ k 0) k)"))))

(defun bottega-test--modules (files main)
  "FILES: ((NAME . SOURCE) …) beside main.bottega, whose source is MAIN: its message, or nil."
  (let ((dir (make-temp-file "bottega" t)))
    (unwind-protect
        (progn
          (dolist (f files) (with-temp-file (expand-file-name (car f) dir) (insert (cdr f))))
          (with-temp-file (expand-file-name "main.bottega" dir) (insert main))
          (bottega-test--message (lambda () (bottega-check-file (expand-file-name "main.bottega" dir)))))
      (delete-directory dir t))))

(defconst bottega-test--account
  '("account.bottega" . "(record Account (id Nat))\n(claim one Account)\n(define one (account 1))\n(data Color (red))\n"))
(defconst bottega-test--engine '("engine.bottega" . "(record Service (port Nat))\n"))
(defconst bottega-test--os '("lib.bottega" . "(record Service (port Nat))\n"))
(defconst bottega-test--other '("other.bottega" . "(claim one Nat)\n(define one 1)\n"))

(defun bottega-test--two-services (req ty con)
  (bottega-test--modules
   (list bottega-test--engine bottega-test--os)
   (format "(require \"engine.bottega\" %s)\n(claim s %s)\n(define s (%s 8080))\n" req ty con)))

(ert-deftest bottega-namespaces ()
  ;; a module sees what it requires; its own definitions hide the imported ones; a name two
  ;; imports define differently is ambiguous where it is used
  (should-not (bottega-test--modules (list bottega-test--account) "(require \"account.bottega\")
(claim account Nat)\n(define account 7)
(claim seven (≡ account 7))\n(define seven refl)
(claim still-one (≡ (Account.id one) 1))\n(define still-one refl)\n"))
  (should (bottega-test--says
           (bottega-test--modules (list bottega-test--account)
                                  "(require \"account.bottega\")\n(data Color (blue))\n(claim c Color)\n(define c 5)\n")
           "expected Color, found Nat"))
  (should (bottega-test--says (bottega-test--two-services "\"lib.bottega\"" "Service" "service")
                              "Service is ambiguous: engine.bottega, lib.bottega"))
  (should-not (bottega-test--two-services "(prefix-in os: \"lib.bottega\")" "os:Service" "os:service"))
  (should-not (bottega-test--two-services "(only-in \"lib.bottega\")" "Service" "service"))
  (should-not (bottega-test--modules
               (list bottega-test--engine bottega-test--os)
               "(require \"lib.bottega\" (except-in \"engine.bottega\" Service service))\n(claim s Service)\n(define s (service 8080))\n"))
  (should (bottega-test--says
           (bottega-test--modules nil "(claim x Nat)\n(define x 1)\n(claim x Nat)\n(define x 2)\n")
           "x is already defined"))
  (should-not (bottega-test--modules (list bottega-test--account bottega-test--other)
                                     "(require \"account.bottega\" \"other.bottega\")\n(claim two Nat)\n(define two 2)\n"))
  (should (bottega-test--says
           (bottega-test--modules (list bottega-test--account bottega-test--other)
                                  "(require \"account.bottega\" \"other.bottega\")\n(claim two Nat)\n(define two (+ one one))\n")
           "one is ambiguous: account.bottega, other.bottega"))
  (should (bottega-test--says
           (bottega-test--modules (list bottega-test--account) "(claim o Account)\n(define o (account 1))\n")
           "unknown name: Account")))

(ert-deftest bottega-first-line ()
  ;; a module starts as it likes: a mode line, or the #lang line of the modules of old
  (should-not (bottega-test--modules nil ";;; main.bottega  -*- mode: bottega -*-\n(claim n Nat)\n(define n 1)\n"))
  (should-not (bottega-test--modules nil "#lang bottega\n(claim n Nat)\n(define n 1)\n")))

(ert-deftest bottega-extension-of-old ()
  ;; .bottega comes first; a module that still ends in .bot is found, and opens in the mode
  (let ((dir (make-temp-file "bottega" t)))
    (cl-flet ((put-in (name value)
                (with-temp-file (expand-file-name name dir) (insert (format "(claim n Nat)\n(define n %s)\n" value))))
              (says (value)
                (bottega-test--message
                 (lambda ()
                   (bottega-check-string (format "(require shop/n)\n(claim t (≡ n %s))\n(define t refl)\n" value))))))
      (unwind-protect
          (let ((bottega-collections `(("shop" . ,dir))))
            (put-in "n.bot" 1)
            (should-not (says 1))
            (put-in "n.bottega" 2)
            (should-not (says 2)))
        (delete-directory dir t))))
  (dolist (name '("a.bottega" "a.bot"))
    (should (eq (assoc-default name auto-mode-alist #'string-match) 'bottega-mode))))

;;;; The skill

(ert-deftest bottega-skill-is-current ()
  ;; each module that the skill shows checks; one that ends in ; => TEXT is refused, and says TEXT
  (with-temp-buffer
    (insert-file-contents (bottega-test--file ".agents/skills/bottega/SKILL.md"))
    (let ((shown (named-let look ((found nil))
                   (if (re-search-forward "^ *```racket\n\\(\\(?:.*\n\\)*?\\) *```$" nil t)
                       (look (cons (match-string 1) found))
                     found))))
      (should (= (length shown) 3))
      (dolist (module shown)
        (let ((says (and (string-match "; => \\(.*\\)" module) (match-string 1 module)))
              (message (bottega-test--message (lambda () (bottega-check-string module)))))
          (should (equal (list module (if says (bottega-test--says message says) message))
                         (list module (and says t)))))))))

;;;; The backend

;; Emacs's answer to each application, as Emacs prints it, and the fact of esempi.bottega it agrees with.
(defconst bottega-test--probes
  '(("(esempi-profondità (list 'coppia (list 'ocra) (list 'coppia (list 'terra 3) (list 'ocra))))" "5")
    ("(esempi-pari? 7)" "nil")                         ; f-pari: false
    ("(esempi-somma (list 1 2 39))" "42")
    ("(esempi-primo (list \"x\" \"y\"))" "(\"x\")")     ; f-primo: (just "x")
    ("(esempi-primo nil)" "nil")
    ("(esempi-più-n 10 (list 1 2))" "(11 12)")
    ("(esempi-quante-a (list \"a\" \"b\" \"a\"))" "2")
    ("(esempi-saluta \"Emacs\")" "\"ciao Emacs\"")
    ("(esempi-misura \"città\")" "5")                  ; f-misura: characters, not bytes
    ("(esempi-pezzi \"a|b|\")" "3")                     ; f-pezzi
    ("(esempi-pezzi \"\")" "1")                         ; the empty text is one piece
    ("(esempi-mezzo \"città\")" "\"ittà\"")
    ("(esempi-coppie (list 1 2))" "((0 1) (0 2))")    ; f-coppie: a partial application
    ;; a proof in a value is tt, with no recursion: a million would end Emacs's stack otherwise
    ("(esempi-fino-a 1000000)" "(limite 1000000 (tt))")))

(defun bottega-test--probe ()
  (dolist (p bottega-test--probes)
    (should (equal (list (car p) (format "%S" (eval (car (read-from-string (car p))) t)))
                   p))))

(defun bottega-test--forget-esempi ()
  (dolist (s (apropos-internal "\\`esempi-")) (fmakunbound s))
  (setq features (delq 'esempi features)))

(ert-deftest bottega-backend ()
  (let* ((text (bottega-module->elisp (bottega-test--file "tests/esempi.bottega") "esempi"))
         (dir (make-temp-file "bottega" t))
         (el (expand-file-name "esempi.el" dir)))
    (unwind-protect
        (progn
          ;; the theorems are listed, as written, and left out of the code
          (should (string-search ";;   f-somma : (≡ (somma (:: 1 (:: 2 (:: 39 nil)))) 42)" text))
          (should-not (string-search "(defun esempi-f-somma" text))
          ;; type arguments are erased: List is a list, ++ takes two arguments
          (should (string-search "(defun esempi-primo (a_" text))
          (should-not (string-search "'tipo (car" text))
          ;; the code byte-compiles without a warning, and computes what the module proves
          (let ((coding-system-for-write 'utf-8-unix)) (with-temp-file el (insert text)))
          (let ((byte-compile-error-on-warn t)) (should (byte-compile-file el)))
          (bottega-test--forget-esempi)
          (load (concat el "c") nil t)
          (bottega-test--probe))
      (bottega-test--forget-esempi)
      (delete-directory dir t))))

(ert-deftest bottega-doc-is-current ()
  "The Emacs Lisp the site shows is what the backend makes of its module: see make doc."
  (should (equal (with-temp-buffer
                   (insert-file-contents (bottega-test--file "doc/esempio-emacs.el"))
                   (buffer-string))
                 (bottega-module->elisp (bottega-test--file "doc/esempio-emacs.bottega") "stagioni"))))

(ert-deftest bottega-backend-todo ()
  ;; a module with a TODO does not compile
  (let* ((dir (make-temp-file "bottega" t)) (file (expand-file-name "buco.bottega" dir)))
    (unwind-protect
        (progn
          (with-temp-file file (insert "(claim n Nat)\n(define n TODO)\n"))
          (should (bottega-test--says
                   (bottega-test--message (lambda () (bottega-module->elisp file "buco"))) "TODO")))
      (delete-directory dir t))))

;;;; bottega-require: the module's defines, in an Emacs Lisp file

(ert-deftest bottega-require ()
  (let ((dir (make-temp-file "bottega" t))
        (bottega-cache-directory nil))
    (unwind-protect
        (progn
          (copy-file (expand-file-name "esempi-use.el" bottega-test--dir) (expand-file-name "esempi-use.el" dir))
          (copy-file (expand-file-name "esempi.bottega" bottega-test--dir) (expand-file-name "esempi.bottega" dir))
          (let ((byte-compile-error-on-warn t))
            (should (byte-compile-file (expand-file-name "esempi-use.el" dir))))
          (bottega-test--forget-esempi)
          (load (expand-file-name "esempi-use.elc" dir) nil t)
          (bottega-test--probe)
          (should (string-prefix-p "f-" (car (get 'esempi 'bottega-theorems))))
          ;; a broken proof stops the compilation
          (with-temp-file (expand-file-name "esempi.bottega" dir)
            (insert-file-contents (expand-file-name "esempi.bottega" bottega-test--dir))
            (goto-char (point-max))
            (insert "\n(claim wrong (≡ (somma (list 1 2)) 4))\n(define wrong refl)\n"))
          (should-not (let ((byte-compile-error-on-warn nil) (inhibit-message t))
                        (byte-compile-file (expand-file-name "esempi-use.el" dir)))))
      (bottega-test--forget-esempi)
      (delete-directory dir t))))

;;;; bottega-mode: goals and errors in flymake at their place, the type in eldoc

(ert-deftest bottega-mode ()
  (let* ((dir (make-temp-file "bottega" t)) (f (expand-file-name "prova.bottega" dir)))
    (cl-flet ((diagnostics () (let (ds) (bottega-flymake (lambda (x &rest _) (setq ds x))) ds))
              (at (d) (list (line-number-at-pos (flymake-diagnostic-beg d))
                            (save-excursion (goto-char (flymake-diagnostic-beg d)) (current-column)))))
      (unwind-protect
          (progn
            (with-temp-file f (insert ";;; prova.bottega  -*- mode: bottega -*-
(claim plus-zero (Π ((n Nat)) (≡ (+ n 0) n)))
(define (plus-zero n)
  (match n
    (zero TODO)
    ((add1 k) (cong add1 TODO))))
"))
            (find-file f)
            (should (eq major-mode 'bottega-mode))
            (let ((ds (diagnostics)))
              (should (= (length ds) 2))
              (should (equal (at (car ds)) '(5 10)))
              (should (string-search "(≡ 0 0)" (flymake-diagnostic-text (car ds))))
              (should (equal (at (cadr ds)) '(6 25)))
              (should (string-search "k : Nat" (flymake-diagnostic-text (cadr ds))))
              (should-not (string-search "(≡ 0 0)" (flymake-diagnostic-text (cadr ds)))))
            (goto-char (point-min)) (search-forward "(zero TODO") (replace-match "(zero refl")
            (search-forward "(cong add1 TODO") (replace-match "(cong add1 (plus-zero k)")
            (should-not (diagnostics))
            (search-backward "(define")
            (let (doc) (bottega-eldoc (lambda (s &rest _) (setq doc s)))
              (should (equal doc "plus-zero : (Π ((n Nat)) (≡ (+ n 0) n))")))
            (goto-char (point-max)) (insert "(claim two Nat)\n(define two true)\n")
            (let ((ds (diagnostics)))
              (should (= (length ds) 1))
              (should (equal (at (car ds)) '(8 12)))
              (should (string-search "true: expected Nat, found Bool" (flymake-diagnostic-text (car ds))))))
        (when (get-file-buffer f)
          (with-current-buffer (get-file-buffer f) (set-buffer-modified-p nil) (kill-buffer)))
        (delete-directory dir t)))))

;;; bottega-test.el ends here
