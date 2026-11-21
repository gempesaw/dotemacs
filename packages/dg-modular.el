;;; -*- lexical-binding: t; -*-

(setenv "MODULAR_PATH" "/Users/gempesaw/opt/modular")

(let ((file (concat (getenv "MODULAR_PATH") "/utils/emacs/modular.el")))
  (when (file-exists-p file) (load-file file)))

;;; autoload the start-modular.sh when we're in the modular directory in a
;;; comint shell
(setq dg-start-modular-included nil)
(defun dg-start-modular (&rest args)
  (interactive)
  (let ((dir (cwd)))
    (when (and
           (s-contains-p "/opt/modular/" dir)
           (not dg-start-modular-included))
      (setq-local dg-start-modular-included t)
      (insert "source $HOME/opt/modular/utils/start-modular.sh")
      (comint-send-input nil t))))

(advice-add #'shell-directory-tracker :after #'dg-start-modular)

(setq dg-modular-aws-profile "")
(defun dg-modular-aws-profile-login (profile)
  (interactive
   (list
    (completing-read "select AWS profile"
                     (s-split "\n" (shell-command-to-string "aws configure list-profiles") t)
                     )))
  (dg-modular-ensure-aws-profile-login profile))


(defvar dg-modular-aws-env-keep
  '("AWS_EC2_METADATA_DISABLED"
    "AWS_CONFIG_FILE" "AWS_SHARED_CREDENTIALS_FILE" "AWS_CA_BUNDLE"
    "AWS_REGION" "AWS_DEFAULT_REGION")
  "AWS_ variables that say where to look rather than who we are.
Spared by `dg-modular-scrub-aws-env', which would otherwise unset them for
the rest of the Emacs session.  Losing AWS_EC2_METADATA_DISABLED is the one
that hurts: every later AWS call then sits out an IMDS timeout that cannot
succeed on a laptop.")

(defun dg-modular-scrub-aws-env ()
  "Unset the AWS_ variables that name an identity, Emacs-wide.
Spares `dg-modular-aws-env-keep'.  Global on purpose rather than a
`process-environment' binding: the login this clears the way for publishes
the new session with `setenv', and a let-binding would discard it."
  (->> process-environment
       (--map (car (s-split "=" it t)))
       (--filter (and (s-starts-with? "AWS_" it)
                      (not (member it dg-modular-aws-env-keep))))
       (--map (setenv it nil))))

