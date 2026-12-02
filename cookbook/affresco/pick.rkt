#lang affresco
; Una scelta fatta in una pagina, come passo di un piano: open la serve, e il piano riceve ciò che
; si è scelto. Da banco: (bind (open pick) (λ (s) (command "echo" "scelto:" s))).
;
;   racket cookbook/affresco/pick.rkt plan       l'HTML della pagina

(require bottega/lib/text affresco/lib/html)

(data Msg : Type
  (choose : (→ String Msg)))

(claim update (→ Msg (Maybe String) (Maybe String)))
(define (update msg m)
  (match msg
    ((choose s) (just s))))

(claim option (→ String (Html Msg)))
(define (option s) (button (list (class "btn") (on-click (choose s))) (list (text s))))

(claim view (→ (Maybe String) (Html Msg)))
(define (view m) (div (list (class "card")) (list (h1 (list) (list (text "scegli"))) (option "dev") (option "prod"))))

(claim chosen (→ (Maybe String) (Maybe String)))   ; finito appena si è scelto
(define (chosen m) m)

(claim pick (Program (Maybe String) Msg String))
(define pick (program nothing (pure update) view silent chosen))

(claim main (Program (Maybe String) Msg String))
(define main pick)

; la pagina offre le due scelte, in ogni stato
(claim two-choices (Π ((m (Maybe String))) (≡ (clicks (view m)) (list (choose "dev") (choose "prod")))))
(define (two-choices m) refl)
