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
_flutter.loader.load();
