; # x-altaid -- the Altaid 8800 on x-lang
;
; ## lib/altaid/run.x -- the entry
;
; @description `x -l altaid -- [OPTIONS] ROM`.
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; The module altaid/run.  x.sh boots the dialect bundle.xon declares, arms the
; bundle's lib/ with import-path!, imports this module and then calls its
; main, which reads the options and runs the machine.
(module altaid/run)
(import altaid/base)

(set! %lang-name "altaid")

; The operands: what follows the "--" after the launcher's own options.
; x-os's launcher passes the engine's own flags ahead of them, with no
; "--" between; they are left out.
(def %engine-flag?
  (fn (_ a) (List any? (fn (_ f) (str=? a f)) (list "--batch" "--quiet" "--no-color"))))
(def %operands
  (fn (self l) (if (if (null? l) #f (%engine-flag? (first l))) (self (rest l)) l)))

(def main
  (fn (_)
    (Sys exit (altaid-main (%operands (rest (Sys args (lit program))))))))

(provide altaid/run main)
