// Site do Oruri: HTML/CSS/JS puro, sem dependências.
// Sem a classe .anim (movimento reduzido ou sem JS) tudo fica estático e legível,
// com a ōruri parada no galho do topo. Com .anim, o mesmo pássaro voa pela página.
(() => {
  "use strict";
  const $ = (s, r = document) => r.querySelector(s);
  const $$ = (s, r = document) => [...r.querySelectorAll(s)];
  const anim = document.documentElement.classList.contains("anim");
  const clamp = (v, a, b) => Math.min(b, Math.max(a, v));
  const lerp = (a, b, t) => a + (b - a) * t;
  const smooth = (t) => t * t * (3 - 2 * t);

  // ---------- barrinhas de voz ----------
  const ALT = [8, 18, 26, 12, 22, 16, 10, 24, 20, 14];
  for (const el of $$(".bars, .b-bars")) {
    const n = el.classList.contains("b-bars") ? 16 : 9;
    el.innerHTML = Array.from({ length: n }, (_, i) => `<i style="--h:${ALT[i % ALT.length]};--d:-${((i * 0.37) % 1).toFixed(2)}s"></i>`).join("");
  }

  // ---------- menu: fundo sólido depois de rolar ----------
  const nav = $("[data-nav]");
  const navStuck = () => nav.classList.toggle("stuck", scrollY > 24);
  addEventListener("scroll", navStuck, { passive: true });
  navStuck();

  // ---------- copiar o comando ----------
  const copy = $("[data-copy]"), code = $("[data-code]");
  copy.addEventListener("click", () => {
    const done = (t) => { copy.textContent = t; setTimeout(() => { copy.textContent = "Copiar"; }, 1800); };
    Promise.resolve(navigator.clipboard?.writeText(code.textContent))
      .then(() => { if (!navigator.clipboard) throw 0; done("Copiado"); })
      .catch(() => { getSelection().selectAllChildren(code); done("Selecionado: ⌘C"); });
  });

  // ---------- captura clara / escura ----------
  const segBtns = $$("[data-shot]");
  const showShot = (mode) => {
    for (const b of segBtns) b.setAttribute("aria-pressed", String(b.dataset.shot === mode));
    $(".s-light").classList.toggle("on", mode === "light");
    $(".s-dark").classList.toggle("on", mode === "dark");
    $(".s-light").setAttribute("aria-hidden", String(mode !== "light"));
    $(".s-dark").setAttribute("aria-hidden", String(mode !== "dark"));
  };
  for (const b of segBtns) b.addEventListener("click", () => showShot(b.dataset.shot));
  if (matchMedia("(prefers-color-scheme: dark)").matches) showShot("dark");

  // ---------- números que contam ----------
  const counters = $$("[data-count]");
  if (anim) {
    for (const el of counters) el.textContent = "0";
    const countObs = new IntersectionObserver((entries) => {
      for (const en of entries) {
        if (!en.isIntersecting) continue;
        countObs.unobserve(en.target);
        const el = en.target, end = Number(el.dataset.count), t0 = performance.now();
        const step = (now) => {
          const t = clamp((now - t0) / 1400, 0, 1);
          el.textContent = String(Math.round(end * (1 - (1 - t) ** 3)));
          if (t < 1) requestAnimationFrame(step);
        };
        requestAnimationFrame(step);
      }
    }, { threshold: 0.6 });
    counters.forEach((el) => countObs.observe(el));
  }

  // ---------- linha de voz do herói (a mesma da Home do app) ----------
  const voice = $("[data-voice]"), vPath = $("path", voice), vDot = $("circle", voice);
  let amp = 0.15;
  function drawVoice(t, singing) {
    const w = voice.clientWidth, h = voice.clientHeight;
    if (!w) return;
    amp = lerp(amp, singing ? 1 : 0.15, 0.06);
    const perch = $('[data-perch="hero"]');
    const y0 = perch.offsetTop + perch.offsetHeight * 0.29, A = h * 0.11 * amp; // na altura do bico: o canto vira a linha
    const yAt = (x) => {
      const u = x / w, env = Math.sin(Math.PI * u) ** 1.6;
      return y0 + A * env * (Math.sin(x * 0.011 + t * 0.0021) * 0.6 + Math.sin(x * 0.027 - t * 0.0034) * 0.3 + Math.sin(x * 0.005 + t * 0.0012) * 0.5);
    };
    let d = "";
    for (let i = 0; i <= 120; i++) { const x = (i / 120) * w; d += `${i ? "L" : "M"}${x.toFixed(1)} ${yAt(x).toFixed(1)}`; }
    vPath.setAttribute("d", d);
    const dx = w * (0.42 + 0.06 * Math.sin(t * 0.0005));
    vDot.setAttribute("cx", dx.toFixed(1));
    vDot.setAttribute("cy", yAt(dx).toFixed(1));
  }
  if (!anim) {
    drawVoice(0, true);
    addEventListener("resize", () => drawVoice(0, true));
    return; // daqui para baixo, só animação
  }

  // ---------- revelar ao entrar na tela, em sequência ----------
  const revealObs = new IntersectionObserver((entries) => {
    let order = 0;
    for (const en of entries) {
      if (!en.isIntersecting) continue;
      const el = en.target;
      el.style.setProperty("--d", String(order++));
      el.classList.add("in");
      revealObs.unobserve(el);
      setTimeout(() => el.style.setProperty("--d", "0"), 1400); // depois de entrar, a inclinação do mouse responde na hora
    }
  }, { rootMargin: "0px 0px -8% 0px", threshold: 0.12 });
  $$("[data-reveal]").forEach((el) => revealObs.observe(el));

  // ---------- brilho e inclinação dos cartões (só com mouse) ----------
  if (matchMedia("(hover: hover) and (pointer: fine)").matches) {
    for (const card of $$(".card-l")) {
      card.addEventListener("pointermove", (e) => {
        const r = card.getBoundingClientRect(), x = (e.clientX - r.left) / r.width, y = (e.clientY - r.top) / r.height;
        card.style.setProperty("--mx", `${(x * 100).toFixed(1)}%`);
        card.style.setProperty("--my", `${(y * 100).toFixed(1)}%`);
        card.style.setProperty("--ry", `${((x - 0.5) * 6).toFixed(2)}deg`);
        card.style.setProperty("--rx", `${((0.5 - y) * 6).toFixed(2)}deg`);
      });
      card.addEventListener("pointerleave", () => { card.style.setProperty("--rx", "0deg"); card.style.setProperty("--ry", "0deg"); });
    }
  }

  // ---------- seção presa: abas pulam para o passo ----------
  const track = $("[data-track]"), tabs = $$("[data-tab]"), fixes = $$("[data-fix]");
  let tabTarget = -1, tabUntil = 0;
  const selectFix = (idx) => {
    fixIdx = idx;
    tabs.forEach((tab, i) => { tab.setAttribute("aria-selected", String(i === idx)); tab.tabIndex = i === idx ? 0 : -1; });
    fixes.forEach((f, i) => { f.classList.toggle("on", i === idx); f.setAttribute("aria-hidden", String(i !== idx)); });
  };
  tabs.forEach((tab, i) => {
    tab.id = `tab-${i}`;
    tab.setAttribute("aria-controls", `fix-${i}`);
    tab.tabIndex = i === 0 ? 0 : -1;
    Object.assign(fixes[i], { id: `fix-${i}` });
    fixes[i].setAttribute("role", "tabpanel");
    fixes[i].setAttribute("aria-labelledby", `tab-${i}`);
    if (i) fixes[i].setAttribute("aria-hidden", "true");
    tab.addEventListener("click", () => {
      // Marca a aba já; durante a rolagem suave (até 1,5 s) o laço não volta para as abas do caminho.
      tabTarget = i; tabUntil = performance.now() + 1500;
      selectFix(i);
      const room = track.offsetHeight - innerHeight;
      scrollTo({ top: track.getBoundingClientRect().top + scrollY + ((i + 0.15) / tabs.length) * room, behavior: "smooth" });
    });
    tab.addEventListener("keydown", (e) => {
      const n = tabs.length, j = { ArrowRight: i + 1, ArrowDown: i + 1, ArrowLeft: i - 1 + n, ArrowUp: i - 1 + n, Home: 0, End: n - 1 }[e.key];
      if (j === undefined) return;
      e.preventDefault();
      tabs[j % n].focus();
      tabs[j % n].click();
    });
  });

  // ---------- medidas: no load, nas fontes e no resize (nunca por quadro) ----------
  const actor = $(".actor"), pose = $(".pose", actor);
  const heroPerch = $('[data-perch="hero"]'), endPerch = $('[data-perch="end"]'), slot = $("[data-slot]");
  const hero = $(".hero"), demo = $("[data-demo]"), shot = $("[data-shot-frame]"), pars = $$(".par");
  const steps = $$(".steps li"), said = $("[data-said]"), SAID = said.textContent;
  const pag = (el) => { const r = el.getBoundingClientRect(); return { x: r.left + scrollX, y: r.top + scrollY, w: r.width, h: r.height }; };
  let M = null;
  document.body.append(actor);
  actor.classList.add("free");
  function measure() {
    const s = slot.getBoundingClientRect(); // o menu é fixo: medida na tela
    const shotTilt = shot.style.transform;
    shot.style.transform = "none"; // mede a captura sem a inclinação
    M = {
      W: heroPerch.getBoundingClientRect().width,
      hero: pag(heroPerch), end: pag(endPerch), slot: { x: s.left, y: s.top, w: s.width },
      heroBottom: pag(hero).y + hero.offsetHeight, demo: pag(demo), shot: pag(shot),
      track: pag(track), max: document.documentElement.scrollHeight - innerHeight,
    };
    shot.style.transform = shotTilt;
    actor.style.width = `${M.W}px`;
    lastY = -1;
  }

  // ---------- o laço: pássaro, linha, parallax, captura, seção presa e demonstração ----------
  let actorT = "", poseT = "", lastY = -1, lastVh = 0;
  let eA = 0, eB = 0, last = 0, prev = null, face = 1, poseNow = "", fixIdx = -1, phaseNow = "", demoT0 = 0, saidN = -1;
  const PHASES = [["idle", 700], ["hold", 1300], ["speak", 4600], ["work", 5700], ["pasted", 9500]];

  function frame(now) {
    requestAnimationFrame(frame);
    if (!M) return;
    const dt = Math.min(64, now - (last || now)); last = now;
    const y = scrollY, vh = innerHeight;

    // 1) para onde o pássaro vai: galho do topo -> ícone do menu -> galho do fim
    const aEnd = Math.max(120, M.hero.y + M.hero.h * 0.55 - 64);
    const tA = smooth(clamp((y - 30) / (aEnd - 30), 0, 1));
    const s1 = Math.min(M.end.y - vh * 0.42, M.max), s0 = s1 - vh * 0.5;
    const tB = smooth(clamp((y - s0) / (s1 - s0), 0, 1));
    const k = 1 - Math.exp(-dt / 110); // suaviza o progresso, não a posição: pousado, ele fica colado no galho
    eA += (tA - eA) * k; eB += (tB - eB) * k;
    if (Math.abs(tA - eA) < 0.0005) eA = tA;
    if (Math.abs(tB - eB) < 0.0005) eB = tB;

    const H = { x: M.hero.x, y: M.hero.y - y, s: 1 };
    const N = { x: M.slot.x, y: M.slot.y, s: M.slot.w / M.W };
    const E = { x: M.end.x, y: M.end.y - y, s: M.end.w / M.W };
    const down = eB > 0.0005, from = down ? N : H, to = down ? E : N, e = down ? eB : eA;
    const arc = Math.sin(Math.PI * e);
    const x = lerp(from.x, to.x, e) + (down ? 1 : -1) * arc * Math.min(140, innerWidth * 0.14);
    const yy = lerp(from.y, to.y, e) - arc * Math.min(100, vh * 0.12);
    const sc = lerp(from.s, to.s, e);

    const flying = e > 0.003 && e < 0.997;
    const atNav = !down && e >= 0.997;
    nav.classList.toggle("has-bird", !down && e > 0.9);
    let tilt = 0;
    if (flying && prev) {
      const vx = x - prev.x, vy = yy - prev.y;
      if (vx < -0.4) face = -1; else if (vx > 0.4) face = 1;
      tilt = clamp(vy * 1.4 * face, -22, 22);
    } else face = 1;
    prev = { x, y: yy };
    const singing = now % 4200 < 2600;
    const p = flying ? "fly" : atNav ? "rest" : singing ? "sing" : "rest";
    if (p !== poseNow) { poseNow = p; actor.dataset.pose = p; }
    const aT = `translate3d(${x.toFixed(1)}px, ${yy.toFixed(1)}px, 0) scale(${sc.toFixed(4)})`, pT = `rotate(${tilt.toFixed(1)}deg) scaleX(${face})`;
    if (aT !== actorT) actor.style.transform = actorT = aT; // só escreve quando muda
    if (pT !== poseT) pose.style.transform = poseT = pT;
    const moved = y !== lastY || vh !== lastVh;
    lastY = y; lastVh = vh;

    // 2) herói: linha de voz que canta junto e cartões em parallax
    if (y < M.heroBottom) {
      drawVoice(now, singing && e < 0.05);
      if (moved) for (const el of pars) el.style.transform = `translate3d(0, ${(-y * el.dataset.par).toFixed(1)}px, 0)`;
    }

    // 3) a captura do app se endireita ao entrar na tela
    const top = M.shot.y - y;
    if (moved && top < vh && top + M.shot.h > 0) {
      const t = smooth(clamp((vh - top) / (vh * 0.75), 0, 1));
      shot.style.transform = `rotateX(${((1 - t) * 24).toFixed(2)}deg) scale(${(0.88 + 0.12 * t).toFixed(4)})`;
    }

    // 4) seção presa: o scroll escolhe o exemplo
    const room = M.track.h - vh;
    if (moved) { // sem checar a faixa: quem salta para depois (ou antes) da seção também zera/completa as abas
      const pr = clamp((y - M.track.y) / Math.max(1, room), 0, 0.9999) * tabs.length;
      const idx = Math.floor(pr), part = pr - idx;
      tabs.forEach((tab, i) => tab.style.setProperty("--part", i < idx ? "1" : i === idx ? part.toFixed(3) : "0"));
      const clicking = tabTarget >= 0 && idx !== tabTarget && performance.now() < tabUntil;
      if (idx === tabTarget || !clicking) tabTarget = -1;
      if (idx !== fixIdx && !clicking) selectFix(idx);
    }

    // 5) demonstração em fases, só enquanto está na tela
    if (M.demo.y < y + vh && M.demo.y + M.demo.h > y) {
      if (!demoT0) demoT0 = now;
      const t = (now - demoT0) % 9500;
      const phase = PHASES.find(([, end]) => t < end)[0];
      if (phase !== phaseNow) {
        phaseNow = phase;
        demo.dataset.phase = phase;
        const on = { idle: -1, hold: 0, speak: 1, work: 2, pasted: 2 }[phase];
        steps.forEach((li, i) => li.classList.toggle("on", i === on));
      }
      const n = phase === "speak" ? Math.round(SAID.length * clamp((t - 1300) / 3000, 0, 1)) : phase === "idle" || phase === "hold" ? 0 : SAID.length;
      if (n !== saidN) { saidN = n; said.textContent = SAID.slice(0, n); }
    } else demoT0 = 0;
  }

  measure();
  document.fonts.ready.then(measure);
  addEventListener("load", measure);
  addEventListener("resize", measure);
  new ResizeObserver(measure).observe(document.body);
  requestAnimationFrame(frame);
})();
