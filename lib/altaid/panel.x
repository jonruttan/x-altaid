; # x-altaid -- the Altaid 8800 on x-lang
;
; ## altaid/panel.x -- the front panel as a picture
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; The panel's 28 lamps and 11 keys drawn on a canvas, 600 by 230: sixteen
; address lamps in a row, A15 at the left; under them the four status
; lamps and the eight data lamps, D7 under A7; and under those the keys,
; RUN MODE NEXT and D7 to D0.  The status lamps are ALO AHI DATA RUN, the
; reading's bits 3 to 0, as the ROM's own table lists them.
;
; Everything is drawn once and kept: the panel with its lamps out and its
; keys up, a lit lamp, and each key's cap held down.  A frame is the panel
; copied, a lamp blended on for each bit set and a held cap copied over
; each key that is down, so a frame costs a few dozen copies.  The
; lettering is gfx/font's strokes.
(module altaid/panel)

(import gfx/canvas)
(import gfx/shape)
(import gfx/font)
(import x/type/vector)
(import x/core/doors int& int* int+ int- int/ int< int<< int= int>> char->int str-byte-len str-byte-ref)

(def panel-width 600)
(def panel-height 230)

(def %back (list 26 28 34))
(def %ink (list 196 198 206))
(def %dim (list 120 122 132))
(def %lit (list 255 58 40))
(def %dark (list 72 24 22))
(def %cap (list 58 60 70))
(def %held (list 168 170 184))

; Column C of sixteen, 0 the leftmost, with a gap after every four.
(def %col-x (fn (_ c) (int+ 34 (int+ (int* c 34) (int* (int/ c 4) 8)))))
(def %addr-y 62)
(def %data-y 124)
(def %key-y 176)
(def %lamp 16)
(def %cap-w 28)
(def %cap-h 26)

; --- Lettering ------------------------------------------------------------------------------

; S's strokes with its first capital's top left at X Y, a grid unit SCALE
; 256ths of a pixel.
(def %lines
  (fn (_ s x y scale)
    (def n (str-byte-len s))
    ((fn (self i acc)
       (if (int< i n)
         (self (int+ i 1)
           ((fn (fold strokes acc)
              (if (null? strokes) acc
                (fold (rest strokes)
                  (pair (pair #f
                          (List map
                            (fn (_ p)
                              (pair (int+ (int* x 256) (int* (int+ (int* i (Font advance)) (first p)) scale))
                                    (int+ (int* y 256) (int* (int- (Font cap) (rest p)) scale))))
                            (first strokes)))
                        acc))))
            (Font glyph (char->int (str-byte-ref s i))) acc))
         acc))
     0 ())))

; S drawn with its middle at CX, a grid unit SCALE 256ths of a pixel.
(def %label!
  (fn (_ c s cx y scale colour)
    (def wide (int/ (int* (int- (int* (str-byte-len s) (Font advance)) 2) scale) 256))
    (Shape strokes! c (%lines s (int- cx (int/ wide 2)) y scale) 320 colour)))

; --- Lamps ---------------------------------------------------------------------------------------

; A disc of COLOUR on a clear canvas a lamp's size.
(def %disc
  (fn (_ colour)
    (def r (int* (int/ %lamp 2) 256))
    ; A circle as 16 points: the cosines of a turn in 16ths, times 256.
    (def cos (list 256 237 181 98 0 -98 -181 -237 -256 -237 -181 -98 0 98 181 237))
    (def sin (List append (List drop 12 cos) (List take 12 cos)))
    (Shape fill! (Canvas make %lamp %lamp)
      (list (List map (fn (_ c s) (pair (int+ r (int/ (int* r c) 256)) (int+ r (int/ (int* r s) 256)))) cos sin))
      colour)))

; --- The panel: #(FRAME BASE ON CAPS) ---------------------------------------------------------
;
; CAPS is the eleven keys' caps as they are when held.

(def %key-names (list "D0" "D1" "D2" "D3" "D4" "D5" "D6" "D7" "RUN" "MODE" "NEXT"))
; A key's column: D7 to D0 under A7 to A0, RUN MODE NEXT under A15 A14 A13.
(def %key-col (fn (_ k) (if (int< k 8) (int- 15 k) (int- k 8))))
(def %key-x (fn (_ k) (int- (int+ (%col-x (%key-col k)) (int/ %lamp 2)) (int/ %cap-w 2))))

