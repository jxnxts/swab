import { animate, inView, scroll } from 'motion';
import { animate as animateMini } from 'motion/mini';

const root = document.documentElement;
const reducedMotion = window.matchMedia('(prefers-reduced-motion: reduce)');
const finePointer = window.matchMedia('(hover: hover) and (pointer: fine)');

// Hidden starting states in the stylesheet sit under this class, so a page
// whose script never runs still shows everything.
root.classList.add('js');

const clamp = (value: number, min = 0, max = 1) => Math.min(max, Math.max(min, value));
const EASE_OUT = [0.23, 1, 0.32, 1] as const;

function setUpTabs(root: HTMLElement): void {
  const list = root.querySelector<HTMLElement>('[role="tablist"]');
  const indicator = root.querySelector<HTMLElement>('[data-tab-ind]');
  if (!list || !indicator) return;

  const tabs = [...list.querySelectorAll<HTMLButtonElement>('[role="tab"]')];
  const panelOf = (tab: HTMLElement) =>
    document.getElementById(tab.getAttribute('aria-controls') ?? '') as HTMLElement | null;

  let selected = tabs.find((tab) => tab.getAttribute('aria-selected') === 'true') ?? tabs[0];
  let run = 0;

  const box = (tab: HTMLElement) => ({
    x: tab.offsetLeft,
    y: tab.offsetTop,
    width: tab.offsetWidth,
    height: tab.offsetHeight,
  });

  const place = (from?: ReturnType<typeof box>) => {
    const to = box(selected);
    indicator.style.width = `${to.width}px`;
    indicator.style.height = `${to.height}px`;
    if (!from || reducedMotion.matches) {
      indicator.style.transform = `translate(${to.x}px, ${to.y}px)`;
      return;
    }
    animateMini(
      indicator,
      {
        transform: [
          `translate(${from.x}px, ${from.y}px) scaleX(${from.width / to.width})`,
          `translate(${to.x}px, ${to.y}px) scaleX(1)`,
        ],
      },
      { duration: 0.24, ease: [0.65, 0, 0.35, 1] },
    );
  };

  const settle = (panel: HTMLElement) => {
    const typed = panel.querySelector<HTMLElement>('[data-type]');
    const output = panel.querySelector<HTMLElement>('[data-out]');
    if (typed?.dataset.text) typed.textContent = typed.dataset.text;
    if (output) output.style.opacity = '';
  };

  // A click replays the command the way the recording shows it: typed, then answered.
  const replay = (panel: HTMLElement, delay = 0) => {
    const typed = panel.querySelector<HTMLElement>('[data-type]');
    const output = panel.querySelector<HTMLElement>('[data-out]');
    if (!typed || !output || reducedMotion.matches) return;

    const text = (typed.dataset.text ??= typed.textContent ?? '');
    const current = ++run;
    let shown = 0;
    typed.textContent = '';
    output.style.opacity = '0';

    const type = () => {
      if (current !== run) return;
      shown += 1;
      typed.textContent = text.slice(0, shown);
      if (shown < text.length) {
        window.setTimeout(type, 18);
        return;
      }
      animateMini(output, { opacity: [0, 1] }, { duration: 0.2, delay: 0.12 }).finished.then(() => {
        if (current === run) output.style.opacity = '';
      });
    };
    if (delay) window.setTimeout(type, delay);
    else type();
  };

  const select = (tab: HTMLButtonElement, focus = false) => {
    if (tab === selected) return;
    const from = box(selected);
    run += 1;
    tabs.forEach((other) => {
      const active = other === tab;
      other.setAttribute('aria-selected', String(active));
      other.tabIndex = active ? 0 : -1;
      const panel = panelOf(other);
      if (!panel) return;
      settle(panel);
      panel.hidden = !active;
    });
    selected = tab;
    place(from);
    const panel = panelOf(tab);
    if (panel) replay(panel);
    if (focus) tab.focus();
  };

  list.classList.add('tabs--js');
  place();

  // Autoplay: the commands take turns, and the pill under the active tab fills
  // as its turn runs out. That fill is the clock, so pausing it pauses the turn.
  // It waits while the pointer or the focus is on the stage and while the stage
  // is off screen, and it stops for good once the visitor picks a tab.
  const TURN = 7000;
  const fill = document.createElement('span');
  fill.className = 'tabs__fill';
  let clock: Animation | undefined;
  let hovered = false;
  let focused = false;
  let visible = false;

  const sync = () => {
    if (!clock) return;
    if (hovered || focused || !visible || document.hidden) clock.pause();
    else clock.play();
  };

  const startTurn = () => {
    clock?.cancel();
    clock = fill.animate([{ transform: 'scaleX(0)' }, { transform: 'scaleX(1)' }], {
      duration: TURN,
      easing: 'linear',
      fill: 'forwards',
    });
    clock.onfinish = () => {
      select(tabs[(tabs.indexOf(selected) + 1) % tabs.length]);
      startTurn();
    };
    sync();
  };

  const stopAutoplay = () => {
    clock?.cancel();
    clock = undefined;
    fill.remove();
  };

  if (!reducedMotion.matches) {
    indicator.append(fill);
    root.addEventListener('pointerenter', (event) => {
      if (event.pointerType !== 'mouse') return;
      hovered = true;
      sync();
    });
    root.addEventListener('pointerleave', () => {
      hovered = false;
      sync();
    });
    root.addEventListener('focusin', () => {
      focused = true;
      sync();
    });
    root.addEventListener('focusout', (event) => {
      focused = root.contains(event.relatedTarget as Node | null);
      sync();
    });
    document.addEventListener('visibilitychange', sync);
    new IntersectionObserver(
      ([entry]) => {
        visible = entry.isIntersecting;
        sync();
      },
      { threshold: 0.4 },
    ).observe(root);
    reducedMotion.addEventListener('change', () => {
      if (reducedMotion.matches) stopAutoplay();
    });
    // The first command types itself too, once the stage has faded in.
    const first = panelOf(selected);
    if (first) replay(first, 900);
    startTurn();
  }

  tabs.forEach((tab, index) => {
    tab.addEventListener('click', () => {
      stopAutoplay();
      select(tab);
    });
    tab.addEventListener('keydown', (event) => {
      const step = { ArrowRight: 1, ArrowLeft: -1 }[event.key];
      const target =
        event.key === 'Home'
          ? tabs[0]
          : event.key === 'End'
            ? tabs[tabs.length - 1]
            : step
              ? tabs[(index + step + tabs.length) % tabs.length]
              : undefined;
      if (!target) return;
      event.preventDefault();
      stopAutoplay();
      select(target, true);
    });
  });

  new ResizeObserver(() => place()).observe(list);
  document.fonts?.ready.then(() => place());
}

