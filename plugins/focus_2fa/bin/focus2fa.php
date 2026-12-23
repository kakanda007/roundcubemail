#!/usr/bin/env php
<?php

// Alat admin. Jalankan sebagai www-data:
//   php focus2fa.php status            daftar mailbox dengan 2FA aktif
//   php focus2fa.php reset <alamat>    matikan 2FA mailbox itu (HP hilang); user bisa mendaftar lagi
if (\PHP_SAPI != 'cli') {
    exit(1);
}
define('INSTALL_PATH', dirname(__DIR__, 3) . '/');
require_once INSTALL_PATH . 'program/include/clisetup.php';
require_once __DIR__ . '/../lib/focus_2fa_totp.php';
require_once __DIR__ . '/../lib/focus_2fa_store.php';

$rc = rcube::get_instance();

if (preg_match('/^--tz=(.+)$/', end($argv), $m)) {
    array_pop($argv);
    @date_default_timezone_set($m[1]) || date_default_timezone_set('Asia/Jakarta');
}
$store = new focus_2fa_store($rc);

try {
    if (($argv[1] ?? '') == 'status') {
        $all = $store->all();
        echo count($all) . " mailbox memakai 2FA\n";
        foreach ($all as $r) {
            echo '  ' . $r['account'] . '  sejak ' . date('Y-m-d H:i', (int) $r['created'])
                . ($r['locked_until'] > time() ? '  TERKUNCI sampai ' . date('H:i', (int) $r['locked_until']) : '')
                . ($r['fails'] ? '  salah ' . $r['fails'] . 'x' : '') . "\n";
        }
    } elseif (($argv[1] ?? '') == 'reset' && !empty($argv[2])) {
        $account = focus_2fa_store::account($argv[2], (string) $rc->config->get('focus_2fa_default_domain'));
        if (!$store->disable($account)) {
            fwrite(\STDERR, "{$account} tidak memakai 2FA\n");
            exit(1);
        }
        rcube::write_log('focus_2fa', "reset by admin: {$account}");
        echo "2FA {$account} dimatikan\n";
    } else {
        fwrite(\STDERR, "Pakai: focus2fa.php status | reset <alamat>\n");
        exit(2);
    }
} catch (Throwable $e) {
    fwrite(\STDERR, $e->getMessage() . "\n");
    exit(1);
}
