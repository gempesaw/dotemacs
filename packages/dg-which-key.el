;;; -*- lexical-binding: nil; -*-
(use-package which-key
  :ensure t
  :demand t
  :config

  (setq which-key-idle-delay 1
        which-key-popup-type 'side-window
        which-key-show-prefix 'top
        which-key-side-window-location 'left))