; Key K's cap on C at X Y, held or not.
(def %cap!
  (fn (_ c k x y down)
    (Canvas fill! c x y %cap-w %cap-h (if down %held %cap))
    (%label! c (List ref k %key-names) (int+ x (int/ %cap-w 2)) (int+ y 9)
      (if (int< k 8) 320 256) (if down %back %ink))))

(def panel-make
  (fn (_)
    ; The lettering is a few hundred strokes: the compiled loops draw them
    ; in a tenth of the time, where there are any.
    (Shape jit!)
    (Canvas jit!)
    (def base (Canvas fill! (Canvas make panel-width panel-height) 0 0 panel-width panel-height %back))
    (def off (%disc %dark))
    (def mid (fn (_ c) (int+ (%col-x c) (int/ %lamp 2))))
    (%label! base "ALTAID 8800" 110 14 640 %ink)
    ((fn (self c)
       (when (int< c 16)
         (do (Canvas blend! base (%col-x c) %addr-y off 0 0 %lamp %lamp)
             (%label! base (Str8 append "A" (Str8 str (int- 15 c))) (mid c) (int- %addr-y 16) 384 %dim)
             (self (int+ c 1)))))
     0)
    ((fn (self c names)
       (when (int< c 4)
         (do (Canvas blend! base (%col-x c) %data-y off 0 0 %lamp %lamp)
             (%label! base (first names) (mid c) (int- %data-y 16) 320 %dim)
             (self (int+ c 1) (rest names)))))
     0 (list "ALO" "AHI" "DATA" "RUN"))
    ((fn (self c)
       (when (int< c 16)
         (do (Canvas blend! base (%col-x c) %data-y off 0 0 %lamp %lamp)
             (%label! base (Str8 append "D" (Str8 str (int- 15 c))) (mid c) (int- %data-y 16) 384 %dim)
             (self (int+ c 1)))))
     8)
    ((fn (self k) (when (int< k 11) (do (%cap! base k (%key-x k) %key-y #f) (self (int+ k 1))))) 0)
    (Vector of (Canvas make panel-width panel-height) base (%disc %lit)
      (Vector build 11 (fn (_ k) (%cap! (Canvas make %cap-w %cap-h) k 0 0 #t))))))

; The frame for a reading and the keys held, KEYS a bit a key: the canvas,
; whose third element is the buffer a window shows.
(def panel-draw!
  (fn (_ p addr data stat keys)
    (def frame (Vector ref 0 p))
    (def on (Vector ref 2 p))
    (Canvas copy! frame 0 0 (Vector ref 1 p) 0 0 panel-width panel-height)
    (def lamps!
      (fn (self bits n c y)
        (when (int< 0 n)
          (do (unless (int= (int& (int>> bits (int- n 1)) 1) 0)
                (Canvas blend! frame (%col-x c) y on 0 0 %lamp %lamp))
              (self bits (int- n 1) (int+ c 1) y)))))
    (lamps! addr 16 0 %addr-y)
    (lamps! stat 4 0 %data-y)
    (lamps! data 8 8 %data-y)
    ((fn (self k)
       (when (int< k 11)
         (do (unless (int= (int& (int>> keys k) 1) 0)
               (Canvas copy! frame (%key-x k) %key-y (Vector ref k (Vector ref 3 p)) 0 0 %cap-w %cap-h))
             (self (int+ k 1)))))
     0)
    frame))

; The key whose cap is at X Y of the picture, or nil.
(def panel-key-at
  (fn (_ x y)
    (if (if (int< y %key-y) #t (not (int< y (int+ %key-y %cap-h)))) ()
      ((fn (self k)
         (match ((int< 10 k) ())
                ((if (int< x (%key-x k)) #f (int< x (int+ (%key-x k) %cap-w))) k)
                (#t (self (int+ k 1)))))
       0))))

(provide altaid/panel panel-make panel-draw! panel-key-at panel-width panel-height)
