;;; cask-and-cons

;;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; SPDX-License-Identifier: MIT

;;; Declarative local Markdown mirror of Confluence Cloud, refreshed weekly.
;;;
;;; `maak sync-confluence' does one sync; `maak install-confluence' writes
;;; a launchd agent that runs it every week (Monday 09:00 by default; launchd
;;; also runs missed jobs after wake).  The work is done by confluence_sync.py
;;; (run through `uv', which fetches playwright on first use).
;;;
;;; Two ways to authenticate, picked by `confluence-auth':
;;;
;;; 'browser (default) -- for organisations that block API tokens.  Run
;;; `maak login-confluence' once: it opens Chrome on a dedicated profile,
;;; you log in through SSO/MFA, and the session stays in that profile.  Syncs
;;; then run headless in the same profile and reuse its cookies.  When the
;;; session expires the sync fails with a macOS notification; log in again.
;;; Check that your organisation's policy allows automated use of your own
;;; session before relying on this.
;;;
;;; 'token -- Basic auth with an Atlassian API token kept in the macOS keychain:
;;; security add-generic-password -a "$EMAIL" -s caco-confluence -w
;;; (or export CONFLUENCE_API_TOKEN for manual runs).
;;;
;;; Override per machine in ~/.config/cask-and-cons/confluence-settings.scm:
;;; (confluence-base-url "https://acme.atlassian.net")
;;; (confluence-spaces '("ENG" "OPS"))
;;; (confluence-auth 'token) (confluence-email "me@acme.com")

(define-module (cask-and-cons confluence)
  #:declarative? #f
  #:use-module (cask-and-cons prelude)
  #:use-module (ice-9 popen)
  #:use-module (ice-9 rdelim)
  #:use-module (srfi srfi-1)
  #:export (confluence-base-url confluence-email confluence-spaces
                                confluence-destination
                                confluence-request-delay
                                confluence-auth
                                confluence-profile-directory
                                confluence-browser-channel
                                confluence-keychain-service
                                confluence-schedule
                                login-confluence
                                sync-confluence install-confluence-sync))

(define (home) (or (getenv "HOME") "/tmp"))

(define confluence-base-url (make-parameter "https://CHANGE-ME.atlassian.net"))
;;; 'browser or 'token.
(define confluence-auth (make-parameter 'browser))
;;; Token mode only.
(define confluence-email (make-parameter "CHANGE-ME@example.com"))
(define confluence-keychain-service (make-parameter "caco-confluence"))
;;; Browser mode: the Chrome profile holding the login session, and the
;;; playwright channel naming the browser ("chrome" = installed Google Chrome).
(define confluence-profile-directory
  (make-parameter (string-append (home) "/.local/share/caco/confluence-profile")))
(define confluence-browser-channel (make-parameter "chrome"))
;;; Space keys to mirror; '() means every space you can see.
(define confluence-spaces (make-parameter '()))
(define confluence-destination
  (make-parameter (string-append (home) "/Work/confluence-mirror")))
;;; Random pause, in seconds, between two requests: (min max).  Requests are
;;; strictly sequential; the script also adds a longer "reading" pause every
;;; ten requests and backs off on HTTP 429/5xx.
(define confluence-request-delay (make-parameter '(2 5)))
;;; Weekday (0 = Sunday .. 6), hour, minute.
(define confluence-schedule (make-parameter '(1 9 0)))

(define label "org.jointhefreeworld.caco.confluence-sync")

;;; The `maak.scm' file exports CACO_DIR (the repo root).
(define (project-dir)
  (or (getenv "CACO_DIR") (getcwd)))

(define (script-path)
  (string-append (project-dir) "/src/cask-and-cons/confluence_sync.py"))

(define (read-token)
  (or (let ((t (getenv "CONFLUENCE_API_TOKEN")))
        (and t (not (string-null? t)) t))
    (let* ((port (open-pipe* OPEN_READ "security" "find-generic-password"
                             "-s" (confluence-keychain-service) "-w"))
           (line (read-line port)))
      (close-pipe port)
      (and (string? line) (not (string-null? line)) line))))

(define (load-settings)
  (load-local-overrides '(cask-and-cons confluence) 'confluence-settings))

(define (export-environment!)
  "Pass the declared settings to the Python script."
  (when (string-contains (confluence-base-url) "CHANGE-ME")
    (log-error "Set confluence-base-url in ~~/.config/cask-and-cons/confluence-settings.scm")
    (exit 1))
  (setenv "CONFLUENCE_BASE_URL" (confluence-base-url))
  (setenv "CONFLUENCE_AUTH" (symbol->string (confluence-auth)))
  (setenv "CONFLUENCE_PROFILE" (confluence-profile-directory))
  (setenv "CONFLUENCE_CHANNEL" (confluence-browser-channel))
  (setenv "CONFLUENCE_SPACES" (string-join (confluence-spaces) " "))
  (setenv "CONFLUENCE_DEST" (confluence-destination))
  (setenv "CONFLUENCE_DELAY"
          (string-join (map number->string (confluence-request-delay)) " "))
  (when (eq? (confluence-auth) 'token)
    (let ((token (read-token)))
      (unless token
        (log-error (string-append "No API token: add it to the keychain (service ~a) "
                                  "or set CONFLUENCE_API_TOKEN")
                   (confluence-keychain-service))
        (exit 1))
      (setenv "CONFLUENCE_EMAIL" (confluence-email))
      (setenv "CONFLUENCE_TOKEN" token))))

(define (run-script mode)
  (unless (zero? (system* "uv" "run" "--script" (script-path) mode))
    (log-error "Confluence ~a failed" mode)
    (exit 1)))

(define (login-confluence)
  "Open Chrome on the dedicated profile so you can log in once."
  (load-settings)
  (export-environment!)
  (run-script "login")
  (log-success "Confluence login saved"))

(define (sync-confluence)
  (load-settings)
  (export-environment!)
  (log-info "Syncing Confluence to ~a" (confluence-destination))
  (run-script "sync")
  (log-success "Confluence synced"))

(define (plist)
  (let ((log-file (string-append (home) "/Library/Logs/caco-confluence.log"))
        (sched (confluence-schedule)))
    (string-append
     "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
     "<!-- auto-generated file! Regenerate with `maak install-confluence`. -->\n"
     "<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" "
     "\"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n"
     "<plist version=\"1.0\"><dict>\n"
     "  <key>Label</key><string>" label "</string>\n"
     "  <key>ProgramArguments</key><array>\n"
     "    <string>" (home) "/.nix-profile/bin/maak</string>\n"
     "    <string>-C</string>\n"
     "    <string>" (project-dir) "</string>\n"
     "    <string>sync-confluence</string>\n"
     "  </array>\n"
     "  <key>EnvironmentVariables</key><dict>\n"
     "    <key>PATH</key><string>/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin</string>\n"
     "  </dict>\n"
     "  <key>StartCalendarInterval</key><dict>\n"
     "    <key>Weekday</key><integer>" (number->string (first sched)) "</integer>\n"
     "    <key>Hour</key><integer>" (number->string (second sched)) "</integer>\n"
     "    <key>Minute</key><integer>" (number->string (third sched)) "</integer>\n"
     "  </dict>\n"
     "  <key>StandardOutPath</key><string>" log-file "</string>\n"
     "  <key>StandardErrorPath</key><string>" log-file "</string>\n"
     "</dict></plist>\n")))

(define (install-confluence-sync)
  (load-settings)
  (let ((dir (string-append (home) "/Library/LaunchAgents")))
    (install-config-file! #:name (string-append label ".plist")
                          #:dir dir
                          #:contents (plist))
    (let ((path (string-append dir "/" label ".plist")))
      (system* "launchctl" "unload" path)
      (system* "launchctl" "load" "-w" path)))
  (log-success "Installed weekly Confluence sync"))
