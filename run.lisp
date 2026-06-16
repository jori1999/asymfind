;;; asymfind — Multi-language static analysis toolkit
;;;
;;; Usage:
;;;   sbcl --load run.lisp scan <dir>
;;;   sbcl --load run.lisp symbols [--kind k]
;;;   sbcl --load run.lisp find <name>
;;;   sbcl --load run.lisp callers <name>
;;;   sbcl --load run.lisp deps <file>
;;;   sbcl --load run.lisp search <regex>
;;;   sbcl --load run.lisp dot-call [--out file.dot]
;;;   sbcl --load run.lisp dot-dep  [--out file.dot]
;;;   sbcl --load run.lisp save <file>
;;;   sbcl --load run.lisp load <file>
;;;   sbcl --load run.lisp tui
;;;   sbcl --load run.lisp help
;;;
;;; See README.md for full documentation.

(require :asdf)
(let ((quicklisp #p"~/quicklisp/setup.lisp"))
  (when (probe-file quicklisp)
    (load quicklisp)))
(load "asymfind.asd")
(asdf:load-system :asymfind :force t)
(asymfind/api:make-fresh-database)
(asymfind/api:main)
