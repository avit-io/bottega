#lang racket/base
;; A backend: a checked bottega module, compiled to Emacs Lisp.
;;
;;   racket -l bottega/elisp -- MODULE.rkt FEATURE > FEATURE.el
;;
;; The module is checked first, by the same kernel as raco make: a module with an error or a TODO
;; does not compile. Then its defines become defuns named FEATURE-name, with what they use from the
;; libraries as FEATURE--name. Curry–Howard is kept where it lives, in the checker: a theorem is a
;; program the kernel has checked, and what the compiled code computes is what was proved about.
;; Nothing is postulated to compile.
;;
;; Erasure. Only what cannot compute is left out: an argument whose type is a universe (a type
;; argument), the types themselves (they compile to 'tipo), and the defines whose type is a
;; proposition, the theorems, which are listed in the file's header with their statement. A proof
;; that is data (the witness of a Σ, a proof matched on) stays a value.
;;
;; Values, so that the compiled code and hand-written Emacs Lisp speak without translating:
;;   Nat      an integer (zero/add1 only in the logic, as in the evaluator)
;;   Bool     t and nil
;;   String   a string
;;   List     a list: nil and cons
;;   Maybe    nil, or a list of one element: (just x) is (x)
;;   any other constructor: (name arg …), its type arguments left out
;; Evaluation is strict, as in eval.rkt; if compiles to Emacs Lisp's if, which is the same for a
;; total, pure language.
;; ponytail: Emacs Lisp has no tail calls: a structural recursion on a long list can reach
;; max-lisp-eval-depth. Compile the recursions that are loops into loops when one bites.
;; Every extern has its translation, below; one added without it refuses, at compile time, the
;; modules that reach it.

(require racket/match racket/list racket/string racket/path
         "check.rkt" "core/state.rkt" "core/term.rkt" "core/eval.rkt" "core/print.rkt")
(provide module->elisp elisp-text)

;; --- what each global is, at run time ---

;; For each binder of a type: #t if it is erased (its domain is a universe).
(define (erasure-mask type)
  (let loop ([v (force type)] [l 0])
    (match v
      [(vpi _ _ dom _ _) (cons (vtype? (force dom)) (loop (force (pi-codomain v (vvar l))) (+ l 1)))]
      [_ '()])))

;; Whether a type's last codomain is a universe: the global builds types, and computes nothing.
(define (type-former? type)
  (let loop ([v (force type)] [l 0])
    (match v
      [(vpi _ _ _ _ _) (loop (force (pi-codomain v (vvar l))) (+ l 1))]
      [(vtype _) #t]
      [_ #f])))

(define (global-arity n)
  (define g (lookup n))
  (case (global-kind g)
    [(def) (car (global-info g))]
    [else (length (erasure-mask (global-type g)))]))

(define (mask-of n) (take (erasure-mask (global-type (lookup n))) (global-arity n)))

;; theorems and type formers compile to nothing. A theorem: its type is a proposition, or it ends in
;; (So b), which is ⊤ or ⊥ whatever b is (So is a name of the core: no module redefines it).
(define (theorem? n)
  (define type (global-type (lookup n)))
  (or (proposition? type)
      (let loop ([v (force type)] [l 0])
        (match v
          [(vpi _ _ _ _ _) (loop (force (pi-codomain v (vvar l))) (+ l 1))]
          [(vglob s _) (eq? (display-name s) 'So)]
          [_ #f]))))
(define (computes? n)
  (define g (lookup n))
  (and (memq (global-kind g) '(def con extern))
       (not (type-former? (global-type g)))))

;; A call to a theorem does not run. In a total language a closed proof of (So b) or ⊤ can only be
;; tt, and one of an equality only refl (canonicity): the call compiles to that value, and the
;; proof's recursion, on a number as large as a buffer, never happens at run time. refl written
;; as it is compiles to the same value: its argument, (≡ (clashes bindings) nil)'s list, would be
;; computed for nothing.
;; → (binders . value), or #f where the global is not such a theorem.
;; ponytail: refl's own argument is 'prova; a pattern that took a value out of a refl would get it.
(define (canonical-proof n)
  (define g (lookup n))
  (and g (or (eq? (global-kind g) 'def) (builtin? n 'refl))
       (let loop ([v (force (global-type g))] [l 0])
         (match v
           [(vpi _ _ _ _ _) (loop (force (pi-codomain v (vvar l))) (+ l 1))]
           [(vglob s _)
            (define value
              (cond [(and (builtin 'tt) (or (eq? (display-name s) 'So) (builtin? s 'unit)))
                     (construct (builtin 'tt) '())]
                    [(and (builtin 'refl) (builtin? s 'eq))
                     (construct (builtin 'refl) (for/list ([e (mask-of (builtin 'refl))] #:unless e) ''prova))]
                    [else #f]))
            (and value (cons l value))]
           [_ #f]))))

;; --- names ---

(define current-names (make-parameter #f))     ; internal name → Emacs Lisp symbol
(define current-feature (make-parameter #f))
(define current-exported (make-parameter '()))

(define (elisp-name n)
  (hash-ref! (current-names) n
             (λ ()
               (define base (format "~a~a~a" (current-feature)
                                    (if (memq n (current-exported)) "-" "--")
                                    (display-name n)))
               (define taken (for/hash ([s (in-hash-values (current-names))]) (values s #t)))
               (let loop ([k 2] [s (string->symbol base)])
                 (if (hash-ref taken s #f)
                     (loop (+ k 1) (string->symbol (format "~a~~~a" base k)))
                     s)))))

(define counter (make-parameter (box 0)))
(define (fresh x)
  (define b (counter))
  (set-box! b (+ 1 (unbox b)))
  (string->symbol (format "~a_~a" (if (eq? x '_) "x" x) (unbox b))))

;; --- terms ---

(define current-used (make-parameter #f))      ; box: the globals reached, to compile them too
(define (use! n) (set-box! (current-used) (append (unbox (current-used)) (list n))))

(define (spine t)
  (let loop ([t t] [args '()])
    (match t
      [(tapp f u _) (loop f (cons u args))]
      [_ (values t args)])))

;; env: the Emacs Lisp expressions of the bound variables, innermost first.
(define (compile-term t env)
  (match t
    [(tvar i) (list-ref env i)]
    [(tann e _) (compile-term e env)]
    [(tstr s) s]
    [(tnum n) n]
    [(or (tpi _ _ _ _) (ttype _)) ''tipo]
    [(tlam x _ body)
     (define v (fresh x))
     (define b (compile-term body (cons v env)))
     `(lambda (,(if (occurs? v b) v (string->symbol (format "_~a" v)))) ,b)]
    [(or (tmeta _) (timeta _)) (error 'elisp "an unsolved metavariable reached the compiler")]
    [_ (let-values ([(head args) (spine t)])
         (define proof (and (tglob? head) (canonical-proof (tglob-name head))))
         (if proof                                     ; its arguments are not even compiled
             (for/fold ([b (cdr proof)]) ([_ (max 0 (- (car proof) (length args)))])
               `(lambda (,(string->symbol (format "_~a" (fresh 'p)))) ,b))
             (compile-application head (map (λ (a) (compile-term a env)) args) env)))]))

(define (funcall-all f args)
  (for/fold ([f f]) ([a args]) `(funcall ,f ,a)))

(define (compile-application head args env)
  (match head
    [(tglob n)
     (define g (lookup n))
     (cond
       [(or (eq? (global-kind g) 'data) (type-former? (global-type g))) ''tipo]
       [else
        (define arity (global-arity n))
        (if (< (length args) arity)
            (partial n args arity)
            (let-values ([(now later) (split-at args arity)])
              (funcall-all (saturated n now) later)))])]
    [_ (funcall-all (compile-term head env) args)]))

;; A global with all its arguments: the type arguments are dropped here.
(define (saturated n args)
  (define kept (for/list ([a args] [e (mask-of n)] #:unless e) a))
  (case (global-kind (lookup n))
    [(con) (construct n kept)]
    [else
     (match (builtin-key n)
       ['if (match kept [(list c a b) `(if ,c ,a ,b)])]
       [_ (use! n) `(,(elisp-name n) ,@kept)])]))

;; A global with some of its arguments: a lambda for each one missing. The given ones are bound
;; first, so that they are computed once; a type argument is not bound at all, since saturated
;; drops it, and a missing one is taken under a name Emacs knows to be unused.
(define (partial n args arity)
  (define mask (mask-of n))
  (define (erased? i) (and (< i (length mask)) (list-ref mask i)))
  (define given (for/list ([a args] [i (in-naturals)])
                  (if (or (symbol? a) (erased? i)) a (fresh 'p))))
  (define missing (for/list ([i (in-range (length args) arity)])
                    (if (erased? i) (string->symbol (format "_~a" (fresh 'a))) (fresh 'a))))
  (define body (for/foldr ([body (saturated n (append given missing))]) ([m missing]) `(lambda (,m) ,body)))
  (define lets (for/list ([g given] [a args] [i (in-naturals)] #:unless (or (symbol? a) (erased? i)))
                 `(,g ,a)))
  (if (null? lets) body `(let ,lets ,body)))

;; A global as a value: curried, one argument at a time, the type arguments taken and ignored.
(define (global-value n)
  (define params (for/list ([e (mask-of n)])
                   (if e (string->symbol (format "_~a" (fresh 'a))) (fresh 'a))))
  (define body (saturated n params))
  (for/foldr ([body body]) ([p params]) `(lambda (,p) ,body)))

(define (construct n kept)
  (match (builtin-key n)
    ['zero 0]
    ['suc `(1+ ,(car kept))]
    ['true 't]
    ['false 'nil]
    ['nil 'nil]
    ['cons `(cons ,(car kept) ,(cadr kept))]
    ['nothing 'nil]
    ['just `(list ,(car kept))]
    [_ `(list ',(constructor-tag n) ,@kept)]))

(define (constructor-tag n) (string->symbol (format "~a" (display-name n))))

;; --- patterns ---

;; → (values tests bindings), bindings: (slot . expression)
(define (compile-pattern p e)
  (match p
    [(pvar slot) (values '() (list (cons slot e)))]
    [(pdot) (values '() '())]
    [(pcon k args)
     (define kept (for/list ([a args] [er (mask-of k)]) (cons a er)))
     ;; the erased arguments' patterns bind types: 'tipo
     (define-values (_t erased-binds) (patterns (for/list ([a kept] #:when (cdr a)) (car a)) (λ (_) ''tipo)))
     (define real (for/list ([a kept] #:unless (cdr a)) (car a)))
     (define-values (test accessors)
       (match (builtin-key k)
         ['zero (values `((eql ,e 0)) '())]
         ['suc (values `((> ,e 0)) (list `(1- ,e)))]
         ['true (values (list e) '())]
         ['false (values `((not ,e)) '())]
         [(or 'nil 'nothing) (values `((null ,e)) '())]
         ['cons (values `((consp ,e)) (list `(car ,e) `(cdr ,e)))]
         ['just (values `((consp ,e)) (list `(car ,e)))]
         [_ (values `((consp ,e) (eq (car ,e) ',(constructor-tag k)))
                    (for/list ([i (length real)]) `(nth ,(+ i 1) ,e)))]))
     (define-values (sub-tests sub-binds) (patterns real (λ (i) (list-ref accessors i))))
     (values (append test sub-tests) (append erased-binds sub-binds))]))

(define (patterns ps expression-of)
  (for/fold ([tests '()] [binds '()]) ([p ps] [i (in-naturals)])
    (define-values (t b) (compile-pattern p (expression-of i)))
    (values (append tests t) (append binds b))))

;; --- defines ---

;; The accelerated library defines (eval.rkt): the arithmetic of Nat, as Emacs's integers do it.
;; Another accelerated define is compiled from its body, as any other.
(define fast
  (hasheq 'plus (λ (a b) `(+ ,a ,b)) 'monus (λ (a b) `(max 0 (- ,a ,b))) 'times (λ (a b) `(* ,a ,b))
          'leq? (λ (a b) `(<= ,a ,b)) 'lt? (λ (a b) `(< ,a ,b)) 'nat-eq? (λ (a b) `(= ,a ,b))))

;; The externs that have a translation: those of bottega/lib/text.rkt that a module written for
;; Emacs needs. A module that uses another extern does not compile, and the error names it.
(define externs                                   ; primitive → (params body)
  (hasheq '%concat '((a b) (concat a b))
          '%show '((n) (number-to-string n))
          '%contains? '((s x) (and (string-search x s) t))
          '%distinct? '((a b) (not (string= a b)))
          '%string-length '((s) (length s))
          '%substring '((s a b) (let* ((n (length s)) (a (min a n))) (substring s a (max a (min b n)))))
          '%split '((s sep) (split-string s (regexp-quote sep)))))

(define (compile-global n)
  (define g (lookup n))
  (define kept-params (for/list ([e (mask-of n)] #:unless e) (fresh 'a)))
  (define name (elisp-name n))
  (case (global-kind g)
    [(def)
     (define key (builtin-key n))
     (cond
       [(hash-ref fast key #f) => (λ (f) `(defun ,name ,kept-params ,(apply f kept-params)))]
       [else
        (define body (compile-clauses n kept-params))
        (define params (for/list ([p kept-params])          ; unused: _ in front, as Emacs wants
                         (if (occurs? p body) p (string->symbol (format "_~a" p)))))
        `(defun ,name ,params ,body)])]
    [(extern)
     (define spec (car (global-info g)))
     (match (hash-ref externs (car spec) #f)
       [(list params body) `(defun ,name ,params ,body)]
       [#f (oops "~a: the extern ~a has no Emacs Lisp translation yet" (display-name n) (car spec))])]))

;; Every clause: its tests, then its body with the pattern variables bound. A binding the body does
;; not use is left out (an accessor computes nothing), and so is a test that is always true.
(define (compile-clauses n kept-params)
  (match-define (cons _ clauses) (global-info (lookup n)))
  ;; every argument: its parameter, or 'tipo where it was erased
  (define args (let loop ([mask (mask-of n)] [ps kept-params])
                 (cond [(null? mask) '()]
                       [(car mask) (cons ''tipo (loop (cdr mask) ps))]
                       [else (cons (car ps) (loop (cdr mask) (cdr ps)))])))
  (define compiled
    (for/list ([c clauses])
      (define-values (tests binds) (patterns (rt-clause-patterns c) (λ (i) (list-ref args i))))
      (define slots (for/list ([_ (rt-clause-size c)]) (fresh 's)))
      (define body (compile-term (rt-clause-body c) (reverse slots)))
      (define used (for/list ([s slots] [i (in-naturals)] #:when (occurs? s body))
                     `(,s ,(cond [(assv i binds) => cdr] [else 'nil]))))
      (list tests (if (null? used) body `(let* ,used ,body)))))
  (define stuck `(error ,(format "bottega: ~a has no case for these arguments" (display-name n))))
  (cond
    [(null? compiled) stuck]
    [(null? (car (car compiled))) (cadr (car compiled))]   ; the first clause always matches
    [else
     `(cond
        ,@(for/list ([c compiled])
            (match c
              [(list '() body) `(t ,body)]
              [(list (list test) body) `(,test ,body)]
              [(list tests body) `((and ,@tests) ,body)]))
        ,@(if (null? (car (last compiled))) '() `((t ,stuck))))]))

(define (occurs? x e)
  (cond [(eq? x e) #t]
        [(pair? e) (or (occurs? x (car e)) (occurs? x (cdr e)))]
        [else #f]))

;; --- a module ---

;; → the Emacs Lisp text of the module at path, as feature
(define (module->elisp path feature)
  (call-with-checked-file path
    (λ ()
      ;; the module's own names: as written first, then those a declaration makes (a record's
      ;; constructor and projections), in alphabetical order
      (define written (module-declaration-order path))
      (define made (sort (filter (λ (x) (not (memq x written))) (hash-keys (current-own)))
                         string<? #:key symbol->string))
      (define own (for/list ([x (append written made)] #:when (lookup (scope-ref x))) (scope-ref x)))
      (define theorems (filter (λ (n) (and (global-kind? n 'def) (theorem? n))) own))
      (define exported (filter (λ (n) (and (global-kind? n 'def) (computes? n) (not (theorem? n)))) own))
      (parameterize ([current-names (make-hasheq)]
                     [current-feature feature]
                     [current-exported exported]
                     [current-used (box exported)]
                     [counter (box 0)])
        (define done (make-hasheq))
        (define forms
          (let loop ([acc '()])
            (define todo (filter (λ (n) (not (hash-ref done n #f))) (unbox (current-used))))
            (if (null? todo)
                (reverse acc)
                (let ([n (car todo)])
                  (hash-set! done n #t)
                  (loop (if (memq (global-kind (lookup n)) '(def extern)) (cons (compile-global n) acc) acc))))))
        (elisp-text path feature theorems forms)))))

;; The names a module declares, in order: (define x …), (claim x …), (data x …) heads.
(define (module-declaration-order path)
  (define forms (call-with-input-file path (λ (in) (read-line in) (let loop ([acc '()]) (define d (read in)) (if (eof-object? d) (reverse acc) (loop (cons d acc)))))))
  (remove-duplicates
   (for*/list ([d forms] #:when (and (pair? d) (memq (car d) '(define claim))) [x (in-value (if (pair? (cadr d)) (car (cadr d)) (cadr d)))])
     x)))

(define (elisp-text path feature theorems forms)
  (define file (path->string (file-name-from-path path)))
  (string-append
   (format ";;; ~a.el --- compiled by bottega from ~a  -*- lexical-binding: t; coding: utf-8 -*-\n\n" feature file)
   ";;; Commentary:\n"
   (format ";; Generated: do not edit. Edit ~a and compile it again with\n;;   racket -l bottega/elisp -- ~a ~a\n" file file feature)
   ";; Every definition was checked by bottega's kernel before being compiled; types are erased.\n"
   (if (null? theorems)
       ""
       (string-append
        ";;\n;; Theorems proved in the module, left out of the code:\n"
        (string-append*
         (for/list ([n theorems])
           (format ";;   ~a : ~s\n" (display-name n) (term->sexp '() (or (signature-of n) (reify 0 (global-type (lookup n))))))))))
   "\n;;; Code:\n\n"
   (string-join (map show-elisp forms) "\n\n")
   (format "\n\n(provide '~a)\n;;; ~a.el ends here\n" feature feature)))

;; --- printing Emacs Lisp ---

(define (symbol-text s)
  (define str (symbol->string s))
  (apply string-append
         (for/list ([c str] [i (in-naturals)])
           (if (or (memv c '(#\space #\( #\) #\[ #\] #\" #\' #\` #\, #\; #\# #\\))
                   (and (= i 0) (memv c '(#\? #\.))))      ; ? and . only matter at the start
               (string #\\ c)
               (string c)))))

(define (atom-text x)
  (cond [(symbol? x) (symbol-text x)]
        [(string? x) (string-append "\""
                                    (for/fold ([s x]) ([r '(("\\" "\\\\") ("\"" "\\\"") ("\n" "\\n") ("\t" "\\t"))])
                                      (string-replace s (car r) (cadr r)))
                                    "\"")]
        [(exact-integer? x) (number->string x)]
        [else (error 'elisp "cannot print ~s" x)]))

(define (flat x)
  (match x
    [(list 'quote y) (string-append "'" (flat y))]
    [(? list?) (string-append "(" (string-join (map flat x) " ") ")")]
    [_ (atom-text x)]))

;; One line when it fits; otherwise the head and first argument, the rest below.
(define (show-elisp x [indent 0])
  (define one (flat x))
  (cond
    [(or (not (pair? x)) (eq? (car x) 'quote) (<= (+ indent (string-length one)) 96)) one]
    [else
     (define head (flat (car x)))
     (define pad (make-string (+ indent 2) #\space))
     (define rest (cdr x))
     (define on-line (min (length rest)
                          (case (car x)
                            [(defun) 2]                        ; name and parameters
                            [(lambda let* let if) 1]
                            [else 0])))
     (string-append
      "(" head
      (string-append* (for/list ([y (take rest on-line)]) (string-append " " (flat y))))
      (string-append* (for/list ([y (drop rest on-line)])
                        (string-append "\n" pad (show-elisp y (+ indent 2)))))
      ")")]))

(module+ main
  (require racket/cmdline)
  (command-line
   #:program "bottega/elisp"
   #:args (module feature)
   (display (module->elisp (simplify-path (path->complete-path module)) feature))))
