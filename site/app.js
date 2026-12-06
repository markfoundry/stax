/* Stax page: the screenshot theme toggle, rail controls that hide when nothing scrolls, and the copy button. */
(() => {
  'use strict';
  const $ = (s, r = document) => r.querySelector(s);
  const $$ = (s, r = document) => [...r.querySelectorAll(s)];

  const gal = $('#screens');
  if (gal) {
    const imgs = $$('img[data-dark]', gal);
    const btns = $$('[data-look]', gal);
    const preload = () => imgs.forEach((i) => { new Image().src = i.dataset.light; });
    btns.forEach((b) => {
      b.addEventListener('pointerenter', preload, { once: true });
      b.addEventListener('focus', preload, { once: true });
      b.addEventListener('click', () => {
        btns.forEach((x) => x.setAttribute('aria-pressed', String(x === b)));
        imgs.forEach((i) => { i.src = i.dataset[b.dataset.look]; });
      });
    });
    const rail = $('[data-rail]', gal), ctl = $('.railctl', gal);
    const fit = () => { ctl.hidden = rail.scrollWidth <= rail.clientWidth + 4; };
    fit();
    addEventListener('resize', fit);
    addEventListener('load', fit);
  }

  $$('[data-copy]').forEach((b) => {
    const src = $(b.dataset.copy), label = $('span', b), status = $('#copy-status');
    b.addEventListener('click', async () => {
      try {
        await navigator.clipboard.writeText(src.textContent.trim());
        label.textContent = 'Copied';
        if (status) status.textContent = 'Commands copied to the clipboard';
      } catch (_) {
        const r = document.createRange();
        r.selectNodeContents(src);
        const s = getSelection();
        s.removeAllRanges();
        s.addRange(r);
        label.textContent = 'Press copy';
      }
      setTimeout(() => { label.textContent = 'Copy'; }, 1800);
    });
  });
})();
