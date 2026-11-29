# The panel as a picture
# @weight 1

## keys

### a point on a key's cap is that key, and a point between caps is none

RUN MODE NEXT are the three caps at the left, and D7 to D0 run left to
right under the data lamps.

```x
(list (panel-key-at 40 180) (panel-key-at 76 190) (panel-key-at 110 200)
      (panel-key-at 322 180) (panel-key-at 584 180)
      (panel-key-at 60 180) (panel-key-at 40 170) (panel-key-at 40 202))
```
---
    (8 9 10 7 0 () () ())

## lamps

### a lamp is lit where its bit is set, and dark where it is not

The address 8001 lights A15 and A0 alone: the pixel at the middle of each
is the lit colour, and A14's the dark one.

```x
(do (import gfx/canvas)
  (def p (panel-make))
  (def c (panel-draw! p 32769 0 0 0))
  (list (Canvas pixel c 42 70) (Canvas pixel c 76 70) (Canvas pixel c 576 70)))
```
---
    ((255 58 40 255) (72 24 22 255) (255 58 40 255))

### a held key's cap is drawn lighter

```x
(do (import gfx/canvas)
  (def p (panel-make))
  (list (Canvas pixel (panel-draw! p 0 0 0 0) 30 178) (Canvas pixel (panel-draw! p 0 0 0 256) 30 178)))
```
---
    ((58 60 70 255) (168 170 184 255))
