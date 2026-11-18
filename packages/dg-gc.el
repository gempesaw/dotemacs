;;; -*- lexical-binding: t; -*-

(setq gc-cons-threshold (* 256 1024 1024))

(defvar dg-gc-idle-timer nil)

(when (timerp dg-gc-idle-timer)
  (cancel-timer dg-gc-idle-timer))

(setq dg-gc-idle-timer (run-with-idle-timer 4 t #'garbage-collect))
