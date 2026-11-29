; # x-altaid -- the Altaid 8800 on x-lang
;
; ## altaid/cli.x -- the command line
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; The options, declared once to the platform's Opts, which parses them and
; prints the help.  The ROM image is the one operand: none is kept here,
; and the machine does nothing without one.

(module altaid/cli)

(import x/sys/opts)
(import x/sys/posix)
(import x/sys/file)
(import x/sys/gc)
(import altaid/machine machine-make machine-rom machine-jit! machine-run! machine-step! machine-sending machine-tick machine-trace-line)
(import altaid/console console-open console-close console-terminal? console-drain! console-feed!)
(import altaid/window window-front window-open window-close window-feed! window-turn!)

(def altaid-version "0.1.0")

(def altaid-options
  (Opts declare "x -l altaid --" "[OPTIONS] ROM"
    "Run an Altaid 8800 on a 64K ROM image: its serial line is this terminal, or standard input and output.\nCtrl-P then q quits; Ctrl-P then 1 to 8, r, m or n presses D0 to D7, RUN, MODE or NEXT, and Ctrl-P Ctrl-R resets."
    (list (Opts arg "-C" "--hz" "HZ" "The processor's clock, in states a second (2000000)")
          (Opts arg "-b" "--baud" "RATE" "The serial line's rate (9600)")
          (Opts arg "-T" "--run-ms" "MS" "Stop after this much of the machine's time, in thousandths of a second")
          (Opts flag "-z" "--turbo" "Run as fast as the host does, not at the machine's own speed")
          (Opts flag "-w" "--window" "Show the front panel and a terminal on the serial line in a window: SDL's, or a browser tab's where there is no SDL3")
          (Opts flag "-W" "--web" "Show the front panel and the terminal in a browser tab; the page's address is printed")
          (Opts arg "-L" "--listen" "ADDRESS" "The address the page listens on, a dotted quad (127.0.0.1)")
          (Opts arg "-H" "--hold" "MS" "How long a pressed key is held, in thousandths of a second (300)")
          (Opts arg "-t" "--trace" "FILE" "Write a line for each instruction: the clock, the opcode and the registers")
          (Opts flag "-V" "--version" "Print the version and exit")
          (Opts flag "-h" "--help" "Print this help and exit"))
    (pair (lit help) #f)))

(def %say (fn (_ fd text) (Sys fd-write fd text)))
(def %to-int (fn (_ s) (guard (e ()) ((prim-ref (lit convert) (lit to)) s (Type named INTEGER) 10))))

; A number option's value: the default when absent, nil when not a number.
(def %number (fn (_ o name default) (if (null? (Opts value o name)) default (%to-int (Opts value o name)))))

; The options as the run takes them, or (error . TEXT).
(def altaid-settings
  (fn (_ o)
    (def bad (fn (_ text) (list (pair (lit error) text))))
    (def hz (%number o "-C" 2000000))
    (def baud (%number o "-b" 9600))
    (def ms (%number o "-T" 0))
    (def hold (%number o "-H" 300))
    (def words (Opts operands o))
    (match
      ((null? words) (bad "a ROM image is needed: 65536 bytes, as altaid05.rom"))
      ((not (null? (rest words))) (bad "takes one ROM image"))
      ((if (null? hz) #t (< hz 1000)) (bad "-C takes a clock in states a second, 1000 or more"))
      ((if (null? baud) #t (< baud 1)) (bad "-b takes a baud rate"))
      ((if (null? ms) #t (< ms 0)) (bad "-T takes a time in thousandths of a second"))
      ((if (null? hold) #t (< hold 1)) (bad "-H takes a time in thousandths of a second, 1 or more"))
      (#t (list (pair (lit rom) (first words)) (pair (lit hz) hz) (pair (lit baud) baud)
                (pair (lit run-ms) ms) (pair (lit turbo) (Opts on? o "-z"))
                (pair (lit trace) (Opts value o "-t"))
                (pair (lit window) (if (Opts on? o "-w") #t (Opts on? o "-W")))
                (pair (lit web) (Opts on? o "-W"))
                (pair (lit host) (Opts value o "-L" "127.0.0.1"))
                (pair (lit hold) (/ (* hold hz) 1000)))))))

(def %micros (fn (_) ((fn (_ t) (+ (* (first t) 1000000) (rest t))) (Sys time-of-day))))

; A trace: every instruction's line to FILE, for as long as the run is.
(def %trace
  (fn (_ m path stop)
    (def fd (File open path (list (lit wronly) (lit creat) (lit trunc))))
    ((fn (self n)
       (when (< (machine-tick m) stop)
         (do (Sys fd-write fd (Str8 append (machine-trace-line m) "\n"))
             (machine-step! m)
             (console-drain! m)
             (when (= (& n 4095) 0) (Heap collect))
             (self (+ n 1)))))
     1)
    (File close fd)
    0))

; The run: slices of a hundredth of a second of the machine's time.
; Between them input is read, output written and the window, if there is
; one, given its turn; and unless turbo the host's clock is waited for.
; It ends at the stop time, on Ctrl-P q, when the window is closed, or,
; with no window and no stop time, a second after input has ended and
; everything sent in has been received.
(def %run
  (fn (_ m s con win)
    (def hz (Assoc get (lit hz) s))
    (def hold (Assoc get (lit hold) s))
    (def slice (/ hz 100))
    (def stop (if (= (Assoc get (lit run-ms) s) 0) () (/ (* (Assoc get (lit run-ms) s) hz) 1000)))
    (def turbo (Assoc get (lit turbo) s))
    (def began (%micros))
    (def forever (if (null? win) (console-terminal? con) #t))
    ((fn (self open idle n)
       (def t (machine-tick m))
       (def fed (if open (console-feed! m con hold) (lit eof)))
       (match
         ((eq? fed (lit quit)) 0)
         ((if (null? win) #f (not (window-turn! win m hold))) 0)
         ((if (null? stop) #f (>= t stop)) 0)
         ((if forever #f (if (null? stop) (> idle 100) #f)) 0)
         (#t
           (do (machine-run! m ((fn (_ to) (if (null? stop) to (if (< stop to) stop to))) (+ t slice)))
               ((fn (_ out) (unless (null? win) (window-feed! win out))) (console-drain! m))
               ; x collects only when asked.
               (when (= (& n 63) 0) (Heap collect))
               (unless turbo
                 ((fn (_ ahead) (when (> ahead 0) (Sys usleep ahead)))
                  (- (/ (* (machine-tick m) 1000000) hz) (- (%micros) began))))
               (self (not (eq? fed (lit eof)))
                     (if (if (eq? fed (lit eof)) (= (machine-sending m) 0) #f) (+ idle 1) 0)
                     (+ n 1))))))
     #t 0 1)))

; The machine made and run as the settings S say: the exit status.
(def %start
  (fn (_ s rom)
    (def m (machine-make rom (Assoc get (lit hz) s) (Assoc get (lit baud) s)))
    (unless (machine-jit!)
      (%say 2 "x-altaid: no compiled processor on this host; running the pure one, far slower than the machine\n"))
    (if (not (null? (Assoc get (lit trace) s)))
      (%trace m (Assoc get (lit trace) s)
        (if (= (Assoc get (lit run-ms) s) 0) (Assoc get (lit hz) s)
          (/ (* (Assoc get (lit run-ms) s) (Assoc get (lit hz) s)) 1000)))
      (do (def win (if (Assoc get (lit window) s)
                     (window-open (window-front (Assoc get (lit web) s)) (Assoc get (lit host) s))
                     ()))
          (def con (console-open))
          (def failed (guard (e e) (do (%run m s con win) ())))
          (console-close con)
          (unless (null? win) (window-close win))
          (if (null? failed) 0
            (do (%say 2 (Str8 append "x-altaid: " (guard (e "the run failed") (Err text failed)) "\n")) 1))))))

(def altaid-main
  (fn (_ args)
    (def o (Opts parse altaid-options args))
    (match
      ((not (null? (Opts unknown o)))
        (do (%say 2 (Str8 append "x-altaid: no such option: " (Opts unknown o) "\n" (Opts usage altaid-options))) 2))
      ((Opts on? o "-h") (do (%say 1 (Opts usage altaid-options)) 0))
      ((Opts on? o "-V") (do (%say 1 (Str8 append "x-altaid " altaid-version "\n")) 0))
      (#t (let ((s (altaid-settings o)))
            (if (not (null? (Assoc entry (lit error) s)))
              (do (%say 2 (Str8 append "x-altaid: " (Assoc get (lit error) s) "\n")) 2)
              ((fn (_ rom)
                 (if (str? (first rom)) (%start s (first rom))
                   (do (%say 2 (Str8 append "x-altaid: " (rest rom) "\n")) 1)))
               (guard (e (pair () (Err text e))) (pair (machine-rom (Assoc get (lit rom) s)) ())))))))))

(provide altaid/cli altaid-main altaid-options altaid-settings altaid-version)
