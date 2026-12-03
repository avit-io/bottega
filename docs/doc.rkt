#lang racket/base
;; The forms of the documentation's examples. An example is a banco session: its lines are checked
;; and computed by bottega while the site is built, and what is shown under a line is what banco
;; printed. A line that does not check, or that fails, fails the build: the documentation cannot
;; drift from the code. The world is never touched: the plans run dry (PRINCIPLES.md B7), so a
;; request with no dry answer is a failure; a plan is shown with ,plan.
;;   @example{(record Pod (name String) (restarts Nat))
;;            (pod #:restarts 1 #:name "a")}
;; The colours are banco's, by role: the line as the prompt paints it (roles), the answer as banco
;; paints it (painter); a role is a class, site.css gives it Ocra's colour.

(require racket/port racket/string racket/list racket/pretty scribble/base scribble/core scribble/html-properties
         (only-in ocra ansi-roles) bottega/apply banco/main)
(provide example)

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

(define (example . strs)
  (define text (string-append* strs))
  (define entries
    (parameterize ([dry? #t] [pretty-print-columns 64] [painter mark])   ; the column of the page
      (call-with-session
       (λ ()
         (for/list ([stx (forms text)])
           (define src (substring text (sub1 (syntax-position stx)) (+ (sub1 (syntax-position stx)) (syntax-span stx))))
           (define line (line-content src))                       ; before it runs: as it is typed
           (define o (string-trim (run-line stx) #:left? #f))
           (when (regexp-match? #rx"✗" o)
             (error 'example "~s:\n~a" (syntax->datum stx) o))
           (append (list (painted 'prompt "❯ ")) line
                   (if (string=? o "") '() (cons "\n" (answer-content o)))))))))
  (paragraph example-style (append* (add-between entries (list "\n")))))
