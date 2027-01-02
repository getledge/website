(() => {
  // Mobile nav toggle
  const navToggle = document.querySelector("[data-nav-toggle]");
  const navLinks = document.querySelector("[data-nav-links]");
  if (navToggle && navLinks) {
    navToggle.addEventListener("click", () => {
      const open = navLinks.classList.toggle("open");
      navToggle.setAttribute("aria-expanded", open ? "true" : "false");
    });
  }

  // Hero install command switcher
  const installCommands = {
    server: {
      cmd: "curl -fsSL https://getledge.dev/install.sh | sudo sh",
      note: "Linux amd64 + Caddy HTTPS"
    },
    cli: {
      cmd: "curl -fsSL https://getledge.dev/install-cli.sh | sh",
      note: "Prebuilt · Linux & macOS"
    },
    sdk: {
      cmd: "go get getledge.dev/sdk",
      note: "0 external deps"
    },
    mcp: {
      cmd: "ledge mcp --url https://logs.example.com",
      note: "stdio or POST /mcp"
    },
    ship: {
      cmd: "ledge ship --url https://logs.example.com --token-file /etc/ledge/write.token --unit app.service",
      note: "journald + cursors"
    }
  };

  const cmdEl = document.getElementById("hero-cmd");
  const noteEl = document.getElementById("hero-cmd-note");
  const heroCopyBtn = document.getElementById("hero-copy-btn");
  let activeCmd = installCommands.server.cmd;

  document.querySelectorAll("[data-install-tab]").forEach((btn) => {
    btn.addEventListener("click", () => {
      const key = btn.getAttribute("data-install-tab");
      const entry = installCommands[key];
      if (!entry) return;
      document.querySelectorAll("[data-install-tab]").forEach((b) => {
        const isOn = b === btn;
        b.classList.toggle("on", isOn);
        b.setAttribute("aria-selected", isOn ? "true" : "false");
      });
      activeCmd = entry.cmd;
      if (cmdEl) cmdEl.textContent = entry.cmd;
      if (noteEl) noteEl.textContent = entry.note;
      if (heroCopyBtn) heroCopyBtn.setAttribute("data-copy-text", entry.cmd);
    });
  });

  // Agent section tabs
  document.querySelectorAll("[data-agent-tab]").forEach((btn) => {
    btn.addEventListener("click", () => {
      const target = btn.getAttribute("data-agent-tab");
      document.querySelectorAll("[data-agent-tab]").forEach((b) => {
        const isOn = b === btn;
        b.classList.toggle("on", isOn);
        b.setAttribute("aria-selected", isOn ? "true" : "false");
      });
      document.querySelectorAll("[data-agent-panel]").forEach((panel) => {
        panel.classList.toggle("on", panel.getAttribute("data-agent-panel") === target);
      });
    });
  });

  // Scoped tab groups (e.g. docs language integration tabs)
  document.querySelectorAll("[data-tab-group]").forEach((group) => {
    const tabs = Array.from(group.querySelectorAll("[data-tab]"));
    const panels = Array.from(group.querySelectorAll("[data-tab-panel]"));
    tabs.forEach((btn) => {
      btn.addEventListener("click", () => {
        const target = btn.getAttribute("data-tab");
        tabs.forEach((b) => {
          const isOn = b === btn;
          b.classList.toggle("on", isOn);
          b.setAttribute("aria-selected", isOn ? "true" : "false");
        });
        panels.forEach((panel) => {
          panel.classList.toggle("on", panel.getAttribute("data-tab-panel") === target);
        });
      });
    });
  });

  // Copy buttons
  async function copyText(text, btn) {
    try {
      await navigator.clipboard.writeText(text);
    } catch (_) {
      const ta = document.createElement("textarea");
      ta.value = text;
      ta.style.position = "fixed";
      ta.style.opacity = "0";
      document.body.appendChild(ta);
      ta.select();
      document.execCommand("copy");
      ta.remove();
    }
    const prev = btn.textContent;
    btn.textContent = "Copied";
    btn.classList.add("copied");
    window.setTimeout(() => {
      btn.textContent = prev;
      btn.classList.remove("copied");
    }, 1500);
  }

  document.querySelectorAll("[data-copy-text]").forEach((btn) => {
    btn.addEventListener("click", () => {
      const text = btn.getAttribute("data-copy-text") || activeCmd;
      copyText(text, btn);
    });
  });

  document.querySelectorAll("[data-copy-target]").forEach((btn) => {
    btn.addEventListener("click", () => {
      const id = btn.getAttribute("data-copy-target");
      const target = id && document.getElementById(id);
      if (target) copyText(target.textContent.trim(), btn);
    });
  });

  // Hero screenshot slider
  document.querySelectorAll("[data-shot-slider]").forEach((slider) => {
    const track = slider.querySelector("[data-shot-track]");
    const viewport = slider.querySelector("[data-shot-viewport]");
    const slides = Array.from(slider.querySelectorAll(".shot-slide"));
    const tabs = Array.from(slider.querySelectorAll("[data-shot-tab]"));
    const dots = Array.from(slider.querySelectorAll("[data-shot-dot]"));
    const counter = slider.querySelector("[data-shot-counter]");
    const captionOut = slider.querySelector("[data-shot-caption-out]");
    if (!track || slides.length === 0) return;

    let index = 0;

    function go(nextIndex) {
      const total = slides.length;
      index = ((nextIndex % total) + total) % total;
      track.style.transform = `translate3d(-${index * 100}%, 0, 0)`;

      slides.forEach((slide, i) => {
        slide.setAttribute("aria-hidden", i === index ? "false" : "true");
      });

      tabs.forEach((tab, i) => {
        const isOn = i === index;
        tab.classList.toggle("on", isOn);
        tab.setAttribute("aria-selected", isOn ? "true" : "false");
      });

      dots.forEach((dot, i) => {
        const isOn = i === index;
        dot.classList.toggle("on", isOn);
        dot.setAttribute("aria-current", isOn ? "true" : "false");
      });

      if (counter) {
        counter.textContent = `${index + 1} / ${total}`;
      }

      if (captionOut) {
        const cap = slides[index].getAttribute("data-shot-caption");
        if (cap) captionOut.textContent = cap;
      }
    }

    tabs.forEach((tab) => {
      tab.addEventListener("click", () => {
        const target = parseInt(tab.getAttribute("data-shot-tab"), 10);
        if (!Number.isNaN(target)) go(target);
      });
    });

    dots.forEach((dot) => {
      dot.addEventListener("click", () => {
        const target = parseInt(dot.getAttribute("data-shot-dot"), 10);
        if (!Number.isNaN(target)) go(target);
      });
    });

    slider.querySelectorAll("[data-shot-prev]").forEach((btn) => {
      btn.addEventListener("click", () => go(index - 1));
    });

    slider.querySelectorAll("[data-shot-next]").forEach((btn) => {
      btn.addEventListener("click", () => go(index + 1));
    });

    slider.addEventListener("keydown", (ev) => {
      if (ev.key === "ArrowLeft") {
        ev.preventDefault();
        go(index - 1);
      } else if (ev.key === "ArrowRight") {
        ev.preventDefault();
        go(index + 1);
      } else if (ev.key === "Home") {
        ev.preventDefault();
        go(0);
      } else if (ev.key === "End") {
        ev.preventDefault();
        go(slides.length - 1);
      }
    });

    // Touch swipe support
    if (viewport) {
      let startX = 0;
      let startY = 0;
      let tracking = false;

      viewport.addEventListener("touchstart", (ev) => {
        if (ev.touches.length !== 1) return;
        startX = ev.touches[0].clientX;
        startY = ev.touches[0].clientY;
        tracking = true;
      }, { passive: true });

      viewport.addEventListener("touchend", (ev) => {
        if (!tracking || ev.changedTouches.length !== 1) return;
        tracking = false;
        const dx = ev.changedTouches[0].clientX - startX;
        const dy = ev.changedTouches[0].clientY - startY;
        if (Math.abs(dx) > 40 && Math.abs(dx) > Math.abs(dy) * 1.2) {
          go(dx < 0 ? index + 1 : index - 1);
        }
      }, { passive: true });
    }
  });
})();
