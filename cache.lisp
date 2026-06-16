(in-package #:asymfind/cache)

(defstruct (file-cache (:constructor %make-file-cache))
  (entries (make-hash-table :test #'equal) :type hash-table))

(defun make-file-cache ()
  (%make-file-cache))

(defun cache-needs-rescan-p (cache path)
  (let* ((namestr (namestring path))
         (entry   (gethash namestr (file-cache-entries cache))))
    (if (null entry)
        t
        (destructuring-bind (saved-mtime saved-size) entry
          (handler-case
              (let* ((truename (truename path))
                     (current-mtime (file-write-date truename))
                     (current-size  (with-open-file (f truename :element-type '(unsigned-byte 8))
                                      (file-length f))))
                (or (not (= current-mtime saved-mtime))
                    (not (= current-size saved-size))))
            (error () t))))))

(defun cache-record-scan (cache path)
  (handler-case
      (let* ((truename (truename path))
             (mtime (file-write-date truename))
             (size  (with-open-file (f truename :element-type '(unsigned-byte 8))
                      (file-length f))))
        (setf (gethash (namestring path) (file-cache-entries cache))
              (list mtime size)))
    (error ()
      nil)))

(defun cache-invalidate (cache &optional path)
  (if path
      (remhash (namestring path) (file-cache-entries cache))
      (clrhash (file-cache-entries cache))))

(defun cache-save (cache path)
  (restart-case
      (handler-case
          (with-open-file (f path :direction :output
                               :if-exists :supersede)
            (let ((data '()))
              (maphash (lambda (k v) (push (cons k v) data))
                       (file-cache-entries cache))
              (with-standard-io-syntax
                (let ((*print-readably* t)
                      (*print-circle*   nil))
                  (prin1 data f))))
            (values t))
        (error (e)
          (error 'asymfind/conditions:database-persistence-error
                 :offending-file path
                 :inner-error    e)))
    (skip ()
      :report "Skip saving the cache."
      nil)))

(defun cache-load (cache path)
  (restart-case
      (handler-case
          (progn
            (clrhash (file-cache-entries cache))
            (with-open-file (f path :direction :input)
              (let ((data (with-standard-io-syntax (read f))))
                (dolist (pair data)
                  (setf (gethash (car pair) (file-cache-entries cache))
                        (cdr pair)))))
            (values t))
        (error (e)
          (error 'asymfind/conditions:database-persistence-error
                 :offending-file path
                 :inner-error    e)))
    (skip ()
      :report "Skip loading the cache (treat as empty)."
      nil)
    (use-value (v)
      :report "Supply a replacement cache."
      v)))
