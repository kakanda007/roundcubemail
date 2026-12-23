<?php

/**
 * focus_2fa — verifikasi dua langkah (TOTP) untuk login webmail.
 *
 * User mengaktifkan sendiri di Settings. Selama belum diverifikasi, sesi tidak bisa membuka apa pun:
 * pemeriksaan ada di hook "ready", sesudah sesi & token CSRF diperiksa dan sebelum aksi apa pun dijalankan.
 * Hanya melindungi webmail; IMAP/POP3/SMTP tetap memakai password saja.
 *
 * @license GNU GPLv3+
 */
class focus_2fa extends rcube_plugin
{
    private const DEVICE_DAYS = 30;

    private rcmail $rc;
    private focus_2fa_store $store;
    private string $account = '';
    private array $view = [];

    #[Override]
    public function init()
    {
        $this->rc = rcmail::get_instance();
        require_once __DIR__ . '/lib/focus_2fa_totp.php';
        require_once __DIR__ . '/lib/focus_2fa_store.php';

        $this->add_hook('ready', [$this, 'gate']);
        $this->add_hook('password_change', [$this, 'password_changed']);

        if ($this->rc->task == 'settings') {
            $this->add_hook('settings_actions', [$this, 'settings_actions']);
            $this->register_action('plugin.focus_2fa', [$this, 'page']);
            $this->register_action('plugin.focus_2fa-save', [$this, 'save']);
        }
    }

    private function open(): void
    {
        if (!$this->account) {
            $this->account = focus_2fa_store::account((string) $_SESSION['username'], (string) $this->rc->config->get('focus_2fa_default_domain'));
            $this->store = new focus_2fa_store($this->rc);
        }
    }

    private function log(string $event): void
    {
        rcube::write_log('focus_2fa', sprintf('%s: %s from %s', $event, $this->account, rcube_utils::remote_ip()));
    }

    /** Penanda sesi terikat ke mailbox dan secret-nya, jadi gugur kalau 2FA didaftarkan ulang. */
    private function mark(array $row): string
    {
        return hash('sha256', $row['account'] . '|' . $row['secret']);
    }

    private function cookie_name(): string
    {
        return 'focus2fa_' . substr(sha1($this->account), 0, 12);
    }

    public function gate($args)
    {
        try {
            $this->open();
            $row = $this->store->get($this->account);

            if (!$row || hash_equals($this->mark($row), (string) ($_SESSION['focus_2fa'] ?? ''))) {
                return $args;
            }

            $token = $_COOKIE[$this->cookie_name()] ?? null;
            if (is_string($token) && $this->store->known_device($row, $token)) {
                $_SESSION['focus_2fa'] = $this->mark($row);

                return $args;
            }

            $this->challenge($row);
        } catch (Throwable $e) {
            rcube::raise_error(['message' => $e->getMessage()], true, false);
            $this->show_challenge('error', false);
        }

        exit;   // tidak pernah lanjut ke aksi asli
    }

    private function challenge(array $row): void
    {
        if ($this->rc->output->ajax_call || !empty($_REQUEST['_framed'])) {
            $this->rc->output->command('redirect', $this->rc->url(['_task' => 'mail']), false);
            $this->rc->output->send('iframe');
            exit;
        }

        $message = '';
        $code = rcube_utils::get_input_string('_focus2fa_code', rcube_utils::INPUT_POST);

        if ($code !== '') {
            $result = $this->store->verify($row, $code);
            if ($result == 'totp' || $result == 'backup') {
                $this->log("login ok ({$result})");
                if (!empty($_POST['_focus2fa_remember'])) {
                    $exp = time() + self::DEVICE_DAYS * 86400;
                    rcube_utils::setcookie($this->cookie_name(), $this->store->add_device($row, $exp), $exp);
                }
                $this->rc->session->regenerate_id(false);
                $this->rc->session->set_auth_cookie();
                $_SESSION['focus_2fa'] = $this->mark($row);
                $this->rc->output->redirect(['_task' => 'mail'], 0, true);
                exit;
            }
            $this->log("login {$result}");
            $message = $result;
        } elseif ($row['locked_until'] > time()) {
            $message = 'locked';
        }

        $this->show_challenge($message, true);
    }

    private function show_challenge(string $message, bool $form): void
    {
        $this->add_texts('localization/');
        $this->include_stylesheet($this->local_skin_path() . '/focus_2fa.css');
        $this->view = ['message' => $message, 'form' => $form];
        $this->register_handler('plugin.focus_2fa_form', [$this, 'challenge_form']);
        $this->rc->set_task('login');
        $this->rc->action = '';
        $this->rc->output->set_env('task', 'login');
        $this->rc->output->set_env('action', '');
        $this->rc->output->set_pagetitle($this->gettext('title'));
        $this->rc->output->send('focus_2fa.challenge');
    }