(defun dg-modular-ensure-aws-profile-login (profile)
  "Ensure PROFILE has a live SSO session, triggering a browser login if not.
Returns PROFILE, so callers can thread it; the side-effects are the point.

The probe needs no scrubbing of its own.  Passing `--profile' explicitly
makes botocore drop its environment credential provider outright, so a
stale AWS_ACCESS_KEY_ID inherited at Emacs startup cannot answer for the
profile we asked about.  That immunity is specific to the flag -- naming a
profile through AWS_PROFILE instead leaves the environment ahead of it in
the chain, which is why callers that go that route (kubectl.el) scrub
before they spawn."
  (when profile
    (let ((sts-gci-output (--> "aws sts get-caller-identity --profile %s"
                               (format it profile)
                               (shell-command-to-string it)))
          (browser (getenv "BROWSER")))
      (if (s-contains-p "Account" sts-gci-output)
          (message (format "confirmed logged in to profile: %s" profile))
        (message (format "we are logged out; logging in to AWS, profile: %s" profile))
        (dg-modular-scrub-aws-env)

        ;; unintentionally, this blocks until the user finishes the browser
        ;; prompts, so that's kind of nice actually
        (dg-transient-aws-sso-set-emacs-env profile)
        ;; (setenv "BROWSER" browser)
        (message (format "successfully logged in as %s" profile)))
      (setenv "AWS_PROFILE" profile)
      (setq dg-modular-aws-profile profile)
      profile)))

(defun dg-modular--read-agent-credentials (profile)
  "Read `[agent-PROFILE]' from `~/.aws/credentials' as a plist.
Returns nil if the section doesn't exist."
  (require 'ini)
  (let* ((creds-file (expand-file-name "~/.aws/credentials"))
         (agent-profile (concat "agent-" profile))
         (alist (when (file-exists-p creds-file) (ini-decode creds-file)))
         (section (cdr (assoc agent-profile alist)))
         (get (lambda (k) (cdr (assoc k section)))))
    (when section
      (list :profile agent-profile
            :access-key (funcall get "aws_access_key_id")
            :secret-key (funcall get "aws_secret_access_key")
            :session-token (funcall get "aws_session_token")))))


;;
;; (setq dg-modular-gcp-instances (->> "gcloud compute instances list --format='value(name, zone)'"
;;                                     (shell-command-to-string)))

;; (progn

;;   (defun dg-modular-gcp-evaluate-all (cmd)
;;     (interactive)
;;     (let* ((instances (->> dg-modular-gcp-instances
;;                            (s-split "\n")
;;                            (--map (s-split "\t" it))
;;                            (--filter (= 2 (length it)))))
;;            (commands (->> instances
;;                           (--map (list (format "%s" (car it))
;;                                        (format "gcloud compute ssh %s --zone=%s --command=\"%s\"" (car it) (cadr it) cmd))))))
;;       (->> commands
;;            (--map (let ((buf (car it))
;;                         (command (cadr it)))
;;                     (async-shell-command command (get-buffer-create buf)))))
;;       ))



;;   (save-window-excursion
;;     (dg-modular-gcp-evaluate-all "ls -al /home/runner/actions-runner/_work/_temp/_github_home/.cache/huggingface/datasets/AI4Math___math_vista")
;;     ;; (dg-modular-gcp-evaluate-all "sudo rm -rf /home/runner/actions-runner/_work/_temp/_github_home/.cache/huggingface/datasets/AI4Math___math_vista/")
;;     ))

(defun dg-modular-github-workflow-run-dispatch ()
  (interactive)
  (let* ((workflow-name (f-filename (buffer-file-name)))
         (branch (magit-get-current-branch))
         (bpr-colorize-output t)
         (bpr-process-mode #'comint-mode)
         (bpr-on-completion (lambda (proc)
                              (run-with-timer 2
                                              nil
                                              (lambda ()
                                                (->>
                                                 (format "gh run list --workflow=%s --json 'url,headBranch'" workflow-name )
                                                 (shell-command-to-string)
                                                 (json-read-from-string)
                                                 (seq-filter (lambda (it) (s-equals-p (assoc-default 'headBranch it) branch)))
                                                 (car)
                                                 (assoc-default 'url)
                                                 (browse-url)))))))
    (bpr-spawn (format "gh workflow run %s --ref %s" workflow-name branch))))

(defvar dg-modular-clipboard-host "qualcomm-mbp"
  "ssh host whose clipboard `dg-modular-clipboard-send' and
`dg-modular-clipboard-receive' exchange with this machine's.")

(defun dg-modular-clipboard-send ()
  "Copy this machine's clipboard onto `dg-modular-clipboard-host'."
  (interactive)
  (let ((text (shell-command-to-string "pbpaste")))
    (with-temp-buffer
      (insert text)
      (unless (zerop (call-process-region (point-min) (point-max) "ssh" nil nil nil
                                          dg-modular-clipboard-host "pbcopy"))
        (user-error "ssh %s pbcopy failed" dg-modular-clipboard-host)))
    (message "sent %d chars to %s" (length text) dg-modular-clipboard-host)))

(defun dg-modular-clipboard-receive ()
  "Copy `dg-modular-clipboard-host's clipboard onto this machine's, and the kill ring."
  (interactive)
  (with-temp-buffer
    (unless (zerop (call-process "ssh" nil t nil dg-modular-clipboard-host "pbpaste"))
      (user-error "ssh %s pbpaste failed: %s" dg-modular-clipboard-host (buffer-string)))
    (call-process-region (point-min) (point-max) "pbcopy")
    (kill-new (buffer-string))
    (message "received %d chars from %s" (buffer-size) dg-modular-clipboard-host)))
