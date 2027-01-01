-- Verify everything:drop_unused_tables on mysql
-- One row when they're gone. More than one, if any is there, is an error here.

SELECT (SELECT 1 UNION ALL SELECT 1 FROM information_schema.tables
  WHERE table_schema = DATABASE() AND table_name IN ('mysqlproc', 'rating', 'typeversion'));