// The nav pill lifts off the page as soon as the page moves under it.
function setUpNav(nav: HTMLElement): void {
  let lifted = false;
  scroll(() => {
    const next = window.scrollY > 12;
    if (next === lifted) return;
    lifted = next;
    nav.classList.toggle('is-lifted', lifted);
  });
}

// Depth in the hero: the horizon, the terminal, the panel and the sponge each
// move a different distance for the same scroll.
function setUpHero(wrap: HTMLElement): void {
  if (reducedMotion.matches) return;
  const offset = ['start end', 'end start'] as const;
  const layers: [string, number, number][] = [
    ['.stage__ground', -5, 5],
    ['.term--window', 2.5, -2.5],
    ['.stage__panel', 7, -7],
  ];
  layers.forEach(([selector, from, to]) => {
    const layer = wrap.querySelector<HTMLElement>(selector);
    if (!layer) return;
    scroll(animate(layer, { transform: [`translateY(${from}%)`, `translateY(${to}%)`] }, { ease: 'linear' }), {
      target: wrap,
      offset: [...offset],
    });
  });
}

function setUpFloat(image: HTMLElement): void {
  if (reducedMotion.matches) return;
  scroll(
    animate(
      image,
      { transform: ['translateY(18%) rotate(-7deg)', 'translateY(-26%) rotate(9deg)'] },
      { ease: 'linear' },
    ),
    { target: image.parentElement ?? image, offset: ['start end', 'end start'] },
  );
}

type Token = { element: HTMLElement; last: boolean };

