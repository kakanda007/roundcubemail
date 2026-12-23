<?php

/** TOTP (RFC 6238): SHA-1, 30 detik, 6 digit. */
class focus_2fa_totp
{
    public const PERIOD = 30;
    private const ALPHABET = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';

    public static function new_secret(): string
    {
        // 32 huruf base32 = 160 bit
        $out = '';
        foreach (str_split(random_bytes(32)) as $c) {
            $out .= self::ALPHABET[ord($c) & 31];
        }

        return $out;
    }

    public static function code(string $secret, int $step): string
    {
        $bits = '';
        foreach (str_split($secret) as $c) {
            $bits .= str_pad(decbin((int) strpos(self::ALPHABET, $c)), 5, '0', \STR_PAD_LEFT);
        }
        $key = '';
        foreach (str_split($bits, 8) as $b) {
            if (strlen($b) == 8) {
                $key .= chr(bindec($b));
            }
        }

        $hash = hash_hmac('sha1', pack('J', $step), $key, true);
        $pos = ord($hash[19]) & 15;
        $num = unpack('N', substr($hash, $pos, 4))[1] & 0x7FFFFFFF;

        return str_pad((string) ($num % 1000000), 6, '0', \STR_PAD_LEFT);
    }

    /** Langkah waktu yang cocok (toleransi 1 langkah), atau null. */
    public static function match(string $secret, string $code, ?int $now = null): ?int
    {
        $step = intdiv($now ?? time(), self::PERIOD);
        $found = null;
        foreach ([$step - 1, $step, $step + 1] as $s) {
            if (hash_equals(self::code($secret, $s), $code)) {
                $found = $s;
            }
        }

        return $found;
    }
}
