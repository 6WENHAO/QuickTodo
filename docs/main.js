(() => {
  const root = document.documentElement;
  const toggle = document.getElementById('theme-toggle');
  const applyLabel = () => { if (toggle) toggle.setAttribute('aria-label', root.dataset.theme === 'dark' ? '切换到浅色模式' : '切换到深色模式'); };
  if (!root.dataset.theme) root.dataset.theme = (window.matchMedia && window.matchMedia('(prefers-color-scheme: dark)').matches) ? 'dark' : 'light';
  applyLabel();
  if (toggle) toggle.addEventListener('click', () => {
    root.dataset.theme = root.dataset.theme === 'dark' ? 'light' : 'dark';
    try { localStorage.setItem('qt-docs-theme', root.dataset.theme); } catch (e) {}
    applyLabel();
  });
  document.querySelectorAll('pre .copy').forEach((btn) => {
    btn.addEventListener('click', async () => {
      const pre = btn.closest('pre');
      const code = pre && pre.querySelector('code');
      if (!code) return;
      try { await navigator.clipboard.writeText(code.textContent); } catch (e) {}
      const old = btn.textContent; btn.textContent = '已复制';
      setTimeout(() => { btn.textContent = old; }, 1200);
    });
  });
  const links = Array.from(document.querySelectorAll('.sidebar a[href^="#"]'));
  const byId = new Map(links.map((a) => [a.getAttribute('href').slice(1), a]));
  const io = new IntersectionObserver((entries) => {
    entries.forEach((e) => {
      if (!e.isIntersecting) return;
      links.forEach((a) => a.classList.remove('active'));
      const a = byId.get(e.target.id);
      if (a) a.classList.add('active');
    });
  }, { rootMargin: '-18% 0px -67% 0px', threshold: 0 });
  document.querySelectorAll('main section[id]').forEach((s) => io.observe(s));
})();
