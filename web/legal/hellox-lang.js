(function () {
  'use strict';

  var requested = new URLSearchParams(window.location.search).get('lang');
  var deviceLanguages = navigator.languages || [navigator.language || ''];
  var lang = requested === 'ar' || requested === 'en'
    ? requested
    : (String(deviceLanguages[0] || '').toLowerCase().indexOf('ar') === 0 ? 'ar' : 'en');

  document.documentElement.lang = lang;
  document.body.dir = lang === 'ar' ? 'rtl' : 'ltr';

  document.querySelectorAll('.lang-panel').forEach(function (panel) {
    panel.hidden = panel.getAttribute('data-lang') !== lang;
  });

  document.querySelectorAll('[data-lang-btn]').forEach(function (btn) {
    btn.classList.toggle('active', btn.getAttribute('data-lang-btn') === lang);
  });

  var subtitleEn = document.getElementById('header-subtitle-en');
  var subtitleAr = document.getElementById('header-subtitle-ar');
  if (subtitleEn && subtitleAr) {
    subtitleEn.hidden = lang === 'ar';
    subtitleAr.hidden = lang !== 'ar';
    if (lang === 'ar') {
      document.title = subtitleAr.textContent + ' — Hello Tuk-Tuk (HELLOX TECHNOLOGIES LTD)';
    }
  }
})();
