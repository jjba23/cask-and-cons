;;; cask-and-cons

;;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; SPDX-License-Identifier: MIT

;;; Declarative list of Homebrew taps, formulae and casks.

(define-module (cask-and-cons brew)
  #:declarative? #f
  #:use-module (cask-and-cons prelude)
  #:use-module (cask-and-cons user-settings)
  #:use-module (ice-9 popen)
  #:use-module (ice-9 rdelim)
  #:use-module (srfi srfi-1)
  #:export (brew-taps brew-formulae brew-casks brew-mas-apps brew-missing
                      brew-autoupdate-schedule
                      install-brew-packages install-brew-autoupdate-agent))

(define brew-autoupdate-schedule
  ;; Hour and minute at which launchd runs the daily Homebrew upgrade.
  '(10 0))

(define brew-taps
  '("asmvik/formulae"
    "d12frosted/emacs-plus"
    "hashicorp/tap"
    "mongodb/brew"))

(define brew-formulae
  '("jq" "fzf" "pandoc" "rsync"
    "asmvik/formulae/skhd"
    "tree"
    "coreutils"
    "ruff"
    "basedpyright"
    "uv"
    "gpg"
    "apm"
    "gh"
    "Azure/kubelogin/kubelogin"
    "k9s"
    ;; Grafana Cloud CLI (grafana/gcx): dashboards, alerts, queries from the shell.
    "gcx"
    "krew"
    "kubectx"
    "7zip"
    "guile"
    "kubectl"
    "ripgrep"
    "ktlint"
    "dockutil"
    "mongocli"
    "fd"
    "bat"
    "eza"
    "onefetch"
    "htop"
    "wget"
    "pinentry-mac"
    "watch"
    "git-delta"
    "yq"
    "tmux"
    "mongosh"
    ;; psql and the other Postgres client tools, without a server.  Keg-only,
    ;; so `brew link --force libpq' puts psql on the PATH.
    "libpq"
    "mongodb/brew/mongodb-database-tools"
    "mas"
    "gnu-sed"
    "gawk"
    "direnv"
    "zoxide"
    "jless"
    "tlrc"
    "avro-tools"
    "kcat"
    "fx"
    "gron"
    "hashicorp/tap/terraform"
    "terraform-docs"
    "terragrunt"
    "trivy"
    "infracost"
    "httpie"
    "ffmpeg"
    "gifsicle"
    "mpv"
    "fastfetch"))

(define brew-casks
  '("kitty" "the-unarchiver"
    "bruno"
    "httpie-desktop"
    "dbgate"
    "claude"
    "claude-code"
    "signal"
    "omniwm"
    "mongodb-compass"
    "emacs-plus-app@master"
    "rectangle"
    "stats"
    "keepassxc"
    "raycast"
    "azure-cli"
    "caffeine"
    "copilot-cli"
    "terraform-linters/tap/tflint"
    ;; Menu bar manager: hides menu bar items behind an expandable chevron.
    "jordanbaird-ice"
    ;; JetBrains' Kotlin Language Server; kept current by the autoupdate agent.
    "kotlin-lsp"))

(define brew-mas-apps
  ;; Mac App Store apps, as (APP-STORE-ID . NAME), installed with `mas' once
  ;; the machine is signed in to the App Store.  marksman, shellcheck and
  ;; yaml-language-server come from the Nix profile (flake.nix), not from brew.
  '((682658836 . "GarageBand")
    (408981434 . "iMovie")
    (361285480 . "Keynote")
    (361304891 . "Numbers")
    (361309726 . "Pages")
    (1295203466 . "Windows App")))

