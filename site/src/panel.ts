// The Swab panel as a working illustration. It is drawn in HTML and SVG from
// the SwiftUI sources of the app, and it behaves like the app: the gauges
// tick, the sections open, the switches switch, and Clean up asks first.
// Nothing here reads the visitor's Mac. The numbers are the ones the terminal
// in the hero shows, so the two tell the same story.

type Metric = 'cpu' | 'memory' | 'disk';
type Section = 'none' | 'processes' | 'targets' | 'quit';
type Mode = 'hero' | 'demo';

interface Target {
  id: string;
  title: string;
  detail: string;
  size: number | null;
  found: number | null;
  unmeasured: string;
  on: boolean;
}

interface Process {
  name: string;
  bytes: number;
  cpu: number;
  icon?: string;
  asking?: boolean;
}

interface OpenApp {
  name: string;
  icon: string;
  inUse: boolean;
  kept: boolean;
  unusedFor: number;
}

const KB = 1e3;
const MB = 1e6;
const GB = 1e9;
const STEPS = [15, 30, 60, 120, 240, 480, 720, 1440, 2880];
const CAPACITY = 60;
const SPARK_W = 294;
const SPARK_H = 30;
const SPARK_STEP = SPARK_W / (CAPACITY - 1);

const reducedMotion = window.matchMedia('(prefers-reduced-motion: reduce)');

// The page in Portuguese shows the panel in Portuguese. The words are the
// app's own, from Resources/pt-BR.lproj/Localizable.strings, and the key is the
// English text, as it is there. %@ stands for a value, %1$@ for the first one.
const PT: Record<string, string> = {
  Memory: 'Memória',
  Disk: 'Disco',
  'User %@, system %@': 'Usuário %1$@, sistema %2$@',
  '%@ of %@': '%1$@ de %2$@',
  '%@ free of %@': '%1$@ livres de %2$@',
  'Normal pressure': 'Pressão normal',
  '%@ file cache': '%@ de cache de arquivos',
  'Clean up': 'Limpar',
  'Free memory': 'Liberar memória',
  '%@ in %@': '%1$@ em %2$@',
  '1 category': '1 categoria',
  '%@ categories': '%@ categorias',
  'Apps and tools rebuild these files when they need them. Deleting cannot be undone.':
    'Os apps e as ferramentas recriam esses arquivos quando precisam. Não dá para desfazer.',
  Cancel: 'Cancelar',
  'Delete %@': 'Apagar %@',
  'Deleting…': 'Apagando…',
  'Deleting %@…': 'Apagando %@…',
  'Deleted %@.': 'Foram apagados %@.',
  'Deleted %@. Free disk space went from %@ to %@.':
    'Foram apagados %1$@. O espaço livre em disco foi de %2$@ para %3$@.',
  'Flushing the file cache…': 'Esvaziando o cache de arquivos…',
  'Flushed %@ of file cache from memory.': 'Foram liberados %@ de cache de arquivos da memória.',
  Processes: 'Processos',
  'What is using the most memory or CPU. Quit one to free what it holds.':
    'O que mais está usando memória ou CPU. Encerre um processo para liberar o que ele ocupa.',
  Quit: 'Encerrar',
  'Quit %@': 'Encerrar %@',
  'Asked %@ to quit.': 'O Swab pediu para encerrar %@.',
  'What to clean': 'O que limpar',
  'Measure again': 'Medir de novo',
  'Files that apps and tools rebuild when they need them. Clean up deletes what is switched on here.':
    'Arquivos que os apps e as ferramentas recriam quando precisam. Limpar apaga o que estiver ativado aqui.',
  'Quit unused apps': 'Encerrar apps sem uso',
  'Swab quits apps the way Command-Q does, so an app with unsaved work asks you first.':
    'O Swab encerra os apps como o Command-Q faria: se houver algo não salvo, o app pergunta antes.',
  'When unused for': 'Sem uso há',
  'Quit apps left unused': 'Encerrar apps que ficam sem uso',
  'Time unused': 'Tempo sem uso',
  'When the last window closes': 'Ao fechar a última janela',
  'Quit apps when their last window closes': 'Encerrar apps ao fechar a última janela',
  'Switch on a rule to see which apps Swab will quit, and when.':
    'Ative uma regra para ver quais apps o Swab vai encerrar, e quando.',
  'No other apps are open.': 'Nenhum outro app está aberto.',
  Off: 'Desativado',
  On: 'Ativado',
  'Keep open': 'Manter aberto',
  'Kept open': 'Fica aberto',
  'In use': 'Em uso',
  'Quits in %@': 'Encerra em %@',
  'Quits when its last window closes': 'Encerra ao fechar a última janela',
  'under 1 min': 'menos de 1 min',
  '%@ minutes': '%@ minutos',
  '1 hour': '1 hora',
  '%@ hours': '%@ horas',
  'App caches': 'Caches de apps',
  '~/Library/Caches, except Apple and iCloud': '~/Library/Caches, menos Apple e iCloud',
  'Developer caches': 'Caches de desenvolvimento',
  'Xcode and simulators': 'Xcode e simuladores',
  'DerivedData, simulator caches, previews': 'DerivedData, caches dos simuladores, prévias',
  'Build cache and images no container uses': 'Cache de build e imagens sem contêiner',
  'Old tool versions': 'Versões antigas de ferramentas',
  'Old Codex and cursor-agent releases': 'Versões antigas do Codex e do cursor-agent',
  'Claude Code temp files': 'Temporários do Claude Code',
  'Closed sessions in /private/tmp': 'Sessões encerradas em /private/tmp',
  'Models and browsers': 'Modelos e navegadores',
  'Hugging Face, Playwright and Puppeteer downloads': 'Downloads do Hugging Face, Playwright e Puppeteer',
  Trash: 'Lixo',
  'macOS cleanup queue': 'Fila de limpeza do macOS',
  '/private/var/dirs_cleaner, needs the admin password': '/private/var/dirs_cleaner, pede a senha de administrador',
  'not running': 'parado',
  unknown: 'desconhecido',
  // Not in the app: the names macOS gives these apps, and the name of the drawing.
  Calculator: 'Calculadora',
  Music: 'Música',
  Notes: 'Notas',
  Preview: 'Pré-Visualização',
  'The Swab panel, as an illustration you can try': 'O painel do Swab, numa ilustração que você pode testar',
};

const portuguese = document.documentElement.lang.toLowerCase().startsWith('pt');

