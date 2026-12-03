#lang bottega
; Un servizio, quattro ambienti: un modello solo, e ogni ambiente ne è una proiezione.
;
; Il servizio dice com'è fatto una volta (la porta, le repliche); l'ambiente aggiunge dove gira.
; I teoremi sono le invarianti della proiezione: che cosa resta uguale passando da un ambiente
; all'altro, e che cosa una piattaforma non ammette. Si provano compilando, per ogni ambiente.
;
;   racket cookbook/prospettiva/service.rkt plan staging         il YAML di staging
;   racket cookbook/prospettiva/service.rkt run out         out/<ambiente>/values.yaml
;   nix build .#example                                     lo stesso, come derivazione

(require bottega/lib/text bottega/lib/net bottega/lib/aws)

(data Env (dev) (test) (staging) (prod))

; Dove gira: un cluster che rispetta containerPort, o uno vecchio, dove la
; porta 80 è fissa nel bilanciatore.
(data Platform (current) (fixed))

(record Cluster
  (name String)
  (platform Platform))

(record Replicas
  (min Nat)
  (max Nat)
  (ok (So (≤? min max))))

(record Var
  (name String)
  (value String))

; Come si vede che è vivo: una richiesta HTTP, o soltanto la porta aperta.
(data Probe : Type
  (http : (Π ((path String) (port Port)) Probe))
  (tcp  : (Π ((port Port)) Probe)))

(record Values
  (stage Env)
  (region Region)
  (containerPort Port)
  (cluster Cluster)
  (replicas Replicas)
  (probe Probe)
  (hostname (Maybe String))                       ; nothing: niente ingress, la chiave non c'è
  (env (List Var)))

; --- il modello ---

(claim cluster-of (→ Env Cluster))
(define (cluster-of e)
  (match e
    (dev  (cluster "main" current))
    (test (cluster "main" current))
    (staging (cluster "old" fixed))
    (prod (cluster "old" fixed))))

(claim port-of (→ Platform Port))                  ; dove si può, una porta alta
(define (port-of p)
  (match p
    (current 8080)
    (fixed 80)))

(claim replicas-of (→ Env Replicas))
(define (replicas-of e)
  (match e
    (prod (replicas 3 10 auto))
    (_    (replicas 1 3 auto))))

(claim probe-of (→ Platform Probe))              ; il vecchio non ha /healthz
(define (probe-of p)
  (match p
    (current (http "/healthz" (port-of current)))
    (fixed   (tcp (port-of fixed)))))

(claim hostname-of (→ Env (Maybe String)))        ; dev si raggiunge solo da dentro
(define (hostname-of e)
  (match e
    (dev   nothing)
    (other (just (string-append (Env.name other) "-service.example.com")))))

(claim main (Π ((e Env)) Values))
(define (main e)
  (let ((p (Cluster.platform (cluster-of e))))
    (values e "eu-west-1" (port-of p) (cluster-of e) (replicas-of e) (probe-of p) (hostname-of e)
            (list (var "ENVIRONMENT" (Env.name e)) (var "AWS_REGION" "eu-west-1")))))

; --- le invarianti della proiezione ---

; Su un cluster vecchio la porta è 80, in ogni ambiente.
(claim fixed-80 (Π ((e Env))
                   (So (or (same? (Platform.name (Cluster.platform (Values.cluster (main e)))) "current")
                           (nat=? (Port.n (Values.containerPort (main e))) 80)))))
(define (fixed-80 e)
  (match e (dev auto) (test auto) (staging auto) (prod auto)))

; staging è una prova di prod salvo la taglia: stesso cluster, quindi stessa porta.
(claim staging≈prod (≡ (Values.containerPort (main staging)) (Values.containerPort (main prod))))
(define staging≈prod auto)
