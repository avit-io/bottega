#lang racket/base
;; The Dagger session: GraphQL over HTTP on localhost, opened by `dagger api with-session`.

(require racket/port racket/string racket/file racket/system net/http-client net/base64 json)
(provide session? open-session! query (struct-out exn:engine))

;; An engine error, with the extensions it sends (an EXEC_ERROR has cmd, exitCode, stdout, stderr).
(struct exn:engine exn:fail (extensions))

(define (session?) (and (getenv "DAGGER_SESSION_PORT") (getenv "DAGGER_SESSION_TOKEN") #t))

;; Opens a session if there is none, as Dagger's SDKs do: `dagger session` prints its port and
;; token, and lives while its stdin is open, that is until this process ends. → #t if there is one.
;; The engine is the one `nix develop` chose (DAGGER_ENGINE); BOTTEGA_ENGINE, set by banco's wrapper,
;; is the script that starts bottega's own when it is not set.
(define (open-session!)
  (or (session?)
      (let ([dagger (find-executable-path "dagger")])
        (and dagger
             (with-handlers ([exn:fail? (λ (e) (eprintf "dagger session: ~a\n" (exn-message e)) #f)])
               (define engine (getenv "BOTTEGA_ENGINE"))
               (when (and engine (not (getenv "DAGGER_ENGINE")))
                 (define name (string-trim (with-output-to-string (λ () (system* engine)))))
                 (unless (string=? name "") (putenv "DAGGER_ENGINE" (string-append "container://" name))))
               (define log (make-temporary-file "dagger-session-~a.log"))   ; its progress, kept off the terminal
               (eprintf "opening a Dagger session (log: ~a)…\n" log)
               (define-values (sp out in err)
                 (call-with-output-file log #:exists 'truncate
                   (λ (l) (subprocess #f #f l dagger "session" "--label" "dagger.io/sdk.name:bottega"))))
               (define j (read-json out))
               (cond
                 [(hash? j)
                  (putenv "DAGGER_SESSION_PORT" (number->string (hash-ref j 'port)))
                  (putenv "DAGGER_SESSION_TOKEN" (hash-ref j 'session_token))
                  #t]
                 [else (subprocess-kill sp #t) #f]))))))

;; A GraphQL document → the value of its leaf; engine errors are raised.
(define (query text)
  (unless (session?) (error 'disegno "no Dagger session: run under `dagger api with-session`"))
  (define token (bytes->string/utf-8 (base64-encode (string->bytes/utf-8 (string-append (getenv "DAGGER_SESSION_TOKEN") ":")) #"")))
  (define-values (status headers body)
    (http-sendrecv "127.0.0.1" "/query"
                   #:port (string->number (getenv "DAGGER_SESSION_PORT"))
                   #:method "POST"
                   #:headers (list (string-append "Authorization: Basic " token) "Content-Type: application/json")
                   #:data (jsexpr->string (hasheq 'query text))))
  (define r (read-json body))
  (define errors (hash-ref r 'errors '()))
  (unless (null? errors)
    (define e (car errors))
    (raise (exn:engine (string-append "engine: " (hash-ref e 'message "error")) (current-continuation-marks)
                       (hash-ref e 'extensions (hasheq)))))
  (let leaf ([v (hash-ref r 'data)])               ; { container { from { stdout } } } → the stdout
    (if (and (hash? v) (= (hash-count v) 1)) (leaf (car (hash-values v))) v)))
