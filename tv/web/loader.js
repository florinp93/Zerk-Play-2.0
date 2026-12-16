(function () {
  var script = document.currentScript || document.scripts[document.scripts.length - 1];
  var base = script.src.replace(/[^\/]*$/, '');
  window.zerkTvAssets = base;

  if (!Array.prototype.at) {
    Object.defineProperty(Array.prototype, 'at', { configurable: true, writable: true, value: function (index) {
      index = Number(index) || 0;
      if (!isFinite(index)) return undefined;
      index = index < 0 ? Math.ceil(index) : Math.floor(index);
      if (index < 0) index += this.length;
      return index < 0 || index >= this.length ? undefined : this[index];
    }});
  }
  if (!String.prototype.trimStart) {
    Object.defineProperty(String.prototype, 'trimStart', { configurable: true, writable: true, value: String.prototype.trimLeft || function () { return String(this).replace(/^\s+/, ''); } });
  }
  if (!String.prototype.trimEnd) {
    Object.defineProperty(String.prototype, 'trimEnd', { configurable: true, writable: true, value: String.prototype.trimRight || function () { return String(this).replace(/\s+$/, ''); } });
  }
  if (!window.AbortController) {
    window.AbortSignal = function () { this.aborted = false; this.onabort = null; };
    AbortSignal.prototype.addEventListener = function () {};
    AbortSignal.prototype.removeEventListener = function () {};
    window.AbortController = function () { this.signal = new AbortSignal(); };
    AbortController.prototype.abort = function () { this.signal.aborted = true; };
  }

  var head = document.head || document.getElementsByTagName('head')[0];
  if (!document.querySelector('meta[name=viewport]')) {
    var meta = document.createElement('meta');
    meta.name = 'viewport';
    meta.content = 'width=device-width, initial-scale=1';
    head.appendChild(meta);
  }
  var css = document.createElement('link');
  css.rel = 'stylesheet';
  css.href = base + 'app.css';
  head.appendChild(css);

  function start() {
    var splash = document.getElementById('splash');
    if (splash) splash.parentNode.removeChild(splash);
    var holder = document.createElement('div');
    holder.innerHTML = '<svg width="0" height="0" style="position:absolute"><filter id="request-tint">' +
      '<feColorMatrix type="matrix" values="0.55 0.35 0.10 0 0  0.25 0.65 0.10 0 0  0.25 0.35 0.40 0 0  0 0 0 1 0"/>' +
      '</filter></svg>';
    document.body.insertBefore(holder.firstChild, document.body.firstChild);
    var main = document.createElement('script');
    main.src = base + 'main.dart.js';
    document.body.appendChild(main);
  }
  if (document.body) start(); else document.addEventListener('DOMContentLoaded', start);
})();
