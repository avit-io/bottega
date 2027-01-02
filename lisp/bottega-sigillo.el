;;; bottega-sigillo.el --- what Bottega checked, said again to Sigillo  -*- lexical-binding: t -*-

;; Copyright (C) 2026 Alvise Vitturi
;; SPDX-License-Identifier: LGPL-3.0-or-later

;;; Commentary:
;; Sigillo (avit-io/sigillo) is a small kernel in which a type is declared with its ways in and
;; its way out, and nothing else is built in: no pattern matching, no recursion, no K.  Here a
;; declaration that Bottega has checked is written again as Sigillo's, and Sigillo judges it:
;;
;;   a data      is a `seal': the eliminator and its compute lines are written from the constructors
;;   a define    is a `lam', and its clauses a tree of eliminators; a recursive call is the
;;               induction hypothesis
;;   a clause    is also a `same': the define, on what the clause takes, is the body of the clause
;;   a number    is a literal of Sigillo, and so is a text; an extern is one of its operations
;;
;; The arithmetic of the prelude is computed by Emacs there as here, but Sigillo does not take it
;; from here that + is the sum: it holds the define to the equations of the sum first.
;;
;; Nothing here is trusted with a proof: a term that is wrong does not have its type, and Sigillo
;; refuses it.  Trusted is what a statement becomes: `bottega-sigillo--term' on a type, and
;; `bottega-sigillo--seal-command'; and the texts and operations of Sigillo.  The `same' lines hold
;; a function to its clauses.
;;
;; Each name has an outcome:
;;
;;   (judged)            Sigillo accepted it, and what it stands on
;;   (beyond REASON)     there is no translation yet
;;   (refused MESSAGE)   there is one, and Sigillo says no
;;
;; What is beyond, today: an open data; recursion deeper than one constructor; a match on a type
;; whose indices are computed, or have a variable twice, which is what K is about; a data that is an
;; argument of another in its own constructors, as a tree with a list of trees, is refused.
;;
;; Sigillo has only numerals for levels, and Bottega has variables: each global is said once for
;; each of the levels it is used at (bottega-sigillo-level.el).
;;
;; Sigillo is not needed to load this file, only to judge: `bottega-sigillo-available-p'.

;;; Code:

(require 'seq)
(require 'bottega-elisp)
(require 'bottega-sigillo-level)

(declare-function sigillo-run "ext:sigillo" (signature form))
(declare-function sigillo-answer-good-p "ext:sigillo" (answer))
(declare-function sigillo-signature-empty "ext:sigillo-signature" ())
(declare-function sigillo-signature-entry "ext:sigillo-signature" (signature name))
(declare-function sigillo-context-env "ext:sigillo-check" (context))
(declare-function sigillo-check-level "ext:sigillo-check" (signature context term))
(declare-function sigillo-eval "ext:sigillo-eval" (signature env term))
(declare-function sigillo-quote "ext:sigillo-same" (signature names value))
(declare-function sigillo-term-apply "ext:sigillo-term" (head arguments))
(declare-function sigillo-term-free "ext:sigillo-term" (term))
(declare-function sigillo-term-fresh "ext:sigillo-term" (name avoid))
(declare-function sigillo-term-name-p "ext:sigillo-term" (object))
(declare-function sigillo-term-pi "ext:sigillo-term" (binders result))
(declare-function sigillo-term-spine "ext:sigillo-term" (term))
(declare-function sigillo-term-subst "ext:sigillo-term" (term bindings))
(declare-function sigillo-term-telescope "ext:sigillo-term" (type))

(defun bottega-sigillo-available-p ()
  "Whether Sigillo is there, on the `load-path'."
  (require 'sigillo nil t))

(define-error 'bottega-sigillo-beyond "Not said to Sigillo")

(defun bottega-sigillo--beyond (format &rest arguments)
  "Leave the translation: what FORMAT and ARGUMENTS say has none."
  (signal 'bottega-sigillo-beyond (list (apply #'format format arguments))))

(defconst bottega-sigillo-largest-numeral 200
  "The largest number that is written as so many successors.
In a data, as a seal of Sigillo has no literals, and in the motive of a match at a number.")

(defconst bottega-sigillo-arithmetic
  '((plus . +) (monus . -) (times . *) (leq? . <=) (lt? . <) (nat-eq? . =))
  "For the key of each builtin that Emacs computes, the word of Sigillo.")

(defconst bottega-sigillo-operations
  '((%concat concat) (%show show) (%string-length length) (%substring substring)
    (%contains? contains truth) (%distinct? distinct truth) (%split split pieces))
  "For each primitive of an extern, the word of Sigillo and what it is given.")

;;;; What has been said so far

;; (state SIGNATURE FAMILIES CONSTRUCTORS OUTCOMES)
;;
;; SIGNATURE is Sigillo's.  The others are alists:
;;   FAMILIES       the name of a sealed type, to (family PARAMETERS INDICES ELIMINATOR NAMES):
;;                  how many of its arguments are parameters, how many indices, its constructors
;;   CONSTRUCTORS   the name of a constructor, to the order of its arguments: which of
;;                  Bottega's is the first in Sigillo, which the second.  Parameters come first there
;;   OUTCOMES       a name of Bottega, at some levels, to its outcome (bottega-sigillo-level.el)

(defun bottega-sigillo-empty ()
  "The state in which nothing has been said."
  `(state ,(sigillo-signature-empty) nil nil nil))

(defun bottega-sigillo-signature (state)
  "The signature of STATE."
  (nth 1 state))

(defun bottega-sigillo-outcomes (state)
  "The outcomes of STATE, the newest first: each global once, at its least levels."
  (seq-remove (lambda (entry) (bottega-sigillo-instance-p (car entry))) (nth 4 state)))

(defun bottega-sigillo--family (state name)
  "The family NAME of STATE, or nil."
  (cdr (assq name (nth 2 state))))

(defun bottega-sigillo--order (state name)
  "The order of the constructor NAME in STATE: (order POSITION ...), or nil."
  (cdr (assq name (nth 3 state))))

(defun bottega-sigillo-outcome (state name)
  "What came of NAME, a global of Bottega, in STATE, or nil."
  (cdr (assq name (nth 4 state))))

(defun bottega-sigillo--with-outcome (state names outcome)
  "STATE, and NAMES came to OUTCOME."
  (pcase-let ((`(state ,signature ,families ,constructors ,outcomes) state))
    `(state ,signature ,families ,constructors
            ,(append (seq-map (lambda (name) (cons name outcome)) names) outcomes))))

;;;; Names

;; A global begins with "b:", an eliminator with "ind:", and no variable does: one never hides
;; the other.

(defun bottega-sigillo-name (name)
  "The name in Sigillo of NAME, a global of Bottega."
  (intern (concat "b:" (symbol-name name))))

(defun bottega-sigillo--globally (said)
  "The global of Bottega that SAID is the name in Sigillo of, at some levels."
  (bottega-sigillo-base (bottega--intern (substring (symbol-name said) 2))))

(defun bottega-sigillo--eliminator (name)
  "The name in Sigillo of the way out of the data NAME."
  (intern (concat "ind:" (symbol-name name))))

(defun bottega-sigillo--variable (name taken)
  "NAME, or one like it, as a variable that is not among TAKEN."
  (sigillo-term-fresh (if (and (sigillo-term-name-p name)
                               (not (string-match-p "\\`\\(?:b\\|ind\\):" (symbol-name name))))
                          name
                        'x)
                      taken))

