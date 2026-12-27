{{flutter_js}}
{{flutter_build_config}}

const start = document.getElementById('start');
addEventListener('flutter-first-frame', () => start.remove(), { once: true });
_flutter.loader.load().catch((error) => {
  console.error(error);
  document.getElementById('start-text').innerText =
    'Не вдалося завантажити AI Guardian. Перевірте інтернет і оновіть сторінку.\n' +
    'AI Guardian could not be loaded. Check the internet and reload the page.';
});
