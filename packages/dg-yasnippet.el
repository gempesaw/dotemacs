;;; -*- lexical-binding: nil; -*-
(use-package yasnippet
  :ensure t
  :config

  (yas-minor-mode 1)
  (yas-global-mode 1)

  ;; personal snippets
  (add-to-list 'yas-snippet-dirs "~/.emacs.d/snippets"))




