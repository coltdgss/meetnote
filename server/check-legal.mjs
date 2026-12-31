// Stops a deploy while the legal pages still miss the seller's details.
import { readdirSync, readFileSync } from 'node:fs';

const dir = new URL('./public/', import.meta.url);
const missing = readdirSync(dir)
  .filter((f) => f.endsWith('.html'))
  .filter((f) => /\[(CẦN ĐIỀN|TO FILL IN)\]/.test(readFileSync(new URL(f, dir), 'utf8')));
if (missing.length > 0) {
  console.error(
    `Fill in the seller's details (terms, section 17), then rebuild the pages: ${missing.join(', ')}`,
  );
  process.exit(1);
}
