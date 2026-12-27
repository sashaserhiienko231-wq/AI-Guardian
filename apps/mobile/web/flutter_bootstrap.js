{{flutter_js}}
{{flutter_build_config}}

const start = document.getElementById('start');
const text = document.getElementById('start-text');
const failed = () => {
  text.innerText =
    'Не вдалося завантажити AI Guardian. Перевірте інтернет і оновіть сторінку.\n' +
    'AI Guardian could not be loaded. Check the internet and reload the page.';
};
addEventListener('flutter-first-frame', () => start.remove(), { once: true });
// The loader is silent about files that did not arrive.
addEventListener('error', (event) => event.target.tagName === 'SCRIPT' && failed(), true);
addEventListener('unhandledrejection', failed);
_flutter.loader.load();
