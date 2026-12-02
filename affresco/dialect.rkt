#lang racket/base
;; What #lang affresco adds to bottega: its library, affresco/lib (Html, Sub, Program), required by
;; every affresco module. The world comes back only as messages, through update.

(provide implicit)

(define implicit '(affresco/lib/html))   ; every program sees Html and Program
