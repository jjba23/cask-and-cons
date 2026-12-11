;;; cask-and-cons

;;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; SPDX-License-Identifier: MIT

;;; Commentary:
;;;
;;; This is cask-and-cons's Maak file, and it is the whole command line of the
;;; project: `maak <task>' from the repository root (or from anywhere, once
;;; `install-zsh' has put the `caco' shell function in place).  `maak' lists
;;; the tasks, `maak install-git,install-zsh' chains them.
;;;
;;; Do not have maak yet?  Run `./bootstrap' (see the README); it installs the
;;; Nix profile that carries maak.
;;;
;;; The exports are the task list.  Each task is one thin procedure over a
;;; module in src/cask-and-cons/, which is where the work is done.
;;;
;;; `docs' and `diagrams' are the exception to "the work is in src/": they are
;;; about the modules rather than done by them.  Both shell out to tools the
;;; machine's own Guix may not have (dokgen, texi2any, mmdc), so they run in the
;;; environment manifest.scm describes, at the revision channels.scm pins.  The
;;; install tasks keep using the Nix profile `./bootstrap' puts in place.

;;; The modules live in ./src, which maak does not put on the load path by
;;; itself.  This has to run before the module below is defined.
(eval-when (expand load eval)
  (add-to-load-path
   (string-append (dirname (or (current-filename) "./maak.scm")) "/src")))

;;; `scandir' finds the mermaid sources `maak diagrams' renders, and
;;; `string-drop-right' names each image after its source.  (`scandir' comes
;;; from (ice-9 ftw); `string-drop-right' and `string-suffix?' are core Guile
;;; 3.0 procedures, so (srfi srfi-13) would be an unused import here.)
(define-module (maak)
  ;; A release finds a version by a pattern rather than by a line
  ;; number.
  #:use-module ((maak maak) #:hide (log-info log-error))
  #:declarative? #f
  #:use-module (cask-and-cons brew)
  #:use-module (cask-and-cons check)
  #:use-module (cask-and-cons desktop)
  #:use-module (cask-and-cons runtimes)
  #:use-module (cask-and-cons launchd)
  #:use-module (cask-and-cons repos)
  #:use-module (cask-and-cons confluence)
  #:use-module (cask-and-cons emacs)
  #:use-module (cask-and-cons fonts)
  #:use-module (cask-and-cons git)
  #:use-module (cask-and-cons gpg)
  #:use-module (cask-and-cons kitty)
  #:use-module (cask-and-cons macos)
  #:use-module (cask-and-cons mcp)
  #:use-module (cask-and-cons nix)
  #:use-module (cask-and-cons omniwm)
  #:use-module (cask-and-cons prelude)
  #:use-module (cask-and-cons skhd)
  #:use-module (cask-and-cons zsh)
  #:use-module (ice-9 ftw)
  #:use-module (ice-9 regex)
  #:export (check compile-sources default diagrams docs home-reconfigure install-brew
                  install-brew-autoupdate
                  install-confluence install-git install-gpg install-kitty
                  install-launchd install-repos
                  install-macos install-mcp install-nix install-omniwm install-skhd
                  install-zsh settings version version-check sync-version release)
  #:re-export (mcp-token-set mcp-token-check
                             install-runtimes install-dock install-login-items install-touch-id
                             install-emacs-bridge install-fontconfig
                             install-jetbrains-fonts login-confluence
                             sync-confluence
                             install-emacs-bridge
                             install-fontconfig
                             install-jetbrains-fonts
                             sync-confluence
                             login-confluence))

