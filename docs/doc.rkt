#lang racket/base
;; The forms of the documentation's examples. An example is a banco session: its lines are checked
;; and computed by bottega while the site is built, and what is shown under a line is what banco
;; printed. A line that does not check, or that fails, fails the build: the documentation cannot
;; drift from the code. In @example the world is never touched: the plans run dry (PRINCIPLES.md B7), so a
;; request with no dry answer is a failure; a plan is shown with ,plan.
;;   @example{(record Pod (name String) (restarts Nat))
;;            (pod #:restarts 1 #:name "a")}
;; The colours are banco's, by role: the line as the prompt paints it (roles), the answer as banco
;; paints it (painter); a role is a class, site.css gives it Ocra's colour.

(require racket/port racket/string racket/list racket/pretty scribble/base scribble/core scribble/html-properties
         racket/file (only-in ocra ansi-roles) bottega/apply bottega/check banco/main)
(provide example live refused refused-at-last world)

(define example-style (style "bottega-example" (list (alt-tag "pre"))))

(define (painted role s) (if role (element (style (symbol->string role) '()) s) s))

;; The lines of the session, as they are written in the source (one entry per form).
(define (forms text)
  (define in (open-input-string text))
  (port-count-lines! in)
  (let loop ()
    (define stx (read-syntax 'docs in))
    (cond
      [(eof-object? stx) '()]
      [(member (syntax->datum stx) '((unquote plan) (unquote type)))   ; ,plan e is one entry, as at the prompt
       (define e (read-syntax 'docs in))
       (cons (datum->syntax #f (list (syntax->datum stx) e)
                            (list 'docs #f #f (syntax-position stx) (- (+ (syntax-position e) (syntax-span e)) (syntax-position stx))))
             (loop))]
      [else (cons stx (loop))])))

;; A line as the prompt paints it: runs of one role, the continuation lines under the indicator.
(define (line-content s [under "\n  "])
  (define slots (or (roles s) (make-vector (string-length s) -1)))
  (define (role i) (for/first ([r ansi-roles] #:when (= (cadr r) (vector-ref slots i))) (car r)))
  (define (indent t) (string-replace t "\n" under))
  (let loop ([i 0])
    (if (= i (string-length s))
        '()
        (let* ([r (role i)]
               [j (let run ([j i]) (if (and (< j (string-length s)) (eq? (role j) r)) (run (add1 j)) j))])
          (cons (painted r (indent (substring s i j))) (loop j))))))

;; What banco printed, with the painter's marks (\1 role \2 text \3) made elements.
(define (mark role s) (format "\1~a\2~a\3" role s))
(define (answer-content o)
  (append* (for/list ([m (regexp-match* #rx"\1([^\2]*)\2([^\3]*)\3|[^\1]+" o #:match-select values)])
    (cond [(not (cadr m)) (line-content (car m) "\n")]               ; a plan: a term
          [(equal? (cadr m) "syn-value") (line-content (caddr m) "\n")] ; a value: a term, as a line is
          [else (list (painted (string->symbol (cadr m)) (caddr m)))]))))

(define (run-line stx)
  (with-output-to-string
    (λ ()
      (define d (syntax-e stx))
      (if (and (pair? d) (list? (syntax->datum (car d))) (pair? (cdr d)))
          (show-line (cadr (syntax->datum (car d))) (cadr d))
          (eval-line stx)))))

;; A session of the prompt, as it is: it describes (PRINCIPLES.md M6). must: what every line has
;; to do, 'check (no ✗), 'refuse (a ✗ each: lines the prompt does not take), or 'refuse-last (the
;; lines before prepare, the last is refused).
(define (session text must)
  (define entries
    (parameterize ([pretty-print-columns 64] [painter mark])   ; the column of the page
      (call-with-session #:describes? #t
       (λ ()
         (say-run!)                               ; the examples are sessions of the prompt
         (define all (forms text))
         (for/list ([stx all] [i (in-naturals)])
           (define src (substring text (sub1 (syntax-position stx)) (+ (sub1 (syntax-position stx)) (syntax-span stx))))
           (define line (line-content src))                       ; before it runs: as it is typed
           (define o (string-trim (run-line stx) #:left? #f))
           (define refused? (regexp-match? #rx"✗" o))
           (unless (eq? refused? (case must [(check) #f] [(refuse) #t] [(refuse-last) (= i (sub1 (length all)))]))
             (error 'example "~s: ~a\n~a" (syntax->datum stx) (if refused? "refused" "not refused") o))
           (append (list (painted 'prompt "❯ ")) line
                   (if (string=? o "") '() (cons "\n" (answer-content o)))))))))
  (paragraph example-style (append* (add-between entries (list "\n")))))

;; @example: checked and computed, the world never touched (dry).
(define (example . strs) (parameterize ([dry? #t]) (session (string-append* strs) 'check)))

;; @refused: lines the prompt does not take, with what it says.
(define (refused . strs) (parameterize ([dry? #t]) (session (string-append* strs) 'refuse)))

;; @refused-at-last: some lines that prepare, and one the prompt does not take.
(define (refused-at-last . strs) (parameterize ([dry? #t]) (session (string-append* strs) 'refuse-last)))

;; @live: the session runs, in an empty directory made for it: what is shown is what the world
;; answered while the site was built. For the worlds that ask and want (files, git).
(define (live . strs)
  (define dir (make-temporary-file "docs~a" 'directory))
  (begin0
    (parameterize ([current-directory dir]
                   [current-environment-variables (environment-variables-copy (current-environment-variables))])
      (for ([kv '(("GIT_AUTHOR_NAME" "vasari") ("GIT_AUTHOR_EMAIL" "vasari@example.com") ("GIT_COMMITTER_NAME" "vasari")
                  ("GIT_COMMITTER_EMAIL" "vasari@example.com") ("GIT_CONFIG_GLOBAL" "/dev/null") ("GIT_CONFIG_SYSTEM" "/dev/null")
                  ("GIT_AUTHOR_DATE" "2026-12-04T09:00:00Z") ("GIT_COMMITTER_DATE" "2026-12-04T09:00:00Z"))])
        (putenv (car kv) (cadr kv)))
      (session (string-append* strs) 'check))
    (delete-directory/files dir)))

;; @world: the source of a world, a module in a lib directory: checked from that side, where the
;; plan's constructors are seen. Shown as it is written.
(define (world . strs)
  (define text (string-append* strs))
  (parameterize ([makes-worlds #t]) (check-string text))
  (paragraph example-style (line-content text "\n")))
