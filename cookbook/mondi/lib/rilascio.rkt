#lang bottega
; Il mondo «rilascio», una prova (MONDI.md §7): un mondo solo per le ricette 03, 08 e 10 di disegno.
; Si dice che cosa deve trovarsi dove, che cosa deve rispondere sì, e di che cosa ognuno ha bisogno.
; L'ordine viene dai bisogni (ordine.rkt); then e branch non si scrivono.
(require bottega/lib/plan disegno/lib/dagger disegno/lib/files disegno/lib/aws "ordine.rkt")

; ciò che vede chi descrive (M6): bersagli e bisogni, le directory come dati, e di che cosa parlare
; in un teorema. publish, apply, probe, branch e then no
(export Target target Delivery delivery realize
        Want image-at dir-at applied synced  Check passing probing including s3-including  Does made gate
        Dir Host Host-secret Export empty with-file put-file file put only file-of Disjoint-writes
        Aws aws cloud Bucket
        Before Precedes test? publish? apply? aws-command?)

(data Want                                 ; che cosa deve trovarsi dove
  (image-at Container Image)               ; questa immagine, a questo indirizzo
  (dir-at String Dir)                      ; questa directory, a questo percorso dell'host
  (applied Container (List Arg))           ; un comando sul mondo, fuori dalla cache: un atto, non uno stato (MONDI.md §9)
  (synced Aws Dir Bucket Abs))             ; questa directory, in questo bucket

(data Check                                ; che cosa deve rispondere sì
  (passing Container)                      ; un try-exec che esce con 0
  (probing Container (List Arg))           ; un comando sul mondo, quando lo si raggiunge
  (including File String)                  ; il testo c'è nel file
  (s3-including Aws Bucket Abs String))    ; il testo c'è nell'oggetto

; Un cancello è ciò che resta di branch nel tipo delle descrizioni: se risponde no, al posto di
; tutto ciò che segue nell'ordine si fa ciò che dice (un resoconto, o niente).
; ponytail: ferma anche i bersagli che non ne avevano bisogno; un ordine parziale quando serve.
(data Does
  (made Want)
  (gate Check (List Want)))

(record Target
  (name String)
  (does Does)
  (needs (List String)))

(record Delivery
  (targets (List Target))
  (placed (Placed Target.name Target.needs targets)))

; --- il realizzatore ---
(claim make (→ Want (Cmd ⊤)))
(define (make w)
  (match w
    ((image-at c a)   (publish c a))
    ((dir-at p d)     (overlay p d))
    ((applied c args) (apply c args))
    ((synced a d b p) (s3-sync a d b p))))

(claim make-all (→ (List Want) (Cmd ⊤)))
(define (make-all ws)
  (match ws
    (nil         skip)
    ((:: w more) (then (make w) (make-all more)))))

(claim answers? (→ Check (Cmd Bool)))
(define (answers? c)
  (match c
    ((passing k)            (passes? k))
    ((probing k args)       (probe k args))
    ((including f s)        (includes? f s))
    ((s3-including a b p s) (s3-includes? a b p s))))

(claim after-it (→ Does (Cmd ⊤) (Cmd ⊤)))
(define (after-it d rest)
  (match d
    ((made w)    (then (make w) rest))
    ((gate c no) (branch (answers? c) rest (make-all no)))))

(claim steps (→ (List Target) (Cmd ⊤)))
(define (steps ts)
  (match ts
    (nil         skip)
    ((:: t more) (after-it (Target.does t) (steps more)))))

(claim realize (→ Delivery (Cmd ⊤)))
(define (realize d) (steps (in-order Target.name Target.needs (Delivery.targets d))))
