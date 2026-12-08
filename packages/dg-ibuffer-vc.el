;;; -*- lexical-binding: nil; -*-
(use-package ibuffer
  :config
  (setq ibuffer-hook nil)
  (setq ibuffer-formats
        '((mark modified read-only " "
                (name 18 18 :left :elide)
                " "
                (size 9 -1 :right)
                " "
                (mode 16 16 :left :elide)
                " "
                filename-and-process))))


