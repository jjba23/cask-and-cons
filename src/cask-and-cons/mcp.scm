;;; cask-and-cons

;;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; SPDX-License-Identifier: MIT

;;; MCP server configuration (Atlassian Rovo / Teamwork Graph) for the
;;; GitHub Copilot JetBrains plugin, the Copilot CLI and ECA.

(define-module (cask-and-cons mcp)
  #:declarative? #f
  #:use-module (cask-and-cons prelude)
  #:use-module (ice-9 match)
  #:use-module (ice-9 popen)
  #:use-module (ice-9 textual-ports)
  #:use-module (srfi srfi-1)
  #:export (mcp-servers
            copilot-allowed-urls
            install-mcp-config
            mcp-token-set
            mcp-token-check))

(define beast-url "https://beast.ah.technology/api/mcp-actions/v1/read")
(define beast-token-file "~/.secrets/beast-mcp.gpg")

(define mcp-servers
  (make-parameter
   ;; Each entry is (name url header ...).  A header is either
   ;;   (header . env-var)           the value is read from the environment
   ;;   (header gpg file [prefix])   the value is the decrypted content of the
   ;;                                gpg-encrypted FILE, prepended with PREFIX
   ;; The secret itself is never written to the config.  Servers with a gpg
   ;; header are only written for ECA, the only client that can run a command
   ;; to obtain a header value.
   `(("grafana-mcp"
      "https://grafana-mcp-technl.cerebro.prd.k8s.ah.technology/mcp"
      ("X-Grafana-Api-Key" . "GRAFANA_SERVICE_ACCOUNT_TOKEN"))
     ("beast-portal"
      ,beast-url
      ("Authorization" gpg ,beast-token-file "Bearer ")))))

(define copilot-allowed-urls
  (make-parameter
   '("https://github.com"
     "https://api.github.com"
     "https://docs.github.com")))

(define (home)
  (or (getenv "HOME") "/tmp"))

(define (expand-home path)
  "@var{path} with a leading ~ replaced by the home directory."
  (if (and (> (string-length path) 0) (char=? (string-ref path 0) #\~))
    (string-append (home) (substring path 1))
    path))

(define (gpg-header? h)
  (and (pair? (cdr h)) (eq? 'gpg (cadr h))))

(define (gpg-file h)
  (expand-home (caddr h)))

(define (missing-secret h)
  "A description of what is missing for header @var{h}, or #f if it is there."
  (if (gpg-header? h)
    (and (not (file-exists? (gpg-file h))) (gpg-file h))
    (let ((v (getenv (cdr h))))
      (and (or (not v) (string-null? v)) (string-append (cdr h) " (env)")))))

(define (active-mcp-servers)
  "The servers of @var{mcp-servers} whose secrets are all available (env var
set, gpg file present); the others are skipped with a warning instead of
emitting a broken config."
  (filter (lambda (s)
            (let ((missing (filter-map missing-secret (cddr s))))
              (when (pair? missing)
                (log-warning (string-append "Skipping MCP server ~a: ~a not "
                                            "available (provide it and re-run "
                                            "install-mcp)")
                             (car s)
                             (string-join missing ", ")))
              (null? missing)))
          (mcp-servers)))

(define (env-only-servers)
  "Active servers that can be configured for clients without command
interpolation: none of their headers come from gpg."
  (remove (lambda (s) (any gpg-header? (cddr s))) (active-mcp-servers)))

(define (mkdir-p dir)
  "Create @var{dir} and any missing parents."
  (unless (file-exists? dir)
    (mkdir-p (dirname dir))
    (mkdir dir)))

;;; Minimal JSON emitter.  Objects are `(obj (key . value) ...)', arrays
;;; are plain lists, strings/#t/#f map directly.
(define (json-string s)
  (string-append "\"" (string-join (map (lambda (c)
                                          (case c
                                            [(#\") "\\\""]
                                            [(#\\) "\\\\"]
                                            [(#\newline) "\\n"]
                                            [else (string c)]))
                                        (string->list s)) "") "\""))

(define (json x indent)
  (let ((pad (make-string (* 2 indent) #\space))
        (pad+ (make-string (* 2 (+ indent 1)) #\space)))
    (match x
      [('obj . pairs)
       (if (null? pairs)
         "{}"
         (string-append "{\n"
                        (string-join (map (lambda (p)
                                            (string-append pad+
                                                           (json-string (car p))
                                                           ": "
                                                           (json (cdr p)
                                                                 (+ indent 1))))
                                          pairs) ",\n")
                        "\n" pad "}"))]
      [(? string?) (json-string x)]
      [#t "true"]
      [#f "false"]
      [(? list?) (string-append "["
                                (string-join (map (lambda (i)
                                                    (json i indent)) x) ", ")
                                "]")])))

(define (headers-obj headers expand)
  "Headers as a JSON object, each value being @var{expand} of its header."
  `("headers" . (obj ,@(map (lambda (h)
                              `(,(car h) unquote (expand h)))
                            headers))))

(define (servers-json servers key extra expand)
  "Build the document with @var{servers} under @var{key}; @var{extra} is a list of
additional (name . value) pairs merged into each server entry."
  (string-append
   (json `(obj (,key . (obj ,@(map (lambda (s)
                                     `(,(car s) . (obj ("type" . "http")
                                                       ("url" unquote (cadr s))
                                                       ,@(if (null? (cddr s))
                                                           '()
                                                           (list (headers-obj
                                                                  (cddr s)
                                                                  expand)))
                                                       ,@extra)))
                                   servers))))
         0)
   "\n"))

(define (write-json! dir name contents)
  (mkdir-p dir)
  (install-config-file! #:name name #:dir dir #:contents contents))

(define (install-mcp-config)
  (log-info "Installing MCP configuration (JetBrains, Copilot CLI, ECA)")
  (load-local-overrides '(cask-and-cons mcp) 'mcp-settings)
  ;; GitHub Copilot for JetBrains
  (write-json! (format #f "~a/.config/github-copilot/intellij" (home))
               "mcp.json"
               (servers-json (env-only-servers) "servers" '()
                             (lambda (h) (string-append "${env:" (cdr h) "}"))))
  ;; GitHub Copilot CLI
  (write-json! (format #f "~a/.copilot" (home))
               "mcp-config.json"
               (servers-json (env-only-servers) "mcpServers"
                             '(("tools" . ("*")))
                             (lambda (h) (string-append "${" (cdr h) "}"))))
  ;; Copilot CLI user settings.  Mouse support is off so the terminal keeps
  ;; selection and copy/paste to itself.
  (write-json! (format #f "~a/.copilot" (home))
               "settings.json"
               (string-append
                (json `(obj ("mouse" . #f)
                            ("allowedUrls" unquote (copilot-allowed-urls)))
                      0)
                "\n"))
  ;; ECA (remote servers only need a url; gpg secrets via ${cmd:...})
  (let* ((header-value (lambda (h)
                         (if (gpg-header? h)
                           (string-append (if (pair? (cdddr h)) (cadddr h) "")
                                          "${cmd:gpg --quiet --decrypt "
                                          (gpg-file h) "}")
                           (string-append "${env:" (cdr h) "}"))))
         (eca-server (lambda (s)
                       `(,(car s) . (obj ("url" unquote (cadr s))
                                         ,@(if (null? (cddr s))
                                             '()
                                             (list (headers-obj (cddr s) header-value))))))))
    (write-json! (format #f "~a/.config/eca" (home))
                 "config.json"
                 (json `(obj ("mcpServers"
                              . (obj ,@(map eca-server (active-mcp-servers)))))
                       0)))
  (log-success "Installed MCP configuration"))

;;; ====== Beast token ======

(define token-chars
  (char-set-union char-set:letter+digit (string->char-set "_-.~+/=")))

(define (clean-token raw)
  "The token inside @var{raw}, or #f.  The clipboard or a terminal paste may
carry whitespace and escape sequences around it, so everything before the
@samp{beast_mcp_} prefix is dropped and only token characters are kept."
  (let ((start (string-contains raw "beast_mcp_")))
    (and start
      (let ((token (string-filter (lambda (c) (char-set-contains? token-chars c))
                                  (car (string-split (substring raw start)
                                                     char-set:whitespace)))))
        (and (not (string-null? token)) token)))))

(define (read-clipboard)
  (let* ((port (open-input-pipe "pbpaste"))
         (text (get-string-all port)))
    (close-pipe port)
    text))

(define (mcp-token-set)
  "Encrypt the Beast MCP token on the clipboard to ~/.secrets/beast-mcp.gpg.

Copy the token, then run this.  The token is cleaned of stray whitespace and
terminal escape sequences, encrypted to your default gpg key, and the
clipboard is cleared.  Run it again to rotate the token."
  (let ((token (clean-token (read-clipboard)))
        (file (expand-home beast-token-file)))
    (unless token
      (log-error "The clipboard holds no Beast token (beast_mcp_...); copy it first")
      (exit 1))
    (mkdir-p (dirname file))
    (let ((port (open-pipe* OPEN_WRITE "gpg" "--quiet" "--batch" "--yes"
                            "--trust-model" "always" "--default-recipient-self"
                            "--encrypt" "-o" file)))
      (display token port)
      (unless (zero? (status:exit-val (close-pipe port)))
        (log-error "gpg failed to encrypt the token")
        (exit 1)))
    (chmod file #o600)
    (system* "sh" "-c" "printf '' | pbcopy")
    (log-success "Stored the Beast token (~a characters) in ~a; clipboard cleared"
                 (string-length token) file)))

(define (mcp-token-check)
  "Check that the stored Beast token decrypts and that Beast accepts it.

Sends an MCP initialize request; HTTP 200 means the token works, 401 or 403
that it is wrong or expired.  The token is never printed."
  (let ((file (expand-home beast-token-file)))
    (unless (file-exists? file)
      (log-error "~a does not exist; run mcp-token-set" file)
      (exit 1))
    (let* ((cmd (string-append
                 "gpg --quiet --decrypt '" file "' | "
                 "{ printf 'Authorization: Bearer '; cat; } | "
                 "curl -s -o /dev/null -w '%{http_code}' -H @- "
                 "-H 'Accept: application/json, text/event-stream' "
                 "-H 'Content-Type: application/json' "
                 "-d '{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"initialize\","
                 "\"params\":{\"protocolVersion\":\"2025-03-26\","
                 "\"capabilities\":{},\"clientInfo\":{\"name\":\"caco\","
                 "\"version\":\"1\"}}}' " beast-url))
           (port (open-input-pipe cmd))
           (code (string-trim-both (get-string-all port))))
      (close-pipe port)
      (if (string=? code "200")
        (log-success "Beast accepts the token (HTTP 200)")
        (begin
          (log-error "Beast answered HTTP ~a; run mcp-token-set with a fresh token"
                     code)
          (exit 1))))))
