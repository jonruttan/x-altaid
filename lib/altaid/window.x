; # x-altaid -- the Altaid 8800 on x-lang
;
; ## altaid/window.x -- the front panel and a terminal in a window
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; The panel (altaid/panel) shown in a window, SDL's or a browser tab's,
; with a terminal on the serial line under it (altaid/screen): Sdl and Web
; answer the same messages, so the one loop serves both.  The frame is
; drawn again when a reading, a key or the terminal changes, no more often
; than 30 times a second of the machine's time.  The panel is centred over
; the terminal, which is wider.  On a high-density screen the frame has
; twice the pixels: the panel is drawn at its size and doubled, the
; terminal's text drawn at twice the size.
;
; Typing goes down the serial line, as at a terminal.  A key of the panel
; is pressed by clicking its cap, or with Ctrl-P then 1 to 8 for D0 to D7,
; r RUN, m MODE or n NEXT, N D7 and NEXT together; Ctrl-P then Ctrl-R resets, q quits, and Ctrl-P
; again sends Ctrl-P.
(module altaid/window)

(import gfx/canvas)
(import window/sdl)
(import window/web)
(import x/type/vector)
(import altaid/machine machine-panel machine-press! machine-key-down? machine-tick machine-hz machine-send! machine-reset!)
(import altaid/panel panel-make panel-draw! panel-key-at panel-width panel-height)
(import altaid/screen screen-make screen-feed! screen-draw! screen-key screen-width screen-height)

; The ports a page is tried on in turn, then any the system gives.
(def %ports (list 8800 8801 8802 8803 8804 8805 8806 8807 0))

