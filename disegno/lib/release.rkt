#lang bottega
; A release, described (PRINCIPLES.md M1, M2, M6): targets, each with what it wants or what must
; answer yes, and what it needs. The order comes from the needs (bottega/lib/order); then and
; branch are written here, once, and who describes does not see them.
;
;   (release (list (target "image"  (made (image-at (serving bin) "registry.example.com/hello:1")) (list "vetted"))
;                  (target "vetted" (gate (passing (vetted src)) (list (dir-at "reports" report))) (list)))
;            auto)
;
; A Want and a Check are opaque to who describes: a library makes them from a request of its
; world, (wanted (publish c a)), and exports the function, image-at. So a new kind of leaf (S3, a
; parameter, a cluster) is a function in its own library, and this file does not know it.

(require bottega/lib/plan bottega/lib/order "dagger.rkt" "files.rkt")

; What who describes sees: targets and needs, containers and directories as data, and what a
; theorem talks about. Not publish, overlay, apply, probe, with-exec, branch, then.
(export Target target Release release realize deliver Does made gate
        Want image-at dir-at applied started  Check passing probing including
        Dir Container Image Secret Service Host Host-secret Export Any
        container Container.from empty with-file with-dir Container.with-workdir with-env
        Container.with-entrypoint Container.with-exposed-port
        Container.with-mounted-cache cache-volume dir-of file put-file put only file-of
        Before Precedes test? publish? apply? Described nodes image-of Image.raw images pinned?
        Disjoint-mounts Distinct-ports Disjoint-writes Writes-within)

(data Want : (Type 1)                      ; what must be where
  (wanted : (→ (Cmd ⊤) Want)))

(data Check : (Type 1)                     ; what must answer yes
  (checked : (→ (Cmd Bool) Check)))

(claim image-at (→ Container Image Want))            ; this image, at this address
(define (image-at c a) (wanted (publish c a)))

(claim dir-at (→ String Dir Want))                   ; this directory, at this path of the host
(define (dir-at p d) (wanted (overlay p d)))

(claim applied (→ Container (List Arg) Want))        ; a command on the world, outside the cache: an act, not a state
(define (applied c args) (wanted (apply c args)))

(claim started (→ Service Want))                     ; a service alive until the end of the session
(define (started s) (wanted (start s)))

(claim passing (→ Container Check))                  ; a try-exec that exits with 0
(define (passing c) (checked (passes? c)))

(claim probing (→ Container (List Arg) Check))       ; a command on the world, when it is reached
(define (probing c args) (checked (probe c args)))

(claim including (→ File String Check))              ; the text occurs in the file
(define (including f s) (checked (includes? f s)))

; A gate is what is left of branch in a description: if it answers no, what it says is done in
; place of all that follows in the order (a report, or nothing).
; ponytail: it stops the targets that did not need it too; a partial order when one is needed.
(data Does : (Type 1)
  (made : (→ Want Does))
  (gate : (→ Check (List Want) Does)))

(record Target : (Type 1)
  (name String)
  (does Does)
  (needs (List String)))

(record Release : (Type 1)
  (targets (List Target))
  (placed (Placed Target.name Target.needs targets)))

; --- the realizer ---

(claim make-all (→ (List Want) (Cmd ⊤)))
(define (make-all ws)
  (match ws
    (nil                  skip)
    ((:: (wanted p) more) (then p (make-all more)))))

(claim after-it (→ Does (Cmd ⊤) (Cmd ⊤)))
(define (after-it d rest)
  (match d
    ((made (wanted p))     (then p rest))
    ((gate (checked c) no) (branch c rest (make-all no)))))

(claim steps (→ (List Target) (Cmd ⊤)))
(define (steps ts)
  (match ts
    (nil         skip)
    ((:: t more) (after-it (Target.does t) (steps more)))))

(claim realize (→ Release (Export Dir)))
(define (realize r) (steps (in-order Target.name Target.needs (Release.targets r))))

(claim deliver (→ Want (Export Dir)))                ; one thing wanted, and nothing it needs
(define (deliver w) (make-all (list w)))
