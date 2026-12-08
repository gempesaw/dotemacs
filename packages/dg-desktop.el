;;; -*- lexical-binding: nil; -*-
(use-package desktop
  :ensure t
  :config
  ;; enable desktop saving for buffer restore
  (desktop-save-mode 1)
  (setq desktop-load-locked-desktop t))

