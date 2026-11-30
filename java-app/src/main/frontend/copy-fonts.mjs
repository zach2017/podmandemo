// Copies the handwriting font out of node_modules into the folder Spring Boot serves.
//
// Why not load the font from a font website? Because this app tells the browser
// "only load things from me" (see SecurityConfig.java). Keeping the font on our
// own shelf also means the page works with no internet.

import { copyFileSync, mkdirSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const projectRoot = join(dirname(fileURLToPath(import.meta.url)), '..', '..', '..');
const from = join(projectRoot, 'node_modules', '@fontsource', 'patrick-hand');
const to = join(projectRoot, 'src', 'main', 'resources', 'static', 'fonts');

mkdirSync(to, { recursive: true });
copyFileSync(join(from, 'files', 'patrick-hand-latin-400-normal.woff2'), join(to, 'patrick-hand-latin-400-normal.woff2'));
// The font's licence (SIL Open Font License) asks that the licence travels with the font.
copyFileSync(join(from, 'LICENSE'), join(to, 'patrick-hand-LICENSE.txt'));

console.log(`Copied the Patrick Hand font to ${to}`);
