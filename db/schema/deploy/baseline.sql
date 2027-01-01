-- Deploy everything:baseline to mysql

CREATE TABLE `achieved` (
  `achieved_id` int NOT NULL AUTO_INCREMENT,
  `achieved_user` int NOT NULL DEFAULT '0',
  `achieved_achievement` int NOT NULL DEFAULT '0',
  `achieved_time` datetime DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`achieved_id`),
  UNIQUE KEY `user_achievement` (`achieved_user`,`achieved_achievement`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `achievement` (
  `achievement_id` int NOT NULL AUTO_INCREMENT,
  `display` mediumtext,
  `achievement_type` char(50) DEFAULT NULL,
  `achievement_still_available` tinyint NOT NULL DEFAULT '1',
  `subtype` varchar(50) DEFAULT NULL,
  PRIMARY KEY (`achievement_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `annotation` (
  `annotation_id` int NOT NULL AUTO_INCREMENT,
  `ann_node` int NOT NULL DEFAULT '0',
  `ann_text` mediumtext,
  `ann_location` char(255) DEFAULT NULL,
  PRIMARY KEY (`annotation_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `autosave` (
  `autosave_id` int unsigned NOT NULL AUTO_INCREMENT,
  `author_user` int NOT NULL,
  `node_id` int NOT NULL,
  `doctext` mediumtext CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci,
  `createtime` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP,
  `save_type` enum('auto','manual') CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci DEFAULT 'auto',
  PRIMARY KEY (`autosave_id`),
  KEY `idx_author_node` (`author_user`,`node_id`,`createtime`),
  KEY `idx_cleanup` (`author_user`,`node_id`,`autosave_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE `cache_store` (
  `cache_store_id` int NOT NULL DEFAULT '0',
  `page` mediumtext,
  `tstamp` timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (`cache_store_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `cachedeltaversion` (
  `deltaversion` int NOT NULL,
  PRIMARY KEY (`deltaversion`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `collaboration` (
  `collaboration_id` int NOT NULL DEFAULT '0',
  `public` int NOT NULL DEFAULT '0',
  `locktime` datetime DEFAULT NULL,
  `lockedby_user` int NOT NULL DEFAULT '0',
  PRIMARY KEY (`collaboration_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `collaborators` (
  `collaborators_id` int NOT NULL DEFAULT '0',
  `user_id` int NOT NULL DEFAULT '0',
  `editable_node` int NOT NULL DEFAULT '0',
  PRIMARY KEY (`collaborators_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `commonwords` (
  `commonwords_id` int NOT NULL AUTO_INCREMENT,
  `commonword` char(127) DEFAULT NULL,
  PRIMARY KEY (`commonwords_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `container` (
  `container_id` int NOT NULL AUTO_INCREMENT,
  `context` mediumtext,
  `parent_container` int DEFAULT NULL,
  PRIMARY KEY (`container_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci PACK_KEYS=1;

CREATE TABLE `coolwriteups` (
  `coolwriteups_id` int NOT NULL DEFAULT '0',
  `cooledby_user` int NOT NULL DEFAULT '0',
  `tstamp` timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (`coolwriteups_id`,`cooledby_user`),
  KEY `cooledbyuser` (`cooledby_user`),
  KEY `coolwriteupsid` (`coolwriteups_id`),
  KEY `coolwriteups_cooleby_user` (`cooledby_user`),
  KEY `tstamp_user` (`tstamp`,`cooledby_user`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci PACK_KEYS=1;

CREATE TABLE `cron_leader` (
  `lock_name` varchar(32) NOT NULL,
  `host` varchar(64) DEFAULT NULL,
  `heartbeat` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`lock_name`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `cron_state` (
  `cron_state_id` int NOT NULL AUTO_INCREMENT,
  `job` varchar(64) NOT NULL,
  `status` varchar(16) NOT NULL DEFAULT 'unknown',
  `host` varchar(64) DEFAULT NULL,
  `pid` int unsigned DEFAULT NULL,
  `started_at` datetime DEFAULT NULL,
  `finished_at` datetime DEFAULT NULL,
  `last_success` datetime DEFAULT NULL,
  `duration_ms` int unsigned DEFAULT NULL,
  `consecutive_failures` int unsigned NOT NULL DEFAULT '0',
  `last_output_tail` varchar(2048) DEFAULT NULL,
  `heartbeat` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`cron_state_id`),
  UNIQUE KEY `job` (`job`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `debatecomment` (
  `debatecomment_id` int NOT NULL DEFAULT '0',
  `parent_debatecomment` int NOT NULL DEFAULT '0',
  `root_debatecomment` int NOT NULL DEFAULT '0',
  `doctext` mediumtext,
  `restricted` int DEFAULT NULL,
  PRIMARY KEY (`debatecomment_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci PACK_KEYS=1;

CREATE TABLE `deletedhits` (
  `node_id` int NOT NULL DEFAULT '0',
  `hits` int NOT NULL DEFAULT '0',
  PRIMARY KEY (`node_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci PACK_KEYS=1;

CREATE TABLE `document` (
  `document_id` int NOT NULL AUTO_INCREMENT,
  `doctext` longtext,
  `edittime` timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (`document_id`),
  KEY `edittime` (`edittime`),
  KEY `edittime_2` (`edittime`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci PACK_KEYS=1;

CREATE TABLE `draft` (
  `draft_id` int NOT NULL DEFAULT '0',
  `publication_status` int NOT NULL DEFAULT '0',
  `collaborators` char(255) DEFAULT NULL,
  PRIMARY KEY (`draft_id`),
  KEY `publication_status` (`publication_status`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `e2client` (
  `e2client_id` int NOT NULL DEFAULT '0',
  `version` char(255) DEFAULT NULL,
  `homeurl` char(255) DEFAULT NULL,
  `dlurl` char(255) DEFAULT NULL,
  `clientstr` char(255) DEFAULT NULL,
  PRIMARY KEY (`e2client_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `e2node` (
  `e2node_id` int NOT NULL DEFAULT '0',
  `createdby_user` int NOT NULL DEFAULT '0',
  `updated` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP,
  `orderlock_user` int NOT NULL DEFAULT '0',
  PRIMARY KEY (`e2node_id`),
  KEY `createdby_user` (`createdby_user`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci PACK_KEYS=1;

CREATE TABLE `e2poll` (
  `e2poll_id` int NOT NULL DEFAULT '0',
  `is_dailypoll` tinyint NOT NULL DEFAULT '0',
  `e2poll_results` mediumtext,
  `totalvotes` int NOT NULL DEFAULT '0',
  `poll_author` int NOT NULL DEFAULT '0',
  `was_dailypoll` tinyint NOT NULL DEFAULT '0',
  `poll_status` enum('new','current','open','closed') DEFAULT 'new',
  `multiple` tinyint NOT NULL DEFAULT '0',
  `question` char(255) DEFAULT NULL,
  PRIMARY KEY (`e2poll_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `e2schema` (
  `e2schema_id` int NOT NULL,
  `schema_extends` int NOT NULL DEFAULT '0',
  PRIMARY KEY (`e2schema_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `e2temp` (
  `e2temp_id` int NOT NULL AUTO_INCREMENT,
  PRIMARY KEY (`e2temp_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `firmlink_note` (
  `from_node` int NOT NULL,
  `to_node` int NOT NULL,
  `firmlink_note_id` int NOT NULL AUTO_INCREMENT,
  `firmlink_note_text` varchar(1024) DEFAULT NULL,
  PRIMARY KEY (`firmlink_note_id`),
  UNIQUE KEY `from_node` (`from_node`,`to_node`),
  KEY `to_node` (`to_node`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci PACK_KEYS=1;

CREATE TABLE `folder` (
  `folder_id` int NOT NULL DEFAULT '0',
  PRIMARY KEY (`folder_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `heaven` (
  `node_id` int NOT NULL AUTO_INCREMENT,
  `type_nodetype` int NOT NULL DEFAULT '0',
  `title` varchar(240) DEFAULT NULL,
  `author_user` int NOT NULL DEFAULT '0',
  `killa_user` int NOT NULL DEFAULT '0',
  `createtime` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP,
  `hits` int DEFAULT '0',
  `reputation` int NOT NULL DEFAULT '0',
  `data` mediumtext,
  PRIMARY KEY (`node_id`),
  KEY `killa` (`killa_user`),
  KEY `author` (`author_user`),
  KEY `authortype` (`author_user`,`type_nodetype`),
  KEY `killatype` (`type_nodetype`,`killa_user`),
  KEY `heaven_author_user` (`author_user`),
  KEY `title` (`title`),
  KEY `author_user__title` (`author_user`,`title`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci PACK_KEYS=1;

CREATE TABLE `hits` (
  `node_id` int NOT NULL DEFAULT '0',
  `hits` int NOT NULL DEFAULT '0',
  PRIMARY KEY (`node_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci PACK_KEYS=1;

CREATE TABLE `htmlcode` (
  `htmlcode_id` int NOT NULL AUTO_INCREMENT,
  `code` mediumtext,
  PRIMARY KEY (`htmlcode_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci PACK_KEYS=1;

CREATE TABLE `imgsrc` (
  `imgsrc_id` int NOT NULL AUTO_INCREMENT,
  `imgsrc` char(128) DEFAULT NULL,
  PRIMARY KEY (`imgsrc_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `ipblacklist` (
  `ipblacklist_id` int NOT NULL AUTO_INCREMENT,
  `ipblacklist_user` int NOT NULL DEFAULT '0',
  `ipblacklist_ipaddress` char(16) DEFAULT NULL,
  `ipblacklist_comment` char(255) DEFAULT NULL,
  `ipblacklist_timestamp` timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  `ipblacklistref_id` int NOT NULL,
  PRIMARY KEY (`ipblacklist_id`),
  UNIQUE KEY `ipblacklist_ipaddress` (`ipblacklist_ipaddress`),
  KEY `ipblacklist_timestamp` (`ipblacklist_timestamp`),
  KEY `ipblacklist_timestamp__ipblacklist_id` (`ipblacklist_timestamp`,`ipblacklist_id`),
  KEY `ipblacklistref_id` (`ipblacklistref_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `ipblacklistrange` (
  `ipblacklistrange_id` int NOT NULL AUTO_INCREMENT,
  `max_ip` int unsigned NOT NULL DEFAULT '0',
  `min_ip` int unsigned NOT NULL DEFAULT '0',
  `ban_timestamp` timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP,
  `comment` varchar(255) DEFAULT NULL,
  `banner_user_id` int NOT NULL,
  `ipblacklistref_id` int NOT NULL,
  PRIMARY KEY (`ipblacklistrange_id`),
  KEY `min_ip__max_ip` (`min_ip`,`max_ip`),
  KEY `max_ip__min_ip` (`max_ip`,`min_ip`),
  KEY `ban_timestamp` (`ban_timestamp`),
  KEY `ipblacklistref_id` (`ipblacklistref_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `ipblacklistref` (
  `ipblacklistref_id` int NOT NULL AUTO_INCREMENT,
  PRIMARY KEY (`ipblacklistref_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `iplog` (
  `iplog_id` int NOT NULL AUTO_INCREMENT,
  `iplog_user` int NOT NULL DEFAULT '0',
  `iplog_ipaddy` char(255) DEFAULT NULL,
  `iplog_time` timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (`iplog_id`),
  KEY `iplog_ipaddy` (`iplog_ipaddy`),
  KEY `iplog_user` (`iplog_user`),
  KEY `iplog_user__iplog_id` (`iplog_user`,`iplog_id`),
  KEY `iplog_user__iplog_ipaddy__iplog_time` (`iplog_user`,`iplog_ipaddy`,`iplog_time`),
  KEY `iplog_user__iplog_time` (`iplog_user`,`iplog_time`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `iplog2` (
  `iplog2_id` int NOT NULL AUTO_INCREMENT,
  `ip_user` int NOT NULL DEFAULT '0',
  `ip_addy` char(100) DEFAULT NULL,
  `ip_time` timestamp NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`iplog2_id`),
  UNIQUE KEY `ip_user` (`ip_user`,`ip_addy`),
  KEY `iplog2_user` (`ip_user`),
  KEY `iplog2_addy` (`ip_addy`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `lastreaddebate` (
  `user_id` int NOT NULL DEFAULT '0',
  `debateroot_id` int NOT NULL DEFAULT '0',
  `dateread` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`user_id`,`debateroot_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `likedit` (
  `likedit_id` int NOT NULL AUTO_INCREMENT,
  `likedit_ip` char(100) DEFAULT NULL,
  `likedit_node` int NOT NULL DEFAULT '0',
  PRIMARY KEY (`likedit_id`),
  KEY `likedit_ip_node` (`likedit_ip`,`likedit_node`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `likeitlog` (
  `likeitlog_id` int NOT NULL AUTO_INCREMENT,
  `hits` int DEFAULT '0',
  `user_agent` varchar(255) DEFAULT NULL,
  `liked_node_id` int NOT NULL,
  PRIMARY KEY (`likeitlog_id`),
  UNIQUE KEY `user_agent__liked_node_id` (`user_agent`,`liked_node_id`),
  KEY `user_agent` (`user_agent`),
  KEY `liked_node_id` (`liked_node_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `links` (
  `from_node` int NOT NULL DEFAULT '0',
  `to_node` int NOT NULL DEFAULT '0',
  `linktype` int NOT NULL DEFAULT '0',
  `hits` int NOT NULL DEFAULT '0',
  `food` int DEFAULT '0',
  PRIMARY KEY (`from_node`,`to_node`,`linktype`),
  KEY `to_node` (`to_node`),
  KEY `linktype_fromnode_hits` (`linktype`,`from_node`,`hits`),
  KEY `from_node` (`from_node`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci PACK_KEYS=1;

CREATE TABLE `mail` (
  `mail_id` int NOT NULL DEFAULT '0',
  `from_address` char(80) DEFAULT NULL,
  `attachment_file` int NOT NULL DEFAULT '0',
  PRIMARY KEY (`mail_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci PACK_KEYS=1;

CREATE TABLE `maintenance` (
  `maintenance_id` int NOT NULL DEFAULT '0',
  `maintain_nodetype` int NOT NULL DEFAULT '0',
  `maintaintype` char(32) DEFAULT NULL,
  PRIMARY KEY (`maintenance_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci PACK_KEYS=1;

CREATE TABLE `message` (
  `message_id` int NOT NULL AUTO_INCREMENT,
  `msgtext` mediumtext,
  `author_user` int NOT NULL DEFAULT '0',
  `tstamp` timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP,
  `for_user` int NOT NULL DEFAULT '0',
  `room` int NOT NULL DEFAULT '0',
  `archive` tinyint(1) NOT NULL DEFAULT '0',
  `for_usergroup` int NOT NULL DEFAULT '0',
  PRIMARY KEY (`message_id`),
  KEY `room` (`room`),
  KEY `for_usergroup_index` (`for_usergroup`),
  KEY `tstamp_index` (`tstamp`),
  KEY `foruser_archive_messageid` (`for_user`,`archive`,`message_id`),
  KEY `homenode_messages` (`for_user`,`author_user`),
  KEY `foruser_tstamp` (`for_user`,`tstamp`),
  KEY `foruser_archive_tstamp` (`for_user`,`archive`,`tstamp`),
  KEY `for_user_author_user_archive_tstamp` (`for_user`,`author_user`,`archive`,`tstamp`),
  KEY `for_user_for_usergroup` (`for_user`,`for_usergroup`),
  KEY `foruser_tstamp_message_id` (`for_user`,`tstamp`,`message_id`),
  KEY `message_author` (`author_user`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci PACK_KEYS=1;

CREATE TABLE `message_outbox` (
  `message_id` int NOT NULL AUTO_INCREMENT,
  `msgtext` mediumtext,
  `author_user` int NOT NULL DEFAULT '0',
  `tstamp` timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP,
  `archive` tinyint(1) NOT NULL DEFAULT '0',
  PRIMARY KEY (`message_id`),
  KEY `tstamp_index` (`tstamp`),
  KEY `author_user_archive_messageid` (`author_user`,`archive`,`message_id`),
  KEY `author_user_tstamp` (`author_user`,`tstamp`),
  KEY `author_user_archive_tstamp` (`author_user`,`archive`,`tstamp`),
  KEY `message_author` (`author_user`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci PACK_KEYS=1;

CREATE TABLE `messagechat` (
  `messagechat_id` int NOT NULL AUTO_INCREMENT,
  `msgtext` char(255) DEFAULT NULL,
  `author_user` int NOT NULL DEFAULT '0',
  `tstamp` timestamp NULL DEFAULT CURRENT_TIMESTAMP,
  `room` int NOT NULL DEFAULT '0',
  PRIMARY KEY (`messagechat_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `messageignore` (
  `messageignore_id` int NOT NULL DEFAULT '0',
  `ignore_node` int NOT NULL DEFAULT '0',
  PRIMARY KEY (`messageignore_id`,`ignore_node`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci PACK_KEYS=1;

CREATE TABLE `newnodes` (
  `id` int NOT NULL AUTO_INCREMENT,
  `batch` int NOT NULL DEFAULT '0',
  `node_id` int NOT NULL DEFAULT '0',
  `notnew` int NOT NULL DEFAULT '0',
  PRIMARY KEY (`id`,`batch`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci PACK_KEYS=1;

CREATE TABLE `newstats` (
  `newstats_id` int NOT NULL DEFAULT '0',
  `newstats_calctime` timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  `newstats_iqm` float DEFAULT NULL,
  PRIMARY KEY (`newstats_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `newuserimage` (
  `newuserimage_id` int NOT NULL DEFAULT '0',
  `tstamp` timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (`newuserimage_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci PACK_KEYS=1;

CREATE TABLE `newwriteup` (
  `newwriteup_id` int NOT NULL AUTO_INCREMENT,
  `node_id` int NOT NULL DEFAULT '0',
  `notnew` int NOT NULL DEFAULT '0',
  PRIMARY KEY (`newwriteup_id`),
  KEY `node_id` (`node_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci PACK_KEYS=1;

CREATE TABLE `node` (
  `node_id` int NOT NULL AUTO_INCREMENT,
  `type_nodetype` int NOT NULL DEFAULT '0',
  `title` char(240) DEFAULT NULL,
  `author_user` int NOT NULL DEFAULT '0',
  `createtime` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP,
  `hits` int DEFAULT '0',
  `reputation` int NOT NULL DEFAULT '0',
  `totalvotes` int DEFAULT NULL,
  PRIMARY KEY (`node_id`),
  KEY `title` (`title`,`type_nodetype`),
  KEY `author` (`author_user`),
  KEY `type` (`type_nodetype`),
  KEY `createtime` (`createtime`),
  KEY `authortype` (`type_nodetype`,`author_user`),
  KEY `reputation_totalvotes` (`reputation`,`totalvotes`),
  FULLTEXT KEY `title_fulltext` (`title`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci PACK_KEYS=1;

CREATE TABLE `nodegroup` (
  `nodegroup_id` int NOT NULL AUTO_INCREMENT,
  `nodegroup_rank` int NOT NULL DEFAULT '0',
  `node_id` int NOT NULL DEFAULT '0',
  `orderby` int DEFAULT NULL,
  PRIMARY KEY (`nodegroup_id`,`nodegroup_rank`),
  KEY `nodememberof` (`node_id`),
  KEY `orderby_index` (`orderby`),
  KEY `nodegroup_id_orderby` (`nodegroup_id`,`orderby`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci PACK_KEYS=1;

CREATE TABLE `nodehelp` (
  `nodehelp_id` int NOT NULL DEFAULT '0',
  `nodehelp_text` mediumtext,
  PRIMARY KEY (`nodehelp_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `nodelet` (
  `nodelet_id` int NOT NULL AUTO_INCREMENT,
  `nltext` mediumtext,
  `nlcode` mediumtext,
  `updateinterval` int NOT NULL DEFAULT '0',
  `parent_container` int DEFAULT NULL,
  `lastupdate` int NOT NULL DEFAULT '0',
  PRIMARY KEY (`nodelet_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci PACK_KEYS=1;

CREATE TABLE `nodelock` (
  `nodelock_id` int NOT NULL AUTO_INCREMENT,
  `nodelock_user` int NOT NULL DEFAULT '0',
  `nodelock_node` int NOT NULL DEFAULT '0',
  `nodelock_reason` mediumtext,
  `nodelock_time` timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (`nodelock_id`),
  KEY `nodelock_node_index` (`nodelock_node`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `nodenote` (
  `nodenote_id` int NOT NULL AUTO_INCREMENT,
  `timestamp` timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP,
  `notetext` mediumtext,
  `nodenote_nodeid` int NOT NULL DEFAULT '0',
  `noter_user` int NOT NULL DEFAULT '0',
  PRIMARY KEY (`nodenote_id`),
  KEY `timestamp` (`timestamp`),
  KEY `nodenote_nodeid` (`nodenote_nodeid`),
  KEY `noter_user` (`noter_user`),
  KEY `nodenote_nodeid__noter_user` (`nodenote_nodeid`,`noter_user`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `nodenote_restore` (
  `nodenote_id` int NOT NULL AUTO_INCREMENT,
  `timestamp` timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  `notetext2` mediumtext,
  `notetext` mediumtext,
  `nodenote_nodeid` int NOT NULL DEFAULT '0',
  PRIMARY KEY (`nodenote_id`),
  KEY `timestamp` (`timestamp`),
  KEY `nodenote_nodeid` (`nodenote_nodeid`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `nodeparam` (
  `node_id` int NOT NULL,
  `paramkey` varchar(128) NOT NULL,
  `paramvalue` varchar(512) DEFAULT NULL,
  PRIMARY KEY (`node_id`,`paramkey`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `nodetracker` (
  `nodetracker_id` int NOT NULL AUTO_INCREMENT,
  `tracker_user` int NOT NULL DEFAULT '0',
  `tracker_data` longtext,
  `lasttime` datetime DEFAULT NULL,
  `hits` int NOT NULL DEFAULT '0',
  PRIMARY KEY (`nodetracker_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `nodetype` (
  `nodetype_id` int NOT NULL AUTO_INCREMENT,
  `readers_user` int DEFAULT '0',
  `writers_user` int DEFAULT '0',
  `deleters_user` int DEFAULT '0',
  `restrict_nodetype` int DEFAULT '0',
  `extends_nodetype` int DEFAULT '0',
  `restrictdupes` int DEFAULT '0',
  `sqltable` char(255) DEFAULT NULL,
  `grouptable` char(40) DEFAULT NULL,
  `typeVersioned` int NOT NULL DEFAULT '0',
  `verify_edits` tinyint(1) DEFAULT '0',
  PRIMARY KEY (`nodetype_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci PACK_KEYS=1;

CREATE TABLE `notification` (
  `notification_id` int NOT NULL AUTO_INCREMENT,
  `code` mediumtext,
  `hourLimit` int NOT NULL DEFAULT '0',
  `description` mediumtext,
  `invalid_check` mediumtext,
  PRIMARY KEY (`notification_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `notified` (
  `notified_id` int NOT NULL AUTO_INCREMENT,
  `user_id` int NOT NULL DEFAULT '0',
  `args` mediumtext,
  `notification_id` int NOT NULL DEFAULT '0',
  `notified_time` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP,
  `is_seen` int NOT NULL DEFAULT '0',
  `reference_notified_id` int DEFAULT NULL,
  PRIMARY KEY (`notified_id`),
  KEY `user_seen` (`user_id`,`is_seen`),
  KEY `reference_notified_id` (`reference_notified_id`),
  KEY `reference_notified_id__user_id__is_seen` (`reference_notified_id`,`user_id`,`is_seen`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `pkeytest` (
  `pkeytest_id` int NOT NULL DEFAULT '0',
  `t1` int NOT NULL DEFAULT '0',
  PRIMARY KEY (`pkeytest_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `podcast` (
  `podcast_id` int NOT NULL DEFAULT '0',
  `description` mediumtext,
  `link` char(255) DEFAULT NULL,
  `pubdate` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP,
  `announcement` int NOT NULL DEFAULT '0',
  `createdby_user` int NOT NULL DEFAULT '0',
  PRIMARY KEY (`podcast_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `podcastLinks` (
  `podcastLinks_id` int NOT NULL DEFAULT '0',
  `title` char(32) DEFAULT NULL,
  `link` char(255) DEFAULT NULL,
  `description` mediumtext,
  PRIMARY KEY (`podcastLinks_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `pollvote` (
  `pollvote_id` int NOT NULL DEFAULT '0',
  `voter_user` int NOT NULL DEFAULT '0',
  `choice` tinyint NOT NULL DEFAULT '0',
  `votetime` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`pollvote_id`,`voter_user`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `publicmessages` (
  `publicmessages_id` int NOT NULL AUTO_INCREMENT,
  `message_id` int NOT NULL,
  `msgtext` mediumtext,
  `tstamp` timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP,
  `author_user` int NOT NULL,
  PRIMARY KEY (`publicmessages_id`),
  UNIQUE KEY `message_id` (`message_id`),
  KEY `tstamp_index` (`tstamp`),
  KEY `author_user` (`author_user`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `publish` (
  `publish_id` int NOT NULL DEFAULT '0',
  `publisher` int NOT NULL DEFAULT '0',
  PRIMARY KEY (`publish_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `recording` (
  `recording_id` int NOT NULL DEFAULT '0',
  `recording_of` int NOT NULL DEFAULT '0',
  `appears_in` int NOT NULL DEFAULT '0',
  `link` char(255) DEFAULT NULL,
  `read_by` int NOT NULL DEFAULT '0',
  PRIMARY KEY (`recording_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `registration` (
  `from_user` int NOT NULL DEFAULT '0',
  `for_registry` int NOT NULL DEFAULT '0',
  `in_user_profile` int NOT NULL DEFAULT '0',
  `tstamp` timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  `data` varchar(255) DEFAULT NULL,
  `comments` varchar(512) DEFAULT NULL,
  PRIMARY KEY (`for_registry`,`from_user`),
  KEY `registry` (`for_registry`),
  KEY `user` (`from_user`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `registry` (
  `registry_id` int NOT NULL DEFAULT '0',
  `question` mediumtext,
  `public` int NOT NULL DEFAULT '1',
  `input_style` char(16) DEFAULT NULL,
  PRIMARY KEY (`registry_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `room` (
  `room_id` int NOT NULL DEFAULT '0',
  `member_user` int NOT NULL DEFAULT '0',
  `nick` char(64) DEFAULT NULL,
  `op` int NOT NULL DEFAULT '0',
  `visible` int NOT NULL DEFAULT '0',
  `borgd` int NOT NULL DEFAULT '0',
  `experience` int NOT NULL DEFAULT '0',
  `unixcreatetime` int NOT NULL DEFAULT '0',
  PRIMARY KEY (`room_id`,`member_user`),
  KEY `exp_index` (`experience`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci PACK_KEYS=1;

CREATE TABLE `roomdata` (
  `roomdata_id` int NOT NULL DEFAULT '0',
  `abreviation` varchar(8) DEFAULT NULL,
  `lastused_date` date NOT NULL DEFAULT (curdate()),
  `roomlocked` tinyint(1) DEFAULT '0',
  PRIMARY KEY (`roomdata_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci PACK_KEYS=1;

CREATE TABLE `s3content` (
  `s3content_id` int NOT NULL DEFAULT '0',
  `s3bucket` varchar(256) DEFAULT NULL,
  `contentversion` int DEFAULT '0',
  PRIMARY KEY (`s3content_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `searchwords` (
  `id` bigint NOT NULL AUTO_INCREMENT,
  `word` char(20) DEFAULT NULL,
  `node_id` int NOT NULL DEFAULT '0',
  `soundex_value` char(10) DEFAULT NULL,
  PRIMARY KEY (`id`),
  KEY `searchindex` (`word`,`node_id`,`soundex_value`),
  KEY `soundindex` (`soundex_value`,`node_id`,`word`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci PACK_KEYS=1;

CREATE TABLE `seclog` (
  `seclog_id` int NOT NULL AUTO_INCREMENT,
  `seclog_event` smallint unsigned NOT NULL DEFAULT '0',
  `seclog_subject` int DEFAULT NULL,
  `seclog_user` int NOT NULL DEFAULT '0',
  `seclog_time` timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP,
  `seclog_details` char(255) DEFAULT NULL,
  PRIMARY KEY (`seclog_id`),
  KEY `seclog_user__seclog_id` (`seclog_user`,`seclog_id`),
  KEY `seclog_event__seclog_id` (`seclog_event`,`seclog_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `setting` (
  `setting_id` int NOT NULL AUTO_INCREMENT,
  `vars` longtext,
  PRIMARY KEY (`setting_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci PACK_KEYS=1;

CREATE TABLE `softlink_creation` (
  `softlink_creation_id` int NOT NULL AUTO_INCREMENT,
  `creater_user_id` int NOT NULL,
  `to_node` int NOT NULL,
  `from_node` int NOT NULL,
  `displayed` tinyint DEFAULT '0',
  `create_time` timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`softlink_creation_id`),
  KEY `creater_user_id__to_node__displayed` (`creater_user_id`,`to_node`,`displayed`),
  KEY `creater_user_id__create_time` (`creater_user_id`,`create_time`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `stats` (
  `stats_id` int NOT NULL AUTO_INCREMENT,
  `stattime` timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  `numwriteups` int NOT NULL DEFAULT '0',
  `nume2nodes` int NOT NULL DEFAULT '0',
  `numusers` int NOT NULL DEFAULT '0',
  `numlinks` int NOT NULL DEFAULT '0',
  `xpsum` int NOT NULL DEFAULT '0',
  `nodehits` int NOT NULL DEFAULT '0',
  `numedcools` int NOT NULL DEFAULT '0',
  `numcools` int NOT NULL DEFAULT '0',
  `numvotes` int NOT NULL DEFAULT '0',
  PRIMARY KEY (`stats_id`),
  KEY `stattime` (`stattime`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci PACK_KEYS=1;

CREATE TABLE `status` (
  `status_id` int NOT NULL DEFAULT '0',
  `applied` int NOT NULL DEFAULT '0',
  PRIMARY KEY (`status_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `suspension` (
  `started` timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  `ends` datetime DEFAULT NULL,
  `suspension_user` int NOT NULL DEFAULT '0',
  `suspendedby_user` int NOT NULL DEFAULT '0',
  `suspension_sustype` int NOT NULL DEFAULT '0',
  `suspension_id` int NOT NULL AUTO_INCREMENT,
  PRIMARY KEY (`suspension_id`),
  KEY `suspension_sustype` (`suspension_sustype`),
  KEY `suspendedby_user` (`suspendedby_user`),
  KEY `suspension_user` (`suspension_user`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `tomb` (
  `node_id` int NOT NULL AUTO_INCREMENT,
  `type_nodetype` int NOT NULL DEFAULT '0',
  `title` varchar(240) DEFAULT NULL,
  `author_user` int NOT NULL DEFAULT '0',
  `killa_user` int NOT NULL DEFAULT '0',
  `createtime` datetime NOT NULL DEFAULT '1998-03-23 00:00:00',
  `hits` int DEFAULT '0',
  `reputation` int NOT NULL DEFAULT '0',
  `data` mediumtext,
  PRIMARY KEY (`node_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci PACK_KEYS=1;

CREATE TABLE `user` (
  `user_id` int NOT NULL AUTO_INCREMENT,
  `nick` varchar(20) DEFAULT NULL,
  `passwd` varchar(127) DEFAULT NULL,
  `realname` varchar(40) DEFAULT NULL,
  `email` varchar(254) DEFAULT NULL,
  `lasttime` datetime DEFAULT NULL,
  `karma` int DEFAULT '0',
  `votes` int NOT NULL DEFAULT '0',
  `experience` int NOT NULL DEFAULT '0',
  `votesleft` int NOT NULL DEFAULT '0',
  `imgsrc` varchar(128) DEFAULT NULL,
  `in_room` int NOT NULL DEFAULT '0',
  `acctlock` int NOT NULL DEFAULT '0',
  `merit` float NOT NULL DEFAULT '0',
  `numwriteups` int NOT NULL DEFAULT '0',
  `validationkey` varchar(70) DEFAULT NULL,
  `validemail` int DEFAULT '0',
  `GP` int NOT NULL DEFAULT '0',
  `sanctity` int NOT NULL DEFAULT '0',
  `stars` int NOT NULL DEFAULT '0',
  `session_id` int DEFAULT NULL,
  `user_salt` int DEFAULT NULL,
  `salt` varchar(23) DEFAULT NULL,
  `infected` int NOT NULL DEFAULT '0',
  `message_forward_to` int DEFAULT NULL,
  PRIMARY KEY (`user_id`),
  KEY `email` (`email`),
  KEY `lasttime` (`lasttime`),
  KEY `session_id` (`session_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci PACK_KEYS=1;

CREATE TABLE `useractionlog` (
  `useractionlog_id` int NOT NULL AUTO_INCREMENT,
  `useraction_id` int NOT NULL,
  `useraction_session_id` int NOT NULL,
  `useraction_source_node_id` int DEFAULT NULL,
  `useraction_target_node_id` int DEFAULT NULL,
  `useraction_condition` varchar(50) DEFAULT NULL,
  PRIMARY KEY (`useractionlog_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `usergroup` (
  `usergroup_id` int NOT NULL AUTO_INCREMENT,
  `shortdesc` char(255) DEFAULT NULL,
  `doctext` mediumtext,
  `jointype` int NOT NULL DEFAULT '0',
  `modtype` int NOT NULL DEFAULT '0',
  `messageArchive` tinyint NOT NULL DEFAULT '0',
  `recommendationLink` char(32) DEFAULT NULL,
  `moderators` mediumtext,
  PRIMARY KEY (`usergroup_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `usersearchprofile` (
  `profile_id` int NOT NULL AUTO_INCREMENT,
  `searchtype` varchar(25) DEFAULT NULL,
  `searched_user` int NOT NULL DEFAULT '0',
  PRIMARY KEY (`profile_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `uservars` (
  `user_id` int NOT NULL,
  `setting_name` varchar(40) NOT NULL DEFAULT '',
  `setting_value` varchar(50) DEFAULT NULL,
  PRIMARY KEY (`user_id`,`setting_name`),
  KEY `user_id` (`user_id`),
  KEY `setting_name` (`setting_name`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `version` (
  `version_id` int NOT NULL DEFAULT '0',
  `version` int NOT NULL DEFAULT '1',
  PRIMARY KEY (`version_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci PACK_KEYS=1;

CREATE TABLE `vote` (
  `vote_id` int NOT NULL DEFAULT '0',
  `voter_user` int NOT NULL DEFAULT '0',
  `weight` int NOT NULL DEFAULT '0',
  `votetime` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP,
  `revotetime` datetime DEFAULT NULL,
  PRIMARY KEY (`vote_id`,`voter_user`),
  KEY `voter_user` (`voter_user`),
  KEY `vote_voter_user` (`voter_user`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci PACK_KEYS=1;

CREATE TABLE `weblog` (
  `weblog_id` int NOT NULL DEFAULT '0',
  `to_node` int NOT NULL DEFAULT '0',
  `tstamp` timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  `linkedby_user` int NOT NULL DEFAULT '0',
  `removedby_user` int NOT NULL DEFAULT '0',
  `linkedtime` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`weblog_id`,`to_node`),
  KEY `tstamp` (`tstamp`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci PACK_KEYS=1;

CREATE TABLE `worstnodes` (
  `worstnodes_id` int NOT NULL DEFAULT '0',
  `rep` int NOT NULL DEFAULT '0',
  PRIMARY KEY (`worstnodes_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci PACK_KEYS=1;

CREATE TABLE `writeup` (
  `writeup_id` int NOT NULL DEFAULT '0',
  `parent_e2node` int NOT NULL DEFAULT '0',
  `wrtype_writeuptype` int NOT NULL DEFAULT '0',
  `notnew` int NOT NULL DEFAULT '0',
  `cooled` int NOT NULL DEFAULT '0',
  `publishtime` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP,
  `feedback_policy_id` int NOT NULL DEFAULT '0',
  PRIMARY KEY (`writeup_id`),
  KEY `parent_e2node_index` (`parent_e2node`),
  KEY `idx_cooled` (`cooled`),
  KEY `writeuptype` (`wrtype_writeuptype`),
  KEY `publishtime_index` (`publishtime`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci PACK_KEYS=1;

CREATE TABLE `writeup_feedback` (
  `writeup_feedback_id` int NOT NULL DEFAULT '0',
  `parent_entry` int NOT NULL,
  `removed_by` int DEFAULT NULL,
  PRIMARY KEY (`writeup_feedback_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `xmlschema` (
  `schema_id` int NOT NULL DEFAULT '0',
  `schema_extends` int NOT NULL DEFAULT '0',
  PRIMARY KEY (`schema_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `xpHistoryCache` (
  `xpHistoryCache_id` int NOT NULL DEFAULT '0',
  `upvotes` int NOT NULL DEFAULT '0',
  `cools` int NOT NULL DEFAULT '0',
  PRIMARY KEY (`xpHistoryCache_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE `xplevel` (
  `xplevel_user` int NOT NULL DEFAULT '0',
  `xplevel_level` int NOT NULL DEFAULT '0',
  PRIMARY KEY (`xplevel_user`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

