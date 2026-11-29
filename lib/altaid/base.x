; # x-altaid -- the Altaid 8800 on x-lang
;
; ## altaid/base.x -- everything the bundle provides, in one import
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)

(import x/sys/opts)
(import x/sys/posix)
(import altaid/machine machine-make machine-rom machine-reset! machine-jit! machine-run! machine-step! machine-send! machine-sending machine-take! machine-press! machine-key-down? machine-tick machine-hz machine-reg machine-halted? machine-read machine-panel machine-mapping machine-trace-line)
(import altaid/console console-open console-close console-terminal? console-drain! console-feed!)
(import altaid/panel panel-make panel-draw! panel-key-at panel-width panel-height)
(import altaid/screen screen-make screen-feed! screen-draw! screen-touch! screen-key screen-width screen-height screen-cols screen-rows)
(import altaid/window window-front window-open window-close window-feed! window-turn!)
(import altaid/cli altaid-main altaid-options altaid-settings altaid-version)