// Wraps every word of a text in a span and leaves the stickers where they are,
// so words and stickers light up in reading order.
function tokenize(node: Node, tokens: Token[], inLast = false): void {
  [...node.childNodes].forEach((child) => {
    if (child.nodeType === Node.TEXT_NODE) {
      const parts = (child.textContent ?? '').split(/(\s+)/);
      const fragment = document.createDocumentFragment();
      parts.forEach((part) => {
        if (!part) return;
        if (/^\s+$/.test(part)) {
          fragment.append(' ');
          return;
        }
        const span = document.createElement('span');
        span.className = 'w';
        span.textContent = part;
        fragment.append(span);
        tokens.push({ element: span, last: inLast });
      });
      child.replaceWith(fragment);
      return;
    }
    if (!(child instanceof HTMLElement)) return;
    if (child.matches('.stk')) {
      tokens.push({ element: child, last: inLast });
      return;
    }
    tokenize(child, tokens, inLast || child.tagName === 'EM');
  });
}

// The statement holds the screen while you scroll through it. Reading it lights
// the words and piles up the clutter it names. Its last sentence sends a sponge
// across the screen, and the clutter leaves with it. Scrubbed, so it runs back.
function setUpStatement(section: HTMLElement): void {
  const text = section.querySelector<HTMLElement>('[data-words]');
  if (!text || reducedMotion.matches) return;

  const tokens: Token[] = [];
  tokenize(text, tokens);
  text.classList.add('is-scrubbed');
  section.classList.add('is-pinned');

  const firstLast = Math.max(
    0,
    tokens.findIndex((token) => token.last),
  );
  const chips = [...section.querySelectorAll<HTMLElement>('.chip')].map((element) => ({
    element,
    // Read from the computed style: a phone moves the chips in the stylesheet.
    x: Number(getComputedStyle(element).getPropertyValue('--x')) / 100,
    depth: Number(element.style.getPropertyValue('--d')) || 1,
  }));
  // Clutter appears in a shuffled but fixed order, not left to right.
  const order = chips.map((_, index) => (index * 5) % chips.length);
  const band = section.querySelector<HTMLElement>('[data-sweep-band]');
  const sponge = section.querySelector<HTMLElement>('[data-sweep-sponge]');

  const READ_END = 0.66; // every word before the last sentence is lit
  const SWEEP_START = 0.68;
  const SWEEP_END = 0.93;
  let lit = -1;
  let shown = -1;

  scroll(
    (progress: number) => {
      const reading = clamp((progress - 0.02) / (READ_END - 0.02));
      const sweep = clamp((progress - SWEEP_START) / (SWEEP_END - SWEEP_START));

      const tail = clamp((progress - READ_END) / 0.08);
      const count = Math.round(reading * firstLast + tail * (tokens.length - firstLast));
      if (count !== lit) {
        lit = count;
        tokens.forEach((token, index) => token.element.classList.toggle('is-on', index < count));
      }

      const visible = Math.round(clamp(reading / 0.92) * chips.length);
      if (visible !== shown) {
        shown = visible;
        chips.forEach((chip, index) => chip.element.classList.toggle('is-on', order[index] < visible));
      }

      const width = window.innerWidth;
      chips.forEach((chip) => {
        const drift = (0.5 - progress) * 90 * chip.depth;
        // The pass reaches a chip when it gets to where the chip sits.
        const local = clamp((sweep - chip.x * 0.55) / 0.4);
        const push = local * local * width * 1.15;
        chip.element.style.transform = `translate(${push}px, ${drift - local * 40}px) rotate(${local * 50}deg)`;
        chip.element.style.opacity = String(1 - clamp((local - 0.55) / 0.45));
      });

      if (band) {
        band.style.opacity = String(Math.sin(sweep * Math.PI));
        band.style.transform = `translateX(${-60 + sweep * 185}vw) skewX(-12deg)`;
      }
      if (sponge) {
        const height = window.innerHeight;
        const x = -0.25 * width + sweep * 1.4 * width;
        const y = height * (0.7 + Math.sin(sweep * Math.PI * 3) * 0.035);
        sponge.style.opacity = sweep > 0 && sweep < 1 ? '1' : '0';
        sponge.style.transform = `translate(${x}px, ${y}px) rotate(${-14 + sweep * 30}deg)`;
      }
    },
    { target: section, offset: ['start start', 'end end'] },
  );
}

