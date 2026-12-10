;;; cask-and-cons

;;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; SPDX-License-Identifier: MIT

;;; Per-user, per-machine settings shared across cask-and-cons modules.
;;;
;;; Every setting is a Guile parameter, as in heks-linux's user-settings: call
;;; it to read it, and a machine changes it from
;;; $XDG_CONFIG_HOME/cask-and-cons/local-settings.scm (default
;;; ~/.config/cask-and-cons/local-settings.scm) with one line each:
;;;
;;;   (global-theme 'modus-vivendi-tinted)
;;;   (font-mono "Iosevka Term")
;;;   (font-mono-postscript-name "IosevkaTerm-Regular")
;;;
;;; The file is loaded into this module, so every setting and every helper below
;;; is in scope, and it is read at the end of this module's own load - before
;;; any consumer reads a value.  Per-module files
;;; (<module>-settings.scm, see `load-local-overrides' in `cask-and-cons
;;; prelude') still exist for what only one module owns.
;;;
;;; `local-settings-file' answers where the file is, and `maak settings' prints
;;; every setting with the value this machine ends up with.

(define-module (cask-and-cons user-settings)
  #:declarative? #f
  #:use-module (cask-and-cons prelude)
  #:use-module (srfi srfi-1)
  #:export (notes-directory emacs-clone-dir caps-lock-to-control?
                            iso-backtick-swap? repositories global-theme theme-names
                            theme-emacs-theme theme-dark? theme-palette
                            font-sans font-serif font-mono font-casks
                            font-mono-postscript-name
                            settings settings-report local-settings-file))

;;; The one place that picks the typefaces: sans, serif and monospace.  Emacs and
;;; Kitty follow these, and `font-casks' (installed by the Homebrew module)
;;; guarantees they are present.
(define font-sans (make-parameter "Work Sans"))
(define font-serif (make-parameter "Source Serif 4"))
(define font-mono (make-parameter "JuliaMono"))

;;; The PostScript name of the regular weight of `font-mono', for the macOS
;;; defaults that take that rather than the family name.
(define font-mono-postscript-name (make-parameter "JuliaMono-Regular"))

;;; The Homebrew casks that provide the three families above.
(define font-casks
  (make-parameter '("font-work-sans" "font-source-serif-4" "font-juliamono")))

;;; The one place that picks the colour scheme: a name from `theme-names'.
;;; Emacs and Kitty both follow it.  Change it here to retheme every consumer.
(define global-theme (make-parameter 'modus-operandi-tinted))

;;; The palettes come from heks-linux (codeberg.org/jjba23/heks-linux), so a
;;; theme looks the same on both systems.  Each row is
;;; (name emacs-theme dark? text background primary selection)
;;; where `name' is what `global-theme' takes and `emacs-theme' is the theme
;;; Heks Emacs loads for it (a few palettes borrow a close Emacs theme).
(define theme-definitions
  '((ef-melissa-light ef-melissa-light #f "#484431" "#fff6d8" "#efbf00" "#f5e9cb")
    (ef-dream ef-dream #t "#efd5c5" "#232025" "#675072" "#322f34")
    (ef-bio ef-bio #t "#dfefe6" "#111111" "#00552f" "#222522")
    (ef-cyprus ef-cyprus #f "#242521" "#fcf7ef" "#b3d19d" "#f0ece0")
    (ef-autumn ef-autumn #t "#dfcdcb" "#26211d" "#7a3b23" "#36322f")
    (ef-day ef-day #f "#3b3b3b" "#fefcf4" "#c06000" "#f4f0e0")
    (ef-kassio ef-kassio #f "#203235" "#f4f9fa" "#007a9a" "#e5eff1")
    (solarized-light solarized-light #f "#142a31" "#fdf6e3" "#f9a25a" "#eee8d5")
    (heavy-metal ef-tritanopia-dark #t "#ffe6d6" "#111111" "#b02930" "#222522")
    (everforest-dark everforest-hard-dark #t "#d3c6aa" "#272e33" "#a7c080" "#1e2326")
    (everforest-light everforest-hard-light #f "#272e33" "#fffbef" "#a7c080" "#eeeade")
    (gruvbox-dark gruvbox-dark-hard #t "#ebdbb2" "#1d2021" "#fe8019" "#282828")
    (gruvbox-light gruvbox-light-hard #f "#1d2021" "#ebdbb2" "#d65d0e" "#fbf1c7")
    (dracula dracula #t "#f8f8f2" "#282a36" "#bd93f9" "#44475a")
    (catppuccin-latte catppuccin-latte #f "#4c4f69" "#eff1f5" "#8839ef" "#e6e9ef")
    (catppuccin-mocha catppuccin-mocha #t "#cdd6f4" "#1e1e2e" "#cba6f7" "#181825")
    (modus-vivendi modus-vivendi #t "#ffffff" "#000000" "#feacd0" "#1e1e1e")
    (modus-operandi modus-operandi #f "#000000" "#ffffff" "#000000" "#bcbcbc")
    (modus-vivendi-tinted modus-vivendi-tinted #t "#ffffff" "#1d2021" "#feacd0" "#282a2b")
    (modus-operandi-tinted modus-operandi-tinted #f "#000000" "#fbf7ee" "#feacd0" "#f3ede2")
    (modus-vivendi-deuteranopia modus-vivendi-deuteranopia
                                #t "#ffffff" "#000000" "#6495ed" "#1e1e1e")
    (modus-operandi-deuteranopia modus-operandi-deuteranopia
                                 #f "#000000" "#ffffff" "#0031a9" "#cbcbcb")
    (modus-vivendi-tritanopia modus-vivendi-tritanopia
                              #t "#ffffff" "#000000" "#00bcff" "#1e1e1e")
    (modus-operandi-tritanopia modus-operandi-tritanopia
                               #f "#000000" "#ffffff" "#005f88" "#cbcbcb")
    (kaolin-dark kaolin-dark #t "#e6e6e8" "#18181B" "#80bcb6" "#222225")
    (doom-tomorrow-night doom-tomorrow-night #t "#c5c8c6" "#1d1f21" "#de935f" "#161719")
    (doom-molokai doom-molokai #t "#dfdfdf" "#1c1e1f" "#fd971f" "#222323")
    (doom-one doom-one #t "#dfdfdf" "#282c34" "#c678dd" "#21242b")
    (doom-one-light doom-one-light #f "#383a42" "#fafafa" "#b751b6" "#f0f0f0")
    (solarized-dark solarized-dark #t "#839496" "#002b36" "#268bd2" "#073642")
    (nord nord #t "#eceff4" "#2e3440" "#88c0d0" "#3b4252")
    (tokyo-night tokyo-night #t "#c0caf5" "#1a1b26" "#7aa2f7" "#24283b")
    (rose-pine-moon rose-pine-moon #t "#e0def4" "#232136" "#ea9a97" "#2a283e")
    (rose-pine-dawn rose-pine-dawn #f "#575279" "#faf4ed" "#d7827e" "#fffaf3")
    (kanagawa kanagawa #t "#dcd7ba" "#1f1f28" "#7e9cd8" "#2a2a37")
    (ayu-dark ayu-dark #t "#e6e1cf" "#0f1419" "#ff9940" "#131721")
    (ayu-mirage ayu-grey #t "#cbccc6" "#212733" "#ffae57" "#242936")
    (ayu-light ayu-light #f "#5a6c75" "#fafafa" "#ff9940" "#f3f3f3")
    (golden-gate-light modus-operandi #f "#1d1d1f" "#f5f5f7" "#007aff" "#e5e5ea")
    (golden-gate-dark modus-vivendi #t "#f5f5f7" "#1e1e1e" "#0a84ff" "#2c2c2e")))

;;; Optional hand-tuned ANSI colours, for themes where the terminal should not
;;; fall back on the defaults.
(define theme-ansi-overrides
  '((modus-operandi ("ansi" "#000000" "#a60000" "#006800" "#6f5500"
                     "#0031a9" "#721045" "#005e8b" "#a6a6a6")
                    ("brights" "#595959" "#d00000" "#008900" "#808000"
                     "#0000ff" "#dd22dd" "#008899" "#ffffff"))))

(define (theme-names)
  "Return every supported theme name."
  (map car theme-definitions))

(define (theme-definition name)
  (or (assq-ref theme-definitions name)
    (error "Unknown theme:" name (theme-names))))

(define (theme-emacs-theme name)
  "Return the Emacs theme symbol Heks Emacs should load for @var{name}."
  (car (theme-definition name)))

(define (theme-dark? name)
  "Return #t when theme @var{name} is dark."
  (cadr (theme-definition name)))

(define (theme-palette name)
  "Return the terminal colours of theme @var{name} as an association list."
  (let* ((d (cddr (theme-definition name)))
         (text (list-ref d 0))
         (bg (list-ref d 1))
         (primary (list-ref d 2))
         (selection (list-ref d 3)))
    (append `(("foreground" unquote text)
              ("background" unquote bg)
              ("cursor_bg" unquote primary)
              ("cursor_fg" unquote bg)
              ("selection_fg" unquote text)
              ("selection_bg" unquote selection))
            (or (assq-ref theme-ansi-overrides name) '()))))

;;; Caps Lock acts as Control, as on heks-linux (`heks-linux-caps-to-ctrl?');
;;; installed as a login agent by `maak install-launchd'.
(define caps-lock-to-control? (make-parameter #t))

;;; ISO keyboards: swap the backtick and the section-sign key, which the layout
;;; puts in the opposite places to an ANSI one.
(define iso-backtick-swap? (make-parameter #f))

;;; Where the notes live.  One place for every consumer: the Emacs bridge sets
;;; heks/notes-dir to it and the ZSH config exports it as $NOTES_DIR for the
;;; `n' command.  $HOME is understood by both (the Emacs side turns it into ~).
(define notes-directory (make-parameter "$HOME/Hacking/private-notes"))

;;; Where Heks Emacs is checked out; the bridge hands it to Emacs.
(define emacs-clone-dir (make-parameter "~/Hacking/heks-emacs"))

;;; The repositories a machine keeps, as (DIRECTORY . URL); `maak install-repos'
;;; clones the missing ones and `maak check' reports them.  Add private or work
;;; ones in local-settings.scm with
;;; (repositories (append (repositories) '(("~/Work/x" . "git@..."))))
(define repositories
  (make-parameter
   '(("~/Hacking/cask-and-cons" . "https://github.com/jjba23/cask-and-cons.git")
     ("~/Hacking/heks-emacs" . "https://github.com/jjba23/heks-emacs.git")
     ("~/Hacking/private-notes" . "https://github.com/jjba23/private-notes.git")
     ("~/Hacking/scriba" . "https://github.com/jjba23/scriba.git")
     ("~/Hacking/sift" . "https://github.com/jjba23/sift.git")
     ("~/Hacking/navigisto" . "https://github.com/jjba23/navigisto.git")
     ("~/Hacking/work-atlas" . "https://github.com/jjba23/work-atlas.git")
     ("~/Hacking/guile-documenta" . "https://github.com/jjba23/guile-dokgen.git"))))

;;; --- Introspection ---

;;; Every setting, as (NAME . PARAMETER), in the order they are documented here.
(define settings
  (list (cons 'global-theme global-theme)
        (cons 'font-sans font-sans)
        (cons 'font-serif font-serif)
        (cons 'font-mono font-mono)
        (cons 'font-mono-postscript-name font-mono-postscript-name)
        (cons 'font-casks font-casks)
        (cons 'notes-directory notes-directory)
        (cons 'emacs-clone-dir emacs-clone-dir)
        (cons 'caps-lock-to-control? caps-lock-to-control?)
        (cons 'iso-backtick-swap? iso-backtick-swap?)
        (cons 'repositories repositories)))

(define (local-settings-file)
  "Return the path of this machine's @file{local-settings.scm}."
  (let ((xdg (getenv "XDG_CONFIG_HOME")))
    (format #f "~a/cask-and-cons/local-settings.scm"
            (if (and xdg (not (string=? xdg "")))
              xdg
              (format #f "~a/.config" (or (getenv "HOME") "/tmp"))))))

(define (settings-report)
  "Return one line per setting with the value this machine ends up with."
  (string-append
   (format #f "local settings file: ~a (~a)\n" (local-settings-file)
           (if (file-exists? (local-settings-file)) "present" "absent"))
   (string-concatenate
    (map (lambda (s) (format #f "~a = ~s\n" (car s) ((cdr s)))) settings))))

;;; Last, so everything above is in scope for the file, and every consumer sees
;;; the result.
(load-local-overrides '(cask-and-cons user-settings) 'local-settings)
