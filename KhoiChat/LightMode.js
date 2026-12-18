// KhoiChat light mode: display-only optimisation injected into chatgpt.com.
// It never sends messages, never reads cookies/tokens, and never calls any
// ChatGPT API. It only collapses older turns already rendered on the page,
// reduces expensive paint effects, and reports the composer draft + scroll
// position to the native shell so a WebContent crash does not lose work.
(function () {
  if (window.__khoiChatInstalled) { return; }
  window.__khoiChatInstalled = true;

  var state = {
    enabled: true,
    visibleTurns: 12,
    extraShown: 0,
    fontScale: 1.0,
    applying: false,
    lastTurnCount: -1
  };

  var STYLE_ID = 'khoi-chat-light-style';
  var BUTTON_ID = 'khoi-chat-show-older';

  function post(payload) {
    try {
      if (window.webkit && window.webkit.messageHandlers &&
          window.webkit.messageHandlers.khoiChat) {
        window.webkit.messageHandlers.khoiChat.postMessage(payload);
      }
    } catch (e) { /* native bridge unavailable */ }
  }

  // ChatGPT scrolls an inner container, not the window, so window.scrollY
  // stays 0. Find the element that actually scrolls the conversation.
  function scrollContainer() {
    var candidates = document.querySelectorAll('main, main div');
    var best = null;
    var bestRoom = 0;
    Array.prototype.forEach.call(candidates, function (el) {
      var room = el.scrollHeight - el.clientHeight;
      if (room > bestRoom && el.clientHeight > 200) {
        var overflow = window.getComputedStyle(el).overflowY;
        if (overflow === 'auto' || overflow === 'scroll') {
          best = el;
          bestRoom = room;
        }
      }
    });
    return best;
  }

  function scrollContainerBy(delta) {
    var container = scrollContainer();
    if (container) { container.scrollTop += delta; }
    else { window.scrollBy(0, delta); }
  }

  function ensureStyle() {
    if (document.getElementById(STYLE_ID)) { return; }
    var style = document.createElement('style');
    style.id = STYLE_ID;
    style.textContent = [
      'html.khoi-light *, html.khoi-light *::before, html.khoi-light *::after {',
      '  -webkit-tap-highlight-color: transparent;',
      '}',
      'html.khoi-light body { overscroll-behavior-y: contain; }',
      // Backdrop blur and big shadows are the most expensive paint effects
      // on long threads; flatten them in light mode.
      'html.khoi-light [class*="backdrop-blur"],',
      'html.khoi-light [style*="backdrop-filter"] {',
      '  backdrop-filter: none !important;',
      '  -webkit-backdrop-filter: none !important;',
      '}',
      'html.khoi-light article, html.khoi-light [data-testid^="conversation-turn"] {',
      '  content-visibility: auto;',
      '  contain-intrinsic-size: auto 240px;',
      '}',
      'html.khoi-light pre, html.khoi-light table {',
      '  content-visibility: auto;',
      '  contain-intrinsic-size: auto 160px;',
      '}',
      '#' + BUTTON_ID + ' {',
      '  display: block; margin: 16px auto; padding: 9px 18px;',
      '  border-radius: 999px; border: 1px solid rgba(128,128,128,.45);',
      '  background: rgba(128,128,128,.14); color: inherit;',
      '  font: 500 14px -apple-system, system-ui, sans-serif;',
      '  -webkit-appearance: none; appearance: none;',
      '}'
    ].join('\n');
    (document.head || document.documentElement).appendChild(style);
  }

  function findTurns() {
    var turns = Array.prototype.slice.call(
      document.querySelectorAll('[data-testid^="conversation-turn"]'));
    if (turns.length < 2) {
      turns = Array.prototype.slice.call(document.querySelectorAll('main article'));
    }
    // Keep only outermost turns (drop nested matches) in O(n * depth).
    var turnSet = new Set(turns);
    return turns.filter(function (el) {
      var parent = el.parentElement;
      while (parent) {
        if (turnSet.has(parent)) { return false; }
        parent = parent.parentElement;
      }
      return true;
    });
  }

  function removeButton() {
    var button = document.getElementById(BUTTON_ID);
    if (button && button.parentNode) { button.parentNode.removeChild(button); }
  }

  function showAll(turns) {
    turns.forEach(function (el) {
      if (el.dataset.khoiHidden === '1') {
        el.style.display = '';
        delete el.dataset.khoiHidden;
      }
    });
    removeButton();
  }

  function apply() {
    if (state.applying || !document.body) { return; }
    state.applying = true;
    try {
      ensureStyle();
      if (document.documentElement.classList.contains('khoi-light') !==
          state.enabled) {
        document.documentElement.classList.toggle(
          'khoi-light', state.enabled);
      }
      var fontSize = (16 * state.fontScale).toFixed(1) + 'px';
      if (document.documentElement.style.fontSize !== fontSize) {
        document.documentElement.style.fontSize = fontSize;
      }

      var turns = findTurns();
      if (!state.enabled) { showAll(turns); return; }

      // Lazy-decode images so old screenshots do not block first paint.
      var images = document.querySelectorAll('main img:not([data-khoi-lazy])');
      Array.prototype.forEach.call(images, function (img) {
        img.dataset.khoiLazy = '1';
        if (!img.complete) { img.loading = 'lazy'; }
        img.decoding = 'async';
      });

      var keep = state.visibleTurns + state.extraShown;
      var hiddenCount = Math.max(0, turns.length - keep);
      turns.forEach(function (el, index) {
        var shouldHide = index < hiddenCount;
        if (shouldHide && el.dataset.khoiHidden !== '1') {
          el.style.display = 'none';
          el.dataset.khoiHidden = '1';
        } else if (!shouldHide && el.dataset.khoiHidden === '1') {
          el.style.display = '';
          delete el.dataset.khoiHidden;
        }
      });

      if (hiddenCount > 0 && turns[hiddenCount] &&
          turns[hiddenCount].parentNode) {
        var label = 'Hiện thêm tin cũ (' + hiddenCount + ' lượt đang gập)';
        var existing = document.getElementById(BUTTON_ID);
        if (existing &&
            existing.parentNode === turns[hiddenCount].parentNode &&
            existing.nextSibling === turns[hiddenCount]) {
          // Already in place: updating text only avoids a mutation loop
          // where re-inserting the button retriggers the observer forever.
          // The click handler reads the current count from dataset, so a
          // reused button never acts on a stale hiddenCount closure.
          existing.dataset.hiddenCount = String(hiddenCount);
          if (existing.textContent !== label) {
            existing.textContent = label;
          }
        } else {
          removeButton();
          var button = document.createElement('button');
          button.id = BUTTON_ID;
          button.type = 'button';
          button.textContent = label;
          button.dataset.hiddenCount = String(hiddenCount);
          button.addEventListener('click', function () {
            var beforeTop = button.getBoundingClientRect().top;
            var wasHidden = parseInt(button.dataset.hiddenCount, 10) || 0;
            state.extraShown += 10;
            state.lastTurnCount = -1;
            apply();
            var firstVisible = findTurns()[Math.max(0, wasHidden - 10)];
            if (firstVisible) {
              var afterTop = firstVisible.getBoundingClientRect().top;
              scrollContainerBy(afterTop - beforeTop);
            }
          });
          turns[hiddenCount].parentNode.insertBefore(
            button, turns[hiddenCount]);
        }
      } else {
        removeButton();
      }

      if (turns.length !== state.lastTurnCount) {
        state.lastTurnCount = turns.length;
        post({ type: 'stats', turns: turns.length, hidden: hiddenCount });
      }
    } finally {
      state.applying = false;
    }
  }

  var applyTimer = null;
  function scheduleApply() {
    if (applyTimer) { return; }
    applyTimer = setTimeout(function () {
      applyTimer = null;
      apply();
    }, 350);
  }

  function startObserver() {
    if (!document.body) {
      document.addEventListener('DOMContentLoaded', startObserver);
      return;
    }
    var observer = new MutationObserver(function () {
      if (!state.applying) { scheduleApply(); }
    });
    observer.observe(document.body, { childList: true, subtree: true });
    apply();
  }

  // JS error reporting for diagnostics: message + source file only,
  // truncated, no page content. Helps tell a page crash from a network
  // failure when the owner exports the in-app log.
  var jsErrorCount = 0;
  function reportJsError(message, source) {
    if (jsErrorCount >= 20) { return; }
    jsErrorCount += 1;
    post({
      type: 'jserror',
      message: String(message || '').slice(0, 200),
      source: String(source || '').split('?')[0].slice(0, 120)
    });
  }
  window.addEventListener('error', function (event) {
    reportJsError(event.message, event.filename);
  });
  window.addEventListener('unhandledrejection', function (event) {
    var reason = event.reason;
    reportJsError(
      reason && reason.message ? reason.message : String(reason), '');
  });

  // Draft + scroll reporting (throttled) for crash recovery.
  var draftTimer = null;
  document.addEventListener('input', function (event) {
    var target = event.target;
    if (!target) { return; }
    var isComposer = target.tagName === 'TEXTAREA' ||
      target.getAttribute('contenteditable') === 'true';
    if (!isComposer) { return; }
    if (draftTimer) { clearTimeout(draftTimer); }
    draftTimer = setTimeout(function () {
      var text = target.tagName === 'TEXTAREA'
        ? target.value : (target.innerText || '');
      post({ type: 'draft', text: text || '', url: location.href });
    }, 500);
  }, true);

  var scrollTimer = null;
  // Capture phase: inner-container scroll events do not bubble to window.
  document.addEventListener('scroll', function () {
    if (scrollTimer) { return; }
    scrollTimer = setTimeout(function () {
      scrollTimer = null;
      var container = scrollContainer();
      var y = container ? container.scrollTop : window.scrollY;
      post({ type: 'scroll', y: y, url: location.href });
    }, 1000);
  }, { passive: true, capture: true });

  window.__khoiChatRestoreScroll = function (y) {
    var container = scrollContainer();
    if (container) { container.scrollTop = y; return true; }
    window.scrollTo(0, y);
    return true;
  };

  window.__khoiChatSetLight = function (enabled, visibleTurns, fontScale) {
    state.enabled = !!enabled;
    if (visibleTurns) { state.visibleTurns = visibleTurns; }
    if (fontScale) { state.fontScale = fontScale; }
    state.extraShown = 0;
    state.lastTurnCount = -1;
    apply();
  };

  window.__khoiChatRestoreDraft = function (text) {
    if (!text) { return false; }
    var composer = document.querySelector('textarea') ||
      document.querySelector('[contenteditable="true"]');
    if (!composer) { return false; }
    var current = composer.tagName === 'TEXTAREA'
      ? composer.value : (composer.innerText || '');
    if (current && current.trim().length > 0) { return false; }
    // Restore without focusing, so recovery does not pop the keyboard up.
    // The native value setter + input event is what React-controlled
    // textareas listen to; a plain .value assignment is ignored.
    if (composer.tagName === 'TEXTAREA') {
      var setter = Object.getOwnPropertyDescriptor(
        window.HTMLTextAreaElement.prototype, 'value').set;
      setter.call(composer, text);
    } else {
      composer.textContent = text;
    }
    composer.dispatchEvent(new Event('input', { bubbles: true }));
    return true;
  };

  startObserver();
})();
