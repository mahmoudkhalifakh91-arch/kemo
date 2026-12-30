// إشعارات المتصفح لتنبيهات المخزون (بتشتغل والتطبيق مفتوح، حتى لو في تبويب تاني)
window.khalifaNotifyPermission = function () {
  return ('Notification' in window) ? Notification.permission : 'unsupported';
};

window.khalifaNotifyRequest = function () {
  if (!('Notification' in window)) return Promise.resolve('unsupported');
  return Promise.resolve(Notification.requestPermission()).then(function (r) { return String(r); });
};

window.khalifaNotify = function (title, body, tag) {
  try {
    if (!('Notification' in window) || Notification.permission !== 'granted') return;
    var opts = { body: body, tag: tag, icon: 'icons/Icon-192.png', badge: 'icons/Icon-192.png', dir: 'rtl', lang: 'ar' };
    var fallback = function () { try { new Notification(title, opts); } catch (e) {} };
    if ('serviceWorker' in navigator) {
      navigator.serviceWorker.getRegistration().then(function (reg) {
        if (reg && reg.showNotification) reg.showNotification(title, opts); else fallback();
      }).catch(fallback);
    } else { fallback(); }
  } catch (e) {}
};

// ---------- مشاركة ملف (واتساب وغيره) ----------
window.khalifaShareFile = function (bytes, name, mime, text) {
  try {
    var file = new File([bytes], name, { type: mime });
    if (navigator.share && navigator.canShare && navigator.canShare({ files: [file] })) {
      return navigator.share({ files: [file], text: text, title: name })
        .then(function () { return 'ok'; })
        .catch(function (e) { return (e && e.name === 'AbortError') ? 'cancel' : 'fail'; });
    }
  } catch (e) {}
  return Promise.resolve('unsupported');
};

window.khalifaOpenUrl = function (url) { window.open(url, '_blank', 'noopener,noreferrer'); };

// ---------- قراءة الباركود بالكاميرا ----------
window.khalifaScanBarcode = function () {
  return new Promise(function (resolve) {
    var stream = null, stopped = false;
    var overlay = document.createElement('div');
    overlay.style.cssText = 'position:fixed;left:0;top:0;right:0;bottom:0;z-index:99999;background:#000;display:flex;flex-direction:column;align-items:center;justify-content:center;';
    var video = document.createElement('video');
    video.setAttribute('playsinline', '');
    video.muted = true;
    video.style.cssText = 'width:100%;max-height:75%;object-fit:cover;';
    var msg = document.createElement('div');
    msg.style.cssText = 'color:#fff;font:600 16px sans-serif;padding:12px;text-align:center;';
    msg.textContent = 'وجّه الكاميرا ناحية الباركود';
    var btn = document.createElement('button');
    btn.textContent = 'إلغاء';
    btn.style.cssText = 'margin:12px;padding:12px 28px;font:700 16px sans-serif;border:0;border-radius:8px;background:#fff;color:#000;';
    overlay.appendChild(video); overlay.appendChild(msg); overlay.appendChild(btn);
    document.body.appendChild(overlay);

    function finish(v) {
      if (stopped) return;
      stopped = true;
      try { if (stream) stream.getTracks().forEach(function (t) { t.stop(); }); } catch (e) {}
      try { overlay.remove(); } catch (e) {}
      resolve(v || '');
    }
    btn.onclick = function () { finish(''); };

    function loadZxing(cb) {
      if (window.ZXing) return cb(true);
      var s = document.createElement('script');
      s.src = 'https://cdn.jsdelivr.net/npm/@zxing/library@0.21.3/umd/index.min.js';
      s.integrity = 'sha384-BzBxP10ZE72aitqj5UMmUsbKFliP/DZqA8Wq+BNNhlIJDGoEd1tpkMYXOg9+n6sB';
      s.crossOrigin = 'anonymous';
      s.referrerPolicy = 'no-referrer';
      s.onload = function () { cb(!!window.ZXing); };
      s.onerror = function () { cb(false); };
      document.head.appendChild(s);
    }

    function startDetect() {
      if ('BarcodeDetector' in window) {
        var det = new BarcodeDetector();
        (function loop() {
          if (stopped) return;
          det.detect(video).then(function (codes) {
            if (codes && codes.length) finish(codes[0].rawValue); else setTimeout(loop, 200);
          }).catch(function () { setTimeout(loop, 300); });
        })();
      } else {
        loadZxing(function (ok) {
          if (!ok) { msg.textContent = 'المتصفح لا يدعم قراءة الباركود'; return; }
          try {
            var reader = new ZXing.BrowserMultiFormatReader();
            reader.decodeOnceFromVideoElement(video).then(function (r) {
              finish(r.getText());
            }).catch(function () { msg.textContent = 'تعذّرت قراءة الباركود'; });
          } catch (e) { msg.textContent = 'المتصفح لا يدعم قراءة الباركود'; }
        });
      }
    }

    if (!navigator.mediaDevices || !navigator.mediaDevices.getUserMedia) {
      msg.textContent = 'الكاميرا غير متاحة في هذا المتصفح';
      return;
    }
    navigator.mediaDevices.getUserMedia({ video: { facingMode: 'environment' }, audio: false })
      .then(function (s) { stream = s; video.srcObject = s; return video.play(); })
      .then(startDetect)
      .catch(function () { msg.textContent = 'تعذّر فتح الكاميرا. اسمح باستخدام الكاميرا من المتصفح'; });
  });
};
