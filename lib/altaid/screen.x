; # x-altaid -- the Altaid 8800 on x-lang
;
; ## altaid/screen.x -- a terminal on the serial line, drawn in the window
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; What the machine sends is read as a VT100 reads it, by x-lib-vt, into 24
; rows of 80 columns, and drawn under the panel in gfx's stroke font (the
; panel's labels'), drawn once at the start into a cell 8 pixels by 16 for
; each printable character, then stamped a row at a time, only the rows
; that changed and the rows the cursor left and came to.  At a size of 2
; every measure doubles and the glyphs are drawn at twice the size, so
; text is sharp on a high-density screen.
;
; A key pressed in the window is the bytes a terminal sends for it: the
; character, shifted when Shift or Caps Lock is down, a control character
; with Ctrl, and the cursor keys as ESC [ A to D, or ESC O A to D when the
; program has asked for them so.  Keys with Command or the Windows key send
; nothing; they are the host's.
(module altaid/screen)

(import gfx/canvas)
(import gfx/shape)
(import gfx/font)
(import vt/vt vt-make vt-feed! vt-row vt-cursor vt-cursor-shown? vt-cursor-keys?)
(import x/type/vector)
(import x/codec/bytes)
(import x/core/doors char->int int& int* int+ int- int< int= int->char ptr->int ptr-set! str->ptr str-byte-len str-byte-ref str-make)

(def screen-cols 80)
(def screen-rows 24)

; The width and height of the screen in pixels, at SIZE 1 or 2.
(def screen-width (fn (_ size) (int* size (int* screen-cols 8))))
(def screen-height (fn (_ size) (int* size (int* screen-rows 16))))

(def %back (list 10 12 10))
(def %ink (list 120 230 140))

; --- the glyphs -------------------------------------------------------------

; A font for Canvas text!: every printable character but the space, drawn
; in gfx's stroke font at 1.5 pixels a grid unit times SIZE, its lines 1.25
; pixels wide, each in a cell 8 x 16 times SIZE: the glyph, 4 units, a
; pixel in from the left; its baseline 12 down, so a capital's 6 units
; reach 3 from the top and a descender 15.
(def %font
  (fn (_ size)
    (def cw (int* 8 size))
    (def ch (int* 16 size))
    (def unit (int* 384 size))
    (def all (Canvas make (int* cw 94) ch))
    (def index (first (Bytes zeros 256)))
    ((fn (self c)
       (when (int< c 127)
         (do (def x0 (int* 256 (int+ (int* (int- c 33) cw) size)))
             (def y0 (int* 256 (int* 12 size)))
             (Shape strokes! all
               (List map
                 (fn (_ stroke)
                   (pair #f (List map (fn (_ p) (pair (int+ x0 (int* (first p) unit)) (int- y0 (int* (rest p) unit)))) stroke)))
                 (Font glyph c))
               (int* 320 size) (list 255 255 255))
             (ptr-set! (str->ptr index) c (int- c 32) 1)
             (self (int+ c 1)))))
     33)
    (list all index cw)))

; --- the screen -------------------------------------------------------------

; A screen: #(VT BUFFER FONT SIZE SEEN CURSOR), SEEN the text each row was
; last drawn with and CURSOR where the cursor was then, or nil if hidden.
(def screen-make
  (fn (_ size)
    (Vector of (vt-make screen-rows screen-cols) (str-make 1024) (%font size) size
      (Vector build screen-rows (fn (_ r) ())) ())))

; The machine's bytes, a list of integers, read into the screen.
(def screen-feed!
  (fn (_ s bytes)
    (def buf (Vector ref 1 s))
    (def p (str->ptr buf))
    ((fn (self bytes n)
       (match
         ((if (null? bytes) #t (int= n 1024))
           (do (unless (int= n 0) (vt-feed! (Vector ref 0 s) (ptr->int p) n))
               (unless (null? bytes) (self bytes 0))))
         (#t (do (ptr-set! p n (first bytes) 1) (self (rest bytes) (int+ n 1))))))
     bytes 0)
    s))

; Row R drawn at X Y of the canvas C, with the cursor on it at column COL,
; or nil.
(def %row!
  (fn (_ s c x y r col)
    (def size (Vector ref 3 s))
    (def cw (int* 8 size))
    (def ch (int* 16 size))
    (def top (int+ y (int* r ch)))
    (def text (vt-row (Vector ref 0 s) r))
    (Canvas fill! c x top (screen-width size) ch %back)
    (unless (null? col) (Canvas fill! c (int+ x (int* col cw)) top cw ch %ink))
    (Canvas text! c x top text %ink (Vector ref 2 s))
    (unless (null? col)
      ((fn (_ n)
         (when (int< col n)
           (Canvas text! c (int+ x (int* col cw)) top (Str8 sub col 1 text) %back (Vector ref 2 s))))
       (str-byte-len text)))))

; The rows that changed since the last draw drawn at X Y of the canvas C:
; #t if any was.
(def screen-draw!
  (fn (_ s c x y)
    (def h (Vector ref 0 s))
    (def seen (Vector ref 4 s))
    (def was (Vector ref 5 s))
    (def now (if (vt-cursor-shown? h) (vt-cursor h) ()))
    (Vector set! 5 now s)
    ((fn (self r any)
       (if (int< r screen-rows)
         ((fn (_ text at-now at-was)
            (if (if (equal? text (Vector ref r seen)) (equal? at-now at-was) #f)
              (self (int+ r 1) any)
              (do (%row! s c x y r at-now)
                  (Vector set! r text seen)
                  (self (int+ r 1) #t))))
          (vt-row h r)
          (if (null? now) () (if (int= (first now) r) (rest now) ()))
          (if (null? was) () (if (int= (first was) r) (rest was) ())))
         any))
     0 #f)))

; Every row drawn again at the next draw.
(def screen-touch! (fn (_ s) (Vector set! 4 (Vector build screen-rows (fn (_ r) ())) s) s))

; --- the keyboard -----------------------------------------------------------

(def %shift-of
  (fn (_ code)
    (match
      ((if (int< code 97) #f (int< code 123)) (int- code 32))
      (#t ((fn (_ i) (if (null? i) code (char->int (str-byte-ref %pairs (+ i 1)))))
           (Str8 index-of (Str8 str (int->char code)) %pairs))))))

; Each unshifted character followed by its shifted one.
(def %pairs "1!2@3#4$5%6^7&8*9(0)-_=+[{]}\\|;:'\",<.>/?`~")

(def %arrows (list (pair 1073741906 65) (pair 1073741905 66) (pair 1073741903 67) (pair 1073741904 68)))

; The bytes a key sends, from SDL's keycode CODE and modifier bits MODS, or
; nil.  H is consulted for how the cursor keys are wanted.
(def %key
  (fn (_ h code mods)
    (def shift (not (int= (int& mods 3) 0)))
    (def ctrl (not (int= (int& mods 192) 0)))
    (def caps (not (int= (int& mods 8192) 0)))
    (def letter (if (int< code 97) #f (int< code 123)))
    (match
      ((not (int= (int& mods 3072) 0)) ())
      ((not (null? (Assoc get code %arrows)))
        (list 27 (if (vt-cursor-keys? h) 79 91) (Assoc get code %arrows)))
      (ctrl
        (match (letter (list (int- code 96)))
               ((int= code 91) (list 27)) ((int= code 92) (list 28)) ((int= code 93) (list 29))
               ((int= code 32) (list 0)) ((int= code 50) (list 0))
               (#t ())))
      ((if (int< code 32) #t (int= code 127))
        (match ((int= code 13) (list 13)) ((int= code 8) (list 8)) ((int= code 9) (list 9))
               ((int= code 27) (list 27)) ((int= code 127) (list 127)) (#t ())))
      ((int< code 127)
        (list (if (if shift (not (if caps letter #f)) (if caps letter #f)) (%shift-of code) code)))
      (#t ()))))

(def screen-key (fn (_ s code mods) (%key (Vector ref 0 s) code mods)))

(provide altaid/screen screen-make screen-feed! screen-draw! screen-touch! screen-key
  screen-width screen-height screen-cols screen-rows)
