; # x-altaid -- the Altaid 8800 on x-lang
;
; ## altaid/machine.x -- the machine: an 8080, its memory, panel and serial line
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; The Altaid 8800 (Lee Hart and Josh Bensadon, Sunrise EV) is an 8080 with
; 512K of RAM in eight banks, a 64K ROM in two halves, a front panel of 28
; LEDs and 11 keys scanned as a matrix, and a serial line the ROM drives a
; bit at a time.  This module is that machine with no host around it: bytes
; go in and come out, keys are pressed, and a clock in processor states
; says how far it has run.  It is deterministic: the same ROM and the same
; input at the same states give the same run.
;
; Memory.  Writes always go to RAM.  Reads come from RAM, or from the ROM
; half selected where a latch maps it: 0000-7FFF while ROM_LOW is 0, and
; 8000-BFFF while ROM_HI is not, the half's first 16K again.
;
;     OUT 40  ROM_HI    not 0: ROM at 8000-BFFF
;     OUT 41  ROM_LOW   0: ROM at 0000-7FFF
;     OUT 45  B15       the ROM half, bit 0
;     OUT 42 47 43      B16 B17 B18, the RAM bank's three bits, bit 0 each
;     OUT 46  TIMER     bit 0 enables the timer
;     OUT 44  TAPE      the tape output, bit 0
;
;     OUT C0  bits 0-3 the LEDs of the row selected, 4-6 the row, 7 serial out
;     IN  40  bits 0-3 the keys of the row selected, low when pressed;
;             5 the timer, 6 the tape input, 7 serial in
;
; The two ports the ROM's panel scan uses, C0 out and 40 in, are part of
; the processor (cpu/i8080's engine), so a scan does not stop a run; every
; other port does, and is handled here.
;
; The panel.  The ROM lights seven rows of four LEDs one row at a time.  A
; reading of the panel is taken each time all seven have been written: the
; address and data lamps and the four status lamps, with a count that goes
; up by one a reading.
;
; The serial line.  Out: a start bit begins a frame, sampled a bit and a
; half later and then every bit, eight data bits and a stop; a frame whose
; stop bit is high is a byte.  In: a byte waiting is sent when the
; processor next has interrupts enabled, since the ROM receives by
; interrupt and a byte sent while it is not listening is lost; its start
; bit asks for RST 7.  Everything is timed in processor states, as the
; ROM's own delays are.
;
; The timer is a pulse low for one instruction every thousandth of a
; second, while it is enabled.
(module altaid/machine)

(import cpu/i8080)
(import x/type/vector)
(import x/codec/bytes)
(import x/sys/file)
(import x/sys/gc)

(import x/core/doors int& int* int+ int- int/ int< int<< int= int>> obj-ref obj-set! ptr-ref ptr-ref-word ptr-set-word! str->ptr str-make)

(def %fail (fn (_ what) (Err raise (lit altaid) what ())))

; --- The machine's words in the processor's scratch ------------------------------
;
; The first run are the ones the two ports in the processor use.  The rest
; are this module's own: kept here and not in a vector because a word is
; read through a pointer in a hundredth of the time a vector's element is,
; and the run's loop reads a dozen of them between instructions.  A clock
; nothing is due at is %never.

(def %w (I8080 words))
(def %OUT (int+ %w 0))        ; the byte last written to C0
(def %TXL (int+ %w 1))        ; the serial output's level
(def %TXACT (int+ %w 2))      ; 1 while a frame is being read
(def %ROW (int+ %w 3))        ; the row selected
(def %LED (int+ %w 4))        ; seven rows' LEDs
(def %MASK (int+ %w 11))      ; the rows written since the last reading
(def %SEEN (int+ %w 12))      ; 1 once there has been a reading
(def %SEQ (int+ %w 13))       ; how many readings
(def %ADDR (int+ %w 14))      ; the reading: address, data, status
(def %DATA (int+ %w 15))
(def %STAT (int+ %w 16))
(def %SW (int+ %w 17))        ; eight rows' keys, a bit low for each pressed
(def %LINES (int+ %w 25))     ; port 40's bits 4-7

(def %TX-AT (int+ %w 26))     ; when the frame being read is next sampled
(def %TX-N (int+ %w 27))      ; how many of its bits are in
(def %TX-BYTE (int+ %w 28))
(def %RX-ON (int+ %w 29))     ; 1 while a byte is on the line
(def %RX-AT (int+ %w 30))     ; when its start bit began
(def %RX-BYTE (int+ %w 31))
(def %RX-NEXT (int+ %w 32))   ; when the line next changes
(def %TIMER-ON (int+ %w 33))
(def %TIMER-AT (int+ %w 34))  ; the next pulse
(def %PULSE-END (int+ %w 35)) ; when the pulse under way ends
(def %IRQ-AT (int+ %w 36))    ; when the start bit's interrupt is asked for
(def %WATCH-AT (int+ %w 37))  ; when to start watching for interrupts enabled
(def %KEY-NEXT (int+ %w 38))  ; the soonest a key is let go
(def %KEY-AT (int+ %w 39))    ; eleven keys: when each is let go
(def %ROM-LOW (int+ %w 50))   ; 1 while ROM reads at 0000-7FFF
(def %ROM-HI (int+ %w 51))    ; 1 while ROM reads at 8000-BFFF
(def %HALF (int+ %w 52))
(def %BANK (int+ %w 53))
(def %TPB (int+ %w 54))       ; states a serial bit
(def %PERIOD (int+ %w 55))    ; states between the timer's pulses
(def %TAPE (int+ %w 56))      ; the tape output's level
(def %words (int+ %w 57))

(def %never 4611686018427387904)

; The processor's own words this module reads and writes.
(def %TICK (I8080 word (lit tick)))
(def %LIMIT (I8080 word (lit limit)))
(def %STATUS (I8080 word (lit status)))
(def %PORT (I8080 word (lit port)))
(def %VALUE (I8080 word (lit value)))
(def %IRQ (I8080 word (lit irq)))
(def %INTE (I8080 word (lit inte)))

; --- The two ports in the processor -----------------------------------------------

(def %m (fn (_ k) `(%mem-ref a ,k)))
(def %s (fn (_ k v) `(%mem-set! a ,k ,v)))
(def %port (%m (I8080 word (lit operand))))
(def %acc (I8080 word (lit a)))
(def %tmp (I8080 word (lit temp)))
(def %led (fn (_ row) `(%mem-ref a ,(int+ %LED row))))

; IN: port 40 is the lines and the selected row's keys; any other reads FF.
(def %in
  (%s %acc `(if (= ,%port 64)
              (+ ,(%m %LINES) (%mem-ref-at a (+ ,%SW ,(%m %ROW))))
              255)))

; OUT C0: the row's LEDs kept, and a reading taken when all seven rows have
; been written; then the serial level, and a fall while no frame is being
; read stops the run with status 5.  Any other port stops it as an OUT.
(def %out
  `(if (= ,%port 192)
     (do ,(%s %tmp `(>> ,(%m %acc) 7))
         ,(%s %OUT (%m %acc))
         ,(%s %ROW `(& (>> ,(%m %acc) 4) 7))
         (if (< ,(%m %ROW) 7)
           (do (%mem-set-at! a (+ ,%LED ,(%m %ROW)) (& ,(%m %acc) 15))
               (if (= (& ,(%m %MASK) (<< 1 ,(%m %ROW))) 0)
                 ,(%s %MASK `(+ ,(%m %MASK) (<< 1 ,(%m %ROW))))
                 0)
               (if (= ,(%m %MASK) 127)
                 (do ,(%s %ADDR `(+ (+ (<< ,(%led 1) 12) (<< ,(%led 0) 8)) (+ (<< ,(%led 3) 4) ,(%led 2))))
                     ,(%s %DATA `(+ (<< ,(%led 5) 4) ,(%led 4)))
                     ,(%s %STAT (%led 6))
                     ,(%s %SEEN 1)
                     ,(%s %SEQ `(+ ,(%m %SEQ) 1))
                     ,(%s %MASK 0))
                 0))
           0)
         (if (= ,(%m %tmp) ,(%m %TXL)) 0
           (do ,(%s %TXL (%m %tmp))
               (if (= (+ ,(%m %tmp) ,(%m %TXACT)) 0)
                 ,(%s (I8080 word (lit status)) 5)
                 0))))
     (do ,(%s (I8080 word (lit status)) 2)
         ,(%s (I8080 word (lit port)) %port)
         ,(%s (I8080 word (lit value)) (%m %acc)))))

(def %engine (I8080 engine (lit altaid) %words %in %out))

; --- A machine: a vector -------------------------------------------------------------
;
; Its elements are read with obj-ref, element I at I + 1, for the same
; reason the words are words.

(def %CPU 1)
(def %ROM 2)          ; 64K: two halves of 32K
(def %RAM 3)          ; 512K: eight banks of 64K
(def %PTR 4)          ; a pointer to the scratch
(def %AT 5)           ; the scratch's address
(def %TX-OUT 6)       ; bytes sent and not yet taken, newest first
(def %RX-Q 7)         ; bytes waiting to be sent in
(def %HZ 8)
(def %BAUD 9)
(def %RUNS 10)         ; stops since the heap was last collected
(def %fields 10)

(def %cpu (fn (_ m) (obj-ref m %CPU)))
(def %rd (fn (_ m i) (ptr-ref-word (obj-ref m %PTR) (int* i %word-size))))
(def %wr (fn (_ m i v) (ptr-set-word! (obj-ref m %PTR) (int* i %word-size) v)))
(def %tick (fn (_ m) (%rd m %TICK)))

; --- Memory -----------------------------------------------------------------------------

(def %remap!
  (fn (_ m)
    (def cpu (%cpu m))
    (def ram (obj-ref m %RAM))
    (def rom (obj-ref m %ROM))
    (def bank (int* (%rd m %BANK) 65536))
    (def half (int* (%rd m %HALF) 32768))
    (if (int= (%rd m %ROM-LOW) 1)
      (I8080 map! cpu 0 2 rom half ram bank)
      (I8080 map! cpu 0 2 ram bank ram bank))
    (if (int= (%rd m %ROM-HI) 1)
      (I8080 map! cpu 2 1 rom half ram (int+ bank 32768))
      (I8080 map! cpu 2 1 ram (int+ bank 32768) ram (int+ bank 32768)))
    (I8080 map! cpu 3 1 ram (int+ bank 49152) ram (int+ bank 49152))))

(def %byte (fn (_ buf at) (int& (ptr-ref (str->ptr buf) at 1) 255)))

; The byte the processor reads at ADDR as memory is mapped now.
(def machine-read
  (fn (_ m addr)
    (def a (int& addr 65535))
    (def rom? (match ((int< a 32768) (int= (%rd m %ROM-LOW) 1)) ((int< a 49152) (int= (%rd m %ROM-HI) 1)) (#t #f)))
    (if rom?
      (%byte (obj-ref m %ROM) (int+ (int* (%rd m %HALF) 32768) (int& a 32767)))
      (%byte (obj-ref m %RAM) (int+ (int* (%rd m %BANK) 65536) a)))))

; --- Reset ---------------------------------------------------------------------------------
;
; The latches, the panel, the keys, the serial line and the clock as power
; on leaves them.  RAM keeps what it holds.

(def %round-div (fn (_ a b) (int/ (int+ a (int/ b 2)) b)))
(def %at-least-1 (fn (_ n) (if (int< n 1) 1 n)))

(def machine-reset!
  (fn (_ m)
    (I8080 reset! (%cpu m))
    ((fn (self i) (when (int< i %words) (do (%wr m i 0) (self (int+ i 1))))) %w)
    (%wr m %TXL 1)
    ((fn (self i) (when (int< i 8) (do (%wr m (int+ %SW i) 15) (self (int+ i 1))))) 0)
    ; Bit 4 reads high, the timer idles high, no tape reads low, serial in idles high.
    (%wr m %LINES 176)
    (%wr m %TX-AT %never) (%wr m %RX-NEXT %never) (%wr m %TIMER-AT %never) (%wr m %PULSE-END %never)
    (%wr m %IRQ-AT %never) (%wr m %WATCH-AT %never) (%wr m %KEY-NEXT %never)
    ((fn (self k) (when (int< k 11) (do (%wr m (int+ %KEY-AT k) %never) (self (int+ k 1))))) 0)
    (%wr m %ROM-LOW 1)
    (%wr m %TPB (%at-least-1 (%round-div (obj-ref m %HZ) (obj-ref m %BAUD))))
    (%wr m %PERIOD (%at-least-1 (int/ (obj-ref m %HZ) 1000)))
    (obj-set! m %TX-OUT ())
    (obj-set! m %RX-Q ())
    (obj-set! m %RUNS 0)
    (%remap! m)
    m))

; A machine with ROM, a string of 65536 bytes, running at HZ states a
; second with its serial line at BAUD.
(def machine-make
  (fn (_ rom hz baud)
    (def m (Vector make %fields ()))
    (def cpu (I8080 make %engine))
    (obj-set! m %CPU cpu)
    (obj-set! m %ROM rom)
    (obj-set! m %RAM (first (Bytes zeros 524288)))
    (obj-set! m %PTR (str->ptr (I8080 scratch cpu)))
    (obj-set! m %AT (I8080 address cpu))
    (obj-set! m %HZ hz)
    (obj-set! m %BAUD baud)
    (machine-reset! m)))

; The ROM image at PATH, which must be 65536 bytes.
(def machine-rom
  (fn (_ path)
    (def size (Assoc get (lit size) (File stat path)))
    (unless (int= size 65536) (%fail (Str8 append "a ROM image is 65536 bytes, and " path " is " (Str8 str size))))
    (def fd (File open path (lit rdonly)))
    (def buf (str-make 65536))
    (def n (File read fd buf 65536))
    (File close fd)
    (unless (int= n 65536) (%fail (Str8 append "could not read " path)))
    buf))

(def machine-jit! (fn (_) (I8080 jit! %engine)))

; --- The lines of port 40 ----------------------------------------------------------------

(def %line!
  (fn (_ m bit high)
    (def v (%rd m %LINES))
    (def has (not (int= (int& v bit) 0)))
    (match ((if high (not has) #f) (%wr m %LINES (int+ v bit)))
           ((if high #f has) (%wr m %LINES (int- v bit)))
           (#t ()))))

; --- Keys -------------------------------------------------------------------------------------
;
; 0-7 are D0-D7, 8 RUN, 9 MODE, 10 NEXT.  D0-D3 are row 4's bits, D4-D7
; row 5's, and RUN MODE NEXT row 6's bits 0 1 2.

(def %key-row (fn (_ k) (match ((int< k 4) 4) ((int< k 8) 5) (#t 6))))
(def %key-bit (fn (_ k) (int<< 1 (match ((int< k 4) k) ((int< k 8) (int- k 4)) (#t (int- k 8))))))

(def %key!
  (fn (_ m k down)
    (def at (int+ %SW (%key-row k)))
    (def v (%rd m at))
    (def low (int= (int& v (%key-bit k)) 0))
    (match ((if down (not low) #f) (%wr m at (int- v (%key-bit k))))
           ((if down #f low) (%wr m at (int+ v (%key-bit k))))
           (#t ()))))

(def %key-soonest!
  (fn (_ m)
    (%wr m %KEY-NEXT
      ((fn (self k best)
         (if (int< k 11)
           (self (int+ k 1) ((fn (_ at) (if (int< at best) at best)) (%rd m (int+ %KEY-AT k))))
           best))
       0 %never))))

; Key K held down for STATES from now.
(def machine-press!
  (fn (_ m k states)
    (when (if (int< k 0) #t (int< 10 k)) (%fail "a key is 0 to 10"))
    (%wr m (int+ %KEY-AT k) (int+ (%tick m) (%at-least-1 states)))
    (%key! m k #t)
    (%key-soonest! m)))

(def machine-key-down? (fn (_ m k) (int< (%rd m (int+ %KEY-AT k)) %never)))

(def %keys-up!
  (fn (_ m t)
    ((fn (self k)
       (when (int< k 11)
         (do (unless (int< t (%rd m (int+ %KEY-AT k)))
               (do (%wr m (int+ %KEY-AT k) %never) (%key! m k #f)))
             (self (int+ k 1)))))
     0)
    (%key-soonest! m)))

; --- Serial in ------------------------------------------------------------------------------------

; Start watching for interrupts enabled if a byte is waiting and the line
; is free.
(def %rx-arm!
  (fn (_ m)
    (when (if (int= (%rd m %RX-ON) 1) #f (not (null? (obj-ref m %RX-Q))))
      (I8080 watch! (%cpu m)))))

; BYTES, a list, queued to be sent in.
(def machine-send!
  (fn (_ m bytes)
    (obj-set! m %RX-Q (List append (obj-ref m %RX-Q) bytes))
    (when (int= (%rd m %WATCH-AT) %never) (%rx-arm! m))))

(def machine-sending (fn (_ m) (int+ (List length (obj-ref m %RX-Q)) (%rd m %RX-ON))))

; The processor is about to run an instruction with interrupts enabled: the
; byte's start bit begins now, and its interrupt is asked for once that
; instruction has run.
(def %rx-start!
  (fn (_ m)
    (def q (obj-ref m %RX-Q))
    (unless (null? q)
      (do (def t (%tick m))
          (%wr m %RX-BYTE (first q))
          (obj-set! m %RX-Q (rest q))
          (%wr m %RX-ON 1)
          (%wr m %RX-AT t)
          (%wr m %RX-NEXT (int+ t (%rd m %TPB)))
          (%line! m 128 #f)
          (%wr m %IRQ-AT (int+ t 1))))))

; The line's level at clock T: start bit, eight data bits low first, stop
; bit; past the stop bit the line is free, and the next byte may start
; after one more instruction.
(def %rx-level!
  (fn (_ m t)
    (def bit (int/ (int- t (%rd m %RX-AT)) (%rd m %TPB)))
    (if (int< 9 bit)
      (do (%wr m %RX-ON 0)
          (%wr m %RX-NEXT %never)
          (%line! m 128 #t)
          (unless (null? (obj-ref m %RX-Q)) (%wr m %WATCH-AT (int+ t 1))))
      (do (%wr m %RX-NEXT (int+ (%rd m %RX-AT) (int* (int+ bit 1) (%rd m %TPB))))
          (%line! m 128
            (match ((int= bit 0) #f)
                   ((int= bit 9) #t)
                   (#t (not (int= (int& (int>> (%rd m %RX-BYTE) (int- bit 1)) 1) 0)))))))))

; --- Serial out ---------------------------------------------------------------------------------

; The line fell with no frame being read: the first sample is a bit and a
; half on.  An interrupt due now is taken before anything else runs, and
; the frame is timed from after it.
(def %tx-start!
  (fn (_ m)
    (def due (if (int= (%rd m %IRQ) 1) (int= (%rd m %INTE) 1) #f))
    (def tpb (%rd m %TPB))
    (%wr m %TX-AT (int+ (int+ (%tick m) (if due 11 0)) (int+ tpb (int/ tpb 2))))
    (%wr m %TX-N 0)
    (%wr m %TX-BYTE 0)
    (%wr m %TXACT 1)))

(def %tx-sample!
  (fn (self m t)
    (unless (int< t (%rd m %TX-AT))
      (do (def level (%rd m %TXL))
          (def n (%rd m %TX-N))
          (if (int< n 8)
            (do (%wr m %TX-BYTE (int+ (%rd m %TX-BYTE) (int<< level n)))
                (%wr m %TX-N (int+ n 1))
                (%wr m %TX-AT (int+ (%rd m %TX-AT) (%rd m %TPB))))
            (do (when (int= level 1) (obj-set! m %TX-OUT (pair (%rd m %TX-BYTE) (obj-ref m %TX-OUT))))
                (%wr m %TXACT 0)
                (%wr m %TX-AT %never)))
          (self m t)))))

; The bytes sent since the last take, oldest first.
(def machine-take!
  (fn (_ m)
    (def out (List reverse (obj-ref m %TX-OUT)))
    (obj-set! m %TX-OUT ())
    out))

; --- What is due at a clock -----------------------------------------------------------------
;
; Done between instructions, on the clock T the last one left: serial out
; sampled, keys let go, the timer's pulse ended and the next begun, serial
; in moved on, and what was put off by an instruction now done.  A pulse
; lasts for the instruction that starts on the clock it began at.

(def %due!
  (fn (_ m t)
    (unless (int< t (%rd m %TX-AT)) (%tx-sample! m t))
    (unless (int< t (%rd m %KEY-NEXT)) (%keys-up! m t))
    (unless (int< t (%rd m %PULSE-END))
      (do (%wr m %PULSE-END %never) (%line! m 32 #t)))
    (unless (int< t (%rd m %TIMER-AT))
      (do (%wr m %TIMER-AT (int* (int+ (int/ t (%rd m %PERIOD)) 1) (%rd m %PERIOD)))
          (%wr m %PULSE-END (int+ t 1))
          (%line! m 32 #f)))
    (unless (int< t (%rd m %RX-NEXT)) (%rx-level! m t))
    (unless (int< t (%rd m %IRQ-AT))
      (do (%wr m %IRQ-AT %never) (I8080 interrupt! (%cpu m) 7)))
    (unless (int< t (%rd m %WATCH-AT))
      (do (%wr m %WATCH-AT %never) (%rx-arm! m)))))

(def %sooner (fn (_ m best i) ((fn (_ at) (if (int< at best) at best)) (%rd m i))))

; The clock to run to: UNTIL, or sooner where something falls due.
(def %next
  (fn (_ m until)
    (%sooner m (%sooner m (%sooner m (%sooner m (%sooner m (%sooner m (%sooner m until
      %TX-AT) %KEY-NEXT) %PULSE-END) %TIMER-AT) %RX-NEXT) %IRQ-AT) %WATCH-AT)))

; --- The ports that stop a run ---------------------------------------------------------------

(def %out!
  (fn (_ m port v)
    (match
      ((int= port 64) (do (%wr m %ROM-HI (if (int= v 0) 0 1)) (%remap! m)))
      ((int= port 65) (do (%wr m %ROM-LOW (if (int= v 0) 1 0)) (%remap! m)))
      ((int= port 69) (do (%wr m %HALF (int& v 1)) (%remap! m)))
      ((int= port 66) (do (%wr m %BANK (int+ (int& (%rd m %BANK) 6) (int& v 1))) (%remap! m)))
      ((int= port 71) (do (%wr m %BANK (int+ (int& (%rd m %BANK) 5) (int* 2 (int& v 1)))) (%remap! m)))
      ((int= port 67) (do (%wr m %BANK (int+ (int& (%rd m %BANK) 3) (int* 4 (int& v 1)))) (%remap! m)))
      ((int= port 70)
        ; The pulses fall on whole periods of the clock whenever the timer
        ; is enabled: the next is the first after this OUT began, 10 states
        ; back.
        (if (int= (int& v 1) 1)
          (when (int= (%rd m %TIMER-ON) 0)
            (do (%wr m %TIMER-ON 1)
                (%wr m %TIMER-AT (int* (int+ (int/ (int- (%tick m) 10) (%rd m %PERIOD)) 1) (%rd m %PERIOD)))))
          (do (%wr m %TIMER-ON 0) (%wr m %TIMER-AT %never))))
      ((int= port 68) (%wr m %TAPE (int& v 1)))
      (#t ()))))

; --- Running -------------------------------------------------------------------------------------

; A run's stop, by the status the processor answered: an OUT to a port not
; in the processor, a watch, or the serial line's fall.
(def %stopped!
  (fn (_ m why)
    (match ((int= why 0) ())
           ((int= why 5) (%tx-start! m))
           ((int= why 2) (%out! m (%rd m %PORT) (%rd m %VALUE)))
           ((int= why 4) (%rx-start! m))
           (#t ()))))

; Run until the clock reaches UNTIL.  The instruction under way then runs
; to its end, so the clock may pass it by a few states.  Every stop makes
; a little garbage, and x collects only when asked: the heap is collected
; every few thousand stops, however the run is called.
(def machine-run!
  (fn (_ m until)
    (def step (I8080 step (%cpu m)))
    (def at (obj-ref m %AT))
    ((fn (self n)
       (def t (%rd m %TICK))
       (%due! m t)
       (if (int< t until)
         (do (%wr m %LIMIT (%next m until))
             (%wr m %STATUS 0)
             (%stopped! m (step at))
             (if (int< n 4096) (self (int+ n 1))
               (do (Heap collect) (self 0))))
         (obj-set! m %RUNS n)))
     (obj-ref m %RUNS))))

; One instruction and what is then due: what a trace steps by.  A watch
; stops before the instruction, which is then run.
(def machine-step!
  (fn (_ m)
    (def step (I8080 step (%cpu m)))
    (def at (obj-ref m %AT))
    ((fn (self)
       (def t (%rd m %TICK))
       (%due! m t)
       (%wr m %LIMIT (int+ t 1))
       (%wr m %STATUS 0)
       (def why (step at))
       (%stopped! m why)
       (when (int= why 4) (self))))
    (%due! m (%rd m %TICK))
    ; A trace steps a hundred thousand times a second of the machine's.
    (obj-set! m %RUNS (int+ (obj-ref m %RUNS) 1))
    (when (int< 4096 (obj-ref m %RUNS)) (do (obj-set! m %RUNS 0) (Heap collect)))))

; --- Reading the machine ---------------------------------------------------------------------

(def machine-tick %tick)
(def machine-hz (fn (_ m) (obj-ref m %HZ)))
(def machine-reg (fn (_ m name) (I8080 get (%cpu m) name)))
(def machine-halted? (fn (_ m) (int= (I8080 get (%cpu m) (lit halted)) 1)))

; The panel as last read: (ADDRESS DATA STATUS COUNT), or the rows as they
; stand before there has been a reading.
(def machine-panel
  (fn (_ m)
    (def led (fn (_ row) (%rd m (int+ %LED row))))
    (if (int= (%rd m %SEEN) 1)
      (list (%rd m %ADDR) (%rd m %DATA) (%rd m %STAT) (%rd m %SEQ))
      (list (int+ (int+ (int<< (led 1) 12) (int<< (led 0) 8)) (int+ (int<< (led 3) 4) (led 2)))
            (int+ (int<< (led 5) 4) (led 4))
            (led 6)
            0))))

; The bank selected and what is mapped: (BANK HALF ROM-LOW ROM-HI).
(def machine-mapping
  (fn (_ m) (list (%rd m %BANK) (%rd m %HALF) (int= (%rd m %ROM-LOW) 1) (int= (%rd m %ROM-HI) 1))))

; --- A trace line ------------------------------------------------------------------------------
;
; The state the next instruction runs from, as the C emulator's --trace-cpu
; writes it, so the two can be compared with diff.

(def %digits "0123456789ABCDEF")
(def %hex
  (fn (self v n)
    (if (int= n 0) "" (Str8 append (self (int>> v 4) (int- n 1)) (Str8 sub (int& v 15) 1 %digits)))))

(def machine-trace-line
  (fn (_ m)
    (def r (fn (_ name) (I8080 get (%cpu m) name)))
    (Str8 append (Str8 str (%tick m))
      " PC=" (%hex (r (lit pc)) 4)
      " OP=" (%hex (machine-read m (r (lit pc))) 2)
      " A=" (%hex (r (lit a)) 2)
      " F=" (%hex (r (lit f)) 2)
      " BC=" (%hex (r (lit bc)) 4)
      " DE=" (%hex (r (lit de)) 4)
      " HL=" (%hex (r (lit hl)) 4)
      " SP=" (%hex (r (lit sp)) 4))))

(provide altaid/machine
  machine-make machine-rom machine-reset! machine-jit! machine-run! machine-step!
  machine-send! machine-sending machine-take! machine-press! machine-key-down?
  machine-tick machine-hz machine-reg machine-halted? machine-read machine-panel machine-mapping
  machine-trace-line)