;;;; Terms

(defun bottega-sigillo--spelled (term)
  "TERM with each number as so many successors of zero, and with no text."
  (pcase term
    ((pred natnump) (bottega-sigillo--numeral term))
    ((pred stringp) (bottega-sigillo--beyond "a text in the type of a data"))
    ((or (pred symbolp) `(U ,_)) term)
    (`(Pi (,x ,domain) ,result)
     `(Pi (,x ,(bottega-sigillo--spelled domain)) ,(bottega-sigillo--spelled result)))
    (`(lam (,x) ,body) `(lam (,x) ,(bottega-sigillo--spelled body)))
    (`(the . ,parts) `(the ,@(seq-map #'bottega-sigillo--spelled parts)))
    (_ (seq-map #'bottega-sigillo--spelled term))))

(defun bottega-sigillo--numeral (number)
  "NUMBER, as so many successors of zero."
  (when (> number bottega-sigillo-largest-numeral)
    (bottega-sigillo--beyond "the number %d is too large to be written with successors" number))
  (let ((successor (bottega-sigillo-name (bottega--builtin 'suc))))
    (seq-reduce (lambda (term _) (list successor term)) (make-list number nil)
                (bottega-sigillo-name (bottega--builtin 'zero)))))

(defun bottega-sigillo--term (state scope taken self term)
  "TERM, of Bottega's core, as a term of Sigillo.
SCOPE has a term for each variable, the innermost first, and TAKEN the names that a binder may
not use.  SELF is nil, or (NAME . FUNCTION): FUNCTION gives, from its arguments, a call to the
global NAME that is being defined."
  (named-let say ((scope scope) (taken taken) (term term))
    (pcase term
      (`[tvar ,index] (nth index scope))
      (`[tann ,body ,type] `(the ,(say scope taken type) ,(say scope taken body)))
      ((or `[tnum ,literal] `[tstr ,literal]) literal)
      (`[ttype ,level] `(U ,level))
      (`[tpi ,name ,_ ,domain ,result]
       (let ((x (bottega-sigillo--variable name taken)))
         `(Pi (,x ,(say scope taken domain)) ,(say (cons x scope) (cons x taken) result))))
      (`[tlam ,name ,_ ,body]
       (let ((x (bottega-sigillo--variable name taken)))
         `(lam (,x) ,(say (cons x scope) (cons x taken) body))))
      (_
       (pcase-let* ((`(,head . ,written) (bottega--spine-of term))
                    (arguments (seq-map (lambda (argument) (say scope taken argument)) written)))
         (pcase head
           ((and `[tglob ,name] (guard (and self (eq name (car self)))))
            (funcall (cdr self) arguments))
           (`[tglob ,name] (bottega-sigillo--global state name arguments))
           ;; A function applied where it is written does not say its type: it is reduced.
           ((and `[tlam ,_ ,_ ,body] (guard arguments))
            (sigillo-term-apply (say (cons (car arguments) scope) taken body) (cdr arguments)))
           ((guard (null arguments)) (bottega-sigillo--beyond "not a term of the core: %S" head))
           (_ (sigillo-term-apply (say scope taken head) arguments))))))))

