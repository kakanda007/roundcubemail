<?php

/**
 * Data 2FA per mailbox (bukan per user Roundcube: "stive" dan "stive@domain" adalah mailbox yang sama).
 * Setiap kegagalan database melempar exception, supaya pemanggil menolak akses, bukan meloloskan.
 */
class focus_2fa_store
{
    public const TRIES = 5;

    private rcube_db $db;
    private string $table;

    public function __construct(private rcube $rc)
    {
        $this->db = $rc->get_dbh();
        $this->table = $this->db->table_name('focus_2fa', true);
    }

    public static function account(string $username, string $domain): string
    {
        $username = mb_strtolower(trim($username));

        return strpos($username, '@') === false && $domain !== '' ? "{$username}@{$domain}" : $username;
    }

    private function query(string $sql, ...$args): int
    {
        $res = $this->db->query(str_replace('{t}', $this->table, $sql), ...$args);
        if (!$res || $this->db->is_error($res)) {
            throw new RuntimeException('focus_2fa: database error');
        }

        return (int) $this->db->affected_rows($res);
    }

    public function get(string $account): ?array
    {
        // sumber "w" supaya selalu membaca data terbaru
        $this->db->db_connect('w');
        $this->query('SELECT * FROM {t} WHERE `account` = ?', $account);
        $row = $this->db->fetch_assoc();
        if (!$row) {
            return null;
        }
        $row['backup'] = json_decode($row['backup'], true) ?: [];
        $row['devices'] = array_values(array_filter(json_decode($row['devices'], true) ?: [], static fn ($d) => $d['exp'] > time()));

        return $row;
    }

    public function all(): array
    {
        $this->query('SELECT `account`, `created`, `fails`, `locked_until` FROM {t} ORDER BY `account`');
        $out = [];
        while ($r = $this->db->fetch_assoc()) {
            $out[] = $r;
        }

        return $out;
    }

    public function secret(array $row): string
    {
        $secret = $this->rc->decrypt($row['secret']);
        if (!is_string($secret) || !preg_match('/^[A-Z2-7]{32}$/', $secret)) {
            throw new RuntimeException('focus_2fa: secret tidak bisa dibuka (des_key berubah?)');
        }

        return $secret;
    }

    /** Simpan pendaftaran baru, mengembalikan kode cadangan (hanya sekali ini terlihat). */
    public function enable(string $account, string $secret, int $step): array
    {
        [$codes, $hashes] = $this->new_backup();
        $this->query('DELETE FROM {t} WHERE `account` = ?', $account);
        $this->query('INSERT INTO {t} (`account`, `secret`, `last_step`, `backup`, `devices`, `fails`, `locked_until`, `created`)'
            . ' VALUES (?, ?, ?, ?, ?, 0, 0, ?)', $account, $this->rc->encrypt($secret), $step, json_encode($hashes), '[]', time());

        return $codes;
    }

    public function disable(string $account): bool
    {
        return $this->query('DELETE FROM {t} WHERE `account` = ?', $account) > 0;
    }

    public function renew_backup(string $account): array
    {
        [$codes, $hashes] = $this->new_backup();
        $this->query('UPDATE {t} SET `backup` = ? WHERE `account` = ?', json_encode($hashes), $account);

        return $codes;
    }

    private function new_backup(): array
    {
        $codes = $hashes = [];
        for ($i = 0; $i < 10; $i++) {
            $c = substr(strtolower(focus_2fa_totp::new_secret()), 0, 12);   // 60 bit
            $codes[] = implode('-', str_split($c, 4));
            $hashes[] = hash('sha256', $c);
        }

        return [$codes, $hashes];
    }

    /**
     * Periksa kode aplikasi atau kode cadangan.
     *
     * @return string totp | backup | wrong | locked
     */
    public function verify(array $row, string $input): string
    {
        $account = $row['account'];
        $now = time();
        // kunci 5, 10, 20, 40, lalu 60 menit; dihitung hanya kembali nol setelah kode benar
        $lock = min(60, 5 * 2 ** min(4, intdiv((int) $row['fails'], self::TRIES))) * 60;

        // Percobaan dicatat SEBELUM kode diperiksa, dalam satu perintah,
        // jadi permintaan paralel tidak mendapat percobaan tambahan.
        $n = $this->query('UPDATE {t} SET `locked_until` = CASE WHEN (`fails` + 1) % ' . self::TRIES . ' = 0 THEN ? ELSE `locked_until` END,'
            . ' `fails` = `fails` + 1 WHERE `account` = ? AND `locked_until` <= ?', $now + $lock, $account, $now);
        if ($n !== 1) {
            return 'locked';
        }

        $code = strtolower(preg_replace('/[\s-]+/', '', $input));

        if (preg_match('/^\d{6}$/', $code)) {
            $step = focus_2fa_totp::match($this->secret($row), $code);
            // syarat last_step: satu kode hanya berlaku sekali
            if ($step !== null && $this->query('UPDATE {t} SET `last_step` = ?, `fails` = 0, `locked_until` = 0'
                . ' WHERE `account` = ? AND `last_step` < ?', $step, $account, $step) === 1) {
                return 'totp';
            }
        } elseif (preg_match('/^[a-z2-7]{12}$/', $code)) {
            $hash = hash('sha256', $code);
            if (in_array($hash, $row['backup'], true)) {
                $left = array_values(array_diff($row['backup'], [$hash]));
                if ($this->query('UPDATE {t} SET `backup` = ?, `fails` = 0, `locked_until` = 0 WHERE `account` = ? AND `backup` = ?',
                    json_encode($left), $account, json_encode($row['backup'])) === 1) {
                    return 'backup';
                }
            }
        }

        return 'wrong';
    }

    public function add_device(array $row, int $exp): string
    {
        $token = bin2hex(random_bytes(32));
        $devices = array_slice($row['devices'], -9);
        $devices[] = ['h' => hash('sha256', $token), 'exp' => $exp];
        $this->query('UPDATE {t} SET `devices` = ? WHERE `account` = ?', json_encode($devices), $row['account']);

        return $token;
    }

    public function known_device(array $row, string $token): bool
    {
        $hash = hash('sha256', $token);
        foreach ($row['devices'] as $d) {
            if (hash_equals($d['h'], $hash)) {
                return true;
            }
        }

        return false;
    }

    public function forget_devices(string $account): void
    {
        $this->query('UPDATE {t} SET `devices` = ? WHERE `account` = ?', '[]', $account);
    }
}
