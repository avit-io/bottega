#lang racket/base
;; The Emacs Lisp backend (bottega/elisp.rkt). tests/elisp/esempi.rkt proves its facts by computing;
;; here Emacs computes the same applications from the compiled code, and the two must agree. The
;; generated code must also byte-compile without a single warning.
;; Without emacs in the PATH, only the compilation is checked.

(require rackunit racket/file racket/port racket/string racket/system racket/runtime-path
         bottega/elisp)

(define-runtime-path esempi "elisp/esempi.rkt")

(define text (module->elisp esempi "esempi"))

(test-case "the theorems are listed, as written, and left out of the code"
  (check-true (string-contains? text ";;   f-somma : (≡ (somma (:: 1 (:: 2 (:: 39 nil)))) 42)"))
  (check-false (string-contains? text "(defun esempi-f-somma")))

(test-case "type arguments are erased: List is a list, ++ takes two arguments"
  (check-true (string-contains? text "(defun esempi-primo (a_"))
  (check-false (string-contains? text "'tipo (car")))

(test-case "a module with a TODO does not compile"
  (define dir (make-temporary-directory))
  (define file (build-path dir "buco.rkt"))
  (with-output-to-file file
    (λ () (display "#lang bottega\n(claim n Nat)\n(define n TODO)\n")))
  (check-exn #rx"TODO" (λ () (module->elisp file "buco")))
  (delete-directory/files dir))

;; Emacs's answer to each application, as Emacs prints it, and the fact of esempi.rkt it agrees with.
(define probes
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
    ("(esempi-pezzi \"\")" "1")                         ; the empty text is one piece, in Racket and in Emacs
    ("(esempi-mezzo \"città\")" "\"ittà\"")
    ("(esempi-coppie (list 1 2))" "((0 1) (0 2))")    ; f-coppie: a partial application
    ;; a proof in a value is tt, with no recursion: a million would end Emacs's stack otherwise
    ("(esempi-fino-a 1000000)" "(limite 1000000 (tt))")))

(define emacs (find-executable-path "emacs"))

(when emacs
  (define dir (make-temporary-directory))
  (define el (build-path dir "esempi.el"))
  (call-with-output-file el (λ (o) (write-string text o)))
  (define (run . args)
    (parameterize ([current-directory dir])
      (with-output-to-string
        (λ () (parameterize ([current-error-port (current-output-port)])
                (apply system* emacs "--batch" "-Q" args))))))
  (test-case "the code byte-compiles without warnings"
    (define out (run "--eval" "(setq byte-compile-error-on-warn t)" "-f" "batch-byte-compile" "esempi.el"))
    (check-true (file-exists? (build-path dir "esempi.elc")) out))
  (define driver (build-path dir "prove.el"))
  (call-with-output-file driver
    (λ (o)
      (write-string ";;; -*- lexical-binding: t; coding: utf-8 -*-\n" o)
      (for ([p probes])
        (fprintf o "(princ (format \"%S\\n\" ~a))\n" (car p)))))
  (define answers (string-split (run "-l" "esempi.elc" "-l" "prove.el") "\n"))
  (for ([p probes] [a answers])
    (test-case (car p) (check-equal? a (cadr p))))
  (delete-directory/files dir))
