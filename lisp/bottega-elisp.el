;;; bottega-elisp.el --- a checked module, compiled to Emacs Lisp  -*- lexical-binding: t -*-

;; Copyright (C) 2026 Alvise Vitturi
;; SPDX-License-Identifier: LGPL-3.0-or-later

;;; Commentary:
;; The Emacs Lisp backend: defines become defuns, the type arguments and the theorems are
;; erased, the values are Emacs's own.
;;
;; The code is built as data and printed. Emacs's nil is both a symbol and the empty list: the
;; code says `bt-el-nil' where it means the symbol (false, an empty list as a value), and nil
;; where it means an empty list of parameters. `bottega--el-real' makes it real code again.

;;; Code:

(require 'bottega-check)

(defvar bt-el-nil (make-symbol "nil"))

;;; --- what each global is, at run time ---

(defun bt-erasure-mask (type)
  "For each binder of TYPE: t if it is erased (its domain is a universe)."
  (named-let loop ((v (bt-force type)) (l 0))
    (if (bt-vpi-p v)
        (let ((e (bt-vtype-p (bt-force (bt-vpi-dom v)))))
          (cons e (loop (bt-force (bt-pi-codomain v (bt-vvar l))) (1+ l))))
      nil)))

(defun bt-last-codomain (type)
  (let ((v (bt-force type)) (l 0))
    (while (bt-vpi-p v) (setq v (bt-force (bt-pi-codomain v (bt-vvar l))) l (1+ l)))
    v))

(defun bt-type-former-p (type) (bt-vtype-p (bt-last-codomain type)))

(defun bt-global-arity (n)
  (let ((g (bt-lookup n)))
    (if (eq (bt-global-kind g) 'def) (car (bt-global-info g)) (length (bt-erasure-mask (bt-global-type g))))))

(defun bt-mask-of (n) (cl-subseq (bt-erasure-mask (bt-global-type (bt-lookup n))) 0 (bt-global-arity n)))

(defun bt-theorem-p (n)
  (let ((type (bt-global-type (bt-lookup n))))
    (or (bt-proposition-p type)
        (let ((v (bt-last-codomain type)))
          (and (bt-vglob-p v) (eq (bt-display-name (bt-vglob-name v)) 'So))))))

(defun bt-computes-p (n)
  (let ((g (bt-lookup n)))
    (and (memq (bt-global-kind g) '(def con extern)) (not (bt-type-former-p (bt-global-type g))))))

(defun bt-canonical-proof (n)
  "A call to a theorem does not run: → (binders . value), or nil."
  (let ((g (bt-lookup n)))
    (and g (or (eq (bt-global-kind g) 'def) (bt-builtin-is n 'refl))
         (let ((v (bt-force (bt-global-type g))) (l 0))
           (while (bt-vpi-p v) (setq v (bt-force (bt-pi-codomain v (bt-vvar l))) l (1+ l)))
           (and (bt-vglob-p v)
                (let* ((s (bt-vglob-name v))
                       (value (cond ((and (bt-builtin 'tt) (or (eq (bt-display-name s) 'So) (bt-builtin-is s 'unit)))
                                     (bt-construct (bt-builtin 'tt) nil))
                                    ((and (bt-builtin 'refl) (bt-builtin-is s 'eq))
                                     (bt-construct (bt-builtin 'refl)
                                                   (cl-loop for e in (bt-mask-of (bt-builtin 'refl)) unless e collect ''prova)))
                                    (t nil))))
                  (and value (cons l value))))))))

;;; --- names ---

(defvar bt-el-names nil)
(defvar bt-el-feature nil)
(defvar bt-el-exported nil)
(defvar bt-el-counter nil)
(defvar bt-el-used nil)

(defun bt-elisp-name (n)
  (or (gethash n bt-el-names)
      (let* ((base (format "%s%s%s" bt-el-feature (if (memq n bt-el-exported) "-" "--") (bt-display-name n)))
             (taken (hash-table-values bt-el-names))
             (k 2) (s (intern base)))
        (while (memq s taken) (setq s (intern (format "%s~%s" base k)) k (1+ k)))
        (puthash n s bt-el-names))))

(defun bt-el-fresh (x)
  (bt-set-box bt-el-counter (1+ (bt-unbox bt-el-counter)))
  (intern (format "%s_%s" (if (eq x '_) "x" x) (bt-unbox bt-el-counter))))

(defun bt-el-underscore (s) (intern (format "_%s" s)))

(defun bt-use (n) (bt-set-box bt-el-used (append (bt-unbox bt-el-used) (list n))))

;;; --- terms ---

(defun bt-compile-term (tm env)
  (pcase tm
    (`[tvar ,i] (nth i env))
    (`[tann ,e ,_] (bt-compile-term e env))
    (`[tstr ,s] s)
    (`[tnum ,n] n)
    ((or (pred bt-tpi-p) (pred bt-ttype-p)) ''tipo)
    (`[tlam ,x ,_ ,body]
     (let* ((v (bt-el-fresh x)) (b (bt-compile-term body (cons v env))))
       `(lambda (,(if (bt-occurs-p v b) v (bt-el-underscore v))) ,b)))
    ((or `[tmeta ,_] `[timeta ,_]) (error "bottega: an unsolved metavariable reached the compiler"))
    (_ (pcase-let* ((`(,head . ,args) (bt-spine-of tm))
                    (proof (and (bt-tglob-p head) (bt-canonical-proof (bt-tglob-name head)))))
         (if proof
             (bt-compile-proof proof (length args))
           (bt-compile-application head (mapcar (lambda (a) (bt-compile-term a env)) args) env))))))

(defun bt-compile-proof (proof given)
  "PROOF, a canonical proof with its binders, once it has GIVEN of its arguments."
  (let ((b (cdr proof)))
    (dotimes (_ (max 0 (- (car proof) given)) b)
      (setq b `(lambda (,(bt-el-underscore (bt-el-fresh 'p))) ,b)))))

(defun bt-funcall-all (f args) (dolist (a args f) (setq f `(funcall ,f ,a))))

(defun bt-compile-application (head args env)
  (if (bt-tglob-p head)
      (let* ((n (bt-tglob-name head)) (g (bt-lookup n)))
        (if (or (eq (bt-global-kind g) 'data) (bt-type-former-p (bt-global-type g)))
            ''tipo
          (let ((arity (bt-global-arity n)))
            (if (< (length args) arity)
                (bt-partial n args arity)
              (bt-funcall-all (bt-saturated n (cl-subseq args 0 arity)) (nthcdr arity args))))))
    (bt-funcall-all (bt-compile-term head env) args)))

(defun bt-saturated (n args)
  "A global with all its arguments: the type arguments are dropped here."
  (let ((kept (cl-loop for a in args for e in (bt-mask-of n) unless e collect a)))
    (if (eq (bt-global-kind (bt-lookup n)) 'con)
        (bt-construct n kept)
      (if (eq (bt-builtin-key n) 'if)
          `(if ,@kept)
        (bt-use n)
        `(,(bt-elisp-name n) ,@kept)))))

(defun bt-partial (n args arity)
  "A global with some of its arguments: a lambda for each one missing."
  (let* ((mask (bt-mask-of n))
         (erased (lambda (i) (and (< i (length mask)) (nth i mask))))
         (given (cl-loop for a in args for i from 0
                         collect (if (or (symbolp a) (funcall erased i)) a (bt-el-fresh 'p))))
         (missing (cl-loop for i from (length args) below arity
                           collect (if (funcall erased i) (bt-el-underscore (bt-el-fresh 'a)) (bt-el-fresh 'a))))
         (body (bt-saturated n (append given missing)))
         (lets (cl-loop for g in given for a in args for i from 0
                        unless (or (symbolp a) (funcall erased i)) collect `(,g ,a))))
    (dolist (m (reverse missing)) (setq body `(lambda (,m) ,body)))
    (if (null lets) body `(let ,lets ,body))))

(defun bt-construct (n kept)
  (let ((key (bt-builtin-key n)))
    (cond ((eq key 'zero) 0)
          ((eq key 'suc) `(1+ ,(car kept)))
          ((eq key 'true) t)
          ((memq key (list 'false bt-nil 'nothing)) bt-el-nil)
          ((eq key 'cons) `(cons ,(car kept) ,(cadr kept)))
          ((eq key 'just) `(list ,(car kept)))
          (t `(list ',(bt-constructor-tag n) ,@kept)))))

(defun bt-constructor-tag (n) (intern (format "%s" (bt-display-name n))))

;;; --- patterns: → (tests . bindings), bindings: ((slot . expression) …) ---

(defun bt-compile-pattern (p e)
  (pcase p
    (`[pvar ,slot] (cons nil (list (cons slot e))))
    (`[pdot] (cons nil nil))
    (`[pcon ,k ,args]
     (let* ((kept (cl-loop for a in args for er in (bt-mask-of k) collect (cons a er)))
            (erased-binds (cdr (bt-el-patterns (cl-loop for a in kept when (cdr a) collect (car a)) (lambda (_) ''tipo))))
            (real (cl-loop for a in kept unless (cdr a) collect (car a)))
            (key (bt-builtin-key k))
            (ta (cond ((eq key 'zero) (cons `((eql ,e 0)) nil))
                      ((eq key 'suc) (cons `((> ,e 0)) (list `(1- ,e))))
                      ((eq key 'true) (cons (list e) nil))
                      ((eq key 'false) (cons `((not ,e)) nil))
                      ((memq key (list bt-nil 'nothing)) (cons `((null ,e)) nil))
                      ((eq key 'cons) (cons `((consp ,e)) (list `(car ,e) `(cdr ,e))))
                      ((eq key 'just) (cons `((consp ,e)) (list `(car ,e))))
                      (t (cons `((consp ,e) (eq (car ,e) ',(bt-constructor-tag k)))
                               (cl-loop for i below (length real) collect `(nth ,(1+ i) ,e))))))
            (sub (bt-el-patterns real (lambda (i) (nth i (cdr ta))))))
       (cons (append (car ta) (car sub)) (append erased-binds (cdr sub)))))))

(defun bt-el-patterns (ps expression-of)
  (let ((tests nil) (binds nil) (i 0))
    (dolist (p ps (cons tests binds))
      (let ((r (bt-compile-pattern p (funcall expression-of i))))
        (setq tests (append tests (car r)) binds (append binds (cdr r)) i (1+ i))))))

;;; --- defines ---

(defconst bt-el-fast
  `((plus . ,(lambda (a b) `(+ ,a ,b))) (monus . ,(lambda (a b) `(max 0 (- ,a ,b)))) (times . ,(lambda (a b) `(* ,a ,b)))
    (leq\? . ,(lambda (a b) `(<= ,a ,b))) (lt\? . ,(lambda (a b) `(< ,a ,b))) (nat-eq\? . ,(lambda (a b) `(= ,a ,b)))))

(defconst bt-el-externs
  '((%concat (a b) (concat a b))
    (%show (n) (number-to-string n))
    (%contains\? (s x) (and (string-search x s) t))
    (%distinct\? (a b) (not (string= a b)))
    (%string-length (s) (length s))
    (%substring (s a b) (let* ((n (length s)) (a (min a n))) (substring s a (max a (min b n)))))
    (%split (s sep) (let (case-fold-search) (split-string s (regexp-quote sep))))))

(defvar bottega-elisp-source nil
  "A function that gives the defun of a global in its own way, or nil where it has none.
With nil every global is compiled from its clauses.  See bottega-sigillo-elisp.el.")

(defun bt-compile-global (n)
  (or (and bottega-elisp-source (funcall bottega-elisp-source n)) (bt-compile-clauses-of n)))

(defun bt-compile-clauses-of (n)
  (let* ((g (bt-lookup n))
         (kept-params (cl-loop for e in (bt-mask-of n) unless e collect (bt-el-fresh 'a)))
         (name (bt-elisp-name n)))
    (pcase (bt-global-kind g)
      ('def
       (let ((fast (cdr (assq (bt-builtin-key n) bt-el-fast))))
         (if fast
             `(defun ,name ,kept-params ,(apply fast kept-params))
           (let* ((body (bt-compile-clauses n kept-params))
                  (params (mapcar (lambda (p) (if (bt-occurs-p p body) p (bt-el-underscore p))) kept-params)))
             `(defun ,name ,params ,body)))))
      ('extern
       (let ((tr (cdr (assq (car (car (bt-global-info g))) bt-el-externs))))
         (if tr
             `(defun ,name ,(car tr) ,(cadr tr))
           (bt-oops "~a: the extern ~a has no Emacs Lisp translation yet" (bt-display-name n) (car (car (bt-global-info g))))))))))

(defun bt-compile-clauses (n kept-params)
  "Every clause: its tests, then its body with the pattern variables bound."
  (let* ((clauses (cdr (bt-global-info (bt-lookup n))))
         (args (named-let loop ((mask (bt-mask-of n)) (ps kept-params))
                 (cond ((null mask) nil)
                       ((car mask) (cons ''tipo (loop (cdr mask) ps)))
                       (t (cons (car ps) (loop (cdr mask) (cdr ps)))))))
         (compiled
          (mapcar (lambda (c)
                    (let* ((tb (bt-el-patterns (bt-rt-clause-patterns c) (lambda (i) (nth i args))))
                           (slots (cl-loop repeat (bt-rt-clause-size c) collect (bt-el-fresh 's)))
                           (body (bt-compile-term (bt-rt-clause-body c) (reverse slots)))
                           (used (cl-loop for s in slots for i from 0
                                          when (bt-occurs-p s body)
                                          collect `(,s ,(let ((b (assq i (cdr tb)))) (if b (cdr b) bt-el-nil))))))
                      (list (car tb) (if (null used) body `(let* ,used ,body)))))
                  clauses))
         (stuck `(error ,(format "bottega: %s has no case for these arguments" (bt-display-name n)))))
    (cond
     ((null compiled) stuck)
     ((null (car (car compiled))) (cadr (car compiled)))
     (t `(cond
          ,@(mapcar (lambda (c)
                      (pcase c
                        (`(nil ,body) `(t ,body))
                        (`((,test) ,body) `(,test ,body))
                        (`(,tests ,body) `((and ,@tests) ,body))))
                    compiled)
          ,@(if (null (car (car (last compiled)))) nil `((t ,stuck))))))))

(defun bt-occurs-p (x e)
  (cond ((eq x e) t)
        ((consp e) (or (bt-occurs-p x (car e)) (bt-occurs-p x (cdr e))))
        (t nil)))

;;; --- a module ---

(defun bt-module-declaration-order (forms)
  "The names a module declares, in order: (define x …), (claim x …)."
  (delete-dups
   (cl-loop for d in (mapcar #'bt-syntax->datum forms)
            when (and (consp d) (memq (car d) '(define claim)))
            collect (if (consp (cadr d)) (car (cadr d)) (cadr d)))))

(defun bt-module-forms (forms feature)
  "In the state of a checked module of FORMS: (theorems . defuns), its defines as FEATURE."
  (let* ((written (bt-module-declaration-order forms))
         (made (sort (cl-remove-if (lambda (x) (memq x written)) (hash-table-keys bt-own))
                     (lambda (a b) (string< (symbol-name a) (symbol-name b)))))
         (own (cl-loop for x in (append written made) when (bt-lookup (bt-scope-ref x)) collect (bt-scope-ref x)))
         (theorems (cl-remove-if-not (lambda (n) (and (bt-global-kind-p n 'def) (bt-theorem-p n))) own))
         (exported (cl-remove-if-not (lambda (n) (and (bt-global-kind-p n 'def) (bt-computes-p n) (not (bt-theorem-p n)))) own)))
    (let ((bt-el-names (make-hash-table :test 'eq))
          (bt-el-feature feature)
          (bt-el-exported exported)
          (bt-el-used (bt-box exported))
          (bt-el-counter (bt-box 0))
          (done (make-hash-table :test 'eq))
          (acc nil))
      (let (todo)
        (while (setq todo (cl-remove-if (lambda (n) (gethash n done)) (bt-unbox bt-el-used)))
          (let ((n (car todo)))
            (puthash n t done)
            (when (memq (bt-global-kind (bt-lookup n)) '(def extern))
              (push (bt-compile-global n) acc)))))
      (cons (mapcar (lambda (n) (cons (bt-display-name n)
                                      (bt-term->sexp nil (or (bt-signature-of n) (bt-reify 0 (bt-global-type (bt-lookup n)))))))
                    theorems)
            (nreverse acc)))))

(defun bottega-module->elisp (path feature)
  "The Emacs Lisp text of the module at PATH, as FEATURE."
  (let* ((forms (bt-read-module-forms path))
         (r (cdr (bottega-with-checked (bt-normal path) forms (bt-module-forms forms feature)))))
    (bt-elisp-text (file-name-nondirectory path) feature (car r) (cdr r))))

(defun bt-elisp-text (file feature theorems forms)
  (concat
   (format ";;; %s.el --- compiled by bottega from %s  -*- lexical-binding: t; coding: utf-8 -*-\n\n" feature file)
   ";;; Commentary:\n"
   (format ";; Generated: do not edit. Edit %s and compile it again with\n;;   emacs --batch -l bottega -f bottega-batch-compile %s %s\n" file file feature)
   ";; Every definition was checked by bottega's kernel before being compiled; types are erased.\n"
   (if (null theorems)
       ""
     (concat ";;\n;; Theorems proved in the module, left out of the code:\n"
             (mapconcat (lambda (th) (bt-format ";;   ~a : ~s\n" (car th) (cdr th))) theorems "")))
   "\n;;; Code:\n\n"
   (mapconcat #'bt-show-elisp forms "\n\n")
   (format "\n\n(provide '%s)\n;;; %s.el ends here\n" feature feature)))

;;; --- printing Emacs Lisp ---

(defun bt-symbol-text (s)
  (let ((str (symbol-name s)) (i -1))
    (mapconcat (lambda (c)
                 (setq i (1+ i))
                 (if (or (memq c '(?\s ?\( ?\) ?\[ ?\] ?\" ?' ?` ?, ?\; ?# ?\\))
                         (and (= i 0) (memq c '(?? ?.))))
                     (string ?\\ c)
                   (string c)))
               str "")))

(defun bt-atom-text (x)
  (cond ((eq x bt-el-nil) "nil")
        ((symbolp x) (bt-symbol-text x))
        ((stringp x) (concat "\"" (replace-regexp-in-string
                                   "[\\\"\n\t]"
                                   (lambda (m) (pcase m ("\\" "\\\\\\\\") ("\"" "\\\\\"") ("\n" "\\\\n") ("\t" "\\\\t")))
                                   x)
                             "\""))
        ((integerp x) (number-to-string x))
        (t (error "bottega: cannot print %S" x))))

(defun bt-flat (x)
  (cond ((and (consp x) (eq (car x) 'quote) (consp (cdr x)) (null (cddr x))) (concat "'" (bt-flat (cadr x))))
        ((listp x) (concat "(" (mapconcat #'bt-flat x " ") ")"))
        (t (bt-atom-text x))))

(defun bt-show-elisp (x &optional indent)
  "One line when it fits; otherwise the head and first argument, the rest below."
  (let* ((indent (or indent 0)) (one (bt-flat x)))
    (if (or (not (consp x)) (eq (car x) 'quote) (<= (+ indent (length one)) 96))
        one
      (let* ((head (bt-flat (car x)))
             (pad (make-string (+ indent 2) ?\s))
             (rest (cdr x))
             (on-line (min (length rest) (pcase (car x) ('defun 2) ((or 'lambda 'let* 'let 'if) 1) (_ 0)))))
        (concat "(" head
                (mapconcat (lambda (y) (concat " " (bt-flat y))) (cl-subseq rest 0 on-line) "")
                (mapconcat (lambda (y) (concat "\n" pad (bt-show-elisp y (+ indent 2)))) (nthcdr on-line rest) "")
                ")")))))

(defun bt-el-real (x)
  "The code built, as code: the symbol nil is nil."
  (cond ((eq x bt-el-nil) nil)
        ((consp x) (cons (bt-el-real (car x)) (bt-el-real (cdr x))))
        (t x)))

(defun bottega-batch-check ()
  "Check the modules named on the command line; on the first that fails, exit with 1.
emacs --batch -l bottega -f bottega-batch-check MODULE..."
  (while command-line-args-left
    (let ((module (pop command-line-args-left)))
      (condition-case err
          (progn (bottega-check-file (expand-file-name module))
                 (message "%s: checked" module))
        (bottega-error (message "%s" (bt-error-message err)) (kill-emacs 1))))))

(defun bottega-batch-compile ()
  "emacs --batch -l bottega -f bottega-batch-compile MODULE FEATURE: the text, on standard output."
  (let ((module (pop command-line-args-left)) (feature (pop command-line-args-left)))
    (condition-case err
        (let ((coding-system-for-write 'utf-8-unix) (locale-coding-system 'utf-8-unix))
          (princ (bottega-module->elisp (expand-file-name module) feature)))
      (bottega-error (message "%s" (bt-error-message err)) (kill-emacs 1)))))

(provide 'bottega-elisp)

;; Local Variables:
;; byte-compile-warnings: (not docstrings)
;; read-symbol-shorthands: (("bt-" . "bottega--"))
;; End:
;;; bottega-elisp.el ends here
