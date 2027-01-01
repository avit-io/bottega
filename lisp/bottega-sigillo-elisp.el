;;; bottega-sigillo-elisp.el --- Emacs Lisp from the term Sigillo accepted  -*- lexical-binding: t -*-

;; Copyright (C) 2026 Alvise Vitturi
;; SPDX-License-Identifier: LGPL-3.0-or-later

;;; Commentary:
;; bottega-elisp.el compiles the clauses of a define: nothing has looked at them again.  Here the
;; defun comes from the body that Sigillo judged, so that what runs is what was accepted.  There
;; is one rule for each of the six forms of a term, and one for an eliminator:
;;
;;   (ind:T ... t M case ... a ...)     (named-let go ((it t) (x a) ...) (if TEST CASE CASE))
;;
;; The induction hypothesis is a call to go on a part of `it', made where the case asks for it
;; and not before.  When it is the last thing the case does, Emacs makes a loop of it.
;;
;; The values are those of bottega-elisp.el, and so are the names and the arguments of the
;; defuns: the two kinds of code call each other.  A define that Sigillo did not judge keeps the
;; code of its clauses, and `bottega-sigillo-outcome' says why.
;;
;; What this trusts: this file; the arithmetic of Emacs in place of that of the prelude, as
;; bottega-elisp.el does (`bottega-sigillo-accelerate'); and what stands for a call to a theorem.

;;; Code:

(require 'bottega-sigillo)

(declare-function sigillo-signature-entry "ext:sigillo-signature" (signature name))
(declare-function sigillo-term-spine "ext:sigillo-term" (term))
(declare-function sigillo-term-telescope "ext:sigillo-term" (type))

(defvar bottega-sigillo-accelerate t
  "Whether +, ∸, * and the comparisons are those of Emacs, and not the judged ones.")

;; The environment is an alist from a variable to what it is when the code runs:
;;   (code CODE)                 CODE, which is a symbol or a constant
;;   (hypothesis GO COUNT PART)  what the loop GO gives on PART, once it has COUNT arguments more
;; It only grows on the way in, so its length makes a name new.

(defun bottega-sigillo--symbol (name env)
  "NAME, as a variable of Emacs Lisp that is new in ENV."
  (intern (format "%s_%d" name (length env))))

(defun bottega-sigillo--own (word env &optional index)
  "A variable for WORD, of this file and not of the term, that is new in ENV.
INDEX, if there is one, tells it from others of the same place."
  ;; It does not end in _N, as those of the term do.
  (intern (format "%s:%d%s" word (length env) (if index (format ".%d" index) ""))))

(defun bottega-sigillo--parameter (symbol code)
  "SYMBOL as a parameter of CODE: with a _ if CODE does not use it."
  (if (bottega--occurs-p symbol code) symbol (bottega--el-underscore symbol)))

(defun bottega-sigillo--globally (name)
  "The global of Bottega that NAME is in Sigillo."
  (bottega--intern (substring (symbol-name name) 2)))

(defun bottega-sigillo--code (state env term)
  "The Emacs Lisp of TERM, that Sigillo accepted in STATE, in ENV."
  (pcase-let ((`(,head . ,arguments) (sigillo-term-spine term)))
    (pcase head
      ((or (pred natnump) (pred stringp)) head)
      ((or `(U ,_) `(Pi . ,_)) ''tipo)
      ((and `(lam (,x) ,body) (guard (null arguments)))
       (let* ((symbol (bottega-sigillo--symbol x env))
              (code (bottega-sigillo--code state (cons `(,x code ,symbol) env) body)))
         `(lambda (,(bottega-sigillo--parameter symbol code)) ,code)))
      (`(the ,_ ,body)
       (bottega--funcall-all (bottega-sigillo--code state env body)
                             (bottega-sigillo--codes state env arguments)))
      ((and (pred symbolp) (guard (assq head env)))
       (bottega-sigillo--entry (cdr (assq head env)) (bottega-sigillo--codes state env arguments) env))
      ((pred symbolp)
       (if (string-prefix-p "ind:" (symbol-name head))
           (bottega-sigillo--eliminate state env head arguments)
         (bottega-sigillo--called state env head arguments)))
      (_ (bottega--funcall-all (bottega-sigillo--code state env head)
                               (bottega-sigillo--codes state env arguments))))))

