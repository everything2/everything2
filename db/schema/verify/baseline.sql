-- Verify everything:baseline on mysql

SELECT node_id, type_nodetype, title, author_user, createtime FROM node WHERE FALSE;
SELECT nodetype_id, sqltable, extends_nodetype FROM nodetype WHERE FALSE;
SELECT document_id, doctext FROM document WHERE FALSE;
SELECT setting_id, vars FROM setting WHERE FALSE;
SELECT user_id FROM user WHERE FALSE;
SELECT from_node, to_node, linktype FROM links WHERE FALSE;
