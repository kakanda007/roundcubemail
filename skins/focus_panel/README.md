Tema Focus untuk Roundcube 1.7
==============================

- `focus_panel`: tiga panel terpisah (folder, daftar, isi).
- `focus_ringkas`: daftar selebar layar, satu baris per email; email dibuka di tempat daftar (Esc atau tombol kembali).

Turunan dari skin Elastic (c) The Roundcube Dev Team, dibuat oleh Aleksander Machniak.
Lisensi sama: Creative Commons Attribution-ShareAlike 3.0, http://creativecommons.org/licenses/by-sa/3.0/

Kedua tema memakai template, font, dan JavaScript dari `skins/elastic`, jadi folder itu harus tetap ada.
`focus_ringkas` menimpa `templates/includes/footer.html` untuk memuat `focus.js`;
bandingkan file itu dengan versi Elastic setiap kali Roundcube di-upgrade.

Kompilasi (dari folder `skins`, butuh `npm i less@4.2 less-plugin-clean-css@1.5.1`), ulangi untuk kedua tema dan setelah upgrade Roundcube:

    npx lessc --rewrite-urls=all focus_panel/styles/styles.less focus_panel/styles/styles.css
    npx lessc --rewrite-urls=all --clean-css="--s1 --advanced" focus_panel/styles/styles.less focus_panel/styles/styles.min.css

`styles.css` harus ikut ada: Roundcube memakainya untuk menemukan tema, lalu menyajikan versi `.min.css`.
