;;; bottega-sigillo-test.el --- what Sigillo says of Bottega  -*- lexical-binding: t -*-

;; Copyright (C) 2026 Alvise Vitturi
;; SPDX-License-Identifier: LGPL-3.0-or-later

;;; Commentary:
;; make sigillo SIGILLO=../sigillo
;;
;;   what is judged     the whole prelude; of the book and the examples nothing is refused
;;   what is false      a proof that is put past Bottega's kernel does not get past Sigillo
;;   what computes      a translation of the right type that computes something else is refused
;;   the code           that of the judged terms and that of the clauses give the same values

;;; Code:

(require 'ert)
(require 'seq)
(require 'cl-lib)
(require 'bytecomp)
(require 'bottega-sigillo-elisp)

(unless (bottega-sigillo-available-p)
  (error "Sigillo is not on the load-path: make sigillo SIGILLO=its root"))

(defconst bottega-sigillo-test--root
  (expand-file-name ".." (file-name-directory (or load-file-name buffer-file-name))))

(defun bottega-sigillo-test--file (name)
  (expand-file-name name bottega-sigillo-test--root))

(defun bottega-sigillo-test--book ()
  (append (directory-files (bottega-sigillo-test--file "book") t "^[0-9].*\\.bottega\\'")
          (directory-files (bottega-sigillo-test--file "book/solutions") t "^[0-9].*\\.bottega\\'")))

(defun bottega-sigillo-test--with (word path)
  "The outcomes of the module at PATH that are WORD: each (NAME WORD ...)."
  (seq-filter (lambda (entry) (eq (cadr entry) word))
              (bottega-sigillo-outcomes (car (bottega-sigillo-module path "m")))))

;;;; What is judged

(ert-deftest bottega-sigillo-prelude ()
  ;; every name of the prelude, functions and proofs: nothing is beyond, nothing is refused
  (let ((path (bottega-sigillo-test--file "bottega/lib/prelude.bottega")))
    (should-not (bottega-sigillo-test--with 'beyond path))
    (should-not (bottega-sigillo-test--with 'refused path))
    (should (= (length (bottega-sigillo-test--with 'judged path)) 61))))

(ert-deftest bottega-sigillo-book ()
  ;; what is beyond the translation is said; what is translated is accepted
  (seq-do (lambda (path) (should (equal (list path (bottega-sigillo-test--with 'refused path)) (list path nil))))
          (append (bottega-sigillo-test--book)
                  (seq-map #'bottega-sigillo-test--file '("tests/esempi.bottega" "tests/giudicati.bottega" "bench/bench.bottega")))))

(ert-deftest bottega-sigillo-hard-cases ()
  ;; nothing there is beyond: each case is there to be translated
  (should-not (bottega-sigillo-test--with 'beyond (bottega-sigillo-test--file "tests/giudicati.bottega"))))

(ert-deftest bottega-sigillo-says-why ()
  (let ((beyond (append (bottega-sigillo-test--with 'beyond (bottega-sigillo-test--file "book/06-equality.bottega"))
                        (bottega-sigillo-test--with 'beyond (bottega-sigillo-test--file "book/07-exists.bottega")))))
    ;; K: Bottega has it, and Sigillo does not
    (should (string-search "has a variable twice" (caddr (assq 'unicità beyond))))
    ;; two constructors at a time
    (should (string-search "not a direct part" (caddr (assq 'pari? beyond))))
    (should (string-search "stands on" (caddr (assq 'solo-i-pari beyond))))))

(defun bottega-sigillo-test--outcome (source name)
  "What is said of NAME in SOURCE, a text of Bottega."
  (cdr (bottega-with-checked nil (bottega-read-forms source "<string>")
         (bottega-sigillo-outcome (bottega-sigillo-judge-all) name))))

(defun bottega-sigillo-test--instances (state)
  "The globals that STATE has at levels that are not their least, each with its outcome."
  (seq-filter (lambda (entry) (bottega-sigillo-instance-p (car entry))) (nth 4 state)))

(ert-deftest bottega-sigillo-levels ()
  ;; a global is said once for each of the levels it is used at, and not for the others
  (let* ((state (car (bottega-sigillo-module (bottega-sigillo-test--file "tests/giudicati.bottega") "m")))
         (signature (bottega-sigillo-signature state))
         (instances (bottega-sigillo-test--instances state)))
    (should-not (seq-remove (lambda (entry) (equal (cdr entry) '(judged))) instances))
    (should (equal (sort (seq-map (lambda (entry) (symbol-name (car entry))) instances) #'string<)
                   '("::{1.1}" "List{1.1}" "Maybe{1.1}" "constant{0.1}" "constant{1.3}" "constant{3.0}"
                     "how-many{1}" "just{1.1}" "map{1.0}" "nil{1.1}" "nothing{1.1}" "refl{1.0}" "refl{2.0}" "≡{1.0}" "≡{2.0}")))
    (pcase-dolist (`(,name ,statement)
                   '((b:List{1.1} (Pi (x (U 1)) (U 1)))
                     (b:Chooser (Pi (x (U 0)) (U 1)))
                     (b:how-many{1} (Pi (A (U 1)) (Pi (x (b:List{1.1} A)) b:Nat)))
                     ;; its types are in (U 1), and Sigillo wants it there with them
                     (b:≡{1.0} (Pi (A (U 1)) (Pi (x A) (Pi (x1 A) (U 1)))))))
      (should (equal (list name (caddr (assq name signature))) (list name statement)))))
  ;; the prelude is at its least everywhere
  (should-not (bottega-sigillo-test--instances
               (car (bottega-sigillo-module (bottega-sigillo-test--file "bottega/lib/prelude.bottega") "m")))))

(ert-deftest bottega-sigillo-levels-run-the-same ()
  ;; the code of a global is that of its least levels: at others it is the same
  (let* ((state (car (bottega-sigillo-module (bottega-sigillo-test--file "tests/giudicati.bottega") "m")))
         (body (lambda (name)
                 (pcase (sigillo-signature-entry (bottega-sigillo-signature state) (bottega-sigillo-name name))
                   (`(defined ,_ ,body) body)))))
    (dolist (name '(map{1.0} how-many{1} constant{3.0} constant{1.3}))
      (let ((base (bottega-sigillo-base name)))
        (should (equal (list name (bottega-sigillo-test--without-levels (funcall body name)))
                       (list name (bottega-sigillo-test--without-levels (funcall body base)))))))))

(defun bottega-sigillo-test--without-levels (term)
  "TERM, with each global at its least levels and each universe the first."
  (pcase term
    (`(U ,_) '(U 0))
    ((pred consp) (seq-map #'bottega-sigillo-test--without-levels term))
    ((pred symbolp) (bottega-sigillo-base term))
    (_ term)))

(ert-deftest bottega-sigillo-indices ()
  ;; a match on a type at an index that is not a variable: see also tests/giudicati.bottega
  (pcase-dolist (`(,type ,clause)
                 '(;; no constructor builds there
                   ("(¬ (≡ zero (add1 n)))" "(())")
                   ("(¬ (≡ 3 2))" "(())")
                   ("(¬ (≤ (add1 m) zero))" "(())")
                   ;; how large the other side is does not matter
                   ("(¬ (≡ 1000 3))" "(())")
                   ;; one does, and says what the variables are
                   ("(→ (≤ n 0) (≡ n 0))" "(≤-zero refl)")
                   ("(→ (≡ (:: 1 (:: n nil)) (:: m (:: 2 nil))) (≡ n 2))" "(refl refl)")))
    (should (equal (list type (bottega-sigillo-test--outcome
                               (format "(claim a %s) (define (a p) (match p %s))" type clause) 'a))
                   (list type '(judged)))))
  ;; a variable that is there twice is what K is about
  (seq-do (lambda (source)
            (should (string-search "a variable twice" (cadr (bottega-sigillo-test--outcome source 'a)))))
          '("(data Same : (→ Nat Nat Type) (same : (Same n n)))
(claim a (→ (Same m m) (≡ m m))) (define (a p) (match p (same refl)))"
            "(data Level : (→ Nat Nat Type) (low : (Level 0 0)) (up : (→ (Level m n) (Level (add1 m) (add1 n)))))
(claim a (→ (Level m m) (≡ m m))) (define (a p) (match p (low refl) ((up _) refl)))"))
  ;; the motive would look at a thousand successors
  (should (eq 'beyond (car (bottega-sigillo-test--outcome
                            "(claim a (¬ (≡ 3 1000))) (define (a p) (match p (())))" 'a)))))

(ert-deftest bottega-sigillo-texts ()
  ;; the texts and the externs: all judged, and each operation has the type it has in Bottega
  (let* ((path (bottega-sigillo-test--file "bottega/lib/text.bottega"))
         (state (car (bottega-sigillo-module path "m"))))
    (should-not (seq-remove (lambda (entry) (equal (cdr entry) '(judged))) (bottega-sigillo-outcomes state)))
    (dolist (name '(b:concat b:show b:contains? b:distinct? b:string-length b:substring b:split))
      (should (eq 'operation (car (sigillo-signature-entry (bottega-sigillo-signature state) name)))))
    ;; the arithmetic was held to its equations, and is computed
    (dolist (name '(b:+ b:∸ b:* b:≤? b:<? b:nat=?))
      (should (eq 'computed (car (sigillo-signature-entry (bottega-sigillo-signature state) name)))))))

(ert-deftest bottega-sigillo-operations-are-those-of-bottega ()
  ;; the kernel of Bottega, that of Sigillo and the code of a module each have their own function
  ;; for a primitive: on the same literals they give the same
  (let ((lines (append
                '("(≡ (string-length \"perché\") 6)" "(≡ (substring \"abcdef\" 2 4) \"cd\")"
                  "(≡ (substring \"abc\" 2 99) \"c\")" "(≡ (substring \"abc\" 3 1) \"\")"
                  "(≡ (split \"a,,b\" \",\") (list \"a\" \"\" \"b\"))" "(≡ (split \"aXb\" \"x\") (list \"aXb\"))"
                  "(≡ (show 1796472000) \"1796472000\")" "(≡ (contains? \"ABC\" \"b\") false)"
                  "(≡ (distinct? \"a\" \"A\") true)" "(≡ (concat \"a\" \"b\") \"ab\")"))))
    (seq-do-indexed
     (lambda (line index)
       (let ((source (format "(require bottega/lib/text)\n(claim line-%d %s)\n(define line-%d refl)" index line index)))
         (should (equal (list line (cdr (bottega-with-checked nil (bottega-read-forms source "<string>")
                                     (bottega-sigillo-outcome (bottega-sigillo-judge-all)
                                                              (intern (format "line-%d" index))))))
                        (list line '(judged))))))
     lines)))

(ert-deftest bottega-sigillo-open-data-in-a-circle ()
  ;; an open data, and one added to it that stands on it: beyond, and not without an end
  (let ((source "(data OP : (→ Type (Type 1)) #:open (op-ret : (→ A (OP A))))
(data OS : (→ Type (Type 1)) (os-do : (→ (OP A) (OS A))))
(extend OP (op-again : (→ (OS A) (OP A))))"))
    (bottega-with-checked nil (bottega-read-forms source "<string>")
      (let ((state (bottega-sigillo-judge-all)))
        (should (string-search "open data" (cadr (bottega-sigillo-outcome state 'OP))))
        (should (string-search "stands on OP" (cadr (bottega-sigillo-outcome state 'OS))))))))

;;;; What a statement becomes

(ert-deftest bottega-sigillo-statements ()
  ;; this is what is trusted: Sigillo judges the statement it is given, and not the one that was
  ;; meant.  So it is read here, as one would write it by hand
  (let ((signature (bottega-sigillo-signature
                    (car (bottega-sigillo-module (bottega-sigillo-test--file "bottega/lib/prelude.bottega") "m")))))
    (pcase-dolist (`(,name ,statement)
                   '((b:+-∸ (Pi (p b:Nat) (q b:Nat) (h (b:≤ q p)) (b:≡ b:Nat (b:+ q (b:∸ p q)) p)))
                     (b:Fn (Pi (x b:Nat) (x1 U) (x2 (U 1)) (U 1)))
                     (b:≤-from (Pi (m b:Nat) (n b:Nat) (x (b:So (b:≤? m n))) (b:≤ m n)))
                     (b:right (Pi (A U) (B U) (x2 B) (b:Either A B)))
                     (b:snd (Pi (A U) (B (Pi (x A) U)) (p (b:Σ A B)) (B (b:fst A B p))))
                     (b:¬ (Pi (x U) U))))
      (should (equal (list name (sigillo-surface-abbreviate (nth 1 (sigillo-signature-entry signature name))))
                     (list name statement))))))

;;;; What is false has no proof

(defun bottega-sigillo-test--smuggled (type body)
  "What becomes of a define of one argument and of TYPE, whose BODY nobody checked.
TYPE is text, and BODY a term of the core: it takes the place of the one that Bottega checked."
  (cdr (bottega-with-checked nil
           (bottega-read-forms (format "(claim bad %s)\n(define (bad x) x)" type) "<string>")
         (pcase-let ((`(,arity ,clause) (bottega--global-info (bottega--lookup 'bad))))
           (bottega--set-info 'bad (list arity (bottega--rt-clause (bottega--rt-clause-patterns clause)
                                                                   (bottega--rt-clause-size clause) body)))
           (bottega-sigillo-outcome (bottega-sigillo-judge-name (bottega-sigillo-empty) 'bad) 'bad)))))

(ert-deftest bottega-sigillo-refuses-what-is-false ()
  (let ((refl (bottega--tapp (bottega--tapp (bottega--tglob 'refl) (bottega--tglob 'Nat) 'i) (bottega--tnum 0) 'i)))
    ;; the way it is done says yes when it has to
    (should (equal (bottega-sigillo-test--smuggled "(→ (≡ 0 0) (≡ 0 0))" refl) '(judged)))
    (should (eq (car (bottega-sigillo-test--smuggled "(→ (≡ 0 1) (≡ 0 1))" refl)) 'refused))
    (should (eq (car (bottega-sigillo-test--smuggled "(→ Nat Nat)" (bottega--tglob 'true))) 'refused))
    ;; a define that calls itself on the same thing would prove anything
    (should (eq (car (bottega-sigillo-test--smuggled
                      "(→ ⊥ ⊥)" (bottega--tapp (bottega--tglob 'bad) (bottega--tvar 0) 'e)))
                'beyond))))

(ert-deftest bottega-sigillo-holds-a-function-to-its-clauses ()
  ;; a recursive call translated as zero has the type of +, and is not +
  (cl-letf (((symbol-function 'bottega-sigillo--hypothesis) (lambda (&rest _) 'b:zero)))
    (let ((outcome (cdr (bottega-with-checked nil (bottega-read-forms "(claim z Nat)\n(define z 0)" "<string>")
                          (bottega-sigillo-outcome (bottega-sigillo-judge-name (bottega-sigillo-empty) '+) '+)))))
      (should (eq (car outcome) 'refused))
      (should (string-search "not-same" (cadr outcome))))))

;;;; The code

(defun bottega-sigillo-test--define (defuns)
  "Compile DEFUNS without a warning, and define them."
  (seq-do (lambda (form)
            (let ((byte-compile-error-on-warn t)
                  (byte-compile-warnings '(not unresolved docstrings)))
              (fset (cadr form) (byte-compile (bottega--el-real `(lambda ,@(cddr form)))))))
          defuns))

(defun bottega-sigillo-test--both (path)
  "Define the module at PATH twice: as clauses-NAME, and as judged-NAME."
  (let ((forms (bottega--read-module-forms path)))
    (bottega-sigillo-test--define
     (cddr (bottega-with-checked path forms (bottega--module-forms forms "clauses")))))
  (bottega-sigillo-test--define (cddr (bottega-sigillo-module path "judged"))))

(defun bottega-sigillo-test--agree (name &rest arguments)
  "NAME on ARGUMENTS gives the same in both: that value."
  (let ((values (seq-map (lambda (feature) (apply (intern (format "%s-%s" feature name)) arguments))
                         '("clauses" "judged"))))
    (should (equal (list name arguments (car values)) (list name arguments (cadr values))))
    (car values)))

(ert-deftest bottega-sigillo-code-agrees ()
  (dolist (accelerate '(t nil))
    (let ((bottega-sigillo-accelerate accelerate)
          (lists '(nil (0) (3 1 2) (5 5 0 9 3 1 4) (1 2 3 4 5 6 7 8))))
      (bottega-sigillo-test--both (bottega-sigillo-test--file "bench/bench.bottega"))
      (dolist (list lists)
        (dolist (name '(sum sorted mapped joined)) (bottega-sigillo-test--agree name list))
        (dolist (other lists) (bottega-sigillo-test--agree 'rev-onto list other)))
      (dotimes (a 7)
        (bottega-sigillo-test--agree 'weight (bottega-sigillo-test--agree 'grow a))
        (dotimes (b 7)
          (bottega-sigillo-test--agree 'arithmetic a b)
          (bottega-sigillo-test--agree 'compared a b)))
      (bottega-sigillo-test--both (bottega-sigillo-test--file "tests/giudicati.bottega"))
      (dotimes (a 4)
        (dotimes (b 4)
          (bottega-sigillo-test--agree 'which a b)
          (dotimes (k 4) (bottega-sigillo-test--agree 'cross k a b))))
      (dolist (list (take 3 lists))
        (bottega-sigillo-test--agree 'weave list 1 '(7))
        (bottega-sigillo-test--agree 'each list 2)
        (bottega-sigillo-test--agree 'spread list 1 5))
      (bottega-sigillo-test--agree 'either-way 3 t (bottega-sigillo-test--agree 'three))
      ;; with texts, records and proofs inside values: judged code beside that of the clauses
      (bottega-sigillo-test--both (bottega-sigillo-test--file "tests/esempi.bottega"))
      (dotimes (n 7)
        (bottega-sigillo-test--agree 'pari? n)
        (bottega-sigillo-test--agree 'Limite.n (bottega-sigillo-test--agree 'fino-a n)))
      (dolist (list lists)
        (dolist (name '(primo coppie)) (bottega-sigillo-test--agree name list))
        (bottega-sigillo-test--agree 'più-n 10 list))
      (bottega-sigillo-test--agree 'quante-a '("a" "b" "a"))
      (bottega-sigillo-test--agree 'profondità '(coppia (ocra) (coppia (terra 3) (ocra)))))))

(ert-deftest bottega-sigillo-a-last-call-is-a-loop ()
  ;; an accumulator does not fill the stack of Emacs, however long the list
  (bottega-sigillo-test--define
   (cddr (bottega-sigillo-module (bottega-sigillo-test--file "bench/bench.bottega") "judged")))
  (should (= (length (funcall 'judged-rev-onto (make-list 100000 1) nil)) 100000)))

(provide 'bottega-sigillo-test)
;;; bottega-sigillo-test.el ends here
