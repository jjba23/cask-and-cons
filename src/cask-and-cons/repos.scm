;;; cask-and-cons

;;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; SPDX-License-Identifier: MIT

;;; Commentary:
;;;
;;; The repositories a machine keeps, from `repositories' in (cask-and-cons
;;; user-settings): `install-repos' clones the ones that are not there, and
;;; `repositories-missing' is what `maak check' reports.  A repository that is
;;; already there is never touched, pulled or reset.

;;; Code:

(define-module (cask-and-cons repos)
  #:declarative? #f
  #:use-module (srfi srfi-1)
  #:use-module (cask-and-cons prelude)
  #:use-module (cask-and-cons user-settings)
  #:export (expand-home repositories-missing install-repositories))

(define (expand-home path)
  "Return @var{path} with a leading @code{~} or @code{$HOME} made absolute."
  (let ((home (or (getenv "HOME") "/tmp")))
    (cond
      [(string-prefix? "~/" path) (string-append home (substring path 1))]
      [(string-prefix? "$HOME/" path) (string-append home (substring path 5))]
      [else path])))

(define (repositories-missing)
  "Return the (DIRECTORY . URL) entries whose directory is not a git checkout."
  (remove (lambda (entry)
            (file-exists? (string-append (expand-home (car entry)) "/.git")))
          (repositories)))

(define (install-repositories)
  "Clone every declared repository that is missing."
  (log-info "Ensuring repositories are cloned")
  (load-local-overrides '(cask-and-cons repos) 'repos-settings)
  (let ((missing (repositories-missing)))
    (for-each (lambda (entry)
                (let ((dir (expand-home (car entry))))
                  (log-info "Cloning ~a into ~a" (cdr entry) dir)
                  (system* "mkdir" "-p" (dirname dir))
                  (unless (zero? (system* "git" "clone" (cdr entry) dir))
                    (log-warning "Could not clone ~a" (cdr entry)))))
              missing)
    (if (null? missing)
      (log-success "Every repository is already cloned")
      (log-success "Cloned ~a repositor~a"
                   (length missing)
                   (if (= 1 (length missing)) "y" "ies")))))