// A heading split into words keeps its full text as its name for a screen reader.
function setUpSplit(heading: HTMLElement): void {
  if (reducedMotion.matches) return;
  heading.setAttribute('aria-label', (heading.textContent ?? '').replace(/\s+/g, ' ').trim());
  let index = 0;

  const walk = (node: Node) => {
    [...node.childNodes].forEach((child) => {
      if (child.nodeType === Node.TEXT_NODE) {
        const fragment = document.createDocumentFragment();
        (child.textContent ?? '').split(/(\s+)/).forEach((part) => {
          if (!part) return;
          if (/^\s+$/.test(part)) {
            fragment.append(' ');
            return;
          }
          const outer = document.createElement('span');
          const inner = document.createElement('span');
          outer.className = 'sw';
          outer.setAttribute('aria-hidden', 'true');
          outer.style.setProperty('--i', String(index++));
          inner.textContent = part;
          outer.append(inner);
          fragment.append(outer);
        });
        child.replaceWith(fragment);
        return;
      }
      if (!(child instanceof HTMLElement)) return;
      if (child.matches('.stk')) {
        child.style.setProperty('--i', String(index++));
        return;
      }
      walk(child);
    });
  };
  walk(heading);
}

function setUpReveals(): void {
  const show = (element: Element) => element.classList.add('is-in');
  const targets = document.querySelectorAll<HTMLElement>('[data-reveal], [data-split], [data-wave]');

  targets.forEach((element) => {
    if (element.matches('[data-wave]')) {
      [...element.children].forEach((child, index) =>
        (child as HTMLElement).style.setProperty('--i', String(index)),
      );
    }
    if (reducedMotion.matches) {
      show(element);
      return;
    }
    // A wiped element starts fully clipped, and a clipped element never counts
    // as in view. Its parent stands in for it.
    const wiped = element.dataset.reveal === 'wipe';
    const watched = wiped ? (element.parentElement ?? element) : element;
    inView(watched, () => show(element), {
      amount: element.matches('[data-split]') ? 0.6 : wiped ? 0.35 : 0.2,
    });
  });
}

// The light on a card follows the pointer.
function setUpSpotlight(grid: HTMLElement): void {
  if (!finePointer.matches) return;
  grid.addEventListener('pointermove', (event) => {
    const card = (event.target as HTMLElement).closest<HTMLElement>('.card');
    if (!card) return;
    const rect = card.getBoundingClientRect();
    card.style.setProperty('--mx', `${event.clientX - rect.left}px`);
    card.style.setProperty('--my', `${event.clientY - rect.top}px`);
  });
}

// The panel screenshot leans a few degrees toward the pointer.
function setUpTilt(frame: HTMLElement): void {
  const panel = frame.querySelector<HTMLElement>('.frame__panel');
  if (!panel || !finePointer.matches || reducedMotion.matches) return;
  const MAX = 5;

  frame.addEventListener('pointermove', (event) => {
    const rect = frame.getBoundingClientRect();
    const x = (event.clientX - rect.left) / rect.width - 0.5;
    const y = (event.clientY - rect.top) / rect.height - 0.5;
    panel.style.transitionDuration = '120ms';
    panel.style.transform = `rotateX(${-y * MAX}deg) rotateY(${x * MAX}deg) translateZ(8px)`;
  });
  frame.addEventListener('pointerleave', () => {
    panel.style.transitionDuration = '';
    panel.style.transform = '';
  });
}

function setUpSteps(group: HTMLElement): void {
  const output = group.closest('.rule')?.querySelector<HTMLOutputElement>('[data-steps-out]');
  if (!output) return;
  const show = (input: HTMLInputElement) => {
    output.value = input.value;
    if (reducedMotion.matches) return;
    animate(output, { opacity: [0, 1], y: [6, 0] }, { duration: 0.24, ease: [...EASE_OUT] });
  };

  group.addEventListener('change', (event) => {
    const input = event.target as HTMLInputElement;
    if (input.checked) show(input);
  });

  // Autoplay: while the rule is on screen the choices take turns, so the
  // command is seen changing. It stops at the first touch or key.
  const inputs = [...group.querySelectorAll<HTMLInputElement>('input[type="radio"]')];
  if (reducedMotion.matches || inputs.length < 2) return;
  let timer = 0;
  const tick = () => {
    const next = inputs[(inputs.findIndex((input) => input.checked) + 1) % inputs.length];
    next.checked = true;
    show(next);
  };
  const observer = new IntersectionObserver(
    ([entry]) => {
      window.clearInterval(timer);
      timer = entry.isIntersecting ? window.setInterval(tick, 1800) : 0;
    },
    { threshold: 0.6 },
  );
  observer.observe(group);
  const stop = () => {
    window.clearInterval(timer);
    observer.disconnect();
  };
  group.addEventListener('pointerdown', stop, { once: true });
  group.addEventListener('keydown', stop, { once: true });
}

