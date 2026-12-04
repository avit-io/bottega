#lang bottega
; A page as a request of the common plan (bottega/lib/plan.rkt): (page p) serves an affresco
; program and answers with its result. Opaque, affresco/lib/html makes one with page-of: it was so
; that the table did not depend on Program, which depends on the plan. With the table open, the line
; could take a Program itself; not done yet.

(require bottega/lib/plan)
(export all-defined)

(extern Page : (→ Type Type) Page)

; affresco's line of the table of primitives (bottega/lib/plan.rkt); affresco/run.rkt answers it.
(extend Req
  (page : (→ (Page A) (Req A))))               ; serve a program, answer with its result
(builtin plan-page page)
