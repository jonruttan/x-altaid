; # x-altaid -- the Altaid 8800 on x-lang
;
; ## tests/harness.x -- what the spec harness adds to the dialect
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; The bundle kit's generator writes tests/lib/harness.gen.x: the dialect
; bundle.xon declares, the bundle's lib/ on the import path, then this file.
;
; No ROM image is kept here, so each spec's machine runs a program written
; out in hex: spec-machine puts it at the start of an otherwise empty ROM.
(import altaid/base)
(import x/codec/bytes)
(import x/core/doors int+ ptr-ref ptr-set! str->ptr)

; A machine at 2 MHz and 9600 baud whose ROM starts with the bytes of the
; hex string CODE.
(def spec-machine
  (fn (_ code)
    (def rom (first (Bytes zeros 65536)))
    (def r (Bytes of-hex code))
    (let go ((i 0))
      (when (< i (List ref 2 r))
        (do (ptr-set! (str->ptr rom) i (ptr-ref (str->ptr (first r)) i 1) 1) (go (+ i 1)))))
    (machine-make rom 2000000 9600)))
