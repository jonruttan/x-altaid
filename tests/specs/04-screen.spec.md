# The terminal in the window
# @weight 1

## what the machine sends

### text is read as a VT100 reads it and drawn where it falls

CR LF starts a row; ESC [ 3 ; 5 H puts the cursor on the third row, fifth
column. The first draw draws every row; a second, with nothing new,
draws none. The A's cell has ink in it, the cell after the prompt none.
A cell is 8 pixels by 16.

```x
(do (import gfx/canvas)
  (def s (screen-make 1))
  (def c (Canvas make (screen-width 1) (screen-height 1)))
  (screen-feed! s (list 65 62 13 10 27 91 51 59 53 72 76))
  (list (screen-draw! s c 0 0) (screen-draw! s c 0 0)
        (Canvas pixel c 1 15)
        (< 20 (List length (List filter (fn (_ i) (not (equal? (Canvas pixel c (% i 8) (/ i 8)) (list 10 12 10 255)))) (List range 0 128))))
        (List length (List filter (fn (_ i) (not (equal? (Canvas pixel c (+ 16 (% i 8)) (/ i 8)) (list 10 12 10 255)))) (List range 0 128)))))
```
---
    (#t #f (10 12 10 255) #t 0)

### the cursor is a block in the ink, and moving it redraws only its rows

```x
(do (import gfx/canvas)
  (def s (screen-make 1))
  (def c (Canvas make (screen-width 1) (screen-height 1)))
  (screen-draw! s c 0 0)
  (def before (Canvas pixel c 1 1))
  (screen-feed! s (list 32))
  (list before (screen-draw! s c 0 0) (Canvas pixel c 1 1) (Canvas pixel c 9 1)))
```
---
    ((120 230 140 255) #t (10 12 10 255) (120 230 140 255))

### the screen is 80 columns of 24 rows, a cell 8 by 16, doubled at size 2

```x
(list screen-cols screen-rows (screen-width 1) (screen-height 1) (screen-width 2) (screen-height 2))
```
---
    (80 24 640 384 1280 768)

## the keyboard

### a key sends what a terminal sends for it

a; Shift a; Shift 1; Caps Lock a; Ctrl c; Return; Backspace; Escape; up;
Shift quote; and a key with Command, which is the host's.

```x
(do (def s (screen-make 1))
  (List map (fn (_ k) (screen-key s (first k) (rest k)))
    (list (pair 97 0) (pair 97 1) (pair 49 1) (pair 97 8192) (pair 99 64) (pair 13 0)
          (pair 8 0) (pair 27 0) (pair 1073741906 0) (pair 39 2) (pair 113 1024))))
```
---
    ((97) (65) (33) (65) (3) (13) (8) (27) (27 91 65) (34) ())

### the cursor keys are ESC O A to D once the program asks for them so

```x
(do (def s (screen-make 1))
  (screen-feed! s (list 27 91 63 49 104))
  (list (screen-key s 1073741906 0) (screen-key s 1073741904 0)))
```
---
    ((27 79 65) (27 79 68))
