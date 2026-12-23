/* Focus Ringkas: tampilkan email di tempat daftar, dengan tombol kembali. */
$(function () {
    var frame = $('#messagecontframe'), list = $('#layout-list');

    // hanya halaman daftar email
    if (!window.rcmail || rcmail.task != 'mail' || !frame.length || !list.length) {
        return;
    }

    var body = $(document.body).addClass('focus-wide'),
        go_back = function () {
            if (!body.hasClass('focus-reading')) {
                return;
            }
            body.removeClass('focus-reading');
            if (rcmail.message_list) {
                rcmail.message_list.clear_selection();
            }
            rcmail.show_contentframe(false);
            $('#messagelist').trigger('focus');
        },
        on_key = function (e) {
            // Esc yang sedang menutup dialog/menu tidak ikut menutup email
            if (e.key == 'Escape' && !$('.ui-dialog:visible, .popover:visible').length) {
                go_back();
            }
        };

    $('<a class="button icon back-list-button focus-back" href="#back" role="button">')
        .append($('<span class="inner">').text(rcmail.gettext('back')))
        .on('click', function () { go_back(); return false; })
        .prependTo('#layout-content > .header');

    frame.on('load', function () {
        var href = '';
        try {
            href = this.contentWindow.location.href;
            $(this.contentWindow.document).on('keydown', on_key);
        } catch (e) { /* abaikan */ }

        body.toggleClass('focus-reading', /[?&]_action=(preview|show)\b/.test(href));
    });

    $(document).on('keydown', on_key);
    // pindah folder / cari: kembali ke daftar
    rcmail.addEventListener('beforelist', function () { body.removeClass('focus-reading'); });
    rcmail.addEventListener('beforesearch', function () { body.removeClass('focus-reading'); });
});