    public function challenge_form()
    {
        $out = html::p('focus2fa-info', rcube::Q($this->gettext('challenge')));
        if ($this->view['message']) {
            $out .= html::div(['class' => 'boxerror', 'role' => 'alert'], rcube::Q($this->gettext($this->view['message'])));
        }
        if ($this->view['form']) {
            $out .= html::label(['for' => 'focus2fa-code'], rcube::Q($this->gettext('code')))
                . $this->code_field()
                . html::label('focus2fa-remember', (new html_checkbox(['name' => '_focus2fa_remember', 'id' => 'focus2fa-remember', 'value' => 1]))->show()
                    . ' ' . rcube::Q($this->gettext('remember')))
                . html::tag('button', ['type' => 'submit', 'class' => 'button mainaction btn btn-primary btn-lg'], rcube::Q($this->gettext('verify')))
                . html::p('focus2fa-hint', rcube::Q($this->gettext('lost')));
        }
        $out .= html::p('focus2fa-hint', html::a($this->rc->url(['_task' => 'logout', '_token' => $this->rc->get_request_token()]), rcube::Q($this->gettext('otheraccount'))));

        return $this->rc->output->form_tag(['id' => 'login-form', 'class' => 'focus2fa', 'method' => 'post', 'action' => './?_task=mail'], $out);
    }

    private function code_field(): string
    {
        return (new html_inputfield(['name' => '_focus2fa_code', 'id' => 'focus2fa-code', 'class' => 'form-control', 'autocomplete' => 'one-time-code',
            'autocapitalize' => 'off', 'spellcheck' => 'false', 'maxlength' => 20, 'required' => true, 'autofocus' => true]))->show();
    }

    /** Password email diganti: semua perangkat harus memasukkan kode lagi. */
    public function password_changed($args)
    {
        try {
            $this->open();
            $this->store->forget_devices($this->account);
        } catch (Throwable $e) {
            rcube::raise_error(['message' => $e->getMessage()], true, false);
        }

        return $args;
    }

    // ------------------------------------------------------------------ Settings

    public function settings_actions($args)
    {
        $this->add_texts('localization/');
        $this->include_stylesheet($this->local_skin_path() . '/focus_2fa.css');
        $args['actions'][] = ['action' => 'plugin.focus_2fa', 'class' => 'focus2fa', 'label' => 'title', 'title' => 'title', 'domain' => 'focus_2fa'];

        return $args;
    }

    public function page()
    {
        $this->add_texts('localization/');
        $this->register_handler('plugin.body', [$this, 'body']);
        $this->rc->output->set_pagetitle($this->gettext('title'));
        $this->rc->output->send('plugin');
    }

    public function save()
    {
        $this->add_texts('localization/');
        $this->open();
        $op = rcube_utils::get_input_string('_op', rcube_utils::INPUT_POST);
        $row = $this->store->get($this->account);
        $error = '';

        if (!$row && $op == 'start') {
            $pass = rcube_utils::get_input_string('_focus2fa_pass', rcube_utils::INPUT_POST, true);
            if ($pass !== '' && hash_equals((string) $this->rc->get_user_password(), $pass)) {
                $_SESSION['focus_2fa_new'] = $this->rc->encrypt(focus_2fa_totp::new_secret());
            } else {
                $error = 'wrongpass';
            }
        } elseif (!$row && $op == 'confirm' && !empty($_SESSION['focus_2fa_new'])) {
            $secret = $this->rc->decrypt($_SESSION['focus_2fa_new']);
            $code = preg_replace('/\s+/', '', rcube_utils::get_input_string('_focus2fa_code', rcube_utils::INPUT_POST));
            if (($step = focus_2fa_totp::match($secret, $code)) !== null) {
                $this->view['codes'] = $this->store->enable($this->account, $secret, $step);
                $_SESSION['focus_2fa'] = $this->mark($this->store->get($this->account));
                $this->rc->session->remove('focus_2fa_new');
                $this->log('enabled');
            } else {
                $error = 'wrong';
            }
        } elseif ($op == 'cancel') {
            $this->rc->session->remove('focus_2fa_new');
        } elseif ($row && $op == 'forget') {
            $this->store->forget_devices($this->account);
            $this->log('devices forgotten');
            $this->rc->output->show_message($this->gettext('forgotten'), 'confirmation');
        } elseif ($row && ($op == 'disable' || $op == 'backup')) {
            $result = $this->store->verify($row, rcube_utils::get_input_string('_focus2fa_code', rcube_utils::INPUT_POST));
            if ($result == 'wrong' || $result == 'locked') {
                $error = $result;
                $this->log("{$op} {$result}");
            } elseif ($op == 'disable') {
                $this->store->disable($this->account);
                $this->rc->session->remove('focus_2fa');
                $this->log('disabled');
                $this->rc->output->show_message($this->gettext('disabled'), 'confirmation');
            } else {
                $this->view['codes'] = $this->store->renew_backup($this->account);
                $this->log('backup codes renewed');
            }
        }

        if ($error) {
            $this->rc->output->show_message($this->gettext($error), 'error');
        }

        $this->rc->overwrite_action('plugin.focus_2fa');
        $this->page();
    }

