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
    cli: {
      cmd: "curl -fsSL https://getledge.dev/install.sh | sh",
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
    },
    server: {
      cmd: "curl -fsSL https://getledge.dev/install-server.sh | sudo sh",
      note: "Linux amd64 + Caddy HTTPS"
    }
  };

  const cmdEl = document.getElementById("hero-cmd");
  const noteEl = document.getElementById("hero-cmd-note");
  const heroCopyBtn = document.getElementById("hero-copy-btn");
  let activeCmd = installCommands.cli.cmd;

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
})();
