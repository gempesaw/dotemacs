;;; -*- lexical-binding: t; -*-

(use-package agent-shell-browser
  :load-path "~/opt/agent-shell-browser"
  :demand t
  :custom
  (agent-shell-browser-new-session-directory "~/opt/infra"))

(use-package agent-shell-browser-dashboard
  :load-path "~/opt/agent-shell-browser"
  :demand t
  :after (agent-shell-browser agent-shell-dashboard)
  :config
  (agent-shell-browser-dashboard-mode 1))
