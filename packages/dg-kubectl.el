;;; -*- lexical-binding: t; -*-

;; A shell opened from a kubectl buffer should be pointed at the cluster that
;; buffer is pointed at. kubectl.el knows how to say who it is -- that is
;; `kubectl-shell-prefix', mk's exports as one shell line -- but it has no
;; business knowing that C-c / exists, so the wiring is here.
;;
;; The dependency runs one way only. This file knows about kubectl.el;
;; kubectl.el knows nothing about this file, and prefixes the shells it opens
;; itself (`l' for logs, `x' for exec) with none of this loaded.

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

(defun dg-kubectl--seed-shell (fn &rest args)
  "Hand a shell created from a kubectl buffer that buffer's cluster.
Only a newly created one. Switching to a shell that already exists leaves
it alone -- it is somewhere else, probably halfway through something, and
silently repointing it at a cluster is how you run the right command in the
wrong place.

Only an interactive call, too. kubectl.el opens its own shells through these
same commands, and has already put the identity on the command line it is
about to submit; seeding here as well would just export everything twice."
  (let ((identity (and (called-interactively-p 'any) (dg-kubectl--identity)))
        (existing (buffer-list)))

    (prog1 (apply fn args)
      (when (and identity (not (memq (current-buffer) existing)))
        (dg-maybe-ghostel-submit identity)))))

(advice-add 'dg-maybe-ghostel-switch-or-create :around #'dg-kubectl--seed-shell)
(advice-add 'dg-maybe-ghostel-new-here :around #'dg-kubectl--seed-shell)
