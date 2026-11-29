; # x-altaid -- the Altaid 8800 on x-lang
;
; ## altaid/window.x -- the front panel in a window
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; The panel (altaid/panel) shown in a window, SDL's or a browser tab's:
; Sdl and Web answer the same messages, so the one loop serves both.  The
; lamps are drawn again whenever a reading or a key changes.  A key is
; pressed by clicking its cap or from the keyboard: 1 to 8 are D0 to D7,
; r RUN, m MODE and n NEXT.  The serial line stays where it was started
; from (altaid/console).
(module altaid/window)

(import x/sys/sdl)
(import x/sys/web)
(import x/type/vector)
(import altaid/machine machine-panel machine-press! machine-key-down? machine-tick machine-hz)
(import altaid/panel panel-make panel-draw! panel-key-at panel-width panel-height)

; The ports a page is tried on in turn, then any the system gives.
(def %ports (list 8800 8801 8802 8803 8804 8805 8806 8807 0))

; The window to use: a browser tab when asked for or when there is no
; SDL3, and SDL's otherwise.
(def window-front (fn (_ web) (if (if web #t (not (Sdl available?))) Web Sdl)))

; A window: #(FRONT WIN PANEL SEEN DRAWN): SEEN is what was last drawn, the
; reading and the keys held, so that a frame is drawn only when either
; changes; DRAWN is the machine's clock then, so that frames are no closer
; than a thirtieth of a second of its time.
(def window-open
  (fn (_ front host)
    (when (eq? front Web) (Web listen! host %ports))
    (Vector of front (front open "Altaid 8800" panel-width panel-height 2) (panel-make) () ())))

(def window-close (fn (_ w) ((Vector ref 0 w) close (Vector ref 1 w))))

(def %keys-held
  (fn (_ m)
    ((fn (self k bits) (if (< k 11) (self (+ k 1) (if (machine-key-down? m k) (+ bits (<< 1 k)) bits)) bits)) 0 0)))

; The key a keyboard key's code presses, or nil.
(def %key-of
  (fn (_ code)
    (match ((if (< code 49) #f (< code 57)) (- code 49))
           ((= code 114) 8) ((= code 109) 9) ((= code 110) 10)
           (#t ()))))

; The window's events taken and the panel drawn if it has changed: #f once
; the window is closed, #t otherwise.  A key is held for HOLD states.
(def window-turn!
  (fn (_ w m hold)
    (def front (Vector ref 0 w))
    (def win (Vector ref 1 w))
    (def open
      ((fn (self)
         ((fn (_ ev)
            (match
              ((null? ev) #t)
              ((eq? (first ev) (lit quit)) #f)
              ((eq? (first ev) (lit close)) #f)
              ((eq? (first ev) (lit key-down))
                (do ((fn (_ k) (unless (null? k) (machine-press! m k hold))) (%key-of (first (rest ev))))
                    (self)))
              ((eq? (first ev) (lit mouse-down))
                (do ((fn (_ k) (unless (null? k) (machine-press! m k hold)))
                     (panel-key-at (List ref 2 ev) (List ref 3 ev)))
                    (self)))
              (#t (self))))
          (if (eq? front Sdl) (Sdl poll win) (front poll))))))
    (def t (machine-tick m))
    (when (if (null? (Vector ref 4 w)) #t (not (< (- t (Vector ref 4 w)) (/ (machine-hz m) 30))))
      (do (def reading (machine-panel m))
          (def seen (list (first reading) (List ref 1 reading) (List ref 2 reading) (%keys-held m)))
          (unless (equal? seen (Vector ref 3 w))
            (do (Vector set! 3 seen w)
                (Vector set! 4 t w)
                (front show! win
                  (List ref 2 (panel-draw! (Vector ref 2 w) (first seen) (List ref 1 seen) (List ref 2 seen) (List ref 3 seen))))))))
    open))

(provide altaid/window window-front window-open window-close window-turn!)