function t(key: string, ...values: (string | number)[]): string {
  const text = (portuguese && PT[key]) || key;
  let next = 0;
  return text.replace(/%(?:(\d)\$)?@/g, (_, place?: string) => String(values[place ? Number(place) - 1 : next++] ?? ''));
}

// The same wording the app uses, from Sources/SwabApp/L10n.swift: "24.3 GB" in
// English and "24,3 GB" in Portuguese.
function bytes(value: number): string {
  if (value < KB) return `${Math.round(value)} B`;
  if (value < MB) return `${Math.round(value / KB)} KB`;
  if (value < GB) return `${Math.round(value / MB)} MB`;
  const text = `${(value / GB).toFixed(1).replace(/\.0$/, '')} GB`;
  return portuguese ? text.replace('.', ',') : text;
}

const percent = (fraction: number) => `${Math.round(Math.min(1, Math.max(0, fraction)) * 100)}%`;

function timeLeft(seconds: number): string {
  if (seconds < 60) return t('under 1 min');
  const minutes = Math.floor(seconds / 60);
  const hours = Math.floor(minutes / 60);
  const rest = minutes % 60;
  if (hours > 0 && rest > 0) return `${hours} h ${rest} min`;
  if (hours > 0) return `${hours} h`;
  return `${rest} min`;
}

function stepName(minutes: number): string {
  if (minutes < 60) return t('%@ minutes', minutes);
  return minutes === 60 ? t('1 hour') : t('%@ hours', minutes / 60);
}

const categories = (count: number) => (count === 1 ? t('1 category') : t('%@ categories', count));

// Small drawings in the place of SF Symbols and of the apps' own icons.
const ICON = {
  gear: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"><path d="M9.671 4.136a2.34 2.34 0 0 1 4.659 0 2.34 2.34 0 0 0 3.319 1.915 2.34 2.34 0 0 1 2.33 4.033 2.34 2.34 0 0 0 0 3.831 2.34 2.34 0 0 1-2.33 4.033 2.34 2.34 0 0 0-3.319 1.915 2.34 2.34 0 0 1-4.659 0 2.34 2.34 0 0 0-3.32-1.915 2.34 2.34 0 0 1-2.33-4.033 2.34 2.34 0 0 0 0-3.831A2.34 2.34 0 0 1 6.35 6.051a2.34 2.34 0 0 0 3.319-1.915"/><circle cx="12" cy="12" r="3"/></svg>',
  chevron:
    '<svg viewBox="0 0 12 9" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"><path d="m4.25 1 3.5 3.5L4.25 8"/></svg>',
  again:
    '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="M21 12a9 9 0 1 1-9-9c2.52 0 4.93 1 6.74 2.74L21 8"/><path d="M21 3v5h-5"/></svg>',
  updown:
    '<svg viewBox="0 0 8 11" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="M1.5 3.75 4 1.25l2.5 2.5M1.5 7.25 4 9.75l2.5-2.5"/></svg>',
  quit: '<svg viewBox="0 0 14 14"><circle cx="7" cy="7" r="7" fill="currentColor"/><path d="m4.6 4.6 4.8 4.8M9.4 4.6 4.6 9.4" stroke="#1e1e1e" stroke-width="1.5" stroke-linecap="round"/></svg>',
  spinner:
    '<svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round"><path d="M8 1.5v3" opacity="1"/><path d="m12.6 3.4-2.1 2.1" opacity=".86"/><path d="M14.5 8h-3" opacity=".72"/><path d="m12.6 12.6-2.1-2.1" opacity=".58"/><path d="M8 14.5v-3" opacity=".46"/><path d="m3.4 12.6 2.1-2.1" opacity=".36"/><path d="M1.5 8h3" opacity=".28"/><path d="m3.4 3.4 2.1 2.1" opacity=".2"/></svg>',
  cursor:
    '<svg viewBox="0 0 17 24"><path d="M1.5 1.5v18.2l4.6-4.3 3 6.9 2.9-1.3-3-6.8h6.2z" fill="#000" stroke="#fff" stroke-width="1.4" stroke-linejoin="round"/></svg>',
  chrome:
    '<svg viewBox="0 0 18 18"><circle cx="9" cy="9" r="8.5" fill="#fff"/><path d="M9 1.2a7.8 7.8 0 0 1 6.75 3.9H9a3.9 3.9 0 0 0-3.38 1.95L3.1 3.9A7.8 7.8 0 0 1 9 1.2z" fill="#ea4335"/><path d="M15.75 5.1A7.8 7.8 0 0 1 9.6 16.78l3.38-5.83a3.9 3.9 0 0 0 0-3.9z" fill="#fbbc04" transform="rotate(0 9 9)"/><path d="M9.6 16.78A7.8 7.8 0 0 1 3.1 3.9l2.52 4.36A3.9 3.9 0 0 0 9 12.9c.74 0 1.42-.2 2-.56z" fill="#34a853"/><circle cx="9" cy="9" r="3.05" fill="#4285f4" stroke="#fff" stroke-width=".9"/></svg>',
  calculator:
    '<svg viewBox="0 0 18 18"><rect x="1" y="1" width="16" height="16" rx="4" fill="#3a3a3c"/><rect x="1" y="1" width="16" height="16" rx="4" fill="none" stroke="rgb(255 255 255 / .14)"/><rect x="3.6" y="3.4" width="10.8" height="3.2" rx="1" fill="#8e8e93"/><g fill="#636366"><circle cx="5" cy="9.4" r="1.25"/><circle cx="9" cy="9.4" r="1.25"/><circle cx="5" cy="13" r="1.25"/><circle cx="9" cy="13" r="1.25"/></g><g fill="#ff9f0a"><circle cx="13" cy="9.4" r="1.25"/><circle cx="13" cy="13" r="1.25"/></g></svg>',
  notes:
    '<svg viewBox="0 0 18 18"><rect x="1" y="1" width="16" height="16" rx="4" fill="#fdfdfb"/><path d="M1 5a4 4 0 0 1 4-4h8a4 4 0 0 1 4 4v1H1z" fill="#ffd426"/><path d="M4 9.2h10M4 11.7h10M4 14.2h6.5" stroke="#c9c9c4" stroke-width=".9" stroke-linecap="round"/></svg>',
  preview:
    '<svg viewBox="0 0 18 18"><defs><linearGradient id="swp-pv" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#7cc4ff"/><stop offset="1" stop-color="#1668e3"/></linearGradient></defs><rect x="1" y="1" width="16" height="16" rx="4" fill="url(#swp-pv)"/><rect x="4" y="4.4" width="10" height="7.4" rx="1.2" fill="#fff"/><path d="m4.6 11 2.6-2.8 2 2 1.6-1.4 2.6 2.6" fill="none" stroke="#1668e3" stroke-width=".9" stroke-linejoin="round"/><circle cx="11.2" cy="6.6" r=".9" fill="#ffb300"/><rect x="6.5" y="13" width="5" height="1.6" rx=".8" fill="#0b3f9c"/></svg>',
  mail: '<svg viewBox="0 0 18 18"><rect x="1" y="1" width="16" height="16" rx="4" fill="#2f8cf5"/><rect x="4" y="5.6" width="10" height="6.8" rx="1.3" fill="#fff"/><path d="m4.5 6.3 4.5 3.5 4.5-3.5" fill="none" stroke="#2f8cf5" stroke-width="1" stroke-linecap="round" stroke-linejoin="round"/></svg>',
  music:
    '<svg viewBox="0 0 18 18"><rect x="1" y="1" width="16" height="16" rx="4" fill="#fa3c55"/><path d="M7.5 12.1V6.1l5-1.1v6" fill="none" stroke="#fff" stroke-width="1.3" stroke-linecap="round" stroke-linejoin="round"/><circle cx="6.3" cy="12.1" r="1.5" fill="#fff"/><circle cx="11.3" cy="11" r="1.5" fill="#fff"/></svg>',
  terminal:
    '<svg viewBox="0 0 18 18"><rect x="1" y="1" width="16" height="16" rx="4" fill="#1c2130"/><rect x="1.5" y="1.5" width="15" height="15" rx="3.5" fill="none" stroke="#fff" stroke-opacity=".28"/><path d="m4.9 6.4 2.6 2.4-2.6 2.4M9 11.6h4" fill="none" stroke="#fff" stroke-width="1.3" stroke-linecap="round" stroke-linejoin="round"/></svg>',
};

