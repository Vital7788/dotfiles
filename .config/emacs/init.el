;; -*- lexical-binding: t; -*-
(setq custom-file (locate-user-emacs-file "custom.el"))
(load custom-file :no-error-if-file-is-missing)

;;; Set up package manager

(require 'package)
(package-initialize)
(add-to-list 'package-archives '("melpa" . "https://melpa.org/packages/") t)

(setq package-install-upgrade-built-in t)

;; Local packages, not installed through `package'
(add-to-list 'load-path (locate-user-emacs-file "lisp"))

;;; Basic behavior

(defun my/reload-init ()
  (interactive)
  (load user-init-file))

(setq inhibit-startup-screen t)

;; Put autosave files (ie #foo#) and backup files (ie foo~) in ~/.local/state/emacs/
(setq backup-directory-alist '(("." . "~/.local/state/emacs/backup")))
(setq auto-save-file-name-transforms '((".*" "~/.local/state/emacs/autosave/\\1" t)))
(make-directory "~/.local/state/emacs/autosave/" t)

(setq-default indent-tabs-mode nil)
(setq-default tab-width 4)
(setq-default fill-column 120)

;; Adopt the indentation actually used by the visited file (tabs vs spaces, and
;; the offset), falling back to the defaults above when there is none to detect.
(use-package dtrt-indent
  :ensure t
  :hook (after-init . dtrt-indent-global-mode))

(use-package whitespace
  :ensure nil
  :config
  (setq whitespace-style '(face tabs tab-mark trailing))
  (setq whitespace-display-mappings '((tab-mark ?\t [?» ?\t])))
  :hook
  (prog-mode-hook . whitespace-mode))

(add-hook 'prog-mode-hook 'display-line-numbers-mode)

(show-paren-mode 1)

(setq scroll-step 1)
(setq scroll-margin 1)

(setq window-combination-resize t)
(setq help-window-select t)

(global-auto-revert-mode 1)

;; Enable indentation+completion using the TAB key.
(setq tab-always-indent 'complete)

;; Emacs 30 and newer: Disable Ispell completion function.
;; Try `cape-dict' as an alternative.
;; (setq text-mode-ispell-word-completion nil)

;; Hide commands in M-x which do not apply to the current mode.
(setq read-extended-command-predicate #'command-completion-default-include-p)

;;;; Comments
;; Handle comments like Vim when starting new lines or joining lines
(with-eval-after-load 'evil
  (evil-define-key 'insert prog-mode-map
    [remap newline] #'default-indent-new-line))

(defun my/comment-continuation-prefix (n)
  "Comment leader of the line N lines below point, nil when it has none.
Nil as well on the line that closes a block comment."
  (save-excursion
    (forward-line n)
    (when (and (nth 4 (syntax-ppss (line-end-position)))
               (or (nth 4 (syntax-ppss (line-beginning-position))) ; `*' continuation
                   (save-excursion    ; a line that is itself a comment
                     (back-to-indentation)
                     (and comment-start-skip (looking-at-p comment-start-skip)))))
      (fill-match-adaptive-prefix))))

(defun my/delete-indentation-drop-comment (fn &optional arg beg end)
  "Join a comment line onto the previous one without repeating its leader."
  (let ((fill-prefix (or (and (not beg)  ; a single join, not a region
                              (my/comment-continuation-prefix (if arg 1 0)))
                         fill-prefix)))
    (funcall fn arg beg end)))
(advice-add 'delete-indentation :around #'my/delete-indentation-drop-comment)

(defun my/evil-insert-newline-below-comment (fn)
  "Open a line below, continuing the comment point is in."
  (if (not (nth 4 (syntax-ppss (line-end-position)))) ; comment still open at eol
      (funcall fn)
    (evil-narrow-to-field
      (evil-move-end-of-line)
      (default-indent-new-line))))

(defun my/evil-insert-newline-above-comment (fn)
  "Open a line above, repeating the leader of the comment point is in."
  (let ((prefix (or (my/comment-continuation-prefix 0)
                    (and (nth 4 (syntax-ppss (line-beginning-position)))
                         (my/comment-continuation-prefix -1)))))
    (funcall fn)
    (when prefix (insert prefix))))

(with-eval-after-load 'evil
  (advice-add 'evil-insert-newline-below :around
              #'my/evil-insert-newline-below-comment)
  (advice-add 'evil-insert-newline-above :around
              #'my/evil-insert-newline-above-comment))

;;;; Outline folding
(setq outline-minor-mode-cycle nil)

(defun my/outline-cycle ()
  "Cycle the current section: subheadings, then everything, then hidden.
Like `outline-cycle', except the intermediate state also shows the heading's
own body."
  (save-excursion
    (outline-back-to-heading)
    (pcase (outline--cycle-state)
      ('hide-all
       (if (outline-has-subheading-p)
           (progn (outline-show-entry)
                  (outline-show-children)
                  (message "Subheadings"))
         (outline-show-subtree)
         (message "Show all")))
      ('headings-only
       (outline-show-subtree)
       (message "Show all"))
      ('show-all
       (outline-hide-subtree)
       (message "Hide all")))))

(defun my/outline-cycle-buffer ()
  "Cycle the whole buffer: `;;;' headings, then all headings, then everything.
Like `outline-cycle-buffer', except the middle state applies `my/outline-cycle'
to every section rather than calling `outline-hide-region-body'."
  (interactive)
  (pcase outline--cycle-buffer-state
    ('show-all
     (outline-hide-sublevels 1)
     (setq outline--cycle-buffer-state 'top-level)
     (message "Top level headings"))
    ('top-level
     (outline-show-all)
     (save-excursion
       (goto-char (point-min))
       (while (outline-next-heading)
         (when (> (funcall outline-level) 1)
           (outline-hide-entry))))
     (setq outline--cycle-buffer-state 'all-heading)
     (message "Headings and top level code"))
    (_
     (outline-show-all)
     (setq outline--cycle-buffer-state 'show-all)
     (message "Show all"))))

(defun my/outline-cycle-dwim ()
  "Cycle the section point is inside, wherever point sits within it.
`outline-back-to-heading' finds the enclosing heading from anywhere in its
body, but errors above the first one, so cycle the whole buffer there
instead."
  (interactive)
  (if (or (outline-on-heading-p t)
          (save-excursion (outline-previous-heading)))
      (my/outline-cycle)
    (my/outline-cycle-buffer)))

;;; Buffer Display
(setq display-buffer-alist
      '(("^\\*eldoc"
         display-buffer-at-bottom
         (window-height . 0.2))
        ("^\\*Help\\*$"
         nil
         (window-height . 0.35)
         (window-width . 80)
         (preserve-size . (t nil)))
        ((lambda (_buffer _action)
           (memq this-command '(flymake-goto-diagnostic flymake-show-diagnostic
                                                        compile-goto-error)))
         (display-buffer-reuse-window display-buffer-use-some-window)
         (some-window . mru)
         (inhibit-same-window . t))
        ((derived-mode . agent-shell-mode)
         (display-buffer-reuse-mode-window display-buffer-in-direction)
         (direction . leftmost)
         (window-width . 0.4))
        ;; Don't show byte compilation warnings after installing packages
        ("\\`\\*\\(Warnings\\|Compile-Log\\)\\*\\'"
         display-buffer-no-window
         (allow-no-window . t))))

(setq split-height-threshold 50)
(setq split-width-threshold 125)

;;; Appearance

;; More theme customizations: https://www.gnu.org/software/emacs/manual/html_node/modus-themes/DIY-Stylistic-variants-using-palette-overrides.html
;; Suble underlines
(setq modus-themes-common-palette-overrides
      '((underline-link border)
        (underline-link-visited border)
        (underline-link-symbolic border)))
(load-theme 'modus-operandi-tinted)

(let ((mono-spaced-font "IBM Plex Mono")
      (proportionately-spaced-font "IBM Plex Serif"))
  (set-face-attribute 'default nil :family mono-spaced-font :height 105 :weight 'light)
  (set-face-attribute 'fixed-pitch nil :family mono-spaced-font :height 1.0 :weight 'light)
  (set-face-attribute 'variable-pitch nil :family proportionately-spaced-font :height 1.0 :weight 'normal)
  (set-fontset-font t 'unicode (font-spec :name "Symbols Nerd Font Mono") nil 'append))

;; Faint text is light by default, which is already the default weight.
;; Also tone down bold for more even spacing
(with-eval-after-load 'ansi-color
  (set-face-attribute 'ansi-color-faint nil :weight 'extra-light)
  (set-face-attribute 'ansi-color-bold nil :weight 'medium))

(blink-cursor-mode 0)

(global-visual-line-mode 1) ; wrap lines

(defun my/showbreak--fontify (beg end)
  (save-excursion
    (goto-char beg)
    (forward-line 0)
    (while (< (point) end)
      (put-text-property (point) (pos-eol) 'wrap-prefix
                         (concat (make-string (current-indentation) ?\s)
                                 (propertize "↪ " 'face 'shadow)))
      (forward-line 1)))
  `(jit-lock-bounds ,beg . ,(point)))

(define-minor-mode my/showbreak-mode
  "Indent wrapped lines to their line's indentation and mark them with ↪."
  :lighter nil
  (if my/showbreak-mode
      (jit-lock-register #'my/showbreak--fontify)
    (jit-lock-unregister #'my/showbreak--fontify)
    (with-silent-modifications
      (remove-text-properties (point-min) (point-max) '(wrap-prefix nil)))))
(add-hook 'prog-mode-hook #'my/showbreak-mode)

;; Let long code lines wrap at `.'
(defvar my/code-category-table
  (let ((table (copy-category-table)))
    (modify-category-entry ?. ?| table)
    table))
(add-hook 'prog-mode-hook
          (lambda ()
            (set-category-table my/code-category-table)
            (setq-local word-wrap-by-category t)))
(add-hook 'text-mode-hook
          (lambda () (unless (derived-mode-p 'org-mode) (my/showbreak-mode 1)))) ; org-indent-mode handles org

(use-package nerd-icons
  :ensure t)

(use-package nerd-icons-completion
  :ensure t
  :after marginalia
  :config
  (add-hook 'marginalia-mode-hook #'nerd-icons-completion-marginalia-setup))

(use-package nerd-icons-corfu
  :ensure t
  :after corfu
  :config
  (add-to-list 'corfu-margin-formatters #'nerd-icons-corfu-formatter))

(use-package nerd-icons-dired
  :ensure t
  :hook
  (dired-mode . nerd-icons-dired-mode))

;;; Evil
(use-package dash
  :ensure t)

(use-package evil
  :after dash
  :ensure t
  :init
  (setq evil-want-keybinding nil)
  (setq evil-want-Y-yank-to-eol t)
  :config
  (evil-mode 1)
  (evil-set-undo-system 'undo-redo)
  (keymap-set evil-normal-state-map "U" #'evil-redo)
  (keymap-set evil-insert-state-map "C-SPC" #'completion-at-point)
  (keymap-unset evil-motion-state-map "RET")
  (keymap-unset evil-motion-state-map "SPC")
  (keymap-unset evil-motion-state-map "DEL")
  (evil-define-key 'normal outline-minor-mode-map
    (kbd "TAB") #'my/outline-cycle-dwim
    (kbd "<backtab>") #'my/outline-cycle-buffer)
  (evil-global-set-key 'normal (kbd ",r") 'my/reload-init)

  (setq evil-symbol-word-search t)
  (setq evil-move-beyond-eol t)

  (defun my/evil-define-operator-key (operator keymap &rest bindings)
    "Bind keys that run a command when typed after OPERATOR, like `crn'.
KEYMAP is a keymap, or `global'.  BINDINGS alternates keys and commands.
After any other operator a key keeps its usual meaning."
    (declare (indent 2))
    (pcase-dolist (`(,key ,command) (seq-split bindings 2))
      (evil-define-key* 'operator keymap key
        `(menu-item "" nil
                    :filter ,(lambda (&optional _)
                               (when (eq evil-this-operator operator)
                                 ;; Skip the operator itself, and keep the
                                 ;; command's messages, which evil would
                                 ;; otherwise clear after reading a motion
                                 (setq evil-inhibit-operator t
                                       evil-write-echo-area t)
                                 command))))))

  (add-hook 'evil-insert-state-entry-hook (lambda () (unless (display-graphic-p) (send-string-to-terminal "\033[6 q"))))
  (add-hook 'evil-insert-state-exit-hook  (lambda () (unless (display-graphic-p) (send-string-to-terminal "\033[2 q")))))

(use-package evil-collection
  :after evil
  :ensure t
  :init
  (setq evil-collection-binding-overrides
        '((repl-submit  :state insert)
          (repl-newline :enabled nil)))
  :hook (after-init . evil-collection-init))

(use-package evil-commentary
  :after evil
  :ensure t
  :hook (after-init . evil-commentary-mode))

(use-package xclip
  :after evil
  :ensure t
  :hook (after-init . xclip-mode))

;;; Dotfiles
(defconst my/dotfiles-git-dir (expand-file-name "~/.cfg")
  "Git directory of the bare dotfiles repository.")

(defconst my/dotfiles-work-tree (file-name-as-directory (expand-file-name "~/"))
  "Work tree of the bare dotfiles repository.")

(defun my/dotfiles-ls-files (&rest args)
  "Files `git ls-files ARGS' lists in the dotfiles repository, nil if it fails.
The names are relative to the work tree."
  ;; Pathspecs and the listed names are relative to `default-directory'
  (let ((default-directory my/dotfiles-work-tree))
    (ignore-errors
      (apply #'process-lines "git"
             (concat "--git-dir=" my/dotfiles-git-dir)
             (concat "--work-tree=" my/dotfiles-work-tree)
             "ls-files" args))))

(defvar my/dotfiles-files nil
  "Absolute names of the files checked out in the dotfiles repository.
Names that do not resolve are left out; ripgrep errors out on them.")

(defvar my/dotfiles-directories nil
  "Directories holding files tracked in the dotfiles repository.")

(defun my/dotfiles-rescan ()
  "Rebuild `my/dotfiles-files' and `my/dotfiles-directories'."
  (setq my/dotfiles-files
        (seq-filter #'file-exists-p
                    (mapcar (lambda (file) (concat my/dotfiles-work-tree file))
                            (my/dotfiles-ls-files)))
        my/dotfiles-directories
        (delete-dups (cons my/dotfiles-work-tree
                           (mapcar #'file-name-directory my/dotfiles-files)))))

(my/dotfiles-rescan)

(defun my/dotfiles-untracked-files ()
  "Untracked files below the directories holding dotfiles, other than ~/."
  (apply #'my/dotfiles-ls-files
         "--others" "--exclude-standard" "--"
         (mapcar (lambda (dir) (file-relative-name dir my/dotfiles-work-tree))
                 (remove my/dotfiles-work-tree my/dotfiles-directories))))

(defun my/dotfiles-buffer-p ()
  "Whether the current buffer shows the dotfiles repository or a dotfile."
  (or (and (derived-mode-p 'magit-mode)
           (file-equal-p default-directory my/dotfiles-work-tree))
      (and buffer-file-name
           (member (expand-file-name buffer-file-name) my/dotfiles-files)
           t)))

;;; Minibuffer and Completions
;; More advanced stuff here: https://protesilaos.com/codelog/2024-02-17-emacs-modern-minibuffer-packages/

(setq minibuffer-follows-selected-frame nil)

(use-package which-key
  :ensure nil
  :hook (after-init . which-key-mode))

(use-package savehist
  :ensure nil ; it is built-in
  :hook (after-init . savehist-mode))

(use-package vertico
  :ensure t
  :hook (after-init . vertico-mode)
  :config
  (defun my/vertico-kill-buffer ()
    "Kill the buffer of the selected candidate. Falls back to
`delete-forward-char' when the candidate is not a buffer."
    (interactive)
    (require 'embark)
    (let ((target (car (embark--targets))))
      (if (not (eq (plist-get target :type) 'buffer))
          (call-interactively #'delete-forward-char)
        ;; `kill-buffer' has an `embark--confirm' pre-action hook; suppress it
        ;; and let `kill-buffer' prompt on its own for unsaved changes.  The
        ;; `embark--restart' post-action hook refreshes the candidate list.
        (let ((embark-pre-action-hooks (cons '(kill-buffer ignore)
                                             embark-pre-action-hooks)))
          (embark--act #'kill-buffer target)))))
  (keymap-set vertico-map "<delete>" #'my/vertico-kill-buffer))

(use-package marginalia
  :ensure t
  :hook (after-init . marginalia-mode))

(use-package orderless
  :ensure t
  :config
  (setq completion-styles '(orderless basic))
  (setq completion-category-defaults nil)
  (setq completion-category-overrides nil))

(use-package consult
  :after evil
  :ensure t
  :init
  ;; Use Consult to select xref locations with preview
  (setq xref-show-xrefs-function #'consult-xref
        xref-show-definitions-function #'consult-xref)
  :config
  (defun my/dotfiles-find-file ()
    "Visit a file tracked in the dotfiles repository."
    (interactive)
    (let ((default-directory my/dotfiles-work-tree))
      (find-file
       (consult--read (mapcar #'file-relative-name my/dotfiles-files)
                      :prompt "Dotfile: "
                      :category 'file
                      :state (consult--file-preview)
                      :require-match t
                      :sort nil
                      :history 'file-name-history))))

  (defun my/dotfiles-ripgrep ()
    "Search the files tracked in the dotfiles repository."
    (interactive)
    (let ((default-directory my/dotfiles-work-tree))
      (consult-ripgrep my/dotfiles-files)))

  (defun my/dotfiles-add ()
    "Stage an untracked file below a directory holding dotfiles."
    (interactive)
    (require 'magit)
    (let* ((default-directory my/dotfiles-work-tree)
           (file (consult--read
                  (or (my/dotfiles-untracked-files)
                      (user-error "No untracked files next to the dotfiles"))
                  :prompt "Add dotfile: "
                  :category 'file
                  :state (consult--file-preview)
                  :require-match t
                  :sort nil)))
      ;; Unlike plain git, this also refreshes the dotfiles status buffer
      (magit-run-git "add" "--" file)
      (my/dotfiles-rescan)))

  (defun my/consult-fd-dwim (&optional arg)
    "Run `consult-fd', or `my/dotfiles-find-file' in a dotfiles buffer.
With ARG, always run `consult-fd', which then asks for the directories."
    (interactive "P")
    (if (and (not arg) (my/dotfiles-buffer-p))
        (my/dotfiles-find-file)
      (consult-fd arg)))

  (defun my/consult-ripgrep-dwim (&optional arg)
    "Run `consult-ripgrep', or `my/dotfiles-ripgrep' in a dotfiles buffer.
With ARG, always run `consult-ripgrep', which then asks for the directories."
    (interactive "P")
    (if (and (not arg) (my/dotfiles-buffer-p))
        (my/dotfiles-ripgrep)
      (consult-ripgrep arg)))

  ;; A recursive grep
  (keymap-set evil-normal-state-map ", s" #'my/consult-ripgrep-dwim)
  ;; Search for files names recursively
  (keymap-set evil-normal-state-map ", f" #'my/consult-fd-dwim)
  ;; Add a new file to the dotfiles
  (keymap-set evil-normal-state-map ", a" #'my/dotfiles-add)
  ;; Search through the outline (headings) of the file
  (keymap-set evil-normal-state-map ", o" #'consult-outline)
  ;; Search the current buffer
  (keymap-set evil-normal-state-map ", l" #'consult-line)
  ;; Switch to another buffer, or bookmarked file, or recently opened file.
  (keymap-set evil-normal-state-map ", b" #'consult-buffer)

  ;; add preview to consult-fd
  (consult-customize consult-fd :state (consult--file-preview))
  ;; add preview to hidden buffers
  (consult-customize consult-source-hidden-buffer :state #'consult--buffer-state)

  (setq consult-buffer-list-function #'consult--frame-buffer-list)
  ;; Start fresh emacsclient with empty buffer list
  (add-hook 'server-after-make-frame-hook
            (lambda ()
              (set-frame-parameter nil 'buffer-list nil)
              (set-frame-parameter nil 'buried-buffer-list nil)))

  (add-to-list 'consult-buffer-filter "\\`\\*.*\\*\\'")
  (add-to-list 'consult-buffer-filter "\\`magit-process: ")

  (defun my/git-dir (dir)
    "Path of DIR's git directory, or nil if it has none."
    (let ((dotgit (expand-file-name ".git" dir)))
      (cond ((file-directory-p dotgit) dotgit)
            ((file-regular-p dotgit)     ; worktree or submodule
             (with-temp-buffer
               (insert-file-contents dotgit)
               (when (looking-at "gitdir: \\(.*\\)")
                 (expand-file-name (match-string 1) dir))))
            ((file-equal-p dir my/dotfiles-work-tree) my/dotfiles-git-dir))))

  (defun my/git-reflog-activity (gitdir)
    "Recent activity of the repository at GITDIR.
Returns (COUNT . LAST-TIME), COUNT being the number of HEAD reflog entries
within the last two weeks."
    (let ((log (expand-file-name "logs/HEAD" gitdir))
          ;; cutoff of 2 weeks
          (cutoff (- (time-convert nil 'integer) (* 14 24 60 60)))
          (count 0)
          (last 0))
      (when (file-readable-p log)
        (with-temp-buffer
          (let ((size (file-attribute-size (file-attributes log))))
            ;; Only the tail can fall inside the window; 64K is ~350 entries.
            (insert-file-contents-literally log nil (max 0 (- size 65536)) size))
          (goto-char (point-min))
          ;; Author names contain spaces, so anchor on the end of the email.
          (while (re-search-forward "> \\([0-9]+\\) [-+][0-9]+\t" nil t)
            (let ((time (string-to-number (match-string 1))))
              (setq last (max last time))
              (when (> time cutoff) (setq count (1+ count)))))))
      (cons count last)))

  (defun my/consult-git-repos-scan ()
    "Get git repositories from bookmarks, most active first."
    (bookmark-maybe-load-default-file)
    (let ((bookmarks (cons (cons "dotfiles" (expand-file-name "~/"))
                           (mapcar (lambda (name)
                                     (cons name (bookmark-get-filename name)))
                                   (bookmark-all-names))))
          scored)
      (pcase-dolist (`(,name . ,dir) bookmarks)
        (when-let* ((gitdir (and dir (my/git-dir dir))))
          (push (cons (cons name dir) (my/git-reflog-activity gitdir)) scored)))
      (mapcar #'car
              (sort (nreverse scored)
                    :lessp (lambda (a b)
                             (let ((a (cdr a)) (b (cdr b)))
                               (or (> (car a) (car b))
                                   (and (= (car a) (car b))
                                        (> (cdr a) (cdr b))))))))))

  (defvar my/consult-git-repos-cache nil
    "Alist of (BOOKMARK-NAME . DIR), most active repository first.")
  ;; re-evaluate when reloading init.el
  (setq my/consult-git-repos-cache (my/consult-git-repos-scan))

  (defun my/magit-status-reuse (dir)
    "Display magit status buffer if it exists. Call magit-status otherwise."
    (require 'magit)
    (let* ((default-directory dir)
           (buffer (and (magit-toplevel)
                        (magit-get-mode-buffer 'magit-status-mode))))
      (if buffer
          (magit-display-buffer buffer)
        (magit-status dir))))

  (defvar my/consult-source-git-repos
    (list :name   "Git Repositories"
          :narrow ?g
          :items  (lambda () (mapcar #'car my/consult-git-repos-cache))
          :action (lambda (name)
                    (my/magit-status-reuse
                     (cdr (assoc name my/consult-git-repos-cache))))))
  (setq consult-buffer-sources
        (let (result)
          (dolist (source consult-buffer-sources (nreverse result))
            (unless (eq source 'my/consult-source-git-repos)
              (when (eq source 'consult-source-bookmark)
                (push 'my/consult-source-git-repos result))
              (push source result)))))

  (defun my/consult-magit-repos ()
    "Select a git repository (from bookmarks) with consult and open it in magit."
    (interactive)
    (my/magit-status-reuse
     (cdr (assoc (consult--read
                  (mapcar #'car my/consult-git-repos-cache)
                  :prompt "Repository: "
                  :sort nil
                  :require-match t)
                 my/consult-git-repos-cache))))
  (keymap-set evil-normal-state-map ", g" #'my/consult-magit-repos))

(use-package embark
  :ensure t
  :bind (("C-." . embark-act) ; find relevant commands while over something
         :map minibuffer-local-map
         ("C-c C-c" . embark-collect)
         ("C-c C-e" . embark-export)))

(use-package embark-consult
  :ensure t)

(unless (>= emacs-major-version 31)
  (use-package wgrep
    :ensure t
    :config
    (setq wgrep-auto-save-buffer t)))

(use-package corfu
  :ensure t
  :hook (after-init . global-corfu-mode)
  :config
  (setq corfu-preview-current nil)
  (setq corfu-min-width 20)
  (setq corfu-cycle t)
  (defun my/corfu-tab ()
    "Expand the common prefix of the candidates, else go to the next one."
    (interactive)
    (or (corfu-expand) (corfu-next)))
  (evil-define-key 'insert corfu-map
    (kbd "TAB") #'my/corfu-tab
    (kbd "<tab>") #'my/corfu-tab
    (kbd "RET") #'corfu-insert
    (kbd "<return>") #'corfu-insert)
  (setq corfu-popupinfo-delay '(1.25 . 0.5))
  (corfu-popupinfo-mode 1) ; shows documentation after `corfu-popupinfo-delay'
  ;; Sort by input history (no need to modify `corfu-sort-function').
  (with-eval-after-load 'savehist
    (corfu-history-mode 1)
    (add-to-list 'savehist-additional-variables 'corfu-history)))

(use-package cape
  :ensure t
  ;; Bind prefix keymap providing all Cape commands under a mnemonic key.
  :bind ("M-SPC" . cape-prefix-map)
  :init
  ;; Add to the global default value of `completion-at-point-functions' which is
  ;; used by `completion-at-point'.  The order of the functions matters, the
  ;; first function returning a result wins.  Note that the list of buffer-local
  ;; completion functions takes precedence over the global list.
  (add-hook 'completion-at-point-functions #'cape-dabbrev)
  (add-hook 'completion-at-point-functions #'cape-file))

;;; File manager (Dired)

(use-package dired
  :ensure nil
  :commands (dired)
  :hook
  ((dired-mode . hl-line-mode))
  :config
  (setq dired-recursive-copies 'always)
  (setq dired-recursive-deletes 'always)
  (setq dired-listing-switches
        "-l --almost-all --human-readable --group-directories-first")
  (evil-define-key 'normal dired-mode-map
    (kbd "h") #'dired-up-directory
    (kbd "l") #'dired-find-file))

(use-package dirvish
  :ensure t
  :bind
  (("C-x d" . dirvish)
   ("C-x C-d" . dirvish-dwim))
  :init
  (dirvish-override-dired-mode)
  :custom
  ;; Bookmarked entries are left out when the bookmark doesn't exist
  (dirvish-quick-access-entries
   (progn
     (require 'bookmark)
     (bookmark-maybe-load-default-file)
     (cl-flet ((bookmark (name)
                 (and (bookmark-get-bookmark name t)
                      (bookmark-get-filename name))))
       (seq-filter
        #'cadr
        `(("h" "~/"                          "Home")
          ("d" "~/downloads/"                "Downloads")
          ("s" ,(bookmark "sigasi")          "Sigasi")
          ("v" ,(bookmark "vscode")          "VS Code"))))))
  :config
  (evil-define-key 'normal dirvish-mode-map
    ;; evil-collection binds `q' to `quit-window' in `dired-mode-map', which
    ;; `dirvish-mode-map' inherits
    (kbd "q") #'dirvish-quit
    (kbd "?") #'dirvish-dispatch))

;;; Magit
(use-package magit
  :ensure t
  :init
  (setq magit-define-global-key-bindings 'recommended)
  (setq magit-diff-specify-hunk-foreground nil)
  :config
  (setq magit-list-refs-sortby "-committerdate"))

;;;; Magit: diff
;;;;; Display buffer
(use-package magit
  :ensure nil
  :config
  (defun my/magit-display-buffer-same-window (buffer)
    "Display BUFFER in the selected window, unless magit wants it beside it."
    (display-buffer buffer
                    (if magit-display-buffer-noselect
                        '(nil (inhibit-same-window . t))
                      '(display-buffer-same-window))))
  (setq magit-display-buffer-function #'my/magit-display-buffer-same-window))

;;;;; Transient
(use-package magit
  :ensure nil
  :config
  (defun my/glab-json (&rest args)
    "Output of glab called with ARGS, parsed as JSON."
    (let ((stderr (make-temp-file "glab")))
      (unwind-protect
          (with-temp-buffer
            (let ((status (apply #'process-file "glab" nil (list t stderr) nil
                                 args)))
              (unless (zerop status)
                (user-error "glab %s failed: %s" (string-join args " ")
                            (with-temp-buffer
                              (insert-file-contents stderr)
                              (string-trim (buffer-string)))))
              (goto-char (point-min))
              (json-parse-buffer :object-type 'alist :array-type 'list)))
        (delete-file stderr))))

  (defun my/glab-mr-target-branch (branch)
    "Target branch of BRANCH's merge request, or nil when it has none."
    (ignore-errors
      (alist-get 'target_branch
                 (my/glab-json "mr" "view" branch "--output" "json"))))

  (defun my/magit-diff-review-branch ()
    "Branch being reviewed: the current one, or origin's at a detached HEAD."
    (or (magit-get-current-branch)
        (car (seq-remove
              (lambda (ref) (equal ref "HEAD"))
              (magit-git-lines "for-each-ref"
                               "--format=%(refname:lstrip=3)"
                               "--points-at=HEAD"
                               "refs/remotes/origin")))))

  (defun my/magit-diff-base-branch ()
    "Branch the current one is meant to be merged into."
    (let* ((branch (my/magit-diff-review-branch))
           (target (and branch
                        (executable-find "glab")
                        (my/glab-mr-target-branch branch))))
      (or (and target (concat "origin/" target))
          (magit-git-string "symbolic-ref" "--short"
                            "refs/remotes/origin/HEAD")
          "origin/master")))

  (defun my/magit-diff-merge-request-base (&optional args files)
    "Diff the current branch against the branch its merge request targets."
    (interactive (magit-diff-arguments))
    (let ((base (my/magit-diff-base-branch)))
      (message "Diffing against %s" base)
      (magit-diff-setup-buffer (concat base "...") nil args files 'committed)))
  (transient-append-suffix 'magit-diff "r"
    '("o" "Diff merge-request base..." my/magit-diff-merge-request-base)))

;;;;; Colors
(use-package magit
  :ensure nil
  :config
  (put 'magit-status-mode 'magit-diff-default-arguments
       '("--no-ext-diff" "--color-moved=zebra"))
  (put 'magit-diff-mode 'magit-diff-default-arguments
       '("--stat" "--no-ext-diff" "--color-moved=zebra"))
  (put 'magit-revision-mode 'magit-diff-default-arguments
       '("--stat" "--no-ext-diff" "--color-moved=zebra"))
  (put 'magit-stash-mode 'magit-diff-default-arguments
       '("--no-ext-diff" "--color-moved=zebra"))
  (transient-suffix-put 'magit-diff "-m" :level 4)

  (setq magit-diff-use-indicator-faces t)
  (custom-set-faces
   '(magit-diff-removed           ((t :background "#e6c8c8" :foreground unspecified)))
   '(magit-diff-removed-highlight ((t :background "#e6c8c8" :foreground unspecified)))
   '(magit-diff-added             ((t :background "#d0d6cd" :foreground unspecified)))
   '(magit-diff-added-highlight   ((t :background "#d0d6cd" :foreground unspecified)))
   '(diff-refine-removed          ((t :background "#d69fa2" :foreground unspecified)))
   '(diff-refine-added            ((t :background "#aabbab" :foreground unspecified)))
   '(magit-diff-removed-indicator ((t :foreground "#8c1d28")))
   '(magit-diff-added-indicator   ((t :foreground "#30583c")))
   '(magit-diff-base-indicator    ((t :foreground "#302b5d"))))

  (defun my/magit-color-moved-extend-face (face)
    (cond ((keywordp (car-safe face)) (append face '(:extend t)))
          ((symbolp face) (list :inherit face :extend t))
          (t (mapcar #'my/magit-color-moved-extend-face face))))

  (defun my/magit-color-moved-apply-face (beg end face)
    (when face
      (overlay-put (ansi-color-make-extent
                    beg (save-excursion
                          (goto-char end)
                          (min (point-max) (1+ (line-end-position)))))
                   'face (my/magit-color-moved-extend-face face))))

  ;; extend `--color-moved' faces to the window edge
  (defun my/magit-color-moved-extend (fn &rest args)
    (let ((ansi-color-apply-face-function #'my/magit-color-moved-apply-face))
      (apply fn args)))
  (advice-add 'magit-diff-wash-diffs :around #'my/magit-color-moved-extend)

  (defun my/git-color-attribute-p (word)
    "Whether WORD of a git color is an attribute, such as bold or nodim."
    (member (string-remove-prefix "-" (string-remove-prefix "no" word))
            '("bold" "dim" "italic" "ul" "blink" "reverse" "strike")))

  (defun my/git-color-without-foreground (color)
    "Git COLOR with its foreground replaced by the default one."
    (let* ((words (split-string color))
           ;; The first color is the foreground
           (i (cl-position-if-not #'my/git-color-attribute-p words)))
      (when i
        (setf (nth i words) "normal"))
      (string-join words " ")))

  ;; Magit resets old and new to leave their faces to Emacs, but moved lines
  ;; keep git's foreground.  Keep only their background, for consistency.
  (defun my/magit-diff-reset-moved-foreground (fn &rest args)
    (let ((magit-diff--reset-non-color-moved
           (append magit-diff--reset-non-color-moved
                   (mapcan (lambda (line)
                             ;; KEY COLOR, where COLOR is several words
                             (let ((space (string-search " " line)))
                               (list "-c"
                                     (concat (substring line 0 space) "="
                                             (my/git-color-without-foreground
                                              (substring line (1+ space)))))))
                           (magit-git-lines "config" "--get-regexp"
                                            "^color\\.diff\\..*moved")))))
      (apply fn args)))
  (advice-add 'magit--insert-diff :around #'my/magit-diff-reset-moved-foreground))

;;;;; Performance
;; Magit gives every hunk its own section and paints each one, so a
;; file with many hunks takes too long to render. Past the first
;; threshold below such a file loses its word-level diffs and syntax
;; highlighting; past the second its hunks are merged into one
;; section, which stays a valid patch but can no longer be staged hunk
;; by hunk.
(use-package magit
  :ensure nil
  :config
  (require 'cl-lib)

  (setq magit-diff-refine-hunk 'all)
  (setq magit-diff-fontify-hunk 'all)

  (defvar my/magit-diff-detail-threshold 15
    "Refine and fontify a file's hunks only when it has at most this many.")

  (defvar my/magit-diff-merge-threshold 100
    "Merge a file's hunks into one section once it has more than this many.")

  (defconst my/magit-diff-hunk-re "^@\\{2,\\}")

  (defconst my/magit-diff-file-re
    (concat "^\\(diff\\|Submodule\\|\\* Unmerged path\\|"
            (substring magit-diff-conflict-headline-re 1)
            "\\)")
    "Like `magit-diff-headline-re', but does not match a hunk headline.")

  (defun my/magit-diff-annotate-merged (content count face)
    "Show in FACE that the heading ending at CONTENT stands for COUNT hunks.
A `display' property, so the section's text stays the patch given to git."
    (put-text-property
     (1- content) content 'display
     (concat (propertize (format " (%d hunks, whole file)" count) 'face face)
             "\n")))

  (defun my/magit-diff-wash-merged (end count)
    "Put every hunk up to END into one section, COUNT hunks in total."
    (when (looking-at "^@\\{2,\\} \\(.+?\\) @\\{2,\\}\\(?: \\(.*\\)\\)?")
      (let* ((heading (match-string-no-properties 0))
             (ranges (mapcar
                      (lambda (str)
                        (let ((range (mapcar #'string-to-number
                                             (split-string (substring str 1) ","))))
                          ;; A single line is +1 rather than +1,1.
                          (if (length= range 1) (nconc range (list 1)) range)))
                      (split-string (match-string-no-properties 1))))
             (about (match-string-no-properties 2))
             (combined (length= ranges 3)))
        (magit-delete-line)
        (magit-insert-section
            ( hunk (cons about ranges) nil
              :combined combined
              :from-range (if combined (butlast ranges) (car ranges))
              :to-range (car (last ranges))
              :about about)
          ;; Magit reads these slots to skip work it has already done.
          (oset magit-insert-section--current refined t)
          (oset magit-insert-section--current fontified t)
          (magit-insert-heading
            (propertize (concat heading "\n")
                        'font-lock-face 'magit-diff-hunk-heading))
          (my/magit-diff-annotate-merged (point) count 'magit-diff-hunk-heading)
          (goto-char end))))
    nil)                                ; stop `magit-wash-sequence'

  (defun my/magit-diff-limit-large-file (fn &rest args)
    "Wash the hunks of a file that has very many of them more cheaply."
    (let* ((end (and (looking-at my/magit-diff-hunk-re)
                     (save-excursion
                       ;; Washing is narrowed to one git call, so `point-max'
                       ;; ends the last file.
                       (if (re-search-forward my/magit-diff-file-re nil t)
                           (line-beginning-position)
                         (point-max)))))
           (count (and end (how-many my/magit-diff-hunk-re (point) end))))
      (cond
       ((not (and count (> count my/magit-diff-detail-threshold)))
        (apply fn args))
       ((<= count my/magit-diff-merge-threshold)
        (let ((section (apply fn args)))
          (dolist (hunk (oref section children))
            (oset hunk refined t)
            (oset hunk fontified t))
          section))
       (t
        ;; A marker: the heading is deleted and reinserted before we get there.
        (let ((end (copy-marker end)))
          (unwind-protect
              (cl-letf (((symbol-function 'magit-diff-wash-hunk)
                         (lambda () (my/magit-diff-wash-merged end count))))
                (apply fn args))
            (set-marker end nil)))))))
  (advice-add 'magit-diff-insert-file-section :around
              #'my/magit-diff-limit-large-file)

  (cl-defmethod magit-section-paint :after ((section magit-hunk-section) highlight)
    "Face the merged-in headings of SECTION, which magit paints as context.
A no-op for magit's own hunk sections, whose bodies hold no \"@@\" line."
    (when-let ((beg (oref section content))
               (end (oref section end))
               (face (if highlight
                         'magit-diff-hunk-heading-highlight
                       'magit-diff-hunk-heading)))
      (save-excursion
        (goto-char beg)
        (let ((count 1))
          (while (re-search-forward my/magit-diff-hunk-re end t)
            (cl-incf count)
            (put-text-property (match-beginning 0)
                               (min end (1+ (line-end-position)))
                               'font-lock-face face))
          (when (> count 1)
            (my/magit-diff-annotate-merged beg count face))))))

  (defun my/larger-heap-allocation (fn &rest args)
    "More heap allocation to speed up large diffs"
    (let ((gc-cons-percentage 0.6))
      (apply fn args)))
  (advice-add 'magit-refresh-buffer :around #'my/larger-heap-allocation))

;;;;; Whitespace
(use-package magit
  :ensure nil
  :config
  ;; Magit paints the leading tabs of a hunk with a `display' property so they
  ;; occupy exactly `tab-width' columns (see `magit-diff-paint-tab'). A
  ;; `display' property wins over `whitespace-mode's display table, which is why
  ;; tab markers never appear in diffs.
  (defun my/magit-diff-paint-tab (merging width)
    "Render leading tabs in diff hunks as a marker WIDTH columns wide."
    (save-excursion
      (forward-char (if merging 2 1))
      (while (= (char-after) ?\t)
        (put-text-property (point) (1+ (point)) 'display
                           (concat (propertize "»" 'face 'whitespace-tab)
                                   (make-string (max 0 (1- width)) ?\s)))
        (forward-char))))
  (advice-add 'magit-diff-paint-tab :override #'my/magit-diff-paint-tab)

  (defun my/magit-diff-show-whitespace ()
    (setq-local whitespace-style '(tab-mark))
    (whitespace-mode 1))
  (dolist (hook '(magit-diff-mode-hook
                  magit-revision-mode-hook
                  magit-status-mode-hook))
    (add-hook hook #'my/magit-diff-show-whitespace)))

;;;;; Pairwise hunk refinement
;; `diff--refine-hunk' word-diffs a whole run of removed lines against the
;; whole run of added lines, so matches span line boundaries and unrelated
;; rewrites still get refined on coincidental words.  Pair the Nth removed
;; line with the Nth added line instead, and refine a pair only when the two
;; are close enough.
(use-package magit
  :ensure nil
  :config
  (require 'diff-mode)
  (require 'smerge-mode)

  (defvar my/magit-diff-refine-max-line-distance 0.6
    "Maximum normalized edit distance for two lines to be refined as a pair.")

  (defun my/magit-diff--collect-lines (char bound)
    "Collect (BEG . END) of consecutive lines from point starting with CHAR."
    (let (lines)
      (while (and (< (point) bound) (eql (following-char) char))
        (push (cons (point) (progn (forward-line 1) (point))) lines))
      (nreverse lines)))

  (defun my/magit-diff--line-text (beg end)
    "Text of line BEG..END without its diff marker or trailing newline."
    (buffer-substring-no-properties
     (min end (1+ beg))
     (if (eq (char-before end) ?\n) (1- end) end)))

  (defun my/magit-diff--lines-similar-p (del add)
    (let* ((a (my/magit-diff--line-text (car del) (cdr del)))
           (b (my/magit-diff--line-text (car add) (cdr add)))
           (len (max (length a) (length b))))
      (or (zerop len)
          (<= (/ (string-distance a b) (float len))
              my/magit-diff-refine-max-line-distance))))

  (defun my/magit-diff--refine-line-pairs (beg end)
    "Refine removed/added lines in BEG..END pairwise, skipping distant pairs."
    (let ((props-r '((diff-mode . fine) (face . diff-refine-removed)))
          (props-a '((diff-mode . fine) (face . diff-refine-added))))
      (remove-overlays beg end 'diff-mode 'fine)
      (goto-char beg)
      (while (re-search-forward "^-" end t)
        (beginning-of-line)
        (let ((dels (my/magit-diff--collect-lines ?- end))
              (adds (my/magit-diff--collect-lines ?+ end)))
          (while (and dels adds)
            (let ((del (pop dels))
                  (add (pop adds)))
              (when (my/magit-diff--lines-similar-p del add)
                (smerge-refine-regions (car del) (cdr del) (car add) (cdr add)
                                       nil #'diff-refine-preproc
                                       props-r props-a))))))))

  (defun my/magit-diff-refine-line-pairs (fn beg end &rest args)
    (if (derived-mode-p 'magit-mode)
        (my/magit-diff--refine-line-pairs beg end)
      (apply fn beg end args)))
  (advice-add 'diff--refine-hunk :around #'my/magit-diff-refine-line-pairs))

;;;;; Range diff
;; File sections, colors and syntax highlighting for range diffs come from
;; lisp/magit-range-diff.el.  After the Performance block, whose
;; `my/magit-diff-detail-threshold' it uses.
(use-package magit-tbdiff
  :ensure t
  :after magit
  :config
  ;; Detection looks for a git-range-diff binary, which builtin-only git lacks
  (setq magit-tbdiff-subcommand "range-diff")
  ;; The coloring is made for dual color, so make it the default
  (unless (assq 'magit-tbdiff transient-values)
    (push '(magit-tbdiff "--dual-color") transient-values)))

(use-package magit-range-diff
  :ensure nil
  :after magit-tbdiff
  :config
  (setq magit-range-diff-fontify-max-hunks my/magit-diff-detail-threshold)
  (magit-range-diff-mode 1))

;;;;; Range diff: merge request versions
(use-package magit-tbdiff
  :ensure nil
  :after magit
  :config
  ;; Each push to a merge request is a version on GitLab.  Compare the one
  ;; that was reviewed with the current branch, to review only what changed
  ;; since, even after a rebase.
  (defun my/magit-tbdiff--read-mr-version (branch)
    "Read a version of BRANCH's merge request, defaulting to the previous one.
Return the merge request and the version."
    (let* ((mr (my/glab-json "mr" "view" branch "--output" "json"))
           (versions (my/glab-json
                      "api" (format "projects/:fullpath/merge_requests/%s/versions"
                                    (alist-get 'iid mr))))
           (count (length versions))
           (choices
            ;; GitLab lists the newest version first
            (seq-map-indexed
             (lambda (version i)
               (cons (format "v%d  %s  %s" (- count i)
                             (format-time-string
                              "%F %R" (date-to-time
                                       (alist-get 'created_at version)))
                             (substring (alist-get 'head_commit_sha version)
                                        0 10))
                     version))
             versions)))
      (when (< count 2)
        (user-error "!%s has no earlier version to compare with"
                    (alist-get 'iid mr)))
      (list mr
            (cdr (assoc (completing-read
                         (format "Compare !%s with version: " (alist-get 'iid mr))
                         (lambda (string pred action)
                           (if (eq action 'metadata)
                               '(metadata (display-sort-function . identity))
                             (complete-with-action action choices string pred)))
                         nil t nil nil (car (nth 1 choices)))
                        choices)))))

  (defun my/magit-tbdiff--ensure-commit (rev)
    "Fetch REV from origin unless it is already here."
    (unless (magit-commit-p rev)
      ;; Force-pushed versions are only reachable on GitLab
      (magit-call-git "fetch" "origin" rev)
      (unless (magit-commit-p rev)
        (user-error "Could not fetch %s from origin" rev))))

  (defun my/magit-tbdiff-mr-version (&optional args squash)
    "Range diff a version of the merge request against the current branch.
With SQUASH, compare each version as a single commit: the merge
request's whole diff then and now."
    (interactive (list (transient-args 'magit-tbdiff)))
    (pcase-let* ((branch (or (my/magit-diff-review-branch)
                             (user-error "No branch at HEAD")))
                 (`(,mr ,version) (my/magit-tbdiff--read-mr-version branch))
                 (old (alist-get 'head_commit_sha version))
                 ;; GitLab's merge base with the target at the time
                 (old-base (alist-get 'base_commit_sha version))
                 (new (magit-rev-parse "HEAD"))
                 (new-base (magit-git-string
                            "merge-base" new
                            (concat "origin/" (alist-get 'target_branch mr)))))
      (my/magit-tbdiff--ensure-commit old)
      (my/magit-tbdiff--ensure-commit old-base)
      (when squash
        (cl-flet ((squash (rev base)
                    (magit-git-string "commit-tree" "-p" base "-m" "squashed"
                                      (concat rev "^{tree}"))))
          (setq old (squash old old-base))
          (setq new (squash new new-base)))
        ;; Pair the squashed commits however much they differ
        (unless (transient-arg-value "--creation-factor=" args)
          (push "--creation-factor=100" args)))
      (magit-tbdiff-ranges (concat old-base ".." old)
                           (concat new-base ".." new)
                           args)))

  (defun my/magit-tbdiff-mr-version-squashed (&optional args)
    "Like `my/magit-tbdiff-mr-version', comparing the whole diffs."
    (interactive (list (transient-args 'magit-tbdiff)))
    (my/magit-tbdiff-mr-version args t))

  (transient-append-suffix 'magit-tbdiff "r"
    '("s" "Compare with MR version, squashed"
      my/magit-tbdiff-mr-version-squashed))
  (transient-append-suffix 'magit-tbdiff "s"
    '("c" "Compare with MR version, per commit" my/magit-tbdiff-mr-version)))

;;;;; Diffstat tree
;; Group the files in a diffstat under collapsible directory sections.
(use-package magit-diffstat-tree
  :ensure nil
  :after magit
  :config
  (magit-diffstat-tree-mode 1))

;;;; Magit: bare-repo dotfiles
(use-package magit
  :ensure nil
  :config
  (defun my/magit-process-environment (env)
    "Point git at the dotfiles repository in ENV in directories holding dotfiles."
    (let ((dir (file-name-as-directory (expand-file-name default-directory))))
      (when (member dir my/dotfiles-directories)
        (push (format "GIT_WORK_TREE=%s" my/dotfiles-work-tree) env)
        (push (format "GIT_DIR=%s" my/dotfiles-git-dir) env)))
    env)
  (advice-add 'magit-process-environment
              :filter-return #'my/magit-process-environment))

;;;; Magit: open the file at point in Eclipse
(use-package magit
  :ensure nil
  :config
  (defun my/magit-open-file-in-eclipse ()
    "Open the file under the cursor in Eclipse, jumping to the current line when point is on a diff hunk."
    (interactive)
    (let* ((repo-path (magit-repository-local-repository))
           (file (magit-current-file))
           (had-buffer (get-file-buffer (expand-file-name file repo-path)))
           (line (and (magit-section-match 'hunk)
                      (ignore-errors
                        (pcase-let ((`(,buf ,pos) (magit-diff-visit-file--noselect t)))
                          (prog1 (with-current-buffer buf (line-number-at-pos pos))
                            (unless had-buffer (kill-buffer buf)))))))
           (command (format "%s../../eclipse/eclipse --launcher.openFile %s%s%s"
                            repo-path repo-path file
                            (if line (format ":%d" line) ""))))
      (start-process-shell-command "eclipse-launcher" nil command)))
  (with-eval-after-load 'evil-collection-magit
    (evil-define-key 'normal magit-mode-map (kbd "gf") 'my/magit-open-file-in-eclipse)
    ;; In the status buffer `gf' is a prefix (gfu/gfp jump to unpulled commits),
    ;; which shadows the binding above
    (evil-define-key 'normal magit-status-mode-map
      (kbd "gf") 'my/magit-open-file-in-eclipse)
    (evil-define-key 'normal magit-process-mode-map (kbd "gx") 'browse-url-at-point)))

;;; Org
(use-package org
  :ensure nil
  :config
  ;; When a TODO is set to a done state, record a timestamp
  (setq org-log-done 'time)
  (setq org-return-follows-link t)
  (setq org-hide-emphasis-markers t)
  (add-hook 'org-mode-hook 'org-indent-mode)  ; nicer indentation
  (add-hook 'org-mode-hook (lambda () (electric-indent-local-mode -1)))
  (add-hook 'org-mode-hook 'variable-pitch-mode) ; proportionally spaced font

  (font-lock-add-keywords
   'org-mode
   '(("^ *\\([-]\\) " (0 (prog1 () (compose-region (match-beginning 1) (match-end 1) "•"))))    ; Substitute list markers ("-" -> "•")
     ("^\\**\\(*\\) " (0 (prog1 () (compose-region (match-beginning 1) (match-end 1) "⁕"))))))  ; Substitute header markers ("*" -> "⁕")

  (defun my/org-setup-faces (&optional _frame)
    (let ((mono-spaced-font "IBM Plex Mono")
          (proportionately-spaced-font "IBM Plex Serif")
          (background-color    (face-background 'default nil 'default)))
      (dolist (face '((org-level-1 . 1.25)
                      (org-level-2 . 1.2)
                      (org-level-3 . 1.15)
                      (org-level-4 . 1.1)
                      (org-level-5 . 1.1)
                      (org-level-6 . 1.1)
                      (org-level-7 . 1.1)
                      (org-level-8 . 1.1)))
        ;; box is a hack to get more line spacing for headlines
        (set-face-attribute (car face) nil :font proportionately-spaced-font :height (cdr face) :box `(:line-width (1 . 4) :color ,background-color)))
      (set-face-attribute 'org-level-1 nil          :weight 'bold)
      (set-face-attribute 'org-document-title nil   :font proportionately-spaced-font :weight 'bold :height 1.3)
      (set-face-attribute 'org-block nil            :inherit 'fixed-pitch :height 0.9)
      (set-face-attribute 'org-block-begin-line nil :inherit '(font-lock-comment-face fixed-pitch) :height 0.9)
      (set-face-attribute 'org-table nil            :font mono-spaced-font :height 0.9)
      (set-face-attribute 'org-formula nil          :font mono-spaced-font :height 0.9)
      (set-face-attribute 'org-code nil             :font mono-spaced-font)
      (set-face-attribute 'org-verbatim nil         :font mono-spaced-font)
      (set-face-attribute 'org-checkbox nil         :font mono-spaced-font)
      (set-face-attribute 'org-special-keyword nil  :inherit '(font-lock-comment-face fixed-pitch))
      (set-face-attribute 'org-meta-line nil        :inherit '(font-lock-comment-face fixed-pitch))))

  (when (daemonp)
    (add-hook 'server-after-make-frame-hook #'my/org-setup-faces))
  (when (display-graphic-p)
    (my/org-setup-faces))

  (org-babel-do-load-languages
   'org-babel-load-languages '((shell . t))))

(use-package org-appear
  :ensure t
  :commands (org-appear-mode)
  :hook     (org-mode . org-appear-mode)
  :config
  (setq org-appear-autoemphasis   t   ; Show bold, italics, verbatim, etc.
        org-appear-autolinks      t   ; Show links
        org-appear-autosubmarkers t)) ; Show sub- and superscripts

;;; LSP
;;;; Snippets
(use-package yasnippet
  :ensure t
  :defer t)

;;;; Eglot
(use-package eglot
  :ensure nil
  :config
  ;; Refactorings as `cr' keys, while `c' remains an operator otherwise
  (my/evil-define-operator-key 'evil-change eglot-mode-map
    "rn" #'eglot-rename
    "ra" #'eglot-code-actions
    "rf" #'eglot-format
    "ro" #'my/organize-imports)
  (keymap-set evil-normal-state-map "g I" #'eglot-find-implementation)

  ;; evil-collection binds `gD' to `xref-find-definitions-other-window' in
  ;; `eglot-mode-map', which would shadow a global binding
  (defun my/eglot-bind-declaration (mode &rest _)
    "Bind `gD' to find the declaration, once evil-collection has set up eglot."
    (when (eq mode 'eglot)
      (evil-define-key 'normal eglot-mode-map "gD" #'eglot-find-declaration)))
  (add-hook 'evil-collection-setup-hook #'my/eglot-bind-declaration)

  (set-face-attribute 'eglot-highlight-symbol-face nil :weight 'normal)

  (defun my/organize-imports ()
    "Organize imports, if the server can."
    (interactive)
    (when-let* (((eglot-server-capable :codeActionProvider))
                (action (car (eglot-code-actions (point-min) (point-max)
                                                 "source.organizeImports"))))
      (eglot-execute (eglot-current-server) action)
      (when (derived-mode-p 'java-mode 'java-ts-mode)
        (my/java-format-imports))))

  (defun my/organize-imports-on-save ()
    "Organize imports before saving, without blocking the save."
    (when (eglot-managed-p)
      (with-demoted-errors "Organize imports: %S"
        (let ((eglot-confirm-server-edits nil))
          (my/organize-imports)))))

  (add-hook 'before-save-hook #'my/organize-imports-on-save)

  ;; IntelliJ server puts qualified package or enclosing type in
  ;; `:labelDetails', while Eglot expects it to be in `:detail'.
  (defun my/eglot-completion-annotation (proxy)
    "Annotation for the completion candidate PROXY, saying where it comes from."
    (let* ((item (get-text-property 0 'eglot--lsp-item proxy))
           (label-details (plist-get item :labelDetails))
           (parts (seq-remove
                   #'string-empty-p
                   (mapcar (lambda (s) (string-trim (or s "")))
                           ;; Eglot expects the information in `detail'
                           (list (plist-get label-details :detail)
                                 (plist-get label-details :description)
                                 (plist-get item :detail)))))
           (annotation (if parts
                           (string-join parts " ")
                         (cdr (assoc (plist-get item :kind) eglot--kind-names)))))
      (when annotation
        (concat " " (propertize annotation 'face 'font-lock-function-name-face)))))

  (defun my/eglot-capf-label-details (capf)
    "Give CAPF's result our annotation function.
The capf's tail is a plist and `plist-get' takes the first hit, so
prepending ours to eglot's shadows it."
    (when capf
      (append (seq-take capf 3)
              (list :annotation-function #'my/eglot-completion-annotation)
              (nthcdr 3 capf))))

  (advice-add 'eglot-completion-at-point :filter-return
              #'my/eglot-capf-label-details))

;;;; Eldoc
(use-package eldoc
  :ensure nil
  :config
  (setq eldoc-documentation-strategy 'eldoc-documentation-compose-eagerly))

(use-package eldoc-box
  :ensure t
  :config
  (defun my/eldoc-box-signature (docs _interactive)
    "Show the signature help while in insert mode."
    (if-let* (((evil-insert-state-p))
              (doc (seq-find (lambda (doc)
                               (eq (plist-get (cdr doc) :origin)
                                   'eglot-signature-eldoc-function))
                             docs)))
        (eldoc-box--display (car doc))
      (eldoc-box-quit-frame)))

  (defun my/eldoc-box-signature-setup ()
    "Display signature help beside point for as long as eglot manages this buffer."
    (cond
     ((eglot-managed-p)
      (setq-local eldoc-box-position-function eldoc-box-at-point-position-function)
      (add-hook 'eldoc-display-functions #'my/eldoc-box-signature nil t)
      (add-hook 'post-command-hook #'eldoc-box--follow-cursor nil t))
     (t
      (remove-hook 'eldoc-display-functions #'my/eldoc-box-signature t)
      (remove-hook 'post-command-hook #'eldoc-box--follow-cursor t))))
  (add-hook 'eglot-managed-mode-hook #'my/eldoc-box-signature-setup)
  (add-hook 'evil-insert-state-exit-hook #'eldoc-box-quit-frame))

;;;; Flymake
(use-package flymake
  :ensure nil
  :config
  ;; Flymake backends refuse to run in untrusted buffers; trust everything
  ;; under a bookmarked location (directories keep their trailing slash).
  (bookmark-maybe-load-default-file)
  (setq trusted-content
        (delete-dups
         (append (mapcar (lambda (name)
                           (abbreviate-file-name
                            (expand-file-name (bookmark-get-filename name))))
                         (bookmark-all-names))
                 (and (listp trusted-content) trusted-content))))
  ;; Project-wide diagnostics
  (keymap-set evil-normal-state-map ", d" #'flymake-show-project-diagnostics)
  ;; Buffer diagnostics
  (keymap-set evil-normal-state-map ", D" #'flymake-show-buffer-diagnostics))

;;;;; ESLint
(use-package flymake-eslint
  :ensure t
  :config
  ;; `flymake-eslint-enable' would otherwise refuse to set up a buffer whose
  ;; project has no eslint binary yet, e.g. before `yarn install'.
  (setq flymake-eslint-defer-binary-check t)

  (defun my/flymake-eslint-enable ()
    "Lint the current buffer with its own project's eslint.
Runs from `eglot-managed-mode-hook' rather than from the major mode hook
because eglot replaces `flymake-diagnostic-functions' wholesale when it
takes a buffer over, which drops any backend registered before it."
    (when (and (eglot-managed-p)
               (derived-mode-p 'typescript-ts-base-mode))
      ;; Not `default-directory': eglot binds it to the project root while
      ;; activating the first buffer, which may sit above the package.
      (when-let* ((root (locate-dominating-file
                         (or buffer-file-name default-directory) "node_modules")))
        (setq-local flymake-eslint-executable-name
                    (expand-file-name "node_modules/.bin/eslint" root)))
      (flymake-eslint-enable)))

  (add-hook 'eglot-managed-mode-hook #'my/flymake-eslint-enable))

;;;;; Project-wide build diagnostics
(use-package flymake
  :ensure nil
  :commands flymake-show-project-diagnostics
  :preface
  (defvar my/sigasi-problem-sources '(("ext" "problems") ("lsp" "problems"))
    "`sigasi-dev' arguments that print each watcher's problems.")

  (defun my/sigasi-problems--read (args)
    "Problems printed by `sigasi-dev' ARGS, as (SEVERITY FILE LINE COL CODE MESSAGE)."
    (with-temp-buffer
      (apply #'process-file "sigasi-dev" nil t nil args)
      (goto-char (point-min))
      (let (problems)
        (while (not (eobp))
          (when (looking-at (concat "\\([^\t\n]+\\)\t\\([^\t\n]+\\)\t"
                                    "\\([0-9]+\\)\t\\([0-9]+\\)\t"
                                    "\\([^\t\n]+\\)\t\\(.*\\)"))
            (push (list (match-string 1) (match-string 2)
                        (string-to-number (match-string 3))
                        (string-to-number (match-string 4))
                        (match-string 5) (match-string 6))
                  problems))
          (forward-line 1))
        (nreverse problems))))

  (defun my/sigasi-java-build-errors ()
    "Number of errors in the gradle watch's last build."
    (seq-count (lambda (problem) (equal (car problem) "error"))
               (my/sigasi-problems--read '("lsp" "problems"))))
  :config
  (defvar my/sigasi-problems--files nil
    "Files the last refresh added to `flymake-list-only-diagnostics'.")

  (defun my/sigasi-problems--parse ()
    "Read every watcher's problems into an alist of (FILE . DIAGNOSTICS)."
    (let (by-file)
      (dolist (args my/sigasi-problem-sources)
        (pcase-dolist (`(,severity ,file ,line ,col ,code ,message)
                       (my/sigasi-problems--read args))
          (push (flymake-make-diagnostic
                 file (cons line col) nil
                 (pcase severity
                   ("error" :error)
                   ("warning" :warning)
                   (_ :note))
                 (format "%s: %s" code message))
                (alist-get file by-file nil nil #'equal))))
      by-file))

  (defun my/sigasi-problems-refresh (&rest _)
    "Put the watchers' problems in `flymake-list-only-diagnostics'.
Replaces the batch of the previous refresh.  Entries are keyed by file,
so the two can coexist in that variable."
    (let ((by-file (my/sigasi-problems--parse)))
      (dolist (file (append my/sigasi-problems--files (mapcar #'car by-file)))
        (setq flymake-list-only-diagnostics
              (assoc-delete-all file flymake-list-only-diagnostics)))
      (setq my/sigasi-problems--files (mapcar #'car by-file))
      (pcase-dolist (`(,file . ,diags) by-file)
        (push (cons file (nreverse diags)) flymake-list-only-diagnostics))))

  ;; `flymake-show-project-diagnostics' goes through this function, so the list
  ;; is up to date whenever it is shown or reverted.
  (advice-add 'flymake--project-diagnostics :before #'my/sigasi-problems-refresh))

;;;; Apheleia
(use-package apheleia
  :ensure t
  :hook (after-init . apheleia-global-mode)
  :config
  ;; match VS Code behavior
  (add-to-list 'apheleia-mode-alist
               '("/package\\(-lock\\)?\\.json\\'" . prettier-json-stringify))
  (setf (alist-get 'prettier apheleia-formatters)
        '("apheleia-npx" "prettier" "--stdin-filepath" filepath))

  (add-to-list 'apheleia-formatters
               '(sigasi-java-format . ((my/sigasi-java-format-program)
                                       inplace
                                       (my/sigasi-java-format-lines-args))))
  (add-to-list 'apheleia-mode-alist '(java-mode . sigasi-java-format))
  (add-to-list 'apheleia-mode-alist '(java-ts-mode . sigasi-java-format))

  (defun my/sigasi-java-format-script ()
    "Return the Sigasi repo's gradlew above this buffer's file, or nil."
    (when-let* ((file buffer-file-name)
                (root (locate-dominating-file file "scripts/FormatJavaImpl.java")))
      (expand-file-name "gradlew" root)))

  (defun my/git (&rest args)
    "Run git with ARGS beside this buffer's file. Return stdout lines, or nil on failure."
    (let ((default-directory (file-name-directory buffer-file-name)))
      (with-temp-buffer
        (when (eq 0 (apply #'call-process "git" nil '(t nil) nil args))
          (split-string (buffer-string) "\n" t)))))

  (defun my/sigasi-java-changed-lines ()
    "Lines changed since HEAD as \"a-b,c-d\"; t if untracked, nil if none.
Diffing the file on disk is safe: Apheleia runs after the save."
    (let ((file (file-name-nondirectory buffer-file-name)))
      (if (not (my/git "ls-files" "--" file))
          t
        (let (ranges)
          (dolist (line (my/git "diff" "--no-ext-diff" "--no-color" "-U0" "HEAD" "--" file))
            ;; A count of 0 is a pure deletion: nothing to format.
            (when (string-match "\\`@@ -[0-9,]+ \\+\\([0-9]+\\)\\(?:,\\([0-9]+\\)\\)? @@"
                                line)
              (let ((first (string-to-number (match-string 1 line)))
                    (count (if (match-string 2 line)
                               (string-to-number (match-string 2 line))
                             1)))
                (when (> count 0)
                  (push (format "%d-%d" first (+ first count -1)) ranges)))))
          (when ranges
            (string-join (nreverse ranges) ","))))))

  (defun my/sigasi-java-format-program ()
    "Command running `gradlew formatJava'; \"true\" outside the Sigasi repo
or when no line changed."
    (if-let* ((gradlew (my/sigasi-java-format-script))
              ((my/sigasi-java-changed-lines)))
        ;; Gradle wants the file and --lines in one --args string; $0 is gradlew.
        (list "sh" "-c" "exec \"$0\" -q -p \"${0%/*}\" :formatJava --args=\"$*\""
              gradlew)
      "true"))

  (defun my/sigasi-java-format-lines-args ()
    "`--lines' arguments for formatJava; nil formats the whole file."
    (when-let* (((my/sigasi-java-format-script))
                (lines (my/sigasi-java-changed-lines))
                ((stringp lines)))
      (list "--lines" lines))))

;;;; Java LSP
;; Java via jls (see lisp/jls-eglot.el) or JetBrains' IntelliJ language server
;; (see lisp/intellij-eglot.el), picked by `my/java-server'.
;; The IntelliJ server is an EAP preview and expires 30 days after its build date.
(use-package intellij-eglot
  :ensure nil
  :hook ((java-mode java-ts-mode) . my/java-eglot-ensure)
  :init
  (defvar my/java-server 'intellij
    "Java language server for the Sigasi repo: `jls' or `intellij'.
Applies to the next server eglot starts.")

  (defun my/java-server-contact (&rest args)
    "Contact of the server `my/java-server' names."
    (apply (if (eq my/java-server 'intellij) #'intellij-server-contact #'jls-contact)
           args))

  (defun my/java-eglot-ensure ()
    "Register the chosen server with eglot, then manage this buffer."
    (require 'jls-eglot)                ; Loads intellij-eglot as well
    ;; Ahead of the entry intellij-eglot registers when it loads.
    (add-to-list 'eglot-server-programs
                 '((java-mode java-ts-mode) . my/java-server-contact))
    (if (eq my/java-server 'intellij)
        (intellij-server-ensure)
      (jls-ensure)))

  ;; The server's organize imports skips the formatter, which is what puts the
  ;; blank lines between the import groups that .editorconfig defines.
  (defun my/java-format-imports ()
    "Format the import block, which spaces the import groups."
    (save-excursion
      (goto-char (point-min))
      (when (re-search-forward "^import " nil t)
        (let ((start (line-beginning-position))
              end)
          (goto-char start)
          (while (and (not (eobp)) (looking-at "^\\(import .*\\)?$"))
            (when (match-beginning 1)
              (setq end (line-end-position)))
            (forward-line 1))
          (eglot-format start end))))))

(use-package jarchive
  :ensure t
  :hook (after-init . jarchive-mode))

;;; DAP
(use-package dape
  :ensure t
  :hook ((dape-info-parent-mode dape-repl-mode) . my/dape-no-wrap)
  :config
  (defun my/dape-no-wrap ()
    "Truncate lines instead of wrapping."
    (visual-line-mode -1)
    (setq truncate-lines t))
  (setq dape-buffer-window-arrangement 'gud)
  (setq dape-info-buffer-window-groups
        '((dape-info-stack-mode
           dape-info-threads-mode
           dape-info-modules-mode
           dape-info-sources-mode
           dape-info-breakpoints-mode)
          (dape-info-scope-mode
           dape-info-watch-mode)))

  (set-face-attribute 'dape-source-line-face nil
                      :background (modus-themes-get-color-value 'bg-yellow-subtle)
                      :extend t)

  (transient-define-prefix my/dape-transient ()
    [:hide always
           ("q"        "close menu" transient-quit-one)
           ("<escape>" "close menu" transient-quit-one)]
    [["Session"
      ("d" "start"      dape)
      ("r" "restart"    dape-restart)
      ("D" "detach"     dape-disconnect-quit)
      ("K" "kill"       dape-kill)
      ("Q" "quit all"   dape-quit)]
     ["Step"
      ("c" "continue"   dape-continue)
      ("n" "next"       dape-next              :transient t)
      ("s" "step in"    dape-step-in           :transient t)
      ("o" "step out"   dape-step-out          :transient t)
      ("u" "until"      dape-until)
      ("f" "restart frame" dape-restart-frame)
      ("p" "pause"      dape-pause)]
     ["Inspect"
      ("i" "info"       dape-info)
      ("R" "repl"       dape-repl)
      ("w" "watch"      dape-watch-dwim)
      ("m" "memory"     dape-memory)
      ("M" "disassemble" dape-disassemble)]
     ["Select"
      ("S" "stack"      dape-select-stack)
      ("t" "thread"     dape-select-thread)
      ("T" "session"    dape-select-session)]])

  (keymap-set evil-normal-state-map "SPC" #'my/dape-transient)

  (defun my/dape-start-or-continue ()
    "Resume a stopped session, or start the one this buffer's mode calls for."
    (interactive)
    (cond ((dape--live-connection 'stopped 'nowarn)
           (call-interactively #'dape-continue))
          ((dape--live-connection 'parent 'nowarn)
           (message "A debug session is already running; nothing to resume"))
          ((derived-mode-p 'typescript-ts-base-mode 'tsx-ts-mode 'js-ts-mode)
           (my/vscode-inspect))
          ((derived-mode-p 'java-mode 'java-ts-mode)
           (if (eq my/java-server 'intellij)
               (dape (dape--config-eval 'sigasi-lsp-server nil))
             (my/jls-debug-lsp-server)))
          (t (call-interactively #'dape))))

  (keymap-set evil-normal-state-map "<f5>"  #'my/dape-start-or-continue)
  (keymap-set evil-normal-state-map "<f10>" #'dape-next)
  (keymap-set evil-normal-state-map "<f11>" #'dape-step-in)
  (keymap-set evil-normal-state-map "<f12>" #'dape-step-out)

  ;; Breakpoint commands as `dp' keys
  (my/evil-define-operator-key 'evil-delete prog-mode-map
    "pp" #'dape-breakpoint-toggle
    "pe" #'dape-breakpoint-expression
    "pl" #'dape-breakpoint-log
    "ph" #'dape-breakpoint-hits
    "pf" #'dape-breakpoint-function
    "pt" #'my/dape-breakpoint-toggle-all
    "pD" #'dape-breakpoint-remove-all)

  (defun my/dape-breakpoint-toggle-all ()
    "Disable all line breakpoints, or enable them when none is enabled.
Function breakpoints are left alone; dape sends them even when disabled."
    (interactive)
    (let* ((breakpoints (cl-remove-if-not
                         (lambda (breakpoint)
                           (and (dape--source-breakpoint-p breakpoint)
                                (not (eq (dape--source-breakpoint-type breakpoint) 'until))))
                         dape--breakpoints))
           (disable (cl-some (lambda (breakpoint) (not (dape--breakpoint-disabled breakpoint)))
                             breakpoints)))
      (unless breakpoints (user-error "No breakpoints"))
      (dolist (breakpoint breakpoints)
        (dape--breakpoint-disable breakpoint disable))
      (dape--breakpoint-notify-all)
      (message "%s %d breakpoint%s" (if disable "Disabled" "Enabled")
               (length breakpoints) (if (cdr breakpoints) "s" ""))))

  (defun my/dape-goto-execution-point ()
    "Go to the source line of the selected stack frame."
    (interactive)
    (let* ((conn (dape--live-connection 'stopped))
           (frame (dape--current-stack-frame conn))
           (path (plist-get (plist-get frame :source) :path))
           (file (and path (dape--file-name-local conn path))))
      (unless (and file (file-exists-p file))
        (user-error "The selected frame has no source file"))
      (evil-set-jump)
      (find-file file)
      (goto-char (point-min))
      (forward-line (1- (plist-get frame :line)))
      (back-to-indentation)))

  (evil-define-operator my/dape-evaluate-operator (beg end)
    "Evaluate the text from BEG to END in the debuggee."
    :move-point nil
    (dape-evaluate-expression
     (or (dape--live-connection 'stopped t) (dape--live-connection 'last))
     (string-trim (buffer-substring-no-properties beg end))))

  ;; Only while a session runs; `[f' and `]f' are `find-file-at-point' otherwise
  (evil-define-minor-mode-key 'normal 'dape-active-mode
    "[f" #'dape-stack-select-up
    "]f" #'dape-stack-select-down
    "g." #'my/dape-goto-execution-point)
  (evil-define-minor-mode-key '(normal visual) 'dape-active-mode
    "g=" #'my/dape-evaluate-operator))

;;;; Dape: VS Code extension host
(use-package dape
  :ensure nil
  :config
  (defun my/sigasi-repo-root ()
    (file-name-as-directory
     (or (getenv "SIGASI_REPO_ROOT")
         (user-error "SIGASI_REPO_ROOT is not set"))))

  (defun my/vscode-extension-path ()
    (file-name-as-directory
     (or (getenv "SIGASI_EXTENSION_DIR")
         (user-error "SIGASI_EXTENSION_DIR is not set"))))

  (defvar my/vscode-inspect-port 9229)

  (defun my/vscode-inspect ()
    (make-process
     :name "vscode-inspect"
     :command '("sigasi-dev" "start" "--debug" "--follow")
     :connection-type 'pipe
     :filter #'my/vscode-inspect-filter))

  (defun my/vscode-inspect-filter (proc string)
    "Restart Dape when a new port gets published"
    (if (string-equal string "port none\n")
        (progn
          (message "stopping VS Code inspector")
          (interrupt-process proc))
      (let ((port (string-to-number string)))
        (when (not (zerop port))
          (setq my/vscode-inspect-port port)
          (dape--kill-busy-wait)
          (message (concat "reloading dape with port " string))
          (dape (dape--config-eval 'sigasi-extension nil))))))

  (defun my/js-debug-adapter ()
    "Get config from dape's `js-debug-node'."
    (let ((config (alist-get 'js-debug-node dape-configs)))
      (mapcan (lambda (key) (list key (plist-get config key)))
              '(ensure command command-args port))))

  (add-to-list 'dape-configs
               `(sigasi-extension
                 ,@(my/js-debug-adapter)
                 modes (typescript-ts-mode tsx-ts-mode js-ts-mode)
                 :type "pwa-extensionHost"
                 :request "attach"
                 :port my/vscode-inspect-port
                 :cwd my/vscode-extension-path
                 :__workspaceFolder (directory-file-name (my/vscode-extension-path))
                 :sourceMaps t
                 :outFiles ["${workspaceFolder}/app/**/*.js"]
                 :resolveSourceMapLocations ["${workspaceFolder}/**"
                                             "!**/node_modules/**"
                                             "!**/.vscode-test/**"])))

;;;; Dape: IntelliJ JVM attach
;; The server implements DAP but reaches it only over LSP: `start_debug_server'
;; starts an adapter and answers with its port.  The debuggee is reached by
;; JDWP, so start it listening first -- `-DdebugPort=5005' for a tycho-surefire
;; run, 5011 for the infinite-server launch group.
(use-package dape
  :ensure nil
  :config
  (defvar my/jvm-debug-port 5005
    "JDWP port the debuggee is listening on.")

  ;; The adapter reports `Source.path' as a `file://' URI where DAP wants a
  ;; plain path, so `dape--object-to-marker' finds no file and drops the
  ;; stack-frame overlay.
  (defun my/dape-uri-to-file-name (path)
    "Convert a `file://' URI to a file name; pass anything else through."
    (if (and (stringp path) (string-prefix-p "file://" path))
        (url-unhex-string (url-filename (url-generic-parse-url path)))
      path))

  (advice-add 'dape--file-name-local :filter-return #'my/dape-uri-to-file-name)

  ;; The adapter renders values asynchronously and answers with
  ;; IntelliJ's placeholder until they are ready.
  (defvar my/dape-placeholder-retries 0
    "Refetches spent on placeholders since the last stop.")

  (defun my/dape-reset-placeholder-retries (&rest _)
    (setq my/dape-placeholder-retries 0))

  (defun my/dape-placeholder-shown-p ()
    "Non-nil when a visible Scope or Watch buffer shows the placeholder."
    (seq-some (lambda (buffer)
                (with-current-buffer buffer
                  (and (derived-mode-p 'dape-info-scope-mode 'dape-info-watch-mode)
                       (get-buffer-window buffer)
                       (save-excursion
                         (goto-char (point-min))
                         (search-forward "Collecting data…" nil t)))))
              (buffer-list)))

  (defun my/dape-refetch-placeholders ()
    "Refetch variables if the placeholder is still shown, up to 5 times per stop."
    (when-let* (((< my/dape-placeholder-retries 5))
                ((my/dape-placeholder-shown-p))
                (conn (dape--live-connection 'stopped t)))
      (cl-incf my/dape-placeholder-retries)
      (dape--update conn 'variables)))

  (defun my/dape-schedule-placeholder-refetch (&rest _)
    ;; The info buffers redraw asynchronously, so check after they have
    (run-with-timer 0.5 nil #'my/dape-refetch-placeholders))

  (add-hook 'dape-stopped-hook #'my/dape-reset-placeholder-retries)
  (add-hook 'dape-update-ui-hook #'my/dape-schedule-placeholder-refetch t)
  ;; Expanding a node fetches its children without running `dape-update-ui-hook'
  (dolist (fn '(my/dape-reset-placeholder-retries my/dape-schedule-placeholder-refetch))
    (advice-add 'dape-info-scope-toggle :after fn))

  ;; Merely evaluating dape's own `jdtls' config fires
  ;; `vscode.java.resolveMainClass' at whatever server is attached, malformed.
  (setq dape-configs (assq-delete-all 'jdtls dape-configs))

  (defvar my/sigasi-lsp-server-source
    "com.sigasi.lsp.server/src/com/sigasi/lsp/server/LspServer.java"
    "Source of the LSP server main class, relative to the project root.")

  (defun my/intellij-resolve-launch (file)
    "Ask the server for FILE's JVM launch paths, a `JvmLaunchPaths'."
    (eglot-execute (eglot-current-server)
                   `(:command "intellij.java.resolveLaunch"
                              :arguments [( :uri ,(eglot-path-to-uri file)
                                            :cwd ,(file-name-directory file))])))

  (defun my/sigasi-confirm-build ()
    "Ask before debugging the previous classes when the last build failed."
    ;; A failed build leaves the previous classes in place.
    (let ((errors (my/sigasi-java-build-errors)))
      (when (and (> errors 0)
                 (not (y-or-n-p
                       (format "The last build has %d error%s; debug the previous classes? "
                               errors (if (= errors 1) "" "s")))))
        (user-error "Fix the build first, see `flymake-show-project-diagnostics'"))))

  (defun my/intellij-dap-port ()
    "Start the IntelliJ server's DAP adapter and return its port."
    (eglot-execute (eglot-current-server) '(:command "start_debug_server")))

  (add-to-list 'dape-configs
               `(sigasi-java
                 modes (java-mode java-ts-mode)
                 ensure ,(lambda (_config)
                           (unless (eglot-current-server)
                             (user-error "No eglot connection in %s" (buffer-name)))
                           (unless (seq-contains-p
                                    (eglot-server-capable :executeCommandProvider :commands)
                                    "start_debug_server")
                             (user-error "This language server provides no DAP adapter")))
                 ;; `port' reaches the adapter; `:port' is the JDWP port.
                 fn ,(lambda (config)
                       (plist-put config 'port (my/intellij-dap-port)))
                 ;; `:type' is the DAP adapterID; the server knows only its own.
                 :type "intellij_jvm"
                 :request "attach"
                 :port my/jvm-debug-port))

  ;; `lsp-server.launch' as a DAP launch.  Not the infinite-server harness: it
  ;; spawns its child with `server=n', which needs a *listening* debugger.
  (add-to-list 'dape-configs
               `(sigasi-lsp-server
                 modes (java-mode java-ts-mode)
                 ensure ,(let ((ensure (plist-get (alist-get 'sigasi-java dape-configs) 'ensure)))
                           (lambda (config)
                             (funcall ensure config)
                             (my/sigasi-confirm-build)))
                 ;; The adapter infers nothing: it demands javaExec and paths.
                 fn ,(lambda (config)
                       (let* ((root (project-root
                                     (or (project-current)
                                         (user-error "Not inside a project"))))
                              (file (expand-file-name my/sigasi-lsp-server-source root))
                              (paths (progn
                                       (unless (file-exists-p file)
                                         (user-error "No %s under %s" my/sigasi-lsp-server-source root))
                                       (my/intellij-resolve-launch file))))
                         (thread-first
                           config
                           (plist-put 'port (my/intellij-dap-port))
                           (plist-put :javaExec (plist-get paths :javaExec))
                           (plist-put :classPaths (plist-get paths :classpath))
                           (plist-put :modulePaths (plist-get paths :modulePath))
                           (plist-put :moduleContentPaths (plist-get paths :moduleContentPaths))
                           (plist-put :cwd (or (plist-get paths :workingDirectory) root)))))
                 :type "intellij_jvm"
                 :request "launch"
                 ;; No `moduleName': the adapter reads it as a JPMS module, and
                 ;; this codebase has no module-info.java.
                 :mainClass "com.sigasi.lsp.server.LspServer"
                 ;; A List<String>: a joined string serialises as a JsonLiteral.
                 :vmArgs ["-Dguice_bytecode_gen_option=DISABLED"
                          "--enable-native-access=ALL-UNNAMED"
                          "--sun-misc-unsafe-memory-access=allow"
                          "-Xmx8g" "-Xss4m"
                          "-XX:+UseG1GC" "-XX:+EnableDynamicAgentLoading"
                          "-XX:G1PeriodicGCInterval=60000"
                          "-XX:-G1PeriodicGCInvokesConcurrent"
                          "-XX:MinHeapFreeRatio=5" "-XX:MaxHeapFreeRatio=30"
                          "-XX:+UseStringDeduplication"
                          "-Dsigasi.dev.mode=true"])))

;;;; Dape: jls JVM attach
;; jls's own adapter (see lisp/jls-eglot.el), independent of the eglot
;; server.  Attach only, line breakpoints only, values shown by their
;; `toString()', and evaluate runs Groovy rather than Java.
(use-package dape
  :ensure nil
  :config
  (add-to-list 'dape-configs
               `(sigasi-java-jls
                 modes (java-mode java-ts-mode)
                 ;; Lambdas, as dape evaluates a bare symbol before `ensure'
                 ;; could load it.
                 command ,(lambda ()
                            (require 'jls-eglot)
                            (jls-debug-adapter))
                 ;; The adapter finds a frame's file in these and nowhere else.
                 fn ,(lambda (config)
                       (require 'jls-eglot)
                       (plist-put config :sourceRoots
                                  (vconcat (jls-source-roots
                                            (project-root
                                             (or (project-current)
                                                 (user-error "Not inside a project")))))))
                 :type "java"
                 :request "attach"
                 ;; JDWP, on localhost.
                 :port my/jvm-debug-port))

  ;; The adapter cannot launch, so `sigasi-dev lsp debug' starts the server
  ;; held for a debugger and reports `debug-port N', which is attached to.
  ;; Its output collects in a buffer that is never displayed, and whatever
  ;; is added there is copied to the dape REPL once one exists.
  (defvar my/jls-lsp-server nil
    "The `sigasi-dev lsp debug' process F5 started, while it runs.")

  (defvar-local my/jls-lsp-server-forwarded nil
    "End of the server output already copied to the dape REPL.")

  (defun my/jls-lsp-server-forward ()
    "Copy the server output the dape REPL has not seen yet, if there is a REPL."
    (when-let* ((buffer (get-buffer "*sigasi-lsp-server*"))
                ((get-buffer "*dape-repl*")))
      (with-current-buffer buffer
        (let ((from (or my/jls-lsp-server-forwarded (point-min))))
          (when (< from (point-max))
            (dape--repl-insert (buffer-substring-no-properties from (point-max)))
            ;; Insertion type nil: stays put as output is appended after it.
            (setq my/jls-lsp-server-forwarded (copy-marker (point-max))))))))

  ;; A REPL made by a new session gets what came before it, from the last one.
  (add-hook 'dape-repl-mode-hook
            (lambda () (run-at-time 0 nil #'my/jls-lsp-server-forward)))

  (defun my/jls-attach-lsp-server (port)
    "Attach jls's adapter to the language server's JDWP PORT."
    (dape (dape--config-eval 'sigasi-java-jls (list :port port))))

  (defun my/jls-lsp-server-filter (proc string)
    "Append PROC's output to its buffer, attaching once it reports its port."
    (when (buffer-live-p (process-buffer proc))
      (with-current-buffer (process-buffer proc)
        (let ((inhibit-read-only t)
              (start (marker-position (process-mark proc))))
          (save-excursion
            (goto-char start)
            (insert (ansi-color-apply string))
            (set-marker (process-mark proc) (point))
            ;; Whole lines, from the start of the one this chunk continues,
            ;; as a port line may arrive split across chunks.  The JVM listens
            ;; again on a new port whenever a debugger detaches: F5 attaches to
            ;; the latest, but only the first is attached to unasked.
            (goto-char start)
            (forward-line 0)
            (while (re-search-forward "^debug-port \\([0-9]+\\)\n" (process-mark proc) t)
              (let ((port (string-to-number (match-string 1)))
                    (source (process-get proc 'source)))
                (process-put proc 'port port)
                (unless (process-get proc 'attached)
                  (process-put proc 'attached t)
                  ;; Out of the process filter.
                  (run-at-time 0 nil
                               (lambda ()
                                 (with-current-buffer (if (buffer-live-p source)
                                                          source
                                                        (current-buffer))
                                   (my/jls-attach-lsp-server port))))))))))
      (my/jls-lsp-server-forward)))

  (defun my/jls-lsp-server-sentinel (proc event)
    "Note in PROC's buffer, and so the REPL, that the server ended."
    (unless (process-live-p proc)
      (when (eq proc my/jls-lsp-server)
        (setq my/jls-lsp-server nil))
      (my/jls-lsp-server-filter proc (format "sigasi-dev lsp debug: %s" event))
      ;; Failed before there was a session to show why in.
      (unless (or (zerop (process-exit-status proc)) (process-get proc 'port))
        (display-buffer (process-buffer proc)))))

  (defun my/jls-debug-lsp-server ()
    "Run the language server held for a debugger, and attach jls's adapter.
The server runs the watch's last build.  If it is still running, after a
detach, attach to it again instead."
    (interactive)
    (if (process-live-p my/jls-lsp-server)
        (my/jls-attach-lsp-server (or (process-get my/jls-lsp-server 'port)
                                      (user-error "The language server has not reported its port yet")))
      (my/sigasi-confirm-build)
      (let ((default-directory (my/sigasi-repo-root))
            (buffer (get-buffer-create "*sigasi-lsp-server*")))
        (with-current-buffer buffer
          (special-mode)
          (let ((inhibit-read-only t)) (erase-buffer))
          (setq my/jls-lsp-server-forwarded nil))
        (setq my/jls-lsp-server
              (make-process :name "sigasi-lsp-server"
                            :buffer buffer
                            :command '("sigasi-dev" "lsp" "debug")
                            :filter #'my/jls-lsp-server-filter
                            :sentinel #'my/jls-lsp-server-sentinel))
        (process-put my/jls-lsp-server 'source (current-buffer)))))

  (defun my/jls-lsp-server-stop ()
    "Stop the language server F5 started, as after a detach."
    (interactive)
    (unless (process-live-p my/jls-lsp-server)
      (user-error "No language server started by F5 is running"))
    ;; `sigasi-dev' stops the server on SIGINT.
    (interrupt-process my/jls-lsp-server))

  (defun my/dape-quit-debuggees (quit &rest args)
    "Run QUIT with ARGS, then stop the processes F5 and `, T' started.
Quitting terminates them through the adapter, but when that fails dape
only detaches, which would leave them running.  Also when QUIT signals."
    (unwind-protect (apply quit args)
      (my/dape-stop-debuggees)))

  (defun my/dape-stop-debuggees ()
    "Stop the processes F5 and `, T' started for a debugger."
    (when (process-live-p my/jls-lsp-server)
      (interrupt-process my/jls-lsp-server))
    (dolist (buffer (buffer-list))
      (with-current-buffer buffer
        (when-let* (((derived-mode-p 'my/test-mode))
                    ((bound-and-true-p my/test-attached))
                    (process (get-buffer-process buffer))
                    ((process-live-p process)))
          (interrupt-process process)))))

  (advice-add 'dape-quit :around #'my/dape-quit-debuggees))

;;;; Dape: Tests
;; `, t' runs the test around point through `sigasi-dev', `, T' debugs it:
;; the run prints `debug-port N' once the code under test waits for a
;; debugger, and dape attaches to it.

;;;;; Mocha
(use-package dape
  :ensure nil
  :config
  (defvar my/vscode-test-callers '("suite" "test" "describe" "it")
    "Mocha functions whose first argument titles a suite or a test.")

  (defun my/vscode-test-title ()
    "Mocha's full title for the test around point."
    (let ((node (treesit-node-at (point)))
          titles innermost)
      (while node
        (when-let* (((equal (treesit-node-type node) "call_expression"))
                    (caller (treesit-node-child-by-field-name node "function"))
                    ((member (treesit-node-text caller) my/vscode-test-callers))
                    (args (treesit-node-child-by-field-name node "arguments"))
                    (string (treesit-node-child args 0 t))
                    (title (treesit-node-child string 0 t)))
          (push (treesit-node-text title) titles)
          (unless innermost (setq innermost (treesit-node-text caller))))
        (setq node (treesit-node-parent node)))
      (if (member innermost '("test" "it"))
          (string-join titles " ")
        "")))

  ;; Mocha reports a stack frame as `at NAME (FILE:LINE:COLUMN)'.  The
  ;; built-in `java' rule matches that shape too, but it has no column
  ;; group, so it takes `:LINE' to be part of the file name and COLUMN
  ;; to be the line.
  (add-to-list 'compilation-error-regexp-alist-alist
               '(my/node-frame
                 "^[ \t]*at \\(?:.*(\\)?\\([^()]+\\):\\([0-9]+\\):\\([0-9]+\\))?$"
                 1 2 3)))

;;;;; JUnit
(use-package dape
  :ensure nil
  :config
  (defvar my/java-test-annotations
    '("Test" "ParameterizedTest" "RepeatedTest" "TestFactory" "TestTemplate")
    "JUnit annotations that make a method a test.")

  (defun my/java-test-method-p (node)
    "Whether NODE declares a test method."
    (and (equal (treesit-node-type node) "method_declaration")
         (seq-some (lambda (child)
                     (and (equal (treesit-node-type child) "modifiers")
                          (seq-some (lambda (annotation)
                                      (when-let* ((name (treesit-node-child-by-field-name
                                                         annotation "name")))
                                        ;; Possibly qualified, `@org.junit.jupiter.api.Test'
                                        (member (car (last (split-string
                                                            (treesit-node-text name t) "\\.")))
                                                my/java-test-annotations)))
                                    (treesit-node-children child))))
                   (treesit-node-children node))))

  (defun my/java-test-title ()
    "The test around point, as `sigasi-dev lsp test' takes it.
The nested classes, then the test method, joined with dots.  Empty outside
of both, which runs the whole file."
    (let ((node (treesit-node-at (point)))
          classes method)
      (while node
        (pcase (treesit-node-type node)
          ("method_declaration"
           (when (and (not classes) (not method) (my/java-test-method-p node))
             (setq method (treesit-node-text
                           (treesit-node-child-by-field-name node "name") t))))
          ("class_declaration"
           ;; The file's own class is in the command already
           (unless (equal (treesit-node-type (treesit-node-parent node)) "program")
             (push (treesit-node-text
                    (treesit-node-child-by-field-name node "name") t)
                   classes))))
        (setq node (treesit-node-parent node)))
      (string-join (append classes (and method (list method))) ".")))

  (defun my/java-frame-file ()
    "Source of the stack frame just matched, from its package and file name."
    (let ((relative (concat (string-replace "." "/" (match-string-no-properties 1))
                            (match-string-no-properties 2))))
      (list (or (car (file-expand-wildcards (concat "*/src/" relative)))
                (car (file-expand-wildcards (concat "*/src/test/java/" relative)))
                relative))))

  ;; A frame names only the class and the file, `at
  ;; app//com.sigasi.Foo.bar(Foo.java:12)', so the source is found from the
  ;; package.  Only our own frames: the others would be errors with no file.
  (add-to-list 'compilation-error-regexp-alist-alist
               '(my/java-frame
                 "^[ \t]+at \\(?:[^ \t/]*/+\\)?\\(com\\.sigasi\\.\\(?:[a-z_][a-z0-9_]*\\.\\)*\\)[^ \t(]*(\\([^():]+\\.java\\):\\([0-9]+\\))$"
                 my/java-frame-file 3))
  (add-to-list 'compilation-error-regexp-alist-alist
               '(my/javac
                 "^\\(/[^:\n]+\\.java\\):\\([0-9]+\\): \\(?:error\\|\\(warning\\)\\): "
                 1 2 nil (3))))

;;;;; Running
(use-package dape
  :ensure nil
  :config
  (defvar my/test-runners
    '((:modes (typescript-ts-base-mode)
              :command ("sigasi-dev" "ext" "test")
              :directory my/vscode-extension-path
              :title my/vscode-test-title
              :dape-config sigasi-extension)
      (:modes (java-ts-mode)
              :command ("sigasi-dev" "lsp" "test")
              :directory my/sigasi-repo-root
              :title my/java-test-title
              :dape-config my/java-dape-config))
    "How to run the tests of a major mode.
:command runs the test file and title it is given, :directory is a function
returning where, :title a function returning the title of the test around
point, and :dape-config the entry of `dape-configs' that attaches, or a
function returning it.")

  (defun my/java-dape-config ()
    "The attach config of the server `my/java-server' names."
    (if (eq my/java-server 'intellij) 'sigasi-java 'sigasi-java-jls))

  (defun my/test-runner ()
    "The entry of `my/test-runners' for the current buffer."
    (or (seq-find (lambda (runner)
                    (apply #'derived-mode-p (plist-get runner :modes)))
                  my/test-runners)
        (user-error "No test runner for %s" major-mode)))

  (defvar-local my/test-run nil
    "The run's runner and the buffer it started from, (RUNNER . SOURCE).")
  ;; `recompile' resets the buffer's local variables
  (put 'my/test-run 'permanent-local t)

  (defun my/test-compile (&rest options)
    "Run the test around point in a compilation buffer, with OPTIONS."
    (let* ((runner (my/test-runner))
           (source (current-buffer))
           (command (mapconcat #'shell-quote-argument
                               `(,@(plist-get runner :command) ,@options
                                 ,buffer-file-name
                                 ,(funcall (plist-get runner :title)))
                               " "))
           (default-directory (funcall (plist-get runner :directory))))
      (with-current-buffer (compilation-start command #'my/test-mode)
        (setq my/test-run (cons runner source)))))

  (defun my/test ()
    "Run the test around point."
    (interactive)
    (my/test-compile))

  (defun my/test-debug ()
    "Debug the test around point."
    (interactive)
    (my/test-compile "--debug"))

  (defvar-local my/test-attached nil
    "Non-nil once this run has been attached to.
Not permanent, so `recompile' resets it.")

  (defun my/test-attach ()
    "Attach dape once the run reports the port to attach to."
    (save-excursion
      (goto-char compilation-filter-start)
      (forward-line 0)
      ;; Only the first: a JVM announces its JDWP port again whenever a
      ;; debugger detaches, which would attach a new session.
      (when (and (not my/test-attached)
                 (re-search-forward "^debug-port \\([0-9]+\\)$" nil t))
        (setq my/test-attached t)
        (pcase-let ((`(,runner . ,source) my/test-run)
                    (port (string-to-number (match-string 1))))
          (unless (buffer-live-p source)
            (user-error "The buffer this test run started from is gone"))
          ;; From the source buffer, whose eglot server `sigasi-java' starts
          ;; its adapter through, and out of the process filter, as that
          ;; waits on eglot.
          (run-at-time 0 nil
                       (lambda ()
                         (with-current-buffer source
                           (let ((config (plist-get runner :dape-config)))
                             (dape (dape--config-eval (if (functionp config)
                                                          (funcall config)
                                                        config)
                                                      (list :port port)))))))))))

  (define-derived-mode my/test-mode compilation-mode "Sigasi-Test"
    "Compilation mode for a `sigasi-dev' test run."
    (setq-local compilation-error-regexp-alist '(my/node-frame my/java-frame my/javac))
    (setq-local compilation-transform-file-match-alist '(("node:" nil)))
    (add-hook 'compilation-filter-hook #'my/test-attach nil t)
    ;; Without this the escapes show up as text.
    (add-hook 'compilation-filter-hook #'ansi-color-compilation-filter nil t))

  (keymap-set evil-normal-state-map ", t" #'my/test)
  (keymap-set evil-normal-state-map ", T" #'my/test-debug))

;;; ACP
(use-package agent-shell
  :ensure t
  :config
  (setq agent-shell-preferred-agent-config 'claude-code)
  (setq agent-shell-anthropic-default-session-mode-id "auto")
  (setq agent-shell-session-restore-verbosity 'full)

  (defun my/agent-shell-file-line-context ()
    "The current line as context, when the buffer visits a file."
    (when buffer-file-name
      (agent-shell--get-current-line-context :agent-cwd (agent-shell-cwd))))
  (setq agent-shell-context-sources
        '(files region error my/agent-shell-file-line-context))

  (setq agent-shell-screenshot-command
        '("sh" "-c" "geometry=$(slurp) && grim -g \"$geometry\" \"$1\"" "screenshot"))

  (keymap-set evil-normal-state-map ", c" #'agent-shell)
  (keymap-set evil-normal-state-map ", C" #'agent-shell-switch-buffer)

  (transient-define-prefix my/agent-shell-send-transient ()
    "Send context to an agent shell."
    [:hide always
           ("q"        "close menu" transient-quit-one)
           ("<escape>" "close menu" transient-quit-one)
           (">"        "dwim"       agent-shell-send-dwim)]
    [["Send"
      ("d" "dwim (region or error)" agent-shell-send-dwim)
      ("r" "region"                 agent-shell-send-region)
      ("f" "file (or dired marks)"  agent-shell-send-file)
      ("o" "other file"             agent-shell-send-other-file)
      ("s" "screenshot"             agent-shell-send-screenshot)
      ("i" "clipboard image"        agent-shell-send-clipboard-image)]
     ["To a picked shell"
      ("R" "region"                 agent-shell-send-region-to)
      ("F" "file"                   agent-shell-send-file-to)
      ("S" "screenshot"             agent-shell-send-screenshot-to)
      ("I" "clipboard image"        agent-shell-send-clipboard-image-to)]])

  (keymap-set evil-normal-state-map "g >" #'my/agent-shell-send-transient))

;;; Language specific
(use-package sly
  :ensure nil
  :config
  (setq sly-mrepl-history-file-name "/home/vital/.local/state/sly-mrepl-history")
  (setq inferior-lisp-program "sbcl"))

(defun lisp-word-syntax ()
  (modify-syntax-entry ?- "w")
  (modify-syntax-entry ?/ "w"))
(dolist (hook '(emacs-lisp-mode-hook lisp-mode-hook))
  (add-hook hook 'lisp-word-syntax))

(defun my/emacs-lisp-outline ()
  "Enable outline folding, starting folded to the top-level headings."
  (setq-local outline-regexp ";;;;* [^ \t\n]")
  (outline-minor-mode 1)
  (outline-hide-sublevels 1)
  ;; `outline-cycle-buffer' tracks visibility itself, and still reads
  ;; `show-all' after the fold above -- which makes the first S-TAB a no-op
  ;; that merely refolds.
  (setq outline--cycle-buffer-state 'top-level))
(add-hook 'emacs-lisp-mode-hook #'my/emacs-lisp-outline)

(defun c-word-syntax ()
  (modify-syntax-entry ?_ "w"))
(dolist (hook '(c-mode-hook c++-mode-hook))
  (add-hook hook 'c-word-syntax))

(setq treesit-language-source-alist
      '((typescript "https://github.com/tree-sitter/tree-sitter-typescript"
                    "master" "typescript/src")
        (tsx "https://github.com/tree-sitter/tree-sitter-typescript"
             "master" "tsx/src")
        (kotlin "https://github.com/fwcd/tree-sitter-kotlin")))

(dolist (lang treesit-language-source-alist)
  (unless (treesit-language-available-p (car lang))
    (treesit-install-language-grammar (car lang))))

(use-package java-ts-mode
  :ensure nil
  :if (treesit-language-available-p 'java)
  :init
  (add-to-list 'major-mode-remap-alist '(java-mode . java-ts-mode)))

(use-package typescript-ts-mode
  :ensure nil
  :mode (("\\.ts\\'" . typescript-ts-mode)
         ("\\.tsx\\'" . tsx-ts-mode))
  :config
  :hook (typescript-ts-base-mode . eglot-ensure))

(use-package kotlin-ts-mode
  :ensure t
  :mode (("\\.kt\\'" . kotlin-ts-mode)))

(use-package markdown-mode
  :ensure t
  :mode ("\\.md\\'" . markdown-mode)
  :commands (gfm-view-mode markdown-view-mode)
  :custom (markdown-command "/usr/bin/pandoc"))
