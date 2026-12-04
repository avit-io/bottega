#lang bottega
; Versions: "1.24", "2.5.1", or "" for any version. A literal expected as a Version is checked
; while typing ("1.x" is not a Version). The order is numeric, part by part: "1.9" ≤ "1.24", and a
; version is below its extensions, "1.24" ≤ "1.24.0". Pre-releases (-beta.2) are not versions.

(require "text.rkt")
(export all-defined)

(extern raw-version≤? : (→ String String Bool) %version<=?)

(record Version
  (raw String)
  (ok (So (re? "([0-9]+([.][0-9]+)*)?" raw))))

(claim version≤? (→ Version Version Bool))
(define (version≤? a b) (raw-version≤? (Version.raw a) (Version.raw b)))
