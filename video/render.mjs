// Renders demo.html to docs/demo.mp4 and docs/demo-poster.jpg.
//   node video/render.mjs              whole video
//   node video/render.mjs 6.5 20 ...   single frames, as PNGs in the temp folder
// Needs Google Chrome (or CHROME=/path) and ffmpeg.
import { spawn, execFileSync } from 'node:child_process'
import { mkdtempSync, writeFileSync, rmSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'

const FPS = 30, WORKERS = 4, POSTER = 7.5
const chrome = process.env.CHROME ?? '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'
const page = new URL('demo.html#render', import.meta.url).href
const docs = new URL('../docs/', import.meta.url).pathname
const tmp = mkdtempSync(join(tmpdir(), 'klipboard-video-'))

const browser = spawn(chrome, ['--headless', '--remote-debugging-port=0', `--user-data-dir=${join(tmp, 'profile')}`, '--no-first-run', '--hide-scrollbars', '--force-color-profile=srgb'], { stdio: ['ignore', 'ignore', 'pipe'] })
const port = await new Promise((ok, fail) => {
  let log = ''
  browser.stderr.on('data', d => { log += d; const m = log.match(/ws:\/\/127\.0\.0\.1:(\d+)/); if (m) ok(m[1]) })
  browser.on('exit', () => fail(new Error('Chrome quit:\n' + log)))
})

async function openPage() {
  const target = await (await fetch(`http://127.0.0.1:${port}/json/new?about:blank`, { method: 'PUT' })).json()
  const ws = new WebSocket(target.webSocketDebuggerUrl)
  await new Promise(ok => ws.addEventListener('open', ok))
  const waiting = new Map(); let id = 0
  ws.addEventListener('message', e => { const m = JSON.parse(e.data); waiting.get(m.id)?.(m); waiting.delete(m.id) })
  const send = (method, params = {}) => new Promise((ok, fail) => { waiting.set(++id, m => m.error ? fail(new Error(m.error.message)) : ok(m.result)); ws.send(JSON.stringify({ id, method, params })) })
  const run = async expression => { const r = await send('Runtime.evaluate', { expression, awaitPromise: true, returnByValue: true }); if (r.exceptionDetails) throw new Error(r.exceptionDetails.exception?.description ?? r.exceptionDetails.text); return r.result.value }
  await send('Emulation.setDeviceMetricsOverride', { width: 1920, height: 1080, deviceScaleFactor: 1, mobile: false })
  await send('Page.navigate', { url: page })
  while (!await run(`location.hash == '#render' && document.readyState == 'complete' && typeof frame == 'function'`)) await new Promise(r => setTimeout(r, 50))
  // The end card's icon and the caption font must be ready before the first frame.
  await run(`(async () => { await document.fonts.load('60px Newsreader'); if (!document.fonts.check('60px Newsreader') || ![...document.fonts].length) throw new Error('Newsreader did not load'); const i = new Image(); i.src = '../docs/icon.png'; await i.decode() })()`)
  return { run, shot: async t => { await run(`frame(${t})`); return Buffer.from((await send('Page.captureScreenshot', { format: 'png', optimizeForSpeed: true })).data, 'base64') } }
}

try {
  const first = await openPage(), stills = process.argv.slice(2).map(Number)
  if (stills.length) {
    for (const t of stills) { const f = join(tmpdir(), `klipboard-${t}.png`); writeFileSync(f, await first.shot(t)); console.log(f) }
  } else {
    const total = Math.round(await first.run('DURATION') * FPS), pages = [first]
    while (pages.length < WORKERS) pages.push(await openPage())
    let next = 0
    await Promise.all(pages.map(async p => { while (next < total) { const n = next++; writeFileSync(join(tmp, `${String(n).padStart(5, '0')}.png`), await p.shot(n / FPS)) } }))
    execFileSync('ffmpeg', ['-y', '-loglevel', 'error', '-framerate', FPS, '-i', join(tmp, '%05d.png'), '-vf', 'scale=out_color_matrix=bt709:out_range=tv,format=yuv420p', '-colorspace', 'bt709', '-color_primaries', 'bt709', '-color_trc', 'bt709', '-c:v', 'libx264', '-preset', 'slow', '-crf', '21', '-tune', 'animation', '-movflags', '+faststart', join(docs, 'demo.mp4')].map(String))
    writeFileSync(join(tmp, 'poster.png'), await first.shot(POSTER))
    execFileSync('ffmpeg', ['-y', '-loglevel', 'error', '-i', join(tmp, 'poster.png'), '-q:v', '3', join(docs, 'demo-poster.jpg')])
    console.log(`${total} frames, ${total / FPS}s`)
  }
} finally {
  browser.removeAllListeners('exit'); browser.kill()
  await new Promise(ok => browser.on('close', ok))
  rmSync(tmp, { recursive: true, force: true, maxRetries: 5 })
}
