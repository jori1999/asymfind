(in-package #:asymfind/api)

(defvar *current-database* nil
  "The active DATABASE instance.  Set by MAKE-FRESH-DATABASE or SCAN-PROJECT.")
(defvar *current-cache* nil
  "The active FILE-CACHE instance for incremental scanning.")
(defvar *current-parser* nil
  "The active REGEX-PARSER instance.")

(defun current-database ()
  (or *current-database*
      (setf *current-database* (asymfind/database:make-database))))

(defun make-fresh-database ()
  (setf *current-database* (asymfind/database:make-database)
        *current-cache*    (asymfind/cache:make-file-cache)
        *current-parser*   (asymfind/regex-parser:make-regex-parser))
  *current-database*)

(defun scan-file (path &key (language nil) (db (current-database))
                                   (cache *current-cache*)
                                   (parser *current-parser*))
  (let* ((truename (truename path))
         (namestr  (namestring truename))
         (lang     (or language
                       (let ((ext (pathname-type truename)))
                         (asymfind/language-defs:extension->language ext))
                       (return-from scan-file 0)))
         (lang-name (asymfind/language-defs:language-name lang)))
    (when (and cache (not (asymfind/cache:cache-needs-rescan-p cache truename)))
      (return-from scan-file 0))
    (handler-case
        (let* ((parser-obj (or parser
                               (setf *current-parser*
                                     (asymfind/regex-parser:make-regex-parser))))
               (symbols (asymfind/parser-protocol:parse-file parser-obj truename lang-name)))
          (when cache
            (asymfind/cache:cache-record-scan cache truename))
          (asymfind/database:db-add-symbols db symbols))
      (error (e)
        (format *error-output* "~&Error scanning ~A: ~A~%" namestr e)
        0))))

(defun scan-project (dir &key (db (current-database))
                                    (cache *current-cache*)
                                    (parser *current-parser*))
  (let* ((dir-path (truename dir))
         (count 0))
    (unless db
      (setf db (make-fresh-database)))
    (unless cache
      (setf *current-cache* (asymfind/cache:make-file-cache)))
    (unless parser
      (setf *current-parser* (asymfind/regex-parser:make-regex-parser)))
    (labels ((collect (d)
               (dolist (entry (sort (uiop:directory-files d) #'string< :key #'namestring))
                 (let ((ext (pathname-type entry)))
                   (when (asymfind/language-defs:extension->language ext)
                     (incf count (scan-file entry :db db :cache cache :parser parser)))))
               (dolist (sub (sort (uiop:subdirectories d) #'string< :key #'namestring))
                 (let ((name (file-namestring sub)))
                   (unless (or (string= "" name)
                               (char= #\. (char name 0))
                               (member name asymfind/display:*skip-dirs* :test #'string=))
                     (collect sub))))))
      (format t "~&Scanning ~A...~%" (namestring dir-path))
      (collect dir-path)
      (format t "~&Found ~D new symbols.  Total: ~D symbols in database.~%"
              count (asymfind/database:db-size db))
      db)))

(defun lookup-symbol (name &key (db (current-database)) kind file)
  (asymfind/database:db-lookup db name :kind kind :file file))

(defun find-callers (name &key (db (current-database)))
  (asymfind/database:db-callers db name))

(defun find-dependencies (file &key (db (current-database)))
  (asymfind/database:db-dependencies db file))

(defun export-dot (type &key (db (current-database)) (output nil))
  (let ((dot (ecase type
               (:call
                (asymfind/dot-export:database->call-dot db))
               (:dependency
                (asymfind/dot-export:database->dependency-dot db)))))
    (if output
        (asymfind/dot-export:write-dot-file dot output)
        (format t "~&~A~%" dot))
    dot))

(defun print-symbols (&key (db (current-database)) (kind nil))
  (let ((syms (if kind
                  (asymfind/database:db-symbols-by-kind db kind)
                  (asymfind/database:db-symbols db))))
    (format t "~&Symbols (~D):~%" (length syms))
    (dolist (s (sort (copy-list syms) #'string< :key #'asymfind/parser-protocol:source-symbol-name))
      (format t "  ~A ~A at ~A:~D~%"
              (string-upcase (symbol-name (asymfind/parser-protocol:source-symbol-kind s)))
              (asymfind/parser-protocol:source-symbol-name s)
              (asymfind/parser-protocol:source-symbol-file s)
              (asymfind/parser-protocol:source-symbol-line s)))))

(defun save-database (path &optional (db (current-database)))
  (asymfind/persistence:save-database db path))

(defun load-database (path)
  (setf *current-database* (asymfind/persistence:load-database path)))

(defun reset-database ()
  "Clear all data from the current database and reset the cache and parser."
  (when *current-database*
    (asymfind/database:db-clear *current-database*))
  (setf *current-cache*  (asymfind/cache:make-file-cache)
        *current-parser* (asymfind/regex-parser:make-regex-parser))
  (format t "~&Database reset.~%")
  (values))

;; ── CLI entry point ───────────────────────────────────────────────────────

(defun usage ()
  (format t "~&Usage: asymfind <command> [options]~%")
  (format t "~&~%Commands:~%")
  (format t "~&  scan <dir>           Scan a project directory~%")
  (format t "~&  symbols [--kind k]   List symbols in the database~%")
  (format t "~&  find <name>          Find symbols by name~%")
  (format t "~&  callers <name>       Show callers of a function~%")
  (format t "~&  deps <file>          Show dependencies of a file~%")
  (format t "~&  dot-call [--out f]   Export call graph as DOT~%")
  (format t "~&  dot-dep [--out f]    Export dependency graph as DOT~%")
  (format t "~&  search <regex>       Search file content by regex~%")
  (format t "~&  save <path>          Save database to file~%")
  (format t "~&  load <path>          Load database from file~%")
  (format t "~&  reset                Clear the current database~%")
  (format t "~&  tui                  Start interactive menu~%")
  (format t "~&  help                 Show this help~%")
  (values))

(defun main ()
  (handler-bind ((serious-condition
                   (lambda (c)
                     (unless (typep c 'error)
                       (format *error-output* "~&Fatal: ~A~%" c)
                       (uiop:quit 1)))))
    (make-fresh-database)
    (let ((args (uiop:command-line-arguments)))
      (if (null args)
          (usage)
          (let ((cmd (string-downcase (first args)))
                (rest (rest args)))
            (handler-case
              (cond
                ((string= cmd "scan")
                 (if rest
                     (scan-project (first rest))
                     (format t "~&Error: scan requires a directory argument.~%")))
                ((string= cmd "symbols")
                 (let ((kind (and (member "--kind" rest :test #'string=)
                                 (intern (string-upcase
                                          (or (second (member "--kind" rest :test #'string=))
                                              ""))
                                         :keyword))))
                   (print-symbols :kind (if (eq kind :||) nil kind))))
                ((string= cmd "find")
                 (if rest
                      (let ((syms (lookup-symbol (first rest))))
                       (if syms
                           (dolist (s syms)
                             (format t "~&  ~A ~A:~D (~A)~%"
                                     (asymfind/parser-protocol:source-symbol-name s)
                                     (asymfind/parser-protocol:source-symbol-file s)
                                     (asymfind/parser-protocol:source-symbol-line s)
                                     (asymfind/parser-protocol:source-symbol-kind s)))
                           (format t "~&No symbol found: ~A~%" (first rest))))
                     (format t "~&Error: find requires a name argument.~%")))
                ((string= cmd "callers")
                 (if rest
                     (let ((callers (find-callers (first rest))))
                       (if callers
                           (progn
                             (format t "~&Callers of ~A:~%" (first rest))
                             (dolist (c callers)
                               (format t "  ~A~%" c)))
                           (format t "~&No callers found for ~A.~%" (first rest))))
                     (format t "~&Error: callers requires a name argument.~%")))
                ((string= cmd "deps")
                 (if rest
                     (let ((deps (find-dependencies (first rest))))
                       (if deps
                           (progn
                             (format t "~&Dependencies of ~A:~%" (first rest))
                             (dolist (d deps)
                               (format t "  ~A~%" d)))
                           (format t "~&No dependencies found for ~A.~%" (first rest))))
                     (format t "~&Error: deps requires a file argument.~%")))
                ((string= cmd "dot-call")
                 (let ((out (second (member "--out" rest :test #'string=))))
                   (export-dot :call :output out)))
                ((string= cmd "dot-dep")
                 (let ((out (second (member "--out" rest :test #'string=))))
                   (export-dot :dependency :output out)))
                ((string= cmd "save")
                 (if rest
                      (save-database (first rest))
                     (format t "~&Error: save requires a path argument.~%")))
                ((string= cmd "reset")
                 (reset-database))
                ((string= cmd "search")
                 (if rest
                     (search-regex (first rest))
                     (format t "~&Error: search requires a regex pattern.~%")))
                ((string= cmd "load")
                 (if rest
                      (load-database (first rest))
                     (format t "~&Error: load requires a path argument.~%")))
                ((string= cmd "tui")
                 (asymfind/tui:interactive))
                ((or (string= cmd "help") (string= cmd "--help"))
                 (usage))
                (t
                 (format t "~&Unknown command: ~A~%" cmd)
                 (usage)))
            (error (e)
               (format t "~&Error: ~A~%" e))))))))
