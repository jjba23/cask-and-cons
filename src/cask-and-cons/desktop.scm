;;; cask-and-cons

;;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; SPDX-License-Identifier: MIT

;;; Commentary:
;;;
;;; The parts of the desktop that live outside the `defaults' database: the Dock
;;; tiles, the login items, and Touch ID for sudo.
;;;
;;; - The Dock tiles (`persistent-apps') are binary bookmarks, so `macos.scm'
;;;   cannot declare them.  `dockutil' reads and writes them, and this module
;;;   keeps two lists: `dock-apps' and `dock-folders'.  The Dock is rewritten only
;;;   when the live tiles differ from the lists, so a run that finds them equal
;;;   does not restart it.
;;; - Login items are the apps that start with the session.  They are read and
;;;   added through System Events, which asks for Automation permission once.
;;;   Only missing ones are added; items that are not declared (a helper an app
;;;   put there itself) are left alone.
;;; - Touch ID for sudo is `pam_tid' in /etc/pam.d/sudo_local, which survives
;;;   macOS updates, unlike /etc/pam.d/sudo.  Writing it needs sudo, so it is only
;;;   attempted from a terminal that can ask for the password.
;;;
;;; Overrides: $XDG_CONFIG_HOME/cask-and-cons/desktop-settings.scm.

;;; Code:

(define-module (cask-and-cons desktop)
  #:declarative? #f
  #:use-module (srfi srfi-1)
  #:use-module (ice-9 popen)
  #:use-module (ice-9 rdelim)
  #:use-module (ice-9 textual-ports)
  #:use-module (cask-and-cons prelude)
  #:export (dock-apps dock-folders login-items dock-current login-items-current
                      touch-id-enabled? desktop-missing install-dock
                      install-login-items install-touch-id))

;;; The apps pinned to the Dock, left to right, as absolute paths.
(define dock-apps
  (make-parameter '("/Applications/Microsoft Edge.app"
                    "/System/Applications/Apps.app"
                    "/Applications/Microsoft Teams.app"
                    "/System/Applications/System Settings.app"
                    "/Applications/Signal.app"
                    "/Applications/1Password.app"
                    "/System/Applications/Utilities/Activity Monitor.app"
                    "/System/Applications/Photo Booth.app"
                    "/Applications/kitty.app"
                    "/Applications/Bruno.app"
                    "/Applications/Emacs Client.app"
                    "/System/Applications/Calculator.app")))

;;; The folders after the divider.  A leading ~ is the home directory.
(define dock-folders
  (make-parameter '("~/Downloads" "/Applications")))

;;; The apps that open at login.
(define login-items
  (make-parameter '("/Applications/Ice.app"
                    "/Applications/Raycast.app"
                    "/Applications/Caffeine.app"
                    "/Applications/Podman Desktop.app")))

(define (home)
  (or (getenv "HOME") "/tmp"))

(define (expand path)
  (if (string-prefix? "~/" path)
    (string-append (home) (substring path 1))
    path))

(define (command-lines program . args)
  "Run @var{program} with @var{args}; return its stdout lines, or '() when it
cannot be run."
  (catch #t
         (lambda ()
           (let* ((port (apply open-pipe* OPEN_READ program args))
                  (lines (let loop ((acc '()))
                           (let ((line (read-line port)))
                             (if (eof-object? line)
                               (reverse acc)
                               (loop (cons line acc)))))))
             (close-pipe port)
             lines))
         (lambda _ '())))

(define (url-decode text)
  "Return @var{text} with its %XX escapes decoded."
  (let loop ((chars (string->list text)) (out '()))
    (cond
      [(null? chars) (list->string (reverse out))]
      [(and (char=? (car chars) #\%) (>= (length chars) 3)
         (string->number (list->string (list (cadr chars) (caddr chars))) 16))
       => (lambda (code)
            (loop (cdddr chars) (cons (integer->char code) out)))]
      [else (loop (cdr chars) (cons (car chars) out))])))

(define (dockutil-path url)
  "Return the path a dockutil @code{file://} URL names, without a trailing slash."
  (let* ((path (url-decode (string-drop url (string-length "file://"))))
         (len (string-length path)))
    (if (and (> len 1) (char=? (string-ref path (- len 1)) #\/))
      (substring path 0 (- len 1))
      path)))

(define (dock-current)
  "Return the live Dock as (APPS . FOLDERS), both lists of absolute paths."
  (let loop ((lines (command-lines "dockutil" "--list")) (apps '()) (folders '()))
    (if (null? lines)
      (cons (reverse apps) (reverse folders))
      (let ((fields (string-split (car lines) #\tab)))
        (if (< (length fields) 3)
          (loop (cdr lines) apps folders)
          (let ((path (dockutil-path (second fields)))
                (section (third fields)))
            (cond
              [(string=? section "persistentApps")
               (loop (cdr lines) (cons path apps) folders)]
              [(string=? section "persistentOthers")
               (loop (cdr lines) apps (cons path folders))]
              [else (loop (cdr lines) apps folders)])))))))

(define (dock-declared)
  (cons (dock-apps) (map expand (dock-folders))))

(define (login-items-current)
  "Return the paths of the login items the session has now."
  (let ((out (command-lines
              "osascript" "-e"
              "tell application \"System Events\" to get the path of every login item")))
    (if (null? out)
      '()
      (map string-trim-both (string-split (car out) #\,)))))

(define (touch-id-enabled?)
  "Return #t when sudo accepts Touch ID."
  (and (file-exists? "/etc/pam.d/sudo_local")
    (let ((text (call-with-input-file "/etc/pam.d/sudo_local" get-string-all)))
      (any (lambda (line)
             (let ((words (string-tokenize line)))
               (and (>= (length words) 3)
                 (string=? (first words) "auth")
                 (string=? (third words) "pam_tid.so"))))
           (string-split text #\newline)))))

(define (desktop-missing)
  "Return how this machine differs from the Dock, login items and Touch ID
declared here, as a list of strings; the empty list means it matches."
  (load-local-overrides '(cask-and-cons desktop) 'desktop-settings)
  (let* ((dock (dock-current))
         (declared (dock-declared))
         (have (login-items-current)))
    (append (if (equal? dock declared)
              '()
              '("Dock tiles differ"))
            (filter-map (lambda (item)
                          (and (not (member item have))
                            (string-append "login item " (basename item))))
                        (login-items))
            (if (touch-id-enabled?)
              '()
              '("Touch ID for sudo")))))

(define (install-dock)
  "Make the Dock hold exactly the declared apps and folders, in order."
  (log-info "Installing the Dock")
  (load-local-overrides '(cask-and-cons desktop) 'desktop-settings)
  (cond
    [(not (zero? (system* "which" "dockutil")))
     (log-warning "dockutil not found (install-brew installs it); skipping the Dock")]
    [(equal? (dock-current) (dock-declared))
     (log-success "The Dock already matches")]
    [else
      (system* "dockutil" "--remove" "all" "--no-restart")
      (for-each (lambda (app)
                  (if (file-exists? app)
                    (system* "dockutil" "--add" app "--no-restart")
                    (log-warning "Not in the Dock, not installed: ~a" app)))
                (dock-apps))
      (for-each (lambda (folder)
                  (system* "dockutil" "--add" folder "--section" "others"
                           "--no-restart"))
                (map expand (dock-folders)))
      (system* "killall" "Dock")
      (log-success "Installed the Dock")]))

(define (install-login-items)
  "Add the declared apps that are not login items yet."
  (log-info "Installing login items")
  (load-local-overrides '(cask-and-cons desktop) 'desktop-settings)
  (let ((have (login-items-current)))
    (for-each
     (lambda (item)
       (cond
         [(member item have) #t]
         [(not (file-exists? item))
          (log-warning "Not a login item, not installed: ~a" item)]
         [else
           (log-info "Adding login item ~a" (basename item))
           (system* "osascript" "-e"
                    (string-append
                     "tell application \"System Events\" to make login item at end "
                     "with properties {path:\"" item "\", hidden:false}"))]))
     (login-items)))
  (log-success "Installed login items"))

(define (install-touch-id)
  "Enable Touch ID for sudo, asking for the password once if need be."
  (log-info "Installing Touch ID for sudo")
  (cond
    [(touch-id-enabled?) (log-success "Touch ID for sudo is already on")]
    [(not (isatty? (current-input-port)))
     (log-warning "Touch ID for sudo needs a terminal to ask for the password; skipping")]
    [else
      (if (zero? (system* "sudo" "sh" "-c"
                          (string-append
                           "printf '# sudo_local: written by cask-and-cons\\n"
                           "auth       sufficient     pam_tid.so\\n' "
                           "> /etc/pam.d/sudo_local")))
        (log-success "Touch ID for sudo is on")
        (log-warning "Could not write /etc/pam.d/sudo_local"))]))