// The Dock of the Mac in the hero: Terminal, and the apps the panel lists as
// open. When Swab quits one, it leaves the Dock, and it comes back when the
// panel says it is open again.
const DOCK: [string, keyof typeof ICON][] = [
  ['Terminal', 'terminal'],
  ['Google Chrome', 'chrome'],
  ['Music', 'music'],
  ['Mail', 'mail'],
  ['Calculator', 'calculator'],
  ['Notes', 'notes'],
  ['Preview', 'preview'],
];

export function mountDock(dock: HTMLElement): void {
  dock.innerHTML = DOCK.map(([name, id]) => `<span class="dock__app" data-name="${name}">${ICON[id]}</span>`).join('');
  dock.closest('[data-term]')?.addEventListener('swab:dock', (event) => {
    const { name, open } = (event as CustomEvent<{ name: string; open: boolean }>).detail;
    dock.querySelector(`[data-name="${name}"]`)?.classList.toggle('is-gone', !open);
  });
}

const blank = '<span class="swp-row__icon"></span>';
const icon = (name: keyof typeof ICON) => `<span class="swp-row__icon">${ICON[name]}</span>`;
const spinner = (mini = false) => `<i class="swp-spin${mini ? ' swp-spin--mini' : ''}">${ICON.spinner}</i>`;

function ring(id: Metric, name: string): string {
  return `
    <button class="swp-tile" data-act="metric" data-id="${id}" aria-pressed="false">
      <span class="swp-ring" data-r="ring-${id}">
        <svg viewBox="0 0 44 44" aria-hidden="true">
          <circle class="swp-ring__track" cx="22" cy="22" r="20" />
          <circle class="swp-ring__bar" cx="22" cy="22" r="20" pathLength="100" />
        </svg>
        <b></b>
      </span>
      <span class="swp-tile__name">${name}</span>
    </button>`;
}

function section(id: Exclude<Section, 'none'>, title: string, note: string, body: string): string {
  return `
    <div class="swp-sec" data-sec="${id}">
      <div class="swp-sec__head">
        <button class="swp-sec__btn" data-act="section" data-id="${id}" aria-expanded="false">${ICON.chevron}<span>${title}</span></button>
        <span class="swp-sec__trail" data-r="trail-${id}"></span>
      </div>
      <div class="swp-sec__body">
        <div class="swp-sec__in">
          <p class="swp-note">${note}</p>
          ${body}
        </div>
      </div>
    </div>`;
}

const TEMPLATE = `
  <div class="swp__head">
    <span class="swp__name">Swab</span>
    <span class="swp__gear" aria-hidden="true">${ICON.gear}</span>
  </div>
  <div class="swp__tiles">
    ${ring('cpu', 'CPU')}${ring('memory', t('Memory'))}${ring('disk', t('Disk'))}
  </div>
  <div class="swp-box swp-detail" data-r="detail">
    <div class="swp-detail__row"><span data-r="d-title"></span><span data-r="d-primary"></span></div>
    <svg class="swp-spark" data-r="spark" viewBox="0 0 ${SPARK_W} ${SPARK_H}" preserveAspectRatio="none" aria-hidden="true">
      <line class="swp-spark__base" x1="0" x2="${SPARK_W}" y1="${SPARK_H - 0.5}" y2="${SPARK_H - 0.5}" />
      <g data-r="spark-g"><path class="swp-spark__fill" /><path class="swp-spark__line" /></g>
    </svg>
    <div class="swp-detail__sub" data-r="d-secondary"></div>
  </div>
  <div class="swp__actions" data-r="actions">
    <button class="swp-btn swp-btn--prom" data-act="clean"><span>${t('Clean up')}</span><span class="swp-btn__size" data-r="clean-size"></span></button>
    <button class="swp-btn" data-act="free">${t('Free memory')}</button>
  </div>
  <div class="swp-box swp-confirm" data-r="confirm" hidden></div>
  <div class="swp__status" data-r="status" role="status" hidden></div>
  <div class="swp__sections" data-r="sections">
    ${section('processes', t('Processes'), t('What is using the most memory or CPU. Quit one to free what it holds.'), '<div class="swp-box swp-list" data-r="list-processes"></div>')}
    ${section('targets', t('What to clean'), t('Files that apps and tools rebuild when they need them. Clean up deletes what is switched on here.'), '<div class="swp-box swp-list swp-list--scroll" data-r="list-targets"></div>')}
    ${section(
      'quit',
      t('Quit unused apps'),
      t('Swab quits apps the way Command-Q does, so an app with unsaved work asks you first.'),
      `<div class="swp-box swp-rules">
        <div class="swp-rule">
          <span>${t('When unused for')}</span>
          <button class="swp-pop" data-act="step" data-r="step" aria-label="${t('Time unused')}"><span></span>${ICON.updown}</button>
          <button class="swp-sw" role="switch" data-act="rule" data-id="idle" aria-label="${t('Quit apps left unused')}"><i></i></button>
        </div>
        <div class="swp-rule">
          <span>${t('When the last window closes')}</span>
          <button class="swp-sw" role="switch" data-act="rule" data-id="last" aria-label="${t('Quit apps when their last window closes')}"><i></i></button>
        </div>
      </div>
      <div class="swp-box" data-r="list-apps"></div>`,
    )}
  </div>
  <span class="swp-cursor" data-r="cursor" aria-hidden="true">${ICON.cursor}</span>`;

