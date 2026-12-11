/* XSOUND · interacciones de la web */
(function () {
  "use strict";

  var root = document.documentElement;
  var reduce = window.matchMedia("(prefers-reduced-motion: reduce)").matches;

  /* ---------- Barra de navegación y progreso ---------- */
  var nav = document.querySelector(".nav");
  var bar = document.querySelector(".progress");
  var ticking = false;

  function onScroll() {
    var y = window.scrollY || 0;
    if (nav) nav.classList.toggle("nav--solid", y > 12);
    if (bar) {
      var max = document.body.scrollHeight - window.innerHeight;
      bar.style.transform = "scaleX(" + (max > 0 ? Math.min(y / max, 1) : 0) + ")";
    }
    ticking = false;
  }
  window.addEventListener("scroll", function () {
    if (!ticking) {
      ticking = true;
      window.requestAnimationFrame(onScroll);
    }
  }, { passive: true });
  onScroll();

  /* ---------- Menú móvil ---------- */
  var burger = document.querySelector(".nav__burger");
  if (burger && nav) {
    burger.addEventListener("click", function () {
      var open = nav.classList.toggle("nav--open");
      burger.setAttribute("aria-expanded", open ? "true" : "false");
    });
    nav.querySelectorAll(".nav__links a").forEach(function (a) {
      a.addEventListener("click", function () {
        nav.classList.remove("nav--open");
        burger.setAttribute("aria-expanded", "false");
      });
    });
  }

  /* ---------- Aparición al hacer scroll ---------- */
  var items = document.querySelectorAll("[data-reveal]");
  if ("IntersectionObserver" in window && !reduce) {
    var io = new IntersectionObserver(function (entries) {
      entries.forEach(function (e) {
        if (e.isIntersecting) {
          e.target.classList.add("is-in");
          io.unobserve(e.target);
        }
      });
    }, { rootMargin: "0px 0px -8% 0px", threshold: 0.12 });
    items.forEach(function (el, i) {
      var d = el.getAttribute("data-delay");
      el.style.transitionDelay = (d !== null ? d : (i % 4) * 70) + "ms";
      io.observe(el);
    });
  } else {
    items.forEach(function (el) { el.classList.add("is-in"); });
  }

  /* ---------- Inclinación suave de los móviles ---------- */
  var stage = document.querySelector(".hero__stage");
  if (stage && !reduce && window.matchMedia("(pointer:fine)").matches) {
    var raf = null, mx = 0, my = 0;
    stage.addEventListener("pointermove", function (ev) {
      var r = stage.getBoundingClientRect();
      mx = (ev.clientX - r.left) / r.width - 0.5;
      my = (ev.clientY - r.top) / r.height - 0.5;
      if (!raf) {
        raf = window.requestAnimationFrame(function () {
          stage.style.setProperty("--px", (-mx * 16).toFixed(1) + "px");
          stage.style.setProperty("--py", (-my * 12).toFixed(1) + "px");
          raf = null;
        });
      }
    });
    stage.addEventListener("pointerleave", function () {
      stage.style.setProperty("--px", "0px");
      stage.style.setProperty("--py", "0px");
    });
  }

  /* ---------- Demo: el ambiente cambia con la carátula ---------- */
  var covers = document.querySelectorAll(".ambient-demo .cover");
  var preview = document.querySelector(".ambient-demo__preview");
  var label = document.querySelector("[data-demo-title]");
  var sub = document.querySelector("[data-demo-artist]");

  covers.forEach(function (btn) {
    btn.addEventListener("click", function () {
      covers.forEach(function (b) { b.setAttribute("aria-pressed", "false"); });
      btn.setAttribute("aria-pressed", "true");

      var c1 = btn.getAttribute("data-c1");
      var c2 = btn.getAttribute("data-c2");
      var img = btn.getAttribute("data-img");

      root.style.setProperty("--amb-1", c1);
      root.style.setProperty("--amb-2", c2);
      if (preview && img) preview.style.setProperty("--demo-cover", 'url("' + img + '")');
      if (label) label.textContent = btn.getAttribute("data-title") || "";
      if (sub) sub.textContent = btn.getAttribute("data-artist") || "";

      var meta = document.querySelector('meta[name="theme-color"]');
      if (meta) meta.setAttribute("content", "#08080a");
    });
  });

  /* ---------- Visor de capturas ---------- */
  var viewer = document.querySelector(".viewer");
  var viewerImg = viewer ? viewer.querySelector("img") : null;

  document.querySelectorAll(".gallery .shot").forEach(function (shot) {
    shot.addEventListener("click", function () {
      var img = shot.querySelector("img");
      if (!viewer || !viewerImg || !img) return;
      viewerImg.src = img.getAttribute("data-full") || img.src;
      viewerImg.alt = img.alt;
      viewer.classList.add("open");
      document.body.style.overflow = "hidden";
    });
  });

  function closeViewer() {
    if (!viewer) return;
    viewer.classList.remove("open");
    document.body.style.overflow = "";
  }
  if (viewer) {
    viewer.addEventListener("click", function (e) {
      if (e.target === viewer || e.target.closest(".viewer__close")) closeViewer();
    });
    document.addEventListener("keydown", function (e) {
      if (e.key === "Escape") closeViewer();
    });
  }

  /* ---------- Aviso al iniciar la descarga ---------- */
  var dlBtn = document.getElementById("downloadBtn");
  var dlStatus = document.querySelector("[data-download-status]");
  if (dlBtn && dlStatus) {
    dlBtn.addEventListener("click", function () {
      dlStatus.textContent = "Descarga iniciada · 59 MB";
      dlStatus.classList.add("show");
      window.setTimeout(function () {
        dlStatus.classList.remove("show");
      }, 7000);
    });
  }

  /* ---------- Monedero y regalo de Navidad (demostración) ---------- */
  var giftModal = document.getElementById("giftModal");
  var giftBox = document.querySelector("[data-gift-box]");
  var giftCoins = document.querySelector("[data-gift-coins]");
  var giftCopy = document.querySelector("[data-gift-copy]");
  var coinsValue = document.querySelector("[data-coins]");
  var coinsBalance = document.querySelector(".coins-balance strong");

  function resetGift() {
    if (giftBox) giftBox.classList.remove("open");
    if (giftCoins) giftCoins.hidden = true;
    if (giftCopy) giftCopy.textContent = "Toca la caja para desenvolverla. En la app, dentro hay 365 monedas.";
    if (coinsValue) coinsValue.textContent = "0";
    if (coinsBalance) coinsBalance.classList.remove("is-bumped");
  }

  function openGift() {
    if (!giftModal) return;
    resetGift();
    giftModal.hidden = false;
    document.body.style.overflow = "hidden";
    var close = giftModal.querySelector("[data-gift-close]");
    if (close) close.focus();
  }

  function closeGift() {
    if (!giftModal) return;
    giftModal.hidden = true;
    document.body.style.overflow = "";
    resetGift();
  }

  document.querySelectorAll("[data-gift-open]").forEach(function (btn) {
    btn.addEventListener("click", openGift);
  });
  if (giftBox) {
    giftBox.addEventListener("click", function () {
      if (giftBox.classList.contains("open")) return;
      giftBox.classList.add("open");
      if (giftCoins) giftCoins.hidden = false;
      if (giftCopy) giftCopy.textContent = "¡Dentro hay 365 monedas! En la app se suman a tu monedero local.";
      if (coinsValue) coinsValue.textContent = "365";
      if (coinsBalance) {
        coinsBalance.classList.remove("is-bumped");
        void coinsBalance.offsetWidth;
        coinsBalance.classList.add("is-bumped");
      }
    });
  }
  if (giftModal) {
    giftModal.querySelectorAll("[data-gift-close]").forEach(function (btn) {
      btn.addEventListener("click", closeGift);
    });
    giftModal.addEventListener("click", function (e) {
      if (e.target === giftModal) closeGift();
    });
    document.addEventListener("keydown", function (e) {
      if (e.key === "Escape" && !giftModal.hidden) closeGift();
    });
  }

  /* ---------- Año del pie ---------- */
  var year = document.querySelector("[data-year]");
  if (year) year.textContent = new Date().getFullYear();
})();
