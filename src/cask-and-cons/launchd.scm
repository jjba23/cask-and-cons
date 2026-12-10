;;; cask-and-cons

;;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; SPDX-License-Identifier: MIT

;;; Commentary:
;;;
;;; The user launchd agents this repository owns that are not tied to one
;;; module's data: the skhd hotkey daemon, and the keyboard map.
;;;
;;; skhd's own `skhd --install-service' writes a plist that freezes the PATH of
;;; the shell it ran in, node version and all, and nothing regenerates it.  The
;;; agent here carries a short, stable PATH instead.
;;;
;;; The keyboard map is `hidutil', run at every login, so it needs no app and no
;;; per-keyboard System Settings click: Caps Lock becomes Control (as on
;;; heks-linux's `heks-linux-caps-to-ctrl?'), and on an ISO keyboard the backtick
;;; and the section-sign keys swap places.

;;; Code:

(define-module (cask-and-cons launchd)
  #:declarative? #f
  #:use-module (srfi srfi-1)
  #:use-module (ice-9 format)
  #:use-module (cask-and-cons prelude)
  #:use-module (cask-and-cons user-settings)
  #:export (launchd-agents-dir launchd-plist hid-key-mapping hid-mapping-json
                               skhd-agent keymap-agent launchd-agents
                               install-launchd-agents))

(define launchd-agents-dir
  (make-parameter (format #f "~a/Library/LaunchAgents" (or (getenv "HOME") "/tmp"))))

(define (xml-escape text)
  "Return @var{text} safe inside a plist @code{<string>}."
  (string-concatenate (map (lambda (c)
                             (case c
                               [(#\&) "&amp;"]
                               [(#\<) "&lt;"]
                               [(#\>) "&gt;"]
                               [else (string c)]))
                           (string->list text))))

(define* (launchd-plist label arguments #:key (run-at-load? #t) (keep-alive? #f)
                        (path #f)
                        (log #f))
  "Return the plist of a user agent named @var{label} that runs @var{arguments}.

@var{keep-alive?} restarts it when it crashes or exits with an error; @var{path}
is its PATH; @var{log} is where its output goes."
  (string-append
   "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
   "<!-- auto-generated file! Regenerate with `maak install-launchd`. -->\n"
   "<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" "
   "\"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n"
   "<plist version=\"1.0\"><dict>\n"
   "  <key>Label</key><string>" label "</string>\n"
   "  <key>ProgramArguments</key><array>\n"
   (string-concatenate (map (lambda (a)
                              (string-append "    <string>" (xml-escape a)
                                             "</string>\n"))
                            arguments))
   "  </array>\n"
   (if run-at-load? "  <key>RunAtLoad</key><true/>\n" "")
   (if keep-alive?
     (string-append "  <key>KeepAlive</key><dict>\n"
                    "    <key>SuccessfulExit</key><false/>\n"
                    "    <key>Crashed</key><true/>\n" "  </dict>\n")
     "")
   (if path
     (string-append "  <key>EnvironmentVariables</key><dict>\n"
                    "    <key>PATH</key><string>" (xml-escape path) "</string>\n"
                    "  </dict>\n")
     "")
   (if log
     (string-append "  <key>StandardOutPath</key><string>" log "</string>\n"
                    "  <key>StandardErrorPath</key><string>" log "</string>\n")
     "")
   "</dict></plist>\n"))

(define (home)
  (or (getenv "HOME") "/tmp"))

;;; --- skhd ---

(define skhd-agent-label
  ;; The label skhd's own installer uses, so this replaces that plist rather
  ;; than running beside it.
  "com.koekeishiya.skhd")

(define (skhd-agent)
  "Return the (LABEL . PLIST) of the skhd agent."
  (cons skhd-agent-label
        (launchd-plist skhd-agent-label '("/opt/homebrew/bin/skhd")
                       #:keep-alive? #t
                       #:path (string-append (home) "/.nix-profile/bin:"
                                             "/opt/homebrew/bin:/opt/homebrew/sbin:"
                                             "/usr/local/bin:/usr/bin:/bin:"
                                             "/usr/sbin:/sbin")
                       #:log (string-append (home) "/Library/Logs/skhd.log"))))

;;; --- keyboard map ---

(define caps-lock #x700000039)
(define left-control #x7000000E0)
(define iso-backtick #x700000035)
(define iso-section #x700000064)

(define (hid-key-mapping)
  "Return the (FROM . TO) HID usages the keyboard map applies, as numbers."
  (append (if (caps-lock-to-control?)
            (list (cons caps-lock left-control))
            '())
          (if (iso-backtick-swap?)
            (list (cons iso-backtick iso-section) (cons iso-section iso-backtick))
            '())))

(define (hid-mapping-json)
  "Return the JSON @command{hidutil property --set} takes for the map."
  (string-append "{\"UserKeyMapping\":["
                 (string-join (map (lambda (m)
                                     (format #f
                                             "{\"HIDKeyboardModifierMappingSrc\":~a,~a}"
                                             (car m)
                                             (format #f
                                                     "\"HIDKeyboardModifierMappingDst\":~a"
                                                     (cdr m))))
                                   (hid-key-mapping))
                              ",") "]}"))

(define keymap-agent-label "org.jointhefreeworld.caco.keymap")

(define (keymap-agent)
  "Return the (LABEL . PLIST) of the keyboard map agent, or #f for no mapping."
  (and (pair? (hid-key-mapping))
    (cons keymap-agent-label
          (launchd-plist keymap-agent-label
                         (list "/usr/bin/hidutil" "property" "--set"
                               (hid-mapping-json))))))

(define (launchd-agents)
  "Return every agent as (LABEL . PLIST)."
  (filter pair? (list (skhd-agent) (keymap-agent))))

(define (launchctl-domain)
  (format #f "gui/~a" (getuid)))

(define (load-agent! label path)
  "Replace the loaded agent @var{label} with the plist at @var{path}."
  (system* "launchctl" "bootout" (string-append (launchctl-domain) "/" label))
  (unless (zero? (system* "launchctl" "bootstrap" (launchctl-domain) path))
    (log-warning "launchctl could not load ~a" label)))

(define (install-launchd-agents)
  "Write the skhd and keyboard map agents, and (re)load them."
  (log-info "Installing launchd agents")
  (load-local-overrides '(cask-and-cons launchd) 'launchd-settings)
  (system* "mkdir" "-p" (launchd-agents-dir))
  (for-each (lambda (agent)
              (let ((file (string-append (car agent) ".plist")))
                (install-config-file! #:name file
                                      #:dir (launchd-agents-dir)
                                      #:contents (cdr agent))
                (load-agent! (car agent)
                             (string-append (launchd-agents-dir) "/" file))))
            (launchd-agents))
  ;; An unmapped keyboard is a stale agent: drop the keymap one.
  (unless (keymap-agent)
    (let ((file (string-append (launchd-agents-dir) "/" keymap-agent-label ".plist")))
      (when (file-exists? file)
        (system* "launchctl" "bootout"
                 (string-append (launchctl-domain) "/" keymap-agent-label))
        (delete-file file)
        (system* "hidutil" "property" "--set" "{\"UserKeyMapping\":[]}"))))
  (log-success "Installed launchd agents"))
