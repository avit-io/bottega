#lang bottega
; Una consegna descritta nel mondo di consegna.rkt: solo bersagli e bisogni, scritti apposta al
; contrario. Il piano lo ricava il realizzatore; al prompt di banco: ,plan (deliver shop)
(require bottega/lib/text bottega/lib/plan banco/lib/proc banco/lib/cmd "consegna.rkt")

(claim go Command)      (define go (command "go"))
(claim docker Command)  (define docker (command "docker"))
(claim kubectl Command) (define kubectl (command "kubectl"))

(claim shop Delivery)
(define shop
  (delivery (list (target "deploy" (kubectl "apply" "-f" "k8s/") (list "test" "image"))
                  (target "image"  (docker "push" "registry.example.com/shop-api:1") (list))
                  (target "test"   (go "test" "./...") (list)))
            auto))

; il piano che nessuno ha scritto ha la proprietà che volevamo
(claim tested-first (Precedes (program? "go" "test") (program? "kubectl" "apply") (deliver shop)))
(define tested-first auto)
(claim pushed-first (Precedes (program? "docker" "push") (program? "kubectl" "apply") (deliver shop)))
(define pushed-first auto)
