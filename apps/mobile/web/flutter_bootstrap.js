{{flutter_js}}
{{flutter_build_config}}

const start = document.getElementById('start');
const text = document.getElementById('start-text');
const failed = () => {
  text.innerText =
    'Не вдалося завантажити AI Guardian. Перевірте інтернет і оновіть сторінку.\n' +
    'AI Guardian could not be loaded. Check the internet and reload the page.';
};
addEventListener('flutter-first-frame', () => {
  start.remove();
  // Only a screen reader finds this button of Flutter, which has an English name. See main.dart.
  document.querySelector('flt-semantics-placeholder')?.setAttribute('aria-label',
    'Увімкнути опис для екранного диктора. Turn on the description for screen readers.');
}, { once: true });
// The loader is silent about files that did not arrive.
addEventListener('error', (event) => event.target.tagName === 'SCRIPT' && failed(), true);
addEventListener('unhandledrejection', failed);

// A phone takes the graphics from a page that nobody looks at. Flutter asks for new ones at once and
// gives up when there are none yet (flutter/flutter, issue 199101). Then only a new start helps.
let graphics;
for (const canvas of [HTMLCanvasElement, globalThis.OffscreenCanvas]) {
  if (!canvas) continue;
  const getContext = canvas.prototype.getContext;
  canvas.prototype.getContext = function (kind, options) {
    const context = getContext.call(this, kind, options);
    if (context && kind.startsWith('webgl')) graphics = context;
    return context;
  };
}
document.addEventListener('visibilitychange', () => {
  if (!document.hidden && graphics?.isContextLost()) location.reload();
});


const fix = Number(new URLSearchParams(location.search).get('fix'));
const view = visualViewport, round = Math.round;
const state = () => `view ${round(view.height)} pan ${round(view.offsetTop)} page ${round(view.pageTop)} inner ${innerHeight}` +
  ` client ${document.documentElement.clientHeight} y ${round(scrollY)} ${document.activeElement?.tagName}` +
  ` at ${round(document.activeElement?.getBoundingClientRect().top ?? -1)}`;
const log = (what) => fetch('/log/' + encodeURIComponent(`${location.search}${location.hash} ${round(performance.now())} ${what}: ${state()}`), { cache: 'no-store' }).catch(() => {});
for (const [target, name, events] of [[view, 'view', ['resize', 'scroll']], [window, 'window', ['resize', 'scroll']], [document, 'page', ['focusin', 'focusout']]]) {
  for (const event of events) target.addEventListener(event, () => log(`${name} ${event}`));
}
let last;
setInterval(() => { const now = state(); if (now !== last) { last = now; log('changed'); } }, 100);
if (fix & 1) document.addEventListener('focusout', () => {
  for (const delay of [400, 1000]) setTimeout(() => { log('asks again'); view.dispatchEvent(new Event('resize')); }, delay);
});
if (fix & 2) {
  const back = () => { if (view.scale === 1 && (view.offsetTop > 0 || scrollY > 0)) scrollTo(0, 0); };
  view.addEventListener('scroll', back);
  view.addEventListener('resize', back);
}
_flutter.loader.load();
