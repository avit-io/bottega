#lang bottega
; A page as a request of the common plan (bottega/lib/plan.rkt): (page p) serves an affresco
; program and answers with its result. Opaque here, so that the table of primitives does not
; depend on Program, which depends on the plan: affresco/lib/html makes one with page-of.

(extern Page : (→ Type Type) Page)
