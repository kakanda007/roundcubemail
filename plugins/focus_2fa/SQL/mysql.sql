CREATE TABLE IF NOT EXISTS `focus_2fa` (
  `account` varchar(190) CHARACTER SET utf8mb4 COLLATE utf8mb4_bin NOT NULL PRIMARY KEY,
  `secret` varchar(255) NOT NULL,
  `last_step` bigint NOT NULL DEFAULT 0,
  `backup` text NOT NULL,
  `devices` text NOT NULL,
  `fails` int UNSIGNED NOT NULL DEFAULT 0,
  `locked_until` bigint NOT NULL DEFAULT 0,
  `created` bigint NOT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
