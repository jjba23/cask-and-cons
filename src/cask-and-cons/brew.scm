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
  #:export (brew-taps brew-formulae brew-casks brew-autoupdate-schedule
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
    "marksman"
    "ruff"
    "basedpyright"
    "uv"
    "gpg"
    "yaml-language-server"
    "apm"
    "azure-cli"
    "gh"
    "Azure/kubelogin/kubelogin"
    "k9s"
    "krew"
    "kubectx"
    "7zip"
    "guile"
    "kubectl"
    "ripgrep"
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
    "mongodb/brew/mongodb-database-tools"
    "mas"
    "gnu-sed"
    "gawk"
    "shellcheck"
    "direnv"
    "zoxide"
    "jless"
    "tldr"
    "avro-tools"
    "kcat"
    "fx"
    "gron"
    "hashicorp/tap/terraform"
    "terraform-linters/tap/tflint"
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
    ;; Menu bar manager: hides menu bar items behind an expandable chevron.
    "jordanbaird-ice"
    ;; JetBrains' Kotlin Language Server; kept current by the autoupdate agent.
    "kotlin-lsp"))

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

(define (install-brew-packages)
  (log-info "Ensuring Homebrew packages are installed")
  (unless (zero? (system* "brew" "--version"))
    (log-error "Homebrew not found, see https://brew.sh")
    (exit 1))
  (load-local-overrides '(cask-and-cons brew)
                        'brew-settings)
  (let ((tapped (brew-output "tap"))
        (formulae (brew-output "list" "--formula" "-1"))
        (casks (brew-output "list" "--cask" "-1")))
    (for-each (lambda (tap)
                (unless (member tap tapped)
                  (log-info "Tapping ~a" tap)
                  (system* "brew" "tap" tap))) brew-taps)
    (brew-install! '("-y")
                   (missing brew-formulae formulae))
    (brew-install! '("-y" "--cask")
                   (missing (append brew-casks (font-casks)) casks)))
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
