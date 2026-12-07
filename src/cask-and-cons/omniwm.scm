;;; cask-and-cons

;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;; SPDX-License-Identifier: MIT

(define-module (cask-and-cons omniwm)
  #:declarative? #t
  #:use-module (ice-9 textual-ports)
  #:use-module (cask-and-cons prelude)
  #:use-module (cask-and-cons user-settings)
  #:export (omniwm-config install-omniwm-config omniwm-config-dir
                          omniwm-filename))

;; Since OmniWM 0.9.0 settings are a Luau file (settings.luau). We ship
;; the file OmniWM generated from our old settings.toml and edit values
;; in place. OmniWM only converts a legacy settings.toml when
;; settings.luau is missing, so never install the TOML again.
(define omniwm-config-source
  (%search-load-path "cask-and-cons/omniwm-settings.luau"))

(define omniwm-config
  (call-with-input-file omniwm-config-source get-string-all))

(define omniwm-config-dir
  (make-parameter (format #f "~a/.config/omniwm"
                          (or (getenv "HOME") "/tmp"))))

(define omniwm-filename
  (make-parameter "settings.luau"))

(define (install-omniwm-config)
  (log-info "Installing OmniWM configuration")
  (load-local-overrides '(cask-and-cons omniwm)
                        'omniwm-settings)
  (install-config-file! #:name (omniwm-filename)
                        #:dir (omniwm-config-dir)
                        #:contents omniwm-config)

  (log-success "Installed OmniWM configuration"))