(define (brew-output . args)
  "Run brew with @var{args}; return its stdout lines as a list."
  (let* ((port (apply open-pipe* OPEN_READ "brew" args))
         (lines (let loop
                  ((acc '()))
                  (let ((l (read-line port)))
                    (if (eof-object? l)
                      (reverse acc)
                      (loop (cons l acc)))))))
    (close-pipe port) lines))

(define (shell-lines command)
  "Run @var{command} through the shell; return its stdout lines as a list."
  (let* ((port (open-pipe command OPEN_READ))
         (lines (let loop ((acc '()))
                  (let ((line (read-line port)))
                    (if (eof-object? line)
                      (reverse acc)
                      (loop (cons line acc)))))))
    (close-pipe port)
    lines))

(define (brew-installed-names kind)
  "Return every name an installed formula or cask answers to (KIND is
@code{formulae} or @code{casks}): its name, its full name and its aliases, so
@code{gpg} counts as installed when @code{gnupg} is."
  (shell-lines
   (if (eq? kind 'formulae)
     (string-append "brew info --json=v2 --installed | "
                    "jq -r '.formulae[] | (.name, .full_name, (.aliases[]?))'")
     (string-append "brew info --json=v2 --installed | "
                    "jq -r '.casks[] | (.token, .full_token, (.old_tokens[]?))'"))))

(define (short-name name)
  (last (string-split name #\/)))

(define (missing items installed)
  (filter (lambda (i)
            (not (member (short-name i) installed))) items))

(define (brew-install! flags items)
  (unless (null? items)
    (log-info "Installing ~a" items)
    (let ((status (apply system* "brew" "install"
                         (append flags items))))
      (unless (zero? status)
        (log-error "brew install failed for ~a" items)
        (exit 1)))))

(define (mas-installed-ids)
  "Return the App Store ids `mas list' reports, as numbers."
  (let* ((port (open-pipe* OPEN_READ "mas" "list"))
         (ids (let loop ((acc '()))
                (let ((line (read-line port)))
                  (if (eof-object? line)
                    (reverse acc)
                    (let ((token (string-tokenize line)))
                      (loop (if (and (pair? token) (string->number (car token)))
                              (cons (string->number (car token)) acc)
                              acc))))))))
    (close-pipe port)
    ids))

(define (brew-missing)
  "Return what is declared and not installed, as an association list with the
keys @code{taps}, @code{formulae}, @code{casks} and @code{mas}."
  (load-local-overrides '(cask-and-cons brew) 'brew-settings)
  (let ((have (if (zero? (system* "which" "mas"))
                (mas-installed-ids)
                '())))
    (list (cons 'taps
                (remove (lambda (tap) (member tap (brew-output "tap"))) brew-taps))
          (cons 'formulae
                (missing brew-formulae (brew-installed-names 'formulae)))
          (cons 'casks
                (missing (append brew-casks (font-casks))
                         (brew-installed-names 'casks)))
          (cons 'mas
                (map cdr
                     (remove (lambda (app) (member (car app) have))
                             brew-mas-apps))))))

(define (install-mas-apps!)
  "Install the App Store apps of @code{brew-mas-apps} that are missing.
Skipped with a warning when @command{mas} is absent: an App Store sign-in
cannot be scripted, so a machine that is not signed in reports each failure
and carries on."
  (if (zero? (system* "which" "mas"))
    (let ((have (mas-installed-ids)))
      (for-each (lambda (app)
                  (unless (member (car app) have)
                    (log-info "Installing ~a from the App Store" (cdr app))
                    (unless (zero? (system* "mas" "install"
                                            (number->string (car app))))
                      (log-warning "Could not install ~a (signed in to the App Store?)"
                                   (cdr app)))))
                brew-mas-apps))
    (log-warning "mas not found; skipping the App Store apps")))

(define (install-brew-packages)
  (log-info "Ensuring Homebrew packages are installed")
  (unless (zero? (system* "brew" "--version"))
    (log-error "Homebrew not found, see https://brew.sh")
    (exit 1))
  (load-local-overrides '(cask-and-cons brew)
                        'brew-settings)
  (let ((tapped (brew-output "tap"))
        (formulae (brew-installed-names 'formulae))
        (casks (brew-installed-names 'casks)))
    (for-each (lambda (tap)
                (unless (member tap tapped)
                  (log-info "Tapping ~a" tap)
                  (system* "brew" "tap" tap))) brew-taps)
    (brew-install! '("-y")
                   (missing brew-formulae formulae))
    ;; libpq is keg-only; link it so psql is on the PATH.
    (system* "brew" "link" "--force" "libpq")
    (brew-install! '("-y" "--cask")
                   (missing (append brew-casks (font-casks)) casks)))
  (install-mas-apps!)
  (log-success "Homebrew packages are installed"))

(define autoupdate-label "org.jointhefreeworld.caco.brew-autoupdate")

(define (autoupdate-plist)
  (let ((log-file (string-append (getenv "HOME")
                                 "/Library/Logs/caco-brew-autoupdate.log")))
    (string-append
     "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
     "<!-- auto-generated file! Regenerate with `maak install-brew-autoupdate`. -->\n"
     "<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" "
     "\"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n"
     "<plist version=\"1.0\"><dict>\n"
     "  <key>Label</key><string>" autoupdate-label "</string>\n"
     "  <key>ProgramArguments</key><array>\n"
     "    <string>/bin/sh</string>\n"
     "    <string>-c</string>\n"
     "    <string>brew update &amp;&amp; brew upgrade --greedy "
     "&amp;&amp; brew cleanup</string>\n"
     "  </array>\n"
     "  <key>EnvironmentVariables</key><dict>\n"
     "    <key>PATH</key><string>/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin</string>\n"
     "  </dict>\n"
     "  <key>StartCalendarInterval</key><dict>\n"
     "    <key>Hour</key><integer>"
     (number->string (first brew-autoupdate-schedule)) "</integer>\n"
     "    <key>Minute</key><integer>"
     (number->string (second brew-autoupdate-schedule)) "</integer>\n"
     "  </dict>\n"
     "  <key>StandardOutPath</key><string>" log-file "</string>\n"
     "  <key>StandardErrorPath</key><string>" log-file "</string>\n"
     "</dict></plist>\n")))

(define (install-brew-autoupdate-agent)
  "Install the launchd agent that upgrades Homebrew packages daily."
  (let* ((dir (string-append (getenv "HOME") "/Library/LaunchAgents"))
         (path (string-append dir "/" autoupdate-label ".plist")))
    (install-config-file! #:name (string-append autoupdate-label ".plist")
                          #:dir dir
                          #:contents (autoupdate-plist))
    (system* "launchctl" "unload" path)
    (system* "launchctl" "load" "-w" path))
  (log-success "Installed daily Homebrew autoupdate"))
