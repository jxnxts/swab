import { scroll } from 'motion';
import { animate } from 'motion/mini';

const reducedMotion = window.matchMedia('(prefers-reduced-motion: reduce)');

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
    animate(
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
  const replay = (panel: HTMLElement) => {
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
      animate(output, { opacity: [0, 1] }, { duration: 0.2, delay: 0.12 }).finished.then(() => {
        if (current === run) output.style.opacity = '';
      });
    };
    type();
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

  tabs.forEach((tab, index) => {
    tab.addEventListener('click', () => select(tab));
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
      select(target, true);
    });
  });

  new ResizeObserver(() => place()).observe(list);
  document.fonts?.ready.then(() => place());
}

// The statement rests in grey and turns to ink word by word as it crosses the
// screen. Scrubbed to the scrollbar, so it runs back on the way up.
function setUpStatement(text: HTMLElement): void {
  if (reducedMotion.matches) return;

  const words = (text.textContent ?? '').trim().split(/\s+/);
  text.textContent = '';
  const spans = words.map((word, index) => {
    const span = document.createElement('span');
    span.className = 'w';
    span.textContent = word;
    text.append(span, index < words.length - 1 ? ' ' : '');
    return span;
  });
  text.classList.add('is-scrubbed');

  let lit = -1;
  scroll(
    (progress: number) => {
      const count = Math.round(progress * spans.length);
      if (count === lit) return;
      lit = count;
      spans.forEach((span, index) => span.classList.toggle('is-on', index < count));
    },
    {
      target: text,
      offset: [
        [0, 0.85],
        [1, 0.45],
      ],
    },
  );
}

function setUpSteps(group: HTMLElement): void {
  const output = group.closest('.rule')?.querySelector<HTMLOutputElement>('[data-steps-out]');
  if (!output) return;
  group.addEventListener('change', (event) => {
    const input = event.target as HTMLInputElement;
    if (input.checked) output.value = input.value;
  });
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

document.querySelectorAll<HTMLElement>('[data-term]').forEach(setUpTabs);
document.querySelectorAll<HTMLElement>('[data-words]').forEach(setUpStatement);
document.querySelectorAll<HTMLElement>('[data-steps]').forEach(setUpSteps);
document.querySelectorAll<HTMLElement>('[data-copy]').forEach(setUpCopy);