(defun bottega-sigillo--global (state name arguments)
  "The global NAME applied to ARGUMENTS, terms of Sigillo."
  (unless (equal (bottega-sigillo-outcome state name) '(judged))
    (bottega-sigillo--beyond "it stands on %s" (bottega-sigillo--shown name)))
  (let ((said (bottega-sigillo-name name)))
    (sigillo-term-apply
     said
     (pcase (bottega-sigillo--order state said)
       (`(order . ,positions) (bottega-sigillo--reordered positions arguments))
       (_ arguments)))))

(defun bottega-sigillo--reordered (positions arguments)
  "ARGUMENTS of a constructor, in the order that POSITIONS say."
  (let ((given (seq-take positions (length arguments))))
    (unless (seq-every-p (lambda (position) (< position (length arguments))) given)
      (bottega-sigillo--beyond "a constructor without some of its parameters"))
    (seq-map (lambda (position) (nth position arguments)) given)))

;;;; A data, as a seal

;; While it is written a constructor is (NAME BINDERS INDICES): its binders after the parameters,
;; each (X A), and the terms that the type it builds is at.

(defun bottega-sigillo--seal (state name own)
  "STATE, and the data NAME sealed.  OWN are its type and those of its constructors."
  (when (bottega--open-data-p (bottega-sigillo-base name))
    (bottega-sigillo--beyond "an open data: other modules add ways in"))
  (let* ((constructors (bottega-sigillo--constructors name))
         (said (bottega-sigillo-name name))
         (type (bottega-sigillo--spelled
                (bottega-sigillo--term state nil nil nil (car own))))
         (binders (car (sigillo-term-telescope type)))
         ;; The data may be named in its own constructors.  Their arguments take other names than
         ;; the data's: where the two are the same, Sigillo writes a line with a name bound twice,
         ;; and refuses the block.
         (inside (bottega-sigillo--with-outcome state (list name) '(judged)))
         (written (seq-map (lambda (own)
                             (bottega-sigillo--spelled
                              (bottega-sigillo--term inside nil (seq-map #'car binders) nil own)))
                           (cdr own)))
         (count (bottega-sigillo--parameters said (length binders) written))
         (type (bottega-sigillo--above-indices state count type))
         (orders (seq-map (lambda (type) (bottega-sigillo--parameters-first count type)) written))
         (types (seq-mapn #'bottega-sigillo--reorder-type orders written))
         (names (seq-map #'bottega-sigillo-name constructors))
         (command (bottega-sigillo--seal-command said type count (seq-mapn #'cons names types)
                                                 (bottega-sigillo--eliminator name))))
    (pcase-let ((`(state ,_ ,families ,known ,outcomes)
                 (bottega-sigillo--with-outcome state (cons name constructors) '(judged)))
                (signature (bottega-sigillo--run
                            (bottega-sigillo-signature state)
                            (cons command
                                  (and (eq (bottega--builtin-key name) 'nat)
                                       (list `(numerals ,said ,@(seq-map #'bottega-sigillo-name
                                                                         (list (bottega--builtin 'zero)
                                                                               (bottega--builtin 'suc))))))))))
      `(state ,signature
              ,(cons (cons said `(family ,count ,(- (length binders) count)
                                         ,(bottega-sigillo--eliminator name) ,names))
                     families)
              ,(append (seq-mapn (lambda (name order) (cons name (cons 'order order))) names orders)
                       known)
              ,outcomes))))

(defun bottega-sigillo--above-indices (state count type)
  "TYPE, of a data, in a universe that has those of its indices, after COUNT parameters.
Bottega lets an index be of a larger type than the data, and Sigillo does not.  In a larger
universe the data can do less than what Bottega says, and never more."
  (pcase-let ((`(,binders . ,result) (sigillo-term-telescope type)))
    (pcase result
      (`(U ,level)
       (sigillo-term-pi
        binders
        `(U ,(seq-max
              (cons level
                    (seq-map (lambda (place)
                               (bottega-sigillo--level-of state (seq-take binders place)
                                                          (cadr (nth place binders))))
                             (number-sequence count (1- (length binders)))))))))
      (_ type))))

(defun bottega-sigillo--parameters (name arity types)
  "How many of the first arguments of the type NAME, of ARITY, are parameters.
Each constructor, of TYPES, has to take one as its own argument and leave it as it is."
  (seq-min
   (cons arity
         (seq-map
          (lambda (type)
            (pcase-let* ((`(,binders . ,result) (sigillo-term-telescope type))
                         (bound (seq-map #'car binders))
                         (built (cdr (sigillo-term-spine result)))
                         (inside (seq-keep (lambda (binder)
                                             (pcase (sigillo-term-spine (cadr binder))
                                               (`(,(pred (eq name)) . ,arguments) arguments)))
                                           binders)))
              (named-let count ((rest built) (seen nil))
                (if (and rest (memq (car rest) bound) (not (memq (car rest) seen))
                         (seq-every-p (lambda (arguments) (eq (nth (length seen) arguments) (car rest)))
                                      inside))
                    (count (cdr rest) (cons (car rest) seen))
                  (length seen)))))
          types))))

(defun bottega-sigillo--parameters-first (count type)
  "The positions of the binders of TYPE, those of its COUNT parameters first."
  (pcase-let* ((`(,binders . ,result) (sigillo-term-telescope type))
               (bound (seq-map #'car binders))
               (parameters (seq-map (lambda (name) (seq-position bound name))
                                    (seq-take (cdr (sigillo-term-spine result)) count))))
    (append parameters
            (seq-difference (number-sequence 0 (1- (length binders))) parameters))))

(defun bottega-sigillo--reorder-type (order type)
  "TYPE with its binders in ORDER."
  (pcase-let ((`(,binders . ,result) (sigillo-term-telescope type)))
    (sigillo-term-pi (seq-map (lambda (position) (nth position binders)) order) result)))

(defun bottega-sigillo--instantiate (type parameters taken)
  "TYPE, of a constructor, given PARAMETERS: (BINDERS . RESULT).
Its binders take names that are not among TAKEN."
  (pcase-let ((`(,binders . ,result) (sigillo-term-telescope type)))
    (named-let next ((binders (seq-drop binders (length parameters)))
                     (bindings (seq-mapn (lambda (binder parameter) (cons (car binder) parameter))
                                         binders parameters))
                     (taken taken) (done nil))
      (pcase binders
        ('nil (cons (reverse done) (bottega-sigillo--reduced (sigillo-term-subst result bindings))))
        (`((,x ,domain) . ,rest)
         (let ((y (bottega-sigillo--variable x taken)))
           (next rest (cons (cons x y) bindings) (cons y taken)
                 (cons (list y (bottega-sigillo--reduced (sigillo-term-subst domain bindings)))
                       done))))))))

(defun bottega-sigillo--reduced (term)
  "TERM without a function applied where it is written: Sigillo asks for its type.
A parameter that is a function leaves some, where it takes the place of its variable."
  (pcase term
    (`(Pi (,x ,domain) ,result)
     `(Pi (,x ,(bottega-sigillo--reduced domain)) ,(bottega-sigillo--reduced result)))
    (`(lam (,x) ,body) `(lam (,x) ,(bottega-sigillo--reduced body)))
    (`(the ,type ,body)
     `(the ,(bottega-sigillo--reduced type) ,(bottega-sigillo--reduced body)))
    ((or (pred symbolp) (pred natnump) (pred stringp) `(U ,_)) term)
    (`(,function ,argument)
     (pcase (bottega-sigillo--reduced function)
       (`(lam (,x) ,body)
        (bottega-sigillo--reduced (sigillo-term-subst body (list (cons x argument)))))
       (function (list function (bottega-sigillo--reduced argument)))))))

(defun bottega-sigillo--recursive (name count type binders)
  "Those of BINDERS that a hypothesis is about: each (X INDICES), after COUNT parameters.
They are of the type NAME in TYPE, that of the constructor, of which BINDERS are an instance:
in a list of lists the element is a list too, but it is not a part of the list."
  (seq-keep #'identity
            (seq-mapn (lambda (declared binder)
                        (and (eq name (car (sigillo-term-spine (cadr declared))))
                             (list (car binder)
                                   (seq-drop (cdr (sigillo-term-spine (cadr binder))) count))))
                      (seq-drop (car (sigillo-term-telescope type)) count)
                      binders)))

(defun bottega-sigillo--seal-command (name type count constructors eliminator)
  "The seal of NAME, a TYPE whose first COUNT arguments are parameters.
CONSTRUCTORS are (NAME . TYPE), and ELIMINATOR is the name of the way out."
  (let* ((binders (car (sigillo-term-telescope type)))
         (names (seq-map #'car binders))
         (parameters (seq-take names count))
         (indices (seq-drop names count))
         (target (bottega-sigillo--variable 'target names))
         (motive (bottega-sigillo--variable 'motive names))
         (cases (seq-map-indexed (lambda (_ index)
                                   (bottega-sigillo--variable (intern (format "case-%d" index)) names))
                                 constructors))
         (taken (append (list target motive) cases names))
         (whole (sigillo-term-apply name names))
         (shapes (seq-map (lambda (constructor)
                            (bottega-sigillo--shape name count parameters taken constructor))
                          constructors))
         (motive-at (lambda (at element) (sigillo-term-apply motive (append at (list element)))))
         (eliminate (lambda (at element)
                      (sigillo-term-apply eliminator
                                          (append parameters at (list element motive) cases)))))
    `(seal ,name ,type
           ,@(seq-map (lambda (constructor) `(intro ,(car constructor) ,(cdr constructor))) constructors)
           (elim ,eliminator
                 ,(sigillo-term-pi
                   (append binders
                           (list (list target whole)
                                 (list motive (sigillo-term-pi (seq-drop binders count)
                                                               `(Pi (_ ,whole) (U level)))))
                           (seq-mapn
                            (pcase-lambda (case `(shape ,built ,binders ,at ,recursive))
                              (list case
                                    (sigillo-term-pi
                                     (append binders
                                             (seq-map (pcase-lambda (`(,y ,at))
                                                        (list '_ (funcall motive-at at y)))
                                                      recursive))
                                     (funcall motive-at at built))))
                            cases shapes))
                   (funcall motive-at indices target)))
           ,@(seq-mapn (pcase-lambda (case `(shape ,built ,binders ,at ,recursive))
                         `(compute ,(funcall motive-at at built)
                                   ,(funcall eliminate at built)
                                   ,(sigillo-term-apply
                                     case
                                     (append (seq-map #'car binders)
                                             (seq-map (pcase-lambda (`(,y ,at)) (funcall eliminate at y))
                                                      recursive)))))
                       cases shapes))))

(defun bottega-sigillo--shape (name count parameters taken constructor)
  "CONSTRUCTOR, (NAME . TYPE), of the type NAME: (shape BUILT BINDERS INDICES RECURSIVE).
The type has COUNT parameters, here called PARAMETERS; TAKEN are the names it may not use."
  (pcase-let* ((`(,binders . ,result)
                (bottega-sigillo--instantiate (cdr constructor) parameters taken)))
    `(shape ,(sigillo-term-apply (car constructor) (append parameters (seq-map #'car binders)))
            ,binders
            ,(seq-drop (cdr (sigillo-term-spine result)) count)
            ,(bottega-sigillo--recursive name count (cdr constructor) binders))))

;;;; A define, as a tree of eliminators

;; A CONTEXT is a list of (X A), the outermost first, and every name in it is there once.
;;
;; The define is (define NAME CLAUSES ROOT).  ROOT is nil, or (root POSITION HANDED ARITY): the
;; argument on which it recurs, the positions of those that a hypothesis is given, or nil before
;; the split that says them, and how many there are.
;; HYPOTHESES are (TERM IH): what the define gives on TERM is IH, once it has the rest.
;;
;; The tree gives (TERM . LEAVES).  A leaf is (leaf CONTEXT ARGUMENTS GOAL BODY): on ARGUMENTS
;; the define has to be BODY, in which a recursive call is still a call.
;;
;; A split looks at a variable whose type is at some indices, and each constructor builds one at
;; its own.  The indices are read as patterns:
;;
;;   (any X)                                 a variable of the context, there once
;;   (way FAMILY CONSTRUCTOR PARAMETERS PATTERNS)
;;                                           a constructor, on patterns
;;
;; If each is a variable, the motive is a function of them.  If one is (add1 n), the motive looks
;; at it: where it is zero it asks for nothing, `bottega-sigillo--nothing', and where it is a
;; successor it calls n what is before it, and asks for the goal.  So the case of a constructor
;; that builds at zero is closed with no proof that zero is not a successor, and no equation is
;; written: there is none to solve, and no K to ask for.

(defun bottega-sigillo--define (state name own clauses)
  "STATE, and the define NAME, of type OWN and with CLAUSES, given to Sigillo."
  (let* ((type (bottega-sigillo--term state nil nil nil own))
         (said (bottega-sigillo-name name)))
    (pcase-let* ((`(,context . ,goal)
                  ;; With no clause it takes what there is to take: one of them is in an empty type.
                  (bottega-sigillo--binders state type (and clauses (car (bottega--global-info (bottega-sigillo--lookup name))))))
                 (arguments (seq-map #'car context))
                 (`(,body . ,leaves)
                  (bottega-sigillo--from-root state name clauses context arguments goal)))
      (bottega-sigillo--with-outcome
       `(state ,(bottega-sigillo--run
                 (bottega-sigillo-signature state)
                 (append (list `(claim ,said ,type)
                               `(define ,said ,(bottega-sigillo--lambdas arguments body)))
                         ;; A proof has its type, and nobody asks how it computes.
                         (and (not (bottega--theorem-p (bottega-sigillo-base name)))
                              (seq-map (lambda (leaf) (bottega-sigillo--same said leaf)) leaves))
                         (pcase (assq (bottega--builtin-key name) bottega-sigillo-arithmetic)
                           (`(,_ . ,word) (list `(arithmetic ,said ,word))))))
               ,@(nthcdr 2 state))
       (list name) '(judged)))))

(defun bottega-sigillo--binders (state type count)
  "The first COUNT binders of TYPE, or all of them if nil: (BINDERS . RESULT)."
  (named-let next ((type type) (binders nil))
    (pcase (if (or (eq (car-safe type) 'Pi) (eql (length binders) count))
               type
             (bottega-sigillo--normal state (reverse binders) type))
      ((and `(Pi ,binder ,result) (guard (not (eql (length binders) count))))
       (next result (cons binder binders)))
      (result (cons (reverse binders) result)))))

(defun bottega-sigillo--normal (state context type)
  "The normal form of TYPE, under CONTEXT."
  (let ((inside (reverse context)) (signature (bottega-sigillo-signature state)))
    (sigillo-quote signature (seq-map #'car inside)
                   (sigillo-eval signature (sigillo-context-env inside) type))))

(defun bottega-sigillo--lambdas (names body)
  "BODY as a function of NAMES."
  (seq-reduce (lambda (body name) `(lam (,name) ,body)) (reverse names) body))

(defun bottega-sigillo--same (name leaf)
  "The line that holds the define NAME to LEAF."
  (pcase-let* ((`(leaf ,context ,arguments ,goal ,body) leaf)
               (names (seq-map #'car context)))
    `(same ,(sigillo-term-pi context goal)
           ,(bottega-sigillo--lambdas names (sigillo-term-apply name arguments))
           ,(bottega-sigillo--lambdas names body))))

;;; Which argument it recurs on

(defun bottega-sigillo--calls (name term depth)
  "The calls to the global NAME in TERM, under DEPTH variables: each (DEPTH ARGUMENT ...)."
  (pcase-let* ((`(,head . ,arguments) (bottega--spine-of term)))
    (append (and (equal head (bottega--tglob name)) (list (cons depth arguments)))
            (pcase head
              (`[tlam ,_ ,_ ,body] (bottega-sigillo--calls name body (1+ depth)))
              (`[tpi ,_ ,_ ,domain ,result]
               (append (bottega-sigillo--calls name domain depth)
                       (bottega-sigillo--calls name result (1+ depth))))
              (`[tann ,body ,type]
               (append (bottega-sigillo--calls name body depth)
                       (bottega-sigillo--calls name type depth))))
            (seq-mapcat (lambda (argument) (bottega-sigillo--calls name argument depth)) arguments))))

(defun bottega-sigillo--everywhere (name clauses holds)
  "Whether HOLDS says yes, for each call to NAME in CLAUSES, on the clause's patterns and the call.
A call is given as its arguments: the slot of the variable that each is, or nil."
  (seq-every-p
   (lambda (clause)
     (let ((size (bottega--rt-clause-size clause)))
       (seq-every-p
        (pcase-lambda (`(,depth . ,arguments))
          (funcall holds (bottega--rt-clause-patterns clause)
                   (seq-map (lambda (argument)
                              (pcase argument (`[tvar ,index] (- depth index 1))))
                            arguments)))
        (bottega-sigillo--calls name (bottega--rt-clause-body clause) size))))
   clauses))

(defun bottega-sigillo--from-root (state name clauses context arguments goal)
  "The tree of the define NAME, whose first split is the one it recurs on."
  (let ((positions (number-sequence 0 (1- (length arguments)))))
    (if (bottega-sigillo--everywhere name clauses (lambda (_ _) nil))
        (bottega-sigillo--tree state `(define ,name ,clauses nil) context arguments goal nil)
      (let* ((decreasing
              (seq-filter
               (lambda (position)
                 (bottega-sigillo--everywhere
                  name clauses
                  (lambda (patterns slots)
                    (pcase (nth position patterns)
                      (`[pcon ,_ ,inside]
                       (let ((slot (nth position slots)))
                         (and slot (member (bottega--pvar slot) inside) t)))))))
               positions))
             (constant
              (seq-filter
               (lambda (position)
                 (bottega-sigillo--everywhere
                  name clauses
                  (lambda (patterns slots)
                    (let ((slot (nth position slots)))
                      (and slot (equal (nth position patterns) (bottega--pvar slot)))))))
               positions))
             (root (bottega-sigillo--root state clauses context arguments decreasing))
             (varying (seq-map (lambda (position) (nth position arguments))
                               (seq-difference positions constant))))
        (unless root
          (bottega-sigillo--beyond "recursion on something that is not a direct part of an argument"))
        (bottega-sigillo--split state `(define ,name ,clauses (root ,root nil ,(length arguments)))
                                context arguments goal nil (nth root arguments) varying)))))

(defun bottega-sigillo--root (state clauses context arguments positions)
  "Which of POSITIONS to recur on, or nil if there is none.
One of an indexed type, because it fixes others; else the one that the first of CLAUSES looks
at, so that what computes in Bottega computes here; else the first."
  (let ((asked (pcase (bottega-sigillo--select state clauses context arguments)
                 (`(blocked . ,names) names))))
    (or (seq-find (lambda (position)
                    (bottega-sigillo--indexed-p state context (nth position arguments)))
                  positions)
        (seq-find (lambda (position) (memq (nth position arguments) asked)) positions)
        (car positions))))

;;; Which clause takes the arguments

(defun bottega-sigillo--select (state clauses context arguments)
  "What CLAUSES do on ARGUMENTS: the first that can take them decides.
\(takes CLAUSE BINDINGS), (blocked X ...) on variables of CONTEXT, or (none)."
  (named-let next ((clauses clauses))
    (if (null clauses)
        '(none)
      (pcase (bottega-sigillo--match-all state context (bottega--rt-clause-patterns (car clauses))
                                         arguments '(matched nil nil))
        ('(misses) (next (cdr clauses)))
        (`(matched ,bindings nil) `(takes ,(car clauses) ,bindings))
        (`(matched ,_ ,blocked) `(blocked ,@(reverse blocked)))))))

(defun bottega-sigillo--match-all (state context patterns terms found)
  "FOUND, with what PATTERNS bind in TERMS: (matched BINDINGS BLOCKED), or (misses)."
  (seq-reduce (lambda (found pair)
                (if (equal found '(misses)) found
                  (bottega-sigillo--match state context (car pair) (cdr pair) found)))
              (seq-mapn #'cons patterns terms) found))

(defun bottega-sigillo--opened (term)
  "TERM, but for a number, which is the constructor that it stands for."
  (pcase term
    (0 (bottega-sigillo-name (bottega--builtin 'zero)))
    ((pred natnump) (list (bottega-sigillo-name (bottega--builtin 'suc)) (1- term)))
    (_ term)))

(defun bottega-sigillo--match (state context pattern term found)
  "FOUND, with what PATTERN binds in TERM."
  (pcase-let ((`(matched ,bindings ,blocked) found))
    (pcase pattern
      (`[pdot] found)
      (`[pvar ,slot] `(matched ,(cons (cons slot term) bindings) ,blocked))
      (`[pcon ,name ,inside]
       (pcase-let* ((`(,head . ,arguments) (sigillo-term-spine (bottega-sigillo--opened term)))
                    (order (and (symbolp head) (bottega-sigillo--order state head))))
         (cond
          ((assq term context) `(matched ,bindings ,(cons term blocked)))
          ((null order) (bottega-sigillo--beyond "a pattern where there is a computed index"))
          ((not (eq (bottega-sigillo--globally head) name)) '(misses))
          (t (bottega-sigillo--match-all
              state context
              (seq-map (lambda (position) (nth position inside)) (cdr order))
              arguments found))))))))

;;; The tree

(defun bottega-sigillo--tree (state define context arguments goal hypotheses)
  "The tree of DEFINE on ARGUMENTS, terms under CONTEXT, toward GOAL, with HYPOTHESES.
Where its clauses are `unreachable', nobody is to come."
  (pcase-let ((`(define ,name ,clauses ,_) define))
    (when (eq clauses 'unreachable)
      (bottega-sigillo--beyond "a case of %s that can be" (bottega-sigillo--shown name)))
    (pcase-exhaustive (bottega-sigillo--select state clauses context arguments)
      (`(takes ,clause ,bindings)
       (bottega-sigillo--leaf state define context arguments goal hypotheses clause bindings))
      (`(blocked . ,names)
       (bottega-sigillo--split state define context arguments goal hypotheses
                               (or (seq-find (lambda (x) (bottega-sigillo--indexed-p state context x)) names)
                                   (car names))
                               nil))
      ('(none) (list (bottega-sigillo--impossible state name context goal))))))

(defun bottega-sigillo--leaf (state define context arguments goal hypotheses clause bindings)
  "The tree where CLAUSE takes the arguments, with BINDINGS for its variables."
  (pcase-let* ((`(define ,name ,_ ,root) define)
               (size (bottega--rt-clause-size clause))
               (scope (seq-map (lambda (index) (alist-get (- size index 1) bindings))
                               (number-sequence 0 (1- size))))
               (taken (seq-map #'car context))
               (said (lambda (self)
                       (bottega-sigillo--term state scope taken (cons name self)
                                              (bottega--rt-clause-body clause)))))
    (list (funcall said (lambda (given) (bottega-sigillo--hypothesis root hypotheses given)))
          `(leaf ,(seq-remove (lambda (entry) (rassoc (list (car entry)) hypotheses)) context)
                 ,arguments ,goal
                 ,(funcall said (lambda (given)
                                  (sigillo-term-apply (bottega-sigillo-name name) given)))))))

(defun bottega-sigillo--hypothesis (root hypotheses given)
  "The recursive call to the define on GIVEN, by the one of HYPOTHESES that says it."
  (pcase-let ((`(root ,position ,handed ,arity) root))
    (pcase (assoc (nth position given) hypotheses)
      ;; With fewer arguments it is a function of those that are missing, as the define is; with
      ;; more, what it gives is applied to the rest.
      (`(,_ ,hypothesis)
       (sigillo-term-apply hypothesis
                           (append (seq-map (lambda (position) (nth position given))
                                            (seq-filter (lambda (position) (< position (length given)))
                                                        handed))
                                   (seq-drop given arity))))
      (_ (bottega-sigillo--beyond "a recursive call on what no hypothesis is about")))))

(defun bottega-sigillo--data (state context type)
  "TYPE, under CONTEXT, as a sealed type: (NAME FAMILY PARAMETERS INDICES), or nil."
  (let ((read (lambda (type)
                (pcase-let ((`(,head . ,arguments) (sigillo-term-spine type)))
                  (pcase (and (symbolp head) (bottega-sigillo--family state head))
                    ((and family `(family ,count . ,_))
                     (list head family (seq-take arguments count) (seq-drop arguments count))))))))
    (or (funcall read type)
        (funcall read (bottega-sigillo--normal state context type)))))

(defun bottega-sigillo--indexed-p (state context name)
  "Whether the variable NAME of CONTEXT is of a type with indices, and they are patterns."
  (pcase (bottega-sigillo--data state context (cadr (assq name context)))
    (`(,_ ,_ ,parameters ,indices)
     (and indices (bottega-sigillo--patterns state context parameters indices)))))

;;; The indices, as patterns

(defun bottega-sigillo--patterns (state context parameters indices)
  "INDICES, of a type on PARAMETERS under CONTEXT, as patterns; or nil, also if there are none.
Their variables are different, and not in PARAMETERS."
  (let* ((patterns (seq-map (lambda (index) (bottega-sigillo--pattern state context index)) indices))
         (variables (and (seq-every-p #'identity patterns)
                         (seq-mapcat #'bottega-sigillo--pattern-variables patterns))))
    (and (seq-every-p #'identity patterns)
         (= (length variables) (length (seq-uniq variables)))
         (not (seq-intersection variables (seq-mapcat #'sigillo-term-free parameters)))
         patterns)))

(defun bottega-sigillo--pattern (state context term)
  "TERM, under CONTEXT, as a pattern, or nil if it is not made of constructors and variables.
A number is one only if it is small: the motive looks at each of its successors."
  (if (assq term context)
      `(any ,term)
    (pcase (and (not (and (natnump term) (> term bottega-sigillo-largest-numeral)))
                (bottega-sigillo--built state term))
      (`(built ,family ,constructor ,parameters ,arguments)
       (let ((patterns (seq-map (lambda (argument) (bottega-sigillo--pattern state context argument))
                                arguments)))
         (and (seq-every-p #'identity patterns)
              `(way ,family ,constructor ,parameters ,patterns)))))))

(defun bottega-sigillo--built (state term)
  "TERM, if a constructor builds it: (built FAMILY CONSTRUCTOR PARAMETERS ARGUMENTS), or nil.
Only of a type without indices."
  (pcase-let ((`(,head . ,arguments) (sigillo-term-spine (bottega-sigillo--opened term))))
    (pcase (and (symbolp head) (sigillo-signature-entry (bottega-sigillo-signature state) head))
      (`(constructor ,_ ,former)
       (pcase (bottega-sigillo--family state former)
         (`(family ,count 0 . ,_)
          `(built ,former ,head ,(seq-take arguments count) ,(seq-drop arguments count))))))))

(defun bottega-sigillo--pattern-variables (pattern)
  "The variables of PATTERN."
  (pcase-exhaustive pattern
    (`(any ,x) (list x))
    (`(way ,_ ,_ ,_ ,patterns) (seq-mapcat #'bottega-sigillo--pattern-variables patterns))))

(defun bottega-sigillo--solve (state context pairs)
  "What PAIRS, each (PATTERN . TERM), say together, where CONTEXT has the variables of the terms.
\(solved (X . TERM) ...), (missed) if two constructors differ, or (stuck Y): it is not known yet
which constructor the variable Y is."
  (let ((found (seq-map (pcase-lambda (`(,pattern . ,term))
                          (bottega-sigillo--solve-one state context pattern term))
                        pairs)))
    (or (seq-find (lambda (one) (eq (car one) 'missed)) found)
        (seq-find (lambda (one) (eq (car one) 'stuck)) found)
        `(solved ,@(seq-mapcat #'cdr found)))))

(defun bottega-sigillo--solve-one (state context pattern term)
  "What PATTERN and TERM say: see `bottega-sigillo--solve'."
  (pcase-exhaustive pattern
    (`(any ,x) `(solved (,x . ,term)))
    (`(way ,_ ,constructor ,_ ,patterns)
     (if (assq term context)
         `(stuck ,term)
       (pcase (bottega-sigillo--built state term)
         (`(built ,_ ,other ,_ ,arguments)
          (if (eq constructor other)
              (bottega-sigillo--solve state context (seq-mapn #'cons patterns arguments))
            '(missed)))
         (_ (bottega-sigillo--beyond "a constructor that builds at a computed index")))))))

;;; The motive that looks at the indices

(defun bottega-sigillo--nothing (patterns)
  "A type that asks for nothing, for the indices that are not as PATTERNS: (TYPE . TERM).
It is from a type of theirs to itself, so that it is there with no library."
  (pcase (seq-find (lambda (pattern) (eq (car pattern) 'way)) patterns)
    (`(way ,family ,_ ,parameters ,_)
     (let ((type (sigillo-term-apply family parameters)))
       (cons `(Pi (_ ,type) ,type) '(lam (same) same))))))

(defun bottega-sigillo--looking (state former parameters patterns x goal level taken)
  "The motive for X, in the type FORMER on PARAMETERS at PATTERNS, that is GOAL there.
GOAL is a type of LEVEL, and TAKEN are the names that are not to be used."
  (let* ((fresh (lambda (patterns taken)
                  ;; A name for what each pattern is about: a variable has its own.
                  (reverse
                   (seq-reduce (lambda (names pattern)
                                 (cons (pcase pattern
                                         (`(any ,y) y)
                                         (_ (bottega-sigillo--variable 'at (append names taken))))
                                       names))
                               patterns nil))))
         (waiting (lambda (names patterns)
                    (seq-filter (lambda (pair) (eq (cadr pair) 'way)) (seq-mapn #'cons names patterns))))
         (nothing (car (bottega-sigillo--nothing patterns)))
         (names (funcall fresh patterns taken)))
    (bottega-sigillo--lambdas
     (append names (list x))
     (list
      (named-let look ((work (funcall waiting names patterns)) (at names) (taken (append names taken)))
        (pcase work
          ('nil `(lam (,x) ,goal))
          (`((,name . (way ,family ,constructor ,given ,inside)) . ,rest)
           (pcase-let ((`(family ,count ,_ ,eliminator ,constructors)
                        (bottega-sigillo--family state family)))
             (sigillo-term-apply
              eliminator
              (append
               given
               (list name
                     `(lam (,name) (Pi (,x ,(sigillo-term-apply former (append parameters at)))
                                       (U ,level))))
               (seq-map
                (lambda (other)
                  (pcase-let* ((`(shape ,_ ,binders ,_ ,recursive)
                                (bottega-sigillo--shape-of state family count given taken other))
                               (unused (make-list (length recursive) '_)))
                    (if (not (eq other constructor))
                        (bottega-sigillo--lambdas (append (seq-map #'car binders) unused (list x)) nothing)
                      (let* ((names (funcall fresh inside taken))
                             (built (sigillo-term-apply constructor (append given names))))
                        (bottega-sigillo--lambdas
                         (append names unused)
                         (look (append (funcall waiting names inside) rest)
                               (seq-map (lambda (one) (if (eq one name) built
                                                        (sigillo-term-subst one (list (cons name built)))))
                                        at)
                               (append names taken)))))))
                constructors)))))))
      x))))

(defun bottega-sigillo--level-of (state context type)
  "The level of TYPE under CONTEXT.  Where there is none, Sigillo refuses."
  (let ((signature (bottega-sigillo-signature state)))
    (sigillo-check-level
     signature
     (seq-reduce (lambda (inside entry)
                   (cons (list (car entry)
                               (sigillo-eval signature (sigillo-context-env inside) (cadr entry)))
                         inside))
                 context nil)
     type)))

(defun bottega-sigillo--impossible (state name context goal)
  "A term for GOAL where the define NAME has no clause: something in CONTEXT is in an empty type."
  (or (seq-some (pcase-lambda (`(,x ,type))
                  (pcase (bottega-sigillo--data state context type)
                    (`(,_ (family ,_ ,_ ,eliminator nil) ,parameters ,indices)
                     (sigillo-term-apply
                      eliminator
                      (append parameters indices
                              (list x (bottega-sigillo--lambdas
                                       (make-list (1+ (length indices)) '_) goal)))))))
                context)
      ;; Or each constructor of its type builds at other indices.
      (seq-some (pcase-lambda (`(,x ,_))
                  (and (bottega-sigillo--indexed-p state context x)
                       (condition-case nil
                           (car (bottega-sigillo--split state `(define ,name unreachable nil)
                                                        context nil goal nil x nil))
                         (bottega-sigillo-beyond nil))))
                context)
      (bottega-sigillo--beyond "a case of %s that nothing here excludes"
                               (bottega-sigillo--shown name))))

(defun bottega-sigillo--split (state define context arguments goal hypotheses x varying)
  "The tree of DEFINE that looks at the variable X of CONTEXT.
What depends on X, and VARYING, is given back to each case: the motive is a function of it."
  (pcase-let* ((`(,former (family ,count ,_ ,eliminator ,constructors) ,parameters ,indices)
                (or (bottega-sigillo--data state context (cadr (assq x context)))
                    (bottega-sigillo--beyond "a match on what is not a data")))
               (patterns (or (bottega-sigillo--patterns state context parameters indices)
                             (and indices
                                  (bottega-sigillo--beyond
                                   "a match at an index that is computed, or has a variable twice"))))
               (variables (seq-mapcat #'bottega-sigillo--pattern-variables patterns))
               (moved (append variables (list x)))
               (handed (bottega-sigillo--dependent context moved varying))
               (names (seq-map #'car handed))
               (kept (seq-remove (lambda (entry) (memq (car entry) (append moved names))) context))
               (_ (when (seq-intersection
                         names (append (seq-mapcat #'sigillo-term-free parameters)
                                       (seq-mapcat (lambda (y) (sigillo-term-free (cadr (assq y context))))
                                                   variables)))
                    (bottega-sigillo--beyond "a type that changes with the recursion")))
               (type (sigillo-term-pi handed goal))
               (nothing (bottega-sigillo--nothing patterns))
               (motive (if (null nothing)
                           (bottega-sigillo--lambdas moved type)
                         (bottega-sigillo--looking
                          state former parameters patterns x type
                          (max (bottega-sigillo--level-of state context type)
                               (bottega-sigillo--level-of state context (car nothing)))
                          (seq-map #'car context))))
               (define (bottega-sigillo--rooted define arguments x names))
               (branches
                (seq-map
                 (lambda (constructor)
                   (bottega-sigillo--branch
                    state define kept handed arguments goal hypotheses
                    (append (seq-map #'car context) moved)
                    `(motive ,(append patterns `((any ,x))) ,type ,motive ,nothing)
                    (bottega-sigillo--shape-of state former count parameters (seq-map #'car context)
                                               constructor)))
                 constructors)))
    (cons (sigillo-term-apply eliminator
                              (append parameters indices (list x motive) (seq-map #'car branches) names))
          (seq-mapcat #'cdr branches))))

(defun bottega-sigillo--shape-of (state family count parameters taken constructor)
  "The shape of CONSTRUCTOR, of FAMILY with COUNT PARAMETERS: see `bottega-sigillo--shape'."
  (bottega-sigillo--shape
   family count parameters taken
   (pcase-exhaustive (sigillo-signature-entry (bottega-sigillo-signature state) constructor)
     (`(constructor ,type ,_) (cons constructor type)))))

(defun bottega-sigillo--rooted (define arguments x handed)
  "DEFINE, that knows what a hypothesis is given if its ROOT is now split.
The split is of X, among ARGUMENTS, and gives back HANDED."
  (pcase define
    ((and `(define ,name ,clauses (root ,position nil ,arity)) (guard (eq x (nth position arguments))))
     `(define ,name ,clauses
              (root ,position ,(seq-map (lambda (y) (seq-position arguments y)) handed) ,arity)))
    (_ define)))

(defun bottega-sigillo--dependent (context moved varying)
  "The entries of CONTEXT that depend on MOVED, those of VARYING, and what depends on them."
  (reverse
   (seq-reduce (lambda (found entry)
                 (if (and (not (memq (car entry) moved))
                          (or (memq (car entry) varying)
                              (seq-intersection (sigillo-term-free (cadr entry))
                                                (append moved (seq-map #'car found)))))
                     (cons entry found)
                   found))
               context nil)))

(defun bottega-sigillo--branch (state define kept handed arguments goal hypotheses taken motive shape)
  "The case of the constructor of SHAPE, in a split: (TERM . LEAVES).
KEPT is the context that does not change, HANDED what comes after the constructor's own.
MOTIVE is (motive PATTERNS TYPE TERM NOTHING): at PATTERNS, TERM is TYPE."
  (pcase-let* ((`(shape ,built ,binders ,at ,recursive) shape)
               (`(motive ,patterns . ,_) motive)
               (`(define ,_ ,_ ,root) define)
               ;; Only the first split is the recursion.
               (recurs (and root (null hypotheses)))
               (inside (append kept binders))
               (named
                (seq-reduce (lambda (done _)
                              (cons (bottega-sigillo--variable
                                     'ih (append (seq-map #'car binders) done taken))
                                    done))
                            recursive nil))
               (new (and recurs
                         (seq-mapn (pcase-lambda (`(,y ,at) name)
                                     (list y name (bottega-sigillo--motive-at state inside motive at y)))
                                   recursive (reverse named))))
               (`(,body . ,leaves)
                (bottega-sigillo--settle
                 state define (append inside (seq-map #'cdr new)) handed arguments goal
                 (append (seq-map (lambda (one) (seq-take one 2)) new) hypotheses)
                 (seq-mapn #'cons patterns (append at (list built)))
                 (bottega-sigillo--motive-at state inside motive at built)
                 taken)))
    (cons (bottega-sigillo--lambdas
           (append (seq-map #'car binders)
                   (if recurs (seq-map #'cadr new) (make-list (length recursive) '_)))
           body)
          leaves)))

(defun bottega-sigillo--motive-at (state context motive at element)
  "The type that MOTIVE is on the indices AT and on ELEMENT, terms under CONTEXT."
  (pcase-let ((`(motive ,patterns ,type ,term ,nothing) motive)
              (given (append at (list element))))
    (pcase-exhaustive (bottega-sigillo--solve state context (seq-mapn #'cons patterns given))
      (`(solved . ,bindings) (sigillo-term-subst type bindings))
      ('(missed) (car nothing))
      (`(stuck ,_) (bottega-sigillo--reduced (sigillo-term-apply term given))))))

(defun bottega-sigillo--settle (state define context handed arguments goal hypotheses pairs type taken)
  "The tree of DEFINE once PAIRS, patterns with terms under CONTEXT, are solved: (TERM . LEAVES).
TYPE is what the term is to have: that of a function of HANDED to GOAL, both still with the
variables of the patterns.  If a variable of CONTEXT has to be known first, it is looked at."
  (pcase-exhaustive (bottega-sigillo--solve state context pairs)
    ;; Nothing was asked.
    ('(missed) (list '(lam (same) same)))
    (`(solved . ,bindings)
     (pcase-let* ((say (lambda (term) (sigillo-term-subst term bindings)))
                  (handed (seq-map (lambda (entry) (list (car entry) (funcall say (cadr entry)))) handed))
                  (`(,body . ,leaves)
                   (bottega-sigillo--tree
                    state define (append context handed) (seq-map say arguments) (funcall say goal)
                    (seq-map (pcase-lambda (`(,term ,name)) (list (funcall say term) name)) hypotheses))))
       (cons (bottega-sigillo--lambdas (seq-map #'car handed) body) leaves)))
    (`(stuck ,y)
     (pcase-let* ((`(,former (family ,count 0 ,eliminator ,constructors) ,parameters ,_)
                   (or (bottega-sigillo--data state context (cadr (assq y context)))
                       (bottega-sigillo--beyond "an index of a type that is not a data")))
                  (after (bottega-sigillo--dependent context (list y) nil))
                  (names (seq-map #'car after))
                  (kept (seq-remove (lambda (entry) (memq (car entry) (cons y names))) context))
                  (cases
                   (seq-map
                    (lambda (constructor)
                      (pcase-let* ((taken (append (seq-map #'car context) taken))
                                   (`(shape ,built ,binders ,_ ,recursive)
                                    (bottega-sigillo--shape-of state former count parameters taken
                                                               constructor))
                                   (say (lambda (term) (sigillo-term-subst term (list (cons y built)))))
                                   (entries (lambda (entries)
                                              (seq-map (lambda (entry)
                                                         (list (car entry) (funcall say (cadr entry))))
                                                       entries)))
                                   (`(,body . ,leaves)
                                    (bottega-sigillo--settle
                                     state define
                                     (append kept binders (funcall entries after))
                                     (funcall entries handed) (seq-map say arguments) (funcall say goal)
                                     (seq-map (pcase-lambda (`(,term ,name)) (list (funcall say term) name))
                                              hypotheses)
                                     (seq-map (pcase-lambda (`(,pattern . ,term))
                                                (cons pattern (funcall say term)))
                                              pairs)
                                     (funcall say type)
                                     taken)))
                        (cons (bottega-sigillo--lambdas
                               (append (seq-map #'car binders) (make-list (length recursive) '_) names)
                               body)
                              leaves)))
                    constructors)))
       (cons (sigillo-term-apply
              eliminator
              (append parameters (list y `(lam (,y) ,(sigillo-term-pi after type)))
                      (seq-map #'car cases) names))
             (seq-mapcat #'cdr cases))))))

;;;; An extern, as an operation

(defun bottega-sigillo--extern (state name own)
  "STATE, and the extern NAME, of type OWN, as the type of the texts or as an operation."
  (let ((said (bottega-sigillo-name name))
        (primitive (car (car (bottega--global-info (bottega--lookup name))))))
    (bottega-sigillo--with-outcome
     `(state ,(bottega-sigillo--run
               (bottega-sigillo-signature state)
               (if (eq (bottega--builtin-key name) 'string)
                   (list `(texts ,said))
                 (pcase (assq primitive bottega-sigillo-operations)
                   (`(,_ ,word . ,kind)
                    (list `(operation ,said ,word ,@(bottega-sigillo--answers state (car kind)))
                          ;; Sigillo writes the type of an operation: it is to be the one that
                          ;; is written here.
                          `(claim ,(bottega-sigillo--typed said)
                                  ,(bottega-sigillo--term state nil nil nil own))
                          `(define ,(bottega-sigillo--typed said) ,said)))
                   (_ (bottega-sigillo--beyond "an extern that Sigillo does not have: %s" primitive)))))
             ,@(nthcdr 2 state))
     (list name) '(judged))))

(defun bottega-sigillo--typed (said)
  "The name under which the operation SAID is held to the type it has in Bottega."
  (intern (concat "typed:" (symbol-name said))))

(defun bottega-sigillo--answers (state kind)
  "What an operation whose result is of KIND is given, as terms in STATE."
  (let ((global (lambda (key &rest arguments)
                  (bottega-sigillo--global state (bottega--builtin key) arguments)))
        (text (bottega--builtin 'string)))
    (pcase-exhaustive kind
      ('nil nil)
      ('truth (list (funcall global 'true) (funcall global 'false)))
      ('pieces (let ((text (bottega-sigillo-name text)))
                 (list (funcall global bottega--nil text) (funcall global 'cons text)))))))

;;;; Judging

(defun bottega-sigillo--run (signature commands)
  "SIGNATURE after COMMANDS, or a refusal: the signal `bottega-sigillo-refused'."
  (seq-reduce (lambda (signature command)
                (pcase-let ((`(,after . ,answer) (sigillo-run signature command)))
                  (unless (sigillo-answer-good-p answer)
                    (signal 'bottega-sigillo-refused (list answer)))
                  after))
              commands signature))

(define-error 'bottega-sigillo-refused "Sigillo refuses")

(defun bottega-sigillo-judge-name (state name)
  "STATE, and NAME, a global at some levels, said to Sigillo after what it stands on."
  (let ((kind (bottega--global-kind (bottega-sigillo--lookup name))))
    (cond
     ((bottega-sigillo-outcome state name) state)
     ((eq kind 'con) (bottega-sigillo-judge-name state (bottega-sigillo--data-of name)))
     (t
      (let* ((names (cons name (and (eq kind 'data) (bottega-sigillo--constructors name))))
             (own (seq-map #'bottega-sigillo--type-of names))
             (clauses (and (eq kind 'def) (bottega-sigillo--clauses-of name)))
             ;; An open data is not said, and the types that are added to it may stand on it in turn.
             (needs (and (not (and (eq kind 'data) (bottega--open-data-p (bottega-sigillo-base name))))
                         (seq-difference
                          (seq-uniq (seq-mapcat #'bottega--globals-in
                                                (append own (seq-map #'bottega--rt-clause-body clauses))))
                          names)))
             (state (seq-reduce #'bottega-sigillo-judge-name needs state)))
        (condition-case trouble
            (pcase kind
              ('data (bottega-sigillo--seal state name own))
              ('def (bottega-sigillo--define state name (car own) clauses))
              ('extern (bottega-sigillo--extern state name (car own)))
              (_ (bottega-sigillo--beyond "not a declaration that Sigillo has: %s" kind)))
          (bottega-sigillo-beyond
           (bottega-sigillo--with-outcome state names `(beyond ,(cadr trouble))))
          (bottega-sigillo-refused
           (bottega-sigillo--with-outcome state names `(refused ,(format "%S" (cadr trouble)))))))))))

(defun bottega-sigillo-judge-all ()
  "All that is in the present state of Bottega, said to Sigillo: a state."
  (unless (bottega-sigillo-available-p)
    (error "bottega: Sigillo is not on the load-path"))
  (let ((max-lisp-eval-depth (max max-lisp-eval-depth 20000)))
    (seq-reduce #'bottega-sigillo-judge-name (hash-table-keys bottega--globals) (bottega-sigillo-empty))))

(provide 'bottega-sigillo)

;; Local Variables:
;; byte-compile-warnings: (not docstrings)
;; End:
;;; bottega-sigillo.el ends here
