import { copyFileSync, existsSync, mkdirSync, readFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { defineConfig, type Plugin } from 'vite';

const here = dirname(fileURLToPath(import.meta.url));

// The panel screenshot lives in the repository's docs folder, where the README
// uses it too. The site reads that one file, so a new screenshot there is all a
// panel redesign needs. PANEL_IMAGE points the build at another PNG.
const panelSource = resolve(here, process.env.PANEL_IMAGE ?? '../docs/panel.png');
const panelCopy = resolve(here, 'src/generated/panel.png');

function panelImage(): Plugin {
  let size = { width: 0, height: 0 };

  const sync = () => {
    if (!existsSync(panelSource)) {
      throw new Error(`Panel screenshot not found at ${panelSource}. Set PANEL_IMAGE to a PNG.`);
    }
    mkdirSync(dirname(panelCopy), { recursive: true });
    copyFileSync(panelSource, panelCopy);
    const header = readFileSync(panelSource).subarray(0, 24);
    // The screenshot is taken at 2x, so it is shown at half its pixel size.
    size = {
      width: Math.round(header.readUInt32BE(16) / 2),
      height: Math.round(header.readUInt32BE(20) / 2),
    };
  };

  return {
    name: 'swab-panel-image',
    config: sync,
    configureServer(server) {
      server.watcher.add(panelSource);
      server.watcher.on('change', (file) => {
        if (resolve(file) === panelSource) {
          sync();
          server.ws.send({ type: 'full-reload' });
        }
      });
    },
    transformIndexHtml: {
      order: 'pre',
      handler: (html) =>
        html
          .replaceAll('__PANEL_WIDTH__', String(size.width))
          .replaceAll('__PANEL_HEIGHT__', String(size.height)),
    },
  };
}

// A relative base lets the same build work at a domain root and under a
// project path such as https://jxnxts.github.io/swab/.
export default defineConfig({
  base: './',
  plugins: [panelImage()],
  server: { port: 5173, strictPort: false },
  preview: { port: 4173 },
  build: { target: 'es2022', cssMinify: 'lightningcss', assetsInlineLimit: 2048 },
});
