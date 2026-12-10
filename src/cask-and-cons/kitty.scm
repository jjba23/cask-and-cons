;;; cask-and-cons

;;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; SPDX-License-Identifier: MIT

;;; Commentary:
;;;
;;; Renders ~/.config/kitty/kitty.conf, the configuration of Kitty, the terminal
;;; that replaced iTerm2.  It is the macOS half of (heks-linux kitty): the same
;;; settings, the same colours from the same palettes, and the same keyboard.
;;;
;;; The colours come from `global-theme' and the font from `font-mono' (see
;;; (cask-and-cons user-settings)), so the terminal and Emacs agree.  What the
;;; iTerm2 profile had are values here too: Option as Meta
;;; (`macos_option_as_alt'), 100k lines of scrollback, transparency and blur.
;;;
;;; The keyboard is Heks' choice, for Heks' reason: Kitty cannot hand a chord it
;;; claimed back to the program in the foreground, so no bare Emacs or readline
;;; chord (C-a, C-e, C-k, C-y, M-w, C-x ...) is claimed.  The terminal's own
;;; commands live behind one modal prefix shaped like C-x - `ctrl+shift+x' - with
;;; Emacs' second keys: t a tab, 2 and 3 the splits, o another window, 0 and 1
;;; close windows, k a tab.  macOS' own Cmd chords (Cmd+T, Cmd+C ...) are Kitty's
;;; defaults and are left alone.  Kitty reloads on ctrl+cmd+, so no restart is
;;; needed; `install-kitty-config' also signals a running Kitty.

;;; Code:

(define-module (cask-and-cons kitty)
  #:declarative? #f
  #:use-module (cask-and-cons prelude)
  #:use-module (cask-and-cons user-settings)
  #:use-module (ice-9 format)
  #:use-module (srfi srfi-1)
  #:export (kitty-config-dir kitty-config-filename kitty-font-size
                             kitty-window-padding kitty-scrollback-lines
                             kitty-shell kitty-window-opacity kitty-window-blur
                             kitty-tab-bar? kitty-emacs-mode kitty-emacs-prefix
                             kitty-emacs-mode-timeout kitty-settings
                             kitty-colors kitty-emacs-keys kitty-key-lines
                             kitty-config install-kitty-config))

(define kitty-config-dir
  (make-parameter (format #f "~a/.config/kitty" (or (getenv "HOME") "/tmp"))))

(define kitty-config-filename
  (make-parameter "kitty.conf"))

(define kitty-font-size
  (make-parameter 12))

;;; Pixels, on every side.
(define kitty-window-padding
  (make-parameter 16))

(define kitty-scrollback-lines
  (make-parameter 100000))

;;; The shell a window opens, as an absolute path; #f leaves Kitty's own
;;; login-shell default.
(define kitty-shell
  (make-parameter (getenv "SHELL")))

;;; 1.0 is opaque.
(define kitty-window-opacity
  (make-parameter 0.88))

;;; Blur radius behind a translucent window (macOS), 0 for none.
(define kitty-window-blur
  (make-parameter 20))

;;; Off, as in Heks: a row of chrome above a terminal is a row too many.  The
;;; tab chords of the Emacs layer work either way.
(define kitty-tab-bar?
  (make-parameter #f))

(define kitty-emacs-mode
  (make-parameter "emacs"))

;;; C-x, one modifier up, so Emacs inside Kitty keeps its own C-x.
(define kitty-emacs-prefix
  (make-parameter "ctrl+shift+x"))

;;; Seconds the layer waits for its second key before giving up.
(define kitty-emacs-mode-timeout
  (make-parameter 4))

;;; Fallback ANSI colours (normal, then bright) for themes without hand-tuned
;;; ones in the palette.
(define default-dark-ansi
  '("#000000" "#cd3131" "#0dbc79" "#e5e510" "#2472c8" "#bc3fbc" "#11a8cd" "#e5e5e5"
    "#666666" "#f14c4c" "#23d18b" "#f5f543" "#3b8eea" "#d670d6" "#29b8db" "#ffffff"))

(define default-light-ansi
  '("#000000" "#a60000" "#006800" "#6f5500" "#0031a9" "#721045" "#005e8b" "#a6a6a6"
    "#595959" "#d00000" "#008900" "#808000" "#0000ff" "#dd22dd" "#008899" "#ffffff"))

(define (kitty-ansi-colors theme palette)
  "Return the 16 ANSI colours of @var{theme} as hex strings."
  (let ((ansi (assoc "ansi" palette))
        (brights (assoc "brights" palette)))
    (cond [(and ansi brights) (append (cdr ansi) (cdr brights))]
          [(theme-dark? theme) default-dark-ansi]
          [else default-light-ansi])))

(define (kitty-settings)
  "Return the settings Kitty receives, as an association list of key and value."
  (append `((font_family unquote (font-mono))
            (font_size unquote (kitty-font-size))
            (window_padding_width unquote (kitty-window-padding))
            (background_opacity unquote (kitty-window-opacity))
            (background_blur unquote (kitty-window-blur))
            (scrollback_lines unquote (kitty-scrollback-lines))
            (cursor_shape . "block")
            (enable_audio_bell . "no")
            (confirm_os_window_close . 0)
            ;; Option is Meta, as iTerm2's "Esc+" was; the same on both
            ;; Options, so M-x works from either hand.
            (macos_option_as_alt . "yes")
            (macos_quit_when_last_window_closed . "yes")
            ;; Clicking a window is not a paste confirmation.
            (paste_actions . "no-op"))
          (if (kitty-shell)
            (list (cons 'shell (kitty-shell)))
            '())
          (if (kitty-tab-bar?)
            '()
            (list (cons 'tab_bar_style "hidden")))))

(define (hex->rgb hex)
  (map (lambda (i) (string->number (substring hex i (+ i 2)) 16)) '(1 3 5)))

(define (mix-hex from to weight)
  "Return the colour @var{weight} (0-1) of the way from @var{from} to @var{to}."
  (apply format #f "#~2,'0x~2,'0x~2,'0x"
         (map (lambda (a b) (inexact->exact (round (+ a (* weight (- b a))))))
              (hex->rgb from) (hex->rgb to))))

;;; The palettes' own selection colour is an elevation tone, a shade from the
;;; background, and as a selection it reads as a smudge.  The band is mixed from
;;; the background toward the text instead, which every palette guarantees to
;;; contrast with its background; the text stays as it is on top of it.
(define selection-tint 0.35)

(define (kitty-colors)
  "Return the colours of @code{global-theme}, as an association list."
  (let* ((theme (global-theme))
         (palette (theme-palette theme))
         (ref (lambda (key) (assoc-ref palette key))))
    (append `((foreground unquote (ref "foreground"))
              (background unquote (ref "background"))
              (cursor unquote (ref "cursor_bg"))
              (cursor_text_color unquote (ref "cursor_fg"))
              (selection_foreground unquote (ref "foreground"))
              (selection_background unquote (mix-hex (ref "background")
                                                     (ref "foreground")
                                                     selection-tint)))
            (map (lambda (hex i) (cons (format #f "color~a" i) hex))
                 (kitty-ansi-colors theme palette)
                 (iota 16)))))

(define (kitty-emacs-keys)
  "Return the second keys of the Emacs layer, as (KEY . ACTION) pairs."
  '(("t" . "new_tab")
    ("2" . "launch --location=hsplit")
    ("3" . "launch --location=vsplit")
    ("o" . "next_window")
    ("0" . "close_window")
    ("1" . "close_other_windows_in_tab")
    ("b" . "next_tab")
    ("k" . "close_tab")
    ("[" . "scroll_page_up")
    ("]" . "scroll_page_down")
    ("=" . "change_font_size all +2.0")
    ("shift+equal" . "change_font_size all +2.0")
    ("-" . "change_font_size all -2.0")
    ("ctrl+0" . "change_font_size all 0")))

(define (kitty-key-lines)
  "Return the @code{map} lines of the Emacs layer.

The opening line makes the layer one-shot, like Emacs' C-x: a bound key ends it
and so does an unknown one, and an abandoned prefix times out.  Only values
every Kitty with modes parses are used: one it does not know drops the whole
line, and the layer with it."
  (cons (format #f "map --new-mode ~a --on-unknown=end --on-action=end --timeout ~a ~a"
                (kitty-emacs-mode) (kitty-emacs-mode-timeout) (kitty-emacs-prefix))
        (map (lambda (entry)
               (format #f "map --mode ~a ~a ~a"
                       (kitty-emacs-mode) (car entry) (cdr entry)))
             (kitty-emacs-keys))))

(define (banner title)
  (string-append "# ===== " title " "
                 (make-string (max 3 (- 74 8 (string-length title))) #\=) "\n"))

(define (kitty-config)
  "Return the whole kitty.conf as the text Kitty loads."
  (string-append
   "# auto-generated file! Regenerate with `maak install-kitty'.\n"
   "# Source of truth: src/cask-and-cons/kitty.scm\n"
   "#\n"
   "# No bare Emacs chord is claimed here; the terminal's commands live behind\n"
   "# ctrl+shift+x, shaped like C-x.\n\n"
   (banner "settings")
   (mk-kv-conf-lines (kitty-settings) #:template spaced-conf-pair)
   "\n" (banner "colours")
   (mk-kv-conf-lines (kitty-colors) #:template spaced-conf-pair)
   "\n" (banner "keyboard: the Emacs layer")
   (mk-lines (kitty-key-lines))))

(define (install-kitty-config)
  "Write kitty.conf, and tell a running Kitty to reload it.

A machine-specific override may live in
@file{$XDG_CONFIG_HOME/cask-and-cons/kitty-settings.scm}."
  (log-info "Installing Kitty configuration")
  (load-local-overrides '(cask-and-cons kitty) 'kitty-settings)
  (system* "mkdir" "-p" (kitty-config-dir))
  (install-config-file! #:name (kitty-config-filename)
                        #:dir (kitty-config-dir)
                        #:contents (kitty-config))
  ;; SIGUSR1 is Kitty's "reload the configuration".
  (system* "pkill" "-USR1" "-x" "kitty")
  (log-success "Installed Kitty configuration"))
