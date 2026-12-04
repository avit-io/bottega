#lang bottega
; L'HTML di affresco, e il programma: l'architettura di Elm.
;
; Una vista è una sequenza di nodi, come il testo di una pagina: ogni nodo ha i suoi figli e i
; suoi fratelli. Così ogni funzione sulla vista è ricorsiva in modo strutturale, senza passare
; per una lista di alberi. Si scrive con le funzioni dei tag: (div attributi (list figlio …)).

(require bottega/lib/text bottega/lib/plan affresco/lib/page)
(export all-defined)

; Un attributo: un valore, o un evento che diventa un messaggio. Il messaggio di un input si
; calcola dal testo del campo.
(data Attr : (→ Type Type)
  (attr : (→ String String (Attr M)))             ; nome, valore
  (on-click : (→ M (Attr M)))
  (on-input : (→ (→ String M) (Attr M))))

(data Html : (→ Type Type)
  (end : (Html M))
  (text-then : (→ String (Html M) (Html M)))                        ; un testo, poi i fratelli
  (node : (→ String (List (Attr M)) (Html M) (Html M) (Html M))))   ; tag, attributi, figli, fratelli

; Un'iscrizione: un messaggio che arriva da sé, senza un evento della pagina.
; ponytail: solo il tempo; altre fonti (un socket, un file) quando un programma le chiede.
(data Sub : (→ Type Type)
  (every : (→ Nat M (Sub M))))                    ; ogni tanti millisecondi, il messaggio

; Il programma: lo stato iniziale, come un messaggio lo cambia, come si vede, a che cosa è
; iscritto in ogni stato, e quando ha finito. update restituisce un piano (bottega/lib/plan):
; il runtime lo esegue con l'apply comune, e la risposta è il nuovo stato. Un update puro si
; scrive come sempre e si porta nel piano con pure. result dice, in ogni stato, se il programma
; ha finito e con quale valore: chi l'ha aperto con open riceve quel valore.
(record (Program Model Msg Result) : (Type 1)
  (init Model)
  (update (→ Msg Model (Cmd Model)))
  (view (→ Model (Html Msg)))
  (subs (→ Model (List (Sub Msg))))
  (result (→ Model (Maybe Result))))

(claim pure (→ (→ A S S) (→ A S (Cmd S))))   ; un update che non chiede niente al mondo
(define (pure f) (λ (msg m) (ret (f msg m))))

(claim never (→ S (Maybe R)))              ; un programma che non finisce: si serve e basta
(define (never _) nothing)

; Aprire un programma è un passo del piano: lo serve su localhost, e risponde con il suo result.
; Una scelta fatta in una pagina diventa un dato: (bind (open pick) (λ (x) …)).
(extern page-of : (→ (Program S A R) (Page R)) page-of)
(claim open (→ (Program S A R) (Cmd R)))
(define (open p) (ask (page (page-of p))))

(builtin html-end end)
(builtin html-text text-then)
(builtin html-node node)
(builtin attr attr)
(builtin on-click on-click)
(builtin on-input on-input)
(builtin every every)
(builtin program program)
(builtin program-type Program)

; --- scrivere una vista ---

(claim html++ (→ (Html M) (Html M) (Html M)))      ; una sequenza, poi un'altra
(define (html++ h rest)
  (match h
    (end rest)
    ((text-then s next) (text-then s (html++ next rest)))
    ((node t as cs next) (node t as cs (html++ next rest)))))

(claim all-of (→ (List (Html M)) (Html M)))
(define (all-of hs)
  (match hs
    (nil end)
    ((:: h more) (html++ h (all-of more)))))

(claim text (→ String (Html M)))
(define (text s) (text-then s end))

(claim tag (→ String (List (Attr M)) (List (Html M)) (Html M)))
(define (tag t as cs) (node t as (all-of cs) end))

