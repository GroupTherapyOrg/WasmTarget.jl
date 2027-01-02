// Julia's registry of packages out of one file (build/registry.jl writes it): what it holds at an address of the registry's own, whichever server
// is asked. Null where the registry has no such file, undefined where the address is not the registry's.
const PLACES = ['https://cdn.jsdelivr.net/gh/JuliaRegistries/General@master/', 'https://raw.githubusercontent.com/JuliaRegistries/General/master/'];

export async function openRegistry(url) {
  const r = await fetch(url);
  if (!r.ok) throw new Error(`${url}: ${r.status}`);
  return readRegistry(new Uint8Array(await new Response(r.body.pipeThrough(new DecompressionStream('gzip'))).arrayBuffer()));
}

export function readRegistry(all) {
  const decode = (from, to) => new TextDecoder().decode(all.subarray(from, to));
  const start = 4 + new DataView(all.buffer, all.byteOffset).getUint32(0, true);
  const { index, lengths } = JSON.parse(decode(4, start));
  const packages = [...decode(start, start + index).matchAll(/path = "([^"]+)" \}/g)].map((m) => m[1]);
  const files = new Map([['Registry.toml', [start, index, 0]]]);
  const EMPTY = 'git-tree-sha1 = ""', empty = new TextEncoder().encode(EMPTY);
  let at = start + index;
  for (const [kind, sizes] of Object.entries(lengths)) {
    packages.forEach((path, i) => { if (sizes[i] >= 0) { files.set(`${path}/${kind}.toml`, [at, sizes[i], kind === 'Versions' ? 1 : 0]); at += sizes[i]; } });
  }
  // where each file's first hash is, found the first time one is asked for: the hashes follow the text, in its order
  const hashes = at;
  let first = null;
  const count = (from, size) => {
    let n = 0;
    for (let i = from; i + empty.length <= from + size; i++) {
      if (all[i] !== 103 || all[i + 16] !== 34 || all[i + 17] !== 34 || all[i + 4] !== 116) continue;       // (g…t… "")
      if (empty.every((b, k) => all[i + k] === b)) { n++; i += empty.length - 1; }
    }
    return n;
  };
  const hashAt = (name) => {
    if (!first) {
      first = new Map();
      let n = 0;
      for (const [f, [from, size, has]] of files) if (has) { first.set(f, n); n += count(from, size); }
    }
    return first.get(name);
  };
  return (address) => {
    const place = PLACES.find((p) => address.startsWith(p));
    if (!place) return undefined;
    const name = address.slice(place.length), file = files.get(name);
    if (!file) return null;
    const [from, size, has] = file;
    if (!has) return all.slice(from, from + size);
    let n = hashAt(name);
    const text = decode(from, from + size).replaceAll(EMPTY, () => {
      const hash = all.subarray(hashes + 20 * n, hashes + 20 * ++n);
      return `git-tree-sha1 = "${[...hash].map((b) => b.toString(16).padStart(2, '0')).join('')}"`;
    });
    return new TextEncoder().encode(text);
  };
}

const LISTS = 'https://data.jsdelivr.com/v1/packages/gh/', FILES = 'https://cdn.jsdelivr.net/gh/';

// The sources of packages that the site holds itself (build/sources.jl writes them): by an address of jsDelivr's, the list of a version's files or
// one of them. Undefined where the site has no such package. `get(url)` reads a file of the site's.
export function readSources(index, get) {
  const had = new Map();
  const files = (name) => {
    if (!had.has(name)) {
      let found = null;
      try { const b = get(name); found = b && JSON.parse(new TextDecoder().decode(b)); } catch (e) { console.debug(name, e.message ?? e); }
      had.set(name, found);
    }
    return had.get(name);
  };
  return (url) => {
    const service = [LISTS, FILES].find((s) => url.startsWith(s));
    if (!service) return undefined;
    const [, tag, path] = /^([^/]+\/[^/@]+@[^/?]+)(.*)$/.exec(url.slice(service.length)) ?? [];
    const [file, folder] = index[tag?.replace('%2B', '+')] ?? [], found = file && files(file);
    if (!found) return undefined;
    if (service === FILES) { const text = path.startsWith(folder) ? found[path.slice(folder.length)] : undefined; return text === undefined ? undefined : new TextEncoder().encode(text); }
    return new TextEncoder().encode(JSON.stringify({ files: Object.entries(found).map(([name, text]) => ({ name: folder + name, hash: '', size: text.length })) }));
  };
}

