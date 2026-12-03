#lang racket/base
;; The forms of the documentation's examples. An example is a banco session: its lines are checked
;; and computed by bottega while the site is built, and what is shown under a line is what banco
;; printed. A line that does not check, or that fails, fails the build: the documentation cannot
;; drift from the code. The world is never touched: the plans run dry (PRINCIPLES.md B7), so a
;; request with no dry answer is a failure; a plan is shown with ,plan.
;;   @example{(record Pod (name String) (restarts Nat))
;;            (pod #:restarts 1 #:name "a")}

(require racket/port racket/string racket/list racket/pretty scribble/base scribble/core scribble/html-properties
         bottega/apply banco/main)
(provide example)

(define example-style (style "bottega-example" (list (alt-tag "pre"))))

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

(define (run-line stx)
  (with-output-to-string
    (λ ()
      (define d (syntax-e stx))
      (if (and (pair? d) (list? (syntax->datum (car d))) (pair? (cdr d)))
          (show-line (cadr (syntax->datum (car d))) (cadr d))
          (eval-line stx)))))

(define (example . strs)
  (define text (string-append* strs))
  (define out
    (parameterize ([dry? #t] [pretty-print-columns 64])   ; the column of the page
      (call-with-session
       (λ ()
         (for/list ([stx (forms text)])
           (define o (run-line stx))
           (when (regexp-match? #rx"✗" o)
             (error 'example "~s:\n~a" (syntax->datum stx) o))
           (cons (string-append "❯ " (string-replace (substring text (sub1 (syntax-position stx)) (+ (sub1 (syntax-position stx)) (syntax-span stx))) "\n" "\n  "))   ; under the indicator
                 (string-trim o #:left? #f)))))))
  (paragraph example-style
             (string-join (for/list ([l out]) (if (string=? (cdr l) "") (car l) (string-append (car l) "\n" (cdr l))))
                          "\n")))
