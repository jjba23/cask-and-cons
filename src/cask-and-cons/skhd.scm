;; Declarative global macOS hotkeys, served by skhd.
;;
;; `skhd-bindings' is plain data: a list of (KEYS COMMAND) pairs that get
;; serialized into ~/.config/skhd/skhdrc.  skhd needs Accessibility
;; permission (System Settings > Privacy & Security) on first start.
;;
;; Note: these are global, so they shadow the same chords inside every app
;; (e.g. Cmd+T for "new tab").

(define-module (cask-and-cons skhd)
  #:declarative? #f
  #:use-module (srfi srfi-1)
  #:use-module (cask-and-cons prelude)
  #:use-module (cask-and-cons user-settings)
  #:export (skhd-bindings skhd-config install-skhd-config
                          skhd-config-dir skhd-filename))

(define skhd-bindings
  (make-parameter
   ;; Command plays the part of niri's Mod key (heks-linux, its Emacs layout);
   ;; the comment on each row is the heks verb it matches.  What is left unbound
   ;; and why is in docs/keybindings.org.
   '(("cmd - return" "open -a kitty")   ; terminal (Mod+Return)
     ("cmd - 0x2C" "open -a Raycast")   ; launcher (Mod+/)
     ("cmd - t" "open -a kitty")        ; terminal (Mod+t)
     ("cmd - e" "/opt/homebrew/bin/emacsclient -c -n -a ''") ; Emacs frame
     ;; Mod+Shift+E: an Emacs client in a terminal.
     ("cmd + shift - e"
      "open -na kitty --args /opt/homebrew/bin/emacsclient -t -a emacs")
     ;; Mod+Shift+T: an Eshell window.
     ("cmd + shift - t"
      "/opt/homebrew/bin/emacsclient -c -n -a '' -e '(eshell t)'")
     ;; Mod+D: the file manager (Cmd+B is "focus left" in OmniWM, as in niri).
     ("cmd - d" "open -a Finder ~"))))

(define skhd-config-dir
  (make-parameter (format #f "~a/.config/skhd"
                          (or (getenv "HOME") "/tmp"))))

(define skhd-filename
  (make-parameter "skhdrc"))

(define (skhd-config)
  (string-append
   "# auto-generated file! Regenerate with `maak install-skhd`.\n"
   "# Source of truth: src/cask-and-cons/skhd.scm\n\n"
   (string-join (map (lambda (b)
                       (format #f "~a : ~a" (first b) (second b)))
                     (skhd-bindings))
                "\n")
   "\n"))

(define (install-skhd-config)
  (log-info "Installing skhd configuration")
  (load-local-overrides '(cask-and-cons skhd) 'skhd-settings)
  (install-config-file! #:name (skhd-filename)
                        #:dir (skhd-config-dir)
                        #:contents (skhd-config))
  ;; Pick up the new config if the service is already running.
  (when (zero? (system* "which" "skhd"))
    (system* "skhd" "--reload"))
  (log-success "Installed skhd configuration"))
