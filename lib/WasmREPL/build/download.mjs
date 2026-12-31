// The bytes at an address, null where the server says there is none, a throw where it could not be asked. The program waits for them, as in a worker.
import { spawnSync } from 'node:child_process';
export function download(url) {
  let why;
  for (let tries = 0; tries < 3; tries++) {
    const { status, stdout, stderr } = spawnSync('curl', ['-sSL', '--proto', '=https', '-m', '60', '-w', '%{stderr}%{http_code}', '--url', url], { maxBuffer: 1 << 28 });
    const code = String(stderr).slice(-3);
    if (status === 0 && code === '200') return stdout;
    if (status === 0 && code === '404') return null;
    why = new Error(status === 0 ? `the server answered ${code}` : String(stderr).trim());
    if (status === 0 && code < '500' && code !== '429') break;
  }
  throw why;
}
