# The command line
# @weight 1

## settings

### the defaults are the machine's own: 2 MHz, 9600 baud, keys held 300 ms

```x
(do (def s (altaid-settings (Opts parse altaid-options (list "rom.bin"))))
  (list (Assoc get (lit rom) s) (Assoc get (lit hz) s) (Assoc get (lit baud) s) (Assoc get (lit hold) s)
        (Assoc get (lit run-ms) s) (Assoc get (lit turbo) s) (Assoc get (lit window) s)))
```
---
    ("rom.bin" 2000000 9600 600000 0 #f #f)

### --web asks for a window, in a browser

```x
(do (def s (altaid-settings (Opts parse altaid-options (list "-W" "-L" "0.0.0.0" "rom.bin"))))
  (list (Assoc get (lit window) s) (Assoc get (lit web) s) (Assoc get (lit host) s)))
```
---
    (#t #t "0.0.0.0")

### a held key's time is in states of the clock given

```x
(Assoc get (lit hold) (altaid-settings (Opts parse altaid-options (list "-C" "4000000" "-H" "100" "rom.bin"))))
```
---
    400000

### no ROM image is an error that says what one is

```x
(Assoc get (lit error) (altaid-settings (Opts parse altaid-options (list "-z"))))
```
---
    "a ROM image is needed: 65536 bytes, as altaid05.rom"

### a clock that is not a number is refused

```x
(Assoc get (lit error) (altaid-settings (Opts parse altaid-options (list "-C" "fast" "rom.bin"))))
```
---
    "-C takes a clock in states a second, 1000 or more"

## main

### an option it does not have is refused with the help, status 2

```x
(altaid-main (list "--frobnicate"))
```
---
    2

### a ROM image of the wrong size is refused, status 1

```x
(altaid-main (list "bundle.xon"))
```
---
    1
