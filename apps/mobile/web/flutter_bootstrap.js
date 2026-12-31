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
  // Otherwise Chrome on Android moves the whole page up, with its title, to make room for the keyboard.
  if (navigator.userAgent.includes('Android')) {
    document.querySelector('meta[name=viewport]').content += ', interactive-widget=resizes-content';
  }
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

// When Enter closes the keyboard of an iPhone, Safari may not tell the new height, and Flutter
// would leave the place of the keyboard empty.
addEventListener('focusout', () => {
  for (const delay of [500, 1000]) setTimeout(() => visualViewport.dispatchEvent(new Event('resize')), delay);
});

_flutter.loader.load();