function setUpCopy(root: HTMLElement): void {
  const button = root.querySelector<HTMLButtonElement>('[data-copy-btn]');
  const label = root.querySelector<HTMLElement>('[data-copy-label]');
  if (!button || !label || !navigator.clipboard) return;

  const idle = label.textContent ?? '';
  let timer = 0;

  button.addEventListener('click', async () => {
    try {
      await navigator.clipboard.writeText(button.dataset.copyText ?? '');
    } catch {
      return;
    }
    button.classList.add('is-copied');
    label.textContent = 'Copied';
    window.clearTimeout(timer);
    timer = window.setTimeout(() => {
      button.classList.remove('is-copied');
      label.textContent = idle;
    }, 1800);
  });
}

// One question open at a time. The answer grows to its own height and the
// chevron turns over. Without the script these are plain <details>.
function setUpFaq(list: HTMLElement): void {
  const items = [...list.querySelectorAll<HTMLDetailsElement>('details')];
  const running = new WeakMap<HTMLElement, { stop: () => void }>();

  const set = (item: HTMLDetailsElement, open: boolean) => {
    const body = item.querySelector<HTMLElement>('.qa__body');
    const inner = item.querySelector<HTMLElement>('.qa__in');
    item.dataset.open = String(open);
    if (!body || !inner || reducedMotion.matches) {
      item.open = open;
      return;
    }

    running.get(body)?.stop();
    const from = item.open ? body.offsetHeight : 0;
    item.open = true;
    body.style.height = 'auto';
    const to = open ? body.offsetHeight : 0;

    const controls = animate(
      body,
      { height: [`${from}px`, `${to}px`], opacity: open ? [from ? 1 : 0, 1] : [1, 0] },
      { duration: open ? 0.42 : 0.3, ease: [...EASE_OUT] },
    );
    running.set(body, controls);
    if (open) {
      animate(inner, { y: [-10, 0] }, { duration: 0.42, ease: [...EASE_OUT] });
    }
    controls.then(() => {
      if (running.get(body) !== controls) return;
      body.style.height = '';
      body.style.opacity = '';
      if (item.dataset.open === 'false') item.open = false;
    });
  };

  items.forEach((item) => {
    // The script takes over from the browser's own one-at-a-time grouping,
    // which would close the other answer without a transition.
    item.removeAttribute('name');
    item.dataset.open = String(item.open);

    item.querySelector('summary')?.addEventListener('click', (event) => {
      event.preventDefault();
      const opening = item.dataset.open !== 'true';
      if (opening) {
        items.forEach((other) => {
          if (other !== item && other.dataset.open === 'true') set(other, false);
        });
      }
      set(item, opening);
    });
  });
}

document.querySelectorAll<HTMLElement>('[data-nav]').forEach(setUpNav);
document.querySelectorAll<HTMLElement>('[data-term]').forEach(setUpTabs);
document.querySelectorAll<HTMLElement>('[data-hero]').forEach(setUpHero);
document.querySelectorAll<HTMLElement>('[data-float]').forEach(setUpFloat);
document.querySelectorAll<HTMLElement>('[data-sweep]').forEach(setUpStatement);
document.querySelectorAll<HTMLElement>('[data-split]').forEach(setUpSplit);
setUpReveals();
document.querySelectorAll<HTMLElement>('.bento').forEach(setUpSpotlight);
document.querySelectorAll<HTMLElement>('[data-tilt]').forEach(setUpTilt);
document.querySelectorAll<HTMLElement>('[data-steps]').forEach(setUpSteps);
document.querySelectorAll<HTMLElement>('[data-copy]').forEach(setUpCopy);
document.querySelectorAll<HTMLElement>('[data-faq]').forEach(setUpFaq);
