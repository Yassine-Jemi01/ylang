/* Shared YLang book navigation with page-aware language switching. */
(() => {
  'use strict';
  const HOME_URL = 'https://yassine-jemi01.github.io/ylang/';
  const BOOK_URL = HOME_URL + 'learn/';
  const ARABIC_BOOK_URL = BOOK_URL + 'ar/index.html';
  const ARABIC_HOME_URL = HOME_URL + 'ar/';
  const AR_TO_EN = {
    'index.html': 'index.html',
    'start-here.html': 'index.html',
    'introduction.html': 'introduction.html',
    'getting-started.html': 'getting-started.html',
    'hello-world.html': 'hello-world.html',
    'compiler-workflow.html': 'compiler-workflow.html',
    'language-basics.html': 'language-basics.html',
    'types.html': 'types.html',
    'modules.html': 'modules.html',
    'standard-library.html': 'standard-library.html',
    'platform-support.html': 'platform-support.html',
    'binary-io.html': 'binary-io.html',
    'voice-audio.html': 'voice-audio.html',
    'tui.html': 'tui.html',
    'gui-game2d.html': 'gui-game2d.html',
    'cli.html': 'reference/CLI.html',
    'json.html': 'reference/JSON.html',
    'http.html': 'reference/HTTP.html',
    'diagnostics.html': 'reference/error-codes.html',
    'security.html': 'reference/SECURITY.html',
    'windows.html': 'reference/WINDOWS.html'
  };
  const EN_TO_AR = {
    'index.html': 'start-here.html',
    'introduction.html': 'introduction.html',
    'getting-started.html': 'getting-started.html',
    'hello-world.html': 'hello-world.html',
    'compiler-workflow.html': 'compiler-workflow.html',
    'language-basics.html': 'language-basics.html',
    'types.html': 'types.html',
    'modules.html': 'modules.html',
    'standard-library.html': 'standard-library.html',
    'platform-support.html': 'platform-support.html',
    'binary-io.html': 'binary-io.html',
    'voice-audio.html': 'voice-audio.html',
    'tui.html': 'tui.html',
    'gui-game2d.html': 'gui-game2d.html',
    'reference/CLI.html': 'cli.html',
    'reference/JSON.html': 'json.html',
    'reference/HTTP.html': 'http.html',
    'reference/error-codes.html': 'diagnostics.html',
    'reference/SECURITY.html': 'security.html',
    'reference/WINDOWS.html': 'windows.html',
    'gui-game2d.html': 'gui-game2d.html',
    'reference/GAME2D.html': 'gui-game2d.html',
    'reference/GUI-API-SPEC.html': 'gui-game2d.html',
    'reference/MODULE-SYSTEM-SPEC.html': 'modules.html',
    'reference/BACKEND-ROADMAP.html': 'compiler-workflow.html'
  };

  function relativeBookPath() {
    const marker = '/learn/';
    const index = window.location.pathname.indexOf(marker);
    if (index < 0) return 'index.html';
    let path = decodeURIComponent(window.location.pathname.slice(index + marker.length));
    if (!path || path.endsWith('/')) path += 'index.html';
    return path;
  }

  function languageTarget(isArabic) {
    const path = relativeBookPath();
    if (isArabic) {
      const slug = path.startsWith('ar/') ? path.slice(3) : path;
      return BOOK_URL + (AR_TO_EN[slug] || 'index.html');
    }
    if (path.startsWith('ar/')) return BOOK_URL + path;
    return BOOK_URL + 'ar/' + (EN_TO_AR[path] || 'start-here.html');
  }

  function addSharedTheme() {
    if (document.querySelector('link[data-ylang-shared-theme]')) return;
    const link = document.createElement('link');
    link.rel = 'stylesheet';
    link.href = HOME_URL + 'assets/site-theme.css';
    link.setAttribute('data-ylang-shared-theme', 'true');
    document.head.append(link);
  }

  function setBookLanguage() {
    const isArabic = relativeBookPath().startsWith('ar/');
    document.documentElement.lang = isArabic ? 'ar' : 'en';
    document.documentElement.dir = isArabic ? 'rtl' : 'ltr';
    if (isArabic) document.body.classList.add('ylang-ar');
  }

  function localizeArabicChrome() {
    if (!relativeBookPath().startsWith('ar/')) return;
    const labels = new Map([
      ['Toggle Sidebar', 'إظهار قائمة الفصول أو إخفاؤها'],
      ['Select book language', 'اختيار لغة الكتاب'],
      ['YLang homepage', 'الصفحة الرئيسية لـ YLang'],
      ['Change theme', 'تغيير المظهر'],
      ['Search', 'البحث في الكتاب'],
      ['Print this book', 'طباعة الكتاب'],
      ['Copy to clipboard', 'نسخ إلى الحافظة'],
      ['Edit this page', 'تعديل هذه الصفحة'],
      ['Previous chapter', 'الفصل السابق'],
      ['Next chapter', 'الفصل التالي']
    ]);
    document.querySelectorAll('[title], [aria-label]').forEach((element) => {
      for (const attribute of ['title', 'aria-label']) {
        const value = element.getAttribute(attribute);
        if (value && labels.has(value)) element.setAttribute(attribute, labels.get(value));
      }
    });
    const search = document.querySelector('#searchbar');
    if (search) search.setAttribute('placeholder', 'ابحث في الكتاب...');
  }

  function addLanguageSwitcher() {
    if (document.querySelector('.language-switcher')) return;
    const toolbar = document.querySelector('#menu-bar .left-buttons') || document.querySelector('#menu-bar');
    if (!toolbar) return;
    const isArabic = relativeBookPath().startsWith('ar/');
    const details = document.createElement('details');
    details.className = 'language-switcher';
    const summary = document.createElement('summary');
    summary.textContent = isArabic ? 'AR' : 'EN';
    summary.setAttribute('aria-label', 'Select book language');
    const menu = document.createElement('div');
    menu.className = 'language-menu';
    const choices = [
      { label: 'English (EN)', href: languageTarget(true), lang: 'en', current: !isArabic },
      { label: 'العربية (AR)', href: languageTarget(false), lang: 'ar', current: isArabic }
    ];
    for (const choice of choices) {
      const link = document.createElement('a');
      link.href = choice.href;
      link.lang = choice.lang;
      link.hreflang = choice.lang;
      link.textContent = choice.label;
      if (choice.current) link.setAttribute('aria-current', 'page');
      menu.append(link);
    }
    details.append(summary, menu);
    toolbar.append(details);
  }

  function addHomeLink() {
    if (document.querySelector('.ylang-home-link')) return;
    const toolbar = document.querySelector('#menu-bar .left-buttons') || document.querySelector('#menu-bar');
    if (!toolbar) return;
    const link = document.createElement('a');
    link.className = 'ylang-home-link';
    link.href = relativeBookPath().startsWith('ar/') ? ARABIC_HOME_URL : HOME_URL;
    link.setAttribute('aria-label', relativeBookPath().startsWith('ar/') ? 'الصفحة الرئيسية لـ YLang' : 'YLang homepage');
    link.title = relativeBookPath().startsWith('ar/') ? 'بوابة وثائق YLang العربية' : 'YLang homepage';
    const mark = document.createElement('img');
    mark.src = HOME_URL + 'ylang-mark.svg';
    mark.alt = '';
    mark.width = 24;
    mark.height = 24;
    const label = document.createElement('span');
    label.className = 'ylang-home-label';
    label.textContent = 'YLang';
    link.append(mark, label);
    toolbar.prepend(link);
  }


  function setupBookScrollReveal() {
    if (window.matchMedia('(prefers-reduced-motion: reduce)').matches) return;
    if (!('IntersectionObserver' in window)) return;

    if (window.matchMedia('print').matches || /(?:^|\/)print\.html$/.test(window.location.pathname)) return;
    window.addEventListener('beforeprint', () => {
      document.documentElement.classList.remove('ylang-scroll-ready');
      document.querySelectorAll('.ylang-scroll-reveal').forEach((block) => {
        block.classList.add('is-visible');
      });
    });
    const main = document.querySelector('.content main');
    if (!main) return;
    const blocks = Array.from(main.children);
    if (!blocks.length) return;

    document.documentElement.classList.add('ylang-scroll-ready');
    const observer = new IntersectionObserver((entries) => {
      entries.forEach((entry) => {
        if (!entry.isIntersecting) return;
        entry.target.classList.add('is-visible');
        observer.unobserve(entry.target);
      });
    }, { threshold: 0.08, rootMargin: '0px 0px -40px 0px' });

    blocks.forEach((block) => {
      block.classList.add('ylang-scroll-reveal');
      observer.observe(block);
    });
  }

  function setupBookPrint() {
    const printPage = /(?:^|\/)print\.html$/.test(window.location.pathname);
    if (!printPage) {
      const link = document.querySelector('#print-button, a[href$="print.html"]');
      if (link) {
        const target = new URL(link.getAttribute('href'), window.location.href);
        target.searchParams.set('ylang-print', '1');
        link.href = target.href;
      }
      return;
    }
    const main = document.querySelector('.content main');
    if (!main) return;
    const button = document.createElement('button');
    button.type = 'button';
    button.className = 'ylang-print-action';
    button.textContent = relativeBookPath().startsWith('ar/') ? 'طباعة / حفظ PDF' : 'Print / Save PDF';
    button.addEventListener('click', () => window.print());
    main.before(button);
    if (new URLSearchParams(window.location.search).has('ylang-print')) {
      const ready = document.fonts ? document.fonts.ready.catch(() => {}) : Promise.resolve();
      ready.then(() => {
        const images = Array.from(main.querySelectorAll('img'));
        return Promise.all(images.map((img) => img.complete ? Promise.resolve() : new Promise((resolve) => {
          img.addEventListener('load', resolve, { once: true });
          img.addEventListener('error', resolve, { once: true });
        })));
      }).then(() => requestAnimationFrame(() => requestAnimationFrame(() => {
        window.print();
      })));
    }
  }

  function initialize() {
    addSharedTheme();
    setBookLanguage();
    localizeArabicChrome();
    addHomeLink();
    addLanguageSwitcher();
    setupBookScrollReveal();
    setupBookPrint();
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', initialize, { once: true });
  } else {
    initialize();
  }
})();
