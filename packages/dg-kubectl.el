;;; -*- lexical-binding: t; -*-

;; A shell opened from a kubectl buffer should be pointed at the cluster that
;; buffer is pointed at. kubectl.el knows how to say who it is -- that is
;; `kubectl-shell-prefix', mk's exports as one shell line -- but it has no
;; business knowing that C-c / exists, so the wiring is here.
;;
;; The dependency runs one way only. This file knows about kubectl.el;
;; kubectl.el knows nothing about this file, and prefixes the shells it opens
;; itself (`l' for logs, `x' for exec) with none of this loaded.

(use-package epc
  :ensure t)

(use-package kubectl
  :load-path "~/opt/kubectl.el")

(defvar dg-kubectl-shell-modes
  '(kubectl-mode kubectl-command-mode kubectl-edit-mode kubectl-popup-mode)
  "Buffers that count as being \"in kubectl\" when a shell is opened.
Not just the resource list: a describe or an edit buffer is somewhere you
read a name off the screen and then want a shell to go poke at it, and that
shell wants the same cluster.")

(defun dg-kubectl--identity ()
  "The shell line making a terminal this buffer's cluster, or nil for neither.
Nil when point is not in a kubectl buffer, when kubectl.el is not loaded,
and when it is loaded but connected to nothing."
  (when (and (fboundp 'kubectl-shell-prefix)
             (apply #'derived-mode-p dg-kubectl-shell-modes))
    (kubectl-shell-prefix)))

(defun dg-kubectl--prompt-line ()
  "Shell to paint the cluster onto the prompt, the way `mk connect' does.
Red when the identity can write, green when it cannot, because the whole
point is that an escalated terminal should not look like every other one.

Written for either shell rather than guessing which: Ghostty starts a login
shell and the comint fallback starts `shell-file-name', and those are not
the same thing here. mk gets to know -- it spawns the shell itself -- and we
do not."
  (when (and (fboundp 'kubectl-mk-nickname)
             (not (s-blank? (bound-and-true-p kubectl-current-cluster))))
    (let ((label (format "%s:%s"
                         (kubectl-mk-nickname kubectl-current-cluster)
                         kubectl-current-role))
          (zsh (if (bound-and-true-p kubectl-current-write) "red" "green"))
          (bash (if (bound-and-true-p kubectl-current-write) "31" "32")))
      (format (concat "if [ -n \"$ZSH_VERSION\" ]; "
                      "then PROMPT=\"%%F{%s}(%s)%%f $PROMPT\"; "
                      "else PS1=\"\\[\\e[%sm\\](%s)\\[\\e[0m\\] $PS1\"; fi")
              zsh label bash label))))

(defun dg-kubectl--seed-shell (fn &rest args)
  "Hand a shell created from a kubectl buffer that buffer's cluster.
Only a newly created one. Switching to a shell that already exists leaves
it alone -- it is somewhere else, probably halfway through something, and
silently repointing it at a cluster is how you run the right command in the
wrong place.

Only an interactive call, too. kubectl.el opens its own shells through these
same commands, and has already put the identity on the command line it is
about to submit; seeding here as well would just export everything twice."
  (let ((setup (and (called-interactively-p 'any)
                    (when-let* ((identity (dg-kubectl--identity)))
                      (s-join " " (delq nil (list identity (dg-kubectl--prompt-line)))))))
        (existing (buffer-list)))

    (prog1 (apply fn args)
      (when (and setup (not (memq (current-buffer) existing)))
        (dg-maybe-ghostel-submit setup)))))

(advice-add 'dg-maybe-ghostel-switch-or-create :around #'dg-kubectl--seed-shell)
(advice-add 'dg-maybe-ghostel-new-here :around #'dg-kubectl--seed-shell)
