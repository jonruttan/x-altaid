# The machine: memory, panel, keys and the serial line
# @weight 1

No ROM image is kept here. Each machine's ROM is a short program written
out in hex at 0000, where the processor starts with ROM mapped; the clock
is 2 MHz and the serial line 9600 baud, so a bit is 208 states.

## memory

### a store under ROM goes to RAM, and is read once ROM_LOW unmaps the ROM

`MVI A,5A; STA 0010; MVI A,1; OUT 41; HLT`. The byte at 0010 reads as the
ROM's until the OUT, and as the 5A stored after it.

```x
(do (def m (spec-machine "3e5a3210003e01d34176"))
  (machine-run! m 27)
  (def before (list (machine-read m 16) (machine-mapping m)))
  (machine-run! m 44)
  (list before (machine-read m 16) (machine-mapping m)))
```
---
    ((0 (0 0 #t #f)) 90 (0 0 #f #f))

### B16 selects another bank of RAM, and the first keeps what it held

`LXI SP,FF00`, then 11 stored at C000 in bank 0, `OUT 42` with 1, 22
stored at C000 in bank 1, and `OUT 42` with 0 again.

```x
(do (def m (spec-machine "3100ff3e113200c03e01d3423e223200c076"))
  (machine-run! m 67)
  (def bank1 (list (machine-read m 49152) (first (machine-mapping m))))
  (def m2 (spec-machine "3100ff3e113200c03e01d3423e223200c0afd34276"))
  (machine-run! m2 100)
  (list bank1 (machine-read m2 49152) (first (machine-mapping m2))))
```
---
    ((34 1) 17 0)

### ROM_HI maps the ROM half's first 16K at 8000 as well

```x
(do (def m (spec-machine "3e01d34076"))
  (def before (machine-read m 32768))
  (machine-run! m 17)
  (list before (machine-read m 32768) (machine-read m 32770) (machine-mapping m)))
```
---
    (0 62 211 (0 0 #t #t))

## the panel

### a reading is taken when all seven rows have been written

The rows are written in order with 1 to 7, serial out held high: the
address lamps read rows 1 0 3 2, the data lamps rows 5 4, and the status
lamps row 6.

```x
(do (def m (spec-machine "3e81d3c03e92d3c03ea3d3c03eb4d3c03ec5d3c03ed6d3c076"))
  (machine-run! m 102)
  (def six (machine-panel m))
  (def m2 (spec-machine "3e81d3c03e92d3c03ea3d3c03eb4d3c03ec5d3c03ed6d3c03ee7d3c076"))
  (machine-run! m2 119)
  (list (List ref 3 six) (machine-panel m2)))
```
---
    (0 (8515 101 7 1))

## keys

### a key held reads low in its row, and high again once it is let go

`MVI A,C0; OUT C0; IN 40; HLT` selects row 4 and reads it. D2 is row 4's
bit 2, so with it held the port reads BB: the lines B0 and the keys 1011.

```x
(do (def held (spec-machine "3ec0d3c0db4076"))
  (machine-press! held 2 1000)
  (machine-run! held 34)
  (def free (spec-machine "3ec0d3c0db4076"))
  (machine-press! free 2 10)
  (machine-run! free 34)
  (list (machine-reg held (lit a)) (machine-key-down? held 2) (machine-reg free (lit a)) (machine-key-down? free 2)))
```
---
    (187 #t 191 #f)

### a key that is not on the panel is refused

```x
(guard (e (Err text e)) (machine-press! (spec-machine "76") 11 100))
```
---
    "a key is 0 to 10"

## serial out

### a frame the program times a bit at a time is a byte

The program drives the line low for a start bit, then the bits of 41 low
first, then high for the stop bit, 201 states each: 7 short of a bit, as a
real ROM's loops are a little off.

```x
(do (def m (spec-machine "3100ff3e00d3c0cd4a003e80d3c0cd4a003e00d3c0cd4a003e00d3c0cd4a003e00d3c0cd4a003e00d3c0cd4a003e00d3c0cd4a003e80d3c0cd4a003e00d3c0cd4a003e80d3c0cd4a0076060a05c24c00c9"))
  (machine-run! m 1500)
  (def early (machine-take! m))
  (machine-run! m 2400)
  (list early (machine-take! m) (machine-take! m)))
```
---
    (() (65) ())

### a frame whose stop bit is low is no byte

The same program with its stop bit low.

```x
(do (def m (spec-machine "3100ff3e00d3c0cd4a003e80d3c0cd4a003e00d3c0cd4a003e00d3c0cd4a003e00d3c0cd4a003e00d3c0cd4a003e00d3c0cd4a003e80d3c0cd4a003e00d3c0cd4a003e00d3c0cd4a0076060a05c24c00c9"))
  (machine-run! m 2400)
  (list (machine-take! m)))
```
---
    (())

## serial in

### a byte waits until interrupts are enabled, then its start bit asks for RST 7

`LXI SP,FF00; EI; HLT`, and at 0038 a loop that reads the line ten times, a
bit apart, into 9000 on: the start bit, the bits of 41 low first, and the
stop bit.

```x
(do (def m (spec-machine "3100fffb760000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000002100900e0adb40e6807723060b05c245000dc23d0076"))
  (machine-send! m (list 65))
  (machine-run! m 10)
  (def waiting (machine-sending m))
  (machine-run! m 3000)
  (list waiting (machine-sending m)
    (List map (fn (_ i) (machine-read m (+ 36864 i))) (list 0 1 2 3 4 5 6 7 8 9))))
```
---
    (1 0 (0 128 0 0 0 0 0 128 0 128))

### a second byte follows once the first's stop bit is over

The same program receives 41; with interrupts left disabled in its loop
the next byte stays waiting.

```x
(do (def m (spec-machine "3100fffb760000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000002100900e0adb40e6807723060b05c245000dc23d0076"))
  (machine-send! m (list 65 66))
  (machine-run! m 3000)
  (machine-sending m))
```
---
    1

## reset

### a reset restarts the clock and the latches, and RAM keeps what it held

```x
(do (def m (spec-machine "3e5a3200903e01d34176"))
  (machine-run! m 100)
  (def before (list (machine-read m 36864) (machine-mapping m)))
  (machine-reset! m)
  (list before (machine-tick m) (machine-reg m (lit pc)) (machine-read m 36864) (machine-mapping m)))
```
---
    ((90 (0 0 #f #f)) 0 0 90 (0 0 #t #f))

## a trace line

### it is the clock, the next opcode and the registers, as the C emulator writes them

`LXI SP,FF80; LXI B,1234; MVI A,80; ORA A; HLT`.

```x
(do (def m (spec-machine "3180ff0134123e80b776"))
  (def first-line (machine-trace-line m))
  (machine-step! m) (machine-step! m) (machine-step! m) (machine-step! m)
  (list first-line (machine-trace-line m)))
```
---
    ("0 PC=0000 OP=31 A=00 F=02 BC=0000 DE=0000 HL=0000 SP=0000" "31 PC=0009 OP=76 A=80 F=82 BC=1234 DE=0000 HL=0000 SP=FF80")

## the compiled machine

### it is adopted, and sends the byte the pure one sends

```x
(do (def jit (machine-jit!))
  (def m (spec-machine "3100ff3e00d3c0cd4a003e80d3c0cd4a003e00d3c0cd4a003e00d3c0cd4a003e00d3c0cd4a003e00d3c0cd4a003e00d3c0cd4a003e80d3c0cd4a003e00d3c0cd4a003e80d3c0cd4a0076060a05c24c00c9"))
  (machine-run! m 2400)
  (list jit (machine-take! m)))
```
---
    (#t (65))
