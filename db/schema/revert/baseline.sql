-- Revert everything:baseline from mysql
-- It would drop every table, so it doesn't.

SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'The baseline is not reverted: that would drop every table';
