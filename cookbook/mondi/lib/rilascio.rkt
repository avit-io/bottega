#lang bottega
; Il mondo «rilascio», una prova (MONDI.md §7): la metà di disegno che oggi si scrive come pipeline.
; Si dice che cosa deve trovarsi dove, e che cosa deve passare prima; branch e then non si scrivono.
(require bottega/lib/plan disegno/lib/dagger)

; ciò che vede chi descrive (M6): che cosa si vuole e dove, le directory come dati, e di che cosa
; parlare in un teorema. publish, overlay, branch e then no
(export Release release Want image-at dir-at realize
        Dir Host Export empty with-file Before test? publish?)

; che cosa deve trovarsi dove
(data Want
  (image-at Container Image)       ; questa immagine, a questo indirizzo
  (dir-at String Dir))             ; questa directory, a questo percorso dell'host

(record Release
  (passing (List Container))       ; ciò che deve passare, prima di ogni consegna
  (wants (List Want))              ; ciò che si vuole, se passa
  (otherwise (List Want)))         ; ciò che resta, se non passa

; --- il realizzatore ---
(claim make (→ Want (Cmd ⊤)))
(define (make w)
  (match w
    ((image-at c a) (publish c a))
    ((dir-at p d)   (overlay p d))))

(claim make-all (→ (List Want) (Cmd ⊤)))
(define (make-all ws)
  (match ws
    (nil         skip)
    ((:: w more) (then (make w) (make-all more)))))

(claim gated (→ (List Container) (Cmd ⊤) (Cmd ⊤) (Cmd ⊤)))
(define (gated cs yes no)
  (match cs
    (nil         yes)
    ((:: c more) (branch (passes? c) (gated more yes no) no))))

(claim realize (→ Release (Cmd ⊤)))
(define (realize r)
  (gated (Release.passing r) (make-all (Release.wants r)) (make-all (Release.otherwise r))))