    private function form(string $op, string $fields, string $label, string $class = 'btn-primary submit'): string
    {
        return $this->rc->output->form_tag(['method' => 'post', 'action' => './?_task=settings&_action=plugin.focus_2fa-save', 'class' => 'focus2fa-form'],
            $fields . html::tag('button', ['type' => 'submit', 'name' => '_op', 'value' => $op, 'class' => "btn {$class}"], rcube::Q($this->gettext($label))));
    }

    private function text(string $label, string $class = ''): string
    {
        return html::p($class ?: null, rcube::Q($this->gettext($label)));
    }

    public function body()
    {
        $row = $this->store->get($this->account);
        $label = static fn (string $for, string $text) => html::label($for, rcube::Q($text));

        if (!empty($this->view['codes'])) {
            $out = html::div('boxconfirmation', rcube::Q($this->gettext('enabled')))
                . $this->text('savecodes')
                . html::tag('pre', ['class' => 'focus2fa-codes'], implode("\n", $this->view['codes']))
                . html::p(null, html::a(['href' => './?_task=settings&_action=plugin.focus_2fa', 'class' => 'btn btn-primary'], rcube::Q($this->gettext('saved'))));
        } elseif ($row) {
            $out = html::div('boxconfirmation', rcube::Q($this->gettext('active')))
                . html::p(null, rcube::Q($this->gettext(['name' => 'counts', 'vars' => ['codes' => count($row['backup']), 'devices' => count($row['devices'])]])))
                . $this->form('forget', '', 'forget', 'btn-secondary')
                . html::tag('h3', null, rcube::Q($this->gettext('manage')))
                . $this->rc->output->form_tag(['method' => 'post', 'action' => './?_task=settings&_action=plugin.focus_2fa-save', 'class' => 'focus2fa-form'],
                    $label('focus2fa-code', $this->gettext('code')) . $this->code_field()
                    . html::tag('button', ['type' => 'submit', 'name' => '_op', 'value' => 'backup', 'class' => 'btn btn-secondary'], rcube::Q($this->gettext('newcodes')))
                    . ' ' . html::tag('button', ['type' => 'submit', 'name' => '_op', 'value' => 'disable', 'class' => 'btn btn-danger'], rcube::Q($this->gettext('disable'))));
        } elseif (!empty($_SESSION['focus_2fa_new'])) {
            $secret = $this->rc->decrypt($_SESSION['focus_2fa_new']);
            $out = $this->text('scan') . $this->qr($secret)
                . html::p(null, rcube::Q($this->gettext('manual')) . html::br() . html::tag('code', null, chunk_split($secret, 4, ' ')))
                . $this->form('confirm', $label('focus2fa-code', $this->gettext('codeapp')) . $this->code_field(), 'activate')
                . $this->form('cancel', '', 'cancel', 'btn-secondary');
        } else {
            $out = $this->text('intro') . $this->text('introimap', 'hint')
                . $this->form('start', $label('focus2fa-pass', $this->gettext('password'))
                    . (new html_passwordfield(['name' => '_focus2fa_pass', 'id' => 'focus2fa-pass', 'class' => 'form-control', 'autocomplete' => 'current-password', 'required' => true]))->show(), 'start');
        }

        return html::div(['id' => 'prefs-title', 'class' => 'boxtitle'], rcube::Q($this->gettext('title')))
            . html::div(['class' => 'box formcontainer scroller'], html::div(['class' => 'boxcontent formcontent focus2fa-box'], $out));
    }

    private function qr(string $secret): string
    {
        if (!extension_loaded('xmlwriter') || !class_exists('BaconQrCode\Writer')) {
            return '';   // kunci manual tetap tampil
        }
        $issuer = $this->rc->config->get('product_name');
        $uri = 'otpauth://totp/' . rawurlencode($issuer) . ':' . rawurlencode($this->account)
            . '?secret=' . $secret . '&issuer=' . rawurlencode($issuer);
        $svg = (new BaconQrCode\Writer(new BaconQrCode\Renderer\ImageRenderer(
            new BaconQrCode\Renderer\RendererStyle\RendererStyle(220, 2),
            new BaconQrCode\Renderer\Image\SvgImageBackEnd()
        )))->writeString($uri);

        return html::p(null, html::img(['src' => 'data:image/svg+xml;base64,' . base64_encode($svg), 'alt' => 'QR', 'class' => 'focus2fa-qr', 'width' => 220, 'height' => 220]));
    }
}
