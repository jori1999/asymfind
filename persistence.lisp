(in-package #:asymfind/persistence)

(defun database->plist (db)
  (let ((symbols '())
        (calls   '())
        (deps    '()))
    (maphash (lambda (k v)
               (declare (ignore k))
               (push (list (asymfind/parser-protocol:source-symbol-name     v)
                           (asymfind/parser-protocol:source-symbol-kind     v)
                           (asymfind/parser-protocol:source-symbol-file     v)
                           (asymfind/parser-protocol:source-symbol-line     v)
                           (asymfind/parser-protocol:source-symbol-language v))
                     symbols))
             (asymfind/database:database-symbols db))
    (maphash (lambda (k v) (push (cons k v) calls))
             (asymfind/database:database-calls db))
    (maphash (lambda (k v) (push (cons k v) deps))
             (asymfind/database:database-dependencies db))
    (list :symbols symbols :calls calls :dependencies deps)))

(defun plist->database (plist)
  (let ((db (asymfind/database:make-database)))
    (dolist (s (getf plist :symbols))
      (destructuring-bind (name kind file line language) s
        (asymfind/database:db-add-symbol
         db
         (asymfind/parser-protocol:make-source-symbol
          :name name :kind kind :file file
          :line line :language language))))
    (dolist (c (getf plist :calls))
      (destructuring-bind (caller . callees) c
        (dolist (callee callees)
          (asymfind/database:db-add-call db caller callee))))
    (dolist (d (getf plist :dependencies))
      (destructuring-bind (src . targets) d
        (dolist (tgt targets)
          (asymfind/database:db-add-dependency db src tgt))))
    db))

(defun save-database (db path)
  (restart-case
      (handler-case
          (with-open-file (f path :direction :output
                               :if-exists :supersede)
            (let ((plist (database->plist db)))
              (with-standard-io-syntax
                (let ((*print-readably* t)
                      (*print-circle*   nil))
                  (prin1 plist f))))
            (values t))
        (error (e)
          (error 'asymfind/conditions:database-persistence-error
                 :offending-file path
                 :inner-error    e)))
    (skip ()
      :report "Skip saving the database."
      nil)))

(defun load-database (path)
  (restart-case
      (handler-case
          (with-open-file (f path :direction :input)
            (let ((data (with-standard-io-syntax (read f))))
              (plist->database data)))
        (error (e)
          (error 'asymfind/conditions:database-persistence-error
                 :offending-file path
                 :inner-error    e)))
    (use-value (v)
      :report "Supply a replacement database."
      v)
    (skip ()
      :report "Return a fresh empty database."
      (asymfind/database:make-database))))
