(in-package #:asymfind/tui)

(defun print-banner ()
  (format t "~&~%")
  (format t "~&  +----------------------------------------------+~%")
  (format t "~&  |   asymfind  —  symbol analysis toolkit       |~%")
  (format t "~&  +----------------------------------------------+~%")
  (format t "~&"))

(defun print-menu ()
  (format t "~&  --- Actions ---~%")
  (format t "~&   1. Scan a project directory~%")
  (format t "~&   2. Print symbol database~%")
  (format t "~&   3. Search symbols by name~%")
  (format t "~&   4. Show call graph~%")
  (format t "~&   5. Show dependencies~%")
  (format t "~&   6. Regex content search~%")
  (format t "~&   7. Export call graph as DOT~%")
  (format t "~&   8. Export dependency graph as DOT~%")
  (format t "~&   9. Save database~%")
  (format t "~&   a. Load database~%")
  (format t "~&   r. Reset database~%")
  (format t "~&   l. List languages~%")
  (format t "~&   q. Quit~%"))

(defun read-choice ()
  (format t "~&  > ")
  (force-output)
  (string-trim '(#\space #\tab #\newline #\return) (read-line *standard-input* nil "")))

(defun read-string (prompt)
  (format t "~&  ~A: " prompt)
  (force-output)
  (string-trim '(#\space #\tab #\newline #\return) (read-line *standard-input* nil "")))

(defun handle-scan ()
  (let ((dir (read-string "Project directory")))
    (if (string= dir "")
        (format t "~&  No directory entered.~%")
        (handler-case
            (asymfind/api:scan-project dir)
          (error (e) (format t "~&  Error: ~A~%" e))))))

(defun handle-list ()
  (asymfind/api:print-symbols))

(defun handle-search ()
  (let ((name (read-string "Symbol name")))
    (unless (string= name "")
      (let ((syms (asymfind/api:lookup-symbol name)))
        (if syms
            (dolist (s syms)
              (format t "~&  ~A ~A:~D (~A)~%"
                      (asymfind/parser-protocol:source-symbol-name s)
                      (asymfind/parser-protocol:source-symbol-file s)
                      (asymfind/parser-protocol:source-symbol-line s)
                      (asymfind/parser-protocol:source-symbol-kind s)))
            (format t "~&  No symbol found: ~A~%" name))))))

(defun handle-call-graph ()
  (asymfind/display:show-call-graph))

(defun handle-deps ()
  (asymfind/display:show-dependencies))

(defun handle-regex ()
  (let ((pat (read-string "Regex pattern")))
    (unless (string= pat "")
      (asymfind/display:search-regex pat))))

(defun handle-dot-call ()
  (let ((path (read-string "Output path (empty for stdout)")))
    (asymfind/api:export-dot :call :output (unless (string= path "") path))))

(defun handle-dot-dep ()
  (let ((path (read-string "Output path (empty for stdout)")))
    (asymfind/api:export-dot :dependency :output (unless (string= path "") path))))

(defun handle-save ()
  (let ((path (read-string "Save path")))
    (unless (string= path "")
      (handler-case
          (asymfind/api:save-database path)
        (error (e) (format t "~&  Error: ~A~%" e))))))

(defun handle-load ()
  (let ((path (read-string "Load path")))
    (unless (string= path "")
      (handler-case
          (asymfind/api:load-database path)
        (error (e) (format t "~&  Error: ~A~%" e))))))

(defun handle-reset ()
  (asymfind/api:reset-database))

(defun handle-lang-list ()
  (format t "~&  Registered languages:~%")
  (dolist (l (asymfind/language-defs:list-languages))
    (format t "    ~A~%" l)))

(defun dispatch-command (cmd)
  (cond
    ((string= cmd "1") (handle-scan) t)
    ((string= cmd "2") (handle-list) t)
    ((string= cmd "3") (handle-search) t)
    ((string= cmd "4") (handle-call-graph) t)
    ((string= cmd "5") (handle-deps) t)
    ((string= cmd "6") (handle-regex) t)
    ((string= cmd "7") (handle-dot-call) t)
    ((string= cmd "8") (handle-dot-dep) t)
    ((string= cmd "9") (handle-save) t)
    ((string= cmd "a") (handle-load) t)
    ((string= cmd "r") (handle-reset) t)
    ((string= cmd "l") (handle-lang-list) t)
    ((string= cmd "q") nil)
    (t (format t "~&  Unknown command: ~A~%" cmd) t)))

(defun interactive ()
  (handler-bind ((serious-condition
                   (lambda (c)
                     (unless (typep c 'error)
                       (format *error-output* "~&Fatal: ~A~%" c)
                       (uiop:quit 1)))))
    (print-banner)
    (asymfind/api:make-fresh-database)
    (format t "~&  Type 'q' to quit.~%")
    (loop
      (print-menu)
      (let ((cmd (read-choice)))
        (unless
            (restart-case
                (handler-bind ((error (lambda (e)
                                       (format t "~&  Error: ~A~%" e)
                                       (invoke-restart 'abort-command))))
                  (dispatch-command cmd))
              (abort-command ()
                :report "Abort command and return to menu."
                t))
          (format t "~&  Goodbye.~%")
          (return)))
      (terpri))
    (values)))

(defun ceae ()
  "Alias for INTERACTIVE, for CEAE compat."
  (interactive))