; The window to use: a browser tab when asked for or when there is no
; SDL3, and SDL's otherwise.
(def window-front (fn (_ web) (if (if web #t (not (Sdl available?))) Web Sdl)))

; The terminal has a margin of %pad pixels on each side and below, clear
; of the window's rounded corners; the panel is centred over it.
(def %pad 8)
(def %width (+ (screen-width 1) (* 2 %pad)))
(def %height (+ panel-height (+ (screen-height 1) (* 2 %pad))))
(def %left (/ (- %width panel-width) 2))
; The terminal's background, for its margins.
(def %term-back (list 10 12 10))

; A window: #(FRONT WIN PANEL SEEN DRAWN SCREEN FRAME SIZE PREFIX):
; SEEN is the reading and the keys held when the panel was last drawn;
; DRAWN the machine's clock at the last frame; SIZE 1, or 2 on a
; high-density screen; PREFIX #t after Ctrl-P.
(def window-open
  (fn (_ front host)
    (when (eq? front Web) (Web listen! host %ports))
    (def opened (front open "Altaid 8800" %width %height 1))
    (def size (if (< 1 (front density opened)) 2 1))
    ; picture! answers the window to use from then on.
    (def win (if (= size 2) (front picture! opened (* 2 %width) (* 2 %height)) opened))
    (Vector of front win (panel-make) () () (screen-make size)
      (Canvas fill! (Canvas make (* size %width) (* size %height))
        0 (* size panel-height) (* size %width) (* size (- %height panel-height)) %term-back)
      size #f)))

(def window-close (fn (_ w) ((Vector ref 0 w) close (Vector ref 1 w))))

; What the machine sent, a list of bytes, read into the terminal.
(def window-feed! (fn (_ w bytes) (unless (null? bytes) (screen-feed! (Vector ref 5 w) bytes)) w))

(def %keys-held
  (fn (_ m)
    ((fn (self k bits) (if (< k 11) (self (+ k 1) (if (machine-key-down? m k) (+ bits (<< 1 k)) bits)) bits)) 0 0)))

; The panel key a keyboard key's code presses, or nil: 1 to 8 are D0 to
; D7, r RUN, m MODE and n NEXT.
(def %key-of
  (fn (_ code)
    (match ((if (< code 49) #f (< code 57)) (- code 49))
           ((= code 114) 8) ((= code 109) 9) ((= code 110) 10)
           (#t ()))))

(def %ctrl? (fn (_ mods) (not (= (& mods 192) 0))))

; A key-down after Ctrl-P: #f to quit, #t otherwise.
(def %command!
  (fn (_ m code mods hold)
    (match
      ((if (= code 113) (not (%ctrl? mods)) #f) #f)
      ((if (= code 114) (%ctrl? mods) #f) (do (machine-reset! m) #t))
      ((if (= code 112) (%ctrl? mods) #f) (do (machine-send! m (list 16)) #t))
      ((if (= code 110) (not (= (& mods 3) 0)) #f) (do (machine-press! m 7 hold) (machine-press! m 10 hold) #t))
      (#t (do ((fn (_ k) (unless (null? k) (machine-press! m k hold))) (%key-of code)) #t)))))

; A key-down: #f to quit, #t otherwise.
(def %key!
  (fn (_ w m code mods hold)
    (match
      ((Vector ref 8 w) (do (Vector set! 8 #f w) (%command! m code mods hold)))
      ((if (= code 112) (%ctrl? mods) #f) (do (Vector set! 8 #t w) #t))
      (#t ((fn (_ bytes) (do (unless (null? bytes) (machine-send! m bytes)) #t))
           (screen-key (Vector ref 5 w) code mods))))))

; The frame drawn and shown if the panel or the terminal has changed.
(def %draw!
  (fn (_ w m)
    (def size (Vector ref 7 w))
    (def frame (Vector ref 6 w))
    (def reading (machine-panel m))
    (def seen (list (first reading) (List ref 1 reading) (List ref 2 reading) (%keys-held m)))
    (def panel (not (equal? seen (Vector ref 3 w))))
    (when panel
      (do ((fn (_ first-draw pic)
             (do ; The margins either side of the panel, in its own colour.
                 (when first-draw
                   (Canvas fill! frame 0 0 (* size %width) (* size panel-height) (Canvas pixel pic 0 0)))
                 (if (= size 1)
                   (Canvas copy! frame %left 0 pic 0 0 panel-width panel-height)
                   (Canvas nine! frame (* size %left) 0 (* size panel-width) (* size panel-height) pic 0 0 0 0))))
           (null? (Vector ref 3 w))
           (panel-draw! (Vector ref 2 w) (first seen) (List ref 1 seen) (List ref 2 seen) (List ref 3 seen)))
          (Vector set! 3 seen w)))
    (when (if (screen-draw! (Vector ref 5 w) frame (* size %pad) (* size (+ panel-height %pad))) #t panel)
      ((Vector ref 0 w) show! (Vector ref 1 w) (List ref 2 frame)))))

; The window's events taken and the frame drawn if it has changed: #f once
; the window is closed or asked to quit, #t otherwise.  A key is held for
; HOLD states.
(def window-turn!
  (fn (_ w m hold)
    (def front (Vector ref 0 w))
    (def win (Vector ref 1 w))
    (def size (Vector ref 7 w))
    (def open
      ((fn (self)
         ((fn (_ ev)
            (match
              ((null? ev) #t)
              ((eq? (first ev) (lit quit)) #f)
              ((eq? (first ev) (lit close)) #f)
              ((eq? (first ev) (lit key-down))
                (if (%key! w m (List ref 1 ev) (List ref 2 ev) hold) (self) #f))
              ((eq? (first ev) (lit mouse-down))
                (do ((fn (_ k) (unless (null? k) (machine-press! m k hold)))
                     (panel-key-at (- (/ (List ref 2 ev) size) %left) (/ (List ref 3 ev) size)))
                    (self)))
              (#t (self))))
          (if (eq? front Sdl) (Sdl poll win) (front poll))))))
    (def t (machine-tick m))
    (when (if (null? (Vector ref 4 w)) #t (not (< (- t (Vector ref 4 w)) (/ (machine-hz m) 30))))
      (do (Vector set! 4 t w)
          (%draw! w m)))
    open))

(provide altaid/window window-front window-open window-close window-feed! window-turn!)
