(asdf:defsystem #:asymfind
  :description "Multi-language static analysis toolkit with a declarative pattern DSL"
  :author "jorias"
  :license "MIT"
  :version "0.2"
  :depends-on (#:cl-ppcre #:uiop)
  :pathname "src"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "language-defs")
               (:file "parser-protocol")
               (:file "regex-parser")
               (:file "database")
               (:file "cache")
               (:file "persistence")
               (:file "graph")
               (:file "dot-export")
                (:file "display")
                (:file "api")
                (:file "tui"))
  :in-order-to ((test-op (test-op #:asymfind/tests))))

(asdf:defsystem #:asymfind/tests
  :depends-on (#:asymfind)
  :perform (asdf:test-op (o c)
             (let ((file (asdf:system-relative-pathname :asymfind "tests/tests.lisp")))
               (load file)
               (let ((run (find-symbol "RUN-TESTS" (find-package "ASYMFIND/TESTS"))))
                 (when run (funcall run))))))
