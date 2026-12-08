;;; -*- lexical-binding: nil; -*-
(use-package avy
  :ensure t
  :after (key-chord)

  :bind (("M-s-h" . avy-goto-char))
  :config
  (setq avy-background t
        avy-all-windows 't
        avy-keys '(
                   ?q ?w ?e ?r ?t ?y ?u ?i ?o ?p
                   ?z ?x ?c ?v ?b ?n ?m
                   ?a ?s ?d ?f ?g ?h ?j ?k ?l
                   )
        avy-timeout-seconds 0.1)

  ;; Upstream treats every char as visible when
  ;; `buffer-invisibility-spec' is t (the default), so it scans and
  ;; overlays collapsed agent-shell tool-call bodies.
  (defun dg/avy--visible-p (pos)
    (not (invisible-p pos)))
  (advice-add 'avy--visible-p :override #'dg/avy--visible-p))
