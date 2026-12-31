# x-altaid

An [Altaid 8800](https://sunrise-ev.com/8080.htm) on
[x-lang](https://github.com/jonruttan/x-lang): Lee Hart and Josh Bensadon's
pocket Altair, an 8080 with a front panel of lamps and keys and a serial
line the ROM drives a bit at a time.

    x -l altaid -- [OPTIONS] ROM

The ROM is a 64K image, as `altaid05.rom`. None is kept here: the machine
does nothing without one.

- **The serial line** is the terminal it is started from, or standard
  input and output when they are a pipe or a file.
- **The front panel** is a window with `-w`: SDL's, or a browser tab's
  where there is no SDL3 or with `-W`, whose address is printed. The lamps
  follow the ROM's scan; a key is pressed by clicking its cap.
- **A terminal** on the serial line is under the panel in the window: 24
  rows of 80 columns, read as a VT100 reads them. Typing in the window
  goes to the machine, as at the terminal it was started from, which still
  works and shows the same text.

## Options

| Option | | Default |
| --- | --- | --- |
| `-C`, `--hz HZ` | The processor's clock, in states a second | 2000000 |
| `-b`, `--baud RATE` | The serial line's rate | 9600 |
| `-T`, `--run-ms MS` | Stop after this much of the machine's time | none |
| `-z`, `--turbo` | Run as fast as the host does | the machine's own speed |
| `-w`, `--window` | The front panel and a terminal in a window | no window |
| `-W`, `--web` | The front panel and a terminal in a browser tab | |
| `-L`, `--listen ADDRESS` | The address the page listens on | 127.0.0.1 |
| `-H`, `--hold MS` | How long a pressed key is held | 300 |
| `-t`, `--trace FILE` | A line for each instruction | no trace |
| `-V`, `--version` | Print the version and exit | |
| `-h`, `--help` | Print the help and exit | |

## The console

A terminal is put in raw mode, so every key goes to the machine as typed.
Ctrl-P takes the next key as a command, from a terminal, in piped input or in
the window:

| | |
| --- | --- |
| `1` to `8` | press D0 to D7 |
| `r` `m` `n` | press RUN, MODE, NEXT |
| `N` | press D7 and NEXT together |
| Ctrl-R | reset the machine |
| Ctrl-P | send a Ctrl-P |
| `q` | quit |

Presses read together are down together, so a pipe can play a chord:

    printf '\020r\0203' | x -l altaid -- -T 2000 altaid05.rom

With no terminal, no window and no `-T`, the run ends a second after its
input does.

## What is modelled

The 8080 is [x-lib-cpu](https://github.com/jonruttan/x-lib-cpu)'s, with
the panel's two ports, C0 out and 40 in, compiled into it. Everything is
timed in processor states, as the ROM's own loops are:

- 512K of RAM in eight banks and the ROM in two halves, mapped by the
  latches at ports 40 to 47; a write always reaches RAM.
- The panel's seven rows of lamps and three of keys. A reading of the
  lamps is taken each time the ROM has written all seven rows.
- Serial out sampled a bit and a half after its start bit and every bit
  after, and serial in sent when the ROM has interrupts enabled, its
  start bit asking for RST 7.
- The timer, a pulse every thousandth of a second while enabled, seen by
  the one instruction that starts on it.

The tape is not: its output latch is kept and its input reads low.

## How it is checked

`-t FILE` writes the line the C emulator
[altaid-emu](https://github.com/jonruttan/altaid-emu) writes with
`--trace-cpu`: the clock, the opcode and the registers before each
instruction. Over the first 400 ms of ALTAID05's boot, 106,682
instructions through the banner and into the menu, the two files are the
same byte for byte.

    make check

runs the specs, which need no ROM: each machine's is a program a few
bytes long.

## Install

    make install     # into <share>/bundles/altaid, where `x -l` looks

It needs the bundles `cpu`, `gfx`, `vt` (x-lib-vt) and `window`
(x-lib-window) installed beside it.

## Licence

MIT No Attribution (MIT-0). See [LICENSE](LICENSE).
