-- Deploy everything:drop_unused_tables to mysql
-- Production had these when db/schema was made; dev databases never did.

DROP TABLE IF EXISTS mysqlproc, rating, typeversion;
