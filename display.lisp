(in-package #:asymfind/display)

(defvar *skip-dirs*
  '("node_modules" "__pycache__" ".git" ".hg" ".svn"
    "target" "build" "dist" ".cask" "bin" "obj" ".lake"
    "_build" "deps" ".stack-work" ".slime" ".quicklisp")
  "Directory names that SEARCH-REGEX and SCAN-PROJECT skip.")

;; ── ASCII call graph ───────────────────────────────────────────────────

(defun show-call-graph (&key (db (asymfind/api:current-database))
                         caller-file)
  (let* ((db-calls (asymfind/database:database-calls db))
         (edges '()))
    (maphash (lambda (caller callees)
               (dolist (callee callees)
                 (push (list caller callee) edges)))
             db-calls)
    (when caller-file
      (setf edges (remove-if-not (lambda (e)
                                   (search caller-file (first e) :test #'string-equal))
                                 edges)))
    (if (null edges)
        (format t "~&No call edges found.~%")
        (let ((callers (make-hash-table :test #'equal)))
          (dolist (e edges)
            (push (second e) (gethash (first e) callers '())))
          (format t "~&Call graph (~D edges):~%" (length edges))
          (loop for caller being the hash-keys of callers
                  using (hash-value callees)
                do (format t "  ~A~%" caller)
                   (dolist (callee (sort (copy-list callees) #'string<))
                     (format t "    |-> ~A~%" callee)))))))

;; ── ASCII dependency tree ──────────────────────────────────────────────

(defun show-dependencies (&key (db (asymfind/api:current-database))
                           source-file (depth nil))
  (let* ((db-deps (asymfind/database:database-dependencies db))
         (edges '()))
    (maphash (lambda (src targets)
               (dolist (tgt targets)
                 (push (list src tgt) edges)))
             db-deps)
    (when source-file
      (setf edges (remove-if-not (lambda (e)
                                   (search source-file (first e) :test #'string-equal))
                                 edges)))
    (if (null edges)
        (format t "~&No dependencies found.~%")
        (let ((deps (make-hash-table :test #'equal)))
          (dolist (e edges)
            (push (second e) (gethash (first e) deps '())))
          (format t "~&Dependencies (~D edges):~%" (length edges))
          (labels ((print-deps (source indent remaining)
                     (when (or (null depth) (> remaining 0))
                       (dolist (dep (gethash source deps '()))
                         (format t "~&~A|-> ~A" (make-string indent :initial-element #\space) dep)
                         (print-deps dep (+ indent 4)
                                     (if depth (1- remaining) remaining))))))
            (loop for src being the hash-keys of deps
                  do (format t "  ~A" src)
                     (print-deps src 4 depth)))))))

;; ── Content regex search ───────────────────────────────────────────────

(defun search-regex (pattern &key (dir nil) (case-insensitive t))
  (let* ((flags (if case-insensitive '(:case-insensitive-mode t) '()))
         (scanner (apply #'cl-ppcre:create-scanner pattern flags))
         (results '()))
    (labels ((walk (d)
               (dolist (entry (sort (uiop:directory-files d) #'string< :key #'namestring))
                 (let ((ext (pathname-type entry)))
                   (when (asymfind/language-defs:extension->language ext)
                     (handler-case
                         (with-open-file (f entry :direction :input :external-format :utf-8)
                           (loop for line-num from 1
                                 for line = (read-line f nil nil)
                                 while line
                                 when (cl-ppcre:scan scanner line)
                                   do (push (list (namestring entry) line-num line) results)))
                       (error ())))))
               (dolist (sub (sort (uiop:subdirectories d) #'string< :key #'namestring))
                 (let ((name (file-namestring sub)))
                   (unless (or (string= name "")
                               (char= #\. (char name 0))
                (member name *skip-dirs* :test #'string=))
                     (walk sub))))))
      (let ((target (or dir (ignore-errors (namestring (truename "."))))))
        (if (null target)
            (format t "~&No directory specified and could not determine current directory.~%")
            (progn
              (format t "~&Searching ~A for ~A...~%" target pattern)
              (walk (truename target))
              (setf results (nreverse results))
              (if (null results)
                  (format t "~&No matches.~%")
                  (progn
                    (format t "~&~D match~:P:~%" (length results))
                    (dolist (r results)
                      (destructuring-bind (path line text) r
                        (format t "  ~A:~D: ~A~%" path line (string-trim '(#\Newline #\Return) text))))))))))
    results))

;; ── Symbol summary ─────────────────────────────────────────────────────

(defun symbol-summary (&key (db (asymfind/api:current-database)))
  (let ((syms (asymfind/database:db-symbols db)))
    (format t "~&Symbol database: ~D symbols~%" (length syms))
    (dolist (s (sort (copy-list syms) #'string<
                     :key #'asymfind/parser-protocol:source-symbol-name))
      (format t "  ~A ~A at ~A:~D~%"
              (string-upcase (symbol-name (asymfind/parser-protocol:source-symbol-kind s)))
              (asymfind/parser-protocol:source-symbol-name s)
              (asymfind/parser-protocol:source-symbol-file s)
              (asymfind/parser-protocol:source-symbol-line s)))))