// `get(url, quick)` with GitHub to ask where jsDelivr does not answer: for the list of a version's files, in jsDelivr's form, and for a file. A
// service that failed is asked second from then on, as GitHub gives one address only 60 lists an hour.
export function withBackup(get) {
  const down = new Set();
  return (url) => {
    const service = [LISTS, FILES].find((s) => url.startsWith(s));
    if (!service) return get(url, false);
    if (!down.has(service)) try { return get(url, true); } catch (e) { down.add(service); console.debug('asking GitHub instead:', e.message ?? e); }
    try { return fromGitHub(get, service, url); } catch (e) {
      const found = get(url, false);                         // (GitHub's limit is reached, or it is down as well)
      down.delete(service);
      return found;
    }
  };
}
function fromGitHub(get, service, url) {
  const [, repo, version, path] = /^([^/]+\/[^/@]+)@([^/?]+)(.*)$/.exec(url.slice(service.length));
  if (service === FILES) return get(`https://raw.githubusercontent.com/${repo}/${version}${path}`, false);
  if (/_jll\.jl$/.test(repo) && /^v\d/.test(version)) return null;         // (a library's package is tagged with its name, `X-v1.2.3+0`)
  const found = get(`https://api.github.com/repos/${repo}/git/trees/${version}?recursive=1`, false);
  if (!found) return null;
  const { tree, truncated } = JSON.parse(new TextDecoder().decode(found));
  if (truncated) throw new Error(`${repo} has more files than GitHub lists at once`);
  return new TextEncoder().encode(JSON.stringify({ files: tree.filter((f) => f.type === 'blob').map((f) => ({ name: `/${f.path}`, hash: f.sha, size: f.size })) }));
}

// The files of loaded packages that the site holds (build/packages.mjs writes them), by what src/package.jl calls each: `package:Name/slug/Name`.
// Null where it has none, undefined for any other address. Those a package needs come with it: `ahead(urls)` is told of them.
export function readPackages(index, get, ahead = () => {}) {
  return (url) => {
    if (!url.startsWith('package:')) return undefined;
    const [file, ...needs] = index()[url.slice(8)] ?? [];
    if (!file) return null;
    if (needs.length) ahead(needs);
    return get(file);
  };
}
// The site's C libraries: `index()` says which file has each, by the library's name, and `get(file)` its bytes.
export function readLibraries(index, get) {
  return (name) => { const file = index()[name]; return file ? { name: file, bytes: () => { const b = get(file); if (!b) throw new Error(`no ${file}`); return b; } } : null; };
}
// what a package's file says of itself: what it is called, and the files it was made with
export function aboutPackage(bytes) {
  let at = 4;
  const number = () => { let x = 0, by = 1; for (;;) { const b = bytes[at++]; x += (b & 127) * by; if (b < 128) return x; by *= 128; } };
  const text = () => { const n = number(); at += n; return new TextDecoder().decode(bytes.subarray(at - n, at)); };
  number(); at += 8;
  // (a UUID is two words, the high one first)
  const uuid = () => { const v = new DataView(bytes.buffer, bytes.byteOffset), w = [v.getBigUint64(at, true), v.getBigUint64(at + 8, true)].map((x) => x.toString(16).padStart(16, '0')).join(''); at += 32; return w.replace(/^(.{8})(.{4})(.{4})(.{4})/, '$1-$2-$3-$4-'); };
  const key = text(), name = text(), own = uuid();
  const uses = [], all = [];
  for (let n = number(); n > 0; n--) { uses.push(text()); const called = text(); all.push([called, uuid()]); }
  return { key, name, uuid: own, uses, with: all };
}
