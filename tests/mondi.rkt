#lang racket/base
;; The two trial worlds of MONDI.md §7: a description is realized into a plan nobody wrote, a
;; description that cannot be realized is refused before anything runs, and a wanted state is
;; reached once.

(require rackunit racket/port racket/string racket/file banco/main)

(define (session . lines)
  (with-output-to-string
    (λ ()
      (call-with-session
       (λ ()
         (define in (open-input-string (apply string-append (map (λ (l) (string-append l "\n")) lines))))
         (let loop ()
           (define stx (read-syntax 'test in))
           (unless (eof-object? stx) (eval-line stx) (loop))))))))

(define (says? out s) (regexp-match? (regexp-quote s) out))

;; --- consegna: the order comes from the needs, not from the order written ---
(define targets
  (string-append "(list (target \"deploy\" (exec \"kubectl\" (list \"apply\")) (list \"test\" \"image\"))"
                 " (target \"image\" (exec \"docker\" (list \"push\")) (list))"
                 " (target \"test\" (exec \"go\" (list \"test\")) (list)))"))
(define (consegna . lines) (apply session "(require cookbook/mondi/lib/consegna)" lines))

(let ([out (consegna (format "(claim d Delivery)\n(define d (delivery ~a auto))" targets)
                     "(claim tested (Precedes (program? \"go\" \"test\") (program? \"kubectl\" \"apply\") (deliver d)))"
                     "(define tested auto)"
                     "(claim pushed (Precedes (program? \"docker\" \"push\") (program? \"kubectl\" \"apply\") (deliver d)))"
                     "(define pushed auto)")])
  (check-false (says? out "✗") out))

;; a cycle, and a need nobody makes: not a Delivery
(check-true (says? (consegna (format "(claim d Delivery)\n(define d (delivery ~a auto))"
                                     (string-replace targets "(list \"push\")) (list))" "(list \"push\")) (list \"deploy\"))")))
                   "reduces to ⊥"))
(check-true (says? (consegna (format "(claim d Delivery)\n(define d (delivery ~a auto))"
                                     (string-replace targets "\"image\"))" "\"scan\"))")))
                   "reduces to ⊥"))

;; --- rilascio: the described recipes check, with the theorems of the written ones ---
(for ([f '("hello.rkt" "flow.rkt" "site.rkt")])
  (check-not-exn (λ () (dynamic-require `(lib ,(string-append "cookbook/mondi/" f)) #f))))

;; --- luogo: want makes it so, once; missing-of only asks ---
(define dir (make-temporary-file "mondi~a" 'directory))
(make-directory (build-path dir "vecchio"))
(define casa "(claim casa (List Want))\n(define casa (list (dir \"note\") (file \"note/oggi.txt\" \"una riga\") (gone \"vecchio\")))")
(define (luogo . lines) (apply session "(require cookbook/mondi/lib/luogo)" (format "(cd ~s)" (path->string dir)) casa lines))

(check-true (says? (luogo "(missing-of luogo casa)") "(gone \"vecchio\")"))
(check-true (directory-exists? (build-path dir "vecchio")))              ; asking touched nothing
(check-true (says? (luogo "(want luogo casa)" "(missing-of luogo casa)") "nil : (List Want)"))
(check-equal? (file->string (build-path dir "note" "oggi.txt")) "una riga\n")
(check-false (directory-exists? (build-path dir "vecchio")))
(define stamp (file-or-directory-modify-seconds (build-path dir "note" "oggi.txt")))
(sleep 1.1)
(void (luogo "(want luogo casa)"))                                               ; again: it is already so
(check-equal? (file-or-directory-modify-seconds (build-path dir "note" "oggi.txt")) stamp)
(delete-directory/files dir)

;; --- M6: who describes sees a world's vocabulary, not what it is made with ---
(require bottega/check)
(check-not-exn (λ () (dynamic-require '(lib "cookbook/mondi/shop.rkt") #f)))
(define (describes . lines) (check-string (apply string-append (map (λ (l) (string-append l "\n")) lines))))

;; a description in the world's words checks
(check-not-exn
 (λ () (describes "(require cookbook/mondi/lib/rilascio)"
                  "(claim r Does)"
                  "(define r (made (dir-at \"out\" empty)))")))
;; the plan's constructors, and the world's raw requests, are not in scope
(check-exn #rx"then" (λ () (describes "(require cookbook/mondi/lib/rilascio)"
                                       "(claim x (Export Dir))"
                                       "(define x (then (realize (delivery (list) auto)) (realize (delivery (list) auto))))")))
(check-exn #rx"overlay" (λ () (describes "(require cookbook/mondi/lib/rilascio)"
                                          "(claim x (Export Dir))"
                                          "(define x (overlay \"out\" empty))")))
(check-exn #rx"has no exec" (λ () (describes "(require (only-in cookbook/mondi/lib/luogo exec))")))
;; a world, in a lib directory, is made with all of it
(check-not-exn (λ () (dynamic-require '(lib "cookbook/mondi/lib/luogo.rkt") #f)))

;; --- rilascio: recipes 03, 08 and 10 described in one world give the plans of the written ones ---
(require disegno/run racket/runtime-path)
(define-runtime-path cookbook "../cookbook")
(define (same-place s)                            ; the directory the file is in, and the nonce of fresh commands
  (regexp-replace* #rx"<run>-[0-9]+"
                   (string-replace (string-replace s "cookbook/mondi/../hello" "cookbook/hello") "cookbook/mondi/" "cookbook/")
                   "<run>-N"))
(for ([written '("03-release.rkt" "08-release-flow.rkt" "10-aws-static-site.rkt")]
      [described '("hello.rkt" "flow.rkt" "site.rkt")])
  (check-equal? (same-place (plan-text (build-path cookbook "mondi" described)))
                (same-place (plan-text (build-path cookbook written)))
                described))
