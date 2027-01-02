// What a WasmTarget module takes from JavaScript to run Julia's own runtime: its standard streams, its clocks, its tasks
// and its timers, and the few functions of dart's own host that its strings and stack traces call. The names and signatures of `julia` and `julia_task` are JuliaWASM/WasmCodegen.jl's (js/julia.mjs and
// js/julia_task.mjs, MIT), so a host written for either compiler serves both.
//
//   import { makeJuliaHost } from './julia_host.mjs';
//   const module = await WebAssembly.compile(bytes, { builtins: ['js-string'] });
//   const host = makeJuliaHost(module, { write: (fd, bytes) => ... });
//   const instance = await WebAssembly.instantiate(module, { ...host.imports, ...yours });
//   host.bind(instance);
//   const answer = host.tasks ? await host.call(instance.exports.f, 3n) : instance.exports.f(3n);
//
// A module imports only what its program reaches. Tasks need JavaScript Promise Integration, and a program with tasks is
// called through `host.call`, which answers a promise.
import { importsJuliaTask, makeJuliaTask } from './julia_task.mjs';

// the console, a line at a time; an unfinished line is written by `flush()` or when the other stream is written to
function consoleWriter() {
  const decoder = new TextDecoder();
  let fd = 1, line = [];
  const emit = () => { (fd === 2 ? console.error : console.log)(decoder.decode(new Uint8Array(line))); line = []; };
  const write = (to, bytes) => {
    if (to !== fd) { if (line.length) emit(); fd = to; }
    for (const b of bytes) { if (b === 10) emit(); else line.push(b); }
  };
  write.flush = () => { if (line.length) emit(); };
  return write;
}

// JavaScript reads no WasmGC array, so a module's bytes become a string through a small module of dart's
// (pkg/test_runner/lib/src/browser.dart:427 _wasmStandaloneArrayHelper), made when a program first needs it
const ARRAY_HELPER = 'AGFzbQEAAAABOQledwFeeAFebwFgA2MAf38BZG9gA29jAH8Bf2ADZAF/fwFkb2ADZAB/fwFkb2ADb2QAfwBgAAFkAgJHAg53YXNtOmpzLXN0cmluZxFmcm9tQ2hhckNvZGVBcnJheQADDndhc206anMtc3RyaW5nEWludG9DaGFyQ29kZUFycmF5AAQDBQQFBgcIB2AEFHN0cmluZ0Zyb21Bc2NpaUJ5dGVzAAIXc3RyaW5nRnJvbUNoYXJDb2RlQXJyYXkAAxVzdHJpbmdUb0NoYXJDb2RlQXJyYXkABBNlbXB0eUV4dGVyblJlZkFycmF5AAUKagRGAgF/AWQAIAIhA0EAIAL7BgAhBAJAA0AgA0F/aiEDIANBAEgNASAEIAMgACADIAFq+w0B+w4ADAALAAsgBEEAIAT7DxAACw0AIAAgASABIAJqEAALCwAgACABIAIQARoLBwBBAPsHAgs=';
let arrayHelper = null;
const stringFromAsciiBytes = (chars, start, length) => {
  arrayHelper ??= new WebAssembly.Instance(new WebAssembly.Module(
    Uint8Array.from(atob(ARRAY_HELPER), (c) => c.charCodeAt(0)), { builtins: ['js-string'] }), {}).exports;
  return arrayHelper.stringFromAsciiBytes(chars, start, length);
};

// dart's standalone host, the functions of it a module may take (pkg/test_runner/lib/src/browser.dart:441 dartEmbedder)
const dartHost = (print) => ({
  stringFromAsciiBytes,
  // a line WasmTarget itself writes: why the program stopped, where it reached what WasmTarget does not support
  print: (line) => print(String(line)),
  stackTraceGetCurrent: () => new Error().stack ?? '',
  stackTraceToString: (trace) => {
    // the frames past this function's own and the module's StackTrace.current
    const frames = String(trace).split('\n');
    return frames.slice(1 + frames.findIndex((l) => l.indexOf('stackTraceGetCurrent') > 0)).join('\n');
  },
  // how far local time is ahead of UTC at a moment, in seconds: getTimezoneOffset gives whole minutes, which local time was not
  // before a place kept standard time
  timeZoneOffsetInSecondsForClampedSeconds: (seconds) => {
    const at = new Date(Number(seconds) * 1000), utc = new Date(0);
    utc.setUTCFullYear(at.getFullYear(), at.getMonth(), at.getDate());
    utc.setUTCHours(at.getHours(), at.getMinutes(), at.getSeconds());
    return (utc - at) / 1000;
  },
  // Julia's WeakRef, and what a program registers with `finalizer`, kept for as long as the object lives
  weakRefCreate: (object) => new WeakRef(object),
  weakRefGet: (ref) => ref.deref() ?? null,
  expandoCreate: () => new WeakMap(),
  expandoGet: (table, object, _hash) => table.get(object) ?? null,
  expandoSet: (table, object, _hash, value) => { table.set(object, value); },
});

export function makeJuliaHost(module, { write = consoleWriter(), print = (line) => console.error(line), onDeadlock } = {}) {
  const used = new Set(WebAssembly.Module.imports(module).map((i) => i.module));
  const imports = {
    dart: dartHost(print),
    julia: {
      write_byte: (fd, b) => write(fd, Uint8Array.of(b)),
      // nanoseconds from a fixed moment, and seconds since the Unix epoch, to the microsecond
      hrtime: () => BigInt(Math.round(performance.now() * 1e6)),
      clock_now: () => Math.round((performance.timeOrigin + performance.now()) * 1e3) * 1e-6,
      // eight random bytes, for the seed of a generator the program gives none
      random_word: () => crypto.getRandomValues(new BigUint64Array(1))[0],
    },
  };
  const timers = new Set();
  let task = null;
  if (importsJuliaTask(module)) {
    // no task can run and nothing can wake one: native Julia waits forever; the call here fails, saying so
    task = makeJuliaTask({ onDeadlock: onDeadlock ?? (() => { host.deadlocked = true; host.shutdown(); }) });
    Object.assign(imports, task.imports);
  }
  if (used.has('julia_event')) {
    imports.julia_event = {
      // a timer of JavaScript's holds at most 2^31 - 1 ms: the module asks again when it wakes early
      wait: new WebAssembly.Suspending((ns) => new Promise((resume) => {
        const t = setTimeout(() => { timers.delete(t); resume(); }, Math.min(Math.ceil(Number(ns) / 1e6), 0x7fffffff));
        timers.add(t);
      })),
    };
  }
  const host = {
    imports,
    tasks: task !== null,
    deadlocked: false,
    bind: (instance) => { if (task) task.bind(instance); },
    // an exported function called as Julia's root task, one call at a time; a module without tasks is called as it is
    call: async (f, ...args) => task === null ? f(...args) : task.call(f, ...args).catch((e) => {
      throw host.deadlocked ? new Error('every task of the program is waiting and nothing can wake one (a deadlock)') : e;
    }),
    flush: () => { if (write.flush) write.flush(); },
    // the instance is done: parked tasks are dropped and timers stopped
    shutdown: () => { for (const t of timers) clearTimeout(t); timers.clear(); if (task) task.shutdown(); },
  };
  return host;
}
