#lang racket/base
;; racket bottegaos/project.rkt: la macchina (machine.rkt, controllata: tipi e prove) come JSON in
;; machine.json, accanto. Il file è versionato: module.nix lo legge senza lanciare niente, e
;; tests/bottegaos.rkt prova che è aggiornato. Le prove non si proiettano (i campi names e ports sono
;; proposizioni): hanno già deciso che il termine esiste.

(require json racket/runtime-path prospettiva/render)
(provide machine-data projected)

(define-runtime-path model "machine.rkt")
(define-runtime-path projected "machine.json")

(define (machine-data)
  (string->jsexpr (value-json model 'the-machine)))

(module+ main
  (with-output-to-file projected #:exists 'truncate
    (λ () (write-json (machine-data)) (newline))))
