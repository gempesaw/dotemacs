;;; dg-agent-shell-console.el --- Run an agent's shell snippets yourself -*- lexical-binding: t; -*-

;; When the agent won't run a command, run it yourself.  Each
;; agent-shell session gets a ghostel console, rooted in the session's
;; worktree when one is known, that drops down from the bottom of the
;; frame.  Shell code blocks in the agent's replies carry a "▶ run"
;; hint; clicking it, or C-c ! anywhere, walks the snippet one command
;; at a time: run, skip, edit, run the rest, or quit.
;;
;;   C-c !   run the snippet at point, else the nearest one above
;;   C-c ~   toggle the session's console

(require 'subr-x)
(require 'text-property-search)

(defvar dg/agent-shell-console-languages
  '("bash" "sh" "shell" "zsh" "console" "shellsession"))

(defvar dg/agent-shell-console-height 0.3)

(defvar-local dg/agent-shell-console--buffer nil)

(defvar-local dg/agent-shell-console--session nil)

(defun dg/agent-shell-console--session-at-point ()
  (cond
   ((derived-mode-p 'agent-shell-mode) (current-buffer))
   ((buffer-live-p dg/agent-shell-console--session) dg/agent-shell-console--session)
   ((and (fboundp 'agent-shell--current-shell) (ignore-errors (agent-shell--current-shell))))
   ((fboundp 'dg/agent-shell-dashboard--default-buffer)
    (ignore-errors (dg/agent-shell-dashboard--default-buffer)))))

(defun dg/agent-shell-console--directory (session)
  (or (and (boundp 'dg/agent-shell-dashboard--buffer-worktree)
           (buffer-local-value 'dg/agent-shell-dashboard--buffer-worktree session))
      (buffer-local-value 'default-directory session)))

(defun dg/agent-shell-console--get (session)
  (let ((existing (buffer-local-value 'dg/agent-shell-console--buffer session)))
    (if (buffer-live-p existing)
        existing
      (let ((console (let ((default-directory (dg/agent-shell-console--directory session)))
                       (save-window-excursion (ghostel '(4))))))
        (with-current-buffer console
          (setq dg/agent-shell-console--session session))
        (with-current-buffer session
          (setq dg/agent-shell-console--buffer console))
        console))))

(defun dg/agent-shell-console--show (console)
  (display-buffer console
                  `((display-buffer-in-side-window)
                    (side . bottom)
                    (slot . 0)
                    (window-height . ,dg/agent-shell-console-height))))

(defun dg/agent-shell-console-toggle ()
  (interactive)
  (let* ((session (or (dg/agent-shell-console--session-at-point)
                      (user-error "Not in an agent-shell session")))
         (console (buffer-local-value 'dg/agent-shell-console--buffer session))
         (window (and (buffer-live-p console) (get-buffer-window console))))
    (if window
        (progn
          (delete-window window)
          (when-let* ((session-window (get-buffer-window session)))
            (select-window session-window)))
      (select-window (dg/agent-shell-console--show
                      (dg/agent-shell-console--get session))))))

(defun dg/agent-shell-console--language (body-start)
  (let ((start (or (previous-single-property-change
                    body-start 'agent-shell-markdown-source-block-rendered)
                   (point-min))))
    (car (split-string (buffer-substring-no-properties start body-start)))))

(defun dg/agent-shell-console--block (pos)
  (save-excursion
    (let ((match
           (cond
            ((get-text-property pos 'agent-shell-markdown-source-block-body)
             (goto-char (or (previous-single-property-change
                             (1+ pos) 'agent-shell-markdown-source-block-body)
                            (point-min)))
             (text-property-search-forward 'agent-shell-markdown-source-block-body t t))
            ((get-text-property pos 'agent-shell-markdown-source-block-rendered)
             (goto-char (or (previous-single-property-change
                             (1+ pos) 'agent-shell-markdown-source-block-rendered)
                            (point-min)))
             (text-property-search-forward 'agent-shell-markdown-source-block-body t t))
            (t
             (goto-char pos)
             (let (found candidate)
               (while (and (not found)
                           (setq candidate (text-property-search-backward
                                            'agent-shell-markdown-source-block-body t t)))
                 (when (member (dg/agent-shell-console--language
                                (prop-match-beginning candidate))
                               dg/agent-shell-console-languages)
                   (setq found candidate)))
               found)))))
      (when match
        (buffer-substring-no-properties (prop-match-beginning match)
                                        (prop-match-end match))))))

(defun dg/agent-shell-console--commands (text)
  (let ((lines (split-string text "\n")))
    (if (seq-some (lambda (line) (string-match-p "\\`[ \t]*\\$ " line)) lines)
        (delq nil (mapcar (lambda (line)
                            (when (string-match "\\`[ \t]*\\$ \\(.*\\)" line)
                              (match-string 1 line)))
                          lines))
      (let (commands current heredoc)
        (dolist (line lines)
          (cond
           (heredoc
            (setq current (concat current "\n" line))
            (when (string= (string-trim line) heredoc)
              (push current commands)
              (setq current nil heredoc nil)))
           ((and (null current)
                 (or (string-blank-p line) (string-match-p "\\`[ \t]*#" line))))
           (t
            (setq current (if current (concat current "\n" line) line))
            (cond
             ((string-match "<<-?[ \t]*['\"]?\\([A-Za-z_][A-Za-z0-9_]*\\)['\"]?" line)
              (setq heredoc (match-string 1 line)))
             ((string-match-p "\\(\\\\\\|&&\\||\\)[ \t]*\\'" line))
             (t
              (push current commands)
              (setq current nil))))))
        (when current
          (push current commands))
        (nreverse commands)))))

(defun dg/agent-shell-console--submit (console command)
  (with-current-buffer console
    (ghostel-paste-string command)
    (ghostel-send-key "return")
    (when (fboundp 'dg-ghostel--record-input)
      (dg-ghostel--record-input command))))

(defun dg/agent-shell-console-run-snippet (&optional pos)
  (interactive)
  (let* ((session (or (dg/agent-shell-console--session-at-point)
                      (user-error "Not in an agent-shell session")))
         (snippet (or (if (or pos (eq session (current-buffer))
                              (derived-mode-p 'agent-shell-viewport-view-mode
                                              'agent-shell-viewport-edit-mode))
                          (dg/agent-shell-console--block (or pos (point)))
                        (with-current-buffer session
                          (dg/agent-shell-console--block (point-max))))
                      (user-error "No shell snippet at or above point")))
         (commands (or (dg/agent-shell-console--commands snippet)
                       (user-error "No commands in that block")))
         (console (dg/agent-shell-console--get session))
         (all nil))
    (dg/agent-shell-console--show console)
    (catch 'quit
      (while commands
        (let ((command (pop commands)))
          (if all
              (dg/agent-shell-console--submit console command)
            (pcase (car (read-multiple-choice
                         (format "%s\n\n%s" command
                                 (if commands (format "(%d more after this)" (length commands)) "(last one)"))
                         '((?y "run") (?n "skip") (?e "edit") (?a "run all") (?q "quit"))))
              (?y (dg/agent-shell-console--submit console command))
              (?e (dg/agent-shell-console--submit console (read-string "Run: " command)))
              (?a (setq all t)
                  (dg/agent-shell-console--submit console command))
              (?q (throw 'quit nil)))))))))

(defun dg/agent-shell-console-run-at-click (event)
  (interactive "e")
  (let ((start (event-start event)))
    (with-selected-window (posn-window start)
      (dg/agent-shell-console-run-snippet (posn-point start)))))

(defvar dg/agent-shell-console--hint
  (propertize "   ▶ run  C-c !"
              'face 'shadow
              'mouse-face 'highlight
              'help-echo "Run this snippet in the session's console, one command at a time"
              'keymap (let ((map (make-sparse-keymap)))
                        (define-key map [mouse-1] #'dg/agent-shell-console-run-at-click)
                        map)))

(defun dg/agent-shell-console--add-hints (&rest _)
  (ignore-errors
    (save-excursion
      (goto-char (point-min))
      (let (match)
        (while (setq match (text-property-search-forward
                            'face 'agent-shell-markdown-source-block-language
                            (lambda (want have) (memq want (ensure-list have)))))
          (let* ((end (prop-match-end match))
                 (language (car (split-string (buffer-substring-no-properties
                                               (prop-match-beginning match) end)))))
            (when (and (member language dg/agent-shell-console-languages)
                       (not (seq-find (lambda (overlay) (overlay-get overlay 'dg-console-hint))
                                      (overlays-in end end))))
              (let ((overlay (make-overlay end end nil t nil)))
                (overlay-put overlay 'dg-console-hint t)
                (overlay-put overlay 'after-string dg/agent-shell-console--hint)))))))))

(with-eval-after-load 'agent-shell-markdown
  (advice-add 'agent-shell-markdown--style-source-blocks
              :after #'dg/agent-shell-console--add-hints))

(with-eval-after-load 'agent-shell
  (define-key agent-shell-mode-map (kbd "C-c !") #'dg/agent-shell-console-run-snippet)
  (define-key agent-shell-mode-map (kbd "C-c ~") #'dg/agent-shell-console-toggle))

(with-eval-after-load 'agent-shell-viewport
  (dolist (map (list agent-shell-viewport-view-mode-map agent-shell-viewport-edit-mode-map))
    (define-key map (kbd "C-c !") #'dg/agent-shell-console-run-snippet)
    (define-key map (kbd "C-c ~") #'dg/agent-shell-console-toggle)))

(with-eval-after-load 'ghostel
  (define-key ghostel-mode-map (kbd "C-c ~") #'dg/agent-shell-console-toggle))

(defun dg/agent-shell-console-web-run (session command)
  (let ((console (dg/agent-shell-console--get session)))
    (dg/agent-shell-console--show console)
    (dg/agent-shell-console--submit console command)))

(defun dg/agent-shell-console-web-text (session)
  (let ((console (buffer-local-value 'dg/agent-shell-console--buffer session)))
    (if (buffer-live-p console)
        (with-current-buffer console
          (string-trim-right
           (buffer-substring-no-properties (max (point-min) (- (point-max) 8000))
                                           (point-max))))
      "")))

(with-eval-after-load 'agent-shell-dashboard-web
  (setq agent-shell-dashboard-web-console-run-function #'dg/agent-shell-console-web-run
        agent-shell-dashboard-web-console-split-function #'dg/agent-shell-console--commands
        agent-shell-dashboard-web-console-text-function #'dg/agent-shell-console-web-text
        agent-shell-dashboard-web-console-open-function
        (lambda (session) (dg/agent-shell-console--show (dg/agent-shell-console--get session)))))

(provide 'dg-agent-shell-console)
;;; dg-agent-shell-console.el ends here
