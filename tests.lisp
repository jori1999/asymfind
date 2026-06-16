;;; tests.lisp — test suite for asymfind
;;; Run:  sbcl --load tests/tests.lisp
;;;   or  (asdf:test-system :asymfind)

(require :asdf)
(unless (find-package :asymfind/tests)
  (let ((quicklisp #p"~/quicklisp/setup.lisp"))
    (when (probe-file quicklisp)
      (load quicklisp)))
  (load "asymfind.asd")
  (asdf:load-system :asymfind))

(defpackage #:asymfind/tests
  (:use #:cl #:asymfind/conditions #:asymfind/language-defs
        #:asymfind/parser-protocol #:asymfind/regex-parser
        #:asymfind/database #:asymfind/graph #:asymfind/dot-export
        #:asymfind/api)
  (:export #:run-tests))

(in-package #:asymfind/tests)

(defvar *pass* 0)
(defvar *fail* 0)

(defmacro deftest (name &body body)
  `(progn
     (format t "~&  [test] ~A ... " ',name)
     (finish-output)
     (handler-case
         (progn ,@body
           (incf *pass*)
           (format t "PASS~%"))
       (error (e)
         (incf *fail*)
         (format t "FAIL~%    ~A~%" e)))))

;; ---- Language definitions ----

(deftest find-known-language
  (assert (stringp (language-name (find-language "python")))))

(deftest find-unknown-language-signals
  (handler-case
      (progn (find-language "nonexistent")
             (error "Should have signalled UNKNOWN-LANGUAGE"))
    (unknown-language () t)))

(deftest inheritance-merges-patterns
  (let ((js-pats  (resolve-patterns (find-language "javascript")))
        (ts-pats  (resolve-patterns (find-language "typescript"))))
    (assert (> (length ts-pats) (length js-pats)))))

(deftest extension-lookup
  (let ((lang (extension->language "py")))
    (assert (string= (language-name lang) "python"))))

(deftest cycle-detection-at-definition-time
  (handler-case
      (progn
        (deflanguage "a" (:inherits "b"))
        (deflanguage "b" (:inherits "a"))
        (find-language "a")
        (error "Should have signalled CIRCULAR-INHERITANCE"))
    (circular-inheritance () t)))

;; ---- Parser ----

(deftest parse-simple-python
  (let* ((parser (make-regex-parser))
         (code   (format nil "def foo():~%    pass~%"))
         (syms   (asymfind/parser-protocol:parse-string parser code "python")))
    (assert (= (length syms) 2))        ; function + call
    (assert (string= (source-symbol-name (first syms)) "foo"))
    (assert (eq (source-symbol-kind (first syms)) :function))))

(deftest parse-multiple-symbols
  (let* ((parser (make-regex-parser))
         (code   (format nil "def foo():~%    pass~%def bar():~%    pass~%"))
         (syms   (asymfind/parser-protocol:parse-string parser code "python")))
    ;; 2 functions + 2 calls (foo, bar)
    (assert (= (length syms) 4))))

(deftest parse-call-detection
  (let* ((parser (make-regex-parser))
         (code   (format nil "def foo():~%    bar()~%    baz()~%"))
         (syms   (asymfind/parser-protocol:parse-string parser code "python")))
    (let ((calls (remove-if-not (lambda (s) (eq (source-symbol-kind s) :call)) syms)))
      (assert (= (length calls) 3))
      (assert (member "bar" (mapcar #'source-symbol-name calls) :test #'string=)))))

(deftest parse-import-detection
  (let* ((parser (make-regex-parser))
         (code   (format nil "import os~%import sys~%from datetime import datetime~%"))
         (syms   (asymfind/parser-protocol:parse-string parser code "python")))
    (let ((imports (remove-if-not (lambda (s) (eq (source-symbol-kind s) :import)) syms)))
      (assert (>= (length imports) 3)))))

(deftest parse-unknown-language-returns-nil
  (let* ((parser (make-regex-parser))
         (syms   (asymfind/parser-protocol:parse-string parser "foo" "nonexistent")))
    (assert (null syms))))

;; ---- Database ----

(deftest db-add-and-lookup
  (let ((db (make-database)))
    (db-add-symbol db (make-source-symbol :name "foo" :kind :function
                                          :file "test.py" :line 1 :language "python"))
    (assert (= (db-size db) 1))
    (let ((results (db-lookup db "foo")))
      (assert (= (length results) 1))
      (assert (string= (source-symbol-name (first results)) "foo")))))

(deftest db-deduplication
  (let ((db (make-database)))
    (db-add-symbol db (make-source-symbol :name "foo" :kind :function
                                          :file "test.py" :line 1 :language "python"))
    (db-add-symbol db (make-source-symbol :name "foo" :kind :function
                                          :file "test.py" :line 1 :language "python"))
    (assert (= (db-size db) 1))))

(deftest db-call-edges
  (let ((db (make-database)))
    (db-add-symbol db (make-source-symbol :name "bar" :kind :call
                                          :file "test.py" :line 2 :language "python"))
    (db-add-symbol db (make-source-symbol :name "baz" :kind :call
                                          :file "test.py" :line 3 :language "python"))
    (let ((calls (asymfind/database:database-calls db)))
      (assert (= (hash-table-count calls) 1))
      (let ((callees (gethash "test.py" calls)))
        (assert (member "bar" callees :test #'string=))
        (assert (member "baz" callees :test #'string=))))))

(deftest db-filter-by-kind
  (let ((db (make-database)))
    (db-add-symbol db (make-source-symbol :name "func1" :kind :function
                                          :file "a.py" :line 1 :language "python"))
    (db-add-symbol db (make-source-symbol :name "var1"  :kind :variable
                                          :file "a.py" :line 2 :language "python"))
    (assert (= (length (db-symbols-by-kind db :function)) 1))
    (assert (= (length (db-symbols-by-kind db :variable)) 1))))

;; ---- Graph ----

(deftest build-call-graph-from-db
  (let ((db (make-database)))
    (db-add-call db "caller1" "callee1")
    (db-add-call db "caller1" "callee2")
    (let ((g (build-call-graph db)))
      (assert (= (length (graph-nodes g)) 3))
      (assert (= (length (graph-edges g)) 2)))))

(deftest build-dependency-graph-from-db
  (let ((db (make-database)))
    (db-add-dependency db "main.py" "os")
    (db-add-dependency db "main.py" "sys")
    (let ((g (build-dependency-graph db)))
      (assert (= (length (graph-nodes g)) 3))
      (assert (= (length (graph-edges g)) 2)))))

;; ---- DOT export ----

(deftest dot-export-generates-valid-graphviz
  (let* ((db (make-database))
         (dot (database->call-dot db)))
    (assert (search "digraph" dot))
    (assert (search "}" dot))))

(deftest dot-export-non-empty-graph
  (let* ((db (make-database))
         (dot (progn (db-add-call db "a" "b")
                     (database->call-dot db))))
    (assert (search "a" dot))
    (assert (search "b" dot))
    (assert (search "->" dot))))

;; ---- Persistence round-trip ----

(deftest database-save-load-roundtrip
  (let* ((db     (make-database))
         (tmp    (uiop:tmpize-pathname #P"/tmp/asymfind-test.db")))
    (db-add-symbol db (make-source-symbol :name "foo" :kind :function
                                          :file "test.py" :line 1 :language "python"))
    (db-add-call db "caller" "callee")
    (save-database tmp db)
    (let ((loaded (load-database tmp)))
      (assert (= (asymfind/database:db-size loaded) 1))
      (let ((results (asymfind/database:db-lookup loaded "foo")))
        (assert (= (length results) 1)))
      (let ((callees (asymfind/database:db-calls loaded "caller")))
        (assert (member "callee" callees :test #'string=))))
    (delete-file tmp)))

;; ---- Cache ----

(deftest cache-miss-on-unknown-file
  (let ((cache (asymfind/cache:make-file-cache)))
    (assert (asymfind/cache:cache-needs-rescan-p cache #P"/nonexistent/file.lisp"))))

(deftest cache-hit-after-record
  (let* ((cache (asymfind/cache:make-file-cache))
         (tmp   (uiop:tmpize-pathname #P"/tmp/asymfind-cache-test.txt")))
    (with-open-file (f tmp :direction :output :if-exists :supersede)
      (write-string "hello" f))
    (asymfind/cache:cache-record-scan cache tmp)
    (assert (not (asymfind/cache:cache-needs-rescan-p cache tmp)))
    (delete-file tmp)))

;; ---- API: scan-project / scan-file ----

(deftest api-scan-file-python
  (let* ((tmp (uiop:tmpize-pathname #P"/tmp/asymfind-test-api.py")))
    (with-open-file (f tmp :direction :output :if-exists :supersede)
      (write-string "def hello():\n    pass\n" f))
    (make-fresh-database)
    (scan-file tmp)
    (assert (>= (asymfind/database:db-size *current-database*) 1))
    (delete-file tmp)))

(deftest api-reset-database
  (make-fresh-database)
  (asymfind/database:db-add-symbol *current-database*
    (make-source-symbol :name "foo" :kind :function
                        :file "test.py" :line 1 :language "python"))
  (assert (> (asymfind/database:db-size *current-database*) 0))
  (reset-database)
  (assert (= (asymfind/database:db-size *current-database*) 0)))

(defun run-tests ()
  (format t "~&~%----------------------------------------------~%")
  (format t "  Results: ~D passed, ~D failed~%" *pass* *fail*)
  (format t "----------------------------------------------~%")
  (when (> *fail* 0)
    (uiop:quit 1)))

;; Auto-run when loaded directly (not via asdf:test-system).
(eval-when (:load-toplevel)
  (let ((sys (ignore-errors (asdf:find-system :asymfind/tests nil))))
    (unless (and sys (asdf:component-loaded-p sys))
      (run-tests))))
