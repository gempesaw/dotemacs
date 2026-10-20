;;; -*- lexical-binding: t; -*-

(defvar dg-use-ghostel t)

(defun dg-ghostel-name-by-cwd (_title)
  (format "*ghostel<%s>*" (abbreviate-file-name default-directory)))

(defun dg-ghostel-display-split-right (buffer alist)
  "Display BUFFER in a window right of the selected one, then balance.
A `display-buffer' action function. Balances explicitly because display
actions split through the internal `split-window', which the
balance-windows advice on the interactive `split-window-right' never
sees. Deliberately not `display-buffer-in-direction': that nests the old
and new windows in a sealed combination which `balance-windows' then
treats as a single unit, leaving the original window crushed."
  (let ((win (or (get-buffer-window buffer)
                 (split-window (selected-window) nil 'right))))
    (window--display-buffer buffer win 'window alist)
    (balance-windows)
    win))

(defvar dg-ghostel-display-action
  (list #'dg-ghostel-display-split-right)
  "`display-buffer' action putting a terminal beside the current window.")

(defun dg-ghostel-new-here ()
  "Open a new ghostel in a fresh window to the right of the current one.
Split first with `split-window-right' — the balance-windows advice lives
on that command, so the layout stays even — then let ghostel display into
the already-selected new window, which its own same-window display action
does natively. No `display-buffer-overriding-action': overriding ghostel's
display produced extra splits and crushed windows."
  (interactive)
  (select-window (split-window-right))
  (ghostel '(4)))

(defvar dg-ghostel-switch-exclude-regexp "\\`\\*pulumi\\*")

(defvar-local dg-ghostel--last-command nil)

(defvar-local dg-ghostel--last-command-time nil)

(defvar-local dg-ghostel--seed-head nil)

(defun dg-ghostel--note-command (&rest _)
  (let ((head (car ghostel--line-mode-history)))
    (setq dg-ghostel--last-command-time (current-time))
    (unless (eq head dg-ghostel--seed-head)
      (setq dg-ghostel--last-command head))))

(defun dg-ghostel--switch-buffers ()
  (let ((bufs (--filter (with-current-buffer it
                          (and (derived-mode-p 'ghostel-mode)
                               (not (string-match-p dg-ghostel-switch-exclude-regexp
                                                    (buffer-name it)))))
                        (buffer-list))))
    (-sort (lambda (a b)
             (let ((ta (buffer-local-value 'dg-ghostel--last-command-time a))
                   (tb (buffer-local-value 'dg-ghostel--last-command-time b)))
               (cond ((and ta tb) (time-less-p tb ta))
                     (ta t)
                     (tb nil))))
           bufs)))

(defun dg-ghostel--switch-annotation (name)
  (when-let* ((buf (get-buffer name))
              (cmd (buffer-local-value 'dg-ghostel--last-command buf)))
    (concat "  " (propertize (s-truncate 70 (s-collapse-whitespace cmd))
                             'face 'completions-annotations))))

(defun dg-ghostel-switch-or-create ()
  (interactive)
  (let ((bufs (dg-ghostel--switch-buffers)))
    (if (null bufs)
        (dg-ghostel-new-here)
      (let* ((names (-map #'buffer-name bufs))
             (table (lambda (string pred action)
                      (if (eq action 'metadata)
                          '(metadata (display-sort-function . identity)
                                     (cycle-sort-function . identity)
                                     (annotation-function . dg-ghostel--switch-annotation))
                        (complete-with-action action names string pred))))
             (choice (completing-read "Ghostel: " table)))
        (if (get-buffer choice)
            (switch-to-buffer choice)
          (dg-ghostel-new-here))))))

(defun dg-ghostel-exec (&optional cmd _sentinel-arg)
  (interactive)
  (let* ((command (if cmd (format "%s && exit" cmd) ""))
         (buf (save-window-excursion (ghostel '(4)))))
    (when (posframe-workable-p)
      (posframe-show buf
                     :position (point)
                     :poshandler #'posframe-poshandler-frame-center
                     :min-width 180
                     :min-height 30
                     :border-width 2
                     :border-color "white"
                     :accept-focus t)
      (with-current-buffer buf
        (add-hook 'ghostel-exit-functions
                  (lambda (b _event) (posframe-delete-frame b))
                  nil t)
        (unless (string-empty-p command)
          (ghostel-send-string command)
          (ghostel-send-key "return"))))))

(defun dg-maybe-ghostel-new-here ()
  (interactive)
  (if dg-use-ghostel
      (dg-ghostel-new-here)
    (create-new-shell-here)))

(defun dg-maybe-ghostel-switch-or-create ()
  (interactive)
  (if dg-use-ghostel
      (dg-ghostel-switch-or-create)
    (switch-to-shell-or-create)))

(defun dg-ghostel--record-input (cmd)
  (unless (string-empty-p cmd)
    (when (derived-mode-p 'ghostel-mode)
      (unless (equal cmd (car ghostel--line-mode-history))
        (push cmd ghostel--line-mode-history)
        (when (> (length ghostel--line-mode-history) ghostel-line-mode-history-size)
          (setcdr (nthcdr (1- ghostel-line-mode-history-size)
                          ghostel--line-mode-history)
                  nil)))
      (setq ghostel--line-mode-history-index nil))
    (let ((f (expand-file-name dg-ghostel-history-file)))
      (when (file-writable-p f)
        (write-region (concat cmd "\n") nil f 'append 'silent)))))

(defun dg-maybe-ghostel-submit (cmd)
  (if dg-use-ghostel
      (progn (ghostel-send-string cmd)
             (ghostel-send-key "return")
             (dg-ghostel--record-input cmd))
    (insert cmd)
    (comint-send-input nil t)))

(defun dg-maybe-ghostel-type (str)
  (if dg-use-ghostel
      (ghostel-send-string str)
    (insert str)))

(defun dg-maybe-ghostel-exec (&optional cmd sentinel-arg)
  (interactive)
  (if dg-use-ghostel
      (dg-ghostel-exec cmd sentinel-arg)
    (dg-shell-exec cmd sentinel-arg)))

(defun dg-ghostel-beginning-of-input-or-bol ()
  (interactive "^")
  (let ((start (point)))
    (ghostel-beginning-of-input-or-line)
    (when (= (point) start)
      (move-beginning-of-line 1))))

(defvar dg-ghostel-history-file "~/.bash_history")

(defun dg-ghostel--history-file-lines ()
  (let ((f (expand-file-name dg-ghostel-history-file)))
    (when (file-readable-p f)
      (with-temp-buffer
        (insert-file-contents f)
        (nreverse
         (seq-remove (lambda (l) (string-prefix-p "#" l))
                     (split-string (buffer-string) "\n" t)))))))

(defun dg-ghostel--dedup (list)
  (let ((seen (make-hash-table :test 'equal)) out)
    (dolist (x list (nreverse out))
      (unless (gethash x seen)
        (puthash x t seen)
        (push x out)))))

(defun dg-ghostel--history-candidates ()
  (let ((session (seq-mapcat
                  (lambda (b) (buffer-local-value 'ghostel--line-mode-history b))
                  (--filter (with-current-buffer it (derived-mode-p 'ghostel-mode))
                            (buffer-list)))))
    (dg-ghostel--dedup (append session (dg-ghostel--history-file-lines)))))

(defun dg-ghostel--seed-line-history ()
  (setq ghostel--line-mode-history
        (seq-take (dg-ghostel--dedup (dg-ghostel--history-file-lines))
                  ghostel-line-mode-history-size)
        dg-ghostel--seed-head (car ghostel--line-mode-history)))

(defun dg-ghostel-history-search ()
  (interactive)
  (let* ((cands (dg-ghostel--history-candidates))
         (table (lambda (string pred action)
                  (if (eq action 'metadata)
                      '(metadata (display-sort-function . identity)
                                 (cycle-sort-function . identity))
                    (complete-with-action action cands string pred))))
         (choice (completing-read "History: " table nil nil)))
    (when (and choice (not (string-empty-p choice)))
      (ghostel--line-mode-replace-input choice))))

(defface dg-ghostel-submitted-input '((t :inherit bold))
  "Face for command lines submitted to a ghostel terminal.")

(defun dg-ghostel--bold-submitted-input (window &optional _force)
  (ignore-errors
    (with-silent-modifications
      (let ((pos (window-start window))
            (end (window-end window t)))
        (while (and pos (< pos end))
          (let ((next (or (next-single-property-change pos 'ghostel-input nil end) end)))
            (when (and (get-text-property pos 'ghostel-input)
                       (let ((f (get-text-property pos 'face)))
                         (not (or (eq f 'dg-ghostel-submitted-input)
                                  (and (listp f) (memq 'dg-ghostel-submitted-input f))))))
              (add-face-text-property pos next 'dg-ghostel-submitted-input))
            (setq pos next))))))
  nil)

(defvar-local dg-ghostel--mode-before-readonly nil)

(defun dg-ghostel--capture-mode-before-readonly (&rest _)
  (unless (memq ghostel--input-mode '(copy emacs))
    (setq dg-ghostel--mode-before-readonly ghostel--input-mode)))

(defun dg-ghostel--readonly-exit-to-line (orig &rest args)
  (let ((was dg-ghostel--mode-before-readonly))
    (apply orig args)
    (when (and (eq was 'line) (eq ghostel--input-mode 'semi-char))
      (ghostel-line-mode))))

(defun dg-ghostel--readonly-exit-send-to-line (orig &rest args)
  (let ((was dg-ghostel--mode-before-readonly)
        (ev last-command-event))
    (apply orig args)
    (when (and (eq was 'line) (eq ghostel--input-mode 'line) (characterp ev))
      (setq last-command-event ev)
      (ghostel-line-mode-self-insert 1))))

(defvar dg-ghostel-roam-commands
  '(scroll-up-command scroll-down-command
    beginning-of-buffer end-of-buffer
    isearch-forward isearch-backward
    isearch-forward-regexp isearch-backward-regexp))

(defun dg-ghostel--roam-on-nav ()
  (when (and (eq ghostel--input-mode 'line)
             (bound-and-true-p ghostel--command-running)
             (not (bound-and-true-p ghostel--line-mode-paused))
             (memq this-command dg-ghostel-roam-commands))
    (ignore-errors (ghostel-emacs-mode))))

(use-package ghostel
  :ensure t
  :demand t
  :custom
  (ghostel-shell "/opt/homebrew/bin/bash")
  ;; TERM is xterm-ghostty, which remote hosts have never heard of, so
  ;; ncurses there falls back to dumb — "terminal is not fully functional".
  ;; This installs the terminfo entry on first ssh to a host (cached), and
  ;; downgrades that connection to xterm-256color when it cannot. Defaults
  ;; to `auto', which deceptively means off: auto follows
  ;; ghostel-tramp-shell-integration, and that is nil.
  (ghostel-ssh-install-terminfo t)
  (ghostel-initial-input-mode 'line)
  (ghostel-buffer-name-function #'dg-ghostel-name-by-cwd)
  (ghostel-kill-buffer-on-exit t)
  (ghostel-query-before-killing nil)
  :config
  (define-key ghostel-line-mode-map (kbd "C-a") #'dg-ghostel-beginning-of-input-or-bol)
  (define-key ghostel-line-mode-map (kbd "M-r") #'dg-ghostel-history-search)
  (define-key ghostel-line-mode-map (kbd "M-p") #'ghostel-line-mode-history-previous)
  (define-key ghostel-line-mode-map (kbd "M-n") #'ghostel-line-mode-history-next)
  (dolist (ch (number-sequence ?! ?~))
    (modify-syntax-entry
     ch
     (if (= (with-syntax-table (standard-syntax-table) (char-syntax ch)) ?w) "w" ".")
     ghostel-mode-syntax-table))
  (add-hook 'ghostel-inhibit-anchor-functions #'dg-ghostel--bold-submitted-input)
  (add-hook 'ghostel-command-start-functions #'dg-ghostel--note-command)
  (add-hook 'ghostel-mode-hook
            (lambda ()
              (add-hook 'pre-command-hook #'dg-ghostel--roam-on-nav nil t)
              (dg-ghostel--seed-line-history)))
  (advice-add 'ghostel--enter-readonly :before #'dg-ghostel--capture-mode-before-readonly)
  (advice-add 'ghostel-readonly-exit :around #'dg-ghostel--readonly-exit-to-line)
  (advice-add 'ghostel-readonly-exit-and-send :around #'dg-ghostel--readonly-exit-send-to-line)
  :bind* (("C-c /" . dg-maybe-ghostel-switch-or-create)
          ("C-c C-/" . dg-maybe-ghostel-new-here)))
