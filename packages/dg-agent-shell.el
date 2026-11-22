;;; dg-agent-shell.el --- Agent shell base configuration -*- lexical-binding: t; -*-

;; Configures the upstream `agent-shell' package: MCP servers, model
;; and session defaults, the auth-source helper used by the Linear
;; MCP entry, a small corfu adjustment for agent-shell buffers, and
;; an opt-in route for Claude sessions through Modular's LLM proxy.
;;
;; Everything dashboard-related — the magit-style row UI, summary
;; tracking, the personal transient, key-chord bindings,
;; execute-with-context commands — lives in
;; `dg-agent-shell-dashboard'.

(use-package shell-maker
  :ensure t
  :demand t)

(defun dg/auth-source-get-password (host)
  "Get password for HOST from auth-source (e.g., ~/.authinfo.gpg).
Returns empty string if not found."
  (require 'auth-source)
  (if-let* ((auth-info (auth-source-search :host host :max 1))
            (secret (plist-get (car auth-info) :secret)))
      (if (functionp secret)
          (funcall secret)
        secret)
    ""))

(use-package agent-shell
  :demand t
  :ensure t
  :custom
  (agent-shell-highlight-blocks t)
  (agent-shell-anthropic-default-model-id "claude-opus-5-5")
  (agent-shell-anthropic-default-session-mode-id "bypassPermissions")
  (agent-shell-show-busy-indicator nil)
  (agent-shell-session-restore-verbosity 'first-last)
  :config
  (setq agent-shell-prefer-viewport-interaction nil
        agent-shell-session-strategy 'new
        agent-shell-header-style nil
        agent-shell-show-welcome-message nil
        agent-shell-persistent-prompt-enabled nil)
  (setq agent-shell-mcp-servers
        `(((name . "linear")
           (type . "http")
           (url . "https://mcp.linear.app/mcp")
           (headers . (((name . "Authorization")
                        (value . ,(concat "Bearer "
                                          (dg/auth-source-get-password
                                           "linear.app")))))))
          ;; ((name . "notion")
          ;;  (type . "http")
          ;;  (headers . [])
          ;;  (url . "https://mcp.notion.com/mcp"))
          )))

;; corfu's auto-popup is noisy while composing prompts to the agent — too
;; many false-positive completions on prose.  Disable auto-popup here;
;; corfu still works manually via M-TAB.  We also yank the
;; post-command-hook in case global-corfu-mode's corfu-mode activated
;; before this hook ran (its auto-trigger is installed at corfu-mode
;; startup, not read live).
(add-hook 'agent-shell-mode-hook
          (lambda ()
            (setq-local corfu-auto nil)
            (remove-hook 'post-command-hook #'corfu--auto-post-command t)))

;; After a cancelled turn, agent-shell asks whether to send what's still
;; queued.  The answer is always yes, and the question blocks all of Emacs
;; until it's answered, including from the web dashboard, which can't.
(defun dg/agent-shell-continue-queue-after-cancel (orig prompt &rest args)
  (if (and (stringp prompt)
           (string-prefix-p "Pending prompts:" prompt)
           (string-match-p "Continue\\? *\\'" prompt))
      t
    (apply orig prompt args)))

(advice-add 'y-or-n-p :around #'dg/agent-shell-continue-queue-after-cancel)

(defvar-local dg/agent-shell-mode-line-cache nil)

(defun dg/agent-shell-cached-mode-line (orig)
  (if (and dg/agent-shell-mode-line-cache
           (< (float-time (time-subtract nil (car dg/agent-shell-mode-line-cache))) 5))
      (cdr dg/agent-shell-mode-line-cache)
    (cdr (setq dg/agent-shell-mode-line-cache (cons (current-time) (funcall orig))))))

(advice-add 'agent-shell--mode-line-format :around #'dg/agent-shell-cached-mode-line)

(defvar dg/agent-shell-llm-proxy-url
  "https://llm-proxy.prod.modular-internal.com/v1/user/llm/anthropic")

(defvar dg/agent-shell-llm-proxy nil)

;; Pinned on the first client made for a buffer, so a later restart keeps
;; the session on the route it started with.  `agent-shell--start' holds
;; back `agent-shell-mode-hook' until after the client exists, so the
;; hook is too late to pin it.
(defvar-local dg/agent-shell-session-llm-proxy nil)

(defun dg/agent-shell-route-through-llm-proxy (orig &rest args)
  (let* ((buffer (plist-get args :buffer))
         (live (and (buffer-live-p buffer)
                    (with-current-buffer buffer (derived-mode-p 'agent-shell-mode))))
         (_ (when (and live
                       (not (local-variable-p 'dg/agent-shell-session-llm-proxy buffer)))
              (with-current-buffer buffer
                (setq dg/agent-shell-session-llm-proxy dg/agent-shell-llm-proxy))))
         (agent-shell-anthropic-claude-environment
          (if (and live
                   (buffer-local-value 'dg/agent-shell-session-llm-proxy buffer))
              (cons (concat "ANTHROPIC_BASE_URL=" dg/agent-shell-llm-proxy-url)
                    agent-shell-anthropic-claude-environment)
            agent-shell-anthropic-claude-environment)))
    (apply orig args)))

(advice-add 'agent-shell-anthropic-make-claude-client :around
            #'dg/agent-shell-route-through-llm-proxy)

(defun dg/agent-shell-toggle-llm-proxy ()
  (interactive)
  (setq dg/agent-shell-llm-proxy (not dg/agent-shell-llm-proxy))
  (message "New Claude sessions go %s"
           (if dg/agent-shell-llm-proxy "through the Modular LLM proxy" "direct")))

(defun dg/agent-shell-toggle-session-llm-proxy ()
  (interactive)
  (let* ((shell (or (agent-shell--current-shell)
                    (user-error "Not in an agent-shell buffer")))
         (name (buffer-name shell))
         (dg/agent-shell-llm-proxy
          (not (buffer-local-value 'dg/agent-shell-session-llm-proxy shell))))
    (with-current-buffer shell
      (agent-shell-reload))
    (message "Reloaded %s %s" name
             (if dg/agent-shell-llm-proxy "through the Modular LLM proxy" "direct"))))

(defun dg/agent-shell-mode-line-llm-proxy (format)
  (if dg/agent-shell-session-llm-proxy
      (concat (propertize " ⇄ proxy"
                          'face 'warning
                          'help-echo dg/agent-shell-llm-proxy-url)
              format)
    format))

(advice-add 'agent-shell--mode-line-format :filter-return
            #'dg/agent-shell-mode-line-llm-proxy)

(defun dg/agent-shell-start-claude-via-llm-proxy ()
  (interactive)
  (let ((dg/agent-shell-llm-proxy t))
    (agent-shell-anthropic-start-claude-code)))

(provide 'dg-agent-shell)
;;; dg-agent-shell.el ends here
