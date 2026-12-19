;;; magit-status.el --- The grand overview  -*- lexical-binding:t -*-

;; Copyright (C) 2008-2026 The Magit Project Contributors

;; Author: Jonas Bernoulli <emacs.magit@jonas.bernoulli.dev>
;; Maintainer: Jonas Bernoulli <emacs.magit@jonas.bernoulli.dev>

;; SPDX-License-Identifier: GPL-3.0-or-later

;; Magit is free software: you can redistribute it and/or modify it
;; under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or
;; (at your option) any later version.
;;
;; Magit is distributed in the hope that it will be useful, but WITHOUT
;; ANY WARRANTY; without even the implied warranty of MERCHANTABILITY
;; or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public
;; License for more details.
;;
;; You should have received a copy of the GNU General Public License
;; along with Magit.  If not, see <https://www.gnu.org/licenses/>.

;;; Commentary:

;; This library implements the status buffer.

;;; Code:

(require 'magit)

(declare-function magit-dired-jump "magit-dired" (&optional other-window))

;;; Options

(defgroup magit-status nil
  "Inspect and manipulate Git repositories."
  :link '(info-link "(magit)Status Buffer")
  :group 'magit-modes)

(defcustom magit-status-mode-hook nil
  "Hook run after entering Magit-Status mode."
  :group 'magit-status
  :type 'hook)

(defcustom magit-status-headers-hook
  (list #'magit-insert-error-header
        #'magit-insert-diff-filter-header
        #'magit-insert-head-branch-header
        #'magit-insert-upstream-branch-header
        #'magit-insert-push-branch-header
        #'magit-insert-tags-header)
  "Hook run to insert headers into the status buffer.

This hook is run by `magit-insert-status-headers', which in turn
has to be a member of `magit-status-sections-hook' to be used at
all."
  :package-version '(magit . "2.1.0")
  :group 'magit-status
  :type 'hook
  :options (list #'magit-insert-error-header
                 #'magit-insert-diff-filter-header
                 #'magit-insert-repo-header
                 #'magit-insert-remote-header
                 #'magit-insert-head-branch-header
                 #'magit-insert-upstream-branch-header
                 #'magit-insert-push-branch-header
                 #'magit-insert-tags-header))

(defcustom magit-status-sections-hook
  (list #'magit-insert-status-headers
        #'magit-insert-merge-log
        #'magit-insert-rebase-sequence
        #'magit-insert-am-sequence
        #'magit-insert-sequencer-sequence
        #'magit-insert-bisect-output
        #'magit-insert-bisect-rest
        #'magit-insert-bisect-log
        #'magit-insert-untracked-files
        #'magit-insert-unstaged-changes
        #'magit-insert-staged-changes
        #'magit-insert-stashes
        #'magit-insert-unpushed-to-pushremote
        #'magit-insert-unpushed-to-upstream-or-recent
        #'magit-insert-unpulled-from-pushremote
        #'magit-insert-unpulled-from-upstream)
  "Hook run to insert sections into a status buffer."
  :package-version '(magit . "2.12.0")
  :group 'magit-status
  :type 'hook)

(defcustom magit-status-initial-section '(1)
  "The section point is placed on when a status buffer is created.

When such a buffer is merely being refreshed or being shown again
after it was merely buried, then this option has no effect.

If this is nil, then point remains on the very first section as
usual.  Otherwise it has to be a list of integers and section
identity lists.  The members of that list are tried in order
until a matching section is found.

An integer means to jump to the nth section, 1 for example
jumps over the headings.  To get a section's \"identity list\"
use \\[universal-argument] \\[magit-describe-section-briefly].

If, for example, you want to jump to the commits that haven't
been pulled from the upstream, or else the second section, then
use: (((unpulled . \"..@{upstream}\") (status)) 1).

See option `magit-section-initial-visibility-alist' for how to
control the initial visibility of the jumped to section."
  :package-version '(magit . "2.90.0")
  :group 'magit-status
  :type '(choice (const :tag "As usual" nil)
                 (repeat (choice (number :tag "Nth top-level section")
                                 (sexp   :tag "Section identity")))))

(defcustom magit-status-goto-file-position nil
  "Whether to go to position corresponding to file position.

If this is non-nil and the current buffer is visiting a file,
then `magit-status' tries to go to the position in the status
buffer that corresponds to the position in the file-visiting
buffer.  This jumps into either the diff of unstaged changes
or the diff of staged changes.

If the previously current buffer does not visit a file, or if
the file has neither unstaged nor staged changes then this has
no effect.

The command `magit-status-here' tries to go to that position,
regardless of the value of this option."
  :package-version '(magit . "3.0.0")
  :group 'magit-status
  :type 'boolean)

(defcustom magit-status-show-hashes-in-headers nil
  "Whether headers in the status buffer show hashes.
The functions which respect this option are
`magit-insert-head-branch-header',
`magit-insert-upstream-branch-header', and
`magit-insert-push-branch-header'."
  :package-version '(magit . "2.4.0")
  :group 'magit-status
  :type 'boolean)

(defcustom magit-status-show-untracked-files t
  "Whether to list untracked files in the status buffer.

- If nil, do not list any untracked files.
- If t, list untracked files, but if a directory does not contain any
  tracked files, then only list that directory, not the contained
  untracked files.
- If all, then list each individual untracked files.  This is can be
  very slow and is discouraged.

The corresponding values for the Git variable are \"no\", \"normal\"
and \"all\".

To disable listing untracked files in a specific repository only, add
the following to \".dir-locals.el\":

  ((magit-status-mode
   (magit-status-show-untracked-files . \"no\")))

Alternatively (and mostly for historic reasons), it is possible to use
`git-config' to set the repository-local value:

  git config set --local status.showUntrackedFiles no

This does *not* override the (if any) local value of this Lisp variable,
but it does override its global value.

See the last section in the git-status(1) manpage, to speed up the part
of the work Git is responsible for.  Turning that list into sections is
also not free, so Magit only lists `magit-status-file-list-limit' files."
  :package-version '(magit . "4.3.0")
  :group 'magit-status
  :type '(choice (const :tag "Do not list untracked files" nil)
                 (const :tag "List mixture of files and directories" t)
                 (const :tag "List individual files (slow)" all))
  :safe (##memq % '(nil t all)))

(defcustom magit-status-file-list-limit 100
  "How many files to list in file list sections in the status buffer.
For performance reasons, it is recommended that you do not
increase this limit."
  :package-version '(magit . "4.3.0")
  :group 'magit-status
  :type 'natnum)

(defcustom magit-status-margin
  (list nil
        (nth 1 magit-log-margin)
        'magit-log-margin-width nil
        (nth 4 magit-log-margin))
  "Format of the margin in `magit-status-mode' buffers.

The value has the form (INIT STYLE WIDTH AUTHOR AUTHOR-WIDTH).

If INIT is non-nil, then the margin is shown initially.
STYLE controls how to format the author or committer date.
  It can be one of `age' (to show the age of the commit),
  `age-abbreviated' (to abbreviate the time unit to a character),
  or a string (suitable for `format-time-string') to show the
  actual date.  Option `magit-log-margin-show-committer-date'
  controls which date is being displayed.
WIDTH controls the width of the margin.  This exists for forward
  compatibility and currently the value should not be changed.
AUTHOR controls whether the name of the author is also shown by
  default.
AUTHOR-WIDTH has to be an integer.  When the name of the author
  is shown, then this specifies how much space is used to do so."
  :package-version '(magit . "2.9.0")
  :group 'magit-status
  :group 'magit-margin
  :type magit-log-margin--custom-type
  :initialize #'magit-custom-initialize-reset
  :set-after '(magit-log-margin)
  :set (apply-partially #'magit-margin-set-variable 'magit-status-mode))

(defcustom magit-status-use-buffer-arguments 'selected
  "Whether `magit-status' reuses arguments when the buffer already exists.

This option has no effect when merely refreshing the status
buffer using `magit-refresh'.

Valid values are:

`always': Always use the set of arguments that is currently
  active in the status buffer, provided that buffer exists
  of course.
`selected': Use the set of arguments from the status
  buffer, but only if it is displayed in a window of the
  current frame.  This is the default.
`current': Use the set of arguments from the status buffer,
  but only if it is the current buffer.
`never': Never use the set of arguments from the status
  buffer."
  :package-version '(magit . "3.0.0")
  :group 'magit-buffers
  :group 'magit-commands
  :type '(choice
          (const :tag "Always use args from buffer" always)
          (const :tag "Use args from buffer if displayed in frame" selected)
          (const :tag "Use args from buffer if it is current" current)
          (const :tag "Never use args from buffer" never)))

(defcustom magit-status-async-refresh nil
  "Whether to prefetch Git data asynchronously when refreshing status buffers.

When non-nil, opening or refreshing a local `magit-status-mode'
buffer runs its read-only Git prefetch queries asynchronously
without blocking Emacs's UI thread, then atomically redraws the
buffer once the results arrive.  Existing status buffers remain
visible and interactive while the refresh is in flight
\(stale-while-revalidate).  Synchronous callers, TRAMP buffers,
bare repositories, debug mode, and `magit-status-here' always use
the synchronous path."
  :package-version '(magit . "4.3.0")
  :group 'magit-status
  :type 'boolean)

(defcustom magit-status-progressive-refresh nil
  "Whether async `magit-status' refreshes paint tracked changes before slow scans.

Only takes effect when `magit-status-async-refresh' is also
non-nil and either untracked files are enabled or the repository
has populated submodules scanned for worktree dirtiness.  Phase 1
runs a fast lock-free `git status' with `-uno --no-renames'
\(and `--ignore-submodules=dirty' when submodules are present) so
Head, Staged, Unstaged, submodule commit changes, Stashes, and
Logs render quickly.  Phase 2 then fetches untracked files,
parallel submodule worktree status, and exact rename status in
the background, redrawing only if the result changed."
  :package-version '(magit . "4.3.0")
  :group 'magit-status
  :type 'boolean)

(defcustom magit-status-submodule-parallel-jobs nil
  "Maximum number of concurrent Git processes for submodule status scans.
When nil, automatically chooses a bounded concurrency based on
the number of available CPU cores (between 2 and 12)."
  :package-version '(magit . "4.7.2")
  :group 'magit-status
  :type '(choice (const :tag "Automatic" nil)
                 (integer :tag "Max concurrent jobs")))

;;; Commands

;;;###autoload
(defun magit-init (directory)
  "Initialize a Git repository, then show its status.

If the directory is below an existing repository, then the user
has to confirm that a new one should be created inside.  If the
directory is the root of the existing repository, then the user
has to confirm that it should be reinitialized.

Non-interactively DIRECTORY is (re-)initialized unconditionally."
  (interactive
    (let ((directory (file-name-as-directory
                      (expand-file-name
                       (read-directory-name "Create repository in: ")))))
      (when-let ((toplevel (magit-toplevel directory)))
        (setq toplevel (expand-file-name toplevel))
        (unless (y-or-n-p (if (file-equal-p toplevel directory)
                              (format "Reinitialize existing repository %s? "
                                      directory)
                            (format "%s is a repository.  Create another in %s? "
                                    toplevel directory)))
          (user-error "Abort")))
      (list directory)))
  ;; "git init" does not understand the meaning of "~"!
  (magit-call-git "init" (magit-convert-filename-for-git
                          (expand-file-name directory)))
  (magit-status-setup-buffer directory))

;;;###autoload
(defun magit-status (&optional directory cache)
  "Show the status of the current Git repository in a buffer.

If the current directory isn't located within a Git repository,
then prompt for an existing repository or an arbitrary directory,
depending on option `magit-repository-directories', and show the
status of the selected repository instead.

* If that option specifies any existing repositories, then offer
  those for completion and show the status buffer for the
  selected one.

* Otherwise read an arbitrary directory using regular file-name
  completion.  If the selected directory is the top-level of an
  existing working tree, then show the status buffer for that.

* Otherwise offer to initialize the selected directory as a new
  repository.  After creating the repository show its status
  buffer.

These fallback behaviors can also be forced using one or more
prefix arguments:

* With two prefix arguments (or more precisely a numeric prefix
  value of 16 or greater) read an arbitrary directory and act on
  it as described above.  The same could be accomplished using
  the command `magit-init'.

* With a single prefix argument read an existing repository, or
  if none can be found based on `magit-repository-directories',
  then fall back to the same behavior as with two prefix
  arguments."
  (interactive
    (let ((magit--refresh-cache (list (cons 0 0))))
      (magit-status--prime-repo-info-for-dir default-directory t)
      (list (and (or current-prefix-arg (not (magit-toplevel)))
                 (progn (magit--assert-usable-git)
                        (magit-read-repository
                         (>= (prefix-numeric-value current-prefix-arg) 16))))
            magit--refresh-cache)))
  (let ((magit--refresh-cache (or cache (list (cons 0 0)))))
    (if directory
        (let ((toplevel (magit-toplevel directory)))
          (setq directory (file-name-as-directory
                           (expand-file-name directory)))
          (if (and toplevel (file-equal-p directory toplevel))
              (magit-status-setup-buffer directory)
            (when (y-or-n-p
                   (if toplevel
                       (format "%s is a repository.  Create another in %s? "
                               toplevel directory)
                     (format "Create repository in %s? " directory)))
              ;; Creating a new repository invalidates cached values.
              (setq magit--refresh-cache nil)
              (magit-init directory))))
      (magit-status-setup-buffer default-directory))))

(put 'magit-status 'interactive-only 'magit-status-setup-buffer)

;;;###autoload
(defalias 'magit #'magit-status
  "Begin using Magit.

This alias for `magit-status' exists for better discoverability.

Instead of invoking this alias for `magit-status' using
\"M-x magit RET\", you should bind a key to `magit-status'
and read the info node `(magit)Getting Started', which
also contains other useful hints.")

;;;###autoload
(defun magit-status-here ()
  "Like `magit-status' but with non-nil `magit-status-goto-file-position'.
Before doing so, save all file-visiting buffers belonging to the current
repository without prompting."
  (interactive)
  (let ((magit-inhibit-refresh t))
    (magit-save-repository-buffers t))
  (let ((magit-status-goto-file-position t))
    (call-interactively #'magit-status)))

(put 'magit-status-here 'interactive-only 'magit-status-setup-buffer)

;;;###autoload
(defun magit-status-quick (&optional directory)
  "Show the status of the current Git repository, maybe without refreshing.

If the status buffer of the current Git repository exists but
isn't being displayed in the selected frame, then display it
without refreshing it.

If the status buffer is being displayed in the selected frame,
then also refresh it.

Prefix arguments have the same meaning as for `magit-status',
and additionally cause the buffer to be refresh.

To use this function instead of `magit-status', add this to your
init file: (global-set-key (kbd \"C-x g\") \\='magit-status-quick).

Non-interactively another repository can be specified using the
optional DIRECTORY argument, which must then name the top-level
directory of an existing repository."
  (interactive)
  (let ((default-directory default-directory)
        (buffer nil))
    (let ((magit--refresh-cache (or magit--refresh-cache (list (cons 0 0)))))
      (when-let*
          ((_ directory)
           (toplevel (magit-toplevel directory))
           (directory (file-name-as-directory (expand-file-name directory)))
           (_(file-equal-p directory toplevel)))
        (setq default-directory directory))
      (unless current-prefix-arg
        (when-let ((buf (magit-get-mode-buffer 'magit-status-mode)))
          (unless (get-buffer-window buf)
            (setq buffer buf)))))
    (if buffer
        (magit-display-buffer buffer)
      (call-interactively #'magit-status))))

(defun magit-parent-status ()
  "Show the status of the parent repository of the current Git repository.
If the current repository is a submodule, show the status buffer
of its super-repository.  Otherwise step outside the worktree of
the current repository, and if that takes us to another repository,
consider that the parent repository."
  (interactive)
  (cond-let*
    [[topdir (magit-toplevel)]]
    ((not topdir)
     (user-error "Not inside a Git repository"))
    [[gitdir (magit-gitdir)]
     [parent (magit-toplevel (file-name-parent-directory gitdir))]]
    ((and parent (not (file-equal-p parent topdir)))
     (magit-status-setup-buffer parent))
    [[default-directory (file-name-parent-directory topdir)]]
    ([parent (magit-toplevel)]
     (magit-status-setup-buffer parent))
    ((user-error "No parent repository"))))

;;; Mode

(defvar-keymap magit-status-mode-map
  :doc "Keymap for `magit-status-mode'."
  :parent magit-mode-map
  "j" #'magit-status-jump
  "<remap> <dired-jump>" #'magit-dired-jump)

(transient-define-prefix magit-status-jump ()
  "In a Magit-Status buffer, jump to a section."
  [["Jump to"
    ("z " magit-jump-to-stashes)
    ("t " magit-jump-to-tracked)
    ("n " magit-jump-to-untracked)
    ("i " magit-jump-to-ignored)
    ("u " magit-jump-to-unstaged)
    ("s " magit-jump-to-staged)]
   [""
    ("fu" magit-jump-to-unpulled-from-upstream)
    ("fp" magit-jump-to-unpulled-from-pushremote)
    ("pu" magit-jump-to-unpushed-to-upstream)
    ("pp" magit-jump-to-unpushed-to-pushremote)
    ("a " magit-jump-to-assume-unchanged)
    ("w " magit-jump-to-skip-worktree)]
   ["Jump using"
    ("j"  "Imenu" imenu)]])

(define-derived-mode magit-status-mode magit-mode "Magit"
  "Mode for looking at Git status.

This mode is documented in info node `(magit)Status Buffer'.

\\<magit-mode-map>\
Type \\[magit-refresh] to refresh the current buffer.
Type \\[magit-section-toggle] to expand or hide the section at point.
Type \\[magit-visit-thing] to visit the change or commit at point.

Type \\[magit-dispatch] to invoke major commands.

Staging and applying changes is documented in info node
`(magit)Staging and Unstaging' and info node `(magit)Applying'.

\\<magit-hunk-section-map>Type \
\\[magit-apply] to apply the change at point, \
\\[magit-stage] to stage,
\\[magit-unstage] to unstage, \
\\[magit-discard] to discard, or \
\\[magit-reverse] to reverse it.

\\<magit-status-mode-map>\
Type \\[magit-commit] to create a commit.

\\{magit-status-mode-map}"
  :interactive nil
  :group 'magit-status
  (magit-hack-dir-local-variables)
  (add-hook 'kill-buffer-hook #'magit-status--cancel-async nil t)
  (setq magit--imenu-group-types '(not branch commit)))

(put 'magit-status-mode 'magit-diff-default-arguments
     '("--no-ext-diff" "--ignore-submodules=none"))
(put 'magit-status-mode 'magit-log-default-arguments
     '("-n256" "--decorate"))

;;;###autoload
(defun magit-status-setup-buffer (&optional directory)
  (let ((default-directory (or directory default-directory))
        (magit--refresh-cache (or magit--refresh-cache (list (cons 0 0)))))
    (when (file-remote-p default-directory)
      (magit-git-version-assert))
    (magit-status--prime-repo-info-for-dir default-directory)
    (pcase-let
        ((`(,dargs ,dfiles) (magit-diff--get-value 'magit-status-mode 'status))
         (`(,largs ,lfiles) (magit-log--get-value  'magit-status-mode 'status)))
      (magit-setup-buffer #'magit-status-mode nil
        :initial-section #'magit-status-goto-initial-section
        :select-section (and$ (magit-status--get-file-position)
                              (lambda () (apply #'magit-status--goto-file-position $)))
        (magit-buffer-diff-args  dargs)
        (magit-buffer-diff-files dfiles)
        (magit-buffer-log-args   largs)
        (magit-buffer-log-files  lfiles)))))

(defvar-local magit--status-repo-info nil
  "Cached (DEFAULT-DIRECTORY TOPLEVEL GITDIR BARE-P TRUENAME-P) for this buffer.")
(put 'magit--status-repo-info 'permanent-local t)

(defun magit-status--fast-local-repo-info (dir)
  "Resolve (TOPLEVEL . GITDIR) for standard local non-bare repo DIR without git.
Return nil if DIR cannot be resolved unambiguously in pure Elisp."
  (when (and (stringp dir)
             (not (file-remote-p dir))
             (not (getenv "GIT_DIR"))
             (not (getenv "GIT_WORK_TREE"))
             (not (getenv "GIT_CEILING_DIRECTORIES"))
             (not (getenv "GIT_COMMON_DIR"))
             (file-directory-p dir)
             (not (file-symlink-p (directory-file-name dir)))
             (not (string-match-p "\\(?:/\\|\\`\\)\\.git\\(?:/\\|\\'\\)" dir)))
    (let* ((expanded (file-name-as-directory (expand-file-name dir)))
           (top (locate-dominating-file expanded ".git")))
      (when top
        (let* ((top-dir (file-name-as-directory (expand-file-name top)))
               (dotgit (expand-file-name ".git" top-dir)))
          (when (and (file-directory-p dotgit)
                     (not (file-symlink-p dotgit))
                     (file-regular-p (expand-file-name "HEAD" dotgit))
                     (file-regular-p (expand-file-name "config" dotgit)))
            (let* ((real-top (file-name-as-directory (file-truename top-dir)))
                   (real-exp (file-name-as-directory (file-truename expanded)))
                   (real-dom (locate-dominating-file real-exp ".git")))
              (when (and real-dom
                         (equal (file-name-as-directory (file-truename real-dom))
                                real-top)
                         (not (string-match-p
                               "\\(?:/\\|\\`\\)\\.git\\(?:/\\|\\'\\)"
                               real-exp))
                         (ignore-errors
                           (with-temp-buffer
                             (insert-file-contents
                              (expand-file-name "config" dotgit) nil 0 16384)
                             (let ((case-fold-search t))
                               (not (re-search-forward
                                     "^[ \t]*\\(?:bare[ \t]*=[ \t]*true\\|worktree[ \t]*=\\)"
                                     nil t))))))
                (let* ((res-top (if find-file-visit-truename real-top top-dir))
                       (res-gdir (file-name-as-directory
                                  (expand-file-name ".git" res-top))))
                  (cons res-top res-gdir))))))))))

(defun magit-status--prime-repo-info-for-dir (dir &optional fast-only)
  "Resolve toplevel, gitdir, and bare-repo-p for DIR into refresh cache.
Prefer pure-Elisp local repository resolution; unless FAST-ONLY is
non-nil, fall back to a single `git rev-parse' invocation."
  (when (and magit--refresh-cache
             (not (getenv "GIT_DIR"))
             (not (getenv "GIT_WORK_TREE")))
    (if-let ((fast (magit-status--fast-local-repo-info dir)))
        (let ((top (car fast))
              (gdir (cdr fast)))
          (dolist (d (if (equal dir top) (list dir) (list dir top)))
            (magit--refresh-cache-put (cons d 'magit-toplevel) top)
            (magit--refresh-cache-put (list d 'magit-gitdir nil) gdir)
            (magit--refresh-cache-put
             (list d 'magit-git-output '("rev-parse" "--is-bare-repository"))
             "false\n"))
          t)
      (unless fast-only
        (let ((default-directory dir)
              (magit-git-debug nil))
          (magit--with-temp-process-buffer
            (when (zerop (magit-process-git
                          (list t nil)
                          '("rev-parse" "--show-toplevel" "--show-cdup"
                            "--git-dir" "--is-bare-repository")))
              (goto-char (point-min))
              (let* ((raw-top (magit--eol-substring))
                     (cdup    (progn (forward-line 1) (magit--eol-substring)))
                     (raw-gd  (progn (forward-line 1) (magit--eol-substring)))
                     (bare-s  (progn (forward-line 1) (magit--eol-substring))))
                (when (and (> (length raw-top) 0)
                           (> (length raw-gd) 0)
                           (member bare-s '("true" "false")))
                  (let* ((top-expanded (magit-expand-git-file-name raw-top))
                         (top (or (and (not find-file-visit-truename)
                                       (let* ((updir (file-name-as-directory cdup))
                                              (updir (if (file-name-absolute-p updir)
                                                         (concat (file-remote-p dir) updir)
                                                       (expand-file-name updir dir))))
                                         (and (file-equal-p updir top-expanded)
                                              updir)))
                                  (file-name-as-directory
                                   (concat (file-remote-p dir) top-expanded))))
                         (gdir (file-name-as-directory
                                (let ((gd (magit-expand-git-file-name raw-gd)))
                                  (if (file-remote-p gd)
                                      gd
                                    (concat (file-remote-p dir) gd)))))
                         (bare-out (concat bare-s "\n")))
                    (dolist (d (if (equal dir top) (list dir) (list dir top)))
                      (magit--refresh-cache-put (cons d 'magit-toplevel) top)
                      (magit--refresh-cache-put (list d 'magit-gitdir nil) gdir)
                      (magit--refresh-cache-put
                       (list d 'magit-git-output '("rev-parse" "--is-bare-repository"))
                       bare-out))))))))))))

(defun magit-status--seed-repo-info ()
  "Populate refresh cache with verified repository metadata."
  (when (and magit--refresh-cache
             (not (getenv "GIT_DIR"))
             (not (getenv "GIT_WORK_TREE")))
    (let ((info magit--status-repo-info)
          (truename-p (and find-file-visit-truename t)))
      (unless (and info
                   (equal (nth 0 info) default-directory)
                   (eq (nth 4 info) truename-p)
                   (file-directory-p (nth 2 info)))
        (let* ((top (magit-toplevel))
               (gdir (magit-gitdir))
               (bare (magit-bare-repo-p)))
          (setq info (and top gdir
                          (list default-directory top gdir bare truename-p))
                magit--status-repo-info info)))
      (when info
        (pcase-let ((`(,_dir ,top ,gdir ,bare ,_tn) info))
          (magit--refresh-cache-put (cons default-directory 'magit-toplevel) top)
          (magit--refresh-cache-put (list default-directory 'magit-gitdir nil) gdir)
          (magit--refresh-cache-put
           (list default-directory 'magit-git-output
                 '("rev-parse" "--is-bare-repository"))
           (if bare "true\n" "false\n")))))))

(defun magit-status--untracked-mode ()
  (let ((val (or (and (local-variable-p 'magit-status-show-untracked-files)
                      magit-status-show-untracked-files)
                 (pcase (magit-get "--local" "status.showUntrackedFiles")
                   ((or "no" "off" "false" "0") 'no)
                   ((or "yes" "on" "true" "1") t)
                   ("all" 'all))
                 magit-status-show-untracked-files)))
    (cond ((or (null val) (eq val 'no)) 'no)
          ((eq val 'all) 'all)
          (t 'normal))))

(defun magit-status--nth-space-end (str n)
  (let ((pos 0) (i 0))
    (while (and pos (< i n))
      (setq pos (string-search " " str pos))
      (when pos
        (setq pos (1+ pos)
              i (1+ i))))
    pos))

(defun magit-status--parse-porcelain-v2
    (output untracked-mode ign-sub &optional incomplete)
  (let ((records (split-string output "\0"))
        oid head upstream ahead behind stash-count
        untracked staged unstaged)
    (while records
      (let ((rec (pop records)))
        (when (> (length rec) 1)
          (pcase (aref rec 0)
            (?#
             (cond
               ((string-prefix-p "# branch.oid " rec)
                (let ((v (substring rec 13)))
                  (setq oid (unless (equal v "(initial)") v))))
               ((string-prefix-p "# branch.head " rec)
                (let ((v (substring rec 14)))
                  (setq head (unless (equal v "(detached)") v))))
               ((string-prefix-p "# branch.upstream " rec)
                (setq upstream (substring rec 18)))
               ((string-prefix-p "# branch.ab " rec)
                (when (string-match "\\+\\([0-9]+\\) -\\([0-9]+\\)" rec 12)
                  (setq ahead  (string-to-number (match-str 1 rec))
                        behind (string-to-number (match-str 2 rec)))))
               ((string-prefix-p "# stash " rec)
                (setq stash-count (string-to-number (substring rec 8))))))
            (??
             (push (substring rec 2) untracked))
            (?1
             (when-let ((ppos (magit-status--nth-space-end rec 8)))
               (let ((x (aref rec 2))
                     (y (aref rec 3))
                     (sub (and (eq (aref rec 5) ?S)
                               (substring rec 5 9)))
                     (path (substring rec ppos)))
                 (unless (eq x ?.)
                   (push (list (char-to-string x) sub path nil) staged))
                 (unless (eq y ?.)
                   (push (list (char-to-string y) sub path nil) unstaged)))))
            (?2
             (let* ((spos (magit-status--nth-space-end rec 8))
                    (ppos (and spos (string-search " " rec spos)))
                    (orig (pop records)))
               (when (and spos ppos)
                 (let ((x (aref rec 2))
                       (y (aref rec 3))
                       (sub (and (eq (aref rec 5) ?S)
                                 (substring rec 5 9)))
                       (xscore (substring rec spos ppos))
                       (path (substring rec (1+ ppos))))
                   (unless (eq x ?.)
                     (push (list xscore sub orig path) staged))
                   (unless (eq y ?.)
                     (push (list (char-to-string y) sub path nil) unstaged))))))
            (?u
             (when-let ((ppos (magit-status--nth-space-end rec 10)))
               (let ((xy (substring rec 2 4))
                     (sub (and (eq (aref rec 5) ?S)
                               (substring rec 5 9)))
                     (path (substring rec ppos)))
                 (push (list xy sub path nil) staged)
                 (push (list xy sub path nil) unstaged))))))))
    (list :oid oid
          :head head
          :upstream upstream
          :ahead ahead
          :behind behind
          :stash-count (or stash-count 0)
          :untracked-mode untracked-mode
          :ignore-submodules ign-sub
          :complete (not incomplete)
          :untracked (nreverse untracked)
          :staged (nreverse staged)
          :unstaged (nreverse unstaged))))

(defvar-local magit--status-last-v2 nil
  "Last parsed porcelain-v2 snapshot for this `magit-status-mode' buffer.")
(put 'magit--status-last-v2 'permanent-local t)

(defun magit-status--seed-porcelain-v2 (v2)
  (when (and v2 magit--refresh-cache)
    (when (and (derived-mode-p 'magit-status-mode)
               (plist-get v2 :complete))
      (setq magit--status-last-v2 v2))
    (magit--refresh-cache-put
     (list default-directory 'magit-porcelain-v2) v2)
    (let ((oid (plist-get v2 :oid))
          (head (plist-get v2 :head))
          (upstream (plist-get v2 :upstream))
          (stash-count (plist-get v2 :stash-count)))
      (magit--refresh-cache-put
       (list default-directory 'magit-git-string '("rev-parse" "--verify" "HEAD"))
       oid)
      (magit--refresh-cache-put
       (list default-directory 'magit-git-string '("symbolic-ref" "--short" "HEAD"))
       head)
      (when head
        (magit--refresh-cache-put
         (list default-directory 'magit-git-string
               (list "rev-parse" "--verify" "--abbrev-ref"
                     (concat head "@{upstream}")))
         upstream))
      (when (eql stash-count 0)
        (magit--refresh-cache-put
         (list default-directory 'magit-git-string
               '("rev-parse" "--verify" "refs/stash"))
         nil)))))

(defun magit-status--porcelain-v2-args
    (untracked-mode ign-sub branch-p &optional no-renames files)
  (nconc (delq nil
               (list "status" "--porcelain=v2" "-z"
                     (and branch-p "--branch")
                     (and branch-p "--show-stash")
                     (and no-renames "--no-renames")
                     (pcase untracked-mode
                       ('no     "-uno")
                       ('all    "-uall")
                       (_       "-unormal"))
                     ign-sub))
         (and files (cons "--" files))))

(defvar-local magit--status-last-untracked-mode nil)
(put 'magit--status-last-untracked-mode 'permanent-local t)
(defvar-local magit--status-last-log-hint nil)
(put 'magit--status-last-log-hint 'permanent-local t)
(defvar-local magit--status-persistent-cache nil
  "Cross-refresh stat-validated cache for `magit-status-mode' buffers.")
(put 'magit--status-persistent-cache 'permanent-local t)

(defun magit-status--file-stat (path)
  "Return (MTIME SIZE INODE) for PATH, or nil if PATH does not exist."
  (when-let ((attr (file-attributes path 'integer)))
    (list (file-attribute-modification-time attr)
          (file-attribute-size attr)
          (file-attribute-inode-number attr))))

(defun magit-status--dir-tree-stamp (dir &optional max-entries max-dirs)
  "Return a deterministic stat stamp for DIR and its entries, or nil if too large.
MAX-ENTRIES (default 128) and MAX-DIRS (default 64) bound syscall cost."
  (let ((limit-e (or max-entries 128))
        (limit-d (or max-dirs 64))
        (seen-e 0)
        (seen-d 0)
        (stack (list dir))
        (acc nil)
        (ok t))
    (while (and stack ok)
      (let* ((d (pop stack))
             (dstat (magit-status--file-stat d)))
        (setq seen-d (1+ seen-d))
        (cond
          ((> seen-d limit-d) (setq ok nil))
          ((null dstat)
           (push (list d nil) acc))
          (t
           (let ((entries (ignore-errors
                            (directory-files-and-attributes d nil "\\`[^.]" t 'integer)))
                 (sub-acc nil))
             (if (null entries)
                 (push (list d dstat nil) acc)
               (dolist (ent entries)
                 (when ok
                   (setq seen-e (1+ seen-e))
                   (if (> seen-e limit-e)
                       (setq ok nil)
                     (let* ((name (car ent))
                            (attrs (cdr ent))
                            (type (file-attribute-type attrs)))
                       (if (eq type t)
                           (push (expand-file-name name d) stack)
                         (push (list name
                                     (file-attribute-modification-time attrs)
                                     (file-attribute-size attrs)
                                     (file-attribute-inode-number attrs))
                               sub-acc))))))
               (when ok
                 (push (list d dstat (sort sub-acc (lambda (a b)
                                                     (string< (car a) (car b)))))
                       acc))))))))
    (and ok (nreverse acc))))

(defun magit-status--config-stamp (gdir cfg-args)
  "Return a stat stamp covering local/global/system git config files, or nil."
  (when (and gdir
             (not (file-remote-p gdir))
             (not (getenv "GIT_CONFIG"))
             (not (getenv "GIT_CONFIG_GLOBAL"))
             (not (getenv "GIT_CONFIG_SYSTEM"))
             (not (getenv "GIT_CONFIG_PARAMETERS"))
             (not (getenv "GIT_CONFIG_COUNT"))
             (not (getenv "GIT_CONFIG_NOSYSTEM")))
    (let* ((xdg (getenv "XDG_CONFIG_HOME"))
           (xdg-cfg (expand-file-name
                     "git/config"
                     (if (and xdg (> (length xdg) 0)) xdg "~/.config"))))
      (list cfg-args
            (magit-status--file-stat (expand-file-name "config" gdir))
            (magit-status--file-stat (expand-file-name "~/.gitconfig"))
            (magit-status--file-stat xdg-cfg)
            (magit-status--file-stat "/etc/gitconfig")))))

(defun magit-status--config-cacheable-p (out)
  "Return non-nil if `git config --list' output OUT has no dynamic includes."
  (let ((case-fold-search t))
    (not (string-match-p
          "\\(?:^\\|\0\\|\n\\)\\(?:include\\.\\|includeif\\.\\|extensions\\.worktreeconfig\\)"
          out))))

(defun magit-status--read-ref-oid (gdir ref)
  "Resolve full ref name REF in GDIR to a hex OID in pure Elisp, or nil."
  (let ((loose (expand-file-name ref gdir)))
    (if (file-regular-p loose)
        (let ((oid (with-temp-buffer
                     (insert-file-contents loose nil 0 128)
                     (string-trim (buffer-string)))))
          (and (string-match-p "\\`[0-9a-f]\\{40,64\\}\\'" oid) oid))
      (let* ((packed (expand-file-name "packed-refs" gdir))
             (attr (file-attributes packed 'integer)))
        (when (and attr (< (file-attribute-size attr) 65536))
          (with-temp-buffer
            (insert-file-contents packed)
            (when (re-search-forward
                   (concat "^\\([0-9a-f]\\{40,64\\}\\) "
                           (regexp-quote ref) "$")
                   nil t)
              (match-string 1))))))))

(defun magit-status--read-head-oid (gdir)
  "Resolve HEAD object ID from GDIR in pure Elisp, or nil if unavailable."
  (when (and gdir (not (file-remote-p gdir)))
    (ignore-errors
      (let ((head-str
             (with-temp-buffer
               (insert-file-contents (expand-file-name "HEAD" gdir) nil 0 256)
               (string-trim (buffer-string)))))
        (cond
          ((string-match-p "\\`[0-9a-f]\\{40,64\\}\\'" head-str)
           head-str)
          ((string-prefix-p "ref: " head-str)
           (magit-status--read-ref-oid gdir (substring head-str 5))))))))

(defun magit-status--read-cold-log-hint (gdir head-oid)
  "Infer initial log hint (HAS-OID UPSTREAM AHEAD-STATE BEHIND-POS) in Elisp.
Used on cold first open when no prior refresh hint is available so
read-only `git log' queries can run speculatively in Wave 1."
  (when (and gdir head-oid (not (file-remote-p gdir)))
    (ignore-errors
      (let* ((head-str
              (with-temp-buffer
                (insert-file-contents (expand-file-name "HEAD" gdir) nil 0 256)
                (string-trim (buffer-string))))
             (branch (and (string-prefix-p "ref: refs/heads/" head-str)
                          (substring head-str 16)))
             (upstream nil)
             (up-oid nil))
        (when branch
          (with-temp-buffer
            (insert-file-contents (expand-file-name "config" gdir) nil 0 32768)
            (let ((sec-re (concat "^[ \t]*\\[branch \""
                                  (regexp-quote branch)
                                  "\"\\][ \t]*$")))
              (when (re-search-forward sec-re nil t)
                (let* ((sec-start (point))
                       (sec-end (or (and (re-search-forward "^[ \t]*\\[" nil t)
                                         (match-beginning 0))
                                    (point-max)))
                       remote merge)
                  (goto-char sec-start)
                  (when (re-search-forward
                         "^[ \t]*remote[ \t]*=[ \t]*\\(.+\\)$" sec-end t)
                    (setq remote (string-trim (match-string 1))))
                  (goto-char sec-start)
                  (when (re-search-forward
                         "^[ \t]*merge[ \t]*=[ \t]*\\(.+\\)$" sec-end t)
                    (setq merge (string-trim (match-string 1))))
                  (when (and remote merge
                             (not (equal remote "."))
                             (string-prefix-p "refs/heads/" merge))
                    (let* ((short-merge (substring merge 11))
                           (full-up (concat "refs/remotes/" remote "/" short-merge)))
                      (when (setq up-oid (magit-status--read-ref-oid gdir full-up))
                        (setq upstream (concat remote "/" short-merge))))))))))
        (cond
          ((not upstream)
           (list t nil 'zero nil))
          ((equal head-oid up-oid)
           (list t upstream 'zero nil))
          (t
           (list t upstream 'pos nil)))))))

(defun magit-status--prefetch-log-specs (has-oid upstream ahead-state behind-pos)
  "Build parallel prefetch specs for status header and log sections.
AHEAD-STATE is `pos' when ahead > 0, `zero' when ahead = 0, or nil."
  (when has-oid
    (let ((no-lit (remove "--literal-pathspecs" magit-git-global-arguments))
          (specs nil))
      ;; Combined header commit subjects (HEAD + upstream in 1 call)
      (when (memq 'magit-insert-head-branch-header magit-status-headers-hook)
        (let ((revs (if (and upstream
                             (memq 'magit-insert-upstream-branch-header
                                   magit-status-headers-hook))
                        (list "HEAD^{commit}" (concat upstream "^{commit}"))
                      (list "HEAD^{commit}"))))
          (push (list (cons 'hdr-log revs)
                      `("log" "--no-walk=unsorted" "--format=%H%x00%h%x00%s"
                        ,@revs "--"))
                specs)))
      ;; Unpushed / Recent log
      (when (or (memq 'magit-insert-unpushed-to-upstream-or-recent
                      magit-status-sections-hook)
                (memq 'magit-insert-unpushed-to-upstream
                      magit-status-sections-hook))
        (cond
          ((and upstream (eq ahead-state 'pos))
           (let ((largs (magit-log--insert-args "@{upstream}.."
                                                magit-buffer-log-args)))
             (push (list (cons 'git-insert largs) largs no-lit) specs)))
          ((and (memq 'magit-insert-unpushed-to-upstream-or-recent
                      magit-status-sections-hook)
                (or (not upstream) (eq ahead-state 'zero))
                (not (member "--graph" magit-buffer-log-args)))
           (let ((largs (magit-log--insert-args
                         nil
                         (cons (format "-n%d" magit-log-section-commit-count)
                               (seq-remove (##string-prefix-p "-n" %)
                                           magit-buffer-log-args)))))
             (push (list (cons 'git-insert largs) largs no-lit) specs)))))
      ;; Unpulled log
      (when (and upstream behind-pos
                 (memq 'magit-insert-unpulled-from-upstream
                       magit-status-sections-hook))
        (let ((largs (magit-log--insert-args "..@{upstream}"
                                             magit-buffer-log-args)))
          (push (list (cons 'git-insert largs) largs no-lit) specs)))
      specs)))

(defun magit-status--seed-hdr-log (out oid upstream want-up)
  "Validate and seed cached header commit subjects from OUT.
Return non-nil if OUT matches OID (and UPSTREAM when WANT-UP is non-nil)."
  (let ((lines (split-string out "\n" t))
        head-pair up-pair)
    (dolist (line lines)
      (pcase (split-string line "\0")
        (`(,h ,s ,msg)
         (if (equal h oid)
             (setq head-pair (cons s msg))
           (setq up-pair (cons s msg))))))
    (when (and head-pair (not up-pair) upstream (= (length lines) 1))
      ;; HEAD and upstream point to the same commit.
      (setq up-pair head-pair))
    (when (and head-pair (or (not want-up) up-pair))
      (magit--refresh-cache-put
       (list default-directory 'magit-git-string
             '("log" "--no-walk" "--format=%h %s" "HEAD^{commit}" "--"))
       (concat (car head-pair) " " (cdr head-pair)))
      (when up-pair
        (let ((up-ref (concat upstream "^{commit}")))
          (magit--refresh-cache-put
           (list default-directory 'magit-git-string
                 (list "log" "--no-walk" "--format=%s" up-ref "--"))
           (cdr up-pair))
          (magit--refresh-cache-put
           (list default-directory 'magit-git-string
                 (list "log" "--no-walk" "--format=%h%x00%s" up-ref "--"))
           (concat (car up-pair) "\0" (cdr up-pair)))))
      t)))

(defun magit-status--submodule-parallel-jobs ()
  "Return max concurrent Git processes for submodule scans."
  (if (and (integerp magit-status-submodule-parallel-jobs)
           (> magit-status-submodule-parallel-jobs 0))
      magit-status-submodule-parallel-jobs
    (max 2 (min 12 (if (fboundp 'num-processors) (num-processors) 4)))))

(defun magit-status--submodule-scan-mode (ign-sub)
  "Return submodule worktree scan mode for IGN-SUB: `none', `untracked', or nil."
  (pcase ign-sub
    ("--ignore-submodules=none" 'none)
    ("--ignore-submodules=untracked" 'untracked)))

(defun magit-status--parse-ls-files-submodules (output)
  "Extract tracked submodule (mode 160000) paths from `ls-files -z --stage' OUTPUT."
  (let (res)
    (dolist (item (split-string output "\0" t))
      (when (string-match "^160000 [0-9a-z]\\{40,\\} 0\t\\(.+\\)$" item)
        (push (match-str 1 item) res)))
    (nreverse res)))

(defun magit-status--populated-submodules (top modules)
  "Return subset of MODULES under TOP that have a populated `.git' entry."
  (when (and top modules)
    (let ((file-name-handler-alist nil)
          res)
      (dolist (m modules)
        (when (file-exists-p
               (expand-file-name ".git" (expand-file-name m top)))
          (push m res)))
      (nreverse res))))

(defun magit-status--submodule-scan-specs (top modules scan-mode)
  "Build parallel Git specs to check worktree dirtiness of MODULES under TOP."
  (when (and top modules scan-mode)
    (let* ((no-lock-gargs (cons "--no-optional-locks"
                                magit-git-global-arguments))
           (args (if (eq scan-mode 'untracked)
                     '("status" "--porcelain=v2" "-z" "--no-renames"
                       "-uno" "--ignore-submodules=untracked")
                   '("status" "--porcelain=v2" "-z" "--no-renames"
                     "--ignore-submodules=none")))
           specs)
      (dolist (m modules)
        (let ((dir (file-name-as-directory (expand-file-name m top))))
          (push (list (cons 'sub-scan m) args no-lock-gargs dir) specs)))
      (nreverse specs))))

(defun magit-status--parse-sub-dirty (output)
  "Return (MOD-P . UNTRACKED-P) from a submodule's porcelain-v2 -z OUTPUT."
  (when (and output (> (length output) 0))
    (let ((records (split-string output "\0"))
          has-mod has-unt)
      (while (and records (not (and has-mod has-unt)))
        (let ((rec (pop records)))
          (when (> (length rec) 1)
            (pcase (aref rec 0)
              ((or ?1 ?u) (setq has-mod t))
              (?2 (setq has-mod t) (pop records))
              (?? (setq has-unt t))))))
      (when (or has-mod has-unt)
        (cons has-mod has-unt)))))

(defun magit-status--extract-sub-dirty (v2)
  "Extract ((MOD . (MOD-P . UNTRACKED-P)) ...) from V2's unstaged submodules."
  (let (res)
    (dolist (e (plist-get v2 :unstaged))
      (pcase-let ((`(,_st ,sub ,p1 ,_p2) e))
        (when (and (stringp sub) (= (length sub) 4) (eq (aref sub 0) ?S))
          (let ((hm (eq (aref sub 2) ?M))
                (hu (eq (aref sub 3) ?U)))
            (when (or hm hu)
              (push (cons p1 (cons hm hu)) res))))))
    res))

(defun magit-status--merge-submodule-dirty (base-v2 dirty-alist ign-sub &optional complete)
  "Return a copy of BASE-V2 with submodule worktree DIRTY-ALIST merged in.
DIRTY-ALIST maps submodule paths to (MOD-P . UNTRACKED-P)."
  (let ((dirty-ht (make-hash-table :test #'equal))
        (seen-unstaged (make-hash-table :test #'equal))
        (new-staged nil)
        (new-unstaged nil))
    (dolist (pair dirty-alist)
      (when (cdr pair)
        (puthash (car pair) (cdr pair) dirty-ht)))
    (dolist (e (plist-get base-v2 :staged))
      (pcase-let* ((`(,st ,sub ,p1 ,p2) e)
                   (d (and sub (gethash p1 dirty-ht))))
        (if (and d (stringp sub) (= (length sub) 4))
            (push (list st
                        (format "S%c%c%c"
                                (aref sub 1)
                                (if (car d) ?M (aref sub 2))
                                (if (cdr d) ?U (aref sub 3)))
                        p1 p2)
                  new-staged)
          (push e new-staged))))
    (dolist (e (plist-get base-v2 :unstaged))
      (pcase-let* ((`(,st ,sub ,p1 ,p2) e)
                   (d (and sub (gethash p1 dirty-ht))))
        (when sub
          (puthash p1 t seen-unstaged))
        (if (and d (not (equal st "D")) (stringp sub) (= (length sub) 4))
            (push (list st
                        (format "S%c%c%c"
                                (aref sub 1)
                                (if (car d) ?M (aref sub 2))
                                (if (cdr d) ?U (aref sub 3)))
                        p1 p2)
                  new-unstaged)
          (push e new-unstaged))))
    (maphash (lambda (mod d)
               (unless (gethash mod seen-unstaged)
                 (push (list "M"
                             (format "S.%c%c"
                                     (if (car d) ?M ?.)
                                     (if (cdr d) ?U ?.))
                             mod nil)
                       new-unstaged)))
             dirty-ht)
    (setq new-staged (nreverse new-staged)
          new-unstaged (sort (nreverse new-unstaged)
                             (lambda (a b)
                               (string< (magit-status--v2-entry-path a)
                                        (magit-status--v2-entry-path b)))))
    (let ((res (copy-sequence base-v2)))
      (plist-put res :ignore-submodules ign-sub)
      (plist-put res :complete (and complete t))
      (plist-put res :staged new-staged)
      (plist-put res :unstaged new-unstaged)
      res)))

(defun magit-status--prefetch-file-diff-specs (v2)
  "Build parallel prefetch specs for visible lazy files, eager entries, or diffs."
  (let* ((no-lit (remove "--literal-pathspecs" magit-git-global-arguments))
         (gargs (if (any (##string-prefix-p "--color-moved" %)
                         magit-buffer-diff-args)
                    (append magit-diff--reset-non-color-moved no-lit)
                  no-lit))
         (ita-arg (unless (seq-some (##string-prefix-p "-C" %)
                                    magit-buffer-diff-args)
                    "--ita-visible-in-index"))
         (specs nil))
    (cond
      ((magit-diff--use-lazy-file-diffs-p)
       (when v2
         (let* ((has-sub (or (seq-some #'cadr (plist-get v2 :unstaged))
                             (seq-some #'cadr (plist-get v2 :staged))))
                (sub-fmt (and has-sub (magit-diff--submodule-format)))
                (want-vis (and magit-section-preserve-visibility
                               magit-section-visibility-cache)))
           (pcase-dolist (`(,cached ,slot ,stype)
                          '((nil :unstaged unstaged)
                            (t   :staged   staged)))
             (pcase-dolist (`(,status ,sub ,p1 ,p2) (plist-get v2 slot))
               (let* ((code (and (> (length status) 0) (aref status 0)))
                      (file (or p2 p1))
                      (orig (and p2 (not (equal p1 p2)) p1)))
                 (cond
                   ((magit-diff--pure-dirty-submodule-p
                     cached status sub sub-fmt)
                    nil)
                   ((or (and sub (not (eq sub-fmt 'short)))
                        (memq code '(?U ?T nil))
                        (string-search "U" status))
                    (let ((args (magit-diff--build-diff-args
                                 "diff"
                                 (flatten-tree
                                  (list (and cached "--cached")
                                        magit-buffer-diff-args "--no-prefix"
                                        "--" p1)))))
                      (push (list (cons 'git-insert args) args gargs) specs)))
                   ((and want-vis
                         (eq (cdr (assoc `((file . ,file) (,stype) (status))
                                         magit-section-visibility-cache))
                             'show))
                    (let ((args (flatten-tree
                                 (list "diff" (and cached "--cached") ita-arg
                                       magit-buffer-diff-args "--no-prefix" "--"
                                       (if orig (list orig file) (list file))))))
                      (push (list (cons 'git-insert args) args no-lit) specs))))))))))
      (t
       (when (and (memq 'magit-insert-unstaged-changes magit-status-sections-hook)
                  (or (not v2) magit-buffer-diff-files (plist-get v2 :unstaged)))
         (let ((args (magit-diff--build-diff-args
                      "diff"
                      (flatten-tree (list magit-buffer-diff-args "--no-prefix"
                                          "--" magit-buffer-diff-files)))))
           (push (list (cons 'git-insert args) args gargs) specs)))
       (when (and (memq 'magit-insert-staged-changes magit-status-sections-hook)
                  (or (not v2) magit-buffer-diff-files (plist-get v2 :staged)))
         (let ((args (magit-diff--build-diff-args
                      "diff"
                      (flatten-tree (list "--cached" magit-buffer-diff-args
                                          "--no-prefix" "--"
                                          magit-buffer-diff-files)))))
           (push (list (cons 'git-insert args) args gargs) specs)))))
    specs))

(defun magit-status--prefetch-plan-wave1 (&optional progressive)
  "Build Wave 1 prefetch plan using stat-validated cross-refresh caches.
When PROGRESSIVE is non-nil and untracked files are enabled, plan
a fast Phase 1 status query (`--no-optional-locks -uno --no-renames')
and defer untracked scanning to a background Phase 2 pass.
Return nil if parallel prefetch cannot be used for the current buffer."
  (let* ((info magit--status-repo-info)
         (top  (nth 1 info))
         (gdir (nth 2 info))
         (bare (nth 3 info)))
    (when (and info gdir (not bare)
               (not (file-remote-p default-directory))
               (not magit-git-debug)
               (not magit-process-record-invocations))
      ;; Reset persistent cache if gitdir changed.
      (unless (equal (plist-get magit--status-persistent-cache :gitdir) gdir)
        (setq magit--status-persistent-cache (list :gitdir gdir)))
      (let* ((pcache magit--status-persistent-cache)
             (reftable-p (file-directory-p (expand-file-name "reftable" gdir)))
             (ign-sub (seq-find (##string-prefix-p "--ignore-submodules=" %)
                                magit-buffer-diff-args))
             (cfg-args (if (magit-git-version>= "2.26")
                           '("config" "--list" "--show-scope" "-z")
                         '("config" "--list" "-z")))
             (cfg-stamp (and (not (plist-get pcache :config-unusable))
                             (magit-status--config-stamp gdir cfg-args)))
             (cfg-hit (and cfg-stamp
                           (equal cfg-stamp (plist-get pcache :config-stamp))
                           (plist-get pcache :config-val)))
             (u-guess (or (and (local-variable-p 'magit-status-show-untracked-files)
                               (cond ((or (null magit-status-show-untracked-files)
                                          (eq magit-status-show-untracked-files 'no))
                                      'no)
                                     ((eq magit-status-show-untracked-files 'all) 'all)
                                     (t 'normal)))
                          magit--status-last-untracked-mode
                          (cond ((or (null magit-status-show-untracked-files)
                                     (eq magit-status-show-untracked-files 'no))
                                 'no)
                                ((eq magit-status-show-untracked-files 'all) 'all)
                                (t 'normal))))
             ;; Submodule discovery & parallel scan planning
             (sub-scan-mode (and (magit-git-version>= "2.15.0")
                                 (magit-status--submodule-scan-mode ign-sub)))
             (gitmodules-file (and top (expand-file-name ".gitmodules" top)))
             (gitmodules-stat (and sub-scan-mode gitmodules-file
                                   (magit-status--file-stat gitmodules-file)))
             (sub-stamp (and gitmodules-stat
                             (list (magit-status--file-stat
                                    (expand-file-name "index" gdir))
                                   gitmodules-stat)))
             (sub-hit-pair (and sub-stamp
                                (equal sub-stamp
                                       (plist-get pcache :submodules-stamp))
                                (plist-member pcache :submodules-list)))
             (sub-list-hit (and sub-hit-pair (cadr sub-hit-pair)))
             (sub-populated-hit
              (and sub-hit-pair
                   (magit-status--populated-submodules top sub-list-hit)))
             (sub-parallel-p
              (and gitmodules-stat
                   (if sub-hit-pair
                       (if progressive
                           (consp sub-populated-hit)
                         (consp (cdr sub-populated-hit)))
                     t)))
             (prog-untracked (and progressive
                                  (not (eq u-guess 'no))
                                  (memq 'magit-insert-untracked-files
                                        magit-status-sections-hook)
                                  (magit-git-version>= "2.15.0")))
             (prog-submodules (and progressive sub-parallel-p))
             (prog-active (or prog-untracked prog-submodules))
             (prev-untracked
              (and prog-untracked
                   magit--status-last-v2
                   (eq (plist-get magit--status-last-v2 :untracked-mode) u-guess)
                   (plist-get magit--status-last-v2 :untracked)))
             (prev-sub-dirty
              (and prog-submodules
                   magit--status-last-v2
                   (equal (plist-get magit--status-last-v2 :ignore-submodules)
                          ign-sub)
                   (magit-status--extract-sub-dirty magit--status-last-v2)))
             (no-lock-gargs (and (magit-git-version>= "2.15.0")
                                 (cons "--no-optional-locks"
                                       magit-git-global-arguments)))
             (status-spec
              (cond
                (prog-active
                 (list 'status
                       (magit-status--porcelain-v2-args
                        (if prog-untracked 'no u-guess)
                        (if prog-submodules "--ignore-submodules=dirty" ign-sub)
                        t t)
                       no-lock-gargs))
                (sub-parallel-p
                 (list 'status
                       (magit-status--porcelain-v2-args
                        u-guess "--ignore-submodules=dirty" t)
                       no-lock-gargs))
                (t
                 (list 'status
                       (magit-status--porcelain-v2-args u-guess ign-sub t)))))
             (want-tags-hdr (memq 'magit-insert-tags-header magit-status-headers-hook))
             (want-stash (and (memq 'magit-insert-stashes magit-status-sections-hook)
                              (or (file-exists-p (expand-file-name "refs/stash" gdir))
                                  (file-exists-p (expand-file-name "packed-refs" gdir)))))
             (stash-args '("reflog" "--format=%gd%x00%aN%x00%at%x00%gs" "refs/stash"))
             (tags-args '("for-each-ref" "--format=%(refname:short)" "refs/tags"))
             (packed-stat (and (not reftable-p)
                               (magit-status--file-stat
                                (expand-file-name "packed-refs" gdir))))
             ;; Stash stat check
             (stash-stamp
              (and want-stash (not reftable-p)
                   (list stash-args
                         (magit-status--file-stat (expand-file-name "logs/refs/stash" gdir))
                         (magit-status--file-stat (expand-file-name "refs/stash" gdir))
                         packed-stat)))
             (stash-hit (and stash-stamp
                             (equal stash-stamp (plist-get pcache :stash-stamp))
                             (plist-get pcache :stash-val)))
             ;; Tags stat check
             (tags-dir-stamp
              (and (not reftable-p)
                   (magit-status--dir-tree-stamp (expand-file-name "refs/tags" gdir))))
             (tags-stamp (and tags-dir-stamp (list tags-dir-stamp packed-stat)))
             (tags-hit (and tags-stamp
                            (equal tags-stamp (plist-get pcache :tags-stamp))
                            (plist-get pcache :tags-val)))
             ;; HEAD oid + Describe stat check
             (head-oid (and (not reftable-p) (magit-status--read-head-oid gdir)))
             (desc-stamp (and want-tags-hdr head-oid tags-stamp
                              (list head-oid tags-stamp)))
             (desc-hit (and desc-stamp
                            (equal desc-stamp (plist-get pcache :desc-stamp))
                            (plist-member pcache :desc-cur)))
             ;; Logs stat check (validates all refs + .mailmap + args/hooks)
             (heads-stamp (and head-oid tags-stamp
                               (magit-status--dir-tree-stamp
                                (expand-file-name "refs/heads" gdir))))
             (remotes-stamp (and heads-stamp
                                 (magit-status--dir-tree-stamp
                                  (expand-file-name "refs/remotes" gdir))))
             (logs-stamp
              (and remotes-stamp
                   (list head-oid heads-stamp remotes-stamp tags-stamp
                         (and top (magit-status--file-stat
                                   (expand-file-name ".mailmap" top)))
                         magit-buffer-log-args
                         magit-log-section-commit-count
                         magit-status-headers-hook
                         magit-status-sections-hook)))
             (logs-hit (and logs-stamp
                            (equal logs-stamp (plist-get pcache :logs-stamp))
                            (plist-get pcache :logs-v2-sig)))
             (last-hint (or magit--status-last-log-hint
                            (and (not reftable-p)
                                 (magit-status--read-cold-log-hint gdir head-oid))))
             (spec-log-specs
              (and (not logs-hit)
                   last-hint
                   (magit-diff--use-lazy-file-diffs-p)
                   (apply #'magit-status--prefetch-log-specs last-hint)))
             (wave1-specs
              (nconc
               (delq nil
                     (list (and (not cfg-hit) (list 'config cfg-args))
                           status-spec
                           (and sub-parallel-p (not sub-hit-pair)
                                (list 'submodules '("ls-files" "-z" "--stage")
                                      no-lock-gargs))
                           (and want-tags-hdr (not desc-hit)
                                (list 'desc-cur '("describe" "--long" "--tags")))
                           (and want-tags-hdr (not desc-hit)
                                (list 'desc-next '("describe" "--contains" "HEAD")))
                           (and want-stash (not stash-hit)
                                (list 'stash stash-args))
                           (and (not tags-hit)
                                (list 'tags tags-args))))
               spec-log-specs)))
        (list :top top
              :gdir gdir
              :ign-sub ign-sub
              :u-guess u-guess
              :progressive prog-active
              :prog-untracked prog-untracked
              :prog-submodules prog-submodules
              :sub-parallel-p sub-parallel-p
              :sub-scan-mode sub-scan-mode
              :sub-stamp sub-stamp
              :sub-hit-pair sub-hit-pair
              :sub-list-hit sub-list-hit
              :sub-populated-hit sub-populated-hit
              :prev-untracked prev-untracked
              :prev-sub-dirty prev-sub-dirty
              :cfg-args cfg-args
              :cfg-stamp cfg-stamp
              :cfg-hit cfg-hit
              :want-tags-hdr want-tags-hdr
              :want-stash want-stash
              :stash-args stash-args
              :stash-stamp stash-stamp
              :stash-hit stash-hit
              :tags-args tags-args
              :tags-stamp tags-stamp
              :tags-hit tags-hit
              :head-oid head-oid
              :desc-stamp desc-stamp
              :desc-hit desc-hit
              :logs-stamp logs-stamp
              :logs-hit logs-hit
              :last-hint last-hint
              :wave1-specs wave1-specs)))))

(defun magit-status--prefetch-finish-wave1 (plan wave1)
  "Apply WAVE1 results (and persistent cache hits) from PLAN into refresh cache.
Return (V2 . WAVE2-SPECS) where WAVE2-SPECS are any remaining queries to run."
  (let* ((pcache magit--status-persistent-cache)
         (top (plist-get plan :top))
         (ign-sub (plist-get plan :ign-sub))
         (u-guess (plist-get plan :u-guess))
         (progressive (plist-get plan :progressive))
         (prog-untracked (plist-get plan :prog-untracked))
         (prog-submodules (plist-get plan :prog-submodules))
         (sub-parallel-p (plist-get plan :sub-parallel-p))
         (sub-scan-mode (plist-get plan :sub-scan-mode))
         (sub-stamp (plist-get plan :sub-stamp))
         (sub-hit-pair (plist-get plan :sub-hit-pair))
         (sub-list (and sub-hit-pair (plist-get plan :sub-list-hit)))
         (prev-untracked (plist-get plan :prev-untracked))
         (prev-sub-dirty (plist-get plan :prev-sub-dirty))
         (cfg-args (plist-get plan :cfg-args))
         (cfg-stamp (plist-get plan :cfg-stamp))
         (cfg-hit (plist-get plan :cfg-hit))
         (want-tags-hdr (plist-get plan :want-tags-hdr))
         (want-stash (plist-get plan :want-stash))
         (stash-args (plist-get plan :stash-args))
         (stash-stamp (plist-get plan :stash-stamp))
         (stash-hit (plist-get plan :stash-hit))
         (tags-args (plist-get plan :tags-args))
         (tags-stamp (plist-get plan :tags-stamp))
         (tags-hit (plist-get plan :tags-hit))
         (head-oid (plist-get plan :head-oid))
         (desc-stamp (plist-get plan :desc-stamp))
         (desc-hit (plist-get plan :desc-hit))
         (logs-stamp (plist-get plan :logs-stamp))
         (logs-hit (plist-get plan :logs-hit))
         (last-hint (plist-get plan :last-hint))
         (spec-results nil)
         (desc-cur-val nil) (desc-cur-set nil)
         (desc-next-val nil) (desc-next-set nil)
         (base-v2 nil)
         (v2 nil))
    ;; Seed pre-validated Wave 1 persistent hits
    (when cfg-hit
      (magit--refresh-cache-put
       (list default-directory 'magit-git-insert cfg-args) cfg-hit))
    (when tags-hit
      (magit--refresh-cache-put
       (list default-directory 'magit-git-insert tags-args) tags-hit))
    (when sub-hit-pair
      (magit--refresh-cache-put
       (list default-directory 'magit-list-module-paths) sub-list))
    ;; Process Wave 1 subprocess results
    (pcase-dolist (`(,key ,exit . ,out) wave1)
      (pcase key
        ('config
         (when (zerop exit)
           (let ((val (cons exit out)))
             (magit--refresh-cache-put
              (list default-directory 'magit-git-insert cfg-args) val)
             (if (magit-status--config-cacheable-p out)
                 (when cfg-stamp
                   (setq pcache (plist-put pcache :config-stamp cfg-stamp))
                   (setq pcache (plist-put pcache :config-val val)))
               (setq pcache (plist-put pcache :config-unusable t))))))
        ('submodules
         (when (zerop exit)
           (setq sub-list (magit-status--parse-ls-files-submodules out))
           (magit--refresh-cache-put
            (list default-directory 'magit-list-module-paths) sub-list)
           (when sub-stamp
             (setq pcache (plist-put pcache :submodules-stamp sub-stamp))
             (setq pcache (plist-put pcache :submodules-list sub-list)))))
        ('status
         (when (zerop exit)
           (setq base-v2 (magit-status--parse-porcelain-v2
                          out u-guess ign-sub
                          (or progressive sub-parallel-p)))))
        ('desc-cur
         (let ((val (and (zerop exit) (> (length out) 0)
                         (substring out 0 (string-search "\n" out)))))
           (setq desc-cur-val val desc-cur-set t)
           (magit--refresh-cache-put
            (list default-directory 'magit-git-str '("describe" "--long" "--tags"))
            val)))
        ('desc-next
         (let ((val (and (zerop exit) (> (length out) 0)
                         (substring out 0 (string-search "\n" out)))))
           (setq desc-next-val val desc-next-set t)
           (magit--refresh-cache-put
            (list default-directory 'magit-git-str '("describe" "--contains" "HEAD"))
            val)))
        ('stash
         (when (zerop exit)
           (let ((val (cons exit out)))
             (magit--refresh-cache-put
              (list default-directory 'magit-git-insert stash-args) val)
             (when stash-stamp
               (setq pcache (plist-put pcache :stash-stamp stash-stamp))
               (setq pcache (plist-put pcache :stash-val val))))))
        ('tags
         (when (zerop exit)
           (let ((val (cons exit out)))
             (magit--refresh-cache-put
              (list default-directory 'magit-git-insert tags-args) val)
             (when tags-stamp
               (setq pcache (plist-put pcache :tags-stamp tags-stamp))
               (setq pcache (plist-put pcache :tags-val val))))))
        ((pred consp)
         (push (cons key (cons exit out)) spec-results))))
    ;; Finalize populated submodule list and Phase 1 display snapshot
    (let* ((populated-subs
            (and sub-parallel-p
                 (if sub-hit-pair
                     (plist-get plan :sub-populated-hit)
                   (magit-status--populated-submodules top sub-list))))
           (need-wave2-subs (and sub-parallel-p (not progressive) populated-subs)))
      (plist-put plan :populated-subs populated-subs)
      (when base-v2
        (plist-put plan :base-v2 (copy-sequence base-v2))
        (cond
          (progressive
           (setq v2 (if (and prog-submodules prev-sub-dirty populated-subs)
                        (magit-status--merge-submodule-dirty
                         base-v2 prev-sub-dirty ign-sub nil)
                      (copy-sequence base-v2)))
           (when prog-untracked
             (plist-put v2 :untracked prev-untracked))
           ;; Preserve OID for `magit-unstage-1', but mark incomplete until Phase 2.
           (setq magit--status-last-v2 (copy-sequence v2))
           (magit-status--seed-porcelain-v2 v2))
          (need-wave2-subs
           (setq v2 base-v2)
           (magit-status--seed-porcelain-v2 v2))
          (t
           (plist-put base-v2 :complete t)
           (setq v2 base-v2)
           (magit-status--seed-porcelain-v2 v2))))
      ;; Remember actual untracked mode from config for future refreshes
      (let ((actual-u (magit-status--untracked-mode)))
        (setq magit--status-last-untracked-mode actual-u)
        ;; In progressive Phase 1, match v2 :untracked-mode to ACTUAL-U so
        ;; `magit-insert-untracked-files' never triggers a synchronous `ls-files'.
        (when (and progressive v2)
          (plist-put v2 :untracked-mode actual-u)
          (when (eq actual-u 'no)
            (plist-put v2 :untracked nil))))
      ;; Validate cross-refresh hits & speculative logs against fresh v2
      (let ((wave2-specs nil))
        (if (not v2)
            (setq magit--status-last-log-hint nil)
          (let* ((oid (plist-get v2 :oid))
                 (upstream (plist-get v2 :upstream))
                 (ahead (plist-get v2 :ahead))
                 (behind (plist-get v2 :behind))
                 (stash-count (plist-get v2 :stash-count))
                 (ahead-state (cond ((and (integerp ahead) (> ahead 0)) 'pos)
                                    ((eql ahead 0) 'zero)))
                 (behind-pos (and (integerp behind) (> behind 0)))
                 (want-up (and upstream
                               (memq 'magit-insert-upstream-branch-header
                                     magit-status-headers-hook)))
                 (actual-log-specs
                  (magit-status--prefetch-log-specs
                   (and oid t) upstream ahead-state behind-pos))
                 (v2-sig (list oid upstream ahead behind)))
            (setq wave2-specs (magit-status--prefetch-file-diff-specs v2))
            (when need-wave2-subs
              (setq wave2-specs
                    (nconc wave2-specs
                           (magit-status--submodule-scan-specs
                            top populated-subs sub-scan-mode))))
            (setq magit--status-last-log-hint
                  (list (and oid t) upstream ahead-state behind-pos))
            ;; Validate / store stash cache against fresh v2 :stash-count
            (cond
              (stash-hit
               (if (eql stash-count (plist-get pcache :stash-count))
                   (magit--refresh-cache-put
                    (list default-directory 'magit-git-insert stash-args)
                    stash-hit)
                 (push (list 'stash stash-args) wave2-specs)))
              ((and want-stash stash-stamp (plist-get pcache :stash-val))
               (setq pcache (plist-put pcache :stash-count stash-count))))
            ;; Validate / store describe cache against fresh v2 :oid
            (cond
              (desc-hit
               (if (equal oid head-oid)
                   (progn
                     (magit--refresh-cache-put
                      (list default-directory 'magit-git-str
                            '("describe" "--long" "--tags"))
                      (plist-get pcache :desc-cur))
                     (magit--refresh-cache-put
                      (list default-directory 'magit-git-str
                            '("describe" "--contains" "HEAD"))
                      (plist-get pcache :desc-next)))
                 (push (list 'desc-cur '("describe" "--long" "--tags")) wave2-specs)
                 (push (list 'desc-next '("describe" "--contains" "HEAD")) wave2-specs)))
              ((and want-tags-hdr desc-stamp desc-cur-set desc-next-set
                    (equal oid head-oid))
               (setq pcache (plist-put pcache :desc-stamp desc-stamp))
               (setq pcache (plist-put pcache :desc-cur desc-cur-val))
               (setq pcache (plist-put pcache :desc-next desc-next-val))))
            ;; Validate persistent logs hit OR speculative Wave 1 logs
            (if (and logs-hit (equal v2-sig logs-hit))
                (progn
                  (when-let ((hdr-spec (seq-find (##eq (caar %) 'hdr-log)
                                                 actual-log-specs)))
                    (let ((hdr-out (plist-get pcache :logs-hdr)))
                      (unless (and hdr-out
                                   (magit-status--seed-hdr-log
                                    hdr-out oid upstream want-up))
                        (push hdr-spec wave2-specs))))
                  (let ((cached-inserts (plist-get pcache :logs-inserts)))
                    (dolist (spec actual-log-specs)
                      (unless (eq (caar spec) 'hdr-log)
                        (if-let ((entry (assoc (cdar spec) cached-inserts)))
                            (magit--refresh-cache-put
                             (list default-directory 'magit-git-insert (cdar spec))
                             (cdr entry))
                          (push spec wave2-specs))))))
              ;; Persistent logs missed: validate Wave 1 speculative log results
              (let ((spec-stale (not (and last-hint
                                          (equal upstream (nth 1 last-hint)))))
                    (new-hdr nil)
                    (new-inserts nil)
                    (all-logs-ok t))
                (let ((hdr-spec (seq-find (##eq (caar %) 'hdr-log) actual-log-specs)))
                  (when hdr-spec
                    (let ((res (and (not spec-stale)
                                    (cdr (assoc (car hdr-spec) spec-results)))))
                      (if (and res (zerop (car res))
                               (magit-status--seed-hdr-log
                                (cdr res) oid upstream want-up))
                          (setq new-hdr (cdr res))
                        (setq spec-stale t
                              all-logs-ok nil)
                        (push hdr-spec wave2-specs)))))
                (dolist (spec actual-log-specs)
                  (unless (eq (caar spec) 'hdr-log)
                    (let ((res (and (not spec-stale)
                                    (cdr (assoc (car spec) spec-results)))))
                      (if (and res (zerop (car res)))
                          (progn
                            (magit--refresh-cache-put
                             (list default-directory 'magit-git-insert (cdar spec))
                             res)
                            (push (cons (cdar spec) res) new-inserts))
                        (setq all-logs-ok nil)
                        (push spec wave2-specs)))))
                (plist-put plan :w1-hdr new-hdr)
                (plist-put plan :w1-log-inserts new-inserts)
                (when (and all-logs-ok logs-stamp (equal oid head-oid))
                  (setq pcache (plist-put pcache :logs-stamp logs-stamp))
                  (setq pcache (plist-put pcache :logs-v2-sig v2-sig))
                  (setq pcache (plist-put pcache :logs-hdr new-hdr))
                  (setq pcache (plist-put pcache :logs-inserts new-inserts)))))))
        (setq magit--status-persistent-cache pcache)
        (cons v2 wave2-specs)))))

(defun magit-status--prefetch-finish-wave2 (plan v2 wave2)
  "Apply WAVE2 results from PLAN and V2 into refresh and persistent caches.
Return the updated V2 snapshot."
  (let* ((pcache magit--status-persistent-cache)
         (ign-sub (plist-get plan :ign-sub))
         (oid (plist-get v2 :oid))
         (upstream (plist-get v2 :upstream))
         (ahead (plist-get v2 :ahead))
         (behind (plist-get v2 :behind))
         (stash-count (plist-get v2 :stash-count))
         (want-up (and upstream
                       (memq 'magit-insert-upstream-branch-header
                             magit-status-headers-hook)))
         (stash-args (plist-get plan :stash-args))
         (stash-stamp (plist-get plan :stash-stamp))
         (logs-stamp (plist-get plan :logs-stamp))
         (head-oid (plist-get plan :head-oid))
         (new-hdr (plist-get plan :w1-hdr))
         (new-log-inserts (copy-sequence (plist-get plan :w1-log-inserts)))
         (saw-log nil)
         (log-failed nil)
         (saw-sub-scan nil)
         (sub-dirty nil))
    (pcase-dolist (`(,key ,exit . ,out) wave2)
      (cond
        ((eq key 'stash)
         (when (zerop exit)
           (let ((val (cons exit out)))
             (magit--refresh-cache-put
              (list default-directory 'magit-git-insert stash-args) val)
             (when stash-stamp
               (setq pcache (plist-put pcache :stash-stamp stash-stamp))
               (setq pcache (plist-put pcache :stash-count stash-count))
               (setq pcache (plist-put pcache :stash-val val))))))
        ((eq key 'desc-cur)
         (magit--refresh-cache-put
          (list default-directory 'magit-git-str '("describe" "--long" "--tags"))
          (and (zerop exit) (> (length out) 0)
               (substring out 0 (string-search "\n" out)))))
        ((eq key 'desc-next)
         (magit--refresh-cache-put
          (list default-directory 'magit-git-str '("describe" "--contains" "HEAD"))
          (and (zerop exit) (> (length out) 0)
               (substring out 0 (string-search "\n" out)))))
        ((and (consp key) (eq (car key) 'sub-scan))
         (setq saw-sub-scan t)
         (when (zerop exit)
           (when-let ((d (magit-status--parse-sub-dirty out)))
             (push (cons (cdr key) d) sub-dirty))))
        ((and (consp key) (eq (car key) 'hdr-log))
         (setq saw-log t)
         (if (and (zerop exit)
                  (magit-status--seed-hdr-log out oid upstream want-up))
             (setq new-hdr out)
           (setq log-failed t)))
        ((and (consp key) (eq (car key) 'git-insert))
         (let ((args (cdr key)))
           (if (zerop exit)
               (let ((val (cons exit out)))
                 (magit--refresh-cache-put
                  (list default-directory 'magit-git-insert args) val)
                 (when (equal (car args) "log")
                   (setq saw-log t)
                   (push (cons args val) new-log-inserts)))
             (when (equal (car args) "log")
               (setq log-failed t)))))))
    (when saw-sub-scan
      (setq v2 (magit-status--merge-submodule-dirty
                (or (plist-get plan :base-v2) v2)
                sub-dirty ign-sub t))
      (magit-status--seed-porcelain-v2 v2))
    ;; Populate persistent logs cache after a cold/invalidated Wave 2 log fetch
    (when (and saw-log (not log-failed) logs-stamp (equal oid head-oid))
      (setq pcache (plist-put pcache :logs-stamp logs-stamp))
      (setq pcache (plist-put pcache :logs-v2-sig (list oid upstream ahead behind)))
      (setq pcache (plist-put pcache :logs-hdr new-hdr))
      (setq pcache (plist-put pcache :logs-inserts new-log-inserts)))
    (setq magit--status-persistent-cache pcache)
    v2))

(defun magit-status--prefetch-all ()
  "Prefetch independent read-only Git queries in parallel waves.
Reuses stat-validated cross-refresh caches for config, tags,
describe, stash, and log queries when the underlying `.git'
metadata and refs have not changed, reducing steady-state
refreshes to a single `git status --porcelain=v2' invocation."
  (when-let ((plan (magit-status--prefetch-plan-wave1)))
    (let* ((w1-specs (plist-get plan :wave1-specs))
           (w1-res (and w1-specs (magit--run-git-parallel w1-specs)))
           (after1 (magit-status--prefetch-finish-wave1 plan w1-res))
           (v2 (car after1))
           (w2-specs (cdr after1)))
      (when (and v2 w2-specs)
        (setq v2 (magit-status--prefetch-finish-wave2
                  plan v2
                  (magit--run-git-parallel
                   w2-specs (magit-status--submodule-parallel-jobs)))))
      v2)))

(defvar magit--status-sync-refresh nil)
(defvar magit--status-prefetch-already-done nil)
(defvar magit-status--async-allow-batch nil)
(defvar-local magit-status--async-gen 0)
(put 'magit-status--async-gen 'permanent-local t)
(defvar-local magit-status--async-cancel nil)
(put 'magit-status--async-cancel 'permanent-local t)

(defun magit-status--cancel-async ()
  "Cancel any in-flight asynchronous refresh for the current status buffer."
  (setq magit-status--async-gen (1+ magit-status--async-gen))
  (when (functionp magit-status--async-cancel)
    (let ((fn magit-status--async-cancel))
      (setq magit-status--async-cancel nil)
      (funcall fn))))

(defun magit-status--start-progressive-slow-pass (buf gen cache plan v2)
  "Launch Phase 2 background scan for untracked files, submodules, and renames.
Updates `magit--status-last-v2' to complete and redraws BUF only
if the final file lists differ from Phase 1."
  (let* ((actual-u magit--status-last-untracked-mode)
         (top (plist-get plan :top))
         (ign-sub (plist-get plan :ign-sub))
         (prog-untracked (plist-get plan :prog-untracked))
         (prog-submodules (plist-get plan :prog-submodules))
         (populated-subs (plist-get plan :populated-subs))
         (sub-scan-mode (plist-get plan :sub-scan-mode))
         (base-v2 (or (plist-get plan :base-v2) v2))
         (staged (plist-get base-v2 :staged))
         (has-del (seq-some (##equal (car %) "D") staged))
         (has-add (seq-some (##equal (car %) "A") staged))
         (need-full (and has-del has-add))
         (need-untracked
          (and (not need-full)
               (not (eq actual-u 'no))
               (or prog-untracked
                   (not (eq actual-u (plist-get plan :u-guess))))))
         (sub-specs
          (and prog-submodules populated-subs
               (magit-status--submodule-scan-specs
                top populated-subs sub-scan-mode)))
         (no-lock-gargs (cons "--no-optional-locks" magit-git-global-arguments))
         (slow-specs
          (nconc
           (delq nil
                 (list
                  (cond
                    (need-full
                     (list 'slow-full
                           (magit-status--porcelain-v2-args
                            actual-u
                            (if prog-submodules "--ignore-submodules=dirty" ign-sub)
                            t)
                           no-lock-gargs))
                    (need-untracked
                     (list 'slow-untracked
                           (delq nil
                                 (list "ls-files" "--others" "--exclude-standard" "-z"
                                       (unless (eq actual-u 'all) "--directory")
                                       (unless (eq actual-u 'all) "--no-empty-directory")))
                           no-lock-gargs)))))
           sub-specs)))
    (if (null slow-specs)
        (progn
          (plist-put v2 :complete t)
          (setq magit--status-last-v2 v2))
      (setq magit-status--async-cancel
            (magit--run-git-parallel-async
             slow-specs
             (lambda (res)
               (when (and (buffer-live-p buf)
                          (eql gen (buffer-local-value
                                    'magit-status--async-gen buf)))
                 (with-current-buffer buf
                   (setq magit-status--async-cancel nil)
                   (let ((cur-v2 nil)
                         (new-u nil)
                         (saw-u nil)
                         (sub-dirty nil)
                         (failed nil))
                     (pcase-dolist (`(,key ,exit . ,out) res)
                       (cond
                         ((eq key 'slow-full)
                          (if (zerop exit)
                              (setq cur-v2
                                    (magit-status--parse-porcelain-v2
                                     out actual-u ign-sub))
                            (setq failed t)))
                         ((eq key 'slow-untracked)
                          (if (zerop exit)
                              (setq saw-u t
                                    new-u (split-string out "\0" t))
                            (setq failed t)))
                         ((and (consp key) (eq (car key) 'sub-scan))
                          (when (zerop exit)
                            (when-let ((d (magit-status--parse-sub-dirty out)))
                              (push (cons (cdr key) d) sub-dirty))))))
                     (unless failed
                       (unless cur-v2
                         (setq cur-v2 (copy-sequence base-v2))
                         (plist-put cur-v2 :untracked-mode actual-u)
                         (cond
                           (saw-u (plist-put cur-v2 :untracked new-u))
                           ((eq actual-u 'no) (plist-put cur-v2 :untracked nil))))
                       (let* ((final-v2
                               (if sub-specs
                                   (magit-status--merge-submodule-dirty
                                    cur-v2 sub-dirty ign-sub t)
                                 (plist-put cur-v2 :ignore-submodules ign-sub)
                                 (plist-put cur-v2 :complete t)
                                 cur-v2))
                              (changed
                               (not (and (equal (plist-get final-v2 :untracked)
                                                (plist-get v2 :untracked))
                                         (equal (plist-get final-v2 :staged)
                                                (plist-get v2 :staged))
                                         (equal (plist-get final-v2 :unstaged)
                                                (plist-get v2 :unstaged))))))
                         (let ((magit--refresh-cache cache))
                           (magit-status--seed-porcelain-v2 final-v2))
                         (when changed
                           ;; Drop only diff entries that may have become stale
                           ;; between Phase 1 and Phase 2.
                           (when (and (consp cache) (hash-table-p (cdr cache))
                                      (or (not (equal (plist-get final-v2 :staged)
                                                      (plist-get v2 :staged)))
                                          (not (equal (plist-get final-v2 :unstaged)
                                                      (plist-get v2 :unstaged)))))
                             (let ((ht (cdr cache))
                                   (lazy-p (magit-diff--use-lazy-file-diffs-p)))
                               (if (not lazy-p)
                                   (maphash
                                    (lambda (k _v)
                                      (when (and (consp k)
                                                 (consp (cdr k))
                                                 (eq (cadr k) 'magit-git-insert)
                                                 (consp (cddr k))
                                                 (consp (caddr k))
                                                 (equal (car (caddr k)) "diff"))
                                        (remhash k ht)))
                                    ht)
                                 (let ((changed-paths (make-hash-table :test #'equal)))
                                   (dolist (slot '(:staged :unstaged))
                                     (let ((old-map (make-hash-table :test #'equal)))
                                       (dolist (e (plist-get v2 slot))
                                         (puthash (magit-status--v2-entry-path e) e old-map))
                                       (dolist (e (plist-get final-v2 slot))
                                         (let ((p (magit-status--v2-entry-path e)))
                                           (unless (equal e (gethash p old-map))
                                             (puthash p t changed-paths))))))
                                   (when (> (hash-table-count changed-paths) 0)
                                     (maphash
                                      (lambda (k _v)
                                        (when (and (consp k)
                                                   (consp (cdr k))
                                                   (eq (cadr k) 'magit-git-insert)
                                                   (consp (cddr k))
                                                   (consp (caddr k))
                                                   (equal (car (caddr k)) "diff")
                                                   (seq-some (##gethash % changed-paths)
                                                             (cdr (member "--" (caddr k)))))
                                          (remhash k ht)))
                                      ht))))))
                           (let ((magit--refresh-cache cache)
                                 (magit--status-sync-refresh t)
                                 (magit--status-prefetch-already-done t))
                             (magit-refresh-buffer nil)))))))))
             (magit-status--submodule-parallel-jobs))))))

(defun magit-status--try-async-refresh (created initial-section select-section)
  "Start a non-blocking async prefetch and redraw for `magit-status-mode'.
Return non-nil if an async refresh was started, nil to fall back to sync."
  (when (and magit-status-async-refresh
             (derived-mode-p 'magit-status-mode)
             (not magit--status-sync-refresh)
             (or (not noninteractive) magit-status--async-allow-batch)
             (not magit-git-debug)
             (not magit-process-record-invocations)
             (not (file-remote-p default-directory))
             (not select-section)
             (magit-git-version>= "2.14.0"))
    ;; Prime buffer-local repo info using any outer refresh cache before
    ;; detaching into an async cache.
    (magit-status--seed-repo-info)
    (let ((cache (list (cons 0 0))))
      (let ((magit--refresh-cache cache))
        (magit-status--seed-repo-info)
        (when-let ((plan (magit-status--prefetch-plan-wave1
                          magit-status-progressive-refresh)))
          (magit-status--cancel-async)
          (let* ((gen magit-status--async-gen)
                 (buf (current-buffer))
                 (w1-specs (plist-get plan :wave1-specs))
                 (progressive (plist-get plan :progressive))
                 (apply-redraw
                  (lambda (v2)
                    (when (and (buffer-live-p buf)
                               (eql gen (buffer-local-value
                                         'magit-status--async-gen buf)))
                      (with-current-buffer buf
                        (setq magit-status--async-cancel nil)
                        (let ((magit--refresh-cache cache)
                              (magit--status-sync-refresh t)
                              (magit--status-prefetch-already-done (and v2 t)))
                          (magit-refresh-buffer
                           created
                           :initial-section initial-section
                           :select-section select-section))
                        (when (and progressive v2
                                   (eql gen magit-status--async-gen))
                          (magit-status--start-progressive-slow-pass
                           buf gen cache plan v2)))))))
            (when (and created (= (point-min) (point-max)))
              (let ((inhibit-read-only t))
                (magit-insert-section (status)
                  (insert (propertize "Refreshing...\n" 'face 'magit-dimmed))))
              (set-buffer-modified-p nil))
            (setq magit-status--async-cancel
                  (magit--run-git-parallel-async
                   w1-specs
                   (lambda (w1-res)
                     (when (and (buffer-live-p buf)
                                (eql gen (buffer-local-value
                                          'magit-status--async-gen buf)))
                       (with-current-buffer buf
                         (let* ((magit--refresh-cache cache)
                                (after1 (magit-status--prefetch-finish-wave1
                                         plan w1-res))
                                (v2 (car after1))
                                (w2-specs (cdr after1)))
                           (if (and v2 w2-specs)
                               (setq magit-status--async-cancel
                                     (magit--run-git-parallel-async
                                      w2-specs
                                      (lambda (w2-res)
                                        (when (and (buffer-live-p buf)
                                                   (eql gen
                                                        (buffer-local-value
                                                         'magit-status--async-gen
                                                         buf)))
                                          (with-current-buffer buf
                                            (let ((magit--refresh-cache cache))
                                              (setq v2
                                                    (or (magit-status--prefetch-finish-wave2
                                                         plan v2 w2-res)
                                                        v2)))
                                            (funcall apply-redraw v2))))
                                      (magit-status--submodule-parallel-jobs)))
                             (funcall apply-redraw v2))))))))
            t))))))

(defun magit-status-refresh-buffer ()
  (unless magit--status-prefetch-already-done
    (magit-status--cancel-async)
    (magit-status--seed-repo-info)
    (unless (and (not (magit-bare-repo-p))
                 (magit-git-version>= "2.14.0")
                 (magit-status--prefetch-all))
      (magit-git-exit-code "update-index" "--refresh")))
  (setq magit-section-inhibit-markers 'delay)
  (magit-insert-section (status)
    (magit-run-section-hook 'magit-status-sections-hook)))

(defconst magit-status--file-section-types '(untracked unstaged staged))
(defconst magit-status--file-section-inserters
  '(magit-insert-untracked-files
    magit-insert-unstaged-changes
    magit-insert-staged-changes))
(defconst magit-status--blocking-section-types
  '(merge rebase-sequence am-sequence sequence
    bisect-output bisect-rest bisect-log error))

(defun magit-status--contiguous-file-inserters ()
  (let (first-idx last-idx fns (idx 0) (ok t))
    (dolist (fn magit-status-sections-hook)
      (if (memq fn magit-status--file-section-inserters)
          (progn
            (unless first-idx (setq first-idx idx))
            (setq last-idx idx)
            (push fn fns))
        (when first-idx
          (setq ok nil)))
      (setq idx (1+ idx)))
    ;; Re-check whether any non-file inserter appeared between first and last.
    (when (and first-idx (not ok))
      (setq ok t)
      (let ((i 0))
        (dolist (fn magit-status-sections-hook)
          (when (and (> i first-idx) (< i last-idx)
                     (not (memq fn magit-status--file-section-inserters)))
            (setq ok nil))
          (setq i (1+ i)))))
    (and ok fns (nreverse fns))))

(defun magit-status--v2-entry-path (entry)
  (or (nth 3 entry) (nth 2 entry)))

(defun magit-status--can-scope-incremental-p (last-v2 files untracked-mode ign-sub)
  "Return non-nil if FILES can be refreshed via path-scoped `git status'.
Falls back to a full incremental scan for directories, renames,
conflicts, or potential staged rename pairs."
  (when (and last-v2
             (plist-get last-v2 :complete)
             (eq (plist-get last-v2 :untracked-mode) untracked-mode)
             (equal (plist-get last-v2 :ignore-submodules) ign-sub)
             files
             (listp files)
             (<= (length files) 32))
    (let ((ok t)
          (files-ht (make-hash-table :test #'equal))
          (untracked (plist-get last-v2 :untracked))
          (staged (plist-get last-v2 :staged))
          (unstaged (plist-get last-v2 :unstaged))
          (staged-has-del nil)
          (staged-has-add nil)
          (file-may-add nil)
          (file-may-del nil))
      (dolist (f files)
        (if (or (not (stringp f))
                (zerop (length f))
                (string-suffix-p "/" f))
            (setq ok nil)
          (puthash f t files-ht)))
      ;; Reject files inside or overlapping collapsed untracked dirs.
      (when ok
        (dolist (u untracked)
          (when ok
            (cond
              ((string-suffix-p "/" u)
               (dolist (f files)
                 (when (or (string-prefix-p u f)
                           (string-prefix-p f u))
                   (setq ok nil))))
              ((gethash u files-ht)
               (setq file-may-add t))))))
      ;; Check staged/unstaged entries for renames, conflicts,
      ;; and potential rename partners.
      (when ok
        (dolist (e staged)
          (when ok
            (pcase-let ((`(,st ,_sub ,p1 ,p2) e))
              (let ((in-set (or (gethash p1 files-ht)
                                (and p2 (gethash p2 files-ht)))))
                (cond
                  ((and in-set (or p2 (string-search "U" st)))
                   (setq ok nil))
                  ((not in-set)
                   (when (equal st "D") (setq staged-has-del t))
                   (when (equal st "A") (setq staged-has-add t)))
                  (t
                   (when (equal st "D") (setq file-may-del t))
                   (when (equal st "A") (setq file-may-add t))))))))
        (dolist (e unstaged)
          (when ok
            (pcase-let ((`(,st ,_sub ,p1 ,p2) e))
              (when (or (gethash p1 files-ht)
                        (and p2 (gethash p2 files-ht)))
                (if (or p2 (string-search "U" st))
                    (setq ok nil)
                  (when (equal st "D") (setq file-may-del t))
                  (when (equal st "A") (setq file-may-add t)))))))
        (when (or (and file-may-add staged-has-del)
                  (and file-may-del staged-has-add))
          (setq ok nil)))
      ok)))

(defun magit-status--merge-scoped-v2 (last-v2 scoped-v2 files)
  "Patch LAST-V2 with path-scoped SCOPED-V2 results for FILES.
Return updated complete v2 plist, or nil if a rename/conflict
requires falling back to a full status scan."
  (let ((ok t)
        (files-ht (make-hash-table :test #'equal))
        (staged-other-del nil)
        (staged-other-add nil)
        (new-staged-del nil)
        (new-staged-add nil))
    (dolist (f files)
      (puthash f t files-ht))
    (dolist (e (plist-get scoped-v2 :staged))
      (pcase-let ((`(,st ,_sub ,_p1 ,p2) e))
        (when (or p2 (string-search "U" st))
          (setq ok nil))
        (when (equal st "D") (setq new-staged-del t))
        (when (equal st "A") (setq new-staged-add t))))
    (dolist (e (plist-get scoped-v2 :unstaged))
      (pcase-let ((`(,st ,_sub ,_p1 ,p2) e))
        (when (or p2 (string-search "U" st))
          (setq ok nil))))
    (when (and ok (or new-staged-del new-staged-add))
      (dolist (e (plist-get last-v2 :staged))
        (pcase-let ((`(,st ,_sub ,p1 ,p2) e))
          (unless (or (gethash p1 files-ht)
                      (and p2 (gethash p2 files-ht)))
            (when (equal st "D") (setq staged-other-del t))
            (when (equal st "A") (setq staged-other-add t)))))
      (when (or (and new-staged-add staged-other-del)
                (and new-staged-del staged-other-add))
        (setq ok nil)))
    (when ok
      (let* ((kept-untracked
              (cl-remove-if (##gethash % files-ht)
                            (plist-get last-v2 :untracked)))
             (kept-staged
              (cl-remove-if (lambda (e)
                              (or (gethash (nth 2 e) files-ht)
                                  (and (nth 3 e)
                                       (gethash (nth 3 e) files-ht))))
                            (plist-get last-v2 :staged)))
             (kept-unstaged
              (cl-remove-if (lambda (e)
                              (or (gethash (nth 2 e) files-ht)
                                  (and (nth 3 e)
                                       (gethash (nth 3 e) files-ht))))
                            (plist-get last-v2 :unstaged)))
             (new-untracked
              (sort (nconc kept-untracked
                           (copy-sequence (plist-get scoped-v2 :untracked)))
                    #'string<))
             (new-staged
              (sort (nconc kept-staged
                           (copy-sequence (plist-get scoped-v2 :staged)))
                    (lambda (a b)
                      (string< (magit-status--v2-entry-path a)
                               (magit-status--v2-entry-path b)))))
             (new-unstaged
              (sort (nconc kept-unstaged
                           (copy-sequence (plist-get scoped-v2 :unstaged)))
                    (lambda (a b)
                      (string< (magit-status--v2-entry-path a)
                               (magit-status--v2-entry-path b))))))
        (list :oid (plist-get last-v2 :oid)
              :head (plist-get last-v2 :head)
              :upstream (plist-get last-v2 :upstream)
              :ahead (plist-get last-v2 :ahead)
              :behind (plist-get last-v2 :behind)
              :stash-count (plist-get last-v2 :stash-count)
              :untracked-mode (plist-get last-v2 :untracked-mode)
              :ignore-submodules (plist-get last-v2 :ignore-submodules)
              :complete t
              :untracked new-untracked
              :staged new-staged
              :unstaged new-unstaged)))))

(defun magit-status--update-last-v2-files (v2)
  "Update `magit--status-last-v2' file lists while preserving branch metadata."
  (let ((prev magit--status-last-v2))
    (setq magit--status-last-v2
          (list :oid (or (plist-get v2 :oid) (plist-get prev :oid))
                :head (or (plist-get v2 :head) (plist-get prev :head))
                :upstream (or (plist-get v2 :upstream) (plist-get prev :upstream))
                :ahead (or (plist-get v2 :ahead) (plist-get prev :ahead))
                :behind (or (plist-get v2 :behind) (plist-get prev :behind))
                :stash-count (or (plist-get prev :stash-count)
                                 (plist-get v2 :stash-count))
                :untracked-mode (plist-get v2 :untracked-mode)
                :ignore-submodules (plist-get v2 :ignore-submodules)
                :complete (plist-get v2 :complete)
                :untracked (plist-get v2 :untracked)
                :staged (plist-get v2 :staged)
                :unstaged (plist-get v2 :unstaged)))))

(defun magit-status--prefetch-incremental (untracked-mode)
  "Run lock-free porcelain=v2 and visible file diffs in one parallel wave.
When `magit--incremental-stage-files' specifies a bounded list of
changed paths and `magit--status-last-v2' is complete, query only
those paths in O(1) time and patch the cached snapshot in place."
  (when (and (not (magit-bare-repo-p))
             (magit-git-version>= "2.15.0"))
    (let* ((info magit--status-repo-info)
           (top (nth 1 info))
           (gdir (nth 2 info))
           (pcache magit--status-persistent-cache)
           (ign-sub (seq-find (##string-prefix-p "--ignore-submodules=" %)
                              magit-buffer-diff-args))
           (scoped-files
            (and (magit-status--can-scope-incremental-p
                  magit--status-last-v2 magit--incremental-stage-files
                  untracked-mode ign-sub)
                 magit--incremental-stage-files))
           (sub-scan-mode (and (not scoped-files)
                               (not (file-remote-p default-directory))
                               (magit-status--submodule-scan-mode ign-sub)))
           (sub-stamp (and sub-scan-mode top gdir
                           (let ((gm (magit-status--file-stat
                                      (expand-file-name ".gitmodules" top))))
                             (and gm (list (magit-status--file-stat
                                            (expand-file-name "index" gdir))
                                           gm)))))
           (sub-hit-pair (and sub-stamp
                              (equal sub-stamp
                                     (plist-get pcache :submodules-stamp))
                              (plist-member pcache :submodules-list)))
           (populated-subs
            (and sub-hit-pair
                 (magit-status--populated-submodules top (cadr sub-hit-pair))))
           (use-sub-parallel (and (not scoped-files)
                                  (consp (cdr populated-subs))))
           (status-args (magit-status--porcelain-v2-args
                         untracked-mode
                         (if use-sub-parallel "--ignore-submodules=dirty" ign-sub)
                         nil nil scoped-files))
           (no-lock-gargs (cons "--no-optional-locks"
                                magit-git-global-arguments))
           (no-lit (remove "--literal-pathspecs" magit-git-global-arguments))
           (ita-arg (unless (seq-some (##string-prefix-p "-C" %)
                                      magit-buffer-diff-args)
                      "--ita-visible-in-index"))
           (specs (nconc (list (list 'status status-args no-lock-gargs))
                         (and use-sub-parallel
                              (magit-status--submodule-scan-specs
                               top populated-subs sub-scan-mode))))
           (final-v2 nil)
           (sub-dirty nil))
      (cond
        ((magit-diff--use-lazy-file-diffs-p)
         (when (and magit-section-preserve-visibility
                    magit-section-visibility-cache)
           (pcase-dolist (`(,ident . ,vis) magit-section-visibility-cache)
             (when (eq vis 'show)
               (pcase ident
                 (`((file . ,file) (,stype) (status))
                  (when (memq stype '(unstaged staged))
                    (let ((args (flatten-tree
                                 (list "diff"
                                       (and (eq stype 'staged) "--cached")
                                       ita-arg magit-buffer-diff-args
                                       "--no-prefix" "--" file))))
                      (push (list (cons 'git-insert args) args no-lit)
                            specs)))))))))
        (t
         (let ((gargs (if (any (##string-prefix-p "--color-moved" %)
                               magit-buffer-diff-args)
                          (append magit-diff--reset-non-color-moved no-lit)
                        no-lit)))
           (let ((uargs (magit-diff--build-diff-args
                         "diff"
                         (flatten-tree (list magit-buffer-diff-args "--no-prefix"
                                             "--" magit-buffer-diff-files))))
                 (sargs (magit-diff--build-diff-args
                         "diff"
                         (flatten-tree (list "--cached" magit-buffer-diff-args
                                             "--no-prefix" "--"
                                             magit-buffer-diff-files)))))
             (push (list (cons 'git-insert uargs) uargs gargs) specs)
             (push (list (cons 'git-insert sargs) sargs gargs) specs)))))
      (let ((raw-status nil))
        (pcase-dolist (`(,key ,exit . ,out)
                       (magit--run-git-parallel
                        specs (magit-status--submodule-parallel-jobs)))
          (cond
            ((eq key 'status)
             (when (zerop exit)
               (setq raw-status out)))
            ((and (consp key) (eq (car key) 'sub-scan))
             (when (zerop exit)
               (when-let ((d (magit-status--parse-sub-dirty out)))
                 (push (cons (cdr key) d) sub-dirty))))
            ((and (consp key) (eq (car key) 'git-insert) (zerop exit))
             (magit--refresh-cache-put
              (list default-directory 'magit-git-insert (cdr key))
              (cons exit out)))))
        (when raw-status
          (let ((parsed (magit-status--parse-porcelain-v2
                         raw-status untracked-mode ign-sub)))
            (cond
              (scoped-files
               (if-let ((merged (magit-status--merge-scoped-v2
                                 magit--status-last-v2 parsed scoped-files)))
                   (progn
                     (setq final-v2 merged
                           magit--status-last-v2 merged)
                     (magit--refresh-cache-put
                      (list default-directory 'magit-porcelain-v2)
                      merged))
                 ;; Fallback: scoped result detected rename/conflict
                 (let* ((full-args (magit-status--porcelain-v2-args
                                    untracked-mode ign-sub nil))
                        (full-res (car (magit--run-git-parallel
                                        (list (list 'status full-args
                                                    no-lock-gargs))))))
                   (when (and full-res (zerop (cadr full-res)))
                     (let ((full-v2 (magit-status--parse-porcelain-v2
                                     (cddr full-res) untracked-mode ign-sub)))
                       (setq final-v2 full-v2)
                       (magit-status--update-last-v2-files full-v2)
                       (magit--refresh-cache-put
                        (list default-directory 'magit-porcelain-v2)
                        full-v2))))))
              (use-sub-parallel
               (let ((merged (magit-status--merge-submodule-dirty
                              parsed sub-dirty ign-sub t)))
                 (setq final-v2 merged)
                 (magit-status--update-last-v2-files merged)
                 (magit--refresh-cache-put
                  (list default-directory 'magit-porcelain-v2)
                  merged)))
              (t
               (setq final-v2 parsed)
               (magit-status--update-last-v2-files parsed)
               (magit--refresh-cache-put
                (list default-directory 'magit-porcelain-v2)
                parsed))))))
      ;; Prefetch any uncached eager diffs (e.g. `diff.submodule=log' commits)
      ;; in parallel so rendering executes 0 serial sync `git diff' calls.
      (when (and final-v2 (magit-diff--use-lazy-file-diffs-p))
        (let ((extra-specs
               (seq-filter
                (lambda (spec)
                  (and (consp (car spec))
                       (eq (caar spec) 'git-insert)
                       (eq (magit--refresh-cache-get
                            (list default-directory 'magit-git-insert (cdar spec))
                            'magit--prefetch-miss)
                           'magit--prefetch-miss)))
                (magit-status--prefetch-file-diff-specs final-v2))))
          (when extra-specs
            (pcase-dolist (`(,key ,exit . ,out)
                           (magit--run-git-parallel
                            extra-specs (magit-status--submodule-parallel-jobs)))
              (when (and (consp key) (eq (car key) 'git-insert) (zerop exit))
                (magit--refresh-cache-put
                 (list default-directory 'magit-git-insert (cdr key))
                 (cons exit out))))))))))

(defun magit-status--refresh-file-sections-incrementally ()
  "Refresh only `untracked', `unstaged', and `staged' sections in place.
Return non-nil if the incremental refresh succeeded, or nil to
fall back to a full `magit-refresh-buffer'."
  (and-let* ((_(not magit-this-error))
             (_(not magit--refresh-needed))
             (_(and magit-root-section
                    (eq (oref magit-root-section type) 'status)))
             (file-fns (magit-status--contiguous-file-inserters))
             (children (oref magit-root-section children)))
    (let ((before nil)
          (old-file-secs nil)
          (after nil)
          (state 'before)
          (ok t))
      (dolist (child children)
        (let ((type (oref child type)))
          (cond
            ((memq type magit-status--blocking-section-types)
             (setq ok nil))
            ((memq type magit-status--file-section-types)
             (pcase state
               ('before (setq state 'in) (push child old-file-secs))
               ('in     (push child old-file-secs))
               ('after  (setq ok nil))))
            (t
             (pcase state
               ('before (push child before))
               ('in     (setq state 'after) (push child after))
               ('after  (push child after)))))))
      (when (and ok old-file-secs)
        (magit-status--cancel-async)
        (setq before (nreverse before)
              old-file-secs (nreverse old-file-secs)
              after (nreverse after))
        (let* ((magit--refreshing-buffer-p t)
               (magit--refresh-start-time (current-time))
               (magit--refresh-cache
                (or magit--refresh-cache (list (cons 0 0))))
               (own-stderr (not magit--refresh-stderr-file))
               (magit--refresh-stderr-file
                (or magit--refresh-stderr-file (list nil)))
               (magit--incremental-untracked-mode
                (or magit--status-last-untracked-mode
                    (magit-status--untracked-mode)))
               (positions (magit--refresh-buffer-get-positions))
               (del-beg (marker-position (oref (car old-file-secs) start)))
               (del-end (marker-position (oref (car (last old-file-secs)) end))))
          (magit-status--seed-repo-info)
          (magit-status--prefetch-incremental magit--incremental-untracked-mode)
          (unwind-protect
              (progn
                (deactivate-mark)
                (setq magit-section-pre-command-section nil)
                (mapc #'delete-overlay magit-section-highlight-overlays)
                (mapc #'delete-overlay magit-section-selection-overlays)
                (mapc #'delete-overlay magit-section--region-overlays)
                (setq magit-section-highlight-overlays nil)
                (setq magit-section-selection-overlays nil)
                (setq magit-section--region-overlays nil)
                (setq magit-section-highlighted-sections nil)
                (setq magit-section-focused-sections nil)
                (setq magit--ellipses-sections nil)
                (setq magit-section--opened-sections nil)
                (dolist (old old-file-secs)
                  (magit-map-sections
                   (lambda (s)
                     (when (markerp (oref s start))
                       (set-marker (oref s start) nil))
                     (when (markerp (oref s content))
                       (set-marker (oref s content) nil))
                     (when (markerp (oref s end))
                       (set-marker (oref s end) nil)))
                   old))
                (let ((inhibit-read-only t)
                      (magit-insert-section--parent magit-root-section)
                      (magit-insert-section--oldroot nil)
                      (magit-section-inhibit-markers nil)
                      (magit-section-insert-in-reverse nil)
                      (new-file-secs nil))
                  (delete-region del-beg del-end)
                  (goto-char del-beg)
                  (oset magit-root-section children nil)
                  (set-marker-insertion-type (oref magit-root-section end) t)
                  (unwind-protect
                      (progn
                        (dolist (fn file-fns)
                          (funcall fn))
                        (setq new-file-secs (oref magit-root-section children)))
                    (set-marker-insertion-type (oref magit-root-section end) nil)
                    (oset magit-root-section children
                          (append before new-file-secs after)))
                  (let ((magit-section-cache-visibility nil))
                    (dolist (sec new-file-secs)
                      (if (oref sec hidden)
                          (magit-section-hide sec)
                        (magit-section-show sec)))))
                (magit--refresh-buffer-set-positions positions)
                (run-hooks 'magit-refresh-buffer-hook)
                (magit-section-update-highlight)
                (when-let ((_(bound-and-true-p hi-lock-mode))
                           (fn (hi-lock-revert-buffer-rehighlight)))
                  (funcall fn))
                (set-buffer-modified-p nil)
                (push (current-buffer) magit-section--refreshed-buffers)
                t)
            (when (and own-stderr (car magit--refresh-stderr-file))
              (ignore-errors
                (delete-file (car magit--refresh-stderr-file))))))))))

(defun magit-status--get-file-position ()
  (and-let* ((_ magit-status-goto-file-position)
             (file (magit-file-relative-name)))
    (save-excursion
      (widen)
      (list file (line-number-at-pos) (current-column)))))

(defun magit-status--goto-file-position (file line column)
  (pcase-let ((`(,upos ,uloc)
               (magit-diff--locate-file-position file line column 'unstaged))
              (`(,spos ,sloc)
               (magit-diff--locate-file-position file line column 'staged)))
    (cond ((eq uloc 'line) (goto-char upos))
          ((eq sloc 'line) (goto-char spos))
          ((eq uloc 'hunk) (goto-char upos))
          ((eq sloc 'hunk) (goto-char spos))
          (upos            (goto-char upos))
          (spos            (goto-char spos)))
    (and (or upos spos)
         (progn (magit-section-reveal (magit-current-section))
                t))))

(defun magit-status-goto-initial-section ()
  "Jump to the section specified by `magit-status-initial-section'."
  (when-let ((section
              (seq-some (lambda (initial)
                          (if (integerp initial)
                              (nth (1- initial)
                                   (magit-section-siblings
                                    (magit-current-section) 'next))
                            (magit-get-section initial)))
                        magit-status-initial-section)))
    (goto-char (oref section start))
    (when-let ((vis (cdr (assq 'magit-status-initial-section
                               magit-section-initial-visibility-alist))))
      (if (eq vis 'hide)
          (magit-section-hide section)
        (magit-section-show section)))))

(defun magit-status-maybe-update-revision-buffer (&optional _)
  "When moving in the status buffer, update the revision buffer.
If there is no revision buffer in the same frame, then do nothing.
See also info node `(magit)Section Movement'."
  (when (derived-mode-p 'magit-status-mode)
    (magit--maybe-update-revision-buffer)))

(defun magit-status-maybe-update-stash-buffer (&optional _)
  "When moving in the status buffer, update the stash buffer.
If there is no stash buffer in the same frame, then do nothing.
See also info node `(magit)Section Movement'."
  (when (derived-mode-p 'magit-status-mode)
    (magit--maybe-update-stash-buffer)))

(defun magit-status-maybe-update-blob-buffer (&optional _)
  "When moving in the status buffer, update the blob buffer.
If there is no blob buffer in the same frame, then do nothing.
See also info node `(magit)Section Movement'."
  (when (derived-mode-p 'magit-status-mode)
    (magit--maybe-update-blob-buffer)))

;;; Sections
;;;; Special Headers

(defun magit-insert-status-headers ()
  "Insert header sections appropriate for `magit-status-mode' buffers.
The sections are inserted by running the functions on the hook
`magit-status-headers-hook'."
  (if (magit-rev-verify "HEAD")
      (magit-insert-headers 'magit-status-headers-hook)
    (insert "In the beginning there was darkness\n\n")))

(defvar-keymap magit-error-section-map
  :doc "Keymap for `error' sections."
  "<remap> <magit-visit-thing>" #'magit-process-buffer
  "<1>" (magit-menu-item "Visit process output" #'magit-process-buffer))

(defun magit-insert-error-header ()
  "Insert the message about the Git error that just occurred.

This function is only aware of the last error that occur when Git
was run for side-effects.  If, for example, an error occurs while
generating a diff, then that error won't be inserted.  Refreshing
the status buffer causes this section to disappear again."
  (when magit-this-error
    (magit-insert-section (error 'git)
      (insert (propertize (format "%-10s" "GitError! ")
                          'font-lock-face 'magit-section-heading))
      (insert (propertize magit-this-error 'font-lock-face 'error))
      (when magit-show-process-buffer-hint
        (insert (substitute-command-keys
                 "  [Type \\[magit-process-buffer] for details]")))
      (insert ?\n))
    (setq magit-this-error nil)))

(defun magit-insert-diff-filter-header ()
  "Insert a header line showing the effective diff filters.

If any diff filters are in effect in the status buffer, they are
shown on a line beginning with \"Filter! ...\" as a reminder, so you
won't end up wondering why certain changes, which you expect to be
displayed, are not actually displayed.

Filters either come from arguments, which can be changed using \
\\<magit-status-mode-map>\\[magit-diff-refresh],
or from Git variables, which are configured outside of Magit.

If you do not want this reminder to be shown, remove it like so:

  (remove-hook \\='magit-status-headers-hook
               \\='magit-insert-diff-filter-header)"
  (let ((ignore-modules (magit-ignore-submodules-p)))
    (when (or ignore-modules
              magit-buffer-diff-files)
      (magit-insert-section (diff-filter)
        (insert (propertize (format "%-10s" "Filter! ")
                            'font-lock-face 'magit-section-heading))
        (when ignore-modules
          (insert ignore-modules)
          (when magit-buffer-diff-files
            (insert " -- ")))
        (when magit-buffer-diff-files
          (insert (string-join magit-buffer-diff-files " ")))
        (insert (substitute-command-keys " \
[\\[magit-diff-refresh] to change, \\[magit-describe-section] for help]\n"))))))

;;;; Reference Headers

(defun magit-insert-head-branch-header (&optional branch)
  "Insert a header line about the current branch.
If `HEAD' is detached, then insert information about that commit
instead.  The optional BRANCH argument is for internal use only."
  (let ((output (magit-rev-format "%h %s" (or branch "HEAD"))))
    (string-match "^\\([^ ]+\\) \\(.*\\)" output)
    (magit-bind-match-strings (commit summary) output
      (when (equal summary "")
        (setq summary "(no commit message)"))
      (if-let ((branch (or branch (magit-get-current-branch))))
          (magit-insert-section (branch branch)
            (insert (format "%-10s" "Head: "))
            (when magit-status-show-hashes-in-headers
              (insert (propertize commit 'font-lock-face 'magit-hash) ?\s))
            (insert (propertize branch 'font-lock-face 'magit-branch-local))
            (insert ?\s)
            (insert (magit-log--wash-summary summary))
            (insert ?\n))
        (magit-insert-section (commit commit)
          (insert (format "%-10s" "Head: "))
          (insert (propertize commit 'font-lock-face 'magit-hash))
          (insert ?\s)
          (insert (magit-log--wash-summary summary))
          (insert ?\n))))))

(defun magit-insert-upstream-branch-header (&optional branch upstream keyword)
  "Insert a header line about the upstream of the current branch.
If no branch is checked out, then insert nothing.  The optional
arguments are for internal use only."
  (when-let ((branch (or branch (magit-get-current-branch))))
    (let ((remote (magit-get "branch" branch "remote"))
          (merge  (magit-get "branch" branch "merge"))
          (rebase (magit-get "branch" branch "rebase")))
      (when (or remote merge)
        (unless upstream
          (setq upstream (magit-get-upstream-branch branch)))
        (magit-insert-section (branch upstream)
          (pcase rebase
            ("true")
            ("false" (setq rebase nil))
            (_       (setq rebase (magit-get-boolean "pull.rebase"))))
          (insert (format "%-10s" (or keyword (if rebase "Rebase: " "Merge: "))))
          (insert
           (cond
             (upstream
              (if magit-status-show-hashes-in-headers
                  (let* ((line (magit-rev-format "%h%x00%s" upstream))
                         (sep  (and line (string-search "\0" line)))
                         (hash (if sep (substring line 0 sep) (or line "")))
                         (msg  (if (and sep (< (1+ sep) (length line)))
                                   (substring line (1+ sep))
                                 "(no commit message)")))
                    (concat (propertize hash 'font-lock-face 'magit-hash)
                            " " upstream " "
                            (magit-log--wash-summary msg)))
                (concat upstream " "
                        (magit-log--wash-summary
                         (or (magit-rev-format "%s" upstream)
                             "(no commit message)")))))
             ((magit--unnamed-upstream-p remote merge)
              (concat (propertize merge  'font-lock-face 'magit-branch-remote)
                      " from "
                      (propertize remote 'font-lock-face 'bold)))
             ((magit--valid-upstream-p remote merge)
              (if (equal remote ".")
                  (concat
                   (propertize merge 'font-lock-face 'magit-branch-local) " "
                   (propertize "does not exist"
                               'font-lock-face 'magit-branch-warning))
                (format
                 "%s %s %s"
                 (propertize merge 'font-lock-face 'magit-branch-remote)
                 (propertize "does not exist on"
                             'font-lock-face 'magit-branch-warning)
                 (propertize remote 'font-lock-face 'magit-branch-remote))))
             ((propertize "invalid upstream configuration"
                          'font-lock-face 'magit-branch-warning))))
          (insert ?\n))))))

(defun magit-insert-push-branch-header ()
  "Insert a header line about the branch the current branch is pushed to."
  (when-let* ((branch (magit-get-current-branch))
              (target (magit-get-push-branch branch)))
    (magit-insert-section (branch target)
      (insert (format "%-10s" "Push: "))
      (insert
       (cond-let
         ((magit-rev-verify target)
          (if magit-status-show-hashes-in-headers
              (let* ((line (magit-rev-format "%h%x00%s" target))
                     (sep  (and line (string-search "\0" line)))
                     (hash (if sep (substring line 0 sep) (or line "")))
                     (msg  (if (and sep (< (1+ sep) (length line)))
                               (substring line (1+ sep))
                             "(no commit message)")))
                (concat (propertize hash 'font-lock-face 'magit-hash)
                        " " target " "
                        (magit-log--wash-summary msg)))
            (concat target " "
                    (magit-log--wash-summary
                     (or (magit-rev-format "%s" target)
                         "(no commit message)")))))
         [[remote (magit-get-push-remote branch)]]
         ((magit-remote-p remote)
          (concat target " "
                  (propertize "does not exist"
                              'font-lock-face 'magit-branch-warning)))
         ((concat remote " "
                  (propertize "remote does not exist"
                              'font-lock-face 'magit-branch-warning)))))
      (insert ?\n))))

(defun magit-insert-tags-header ()
  "Insert a header line about the current and/or next tag."
  (let* ((this-tag (magit-get-current-tag nil t))
         (next-tag (magit-get-next-tag nil t))
         (this-cnt (cadr this-tag))
         (next-cnt (cadr next-tag))
         (this-tag (car this-tag))
         (next-tag (car next-tag))
         (both-tags (and this-tag next-tag t)))
    (when (or this-tag next-tag)
      (magit-insert-section (tag (or this-tag next-tag))
        (insert (format "%-10s" (if both-tags "Tags: " "Tag: ")))
        (cl-flet ((insert-count (tag count face)
                    (insert (concat (propertize tag 'font-lock-face 'magit-tag)
                                    (and (> count 0)
                                         (format " (%s)"
                                                 (propertize
                                                  (format "%s" count)
                                                  'font-lock-face face)))))))
          (when this-tag  (insert-count this-tag this-cnt 'magit-branch-local))
          (when both-tags (insert ", "))
          (when next-tag  (insert-count next-tag next-cnt 'magit-tag)))
        (insert ?\n)))))

;;;; Auxiliary Headers

(defun magit-insert-user-header ()
  "Insert a header line about the current user."
  (let ((name  (magit-get "user.name"))
        (email (magit-get "user.email")))
    (when (and name email)
      (magit-insert-section (user name)
        (insert (format "%-10s" "User: "))
        (insert (propertize name 'font-lock-face 'magit-log-author))
        (insert " <" email ">\n")))))

(defun magit-insert-repo-header ()
  "Insert a header line showing the path to the repository top-level."
  (let ((topdir (magit-toplevel)))
    (magit-insert-section (repo topdir)
      (insert (format "%-10s%s\n" "Repo: " (abbreviate-file-name topdir))))))

(defun magit-insert-remote-header ()
  "Insert a header line about the remote of the current branch.

If no remote is configured for the current branch, then fall back
showing the \"origin\" remote, or if that does not exist the first
remote in alphabetic order."
  (when-let* ((name (magit-get-some-remote))
              ;; Under certain configurations it's possible for
              ;; url to be nil, when name is not, see #2858.
              (url (magit-get "remote" name "url")))
    (magit-insert-section (remote name)
      (insert (format "%-10s" "Remote: "))
      (insert (propertize name 'font-lock-face 'magit-branch-remote) ?\s)
      (insert url ?\n))))

;;;; File Sections

(defvar-keymap magit-untracked-section-map
  :doc "Keymap for the `untracked' section."
  "<remap> <magit-delete-thing>" #'magit-discard
  "<remap> <magit-stage-files>"  #'magit-stage
  "<2>" (magit-menu-item "Discard files" #'magit-discard)
  "<1>" (magit-menu-item "Stage files"   #'magit-stage))

(magit-define-section-jumper magit-jump-to-untracked
  "Untracked files" untracked nil magit-insert-untracked-files)

(magit-define-section-jumper magit-jump-to-tracked
  "Tracked files" tracked nil magit-insert-tracked-files)

(magit-define-section-jumper magit-jump-to-ignored
  "Ignored files" ignored nil magit-insert-ignored-files)

(magit-define-section-jumper magit-jump-to-skip-worktree
  "Skip-worktree files" skip-worktree nil magit-insert-skip-worktree-files)

(magit-define-section-jumper magit-jump-to-assume-unchanged
  "Assume-unchanged files" assume-unchanged nil
  magit-insert-assume-unchanged-files)

(defun magit-insert-untracked-files ()
  "Maybe insert a list of untracked files.

List files if `magit-status-show-untracked-files' is non-nil, but also
take the local value of Git variable `status.showUntrackedFiles' into
account.  The local value of the Lisp variable takes precedence over the
local value of the Git variable.  The global value of the Git variable
is always ignored."
  (magit-insert-files 'untracked #'magit-list-untracked-files))

(defun magit-insert-tracked-files ()
  "Insert a list of tracked files.
Honor the buffer's file filter, which can be set using \"D - -\"."
  (magit-insert-files 'tracked #'magit-list-files))

(defun magit-insert-ignored-files ()
  "Insert a list of ignored files.
Honor the buffer's file filter, which can be set using \"D - -\"."
  (magit-insert-files 'ignored (##magit-ignored-files "--directory" %)))

(defun magit-insert-skip-worktree-files ()
  "Insert a list of skip-worktree files.
Honor the buffer's file filter, which can be set using \"D - -\"."
  (magit-insert-files 'skip-worktree #'magit-skip-worktree-files))

(defun magit-insert-assume-unchanged-files ()
  "Insert a list of files that are assumed to be unchanged.
Honor the buffer's file filter, which can be set using \"D - -\"."
  (magit-insert-files 'assume-unchanged #'magit-assume-unchanged-files))

(defun magit-insert-files (type fn)
  (when-let ((files (funcall fn
                             (and magit-buffer-diff-files
                                  (cons "--" magit-buffer-diff-files)))))
    (magit-insert-section section ((eval type) nil t)
      (magit-insert-heading (length files)
        (let ((title (symbol-name type)))
          (format "%c%s files"
                  (capitalize (aref title 0))
                  (substring title 1))))
      (magit-insert-section-body
        (let ((magit-section-insert-in-reverse t)
              (limit magit-status-file-list-limit))
          (while (and files (> limit 0))
            (decf limit)
            (let ((file (pop files)))
              (magit-insert-section (file file)
                (insert (funcall magit-format-file-function
                                 'list file 'magit-filename))
                (insert ?\n))))
          (when files
            (magit-insert-section (info)
              (insert (propertize
                       (format "%s files not listed\n" (length files))
                       'face 'warning)))))
        (insert ?\n)
        (oset section children (nreverse (oref section children)))))))

;;; _
(provide 'magit-status)
;; Local Variables:
;; read-symbol-shorthands: (
;;   ("and$"         . "cond-let--and$")
;;   ("thread$"      . "cond-let--thread$")
;;   ("when$"        . "cond-let--when$")
;;   ("and-let*"     . "cond-let--and-let*")
;;   ("and-let"      . "cond-let--and-let")
;;   ("if-let*"      . "cond-let--if-let*")
;;   ("if-let"       . "cond-let--if-let")
;;   ("when-let*"    . "cond-let--when-let*")
;;   ("when-let"     . "cond-let--when-let")
;;   ("while-let*"   . "cond-let--while-let*")
;;   ("while-let"    . "cond-let--while-let")
;;   ("match-string" . "match-string")
;;   ("match-str"    . "match-string-no-properties"))
;; End:
;;; magit-status.el ends here