;;; Guile 3.0 cannot finish compiling this file when a procedure body calls
;;; maak's own procedures (`mkdir-p', `cp', `~', ...) directly: writing the
;;; object file fails in the ELF debug tables ("bytevector-u8-ref: Argument 2 out
;;; of range") and maak warns and falls back to interpreting the file on every
;;; run.  Binding each name to the procedure read off the module (@) compiles,
;;; because a call through a variable is not resolved at compile time.  The
;;; release block's `release-run' and friends were already written that way.
(define-syntax-rule (rebind (local name) ...)
  (begin (define local (@ (maak maak) name)) ...))
(rebind (maak-fmt ~) (maak-shell-quote shell-quote)
        (maak-delete-tree delete-file-recursively) (maak-mkdir-p mkdir-p)
        (maak-cp cp) (maak-manifest-shell time-machine-manifest-shell)
        (maak-task-error task-error))

;;; The Confluence module finds the repository through this, and writes it into
;;; the launchd agent.  Maak runs from the directory of this file.
(setenv "CACO_DIR" (getcwd))

;;; ====== Constants ======

;;; The stylesheet the generated API page is read with, shared with the other
;;; jointhefreeworld projects' references.
(define api-docs-css-url
  "https://jointhefreeworld.org/static/css/jointhefreeworld.css")

;;; The name of the project, and so the directory under ./src that holds it.
(define project-name
  'cask-and-cons)

(define (default)
  "List the available tasks."
  (list-tasks))

(define (find-scm-files dir)
  "Recursively collect all @file{.scm} files under @var{dir}."
  (let ((acc '()))
    (ftw dir
         (lambda (filename statinfo flag)
           (when (and (eq? flag 'regular)
                   (string-suffix? ".scm" filename))
             (set! acc (cons filename acc)))
           #t))
    acc))

(define (compile-sources)
  "Byte-compile every .scm file under src/ with guild, warnings at -W3."
  (log-info "Compiling project sources")
  (for-each (lambda (file)
              (log-info "Compiling ~a" file)
              (unless (zero? (system* "guild" "compile" "-L" "src" "-W3" file))
                (log-error "Failed to compile ~a" file)
                (exit 1)))
            (find-scm-files "src"))
  (log-success "Compiled project sources"))

;;; ====== Documentation ======
;;;
;;; The reference is generated, never written: dokgen loads each module in
;;; src/cask-and-cons/ and writes the Texinfo its docstrings amount to, texi2any
;;; renders that into one HTML page, and the page is put beside the stylesheet,
;;; the script and the diagrams it points at.
;;;
;;; Both tasks run in the environment manifest.scm describes, at the revision
;;; channels.scm pins, so `maak docs' means the same thing on a machine that has
;;; never pulled the jointhefreeworld channel - which is where dokgen lives.

(define (docs)
  "Generate cask-and-cons's API reference and render it as HTML.

The page is doc/api-dist/index.html.  dokgen reads the modules rather than
their text, so every exported procedure that has a docstring is in the
reference; beside the Texinfo it writes the stylesheet, the script and a
directory of diagrams for the docstrings that carry one, and Texinfo copies
neither, so they are put beside the page that points at them."
  (log-info "Generating the API reference")
  (maak-delete-tree "doc")
  (maak-manifest-shell
   (list "dokgen" "api"
         "--destination" "doc/api"
         (maak-fmt "./src/~a" project-name))
   #:verbose? #t)
  (maak-mkdir-p "doc/api-dist")
  (maak-manifest-shell
   (list "texi2any" "-v" "--html" "--no-split"
         (maak-fmt "--css-ref=~a" api-docs-css-url)
         "-I" "doc/api"
         "-c" (maak-shell-quote
               (string-append
                "EXTRA_HEAD="
                "<link rel=\"stylesheet\" href=\"dokgen.css\">"
                "<script src=\"dokgen.js\" defer></script>"))
         "-o" "doc/api-dist/index.html"
         "./doc/api/index.texi")
   #:verbose? #t)
  ;; `dokgen' writes the stylesheet, the script, the bundled Mermaid and the
  ;; chapter's index beside the Texinfo, and `texi2any' copies none of them, so
  ;; the names are read off the directory rather than listed here.
  (for-each (lambda (name)
              (maak-cp (maak-fmt "doc/api/~a" name) "doc/api-dist"
                       #:force? #t #:verbose? #t))
            (scandir "doc/api" (lambda (name) (string-prefix? "dokgen" name))))
  (when (file-exists? "doc/api/diagrams")
    (maak-cp "doc/api/diagrams" "doc/api-dist" #:force? #t #:verbose? #t))
  (log-success "Wrote doc/api-dist/index.html"))

(define (diagrams)
  "Render every mermaid source under resources/diagrams to the SVG beside it.

A diagram is drawn once and committed, both halves of it: the mermaid source and
the SVG rendered beside it, so reading the README needs no renderer.  Rendering
is a task of its own because the renderer is a JavaScript tool, found on $PATH,
which is where `npm install --global @mermaid-js/mermaid-cli' puts it."
  (log-info "Rendering the diagrams")
  (for-each
   (lambda (name)
     (let* ((source (in-vicinity "resources/diagrams" name))
            (image (string-append (string-drop-right source 4) ".svg")))
       ((@ (maak maak) run)
        (list "mmdc" "-i" source "-o" image
              "-c" "resources/diagrams/theme.json" "--backgroundColor"
              "#050807")
        #:verbose? #t)))
   (scandir "resources/diagrams"
            (lambda (name)
              (and (not (member name '("." "..")))
                (string-suffix? ".mmd" name)))))
  (log-success "Rendered the diagrams"))

;;; ====== Install targets ======

(define (install-brew)
  "Ensure the Homebrew taps, formulae and casks of brew.scm are installed."
  (install-brew-packages))

(define (install-brew-autoupdate)
  "Install the launchd agent that updates and upgrades Homebrew daily."
  (install-brew-autoupdate-agent))

(define (install-nix)
  "Install the Nix profile (maak, sift and the rest, see flake.nix)."
  (install-nix-tools))

(define (install-git)
  "Install the Git configuration."
  (install-git-config))

(define (install-gpg)
  "Install the GnuPG configuration."
  (install-gpg-config))

(define (install-omniwm)
  "Install the OmniWM configuration."
  (install-omniwm-config))

(define (install-zsh)
  "Install the ZSH configuration (~/.zshrc and the pager keymap)."
  (install-zsh-config))

(define (install-kitty)
  "Install the Kitty configuration (colours, font, Meta key, Emacs layer)."
  (install-kitty-config))

(define (install-launchd)
  "Install the skhd and keyboard map (Caps Lock to Control) launchd agents."
  (install-launchd-agents))

(define (install-repos)
  "Clone the repositories declared in user-settings that are not there yet."
  (install-repositories))

(define (check)
  "Report how this machine differs from its declaration; exit 1 if it does.

Compares every generated file, the Homebrew and App Store apps and the
repositories with what the modules declare.  It changes nothing."
  (check-machine))

(define (settings)
  "Print every user setting, with the value this machine ends up with.

Settings live in (cask-and-cons user-settings); a machine overrides them in
~/.config/cask-and-cons/local-settings.scm."
  (display ((@ (cask-and-cons user-settings) settings-report))))

(define (install-macos)
  "Converge the macOS system preferences declared in macos.scm."
  (install-macos-settings))

(define (install-skhd)
  "Install the skhd configuration."
  (install-skhd-config))

(define (install-mcp)
  "Write the MCP server config for Copilot (JetBrains, CLI) and ECA."
  (install-mcp-config))

(define (install-confluence)
  "Install the launchd agent that runs sync-confluence weekly."
  (install-confluence-sync))

;;; ====== Everything ======

(define install-tasks
  ;; Order matters: brew provides what the later tasks call.
  (list install-brew install-brew-autoupdate install-nix install-git install-gpg install-omniwm
        install-emacs-bridge install-zsh install-runtimes install-kitty
        install-fontconfig install-jetbrains-fonts install-macos install-dock
        install-login-items install-skhd install-launchd install-mcp install-repos
        ;; Last: asks for the password, from a terminal only.
        install-touch-id
        ;; install-confluence
        ))

(define (home-reconfigure)
  "Run every install-* task, in dependency order (the `hr' alias in zsh)."
  (for-each (lambda (task) (task)) install-tasks))

;;; ====== Releases ======
;;;
;;; One ritual, the same in every repository that keeps this block:
;;;
;;; maak version        the version this checkout would be released as
;;; maak version-check  do the files that name the version name the same one?
;;; maak sync-version   write the version source's version into its copies
;;; maak release [X.Y.Z] [NOTES]
;;; the whole ritual: the copies, the notes, the gate, the
;;; commit, the tag, the push, and the release on the forge
;;;
;;; The version is written by hand once, in the version source.  Every other
;;; place that cannot read it carries a copy, found by a regular expression
;;; rather than by a line number, and only the captured span is ever rewritten,
;;; so each file keeps its own wording, quoting and alignment.  A pattern that
;;; stops matching is reported instead of silently checking nothing.
;;;
;;; The tasks are `version', `version-check', `sync-version' and `release'; the
;;; procedures they are made of are hidden from the listings.

;;; ---- What this repository calls things ------------------------------------

(define package-name "cask-and-cons")

;;; The file the version is written by hand in, and the pattern that finds it
;;; there -- the first group is the version.  #f when the repository keeps no
;;; version of its own; then the newest tag is the version and `maak release
;;; X.Y.Z' is how it moves.
(define version-source #f)
(define version-source-pattern
  "")

;;; Every other file that carries the version, and the pattern that finds it
;;; there.  The first group of each pattern is the version.
(define version-copies
  '())

;;; The file the release notes are kept in, the level its release headings are
;;; written at, and the heading its notes sit under.  #f when the repository
;;; keeps no notes of its own.
(define changelog-file #f)
(define changelog-level "*")

;;; The Debian changelog and the distribution recipe whose %changelog is a list
;;; of releases.  #f where the repository has neither.
(define debian-changelog-file #f)
(define spec-file #f)

;;; What has to pass before the release commit is made, as tasks of this file.
(define release-gate '())

;;; #t when the tag workflow publishes the release itself, with the artefacts
;;; that repository ships; #f when `maak release' opens it on the forge.
(define release-by-workflow? #f)

;;; Files whose *name* carries the version -- a badge that shows it, a formula
;;; that is matched by it -- are listed here as the directory they live in and
;;; the prefix their name carries, and `sync-version' renames them: rewriting the
;;; references without renaming the file would leave a link to nothing.
(define version-paths '())

;;; A file that records the version and has to be regenerated rather than
;;; written -- a lock file naming the package's own version -- is refreshed by
;;; this command once the copies are written.  `()' where there is none.
(define version-refresh '())

;;; The library's own helpers, bound under names of this block's making: a
;;; repository is free to name a task `run' or `git', and such a task would
;;; otherwise be what this ritual called.
(define release-run (@ (maak maak) run))
(define release-capture (@ (maak maak) capture))
(define release-read (@ (maak maak) read-file))
(define release-write (@ (maak maak) write-file))
(define release-move (@ (maak maak) mv))
(define release-git (@ (maak maak) git))
(define release-git-output (@ (maak maak) git-output))
(define release-git-tags (@ (maak maak) git-tags))
(define release-git-tag (@ (maak maak) git-tag))
(define release-git-describe-tag (@ (maak maak) git-describe-tag))
(define release-git-dirty? (@ (maak maak) git-dirty?))

;;; ---- Reading and writing the version --------------------------------------

(define (release-text file)
  "Return the whole of FILE, or #f when the checkout does not keep it."
  (and file (file-exists? file) (release-read file)))

(define (release-match pattern text)
  "Return the version PATTERN finds in TEXT, or #f."
  (let ((found (and text (string-match pattern text))))
    (and found (match:substring found 1))))

(define (release-rewrite pattern text version)
  "Return TEXT with the span PATTERN captures replaced by VERSION."
  (regexp-substitute/global
   #f pattern text 'pre
   (lambda (match)
     (regexp-substitute/global #f "[0-9]+\\.[0-9]+\\.[0-9]+"
                               (match:substring match 0)
                               'pre version 'post))
   'post))

(define (release-version)
  "Return the version this checkout would be released as.

The version source answers, and a repository that keeps none is released as
the newest tag says."
  (or (release-match version-source-pattern (release-text version-source))
    (let ((tag (release-git-describe-tag)))
      (if (and tag (not (string=? tag "")))
        (let ((bare (if (string-prefix? "v" tag)
                      (substring tag 1)
                      tag)))
          (if (release-match "([0-9]+\\.[0-9]+\\.[0-9]+)" bare)
            (release-match "([0-9]+\\.[0-9]+\\.[0-9]+)" bare)
            (maak-task-error "release: the newest tag (~a) names no version"
                             #:args (list tag)
                             #:hint "Name the version source, or tag a version.")))
        (maak-task-error "release: this checkout names no version"
                         #:hint "Write one in the version source, or tag one.")))))

(define (release-disagreements version)
  "Return the copies that do not say VERSION, as (FILE . WHAT IT SAYS)."
  (let loop ((sites version-copies) (found '()))
    (if (null? sites)
      (reverse found)
      (let* ((site (car sites))
             (file (car site))
             (text (release-text file))
             (said (release-match (cdr site) text)))
        (cond [(not text)
               (loop (cdr sites)
                     (cons (cons file "is not in the working tree") found))]
              [(not said)
               (loop (cdr sites)
                     (cons (cons file "has no version this task can find")
                           found))]
              [(string=? said version) (loop (cdr sites) found)]
              [else (loop (cdr sites) (cons (cons file said) found))])))))

(define (release-rename-in dir prefix names version)
  "Rename the NAMES under DIR that carry PREFIX and another version."
  (let loop ((names names) (renamed '()))
    (if (null? names)
      renamed
      (let* ((name (car names))
             (wanted (maak-fmt "^~a([0-9]+\\.[0-9]+\\.[0-9]+)" (regexp-quote prefix)))
             (found (string-match wanted name)))
        (if (and found (not (string=? (match:substring found 1) version)))
          (let* ((start (match:start found 1))
                 (end (match:end found 1))
                 (target (maak-fmt "~a~a~a"
                                   (substring name 0 start)
                                   version
                                   (substring name end))))
            (release-move (maak-fmt "~a/~a" dir name) (maak-fmt "~a/~a" dir target))
            (loop (cdr names)
                  (cons (cons (maak-fmt "~a/~a" dir name) (maak-fmt "~a/~a" dir target))
                        renamed)))
          (loop (cdr names) renamed))))))

(define (release-rename! version)
  "Rename every file whose name carries another version, and return the pairs.

A missing directory is not an error: a project that keeps no badge keeps no
directory either, and a checkout is allowed to be a source tarball."
  (let loop ((places version-paths) (renamed '()))
    (if (null? places)
      (reverse renamed)
      (let* ((place (car places))
             (dir (car place))
             (prefix (cdr place))
             (names (if (file-exists? dir)
                      (string-split
                       (string-trim-both (release-capture (maak-fmt "ls -1 ~a" dir)))
                       #\newline)
                      '())))
        (loop (cdr places)
              (append (reverse (release-rename-in dir prefix names version))
                      renamed))))))

(define (release-stale-names version)
  "Return the files whose name carries a version other than VERSION."
  (let loop ((places version-paths) (stale '()))
    (if (null? places)
      (reverse stale)
      (let* ((place (car places))
             (dir (car place))
             (prefix (cdr place))
             (names (if (file-exists? dir)
                      (string-split
                       (string-trim-both (release-capture (maak-fmt "ls -1 ~a" dir)))
                       #\newline)
                      '())))
        (loop (cdr places)
              (append (reverse
                       (release-stale-in dir prefix names version))
                      stale))))))

(define (release-stale-in dir prefix names version)
  "Return the NAMES under DIR whose PREFIX is followed by another version."
  (let loop ((names names) (stale '()))
    (if (null? names)
      stale
      (let* ((name (car names))
             (wanted (maak-fmt "^~a([0-9]+\\.[0-9]+\\.[0-9]+)" (regexp-quote prefix)))
             (found (string-match wanted name)))
        (if (and found
              (not (string=? (match:substring found 1) version)))
          (loop (cdr names) (cons (maak-fmt "~a/~a" dir name) stale))
          (loop (cdr names) stale))))))

(define (release-sync! version)
  "Write VERSION into every copy, and return the files that changed."
  (let loop ((sites version-copies) (changed '()))
    (if (null? sites)
      (reverse changed)
      (let* ((site (car sites))
             (file (car site))
             (text (release-text file)))
        (if text
          (let ((rewritten (release-rewrite (cdr site) text version)))
            (if (string=? text rewritten)
              (loop (cdr sites) changed)
              (begin
                (release-write file rewritten)
                (loop (cdr sites) (cons file changed)))))
          (loop (cdr sites) changed))))))

;;; ---- The words a release carries ------------------------------------------

(define (release-refresh!)
  "Regenerate the files that record the version rather than carry a copy."
  (unless (null? version-refresh)
    (release-run version-refresh #:verbose? #t)))

(define (release-indent text)
  "Return TEXT as the body of an Org bullet, its later lines indented."
  (let ((lines (string-split (string-trim-both text) #\newline)))
    (string-join
     (cons (car lines) (map (lambda (line) (maak-fmt "  ~a" line)) (cdr lines)))
     "\n")))

(define (release-day) (string-trim-both (release-capture "date +%Y-%m-%d")))

(define (release-stamp) (string-trim-both (release-capture "date -R")))

(define (release-maintainer)
  "Return the name and address a changelog entry is signed with."
  (maak-fmt "~a <~a>"
            (string-trim-both (release-git-output (list "config" "user.name")))
            (string-trim-both (release-git-output (list "config" "user.email")))))

(define (release-changelog-heading text)
  "Return the match of the first release heading in TEXT, or #f.

A release heading is `** v1.2.3' -- the level this file says its releases are
written at, and a version that may carry the `v' the file gives it.  It is
found by walking the matches rather than by anchoring with `^', which this
regexp engine reads as the start of the whole string rather than of a line."
  (let ((pattern (maak-fmt "~a(v?)([0-9]+\\.[0-9]+\\.[0-9]+)"
                           (regexp-quote (string-append changelog-level " ")))))
    (let loop ((offset 0))
      (let ((found (string-match pattern text offset)))
        (cond [(not found) #f]
              [(or (= (match:start found) 0)
                 (char=? (string-ref text (1- (match:start found))) #\newline))
               found]
              [else (loop (+ 1 (match:start found)))])))))

(define (release-changelog! version notes)
  "Write the entry for VERSION into the changelog, where the releases begin.

Returns the file when it changed, and #f when the repository keeps no notes or
the entry was already there."
  (let ((text (release-text changelog-file)))
    (and text (let* ((heading (release-changelog-heading text))
                     (prefix (if heading (match:substring heading 1) ""))
                     (wanted (maak-fmt "~a ~a~a" changelog-level prefix version))
                     (entry (maak-fmt "~a ~a~a (~a)\n\n~a* Changed\n\n- ~a\n\n"
                                      changelog-level prefix version (release-day)
                                      changelog-level (release-indent notes))))
                (if (string-contains text wanted)
                  #f
                  (if heading
                    (begin
                      (release-write changelog-file
                                     (maak-fmt "~a~a~a"
                                               (substring text 0 (match:start heading))
                                               entry
                                               (substring text (match:start heading))))
                      changelog-file)
                    (maak-task-error "release: ~a has no release heading this task can find"
                                     #:args (list changelog-file)
                                     #:hint "Write one as (** v0.0.1 (2026-01-01)).")))))))

(define (release-debian! version notes)
  "Write the Debian changelog entry for VERSION, signed and dated today."
  (let ((text (release-text debian-changelog-file)))
    (and text
      (let* ((package (or (release-match "^(\\S+) \\(" text) package-name))
             (entry (maak-fmt "~a (~a-1) unstable; urgency=medium\n\n  * ~a\n\n -- ~a  ~a\n\n"
                              package version (release-indent notes)
                              (release-maintainer) (release-stamp))))
        (release-write debian-changelog-file (maak-fmt "~a~a" entry text))
        debian-changelog-file))))

(define (release-spec! version notes)
  "Write the %changelog entry for VERSION into the distribution recipe."
  (let ((text (release-text spec-file))
        ;; The recipe's dates are read in the C locale whatever the machine
        ;; says, so `rpm -q --changelog' reads the same everywhere.
        (stamp (string-trim-both (release-capture "LC_ALL=C date +'%a %b %d %Y'"))))
    (and text (string-contains text "%changelog")
      (let ((at (+ (string-contains text "%changelog")
                   (string-length "%changelog")))
            (entry (maak-fmt "\n* ~a ~a - ~a\n- ~a"
                             stamp (release-maintainer) version
                             (release-indent notes))))
        (release-write spec-file (maak-fmt "~a~a~a"
                                           (substring text 0 at)
                                           entry
                                           (substring text at)))
        spec-file))))

(define (release-notes-text version notes)
  "Return the release notes for VERSION, read from a file when NOTES names one."
  (let* ((notes (and notes (string-trim-both notes))))
    (cond [(not notes) "A version bump; nothing else changed."]
          [(file-exists? notes) (string-trim-both (read-file notes))]
          [else notes])))

(define (release-body version notes)
  "Return the body the release is published with.

A repository that keeps no notes file has none to point at, so the sentence
says what that checkout does instead of describing one it does not have."
  (maak-fmt "## Changed\n\n- ~a\n\n## Notes\n\n~a ~a: ~a\n"
            (release-indent notes) package-name version
            (if changelog-file
              "the notes are the changelog's, and the tag is on the commit that wrote them."
              (string-append "no tracked file carries the version, so the tag is the version "
                             "and this release is its record."))))

;;; ---- The gate, the commit, the tag, the push, the release -----------------

(define (release-gate!)
  "Run every task the release has to pass, in the order they are named."
  (for-each (lambda (task) (release-run (list "maak" task) #:verbose? #t))
            release-gate))

(define (release-commit! version notes)
  "Commit the release VERSION, and return what was committed.

A repository whose version lives in the tag has nothing to write into the tree,
and the release commit is still the record the tag points at, so it is allowed
to be empty."
  (let ((message (maak-fmt (string-append "chore: Release v~a\n\n"
                                          "Write ~a into the files that carry the version, "
                                          "and the notes\nthat say what the release is.\n\n~a")
                           version version notes)))
    (release-git (list "commit" "--allow-empty" "--all" "-m" message) #:verbose? #t)
    message))

(define (release-tag! version)
  "Tag the release commit, and return the tag."
  (let ((tag (maak-fmt "v~a" version)))
    (if (member tag (release-git-tags))
      (maak-task-error "release: ~a is already a tag; bump the version first"
                       #:args (list tag)
                       #:hint "Write the next version into the version source.")
      (begin
        (release-git-tag tag #:message (maak-fmt "~a ~a" package-name version))
        tag))))

(define (release-publish! version notes)
  "Push the release, and open it on the forge unless the tag workflow does."
  (let ((tag (maak-fmt "v~a" version))
        (branch (string-trim-both
                 (release-git-output (list "rev-parse" "--abbrev-ref" "HEAD")))))
    (release-git (list "push" "origin" branch) #:verbose? #t)
    (release-git (list "push" "origin" tag) #:verbose? #t)
    (if release-by-workflow?
      (log-info "Tagged ~a; the tag workflow publishes the release." tag)
      (begin
        (release-run (list "gh" "release" "create" tag
                           "--title" (maak-fmt "~a ~a" package-name version)
                           "--notes" (release-body version notes))
                     #:verbose? #t)
        (log-info "Released ~a ~a." package-name version)))))

;;; ---- The tasks ------------------------------------------------------------

(define (version)
  "Print the version this checkout would be released as."
  (log-info "~a ~a" package-name (release-version)))

(define (version-check)
  "Check that every file that names the version names the same one.

This is the reading half of `sync-version', and what a pipeline runs: a copy
that drifted is a release that would ship two answers to what it is."
  (let* ((version (release-version))
         (wrong (append (release-disagreements version)
                        (map (lambda (file)
                               (cons file "is named for another version"))
                             (release-stale-names version)))))
    (if (null? wrong)
      (log-info "Every file that names the version says ~a~a."
                version
                (if (null? version-copies)
                  ""
                  (maak-fmt " (~a file~a)"
                            (length version-copies)
                            (if (= 1 (length version-copies)) "" "s"))))
      (begin
        (for-each (lambda (each)
                    (log-error "~a says ~a" (car each) (cdr each)))
                  wrong)
        (maak-task-error "version-check: ~a file(s) disagree with ~a"
                         #:args (list (length wrong) version)
                         #:hint "Run `maak sync-version' to write the copies.")))))

(define (sync-version)
  "Write the version source's version into every file that carries a copy."
  (let* ((version (release-version))
         (changed (release-sync! version))
         (renamed (begin (release-refresh!) (release-rename! version))))
    (when (null? changed)
      (log-info "Every copy already says ~a." version))
    (for-each (lambda (file) (log-info "Wrote ~a into ~a." version file))
              changed)
    (for-each (lambda (pair)
                (log-info "Renamed ~a to ~a." (car pair) (cdr pair)))
              renamed)))

(define* (release #:optional version notes)
  "Cut a release: the copies, the notes, the gate, the commit, the tag, the push.

With VERSION, the version moves to it first -- written into the version source
-- and without one the version already written is released.  NOTES is what the
release says about itself: a sentence, or the name of a file that holds it.
They go into the changelog, the Debian changelog, the distribution recipe, and
the release on the forge.

The worktree has to be clean before this runs, so that the release commit is
the release and not everything a reader had in progress.  A version whose tag
already exists is refused rather than retagged, and a release whose gate fails
is not committed at all."
  (when (release-git-dirty?)
    (maak-task-error "release: the worktree is not clean"
                     #:hint "Commit or stash what is in progress, then run it again."))
  (let* ((version (if version
                    (begin
                      (unless (release-match "^([0-9]+\\.[0-9]+\\.[0-9]+)$" version)
                        (maak-task-error "release: ~a does not look like a version"
                                         #:args (list version)
                                         #:hint "Name one as X.Y.Z."))
                      (when version-source
                        (let ((text (release-text version-source)))
                          (unless text
                            (maak-task-error "release: no ~a in the working tree"
                                             #:args (list version-source)))
                          (release-write version-source
                                         (release-rewrite version-source-pattern
                                                          text version))))
                      version)
                    (release-version)))
         (tag (maak-fmt "v~a" version))
         (notes (release-notes-text version notes)))
    (when (member tag (release-git-tags))
      (maak-task-error "release: ~a is already a tag; bump the version first"
                       #:args (list tag)
                       #:hint "Run `maak release X.Y.Z' with the next version."))
    (log-info "Releasing ~a ~a." package-name version)
    (release-sync! version)
    (release-refresh!)
    (release-rename! version)
    (release-changelog! version notes)
    (release-debian! version notes)
    (release-spec! version notes)
    (let ((wrong (release-disagreements version)))
      (unless (null? wrong)
        (for-each (lambda (each) (log-error "~a says ~a" (car each) (cdr each)))
                  wrong)
        (maak-task-error "release: the copies do not agree on ~a" #:args (list version))))
    (release-gate!)
    (release-commit! version notes)
    (release-tag! version)
    (release-publish! version notes)))

;;; The procedures above are what the tasks are made of, not tasks of their own:
;;; the module's export list names the four tasks a project runs, and maak reads
;;; the task list from it.
