#lang racket/base
;; racket bottegaos/project.rkt: la macchina (machine.rkt, controllata: tipi e prove) come JSON in
;; machine.json, accanto. Il file è versionato: module.nix lo legge senza lanciare niente, e
;; tests/bottegaos.rkt prova che è aggiornato. Le prove non si proiettano: hanno già deciso
;; che il termine esiste.

(require json racket/runtime-path prospettiva/render)
(provide machine-data projected)

(define-runtime-path model "machine.rkt")
(define-runtime-path projected "machine.json")

(define (machine-data)
  (hasheq 'services (hash-ref (string->jsexpr (value-json model 'the-machine)) 'services)))

(module+ main
  (with-output-to-file projected #:exists 'truncate
    (λ () (write-json (machine-data)) (newline))))