(claim div (→ (List (Attr M)) (List (Html M)) (Html M)))
(define (div as cs) (tag "div" as cs))
(claim span (→ (List (Attr M)) (List (Html M)) (Html M)))
(define (span as cs) (tag "span" as cs))
(claim h1 (→ (List (Attr M)) (List (Html M)) (Html M)))
(define (h1 as cs) (tag "h1" as cs))
(claim button (→ (List (Attr M)) (List (Html M)) (Html M)))
(define (button as cs) (tag "button" as cs))
(claim input (→ (List (Attr M)) (Html M)))
(define (input as) (tag "input" as (list)))

(claim class (→ String (Attr M)))
(define (class c) (attr "class" c))
(claim value (→ String (Attr M)))
(define (value v) (attr "value" v))

(claim silent (→ A (List (Sub M))))                ; nessuna iscrizione, in ogni stato
(define (silent _) (list))

; --- leggere una vista: per le prove ---

; I messaggi dei click, in ordine di pagina.
(claim click-messages (→ (List (Attr M)) (List M)))
(define (click-messages as)
  (match as
    (nil (list))
    ((:: (on-click m) more) (:: m (click-messages more)))
    ((:: _ more) (click-messages more))))

(claim clicks (→ (Html M) (List M)))
(define (clicks h)
  (match h
    (end (list))
    ((text-then _ next) (clicks next))
    ((node _ as cs next) (++ (click-messages as) (++ (clicks cs) (clicks next))))))

; I messaggi dei campi, se si scrive s in ciascuno.
(claim input-messages (→ (List (Attr M)) String (List M)))
(define (input-messages as s)
  (match as
    (nil (list))
    ((:: (on-input f) more) (:: (f s) (input-messages more s)))
    ((:: _ more) (input-messages more s))))

(claim typed (→ (Html M) String (List M)))
(define (typed h s)
  (match h
    (end (list))
    ((text-then _ next) (typed next s))
    ((node _ as cs next) (++ (input-messages as s) (++ (typed cs s) (typed next s))))))

; --- le prove della libreria ---

(claim tag-is-one-node (≡ (the (Html ⊤) (div (list) (list (text "a") (text "b"))))
                          (node "div" (list) (text-then "a" (text-then "b" end)) end)))
(define tag-is-one-node refl)

(claim clicks-in-order (≡ (clicks (div (list (on-click 1)) (list (button (list (class "x") (on-click 2)) (list)) (text "t"))))
                          (list 1 2)))
(define clicks-in-order refl)

; --- Ocra: la forma dice il ruolo ---

; Ciò che si applica è tondo, ciò che si valuta è squadrato: un nodo ha la classe btn se e solo
; se ha un click. Un bottone senza btn, o un btn che non fa niente, e la prova non si chiude.
(claim applies? (→ (List (Attr M)) Bool))         ; ha un click
(define (applies? as)
  (match as
    (nil false)
    ((:: (on-click _) more) true)
    ((:: _ more) (applies? more))))

(claim rounded? (→ (List (Attr M)) Bool))         ; ha la classe btn
(define (rounded? as)
  (match as
    (nil false)
    ((:: (attr k v) more) (or (and (same? k "class") (re? "(.* )?btn( .*)?" v)) (rounded? more)))
    ((:: _ more) (rounded? more))))

(claim ocra-shapes (→ (Html M) Bool))
(define (ocra-shapes h)
  (match h
    (end true)
    ((text-then _ next) (ocra-shapes next))
    ((node _ as cs next) (and (if (applies? as) (rounded? as) (not (rounded? as)))
                              (and (ocra-shapes cs) (ocra-shapes next))))))

(claim ocra-round-applies (≡ (ocra-shapes (the (Html Nat) (div (list) (list (button (list (class "btn btn--quiet") (on-click 1)) (list))))))
                             true))
(define ocra-round-applies refl)
(claim ocra-square-is-silent (≡ (ocra-shapes (the (Html Nat) (span (list (class "btn")) (list)))) false))
(define ocra-square-is-silent refl)