export function mountPanel(mount: HTMLElement, mode: Mode): void {
  const root = document.createElement('div');
  // In the hero the panel is on the screen of a Mac. The menu bar item shows
  // its memory reading, and the Dock hears which apps open and quit.
  const desk = mode === 'hero' ? mount.closest<HTMLElement>('[data-term]') : null;
  const menuMemory = desk?.querySelector<HTMLElement>('[data-mac-memory]') ?? null;
  const tell = (name: string, open: boolean) =>
    desk?.dispatchEvent(new CustomEvent('swab:dock', { detail: { name, open } }));
  root.className = 'swp';
  root.setAttribute('role', 'group');
  root.setAttribute('aria-label', t('The Swab panel, as an illustration you can try'));
  root.innerHTML = TEMPLATE;

  const ref = <T extends Element = HTMLElement>(name: string) => root.querySelector<T>(`[data-r="${name}"]`)!;

  // The Mac in the hero terminal: 18% CPU, 6.1 GB of 15 GB, 47.1 GB free of 343.1 GB.
  const state = {
    metric: 'cpu' as Metric,
    open: (mode === 'demo' ? 'quit' : 'targets') as Section,
    user: 0.13,
    system: 0.05,
    memoryTotal: 15 * GB,
    memoryUsed: 6.1 * GB,
    cached: 2.1 * GB,
    diskTotal: 343.1 * GB,
    diskFree: 47.1 * GB,
    sort: 'memory' as 'memory' | 'cpu',
    confirming: false,
    scanning: false,
    busy: null as string | null,
    result: null as string | null,
    idle: true,
    idleMinutes: 60,
    lastWindow: true,
  };

  const targets: Target[] = [
    { id: 'app-caches', title: t('App caches'), detail: t('~/Library/Caches, except Apple and iCloud'), found: 403 * MB, on: true },
    { id: 'dev-caches', title: t('Developer caches'), detail: 'npm, yarn, bun, uv, pip, Gradle, Cargo, Homebrew', found: 4 * KB, on: true },
    { id: 'xcode', title: t('Xcode and simulators'), detail: t('DerivedData, simulator caches, previews'), found: 0, on: true },
    { id: 'logs', title: 'Logs', detail: '~/Library/Logs', found: 127 * KB, on: true },
    { id: 'docker', title: 'Docker', detail: t('Build cache and images no container uses'), found: null, on: true, unmeasured: t('not running') },
    { id: 'old-versions', title: t('Old tool versions'), detail: t('Old Codex and cursor-agent releases'), found: 0, on: true },
    { id: 'claude-temp', title: t('Claude Code temp files'), detail: t('Closed sessions in /private/tmp'), found: 0, on: true },
    { id: 'tool-downloads', title: t('Models and browsers'), detail: t('Hugging Face, Playwright and Puppeteer downloads'), found: 0, on: false },
    { id: 'trash', title: t('Trash'), detail: '', found: 0, on: false },
    { id: 'system-queue', title: t('macOS cleanup queue'), detail: t('/private/var/dirs_cleaner, needs the admin password'), found: null, on: false, unmeasured: t('unknown') },
  ].map((target) => ({ unmeasured: '—', ...target, size: target.found }));

  const everyProcess: Process[] = [
    { name: 'Google Chrome', bytes: 225 * MB, cpu: 44.2, icon: icon('chrome') },
    { name: 'Runner.Worker', bytes: 95 * MB, cpu: 1.4 },
    { name: 'Runner.Listener', bytes: 78 * MB, cpu: 0 },
    { name: 'mdworker_shared', bytes: 46 * MB, cpu: 0.2 },
    { name: 'MTLCompilerService', bytes: 42 * MB, cpu: 0.6 },
  ];
  let processes = everyProcess.map((process) => ({ ...process }));

  // The Mac in the hero has two more apps open, close to their time, so the
  // Dock shows Swab quitting them.
  const everyApp: OpenApp[] = [
    ...(mode === 'hero'
      ? [
          { name: 'Music', icon: icon('music'), inUse: false, kept: false, unusedFor: 56 * 60 },
          { name: 'Mail', icon: icon('mail'), inUse: false, kept: false, unusedFor: 53 * 60 },
        ]
      : []),
    { name: 'Calculator', icon: icon('calculator'), inUse: false, kept: false, unusedFor: 49 * 60 },
    { name: 'Notes', icon: icon('notes'), inUse: false, kept: true, unusedFor: 22 * 60 },
    { name: 'Preview', icon: icon('preview'), inUse: true, kept: false, unusedFor: 0 },
  ];
  let apps = everyApp.map((app) => ({ ...app }));

  // Readings for the charts, newest last, with one more than fits so the
  // newest can slide in from past the right edge.
  let phase = Math.random() * 10;
  const cpuAt = (t: number) =>
    Math.max(0.04, 0.16 + 0.05 * Math.sin(t / 3.1) + 0.03 * Math.sin(t / 1.3 + 1) + (Math.sin(t / 9.7) > 0.96 ? 0.24 : 0));
  const memoryAt = (t: number) => 0.405 + 0.012 * Math.sin(t / 9) + 0.006 * Math.sin(t / 2.7);
  const cpuHistory = Array.from({ length: CAPACITY + 1 }, (_, index) => cpuAt(phase - (CAPACITY - index)));
  const memoryHistory = Array.from({ length: CAPACITY + 1 }, (_, index) => memoryAt(phase - (CAPACITY - index)));

  // What the panel says about itself

  const cpuUsed = () => state.user + state.system;
  const memoryFraction = () => state.memoryUsed / state.memoryTotal;
  const diskFraction = () => 1 - state.diskFree / state.diskTotal;
  const cpuTint = () => (cpuUsed() > 0.9 ? 'red' : cpuUsed() > 0.7 ? 'orange' : 'blue');
  const diskTint = () => (diskFraction() > 0.85 ? 'orange' : 'blue');
  const selected = () => targets.filter((target) => target.on);
  const selectedSize = () => selected().reduce((sum, target) => sum + (target.size ?? 0), 0);

  const leftFor = (app: OpenApp) => Math.max(0, state.idleMinutes * 60 - app.unusedFor);

  function outlook(app: OpenApp): string {
    if (app.inUse) return t('In use');
    if (app.kept) return t('Kept open');
    if (state.idle) return t('Quits in %@', timeLeft(leftFor(app)));
    if (state.lastWindow) return t('Quits when its last window closes');
    return '';
  }

  function quitSummary(): string {
    if (!state.idle && !state.lastWindow) return t('Off');
    const counting = apps.filter((app) => !app.inUse && !app.kept);
    if (!state.idle || counting.length === 0) return t('On');
    const next = counting.reduce((first, app) => (leftFor(app) < leftFor(first) ? app : first));
    return t('%@ in %@', t(next.name), timeLeft(leftFor(next)));
  }

  const processValue = (process: Process) =>
    state.sort === 'cpu' ? `${Math.round(process.cpu)}%` : bytes(process.bytes);

  function sizeText(target: Target): string {
    return target.size === null ? target.unmeasured : bytes(target.size);
  }

  // Drawing

  function sparkPath(values: number[]): { line: string; area: string } {
    const top = 1.5;
    const usable = SPARK_H - top - 1;
    const points = values.map((value, index) => ({
      x: SPARK_W + SPARK_STEP - (values.length - 1 - index) * SPARK_STEP,
      y: top + usable * (1 - Math.min(1, Math.max(0, value))),
    }));
    const p = (point: { x: number; y: number }) => `${point.x.toFixed(2)} ${point.y.toFixed(2)}`;
    let line = `M${p(points[0])}`;
    for (let index = 1; index < points.length; index += 1) {
      const previous = points[index - 1];
      const mid = { x: (previous.x + points[index].x) / 2, y: (previous.y + points[index].y) / 2 };
      line += index === 1 ? `L${p(mid)}` : `Q${p(previous)} ${p(mid)}`;
    }
    const last = points[points.length - 1];
    line += `L${p(last)}`;
    return { line, area: `${line}L${last.x.toFixed(2)} ${SPARK_H}L${points[0].x.toFixed(2)} ${SPARK_H}Z` };
  }

  let slide: Animation | undefined;

  function drawSpark(move: boolean): void {
    const group = ref<SVGGElement>('spark-g');
    const values = state.metric === 'memory' ? memoryHistory : cpuHistory;
    const { line, area } = sparkPath(values);
    group.querySelector('.swp-spark__line')!.setAttribute('d', line);
    group.querySelector('.swp-spark__fill')!.setAttribute('d', area);
    slide?.cancel();
    if (move) {
      // The newest reading waits past the right edge and slides in over a second.
      slide = group.animate([{ transform: 'translateX(0)' }, { transform: `translateX(${-SPARK_STEP}px)` }], {
        duration: 1000,
        easing: 'linear',
        fill: 'forwards',
      });
    } else {
      group.style.transform = `translateX(${-SPARK_STEP}px)`;
    }
  }

  function setRing(id: Metric, fraction: number, tint: string): void {
    const element = ref(`ring-${id}`);
    element.style.setProperty('--tint', `var(--p-${tint})`);
    element.querySelector<SVGCircleElement>('.swp-ring__bar')!.style.strokeDashoffset = String(
      100 - Math.min(1, Math.max(0, fraction)) * 100,
    );
    element.querySelector('b')!.textContent = percent(fraction);
  }

  function drawGauges(): void {
    setRing('cpu', cpuUsed(), cpuTint());
    setRing('memory', memoryFraction(), 'green');
    // In the hero the menu bar item of the Mac shows the same reading.
    if (menuMemory) menuMemory.textContent = percent(memoryFraction());
    setRing('disk', diskFraction(), diskTint());
    root.querySelectorAll<HTMLElement>('[data-act="metric"]').forEach((tile) => {
      tile.setAttribute('aria-pressed', String(tile.dataset.id === state.metric));
    });

    const spark = ref('spark');
    const secondary = ref('d-secondary');
    if (state.metric === 'cpu') {
      ref('d-title').textContent = 'CPU';
      ref('d-primary').textContent = t('User %@, system %@', percent(state.user), percent(state.system));
    } else if (state.metric === 'memory') {
      ref('d-title').textContent = t('Memory');
      ref('d-primary').textContent = t('%@ of %@', bytes(state.memoryUsed), bytes(state.memoryTotal));
      secondary.textContent = `${t('Normal pressure')}, ${t('%@ file cache', bytes(state.cached))}`;
    } else {
      ref('d-title').textContent = t('Disk');
      ref('d-primary').textContent = t('%@ free of %@', bytes(state.diskFree), bytes(state.diskTotal));
    }
    spark.toggleAttribute('hidden', state.metric === 'disk');
    secondary.hidden = state.metric !== 'memory';
    ref('detail').style.setProperty('--tint', `var(--p-${state.metric === 'memory' ? 'green' : cpuTint()})`);
  }

  function drawActions(): void {
    const actions = ref('actions');
    const confirm = ref('confirm');
    const status = ref('status');
    const count = selected().length;
    const nothing = !state.scanning && selectedSize() === 0;

    actions.hidden = state.confirming;
    confirm.hidden = !state.confirming;
    ref('sections').hidden = state.confirming;

    const clean = actions.querySelector<HTMLElement>('[data-act="clean"]')!;
    const off = count === 0 || nothing || state.busy !== null;
    clean.setAttribute('aria-disabled', String(off));
    actions.querySelector<HTMLElement>('[data-act="free"]')!.setAttribute('aria-disabled', String(state.busy !== null));
    ref('clean-size').textContent = !state.scanning && count > 0 ? bytes(selectedSize()) : '';

    if (state.confirming) {
      const total = bytes(selectedSize());
      confirm.innerHTML = `
        <div class="swp-confirm__title">${t('%@ in %@', total, categories(count))}</div>
        <div class="swp-confirm__list">
          ${selected()
            .map((target) => `<div><span>${target.title}</span><span>${sizeText(target)}</span></div>`)
            .join('')}
        </div>
        <div class="swp-cap">${t('Apps and tools rebuild these files when they need them. Deleting cannot be undone.')}</div>
        <div class="swp-confirm__end">
          <button class="swp-btn" data-act="cancel">${t('Cancel')}</button>
          <button class="swp-btn swp-btn--danger" data-act="delete">${t('Delete %@', total)}</button>
        </div>`;
    }

    if (state.busy) {
      status.hidden = false;
      status.innerHTML = `${spinner()}<span>${state.busy}</span>`;
    } else if (state.result) {
      status.hidden = false;
      status.innerHTML = `<span>${state.result}</span>`;
    } else {
      status.hidden = true;
    }
  }

  function drawProcesses(): void {
    const sorted = [...processes].sort((a, b) => (state.sort === 'cpu' ? b.cpu - a.cpu : b.bytes - a.bytes));
    ref('list-processes').innerHTML = sorted
      .map(
        (process) => `
        <div class="swp-row swp-row--proc" data-name="${process.name}">
          ${process.icon ?? blank}
          <span class="swp-row__text"><span>${process.name}</span></span>
          ${
            process.asking
              ? `<button class="swp-btn swp-btn--small" data-act="keep" data-id="${process.name}">${t('Cancel')}</button>
                 <button class="swp-btn swp-btn--small swp-btn--danger" data-act="quit" data-id="${process.name}">${t('Quit')}</button>`
              : `<span class="swp-row__value">${processValue(process)}</span>
                 <button class="swp-x" data-act="ask" data-id="${process.name}" aria-label="${t('Quit %@', process.name)}">${ICON.quit}</button>`
          }
        </div>`,
      )
      .join('');
  }

  function drawTargets(): void {
    ref('list-targets').innerHTML = targets
      .map(
        (target) => `
        <div class="swp-row swp-row--tall">
          <span class="swp-row__text">
            <span>${target.title}</span>
            ${target.detail ? `<span class="swp-cap">${target.detail}</span>` : ''}
          </span>
          ${state.scanning ? spinner(true) : `<span class="swp-row__value${target.on ? ' is-on' : ''}">${sizeText(target)}</span>`}
          <button class="swp-sw swp-sw--mini" role="switch" data-act="target" data-id="${target.id}" aria-checked="${target.on}" aria-label="${target.title}"><i></i></button>
        </div>`,
      )
      .join('');
  }

  function drawApps(): void {
    const list = ref('list-apps');
    if (!state.idle && !state.lastWindow) {
      list.innerHTML = `<div class="swp-empty">${t('Switch on a rule to see which apps Swab will quit, and when.')}</div>`;
      return;
    }
    if (apps.length === 0) {
      list.innerHTML = `<div class="swp-empty">${t('No other apps are open.')}</div>`;
      return;
    }
    list.innerHTML = `
      <div class="swp-list__label">${t('Keep open')}</div>
      <div class="swp-list">
        ${apps
          .map(
            (app) => `
          <div class="swp-row swp-row--tall" data-app="${app.name}">
            ${app.icon}
            <span class="swp-row__text"><span>${t(app.name)}</span><span class="swp-cap" data-outlook>${outlook(app)}</span></span>
            <button class="swp-sw swp-sw--mini" role="switch" data-act="kept" data-id="${app.name}" aria-checked="${app.kept}" aria-label="${t('Keep open')}, ${t(app.name)}"><i></i></button>
          </div>`,
          )
          .join('')}
      </div>`;
  }

  // The words that change every second, without rebuilding the rows.
  function drawOutlooks(): void {
    apps.forEach((app) => {
      const row = root.querySelector(`[data-app="${app.name}"] [data-outlook]`);
      if (row) row.textContent = outlook(app);
    });
    ref('trail-quit').textContent = quitSummary();
  }

  function drawSections(): void {
    root.querySelectorAll<HTMLElement>('.swp-sec').forEach((element) => {
      const open = element.dataset.sec === state.open;
      element.classList.toggle('is-open', open);
      element.querySelector('.swp-sec__btn')!.setAttribute('aria-expanded', String(open));
      element.querySelector<HTMLElement>('.swp-sec__body')!.inert = !open;
    });

    const top = [...processes].sort((a, b) => (state.sort === 'cpu' ? b.cpu - a.cpu : b.bytes - a.bytes))[0];
    ref('trail-processes').innerHTML =
      state.open === 'processes'
        ? `<span class="swp-seg">
             <button data-act="sort" data-id="memory" aria-pressed="${state.sort === 'memory'}">${t('Memory')}</button>
             <button data-act="sort" data-id="cpu" aria-pressed="${state.sort === 'cpu'}">CPU</button>
           </span>`
        : top
          ? `${top.name}, ${processValue(top)}`
          : '';

    ref('trail-targets').innerHTML = state.scanning
      ? spinner(true)
      : state.open === 'targets'
        ? `<button class="swp-icon-btn" data-act="scan" aria-label="${t('Measure again')}">${ICON.again}</button>`
        : t('%@ of %@', selected().length, targets.length);

    const step = ref('step');
    step.querySelector('span')!.textContent = stepName(state.idleMinutes);
    step.setAttribute('aria-disabled', String(!state.idle));
    root.querySelector('[data-id="idle"]')!.setAttribute('aria-checked', String(state.idle));
    root.querySelector('[data-id="last"]')!.setAttribute('aria-checked', String(state.lastWindow));
    ref('trail-quit').textContent = quitSummary();
  }

  function draw(): void {
    drawGauges();
    drawActions();
    drawProcesses();
    drawTargets();
    drawApps();
    drawSections();
  }

  // Time

  let run = 0;
  const wait = (ms: number) => new Promise<void>((resolve) => window.setTimeout(resolve, reducedMotion.matches ? 0 : ms));

  async function scan(): Promise<void> {
    if (state.busy || state.scanning) return;
    const mine = (run += 1);
    state.scanning = true;
    state.result = null;
    drawActions();
    drawTargets();
    drawSections();
    await wait(1100);
    if (mine !== run) return;
    targets.forEach((target) => {
      target.size = target.found;
    });
    state.diskFree = 47.1 * GB;
    state.scanning = false;
    draw();
  }

  async function clean(): Promise<void> {
    if (state.busy) return;
    const mine = (run += 1);
    const total = selectedSize();
    const before = state.diskFree;
    state.confirming = false;
    state.busy = t('Deleting…');
    draw();
    await wait(500);
    for (const target of selected()) {
      if (mine !== run) return;
      if (!target.size) continue;
      state.busy = t('Deleting %@…', target.title);
      drawActions();
      await wait(650);
      target.size = 0;
      drawTargets();
    }
    if (mine !== run) return;
    state.diskFree = before + total;
    state.busy = null;
    state.result =
      bytes(before) === bytes(state.diskFree)
        ? t('Deleted %@.', bytes(total))
        : t('Deleted %@. Free disk space went from %@ to %@.', bytes(total), bytes(before), bytes(state.diskFree));
    draw();
  }

  async function freeMemory(): Promise<void> {
    if (state.busy) return;
    const mine = (run += 1);
    const flushed = state.cached;
    state.busy = t('Flushing the file cache…');
    state.result = null;
    drawActions();
    await wait(1500);
    if (mine !== run) return;
    state.cached = 0.2 * GB;
    state.busy = null;
    state.result = t('Flushed %@ of file cache from memory.', bytes(flushed - state.cached));
    drawGauges();
    drawActions();
  }

  function quitProcess(name: string): void {
    const row = root.querySelector<HTMLElement>(`[data-name="${name}"]`);
    processes = processes.filter((process) => process.name !== name);
    tell(name, false);
    state.result = t('Asked %@ to quit.', name);
    drawActions();
    row?.classList.add('is-leaving');
    window.setTimeout(
      () => {
        drawProcesses();
        drawSections();
      },
      reducedMotion.matches ? 0 : 280,
    );
  }

  function tick(): void {
    phase += 1;
    const used = cpuAt(phase);
    state.system = Math.max(0.02, used * 0.28);
    state.user = used - state.system;
    cpuHistory.push(used);
    cpuHistory.shift();
    const memory = memoryAt(phase);
    state.memoryUsed = memory * state.memoryTotal;
    memoryHistory.push(memory);
    memoryHistory.shift();
    // The file cache fills again on its own, the way it does on a Mac.
    state.cached = Math.min(2.1 * GB, state.cached + 0.04 * GB);
    drawGauges();
    if (state.metric !== 'disk') drawSpark(true);

    // A minute of the countdown passes every three seconds, so it can be watched.
    if (phase % 3 < 1) {
      const due = apps.find((app) => state.idle && !app.inUse && !app.kept && leftFor(app) <= 0);
      if (due) {
        // Swab quit it. It comes back later, as apps do.
        root.querySelector(`[data-app="${due.name}"]`)?.classList.add('is-leaving');
        apps = apps.filter((app) => app !== due);
        tell(due.name, false);
        window.setTimeout(() => {
          drawApps();
          drawSections();
        }, 280);
        window.setTimeout(() => {
          // On the Mac of the hero the day starts over, so the Dock keeps
          // showing apps that leave.
          const unusedFor = desk ? (everyApp.find((app) => app.name === due.name)?.unusedFor ?? 0) : 0;
          apps = [{ ...due, unusedFor }, ...apps.filter((app) => app.name !== due.name)];
          tell(due.name, true);
          drawApps();
          drawSections();
        }, 14000);
      } else {
        apps.forEach((app) => {
          if (!app.inUse) app.unusedFor += 60;
        });
        drawOutlooks();
      }
    }
  }

  // Clicks, the visitor's and the demonstration's

  function act(name: string, id: string): void {
    switch (name) {
      case 'metric':
        state.metric = id as Metric;
        drawGauges();
        drawSpark(false);
        break;
      case 'section':
        // Next to the terminal the panel keeps one section open, so it holds
        // its height while the tabs change.
        if (mode === 'hero' && state.open === id) return;
        state.open = state.open === id ? 'none' : (id as Section);
        drawSections();
        break;
      case 'clean':
        if (selected().length === 0 || selectedSize() === 0 || state.busy) return;
        state.confirming = true;
        state.result = null;
        drawActions();
        break;
      case 'cancel':
        state.confirming = false;
        drawActions();
        break;
      case 'delete':
        void clean();
        break;
      case 'free':
        void freeMemory();
        break;
      case 'scan':
        void scan();
        break;
      case 'sort':
        state.sort = id as 'memory' | 'cpu';
        drawProcesses();
        drawSections();
        break;
      case 'ask':
      case 'keep':
        processes.forEach((process) => {
          process.asking = name === 'ask' && process.name === id;
        });
        drawProcesses();
        break;
      case 'quit':
        quitProcess(id);
        break;
      case 'target': {
        const target = targets.find((other) => other.id === id);
        if (!target) return;
        target.on = !target.on;
        root.querySelector(`[data-act="target"][data-id="${id}"]`)?.setAttribute('aria-checked', String(target.on));
        root
          .querySelector(`[data-act="target"][data-id="${id}"]`)
          ?.previousElementSibling?.classList.toggle('is-on', target.on);
        drawActions();
        drawSections();
        break;
      }
      case 'rule':
        if (id === 'idle') state.idle = !state.idle;
        else state.lastWindow = !state.lastWindow;
        drawSections();
        drawApps();
        break;
      case 'step':
        if (!state.idle) return;
        state.idleMinutes = STEPS[(STEPS.indexOf(state.idleMinutes) + 1) % STEPS.length];
        drawSections();
        drawOutlooks();
        break;
      case 'kept': {
        const app = apps.find((other) => other.name === id);
        if (!app) return;
        app.kept = !app.kept;
        root.querySelector(`[data-act="kept"][data-id="${id}"]`)?.setAttribute('aria-checked', String(app.kept));
        drawOutlooks();
        break;
      }
    }
  }

  root.addEventListener('click', (event) => {
    const target = (event.target as Element).closest<HTMLElement>('[data-act]');
    if (!target || !root.contains(target) || target.getAttribute('aria-disabled') === 'true') return;
    act(target.dataset.act!, target.dataset.id ?? '');
  });

  root.addEventListener('keydown', (event) => {
    if (event.key !== 'Enter' && event.key !== ' ') return;
    const target = (event.target as Element).closest<HTMLElement>('[data-act]');
    if (!target) return;
    event.preventDefault();
    target.click();
  });

  // Every control is a real button. In the hero the panel sits beside the
  // terminal as a picture, so the keyboard skips it there.
  if (mode === 'hero') {
    root.setAttribute('aria-hidden', 'true');
    root.setAttribute('role', 'presentation');
  }
  const setTabStops = () => {
    root.querySelectorAll<HTMLElement>('button').forEach((button) => {
      button.tabIndex = mode === 'hero' ? -1 : 0;
    });
  };
  new MutationObserver(setTabStops).observe(root, { childList: true, subtree: true });

  mount.replaceChildren(root);
  draw();
  drawSpark(false);
  setTabStops();

  // The clock runs while the panel is on screen.
  let visible = false;
  let hovered = false;
  let taken = false;
  const awake = () => visible && !document.hidden && !reducedMotion.matches;
  window.setInterval(() => {
    if (awake()) tick();
  }, 1000);
  new IntersectionObserver(
    ([entry]) => {
      visible = entry.isIntersecting;
    },
    { threshold: 0.2 },
  ).observe(root);

  if (mode === 'hero') {
    // The terminal next to it runs three commands in turn. The panel follows:
    // a dry run measures, a cleanup deletes, and a status check shows the CPU.
    let turn = 0;
    const pointer = ref('cursor');

    // The pointer goes to a control and presses it. It gives up when the
    // terminal moves on to another command.
    const press = async (selector: string, mine: number): Promise<boolean> => {
      const target = root.querySelector<HTMLElement>(selector);
      if (!target || mine !== turn) return false;
      const box = target.getBoundingClientRect();
      const frame = root.getBoundingClientRect();
      const x = box.left - frame.left + Math.min(box.width * 0.6, box.width - 6);
      const y = box.top - frame.top + box.height * 0.55;
      pointer.style.transform = `translate(${x}px, ${y}px)`;
      pointer.classList.add('is-on');
      await wait(760);
      if (mine !== turn) return false;
      pointer.classList.add('is-down');
      target.classList.add('is-pressed');
      await wait(130);
      pointer.classList.remove('is-down');
      target.classList.remove('is-pressed');
      return mine === turn;
    };

    // A cleanup the way a person runs it: Clean up, then the answer to the
    // question, as the terminal answers y.
    const cleanByHand = async (mine: number): Promise<void> => {
      await wait(700);
      if (mine !== turn || selectedSize() <= 0) return;
      if (reducedMotion.matches || !visible) {
        void clean();
        return;
      }
      if (!(await press('[data-act="clean"]', mine))) return;
      act('clean', '');
      await wait(850);
      if (!(await press('[data-act="delete"]', mine))) return;
      pointer.classList.remove('is-on');
      act('delete', '');
    };

    mount.closest('[data-term]')?.addEventListener('swab:tab', (event) => {
      const id = (event as CustomEvent<string>).detail;
      const mine = (turn += 1);
      pointer.classList.remove('is-on', 'is-down');
      if (state.confirming) act('cancel', '');
      // A cleanup shows the list the terminal prints. A status check shows the
      // processes.
      state.open = id === 'tab-preview' || id === 'tab-run' ? 'targets' : 'processes';
      drawSections();
      if (id === 'tab-preview') {
        act('metric', 'disk');
        void scan();
      } else if (id === 'tab-run') {
        act('metric', 'disk');
        void cleanByHand(mine);
      } else {
        state.result = null;
        drawActions();
        act('metric', 'cpu');
      }
    });

    // The open list scrolls inside the panel. While it has rows below the
    // fold, its bottom edge fades.
    const mark = (list: HTMLElement) =>
      list.classList.toggle('is-clipped', list.scrollTop + list.clientHeight < list.scrollHeight - 1);
    const sizes = new ResizeObserver((entries) => entries.forEach((entry) => mark(entry.target as HTMLElement)));
    root.querySelectorAll<HTMLElement>('.swp-sec__in > .swp-box:last-child').forEach((list) => {
      sizes.observe(list);
      list.addEventListener('scroll', () => mark(list), { passive: true });
    });
    return;
  }

  // The demonstration: a pointer uses the panel until the visitor does.
  const cursor = ref('cursor');
  const playing = () => awake() && !hovered && !taken;

  async function rest(ms: number): Promise<void> {
    let left = ms;
    while (left > 0 || !playing()) {
      if (taken) return;
      await new Promise((resolve) => window.setTimeout(resolve, 100));
      if (playing()) left -= 100;
    }
  }

  async function click(selector: string, after: number): Promise<void> {
    if (taken) return;
    const target = root.querySelector<HTMLElement>(selector);
    if (!target || target.getAttribute('aria-disabled') === 'true') return;
    // A row below the fold of its list scrolls into view first. Only the list
    // moves, never the page.
    const list = target.closest<HTMLElement>('.swp-list--scroll');
    if (list) {
      const row = target.getBoundingClientRect();
      const view = list.getBoundingClientRect();
      list.scrollTo({ top: list.scrollTop + row.top - view.top - view.height / 2 + row.height / 2, behavior: 'smooth' });
      await rest(420);
    }
    const box = target.getBoundingClientRect();
    const frame = root.getBoundingClientRect();
    const x = box.left - frame.left + Math.min(box.width * 0.6, box.width - 6);
    const y = box.top - frame.top + box.height * 0.55;
    cursor.style.transform = `translate(${x}px, ${y}px)`;
    cursor.classList.add('is-on');
    await rest(760);
    if (taken) return;
    cursor.classList.add('is-down');
    target.classList.add('is-pressed');
    await rest(130);
    cursor.classList.remove('is-down');
    target.classList.remove('is-pressed');
    if (taken) return;
    act(target.dataset.act!, target.dataset.id ?? '');
    await rest(after);
  }

  async function demonstrate(): Promise<void> {
    await rest(1600);
    while (!taken) {
      await click('[data-act="kept"][data-id="Calculator"]', 1700);
      await click('[data-act="kept"][data-id="Calculator"]', 1100);
      await click('[data-act="metric"][data-id="memory"]', 2000);
      await click('[data-act="free"]', 4200);
      await click('[data-act="metric"][data-id="disk"]', 1500);
      await click('[data-act="section"][data-id="targets"]', 1700);
      await click('[data-act="target"][data-id="trash"]', 1300);
      await click('[data-act="clean"]', 2100);
      await click('[data-act="delete"]', 5200);
      await click('[data-act="section"][data-id="processes"]', 1600);
      await click('[data-act="sort"][data-id="cpu"]', 1500);
      await click('[data-act="sort"][data-id="memory"]', 1200);
      await click('[data-act="metric"][data-id="cpu"]', 2600);
      await click('[data-act="section"][data-id="targets"]', 1000);
      await click('[data-act="target"][data-id="trash"]', 800);
      await click('[data-act="scan"]', 2400);
      await click('[data-act="section"][data-id="quit"]', 2600);
    }
  }

  if (!reducedMotion.matches) {
    root.addEventListener('pointerenter', (event) => {
      if (event.pointerType !== 'mouse') return;
      hovered = true;
      cursor.classList.remove('is-on');
    });
    root.addEventListener('pointerleave', () => {
      hovered = false;
    });
    // The first real click or key hands the panel over for good.
    const take = (event: Event) => {
      if (!event.isTrusted) return;
      taken = true;
      cursor.classList.remove('is-on');
    };
    root.addEventListener('pointerdown', take);
    root.addEventListener('keydown', take);
    void demonstrate();
  }
}
