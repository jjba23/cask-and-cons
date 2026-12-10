;;; cask-and-cons

;;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; SPDX-License-Identifier: MIT

;;; Commentary:
;;;
;;; `maak check': how this machine differs from what the modules declare,
;;; without touching it.  It reads and compares, and writes nothing but
;;; temporary files for the diffs.
;;;
;;; What it compares:
;;; - every generated file (Kitty, skhd, fontconfig, ~/.zshrc, OmniWM, the
;;;   launchd agents) with what the module would write now, local overrides
;;;   included;
;;; - the declared Homebrew taps, formulae, casks and App Store apps with what
;;;   is installed;
;;; - the declared repositories with the checkouts that exist;
;;; - the language runtimes (nvm, SDKMAN, npm globals), the Dock tiles, the login
;;;   items and Touch ID for sudo.
;;;
;;; It exits non-zero when anything differs, so it can gate a script.  What it
;;; does not know is anything the machine has that no module declares; that is
;;; the other direction, and it is a gap listed in docs/migration.org.

;;; Code:

(define-module (cask-and-cons check)
  #:declarative? #f
  #:use-module (srfi srfi-1)
  #:use-module (ice-9 format)
  #:use-module (ice-9 textual-ports)
  #:use-module (cask-and-cons prelude)
  #:use-module (cask-and-cons brew)
  #:use-module (cask-and-cons desktop)
  #:use-module (cask-and-cons fonts)
  #:use-module (cask-and-cons kitty)
  #:use-module (cask-and-cons launchd)
  #:use-module (cask-and-cons omniwm)
  #:use-module (cask-and-cons repos)
  #:use-module (cask-and-cons runtimes)
  #:use-module (cask-and-cons skhd)
  #:use-module (cask-and-cons zsh)
  #:export (check-files check-machine))

(define (read-file path)
  (call-with-input-file path get-string-all))

(define (file-state path expected)
  "Return @code{ok}, @code{missing} or @code{differs} for the file at @var{path}."
  (cond
    [(not (file-exists? path)) 'missing]
    [(string=? (read-file path) expected) 'ok]
    [else 'differs]))

(define (show-diff path expected)
  "Print the first lines of what differs between @var{path} and @var{expected}."
  (let ((tmp (format #f "/tmp/caco-check-~a-~a" (getpid) (basename path))))
    (call-with-output-file tmp (lambda (port) (display expected port)))
    (system (format #f "diff -u '~a' '~a' | sed -n '3,22p' | sed 's/^/      /'" path tmp))
    (delete-file tmp)))

(define (check-files)
  "Return every generated file as (LABEL PATH EXPECTED-TEXT)."
  (load-local-overrides '(cask-and-cons kitty) 'kitty-settings)
  (load-local-overrides '(cask-and-cons skhd) 'skhd-settings)
  (load-local-overrides '(cask-and-cons omniwm) 'omniwm-settings)
  (load-local-overrides '(cask-and-cons fonts) 'fonts-settings)
  (load-local-overrides '(cask-and-cons zsh) 'zsh-settings)
  (load-local-overrides '(cask-and-cons launchd) 'launchd-settings)
  (append (list (list "kitty" (string-append (kitty-config-dir) "/"
                                             (kitty-config-filename))
                      (kitty-config))
                (list "skhd" (string-append (skhd-config-dir) "/" (skhd-filename))
                      (skhd-config))
                (list "fontconfig" (string-append (fontconfig-dir) "/"
                                                  (fontconfig-filename))
                      (fontconfig-xml))
                (list "zsh" (string-append (zsh-config-dir) "/" (zshrc-filename))
                      zshrc-config)
                (list "omniwm" (string-append (omniwm-config-dir) "/"
                                              (omniwm-filename))
                      omniwm-config))
          (map (lambda (agent)
                 (list (string-append "agent " (car agent))
                       (string-append (launchd-agents-dir) "/" (car agent) ".plist")
                       (cdr agent)))
               (launchd-agents))))

(define (report-files)
  "Report the generated files; return the number that differ."
  (fold (lambda (entry bad)
          (let* ((label (first entry))
                 (path (second entry))
                 (state (file-state path (third entry))))
            (case state
              [(ok) (log-info "ok       ~a" label) bad]
              [(missing)
               (log-warning "missing  ~a (~a)" label path)
               (+ bad 1)]
              [else
                (log-warning "differs  ~a (~a)" label path)
                (show-diff path (third entry))
                (+ bad 1)])))
        0 (check-files)))

(define (report-list label items)
  "Report @var{items}, declared and absent; return how many there are."
  (if (null? items)
    (begin
      (log-info "ok       ~a" label)
      0)
    (begin
      (log-warning "missing  ~a: ~a" label (string-join (map (lambda (i)
                                                               (format #f "~a" i))
                                                             items)
                                                        ", "))
      (length items))))

(define (check-machine)
  "Compare this machine with its declaration and exit 1 when they differ."
  (log-info "Checking this machine against its declaration")
  (let* ((files (report-files))
         (drift (brew-missing))
         (brew (+ (report-list "brew taps" (assoc-ref drift 'taps))
                  (report-list "brew formulae" (assoc-ref drift 'formulae))
                  (report-list "brew casks" (assoc-ref drift 'casks))
                  (report-list "App Store apps" (assoc-ref drift 'mas))))
         (repos (report-list "repositories"
                             (map car (repositories-missing))))
         (runtimes (report-list "runtimes" (runtimes-missing)))
         (desktop (report-list "dock, login items, Touch ID" (desktop-missing)))
         (total (+ files brew repos runtimes desktop)))
    (if (zero? total)
      (log-success "The machine matches its declaration")
      (begin
        (log-error "~a difference~a from the declaration" total
                   (if (= total 1) "" "s"))
        (exit 1)))))
