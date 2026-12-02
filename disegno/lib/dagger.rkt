#lang bottega
; Dagger: the plan as data, the short names and the plan's properties.

(require bottega/lib/text bottega/lib/paths bottega/lib/net bottega/lib/plan "values.rkt" "engine.rkt")

; Two times, two conditionals: if (in the prelude) decides on known values when the plan is built;
; branch (the common plan's) on observations, which exist only during execution. A (Remote Bool)
; is not a Bool: it is a step of the plan that asks the world.
; The plan is the common one (bottega/lib/plan.rkt): disegno brings descriptions, Obj, and two
; lines of the table of primitives: (effect e) and (observation o). Its handler (disegno/run.rkt)
; answers them; then, branch and or-else are not disegno's.
; ponytail: the argument of Export is documentation; there are only directory exports.

(claim Remote (→ Type (Type 1)))
(define (Remote A) (Cmd A))

(claim Export (→ Type (Type 1)))
(define (Export _) (Cmd ⊤))

; The descriptions the plan hands to the world: what an effect does, what an observation asks.
(claim Effect Type)
(define Effect (Obj Kind.export))

(claim Observation Type)
(define Observation (Obj Kind.bool))

(claim observe (→ Observation (Remote Bool)))
(define (observe o) (ask (observation o)))

(claim export (→ Effect (Export Directory)))
(define (export e) (ask (effect e)))

; --- the effects and the observations, as steps of the plan ---

(claim overlay (→ String Directory (Export Directory)))     ; adds to what is at the destination
(define (overlay path d) (export (overlay! path d)))

(claim replace (→ String Directory (Export Directory)))     ; replaces it
(define (replace path d) (export (replace! path d)))

(claim publish (→ Container Image (Export Directory)))
(define (publish c address) (export (publish! c address)))

(claim apply (→ Container (List Arg) (Export Directory)))   ; a command as an effect, outside the cache
(define (apply c args) (export (apply! c args)))

(claim start (→ Service (Export Directory)))          ; a service alive until the end of the session
(define (start s) (export (start! s)))

(claim passes? (→ Container (Remote Bool)))      ; the exit code of a try-exec is 0
(define (passes? c) (observe (passes! c)))

(claim probe (→ Container (List Arg) (Remote Bool)))   ; a command on the world, outside the cache
(define (probe c args) (observe (probe! c args)))

; The schema's root: an empty container.
(claim container Container)
(define container Query.container)

; The boundary with the host: the user reads the host only through (Host "path") in main's signature.

(claim Host (→ String Type))
(define (Host _) Directory)
(builtin host Host)

; A secret from the host: (Host-secret "AWS_ACCESS_KEY_ID") in main's signature, read from an
; environment variable. The value never comes back to the language and does not appear in the plan:
; it is handed to containers with with-secret-variable or with-mounted-secret.
(claim Host-secret (→ String Type))
(define (Host-secret _) Secret)
(builtin host-secret Host-secret)

; A plan parameter: (Host-env "TAG" "") in main's signature, read from the environment when the plan
; is built, with a default value. It is an input, not an observation: the plan is a function of its
; parameters, and the theorems hold for every value.
(claim Host-env (→ String String Type))
(define (Host-env _ _) String)
(builtin host-env Host-env)

; A parameter chosen among a data's constructors: (Host-choice "ENVIRONMENT" Env dev). The value
; is the constructor named like the variable; a name that is not there stops building the plan.
; So the program knows no unknown values, and does not have to invent one.
(claim Host-choice (Π ((name String) (A Type)) (→ A Type)))
(define (Host-choice _ A _) A)
(builtin host-choice Host-choice)

; --- short names: the engine's file system, immutable values; writing is building a new directory ---

(claim Dir Type)
(define Dir Directory)

(claim empty Dir)
(define empty Query.directory)

(claim with-file (→ Dir Abs String Dir))        ; rw-r--r--, 0644
(define (with-file d path contents) (Directory.with-new-file d path contents 420))

(claim with-executable (→ Dir Abs String Dir))  ; rwxr-xr-x, 0755: a script
(define (with-executable d path contents) (Directory.with-new-file d path contents 493))

(claim without (→ Dir Abs Dir))
(define (without d path) (Directory.without-file d path))

(claim sub (→ Dir Abs Dir))
(define (sub d path) (Directory.directory d path))

(claim put (→ Dir Abs Dir Dir))
(define (put d path source) (Directory.with-directory d path source))

(claim exists? (→ Dir Abs (Remote Bool)))
(define (exists? d path) (observe (Directory.exists d path)))

; --- container: with-exec declares a command, it does not run it ---
; Schema fields are written without a prefix: (from c "alpine") is Container.from because c is
; a Container, (container) is the root field Query.container. Only the curated names here.

(claim with-dir (→ Container Abs Dir Container))
(define (with-dir c path source) (Container.with-directory c path source))

(claim with-env (→ Container String String Container))
(define (with-env c name value) (Container.with-env-variable c name value))

(claim dir-of (→ Container Abs Dir))
(define (dir-of c path) (Container.directory c path))

; A configuration value, plain or secret: a service's host sometimes lives in a secret. In the
; container it becomes an environment variable in both cases.
(data Setting
  (public String)
  (private Secret))

; A Dockerfile build: secrets arrive by name (RUN --mount=type=secret,id=ssh-key).
; A secret's value is not part of BuildKit's cache key: a RUN copying it into a file stays
; cached even if the secret changes. With secrets the runner also passes DISEGNO_RUN, different
; on every run: an ARG DISEGNO_RUN before that RUN makes it run again.
(claim build-dockerfile (→ Dir String (List Build-arg) (List Secret) Container))   ; source, Dockerfile, arguments, secrets
(define (build-dockerfile src dockerfile args secrets) (Directory.docker-build src dockerfile args secrets))

(claim with-setting (→ Container String Setting Container))
(define (with-setting c name n)
  (match n
    ((public s)  (with-env c name s))
    ((private s) (Container.with-secret-variable c name s))))

; --- properties of the plan: computed on the data ---

(claim image-of (→ Any (List Image)))
(define (image-of n)
  (match n
    ((any (Container.from _ address)) (list address))
    (_                                (list))))

(claim images (→ (Obj k) (List Image)))
(define (images p) (concat-map image-of (nodes p)))

(claim both (→ (Maybe (List Any)) (Maybe (List Any)) (Maybe (List Any))))
(define (both x y)
  (match* (x y)
    (((just a) (just b)) (just (++ a b)))
    ((_ _)               nothing)))

; The descriptions a plan hands to the world, in every branch, with all their sub-plans; nothing
; if a bind hides what follows (it is known only while running). (Described P p): P holds for
; them, and there is no bind: a property of what a plan asks, proved by computing.
(claim descriptions (∀ ((A Type)) (→ (Cmd A) (Maybe (List Any)))))
(define (descriptions n)
  (match n
    ((ask (effect e))      (just (nodes e)))
    ((ask (observation o)) (just (nodes o)))
    ((branch c a b)        (both (descriptions c) (both (descriptions a) (descriptions b))))
    ((then a b)            (both (descriptions a) (descriptions b)))
    ((or-else a b)         (both (descriptions a) (descriptions b)))
    ((attempt a)           (descriptions a))
    ((read-as _ a)         (descriptions a))
    ((bind _ _)            nothing)
    (_                     (just nil))))

(claim Described (∀ ((A Type)) (→ (→ (List Any) Type) (Cmd A) Type)))
(define (Described P p)
  (match (descriptions p)
    ((just ns) (P ns))
    (nothing   ⊥)))

; An image with a tag is a moving point, one with a digest a fixed point: pinned means fixed.
(claim pinned? (→ Image Bool))
(define (pinned? i) (contains? (Image.raw i) "@sha256:"))

; Order properties, on the common plan. A plan, followed for each outcome of the branches, is a
; history: true observations (seen) and realized effects (did), in the order they happen; then
; concatenates, branch chooses. Directories are not entered, so the properties hold for an
; abstract input too: (Π ((src Dir)) (Before … (release src))). An observation in the history says
; that test answered yes at that moment: it is that test's truth, not the world's, and it does not
; become an axiom. A bind reads an answer to go on: what follows it is not known before running,
; so it is an unknown event, which no order property allows (B2: such plans are proved by hand).

(data Event
  (seen Observation)
  (did Effect)
  (unknown))

(claim after (→ (List (List Event)) (List (List Event)) (List (List Event))))
(define (after hs ks) (concat-map (λ (h) (map (++ h) ks)) hs))

; The observation a branch decides on, if its condition is one. On any (Cmd A): a type former is
; not a constructor, so a match on a (Cmd Bool) could not tell whether (attempt _) is possible.
(claim observed (∀ ((A Type)) (→ (Cmd A) (Maybe Observation))))
(define (observed c)
  (match c
    ((ask (observation o)) (just o))
    (_                     nothing)))

; A branch: on an observation, yes (seen) then a, or b; on another plan, its histories then a or b.
(claim chosen (→ (Maybe Observation) (List (List Event)) (List (List Event)) (List (List Event)) (List (List Event))))
(define (chosen o hc ha hb)
  (match o
    ((just x) (++ (map (:: (seen x)) ha) hb))
    (nothing  (after hc (++ ha hb)))))

(claim histories (∀ ((A Type)) (→ (Cmd A) (List (List Event)))))
(define (histories n)
  (match n
    ((branch c a b)    (chosen (observed c) (histories c) (histories a) (histories b)))
    ((then a b)        (after (histories a) (histories b)))
    ((or-else a b)     (++ (histories a) (histories b)))   ; a, or b after a failure of a: the worst case, b alone
    ((ask (effect e))  (list (list (did e))))
    ((attempt a)       (histories a))
    ((read-as _ a)     (histories a))
    ((bind _ _)        (list (list unknown)))
    (_                 (list (list)))))

; (earlier w? e? g h): in h, every effect satisfying e? comes after an event satisfying w?.
(claim allowed? (→ (→ Effect Bool) Bool Event Bool))
(define (allowed? e? g n)
  (match n
    ((seen _) true)
    ((did x) (if (e? x) g true))
    (unknown  false)))

(claim earlier (→ (→ Event Bool) (→ Effect Bool) Bool (List Event) Bool))
(define (earlier w? e? g n)
  (match n
    (nil       true)
    ((:: x xs) (and (allowed? e? g x) (earlier w? e? (or g (w? x)) xs)))))

(claim seen? (→ (→ Observation Bool) Event Bool))
(define (seen? t? n)
  (match n
    ((seen c) (t? c))
    (_        false)))

(claim done? (→ (→ Effect Bool) Event Bool))
(define (done? s? n)
  (match n
    ((did x) (s? x))
    (_        false)))

; (Before t? e? p): every effect satisfying e? happens after a true observation satisfying t?.
(claim Before (∀ ((A Type)) (→ (→ Observation Bool) (→ Effect Bool) (Cmd A) Type)))
(define (Before t? e? p) (So (all (earlier (seen? t?) e? false) (histories p))))

; (Precedes s? e? p): every effect satisfying e? happens after an effect satisfying s?.
(claim Precedes (∀ ((A Type)) (→ (→ Effect Bool) (→ Effect Bool) (Cmd A) Type)))
(define (Precedes s? e? p) (So (all (earlier (done? s?) e? false) (histories p))))

(claim test? (→ Observation Bool))        ; a test, in the container or on the world
(define (test? n)
  (match n
    ((passes! _)  true)
    ((probe! _ _) true)
    (_            false)))

(claim publish? (→ Effect Bool))
(define (publish? n)
  (match n
    ((publish! _ _) true)
    (_              false)))

(claim apply? (→ Effect Bool))
(define (apply? n)
  (match n
    ((apply! _ _) true)
    (_            false)))

; Mounts along a container's chain: where directories, files and caches are placed.
; Two different containers do not compete for the file system, so only the chain is looked at
; (chain), which does not go down into the arguments: the property holds for every source.

(claim mount-of (→ Any (List Abs)))
(define (mount-of n)
  (match n
    ((any (Container.with-directory _ path _))         (list path))
    ((any (Container.with-file _ path _))              (list path))
    ((any (Container.with-mounted-directory _ path _)) (list path))
    ((any (Container.with-mounted-file _ path _))      (list path))
    ((any (Container.with-mounted-cache _ path _))     (list path))
    (_                                                 (list))))

(claim mounts (→ (Obj k) (List Abs)))
(define (mounts p) (concat-map mount-of (chain p)))

(claim Disjoint-mounts (→ (Obj k) Type))
(define (Disjoint-mounts p) (Pairwise ⋔ (mounts p)))

; Ports exposed along a container's chain: no port allocated twice.

(claim port-of (→ Any (List Port)))
(define (port-of n)
  (match n
    ((any (Container.with-exposed-port _ p)) (list p))
    (_                                       (list))))

(claim ports (→ (Obj k) (List Port)))
(define (ports p) (concat-map port-of (chain p)))

(claim Distinct-ports (→ (Obj k) Type))
(define (Distinct-ports p) (Pairwise port≠ (ports p)))
