;;; bottega-line.el --- a line written at a prompt, after a module  -*- lexical-binding: t -*-

;; Copyright (C) 2026 Alvise Vitturi
;; SPDX-License-Identifier: LGPL-3.0-or-later

;;; Commentary:
;; A prompt where one writes bottega (Scalpello's banco) keeps what was declared so far as a
;; module, and checks each new line after it. A line is declarations, which the module gains, or
;; one term, whose type the kernel infers: the prompt decides from the type what to do with it
;; (a plan is followed, anything else is shown).
;;
;; A value comes back from Emacs Lisp, where the types are erased: an empty list, false and
;; nothing are all nil. To write it again as a term, the line's type says how it is made: its
;; shape, worked out here while the kernel still knows the types, and plain data after, so that
;; the value can be shown when it arrives, later, without the kernel.

;;; Code:

(require 'bottega-check)
(require 'bottega-elisp)

(defun bt-line-declaration-p (stx)
  (let ((p (bt-syntax-list stx)))
    (and (consp p) (memq (bt-stx-e (car p)) (cons 'require bt-declaration-keywords)))))

(defun bt-line-declared (stx)
  "What a declaration names: (KEYWORD NAME)."
  (let* ((d (bt-syntax->datum stx)) (name (cadr d)))
    (list (car d) (if (consp name) (car name) name))))

;;; --- the shape of a type: how its values are made in Emacs Lisp ---

;; A shape is string, nat, opaque, or (data ID): ID names an entry of the table, ((ID
;; CONSTRUCTOR…) …), and a constructor is (NAME KEY FIELD-SHAPES…), KEY its builtin key if it has
;; one (true, false, nil, cons, nothing, just, zero, suc). Only the arguments that are not erased
;; are fields: those are what the compiled value carries (bottega-elisp.el, bt-construct).

(defun bt-line-shape (type)
  "The shape of TYPE, a value: (TABLE . SHAPE)."
  (let ((table nil))
    (cl-labels
        ((shape (v)
           (let ((v (bt-force v)))
             (pcase v
               (`[vglob ,n ,sp ,_]
                (cond ((bt-builtin-is n 'string) 'string)
                      ((bt-builtin-is n 'nat) 'nat)
                      ((bt-global-kind-p n 'data) (data v n sp))
                      (t 'opaque)))
               (_ 'opaque))))
         (data (v n sp)
           (let ((id (bt-format "~s" (bt-term->sexp nil (bt-reify 0 v)))))
             (unless (assoc id table)
               (let ((entry (list id)))
                 (push entry table)
                 (setcdr entry (mapcar (lambda (k) (constructor k sp)) (bt-global-info (bt-lookup n))))))
             (list 'data id)))
         (constructor (k sp)
           (let ((v (bt-force (bt-global-type (bt-lookup k)))) (i 0) (l 0) fields)
             (while (bt-vpi-p v)
               (let ((dom (bt-force (bt-vpi-dom v))))
                 (unless (bt-vtype-p dom) (push (shape dom) fields))
                 (setq v (bt-force (bt-pi-codomain v (if (< i (length sp)) (car (nth i sp)) (bt-vvar l))))
                       i (1+ i) l (1+ l))))
             (cons (bt-display-name k) (cons (bt-builtin-key k) (nreverse fields))))))
      (let ((s (shape type)))
        (cons table s)))))

;;; --- the line ---

(defun bottega-line (path text line)
  "LINE, written after the module TEXT (at PATH, for relative requires, or nil).
→ (declaration (KEYWORD NAME) …) if LINE declares, checked with the module;
or (expression TYPE HEAD SHAPE INNER INNER-SHAPE) if it is one term: TYPE its
type as written, HEAD the name of its head (Cmd, String…), SHAPE how its
values are made (`bottega-show-value'); INNER and INNER-SHAPE the same of the
head's last argument, if it has one: what a plan answers.
A bottega-error otherwise, with the line's position."
  (let* ((module (bottega-read-forms text "<session>"))
         (forms (bottega-read-forms line "<line>")))
    (cond
     ((null forms) (bt-oops "nothing written"))
     ((cl-every #'bt-line-declaration-p forms)
      (bottega-with-checked path (append module forms) nil)
      (cons 'declaration (mapcar #'bt-line-declared forms)))
     ((cdr forms) (bt-oops "one term at a time, or declarations"))
     (t
      (cdr (bottega-with-checked path module
             (let* ((levels (bt-levels-snapshot))
                    (inferred (bt-infer bt-empty-ctx (bt-parse-expr (car forms))))
                    (type (bt-force (cdr inferred)))
                    (written (bt-show bt-empty-ctx type))
                    (head (pcase type (`[vglob ,n ,_ ,_] (bt-display-name n)))))
               (bt-levels-restore levels)
               (when (bt-unsolved-p written)
                 (bt-oops "the type of this line is not known: ~s; write (the TYPE …)" written))
               (let ((inner (pcase type (`[vglob ,_ ,(and sp (pred consp)) ,_] (car (car (last sp)))))))
                 (list 'expression (bt-format "~s" written) head (bt-line-shape type)
                       (and inner (bt-format "~s" (bt-show bt-empty-ctx inner)))
                       (and inner (bt-line-shape inner)))))))))))

;;; --- the value of a line ---

(defun bottega-line-value (path text line type feature)
  "The value of LINE, of TYPE (as written), after the module TEXT: computed.
The module's defines become functions FEATURE-NAME, now, as `bottega-load'
makes them, without a file. A bottega-error if it does not check."
  (let* ((forms (bottega-read-forms (format "%s\n(claim this-line %s)\n(define this-line %s)\n" text type line)
                                    "<session>"))
         (r (cdr (bottega-with-checked path forms (bt-module-forms forms (symbol-name feature))))))
    (dolist (d (cdr r)) (eval (bt-el-real d) t))
    (funcall (intern (format "%s-this-line" feature)))))

;;; --- a value, written again as a term ---

(defun bt-line-string (s)
  (concat "\"" (replace-regexp-in-string
                "[\\\"\n\t]" (lambda (m) (pcase m ("\\" "\\\\") ("\"" "\\\"") ("\n" "\\n") ("\t" "\\t"))) s t t)
          "\""))

(defun bottega-show-value (shape value)
  "VALUE, compiled, written as the term it is.
SHAPE is what `bottega-line' gave for its type."
  (let ((table (car shape)))
    (cl-labels
        ((show (s x)
           (pcase s
             ('string (if (stringp x) (bt-line-string x) (format "%S" x)))
             ('nat (format "%s" x))
             (`(data ,id) (data (cdr (assoc id table)) x))
             (_ "…")))
         (made (k fields)
           (if (null fields) (format "%s" (car k))
             (concat "(" (format "%s" (car k)) " "
                     (mapconcat #'identity (cl-mapcar #'show (cddr k) fields) " ") ")")))
         (by-key (cs key) (cl-find key cs :key #'cadr))
         (data (cs x)
           (cond
            ;; a list: (list a b …)
            ((by-key cs 'cons)
             (let ((item (car (cddr (by-key cs 'cons)))))
               (concat "(list" (mapconcat (lambda (y) (concat " " (show item y))) x "") ")")))
            ((by-key cs 'just)
             (if (null x) "nothing" (concat "(just " (show (car (cddr (by-key cs 'just))) (car x)) ")")))
            ((by-key cs 'true) (if x "true" "false"))
            ((by-key cs 'zero) (format "%s" x))
            (t (let ((k (and (consp x) (cl-find (car x) cs :key (lambda (k) (intern (format "%s" (car k))))))))
                 (if k (made k (cdr x)) (format "%S" x)))))))
      (show (cdr shape) value))))

(provide 'bottega-line)

;; Local Variables:
;; read-symbol-shorthands: (("bt-" . "bottega--"))
;; End:
;;; bottega-line.el ends here
