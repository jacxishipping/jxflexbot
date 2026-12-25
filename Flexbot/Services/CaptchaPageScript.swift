//
//  CaptchaPageScript.swift
//  Flexbot
//
//  Injected into Amazon pages to recognise CAPTCHA challenges and place solved answers back into the page.
//

import Foundation

enum CaptchaPageScript {
    static let messageHandlerName = "flexbotCaptcha"

    static let source = #"""
(function () {
  if (window.__flexbotCaptchaInstalled) { return; }
  window.__flexbotCaptchaInstalled = true;

  var IMAGE_INPUT_SELECTORS = [
    '#auth-captcha-guess',
    'input[name="guess"]',
    'input[name="captcha"]',
    '#captcha-input',
    'input[id*="captcha" i]',
    'input[name*="captcha" i]'
  ];
  var IMAGE_SELECTORS = [
    '#auth-captcha-image',
    'img[id*="captcha" i]',
    'img[src*="captcha" i]',
    'img[alt*="captcha" i]'
  ];
  var SUBMIT_SELECTORS = [
    '#signInSubmit',
    '#continue',
    '#auth-signin-button',
    'button[type="submit"]',
    'input[type="submit"]',
    'button'
  ];

  var lastSignature = null;
  var lastCompletedURL = null;
  var unsupportedSince = 0;

  function send(payload) {
    try {
      if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.flexbotCaptcha) {
        window.webkit.messageHandlers.flexbotCaptcha.postMessage(payload);
      }
    } catch (e) {}
  }

  function collectDocs() {
    var docs = [];
    function visit(doc, depth) {
      if (!doc || depth > 4) { return; }
      docs.push(doc);
      var frames = doc.querySelectorAll('iframe');
      for (var i = 0; i < frames.length; i++) {
        try {
          var child = frames[i].contentDocument;
          if (child) { visit(child, depth + 1); }
        } catch (e) {}
      }
    }
    visit(document, 0);
    return docs;
  }

  function isVisible(el) {
    if (!el) { return false; }
    try {
      var view = el.ownerDocument && el.ownerDocument.defaultView ? el.ownerDocument.defaultView : window;
      var style = view.getComputedStyle(el);
      if (style && (style.display === 'none' || style.visibility === 'hidden' || Number(style.opacity) === 0)) { return false; }
    } catch (e) {}
    try {
      var rect = el.getBoundingClientRect();
      return rect.width > 0 && rect.height > 0;
    } catch (e) { return false; }
  }

  function findVisible(docs, selectors) {
    for (var d = 0; d < docs.length; d++) {
      for (var s = 0; s < selectors.length; s++) {
        var list;
        try { list = docs[d].querySelectorAll(selectors[s]); } catch (e) { continue; }
        for (var i = 0; i < list.length; i++) {
          if (isVisible(list[i]) && !list[i].disabled) { return list[i]; }
        }
      }
    }
    return null;
  }

  function findImageChallenge(docs) {
    var input = findVisible(docs, IMAGE_INPUT_SELECTORS);
    if (!input) { return null; }
    var image = findVisible(docs, IMAGE_SELECTORS);
    if (!image) { return null; }
    var src = image.currentSrc || image.src || '';
    if (!src) { return null; }
    var doc = input.ownerDocument;
    var pageURL = location.href;
    try { if (doc && doc.location && doc.location.href) { pageURL = doc.location.href; } } catch (e) {}
    return {
      kind: 'imageText',
      pageURL: pageURL,
      imageURL: src,
      signature: 'imageText|' + src + '|' + pageURL
    };
  }

  function findArkose(docs) {
    var uuidPattern = /[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/;
    for (var d = 0; d < docs.length; d++) {
      var frames;
      try { frames = docs[d].querySelectorAll('iframe'); } catch (e) { continue; }
      for (var i = 0; i < frames.length; i++) {
        var frame = frames[i];
        var src = frame.getAttribute('src') || '';
        if (!/arkoselabs\.com|funcaptcha|arkose/i.test(src)) { continue; }
        var url;
        try { url = new URL(src, docs[d].baseURI || location.href); } catch (e) { continue; }

        var publicKey = null;
        var match = src.match(uuidPattern);
        if (match) { publicKey = match[0]; }
        if (!publicKey) {
          var parts = url.pathname.split('/').filter(Boolean);
          for (var p = 0; p < parts.length; p++) {
            if (/^[A-Za-z0-9-]{16,}$/.test(parts[p])) { publicKey = parts[p]; break; }
          }
        }
        if (!publicKey) { continue; }

        var blob = '';
        try {
          var rawData = url.searchParams.get('data') || url.searchParams.get('blob') || '';
          if (rawData) {
            try {
              var parsed = JSON.parse(rawData);
              blob = (parsed && typeof parsed.blob === 'string') ? parsed.blob : rawData;
            } catch (e) { blob = rawData; }
          }
        } catch (e) {}

        var subdomain = '';
        for (var dd = 0; dd < docs.length && !subdomain; dd++) {
          var scripts;
          try { scripts = docs[dd].querySelectorAll('script[src]'); } catch (e) { continue; }
          for (var si = 0; si < scripts.length; si++) {
            var scriptURL = scripts[si].src || '';
            var subMatch = scriptURL.match(/^https:\/\/([^\/]+\.arkoselabs\.com)\//i);
            if (subMatch && subMatch[1].toLowerCase().indexOf('iframe.') !== 0) {
              subdomain = subMatch[1];
              break;
            }
          }
        }
        if (!subdomain && /arkoselabs\.com$/i.test(url.hostname)) {
          subdomain = 'client-api.arkoselabs.com';
        }

        return {
          kind: 'arkose',
          pageURL: location.href,
          siteKey: publicKey,
          subdomain: subdomain,
          dataBlob: blob,
          iframeSrc: url.href,
          signature: 'arkose|' + publicKey + '|' + blob + '|' + location.href
        };
      }
    }
    return null;
  }

  function findRecaptcha(docs) {
    for (var d = 0; d < docs.length; d++) {
      var doc = docs[d];
      var widgets;
      try { widgets = doc.querySelectorAll('.g-recaptcha[data-sitekey], [data-sitekey][class*="g-recaptcha"]'); } catch (e) { widgets = []; }
      for (var i = 0; i < widgets.length; i++) {
        var key = widgets[i].getAttribute('data-sitekey');
        if (key) {
          return {
            kind: 'recaptchaV2',
            pageURL: location.href,
            siteKey: key,
            signature: 'recaptchaV2|' + key + '|' + location.href
          };
        }
      }
      var frames;
      try { frames = doc.querySelectorAll('iframe[src*="recaptcha"]'); } catch (e) { frames = []; }
      for (var f = 0; f < frames.length; f++) {
        var src = frames[f].src || '';
        try {
          var frameURL = new URL(src);
          var frameKey = frameURL.searchParams.get('k');
          if (frameKey) {
            return {
              kind: 'recaptchaV2',
              pageURL: location.href,
              siteKey: frameKey,
              signature: 'recaptchaV2|' + frameKey + '|' + location.href
            };
          }
        } catch (e) {}
      }
    }
    return null;
  }

  function findUnsupported(docs) {
    for (var d = 0; d < docs.length; d++) {
      var doc = docs[d];
      var frames;
      try { frames = doc.querySelectorAll('iframe'); } catch (e) { frames = []; }
      for (var f = 0; f < frames.length; f++) {
        var src = frames[f].getAttribute('src') || '';
        if (/hcaptcha\.com|challenges\.cloudflare\.com|geetest\.com|arkoselabs\.com|funcaptcha/i.test(src)) {
          if (/hcaptcha\.com|challenges\.cloudflare\.com|geetest\.com/i.test(src)) {
            return {
              kind: 'unsupported',
              pageURL: location.href,
              signature: 'unsupported|' + src + '|' + location.href
            };
          }
        }
      }
      var captchaNodes;
      try { captchaNodes = doc.querySelectorAll('[id*="amzn-captcha" i], [id*="awswaf" i]'); } catch (e) { captchaNodes = []; }
      if (captchaNodes && captchaNodes.length > 0) {
        return {
          kind: 'unsupported',
          pageURL: location.href,
          signature: 'unsupported|waf|' + location.href
        };
      }
    }
    return null;
  }

  function tick() {
    var href = location.href;
    if (/[?&]sessionToken=/.test(href)) {
      if (href !== lastCompletedURL) {
        lastCompletedURL = href;
        send({ type: 'completed', url: href });
      }
      return;
    }

    var docs = collectDocs();
    var found = findArkose(docs) || findRecaptcha(docs) || findImageChallenge(docs);
    if (found) {
      unsupportedSince = 0;
    } else {
      var unsupported = findUnsupported(docs);
      if (unsupported) {
        if (!unsupportedSince) { unsupportedSince = Date.now(); }
        // Give Amazon's challenge script a moment to load Arkose/image widgets before reporting unsupported.
        if (Date.now() - unsupportedSince >= 3000) { found = unsupported; }
      } else {
        unsupportedSince = 0;
      }
    }

    if (found && found.signature !== lastSignature) {
      lastSignature = found.signature;
      found.type = 'challenge';
      send(found);
    }
  }

  function setValue(el, value) {
    try {
      var proto = el.tagName === 'TEXTAREA' ? window.HTMLTextAreaElement.prototype : window.HTMLInputElement.prototype;
      var setter = Object.getOwnPropertyDescriptor(proto, 'value').set;
      setter.call(el, value);
    } catch (e) {
      try { el.value = value; } catch (e2) {}
    }
    try {
      el.dispatchEvent(new Event('input', { bubbles: true }));
      el.dispatchEvent(new Event('change', { bubbles: true }));
      el.dispatchEvent(new Event('blur', { bubbles: true }));
    } catch (e) {}
  }

  function findArkoseFrames(docs) {
    var frames = [];
    for (var d = 0; d < docs.length; d++) {
      var list;
      try { list = docs[d].querySelectorAll('iframe'); } catch (e) { continue; }
      for (var i = 0; i < list.length; i++) {
        var src = list[i].getAttribute('src') || '';
        if (/arkoselabs\.com|funcaptcha|arkose/i.test(src)) { frames.push(list[i]); }
      }
    }
    return frames;
  }

  window.__flexbotApplyCaptchaSolution = function (payload) {
    try {
      if (!payload || !payload.value) { return false; }
      var docs = collectDocs();
      var value = String(payload.value);
      var kind = payload.kind;

      if (kind === 'imageText') {
        var input = findVisible(docs, IMAGE_INPUT_SELECTORS);
        if (!input) { return false; }
        setValue(input, value);
        try { input.focus(); } catch (e) {}
        var doc = input.ownerDocument;
        var submit = null;
        for (var s = 0; s < SUBMIT_SELECTORS.length && !submit; s++) {
          var buttons;
          try { buttons = doc.querySelectorAll(SUBMIT_SELECTORS[s]); } catch (e) { buttons = []; }
          for (var b = 0; b < buttons.length; b++) {
            if (isVisible(buttons[b]) && !buttons[b].disabled) { submit = buttons[b]; break; }
          }
        }
        if (submit) {
          try { submit.click(); } catch (e) {}
          return true;
        }
        if (input.form) {
          try {
            if (input.form.requestSubmit) { input.form.requestSubmit(); } else { input.form.submit(); }
          } catch (e) {}
          return true;
        }
        return false;
      }

      if (kind === 'arkose') {
        var applied = false;
        for (var d = 0; d < docs.length; d++) {
          var tokenInputs;
          try { tokenInputs = docs[d].querySelectorAll('input[name="fc-token"], #fc-token'); } catch (e) { tokenInputs = []; }
          for (var t = 0; t < tokenInputs.length; t++) {
            setValue(tokenInputs[t], value);
            applied = true;
          }
        }

        var frames = findArkoseFrames(docs);
        var payloads = [
          { eventId: 'challenge-complete', sessionToken: value, payload: { sessionToken: value, token: value } },
          { eventId: 'challenge-complete', payload: { sessionToken: value, token: value } },
          { eventId: 'challenge-complete', sessionToken: value }
        ];
        for (var p = 0; p < payloads.length; p++) {
          var message = payloads[p];
          try { window.postMessage(message, '*'); } catch (e) {}
          try { window.postMessage(JSON.stringify(message), '*'); } catch (e) {}
          for (var f = 0; f < frames.length; f++) {
            try {
              if (frames[f].contentWindow) {
                frames[f].contentWindow.postMessage(message, '*');
                frames[f].contentWindow.postMessage(JSON.stringify(message), '*');
              }
            } catch (e) {}
            applied = true;
          }
        }

        for (var d2 = 0; d2 < docs.length; d2++) {
          var tokenInput;
          try { tokenInput = docs[d2].querySelector('input[name="fc-token"], #fc-token'); } catch (e) { tokenInput = null; }
          if (tokenInput && tokenInput.form) {
            try {
              if (tokenInput.form.requestSubmit) { tokenInput.form.requestSubmit(); } else { tokenInput.form.submit(); }
            } catch (e) {}
          }
        }

        return applied;
      }

      if (kind === 'recaptchaV2') {
        var appliedRecaptcha = false;
        for (var d3 = 0; d3 < docs.length; d3++) {
          var doc3 = docs[d3];
          var responses;
          try {
            responses = doc3.querySelectorAll('textarea[name="g-recaptcha-response"], #g-recaptcha-response, [id^="g-recaptcha-response-"]');
          } catch (e) { responses = []; }
          for (var r = 0; r < responses.length; r++) {
            setValue(responses[r], value);
            appliedRecaptcha = true;
          }
          var widgets;
          try { widgets = doc3.querySelectorAll('.g-recaptcha[data-callback]'); } catch (e) { widgets = []; }
          for (var w = 0; w < widgets.length; w++) {
            var callbackName = widgets[w].getAttribute('data-callback');
            try {
              if (callbackName && typeof doc3.defaultView[callbackName] === 'function') {
                doc3.defaultView[callbackName](value);
                appliedRecaptcha = true;
              }
            } catch (e) {}
          }
        }
        return appliedRecaptcha;
      }

      return false;
    } catch (e) {
      return false;
    }
  };

  window.__flexbotCaptchaStillPresent = function () {
    try {
      var docs = collectDocs();
      if (findArkose(docs) || findRecaptcha(docs) || findImageChallenge(docs)) { return true; }
      return false;
    } catch (e) { return false; }
  };

  tick();
  setInterval(tick, 650);
})();
"""#
}