(defun bottega-sigillo--called (state env head arguments)
  "The Emacs Lisp of the global HEAD on ARGUMENTS, terms, in STATE and ENV."
  (let* ((name (bottega-sigillo--globally head))
         (proof (bottega--canonical-proof name)))
    (if proof
        ;; A theorem does not run: closed, it can only be this.
        (bottega--compile-proof proof (length arguments))
      (pcase (bottega--compile-application
              (bottega--tglob name)
              (bottega-sigillo--as-written (bottega-sigillo--order state head)
                                           (bottega-sigillo--codes state env arguments))
              nil)
        ;; The successor of a number that is known is a number.
        (`(1+ ,(and number (pred integerp))) (1+ number))
        (code code)))))

(defun bottega-sigillo--codes (state env terms)
  "The Emacs Lisp of each of TERMS, in STATE and ENV."
  (seq-map (lambda (term) (bottega-sigillo--code state env term)) terms))

(defun bottega-sigillo--as-written (order arguments)
  "ARGUMENTS of a constructor in Sigillo's ORDER, or nil, in that of Bottega."
  (if (null order) arguments
    (seq-map (lambda (position) (nth (seq-position (cdr order) position) arguments))
             (number-sequence 0 (1- (length arguments))))))

(defun bottega-sigillo--entry (entry arguments env)
  "What ENTRY of ENV gives on ARGUMENTS, which are code."
  (pcase-exhaustive entry
    (`(code ,code) (bottega--funcall-all code arguments))
    (`(hypothesis ,go ,count ,part)
     (let ((missing (- count (length arguments))))
       (if (<= missing 0)
           (bottega--funcall-all `(,go ,part ,@(seq-take arguments count)) (seq-drop arguments count))
         ;; Used as a function: what is given is computed once, the rest is waited for.
         (let ((given (seq-map-indexed (lambda (_ index) (bottega-sigillo--own 'given env index)) arguments))
               (rest (seq-map (lambda (index) (bottega-sigillo--own 'rest env index))
                              (number-sequence 1 missing))))
           (bottega-sigillo--let
            (seq-mapn #'list given arguments)
            (seq-reduce (lambda (code symbol) `(lambda (,symbol) ,code)) (reverse rest)
                        `(,go ,part ,@given ,@rest)))))))))

(defun bottega-sigillo--let (bindings code)
  "CODE with BINDINGS, but for those it does not use."
  (let ((used (seq-filter (lambda (binding) (bottega--occurs-p (car binding) code)) bindings)))
    (if used `(let ,used ,code) code)))

;;;; An eliminator

(defun bottega-sigillo--eliminate (state env eliminator arguments)
  "The Emacs Lisp of ELIMINATOR on ARGUMENTS, terms, in STATE and ENV."
  (pcase-let* ((`(family ,count ,indices ,_ ,constructors)
                (cdr (seq-find (lambda (entry) (eq (nth 4 entry) eliminator)) (nth 2 state))))
               (place (+ count indices))
               (target (bottega-sigillo--code state env (nth place arguments)))
               (cases (seq-take (seq-drop arguments (+ place 2)) (length constructors)))
               (more (seq-drop arguments (+ place 2 (length constructors))))
               (go (bottega-sigillo--own 'go env))
               (it (bottega-sigillo--own 'it env))
               (given (seq-map-indexed (lambda (_ index) (bottega-sigillo--own 'a env index)) more))
               (branches (seq-mapn (lambda (constructor case)
                                     (list (bottega-sigillo--test constructor it)
                                           (bottega-sigillo--case state env count constructor case
                                                                  go it given)))
                                   constructors cases))
               (code (bottega-sigillo--branches branches))
               (bindings (seq-mapn #'list (cons it given)
                                   (cons target (bottega-sigillo--codes state env more)))))
    (if (bottega--occurs-p go code)
        `(named-let ,go ,(seq-map (pcase-lambda (`(,symbol ,value))
                                    (list (bottega-sigillo--parameter symbol code) value))
                                  bindings)
           ,code)
      (bottega-sigillo--let bindings code))))

(defun bottega-sigillo--branches (branches)
  "The choice among BRANCHES, each (TEST CODE): the last is for all that is left."
  (pcase branches
    ('nil '(error "bottega: something in an empty type"))
    (`((,_ ,code)) code)
    (`((,test ,code) (,_ ,other)) `(if ,test ,code ,other))
    (_ `(cond ,@(butlast branches) (t ,(cadr (car (last branches))))))))

(defun bottega-sigillo--test (constructor it)
  "The code that says whether IT is built by CONSTRUCTOR."
  (let ((name (bottega-sigillo--globally constructor)))
    (pcase (bottega--builtin-key name)
      ('zero `(eql ,it 0))
      ('suc `(> ,it 0))
      ('true it)
      ('false `(not ,it))
      ((or 'cons 'just) `(consp ,it))
      ((or 'nothing (pred (eq bottega--nil))) `(null ,it))
      (_ `(eq (car ,it) ',(bottega--constructor-tag name))))))

(defun bottega-sigillo--fields (state count constructor it)
  "The code that reads each argument of CONSTRUCTOR, after COUNT, from IT."
  (let* ((name (bottega-sigillo--globally constructor))
         (erased (bottega--mask-of name))
         (kept (seq-remove (lambda (position) (nth position erased)) (number-sequence 0 (1- (length erased))))))
    (seq-map (lambda (position)
               (if (nth position erased) ''tipo
                 (pcase (cons (bottega--builtin-key name) (seq-position kept position))
                   ('(suc . 0) `(1- ,it))
                   ('(cons . 0) `(car ,it))
                   ('(cons . 1) `(cdr ,it))
                   ('(just . 0) `(car ,it))
                   (`(,_ . ,index) `(nth ,(1+ index) ,it)))))
             (seq-drop (cdr (bottega-sigillo--order state constructor)) count))))

(defun bottega-sigillo--case (state env count constructor case go it given)
  "The code, in STATE and ENV, of CASE, for CONSTRUCTOR after COUNT parameters.
GO is the loop, IT what it is on, and GIVEN what else it has."
  (pcase-let* ((`(constructor ,type ,former)
                (sigillo-signature-entry (bottega-sigillo-signature state) constructor))
               (binders (seq-drop (car (sigillo-term-telescope type)) count))
               (fields (bottega-sigillo--fields state count constructor it))
               ;; A field has a name of its own, and is read once.
               (symbols (seq-map-indexed (lambda (_ index) (bottega-sigillo--own 'part env index)) fields))
               (parts (seq-mapn (lambda (symbol field) (if (equal field ''tipo) field symbol))
                                symbols fields))
               (recursive (seq-keep (pcase-lambda (`((,_ ,type) . ,part))
                                      (and (eq (car (sigillo-term-spine type)) former) part))
                                    (seq-mapn #'cons binders parts))))
    (bottega-sigillo--let
     (seq-mapn #'list symbols fields)
     (bottega-sigillo--under state env case
                             (append (seq-map (lambda (part) `(code ,part)) parts)
                                     (seq-map (lambda (part) `(hypothesis ,go ,(length given) ,part))
                                              recursive)
                                     (seq-map (lambda (symbol) `(code ,symbol)) given))))))

(defun bottega-sigillo--under (state env term entries)
  "The code of TERM, a function, on ENTRIES, in STATE and ENV."
  (pcase (cons term entries)
    (`((lam (,x) ,body) ,entry . ,rest)
     (bottega-sigillo--under state (cons (cons x entry) env) body rest))
    (_ (bottega--funcall-all (bottega-sigillo--code state env term)
                             (seq-map (lambda (entry) (bottega-sigillo--entry entry nil env)) entries)))))

;;;; A define, and a module

(defun bottega-sigillo-defun (state name)
  "The defun of the global NAME from what Sigillo accepted in STATE, or nil."
  (pcase (sigillo-signature-entry (bottega-sigillo-signature state) (bottega-sigillo-name name))
    ((and (or `(defined ,_ ,body) `(computed ,_ ,body ,_ ,_))
          (guard (not (and bottega-sigillo-accelerate
                           (assq (bottega--builtin-key name) bottega--el-fast)))))
     (let* ((symbols (seq-map-indexed (lambda (erased index)
                                        (if erased ''tipo (bottega-sigillo--own 'x nil index)))
                                      (bottega--mask-of name)))
            (code (bottega-sigillo--under state nil body (seq-map (lambda (symbol) `(code ,symbol)) symbols))))
       `(defun ,(bottega--elisp-name name)
            ,(seq-map (lambda (symbol) (bottega-sigillo--parameter symbol code)) (seq-filter #'symbolp symbols))
          ,code)))))

(defun bottega-sigillo-module (path feature)
  "The module at PATH as FEATURE, judged: (STATE THEOREMS . DEFUNS).
A define that Sigillo accepted has the code of its term; another has that of
its clauses."
  (let ((forms (bottega--read-module-forms path)))
    (cdr (bottega-with-checked (bottega--normal path) forms
           (let* ((state (bottega-sigillo-judge-all))
                  (bottega-elisp-source (lambda (name) (bottega-sigillo-defun state name))))
             (cons state (bottega--module-forms forms feature)))))))

;;;; The command line

(defun bottega-sigillo-batch-check ()
  "Judge the modules named on the command line.
Print what Sigillo did not accept, and leave Emacs with 1 if it refused anything:
what is beyond the translation is no error."
  (let ((refused
         (seq-mapcat
          (lambda (path)
            (let* ((state (car (bottega-sigillo-module (expand-file-name path) "m")))
                   (outcomes (reverse (bottega-sigillo-outcomes state)))
                   (others (seq-remove (lambda (entry) (equal (cdr entry) '(judged))) outcomes)))
              (princ (format "%s: %d of %d judged\n" path
                             (- (length outcomes) (length others)) (length outcomes)))
              (seq-do (pcase-lambda (`(,name ,word ,why)) (princ (format "  %s: %s: %s\n" name word why)))
                      others)
              (seq-filter (lambda (entry) (eq (cadr entry) 'refused)) others)))
          command-line-args-left)))
    (kill-emacs (if refused 1 0))))

(defun bottega-sigillo-batch-compile ()
  "Print the Emacs Lisp of a module, as `bottega-batch-compile', from the judged terms.
The command line has MODULE and FEATURE."
  (pcase-let* ((`(,path ,feature) command-line-args-left)
               (`(,_ ,theorems . ,defuns) (bottega-sigillo-module (expand-file-name path) feature))
               (coding-system-for-write 'utf-8-unix))
    (princ (bottega--elisp-text (file-name-nondirectory path) feature theorems defuns))
    (kill-emacs 0)))

(provide 'bottega-sigillo-elisp)

;; Local Variables:
;; byte-compile-warnings: (not docstrings)
;; End:
;;; bottega-sigillo-elisp.el ends here
