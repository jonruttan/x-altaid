; # x-altaid -- the Altaid 8800 on x-lang
;
; ## altaid/console.x -- the serial line on standard input and output
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; What the machine sends is written to standard output as it is.  What is
; read from standard input is sent in, but for Ctrl-P, which takes the
; byte after it as a command for the panel, the same from a terminal's
; keys and from a pipe:
;
;     1 to 8   press D0 to D7        r   press RUN
;     m        press MODE            n   press NEXT
;     N        press D7 and NEXT     Ctrl-R  reset the machine
;     q        quit                  Ctrl-P  send a Ctrl-P
;
; Several presses read together are down together, as a chord.  A terminal
; is put in raw mode for the run, so every key goes to the machine as it
; is typed, Ctrl-C among them: Ctrl-P q is the way out.
(module altaid/console)

(import x/sys/posix)
(import x/repl/term)
(import x/type/vector)
(import altaid/machine machine-send! machine-take! machine-press! machine-reset!)
(import x/core/doors int->char)

; A console: #(TOKEN PREFIX): the terminal's saved state, or nil when
; standard input is no terminal, and whether a Ctrl-P is waiting for its
; command.
(def console-open
  (fn (_)
    ; x.sh keeps the caller's standard input on fd 3 while the boot stream
    ; holds fd 0; it is taken back.
    (guard (e ()) (when (>= (Sys dup2 3 0) 0) (Sys close 3)))
    (Vector of (if (Term tty? 0) (Term raw! 0) ()) #f)))

(def console-close
  (fn (_ c)
    (unless (null? (Vector ref 0 c)) (Term restore! 0 (Vector ref 0 c)))))

(def console-terminal? (fn (_ c) (not (null? (Vector ref 0 c)))))

; What the machine has sent, written out: the bytes, a list.
(def console-drain!
  (fn (_ m)
    ((fn (_ out)
       (unless (null? out)
         (Sys fd-write 1 (Str8 join "" (List map (fn (_ b) (Str8 str (int->char b))) out))))
       out)
     (machine-take! m))))

; The command B after a Ctrl-P, the keys held for HOLD states: quit, or
; nil.
(def %command
  (fn (_ m b hold)
    (def press (fn (_ k) (machine-press! m k hold)))
    (match
      ((= b 113) (lit quit))
      ((if (< b 49) #f (< b 57)) (do (press (- b 49)) ()))
      ((= b 114) (do (press 8) ()))
      ((= b 109) (do (press 9) ()))
      ((= b 110) (do (press 10) ()))
      ((= b 78) (do (press 7) (press 10) ()))
      ((= b 18) (do (machine-reset! m) ()))
      ((= b 16) (do (machine-send! m (list 16)) ()))
      (#t ()))))

; BYTES as read, sent in or taken as commands: quit, or nil.
(def %take
  (fn (self m c bytes hold)
    (if (null? bytes) ()
      ((fn (_ b)
         (match
           ((Vector ref 1 c)
             (do (Vector set! 1 #f c)
                 ((fn (_ r) (if (null? r) (self m c (rest bytes) hold) r)) (%command m b hold))))
           ((= b 16) (do (Vector set! 1 #t c) (self m c (rest bytes) hold)))
           (#t (do (machine-send! m (list b)) (self m c (rest bytes) hold)))))
       (first bytes)))))

; Standard input read if there is anything there: quit after Ctrl-P q, eof
; once it has ended, and #t otherwise.
(def console-feed!
  (fn (_ m c hold)
    (def ready (guard (e ()) (Sys poll (list (pair 0 (list (lit in)))) 0)))
    (if (null? ready) #t
      ((fn (_ bytes)
         (if (null? bytes) (lit eof)
           ((fn (_ r) (if (null? r) #t r)) (%take m c bytes hold))))
       (Sys fd-read 0 256)))))

(provide altaid/console console-open console-close console-terminal? console-drain! console-feed!)
