-- Revert everything:drop_unused_tables from mysql

CREATE TABLE mysqlproc (
  mysqlproc_id int NOT NULL DEFAULT '0',
  parameters mediumtext,
  PRIMARY KEY (mysqlproc_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE rating (
  rating_id int NOT NULL AUTO_INCREMENT,
  rated_node int NOT NULL DEFAULT '0',
  points int NOT NULL DEFAULT '0',
  PRIMARY KEY (rating_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE typeversion (
  typeversion_id int NOT NULL DEFAULT '0',
  version int NOT NULL DEFAULT '0',
  PRIMARY KEY (typeversion_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;
